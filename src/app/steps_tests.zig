//! Tests of the undo history as a list: every step says what it was, and all of them can
//! be reached at once.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Greeting = @import("greeting.zig");
const Compare = @import("compare.zig");
const Tape = @import("../rack/module.zig").Tape;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn step(s: *Session, want: []const u8) !void {
    const before = s.history.states.items.len;
    try s.history.mark(s);
    try equal(before + 1, s.history.states.items.len);
    try std.testing.expectEqualStrings(want, s.history.states.items[s.history.now].word);
}
test "every step of the undo history says what somebody did" {
    const s = try Greeting.empty(alloc, 48000);
    defer s.destroy();
    try s.history.mark(s);
    const h = &s.history;
    const i = try s.addTrack(.midi);
    s.strips.items[i].name = .from("Bass");
    try step(s, "New track Bass");
    const m = try s.load(i, .{ .kind = .sh101 }, null);
    var buf: [120]u8 = undefined;
    try step(s, try std.fmt.bufPrint(&buf, "New {s} on Bass", .{m.title()}));
    m.set(1, if (m.get(1) == m.about.params[1].min) m.about.params[1].max else m.about.params[1].min);
    try step(s, try std.fmt.bufPrint(&buf, "{s} of {s} on Bass", .{ m.about.params[1].name, m.title() }));
    m.off.store(true, .monotonic);
    try step(s, try std.fmt.bufPrint(&buf, "Switched off {s} on Bass", .{m.title()}));
    s.strips.items[i].channel.set(0, 33);
    try step(s, try std.fmt.bufPrint(&buf, "{s} of Bass", .{s.strips.items[i].channel.about.params[0].name}));
    const spot = Session.Spot{ .strip = i, .scene = 2 };
    try s.newClip(spot);
    try step(s, "New clip 3 of Bass");
    s.commit();
    const c = &s.at(spot).?.body.notes.clip;
    const had = c.count;
    _ = c.add(.{ .lane = 0, .start = 0, .length = 240, .pitch = 40, .velocity = 90 });
    _ = c.add(.{ .lane = 0, .start = 480, .length = 240, .pitch = 43, .velocity = 90 });
    c.version +%= 1;
    try equal(had + 2, c.count);
    try step(s, "2 new notes in clip 3 of Bass");
    s.at(spot).?.name = .from("Verse");
    try step(s, "Name of clip 3 of Bass");
    try s.moveClip(spot, .{ .strip = i, .scene = 5 });
    try step(s, "Moved a clip to 6 of Bass");
    s.remove(.{ .strip = i, .scene = 5 });
    try step(s, "Removed clip 6 of Bass");
    s.engine.tempo.store(97, .monotonic);
    try step(s, "Tempo 97.00");
    try s.lyrics.text.appendSlice(alloc, "la");
    try step(s, "Lyrics");
    s.strips.items[i].name = .from("Low");
    try step(s, "Name of Low");
    // Two things at once: the first one counts.
    s.strips.items[i].name = .from("Bass");
    s.engine.tempo.store(98, .monotonic);
    try step(s, "Name of Bass, and 1 more");
    try s.removeStrip(i);
    try step(s, "Removed Bass");
    // All of them can be reached at once, in any order, and are what they were.
    const n = h.states.items.len;
    const sums = try alloc.alloc(u64, n);
    defer alloc.free(sums);
    sums[n - 1] = try Project.essence(alloc, s);
    for (1..n) |k| {
        try expect(try h.undo(s));
        sums[n - 1 - k] = try Project.essence(alloc, s);
    }
    var random = std.Random.DefaultPrng.init(4);
    for (0..60) |_| {
        const to = random.random().uintLessThan(usize, n);
        const was = h.now;
        try equal(to != was, try h.leap(s, to));
        try equal(to, h.now);
        try equal(sums[to], try Project.essence(alloc, s));
        s.commit();
    }
    try expect(!try h.leap(s, n));
    // Something new ends the way forward, also from the middle.
    _ = try h.leap(s, 3);
    s.engine.tempo.store(140, .monotonic);
    try expect(!try h.leap(s, 8));
    try equal(5, h.states.items.len);
    try equal(140, s.engine.tempo.load(.monotonic));
}
