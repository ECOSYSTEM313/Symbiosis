//! Monitoring belongs to the interface. None of these controls are copied
//! into a bounce or a project, and a missing cue never falls back to the mains.
const std = @import("std");
const sig = @import("signal.zig");
const Glide = @import("module.zig").Glide;
const Atomic = std.atomic.Value;
const Room = @This();
pub const off = 255;
/// A finished record to compare the mix with. Whoever hands it over keeps it, and
/// may free it once `play` has put something else in its place.
pub const Deck = struct {
    frames: []const sig.Pair,
    rate: f32,
    /// What brings it to the loudness of the mix.
    gain: f32 = 1,
};
pairs: [2]Atomic(u8) = @splat(.init(off)),
talk: Atomic(bool) = .init(false),
mic: Atomic(u8) = .init(0),
mono: Atomic(bool) = .init(false),
dim: Atomic(bool) = .init(false),
mute: Atomic(bool) = .init(false),
level: Atomic(i32) = .init(0),
/// The record, and whether it is heard in place of the mix.
record: Atomic(?*const Deck) = .init(null),
other: Atomic(bool) = .init(false),
/// Whether the audio thread may be reading the record.
reading: Atomic(bool) = .init(false),
/// The frame to go to with the next block, or `nowhere`.
seek: Atomic(u64) = .init(nowhere),
/// The frame that is heard next.
head: Atomic(u64) = .init(0),
// Audio thread only.
volume: Glide = .{},
fold: Glide = .{},
blend: Glide = .{},
at: f64 = 0,
pub const nowhere = std.math.maxInt(u64);

/// Main thread. When this returns, nobody reads what was there before. The place in
/// the record stays, unless somebody seeks.
pub fn play(r: *Room, io: std.Io, record: ?*const Deck) void {
    r.record.store(record, .seq_cst);
    // A callback is a few milliseconds long.
    while (r.reading.load(.seq_cst)) io.sleep(.fromMilliseconds(1), .awake) catch std.atomic.spinLoopHint();
}
/// The record instead of the mix, at the main outputs. It begins again when it ends,
/// and goes on only while it is heard.
fn swap(r: *Room, rate: f32, left: usize, channels: usize, data: []f32) void {
    r.reading.store(true, .seq_cst);
    defer r.reading.store(false, .release);
    const record = r.record.load(.seq_cst) orelse {
        r.blend.value = 0;
        return;
    };
    if (record.frames.len == 0) return;
    const long: f64 = @floatFromInt(record.frames.len);
    const to = r.seek.swap(nowhere, .monotonic);
    if (to != nowhere) r.at = @floatFromInt(to);
    if (r.at >= long) r.at = 0;
    const step = @as(f64, record.rate) / rate;
    const on: f32 = if (r.other.load(.monotonic)) 1 else 0;
    if (r.blend.value < 0) r.blend.value = 0;
    var i = left;
    while (i < data.len) : (i += channels) {
        const b = r.blend.next(on, rate);
        if (b == 0) continue;
        const k: usize = @intFromFloat(r.at);
        const part: sig.Pair = @splat(@floatCast(r.at - @floor(r.at)));
        const near = record.frames[k];
        const far = record.frames[if (k + 1 < record.frames.len) k + 1 else 0];
        const x: [2]f32 = (near + (far - near) * part) * sig.both(record.gain);
        if (left + 1 == channels) {
            data[i] += (0.5 * (x[0] + x[1]) - data[i]) * b;
        } else for (data[i..][0..2], 0..) |*y, side| y.* += (x[side] - y.*) * b;
        r.at += step;
        if (r.at >= long) r.at -= long;
    }
    r.head.store(@intFromFloat(r.at), .monotonic);
}

pub fn destinations(r: *const Room, sides: *const sig.Sides) [2]u8 {
    return r.routes(sides.count, sides.main);
}
/// The operator can check the configured routes without reading or allocating
/// the audio thread's output buffers.
pub fn routes(r: *const Room, count: usize, main: usize) [2]u8 {
    var result: [2]u8 = @splat(off);
    for (&r.pairs, 0..) |*p, k| {
        const pair = p.load(.monotonic);
        if (pair < count and pair != main and pair != result[0]) result[k] = pair;
    }
    return result;
}
pub fn talkback(r: *const Room, ctx: *const sig.Context) void {
    if (!r.talk.load(.monotonic)) return;
    const input = ctx.input orelse return;
    const mic = r.mic.load(.monotonic);
    if (input.bare or mic >= input.count) return;
    const sides = ctx.sides orelse return;
    if (sides.at + ctx.frames > sides.frames) return;
    for (ctx.cues) |pair| if (sides.of(pair)) |bus| {
        for (bus[sides.at..][0..ctx.frames], input.data[mic][0..ctx.frames]) |*y, x| y.* += sig.both(0.5 * x);
    };
}
/// After direct outs, click and browser have joined the physical main pair.
pub fn listen(r: *Room, rate: f32, pair: usize, channels: usize, data: []f32) void {
    const left = 2 * pair;
    if (left >= channels) return;
    r.swap(rate, left, channels, data);
    const db = r.level.load(.monotonic) - @as(i32, if (r.dim.load(.monotonic)) 20 else 0);
    const gain = if (r.mute.load(.monotonic)) 0 else @import("fx").dsp.linear(@floatFromInt(db));
    const mono: f32 = if (r.mono.load(.monotonic)) 1 else 0;
    var i = left;
    while (i < data.len) : (i += channels) {
        const g = r.volume.next(gain, rate);
        const w = r.fold.next(mono, rate);
        if (left + 1 == channels) {
            data[i] *= g;
        } else {
            const mid = 0.5 * (data[i] + data[i + 1]);
            for (data[i..][0..2]) |*x| x.* = (x.* + (mid - x.*) * w) * g;
        }
    }
}

const testing = std.testing;
test "a record takes the place of the mix, and only there" {
    var sound: [64]sig.Pair = undefined;
    for (&sound, 0..) |*x, i| x.* = .{ 0.5, @as(f32, @floatFromInt(i % 2)) * 0.5 };
    const record = Deck{ .frames = &sound, .rate = 48000, .gain = 0.5 };
    var r = Room{};
    r.play(testing.io, &record);
    var data: [4 * 2000]f32 = @splat(0.125);
    r.listen(48000, 0, 4, &data);
    for (data) |x| try testing.expectEqual(0.125, x);
    try testing.expectEqual(0, r.head.load(.monotonic));
    r.other.store(true, .monotonic);
    r.listen(48000, 0, 4, &data);
    // It fades over, and the other pair stays as it was.
    try testing.expect(data[0] > 0.125 and data[0] < 0.25);
    try testing.expectApproxEqAbs(0.25, data[data.len - 4], 5e-3);
    try testing.expectEqual(0.125, data[data.len - 2]);
    try testing.expectEqual(2000 % 64, r.head.load(.monotonic));
    r.seek.store(10, .monotonic);
    r.listen(48000, 0, 4, data[0..16]);
    try testing.expectEqual(14, r.head.load(.monotonic));
    // At half the speed of the output, a frame of it lasts for two.
    r.play(testing.io, &.{ .frames = &sound, .rate = 24000 });
    r.seek.store(0, .monotonic);
    r.listen(48000, 0, 4, data[0..16]);
    try testing.expectEqual(2, r.head.load(.monotonic));
    r.play(testing.io, null);
    var quiet: [16]f32 = @splat(0.125);
    r.listen(48000, 0, 4, &quiet);
    for (quiet) |x| try testing.expectEqual(0.125, x);
}
