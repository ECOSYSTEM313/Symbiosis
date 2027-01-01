//! Each played Ion P8 voice has four independent two-oscillator boards.
//! Each board has its own multimode filter and VCA. Two shared filters sum
//! their sends. The complete circuit runs at twice the project rate and
//! retains its component tolerances and phases between notes.
const std = @import("std");
const Card = @This();
const Vec = @Vector(4, f32);
const pi = std.math.pi;
pub const waves = [_][]const u8{ "Saw", "Pulse", "Triangle", "Sine", "Saw+Pulse", "Tri+Saw", "Twin saw", "Digital", "Fold", "Shape", "Organ", "Phase" };
pub const filters = [_][]const u8{ "OTA 24", "Ladder", "LP 12", "HP 12", "BP 12", "Morph", "Bypass" };
pub const pair_waves = [_][]const u8{ "Saw", "Pulse", "Blend", "Triangle" };
pub const pair_modes = [_][]const u8{ "Bypass", "Morph", "Band" };
pub const syncs = [_][]const u8{ "Off", "Single", "Pairs" };

// Levels, modulation and balances use 0..1. Frequency and cutoff are Hz.
// The two ends of a balance feed A alone and B alone respectively.
pub const Osc = struct {
    wave: usize = 0,
    hz: f32 = 440,
    shape: f32 = 0.5,
    level: f32 = 0,
    balance: f32 = 0.5,
};
/// The second oscillator, local 12 dB state-variable filter and VCA.
/// Both oscillator levels are independent. The first oscillator's balance
/// pans the filtered pair into the global A and B filter inputs.
pub const Pair = struct {
    hz: f32 = 440,
    wave: usize = 0,
    shape: f32 = 0.5,
    level: f32 = 0,
    follow: bool = false,
    cutoff: f32 = 4000,
    resonance: f32 = 0,
    mode: usize = 0,
    morph: f32 = 0.5,
    gain: f32 = 1,
    drive: f32 = 0,
};
pub const Filter = struct {
    model: usize = 0,
    cutoff: f32 = 4000,
    resonance: f32 = 0.12,
    drive: f32 = 0,
    morph: f32 = 0.5,
};
pub const Config = struct {
    osc: [4]Osc = @splat(.{}),
    pairs: [4]Pair = @splat(.{}),
    filter: [2]Filter = @splat(.{}),
    sync: usize = 0,
    xmod: f32 = 0,
    ring: f32 = 0,
    noise: f32 = 0,
    color: f32 = 0.5,
    noise_balance: f32 = 0.5,
    ring_balance: f32 = 0.5,
    drive: f32 = 0,
    variation: f32 = 0,
    drift: f32 = 0,
    series: bool = false,
    balance: f32 = 0.5,
};

inline fn unit(x: f32) f32 {
    return @min(1, @max(0, x));
}
inline fn mix(x: f32, y: f32, t: f32) f32 {
    return x + t * (y - x);
}
inline fn fract(x: f32) f32 {
    const t = x - @floor(x);
    return if (t < 1) t else 0;
}
inline fn bipolar(seed: *u32) f32 {
    var x = seed.*;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    seed.* = x;
    return @as(f32, @floatFromInt(x >> 8)) * (1.0 / 8388608.0) - 1;
}
// Saturating differential pair, with unity slope at zero and zero slope
// at the two rails. In the mixer, the bias models transistor mismatch.
inline fn sat(x: f32) f32 {
    const v = @min(3, @max(-3, x));
    return v * (27 + v * v) / (27 + 9 * v * v);
}
const Wave = [257]f32;
const sin_wave: Wave = blk: {
    @setEvalBranchQuota(3500);
    var table: Wave = undefined;
    for (0..256) |i| table[i] = @sin(@as(f32, @floatFromInt(i)) * (std.math.tau / 256.0));
    table[256] = table[0];
    break :blk table;
};
// Sweep a cluster of partials through a set of changing resonances. The
// first sample is repeated for branchless interpolation at the wrap.
const bank: [64]Wave = blk: {
    @setEvalBranchQuota(1_000_000);
    var frames: [64]Wave = undefined;
    for (&frames, 0..) |*frame, i| {
        const position = @as(f32, @floatFromInt(i)) / 63;
        var partials: [8]f32 = undefined;
        for (&partials, 0..) |*partial, j| {
            const delta = @as(f32, @floatFromInt(j)) - 7 * position;
            partial.* = (0.25 + 0.6 * position) / (1 + 1.8 * delta * delta);
        }
        var peak: f32 = 0.001;
        for (0..256) |k| {
            var s = 0.78 * sin_wave[k];
            for (partials, 0..) |gain, n| s += gain * sin_wave[(k * (2 + n) + 19 * n * n) % 256];
            frame[k] = s;
            peak = @max(peak, @abs(s));
        }
        frame[256] = frame[0];
        for (frame) |*s| s.* /= peak;
    }
    break :blk frames;
};
inline fn read(w: *const Wave, phase: f32) f32 {
    const x = phase * 256;
    const i: usize = @min(255, @as(usize, @intFromFloat(x)));
    return mix(w[i], w[i + 1], x - @as(f32, @floatFromInt(i)));
}
inline fn sine(phase: f32) f32 {
    return read(&sin_wave, phase);
}
inline fn digital(shape: f32, phase: f32) f32 {
    const frame = 63 * shape;
    const i: usize = @intFromFloat(frame);
    return mix(read(&bank[i], phase), read(&bank[@min(63, i + 1)], phase), frame - @as(f32, @floatFromInt(i)));
}

