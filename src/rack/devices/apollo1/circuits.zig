//! Executable reference and circuit blocks from the Apollo1 notebook.
const std = @import("std");
const pi = std.math.pi;
const limit = std.math.clamp;
const tanh = std.math.tanh;
fn blend(x: f64, y: f64, t: f64) f64 {
    return x + t * (y - x);
}
fn approach(x: f64, target: f64, tau: f64, fs: f64) f64 {
    return target + (x - target) * @exp(-1 / (@max(1e-8, tau) * fs));
}
pub fn keyHz(note: f64, cents: f64, feet: f64) f64 {
    return 440 * (8 / feet) * @exp2((note - 69 + cents / 100) / 12);
}
pub fn thermal(kelvin: f64) f64 {
    return 8.617333262e-5 * kelvin;
}
pub fn pair(v: f64, tail: f64, n: f64, kelvin: f64) f64 {
    return tail * tanh(v / (2 * n * thermal(kelvin)));
}
pub const Hold = struct {
    v: f64 = 0,
    pub fn tick(s: *Hold, fs: f64, x: f64, closed: bool) f64 {
        const c = 47e-9;
        s.v = if (closed) approach(s.v, x, 330 * c, fs) else approach(s.v, 0, 100e6 * c, fs);
        return s.v;
    }
};
pub const Timing = struct {
    cap: f64 = 1e-9,
    reference: f64 = 0.0004,
    blank: f64 = 2e-6,
    threshold: f64 = 10,
    pub fn charge(t: Timing) f64 {
        return t.reference * t.blank;
    }
    pub fn hz(t: Timing, j: f64) f64 {
        return j / t.charge();
    }
};
pub const Ramp = struct {
    p: f64 = 0,
    elapsed: f64 = 0,
    pub fn node(s: Ramp, t: Timing) f64 {
        return t.threshold + (s.p - @min(1, s.elapsed / t.blank)) * t.charge() / t.cap;
    }
    pub fn advance(s: *Ramp, t: Timing, j: f64, fs: f64) bool {
        const f = limit(t.hz(j), 0, @min(0.42 * fs, 0.95 / t.blank));
        s.p += f / fs;
        if (s.p >= 1) {
            s.p -= 1;
            s.elapsed = s.p / f;
            return true;
        }
        s.elapsed = @min(t.blank, s.elapsed + 1 / fs);
        return false;
    }
};

fn blep(p: f64, dt: f64) f64 {
    if (dt <= 0) return 0;
    if (p < dt) {
        const u = p / dt;
        return 2 * u - u * u - 1;
    }
    if (p > 1 - dt) {
        const u = (p - 1) / dt;
        return u * u + 2 * u + 1;
    }
    return 0;
}
pub fn knee(x: f64, v: f64, w: f64) f64 {
    const z = x - v;
    return 0.5 * (z + @sqrt(z * z + w * w));
}
pub fn sineCell(x: f64) f64 {
    const a = @abs(x);
    const y = 1.55 * a - 0.38 * knee(a, 0.33, 0.025) - 0.69 * knee(a, 0.64, 0.025) - 0.37 * knee(a, 0.88, 0.025);
    const zero = 0.38 * knee(0, 0.33, 0.025) + 0.69 * knee(0, 0.64, 0.025) + 0.37 * knee(0, 0.88, 0.025);
    return if (x < 0) -(y + zero) else y + zero;
}
pub const Waves = struct { saw: f64, pulse: f64, tri: f64, sine: f64 };
pub fn shapes(p: f64, dt: f64, pw: f64) Waves {
    const d = limit(pw, 0.04, 0.96);
    const edge = blep(p, dt);
    const tri = 1 - 4 * @abs(p - 0.5);
    const shifted = p - d;
    const pulse = @as(f64, if (p < d) 1 else -1) + edge - blep(shifted - @floor(shifted), dt);
    return .{ .saw = 2 * p - 1 - edge, .pulse = pulse - (2 * d - 1), .tri = tri, .sine = sineCell(tri) };
}
pub const Noise = struct {
    state: u32,
    pub fn tick(s: *Noise) f64 {
        s.state ^= s.state << 13;
        s.state ^= s.state >> 17;
        s.state ^= s.state << 5;
        return @as(f64, @floatFromInt(s.state)) / 2147483648.0 - 1;
    }
};

