//! Vox 330: physically modelled vintage analog vocoder, after the Roland VP-330
//! Vocoder Plus, Korg VC-10, EMS Vocoder 2000 and Sennheiser VSM-201.
//! Features 4 authentic cascaded analog filter-bank topologies (10 to 20 bands),
//! an unvoiced sibilance/consonant detector, built-in analog string/chord/pulse
//! carriers or external rack sidechain, spectral vowel HOLD freeze, odd/even
//! stereo band panning, a 3-phase VP-330 BBD ensemble chorus, and modeled
//! analog output circuitry.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Vox330 = @This();
const tau: f32 = std.math.tau;

pub const Model = enum {
    vp330,
    vc10,
    ems2000,
    vsm201,
    pub const names = [_][]const u8{ "VP-330", "VC-10", "EMS 2000", "VSM-201" };
};

pub const Carrier = enum {
    external,
    vp_strings,
    saw_chord,
    pulse_buzz,
    whisper,
    pub const names = [_][]const u8{ "External", "VP Strings", "Saw Chord", "Pulse Buzz", "Whisper" };
};

pub const Color = enum {
    clean,
    class_a_1073,
    triode,
    varimu,
    germanium,
    pub const names = [_][]const u8{ "Clean", "1073 Class-A", "Triode", "Vari-Mu", "Germanium" };
};

const max_bands = 20;
const chorus_len = 2048;
const chorus_mask = chorus_len - 1;

const Spec = struct {
    bands: usize,
    low_hz: f32,
    high_hz: f32,
    q_scale: f32,
    steep: bool,
};

fn specOf(model: Model) Spec {
    return switch (model) {
        .vp330 => .{ .bands = 10, .low_hz = 110, .high_hz = 5400, .q_scale = 0.85, .steep = false },
        .vc10 => .{ .bands = 20, .low_hz = 100, .high_hz = 7500, .q_scale = 1.10, .steep = false },
        .ems2000 => .{ .bands = 16, .low_hz = 80, .high_hz = 8200, .q_scale = 1.25, .steep = true },
        .vsm201 => .{ .bands = 20, .low_hz = 75, .high_hz = 9500, .q_scale = 1.35, .steep = true },
    };
}

pub const info = Info{
    .name = "Vox 330",
    .what = "Vintage analog vocoder",
    .words = "vocoder vintage roland vp-330 korg vc-10 ems 2000 sennheiser vsm-201 choir strings robot voice formant ensemble",
    .side = "Carrier",
    .cv = "Pitch",
    .whole = true,
    .mix = 100,
    .params = &.{
        d.choice("MODEL", &Model.names, 0),
        d.choice("CARRIER", &Carrier.names, 1),
        d.range("FORMANT", -24, 24, 0),
        d.range("NOTE", 24, 84, 48),
        d.fine("ATTACK", 1, 500, 18),
        d.curved("RELEASE", 5, 1500, 55),
        d.knob("SIBILANCE", 40),
        d.knob("SPREAD", 65),
        d.knob("ENSEMBLE", 45),
        d.toggle("HOLD", false),
        d.choice("COLOR", &Color.names, 1),
        d.tenths("OUT DB", -240, 240, 30),
    },
};

// Analysis (modulator/voice) and Synthesis (carrier) cascaded 4th-order bandpass banks.
ana: [max_bands][2]d.Svf = @splat(@splat(.{})),
syn: [max_bands][2]d.Svf = @splat(@splat(.{})),
ana_s: [max_bands]d.Svf.Setup = @splat(.{}),
syn_s: [max_bands]d.Svf.Setup = @splat(.{}),
env: [max_bands]f32 = @splat(0),

// Unvoiced sibilance detector (high-pass > 3.8 kHz vs low-pass < 1.2 kHz).
sib_hp: d.Svf = .{},
sib_lp: d.Svf = .{},
sib_hp_s: d.Svf.Setup = .{},
sib_lp_s: d.Svf.Setup = .{},
sib_hi_env: f32 = 0,
sib_lo_env: f32 = 0,
noise: d.Noise = .{},

// Built-in analog string/chord/pulse carrier oscillator phases.
phases: [4]f32 = .{ 0, 0.21, 0.47, 0.73 },
vib_phase: f32 = 0,

