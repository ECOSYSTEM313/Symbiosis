//! Nimbus: giant 8-voice polyphonic ambient pad synthesizer.
//! Combines 4-corner 2D Vector & WaveScan synthesis with automated Lissajous
//! orbit, Hydrasynth-style phase-difference comb warp, SOMA Lyra-8 cross-FM,
//! Prophet-6 per-voice analog drift, MPE / polyphonic aftertouch expression,
//! a ZDF 4-pole analog ladder filter, a 3-bandpass A-E-I-O-U vowel formant
//! morph filter, Juno-style stereo BBD ensemble chorus, ambient shimmer bloom,
//! and physically modelled analog circuitry color flavors.
const std = @import("std");
const midi = @import("midi");
const fx = @import("fx");
const studio = fx.studio;
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Voices = @import("voices.zig");
const Param = Module.Param;
const Pair = sig.Pair;
const both = sig.both;
const Nimbus = @This();
const tau: f32 = std.math.tau;

const Vec4 = @Vector(4, f32);

pub const waves = [_][]const u8{
    "Warm Saw",
    "Glass Bell",
    "Choir",
    "Shimmer 5th",
    "Hollow Pulse",
    "String Ens",
    "Drawbar",
    "Sub Drone",
};

pub const colors = [_][]const u8{
    "Clean",
    "Triode",
    "1073 Class-A",
    "Vari-Mu",
    "Germanium",
};

const Id = enum {
    voices,
    corner_a,
    corner_b,
    corner_c,
    corner_d,
    vec_x,
    vec_y,
    orbit,
    orbit_hz,
    warp,
    cross_fm,
    detune,
    drift,
    cutoff,
    reso,
    key_track,
    f_env_amt,
    vowel,
    vowel_mix,
    attack,
    decay,
    sustain,
    release,
    f_attack,
    f_decay,
    f_sustain,
    f_release,
    lfo_hz,
    lfo_cut,
    lfo_vowel,
    chorus,
    shimmer,
    color,
    spread,
    bend,
    press,
    volume,
};

fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
fn range(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}

pub const params = blk: {
    const all = std.enums.EnumArray(Id, Param).init(.{
        .voices = .{ .name = "VOICES", .min = 1, .max = sig.voices, .initial = 8, .fixed = true },
        .corner_a = choice("CORNER A", &waves, 0),
        .corner_b = choice("CORNER B", &waves, 1),
        .corner_c = choice("CORNER C", &waves, 2),
        .corner_d = choice("CORNER D", &waves, 3),
        .vec_x = knob("VECTOR X", 50),
        .vec_y = knob("VECTOR Y", 50),
        .orbit = knob("ORBIT", 42),
        .orbit_hz = .{ .name = "ORBIT HZ", .min = 2, .max = 200, .initial = 14, .log = true, .digits = 2 },
        .warp = knob("WARP", 18),
        .cross_fm = knob("CROSS FM", 10),
        .detune = range("DETUNE", 0, 50, 14),
        .drift = knob("DRIFT", 30),
        .cutoff = curved("CUTOFF", 40, 18000, 2200),
        .reso = knob("RESO", 24),
        .key_track = knob("KEY TRK", 45),
        .f_env_amt = range("F ENV", -100, 100, 42),
        .vowel = knob("VOWEL", 25),
        .vowel_mix = knob("VOWEL MIX", 22),
        .attack = curved("ATTACK", 5, 15000, 850),
        .decay = curved("DECAY", 20, 15000, 1800),
        .sustain = knob("SUSTAIN", 82),
        .release = curved("RELEASE", 20, 20000, 2600),
        .f_attack = curved("F ATTACK", 5, 15000, 1100),
        .f_decay = curved("F DECAY", 20, 15000, 2400),
        .f_sustain = knob("F SUST", 55),
        .f_release = curved("F REL", 20, 20000, 3200),
        .lfo_hz = .{ .name = "LFO HZ", .min = 3, .max = 800, .initial = 28, .log = true, .digits = 2 },
        .lfo_cut = knob("LFO CUT", 15),
        .lfo_vowel = knob("LFO VOWEL", 18),
        .chorus = knob("CHORUS", 55),
        .shimmer = knob("SHIMMER", 32),
        .color = choice("COLOR", &colors, 1),
        .spread = knob("SPREAD", 75),
        .bend = range("BEND", 0, 24, 2),
        .press = knob("PRESS", 45),
        .volume = knob("VOLUME", 72),
    });
    break :blk all.values;
};

