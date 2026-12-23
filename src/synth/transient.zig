//! Spectre-Filter's transient stage: a fast and a slow follower, and what lies
//! between them turns the level up or down.
const std = @import("std");
const math = @import("math.zig");
const Transient = @This();
pub const Setup = struct {
    fast: [2]f32,
    slow: [2]f32,
    pub fn init(rate: f32) Setup {
        return .{ .fast = .{ reach(rate, 0.35), reach(rate, 18) }, .slow = .{ reach(rate, 24), reach(rate, 260) } };
    }
    fn reach(rate: f32, ms: f32) f32 {
        return @exp(-std.math.tau / @max(1, ms * 0.001 * rate));
    }
};
fast: f32 = 0,
slow: f32 = 0,
/// From -1 in a fading sound to 1 at a hit.
contrast: f32 = 0,

pub fn tick(t: *Transient, s: *const Setup, x: math.Pair, amount: f32) math.Pair {
    const level = @min(8, (@abs(x[0]) + @abs(x[1])) * 0.5);
    follow(&t.fast, s.fast, level);
    follow(&t.slow, s.slow, level);
    t.contrast = std.math.clamp((t.fast - t.slow) / (t.slow + 0.035), -1, 1);
    const gain = std.math.pow(f32, 10, t.contrast * amount * 12 / 20);
    return x * @as(math.Pair, @splat(gain));
}
fn follow(v: *f32, k: [2]f32, x: f32) void {
    const c = if (x > v.*) k[0] else k[1];
    v.* = c * v.* + (1 - c) * x;
}