// Built-in 3-phase Roland VP-330 BBD Ensemble Chorus.
chorus_l: [chorus_len]f32 = @splat(0),
chorus_r: [chorus_len]f32 = @splat(0),
chorus_head: usize = 0,
chorus_phase: f32 = 0,

// Modeled analog output circuitry.
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
active_color: Color = .clean,
dc: Pair = both(0),

// Active parameters.
rate: f32 = 48000,
sided: bool = false,
model: Model = .vp330,
carrier: Carrier = .vp_strings,
bands: usize = 10,
steep: bool = false,
base_hz: f32 = 130.81,
attack: f32 = 0.05,
release: f32 = 0.01,
sibilance: f32 = 0.4,
spread: f32 = 0.65,
ensemble: f32 = 0.45,
hold: bool = false,
out_gain: f32 = 1.0,

pub fn init(_: std.mem.Allocator, rate: f32) !Vox330 {
    const curves = studio.curves();
    return .{
        .rate = rate,
        .curves = curves,
        .stage = .{ .curve = &curves[0] },
    };
}

pub fn deinit(_: *Vox330, _: std.mem.Allocator) void {}

fn configureColor(s: *Vox330, color: Color) void {
    if (color == s.active_color) return;
    s.active_color = color;
    const circuit: ?studio.Circuit = switch (color) {
        .clean => null,
        .class_a_1073 => .class_a_1073,
        .triode => .triode,
        .varimu => .varimu,
        .germanium => .germanium,
    };
    if (circuit) |k| {
        s.stage = .{ .curve = &s.curves[@backingInt(k)] };
        s.stage.set(k, 0, s.rate);
    }
}

pub fn begin(s: *Vox330, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.sided = c.sided;
    s.model = @fromBackingInt(@intCast(p.pick("MODEL")));
    s.carrier = @fromBackingInt(@intCast(p.pick("CARRIER")));
    const spec = specOf(s.model);
    if (spec.bands != s.bands) {
        for (0..max_bands) |i| {
            s.ana[i] = @splat(.{});
            s.syn[i] = @splat(.{});
            s.env[i] = 0;
        }
        s.bands = spec.bands;
    }
    s.steep = spec.steep;

    const step = std.math.pow(f32, spec.high_hz / spec.low_hz, 1.0 / @as(f32, @floatFromInt(s.bands - 1)));
    const base_q = 1.0 / ((@sqrt(step) - 1.0 / @sqrt(step)) * 1.45) * spec.q_scale;
    const q = std.math.clamp(base_q, 1.6, 12.0);
    const shift = @exp2(p.get("FORMANT") / 12.0);
    for (0..s.bands) |i| {
        const hz = spec.low_hz * std.math.pow(f32, step, @as(f32, @floatFromInt(i)));
        s.ana_s[i] = .init(.band, @min(0.45 * c.rate, hz), q, 0, c.rate);
        s.syn_s[i] = .init(.band, std.math.clamp(hz * shift, 40.0, 0.45 * c.rate), q, 0, c.rate);
    }

    s.sib_hp_s = .init(.high, 3800.0, 0.707, 0, c.rate);
    s.sib_lp_s = .init(.low, 1200.0, 0.707, 0, c.rate);

    s.base_hz = 440.0 * @exp2((p.get("NOTE") - 69.0) / 12.0);
    s.attack = d.reach(p.get("ATTACK") * 0.1, c.rate);
    s.release = d.reach(p.get("RELEASE"), c.rate);
    s.sibilance = p.part("SIBILANCE");
    s.spread = p.part("SPREAD");
    s.ensemble = p.part("ENSEMBLE");
    s.hold = p.on("HOLD");
    s.out_gain = d.linear(p.get("OUT DB") * 0.1);
    s.configureColor(@fromBackingInt(@intCast(p.pick("COLOR"))));
}