// 8 comptime-generated band-limited pad wavetables (256 samples each).
const table_size: usize = 256;
const table_mask: usize = table_size - 1;
const wavetables: [waves.len][table_size]f32 align(64) = buildWavetables();

fn buildWavetables() [waves.len][table_size]f32 {
    @setEvalBranchQuota(120000);
    var t: [waves.len][table_size]f32 = undefined;
    for (0..table_size) |i| {
        const ph = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(table_size));
        const p = tau * ph;

        // 0: Warm Analog Saw (12 harmonics with gentle Gibbs roll-off)
        var saw: f32 = 0;
        for (1..13) |h| {
            const hf: f32 = @floatFromInt(h);
            saw += (@sin(p * hf) / hf) * (1.0 - hf / 16.0);
        }
        t[0][i] = saw * 0.56;

        // 1: Glassy D-50 / FM Bell (1, 2, 3, 5, 7, 9)
        t[1][i] = 0.45 * @sin(p) + 0.22 * @sin(p * 2) + 0.16 * @sin(p * 3) + 0.10 * @sin(p * 5) + 0.06 * @sin(p * 7) + 0.03 * @sin(p * 9);

        // 2: Hollow Formant / Choir Cluster
        t[2][i] = 0.44 * @sin(p) + 0.28 * @sin(p * 3) + 0.22 * @sin(p * 4) + 0.14 * @sin(p * 6) + 0.06 * @sin(p * 8);

        // 3: Shimmer 5th / Ambient Bed (1, 2, 3, 4, 6)
        t[3][i] = 0.42 * @sin(p) + 0.30 * @sin(p * 2) + 0.20 * @sin(p * 3) + 0.14 * @sin(p * 4) + 0.08 * @sin(p * 6);

        // 4: Hollow Pulse (odd harmonics 1, 3, 5, 7, 9)
        var pulse: f32 = 0;
        for ([_]f32{ 1, 3, 5, 7, 9, 11 }) |hf| pulse += (@sin(p * hf) / hf) * (1.0 - hf / 15.0);
        t[4][i] = pulse * 0.68;

        // 5: Solina / CS-80 String Ensemble (saw + soft octave)
        t[5][i] = t[0][i] * 0.72 + 0.28 * @sin(p * 2 + 0.4) + 0.14 * @sin(p * 4 + 1.1);

        // 6: Organ Drawbar Bed (8', 4', 2-2/3', 2', 1-3/5')
        t[6][i] = 0.40 * @sin(p) + 0.26 * @sin(p * 2) + 0.16 * @sin(p * 3) + 0.14 * @sin(p * 4) + 0.09 * @sin(p * 5);

        // 7: Deep Sub + Twelfth Drone
        t[7][i] = 0.62 * @sin(p) + 0.20 * @sin(p * 2) + 0.18 * @sin(p * 3) + 0.05 * @sin(p * 5);
    }
    return t;
}

inline fn lookupTable(bank: usize, phase_01: f32) f32 {
    const turn = phase_01 - @floor(phase_01);
    // Just below a whole number the rest rounds up to one, which is past the table,
    // and what is no number at all has no place in it either.
    const wrapped = if (turn >= 0 and turn < 1) turn else 0;
    const scaled = wrapped * @as(f32, @floatFromInt(table_size));
    const idx_a: usize = @intFromFloat(scaled);
    const idx_b = (idx_a + 1) & table_mask;
    const frac = scaled - @as(f32, @floatFromInt(idx_a));
    const row = &wavetables[bank];
    return row[idx_a] + frac * (row[idx_b] - row[idx_a]);
}

inline fn soft(x: f32) f32 {
    const u = std.math.clamp(x, -3.0, 3.0);
    return u * (27.0 + u * u) / (27.0 + 9.0 * u * u);
}

// 5 Vowel formant frequencies (A, E, I, O, U) for F1, F2, F3.
const vowel_f1 = [5]f32{ 730, 530, 270, 570, 300 };
const vowel_f2 = [5]f32{ 1090, 1840, 2290, 840, 870 };
const vowel_f3 = [5]f32{ 2440, 2480, 3010, 2410, 2240 };

