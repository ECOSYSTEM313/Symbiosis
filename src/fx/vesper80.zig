//! Vesper 80: modular component-modelled 1980s and modern algorithmic reverb.
//! Combines five classic and modern tank architectures (Hall 480, Plate 250,
//! Gated RMX, Bloom II, Sanctuary) with era-authentic sample-rate clocking and
//! 4th-order analog reconstruction filters, variable bit-depth floating-point
//! converter quantization with noise shaping, dual-band Lexicon bass decay,
//! quadrature spin/wander modulation, and physically modelled analog circuitry
//! color flavors (studio.Circuit + studio.Iron).
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Vesper80 = @This();
const tau = std.math.tau;

pub const Mode = enum {
    hall_480,
    plate_250,
    gated_rmx,
    bloom_ii,
    sanctuary,
    pub const names = [_][]const u8{ "Hall 480", "Plate 250", "Gated RMX", "Bloom II", "Sanctuary" };
};

pub const Era = enum {
    v1978,
    v1984,
    v1988,
    modern,
    pub const names = [_][]const u8{ "1978", "1984", "1988", "Modern" };
};

pub const Bits = enum {
    float32,
    b24,
    b16,
    b14,
    b12,
    b10,
    b8,
    pub const names = [_][]const u8{ "Float", "24-bit", "16-bit", "14-bit", "12-bit", "10-bit", "8-bit" };
};

pub const Color = enum {
    clean,
    class_a_1073,
    doa_2520,
    triode,
    varimu,
    germanium,
    opamp_80s,
    pub const names = [_][]const u8{ "Clean", "1073 Class-A", "2520 DOA", "Triode", "Vari-Mu", "Germanium", "80s Op-Amp" };
};

const lines = 8;
const diff_stages = 4;
// Smallest predelay and tank buffers (enough up to 96 kHz). `init` doubles them for higher rates,
// so that the longest PRE DELAY and the longest tank line still fit at 192 kHz.
const min_predelay_cap = 32768;
const min_tank_cap = 16384;
const diff_cap = 2048;
const diff_mask = diff_cap - 1;
/// Longest PRE DELAY of the knob in seconds.
const max_predelay_s = 0.2;
/// Longest tank line in samples at 48 kHz (SIZE 100 in Sanctuary) with its deepest modulation.
const max_tank_len = 3187.0 * 1.55 * 1.28 + 18.0;

const base_diff = [diff_stages]f32{ 149, 211, 307, 431 };
const base_tank = [lines]f32{ 1277, 1499, 1741, 1997, 2269, 2557, 2861, 3187 };
const lfo_rates = [lines]f32{ 0.41, 0.53, 0.61, 0.71, 0.79, 0.89, 0.97, 1.13 };

pub const info = Info{
    .name = "Vesper 80",
    .what = "80s & modern reverb",
    .words = "reverb 80s vintage modern valhalla lexicon 224 480l emt 250 rmx16 midiverb gated hall plate bloom bit rate converter",
    .cv = "Decay",
    .mix = 35,
    .params = &.{
        d.choice("MODE", &Mode.names, 0),
        d.choice("ERA", &Era.names, 1),
        d.choice("BITS", &Bits.names, 2),
        d.choice("COLOR", &Color.names, 1),
        d.curved("DECAY MS", 150, 12000, 2600),
        d.range("PRE DELAY", 0, 200, 24),
        d.knob("SIZE", 65),
        d.knob("DIFFUSE", 72),
        d.knob("MOD", 48),
        d.knob("DAMP", 42),
        d.range("BASS MULT", 50, 200, 120),
        d.knob("DRIVE", 25),
    },
};

const Diffuser = struct {
    buf: []Pair,
    head: usize = 0,

    fn tick(self: *Diffuser, in: Pair, delay: usize, gain: f32) Pair {
        const d_clamped = @min(delay, diff_cap - 2);
        const delayed = self.buf[(self.head + diff_cap - d_clamped) & diff_mask];
        const v = in - delayed * both(gain);
        self.buf[self.head] = v;
        self.head = (self.head + 1) & diff_mask;
        return delayed + v * both(gain);
    }
};