inline fn blep(p: f32, dt: f32) f32 {
    if (p < dt) {
        const x = p / dt - 1;
        return -x * x;
    }
    if (p > 1 - dt) {
        const x = (p - 1) / dt + 1;
        return x * x;
    }
    return 0;
}
inline fn blamp(p: f32, dt: f32) f32 {
    const dist = @min(p, 1 - p);
    if (dist >= dt) return 0;
    const x = 1 - dist / dt;
    return dt * (1.0 / 6.0) * x * x * x;
}
inline fn saw(p: f32, dt: f32) f32 {
    return 2 * p - 1 - blep(p, dt);
}
inline fn pulse(p: f32, dt: f32, width: f32) f32 {
    const rise: f32 = if (p < width) 2 else 0;
    return rise - 2 * width + blep(p, dt) - blep(fract(p - width), dt);
}
inline fn triangle(p: f32, dt: f32, width: f32) f32 {
    const up = 2 / width;
    const down = 2 / (1 - width);
    const tri = if (p < width) p * up - 1 else (1 - p) * down - 1;
    return tri + (up + down) * (blamp(p, dt) - blamp(fract(p - width), dt));
}
fn sample(wave: usize, shape: f32, p: f32, dt: f32) f32 {
    switch (wave) {
        0 => {
            const a = saw(p, dt);
            return a + (shape - 0.5) * (0.33333334 - a * a);
        },
        1 => return pulse(p, dt, 0.05 + shape * 0.9),
        2 => return triangle(p, dt, 0.08 + shape * 0.84),
        3 => return sine(p) + (shape - 0.5) * 0.6 * sine(fract(2 * p)),
        4 => return mix(saw(p, dt), pulse(p, dt, 0.5), shape),
        5 => return mix(triangle(p, dt, 0.5), saw(p, dt), shape),
        6 => return (saw(p, dt) + 0.85 * saw(fract(p + 0.025 + 0.45 * shape), dt)) * 0.54,
        else => {},
    }
    const fundamental = sine(p);
    const y = switch (wave) {
        7 => digital(shape, p),
        8 => blk: {
            const v = fundamental * (1 + shape * shape * 5);
            break :blk 1 - @abs(v - 4 * @floor((v + 1) * 0.25) - 1);
        },
        9 => blk: {
            const v = fundamental * (1 + 4 * shape);
            const bias = shape * 0.7;
            break :blk 0.8 * (sat(v + bias) - sat(bias));
        },
        10 => 0.59 * fundamental + 0.24 * sine(fract(p * 2)) + 0.32 * mix(sine(fract(3 * p)), sine(fract(4 * p)), shape),
        11 => sine(fract(p + 0.26 * shape * fundamental)),
        else => fundamental,
    };
    // As partials approach the internal Nyquist limit, fade the brightest
    // shapes toward the fundamental before the half-band decimator.
    return mix(y, fundamental, unit((dt - 0.03125) * 16));
}
pub fn preview(wave: usize, shape: f32, phase: f32) f32 {
    return sample(wave, unit(shape), fract(phase), 0);
}

// The second bank uses a bowed charging ramp, an adjustable comparator
// and a local buffered output. The negative pulse and rising ramp
// reinforce each other at the fundamental as the mix is swept.
inline fn pairSample(wave: usize, shape: f32, p: f32, dt: f32) f32 {
    const ramp = saw(p, dt);
    const bowed = ramp + (0.09 + 0.32 * shape) * (0.33333334 - ramp * ramp);
    return switch (wave) {
        1 => -pulse(p, dt, 0.05 + 0.9 * shape),
        2 => mix(bowed, -pulse(p, dt, 0.5), shape),
        3 => triangle(p, dt, 0.12 + 0.76 * shape),
        else => bowed,
    };
}
pub fn pairPreview(wave: usize, shape: f32, phase: f32) f32 {
    return pairSample(wave, unit(shape), fract(phase), 0);
}