const Adsr = struct {
    stage: enum(u8) { idle, attack, decay, sustain, release } = .idle,
    level: f32 = 0,

    fn gate(e: *Adsr, on: bool) void {
        if (on) {
            e.stage = .attack;
        } else if (e.stage != .idle) {
            e.stage = .release;
        }
    }

    fn tick(e: *Adsr, att_s: f32, dec_s: f32, sus: f32, rel_s: f32, rate: f32) f32 {
        switch (e.stage) {
            .idle => return 0,
            .attack => {
                // Analog-style curved attack aiming slightly past 1.0 so it finishes cleanly.
                const c = 1.0 - @exp(-1.5 / @max(0.002 * rate, att_s * rate));
                e.level += (1.3 - e.level) * c;
                if (e.level >= 1.0) {
                    e.level = 1.0;
                    e.stage = .decay;
                }
            },
            .decay => {
                const c = 1.0 - @exp(-4.5 / @max(0.005 * rate, dec_s * rate));
                e.level += (sus - e.level) * c;
                if (@abs(e.level - sus) < 0.0005) {
                    e.level = sus;
                    e.stage = .sustain;
                }
            },
            .sustain => {
                e.level += (sus - e.level) * 0.002;
            },
            .release => {
                const c = 1.0 - @exp(-5.0 / @max(0.005 * rate, rel_s * rate));
                e.level -= e.level * c;
                if (e.level < 0.0001) {
                    e.level = 0;
                    e.stage = .idle;
                }
            },
        }
        return e.level;
    }
};

/// Delay-free-loop 4-pole analog Ladder filter with Q bass compensation.
const Ladder = struct {
    s: [4]f32 = @splat(0),

    fn tick(f: *Ladder, input: f32, cutoff: f32, reso: f32, rate: f32) f32 {
        const fc = std.math.clamp(cutoff, 25.0, 0.44 * rate);
        const g = @tan(std.math.pi * fc / rate);
        const G = g / (1.0 + g);
        const G2 = G * G;
        const G3 = G2 * G;
        const G4 = G2 * G2;
        const k = std.math.clamp(reso, 0.0, 0.96) * 3.85;
        const S = G3 * f.s[0] + G2 * f.s[1] + G * f.s[2] + f.s[3];
        const u = soft((input * (1.0 + 0.35 * k) - k * S) / (1.0 + k * G4));
        var x = u;
        for (0..4) |j| {
            const v = (x - f.s[j]) * G;
            const y = v + f.s[j];
            f.s[j] = if (@abs(y + v) < 1e-20) 0 else y + v;
            x = y;
        }
        return x;
    }
};

/// 3-bandpass vowel formant filter bank (A-E-I-O-U logarithmic morph).
const Formant = struct {
    ic1: [3]f32 = @splat(0),
    ic2: [3]f32 = @splat(0),

    fn tick(f: *Formant, x: f32, morph: f32, rate: f32) f32 {
        const pos = std.math.clamp(morph, 0.0, 1.0) * 4.0;
        const v0: usize = @min(3, @as(usize, @intFromFloat(@floor(pos))));
        const frac = pos - @as(f32, @floatFromInt(v0));
        const freqs = [3]f32{
            vowel_f1[v0] * std.math.pow(f32, vowel_f1[v0 + 1] / vowel_f1[v0], frac),
            vowel_f2[v0] * std.math.pow(f32, vowel_f2[v0 + 1] / vowel_f2[v0], frac),
            vowel_f3[v0] * std.math.pow(f32, vowel_f3[v0 + 1] / vowel_f3[v0], frac),
        };
        const gains = [3]f32{ 1.0, 0.72, 0.42 };
        const qs = [3]f32{ 5.5, 7.0, 8.5 };
        var sum: f32 = 0;
        for (0..3) |b| {
            const fc = std.math.clamp(freqs[b], 80.0, 0.42 * rate);
            const g = @tan(std.math.pi * fc / rate);
            const k = 1.0 / qs[b];
            const a1 = 1.0 / (1.0 + g * (g + k));
            const a2 = g * a1;
            const a3 = g * a2;
            const v3 = x - f.ic2[b];
            const v1 = a1 * f.ic1[b] + a2 * v3;
            const v2 = f.ic2[b] + a2 * f.ic1[b] + a3 * v3;
            f.ic1[b] = if (@abs(2 * v1 - f.ic1[b]) < 1e-20) 0 else 2 * v1 - f.ic1[b];
            f.ic2[b] = if (@abs(2 * v2 - f.ic2[b]) < 1e-20) 0 else 2 * v2 - f.ic2[b];
            sum += v1 * gains[b];
        }
        return sum * 0.65;
    }
};

