const std = @import("std");
const Session = @import("session.zig");
const Ready = @import("voice.zig").Ready;
const sig = @import("../rack/signal.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const rate = 24000;

fn keyboard() !*Session {
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    s.out = try s.put(.out, 0, 0);
    _ = try s.addTrack(.midi);
    return s;
}

fn key(s: *Session, pitch: u7, strength: u7) !void {
    try expect(s.engine.inbox.push(.{ .time = 0, .on = strength != 0, .pitch = pitch, .velocity = strength }));
}

fn energy(samples: []const sig.Pair) !f32 {
    var sum: f32 = 0;
    for (samples) |p| {
        try expect(@reduce(.Max, @abs(p)) < 1);
        sum += @reduce(.Add, p * p);
    }
    return sum;
}

test "keyboard patches let Slide M3 slide on overlap and restart on a fresh strike" {
    const s = try keyboard();
    defer s.destroy();
    const first = try s.load(0, .{ .ready = .slide_m3 }, null);
    const cards = &first.state.voices;
    const out = try alloc.alloc(sig.Pair, rate / 4);
    defer alloc.free(out);
    try key(s, 45, 98);
    s.engine.render(out);
    try expect(try energy(out) > 0.1);
    try std.testing.expectEqual(1, cards.slots);
    const start = cards.list[0].pitch;

    try key(s, 57, 100);
    s.engine.render(out[0..sig.block]);
    const pitch = cards.list[0].pitch;
    try expect(pitch > start and pitch < start + 1);
    for (first.out[1].cv.data[0]) |gate| try std.testing.expectEqual(1, gate);
    s.engine.render(out);
    try std.testing.expectApproxEqAbs(start + 1, cards.list[0].pitch, 0.001);

    try key(s, 57, 0);
    try key(s, 45, 0);
    s.engine.render(out);
    try key(s, 45, 98);
    s.engine.render(out[0..sig.block]);
    try std.testing.expectEqual(start, cards.list[0].pitch);
    try std.testing.expectEqual(1, first.out[1].cv.data[0][sig.block - 1]);
}

test "keyboard patches give Drift V8 stereo width on one key and eight independent voices" {
    const s = try keyboard();
    defer s.destroy();
    const first = try s.load(0, .{ .ready = .drift_v8 }, null);
    const out = try alloc.alloc(sig.Pair, rate / 3);
    defer alloc.free(out);
    const pitches = [_]u7{ 57, 48, 52, 55, 60, 64, 67, 71 };
    try key(s, pitches[0], 100);
    s.engine.render(out);
    const one = try energy(out);
    var side: f32 = 0;
    for (out) |p| side += (p[0] - p[1]) * (p[0] - p[1]);
    try expect(one > 0.1 and side > one * 0.01);
    for (pitches[1..]) |pitch| try key(s, pitch, 96);
    s.engine.render(out);
    try expect(try energy(out) > one);
    // The shared allocator also serves integrated 16-voice instruments.
    // Verify the exact active key set and that the unused cards stay idle.
    try std.testing.expectEqual(pitches.len, first.state.voices.slots);
    var held: [128]bool = @splat(false);
    for (first.state.voices.list, 0..) |card, i| {
        try expect((card.note != null) == (i < pitches.len));
        if (card.note) |id| held[id.pitch] = true;
    }
    for (pitches) |pitch| try expect(held[pitch]);
    for (pitches) |pitch| try key(s, pitch, 0);
    s.engine.render(out);
    for (first.state.voices.list) |card| try expect(card.note == null);
}

fn strike(preset: Ready, velocity: u7, wheel: bool, out: []sig.Pair) !void {
    const s = try keyboard();
    defer s.destroy();
    _ = try s.load(0, .{ .ready = preset }, null);
    if (wheel) try expect(s.engine.inbox.push(.{ .time = 0, .move = .{ .number = 1, .value = 1 } }));
    try key(s, 48, velocity);
    s.engine.render(out);
}

test "keyboard patches respond to velocity and the modulation wheel" {
    const normal = try alloc.alloc(sig.Pair, rate / 5);
    defer alloc.free(normal);
    const changed = try alloc.alloc(sig.Pair, rate / 5);
    defer alloc.free(changed);
    for ([_]Ready{ .slide_m3, .drift_v8 }) |preset| {
        errdefer std.debug.print("{t}\n", .{preset});
        try strike(preset, 110, false, normal);
        const loud = try energy(normal);
        try strike(preset, 36, false, changed);
        const quiet = try energy(changed);
        try expect(quiet > 0 and loud > 1.2 * quiet);
        try strike(preset, 110, true, changed);
        var difference: f32 = 0;
        for (normal, changed) |a, b| difference += @reduce(.Add, (b - a) * (b - a));
        try expect(difference > 0.01 * loud);
    }
}