pub const Taps = struct { hp: f64, bp: f64, lp: f64, error_abs: f64 };
pub const Cell = struct {
    z1: f64 = 0,
    z2: f64 = 0,
    pub fn tick(s: *Cell, fs: f64, x: f64, hz: f64, q: f64, mismatch: f64) Taps {
        const g = @tan(pi * limit(hz, 3, 0.20 * fs) / fs);
        const rho = limit(mismatch, 0.85, 1.15);
        const a = g * rho;
        const b = g / rho;
        const k = 1 / limit(q, 0.5, 12) / rho;
        const u = limit(x, -8, 8);
        const center = u - k * s.z1 - s.z2;
        var lo = center - k * a - b;
        var hi = center + k * a + b;
        var h = limit((center - b * s.z1) / (1 + a * (k + b)), lo, hi);
        for (0..32) |_| {
            const th = tanh(h);
            const band = s.z1 + a * th;
            const tb = tanh(band);
            const r = h + k * band + s.z2 + b * tb - u;
            if (@abs(r) < 1e-11) break;
            if (r > 0) hi = h else lo = h;
            const dr = 1 + (k + b * (1 - tb * tb)) * a * (1 - th * th);
            const next = h - r / dr;
            h = if (next >= lo and next <= hi) next else (lo + hi) / 2;
        }
        const bp = s.z1 + a * tanh(h);
        const lp = s.z2 + b * tanh(bp);
        s.z1 = limit(2 * bp - s.z1, -6, 6);
        s.z2 = limit(2 * lp - s.z2, -6, 6);
        return .{ .hp = h, .bp = bp, .lp = lp, .error_abs = @abs(h + k * bp + lp - u) };
    }
};
// In the live cards, preserve the resonance controls while capping Q
// at the frequency-dependent damping floor. The final pole is outside
// the nonlinear loop so it cannot destabilize the implicit solve.
fn dampedQ(hz: f64, q: f64) f64 {
    const r = hz / 2000;
    return 1 / (1 / q + 0.35 + 0.65 / (1 + r * r));
}
pub const Dual = struct {
    colored: bool = false,
    pole: f64 = 0,
    high: Cell = .{},
    low: Cell = .{},
    pub fn tick(s: *Dual, fs: f64, x: f64, fc: [2]f64, q: [2]f64, rho: f64, parallel: f64) f64 {
        const hp = s.high.tick(fs, x, fc[0], if (s.colored) dampedQ(fc[0], q[0]) else q[0], rho).hp;
        const m = limit(parallel, 0, 1);
        const lp = s.low.tick(fs, blend(hp, x, m), fc[1], if (s.colored) dampedQ(fc[1], q[1]) else q[1], 1 / rho).lp;
        const y = blend(lp, 0.5 * (lp + hp), m);
        if (!s.colored) return y;
        s.pole = approach(s.pole, y, 1.0 / (2 * pi * 18000), fs);
        return s.pole;
    }
};