const Voice = struct {
    awake: bool = false,
    since: u64 = 0,
    pitch: f32 = 60,
    velocity: f32 = 0,
    bend: f32 = 0,
    press: f32 = 0,
    pan_l: f32 = 0.707,
    pan_r: f32 = 0.707,
    phases: Vec4 = @splat(0),
    prev: Vec4 = @splat(0),
    drift_phase: f32 = 0,
    amp_env: Adsr = .{},
    flt_env: Adsr = .{},
    ladder: Ladder = .{},
    formant: Formant = .{},

    fn reset(v: *Voice, idx: usize) void {
        v.* = .{ .drift_phase = @as(f32, @floatFromInt(idx)) * 0.31 };
    }
};

/// Dual-tap Juno-106 / Solina quadrature stereo BBD chorus.
const EnsembleChorus = struct {
    const len = 4096;
    const mask = len - 1;
    buf_l: [len]f32 = @splat(0),
    buf_r: [len]f32 = @splat(0),
    head: usize = 0,
    phase_a: f32 = 0,
    phase_b: f32 = 0.33,

    fn clear(c: *EnsembleChorus) void {
        @memset(&c.buf_l, 0);
        @memset(&c.buf_r, 0);
        c.head = 0;
    }

    inline fn read(buf: *const [len]f32, head: usize, delay: f32) f32 {
        const d0: usize = @intFromFloat(@floor(delay));
        const frac = delay - @as(f32, @floatFromInt(d0));
        const a = (head + len - d0) & mask;
        const b = (head + len - d0 - 1) & mask;
        return buf[a] + frac * (buf[b] - buf[a]);
    }

    fn tick(c: *EnsembleChorus, in: Pair, mix_amt: f32, rate: f32) Pair {
        c.buf_l[c.head] = in[0];
        c.buf_r[c.head] = in[1];
        c.phase_a += 0.42 / rate;
        if (c.phase_a >= 1.0) c.phase_a -= 1.0;
        c.phase_b += 0.68 / rate;
        if (c.phase_b >= 1.0) c.phase_b -= 1.0;

        const base = 0.011 * rate;
        const exc = 0.0035 * rate;
        const mod_l = @sin(tau * c.phase_a) * exc + @sin(tau * c.phase_b) * (exc * 0.45);
        const mod_r = @cos(tau * c.phase_a) * exc - @cos(tau * c.phase_b) * (exc * 0.45);
        const wl = 0.6 * read(&c.buf_l, c.head, base + mod_l) + 0.4 * read(&c.buf_r, c.head, base * 1.4 - mod_r);
        const wr = 0.6 * read(&c.buf_r, c.head, base + mod_r) + 0.4 * read(&c.buf_l, c.head, base * 1.4 - mod_l);
        c.head = (c.head + 1) & mask;
        return in * both(1.0 - 0.5 * mix_amt) + Pair{ wl, wr } * both(mix_amt * 0.72);
    }
};

