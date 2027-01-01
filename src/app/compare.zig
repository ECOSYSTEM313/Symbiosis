//! What is different between two versions of a song, in words and on the grid.
//! Tracks and devices are the same if they have the same numbers, which they keep
//! from one version to the next. Any thread may do this.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const voice = @import("voice.zig");
const Proteins = @import("protein");
const File = Project.File;
const Atomic = std.atomic.Value;
const scenes = Session.scenes;

/// What has become of something from one version to the next.
pub const Fate = enum { none, same, changed, gone, new };
/// A track that one of them has, or both.
pub const Column = struct { name: []const u8, number: u8, fate: Fate, clips: [scenes]Fate };
/// `number` is that of the track, which gives the color. Without one it is about
/// the whole song.
pub const Line = struct { number: ?u8 = null, name: []const u8 = "", text: []const u8 };
pub const Report = struct {
    lines: []const Line = &.{},
    columns: []const Column = &.{},
    /// All of it in a few words.
    brief: []const u8 = "",
};
pub const nothing = "No difference";

/// Reads two versions and says what is different, on a thread of its own.
pub const Task = struct {
    arena: std.heap.ArenaAllocator = .init(heap),
    io: std.Io,
    /// Their files. Without an older one the report only says what there is.
    old: []const u8 = "",
    new: []const u8 = "",
    /// In place of the newer file: a song as it is, made with `heap`.
    text: []u8 = &.{},
    report: Report = .{},
    trouble: ?anyerror = null,
    over: Atomic(bool) = .init(false),
    thread: ?std.Thread = null,
    pub const heap = std.heap.smp_allocator;

    /// The names are copied, and the text belongs to the task.
    pub fn create(io: std.Io, old: []const u8, new: []const u8, text: []u8) !*Task {
        errdefer heap.free(text);
        const t = try heap.create(Task);
        errdefer heap.destroy(t);
        t.* = .{ .io = io };
        errdefer t.arena.deinit();
        t.old = try t.arena.allocator().dupe(u8, old);
        t.new = try t.arena.allocator().dupe(u8, new);
        t.text = text;
        return t;
    }
    pub fn destroy(t: *Task) void {
        if (t.thread) |x| x.join();
        heap.free(t.text);
        t.arena.deinit();
        heap.destroy(t);
    }
    pub fn start(t: *Task) void {
        // Without a thread it takes its time here.
        t.thread = std.Thread.spawn(.{}, run, .{t}) catch return t.run();
    }
    fn run(t: *Task) void {
        t.act() catch |e| {
            t.trouble = e;
        };
        t.over.store(true, .release);
    }
    fn act(t: *Task) !void {
        // Whole projects can be large, and the report is small.
        var scrap = std.heap.ArenaAllocator.init(heap);
        defer scrap.deinit();
        const a = scrap.allocator();
        const new = try read(a, if (t.new.len > 0) try Project.readText(t.io, a, t.new) else t.text);
        const report = if (t.old.len > 0) try compare(a, &try read(a, try Project.readText(t.io, a, t.old)), &new) else try first(a, &new);
        t.report = try Project.copied(t.arena.allocator(), report);
    }
};
fn meterMap(f: *const File) Session.Timeline.Meter {
    var m = Session.Timeline.Meter{};
    if (f.timeline) |timeline| for (timeline.meters) |p| m.set(p.at, p.meter) catch break;
    return m;
}
/// What there is in the first version of all.
fn first(a: std.mem.Allocator, f: *const File) !Report {
    var clips: usize = 0;
    var end: i64 = 0;
    for (f.tracks) |*t| {
        clips += t.clips.len;
        for (blocksOf(t)) |*b| end = @max(end, b.at +| b.long);
    }
    const bars = if (end == 0) 0 else meterMap(f).at(@min(end - 1, Session.Timeline.longest)).number + 1;
    const time = if (bars == 0) "" else try std.fmt.allocPrint(a, ", a timeline of {d} bar{s}", .{ bars, if (bars == 1) "" else "s" });
    return .{ .brief = try std.fmt.allocPrint(a, "{d} track{s}, {d} clip{s}{s}, {d} BPM", .{ f.tracks.len, if (f.tracks.len == 1) "" else "s", clips, if (clips == 1) "" else "s", time, f.tempo }) };
}
/// Reads the text of a file, whole or sketched. The text has to stay.
pub fn read(a: std.mem.Allocator, text: []const u8) !File {
    return std.json.parseFromSliceLeaky(File, a, text, .{ .ignore_unknown_fields = true }) catch |e| if (e == error.OutOfMemory) e else error.NotAProject;
}
/// Everything in the report belongs to the arena `a`, or to the files.
pub fn compare(a: std.mem.Allocator, old: *const File, new: *const File) !Report {
    try old.validateCables();
    try new.validateCables();
    var x = Work{ .meters = meterMap(new), .a = a, .old = old, .new = new };
    for (old.modules) |*e| try x.before.put(a, e.id, e);
    for (new.modules) |*e| try x.after.put(a, e.id, e);
    for (old.modules) |*e| if (x.after.get(e.id)) |f| if (std.mem.eql(u8, e.kind, f.kind)) try x.both.put(a, e.id, {});
    if (old.tempo != new.tempo) {
        try x.line(null, "", "Tempo {d} → {d}", .{ old.tempo, new.tempo });
        try x.say("tempo {d}", .{new.tempo});
    }
    try x.tracks();
    try x.devices(null, 0);
    try x.rest();
    return .{ .lines = x.lines.items, .columns = x.columns.items, .brief = try x.sum() };
}

