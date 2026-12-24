const std = @import("std");
pub const Oscillator = struct {
    phase: f64 = 0,
    divider: u2 = 0,
    capacitance: f64 = 1e-9,
    excursion: f64 = 5,
    pitch_scale: f64 = 1,
    pitch_offset: f64 = 0,
    pub const Mode = enum { octave, two_octaves, narrow };
    pub const Output = struct { saw: f64, pulse: f64, sub: f64, triangle: f64 };
    fn blep(t: f64, d: f64) f64 {
        if (t < d) { const x = t/d; return x+x-x*x-1; }
        if (t > 1-d) { const x = (t-1)/d; return x*x+x+x+1; }
        return 0;
    }
    pub fn process(self: *Oscillator, cv: f64, width: f64, dt: f64, mode: Mode) Output {
        const f = 440 * @exp2(cv*self.pitch_scale+self.pitch_offset);
        const d = std.math.clamp(f*dt, 1e-12, 0.45);
        const p = self.phase;
        const w = std.math.clamp(width, 0.01, 0.99);
        const saw = 2*p-1-blep(p,d);
        const pulse = (if (p<w) @as(f64,1) else -1)+blep(p,d)-blep(@mod(p-w,1),d);
        const period: f64 = if (mode == .octave) 2 else 4;
        const count: f64 = @floatFromInt(self.divider);
        const sp = @mod(count+p,period)/period;
        const sw: f64 = if (mode == .narrow) 0.25 else 0.5;
        const sub = (if (sp<sw) @as(f64,1) else -1)+blep(sp,d/period)-blep(@mod(sp-sw,1),d/period);
        self.phase += d;
        if (self.phase >= 1) { self.phase -= 1; self.divider +%= 1; }
        return .{ .saw=saw, .pulse=pulse, .sub=sub, .triangle=1-4*@abs(p-0.5) };
    }
    pub fn timingCurrent(self: *const Oscillator, hz: f64) f64 { return 2*self.capacitance*self.excursion*hz; }
};
test "divider clocks once per cycle" {
    var o = Oscillator{};
    for (0..100) |_| { _ = o.process(0,0.5,1.0/44000,.octave); }
    try std.testing.expect(o.divider == 1 or o.phase > 0.999999);
}
