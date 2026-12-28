//! The running order for one timeline. Repeats get their own identities so a
//! pedal can launch a particular reprise even after the order changes.
const std = @import("std");
const Label = @import("../rack/label.zig");
const Timeline = @import("timeline.zig");
const SetList = @This();

pub const most = 128;
/// A deleted backup must never resolve to an unrelated track after a reload.
pub const missing_backup = std.math.maxInt(u32);
pub const Transition = enum { through, loop, stop };
pub const Cue = struct {
    id: u32,
    at: i64,
    title: Label = .{},
    key: Label = .{},
    cue: Label = .{},
    count: u8 = 0,
    transition: Transition = .through,
    backup: u32 = 0,

    fn same(c: *const Cue, other: *const Cue) bool {
        return c.id == other.id and c.at == other.at and c.count == other.count and
            c.transition == other.transition and c.backup == other.backup and
            std.mem.eql(u8, c.title.text(), other.title.text()) and
            std.mem.eql(u8, c.key.text(), other.key.text()) and
            std.mem.eql(u8, c.cue.text(), other.cue.text());
    }
};

// The session owns the slots. Undo snapshots copy only the entries in use.
rows: [most]Cue = undefined,
len: usize = 0,
last: u32 = 0,

pub fn items(set: *SetList) []Cue {
    return set.rows[0..set.len];
}
pub fn all(set: *const SetList) []const Cue {
    return set.rows[0..set.len];
}
/// The entries that begin at a place, by where they are in the list.
pub const Rows = std.bit_set.StaticBitSet(most);
pub fn startingAt(set: *const SetList, tick: i64) Rows {
    var rows = Rows.empty;
    for (set.all(), 0..) |*entry, i| if (entry.at == tick) rows.set(i);
    return rows;
}
pub fn index(set: *const SetList, id: u32) ?usize {
    for (set.all(), 0..) |*entry, i| if (entry.id == id) return i;
    return null;
}
pub fn add(set: *SetList, at: i64, title: Label) !usize {
    if (at < 0 or at > Timeline.longest) return error.InvalidSection;
    if (set.len >= most or set.last == std.math.maxInt(u32)) return error.TooManySections;
    const i = set.len;
    set.last += 1;
    set.rows[i] = .{ .id = set.last, .at = at, .title = title };
    set.len += 1;
    return i;
}
pub fn move(set: *SetList, i: usize, to: usize) void {
    if (i == to or i >= set.len or to >= set.len) return;
    const row = set.rows[i];
    if (to > i) {
        @memmove(set.rows[i..to], set.rows[i + 1 .. to + 1]);
    } else {
        @memmove(set.rows[to + 1 .. i + 1], set.rows[to..i]);
    }
    set.rows[to] = row;
}
pub fn remove(set: *SetList, i: usize) void {
    if (i >= set.len) return;
    @memmove(set.rows[i .. set.len - 1], set.rows[i + 1 .. set.len]);
    set.len -= 1;
}
pub fn same(set: *const SetList, earlier: []const Cue) bool {
    if (set.len != earlier.len) return false;
    for (set.all(), earlier) |*c, *old| if (!c.same(old)) return false;
    return true;
}
/// Restoring an edit must not free an id that a controller already used.
pub fn restore(set: *SetList, earlier: []const Cue) void {
    set.len = earlier.len;
    @memcpy(set.items(), earlier);
    for (earlier) |*c| set.last = @max(set.last, c.id);
}

const testing = std.testing;
const alloc = testing.allocator;
const Session = @import("session.zig");
const Project = @import("project.zig");

test "set list repeats have independent identities, follow marks and survive undo and redo" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const set = &s.time.set;
    const bar = Timeline.bar;
    _ = try Timeline.mark(s, bar, .from("Verse"));
    _ = try Timeline.mark(s, bar * 2, .from("Break"));
    _ = try set.add(bar, .from("Verse"));
    _ = try set.add(bar * 2, .from("Break"));
    _ = try set.add(bar, .from("Repeat"));
    const repeat = set.all()[2].id;
    try testing.expect(repeat != set.all()[0].id);
    try s.history.mark(s);
    set.move(2, 0);
    try testing.expectEqual(0, set.index(repeat).?);
    set.items()[0].cue = .from("Watch the drummer");
    const moved = Timeline.moveMark(s, 0, 3 * bar);
    try testing.expectEqual(1, moved);
    try testing.expectEqual(3 * bar, set.all()[0].at);
    try testing.expectEqual(3 * bar, set.all()[1].at);
    try testing.expectEqual(2 * bar, set.all()[2].at);
    Timeline.unmark(s, moved);
    try testing.expectEqual(3 * bar, set.all()[0].at);
    try testing.expect(try s.history.undo(s));
    try testing.expectEqual(2, set.index(repeat).?);
    try testing.expectEqual(bar, set.all()[2].at);
    try testing.expectEqualStrings("", set.all()[2].cue.text());
    try testing.expect(try s.history.redo(s));
    try testing.expectEqual(0, set.index(repeat).?);
    try testing.expectEqualStrings("Watch the drummer", set.all()[0].cue.text());
    set.move(0, 2);
    set.remove(2);
    try testing.expectEqual(null, set.index(repeat));
    const i = try set.add(bar, .from("Final"));
    try testing.expect(set.all()[i].id > repeat);
    for (set.len..most) |_| _ = try set.add(0, .{});
    try testing.expectError(error.TooManySections, set.add(0, .{}));
}