inline fn carrierSample(s: *Vox330, side: Pair, cv: f32) Pair {
    if (s.carrier == .external and s.sided) return side;
    if (s.carrier == .whisper) {
        return .{ s.noise.next() * 0.65, s.noise.next() * 0.65 };
    }
    s.vib_phase += 5.4 / s.rate;
    if (s.vib_phase >= 1.0) s.vib_phase -= 1.0;
    const vib = 1.0 + 0.004 * @sin(tau * s.vib_phase);
    const hz = std.math.clamp(s.base_hz * @exp2(cv) * vib, 24.0, 0.25 * s.rate);

    const ratios: [4]f32 = switch (s.carrier) {
        .vp_strings, .external => .{ 1.0, 1.003, 1.997, 2.005 },
        .saw_chord => .{ 1.0, 1.498, 2.002, 2.996 },
        .pulse_buzz => .{ 0.998, 1.002, 1.999, 0.5 },
        .whisper => .{ 1, 1, 1, 1 },
    };
    var l: f32 = 0;
    var r: f32 = 0;
    for (&s.phases, ratios, 0..) |*ph, rat, idx| {
        ph.* += (hz * rat) / s.rate;
        ph.* -= @floor(ph.*);
        const w: f32 = if (s.carrier == .pulse_buzz)
            (if (ph.* < 0.38) @as(f32, 0.8) else -0.8)
        else
            2.0 * ph.* - 1.0;
        if (idx % 2 == 0) l += w else r += w;
    }
    return .{ l * 0.38, r * 0.38 };
}

fn runEnsemble(s: *Vox330, in: Pair) Pair {
    if (s.ensemble < 0.001) return in;
    s.chorus_l[s.chorus_head] = in[0];
    s.chorus_r[s.chorus_head] = in[1];
    s.chorus_phase += 0.58 / s.rate;
    if (s.chorus_phase >= 1.0) s.chorus_phase -= 1.0;

    const readTap = struct {
        fn f(buf: *const [chorus_len]f32, head: usize, delay: f32) f32 {
            const d0: usize = @intFromFloat(@floor(delay));
            const frac = delay - @as(f32, @floatFromInt(d0));
            const a = (head + chorus_len - d0) & chorus_mask;
            const b = (head + chorus_len - d0 - 1) & chorus_mask;
            return buf[a] + frac * (buf[b] - buf[a]);
        }
    }.f;

    // 3-phase (0, 120, 240 deg) Solina / VP-330 BBD ensemble modulation.
    const base = 0.009 * s.rate;
    const exc = 0.0032 * s.rate;
    var wl: f32 = 0;
    var wr: f32 = 0;
    inline for (0..3) |k| {
        const ang = tau * (s.chorus_phase + @as(f32, @floatFromInt(k)) / 3.0);
        const dl = base + @sin(ang) * exc;
        const dr = base + @cos(ang) * exc;
        wl += readTap(&s.chorus_l, s.chorus_head, dl);
        wr += readTap(&s.chorus_r, s.chorus_head, dr);
    }
    s.chorus_head = (s.chorus_head + 1) & chorus_mask;
    return in * both(1.0 - 0.45 * s.ensemble) + Pair{ wl * 0.36, wr * 0.36 } * both(s.ensemble);
}

