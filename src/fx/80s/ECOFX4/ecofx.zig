// ECOFX 4. Independent DSP study, Zig 0.17.1. Host supplies storage.
// Stereo sample pairs. Every time control is in seconds or Hz.
const std = @import("std");
const pi = std.math.pi;
const clamp = std.math.clamp;
const tanh = std.math.tanh;
pub const S = [2]f64;
const zero: S = .{ 0, 0 };
fn both(x: f64) S {
    return .{ x, x };
}
fn sum(a: S, b: S) S {
    return .{ a[0] + b[0], a[1] + b[1] };
}
fn mul(a: S, b: f64) S {
    return .{ a[0] * b, a[1] * b };
}
fn mix(a: S, b: S, r: f64) S {
    return sum(mul(a, 1 - r), mul(b, r));
}
fn mono(x: S) f64 {
    return 0.5 * (x[0] + x[1]);
}
fn float(i: anytype) f64 {
    return @floatFromInt(i);
}
fn uint(v: f64) usize {
    return @intFromFloat(v);
}
fn safe(x: f64) f64 {
    return if (std.math.isFinite(x)) clamp(x, -16, 16) else 0;
}
fn unit(a: f64) f64 {
    return a - @floor(a);
}
fn sin(p: f64) f64 {
    return @sin(2 * pi * p);
}
fn gain(db: f64) f64 {
    return @exp(db * 0.11512925465);
}
fn pole(fs: f64, hz: f64) f64 {
    return 1 - @exp(-2 * pi * clamp(hz, 1, 0.48 * fs) / fs);
}
fn one(v: *f64, x: f64, c: f64) f64 {
    v.* += c * (x - v.*);
    return v.*;
}
fn quant(x: f64, scale: f64) f64 {
    return @round(clamp(x, -1, 1 - 1 / scale) * scale) / scale;
}
pub const Profile = enum(u32) { four, plus, two, pro };
pub const Link = enum(u32) { serial, parallel, feedback1, feedback2, split, mono_parallel, mono_mix };
pub const Kind = enum(u32) {
    bypass,
    room,
    large_room,
    hall,
    plate,
    large_plate,
    gated,
    reverse,
    reverse2,
    nonlin1,
    nonlin2,
    nonlin3,
    ambience,
    reflection,
    expert,
    chorus8,
    flange,
    phaser,
    tremolo,
    pan,
    vibrato,
    rotary,
    chatter,
    dual_delay,
    tempo,
    pingpong,
    multitap,
    spatial,
    mod_delay,
    long_delay,
    loop,
    pitch,
    fast_pitch,
    multi_pitch,
    compressor,
    limiter,
    expander,
    inverse,
    keyed,
    gate,
    duck,
    deess,
    multiband,
    eq,
    rumble,
    stereo,
    remove_center,
    van_der_pol,
    vcf1,
    vcf2,
    tube,
    dynamic_tube,
    fuzz,
    amp1,
    amp2,
    amp3,
    amp4,
    cabinet,
    tunable,
    tunable2,
    adsr,
    generator,
    tuner,
};
pub const Param = extern struct {
    kind: Kind = .bypass,
    wet: f64 = 0.55,
    level: f64 = 1,
    time: f64 = 0.31,
    rate: f64 = 0.33,
    depth: f64 = 0.55,
    fb: f64 = 0.34,
    cross: f64 = 0.2,
    tone: f64 = 6400,
    decay: f64 = 2.4,
    pre: f64 = 0.017,
    drive: f64 = 2,
    shift: f64 = 7,
    threshold: f64 = 0.18,
    attack: f64 = 0.004,
    release: f64 = 0.17,
    // two performance controls: delay base modulated exponentially and wet linearly
    time_cv: f64 = 0,
    wet_cv: f64 = 0,
    detune: f64 = 0.12,
    definition: f64 = 0.55,
    diffusion2: f64 = 0.68,
    bass_ratio: f64 = 1.1,
    bandwidth: f64 = 12500,
    primary: f64 = 0.73,
    secondary: f64 = 0.27,
    regen_s: S = .{ 0, 0 },
    regen: f64 = 0,
    spread: f64 = 1,
};
pub const Config = extern struct {
    profile: Profile = .plus,
    ab: Link = .serial,
    cd: Link = .serial,
    join: Link = .serial,
    // sources 1=stereo,2=two stereo,3=stereo + 2 mono,4=four mono,5=vocoder
    sources: u32 = 1,
    colour: u32 = 1,
    feedback: f64 = 0.33,
    balance: f64 = 0.5,
    master: f64 = 1,
    source_ohms: f64 = 0,
    load_ohms: f64 = 0,
    bpm: f64 = 120,
    patches: [4]Param = @splat(.{}),
};
const Line = struct {
    data: [360000]f32,
    pos: usize,
    // Valid history starts empty on a program change. Keep multi-MB storage
    // untouched until written, including the second interpolation sample.
    used: usize,
    fn read(s: *const Line, d: f64) f64 {
        const t = clamp(d, 1, float(s.data.len - 2));
        const j = uint(t);
        if (j > s.used) return 0;
        const i = (s.pos + s.data.len - j) % s.data.len;
        const a: f64 = s.data[i];
        const b: f64 = if (j < s.used) s.data[(i + s.data.len - 1) % s.data.len] else 0;
        return blend(a, b, unit(t));
    }
    fn push(s: *Line, x: f64) void {
        s.data[s.pos] = @floatCast(safe(x));
        s.pos = (s.pos + 1) % s.data.len;
        s.used = @min(s.used + 1, s.data.len);
    }
};
const SV = struct {
    b: f64 = 0,
    l: f64 = 0,
    fn run(s: *SV, x: f64, fs: f64, fc: f64, q: f64) [3]f64 {
        const g = @tan(pi * clamp(fc, 5, fs * 0.44) / fs);
        const k = 1 / q;
        const h = (x - (k + g) * s.b - s.l) / (1 + g * (k + g));
        const b = s.b + g * h;
        const l = s.l + g * b;
        s.b = 2 * b - s.b;
        s.l = 2 * l - s.l;
        return .{ l, k * b, h };
    }
};
const Edge = struct {
    dc: f64 = 0,
    lp: SV = .{},
    fn run(s: *Edge, x: f64, fs: f64, p: Profile) f64 {
        if (p == .pro) return x;
        const two = p == .two;
        const high = x - one(&s.dc, x, pole(fs, if (two) 10 else 2));
        const low = s.lp.run(high, fs, if (two) 15500 else 18000, 0.70710678)[0];
        // Above the nominal operating point only. This is a testable hypothesis.
        const a = @abs(low);
        const limited = if (a <= 0.9) low else std.math.copysign(0.9 + 0.1 * tanh((a - 0.9) * 10), low);
        return quant(limited, 32768);
    }
};
const AP = struct {
    data: [3072]f32, // 7.7 ms at 384 kHz
    pos: usize,
    used: usize,
    fn reset(s: *AP) void {
        s.pos = 0;
        s.used = 0;
    }
    fn run(s: *AP, x: f64, len: usize, a: f64) f64 {
        const z: f64 = if (s.pos < s.used) s.data[s.pos] else 0;
        const y = z - a * x;
        s.data[s.pos] = @floatCast(x + a * y);
        s.used = @max(s.used, s.pos + 1);
        s.pos = (s.pos + 1) % len;
        return y;
    }
};
const Tank = struct {
    mem: [8][28160]f32, // 73.1 ms at 384 kHz
    used: [8]usize,
    seconds: f64,
    bass_ratio: f64,
    pos: [8]usize,
    damp: [8]f64,
    bass: [8]f64,
    bassGain: [8]f64,
    phase: [8]f64,
    def: [8]AP,
    diff: [2][2]AP,
    lengths: [8]usize,
    g: [8]f64,
    low: S,
    fn setup(s: *Tank, fs: f64, p: Param) void {
        s.pos = @splat(0);
        s.used = @splat(0);
        s.damp = @splat(0);
        s.bass = @splat(0);
        s.low = zero;
        s.seconds = 0;
        s.bass_ratio = 0;
        for (&s.def) |*ap| ap.reset();
        for (&s.diff) |*pair| for (pair) |*ap| ap.reset();
        const scale: f64 = switch (p.kind) {
            .room => 0.49,
            .large_room => 0.78,
            .ambience => 0.29,
            .plate => 0.55,
            .large_plate => 0.85,
            else => 1,
        };
        const times = [8]f64{ 0.0297, 0.0371, 0.0411, 0.0437, 0.0533, 0.0599, 0.0677, 0.0731 };
        for (times, 0..) |t, i| {
            s.lengths[i] = uint(fs * t * scale) | 1;
            s.phase[i] = unit(0.381966 * float(i));
        }
    }
    fn coefficients(s: *Tank, fs: f64, p: Param) void {
        if (p.decay == s.seconds and p.bass_ratio == s.bass_ratio) return;
        s.seconds = p.decay;
        s.bass_ratio = p.bass_ratio;
        for (0..8) |i| {
            s.bassGain[i] = @exp(-6.90775527898 * float(s.lengths[i]) / (fs * p.decay * p.bass_ratio));
            s.g[i] = @exp(-6.90775527898 * float(s.lengths[i]) / (fs * p.decay));
        }
    }
    fn run(s: *Tank, x: S, fs: f64, p: Param) S {
        s.coefficients(fs, p);
        const metal = p.kind == .plate or p.kind == .large_plate;
        var inj: S = undefined;
        for (0..2) |c| {
            const input = one(&s.low[c], x[c], pole(fs, p.bandwidth));
            const a = s.diff[c][0].run(input, uint(fs * (0.0037 + 0.0004 * float(c))), 0.28 + 0.4 * p.depth);
            inj[c] = s.diff[c][1].run(a, uint(fs * (0.0067 + 0.001 * float(c))), if (metal) 0.82 * p.diffusion2 + 0.12 else 0.76 * p.diffusion2);
        }
        var v: [8]f64 = undefined;
        var total: f64 = 0;
        const alpha = pole(fs, p.tone);
        for (0..8) |i| {
            s.phase[i] = unit(s.phase[i] + p.rate * (0.76 + float(i) * 0.063) / fs);
            const offset = p.detune * fs * 0.00065 * (1 + sin(s.phase[i]));
            const j = (s.pos[i] + uint(offset)) % s.lengths[i];
            const k = (j + 1) % s.lengths[i];
            const read = blend(if (j < s.used[i]) s.mem[i][j] else 0, if (k < s.used[i]) s.mem[i][k] else 0, unit(offset));
            const t = one(&s.damp[i], read, alpha);
            const freq = if (metal) @as(f64, 0.0013) else 0.0021;
            v[i] = s.def[i].run(t, uint(fs * (freq + 0.00027 * float(i))), p.definition * 0.75);
            total += v[i];
        }
        var y = zero;
        for (0..8) |i| {
            const sign: f64 = if (i & 2 == 0) 1 else -1;
            const excite = inj[i & 1] * sign * 0.5;
            const projected = v[i] - 0.25 * total;
            const low = one(&s.bass[i], projected, pole(fs, 310));
            const feedback = (projected - low) * s.g[i] + low * s.bassGain[i];
            s.mem[i][s.pos[i]] = @floatCast(safe(excite + feedback));
            s.used[i] = @max(s.used[i], s.pos[i] + 1);
            s.pos[i] = (s.pos[i] + 1) % s.lengths[i];
            y[i & 1] += v[i] * (if (i < 4) @as(f64, 0.48) else -0.48);
        }
        return y;
    }
};
const Vocode = struct {
    mod: [16]SV,
    carrier: [16]SV,
    env: [16]f64,
    low: f64,
    fn tick(s: *Vocode, x: S, fs: f64, p: Param) S {
        var y: f64 = 0;
        for (0..16) |i| {
            const fc = 110 * @exp2(float(i) * 0.395);
            const a = @abs(s.mod[i].run(x[0], fs, fc, 3.6)[1]);
            const env = one(&s.env[i], a, 1 - @exp(-1 / (fs * (if (a > s.env[i]) p.attack else p.release))));
            y += s.carrier[i].run(x[1], fs, fc, 3.6)[1] * @min(1, env * p.drive * 4);
        }
        const hiss = x[0] - one(&s.low, x[0], pole(fs, 5500));
        return both(tanh(y + hiss * p.depth * 0.38));
    }
};
const Block = struct {
    lines: [2]Line,
    tank: Tank,
    sv: [2][4]SV,
    z: [2][12]f64,
    phase: f64,
    sub: [8]f64,
    drift: [8]f64,
    rng: u32,
    env: f64,
    gate: f64,
    last: S,
    rot: f64,
    recorded: usize,
    period: f64,
    since: f64,
    prev: f64,
    fn random(s: *Block) f64 {
        s.rng ^= s.rng << 13;
        s.rng ^= s.rng >> 17;
        s.rng ^= s.rng << 5;
        return float(s.rng) / 2147483648 - 1;
    }
    fn space(s: *Block, x: S, p: Param, fs: f64) S {
        var inj = zero;
        var early = zero;
        const shaped = switch (p.kind) {
            .reverse, .reverse2, .gated, .nonlin1, .nonlin2, .nonlin3 => true,
            else => false,
        };
        for (0..2) |c| {
            const l = &s.lines[c];
            inj[c] = if (p.pre == 0) x[c] else l.read(fs * p.pre);
            const n: usize = if (shaped or p.kind == .reflection) 32 else 6;
            for (0..n) |i| {
                if (p.kind == .expert) break;
                const r = (float(i) + 0.5) / float(n);
                const weight = switch (p.kind) {
                    .reverse => r * r,
                    .reverse2 => r * r * r * r,
                    .gated => if (r < 0.82) @as(f64, 1) else (1 - r) / 0.18,
                    .nonlin1 => sin(0.5 * r),
                    .nonlin2 => 1 - @abs(2 * r - 1),
                    .nonlin3 => if (i % 3 == 0) @as(f64, 1) else 0.1,
                    else => 1 - 0.65 * r,
                };
                const span = if (shaped or p.kind == .reflection) p.time else switch (p.kind) {
                    .plate => @as(f64, 0.009),
                    .large_plate => 0.016,
                    .ambience => 0.012,
                    .room => 0.023,
                    .large_room => 0.036,
                    else => 0.047,
                };
                const spread = r + 0.28 * sin(0.371 * float(i) + 0.23 * float(c)) / float(n);
                early[c] += l.read((p.pre + span * spread) * fs) * weight * (if (i % 5 < 2) @as(f64, -1) else 1) / @sqrt(float(n));
            }
            l.push(x[c]);
        }
        if (p.kind == .reflection) return early;
        if (shaped) return mix(early, s.tank.run(early, fs, p), 0.08 * p.depth);
        if (p.kind == .expert) {
            // Six first-order image paths per receiver, late field fed by the reflections.
            const size = 2 + 12 * p.depth;
            const dims = [3]f64{ size, 1.38 * size, 0.66 * size };
            const src = [3]f64{ 0.27 * size, 0.41 * size, 0.26 * size };
            var images = zero;
            for (0..2) |ch| {
                const mic = [3]f64{ size * 0.51 + 0.18 * float(ch), 0.73 * size, 0.30 * size };
                for (0..6) |wall| {
                    const axis = wall / 2;
                    var distance: f64 = 0;
                    for (0..3) |k| {
                        const image = if (k != axis) src[k] else (if (wall % 2 == 0) @as(f64, 0) else 2 * dims[k]) - src[k];
                        distance += (mic[k] - image) * (mic[k] - image);
                    }
                    const d = @sqrt(distance);
                    images[ch] += s.lines[ch].read(1 + fs * (p.pre + d / 343)) * 0.25 * size / d;
                }
            }
            return sum(mul(images, 0.52), s.tank.run(mix(inj, images, 0.6), fs, p));
        }
        return sum(mul(early, if (p.kind == .ambience) 0.72 else 0.27), s.tank.run(sum(mul(inj, p.primary), mul(early, p.secondary)), fs, p));
    }
    fn times(s: *Block, x: S, p: Param, fs: f64, bpm: f64) S {
        var y = zero;
        if (p.kind == .loop) {
            const n = uint(clamp(fs * p.time, 2, 359998));
            for (0..2) |c| {
                const line = &s.lines[c];
                const pos = s.recorded % n;
                const v: f64 = if (pos < line.used) line.data[pos] else 0;
                line.data[pos] = @floatCast(safe(x[c] + p.fb * v));
                line.used = @max(line.used, pos + 1);
                y[c] = v;
            }
            s.recorded = (s.recorded + 1) % n;
            return y;
        }
        for (0..2) |c| {
            const l = &s.lines[c];
            const ph = unit(s.phase + 0.25 * float(c));
            switch (p.kind) {
                .chorus8 => {
                    for (0..4) |j| {
                        const i = 4 * c + j;
                        const speed = p.rate * (0.65 + float(i) * 0.092 + 0.12 * s.drift[i]);
                        s.sub[i] += speed / fs;
                        if (s.sub[i] >= 1) {
                            s.sub[i] -= 1;
                            s.drift[i] = s.random();
                        }
                        y[c] += 0.25 * l.read(fs * (0.010 + 0.0021 * float(j) + 0.007 * p.depth * sin(s.sub[i])));
                    }
                },
                .flange, .vibrato, .rotary => {
                    const base: f64 = if (p.kind == .flange) 0.0032 else 0.008;
                    const w = sin(ph);
                    const wet = l.read(fs * base * (1 + 0.92 * p.depth * w));
                    y[c] = switch (p.kind) {
                        .flange => 0.5 * (x[c] + wet),
                        .rotary => wet * (0.75 + 0.25 * w),
                        else => wet,
                    };
                },
                .pitch, .fast_pitch, .multi_pitch => {
                    const count: usize = if (p.kind == .multi_pitch) 3 else 1;
                    const width: f64 = if (p.kind == .fast_pitch) 0.024 else 0.068;
                    for (0..count) |j| {
                        const idx = 3 * c + j;
                        const shift = p.shift + (if (j == 0) @as(f64, 0) else if (j == 1) @as(f64, -0.09) else 0.11);
                        const ratio = @exp2(shift / 12);
                        s.sub[idx] = unit(s.sub[idx] + (1 - ratio) / (fs * width));
                        const a = s.sub[idx];
                        const b = unit(a + 0.5);
                        const w = 0.5 - 0.5 * @cos(2 * pi * a);
                        y[c] += (w * l.read(2 + fs * width * a) + (1 - w) * l.read(2 + fs * width * b)) / float(count);
                    }
                },
                .multitap, .spatial => {
                    for (0..32) |i| {
                        const f = float(i + 1) / 32;
                        const t = if (p.kind == .spatial) f * f else f;
                        const weight = if (i % 2 == c) @as(f64, 1) else 0.32;
                        y[c] += l.read(fs * p.time * t) * weight * (1 - 0.65 * f) * 0.063;
                    }
                },
                else => {
                    const time = if (p.kind == .tempo) 60 / bpm * p.time else p.time;
                    const m = if (p.kind == .mod_delay) 1 + p.depth * 0.04 * sin(ph) else 1;
                    const spread = if (p.kind == .dual_delay and c == 1) 1 - 0.4 * p.depth else 1;
                    y[c] = l.read(fs * time * m * spread);
                },
            }
        }
        const cross = if (p.kind == .pingpong) @as(f64, 1) else p.cross;
        for (0..2) |c| {
            const fb = one(&s.z[c][9], y[c] * (1 - cross) + y[1 - c] * cross, pole(fs, p.tone));
            const input = if (p.kind == .pingpong) (if (c == 0) mono(x) else 0) else x[c];
            const delay = if (p.regen_s[c] > 0) s.lines[c].read(p.regen_s[c] * fs) else 0;
            const send = if (p.kind == .chorus8) blend(mono(x), input, p.spread) else input;
            s.lines[c].push(send + p.fb * fb + p.regen * delay);
        }
        return y;
    }
    fn process(s: *Block, x: S, key: S, p: Param, fs: f64, bpm: f64) S {
        s.phase = unit(s.phase + p.rate / fs);
        const detector = if (p.kind == .keyed or p.kind == .duck) key else x;
        const peak = @max(@abs(detector[0]), @abs(detector[1]));
        const env = one(&s.env, peak, 1 - @exp(-1 / (fs * (if (peak > s.env) p.attack else p.release))));
        const r = @max(env / p.threshold, 1e-7);
        switch (p.kind) {
            .bypass => return x,
            .room, .large_room, .hall, .plate, .large_plate, .gated, .reverse, .reverse2, .nonlin1, .nonlin2, .nonlin3, .ambience, .reflection, .expert => return s.space(x, p, fs),
            .chorus8, .flange, .vibrato, .rotary, .dual_delay, .tempo, .pingpong, .multitap, .spatial, .mod_delay, .long_delay, .loop, .pitch, .fast_pitch, .multi_pitch => return s.times(x, p, fs, bpm),
            .pan => {
                const a = (1 + p.depth * sin(s.phase)) * pi / 4;
                return .{ x[0] * @cos(a) * 1.4142, x[1] * @sin(a) * 1.4142 };
            },
            .tremolo => return mul(x, 1 - p.depth * (0.5 + 0.5 * sin(s.phase))),
            .stereo, .remove_center => {
                const m = if (p.kind == .remove_center) 0 else mono(x);
                const d = 0.5 * (x[0] - x[1]) * (if (p.kind == .remove_center) 1 else 2 * p.depth);
                return .{ m + d, m - d };
            },
            .compressor => return mul(x, @exp(-p.depth * @log(@max(1, r)))),
            .limiter => return mul(x, 1 / @max(1, peak / p.threshold)),
            .expander, .keyed => return mul(x, @min(1, r * r)),
            .inverse => return mul(x, @min(3, @max(1, @sqrt(1 / r)))),
            .duck, .gate, .adsr => {
                const open = if (p.kind == .duck) r < 1 else r >= 1;
                const target: f64 = if (open) 1 else 0;
                const coeff = 1 - @exp(-1 / (fs * (if (open) p.attack else p.release)));
                const g = one(&s.gate, target, coeff);
                return mul(x, if (p.kind == .adsr) g * (1 - p.depth * one(&s.rot, target, pole(fs, 1 / p.time))) else g);
            },
            .generator => {
                s.rot = unit(s.rot + p.tone / fs);
                return both(0.1 * blend(sin(s.rot), s.random(), p.depth));
            },
            .tuner => {
                s.since += 1;
                if (s.prev <= 0 and x[0] > 0 and env > 0.001) {
                    if (s.since >= fs / 1500 and s.since <= fs / 30) s.period = s.since;
                    s.since = 0;
                }
                s.prev = x[0];
                if (s.since > fs / 20) s.period = 0;
                return x;
            },
            else => {},
        }
        var y = zero;
        for (0..2) |c| {
            const v = x[c];
            const z = &s.z[c];
            const sv = &s.sv[c];
            switch (p.kind) {
                .phaser => {
                    const g = @tan(pi * @min(0.4 * fs, 1400 * @exp2(2.4 * p.depth * sin(s.phase + 0.2 * float(c)))) / fs);
                    const a = (1 - g) / (1 + g);
                    var w = v + p.fb * s.last[c];
                    for (0..6) |j| {
                        const u = z[j] - a * w;
                        z[j] = w + a * u;
                        w = u;
                    }
                    s.last[c] = w;
                    y[c] = 0.5 * (v + w);
                },
                .chatter => {
                    const u = 0.5 + 0.5 * sin(s.phase);
                    const f1 = 340 + 460 * u;
                    const f2 = 2150 - 980 * u;
                    const filt = sv[0].run(v, fs, f1, 4)[1] + sv[1].run(v, fs, f2, 6)[1];
                    const delayed = s.lines[c].read(p.time * fs);
                    s.lines[c].push(filt + p.fb * delayed);
                    y[c] = (filt + delayed * 0.4) * (1 + 0.5 * sin(s.phase * 2 + 0.5 * float(c)));
                },
                .deess => {
                    const h = v - one(&z[0], v, pole(fs, p.tone));
                    const d = one(&z[1], @abs(h), 1 - @exp(-1 / (fs * (if (@abs(h) > z[1]) p.attack else p.release))));
                    y[c] = v - h * p.depth * clamp(1 - p.threshold / (d + 1e-9), 0, 1);
                },
                .multiband => {
                    const lo = one(&z[0], v, pole(fs, 210));
                    const hi = v - one(&z[1], v, pole(fs, 3200));
                    for ([3]f64{ lo, v - lo - hi, hi }, 0..) |band, i| {
                        const d = one(&z[i + 2], @abs(band), 1 - @exp(-1 / (fs * (if (@abs(band) > z[i + 2]) p.attack else p.release))));
                        y[c] += band / @sqrt(@max(1, d / p.threshold));
                    }
                },
                .eq => y[c] = v + (gain(24 * p.depth - 12) - 1) * sv[0].run(v, fs, p.tone, 0.5 + 2 * p.drive)[1],
                .rumble => y[c] = sv[0].run(v, fs, @min(p.tone, 350), 0.707)[2],
                .van_der_pol => {
                    const band = sv[1].run(sv[0].run(v, fs, 150, 0.707)[2], fs, p.tone, 0.707)[0];
                    const step = 2 * pi * @min(p.tone * 0.28, 0.11 * fs) / fs / 4;
                    for (0..4) |_| {
                        const loss = 0.3 + (0.2 + 2 * p.depth) * z[0] * z[0];
                        z[1] = (z[1] + step * (p.drive * band - z[0])) / (1 + step * loss);
                        z[0] += step * z[1];
                    }
                    y[c] = tanh(z[1]) * 0.6 + 0.4 * band;
                },
                .vcf1, .vcf2 => {
                    const cut = p.tone * (0.12 + clamp(env * 3, 0, 1));
                    const d = p.kind == .vcf1;
                    const f = sv[0].run(if (d) v else tanh(p.drive * v), fs, cut, 0.7 + p.depth * 6);
                    y[c] = if (d) tanh(f[0] * p.drive) else f[1];
                },
                .cabinet, .tunable, .tunable2 => {
                    const freq = if (p.kind == .cabinet) @as(f64, 3000) else p.tone;
                    const xh = sv[0].run(v, fs, 85, 1)[2];
                    const band = sv[1].run(xh, fs, freq, 0.7 + p.depth * 3);
                    y[c] = if (p.kind == .tunable2) band[1] else band[0];
                },
                .tube, .dynamic_tube, .fuzz, .amp1, .amp2, .amp3, .amp4 => {
                    const bias: f64 = switch (p.kind) {
                        .amp2 => 0.32,
                        .amp3 => -0.28,
                        .amp4 => 0.5,
                        .tube, .dynamic_tube => 0.18,
                        else => 0,
                    };
                    const u = v - one(&z[0], v, pole(fs, 55));
                    const sag = if (p.kind == .dynamic_tube) 1 / (1 + env * 2) else 1;
                    const boost = if (p.kind == .amp3) @min(3, @max(1, @sqrt(1 / r))) else 1;
                    const stage = tanh(u * p.drive * sag * boost + bias) - tanh(bias);
                    const out = switch (p.kind) {
                        .fuzz => clamp(stage * 8, -1, 1),
                        .amp3, .amp4 => tanh(2 * stage),
                        else => stage,
                    };
                    const hp = out - one(&z[1], out, pole(fs, 12));
                    y[c] = sv[0].run(hp, fs, p.tone, 0.8)[0];
                },
                else => unreachable,
            }
        }
        return y;
    }
};
fn blend(a: f64, b: f64, r: f64) f64 {
    return a + (b - a) * r;
}
pub const Rack = struct {
    cfg: Config,
    fs: f64,
    blocks: [4]Block,
    voc: Vocode,
    edges: [8]Edge,
    returns: [3]S,
    mods: S,
    pub fn init(s: *Rack, sample_rate: f64, c: Config) void {
        const fs = if (between(sample_rate, 8000, 384000)) sample_rate else 48000;
        s.fs = fs;
        s.cfg = c;
        s.edges = @splat(.{});
        s.voc = std.mem.zeroes(Vocode);
        s.returns = @splat(zero);
        s.mods = zero;
        for (&s.blocks, c.patches, 0..) |*b, p, i| {
            for (&b.lines) |*line| {
                line.pos = 0;
                line.used = 0;
            }
            b.sv = @splat(@splat(.{}));
            b.z = @splat(@splat(0));
            b.phase = 0;
            b.env = 0;
            b.gate = 0;
            b.last = zero;
            b.rot = 0;
            b.recorded = 0;
            b.period = 0;
            b.since = 0;
            b.prev = 0;
            b.rng = @intCast(3777 + 534 * i);
            for (0..8) |j| {
                b.sub[j] = unit(float(j) * 0.618);
                b.drift[j] = b.random();
            }
            b.tank.setup(fs, p);
        }
    }
    /// Shared program-relative controls. The host owns wet/dry (m[0]).
    /// Every macro has its factory value at 0.5, even after automation.
    pub fn macros(s: *Rack, base: *const Config, m: [8]f64) void {
        const motion = 2 * (m[1] - 0.5);
        const regen = m[2] - 0.5;
        const pan = m[3] - 0.5;
        s.mods[0] = motion;
        s.cfg.feedback = clamp(base.feedback + 1.5 * regen, -0.95, 0.95);
        s.cfg.balance = clamp(base.balance + pan, 0, 1);
        if (base.sources == 5) {
            const p = &base.patches[0];
            const q = &s.cfg.patches[0];
            q.wet = clamp(p.wet + 2 * (m[4] - 0.5), 0, 1);
            q.drive = clamp(p.drive * @exp2(4 * (m[5] - 0.5) + 2 * regen), 0.1, 32);
            q.depth = clamp(p.depth + pan, 0, 1);
            q.attack = clamp(p.attack * @exp2(6 * (m[6] - 0.5) - motion), 0.0001, 5);
            q.release = clamp(p.release * @exp2(6 * (m[7] - 0.5) + motion), 0.0001, 10);
            return;
        }
        const small = base.profile == .two or base.profile == .pro;
        for (&s.cfg.patches, &base.patches, 0..) |*q, *p, i| {
            if (p.kind == .bypass) continue;
            const mode = if (i < 2) base.ab else base.cd;
            const control = m[4 + i] - 0.5;
            if (mode == .feedback1 or mode == .feedback2) {
                // Raw sends skip wet/dry. Return Path adjusts delay and
                // flange depth. Infinite Glass adjusts tap time and pitch.
                switch (p.kind) {
                    .multitap => q.time = clamp(p.time * @exp2(2 * control), 0.0001, 3.6),
                    .multi_pitch => q.shift = clamp(p.shift + 24 * control, -24, 24),
                    else => q.depth = clamp(p.depth + control, 0, 1),
                }
            } else {
                q.wet = clamp(p.wet + 2 * control, 0, 1);
                const limit = @min(0.99, 1 - @abs(p.regen));
                q.fb = clamp(p.fb + regen, -limit, limit);
            }
            if (small) {
                q.tone = clamp(p.tone * @exp2(4 * (m[6] - 0.5)), 10, 20000);
                q.decay = clamp(p.decay * @exp2(4 * (m[7] - 0.5)), 0.05, 250);
                if (p.kind == .multi_pitch) q.fb = clamp(p.fb + m[7] - 0.5, -0.95, 0.95);
                if (p.kind == .rotary) {
                    q.rate = clamp(p.rate * @exp2(2 * motion), 0, 40);
                    q.depth = clamp(p.depth + pan, 0, 1);
                }
            }
        }
    }
    fn run(s: *Rack, i: usize, x: S, key: S, raw: bool) S {
        var p = s.cfg.patches[i];
        p.time = clamp(p.time * @exp2(p.time_cv * s.mods[0]), 0.0001, 3.6);
        p.wet = clamp(p.wet + p.wet_cv * s.mods[1], 0, 1);
        const y = s.blocks[i].process(x, key, p, s.fs, s.cfg.bpm);
        return mul(if (raw) y else mix(x, y, p.wet), p.level);
    }
    fn link(s: *Rack, comptime n: usize, x: S, key: S, mode: Link) S {
        const fb = mode == .feedback1 or mode == .feedback2;
        const m = s.cfg.balance;
        const returned = mul(s.returns[n], s.cfg.feedback);
        var left = if (fb) sum(x, returned) else x;
        if (mode == .split or mode == .mono_mix) left = both(x[0]);

        const a = if (n == 2) s.link(0, left, key, s.cfg.ab) else s.run(2 * n, left, key, fb);
        const right = switch (mode) {
            .serial, .feedback1 => a,
            .feedback2 => mix(x, a, m),
            .split, .mono_mix => both(x[1]),
            .mono_parallel => x,
            .parallel => x,
        };
        const b = if (n == 2) s.link(1, right, key, s.cfg.cd) else s.run(2 * n + 1, right, key, fb);
        if (fb) {
            s.returns[n] = .{ tanh(b[0]), tanh(b[1]) };
            return mix(x, b, m);
        }
        return switch (mode) {
            .serial => b,
            .split, .mono_parallel => .{ mono(a), mono(b) },
            else => mix(a, b, m),
        };
    }
    pub fn tick(s: *Rack, input: [4]f64) [4]f64 {
        var v = input;
        const c = &s.cfg;
        for (&v, 0..) |*x, i| {
            x.* = safe(x.*);
            if (c.colour != 0) {
                const rin: f64 = switch (c.profile) {
                    .four => 1e6,
                    .plus => 18600,
                    else => 0,
                };
                if (rin > 0) x.* *= rin / (rin + c.source_ohms);
                x.* = s.edges[i].run(x.*, s.fs, c.profile);
            }
        }
        const x = S{ v[0], v[1] };
        const k = S{ v[2], v[3] };
        const small = c.profile == .two or c.profile == .pro;
        var a = zero;
        var b = zero;
        if (c.sources == 5) {
            const p = c.patches[0];
            a = mul(mix(x, s.voc.tick(x, s.fs, p), p.wet), p.level);
        } else if (small) {
            a = s.link(0, x, k, c.ab);
        } else switch (c.sources) {
            2 => {
                a = s.link(0, x, k, c.ab);
                b = s.link(1, k, x, c.cd);
            },
            3 => {
                a = s.link(0, x, k, c.ab);
                b = s.link(1, k, x, .split);
            },
            4 => {
                a = s.link(0, x, k, .split);
                b = s.link(1, k, x, .split);
            },
            else => a = s.link(2, x, k, c.join),
        }
        var out = [4]f64{ a[0], a[1], b[0], b[1] };
        for (&out, 0..) |*y, i| {
            y.* = safe(y.* * c.master);
            if (c.colour != 0) {
                const rout: f64 = switch (c.profile) {
                    .four => 2600,
                    .plus => 300,
                    else => 0,
                };
                y.* = s.edges[4 + i].run(y.*, s.fs, c.profile);
                if (c.load_ohms > 0) y.* *= c.load_ohms / (c.load_ohms + rout);
            }
        }
        return out;
    }
};
fn between(v: f64, a: f64, b: f64) bool {
    return std.math.isFinite(v) and v >= a and v <= b;
}
pub fn validate(fs: f64, c: Config) !void {
    if (!between(fs, 8000, 384000)) return error.BadSampleRate;
    if (!between(c.source_ohms, 0, 1e7) or !between(c.load_ohms, 0, 1e8)) return error.BadLoad;
    if (!between(c.feedback, -0.95, 0.95) or !between(c.balance, 0, 1) or !between(c.master, 0, 4) or !between(c.bpm, 30, 300) or c.sources < 1 or c.sources > 5 or c.colour > 1) return error.BadRouting;
    if ((c.profile == .two or c.profile == .pro) and (c.sources != 1 and c.sources != 5 or c.patches[2].kind != .bypass or c.patches[3].kind != .bypass)) return error.TwoSlotProfile;
    if (c.sources == 5 and c.profile == .pro) return error.NoProVocoder;
    for (c.patches) |p| {
        if (!between(p.detune, 0, 1) or !between(p.definition, 0, 1) or !between(p.diffusion2, 0, 1) or !between(p.bass_ratio, 0.25, 3) or !between(p.bandwidth, 100, 20000) or !between(p.primary, -1, 1) or !between(p.secondary, -1, 1)) return error.BadTank;
        if (!between(p.spread, 0, 1) or !between(p.regen, -0.95, 0.95) or !between(p.regen_s[0], 0, 0.8) or !between(p.regen_s[1], 0, 0.8) or @abs(p.regen) + @abs(p.fb) > 1) return error.BadRegen;
        if (!between(p.wet, 0, 1) or !between(p.level, 0, 3) or !between(p.time, 0.0001, 3.6) or !between(p.rate, 0, 40) or !between(p.depth, 0, 1) or !between(p.fb, -0.99, 1) or !between(p.cross, 0, 1) or !between(p.tone, 10, 20000) or !between(p.decay, 0.05, 250) or !between(p.pre, 0, 0.5) or !between(p.drive, 0.1, 32) or !between(p.shift, -24, 24) or !between(p.threshold, 0.00001, 2) or !between(p.attack, 0.0001, 5) or !between(p.release, 0.0001, 10) or !between(p.time_cv, -4, 4) or !between(p.wet_cv, -1, 1)) return error.BadParameter;
    }
}
// Static bank for both native and CLAP hosts. JSON is only a parity fixture.
pub const names = [_][]const u8{
    "Glass Works",
    "Return Path",
    "Folded Room",
    "Moving Walls",
    "Sixteen Bands",
    "Quad Desk",
    "Reverse Field",
    "Paired Sends",
    "Infinite Glass",
    "Twin Mono",
    "Computer Voice",
    "Split Drums",
    "Bench Hall",
    "Stereo Control",
};
pub const presets = [_]Config{
    // Glass Works
    .{
        .profile = .four,
        .patches = .{
            .{
                .kind = .chorus8,
                .wet = 0.62,
                .rate = 0.29,
                .spread = 0.84,
                .depth = 0.68,
                .fb = 0.14,
                .regen = 0.19,
                .regen_s = .{ 0.112, 0.164 },
            },
            .{
                .kind = .large_plate,
                .wet = 0.39,
                .decay = 3.2,
                .pre = 0.022,
                .tone = 7200,
            },
            .{
                .kind = .phaser,
                .wet = 0.7,
                .depth = 0.48,
            },
            .{
                .kind = .dual_delay,
                .wet = 0.38,
                .time = 0.265,
                .fb = 0.38,
                .cross = 0.6,
                .time_cv = 0.6,
            },
        },
        .join = .parallel,
        .balance = 0.28,
        .load_ohms = 47000,
        .master = 0.84,
    },
    // Return Path
    .{
        .profile = .plus,
        .patches = .{
            .{
                .kind = .mod_delay,
                .wet = 0.54,
                .time = 0.165,
                .rate = 0.37,
                .depth = 0.26,
                .fb = 0.18,
                .time_cv = 0.4,
            },
            .{
                .kind = .flange,
                .wet = 0.63,
                .rate = 0.12,
                .depth = 0.71,
                .fb = -0.35,
            },
            .{
                .kind = .van_der_pol,
                .wet = 0.29,
                .drive = 2.9,
                .tone = 5250,
            },
            .{
                .kind = .hall,
                .wet = 0.4,
                .pre = 0.029,
                .decay = 3.8,
                .tone = 5900,
            },
        },
        .ab = .feedback2,
        .feedback = 0.46,
        .balance = 0.58,
        .source_ohms = 150,
        .load_ohms = 47000,
        .master = 0.76,
    },
    // Folded Room
    .{
        .profile = .two,
        .patches = .{
            .{
                .kind = .rotary,
                .wet = 0.47,
                .rate = 0.85,
                .depth = 0.48,
                .fb = 0.1,
            },
            .{
                .kind = .room,
                .wet = 0.37,
                .pre = 0.008,
                .decay = 1.25,
                .tone = 5200,
            },
            .{},
            .{},
        },
        .master = 0.85,
    },
    // Moving Walls
    .{
        .profile = .pro,
        .patches = .{
            .{
                .kind = .chatter,
                .wet = 0.36,
                .time = 0.122,
                .rate = 0.7,
                .depth = 0.69,
                .time_cv = 0.8,
            },
            .{
                .kind = .expert,
                .wet = 0.57,
                .pre = 0.011,
                .decay = 2.7,
                .tone = 7800,
            },
            .{},
            .{},
        },
        .ab = .parallel,
        .balance = 0.64,
        .master = 0.78,
    },
    // Sixteen Bands
    .{
        .profile = .plus,
        .patches = .{
            .{
                .kind = .bypass,
                .wet = 1,
                .drive = 2.2,
                .depth = 0.36,
                .attack = 0.002,
                .release = 0.042,
            },
            .{},
            .{},
            .{},
        },
        .sources = 5,
    },
    // Quad Desk
    .{
        .profile = .four,
        .patches = .{
            .{
                .kind = .gate,
                .wet = 0.66,
                .threshold = 0.03,
            },
            .{
                .kind = .plate,
                .wet = 0.31,
            },
            .{
                .kind = .chorus8,
                .wet = 0.47,
            },
            .{
                .kind = .tempo,
                .wet = 0.4,
                .time = 0.75,
                .fb = 0.27,
            },
        },
        .sources = 4,
        .bpm = 124,
    },
    // Reverse Field
    .{
        .profile = .plus,
        .patches = .{
            .{
                .kind = .reverse2,
                .wet = 0.91,
                .time = 0.62,
                .pre = 0.001,
                .time_cv = 0.5,
            },
            .{
                .kind = .pitch,
                .wet = 0.54,
                .shift = 7,
            },
            .{
                .kind = .gated,
                .wet = 0.8,
                .time = 0.27,
            },
            .{
                .kind = .plate,
                .wet = 0.28,
            },
        },
        .join = .parallel,
        .balance = 0.4,
    },
    // Paired Sends
    .{
        .profile = .plus,
        .patches = .{
            .{
                .kind = .compressor,
                .wet = 0.85,
            },
            .{
                .kind = .eq,
                .wet = 0.8,
                .tone = 1300,
                .depth = 0.65,
            },
            .{
                .kind = .pingpong,
                .wet = 0.53,
            },
            .{
                .kind = .hall,
                .wet = 0.55,
            },
        },
        .sources = 2,
    },
    // Infinite Glass
    .{
        .profile = .pro,
        .patches = .{
            .{
                .kind = .multitap,
                .wet = 0.6,
                .time = 0.742,
                .time_cv = 0.7,
            },
            .{
                .kind = .multi_pitch,
                .wet = 0.35,
                .shift = 0.1,
            },
            .{},
            .{},
        },
        .ab = .feedback1,
        .feedback = 0.46,
    },
    // Twin Mono
    .{
        .profile = .two,
        .patches = .{
            .{
                .kind = .fuzz,
                .wet = 0.39,
            },
            .{
                .kind = .plate,
                .wet = 0.33,
            },
            .{},
            .{},
        },
        .ab = .split,
    },
    // Computer Voice
    .{
        .profile = .two,
        .patches = .{
            .{
                .kind = .bypass,
                .wet = 1,
                .depth = 0.44,
                .drive = 2.7,
                .attack = 0.002,
                .release = 0.038,
            },
            .{},
            .{},
            .{},
        },
        .sources = 5,
    },
    // Split Drums
    .{
        .profile = .plus,
        .patches = .{
            .{
                .kind = .multiband,
                .wet = 0.65,
            },
            .{
                .kind = .room,
                .wet = 0.32,
            },
            .{
                .kind = .nonlin2,
                .wet = 0.7,
            },
            .{
                .kind = .tunable,
                .wet = 0.52,
                .tone = 1050,
            },
        },
        .sources = 3,
    },
    // Bench Hall
    .{
        .profile = .four,
        .patches = .{
            .{
                .kind = .hall,
                .wet = 1,
                .decay = 2.4,
                .pre = 0.017,
                .tone = 6800,
            },
            .{},
            .{},
            .{},
        },
        .colour = 0,
    },
    // Stereo Control
    .{
        .profile = .pro,
        .patches = .{
            .{},
            .{},
            .{},
            .{},
        },
        .colour = 0,
    },
};