// An individual integrator card has its own timing capacitor, charging
// current, pulse comparator, slow thermal cycle and mixer trim.
const Vco = struct {
    wave: usize = 0,
    phase: f32 = 0,
    carry: f32 = 0,
    over: f32 = -1,
    p: Vec = @splat(0),
    target: Vec = @splat(0),
    pitch_trim: f32 = 0,
    width_trim: f32 = 0,
    level_trim: f32 = 0,
    heat_phase: f32 = 0,
    heat_hz: f32 = 0,

    fn setup(o: *Vco, seed: *u32) void {
        o.pitch_trim = bipolar(seed) * 5.5;
        o.width_trim = bipolar(seed) * 0.025;
        o.level_trim = bipolar(seed) * 0.053;
        o.heat_phase = 0.5 + 0.5 * bipolar(seed);
        o.heat_hz = 0.17 + 0.105 * bipolar(seed);
    }
    fn update(o: *Vco, spec: Osc, age: f32, drift: f32, rate: f32, elapsed: f32, first: bool) void {
        o.heat_phase = fract(o.heat_phase + elapsed * o.heat_hz);
        const cents = o.pitch_trim * age + 8 * drift * sine(o.heat_phase);
        const hz = @min(0.23 * rate, @max(0, spec.hz) * @exp2(cents / 1200));
        const gain = unit(spec.level) * (1 + age * o.level_trim);
        o.wave = spec.wave;
        o.target = .{ hz / rate, unit(spec.shape + age * o.width_trim), gain, 0 };
        if (first) o.p = o.target;
    }
    inline fn step(o: *Vco, comptime secondary: bool, fm: f32, reset: f32) f32 {
        const waveFn = if (secondary) pairSample else sample;
        o.p += (o.target - o.p) * @as(Vec, @splat(0.125));
        const dt = @min(0.24, @max(0, o.p[0] * (1 + fm)));
        const p = o.phase;
        var y = waveFn(o.wave, o.p[1], p, dt) + o.carry;
        o.carry = 0;
        const next = p + dt;
        o.over = -1;
        if (reset >= 0) {
            // The master edge splits the tick into pre- and post-reset
            // pieces. Deposit the BLEP for that jump on the two neighbours.
            const until = 1 - reset;
            const edge = fract(p + until * dt);
            const jump = 0.5 * (waveFn(o.wave, o.p[1], 0, 0) - waveFn(o.wave, o.p[1], edge, 0));
            y += jump * reset * reset;
            o.carry = -jump * until * until;
            o.phase = reset * dt;
            o.over = reset; // propagate a master reset to the local follower
        } else if (next >= 1) {
            o.phase = next - 1;
            o.over = if (dt > 0) unit(o.phase / dt) else 0;
        } else o.phase = next;
        return y;
    }
};

