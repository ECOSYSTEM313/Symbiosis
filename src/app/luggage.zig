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
        if (e.id == id) break std.meta.stringToEnum(Module.Kind, e.kind);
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
        const kind = std.meta.stringToEnum(Module.Kind, e.kind) orelse continue;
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
    for (some.items, first..) |t, i| try furnish(alloc, a, s, &f, t, i, above, &ids, &out);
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
                } else if (c.output > 0) for (f.tracks) |*t| {
                    if (!isReturn(t) or t.send != c.output - 1) continue;
                    if (returnLike(s, &f, t)) |send| muteOutput(s, &ids, from.id, @intCast(1 + send));
                    break;
                };
            }
            continue;
        };
        c.from = from.id;
        c.to = to.id;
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
    try Project.takeReins(s, &ids, f.macros);
    var shelf = Project.Shelf{ .alloc = alloc, .source = .{ .near = s, .folders = folders } };
    defer shelf.deinit();
    const source = shelf.source;
    var left: usize = Project.most_blocks;
    for (some.items, first..) |t, i| {
        const x = try Project.stripFrom(t, s.strips.items[i].module, s.strips.items[i].channel, &ids, f.keys);
        const y = &s.strips.items[i];
        inline for (.{ "name", "made", "keys", "source", "mode", "folded", "stem", "role", "roles", "leader" }) |field| @field(y, field) = @field(x, field);
        for (t.clips) |*c| {
            if (c.scene >= Session.scenes or y.clips[c.scene] != null) return error.NotAProject;
            y.clips[c.scene] = try Project.clipFrom(s, i, c, &ids, &shelf, null);
        }
        if (t.line) |*l| try Project.takeLine(s, i, l, &ids, &shelf, &source, &left);
    }
    if (f.timeline) |*t| if (!Project.takeLanes(s, &ids, &s.time.lanes, t.automation)) return error.TooManyCurves;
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
fn furnish(alloc: Allocator, a: Allocator, s: *Session, f: *const File, t: *const File.Column, i: usize, above: u32, ids: *Project.Copies, out: *Taken) !void {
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
            for (entry.settings) |v| _ = m.setNamed(v.name, v.value);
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
    // Send A of that song may be send C of this one.
    var levels: [Module.sends]i32 = undefined;
    const Send = Module.first_send;
    for (&levels, 0..) |*v, n| {
        v.* = x.channel.get(Send + n);
        x.channel.set(Send + n, 0);
    }
    const taps = Module.Strip.pre;
    var pre: [Module.sends]i32 = undefined;
    for (&pre, 0..) |*v, n| {
        v.* = x.channel.get(taps + n);
        x.channel.set(taps + n, 0);
    }
    for (f.tracks) |*r| if (isReturn(r) and r.send < Module.sends and levels[r.send] > 0) {
        const to = returnLike(s, f, r) orelse {
            if (t.under == 0) out.sends += 1;
            continue;
        };
        if (x.channel.get(Send + to) >= levels[r.send]) continue;
        x.channel.set(Send + to, levels[r.send]);
        x.channel.set(taps + to, pre[r.send]);
    };
}
/// The send that leads to the same return in this song: to the one with this name, or
/// without a name to one with the same effects.
fn returnLike(s: *const Session, f: *const File, r: *const File.Column) ?usize {
    for (s.strips.items) |*x| if (x.sort() == .back) {
        if (r.name.len > 0 or x.name.len > 0) {
            if (std.ascii.eqlIgnoreCase(r.name, x.name.text())) return x.send;
            continue;
        }
        var k: usize = 0;
        const same = for (f.modules) |*e| {
            if (e.track != r.module or e.id == r.module) continue;
            while (k < s.places.items.len and (s.places.items[k].owner != x.module.id or s.places.items[k].id == x.module.id)) k += 1;
            if (k == s.places.items.len or !std.mem.eql(u8, e.kind, @tagName(s.patch.find(s.places.items[k].id).?.kind))) break false;
            k += 1;
        } else for (s.places.items[k..]) |p| {
            if (p.owner == x.module.id and p.id != x.module.id) break false;
        } else true;
        if (same) return x.send;
    };
    return null;
}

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
    const kind = std.meta.stringToEnum(Module.Kind, e.kind) orelse return error.NewerVersion;
    // Loading publishes the new chain. Reject a bad assignment before touching its cables.
    if (kind == .courier) {
        const cfg = Project.controllerConfig(e) catch return error.NoPreset;
        Module.Courier.validate(cfg) catch return error.NoPreset;
    } else if (e.courier != null) return error.NoPreset;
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