test "ECOFX 4 static bank matches every supplied program" {
    const source = [_][]const u8{
        @embedFile("presets/01_Glass_Works.json"),
        @embedFile("presets/02_Return_Path.json"),
        @embedFile("presets/03_Folded_Room.json"),
        @embedFile("presets/04_Moving_Walls.json"),
        @embedFile("presets/05_Sixteen_Bands.json"),
        @embedFile("presets/06_Quad_Desk.json"),
        @embedFile("presets/07_Reverse_Field.json"),
        @embedFile("presets/08_Paired_Sends.json"),
        @embedFile("presets/09_Infinite_Glass.json"),
        @embedFile("presets/10_Twin_Mono.json"),
        @embedFile("presets/11_Computer_Voice.json"),
        @embedFile("presets/12_Split_Drums.json"),
        @embedFile("presets/13_Bench_Hall.json"),
        @embedFile("presets/14_Stereo_Control.json"),
    };
    for (source, presets) |buf, p| {
        const decoded = try std.json.parseFromSlice(Config, std.testing.allocator, buf, .{});
        defer decoded.deinit();
        try std.testing.expectEqualDeep(decoded.value, p);
        try validate(48000, p);
    }
}
const expect = std.testing.expect;
test "all effects render on deterministic input and tail" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    for (std.enums.values(Kind)) |kind| {
        var c = Config{ .profile = .two, .colour = 0 };
        c.patches[0] = .{ .kind = kind, .wet = 1, .time = 0.023, .pre = 0.003, .threshold = 0.05 };
        try validate(48000, c);
        s.init(48000, c);
        var energy: f64 = 0;
        for (0..11000) |i| {
            const t = float(i) / 48000;
            const x = if (i < 4300) 0.3 * sin(441 * t) + 0.2 * sin(6123 * t) else 0;
            const a = s.blocks[0].process(.{ x, -0.4 * x }, both(x), c.patches[0], 48000, 120);
            for (a) |v| {
                try expect(std.math.isFinite(v) and @abs(v) < 30);
                energy += v * v;
            }
        }
        if (energy < 1e-11) std.debug.print("silent {s}\n", .{@tagName(kind)});
        try expect(energy > 1e-11);
    }
}
test "identity, four mono isolation and profile rejection" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    var c = Config{ .sources = 4, .colour = 0 };
    s.init(48000, c);
    const x = [4]f64{ 0.1, 0.2, -0.25, 0.4 };
    const y = s.tick(x);
    for (y, x) |u, v| try expect(@abs(u - v) < 1e-10);
    c.profile = .two;
    try std.testing.expectError(error.TwoSlotProfile, validate(48000, c));
    c.sources = 1;
    c.patches[0].time = 0;
    try std.testing.expectError(error.BadParameter, validate(48000, c));
}
test "feedback junctions differ; clean output never returned" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    var c = Config{ .profile = .two, .colour = 0, .ab = .feedback1 };
    c.patches[0] = .{ .kind = .dual_delay, .time = 0.01, .wet = 0 };
    s.init(48000, c);
    const x = [4]f64{ 1, 0, 0, 0 };
    try expect(s.tick(x)[0] == 0.5 and s.returns[0][0] == 0);
    c.ab = .feedback2;
    s.init(48000, c);
    try expect(s.tick(x)[0] == 0.75);
}
test "echo timing, no pre-echo and polarity" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    for ([_]f64{ 8000, 32000, 44100, 48000, 96000, 192000, 384000 }) |fs| {
        var c = Config{ .profile = .pro, .colour = 0 };
        c.patches[0] = .{ .kind = .dual_delay, .time = 0.01, .depth = 0, .wet = 1, .fb = 0 };
        s.init(fs, c);
        for (0..uint(fs * 0.01) + 1) |i| {
            const y = s.tick(.{ if (i == 0) -0.25 else 0, 0, 0, 0 });
            try expect(@abs(y[0] - (if (i == uint(fs * 0.01)) @as(f64, -0.25) else 0)) < 1e-9);
        }
    }
}
test "vocoder silent carrier with sibilance off and live carrier" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    var c = Config{ .sources = 5, .colour = 0 };
    c.patches[0] = .{ .wet = 1, .depth = 0 };
    s.init(48000, c);
    var e: f64 = 0;
    for (0..2000) |i| {
        const x = 0.2 * sin(float(i) * 0.01);
        const y = s.tick(.{ x, if (i < 1000) 0 else x, 0, 0 });
        if (i < 1000) try expect(y[0] == 0);
        e += y[0] * y[0];
    }
    try expect(e > 0.01);
}
test "all three feedback levels and stressed reverb" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    const c = Config{ .ab = .feedback2, .cd = .feedback1, .join = .feedback1, .feedback = 0.93, .patches = .{ .{ .kind = .hall, .decay = 11 }, .{ .kind = .flange }, .{ .kind = .tube }, .{ .kind = .chorus8 } } };
    s.init(96000, c);
    var peak: f64 = 0;
    for (0..48000) |i| {
        const y = s.tick(.{ if (i < 1000) 0.6 else 0, 0, 0, 0 });
        for (y) |v| {
            try expect(std.math.isFinite(v) and @abs(v) <= 1);
            if (i > 20000) peak = @max(peak, @abs(v));
        }
    }
    try expect(peak > 0);
}
test "inverse expansion raises quiet input and leaves strong input" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    var c = Config{ .profile = .two, .colour = 0 };
    c.patches[0] = .{ .kind = .inverse, .wet = 1, .threshold = 0.1, .attack = 0.0001 };
    s.init(48000, c);
    try expect(s.tick(.{ 0.01, 0, 0, 0 })[0] > 0.01);
    for (0..80) |_| _ = s.tick(.{ 0.2, 0, 0, 0 });
    try expect(@abs(s.tick(.{ 0.2, 0, 0, 0 })[0] - 0.2) < 1e-9);
}