pub const Contour = struct {
    initial: f64 = 0,
    peak: f64 = 1,
    steady: f64 = 0.7,
    final: f64 = 0,
    attack: f64 = 0.012,
    decay: f64 = 0.24,
    release: f64 = 0.38,
};
pub const Env = struct {
    value: f64 = 0,
    start: f64 = 0,
    time: f64 = 0,
    last: bool = false,
    stage: enum { idle, rise, fall, held, tail } = .idle,
    pub fn tick(s: *Env, fs: f64, gate: bool, e: Contour) f64 {
        if (gate and !s.last) {
            s.start = if (s.stage == .idle) e.initial else s.value;
            s.time = 0;
            s.stage = .rise;
        } else if (!gate and s.last) {
            s.start = s.value;
            s.time = 0;
            s.stage = .tail;
        }
        s.last = gate;
        if (s.stage == .idle) return s.value;
        if (s.stage == .held) {
            s.value = e.steady;
            return s.value;
        }
        const duration = switch (s.stage) {
            .rise => e.attack,
            .fall => e.decay,
            else => e.release,
        };
        const target = switch (s.stage) {
            .rise => e.peak,
            .fall => e.steady,
            else => e.final,
        };
        s.time += 1 / fs;
        const t = @min(1, s.time / @max(duration, 1 / fs));
        const w = (1 - @exp(-4 * t)) / (1 - @exp(-4.0));
        s.value = blend(s.start, target, w);
        if (t >= 1) {
            s.value = target;
            s.time = 0;
            s.start = target;
            s.stage = switch (s.stage) {
                .rise => .fall,
                .fall => .held,
                else => .idle,
            };
        }
        return s.value;
    }
};
pub const Key = struct { note: f64 = 60, gate: bool = false, velocity: f64 = 0.8, pressure: f64 = 0, bend: f64 = 0 };
pub const Touch = struct {
    pressure: f64 = 0,
    impact: f64 = 0,
    gate: bool = false,
    pub fn tick(s: *Touch, fs: f64, k: Key) void {
        s.pressure = approach(s.pressure, if (k.gate) limit(k.pressure, 0, 1) else 0, 0.012, fs);
        if (k.gate and !s.gate) s.impact = limit(k.velocity, 0, 1) else s.impact *= @exp(-1 / (fs * 0.065));
        s.gate = k.gate;
    }
};
pub fn ampCell(x: f64, control: f64, offset: f64) f64 {
    if (control <= 0) return 0;
    const vt = thermal(300);
    const tail = 0.0001 * limit(control, 0, 2);
    return 10000 * (pair(x * 2 * vt + offset, tail, 1, 300) - pair(offset, tail, 1, 300));
}

