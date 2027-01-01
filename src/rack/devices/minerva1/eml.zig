const std = @import("std");
const pi = std.math.pi;
const clamp = std.math.clamp;
const tanh = std.math.tanh;
fn mix(a: f64, b: f64, t: f64) f64 {
    return a + t * (b - a);
}
pub const Expo = struct {
    value: f64 = 0,
    pub fn tick(s: *Expo, fs: f64, base: f64, oct: f64, filter: bool) f64 {
        const tau: f64 = if (filter) 37400 * 1e-9 else 150000 * 470e-12;
        s.value += (1 - @exp(-1 / (tau * fs))) * (base * @exp2(clamp(oct, -16, 16)) - s.value);
        return s.value;
    }
};
pub fn cvMixer(wipers: []const f64) f64 {
    var sum: f64 = 0;
    for (wipers) |w| sum += w;
    return 11 * sum / (10 + @as(f64, @floatFromInt(wipers.len)));
}
pub const Waves = struct {
    tri: f64 = 0,
    saw: f64 = 0,
    square: f64 = 0,
    pub fn color(w: Waves, c: f64) f64 {
        const x = clamp(c, -1, 1);
        return if (x < 0) mix(w.tri, w.saw, -x) else mix(w.tri, w.square, x);
    }
};
pub const Osc = struct {
    x: f64 = -1,
    dir: f64 = 1,
    pub fn current(hz: f64, cap: f64, threshold: f64) f64 {
        return 4 * threshold * cap * hz;
    }
    pub fn tick(s: *Osc, fs: f64, hz: f64, skew: f64) Waves {
        // Exact areas through comparator reversals within one time step.
        var left: f64 = 1;
        var w: Waves = .{};
        const asym = clamp(skew, -0.4, 0.4);
        for (0..3) |_| {
            const d = s.dir;
            const slope = 4 * clamp(hz, 0.001, 0.45 * fs) / fs / (1 + d * asym);
            const until = @max(0, (1 - d * s.x) / slope);
            const dt = @min(left, until);
            const area = dt * (s.x + 0.5 * d * slope * dt);
            w.tri += area;
            w.saw += 0.5 * d * (area + dt);
            w.square += d * dt;
            s.x += d * slope * dt;
            left -= dt;
            if (dt >= until) {
                s.x = d;
                s.dir = -d;
            }
            if (left <= 0) break;
        }
        return w;
    }
};
pub const Taps = struct {
    lp: f64,
    bp: f64,
    hp: f64,
    residual: f64,
    pub fn mode(t: Taps, m: f64) f64 {
        const x = clamp(m, -1, 1);
        return if (x < 0) mix(t.bp, t.lp, -x) else mix(t.bp, t.hp, x);
    }
};
pub const Filter = struct {
    z1: f64 = 0,
    z2: f64 = 0,
    pub fn tick(s: *Filter, fs: f64, input: f64, fc: f64, q: f64, drive: f64) Taps {
        const g = @tan(pi * clamp(fc, 1, fs * 0.22) / fs);
        const k = 1 / clamp(q, 0.5, 20);
        const u = clamp(input * drive, -16, 16);
        const a = k + g;
        const r = u - s.z2 - a * s.z1;
        const b = a * g;
        var h = r / (1 + b);
        var lo = r - b;
        var hi = r + b;
        for (0..40) |_| {
            const t = tanh(h);
            const f = h + b * t - r;
            if (@abs(f) < 1e-12) break;
            if (f > 0) hi = h else lo = h;
            const proposal = h - f / (1 + b * (1 - t * t));
            h = if (proposal >= lo and proposal <= hi) proposal else (lo + hi) / 2;
        }
        const band = s.z1 + g * tanh(h);
        const low = s.z2 + g * band;
        s.z1 = clamp(2 * band - s.z1, -8, 8);
        s.z2 = clamp(2 * low - s.z2, -8, 8);
        return .{ .lp = low, .bp = band, .hp = h, .residual = h + k * band + low - u };
    }
};
pub const Sampler = struct {
    last: bool = false,
    v: f64 = 0,
    pub fn tick(s: *Sampler, fs: f64, x: f64, gate: bool, track: bool, leak: f64) f64 {
        if (gate and (track or !s.last)) s.v = x else s.v *= @exp(-@max(0, leak) / fs);
        s.last = gate;
        return s.v;
    }
};
pub const Switch = struct {
    elapsed: f64 = 0,
    second: bool = false,
    pub fn tick(s: *Switch, fs: f64, x: f64, y: f64, ta: f64, tb: f64) f64 {
        const len = @max(1 / fs, if (s.second) tb else ta);
        const v = if (s.second) y else x;
        s.elapsed += 1 / fs;
        if (s.elapsed >= len) {
            s.elapsed = @min(1 / fs, s.elapsed - len);
            s.second = !s.second;
        }
        return v;
    }
};
pub fn ring(x: f64, y: f64, balance: f64) f64 {
    return tanh(x) * tanh(y) + balance * x;
}
pub fn quantize(index: i32, divisions: f64, octave: i32) f64 {
    return @as(f64, @floatFromInt(octave)) + @as(f64, @floatFromInt(index)) / clamp(divisions, 12, 60);
}
pub const Poly = struct {
    phase: [2][13]f64 = @splat(@splat(0)),
    rate: f64 = 0,
    age: f64 = 0,
    armed: bool = false,
    seen: bool = false,
    pub fn tick(s: *Poly, fs: f64, input: f64, masks: [2]u16, roll_cents: f64) f64 {
        s.age += 1;
        if (input < -0.05) s.armed = true;
        if (s.armed and input > 0.05) {
            if (s.seen and s.age >= fs / 3000 and s.age <= fs / 25)
                s.rate = mix(s.rate, fs / s.age, if (s.rate == 0) @as(f64, 1) else 0.35);
            s.age = 0;
            s.seen = true;
            s.armed = false;
        }
        if (s.age > fs / 20) {
            s.rate = 0;
            s.seen = false;
        }
        if (s.rate == 0) return 0;
        var y: f64 = 0;
        var n: f64 = 0;
        for (&s.phase, masks, 0..) |*bank, mask, j| {
            for (bank, 0..) |*p, i| {
                const semi = @as(f64, @floatFromInt(i)) + (if (j == 1) roll_cents / 100 else 0);
                p.* += s.rate * @exp2(semi / 12) / fs;
                p.* -= @floor(p.*);
                if (mask & (@as(u16, 1) << @intCast(i)) != 0) {
                    y += if (p.* < 0.5) @as(f64, 1) else -1;
                    n += 1;
                }
            }
        }
        return y / @max(1, n);
    }
};
const coeff = blk: {
    @setEvalBranchQuota(5000);
    var h: [129]f64 = undefined;
    var sum: f64 = 0;
    for (&h, 0..) |*v, i| {
        const n = @as(f64, @floatFromInt(i)) - 64;
        const a = pi * n / 64;
        v.* = (if (n == 0) 0.22 else @sin(0.22 * pi * n) / (pi * n)) * (0.42 + 0.5 * @cos(a) + 0.08 * @cos(2 * a));
        sum += v.*;
    }
    for (&h) |*v| v.* /= sum;
    break :blk h;
};
pub const Decimator = struct {
    data: [256]f64 = @splat(0),
    p: usize = 0,
    pub fn push(s: *Decimator, x: f64) void {
        s.p = (s.p + 255) & 255;
        s.data[s.p] = x;
    }
    pub fn read(s: *const Decimator) f64 {
        var y: f64 = 0;
        for (coeff, 0..) |c, i| y += c * s.data[(s.p + i) & 255];
        return y;
    }
};
pub const Controls = struct {
    hz: f64 = 220,
    ratio: f64 = 1.004,
    color: f64 = 0.25,
    skew: f64 = 0,
    cutoff: f64 = 1200,
    q: f64 = 2,
    mode: f64 = -1,
    drive: f64 = 1,
    ring_mix: f64 = 0,
    fm_oct: f64 = 0,
    filter_oct: f64 = 0,
};
pub const Voice = struct {
    a: Osc = .{},
    b: Osc = .{},
    exp: Expo = .{},
    vcf: Expo = .{},
    filter: Filter = .{},
    fir: Decimator = .{},
    pub fn tick(s: *Voice, fs: f64, p: Controls) f64 {
        const rate = 4 * fs;
        var y: f64 = 0;
        for (0..4) |i| {
            const hz = s.exp.tick(rate, p.hz, p.fm_oct, false);
            const x = s.a.tick(rate, hz, p.skew).color(p.color);
            const z = s.b.tick(rate, hz * p.ratio, 0).color(-p.color);
            const signal = mix(0.5 * (x + z), ring(x, z, 0), clamp(p.ring_mix, 0, 1));
            const fc = s.vcf.tick(rate, p.cutoff, p.filter_oct, true);
            s.fir.push(s.filter.tick(rate, signal, fc, p.q, p.drive).mode(p.mode));
            if (i == 0) y = s.fir.read();
        }
        return y;
    }
};
test "timing and full-cycle areas" {
    try std.testing.expectApproxEqAbs(@as(f64, 3.52e-6), Osc.current(440, 1e-9, 2), 1e-15);
    for ([_]f64{ 0, 0.3, -0.2 }) |sk| {
        var o: Osc = .{};
        var sum: f64 = 0;
        var sq: f64 = 0;
        for (0..48000) |_| {
            const w = o.tick(48000, 997, sk);
            sum += w.tri;
            sq += w.square;
        }
        try std.testing.expect(@abs(o.x + 1) < 1e-8 and @abs(sum) < 1e-6 and @abs(sq / 48000 - sk) < 1e-8);
    }
}
test "filter small-signal cutoff and nonlinear residual" {
    var s: Filter = .{};
    var power: f64 = 0;
    var worst: f64 = 0;
    for (0..9600) |i| {
        const t = 2 * pi * @as(f64, @floatFromInt(i)) / 48;
        const v = s.tick(48000, 1e-5 * @sin(t), 1000, 1, 1);
        if (i >= 4800) power += v.lp * v.lp;
    }
    try std.testing.expectApproxEqAbs(@as(f64, 1), @sqrt(power / 2400) * 1e5, 1e-6);
    for ([_]f64{ 32000, 44100, 48000, 96000 }) |fs| {
        for ([_]f64{ 0.5, 2, 20 }) |q| {
            s = .{};
            for (0..12000) |i| {
                const x = @sin(@as(f64, @floatFromInt(i)) * 0.74);
                const v = s.tick(fs, x, fs * 0.219, q, 14);
                worst = @max(worst, @abs(v.residual));
                try std.testing.expect(@abs(v.residual) < 1e-9 and @abs(v.lp) < 16);
            }
        }
    }
    std.debug.print("Worst residual {e}\n", .{worst});
}
test "control functions" {
    var s: Sampler = .{};
    _ = s.tick(48000, 1, true, false, 0);
    try std.testing.expect(s.tick(48000, 2, true, false, 0) == 1 and s.tick(48000, 2, true, true, 0) == 2);
    try std.testing.expect(quantize(19, 19, 0) == 1 and cvMixer(&.{ 1, 2 }) == 2.75);
    var sw: Switch = .{};
    var a: f64 = 0;
    for (0..1000) |_| a += sw.tick(1000, 1, 0, 0.002, 0.003);
    try std.testing.expect(a == 400);
}
test "two-bank lock and dropout" {
    var p: Poly = .{};
    for (0..1200) |i| _ = p.tick(48000, if (i % 120 < 60) 1 else -1, .{ 1, 2 }, 3);
    try std.testing.expect(p.rate == 400);
    for (0..2500) |_| _ = p.tick(48000, 0, .{ 1, 2 }, 3);
    try std.testing.expect(p.rate == 0);
}
test "decimation and voice" {
    var v: Voice = .{};
    var power: f64 = 0;
    for (0..4096) |_| {
        const y = v.tick(48000, .{});
        power += y * y;
    }
    try std.testing.expect(power > 1 and power < 1e5);
    var d: Decimator = .{};
    for (0..129) |_| d.push(1);
    try std.testing.expect(@abs(d.read() - 1) < 1e-12);
}