test "ECOFX 4 program change invalidates delay, tape, all-pass and tank history without clearing storage" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    const b = &s.blocks[0];
    const line = &b.lines[0];
    line.data[0] = 0.81;
    line.data[line.data.len - 1] = -0.75;
    b.tank.def[0].data[0] = -0.66;
    b.tank.diff[0][0].data[0] = 0.61;
    b.tank.mem[0][0] = 0.48;
    s.init(384000, presets[12]);
    try expect(line.data[0] == 0.81 and b.tank.mem[0][0] == 0.48);
    try expect(line.read(1.5) == 0);
    line.push(0.5);
    try expect(line.read(1.5) == 0.25);
    s.init(384000, presets[12]);
    // Pass the longest read and both wrap boundaries.
    for (0..57000) |_| {
        const y = s.tick(@splat(0));
        try expect(y[0] == 0 and y[1] == 0);
    }
    line.data[0] = 0.75;
    var tape = Config{ .colour = 0 };
    tape.patches[0] = .{ .kind = .loop, .time = 0.001, .wet = 1, .fb = 0 };
    s.init(8000, tape);
    for (0..17) |i| {
        const y = s.tick(.{ if (i == 0) 0.25 else 0, 0, 0, 0 });
        try expect(y[0] == (if (i == 8) @as(f64, 0.25) else 0));
    }
}

test "ECOFX 4 factory macros are reversible, valid and audible for all primary programs" {
    const s = try std.testing.allocator.create(Rack);
    defer std.testing.allocator.destroy(s);
    for (presets[0..4]) |*base| {
        var reference: [18000]f64 = undefined;
        for (0..8) |i| {
            s.init(48000, base.*);
            var m: [8]f64 = @splat(0.5);
            if (i != 0) m[i] = 0.8;
            s.macros(base, m);
            try validate(48000, s.cfg);
            var change: f64 = 0;
            for (&reference, 0..) |*r, n| {
                const x = 0.3 * sin(float(n) * 0.017);
                const y = s.tick(.{ x, x * -0.5, 0, 0 });
                if (i == 0) r.* = y[0] else change += @abs(y[0] - r.*);
            }
            if (i != 0) try expect(change > 0.001);
            s.macros(base, @splat(0.5));
            try std.testing.expectEqualDeep(base.*, s.cfg);
        }
    }
    try std.testing.expectError(error.BadSampleRate, validate(384001, presets[0]));
    try std.testing.expectError(error.BadSampleRate, validate(7999, presets[0]));
}