predelay: []Pair,
predelay_head: usize = 0,
diffs: [diff_stages]Diffuser,
tanks: [lines][]f32,
tank_heads: [lines]usize = @splat(0),
damp_lp: [lines]f32 = @splat(0),
bass_lp: [lines]f32 = @splat(0),
lfo_phase: [lines]f32 = .{ 0.0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875 },
rate: f32,

// Mode & parameter state.
mode: Mode = .hall_480,
era: Era = .v1984,
bits: Bits = .b16,
color: Color = .class_a_1073,
active_color: Color = .clean,
decay_s: f32 = 2.6,
predelay_frames: usize = 0,
size: f32 = 0.65,
diffuse: f32 = 0.72,
mod_depth: f32 = 0.48,
damp_coeff: f32 = 0.3,
bass_coeff: f32 = 0.03,
bass_mult: f32 = 1.2,
drive_gain: f32 = 1.0,
drive_trim: f32 = 1.0,

// What only the knobs decide, worked out once per block and not per frame.
base_len: [lines]f32 = @splat(0),
g_mid: [lines]f32 = @splat(1),
g_bass: [lines]f32 = @splat(1),
// The decay that the two gains are for. Another one works them out again.
gains_for: f32 = -1,
// The last CV and its factor, which is only worked out when the CV moves.
cv_seen: f32 = 0,
cv_gain: f32 = 1,
gate_rise: f32 = 0,
gate_fall: f32 = 0,
dc_coeff: f32 = 0,

// Vintage converter clock + 4th-order anti-aliasing / reconstruction filters + noise shaping.
clock_acc: f32 = 0,
clock_ratio: f32 = 1,
held_in: Pair = both(0),
held_out: Pair = both(0),
aa_in: [2]d.Svf = @splat(.{}),
aa_out: [2]d.Svf = @splat(.{}),
aa_setup: [2]d.Svf.Setup = @splat(.{}),
quant_err: Pair = both(0),
dither_seed: u32 = 0x51a7c3d9,

// RMX16 transient-triggered gate envelope.
gate_env: f32 = 0,
gate_hold: u32 = 0,
peak_env: f32 = 0,

// Physically modelled analog input/output circuitry (studio.Circuit + studio.Iron).
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
iron: studio.Iron = .{},
iron_setup: studio.Iron.Setup = .{},
has_iron: bool = false,
dc: Pair = both(0),

pub fn init(alloc: std.mem.Allocator, rate: f32) !Vesper80 {
    const curves = studio.curves();
    // Powers of two that hold the longest settings at this rate, with a few samples to spare.
    const predelay_cap = @max(min_predelay_cap, try std.math.ceilPowerOfTwo(usize, @as(usize, @intFromFloat(@ceil(max_predelay_s * rate))) + 32));
    const tank_cap = @max(min_tank_cap, try std.math.ceilPowerOfTwo(usize, @as(usize, @intFromFloat(@ceil(max_tank_len * rate / 48000.0))) + 8));
    const predelay = try alloc.alloc(Pair, predelay_cap);
    errdefer alloc.free(predelay);
    @memset(predelay, both(0));

    var diffs: [diff_stages]Diffuser = undefined;
    var made_d: usize = 0;
    errdefer for (diffs[0..made_d]) |x| alloc.free(x.buf);
    for (&diffs) |*df| {
        const b = try alloc.alloc(Pair, diff_cap);
        @memset(b, both(0));
        df.* = .{ .buf = b };
        made_d += 1;
    }

    var tanks: [lines][]f32 = undefined;
    var made_t: usize = 0;
    errdefer for (tanks[0..made_t]) |b| alloc.free(b);
    for (&tanks) |*b| {
        b.* = try alloc.alloc(f32, tank_cap);
        @memset(b.*, 0);
        made_t += 1;
    }

    return .{
        .predelay = predelay,
        .diffs = diffs,
        .tanks = tanks,
        .rate = rate,
        .curves = curves,
        .stage = .{ .curve = &curves[0] },
    };
}

