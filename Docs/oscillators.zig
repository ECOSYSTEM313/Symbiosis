const std = @import("std");
pub const Family = enum { discrete_ramp, juno_dco, acid_ramp, triangle_core };
pub const Output = struct { saw: f64, pulse: f64, triangle: f64, sub: f64 };
pub const Oscillator = struct {
    family: Family = .discrete_ramp,
    phase: f64 = 0,
    divider: u2 = 0,
    timer_hz: f64 = 8_000_000,
    curvature: f64 = 0,
    pub fn process(self: *Oscillator, hz: f64, pw: f64, dt: f64) Output {
        const f = @max(hz, 0.001);
        const actual = if (self.family == .juno_dco) self.timer_hz / @max(1, @round(self.timer_hz / f)) else f;
        const d = @min(actual * dt, 0.45);
        const p = self.phase;
        const w = std.math.clamp(pw, 0.01, 0.99);
        const ramp = p + self.curvature * p * (1-p);
        const threshold = if (self.family == .acid_ramp) std.math.clamp(w + 0.03, 0.01, 0.99) else w;
        const sp = (@as(f64, @floatFromInt(self.divider & 1)) + p) / 2;
        const out = Output{ .saw = 2*ramp-1-blep(p,d), .pulse = square(p,threshold,d), .triangle = 1-4*@abs(p-0.5), .sub = square(sp,0.5,d/2) };
        self.phase += d;
        if (self.phase >= 1) { self.phase -= 1; self.divider +%= 1; }
        return out;
    }
};
fn blep(p: f64, d: f64) f64 {
    if (p < d) { const x = p/d; return 2*x-x*x-1; }
    if (p > 1-d) { const x = (p-1)/d; return x*x+2*x+1; }
    return 0;
}
fn square(p: f64, w: f64, d: f64) f64 { return (if (p<w) @as(f64,1) else -1)+blep(p,d)-blep(@mod(p-w,1),d); }
test "oscillator families remain finite" {
    for (std.enums.values(Family)) |family| {
        var o = Oscillator{ .family = family };
        for (0..48000) |_| { const v = o.process(440,0.5,1.0/192000); try std.testing.expect(std.math.isFinite(v.saw)); }
    }
}
