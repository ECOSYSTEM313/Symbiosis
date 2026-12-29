//! Horizon 80: mega 1980s and modern component-modelled stereo delay.
//! Combines five iconic architectures (Boss DM-2 MN3005 BBD with NE570
//! compander, Lexicon PCM 42 variable-clock Doppler + hold, Roland SDE-3000
//! pre/de-emphasis modulated digital, TC 2290 dynamic ducking ping-pong, and
//! Eventide H3000 dual micro-pitch delay) with 4-point cubic Hermite
//! interpolation, Vintage/Modern converter eras, variable bit depth with noise
//! shaping, and physically modelled analog circuitry color flavors.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Horizon80 = @This();
const tau = std.math.tau;

pub const Mode = enum {
    bbd_dm2,
    pcm42,
    sde3000,
    tc2290,
    h3000_micro,
    pub const names = [_][]const u8{ "BBD DM-2", "PCM 42", "SDE 3000", "TC 2290", "H3000 Micro" };
};

pub const Era = enum {
    v1981,
    v1983,
    v1985,
    modern,
    pub const names = [_][]const u8{ "1981", "1983", "1985", "Modern" };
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

/// 262,144 samples per channel (> 5.4 s @ 48 kHz, > 1.36 s @ 192 kHz).
const line_cap = 262144;
const line_mask = line_cap - 1;
/// Dual-head micro-pitch grain window buffer (2048 samples).
const pitch_cap = 2048;
const pitch_mask = pitch_cap - 1;

pub const info = Info{
    .name = "Horizon 80",
    .what = "80s & modern delay",
    .words = "delay echo 80s bbd dm-2 pcm 42 sde 3000 tc 2290 h3000 micro pitch ducking vintage modern bit rate",
    .cv = "Time",
    .mix = 35,
    .params = &.{
        d.choice("MODE", &Mode.names, 1),
        d.choice("ERA", &Era.names, 1),
        d.choice("BITS", &Bits.names, 2),
        d.choice("COLOR", &Color.names, 1),
        d.choice("SYNC", &d.sync_names, 0),
        d.curved("TIME MS", 10, 2000, 340),
        d.range("FEEDBACK", 0, 115, 52),
        .{ .name = "MOD HZ", .min = 5, .max = 600, .initial = 45, .log = true, .digits = 2 },
        d.knob("MOD DEPTH", 25),
        d.knob("TONE", 65),
        d.knob("DUCK", 35),
        d.toggle("INVERT", false),
        d.toggle("HOLD", false),
        d.knob("DRIVE", 25),
    },
};

line_l: []f32,
line_r: []f32,
head: usize = 0,
pitch_l: []f32,
pitch_r: []f32,
pitch_head: usize = 0,
pitch_phase: f32 = 0,
rate: f32,

// Musical & mode settings.
mode: Mode = .pcm42,
era: Era = .v1983,
bits: Bits = .b16,
color: Color = .class_a_1073,
active_color: Color = .clean,
target_delay: f32 = 16320,
smooth_delay: f32 = -1,
glide: f32 = 0.0008,
feedback: f32 = 0.52,
fb_invert: bool = false,
hold: bool = false,
mod_inc: f32 = 0,
mod_excursion: f32 = 0,
lfo_phase: f32 = 0,
duck_amount: f32 = 0.35,
drive_gain: f32 = 1.0,
drive_trim: f32 = 1.0,

// Filters (clock-coupled 4th-order Butterworth, SDE-3000 pre/de-emphasis, feedback LP, DC block).
lp_coeff: f32 = 0.5,
lp_l: f32 = 0,
lp_r: f32 = 0,
aa_in: [2]d.Svf = @splat(.{}),
aa_out: [2]d.Svf = @splat(.{}),
aa_setup: [2]d.Svf.Setup = @splat(.{}),
pre_em: d.Svf = .{},
pre_em_s: d.Svf.Setup = .{},
de_em: d.Svf = .{},
de_em_s: d.Svf.Setup = .{},
dc: Pair = both(0),

// Vintage converter clock hold & noise-shaping quantizer.
clock_acc: f32 = 0,
clock_ratio: f32 = 1,
held_in: Pair = both(0),
held_out: Pair = both(0),
quant_err: Pair = both(0),
dither_seed: u32 = 0x3b71a9e5,

// NE570 compander & TC 2290 dynamic ducking envelopes.
comp_env_l: f32 = 0.08,
comp_env_r: f32 = 0.08,
duck_env: f32 = 0,
env_att: f32 = 0.01,
env_rel: f32 = 0.001,

// Physically modelled analog circuitry stage.
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
iron: studio.Iron = .{},
iron_setup: studio.Iron.Setup = .{},
has_iron: bool = false,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Horizon80 {
    const curves = studio.curves();
    const line_l = try alloc.alloc(f32, line_cap);
    errdefer alloc.free(line_l);
    const line_r = try alloc.alloc(f32, line_cap);
    errdefer alloc.free(line_r);
    const pitch_l = try alloc.alloc(f32, pitch_cap);
    errdefer alloc.free(pitch_l);
    const pitch_r = try alloc.alloc(f32, pitch_cap);
    errdefer alloc.free(pitch_r);
    @memset(line_l, 0);
    @memset(line_r, 0);
    @memset(pitch_l, 0);
    @memset(pitch_r, 0);
    return .{
        .line_l = line_l,
        .line_r = line_r,
        .pitch_l = pitch_l,
        .pitch_r = pitch_r,
        .rate = rate,
        .curves = curves,
        .stage = .{ .curve = &curves[0] },
    };
}

pub fn deinit(s: *Horizon80, alloc: std.mem.Allocator) void {
    alloc.free(s.line_l);
    alloc.free(s.line_r);
    alloc.free(s.pitch_l);
    alloc.free(s.pitch_r);
}

fn configureColor(s: *Horizon80, color: Color, drive: f32) void {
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
        .class_a_1073, .varimu => 1,
        .doa_2520 => 2,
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

pub fn begin(s: *Horizon80, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    s.era = @fromBackingInt(@intCast(p.pick("ERA")));
    s.bits = @fromBackingInt(@intCast(p.pick("BITS")));
    s.color = @fromBackingInt(@intCast(p.pick("COLOR")));

    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000.0 else d.lengths[sync - 1] * 60.0 / c.tempo;
    while (seconds > 2.0) seconds /= 2.0;
    seconds = std.math.clamp(seconds, 0.005, 2.0);
    const max_delay: f32 = @floatFromInt(line_cap - 512);
    s.target_delay = std.math.clamp(seconds * c.rate, 8.0, max_delay);
    if (s.smooth_delay < 0) s.smooth_delay = s.target_delay;

    s.glide = switch (s.mode) {
        .bbd_dm2 => d.reach(160, c.rate),
        .pcm42 => d.reach(95, c.rate),
        .sde3000 => d.reach(75, c.rate),
        .tc2290, .h3000_micro => d.reach(30, c.rate),
    };
    s.feedback = p.part("FEEDBACK");
    s.fb_invert = p.on("INVERT");
    s.hold = p.on("HOLD");
    const mod_hz = p.get("MOD HZ") * 0.01;
    s.mod_inc = mod_hz / c.rate;
    s.mod_excursion = p.part("MOD DEPTH") * 0.004 * c.rate;
    s.duck_amount = p.part("DUCK");
    const tone = p.part("TONE");
    s.configureColor(s.color, p.part("DRIVE"));

    s.env_att = d.reach(5.0, c.rate);
    s.env_rel = d.reach(120.0, c.rate);

    // Clock-coupled cutoff for BBD DM-2 (T_d = N / (2 * f_clk), N = 4096).
    const bbd_clock_hz = 4096.0 / (2.0 * @max(0.03, seconds));
    const era_clock: f32 = switch (s.era) {
        .v1981 => 20000.0,
        .v1983 => 28000.0,
        .v1985 => 36000.0,
        .modern => c.rate,
    };
    const eff_clock = if (s.mode == .bbd_dm2) @min(era_clock, bbd_clock_hz) else era_clock;
    s.clock_ratio = @min(1.0, eff_clock / c.rate);

    const era_cut: f32 = switch (s.era) {
        .v1981 => 8500.0,
        .v1983 => 12000.0,
        .v1985 => 15500.0,
        .modern => 0.46 * c.rate,
    };
    const bbd_cut = std.math.clamp(bbd_clock_hz * 0.32, 1100.0, 6200.0);
    const aa_cut = @min(0.45 * c.rate, if (s.mode == .bbd_dm2) bbd_cut else era_cut);
    s.aa_setup[0] = .init(.low, aa_cut, 0.5411961, 0, c.rate);
    s.aa_setup[1] = .init(.low, aa_cut, 1.3065630, 0, c.rate);

    // SDE-3000 complementary analog pre-emphasis / de-emphasis shelves at 3.5 kHz.
    s.pre_em_s = .init(.high_shelf, 3500.0, 0.707, 4.5, c.rate);
    s.de_em_s = .init(.high_shelf, 3500.0, 0.707, -4.5, c.rate);

    const fb_cut: f32 = switch (s.mode) {
        .bbd_dm2 => (1200.0 + tone * 3800.0) * std.math.clamp(0.30 / @max(0.04, seconds), 0.35, 1.0),
        .pcm42 => 2200.0 + tone * 12500.0,
        .sde3000 => 2600.0 + tone * 13000.0,
        .tc2290, .h3000_micro => 3500.0 + tone * 15000.0,
    };
    s.lp_coeff = std.math.clamp(1.0 - @exp(-tau * @min(0.45 * c.rate, fb_cut) / c.rate), 0.01, 0.99);
}

inline fn nextDither(s: *Horizon80) f32 {
    s.dither_seed = s.dither_seed *% 1664525 +% 1013904223;
    const a = @as(f32, @floatFromInt(s.dither_seed >> 8)) * (1.0 / 16777216.0);
    s.dither_seed = s.dither_seed *% 1664525 +% 1013904223;
    const b = @as(f32, @floatFromInt(s.dither_seed >> 8)) * (1.0 / 16777216.0);
    return a - b;
}

fn quantize(s: *Horizon80, x: Pair) Pair {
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

/// 4-point cubic Hermite (Catmull-Rom) interpolation for clickless Doppler sweeps.
inline fn readCubic(buf: []const f32, head: usize, delay: f32) f32 {
    const clamped = std.math.clamp(delay, 2.0, @as(f32, line_cap - 4));
    const floored = @floor(clamped);
    const d_int: usize = @intFromFloat(floored);
    const mu = clamped - floored;

    const idx0 = (head + line_cap - d_int) & line_mask;
    const xm1 = buf[(idx0 + 1) & line_mask];
    const x0 = buf[idx0];
    const x1 = buf[(idx0 + line_cap - 1) & line_mask];
    const x2 = buf[(idx0 + line_cap - 2) & line_mask];

    const c0 = x0;
    const c1 = 0.5 * (x1 - xm1);
    const c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
    const c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);
    return c0 + mu * (c1 + mu * (c2 + mu * c3));
}

inline fn softLimit(x: f32) f32 {
    const u = std.math.clamp(x, -3.0, 3.0);
    return u * (27.0 + u * u) / (27.0 + 9.0 * u * u);
}

inline fn bbdSaturate(x: f32) f32 {
    // MN3005 charge-transfer soft nonlinearity (~4% THD over 4096 stages when pushed).
    const u = std.math.clamp(x, -2.5, 2.5);
    return (u - 0.08 * u * u * u) / (1.0 + 0.12 * @abs(u));
}

fn runColor(s: *Horizon80, x: Pair) Pair {
    if (s.active_color == .clean) return x;
    var y = x * both(s.drive_gain);
    if (s.has_iron) y = s.iron.tick(&s.iron_setup, y);
    y = s.stage.tick(y);
    return y * both(s.drive_trim);
}

fn microPitch(s: *Horizon80, tap: Pair) Pair {
    // H3000-style dual crossfaded grain micro-pitch shifter: -9 cents Left, +9 cents Right.
    s.pitch_l[s.pitch_head] = tap[0];
    s.pitch_r[s.pitch_head] = tap[1];
    const win: f32 = 1024.0;
    // Shift ratio +/- 0.52% (~ +/- 9 cents).
    s.pitch_phase += 0.0052;
    if (s.pitch_phase >= 1.0) s.pitch_phase -= 1.0;
    const p1 = s.pitch_phase;
    const p2 = if (p1 >= 0.5) p1 - 0.5 else p1 + 0.5;
    const w1 = @sin(std.math.pi * p1);
    const w2 = @sin(std.math.pi * p2);

    // Downshift L (increasing delay), upshift R (decreasing delay).
    const dl1 = 16.0 + p1 * win;
    const dl2 = 16.0 + p2 * win;
    const dr1 = 16.0 + (1.0 - p1) * win;
    const dr2 = 16.0 + (1.0 - p2) * win;

    const readGrain = struct {
        fn f(buf: []const f32, head: usize, del: f32) f32 {
            const d0: usize = @intFromFloat(@floor(del));
            const frac = del - @as(f32, @floatFromInt(d0));
            const a = (head + pitch_cap - d0) & pitch_mask;
            const b = (head + pitch_cap - d0 - 1) & pitch_mask;
            return buf[a] + (buf[b] - buf[a]) * frac;
        }
    }.f;

    const l = (readGrain(s.pitch_l, s.pitch_head, dl1) * w1 + readGrain(s.pitch_l, s.pitch_head, dl2) * w2) * 0.78;
    const r = (readGrain(s.pitch_r, s.pitch_head, dr1) * w1 + readGrain(s.pitch_r, s.pitch_head, dr2) * w2) * 0.78;
    s.pitch_head = (s.pitch_head + 1) & pitch_mask;
    return .{ l, r };
}

pub fn tick(s: *Horizon80, in: Pair, _: Pair, cv: f32) Pair {
    // 1. Smooth VCO/BBD delay time with CV pitch-sweep modulation & quadrature LFO.
    const max_delay: f32 = @floatFromInt(line_cap - 512);
    const cv_target = std.math.clamp(s.target_delay * @exp2(cv), 8.0, max_delay);
    s.smooth_delay += s.glide * (cv_target - s.smooth_delay);

    s.lfo_phase += s.mod_inc;
    if (s.lfo_phase >= 1.0) s.lfo_phase -= 1.0;
    const lfo_l = @sin(tau * s.lfo_phase);
    const lfo_r = @cos(tau * s.lfo_phase);

    // 2. Input analog color stage + SDE-3000 pre-emphasis + vintage ADC AA filter.
    var dry_in = s.runColor(in);
    if (s.mode == .sde3000) dry_in = s.pre_em.tick(&s.pre_em_s, dry_in);
    if (s.era != .modern or s.mode == .bbd_dm2) {
        dry_in = s.aa_in[1].tick(&s.aa_setup[1], s.aa_in[0].tick(&s.aa_setup[0], dry_in));
    }

    var step_clock = true;
    if ((s.era != .modern or s.mode == .bbd_dm2) and s.clock_ratio < 0.999) {
        s.clock_acc += s.clock_ratio;
        if (s.clock_acc >= 1.0) {
            s.clock_acc -= 1.0;
            s.held_in = dry_in;
        } else {
            step_clock = false;
        }
        dry_in = s.held_in;
    }

    // 3. Cubic Hermite stereo delay tap read + feedback LP damping.
    const tap_l = readCubic(s.line_l, s.head, s.smooth_delay + lfo_l * s.mod_excursion);
    const tap_r = readCubic(s.line_r, s.head, s.smooth_delay + lfo_r * s.mod_excursion);
    s.lp_l += s.lp_coeff * (tap_l - s.lp_l);
    s.lp_r += s.lp_coeff * (tap_r - s.lp_r);

    const fb_sign: f32 = if (s.fb_invert) -1.0 else 1.0;
    const fb = s.feedback * fb_sign;

    // 4. Dynamic ducking envelope (TC 2290 style, usable in every mode).
    const mono_abs = 0.5 * (@abs(in[0]) + @abs(in[1]));
    s.duck_env += (if (mono_abs > s.duck_env) s.env_att else s.env_rel) * (mono_abs - s.duck_env);
    const duck_gain = 1.0 / (1.0 + s.duck_amount * 14.0 * s.duck_env);

    // 5. Mode-specific feedback & output processing.
    var wet = Pair{ s.lp_l, s.lp_r };
    switch (s.mode) {
        .bbd_dm2 => {
            const abs_l = @abs(dry_in[0]);
            const abs_r = @abs(dry_in[1]);
            s.comp_env_l += (if (abs_l > s.comp_env_l) s.env_att else s.env_rel) * (abs_l - s.comp_env_l);
            s.comp_env_r += (if (abs_r > s.comp_env_r) s.env_att else s.env_rel) * (abs_r - s.comp_env_r);
            const comp_l = dry_in[0] / (s.comp_env_l + 0.15);
            const comp_r = dry_in[1] / (s.comp_env_r + 0.15);
            const wl = if (s.hold) s.lp_l else bbdSaturate(comp_l + s.lp_l * fb);
            const wr = if (s.hold) s.lp_r else bbdSaturate(comp_r + s.lp_r * fb);
            s.line_l[s.head] = wl;
            s.line_r[s.head] = wr;
            wet = .{
                s.lp_l * std.math.clamp(s.comp_env_l + 0.15, 0.15, 1.25),
                s.lp_r * std.math.clamp(s.comp_env_r + 0.15, 0.15, 1.25),
            };
        },
        .pcm42, .sde3000 => {
            const q = s.quantize(.{
                if (s.hold) s.lp_l else softLimit(dry_in[0] + s.lp_l * fb),
                if (s.hold) s.lp_r else softLimit(dry_in[1] + s.lp_r * fb),
            });
            s.line_l[s.head] = q[0];
            s.line_r[s.head] = q[1];
            if (s.mode == .sde3000) wet = s.de_em.tick(&s.de_em_s, wet);
        },
        .tc2290 => {
            const q = s.quantize(.{
                if (s.hold) s.lp_l else softLimit(dry_in[0] + s.lp_r * fb),
                if (s.hold) s.lp_r else softLimit(dry_in[1] + s.lp_l * fb),
            });
            s.line_l[s.head] = q[0];
            s.line_r[s.head] = q[1];
            wet = .{ s.lp_l, -s.lp_r }; // Classic TC 2290 wide phase-inverted right tap
        },
        .h3000_micro => {
            const q = s.quantize(.{
                if (s.hold) s.lp_l else softLimit(dry_in[0] + s.lp_l * fb),
                if (s.hold) s.lp_r else softLimit(dry_in[1] + s.lp_r * fb),
            });
            s.line_l[s.head] = q[0];
            s.line_r[s.head] = q[1];
            wet = s.microPitch(wet);
        },
    }
    s.head = (s.head + 1) & line_mask;

    wet *= both(duck_gain);
    if (s.era != .modern or s.mode == .bbd_dm2) {
        if (step_clock) s.held_out = wet;
        wet = s.aa_out[1].tick(&s.aa_setup[1], s.aa_out[0].tick(&s.aa_setup[0], s.held_out));
    }
    s.dc += (wet - s.dc) * both(d.corner(8, s.rate));
    return wet - s.dc;
}

const testing = std.testing;
test "Horizon 80 runs all five architectures, ducking, hold, eras and colors cleanly" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64 };

    // 1. All 5 modes produce bounded, finite delayed echoes.
    for (0..Mode.names.len) |mode_idx| {
        var s = try Horizon80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(mode_idx);
        vals[5] = 40; // 40 ms (1920 samples)
        vals[6] = 65; // 65% feedback
        vals[10] = 0; // No ducking for basic echo check
        s.begin(.{ .v = &vals }, &clock);

        var echo_peak: f32 = 0;
        for (0..10000) |i| {
            const x: Pair = if (i < 64) both(@sin(@as(f32, @floatFromInt(i)) * 0.2) * 0.7) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            try testing.expect(@abs(y[0]) < 4.0 and @abs(y[1]) < 4.0);
            if (i >= 1800) echo_peak = @max(echo_peak, @abs(y[0]), @abs(y[1]));
        }
        try testing.expect(echo_peak > 0.03);
    }

    // 2. TC 2290 dynamic ducking attenuates wet echoes while dry input is loud.
    var unducked: f32 = 0;
    var ducked: f32 = 0;
    for ([_]f32{ 0, 100 }, [_]*f32{ &unducked, &ducked }) |duck_pct, out| {
        var s = try Horizon80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(@backingInt(Mode.tc2290));
        vals[5] = 20;
        vals[10] = duck_pct;
        s.begin(.{ .v = &vals }, &clock);
        var sum: f32 = 0;
        for (0..4000) |i| {
            const tone = @sin(tau * 440.0 * @as(f32, @floatFromInt(i)) / rate) * 0.6;
            const y = s.tick(both(tone), both(0), 0);
            if (i > 2000) sum += y[0] * y[0];
        }
        out.* = @sqrt(sum / 2000.0);
    }
    try testing.expect(ducked < unducked * 0.35);

    // 3. All 7 analog color flavors and 8-bit quantization stay finite and bounded.
    for (0..Color.names.len) |col_idx| {
        var s = try Horizon80.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[2] = @floatFromInt(@backingInt(Bits.b8));
        vals[3] = @floatFromInt(col_idx);
        vals[5] = 25;
        vals[13] = 80;
        s.begin(.{ .v = &vals }, &clock);
        for (0..3000) |i| {
            const x: Pair = if (i < 64) both(0.6) else both(0);
            const y = s.tick(x, both(0), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
        }
    }
}