pub const Patch = struct {
    feet: f64 = 8,
    cents: f64 = 0,
    pw: f64 = 0.42,
    pwm: f64 = 0.09,
    saw: f64 = 0.5,
    pulse: f64 = 0.18,
    noise: f64 = 0.008,
    sine: f64 = 0.2,
    external: f64 = 0,
    hp: f64 = 150,
    lp: f64 = 2400,
    q: [2]f64 = .{ 0.85, 1.4 },
    parallel: f64 = 0,
    tracking: f64 = 0.55,
    width: f64 = 0.2,
    drive: f64 = 0.8,
    pressure_depth: f64 = 0.85,
    amp: Contour = .{},
    tone: Contour = .{ .initial = -1, .peak = 1.7, .steady = 0, .final = -1, .attack = 0.06 },
};
pub const Mod = struct { cents: f64 = 0, oct: f64 = 0, pw: f64 = 0, level: f64 = 1 };
pub const Matrix = struct {
    // columns: LFO, impact, pressure, opposite layer, sequencer, external
    rows: [4][6]f64 = @splat(@splat(0)),
    pub fn apply(m: *const Matrix, src: [6]f64) Mod {
        var dst: [4]f64 = .{ 0, 0, 0, 1 };
        for (m.rows, &dst) |row, *d| for (row, src) |w, x| {
            d.* += w * x;
        };
        return .{ .cents = dst[0], .oct = dst[1], .pw = dst[2], .level = dst[3] };
    }
};
pub const Layer = struct {
    core: Ramp = .{},
    filter: Dual = .{},
    tone: Env = .{},
    amp: Env = .{},
    pub fn tick(s: *Layer, fs: f64, p: *const Patch, k: Key, t: Touch, m: Mod, lfo: f64, external: f64, noise: f64, trim: f64) f64 {
        const timing: Timing = .{};
        const desired = keyHz(k.note, p.cents + trim + k.bend + m.cents, p.feet);
        const f = limit(desired, 0.1, @min(0.42 * fs, 0.95 / timing.blank));
        const w = shapes(s.core.p, f / fs, p.pw + p.pwm * lfo + m.pw);
        _ = s.core.advance(timing, timing.charge() * f, fs);
        const x = p.saw * w.saw + p.pulse * w.pulse + p.noise * noise + p.external * external;
        const e = s.tone.tick(fs, k.gate, p.tone);
        const shift = (k.note - 60) * p.tracking / 12 + e + t.impact * 0.45 + t.pressure * p.pressure_depth + m.oct;
        const spread = p.width * t.pressure;
        const cuts = [2]f64{ p.hp * @exp2(limit(shift - spread, -12, 12)), p.lp * @exp2(limit(shift + spread, -12, 12)) };
        const out = s.filter.tick(fs, p.drive * x, cuts, p.q, 1 + trim * 0.003, p.parallel);
        const env = s.amp.tick(fs, k.gate, p.amp);
        return ampCell(out + p.sine * w.sine, env * (0.72 + 0.28 * t.pressure + 0.2 * t.impact) * m.level, 0.0003 * trim);
    }
};
pub const Stereo = [2]f64;
pub const Card = struct {
    touch: Touch = .{},
    layers: [2]Layer = .{ .{}, .{} },
    prior: Stereo = .{ 0, 0 },
    pub fn tick(s: *Card, fs: f64, k: Key, p: *const Panel, lfo: f64, seq: f64, ext: f64, n: f64, trim: f64) Stereo {
        s.touch.tick(fs, k);
        const old = s.prior;
        var y: Stereo = .{ 0, 0 };
        for (0..2) |i| {
            const m = p.matrix[i].apply(.{ lfo, s.touch.impact, s.touch.pressure, old[1 - i], seq, ext });
            const v = s.layers[i].tick(fs, &p.patch[i], k, s.touch, m, lfo, ext, n, if (i == 0) trim else -trim);
            s.prior[i] = v;
            const angle = (1 + limit(p.pan[i], -1, 1)) * pi / 4;
            y[0] += v * @cos(angle);
            y[1] += v * @sin(angle);
        }
        return y;
    }
};
pub const Panel = struct {
    patch: [2]Patch = .{ .{}, .{ .feet = 16, .cents = 4, .hp = 70, .lp = 1250, .sine = 0.32 } },
    pan: Stereo = .{ -0.35, 0.35 },
    matrix: [2]Matrix = .{ .{}, .{} },
    lfo: f64 = 4.7,
    step_hz: f64 = 3,
    steps: [8]f64 = @splat(0),
    ring_hz: f64 = 44,
    ring_oct: f64 = 3,
    ring_mix: f64 = 0.12,
    ensemble: f64 = 0.18,
};