// Four trapezoidal conductance/capacitance cells for the OTA and ladder.
// The two-integrator modes share their low, band and high taps.
const Vcf = struct {
    model: usize = 6,
    z: Vec = @splat(0),
    p: Vec = @splat(0),
    target: Vec = @splat(0),
    cap: Vec = @splat(0),
    freq_trim: f32 = 0,
    res_trim: f32 = 0,
    drive: f32 = 1,
    level: f32 = 1,
    resonance: f32 = 0,
    morph: f32 = 0,
    last: f32 = 0,
    fade: f32 = 0,

    fn setup(v: *Vcf, seed: *u32) void {
        v.freq_trim = 0.13 * bipolar(seed);
        v.res_trim = 0.08 * bipolar(seed);
        inline for (0..4) |i| v.cap[i] = 0.068 * bipolar(seed);
    }
    fn update(v: *Vcf, cfg: Filter, age: f32, rate: f32, first: bool) void {
        v.configure(cfg, age, rate, first, @min(6, cfg.model));
    }
    fn configure(v: *Vcf, cfg: Filter, age: f32, rate: f32, first: bool, model: usize) void {
        const changed = model != v.model;
        if (changed) {
            v.z = @splat(0);
            v.model = model;
            if (!first) v.fade = 1;
        }
        if (model == 6) return;
        const cutoff = @min(0.225 * rate, @max(8, cfg.cutoff) * (1 + age * v.freq_trim));
        const g = @tan(pi * cutoff / rate);
        const res = unit(cfg.resonance * (1 + age * v.res_trim));
        v.drive = 1 + 4.5 * unit(cfg.drive);
        v.level = 1 / (1 + 1.65 * unit(cfg.drive));
        if (model < 2) {
            v.resonance = 3.89 * res;
            inline for (0..4) |i| v.target[i] = g / (1 + g + age * v.cap[i]);
        } else {
            const k = 2 - 1.85 * res;
            const a = 1 / (1 + g * (g + k));
            v.target = .{ a, g * a, g * g * a, k };
            v.morph = 2 * unit(cfg.morph);
        }
        if (changed or first) v.p = v.target;
    }

    fn pole4(v: *Vcf, input: f32, comptime ladder: bool) f32 {
        const h = v.p;
        // Eliminate the instantaneous four-pole feedback path using the
        // trapezoidal small-signal gains, then integrate the limited currents.
        const s = (@as(Vec, @splat(1)) - h) * v.z;
        const history = ((s[0] * h[1] + s[1]) * h[2] + s[2]) * h[3] + s[3];
        const k = v.resonance;
        const gain = if (ladder) 1 + 0.8 * k else 1 + 0.17 * k;
        var y = (input * gain - k * history) / (1 + k * h[0] * h[1] * h[2] * h[3]);
        inline for (0..4) |i| {
            const cap = v.z[i];
            // A ladder cell draws two opposing transistor currents. An
            // OTA limits a single differential current into its capacitor.
            const current = if (ladder) sat(y) - sat(cap) else sat(y - cap);
            const delta = h[i] * current;
            y = cap + delta;
            v.z[i] = y + delta;
        }
        return y;
    }
    fn pole2(v: *Vcf, input: f32) f32 {
        const a = v.p;
        const x = sat(input);
        const delta = x - v.z[1];
        const bp = a[0] * v.z[0] + a[1] * delta;
        const lp = v.z[1] + a[1] * v.z[0] + a[2] * delta;
        v.z[0] = 2 * bp - v.z[0];
        v.z[1] = 2 * lp - v.z[1];
        const hp = x - a[3] * bp - lp;
        return switch (v.model) {
            2 => lp,
            3 => hp,
            4 => bp,
            // The local board fades through a notch. Low and high cancel
            // at cutoff when the pot reaches its center point.
            7 => if (v.morph < 1) lp + hp * v.morph else hp + lp * (2 - v.morph),
            else => if (v.morph < 1) mix(lp, bp, v.morph) else mix(bp, hp, v.morph - 1),
        };
    }
    inline fn step(v: *Vcf, x: f32) f32 {
        v.p += (v.target - v.p) * @as(Vec, @splat(0.125));
        const y = if (v.model == 6) x else blk: {
            const driven = x * v.drive;
            const out = switch (v.model) {
                0 => v.pole4(driven, false),
                1 => v.pole4(driven, true),
                else => v.pole2(driven),
            };
            break :blk sat(out) * v.level;
        };
        v.last = mix(y, v.last, v.fade);
        v.fade = @max(0, v.fade - 1.0 / 80.0);
        return v.last;
    }
};

const Board = struct {
    primary: Vco = .{},
    secondary: Vco = .{},
    filter: Vcf = .{},
    follow: bool = false,
    buffer: f32 = 0,
    controls: Vec = @splat(0),
    target: Vec = @splat(0),

    fn update(board: *Board, osc: Osc, pair: Pair, age: f32, drift: f32, rate: f32, elapsed: f32, first: bool) void {
        board.primary.update(osc, age, drift, rate, elapsed, first);
        board.secondary.update(.{ .wave = pair.wave, .hz = pair.hz, .shape = pair.shape, .level = pair.level }, age, drift, rate, elapsed, first);
        board.follow = pair.follow;
        const model: usize = switch (pair.mode) {
            1 => 7,
            2 => 4,
            else => 6,
        };
        board.filter.configure(.{ .cutoff = pair.cutoff, .resonance = pair.resonance, .drive = pair.drive, .morph = pair.morph }, age, rate, first, model);
        const position = unit(osc.balance);
        const pole = 26000 * (1 + age * board.filter.cap[0]);
        board.target = .{ @sqrt(1 - position), @sqrt(position), unit(pair.gain), 1 - @exp(-2 * pi * pole / rate) };
        if (first) board.controls = board.target;
    }
    inline fn step(board: *Board, primary: f32) f32 {
        board.controls += (board.target - board.controls) * @as(Vec, @splat(0.125));
        // Keep the second integrator running when its mixer level is zero.
        const second = board.secondary.step(true, 0, if (board.follow) board.primary.over else -1);
        board.buffer += board.controls[3] * (second - board.buffer);
        const sum = primary * board.primary.p[2] + board.buffer * board.secondary.p[2];
        return board.filter.step(sum) * board.controls[2];
    }
};