test "set list and stage controls persist through native saves, offline copies and versions" {
    const Compare = @import("compare.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const audio = try s.addTrack(.audio);
    const backup = s.strips.items[audio].module.id;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const old = try Project.sketch(a, s);
    try testing.expect(std.mem.find(u8, old, "\"set_list\"") == null);
    const set = &s.time.set;
    _ = try set.add(960, .from("Entrée"));
    _ = try set.add(1440, .from("Turn"));
    const cue = &set.items()[0];
    cue.key = .from("Gm");
    cue.cue = .from("Lights out");
    cue.count = 2;
    cue.transition = .loop;
    cue.backup = backup;
    const id = cue.id;
    try s.remote.links.append(alloc, .{ .from = .{ .number = 20 }, .to = .{ .section = id } });
    try s.remote.links.append(alloc, .{ .from = .{ .number = 21 }, .to = .{ .show = .next } });
    set.move(0, 1);
    const discarded = try set.add(0, .{});
    const old_id = set.all()[discarded].id;
    set.remove(discarded);
    const saved = try Project.write(a, s);
    try testing.expect(std.mem.startsWith(u8, saved, "{\"symbiosis\":20,"));
    try testing.expect(std.mem.find(u8, saved, "\"cue\":\"Lights out\"") != null);
    const loaded = try Project.read(alloc, 48000, saved);
    defer loaded.destroy();
    const offline = try Project.fork(alloc, loaded, 44100);
    defer offline.destroy();
    for ([_]*Session{ loaded, offline }) |copy| {
        const list = &copy.time.set;
        try testing.expect(list.same(set.all()));
        try testing.expectEqual(1, list.index(id).?);
        try testing.expect(copy.remote.find(.{ .section = id }) != null);
        try testing.expect(copy.remote.find(.{ .show = .next }) != null);
        try testing.expectEqual(backup, list.all()[1].backup);
        const k = try list.add(0, .from("New"));
        try testing.expect(list.all()[k].id > old_id);
    }
    const before = try Compare.read(a, old);
    const after = try Compare.read(a, try Project.sketch(a, s));
    const report = try Compare.compare(a, &before, &after);
    try testing.expect(std.mem.find(u8, report.brief, "Set list") != null);
    try s.removeStrip(audio);
    const missing = try Project.read(alloc, 48000, try Project.write(a, s));
    defer missing.destroy();
    try testing.expectEqual(missing_backup, missing.time.set.all()[1].backup);
    try testing.expectEqual(try Project.essence(alloc, s), try Project.essence(alloc, missing));
}

test "set list rejects duplicate identifiers, impossible timing and damaged cue fields" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var f = try Project.gather(a, s, 0, null);
    f.symbiosis = 20;
    const overlong: [Label.room + 1]u8 = @splat('a');
    const bad = [_]Project.File.Section{
        .{ .id = 0, .at = 0 },
        .{ .id = 1, .at = 0 },
        .{ .id = 2, .at = -1 },
        .{ .id = 2, .at = Timeline.longest + 1 },
        .{ .id = 2, .at = 0, .count = Timeline.Click.most + 1 },
        .{ .id = 2, .at = 0, .cue = &overlong },
        .{ .id = 2, .at = 0, .title = "\x01" },
    };
    for (bad) |entry| {
        f.timeline.?.set_list = .{ .sections = &.{ .{ .id = 1, .at = 960 }, entry } };
        const bytes = try std.json.Stringify.valueAlloc(a, f, .{});
        try testing.expectError(error.NotAProject, Project.read(alloc, 48000, bytes));
    }
}

test "set list backup follows a renumbered audio track and missing sections lose their mappings" {
    // Older files can have outlying module ids. The loader assigns fresh
    // numbers but leaves section ids alone, even if the two happen to match.
    const tape = 1 << 30;
    const f = Project.File{
        .symbiosis = 20,
        .tempo = 120,
        .output = 92,
        .modules = &.{
            .{ .id = tape, .kind = "tape", .row = 0, .track = tape, .settings = &.{} },
            .{ .id = 91, .kind = "channel", .row = 0, .track = tape, .settings = &.{} },
            .{ .id = 92, .kind = "out", .row = 1, .settings = &.{} },
        },
        .cables = &.{ .{ tape, 0, 91, 0 }, .{ 91, 0, 92, 0 } },
        .tracks = &.{.{ .module = tape, .channel = 91, .number = 0, .clips = &.{} }},
        .timeline = .{ .loop = .{ 0, Timeline.bar }, .set_list = .{ .sections = &.{
            .{ .id = 91, .at = 0, .backup = tape },
            .{ .id = 92, .at = 960, .backup = 91 },
        } } },
        .remote = &.{
            .{ .kind = "control", .channel = 1, .number = 23, .to = "section", .index = 91 },
            .{ .kind = "control", .channel = 1, .number = 24, .to = "section", .index = 93 },
        },
    };
    const data = try std.json.Stringify.valueAlloc(alloc, f, .{});
    defer alloc.free(data);
    const s = try Project.read(alloc, 48000, data);
    defer s.destroy();
    try testing.expect(s.strips.items[0].module.id != tape);
    try testing.expectEqual(s.strips.items[0].module.id, s.time.set.all()[0].backup);
    try testing.expectEqual(missing_backup, s.time.set.all()[1].backup);
    try testing.expectEqual(1, s.remote.links.items.len);
    try testing.expect(s.remote.find(.{ .section = 91 }) != null);
    const before = try Project.essence(alloc, s);
    try s.history.mark(s);
    const added = try s.time.set.add(0, .from("Temporary"));
    const previous = s.time.set.all()[added].id;
    try testing.expect(try s.history.undo(s));
    try testing.expectEqual(before, try Project.essence(alloc, s));
    const current = try s.time.set.add(0, .from("Final"));
    try testing.expect(s.time.set.all()[current].id > previous);
}