pub const Ring = struct {
    env: Env = .{},
    p: f64 = 0,
    pub fn tick(s: *Ring, fs: f64, gate: bool, y: Stereo, p: *const Panel) Stereo {
        const e = s.env.tick(fs, gate, .{ .attack = 0.025, .decay = 0.52, .steady = 0, .release = 0.1 });
        s.p += limit(p.ring_hz * @exp2(e * p.ring_oct), 0, 0.3 * fs) / fs;
        s.p -= @floor(s.p);
        const c = @sin(2 * pi * s.p);
        const a = limit(p.ring_mix, 0, 1);
        return .{ blend(y[0], tanh(y[0]) * c, a), blend(y[1], tanh(y[1]) * c, a) };
    }
};
pub const Bucket = struct {
    buf: [8192]f64 = @splat(0),
    pos: usize = 0,
    pre: f64 = 0,
    post: f64 = 0,
    pub fn tick(s: *Bucket, fs: f64, x: f64, lfo: f64) f64 {
        const tau = 1.0 / (2 * pi * 7000);
        s.pre = approach(s.pre, x, tau, fs);
        s.buf[s.pos] = tanh(s.pre);
        const clock = 22000 * @exp2(0.16 * lfo);
        const delay = limit(512 * fs / (2 * clock), 1, 8190);
        const k: usize = @intFromFloat(delay);
        const i = (s.pos + 8192 - k) & 8191;
        const v = blend(s.buf[i], s.buf[(i + 8191) & 8191], delay - @floor(delay));
        s.pos = (s.pos + 1) & 8191;
        s.post = approach(s.post, 0.94 * v, tau, fs);
        return s.post;
    }
};
const fir = blk: {
    @setEvalBranchQuota(10000);
    var h: [257]f64 = undefined;
    var total: f64 = 0;
    for (&h, 0..) |*v, i| {
        const n = @as(f64, @floatFromInt(i)) - 128;
        const a = pi * n / 128;
        v.* = (if (n == 0) 0.225 else @sin(pi * 0.225 * n) / (pi * n)) * (0.42 + 0.5 * @cos(a) + 0.08 * @cos(2 * a));
        total += v.*;
    }
    for (&h) |*v| v.* /= total;
    break :blk h;
};
pub const Rack = struct {
    cards: [16]Card = @splat(.{}),
    noise: Noise = .{ .state = 7331 },
    ring: Ring = .{},
    bucket: [2]Bucket = .{ .{}, .{} },
    history: [512]Stereo = @splat(.{ 0, 0 }),
    pos: usize = 0,
    lfo: f64 = 0,
    seq: f64 = 0,
    slow: f64 = 0,
    pub fn tick(s: *Rack, host: f64, keys: *const [16]Key, p: *const Panel, ext: f64) Stereo {
        const fs = host * 4;
        var y: Stereo = .{ 0, 0 };
        for (0..4) |sub| {
            s.lfo += p.lfo / fs;
            s.lfo -= @floor(s.lfo);
            s.seq += p.step_hz / fs;
            s.seq -= 8 * @floor(s.seq / 8);
            const mod = @sin(2 * pi * s.lfo);
            const step = p.steps[@intFromFloat(s.seq)];
            const noise = s.noise.tick();
            var any = false;
            var sum: Stereo = .{ 0, 0 };
            for (&s.cards, keys, 0..) |*card, k, i| {
                any = any or k.gate;
                if (!k.gate and card.layers[0].amp.stage == .idle and card.layers[1].amp.stage == .idle and card.layers[0].tone.stage == .idle and card.layers[1].tone.stage == .idle) continue;
                const trim = 1.8 * @sin(13.7 * @as(f64, @floatFromInt(i + 1)));
                const v = card.tick(fs, k, p, mod, step, ext, noise, trim);
                for (0..2) |ch| sum[ch] += v[ch] * 0.13;
            }
            const bus = s.ring.tick(fs, any, sum, p);
            s.pos = (s.pos + 511) & 511;
            s.history[s.pos] = .{ tanh(bus[0]), tanh(bus[1]) };
            if (sub == 0) for (fir, 0..) |c, i| {
                for (0..2) |ch| y[ch] += c * s.history[(s.pos + i) & 511][ch];
            };
        }
        s.slow += 0.43 / host;
        s.slow -= @floor(s.slow);
        const wobble = @sin(2 * pi * s.slow);
        for (0..2) |ch| {
            const wet = s.bucket[ch].tick(host, y[ch], if (ch == 0) wobble else -wobble);
            y[ch] = blend(y[ch], wet, limit(p.ensemble, 0, 1));
        }
        return y;
    }
};

