//! Monitoring belongs to the interface. None of these controls are copied
//! into a bounce or a project, and a missing cue never falls back to the mains.
const std = @import("std");
const sig = @import("signal.zig");
const Glide = @import("module.zig").Glide;
const Atomic = std.atomic.Value;
const Room = @This();
pub const off = 255;
pairs: [2]Atomic(u8) = @splat(.init(off)),
talk: Atomic(bool) = .init(false),
mic: Atomic(u8) = .init(0),
mono: Atomic(bool) = .init(false),
dim: Atomic(bool) = .init(false),
mute: Atomic(bool) = .init(false),
level: Atomic(i32) = .init(0),
// Audio thread only.
volume: Glide = .{},
fold: Glide = .{},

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
