//! Shared controls for the vintage time effects. All delays below use host frames.
const std = @import("std");
const d = @import("../dsp.zig");
pub fn pole(hz: f32, rate: f32) f32 {
    return 1 - @exp(-std.math.tau * @min(hz, 0.4 * rate) / rate);
}
pub const Glide = struct {
    current: f32 = 0,
    target: f32 = 0,
    coeff: f32 = 1,
    pub fn tune(self: *Glide, target: f32, rate: f32) void {
        if (self.coeff == 1) self.current = target;
        self.target = target;
        self.coeff = pole(14, rate);
    }
    pub fn next(self: *Glide) f32 {
        self.current += (self.target - self.current) * self.coeff;
        return self.current;
    }
};
pub const Low = struct {
    state: d.Pair = @splat(0),
    pub fn run(s: *Low, input: d.Pair, amount: f32) d.Pair {
        s.state += (input - s.state) * d.both(amount);
        return s.state;
    }
};
pub fn wrap(p: f32) f32 {
    return p - @floor(p);
}
pub fn stereoTap(l: *const d.Line, left: f32, right: f32) d.Pair {
    return .{ l.read(left)[0], l.read(right)[1] };
}