boards: [4]Board = @splat(.{}),
vcf: [2]Vcf = @splat(.{}),
first: bool = true,
frames: u32 = 0,
sync: usize = 0,
xmod: f32 = 0,
series: bool = false,
rng: u32 = 1,
color: f32 = 0,
noise_lp: f32 = 0,
noise_gain: f32 = 0,
bias_trim: f32 = 0,
bias: f32 = 0,
zero: f32 = 0,
drive: f32 = 0,
level: f32 = 1,
input: Vec = @splat(0),
output: Vec = @splat(0),
dc: f32 = 0,
dc_k: f32 = 0,
decimator: HalfBand = .{},

pub fn init(card: *Card, seed: u32) void {
    card.* = .{ .rng = if (seed == 0) 0x6e624eb7 else seed };
    card.bias_trim = 0.12 * bipolar(&card.rng);
    for (&card.boards) |*b| b.primary.setup(&card.rng);
    for (&card.vcf) |*v| v.setup(&card.rng);
    var local = card.rng;
    for (&card.boards, 0..) |*b, i| {
        b.secondary.setup(&local);
        b.secondary.phase = 0.08 + 0.075 * @as(f32, @floatFromInt(i));
        b.filter.setup(&local);
    }
}

// Sample rate is the host rate. The design control interval is sixteen
// output frames. The audio loop below does no coefficient design.
pub fn update(card: *Card, config: *const Config, sample_rate: f32) void {
    const rate = 2 * @max(4000, sample_rate);
    const age = unit(config.variation);
    const elapsed = @as(f32, @floatFromInt(card.frames)) * 2 / rate;
    card.frames = 0;
    for (&card.boards, config.osc, config.pairs) |*board, osc, pair| board.update(osc, pair, age, unit(config.drift), rate, elapsed, card.first);
    for (&card.vcf, config.filter) |*v, spec| v.update(spec, age, rate, card.first);
    card.sync = config.sync;
    card.series = config.series;
    card.xmod = 0.95 * unit(config.xmod);
    card.bias = age * card.bias_trim;
    card.zero = sat(card.bias);
    card.drive = 0.4 + 1.1 * unit(config.drive);
    card.level = 1 / (1 + 1.3 * unit(config.drive));
    const balance = unit(config.balance);
    const rb = unit(config.ring_balance);
    const nb = unit(config.noise_balance);
    card.input = .{ unit(config.ring) * @sqrt(1 - rb), unit(config.ring) * @sqrt(rb), unit(config.noise) * @sqrt(1 - nb), unit(config.noise) * @sqrt(nb) };
    card.output = .{ @sqrt(1 - balance), @sqrt(balance), 0, 0 };
    const hz = 110 * @exp2(unit(config.color) * 7.65);
    card.color = 1 - @exp(-2 * pi * hz / rate);
    card.noise_gain = 0.74 * @sqrt((2 - card.color) / card.color);
    card.dc_k = 1 - @exp(-2 * pi * 12 / (0.5 * rate));
    card.first = false;
}

fn inner(card: *Card) f32 {
    var raw: [4]f32 = undefined;
    var a: f32 = 0;
    var b: f32 = 0;
    for (&card.boards, 0..) |*board, i| {
        const master: usize = if (card.sync == 2 and i >= 2) 2 else 0;
        const slave = master != i;
        const mod = if (slave) raw[master] * card.xmod else 0;
        const reset = if (slave and card.sync != 0) card.boards[master].primary.over else -1;
        raw[i] = board.primary.step(false, mod, reset);
        const s = board.step(raw[i]);
        a += s * board.controls[0];
        b += s * board.controls[1];
    }
    const ring = raw[0] * raw[1];
    card.noise_lp += card.color * (bipolar(&card.rng) - card.noise_lp);
    const noise = sat(card.noise_lp * card.noise_gain);
    a += card.input[0] * ring + card.input[2] * noise;
    b += card.input[1] * ring + card.input[3] * noise;
    const first_out = card.vcf[0].step(sat(a * card.drive + card.bias) - card.zero);
    const direct = sat(b * card.drive + card.bias) - card.zero;
    const second_out = card.vcf[1].step(if (card.series) direct + first_out else direct);
    return (card.output[0] * first_out + card.output[1] * second_out) * card.level;
}

// 19-tap symmetric Blackman-windowed half-band. Only the nonzero taps
// survive downsampling. The group delay is 4.5 output samples.
const HalfBand = struct {
    even: [5]f32 = @splat(0),
    odd: [10]f32 = @splat(0),
    fn push(h: *HalfBand, a: f32, b: f32) f32 {
        @memmove(h.even[1..], h.even[0..4]);
        @memmove(h.odd[1..], h.odd[0..9]);
        h.even[0] = a;
        h.odd[0] = b;
        var y = 0.5 * h.even[4];
        inline for ([_]f32{ 0.3057872, -0.0731545, 0.0216543, -0.00461227, 0.00032528 }, 0..) |weight, i| y += weight * (h.odd[i] + h.odd[9 - i]);
        return y;
    }
};