const Entry = File.Entry;
const Ids = std.AutoHashMapUnmanaged(u32, *const Entry);
const Work = struct {
    meters: Session.Timeline.Meter,
    a: std.mem.Allocator,
    old: *const File,
    new: *const File,
    before: Ids = .empty,
    after: Ids = .empty,
    /// Modules that are in both, by their numbers.
    both: std.AutoHashMapUnmanaged(u32, void) = .empty,
    lines: std.ArrayList(Line) = .empty,
    columns: std.ArrayList(Column) = .empty,
    /// For the brief: what comes first, and what comes last.
    parts: std.ArrayList([]const u8) = .empty,
    tail: std.ArrayList([]const u8) = .empty,
    clips: usize = 0,
    knobs: usize = 0,
    /// The only ones, if there is one.
    clip: []const u8 = "",
    knob: []const u8 = "",
    came: std.ArrayList([]const u8) = .empty,
    went: std.ArrayList([]const u8) = .empty,
    inside: bool = false,
    names: bool = false,
    /// The channels of tracks that are in another group now, or in none.
    regrouped: std.AutoHashMapUnmanaged(u32, void) = .empty,
    /// So many tracks have changed on the timeline, and the last of them.
    laid: usize = 0,
    line_of: []const u8 = "",

    fn print(x: *Work, comptime f: []const u8, args: anytype) ![]const u8 {
        return std.fmt.allocPrint(x.a, f, args);
    }
    fn line(x: *Work, number: ?u8, name: []const u8, comptime f: []const u8, args: anytype) !void {
        try x.lines.append(x.a, .{ .number = number, .name = name, .text = try x.print(f, args) });
    }
    fn say(x: *Work, comptime f: []const u8, args: anytype) !void {
        try x.parts.append(x.a, try x.print(f, args));
    }

    fn tracks(x: *Work) !void {
        for (x.old.tracks) |*t| {
            const now = columnOf(x.new, t.module);
            const name = try x.titleOf(x.old, t);
            const number = numberOf(t);
            var c = Column{ .name = name, .number = number, .fate = .same, .clips = @splat(.none) };
            for (t.clips) |*k| if (k.scene < scenes) {
                const other = if (now) |n| clipAt(n, k.scene) else null;
                c.clips[k.scene] = if (other) |o| if (try x.aspects(k, o) == null) .same else .changed else .gone;
            };
            if (now) |n| {
                for (n.clips) |*k| if (k.scene < scenes and c.clips[k.scene] == .none) {
                    c.clips[k.scene] = .new;
                };
                c.fate = if (try x.track(t, n)) .changed else .same;
            } else {
                c.fate = .gone;
                try x.line(number, name, "The track is gone{s}", .{try x.contents(x.old, t)});
                try x.say("{s} gone", .{name});
            }
            try x.columns.append(x.a, c);
        }
        for (x.new.tracks) |*t| if (columnOf(x.old, t.module) == null) {
            const name = try x.titleOf(x.new, t);
            var c = Column{ .name = name, .number = numberOf(t), .fate = .new, .clips = @splat(.none) };
            for (t.clips) |*k| if (k.scene < scenes) {
                c.clips[k.scene] = .new;
            };
            try x.columns.append(x.a, c);
            try x.line(c.number, name, "The track is new{s}", .{try x.contents(x.new, t)});
            try x.say("new track {s}", .{name});
        };
    }
    /// A track that is in both. Tells whether it has changed.
    fn track(x: *Work, old: *const File.Column, new: *const File.Column) !bool {
        const had = x.lines.items.len;
        const number = numberOf(new);
        const name = try x.titleOf(x.new, new);
        if (!std.mem.eql(u8, old.name, new.name)) {
            try x.line(number, name, "It was called {s}", .{try x.titleOf(x.old, old)});
            x.names = true;
        }
        if (old.into != new.into) {
            if (columnOf(x.new, new.into)) |t| try x.line(number, name, "It is in {s} now", .{try x.titleOf(x.new, t)}) else if (columnOf(x.old, old.into)) |t| try x.line(number, name, "It is not in {s} any more", .{try x.titleOf(x.old, t)});
            try x.regrouped.put(x.a, new.channel, {});
        }
        if (!alike(old.chrono_roles, new.chrono_roles)) try x.line(number, name, "Chrono roles changed", .{});
        if (!std.mem.eql(u8, old.stem orelse "", new.stem orelse "")) {
            if (new.stem) |y| try x.line(number, name, "Its role is {s} now", .{y}) else try x.line(number, name, "It has no role any more", .{});
        }
        // One line for each clip, or one for all of them.
        var changed: std.ArrayList(u32) = .empty;
        var came: std.ArrayList(u32) = .empty;
        var went: std.ArrayList(u32) = .empty;
        for (old.clips) |*k| if (clipAt(new, k.scene)) |o| {
            if (try x.aspects(k, o) != null) try changed.append(x.a, k.scene);
        } else try went.append(x.a, k.scene);
        for (new.clips) |*k| if (clipAt(old, k.scene) == null) try came.append(x.a, k.scene);
        if (changed.items.len > 3) try x.line(number, name, "Clips {s}: changed", .{try x.list(changed.items)}) else for (changed.items) |scene| {
            const k = clipAt(new, scene).?;
            try x.line(number, name, "Clip {d}: {s}", .{ scene + 1, (try x.aspects(clipAt(old, scene).?, k)).? });
        }
        if (came.items.len > 0) try x.line(number, name, "{s} {s}: new", .{ if (came.items.len == 1) "Clip" else "Clips", try x.list(came.items) });
        if (went.items.len > 0) try x.line(number, name, "{s} {s}: gone", .{ if (went.items.len == 1) "Clip" else "Clips", try x.list(went.items) });
        try x.timeline(number, name, old, new);
        x.clips += changed.items.len + came.items.len + went.items.len;
        for ([_]*std.ArrayList(u32){ &changed, &came, &went }) |all| if (all.items.len > 0) {
            x.clip = try x.print("clip {d} of {s}", .{ all.items[0] + 1, name });
        };
        try x.devices(number, new.module);
        if (!alike(old.deck, new.deck)) try x.line(number, name, "DJ deck changed", .{});
        if (!std.mem.eql(u8, old.mode, new.mode)) try x.line(number, name, "Automation: {s} → {s}", .{ old.mode, new.mode });
        if (!sameSource(old.from, new.from)) try x.line(number, name, "Another MIDI device plays it", .{});
        return x.lines.items.len > had;
    }
    /// What a track has on the timeline. A clip that lies somewhere else now, or has
    /// something else in it, has changed.
    fn timeline(x: *Work, number: u8, name: []const u8, old: *const File.Column, new: *const File.Column) !void {
        const p = blocksOf(old);
        const q = blocksOf(new);
        var same: usize = 0;
        // Both are in the order of their places.
        var i: usize = 0;
        for (q) |*b| {
            while (i < p.len and p[i].at < b.at) i += 1;
            if (i == p.len) break;
            const a = &p[i];
            if (a.at != b.at or a.long != b.long or a.from != b.from or !std.meta.eql(a.edges, b.edges)) continue;
            const one = blockClip(old, a) orelse continue;
            const two = blockClip(new, b) orelse continue;
            if (alike(one.*, two.*)) same += 1;
        }
        if (same == p.len and same == q.len) return;
        const changed = @min(p.len, q.len) - same;
        var text: std.ArrayList(u8) = .empty;
        for ([_]usize{ changed, q.len -| p.len, p.len -| q.len }, [_][]const u8{ "changed", "new", "gone" }) |many, what| {
            if (many > 0) try text.print(x.a, "{s}{d} clip{s} {s}", .{ if (text.items.len > 0) ", " else "", many, if (many == 1) "" else "s", what });
        }
        try x.line(number, name, "Timeline: {s}", .{text.items});
        x.laid += 1;
        x.line_of = name;
    }
    /// "1, 3 and 4", counted as on the screen.
    fn list(x: *Work, all: []const u32) ![]const u8 {
        var text: std.ArrayList(u8) = .empty;
        for (all, 0..) |v, i| try text.print(x.a, "{s}{d}", .{ if (i == 0) "" else if (i + 1 == all.len) " and " else ", ", v + 1 });
        return text.items;
    }
    /// ": 3 clips, Reverb"
    fn contents(x: *Work, f: *const File, t: *const File.Column) ![]const u8 {
        var text: std.ArrayList(u8) = .empty;
        if (t.clips.len > 0) try text.print(x.a, "{d} clip{s}", .{ t.clips.len, if (t.clips.len == 1) "" else "s" });
        const many = blocksOf(t).len;
        if (many > 0) try text.print(x.a, "{s}{d} on the timeline", .{ if (text.items.len > 0) ", " else "", many });
        const whole = try x.wholeOf(f, t);
        if (whole) |w| try text.print(x.a, "{s}{s}", .{ if (text.items.len > 0) ", " else "", w.name });
        for (f.modules) |*e| if (e.track == t.module and e.id != t.module and e.id != t.channel and !isPart(whole, e.id)) {
            try text.print(x.a, "{s}{s}", .{ if (text.items.len > 0) ", " else "", nameOf(e) });
        };
        return if (text.items.len > 0) try x.print(": {s}", .{text.items}) else "";
    }
    /// What two clips on the same place differ in, or null if they are the same.
    fn aspects(x: *Work, old: *const File.Clip, new: *const File.Clip) !?[]const u8 {
        var text: std.ArrayList(u8) = .empty;
        const add = struct {
            fn f(w: *Work, to: *std.ArrayList(u8), comptime shape: []const u8, args: anytype) !void {
                if (to.items.len > 0) try to.appendSlice(w.a, ", ");
                try to.print(w.a, shape, args);
            }
        }.f;
        if (old.sound != null or new.sound != null) {
            const p = old.sound orelse return "changed";
            const q = new.sound orelse return "changed";
            const same, const pinned = blk: {
                if (p.takes.len != q.takes.len) break :blk .{ false, false };
                var others = true;
                var pins = true;
                for (p.takes, q.takes) |k, l| {
                    pins = pins and alike(k.pins, l.pins);
                    var m = k;
                    m.pins = l.pins;
                    others = others and alike(m, l);
                }
                break :blk .{ others, !pins };
            };
            if (!same or !std.mem.eql(u8, p.path, q.path) or p.from != q.from) try add(x, &text, "takes", .{});
            if (pinned) try add(x, &text, "pins", .{});
            if (!alike(p.parts, q.parts)) try add(x, &text, "parts of the takes", .{});
            var a = p;
            var b = q;
            for ([_]*File.Audio{ &a, &b }) |s| {
                s.takes = &.{};
                s.parts = &.{};
                s.path = "";
                s.from = 0;
                s.last = 0;
            }
            if (!alike(a, b)) try add(x, &text, "sound", .{});
        } else {
            if (!std.mem.eql(u8, old.style, new.style) or old.seed != new.seed or !std.mem.eql(u8, old.part, new.part) or !std.mem.eql(u2, &old.takes, &new.takes) or old.sequencer != new.sequencer or old.silent != new.silent or !alike(old.generator_keys, new.generator_keys) or !alike(old.chrono, new.chrono) or !alike(old.arranged, new.arranged) or !alike(old.generator_route, new.generator_route)) try add(x, &text, "pattern", .{});
            if (!alike(old.favorites, new.favorites)) try add(x, &text, "chord pads", .{});
            const more = try x.lacks(old.notes, new.notes);
            const less = try x.lacks(new.notes, old.notes);
            if (more > 0 or less > 0) {
                if (less == 0) try add(x, &text, "{d} note{s} more", .{ more, if (more == 1) "" else "s" }) else if (more == 0) try add(x, &text, "{d} note{s} less", .{ less, if (less == 1) "" else "s" }) else try add(x, &text, "notes", .{});
            }
            // With the notes as they were, what a tracker wrote on them can still differ.
            if (more == 0 and less == 0 and !(alike(old.cells, new.cells) and alike(old.conditions, new.conditions) and alike(old.touches, new.touches))) try add(x, &text, "note settings", .{});
            if (old.meter != new.meter or old.swing != new.swing) try add(x, &text, "meter", .{});
            if (!alike(old.expression, new.expression)) try add(x, &text, "per-note expression", .{});
            if (!alike(old.wheels, new.wheels)) try add(x, &text, "wheels", .{});
        }
        if (old.steps != new.steps) try add(x, &text, "length {d} → {d}", .{ @as(f64, @floatFromInt(old.steps)) / 16, @as(f64, @floatFromInt(new.steps)) / 16 });
        if (!alike(old.knobs, new.knobs)) try add(x, &text, "automation", .{});
        if (!std.mem.eql(u8, old.name, new.name)) try add(x, &text, "name", .{});
        return if (text.items.len > 0) text.items else null;
    }
    /// How many notes of `new` are not in `old`.
    fn lacks(x: *Work, old: []const [5]u32, new: []const [5]u32) !usize {
        var there: std.AutoHashMapUnmanaged([5]u32, void) = .empty;
        for (old) |n| try there.put(x.a, n, {});
        var many: usize = 0;
        for (new) |n| many += @intFromBool(!there.contains(n));
        return many;
    }

    /// Everything that stands on a track, or on the master.
    fn devices(x: *Work, number: ?u8, owner: u32) !void {
        const name = if (number == null) "Master" else for (x.new.tracks) |*t| {
            if (t.module == owner) break try x.titleOf(x.new, t);
        } else "";
        const went = x.alone(try x.wholeOf(x.old, columnOf(x.old, owner)));
        const came = x.alone(try x.wholeOf(x.new, columnOf(x.new, owner)));
        if (went) |w| try x.gone(number, name, w.name);
        for (x.old.modules) |*e| if (x.home(x.old, e) == owner and !x.both.contains(e.id) and !isPart(went, e.id)) try x.gone(number, name, nameOf(e));
        if (came) |w| try x.arrived(number, name, w.name);
        for (x.new.modules) |*e| if (x.home(x.new, e) == owner and !isPart(came, e.id)) {
            const old = if (x.both.contains(e.id)) x.before.get(e.id).? else {
                try x.arrived(number, name, nameOf(e));
                continue;
            };
            if (x.home(x.old, old) != owner) try x.line(number, name, "{s} came here from another track", .{nameOf(e)});
            try x.device(number, name, old, e);
        };
    }
    fn gone(x: *Work, number: ?u8, name: []const u8, what: []const u8) !void {
        try x.line(number, name, "{s}: gone", .{what});
        try x.went.append(x.a, what);
    }
    fn arrived(x: *Work, number: ?u8, name: []const u8, what: []const u8) !void {
        try x.line(number, name, "{s}: new", .{what});
        // A track without a name of its own is called after its instrument.
        try x.came.append(x.a, if (std.mem.eql(u8, what, name)) what else try x.print("{s} on {s}", .{ what, name }));
    }
    /// Whose module it is: that of a track, or nobody's.
    fn home(_: *const Work, f: *const File, e: *const Entry) u32 {
        for (f.tracks) |*t| if (e.id == t.module or e.id == t.channel or e.track == t.module) return t.module;
        return 0;
    }
    fn device(x: *Work, number: ?u8, name: []const u8, old: *const Entry, new: *const Entry) !void {
        const me = nameOf(new);
        if (old.off != new.off) try x.line(number, name, "{s}: {s}", .{ me, if (new.off) "switched off" else "switched on" });
        if (!std.mem.eql(u8, old.skin, new.skin)) try x.line(number, name, "{s}: {s}", .{ me, if (new.skin.len > 0) try x.print("wears {s}", .{new.skin}) else "looks like the rest" });
        if (old.settings.len != new.settings.len and std.mem.eql(u8, new.kind, "channel")) {
            try x.settings(number, name, me, new.kind, try x.channelSettings(old), try x.channelSettings(new));
        } else try x.settings(number, name, me, new.kind, old.settings, new.settings);
        if (try x.sampled(old.sample, new.sample)) try x.within(number, name, me, "another sound");
        if (old.wave16 != null or new.wave16 != null) {
            const before = old.wave16 orelse [2]?File.Wave{ null, null };
            const after = new.wave16 orelse [2]?File.Wave{ null, null };
            for (before, after, 0..) |p, q, i| {
                if (p == null and q == null) continue;
                if (p != null and q != null and p.?.norm == q.?.norm and std.mem.eql(u8, p.?.name, q.?.name) and
                    std.mem.eql(u8, try Project.digest(x.a, p.?.wav), try Project.digest(x.a, q.?.wav))) continue;
                try x.within(number, name, me, if (i == 0) "wavetable A changed" else "wavetable B changed");
            }
        }
        for (new.pads) |*p| {
            var buf: [32]u8 = undefined;
            const pad = try x.a.dupe(u8, std.fmt.bufPrint(&buf, "Pad {d}", .{p.pad + 1}) catch "Pad");
            const was = for (old.pads) |*o| {
                if (o.pad == p.pad) break o;
            } else {
                try x.within(number, name, pad, "new");
                continue;
            };
            if (!std.mem.eql(u8, was.kind, p.kind)) {
                try x.within(number, name, pad, "another drum");
                continue;
            }
            try x.settings(number, name, pad, p.kind, was.settings, p.settings);
            if (try x.sampled(was.sample, p.sample)) try x.within(number, name, pad, "another sound");
        }
        for (old.pads) |*o| for (new.pads) |*p| {
            if (o.pad == p.pad) break;
        } else try x.line(number, name, "Pad {d}: gone", .{o.pad + 1});
        if (!std.mem.eql(u8, old.device, new.device)) try x.within(number, name, me, "another MIDI device");
        if (!alike(old.courier, new.courier)) try x.within(number, name, me, "MIDI assignments changed");
        // Where its boxes stand is nothing that anybody hears.
        if (old.protein != null and new.protein != null and !Module.Protein.sameProgram(old.protein.?, new.protein.?)) try x.within(number, name, me, "built differently");
        const p = old.plugin orelse return;
        const q = new.plugin orelse return;
        if (!alike(p.knobs, q.knobs)) try x.within(number, name, me, "other knobs");
        if (!alike(p.taps, q.taps) or !alike(p.ins, q.ins) or !alike(p.outs, q.outs)) try x.within(number, name, me, "other jacks");
        if (!std.mem.eql(u8, p.state, q.state) and !std.mem.eql(u8, try Project.digest(x.a, p.state), try Project.digest(x.a, q.state))) try x.within(number, name, me, "changed inside");
    }
    /// Channel files omit default desk, vintage EQ and extended send settings.
    /// Restore each missing tail before comparing versions.
    fn channelSettings(x: *Work, entry: *const Entry) ![]const File.Setting {
        const len = entry.settings.len;
        if (len >= Module.Strip.params.len) return entry.settings;
        const known = @max(len, Module.Strip.desk_start);
        const extra = Module.Strip.params[known..];
        const expanded = try x.a.alloc(File.Setting, entry.settings.len + extra.len);
        @memcpy(expanded[0..entry.settings.len], entry.settings);
        for (expanded[entry.settings.len..], extra) |*v, p| v.* = .{ .name = p.name, .value = p.initial };
        return expanded;
    }
    fn within(x: *Work, number: ?u8, name: []const u8, what: []const u8, how: []const u8) !void {
        try x.line(number, name, "{s}: {s}", .{ what, how });
        x.inside = true;
    }
    fn sampled(x: *Work, old: ?File.Sample, new: ?File.Sample) !bool {
        if (old == null and new == null) return false;
        const p = old orelse return true;
        const q = new orelse return true;
        if (p.rate != q.rate or p.samples != q.samples or p.zones.len != q.zones.len) return true;
        for (p.zones, q.zones) |*a, *b| {
            if (!std.mem.eql(u8, a.name, b.name) or a.low != b.low or a.high != b.high or a.soft != b.soft or a.loud != b.loud or a.root != b.root or a.rate != b.rate) return true;
            if (a.from != b.from or a.to != b.to or a.gain != b.gain or a.pan != b.pan or a.fixed != b.fixed or a.layer != b.layer or a.same != b.same or !std.meta.eql(a.loop, b.loop)) return true;
            if (!std.mem.eql(u8, try Project.digest(x.a, a.pcm), try Project.digest(x.a, b.pcm)) or !std.mem.eql(u8, try Project.digest(x.a, a.right), try Project.digest(x.a, b.right))) return true;
        }
        return !std.mem.eql(u8, try Project.digest(x.a, p.data), try Project.digest(x.a, q.data)) or !std.mem.eql(u8, try Project.digest(x.a, p.right), try Project.digest(x.a, q.right));
    }
    /// The knobs that point elsewhere. Those that only one version knows came with
    /// the program.
    fn settings(x: *Work, number: ?u8, name: []const u8, me: []const u8, kind: []const u8, old: []const File.Setting, new: []const File.Setting) !void {
        var text: std.ArrayList(u8) = .empty;
        var many: usize = 0;
        for (new) |*p| for (old) |*q| if (std.mem.eql(u8, p.name, q.name)) {
            if (p.value == q.value or hidden(kind, p.name)) break;
            many += 1;
            if (many > 3) break;
            var room: [2][24]u8 = undefined;
            // Those of a drum rack have the number of their pad behind them.
            const pad = if (std.mem.eql(u8, kind, @tagName(.drums))) std.mem.findScalar(u8, p.name, ' ') else null;
            const what = if (pad) |i| try x.print("pad {s} {s}", .{ p.name[i + 1 ..], p.name[0..i] }) else p.name;
            try text.print(x.a, "{s}{s} {s} → {s}", .{ if (many > 1) ", " else "", what, valueOf(kind, q, &room[0]), valueOf(kind, p, &room[1]) });
            x.knob = try x.print("{s} {s}", .{ me, what });
            break;
        };
        if (many == 0) return;
        if (many > 3) try text.print(x.a, " and {d} more", .{many - 3});
        x.knobs += many;
        try x.line(number, name, "{s}: {s}", .{ me, text.items });
    }

    /// Bar and beat, as in the ruler.
    fn bar(x: *Work, at: i64) ![]const u8 {
        const tick = std.math.clamp(at, 0, Session.Timeline.longest);
        const b = x.meters.at(tick);
        const beat = b.beat(tick);
        return if (beat == 0) x.print("{d}", .{b.number + 1}) else x.print("{d}.{d}", .{ b.number + 1, beat + 1 });
    }
    fn tempoAt(all: []const File.Turn, at: i64) ?File.Turn {
        for (all) |t| if (t.at == at) return t;
        return null;
    }
    /// The loop, the marks, cables, controls and the export.
    fn rest(x: *Work) !void {
        const was = x.old.timeline orelse File.Road{ .loop = .{ 0, 4 * Track.bar } };
        const now = x.new.timeline orelse File.Road{ .loop = .{ 0, 4 * Track.bar } };
        if (!alike(was.loop, now.loop) or was.looping != now.looping or was.punch != now.punch) try x.line(null, "", "The loop of the timeline", .{});
        if (!alike(was.automation, now.automation)) try x.line(null, "", "Changed song automation ({d} lanes, previously {d})", .{ now.automation.len, was.automation.len });
        if (!alike(was.meters, now.meters)) {
            try x.tail.append(x.a, "meter changes");
            const prior = meterMap(x.old);
            for (x.meters.items()) |p| {
                if (prior.has(p.at) and prior.at(p.at).meter == p.meter) continue;
                const m = Session.Timeline.Meter.choices[p.meter];
                try x.line(null, "", "Bar {s} changes to {d}/{d}", .{ try x.bar(p.at), m.beats, m.unit });
            }
            for (prior.items()) |p| if (!x.meters.has(p.at)) try x.line(null, "", "Removed the meter change at tick {d}", .{p.at});
        }
        for (now.tempos) |t| {
            const old = tempoAt(was.tempos, t.at);
            if (old != null and alike(old.?, t)) continue;
            if (t.ramp) {
                try x.line(null, "", "Tempo ramps to {d} BPM at bar {s}", .{ t.bpm, try x.bar(t.at) });
            } else if (old == null) {
                try x.line(null, "", "From bar {s} on, the tempo is {d}", .{ try x.bar(t.at), t.bpm });
            } else if (old.?.ramp) {
                try x.line(null, "", "Tempo steps to {d} BPM at bar {s}", .{ t.bpm, try x.bar(t.at) });
            } else {
                try x.line(null, "", "From bar {s} on, the tempo is {d}, and not {d}", .{ try x.bar(t.at), t.bpm, old.?.bpm });
            }
        }
        for (was.tempos) |t| if (tempoAt(now.tempos, t.at) == null) {
            if (t.ramp) {
                try x.line(null, "", "Removed the tempo ramp to {d} BPM at bar {s}", .{ t.bpm, try x.bar(t.at) });
            } else try x.line(null, "", "At bar {s}, the tempo does not change any more", .{try x.bar(t.at)});
        };
        if (!alike(was.tempos, now.tempos)) try x.tail.append(x.a, "tempo changes");
        const chords = [2]usize{ if (x.old.harmony) |h| h.chords.len else 0, if (x.new.harmony) |h| h.chords.len else 0 };
        if (!alike(x.old.harmony, x.new.harmony)) {
            if (chords[0] != chords[1]) try x.line(null, "", "Chords: {d} → {d}", .{ chords[0], chords[1] }) else try x.line(null, "", "Other chords, or another key", .{});
            try x.tail.append(x.a, "chords");
        }
        if (!alike(x.old.tuning, x.new.tuning)) {
            const called = if (x.new.tuning) |t| if (t.name.len > 0) t.name else "Another pitch for A" else "Equal temperament";
            try x.line(null, "", "Tuning: {s}", .{called});
            try x.tail.append(x.a, "tuning");
        }
        if (!std.mem.eql(u8, x.old.lyrics, x.new.lyrics)) {
            const lines = [2]usize{ countLines(x.old.lyrics), countLines(x.new.lyrics) };
            if (lines[0] != lines[1]) try x.line(null, "", "Lyrics: {d} → {d} lines", .{ lines[0], lines[1] }) else try x.line(null, "", "Other lyrics", .{});
            try x.tail.append(x.a, "lyrics");
        }
        const before = if (was.set_list) |set| set.sections else &[_]File.Section{};
        const after = if (now.set_list) |set| set.sections else &[_]File.Section{};
        if (!alike(before, after)) {
            try x.tail.append(x.a, "set list");
            const changed = for (0..@min(before.len, after.len)) |i| {
                if (!alike(before[i], after[i])) break i;
            } else @min(before.len, after.len);
            if (before.len != after.len) {
                try x.line(null, "", "Set list changed from {d} to {d} sections", .{ before.len, after.len });
            } else if (before[changed].id != after[changed].id) {
                try x.line(null, "", "Set order changed from section {d}", .{changed + 1});
            } else {
                try x.line(null, "", "Changed section {d} in the set list", .{changed + 1});
            }
        }
        if (!alike(was.marks, now.marks)) {
            try x.line(null, "", "Marks: {d} → {d}", .{ was.marks.len, now.marks.len });
            try x.tail.append(x.a, "marks");
        }
        // Those of a device that came or went are no news.
        var more: usize = 0;
        var less: usize = 0;
        var muted: usize = 0;
        var unmuted: usize = 0;
        var depths: usize = 0;
        for (x.new.cables, 0..) |c, i| {
            if (!x.stays(c)) continue;
            const j = cableIndex(x.old.cables, c) orelse {
                more += 1;
                continue;
            };
            const prior = x.old.cable(j);
            const next = x.new.cable(i);
            muted += @intFromBool(!prior.muted and next.muted);
            unmuted += @intFromBool(prior.muted and !next.muted);
            depths += @intFromBool(prior.depth != next.depth);
        }
        for (x.old.cables) |c| less += @intFromBool(x.stays(c) and cableIndex(x.new.cables, c) == null);
        // Whatever was put between two others has cut one.
        if (x.came.items.len + x.went.items.len > 0) {
            more -|= x.went.items.len;
            less -|= x.came.items.len;
        }
        if (more + less > 0) try x.line(null, "", "Cables: {d} new, {d} gone", .{ more, less });
        if (muted > 0) try x.line(null, "", "{d} cable{s} muted", .{ muted, if (muted == 1) "" else "s" });
        if (unmuted > 0) try x.line(null, "", "{d} cable{s} unmuted", .{ unmuted, if (unmuted == 1) "" else "s" });
        if (depths > 0) try x.line(null, "", "CV depth changed on {d} cable{s}", .{ depths, if (depths == 1) "" else "s" });
        if (more + less + muted + unmuted + depths > 0) try x.tail.append(x.a, "cables");
        if (!alike(x.old.scene_settings, x.new.scene_settings)) {
            try x.line(null, "", "Scene settings changed", .{});
            try x.tail.append(x.a, "scene settings");
        }
        if (!alike(x.old.surface, x.new.surface)) {
            try x.line(null, "", "Performance controls changed", .{});
            try x.tail.append(x.a, "performance controls");
        }
        if (!alike(x.old.macros, x.new.macros)) {
            try x.line(null, "", "Macros: {d} → {d} links", .{ x.old.macros.len, x.new.macros.len });
            try x.tail.append(x.a, "macros");
        }
        var links: usize = 0;
        for (x.new.remote) |*p| for (x.old.remote) |*q| {
            if (alike(p.*, q.*)) break;
        } else {
            links += 1;
        };
        if (links > 0 or x.new.remote.len != x.old.remote.len) {
            try x.line(null, "", "MIDI map: {d} → {d} controls", .{ x.old.remote.len, x.new.remote.len });
            try x.tail.append(x.a, "MIDI map");
        }
        if (!alike(x.old.@"export", x.new.@"export") or !std.mem.eql(u8, x.old.export_name, x.new.export_name)) {
            try x.line(null, "", "The choices for the export", .{});
            try x.tail.append(x.a, "export");
        }
    }
    fn stays(x: *const Work, c: [4]u32) bool {
        // A group is a way of its own.
        if (c[1] == 0 and x.regrouped.contains(c[0])) return false;
        return x.both.contains(c[0]) and x.both.contains(c[2]);
    }
    fn cableIndex(all: []const [4]u32, c: [4]u32) ?usize {
        for (all, 0..) |o, i| if (std.mem.eql(u32, &o, &c)) return i;
        return null;
    }
    fn sum(x: *Work) ![]const u8 {
        if (x.clips == 1) try x.say("{s}", .{x.clip}) else if (x.clips > 1) try x.say("{d} clips", .{x.clips});
        if (x.laid == 1) try x.say("timeline of {s}", .{x.line_of}) else if (x.laid > 1) try x.say("timeline of {d} tracks", .{x.laid});
        if (x.came.items.len == 1) try x.say("new {s}", .{x.came.items[0]}) else if (x.came.items.len > 1) try x.say("{d} new devices", .{x.came.items.len});
        if (x.went.items.len == 1) try x.say("{s} gone", .{x.went.items[0]}) else if (x.went.items.len > 1) try x.say("{d} devices gone", .{x.went.items.len});
        if (x.knobs == 1) try x.say("{s}", .{x.knob}) else if (x.knobs > 1) try x.say("{d} knobs", .{x.knobs});
        if (x.inside) try x.say("sounds inside devices", .{});
        if (x.names) try x.say("names", .{});
        if (x.regrouped.count() > 0) try x.say("groups", .{});
        try x.parts.appendSlice(x.a, x.tail.items);
        if (x.parts.items.len == 0) return if (x.lines.items.len > 0) "Small things" else nothing;
        const text = try std.mem.join(x.a, ", ", x.parts.items);
        text[0] = std.ascii.toUpper(text[0]);
        return text;
    }

    /// A patch that came as one piece, while all of its parts are there.
    const Whole = struct { item: Session.Item, name: []const u8, ids: []const u32 };
    fn wholeOf(x: *Work, f: *const File, on: ?*const File.Column) !?Whole {
        const t = on orelse return null;
        const item = Session.Item.from(t.made orelse return null) orelse return null;
        const parts = item.patch().?.parts;
        const ids = try x.a.alloc(u32, parts.len);
        for (parts, 0..) |p, i| ids[i] = for (f.modules) |*e| {
            if (e.track == t.module and Module.kindNamed(e.kind) == p.kind and std.mem.findScalar(u32, ids[0..i], e.id) == null) break e.id;
        } else return null;
        return .{ .item = item, .name = if (item == .ready) voice.about(item.ready).name else try x.print("{s} voice", .{voice.name(item.voice)}), .ids = ids };
    }
    /// The parts of one that is not in the other version at all are no news of
    /// their own.
    fn alone(x: *const Work, w: ?Whole) ?Whole {
        for ((w orelse return null).ids) |id| if (x.both.contains(id)) return null;
        return w;
    }
    fn isPart(w: ?Whole, id: u32) bool {
        return if (w) |y| std.mem.findScalar(u32, y.ids, id) != null else false;
    }

    /// What it says at the head of a track. That is not as exact as in the window,
    /// where the cables decide.
    fn titleOf(x: *Work, f: *const File, t: *const File.Column) ![]const u8 {
        if (t.name.len > 0) return t.name;
        const me = entryOf(f, t.module) orelse return "Track";
        if (t.group) return "Group";
        if (std.mem.eql(u8, me.kind, @tagName(.channel))) return x.print("{c} Return", .{'A' + @as(u8, @intCast(@min(t.send, 25)))});
        if (std.mem.eql(u8, me.kind, @tagName(.tape))) return "Audio";
        if (try x.wholeOf(f, t)) |w| if (w.item == .ready) return w.name;
        for (f.modules) |*e| if (e.track == t.module) {
            const kind = Module.kindNamed(e.kind) orelse continue;
            if (kind == .plugin) if (e.plugin) |*u| if (u.sort == .instrument) return u.name;
            if (Module.oscillates(kind) or Module.synthOf(kind) != null or kind == .drums or kind == .grain or kind == .mega_parsec or kind == .wave16 or kind == .cl1_morph or kind == .nimbus or kind == .sample_keys or kind == .sh101 or kind == .pigeon) return Module.describe(kind).name;
        };
        return "MIDI";
    }
};
fn entryOf(f: *const File, id: u32) ?*const Entry {
    for (f.modules) |*e| if (e.id == id) return e;
    return null;
}
fn columnOf(f: *const File, id: u32) ?*const File.Column {
    for (f.tracks) |*t| if (t.module == id) return t;
    return null;
}
fn clipAt(t: *const File.Column, scene: u32) ?*const File.Clip {
    for (t.clips) |*c| if (c.scene == scene) return c;
    return null;
}
fn numberOf(t: *const File.Column) u8 {
    return @intCast(t.number % Session.max_strips);
}
fn nameOf(e: *const Entry) []const u8 {
    if (e.plugin) |*u| return u.name;
    if (e.protein) |text| return Proteins.library.nameOf(text);
    return if (Module.kindNamed(e.kind)) |kind| Module.describe(kind).name else e.kind;
}
fn paramOf(kind: []const u8, name: []const u8) ?*const Module.Param {
    const k = Module.kindNamed(kind) orelse return null;
    for (Module.describe(k).params) |*p| if (std.mem.eql(u8, p.name, name)) return p;
    return null;
}
/// Others follow from it, so nobody has turned it.
fn hidden(kind: []const u8, name: []const u8) bool {
    return if (paramOf(kind, name)) |p| p.hidden else false;
}
fn valueOf(kind: []const u8, x: *const File.Setting, buf: *[24]u8) []const u8 {
    if (paramOf(kind, x.name)) |p| {
        if (p.labels) |all| if (x.value >= 0 and x.value < all.len) return all[@intCast(x.value)];
        if (p.digits > 0) return std.fmt.bufPrint(buf, "{d:.[1]}", .{ @as(f64, @floatFromInt(x.value)) / std.math.pow(f64, 10, @floatFromInt(p.digits)), @as(usize, p.digits) }) catch "";
    }
    return std.fmt.bufPrint(buf, "{d}", .{x.value}) catch "";
}
fn sameSource(a: ?File.From, b: ?File.From) bool {
    if (a == null and b == null) return true;
    return alike(a orelse File.From{ .always = false }, b orelse File.From{ .always = false });
}
fn blocksOf(t: *const File.Column) []const File.Block {
    return if (t.line) |*l| l.blocks else &.{};
}
fn blockClip(t: *const File.Column, b: *const File.Block) ?*const File.Clip {
    const all = (t.line orelse return null).clips;
    return if (b.clip < all.len) &all[b.clip] else null;
}
/// The same all the way down.
fn alike(a: anytype, b: @TypeOf(a)) bool {
    const T = @TypeOf(a);
    switch (@typeInfo(T)) {
        .pointer => |p| {
            comptime std.debug.assert(p.size == .slice);
            if (a.len != b.len) return false;
            for (a, b) |x, y| if (!alike(x, y)) return false;
            return true;
        },
        .optional => {
            if (a == null and b == null) return true;
            return alike(a orelse return false, b orelse return false);
        },
        .@"struct" => |s| {
            inline for (s.field_names) |f| if (!alike(@field(a, f), @field(b, f))) return false;
            return true;
        },
        .array => {
            for (a, b) |x, y| if (!alike(x, y)) return false;
            return true;
        },
        else => return a == b,
    }
}
/// Lines with something on them.
fn countLines(text: []const u8) usize {
    var it = std.mem.splitScalar(u8, text, '\n');
    var n: usize = 0;
    while (it.next()) |x| n += @intFromBool(std.mem.trim(u8, x, " \r\t").len > 0);
    return n;
}
