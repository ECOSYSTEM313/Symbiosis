//! Tracks and devices on their way into another song, or out of an earlier version of
//! the same one. They travel as text, in the way of a project file, so any song can be
//! asked for one of its tracks without being opened.
const std = @import("std");
const Session = @import("session.zig");
const Skin = @import("ui/theme/skin.zig");
const Project = @import("project.zig");
const Module = @import("../rack/module.zig");
const voice = @import("voice.zig");
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const File = Project.File;
const Bits = Session.Bits;
const bit = Session.bit;
const Allocator = std.mem.Allocator;

/// Tracks as text, one bit for each. A group brings its own along, and a frozen one what
/// is below it. The caller frees it.
pub fn write(alloc: Allocator, s: *const Session, which: Bits) ![]u8 {
    var all: Bits = 0;
    for (s.strips.items, 0..) |*x, i| if (which & bit(i) != 0) {
        if (x.sort() == .back) return error.NoCopy;
        for (i..if (x.group) Groups.end(s, i) else i + 1) |k| {
            all |= bit(k);
            if (Groups.below(s, k)) |o| all |= bit(o);
        }
    };
    if (all == 0) return error.NoCopy;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Project.gather(a, s, Timeline.place(s), all);
    // The returns only leave their names, and what kind of effects they have.
    var modules: std.ArrayList(File.Entry) = .empty;
    try modules.appendSlice(a, f.modules);
    var tracks: std.ArrayList(File.Column) = .empty;
    for (f.tracks, 0..) |t, i| {
        var x = t;
        if (isReturn(&t)) {
            for (s.places.items) |p| if (p.owner == t.module) try modules.append(a, .{ .id = p.id, .kind = @tagName(s.patch.find(p.id).?.kind), .row = p.row, .track = p.owner, .settings = &.{} });
            x.clips = &.{};
            x.line = null;
        } else if (all & bit(i) == 0) continue;
        try tracks.append(a, x);
    }
    f.modules = modules.items;
    f.tracks = tracks.items;
    f.open = .{ 0, 0 };
    f.mixes = &.{};
    f.remote = &.{};
    f.lyrics = "";
    f.harmony = null;
    f.tuning = null;
    return Project.textOf(alloc, a, &f, .whole);
}
fn isReturn(t: *const File.Column) bool {
    return t.module == t.channel and !t.group;
}

