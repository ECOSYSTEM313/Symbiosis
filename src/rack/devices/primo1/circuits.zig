//! Normalized PAiA-style circuits. One audio unit corresponds to 10 V.
const std = @import("std");
const limit = std.math.clamp;
const ln2 = std.math.ln2;
pub const Osc = struct {
    p: f64 = 0,
    // Integrated ramp from the valley to the firing voltage, then RC reset
    // to half that voltage. Integrate across wrap even for sub-sample resets.
    fn area(p: f64, q: f64) f64 {
        if (p <= q) return p * p / q - p;
        const d = p - q;
        return 4 * (1 - q) / ln2 * (1 - @exp(-ln2 * d / (1 - q))) - 3 * d;
    }
    pub fn tick(o: *Osc, fs: f64, hz: f64, temp: f64, ohms: f64, width: f64, trim: bool) [3]f64 {
        const td = ohms * 100e-9 * ln2;
        const vp = 0.65 * 10 + 0.65 - 0.002 * (temp - 25);
        const tc = @max(1e-6, 1 / hz - if (trim) td else 0) * vp / 7.15;
        const q = tc / (tc + td);
        const dt = @min(0.42, 1 / (fs * (tc + td)));
        const a = o.p;
        const wrap = @floor(a + dt);
        o.p = a + dt - wrap;
        const mean = area(1, q);
        const saw = (area(o.p, q) - area(a, q) + wrap * mean) / dt - mean;
        const pulse = 2 * ((@min(o.p, width) - @min(a, width) + wrap * width) / dt - width);
        return .{ saw, pulse, 1 - 4 * @abs(a + dt * 0.5 - 0.5) };
    }
};

pub const Filter = struct {
    z1: f64 = 0,
    z2: f64 = 0,
    amp: f64 = 0,
    pub fn tick(f: *Filter, fs: f64, input: f64, hz: f64, q: f64, wear: f64) [3]f64 {
        // Matched pole avoids an unstable Euler update at audio rates.
        const pole = 1e6 / (1 + 30 * wear);
        const dv = 50000 / (fs * (1 + 7 * wear));
        f.amp += limit((1 - @exp(-std.math.tau * pole / fs)) * (input - f.amp), -dv, dv);
        const u = std.math.tanh(f.amp);
        const g = @tan(std.math.pi * hz / fs);
        const k = 1 / q + wear * hz / pole;
        const bp = (f.z1 + g * (u - f.z2)) / (1 + g * (g + k));
        const lp = f.z2 + g * bp;
        f.z1 = limit(2 * bp - f.z1, -1.2, 1.2);
        f.z2 = limit(2 * lp - f.z2, -1.2, 1.2);
        return .{ lp, bp, u - k * bp - lp };
    }
};
pub const Envelope = struct {
    gate: bool = false,
    rising: bool = false,
    v: f64 = 0,
    pub fn tick(e: *Envelope, fs: f64, gate: bool, a: f64, d: f64, s: f64, r: f64) f64 {
        if (gate and !e.gate) e.rising = true;
        e.gate = gate;
        if (!gate) e.rising = false;
        const target: f64 = if (e.rising) 1.1 else if (gate) s else 0;
        const rate: f64 = if (e.rising) @log(11.0) / a else if (gate) 5 / d else 7 / r;
        e.v += (target - e.v) * (1 - @exp(-1000 * rate / fs));
        if (e.v >= 1) {
            e.v = 1;
            e.rising = false;
        }
        if (!gate and e.v < 1e-7) e.v = 0;
        return e.v;
    }
};
test "Primo1 integrated discharge cancels DC and compensates reset duration" {
    var osc: Osc = .{};
    var sum: f64 = 0;
    var cycles: usize = 0;
    for (0..48001) |_| {
        const p = osc.p;
        const w = osc.tick(48000, 1000, 25, 160, 0.31, true);
        if (osc.p < p) cycles += 1;
        sum += w[0];
    }
    try std.testing.expect(cycles == 1000 and @abs(sum) < 1.1);
    var warm: Osc = .{};
    var raw: Osc = .{};
    _ = warm.tick(48000, 1000, 55, 160, 0.5, true);
    _ = raw.tick(48000, 1000, 25, 160, 0.5, false);
    try std.testing.expect(warm.p > 1.0 / 48.0 and raw.p < 1.0 / 48.0);
}
test "Primo1 resonant sweep and RC release remain bounded" {
    var f: Filter = .{};
    var e: Envelope = .{};
    for (0..48000) |i| {
        const y = e.tick(48000, i < 12000, 30, 200, 0.7, 350);
        for (f.tick(48000, y, if (i % 2 == 0) 20 else 19000, 12, 0.9)) |v| try std.testing.expect(@abs(v) < 6);
        if (i == 11000) try std.testing.expect(y > 0.69);
    }
    try std.testing.expect(e.v < 1e-5);
}

pub fn drive(x: f64, amount: f64) f64 {
    return x + amount * (std.math.tanh(x * (1 + amount * 2)) - x);
}
test "Primo1 VCA has an exact linear path at zero drive" {
    try std.testing.expectEqual(@as(f64, 0.8), drive(0.8, 0));
    try std.testing.expect(drive(2, 1) < 1);
}