pub fn tick(s: *Vox330, in: Pair, side: Pair, cv: f32) Pair {
    // 1. Modulator (voice) analysis & unvoiced sibilance detector.
    const voice_mono = 0.5 * (in[0] + in[1]);
    const voice_pair = both(voice_mono);
    const hi_voice = s.sib_hp.tick(&s.sib_hp_s, voice_pair)[0];
    const lo_voice = s.sib_lp.tick(&s.sib_lp_s, voice_pair)[0];
    s.sib_hi_env += (@abs(hi_voice) - s.sib_hi_env) * s.attack;
    s.sib_lo_env += (@abs(lo_voice) - s.sib_lo_env) * s.attack;
    const unvoiced = std.math.clamp((s.sib_hi_env - s.sib_lo_env * 0.65) * 4.5, 0.0, 1.0) * s.sibilance;

    // 2. Carrier generation (external sidechain or built-in vintage analog string/chord).
    const car = s.carrierSample(side, cv);
    const sibilant_noise = Pair{ s.noise.next() * unvoiced * 0.55, s.noise.next() * unvoiced * 0.55 };

    // 3. Cascaded analog filter bank analysis -> envelope follower -> synthesis.
    var sum = both(0);
    const norm = (if (s.steep) @as(f32, 6.5) else 3.8) / @sqrt(@as(f32, @floatFromInt(s.bands)));
    const top_start = s.bands * 2 / 3;
    for (0..s.bands) |i| {
        if (!s.hold) {
            var a = s.ana[i][0].tick(&s.ana_s[i], voice_pair);
            if (s.steep) a = s.ana[i][1].tick(&s.ana_s[i], a);
            const mag = @abs(a[0]);
            const coeff = if (mag > s.env[i]) s.attack else s.release;
            s.env[i] += (mag - s.env[i]) * coeff;
        }
        // Inject unvoiced consonant noise into the upper third of the filter bank.
        const band_in = if (i >= top_start) car + sibilant_noise else car;
        var y = s.syn[i][0].tick(&s.syn_s[i], band_in);
        if (s.steep) y = s.syn[i][1].tick(&s.syn_s[i], y);
        const gain = s.env[i] * norm;
        const pan_l: f32 = if (i % 2 == 0) 1.0 else 1.0 - 0.65 * s.spread;
        const pan_r: f32 = if (i % 2 == 1) 1.0 else 1.0 - 0.65 * s.spread;
        sum += Pair{ y[0] * gain * pan_l, y[1] * gain * pan_r };
    }

    // 4. VP-330 3-phase BBD Ensemble Chorus + modeled analog output stage.
    var out = s.runEnsemble(sum * both(s.out_gain));
    if (s.active_color != .clean) {
        out = s.stage.tick(out * both(1.45)) * both(1.0 / 1.45);
    }
    s.dc += (out - s.dc) * both(d.corner(10, s.rate));
    return out - s.dc;
}

const testing = std.testing;
test "Vox 330 vocodes across all four hardware filter banks, carriers, hold and colors" {
    const alloc = testing.allocator;
    const rate: f32 = 48000;
    const clock = Clock{ .rate = rate, .tempo = 120, .playing = true, .frames = 64, .sided = true };

    for (0..Model.names.len) |m_idx| {
        var s = try Vox330.init(alloc, rate);
        defer s.deinit(alloc);
        var vals: [info.params.len]f32 = undefined;
        for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
        vals[0] = @floatFromInt(m_idx);
        vals[1] = @floatFromInt(m_idx % Carrier.names.len);
        vals[10] = @floatFromInt(m_idx % Color.names.len);
        s.begin(.{ .v = &vals }, &clock);

        var peak: f32 = 0;
        for (0..6000) |i| {
            const t = @as(f32, @floatFromInt(i)) / rate;
            // Synthetic voiced + sibilant modulator and saw-like external carrier.
            const voice = @sin(tau * 320.0 * t) * 0.5 + @sin(tau * 1100.0 * t) * 0.35 + @sin(tau * 5200.0 * t) * 0.2;
            const ext = (@mod(t * 110.0, 1.0) * 2.0 - 1.0) * 0.6;
            const y = s.tick(both(voice), both(ext), 0);
            try testing.expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
            try testing.expect(@abs(y[0]) < 8.0 and @abs(y[1]) < 8.0);
            peak = @max(peak, @abs(y[0]), @abs(y[1]));
        }
        try testing.expect(peak > 0.05);
    }

    // HOLD freezes the spectral envelope so vocoding continues even after the modulator stops.
    var s = try Vox330.init(alloc, rate);
    defer s.deinit(alloc);
    var vals: [info.params.len]f32 = undefined;
    for (info.params, &vals) |param, *v| v.* = @floatFromInt(param.initial);
    vals[1] = @floatFromInt(@backingInt(Carrier.vp_strings));
    s.begin(.{ .v = &vals }, &clock);
    for (0..2000) |i| {
        const t = @as(f32, @floatFromInt(i)) / rate;
        _ = s.tick(both(@sin(tau * 500.0 * t) * 0.6), both(0), 0);
    }
    vals[9] = 1; // HOLD On
    s.begin(.{ .v = &vals }, &clock);
    var held_peak: f32 = 0;
    for (0..2000) |_| {
        const y = s.tick(both(0), both(0), 0);
        held_peak = @max(held_peak, @abs(y[0]), @abs(y[1]));
    }
    try testing.expect(held_peak > 0.05);
}