/// A track that a file has.
pub const Track = struct { name: []const u8, index: usize, sort: Session.Kind, clips: usize, blocks: usize };
fn parse(a: Allocator, text: []const u8) !File {
    const f = std.json.parseFromSliceLeaky(File, a, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else error.NotAProject;
    if (f.symbiosis > Project.version) return error.NewerVersion;
    try f.validateCables();
    var used: [Module.sends]bool = @splat(false);
    for (f.tracks) |*t| if (isReturn(t)) {
        if (t.send >= Module.sends or used[t.send]) return error.NotAProject;
        used[t.send] = true;
    };
    return f;
}
/// The tracks that somebody would see, without the returns. All of it belongs to the
/// arena `a`.
pub fn list(a: Allocator, text: []const u8) ![]const Track {
    var scrap = std.heap.ArenaAllocator.init(a);
    defer scrap.deinit();
    const f = try parse(scrap.allocator(), text);
    var all: std.ArrayList(Track) = .empty;
    for (f.tracks, 0..) |*t, i| {
        if (isReturn(t) or t.under != 0) continue;
        const kind = kindOf(&f, t.module) orelse return error.NotAProject;
        try all.append(a, .{ .name = try a.dupe(u8, nameOf(&f, t)), .index = i, .sort = if (t.group) .group else if (kind == .tape) .audio else .midi, .clips = t.clips.len, .blocks = if (t.line) |l| l.blocks.len else 0 });
    }
    return all.items;
}
fn kindOf(f: *const File, id: u32) ?Module.Kind {
    return for (f.modules) |*e| {
        if (e.id == id) break Module.kindNamed(e.kind);
    } else null;
}
/// What it is called, or what plays it.
fn nameOf(f: *const File, t: *const File.Column) []const u8 {
    if (t.name.len > 0) return t.name;
    if (t.group) return "Group";
    for (f.tracks) |*x| if (x.under == t.module) return nameOf(f, x);
    if (t.made) |made| if (Session.Item.from(made)) |x| if (x == .ready) return voice.about(x.ready).name;
    for (f.modules) |*e| if (e.track == t.module) {
        if (e.plugin) |*u| if (u.sort == .instrument) return u.name;
        const kind = Module.kindNamed(e.kind) orelse continue;
        if (kind != .plugin and (Module.oscillates(kind) or Module.instrument(kind))) return Module.describe(kind).name;
    };
    return if (kindOf(f, t.module) == .tape) "Audio" else "MIDI";
}

/// What has come: the first of the new tracks, and how many there are. Then how many
/// sends lead to a return that this song does not have, and how many clips have lost
/// their sound.
pub const Taken = struct { first: usize, many: usize, sends: usize = 0, silent: usize = 0 };
/// Puts tracks of another song behind those of this one: a single one by its place in
/// that file, or all of them. Its sends lead to the returns that are called the same, and
/// its sounds are looked for in these folders if they have moved. The tempo, the meters
/// and the chords of this song stay.
pub fn take(alloc: Allocator, s: *Session, text: []const u8, folders: []const []const u8, which: ?usize) !Taken {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const f = try parse(a, text);
    var some: std.ArrayList(*const File.Column) = .empty;
    if (which) |i| {
        if (i >= f.tracks.len) return error.Gone;
        const head = &f.tracks[i];
        if (isReturn(head)) return error.NoCopy;
        try some.append(a, head);
        if (head.group) for (f.tracks) |*t| if (t.into == head.module and t.under == 0) try some.append(a, t);
    } else for (f.tracks) |*t| if (!isReturn(t) and t.under == 0) try some.append(a, t);
    const seen = some.items.len;
    // Those that are frozen stay behind all others.
    for (f.tracks) |*t| if (t.under != 0) for (some.items[0..seen]) |x| if (x.module == t.under) try some.append(a, t);
    if (seen == 0) return error.NoCopy;
    var sends = SendMap.match(s, &f);
    const had = s.strips.items.len;
    const first = Groups.tracks(s);
    if (had + some.items.len > Session.max_strips) return error.TooManyTracks;
    const was = s.strip().module.id;
    errdefer {
        while (s.strips.items.len > had) s.removeStrip(first + s.strips.items.len - had - 1) catch break;
        for (s.strips.items, 0..) |*x, i| if (x.module.id == was) s.pick(i);
        s.prune();
    }
    var out = Taken{ .first = first, .many = seen };
    var ids: Project.Copies = .empty;
    for (some.items) |t| {
        const kind = kindOf(&f, t.module) orelse return error.NotAProject;
        const sort: Session.Kind = if (t.group) .group else switch (kind) {
            .track => .midi,
            .tape => .audio,
            else => return error.NotAProject,
        };
        if (kindOf(&f, t.channel) != .channel or t.group != (t.module == t.channel)) return error.NotAProject;
        const x = &s.strips.items[try s.addTrack(sort)];
        for ([_]u32{ t.module, t.channel }, [_]*Module{ x.module, x.channel }) |id, m| {
            if (ids.contains(id) and !t.group) return error.NotAProject;
            try ids.put(a, id, m);
        }
        // It keeps its own way out, unless that leads through a group that came along.
        if (sort == .audio) s.patch.disconnect(.{ .from = x.module.id, .output = 0, .to = x.channel.id, .input = 0 });
    }
    const above = Session.Bundle.top(s);
    for (some.items, first..) |t, i| try furnish(alloc, a, s, &f, t, i, above, &ids, &sends);
    // The skins of the other song, unless this one has them. Only what is worn gets saved.
    for (f.skins) |*x| if (Skin.heard(x)) |skin| {
        if (s.skinBy(skin.name.text()) == null) try s.keepSkin(&skin);
    } else |_| {};
    for (0..f.cables.len) |i| {
        var c = f.cable(i);
        const from = ids.get(c.from) orelse continue;
        const to = ids.get(c.to) orelse {
            // The destination creates its own master and return routes.
            // Carry their mute even when their module numbers have changed.
            if (c.muted and from.kind == .channel and c.input == 0) {
                if (c.output == 0 and kindOf(&f, c.to) != .tape) {
                    muteOutput(s, &ids, from.id, 0);
                } else if (c.output > 0 and c.output <= Module.sends) {
                    if (sends.to[c.output - 1]) |send| muteOutput(s, &ids, from.id, @intCast(1 + send));
                }
            }
            continue;
        };
        c.from = from.id;
        c.to = to.id;
        if (to.kind == .channel and c.input >= Module.cv_base) {
            const index = sends.setting(c.input - Module.cv_base) orelse {
                try sends.missing(a, to.id, c.input - Module.cv_base);
                continue;
            };
            c.input = @intCast(Module.cv_base + index);
        }
        if (from.kind == .channel and c.output > 0 and c.output <= Module.sends) {
            const send = sends.to[c.output - 1] orelse {
                try sends.missing(a, from.id, Module.Strip.sendIndex(c.output - 1));
                continue;
            };
            c.output = @intCast(send + 1);
        }
        if (from.kind == .channel and c.output == 0) {
            const all = try a.dupe(@import("../rack/patch.zig").Cable, s.patch.cables.items);
            for (all) |x| if (x.from == from.id and x.output == 0 and x.to != to.id and !isIn(&ids, x.to)) s.patch.disconnect(x);
        }
        s.patch.connectCable(c) catch |e| switch (e) {
            error.AlreadyConnected => if (f.cable_settings.len > 0) return error.NotAProject,
            error.OutOfMemory => return e,
            else => return error.NotAProject,
        };
    }
    try Project.takeReins(s, &ids, try sends.targets(a, &ids, File.Rein, f.macros));
    var shelf = Project.Shelf{ .alloc = alloc, .source = .{ .near = s, .folders = folders } };
    defer shelf.deinit();
    const source = shelf.source;
    var left: usize = Project.most_blocks;
    for (some.items, first..) |t, i| {
        const x = try Project.stripFrom(t, s.strips.items[i].module, s.strips.items[i].channel, &ids, f.keys);
        const y = &s.strips.items[i];
        inline for (.{ "name", "made", "keys", "source", "mode", "folded", "stem", "role", "roles", "leader" }) |field| @field(y, field) = @field(x, field);
        for (try sends.clips(a, &ids, t.clips)) |*c| {
            if (c.scene >= Session.scenes or y.clips[c.scene] != null) return error.NotAProject;
            y.clips[c.scene] = try Project.clipFrom(s, i, c, &ids, &shelf, null);
        }
        if (t.line) |l| {
            const line = File.Laid{ .clips = try sends.clips(a, &ids, l.clips), .blocks = l.blocks };
            try Project.takeLine(s, i, &line, &ids, &shelf, &source, &left);
        }
    }
    if (f.timeline) |*t| if (!Project.takeLanes(s, &ids, &s.time.lanes, try sends.targets(a, &ids, File.Lane, t.automation))) return error.TooManyCurves;
    try s.engine.publish(&s.patch);
    // Nothing can fail from here on.
    for (some.items, first..) |t, i| if (ids.get(t.under)) |m| {
        s.strips.items[i].under = m.id;
    };
    Groups.mend(s);
    s.chill();
    try s.engine.publish(&s.patch);
    Timeline.publishLanes(s);
    for (s.strips.items[first..][0..seen]) |*x| {
        for (x.clips) |c| if (c) |y| {
            out.silent += @intFromBool(lost(y));
        };
        for (x.line.items) |*b| out.silent += @intFromBool(lost(&b.leaf.slot));
    }
    s.pick(first);
    s.attend();
    s.balance();
    out.sends = sends.lost.count();
    return out;
}
fn muteOutput(s: *Session, ids: *const Project.Copies, channel: u32, output: u8) void {
    for (s.patch.cables.items) |*c| if (c.from == channel and c.output == output and c.input == 0 and !isIn(ids, c.to)) {
        c.muted = true;
    };
}
fn isIn(ids: *const Project.Copies, id: u32) bool {
    var it = ids.valueIterator();
    return while (it.next()) |m| {
        if (m.*.id == id) break true;
    } else false;
}
fn lost(c: *const Session.Slot) bool {
    if (c.body != .sound) return false;
    const comp = &c.body.sound.comp;
    return for (comp.takes[0..comp.count]) |*t| {
        if (t.sound) |y| if (y.frames.len == 0) break true;
    } else false;
}
/// The devices of a track, and where its knobs stand.
fn furnish(alloc: Allocator, a: Allocator, s: *Session, f: *const File, t: *const File.Column, i: usize, above: u32, ids: *Project.Copies, sends: *SendMap) !void {
    const x = s.strips.items[i];
    const rowOf = struct {
        fn at(y: *const Session, id: u32) u16 {
            return for (y.places.items) |p| {
                if (p.id == id) break p.row;
            } else 0;
        }
    }.at;
    const old = for (f.modules) |*e| {
        if (e.id == t.module) break e.row;
    } else 0;
    const new = rowOf(s, x.module.id);
    for (f.modules) |*entry| {
        if (entry.id == t.module or entry.id == t.channel) {
            const m = ids.get(entry.id).?;
            for (entry.settings) |v| {
                const index = m.settingIndex(v.name) orelse continue;
                if (m.kind != .channel) {
                    m.set(index, v.value);
                } else if (sends.setting(index)) |dest| {
                    m.set(dest, v.value);
                } else if (t.under == 0 and v.value > 0 and Module.Strip.sendSlot(index) != null) {
                    try sends.missing(a, m.id, index);
                }
            }
            m.off.store(entry.off and m.switches(), .monotonic);
            m.skin = .from(entry.skin);
            continue;
        }
        if (entry.track != t.module) continue;
        var e = entry.*;
        e.row = @min(Session.rows - 1, new +| (e.row -| old));
        const many = s.places.items.len;
        errdefer while (s.places.items.len > many) s.drop(s.places.items[s.places.items.len - 1].id);
        var numbers: Project.Numbers = .next;
        const m = try Project.build(alloc, s, &e, &numbers);
        if (s.fixed(m.id) or m.kind == .out or m.kind == .channel or m.kind == .track or m.kind == .tape) return error.NotAProject;
        s.places.items[many].owner = x.module.id;
        Session.Bundle.renumber(&s.places.items[many], above);
        try @import("hardware_stack.zig").bind(s, m, x.module, x.channel);
        if (try ids.fetchPut(a, e.id, m) != null) return error.NotAProject;
    }
}

/// A return can change letters between songs. Use one mapping for levels, taps,
/// automation, cables and macros. Reserve exact matches first so that several
/// unnamed returns with the same effects never collapse onto a single bus.
const SendMap = struct {
    to: [Module.sends]?usize = @splat(null),
    lost: std.AutoHashMapUnmanaged(u64, void) = .empty,

    fn match(s: *const Session, f: *const File) SendMap {
        var map = SendMap{};
        // A channel can wire a send straight to another track without a
        // return. Keep that output if neither song claims it for a return.
        for (&map.to, 0..) |*dest, slot| dest.* = slot;
        for (f.tracks) |*r| if (isReturn(r)) {
            map.to[r.send] = null;
        };
        for (s.strips.items) |*x| if (x.sort() == .back) {
            map.to[x.send] = null;
        };
        var used: [Module.sends]bool = @splat(false);
        for ([_]bool{ true, false }) |exact| for (f.tracks) |*r| {
            if (!isReturn(r) or map.to[r.send] != null) continue;
            for (s.strips.items) |*x| {
                if (x.sort() != .back or used[x.send] or (r.send == x.send) != exact) continue;
                if (!alike(s, f, r, x)) continue;
                map.to[r.send] = x.send;
                used[x.send] = true;
                break;
            }
        };
        return map;
    }
    fn alike(s: *const Session, f: *const File, r: *const File.Column, x: *const Session.Strip) bool {
        if (r.name.len > 0 or x.name.len > 0) return std.ascii.eqlIgnoreCase(r.name, x.name.text());
        var k: usize = 0;
        for (f.modules) |*e| {
            if (e.track != r.module or e.id == r.module) continue;
            while (k < s.places.items.len and (s.places.items[k].owner != x.module.id or s.places.items[k].id == x.module.id)) k += 1;
            if (k == s.places.items.len or Module.kindNamed(e.kind) != s.patch.find(s.places.items[k].id).?.kind) return false;
            k += 1;
        }
        for (s.places.items[k..]) |p| if (p.owner == x.module.id and p.id != x.module.id) return false;
        return true;
    }
    fn setting(map: *const SendMap, index: usize) ?usize {
        const Strip = Module.Strip;
        if (Strip.sendSlot(index)) |k| return Strip.sendIndex(map.to[k] orelse return null);
        if (Strip.tapSlot(index)) |k| return Strip.tapIndex(map.to[k] orelse return null);
        return index;
    }
    // A level, tap, cable and any number of lanes may all use the same bus.
    fn missing(map: *SendMap, a: Allocator, channel: u32, index: usize) !void {
        const slot = Module.Strip.sendSlot(index) orelse Module.Strip.tapSlot(index).?;
        try map.lost.put(a, (@as(u64, channel) << 8) | slot, {});
    }
    fn targets(map: *SendMap, a: Allocator, ids: *const Project.Copies, comptime T: type, all: []const T) ![]const T {
        var copy: ?[]T = null;
        for (all, 0..) |t, i| {
            const m = ids.get(t.module) orelse continue;
            if (m.kind != .channel) continue;
            const index = m.settingIndex(t.setting) orelse continue;
            const to = map.setting(index);
            if (to == index) continue;
            if (to == null) try map.missing(a, m.id, index);
            if (copy == null) copy = try a.dupe(T, all);
            // Unknown targets are skipped by the project reader.
            copy.?[i].setting = if (to) |n| m.about.params[n].name else "";
        }
        return copy orelse all;
    }
    fn clips(map: *SendMap, a: Allocator, ids: *const Project.Copies, all: []const File.Clip) ![]const File.Clip {
        var copy: ?[]File.Clip = null;
        for (all, 0..) |*clip, i| {
            const lanes = try map.targets(a, ids, File.Lane, clip.knobs);
            if (lanes.ptr == clip.knobs.ptr) continue;
            if (copy == null) copy = try a.dupe(File.Clip, all);
            copy.?[i].knobs = lanes;
        }
        return copy orelse all;
    }
};

/// A single device, with all that is in it.
const Device = struct { symbiosis_preset: u32, off: bool = false, device: File.Entry };
/// The caller frees the text.
pub fn writeDevice(alloc: Allocator, s: *const Session, id: u32) ![]u8 {
    const m = s.patch.find(id) orelse return error.Gone;
    if (s.fixed(id) or m.parent != 0) return error.NoCopy;
    const item: Session.Item = if (m.kind == .plugin) .{ .plugin = &(m.state.plugin.entry orelse return error.NoCopy) } else .{ .kind = m.kind };
    // Zones are nothing without what plays in them, and a part of a patch without the rest.
    if (item.role() == .part or m.kind == .zones) return error.NoDeviceCopy;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const place = for (s.places.items) |p| {
        if (p.id == id) break p;
    } else return error.Gone;
    var e = try Project.dressed(a, &try Project.entryOf(a, s, place), .whole);
    e.id = 0;
    e.row = 0;
    e.track = 0;
    e.layer = 0;
    e.bundle = null;
    return std.json.Stringify.valueAlloc(alloc, Device{ .symbiosis_preset = Project.presetVersion(m, &e), .off = m.off.load(.monotonic), .device = e }, .{});
}
/// Puts it on a track, behind another device of its sort or behind all of them. An
/// instrument takes the place of the one that was there.
pub fn takeDevice(alloc: Allocator, s: *Session, text: []const u8, i: usize, behind: ?u32) !*Module {
    const parsed = std.json.parseFromSlice(Device, alloc, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else error.NoPreset;
    defer parsed.deinit();
    if (parsed.value.symbiosis_preset > Project.preset_version) return error.NewerVersion;
    const e = &parsed.value.device;
    const kind = Module.kindNamed(e.kind) orelse return error.NewerVersion;
    // Loading publishes the new chain. Reject a bad assignment before touching its cables.
    if (kind == .courier) {
        const cfg = Project.controllerConfig(e) catch return error.NoPreset;
        Module.Courier.validate(cfg) catch return error.NoPreset;
    } else if (e.courier != null) return error.NoPreset;
    if (e.widget != null) _ = Project.widgetConfig(e) catch return error.NoPreset;
    const entry = if (e.plugin) |*u| u.entry() catch return error.NoPreset else null;
    const item: Session.Item = if (kind != .plugin) .{ .kind = kind } else .{ .plugin = if (entry) |*x| x else return error.NoPreset };
    var room: [Session.longest]u32 = undefined;
    const all = if (item.role() == .device) s.devices(i, &room) else s.chain(i, &room);
    const k = if (behind) |id| std.mem.findScalar(u32, all, id) else null;
    const new = try s.load(i, item, if (k != null and k.? + 1 < all.len) all[k.? + 1] else null);
    const id = new.id;
    errdefer s.removeModule(id) catch {};
    const m = s.patch.find(try Project.takePreset(alloc, s, id, text)).?;
    m.off.store(parsed.value.off and m.switches(), .monotonic);
    return m;
}