pub fn tick(card: *Card) f32 {
    card.frames +%= 1;
    const a = card.inner();
    const b = card.inner();
    const x = card.decimator.push(a, b);
    card.dc += card.dc_k * (x - card.dc);
    return x - card.dc;
}

test "Ion P8 card boots and previews every oscillator" {
    var card: Card = .{};
    card.init(1);
    try std.testing.expectEqual(0, card.tick());
    var cfg = Config{};
    cfg.osc[0].level = 1;
    card.update(&cfg, 48000);
    for (0..32) |_| try std.testing.expect(std.math.isFinite(card.tick()));
    for (0..waves.len) |i| {
        for ([_]f32{ -1.0e-10, 0, 0.1, 0.5, 0.99999994, 1, 1.01 }) |p| {
            const s = preview(i, p, p);
            try std.testing.expect(std.math.isFinite(s) and @abs(s) <= 2);
        }
    }
}

fn sineTest() Config {
    var cfg = Config{};
    cfg.filter = @splat(.{ .model = 6 });
    cfg.osc[0] = .{ .hz = 300, .wave = 3, .level = 0.8 };
    return cfg;
}
fn amplitude(c: *Card, cfg: *const Config, rate: f32, frames: usize) f32 {
    var energy: f32 = 0;
    for (0..frames) |i| {
        if (i % 16 == 0) c.update(cfg, rate);
        const x = c.tick();
        if (i >= frames / 2) energy += x * x;
    }
    return @sqrt(energy * 2 / @as(f32, @floatFromInt(frames)));
}

test "Ion P8 circuit tracks sample rate, independent VCO tuning, sync edges and pairing" {
    for ([_]usize{ 44100, 48000, 96000 }) |rate| {
        var c: Card = .{};
        c.init(27);
        const cfg = sineTest();
        c.update(&cfg, @floatFromInt(rate));
        var up: usize = 0;
        var last: f32 = 0;
        for (0..rate / 10) |_| {
            const x = c.tick();
            if (last < 0 and x >= 0) up += 1;
            last = x;
        }
        try std.testing.expect(up >= 29 and up <= 31);
    }
    var cfg = sineTest();
    cfg.osc[1].hz = 525;
    cfg.osc[2].hz = 780;
    cfg.osc[3].hz = 930;
    cfg.sync = 2;
    var c: Card = .{};
    c.init(21);
    _ = amplitude(&c, &cfg, 48000, 163);
    // 3 output samples after the VCO 1 edge. VCO 4 instead follows VCO 3.
    try std.testing.expectApproxEqAbs(525.0 * 3.0 / 48000.0, c.boards[1].primary.phase, 0.0001);
    try std.testing.expectApproxEqAbs(930.0 * (163.0 / 48000.0 - 2.0 / 780.0), c.boards[3].primary.phase, 0.0001);
    cfg.sync = 1;
    c.init(21);
    _ = amplitude(&c, &cfg, 48000, 163);
    try std.testing.expectApproxEqAbs(930.0 * 3.0 / 48000.0, c.boards[3].primary.phase, 0.0001);
}

test "Ion P8 component offsets repeat per card with stable calibration and slow thermal drift" {
    var a: Card = .{};
    var b: Card = .{};
    var cfg = sineTest();
    cfg.filter[0].model = 0;
    cfg.filter[0].cutoff = 370;
    cfg.filter[0].resonance = 0.67;
    for ([_]f32{ 0, 1 }) |age| {
        a.init(221);
        b.init(111);
        cfg.variation = age;
        a.update(&cfg, 48000);
        b.update(&cfg, 48000);
        var difference: f32 = 0;
        for (0..8192) |_| difference += @abs(a.tick() - b.tick());
        try std.testing.expect(if (age == 0) difference == 0 else difference > 1);
        try std.testing.expect((a.vcf[0].p[0] != b.vcf[0].p[0]) == (age > 0));
    }
    cfg.drift = 1;
    a.init(5532);
    b.init(5532);
    a.update(&cfg, 48000);
    const start = a.boards[0].primary.target[0];
    for (0..128) |_| {
        a.update(&cfg, 48000);
        b.update(&cfg, 48000);
        b.update(&cfg, 48000);
        for (0..16) |_| try std.testing.expectEqual(a.tick(), b.tick());
    }
    try std.testing.expect(a.boards[0].primary.target[0] != start);
}

