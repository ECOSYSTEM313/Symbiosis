//! Trigger voicings through the same track jacks as keyboards and clips.
const std = @import("std");
const sig = @import("signal.zig");
const Track = @import("track.zig");
const Module = @import("module.zig");
const Favorites = Track.Favorites;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn bank() Favorites {
    var f = Favorites{ .on = true };
    _ = f.pads[0].add(67, 40);
    _ = f.pads[0].add(60, 100);
    _ = f.pads[0].add(64, 80);
    _ = f.pads[1].add(64, 90);
    _ = f.pads[1].add(71, 110);
    return f;
}
fn play(m: *Module, running: bool, at: usize, live: []const sig.Live) []const sig.Note {
    m.state.track.process(m.out, &.{ .rate = 48000, .tempo = 120, .playing = running, .jump = running and at == 0, .position = @floatFromInt(at), .increment = 1, .frames = 64, .live = live });
    return m.out[Track.all].notes.slice();
}
fn key(port: u8, pitch: u7, on: bool) sig.Live {
    return .{ .frame = 3, .port = port, .channel = if (port == sig.computer) 0 else 9, .pitch = pitch, .velocity = if (on) 127 else 0, .on = on };
}
fn pitches(notes: []const sig.Note, lane: u2, on: bool, wanted: []const u7) !void {
    try equal(wanted.len, notes.len);
    for (notes, wanted) |n, pitch| {
        try equal(lane, n.lane);
        try equal(pitch, n.pitch);
        try equal(on, n.on);
    }
}
test "favorites sort captured notes, retain velocity, and reject invalid pads" {
    var f = bank();
    try expect(f.valid());
    const pad = &f.pads[0];
    try expect(!pad.add(60, 30));
    try expect(!pad.add(61, 0));
    try equal(50, pad.velocityAt(0, 64));
    try equal(40, pad.velocityAt(2, 127));
    pad.count = 17;
    try expect(!f.valid() and f.trigger(60, true) == null);
    pad.count = 3;
    pad.pitches[0] = 64;
    try expect(!f.valid());
}
test "favorites share common notes across MIDI pads and computer keys and release the original voicing after a change" {
    const m = try Module.create(alloc, .track, 1, 48000);
    defer m.release();
    const t = m.state.track;
    const f = bank();
    t.selectFavorites(8, &f);
    const first = play(m, false, 0, &.{key(sig.computer, 60, true)});
    try pitches(first, 2, true, &.{ 60, 64, 67 });
    try equal(80, first[1].velocity);
    try pitches(play(m, false, 0, &.{key(0, 37, true)}), 2, true, &.{71});
    t.selectFavorites(9, &.{});
    try pitches(play(m, false, 0, &.{key(sig.computer, 60, false)}), 2, false, &.{ 60, 67 });
    try pitches(play(m, false, 0, &.{key(0, 37, false)}), 2, false, &.{ 64, 71 });
    try equal(0, t.total);
    try equal(0, t.down);
}
test "favorites respect pedal, bypass keyboard trials and cables, and record notes instead of trigger keys" {
    const m = try Module.create(alloc, .track, 1, 48000);
    defer m.release();
    const t = m.state.track;
    var f = bank();
    f.lane = 1;
    t.selectFavorites(8, &f);
    t.lane.store(0, .monotonic);
    const pedal = sig.Live{ .port = 0, .frame = 1, .channel = 9, .move = .{ .number = 64, .value = 1 } };
    _ = play(m, false, 0, &.{ pedal, key(0, 36, true) });
    try equal(0, play(m, false, 0, &.{key(0, 36, false)}).len);
    var up = pedal;
    up.move.?.value = 0;
    try pitches(play(m, false, 0, &.{up}), 1, false, &.{ 60, 64, 67 });
    var trial = key(sig.computer, 60, true);
    trial.trial = true;
    try pitches(play(m, false, 0, &.{trial}), 0, true, &.{60});
    trial.on = false;
    _ = play(m, false, 0, &.{trial});
    t.tenth.store(0, .monotonic);
    try pitches(play(m, false, 0, &.{key(sig.cable, 60, true)}), 0, true, &.{60});
    _ = play(m, false, 0, &.{key(sig.cable, 60, false)});
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .id = 8, .sequencer = false, .favorites = f };
    t.selectFavorites(0, &.{});
    t.queued.store(c.id, .release);
    t.exchange.publish(c);
    t.recording.store(true, .release);
    _ = play(m, true, 0, &.{key(0, 36, true)});
    _ = play(m, true, 64, &.{key(0, 36, false)});
    for ([_]u7{ 60, 64, 67 }) |p| {
        const note = t.takes.pop().?.note;
        try equal(p, note.pitch);
        try equal(1, note.lane);
        try equal(64, note.end - note.start);
    }
    try equal(0, t.total);
}
test "favorites drum sequence plays only assigned hits of a silent drum lane and never remaps a pitched clip" {
    const m = try Module.create(alloc, .track, 1, 48000);
    defer m.release();
    const t = m.state.track;
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .id = 6, .silent = 0xf, .favorites = bank() };
    c.favorites.sequence = true;
    c.favorites.lane = 1;
    var hit = &c.pattern.cells[Track.drum_lane][0];
    hit.manual = true;
    hit.add(36, 127);
    hit.add(41, 80);
    t.queued.store(c.id, .release);
    t.exchange.publish(c);
    try pitches(play(m, true, 0, &.{}), 1, true, &.{ 60, 64, 67 });
    _ = play(m, false, 0, &.{});
    try equal(0, t.total);
    c.sequencer = false;
    try expect(c.add(.{ .lane = 0, .pitch = 60, .velocity = 90, .start = 0, .length = 80 }));
    try expect(c.add(.{ .lane = 3, .pitch = 37, .velocity = 127, .start = 8, .length = 80 }));
    t.exchange.publish(c);
    const phrase = play(m, true, 0, &.{});
    try pitches(phrase[0..1], 0, true, &.{60});
    try pitches(phrase[1..], 1, true, &.{ 64, 71 });
    try equal(3, play(m, true, 64, &.{}).len);
    try equal(0, t.total);
}
test "favorites saturation and same-frame releases leave no hanging notes" {
    const m = try Module.create(alloc, .track, 1, 48000);
    defer m.release();
    const t = m.state.track;
    var f = Favorites{ .on = true };
    var events: [16]sig.Live = undefined;
    for (&f.pads, 0..) |*pad, i| {
        for (0..16) |j| try expect(pad.add(@intCast(i * 16 + j), 127));
        events[i] = key(0, @intCast(36 + i), true);
        events[i + 8] = key(0, events[i].pitch, false);
    }
    t.selectFavorites(8, &f);
    const count = play(m, false, 0, &events).len;
    try expect(count >= 100);
    try equal(count, play(m, false, 0, &.{}).len);
    try equal(0, t.total);
    try equal(0, t.down);
}