/// 4-line lush ambient shimmer diffusion tail.
const ShimmerBloom = struct {
    /// Room for the longest line at 192 kHz, so that no two of them come out alike.
    const len = 16384;
    const mask = len - 1;
    const primes = [4]usize{ 1487, 1993, 2503, 3119 };
    bufs: [4][len]f32 = @splat(@splat(0)),
    heads: [4]usize = @splat(0),
    lp: [4]f32 = @splat(0),

    fn clear(s: *ShimmerBloom) void {
        s.bufs = @splat(@splat(0));
        s.heads = @splat(0);
        s.lp = @splat(0);
    }

    fn tick(s: *ShimmerBloom, in: Pair, amount: f32, rate: f32) Pair {
        if (amount < 0.001) return in;
        const scale = rate / 48000.0;
        var t: [4]f32 = undefined;
        for (0..4) |k| {
            const d: usize = @min(len - 4, @as(usize, @intFromFloat(@round(@as(f32, @floatFromInt(primes[k])) * scale))));
            const tap = s.bufs[k][(s.heads[k] + len - d) & mask];
            s.lp[k] += (tap - s.lp[k]) * 0.25;
            t[k] = s.lp[k];
        }
        // 4x4 Hadamard diffusion matrix.
        const a0 = t[0] + t[1];
        const a1 = t[0] - t[1];
        const a2 = t[2] + t[3];
        const a3 = t[2] - t[3];
        const h = [4]f32{ (a0 + a2) * 0.5, (a1 + a3) * 0.5, (a0 - a2) * 0.5, (a1 - a3) * 0.5 };
        const fb = 0.55 + 0.32 * amount;
        for (0..4) |k| {
            const ch = if (k % 2 == 0) in[0] else in[1];
            s.bufs[k][s.heads[k]] = soft(h[k] * fb + ch * 0.35);
            s.heads[k] = (s.heads[k] + 1) & mask;
        }
        const wet = Pair{ (t[0] - t[2]) * 0.65, (t[1] - t[3]) * 0.65 };
        return in + wet * both(amount * 0.65);
    }
};

seed: u32,
keys: Voices,
voices: [sig.voices]Voice,
orbit_phase: f32,
lfo_phase: f32,
chorus: EnsembleChorus,
shimmer: ShimmerBloom,
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
active_color: usize,
dc: Pair,
/// So many voices played in the last block.
used: usize = 0,

/// Allocate on the heap and initialize in-place so the chorus & shimmer buffers
/// never touch the stack.
pub fn create(alloc: std.mem.Allocator, id: u32) !*Nimbus {
    const curves = studio.curves();
    const self = try alloc.create(Nimbus);
    self.seed = if (id == 0) 1 else id;
    self.keys = .{};
    for (&self.voices, 0..) |*v, i| v.reset(i);
    self.orbit_phase = 0;
    self.lfo_phase = 0;
    self.chorus.clear();
    self.shimmer.clear();
    self.curves = curves;
    self.stage = .{ .curve = &curves[0] };
    self.active_color = 0;
    self.dc = both(0);
    self.used = 0;
    return self;
}

fn raw(m: *const Module, id: Id) f32 {
    const i = @backingInt(id);
    return if (params[i].log) @exp2(m.smooth[i]) else m.smooth[i];
}
fn part(m: *const Module, id: Id) f32 {
    return raw(m, id) * 0.01;
}
fn pick(m: *const Module, id: Id) usize {
    return @intCast(m.nearest(@backingInt(id)));
}

fn configureColor(self: *Nimbus, choice_idx: usize, rate: f32) void {
    if (choice_idx == self.active_color) return;
    self.active_color = choice_idx;
    const circuit: ?studio.Circuit = switch (choice_idx) {
        1 => .triode,
        2 => .class_a_1073,
        3 => .varimu,
        4 => .germanium,
        else => null,
    };
    if (circuit) |k| {
        self.stage = .{ .curve = &self.curves[@backingInt(k)] };
        self.stage.set(k, 0, rate);
    }
}

