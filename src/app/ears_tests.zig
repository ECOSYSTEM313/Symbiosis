//! Which device plays which track, and where that is kept.
const std = @import("std");
const midi = @import("midi");
const sig = @import("../rack/signal.zig");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Ears = Session.Ears;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

fn heard(s: *const Session, strip: usize, port: usize) u16 {
    return s.strips.items[strip].module.state.track.hears[port].load(.monotonic);
}
fn laneOf(s: *const Session, strip: usize) [2]u8 {
    const t = s.strips.items[strip].module.state.track;
    return .{ t.lane.load(.monotonic), t.tenth.load(.monotonic) };
}
/// Three tracks: the first plays everything, then a synth, then drums. The first
/// two inputs have a device.
fn band() !*Session {
    const s = try Session.create(alloc, 48000);
    errdefer s.destroy();
    try s.addStrip(.synth);
    try s.addStrip(.drums);
    s.ports[0] = .from("Keys");
    s.ports[1] = .from("Pads");
    s.show(.{ .strip = 0, .scene = 0 });
    return s;
}
test "routing cable mute releases MIDI capture on a background track" {
    const s = try band();
    defer s.destroy();
    const bird = try s.put(.starling, 0, 0);
    try Ears.plug(s, 1, bird);
    const cable = Ears.plugged(s, 1).?;
    try expect(Ears.own(s, 1));
    try s.setCable(cable, true, 100);
    try expect(!Ears.own(s, 1) and Ears.plugged(s, 1) == null);
    try s.setCable(cable, false, 100);
    try expect(Ears.own(s, 1));
}
test "a device plays the open track, unless another track has it" {
    const s = try band();
    defer s.destroy();
    for (0..3) |i| {
        s.show(.{ .strip = i, .scene = 0 });
        for (0..3) |k| for ([_]usize{ 0, 1, sig.computer }) |p| try equal(@as(u16, if (i == k) 0xffff else 0), heard(s, k, p));
        try equal(0, heard(s, i, 2));
    }
    // Drums have channel 10, where there are any.
    try equal([2]u8{ 0, 3 }, laneOf(s, 0));
    try equal([2]u8{ 0, 0 }, laneOf(s, 1));
    try equal([2]u8{ 3, 3 }, laneOf(s, 2));
    // The drum track takes the pads, and the synth two channels of its own.
    s.strips.items[2].source = .{ .from = .one, .device = .from("Pads") };
    s.strips.items[1].source = .{ .from = .all, .channel = 5 };
    s.show(.{ .strip = 0, .scene = 0 });
    try equal(0xffff & ~@as(u16, 1 << 4), heard(s, 0, 0));
    try equal(0, heard(s, 0, 1));
    try equal(0xffff, heard(s, 0, sig.computer));
    try equal(1 << 4, heard(s, 1, 0));
    try equal(1 << 4, heard(s, 1, 1));
    try equal(0, heard(s, 1, sig.computer));
    try equal(0, heard(s, 2, 0));
    try equal(0xffff, heard(s, 2, 1));
    try equal(0, heard(s, 2, sig.computer));
    // Open, it also hears what is left over.
    s.show(.{ .strip = 2, .scene = 0 });
    try equal(0xffff & ~@as(u16, 1 << 4), heard(s, 2, 0));
    try equal(0xffff, heard(s, 2, 1));
    try equal(0, heard(s, 0, 0));
    // One channel, but only while it is open.
    s.strips.items[0].source = .{ .channel = 2 };
    s.show(.{ .strip = 0, .scene = 0 });
    try equal(2, heard(s, 0, 0));
    try equal(0, heard(s, 0, 1));
    s.show(.{ .strip = 1, .scene = 0 });
    try equal(0, heard(s, 0, 0));
    // The pads are unplugged. The track waits for them.
    s.ports[1] = .{};
    s.arm();
    try equal(0, heard(s, 2, 1));
    try expect(!Ears.there(s, &s.strips.items[2].source) and Ears.there(s, &s.strips.items[0].source));
    // Now they are in another place.
    s.ports[7] = .from("Pads");
    s.arm();
    try equal(0xffff, heard(s, 2, 7));
}
test "the list of devices goes round, and one that is gone can be left" {
    const s = try band();
    defer s.destroy();
    const x = &s.strips.items[0].source;
    try equal(4, Ears.count(s));
    for ([_][]const u8{ "All devices", "Keys", "Pads", "When open" }) |name| {
        try Ears.next(s, 0, 1);
        try same(name, Ears.name(x));
    }
    try Ears.next(s, 0, -1);
    try same("Pads", Ears.name(x));
    Ears.setChannel(s, 0, 16);
    try equal(1 << 15, heard(s, 0, 1));
    try Ears.next(s, 0, -1);
    try expect(x.channel == 16 and std.mem.eql(u8, "Keys", Ears.name(x)));
    Ears.setChannel(s, 0, 17);
    try equal(0, x.channel);
    Ears.setChannel(s, 0, -1);
    try equal(16, x.channel);
    x.device = .from("Gone");
    try Ears.next(s, 0, 1);
    try same("Keys", Ears.name(x));
    x.device = .from("Gone");
    try Ears.next(s, 0, -1);
    try same("All devices", Ears.name(x));
}
test "a project keeps the device of each track, a copy has the same, and it can be taken back" {
    const s = try band();
    defer s.destroy();
    try s.history.mark(s);
    s.strips.items[1].source = .{ .from = .one, .device = .from("Käse \"2\""), .channel = 3 };
    s.strips.items[0].source = .{ .channel = 7 };
    try s.history.mark(s);
    s.strips.items[2].source = .{ .from = .all };
    s.strips.items[1].keys = 2;
    s.arm();
    try s.history.mark(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    for (s.strips.items, t.strips.items) |*a, *b| try expect(a.source.same(&b.source) and a.keys == b.keys);
    try Project.copyTrack(alloc, s, 1);
    try expect(s.strips.items[3].source.same(&s.strips.items[1].source) and s.strips.items[3].keys == 2);
    // The copy, then the third track, then the others.
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try expect(try s.history.undo(s));
    try expect(s.strips.items[2].source.from == .open and s.strips.items[1].source.channel == 3);
    try expect(try s.history.undo(s));
    try expect(s.strips.items[1].source.same(&.{}) and s.strips.items[0].source.same(&.{}));
    try expect(try s.history.redo(s));
    try same("Käse \"2\"", s.strips.items[1].source.device.text());
    // Which lane the keys play is no gesture of its own.
    try equal(2, s.strips.items[1].keys);
}
test "a file from before has one lane for all, and nonsense does no harm" {
    const s = try band();
    defer s.destroy();
    s.show(.{ .strip = 0, .scene = 0 });
    s.pickLane(2);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const old = try std.mem.replaceOwned(u8, alloc, text, "\"keys\":2,\"from\"", "\"was\":2,\"from\"");
    defer alloc.free(old);
    const t = try Project.read(alloc, 48000, old);
    defer t.destroy();
    try equal(2, t.strips.items[0].keys);
    const odd = try std.mem.replaceOwned(u8, alloc, text, "\"from\":null", "\"from\":{\"device\":\"\\u0000\",\"channel\":4000}");
    defer alloc.free(odd);
    const u = try Project.read(alloc, 48000, odd);
    defer u.destroy();
    try equal(16, u.strips.items[0].source.channel);
    try equal(0, u.strips.items[0].source.device.len);
}
/// Plays some buffers, and files what was recorded.
fn run(s: *Session, ticks: f64) void {
    var buf: [256]Pair = undefined;
    const from = s.engine.where() orelse 0;
    while ((s.engine.where() orelse 0) < from + ticks) {
        s.engine.render(&buf);
        _ = s.collect();
    }
}
fn press(s: *Session, port: u8, channel: u4, on: bool, pitch: u7) void {
    _ = s.engine.inbox.push(.{ .time = 0, .port = port, .channel = channel, .on = on, .pitch = pitch, .velocity = 100 });
}
test "while recording, a track with its own device gets a clip as soon as it plays" {
    const s = try band();
    defer s.destroy();
    s.stop(0);
    for ([_]usize{ 1, 2 }, [_][]const u8{ "Keys", "Pads" }) |i, name| s.strips.items[i].source = .{ .from = .one, .device = .from(name) };
    s.show(.{ .strip = 0, .scene = 2 });
    try s.record();
    run(s, 1000);
    try expect(s.strips.items[1].launched == null and s.strips.items[2].launched == null);
    // Both play at once, and the computer plays the open track.
    press(s, 1, 9, true, 38);
    press(s, 0, 0, true, 60);
    press(s, sig.computer, 0, true, 72);
    run(s, 300);
    press(s, 1, 9, false, 38);
    press(s, 0, 0, false, 60);
    press(s, sig.computer, 0, false, 72);
    run(s, 100);
    for ([_]u7{ 72, 60, 38 }, [_]u2{ 0, 0, 3 }, 0..) |pitch, lane, i| {
        const x = &s.strips.items[i];
        try equal(2, x.launched);
        const n = x.clips[2].?.body.notes.clip.notes();
        // The clip of the open track began with the song.
        try expect(n.len == 1 and n[0].pitch == pitch and n[0].lane == lane and n[0].start == 960);
        try equal(16, x.clips[2].?.steps());
    }
    try equal(Session.Spot{ .strip = 0, .scene = 2 }, s.open);
    // The next bar begins with all three clips, and more goes into the same.
    run(s, 4000 - 1400);
    press(s, 1, 9, true, 40);
    run(s, 200);
    press(s, 1, 9, false, 40);
    run(s, 100);
    try equal(2, s.strips.items[2].clips[2].?.body.notes.clip.count);
    // Not while nothing is recorded.
    try s.record();
    press(s, 1, 9, true, 41);
    run(s, 200);
    press(s, 1, 9, false, 41);
    run(s, 100);
    try equal(2, s.strips.items[2].clips[2].?.body.notes.clip.count);
}
test "a note a little before its clip is recorded at the beginning, and others are not" {
    const s = try band();
    defer s.destroy();
    s.stop(0);
    s.engine.playing.store(true, .release);
    run(s, 2000);
    s.show(.{ .strip = 0, .scene = 1 });
    try s.record();
    const c = &s.at(s.open).?.body.notes.clip;
    press(s, sig.computer, 0, true, 50);
    run(s, 200);
    press(s, sig.computer, 0, false, 50);
    run(s, 3840 - 2200 - 60);
    try equal(0, c.count);
    press(s, sig.computer, 0, true, 52);
    run(s, 30);
    press(s, sig.computer, 0, false, 52);
    run(s, 300);
    try equal(1, c.count);
    try expect(c.notes()[0].pitch == 52 and c.notes()[0].start == 0);
}