pub fn deinit(s: *Vesper80, alloc: std.mem.Allocator) void {
    alloc.free(s.predelay);
    for (s.diffs) |df| alloc.free(df.buf);
    for (s.tanks) |b| alloc.free(b);
}

fn configureColor(s: *Vesper80, color: Color, drive: f32) void {
    const circuit: ?studio.Circuit = switch (color) {
        .clean => null,
        .class_a_1073 => .class_a_1073,
        .doa_2520 => .doa_2520,
        .triode => .triode,
        .varimu => .varimu,
        .germanium => .germanium,
        .opamp_80s => .opamp,
    };
    const iron_kind: usize = switch (color) {
        .class_a_1073, .varimu => 1, // Nickel
        .doa_2520 => 2, // Steel
        else => 0,
    };
    if (color != s.active_color) {
        s.active_color = color;
        s.iron = .{};
        s.has_iron = iron_kind != 0;
        if (iron_kind != 0) s.iron_setup = .init(iron_kind, s.rate);
        if (circuit) |k| {
            s.stage = .{ .curve = &s.curves[@backingInt(k)] };
            s.stage.set(k, 0, s.rate);
        }
    }
    s.drive_gain = d.linear(drive * 20.0);
    if (circuit != null) {
        const ends = s.stage.curve.at(Pair{ -0.25, 0.25 } * both(s.drive_gain));
        s.drive_trim = 0.5 / @max(0.01, (ends[1] - ends[0]) * s.stage.even);
    } else {
        s.drive_trim = 1.0 / s.drive_gain;
    }
}

pub fn begin(s: *Vesper80, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    s.era = @fromBackingInt(@intCast(p.pick("ERA")));
    s.bits = @fromBackingInt(@intCast(p.pick("BITS")));
    s.color = @fromBackingInt(@intCast(p.pick("COLOR")));
    s.decay_s = p.get("DECAY MS") / 1000.0;
    s.predelay_frames = @min(s.predelay.len - 16, @as(usize, @intFromFloat(@round(p.get("PRE DELAY") * 0.001 * c.rate))));
    s.size = 0.45 + 1.10 * p.part("SIZE");
    s.diffuse = p.part("DIFFUSE");
    s.mod_depth = p.part("MOD");
    const damp = p.part("DAMP");
    s.bass_mult = p.get("BASS MULT") * 0.01;
    s.configureColor(s.color, p.part("DRIVE"));

    // Era converter clock rate and 4th-order Butterworth anti-aliasing / reconstruction cutoff.
    const era_clock: f32 = switch (s.era) {
        .v1978 => 20000.0,
        .v1984 => 28000.0,
        .v1988 => 36000.0,
        .modern => c.rate,
    };
    const era_cut: f32 = switch (s.era) {
        .v1978 => 7500.0,
        .v1984 => 11000.0,
        .v1988 => 15000.0,
        .modern => 0.46 * c.rate,
    };
    s.clock_ratio = @min(1.0, era_clock / c.rate);
    const cut = @min(0.45 * c.rate, era_cut);
    // Cascaded 4th-order Butterworth Q values (0.5412 and 1.3066).
    s.aa_setup[0] = .init(.low, cut, 0.5411961, 0, c.rate);
    s.aa_setup[1] = .init(.low, cut, 1.3065630, 0, c.rate);

    // High-frequency damping pole and Lexicon low-frequency crossover (~260 Hz).
    const damp_hz = 1200.0 + (1.0 - damp) * (1.0 - damp) * 14000.0;
    s.damp_coeff = 1.0 - @exp(-tau * @min(0.45 * c.rate, damp_hz) / c.rate);
    s.bass_coeff = 1.0 - @exp(-tau * 260.0 / c.rate);

    // Tank line lengths, gate envelope rates and the DC block pole are the same for the whole block.
    const rate_scale = c.rate / 48000.0;
    const mode_size: f32 = switch (s.mode) {
        .plate_250 => 0.62,
        .gated_rmx => 0.52,
        .bloom_ii => 0.88,
        .sanctuary => 1.28,
        .hall_480 => 1.0,
    };
    for (&s.base_len, base_tank) |*len, base| len.* = base * rate_scale * s.size * mode_size;
    s.gains_for = -1;
    s.gate_rise = d.reach(3.0, c.rate);
    s.gate_fall = @exp(-1.0 / (0.018 * c.rate));
    s.dc_coeff = d.corner(8, c.rate);
}