pub const Manual = struct {
    presets: [16]f64 = @splat(0),
    sampled: f64 = 0,
    last: ?u4 = null,
    pub const Ports = struct { held: f64, live: f64, pulse: bool };
    pub fn tick(s: *Manual, key: ?u4, attenuation: f64) Ports {
        const pulse = key != null and s.last != key;
        s.last = key;
        if (pulse) s.sampled = s.presets[key.?];
        return .{ .held = s.sampled, .live = if (key) |i| s.presets[i] * attenuation else 0, .pulse = pulse };
    }
};
test "controller separates live and retained voltage" {
    var m: Manual = .{};
    m.presets[9] = 2;
    const a = m.tick(9, 0.98);
    const b = m.tick(null, 0.98);
    try std.testing.expect(a.pulse and a.live == 1.96 and b.held == 2 and b.live == 0 and !b.pulse);
}
test "saw has one wrap per triangle cycle and correct fundamental" {
    var o: Osc = .{};
    var re: f64 = 0;
    var im: f64 = 0;
    var wraps: usize = 0;
    var prev: f64 = 0;
    for (0..4800) |i| {
        const w = o.tick(48000, 1000, 0);
        const t = 2 * pi * @as(f64, @floatFromInt(i)) / 48;
        if (prev - w.saw > 1) wraps += 1;
        prev = w.saw;
        re += w.saw * @cos(t);
        im += w.saw * @sin(t);
        try std.testing.expect(w.color(-1) == w.saw or @abs(w.color(-1) - w.saw) < 1e-12);
    }
    try std.testing.expect(wraps == 100);
    try std.testing.expectApproxEqAbs(@as(f64, 2.0 / pi), @sqrt(re * re + im * im) / 2400, 0.001);
}
