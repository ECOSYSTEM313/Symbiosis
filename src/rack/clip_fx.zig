//! The effects that belong to one audio clip and move along with it: steps of
//! volume, one filter, and a tape that stops. They work on what the clip plays,
//! before the devices of its track.

const std = @import("std");
const sig = @import("signal.zig");

const Pair = sig.Pair;

/// A quarter note, in ticks.
const beat = 960;
/// How long one step of the chop is, and how long the tape takes to stop.
pub const chops = [_][]const u8{ "Off", "1/4", "1/8", "1/16", "1/32" };
const chop_ticks = [chops.len]f64{ 0, beat, beat / 2, beat / 4, beat / 8 };
pub const stops = [_][]const u8{ "Off", "1/8", "1/4", "1/2", "1 bar" };
const stop_ticks = [stops.len]f64{ 0, beat / 2, beat, beat * 2, beat * 4 };

/// What a clip asks for.
pub const Set = struct {
    chop: i32 = 0,
    stop: i32 = 0,
    /// Below nothing it takes away the highs, above it the lows.
    filter: i32 = 0,

    pub fn any(s: Set) bool {
        return s.chop != 0 or s.stop != 0 or s.filter != 0;
    }
};

pub const State = struct {
    /// What the clip has played, for the tape to lag behind in. A power of two.
    ring: []Pair = &.{},
    at: usize = 0,
    held: [2]Pair = @splat(@splat(0)),

    pub const room = 1 << 18;

    pub fn init(alloc: std.mem.Allocator) !State {
        const ring = try alloc.alloc(Pair, room);
        @memset(ring, @splat(0));
        return .{ .ring = ring };
    }
    pub fn deinit(s: *State, alloc: std.mem.Allocator) void {
        alloc.free(s.ring);
        s.ring = &.{};
    }

    /// One frame. `local` is how far the clip is in this time around and `long` its
    /// length, both in ticks, of which `step` go by in a frame.
    pub fn run(s: *State, set: Set, in: Pair, local: f64, long: f64, step: f64, rate: f32) Pair {
        var y = in;
        if (set.stop > 0 and s.ring.len > 0) y = s.drag(set, y, local, long, step);
        if (set.filter != 0) y = s.filtered(set.filter, y, rate);
        if (set.chop > 0 and local >= 0 and step > 0) {
            const whole = chop_ticks[@intCast(set.chop)];
            // Heard for the first half of each step, with edges of two milliseconds.
            const into = @mod(local, whole);
            const edge = step * rate * 0.002;
            const gain: f32 = @floatCast(std.math.clamp(@min(into, whole / 2 - into) / edge, 0, 1));
            y *= @as(Pair, @splat(gain));
        }
        return y;
    }

    fn drag(s: *State, set: Set, in: Pair, local: f64, long: f64, step: f64) Pair {
        const mask = s.ring.len - 1;
        s.ring[s.at & mask] = in;
        defer s.at +%= 1;
        const whole = @min(stop_ticks[@intCast(set.stop)], long);
        const into = whole - (long - local);
        if (into <= 0 or step <= 0) return in;
        // The speed goes evenly from one to nothing, and so the tape falls behind
        // by half the square of the way.
        const behind = @min(into * into / (2 * whole) / step, @as(f64, @floatFromInt(mask - 1)));
        const near: usize = @intFromFloat(behind);
        const rest: f32 = @floatCast(behind - @as(f64, @floatFromInt(near)));
        const a = s.ring[(s.at -% near) & mask];
        const b = s.ring[(s.at -% near -% 1) & mask];
        // What stands still is silent.
        const gain: f32 = @floatCast(std.math.clamp((1 - into / whole) * 8, 0, 1));
        return (a + (b - a) * @as(Pair, @splat(rest))) * @as(Pair, @splat(gain));
    }

    fn filtered(s: *State, amount: i32, in: Pair, rate: f32) Pair {
        const x = @as(f32, @floatFromInt(amount)) / 100;
        const hz = if (amount < 0) 100 * std.math.pow(f32, 200, 1 + x) else 20 * std.math.pow(f32, 400, x);
        const g = @tan(std.math.pi * @min(hz, rate * 0.45) / rate);
        const k: f32 = std.math.sqrt2;
        const a: Pair = @splat(1 / (1 + g * (g + k)));
        const gs: Pair = @splat(g);
        const v = in - s.held[1];
        const band = a * (s.held[0] + gs * v);
        const low = s.held[1] + gs * band;
        s.held[0] = band * @as(Pair, @splat(2)) - s.held[0];
        s.held[1] = low * @as(Pair, @splat(2)) - s.held[1];
        return if (amount < 0) low else in - @as(Pair, @splat(k)) * band - low;
    }
};

test "the chop silences every other half, the filter takes a side away and the tape stops" {
    var state = try State.init(std.testing.allocator);
    defer state.deinit(std.testing.allocator);
    const step = 960.0 * 2.0 / 48000.0;
    const one: Pair = @splat(1);
    try std.testing.expectEqual(1, state.run(.{ .chop = 2 }, one, 100, 3840, step, 48000)[0]);
    try std.testing.expectEqual(0, state.run(.{ .chop = 2 }, one, 300, 3840, step, 48000)[0]);
    // A steady level is all low: it passes one way and not the other.
    var y: Pair = one;
    for (0..48000) |_| y = state.run(.{ .filter = -50 }, one, 0, 3840, step, 48000);
    try std.testing.expectApproxEqAbs(1, y[0], 1e-3);
    for (0..48000) |_| y = state.run(.{ .filter = 50 }, one, 0, 3840, step, 48000);
    try std.testing.expectApproxEqAbs(0, y[0], 1e-3);
    // A rising ramp is read ever later while the tape stops, and ends in silence.
    var local: f64 = 0;
    var frame: f32 = 0;
    var halfway: f32 = 0;
    while (local < 3840) : (local += step) {
        y = state.run(.{ .stop = 3 }, @splat(frame), local, 3840, step, 48000);
        if (local < 1920) try std.testing.expectEqual(frame, y[0]);
        if (halfway == 0 and local >= 2880) halfway = frame - y[0];
        frame += 1;
    }
    try std.testing.expectApproxEqAbs(240.0 / step, halfway, 2);
    try std.testing.expect(@abs(y[0]) < frame * 0.01);
}