/// Per-line loop gains for one decay time (mid/high band and Lexicon bass band).
fn setGains(s: *Vesper80, decay: f32) void {
    s.gains_for = decay;
    const rt60_mid = if (s.mode == .gated_rmx) @min(1.6, decay * 2.2) else decay;
    const rt60_bass = std.math.clamp(rt60_mid * s.bass_mult, 0.10, 28.0);
    for (&s.g_mid, &s.g_bass, s.base_len) |*mid, *bass, base_len| {
        mid.* = @exp(-6.907755 * (base_len / (rt60_mid * s.rate)));
        bass.* = @exp(-6.907755 * (base_len / (rt60_bass * s.rate)));
    }
}

inline fn nextDither(s: *Vesper80) f32 {
    s.dither_seed = s.dither_seed *% 1664525 +% 1013904223;
    const a = @as(f32, @floatFromInt(s.dither_seed >> 8)) * (1.0 / 16777216.0);
    s.dither_seed = s.dither_seed *% 1664525 +% 1013904223;
    const b = @as(f32, @floatFromInt(s.dither_seed >> 8)) * (1.0 / 16777216.0);
    return a - b; // Triangular PDF in [-1, 1]
}

fn quantize(s: *Vesper80, x: Pair) Pair {
    const bit_depth: f32 = switch (s.bits) {
        .float32 => return x,
        .b24 => 24.0,
        .b16 => 16.0,
        .b14 => 14.0,
        .b12 => 12.0,
        .b10 => 10.0,
        .b8 => 8.0,
    };
    const is_vintage = s.era != .modern;
    // In Vintage eras, emulate Lexicon-style floating-point exponent stepping
    // (3-bit gain-ranging exponent + mantissa) with 1st-order error-feedback shaping.
    var out: Pair = undefined;
    inline for (0..2) |ch| {
        const shaped = x[ch] - s.quant_err[ch] * 0.45;
        const mag = @abs(shaped);
        const scale: f32 = if (is_vintage and mag > 1e-4) blk: {
            const exp_step = std.math.clamp(@floor(-@log2(mag)), 0.0, 5.0);
            break :blk @exp2(exp_step);
        } else 1.0;
        const levels = @exp2(bit_depth - 1.0) * scale;
        const dither = s.nextDither() / levels * 0.5;
        const q = @round((shaped + dither) * levels) / levels;
        s.quant_err[ch] = std.math.clamp(q - shaped, -0.25, 0.25);
        out[ch] = q;
    }
    return out;
}

inline fn readTank(buf: []const f32, head: usize, delay: f32) f32 {
    const clamped = std.math.clamp(delay, 2.0, @as(f32, @floatFromInt(buf.len - 4)));
    const d0: usize = @intFromFloat(@floor(clamped));
    const f = clamped - @as(f32, @floatFromInt(d0));
    const a = (head + buf.len - d0) & (buf.len - 1);
    const b = (head + buf.len - d0 - 1) & (buf.len - 1);
    return buf[a] + (buf[b] - buf[a]) * f;
}

inline fn softLimit(x: f32) f32 {
    const u = std.math.clamp(x, -3.0, 3.0);
    return u * (27.0 + u * u) / (27.0 + 9.0 * u * u);
}

fn runColor(s: *Vesper80, x: Pair) Pair {
    if (s.active_color == .clean) return x;
    var y = x * both(s.drive_gain);
    if (s.has_iron) y = s.iron.tick(&s.iron_setup, y);
    y = s.stage.tick(y);
    return y * both(s.drive_trim);
}