fn response(model: usize, hz: f32, morph: f32) f32 {
    var v: Vcf = .{};
    v.update(.{ .model = model, .cutoff = 1000, .resonance = 0.4, .morph = morph }, 0, 96000, true);
    var e: f32 = 0;
    for (0..4800) |i| {
        const y = v.step(0.04 * sine(fract(@as(f32, @floatFromInt(i)) * (hz / 96000))));
        if (i >= 2400) e += y * y;
    }
    return @sqrt(e / 2400);
}

test "Ion P8 VCF differentiates OTA and ladder slopes, resonant gain and continuously connected taps" {
    const ota = response(0, 200, 0);
    const ladder = response(1, 200, 0);
    try std.testing.expect(ladder > 1.5 * ota and ota > 0);
    try std.testing.expect(response(0, 5000, 0) < ota * 0.02);
    try std.testing.expect(response(1, 5000, 0) < ladder * 0.02);
    try std.testing.expect(response(2, 5000, 0) > response(0, 5000, 0) * 6);
    try std.testing.expect(response(3, 5000, 0) > response(3, 100, 0) * 20);
    try std.testing.expect(response(4, 1000, 0) > response(4, 100, 0) * 3);
    for (0..3) |k| {
        const position = @as(f32, @floatFromInt(k)) * 0.5;
        try std.testing.expectApproxEqAbs(response(([_]usize{ 2, 4, 3 })[k], 800, 0), response(5, 800, position), 0.00001);
    }
}

test "Ion P8 dual routing and independent balanced noise and ring buses" {
    var c: Card = .{};
    var cfg = sineTest();
    cfg.osc[0].balance = 0;
    cfg.balance = 1;
    c.init(2);
    try std.testing.expectEqual(0, amplitude(&c, &cfg, 48000, 2048));
    cfg.series = true;
    try std.testing.expect(amplitude(&c, &cfg, 48000, 2048) > 0.1);
    cfg.osc[0].level = 0;
    cfg.series = false;
    cfg.ring = 1;
    cfg.osc[1] = .{ .hz = 715, .wave = 3 };
    cfg.ring_balance = 1;
    c.init(2);
    try std.testing.expect(amplitude(&c, &cfg, 48000, 2048) > 0.1);
    cfg.ring_balance = 0;
    cfg.noise = 1;
    cfg.noise_balance = 0;
    c.init(2);
    try std.testing.expectEqual(0, amplitude(&c, &cfg, 48000, 2048));
    cfg.noise_balance = 1;
    try std.testing.expect(amplitude(&c, &cfg, 48000, 2048) > 0.1);
}

test "Ion P8 saturated oscillator and dual filter extremes are bounded at varied host rates" {
    var c: Card = .{};
    c.init(773);
    var cfg = Config{ .sync = 1, .xmod = 1, .noise = 1, .drive = 1, .ring = 1, .variation = 1, .drift = 1 };
    for ([_]f32{ 8000, 44100, 96000, 192000 }) |rate| {
        for (0..waves.len * filters.len) |j| {
            cfg.sync = j % 3;
            cfg.series = j % 2 == 0;
            for (&cfg.osc, 0..) |*o, i| o.* = .{
                .hz = ([_]f32{ 30, 511, 7000, 500000 })[i],
                .level = 1,
                .wave = (i + j) % waves.len,
                .shape = if (i % 2 == 0) 0 else 1,
            };
            for (&cfg.pairs, 0..) |*pair, i| pair.* = .{
                .hz = ([_]f32{ 157, 994, 34000, 73 })[i],
                .wave = (j + i) % pair_waves.len,
                .mode = 1 + (j + i) % 2,
                .follow = (j + i) % 3 == 0,
                .level = 1,
                .drive = 1,
                .cutoff = if ((j + i) % 2 == 0) 19000 else 20,
                .resonance = 1,
                .shape = if (j % 2 == 0) 0 else 1,
                .morph = 0.5 * @as(f32, @floatFromInt((j + i) % 3)),
            };
            for (&cfg.filter, 0..) |*v, i| v.* = .{
                .model = (j + i) % filters.len,
                .cutoff = if ((j + i) % 2 == 0) 20 else 22000,
                .resonance = 1,
                .drive = 1,
            };
            for (0..128) |i| {
                if (i % 16 == 0) c.update(&cfg, rate);
                const x = c.tick();
                try std.testing.expect(std.math.isFinite(x) and @abs(x) < 4);
            }
        }
    }
}