const expect = std.testing.expect;
test "key voltage, thermal scale and hold droop" {
    try expect(keyHz(69, 0, 8) == 440 and keyHz(69, 0, 16) == 220);
    try expect(@abs(thermal(300) - 0.025852) < 1e-6);
    var h: Hold = .{};
    for (0..40) |_| _ = h.tick(192000, 1, true);
    const start = h.v;
    for (0..1920) |_| _ = h.tick(192000, 0, false);
    try expect(@abs(h.v / start - @exp(-0.01 / 4.7)) < 1e-10);
}
test "charge deficit, blanking and oscillator count" {
    const t: Timing = .{};
    var r: Ramp = .{};
    const j = t.charge() * 1000;
    _ = r.advance(t, j, 1e6);
    try expect(@abs(r.node(t) - 9.6008) < 1e-9);
    _ = r.advance(t, j, 1e6);
    try expect(@abs(r.node(t) - 9.2016) < 1e-9);
    var hits: usize = 0;
    for (0..192000) |_| {
        if (r.advance(t, j, 192000)) hits += 1;
    }
    try expect(hits == 1000);
}
test "converter symmetry and corrected pulse mean" {
    var dc: f64 = 0;
    for (0..1000) |i| {
        const p = @as(f64, @floatFromInt(i)) / 1000;
        const w = shapes(p, 0.001, 0.31);
        dc += w.pulse;
        try expect(@abs(w.sine + sineCell(-w.tri)) < 1e-12);
    }
    try expect(@abs(dc) < 1e-8);
}
test "mismatched integrators preserve LP resonance and bounded residual" {
    for ([_]f64{ 0.88, 1, 1.12 }) |rho| {
        var f: Cell = .{};
        var power: f64 = 0;
        for (0..9600) |i| {
            const x = @sin(2 * pi * @as(f64, @floatFromInt(i)) / 48);
            const v = f.tick(48000, 1e-5 * x, 1000, 2, rho);
            if (i >= 4800) power += v.lp * v.lp;
        }
        try expect(@abs(@sqrt(power / 2400) * 1e5 - 2) < 1e-5);
        for (0..24000) |i| {
            const x = 8 * @sin(@as(f64, @floatFromInt(i)) * 0.41);
            const v = f.tick(48000, x, 9500, 12, rho);
            try expect(v.error_abs < 1e-8 and @abs(v.lp) < 7);
        }
    }
}
test "IL AL contour crosses steady voltage and releases" {
    var e: Env = .{};
    const c: Contour = .{ .initial = -2, .peak = 1, .steady = 0, .final = -2, .attack = 0.02, .decay = 0.05, .release = 0.05 };
    for (0..20) |_| _ = e.tick(1000, true, c);
    try expect(e.value == 1);
    for (0..55) |_| _ = e.tick(1000, true, c);
    try expect(e.value == 0);
    for (0..55) |_| _ = e.tick(1000, false, c);
    try expect(e.value == -2);
}
test "pressure isolation and matrix units" {
    var a: Touch = .{};
    var b: Touch = .{};
    for (0..2400) |_| {
        a.tick(48000, .{ .gate = true, .pressure = 1 });
        b.tick(48000, .{ .gate = true, .pressure = 0 });
    }
    try expect(a.pressure > 0.98 and b.pressure == 0);
    var m: Matrix = .{};
    m.rows[0][2] = 17;
    try expect(m.apply(.{ 0, 0, 1, 0, 0, 0 }).cents == 17);
}
test "stereo rack 16 gates, feedback, external, wet return, release" {
    var synth: Rack = .{};
    var keys: [16]Key = @splat(.{});
    var p: Panel = .{};
    p.matrix[0].rows[0][3] = 18;
    p.matrix[1].rows[1][4] = 0.4;
    p.patch[1].external = 0.2;
    p.steps[0] = 0.5;
    for (&p.patch) |*a| {
        a.amp.release = 0.002;
        a.tone.release = 0.002;
    }
    for (&keys, 0..) |*k, i| k.* = .{ .gate = true, .note = 36 + @as(f64, @floatFromInt(i)), .pressure = 0.5 };
    var power: f64 = 0;
    for (0..2400) |i| {
        if (i == 1152) for (&keys) |*k| {
            k.gate = false;
        };
        const y = synth.tick(48000, &keys, &p, 0.04);
        for (y) |v| {
            try expect(@abs(v) <= 1.001);
            power += v * v;
        }
        if (i == 2399) try expect(@abs(y[0]) + @abs(y[1]) < 1e-8);
    }
    try expect(power > 0.01);
    var dc: f64 = 0;
    for (fir) |c| dc += c;
    try expect(@abs(dc - 1) < 1e-12);
}

test "Apollo1 colored dual decays at maximum resonance" {
    for ([_]f64{ 32000, 44100, 96000 }) |fs| {
        var d = Dual{ .colored = true };
        var last: f64 = 0;
        for (0..12000) |i| {
            last = d.tick(fs, if (i < 10) 1 else 0, .{ 160, 16000 }, .{ 12, 12 }, 1.01, 0.4);
            try std.testing.expect(@abs(last) < 8);
        }
        try std.testing.expect(@abs(last) < 1e-8);
    }
}