pub fn tick(s: *Vesper80, in: Pair, _: Pair, cv: f32) Pair {
    // 1. Modeled analog input stage + vintage ADC anti-aliasing & clock hold.
    var sig = s.runColor(in);
    if (s.era != .modern) {
        sig = s.aa_in[1].tick(&s.aa_setup[1], s.aa_in[0].tick(&s.aa_setup[0], sig));
    }
    sig = s.quantize(sig);

    // Sample-and-hold clock decimation for Vintage eras (20/28/36 kHz).
    var step_clock = true;
    if (s.era != .modern and s.clock_ratio < 0.999) {
        s.clock_acc += s.clock_ratio;
        if (s.clock_acc >= 1.0) {
            s.clock_acc -= 1.0;
            s.held_in = sig;
        } else {
            step_clock = false;
        }
        sig = s.held_in;
    }

    // 2. Predelay line.
    const predelay_mask = s.predelay.len - 1;
    s.predelay[s.predelay_head] = sig;
    const pre = if (s.predelay_frames == 0) sig else s.predelay[(s.predelay_head + s.predelay.len - s.predelay_frames) & predelay_mask];
    s.predelay_head = (s.predelay_head + 1) & predelay_mask;

    // 3. Multi-stage input diffusion (scaled by mode & DIFFUSE).
    const rate_scale = s.rate / 48000.0;
    const diff_gain: f32 = switch (s.mode) {
        .bloom_ii => 0.45 + 0.34 * s.diffuse,
        .gated_rmx => 0.35 + 0.30 * s.diffuse,
        .plate_250 => 0.40 + 0.32 * s.diffuse,
        else => 0.25 + 0.42 * s.diffuse,
    };
    var x = pre;
    for (&s.diffs, base_diff, 0..) |*df, base, idx| {
        const len: usize = @intFromFloat(@round(base * rate_scale * (0.7 + 0.3 * s.size)));
        // Bloom II adds extra smearing by running all 4 stages strongly; Hall/Plate modulate early density.
        const g = if (idx < 2) diff_gain else diff_gain * (if (s.mode == .bloom_ii) @as(f32, 0.96) else 0.85);
        x = df.tick(x, @max(4, len), g);
    }

    // 4. 8-channel modulated Hadamard FDN tank with Lexicon dual-band bass decay.
    if (cv != s.cv_seen) {
        s.cv_seen = cv;
        s.cv_gain = @exp2(cv);
    }
    const decay = std.math.clamp(s.decay_s * s.cv_gain, 0.12, 20.0);
    if (decay != s.gains_for) s.setGains(decay);
    const mode_mod: f32 = switch (s.mode) {
        .gated_rmx => 2.5,
        .plate_250 => 8.0,
        .bloom_ii => 16.0,
        .sanctuary => 18.0,
        .hall_480 => 14.0,
    };
    const mod_samples: f32 = s.mod_depth * rate_scale * mode_mod;

    var tapped: [lines]f32 = undefined;
    for (0..lines) |k| {
        s.lfo_phase[k] += lfo_rates[k] / s.rate;
        if (s.lfo_phase[k] >= 1.0) s.lfo_phase[k] -= 1.0;
        // With MOD at 0 the lines stand still, and their sines are not needed.
        const spin = if (mod_samples != 0) @sin(tau * s.lfo_phase[k]) * mod_samples else 0;
        const read_len = s.base_len[k] + spin;
        const g_mid = s.g_mid[k];
        const g_bass = s.g_bass[k];

        const raw = readTank(s.tanks[k], s.tank_heads[k], read_len);
        // Damp first, then split low band (< 260 Hz) vs mid/high band for independent Lexicon bass decay.
        // The two bands add up to the damped signal again, so the loop gain never exceeds max(g_bass, g_mid).
        s.damp_lp[k] += (raw - s.damp_lp[k]) * s.damp_coeff;
        const damped = s.damp_lp[k];
        s.bass_lp[k] += (damped - s.bass_lp[k]) * s.bass_coeff;
        tapped[k] = s.bass_lp[k] * g_bass + (damped - s.bass_lp[k]) * g_mid;
    }

    // 8x8 Walsh-Hadamard mixing matrix (energy-preserving orthogonal diffusion).
    var h = tapped;
    inline for (.{ 1, 2, 4 }) |stride| {
        var i: usize = 0;
        while (i < lines) : (i += stride * 2) {
            for (0..stride) |j| {
                const a = h[i + j];
                const b = h[i + j + stride];
                h[i + j] = a + b;
                h[i + j + stride] = a - b;
            }
        }
    }
    const norm: f32 = 1.0 / @sqrt(@as(f32, lines));
    const inj: f32 = if (s.mode == .bloom_ii) 0.28 else 0.36;
    for (0..lines) |k| {
        const ch_in = if (k % 2 == 0) x[0] else x[1];
        const sign: f32 = if ((k & 2) == 0) 1.0 else -1.0;
        s.tanks[k][s.tank_heads[k]] = softLimit(h[k] * norm + ch_in * inj * sign);
        s.tank_heads[k] = (s.tank_heads[k] + 1) & (s.tanks[k].len - 1);
    }

    // Decorrelated multi-tap stereo output.
    var wet = Pair{
        (tapped[0] - tapped[2] + tapped[4] - tapped[6]) * 0.42,
        (tapped[1] + tapped[3] - tapped[5] + tapped[7]) * 0.42,
    };

    // 5. Gated RMX16 NonLin2 transient-triggered hold-and-slam envelope.
    if (s.mode == .gated_rmx) {
        const level = @max(@abs(in[0]), @abs(in[1]));
        if (level > s.peak_env) {
            s.peak_env = level;
            if (level > 0.025) {
                const hold_s = std.math.clamp(s.decay_s * 0.25, 0.04, 0.65);
                s.gate_hold = @intFromFloat(@round(hold_s * s.rate));
            }
        } else {
            s.peak_env *= 0.9992;
        }
        if (s.gate_hold > 0) {
            s.gate_hold -= 1;
            s.gate_env += (1.0 - s.gate_env) * s.gate_rise;
        } else {
            s.gate_env *= s.gate_fall;
        }
        wet *= both(s.gate_env * 1.45);
    }

    // 6. Vintage DAC hold + 4th-order analog reconstruction filter + DC block.
    if (s.era != .modern) {
        if (step_clock) s.held_out = wet;
        wet = s.aa_out[1].tick(&s.aa_setup[1], s.aa_out[0].tick(&s.aa_setup[0], s.held_out));
    }
    s.dc += (wet - s.dc) * both(s.dc_coeff);
    return wet - s.dc;
}