pub fn process(self: *Nimbus, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) {
        if (self.keys.retune(ctx.tuning)) for (&self.voices, self.keys.list[0..self.voices.len]) |*v, *key| if (key.note) |note| {
            v.pitch = self.keys.pitchOf(note.pitch);
        };
        if (in.rewired) {
            self.keys.clear();
            for (&self.voices, 0..) |*v, i| v.reset(i);
            self.chorus.clear();
            self.shimmer.clear();
            self.stage.held = both(0);
            self.stage.charge = both(0);
            self.dc = both(0);
        }
        _ = m.follow(ctx.frames);
    }

    const used: usize = @intCast(std.math.clamp(m.nearest(@backingInt(Id.voices)), 1, sig.voices));
    if (used != self.used) {
        // A card that goes out of use would keep its key for good, and sound again
        // with it as soon as there are more voices. The keys held last get the cards.
        if (self.used != 0) {
            self.keys.recallLast(used);
            for (self.voices[@min(used, self.used)..], @min(used, self.used)..) |*v, k| v.reset(k);
        }
        self.used = used;
    }
    const bank_a = pick(m, .corner_a);
    const bank_b = pick(m, .corner_b);
    const bank_c = pick(m, .corner_c);
    const bank_d = pick(m, .corner_d);
    const vec_x_base = part(m, .vec_x);
    const vec_y_base = part(m, .vec_y);
    const orbit_amt = part(m, .orbit);
    const orbit_hz = raw(m, .orbit_hz) * 0.01;
    const warp_amt = part(m, .warp);
    const cross_fm = part(m, .cross_fm);
    const detune_cents = raw(m, .detune);
    const drift_amt = part(m, .drift);
    const base_cut = raw(m, .cutoff);
    const reso = part(m, .reso);
    const key_track = part(m, .key_track);
    const f_env_amt = part(m, .f_env_amt);
    const vowel_base = part(m, .vowel);
    const vowel_mix = part(m, .vowel_mix);
    const att_s = raw(m, .attack) * 0.001;
    const dec_s = raw(m, .decay) * 0.001;
    const sus = part(m, .sustain);
    const rel_s = raw(m, .release) * 0.001;
    const f_att_s = raw(m, .f_attack) * 0.001;
    const f_dec_s = raw(m, .f_decay) * 0.001;
    const f_sus = part(m, .f_sustain);
    const f_rel_s = raw(m, .f_release) * 0.001;
    const lfo_hz = raw(m, .lfo_hz) * 0.01;
    const lfo_cut = part(m, .lfo_cut);
    const lfo_vowel = part(m, .lfo_vowel);
    const chorus_amt = part(m, .chorus);
    const shimmer_amt = part(m, .shimmer);
    const color_idx = pick(m, .color);
    const spread = part(m, .spread);
    const bend_range = raw(m, .bend);
    const press_amt = part(m, .press);
    const volume = part(m, .volume);

    self.configureColor(color_idx, m.rate);

    const detune_ratios = Vec4{
        std.math.pow(f32, 2.0, -detune_cents / 1200.0),
        std.math.pow(f32, 2.0, (detune_cents * 0.45) / 1200.0),
        std.math.pow(f32, 2.0, -(detune_cents * 0.35) / 1200.0),
        std.math.pow(f32, 2.0, detune_cents / 1200.0),
    };

    const lists = in.notes[0..in.note_count];
    const has_events = for (lists) |list| {
        if (list.count != 0 or list.turns != 0) break true;
    } else false;
    const reach = 1.0 - @exp(-1.0 / (0.004 * m.rate));
    const voice_norm = 0.65 / @sqrt(@as(f32, @floatFromInt(used)));

    for (from..to) |i| {
        if (has_events) self.keys.receive(lists, i, used, false);

        // Advance slow Lissajous 2D Vector Orbit and modulation LFO.
        self.orbit_phase += orbit_hz / m.rate;
        if (self.orbit_phase >= 1.0) self.orbit_phase -= 1.0;
        self.lfo_phase += lfo_hz / m.rate;
        if (self.lfo_phase >= 1.0) self.lfo_phase -= 1.0;
        const orb_x = 0.5 * orbit_amt * @sin(tau * self.orbit_phase);
        const orb_y = 0.5 * orbit_amt * @cos(tau * self.orbit_phase * 1.37);
        const lfo_val = @sin(tau * self.lfo_phase);

        // Ten octaves either way is all that a cable can mean here.
        const pitch_cv = std.math.clamp(in.cvAt(1, 0, i), -10, 10);
        const cut_cv = std.math.clamp(in.cvAt(2, 0, i), -10, 10);
        const x_cv = in.cvAt(3, 0, i) * 0.5;
        const y_cv = in.cvAt(4, 0, i) * 0.5;
        const vowel_cv = in.cvAt(5, 0, i) * 0.5;

        var sum = both(0);
        var max_env: f32 = 0;

        for (self.voices[0..used], self.keys.list[0..used], 0..) |*v, *key, v_idx| {
            if (key.note) |note| {
                if (v.since != key.since or !v.awake) {
                    v.awake = true;
                    v.since = key.since;
                    v.pitch = self.keys.pitchOf(note.pitch);
                    v.velocity = key.velocity;
                    v.amp_env.gate(true);
                    v.flt_env.gate(true);
                    if (note.member.id != 0) v.press = 0;
                    const norm_pos = if (used > 1) (@as(f32, @floatFromInt(v_idx)) / @as(f32, @floatFromInt(used - 1))) * 2.0 - 1.0 else 0.0;
                    const pan = norm_pos * spread;
                    const angle = (pan + 1.0) * (std.math.pi * 0.25);
                    v.pan_l = @cos(angle);
                    v.pan_r = @sin(angle);
                }
            } else if (v.awake and v.amp_env.stage != .release and v.amp_env.stage != .idle) {
                v.amp_env.gate(false);
                v.flt_env.gate(false);
            }
            if (!v.awake) continue;

            const lane = key.lane;
            const wheel = self.keys.modulation.target(lane);
            v.bend += (self.keys.bend.target(lane) - v.bend) * reach;
            const pressure = @max(key.press, key.axes[1], self.keys.pressure.target(lane));
            v.press += (pressure - v.press) * reach;
            const timbre = key.axes[2];

            // Slow Prophet-6 thermal drift per voice.
            v.drift_phase += (0.11 + 0.03 * @as(f32, @floatFromInt(v_idx))) / m.rate;
            if (v.drift_phase >= 1.0) v.drift_phase -= 1.0;
            const drift_semi = drift_amt * 0.14 * @sin(tau * v.drift_phase);

            const semi = v.pitch + pitch_cv * 12.0 + v.bend * bend_range + key.axes[0] * 12.0 + drift_semi;
            const hz = @min(440.0 * @exp2((semi - 69.0) / 12.0), 0.49 * m.rate);
            const inc = @as(Vec4, @splat(hz / m.rate)) * detune_ratios;
            v.phases += inc;
            v.phases -= @floor(v.phases);

            // SOMA Lyra-8 organic cross-FM (A <-> B, C <-> D).
            const fm_depth = cross_fm * 0.26;
            const fm = Vec4{ v.prev[1], v.prev[0], v.prev[3], v.prev[2] } * @as(Vec4, @splat(fm_depth));
            const p = v.phases + fm;

            // Evaluate all 4 corners + Hydrasynth phase-difference comb warp.
            const delta = 0.04 + 0.44 * warp_amt;
            const w_mix = warp_amt * 0.55;
            const raw_a = lookupTable(bank_a, p[0]);
            const raw_b = lookupTable(bank_b, p[1]);
            const raw_c = lookupTable(bank_c, p[2]);
            const raw_d = lookupTable(bank_d, p[3]);
            const c_a = raw_a - w_mix * lookupTable(bank_a, p[0] + delta);
            const c_b = raw_b - w_mix * lookupTable(bank_b, p[1] + delta);
            const c_c = raw_c - w_mix * lookupTable(bank_c, p[2] + delta);
            const c_d = raw_d - w_mix * lookupTable(bank_d, p[3] + delta);
            v.prev = .{ soft(c_a), soft(c_b), soft(c_c), soft(c_d) };

            // 2D Vector blend with Orbit, CV X/Y, and MPE pressure/timbre morphing.
            const vx = std.math.clamp(vec_x_base + orb_x + x_cv + timbre * 0.35, 0.0, 1.0);
            const vy = std.math.clamp(vec_y_base + orb_y + y_cv + v.press * press_amt * 0.35, 0.0, 1.0);
            const top = c_a + vx * (c_b - c_a);
            const bot = c_c + vx * (c_d - c_c);
            const osc_sig = top + vy * (bot - top);

            // Tick slow pad amp & filter envelopes.
            const a_env = v.amp_env.tick(att_s, dec_s, sus, rel_s, m.rate);
            const f_env = v.flt_env.tick(f_att_s, f_dec_s, f_sus, f_rel_s, m.rate);
            max_env = @max(max_env, a_env);

            // ZDF 4-pole Ladder filter + parallel A-E-I-O-U Vowel Formant morph.
            const key_oct = ((v.pitch - 60.0) / 12.0) * key_track;
            const mod_oct = f_env * f_env_amt * 4.5 + lfo_val * lfo_cut * 2.0 +
                cut_cv * 4.0 + v.press * press_amt * 3.0 + wheel * 2.0 + timbre * 2.0 + key_oct;
            const fc = base_cut * @exp2(std.math.clamp(mod_oct, -6.0, 7.0));
            const lad = v.ladder.tick(osc_sig, fc, reso, m.rate);

            var filtered = lad;
            if (vowel_mix > 0.001) {
                const vmorph = std.math.clamp(vowel_base + lfo_val * lfo_vowel * 0.5 + vowel_cv + timbre * 0.3, 0.0, 1.0);
                const vow = v.formant.tick(osc_sig, vmorph, m.rate);
                filtered = lad * (1.0 - vowel_mix) + vow * vowel_mix * 1.65;
            }

            const gain = a_env * (0.45 + 0.55 * v.velocity);
            const sample = filtered * gain;
            sum[0] += sample * v.pan_l;
            sum[1] += sample * v.pan_r;

            if (v.amp_env.stage == .idle) v.awake = false;
        }

        // Stereo Ensemble Chorus -> Ambient Shimmer Bloom -> Modeled Analog Color.
        var out = sum * both(voice_norm * volume * 1.35);
        if (chorus_amt > 0.001) out = self.chorus.tick(out, chorus_amt, m.rate);
        if (shimmer_amt > 0.001) out = self.shimmer.tick(out, shimmer_amt, m.rate);
        if (self.active_color != 0) {
            out = self.stage.tick(out * both(1.4)) * both(1.0 / 1.4);
        }
        self.dc += (out - self.dc) * both(fx.dsp.corner(8, m.rate));
        out -= self.dc;

        m.out[0].audio.data[0][i] = if (m.offline) out else @max(both(-1.0), @min(both(1.0), out));
        m.out[1].cv.data[0][i] = max_env;
    }
}

