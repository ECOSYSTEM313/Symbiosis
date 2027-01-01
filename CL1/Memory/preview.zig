//! The preview fixes the Web Audio context at 48 kHz.
const std = @import("std");
const Engine = @import("memory");
var engine: Engine = undefined;
var arena: [3 * 2 * 48000 * 8]u8 align(16) = undefined;
var values: [15]f32 = undefined;
var samples: [2048]f32 = undefined;
var beat: f64 = 0;
export fn start() void {
    var f = std.heap.FixedBufferAllocator.init(&arena);
    engine = Engine.init(f.allocator(), 48000) catch unreachable;
    beat = 0;
}
export fn controls() [*]f32 {
    return &values;
}
export fn audio() [*]f32 {
    return &samples;
}
export fn cursor(i: usize) f32 {
    const l = &engine.lanes[i];
    if (l.length == 0) return -1;
    return @as(f32, @floatFromInt(l.pos)) / @as(f32, @floatFromInt(l.length));
}
export fn render(n: usize, bpm: f32) void {
    const step = @as(f64, bpm) / (60 * 48000);
    engine.begin(.{ .v = &values }, &.{ .rate = 48000, .tempo = bpm, .position = beat, .step = step, .playing = true, .frames = n });
    beat += step * @as(f64, @floatFromInt(n));
    for (0..n) |i| {
        const y = engine.tick(.{ samples[i], samples[i + 1024] }, @splat(0), 0);
        samples[i] = y[0];
        samples[i + 1024] = y[1];
    }
}