const testing = std.testing;
test "Vesper 80 runs all modes, eras, bit depths and circuit colors cleanly" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };

    // 1. All 5 modes produce bounded, finite stereo sound; Gated RMX closes after hold.
    for (0..Mode.names.len) |mode_idx| {
        var s = try Vesper80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(mode_idx);
        vals[4] = 400; // 400 ms decay (100 ms gate hold in Gated RMX)
        s.begin(.{ .v = &vals }, &clock);

        var peak: f32 = 0;
        var late_peak: f32 = 0;
        for (0..20000) |i| {
            const x: Pair = if (i < 64) both(@sin(@as(f32, @floatFromInt(i)) * 0.25) * 0.7) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            try testing.expect(@abs(y[0]) < 4.0 and @abs(y[1]) < 4.0);
            peak = @max(peak, @abs(y[0]), @abs(y[1]));
            if (i > 16000) late_peak = @max(late_peak, @abs(y[0]), @abs(y[1]));
        }
        try testing.expect(peak > 0.02);
        if (mode_idx == @backingInt(Mode.gated_rmx)) try testing.expect(late_peak < peak * 0.05);
    }

    // 2. Vintage 1978 era attenuates 14 kHz relative to Modern era.
    var hi_1978: f32 = 0;
    var hi_modern: f32 = 0;
    for ([_]Era{ .v1978, .modern }, [_]*f32{ &hi_1978, &hi_modern }) |era, out_rms| {
        var s = try Vesper80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[1] = @floatFromInt(@backingInt(era));
        vals[2] = 0; // Float
        vals[3] = 0; // Clean
        vals[9] = 0; // Brightest damping
        s.begin(.{ .v = &vals }, &clock);
        var sum: f32 = 0;
        for (0..8000) |i| {
            const tone = @sin(tau * 14000.0 * @as(f32, @floatFromInt(i)) / rate) * 0.5;
            const y = s.tick(both(tone), both(0), 0);
            if (i > 4000) sum += y[0] * y[0];
        }
        out_rms.* = @sqrt(sum / 4000.0);
    }
    try testing.expect(hi_modern > hi_1978 * 3.0);

    // 3. All 7 analog color flavors and 8-bit converter stay bounded and finite.
    for (0..Color.names.len) |col_idx| {
        var s = try Vesper80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[2] = @floatFromInt(@backingInt(Bits.b8));
        vals[3] = @floatFromInt(col_idx);
        vals[11] = 80; // High drive
        s.begin(.{ .v = &vals }, &clock);
        var peak: f32 = 0;
        for (0..4000) |i| {
            const x: Pair = if (i < 128) both(@sin(@as(f32, @floatFromInt(i)) * 0.1) * 0.6) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            peak = @max(peak, @abs(y[0]), @abs(y[1]));
        }
        try testing.expect(peak > 0.01);
    }
}