test "Ion P8 eight oscillator fundamentals sound together and each local VCA owns just its pair" {
    const pitches = [_]f32{ 190, 230, 310, 370, 430, 470, 610, 670 };
    var cfg = sineTest();
    for (&cfg.osc, &cfg.pairs, 0..) |*o, *pair, i| {
        o.* = .{ .hz = pitches[2 * i], .wave = 3, .level = 0.14 };
        pair.* = .{ .hz = pitches[2 * i + 1], .wave = 3, .level = 0.16 };
    }
    var c: Card = .{};
    c.init(17);
    for (0..5) |muted| {
        for (&cfg.pairs, 0..) |*pair, i| pair.gain = if (muted == i) 0 else 1;
        // Settle the gain interpolation and the output coupling capacitor.
        _ = amplitude(&c, &cfg, 48000, 2048);
        var real: [8]f32 = @splat(0);
        var imag: [8]f32 = @splat(0);
        for (0..4800) |i| {
            if (i % 16 == 0) c.update(&cfg, 48000);
            const x = c.tick();
            for (pitches, 0..) |hz, j| {
                const p = @as(f32, @floatFromInt(i)) * (hz / 48000);
                real[j] += x * sine(fract(p));
                imag[j] += x * sine(fract(p + 0.25));
            }
        }
        for (0..8) |i| {
            const magnitude = @sqrt(real[i] * real[i] + imag[i] * imag[i]) / 2400;
            if (muted == i / 2) {
                try std.testing.expect(magnitude < 0.002);
            } else try std.testing.expect(magnitude > 0.035);
        }
    }
}

fn localResponse(hz: f32, mode: usize, morph: f32) f32 {
    var board: Board = .{};
    board.update(.{}, .{ .mode = mode, .morph = morph, .cutoff = 1000, .resonance = 0.3 }, 0, 0, 96000, 0, true);
    var energy: f32 = 0;
    for (0..4800) |i| {
        const x = 0.04 * sine(fract(@as(f32, @floatFromInt(i)) * (hz / 96000)));
        const y = board.filter.step(x);
        if (i >= 2400) energy += y * y;
    }
    return @sqrt(energy / 2400);
}

test "Ion P8 local filter pans through a notch with a separate band-pass tap" {
    const low = localResponse(100, 1, 0);
    const high = localResponse(5000, 1, 1);
    try std.testing.expect(low > 0.02 and high > 0.02);
    try std.testing.expect(localResponse(5000, 1, 0) < low / 10);
    try std.testing.expect(localResponse(100, 1, 1) < high / 10);
    const notch = localResponse(1000, 1, 0.5);
    try std.testing.expect(notch < 0.0001);
    try std.testing.expect(localResponse(100, 1, 0.5) > 0.02);
    try std.testing.expect(localResponse(5000, 1, 0.5) > 0.02);
    try std.testing.expect(localResponse(1000, 2, 0.5) > 0.018);
    try std.testing.expect(localResponse(1000, 0, 0.5) > 0.02);
}

test "Ion P8 second integrators stay independent, follow sync through both tiers and vary per board" {
    var cfg = sineTest();
    cfg.sync = 1;
    cfg.osc[1].hz = 213;
    cfg.pairs[0] = .{ .hz = 510, .follow = true, .level = 1, .wave = 1 };
    cfg.pairs[1] = .{ .hz = 387, .follow = true };
    cfg.pairs[2] = .{ .hz = 411, .follow = false };
    var c: Card = .{};
    c.init(200);
    const initial = c.boards[2].secondary.phase;
    _ = amplitude(&c, &cfg, 48000, 163);
    const elapsed = 3.0 / 48000.0;
    try std.testing.expectApproxEqAbs(510 * elapsed, c.boards[0].secondary.phase, 0.0001);
    try std.testing.expectApproxEqAbs(387 * elapsed, c.boards[1].secondary.phase, 0.0001);
    try std.testing.expectApproxEqAbs(fract(initial + 411.0 * 163.0 / 48000.0), c.boards[2].secondary.phase, 0.0001);
    cfg.variation = 1;
    cfg.drift = 1;
    cfg.pairs = @splat(.{ .hz = 300, .wave = 1, .level = 0.4, .mode = 1 });
    c.update(&cfg, 48000);
    for (&c.boards) |*board| {
        try std.testing.expect(board.primary.pitch_trim != board.secondary.pitch_trim);
        try std.testing.expect(board.primary.heat_hz != board.secondary.heat_hz);
    }
    try std.testing.expect(c.boards[0].secondary.target[0] != c.boards[1].secondary.target[0]);
    try std.testing.expect(c.boards[0].secondary.target[1] != c.boards[1].secondary.target[1]);
    try std.testing.expect(c.boards[0].filter.p[0] != c.boards[1].filter.p[0]);
    for (0..pair_waves.len) |wave| {
        try std.testing.expect(pairPreview(wave, 0.1, 0.25) != pairPreview(wave, 0.9, 0.25));
    }
}