const testing = std.testing;
test "a place just below the beginning of a wave is still in its table, and no number is its beginning" {
    // The rest of such a number rounds up to one, which would be the entry behind the last.
    for ([_]f32{ -1e-9, -1e-8, -2.9e-8, 1, 0.99999994, -1, std.math.nan(f32), std.math.inf(f32) }) |x| {
        for (0..8) |bank| try testing.expect(std.math.isFinite(lookupTable(bank, x)));
    }
    try testing.expectEqual(lookupTable(3, 0), lookupTable(3, -1e-9));
}
test "Nimbus polyphonic pad synth renders lush bounded chords with vector, formant, chorus and shimmer" {
    const alloc = testing.allocator;
    const m = try Module.create(alloc, .nimbus, 42, 48000);
    defer m.release();
    var in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };

    // Play a 4-note ambient chord with poly pressure and CV vector/vowel modulation.
    for ([_]u7{ 48, 55, 62, 67 }) |pitch| {
        _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = pitch, .velocity = 100 });
    }
    _ = notes.turn(.{ .frame = 0, .lane = 0, .number = midi.pressure, .value = 0.65 });
    for ([_]usize{ 3, 4, 5 }) |jack| {
        in.count[jack] = 1;
        for (0..sig.block) |i| in.values[jack][0][i] = both(0.4);
    }

    var peak: f32 = 0;
    var env_peak: f32 = 0;
    for (0..250) |block| {
        if (block > 0) notes.clear();
        if (block == 180) {
            for ([_]u7{ 48, 55, 62, 67 }) |pitch| {
                _ = notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = false, .pitch = pitch, .velocity = 0 });
            }
        }
        m.process(&in, &ctx, 0, sig.block);
        for (0..sig.block) |i| {
            const p = m.out[0].audio.data[0][i];
            try testing.expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
            try testing.expect(@abs(p[0]) <= 1.0 and @abs(p[1]) <= 1.0);
            peak = @max(peak, @abs(p[0]), @abs(p[1]));
            env_peak = @max(env_peak, m.out[1].cv.data[0][i]);
        }
    }
    try testing.expect(peak > 0.05);
    try testing.expect(env_peak > 0.1);

    // Rewiring silences voices and chorus/shimmer tails immediately.
    notes.clear();
    in.rewired = true;
    m.process(&in, &ctx, 0, sig.block);
    for (0..sig.block) |i| {
        const p = m.out[0].audio.data[0][i];
        try testing.expectEqual(@as(f32, 0), p[0]);
        try testing.expectEqual(@as(f32, 0), p[1]);
    }
}