test "Vesper 80 tank dies away at the longest DECAY with full DAMP in every mode" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
    for (0..Mode.names.len) |mode_idx| {
        var s = try Vesper80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(mode_idx);
        vals[2] = 0; // Float
        vals[3] = 0; // Clean
        vals[4] = 12000; // Longest decay: 12 s (14.4 s in the bass band)
        vals[9] = 100; // Darkest damping
        s.begin(.{ .v = &vals }, &clock);

        // Energy of the first second against the 25th second, which is twice the decay time later.
        var early: f64 = 0;
        var late: f64 = 0;
        for (0..25 * 48000) |i| {
            const x: Pair = if (i < 64) both(@sin(@as(f32, @floatFromInt(i)) * 0.25) * 0.7) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            const e: f64 = y[0] * y[0] + y[1] * y[1];
            if (i < 48000) early += e;
            if (i >= 24 * 48000) late += e;
        }
        errdefer std.debug.print("mode {d}: {d} dB after 24 s\n", .{ mode_idx, 10 * @log10(late / early) });
        // RT60 says 100 dB down by then. 40 dB (1e-4 in energy) leaves a wide margin.
        try testing.expect(early > 1e-4);
        try testing.expect(late < early * 1e-4);
    }
}

test "Vesper 80 keeps its longest PRE DELAY and tank lines at 192 kHz" {
    const alloc = testing.allocator;
    const rate: f32 = 192000;
    const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };
    var s = try Vesper80.init(alloc, rate);
    defer s.deinit(alloc);
    var vals: [info.params.len]f32 = undefined;
    for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
    vals[0] = @floatFromInt(@backingInt(Mode.sanctuary));
    vals[1] = @floatFromInt(@backingInt(Era.modern));
    vals[2] = 0; // Float
    vals[3] = 0; // Clean
    vals[5] = 200; // Longest predelay: 38400 samples at 192 kHz
    vals[6] = 100; // Largest size
    vals[8] = 100; // Deepest modulation
    s.begin(.{ .v = &vals }, &clock);

    // 1. The longest tank line with its modulation fits, so no two lines are clamped to the same length.
    const swing = 18.0 * rate / 48000.0;
    try testing.expect(s.base_len[lines - 1] + swing <= @as(f32, @floatFromInt(s.tanks[lines - 1].len - 4)));

    // 2. A click comes back after the 200 ms predelay plus the shortest tank line, and not earlier.
    const expected: f32 = 0.2 * rate + s.base_len[0];
    var first: usize = 0;
    for (0..60000) |i| {
        const y = s.tick(if (i == 0) both(0.8) else both(0), both(0), 0);
        if (first == 0 and @max(@abs(y[0]), @abs(y[1])) > 1e-6) first = i;
    }
    errdefer std.debug.print("first sound at frame {d}, expected near {d}\n", .{ first, expected });
    try testing.expectApproxEqAbs(expected, @as(f32, @floatFromInt(first)), swing + 8.0);
}
