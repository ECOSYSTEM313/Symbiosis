//! Keys. One struck mechanism per card. The rack owns note allocation, VCA,
//! pedals, vibrato and stereo processing. Ratios and losses are voicing
//! choices for these instruments, not measurements of a specific piano.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const panel = @import("../../rack/vintage.zig");
const c = @import("circuits.zig");
const clamp = std.math.clamp;
const tau = std.math.tau;
const Four = @Vector(4, f32);

pub const params = [_]Module.Param{
    panel.knob("HARDNESS", 50),
    panel.knob("STRIKE", 40),
    panel.knob("UNISON", 38),
    panel.knob("STIFF", 46),
    panel.knob("LIFE", 55),
    panel.knob("DAMP", 46),
    panel.knob("BODY", 56),
    panel.knob("PICKUP", 48),
    panel.knob("BARK", 42),
    panel.knob("NOISE", 24),
    panel.knob("KEY OFF", 24),
    panel.knob("DYNAMICS", 72),
};
pub const mod_param = panel.knob("LFO TONE", 0);
pub const extra = [_]Module.Param{
    panel.range("BODY R", 1, 16, 1),
    panel.range("BELL R", 1, 24, 14),
    panel.knob("BODY FM", 34),
    panel.knob("BELL FM", 52),
    panel.knob("BELL MIX", 42),
    panel.knob("BELL DEC", 36),
    panel.range("FINE", -50, 50, 3),
    panel.knob("FEEDBACK", 16),
    panel.knob("SAW", 62),
    panel.knob("PULSE", 43),
    panel.range("WIDTH", 5, 95, 22),
};

fn lanes(x: f32) Four {
    return @splat(x);
}

const Model = enum(i32) { grand, upright, tine, reed, stage, fm, analog };

// Four damped normal modes. Contact is integrated once into initial velocity.
// Keep phase and remaining energy intact through a bend. Rotation updates
// run at control rate, the complex recurrence runs at sample rate.
const Modes = struct {
    ratio: Four = @splat(0),
    loss: Four = @splat(0),
    re: Four = @splat(0),
    im: Four = @splat(0),
    a: Four = @splat(0),
    b: Four = @splat(0),

    fn tune(m: *Modes, step: f32) void {
        const freq = m.ratio * lanes(step);
        const angle = @min(freq, lanes(0.49)) * lanes(tau);
        // Absorb modes as a glissando carries them through the guard band.
        const r = @min(m.loss, @max(lanes(0), (lanes(0.49) - freq) * lanes(25)));
        m.a = r * @cos(angle);
        m.b = r * @sin(angle);
    }

    fn advance(m: *Modes) Four {
        const x = m.a * m.re - m.b * m.im;
        m.im = m.a * m.im + m.b * m.re;
        m.re = x;
        return m.im;
    }
};

// Parallel, peak-normalized bandpass taps at fixed cabinet/board resonances.
// Prewarp once per note. The fourth tap supplies the hammer/bridge presence.
const Cabinet = struct {
    g: Four = @splat(0),
    norm: Four = @splat(0),
    bp: Four = @splat(0),
    lp: Four = @splat(0),
    const k = Four{ 0.42, 0.33, 0.48, 0.68 };

    fn init(b: *Cabinet, model: Model, sr: f32) void {
        const centres: Four = switch (model) {
            .grand => .{ 101, 212, 493, 2450 },
            .upright => .{ 148, 331, 815, 1840 },
            .tine => .{ 94, 271, 740, 2200 },
            .reed => .{ 124, 408, 1080, 2350 },
            .stage => .{ 155, 376, 960, 3120 },
            .fm => .{ 175, 362, 1040, 3420 },
            .analog => .{ 202, 588, 1330, 2730 },
        };
        inline for (0..4) |i| b.g[i] = @tan(std.math.pi * @min(0.4, centres[i] / sr));
        b.norm = lanes(1) / (lanes(1) + b.g * (b.g + k));
    }

    fn tick(b: *Cabinet, x: f32) f32 {
        const band = (b.bp + b.g * (lanes(x) - b.lp)) * b.norm;
        b.lp += lanes(2) * b.g * band;
        b.bp = lanes(2) * band - b.bp;
        return @reduce(.Add, k * band * Four{ 0.86, 0.63, -0.44, 0.61 });
    }
};

// Two parallel carrier/modulator pairs. Feedback acts on the modulator and
// uses a two-sample average. Taper the index when sideband room runs out.
const Pair = struct {
    carrier: f32 = 0,
    modulator: f32 = 0,
    prev: f32 = 0,
    older: f32 = 0,
    fn tick(a: *Pair, step: f32, ratio: f32, index: f32, feedback: f32) f32 {
        const room = @max(0, 0.46 - step) / @max(0.000001, step * ratio);
        const fb = feedback * 0.5 * clamp(room - 2, 0, 1);
        const mod = @sin(tau * a.modulator + fb * (a.prev + a.older));
        a.older = a.prev;
        a.prev = mod;
        const theta = tau * a.carrier + mod * @min(index, @max(0, room - 1));
        a.carrier += step;
        a.modulator += step * ratio;
        a.carrier -= @floor(a.carrier);
        a.modulator -= @floor(a.modulator);
        return @sin(theta);
    }
};

pub const Voice = struct {
    modes: [5]Modes = @splat(.{}),
    cabinet: Cabinet = .{},
    fm: [2]Pair = @splat(.{}),
    divider: c.Osc = .{},
    oscillator: c.Osc = .{},
    model: Model = .grand,
    banks: usize = 0,
    step: f32 = 0,
    age: u5 = 0,
    seed: u32 = 1,
    held: bool = false,
    intensity: f32 = 0,
    hardness: f32 = 0,
    life: f32 = 0,
    ring: f32 = 1,
    bell: f32 = 1,
    ring_loss: f32 = 0,
    bell_loss: f32 = 0,
    touch: f32 = 1,
    touch_loss: f32 = 0,
    thud: f32 = 1,
    thud_loss: f32 = 0,
    damper: f32 = 1,
    damper_loss: f32 = 0,
    knock: f32 = 0,
    knock_loss: f32 = 0,
    noise: f32 = 0,
    bridge: f32 = 0,
    tone: f32 = 0,
    dc: f32 = 0,
    tail: f32 = 0,
    last: f32 = 0,

    // Strings use fourteen partials and up to two more slightly mistuned
    // strings on each of the first three partials. Splitting their energy
    // between a bright prompt response and slower partners yields a double
    // decay. Normalize dispersion by the first mode to preserve tuning.
    fn strings(v: *Voice, p: []const f32, sr: f32, hz: f32) void {
        const position = 0.062 + 0.00143 * p[13];
        const weight = @sin(std.math.pi * position);
        const scale: f32 = switch (v.model) {
            .upright => 0.00066,
            .stage => 0.0018,
            else => 0.00023,
        };
        const stiff = scale * p[15] / 46 * clamp(0.74 + hz / 980 + 18 / hz, 1, 6);
        const width = p[14] * @as(f32, if (v.model == .upright) 0.000051 else 0.000029);
        const pair = clamp((hz - 48) / 34, 0, 1);
        const third = if (v.model == .stage) 0 else clamp((hz - 100) / 56, 0, 1);
        const cutoff = 1.9 + 10.5 * v.hardness * v.hardness;
        const damp = 0.12 + 0.0058 * p[17];
        v.banks = 5;
        for (&v.modes, 0..) |*group, i| {
            inline for (0..4) |j| {
                const slot = i * 4 + j;
                const n: f32 = @floatFromInt(if (slot < 14) slot + 1 else (slot - 14) % 3 + 1);
                const side: f32 = if (slot < 14) 0 else if (slot < 17) 1 else -0.81;
                const f = n * @sqrt((1 + stiff * n * n) / (1 + stiff)) * (1 + width * side);
                const share: f32 = if (side > 0) 0.22 * pair else if (side < 0) 0.16 * third else if (n <= 3) 1 - 0.22 * pair - 0.16 * third else 1;
                // Strike location makes spectral nulls. The felt progressively
                // muffles modes above its velocity-dependent contact bandwidth.
                const shape = @sin(std.math.pi * n * position) / (weight * n);
                const roll = (n - 1) / cutoff;
                const amp = share * shape / (@sqrt(n) * (1 + roll * roll));
                const speed = (1 + (n - 1) * damp) * @as(f32, if (side == 0) 1.22 else 0.66);
                group.ratio[j] = f;
                group.re[j] = amp * clamp((0.47 - hz / sr * f) * 16, 0, 1);
                group.loss[j] = @exp(-6.907755 * speed / (sr * v.life));
            }
        }
    }

    // A flexural attack over a pitched body. The tine's second low mode
    // stores energy in its tonebar. Reed pitch sags briefly after impact.
    fn forks(v: *Voice, p: []const f32, sr: f32, hz: f32) void {
        const tine = v.model == .tine;
        const ratio = if (tine)
            [8]f32{ 1, 1.001, 2.002, 3.008, 6.267, 11.42, 17.55, 24.8 }
        else
            [8]f32{ 1, 2.005, 3.015, 4.04, 5.12, 6.45, 8.92, 12.6 };
        const weights = if (tine)
            [8]f32{ 0.82, 0.18, 0.103, 0.064, 0.23, 0.13, 0.074, 0.046 }
        else
            [8]f32{ 1, 0.23, 0.26, 0.14, 0.11, 0.07, 0.058, 0.04 };
        v.banks = 2;
        inline for (0..8) |i| {
            const group = &v.modes[i / 4];
            const j = i % 4;
            const f: f32 = if (tine and i == 1) 1 + p[14] * 0.00003 else ratio[i] * (1 + p[15] * 0.000005 * (ratio[i] - 1));
            const strike = @cos((f - 1) * (0.032 + p[13] * 0.0025));
            const shape = if (f < 1.1) 1 else strike * v.hardness * 1.55;
            const speed: f32 = if (tine and i == 1) 0.55 else 1 + (f - 1) * (0.4 + 0.014 * p[17]) * @as(f32, if (tine and i >= 4) 2.9 else 1);
            group.ratio[j] = f;
            group.re[j] = shape * weights[i] * clamp((0.47 - hz / sr * f) * 16, 0, 1);
            group.loss[j] = @exp(-6.907755 * speed / (sr * v.life));
        }
    }

    fn hit(v: *Voice, p: []const f32, sr: f32, hz: f32, velocity: f32, model: Model) void {
        v.* = .{ .model = model, .seed = v.seed, .tail = v.last };
        const vel = clamp(velocity, 0, 1);
        v.intensity = 1 - (1 - vel) * p[23] * 0.01;
        v.hardness = (0.23 + 0.0077 * p[12]) * (0.21 + 0.79 * v.intensity);
        const t60: f32 = switch (model) {
            .grand => 8.4,
            .upright => 5.4,
            .tine => 5.7,
            .reed => 3.7,
            .stage => 4.8,
            .fm => 6.1,
            .analog => 4.4,
        };
        v.life = t60 * @sqrt(262 / clamp(hz, 44, 4200)) * @exp2((p[16] - 55) / 35);
        v.ring_loss = @exp(-6.907755 / (sr * v.life));
        v.bell_loss = @exp(-1 / (sr * (0.025 + 0.000088 * p[54] * p[54])));
        v.touch_loss = @exp(-1 / (sr * (0.00016 + 0.0007 * (1 - v.hardness))));
        v.thud_loss = @exp(-150 / sr);
        v.knock_loss = @exp(-74 / sr);
        v.damper_loss = @exp(-(9 + 0.42 * p[17]) / sr);
        v.cabinet.init(model, sr);
        switch (model) {
            .grand, .upright, .stage => v.strings(p, sr, hz),
            .tine, .reed => v.forks(p, sr, hz),
            else => {},
        }
    }

    fn electric(v: *Voice, p: []const f32, step: f32, motion: f32) f32 {
        const depth = v.hardness * (1 + 0.65 * motion);
        const fb = 0.008 * p[56] * depth;
        const body = v.fm[0].tick(step, p[49], 0.041 * p[51] * depth * v.ring * v.ring, fb);
        const bell_step = step * @exp2(p[55] / 1200);
        const bell = v.fm[1].tick(bell_step, p[50], 0.032 * p[52] * depth * v.bell, fb * v.bell);
        const attack = 0.012 * p[53] * v.bell;
        return 0.41 * (body + attack * bell) * v.ring / (1 + 0.58 * attack);
    }

    fn analog(v: *Voice, p: []const f32, step: f32, motion: f32) f32 {
        // Traveler-style ripple pair. The upper octave clocks a divide-by-two
        // tap. The independent saw can drift a few cents around the divider.
        const width = clamp(p[59] * 0.01 + motion * 0.22, 0.06, 0.94);
        const d = v.divider.tick(2 * step, 0.5, false);
        const a = v.oscillator.tick(step * (1 + p[14] * 0.000019), width, false);
        const taps = (d.sub * 0.42 + d.tri * v.ring * v.hardness) * clamp((0.21 - step) * 20, 0, 1);
        // Invert pulse polarity so the two fundamentals reinforce.
        return 0.00395 * v.ring * (p[57] * a.saw - p[58] * (a.pulse + taps));
    }

    fn mechanical(v: *Voice, p: []const f32, sr: f32, step: f32, motion: f32) f32 {
        if (v.age == 0) {
            const sag: f32 = if (v.model == .reed) 0.0025 * v.intensity * v.thud else 0;
            const target = step * (1 - sag);
            if (@abs(target - v.step) > 0.000015 * target) {
                v.step = target;
                for (v.modes[0..v.banks]) |*m| m.tune(target);
            }
        }
        v.age +%= 1;
        var sum: Four = @splat(0);
        for (v.modes[0..v.banks]) |*m| sum += m.advance();
        const x = @reduce(.Add, sum);
        const pickup = clamp(0.01 * p[19] + motion * 0.3, 0, 1);
        const bark = p[20] * 0.01 * v.intensity * v.intensity;
        return switch (v.model) {
            .tine => blk: {
                // Offset in the magnetic field changes even harmonics. The
                // harder the key strike, the more the tine enters saturation.
                const bias = 0.04 + pickup * 0.77;
                const excursion = x * (0.59 + bark * (0.65 + pickup));
                break :blk 0.59 * (c.sat(bias + excursion) - c.sat(bias));
            },
            .reed => blk: {
                // Change in capacitance C(x)-C(0), normalized to unit slope
                // at rest. Keep clearance positive at all deflections.
                const gap = 0.24 + 0.56 * pickup;
                const deflection = c.sat(x * (0.69 + 0.68 * bark));
                break :blk 0.63 * c.sat(deflection / (1 - gap * deflection));
            },
            .stage => blk: {
                v.bridge += (x - v.bridge) * (1150 / (sr + 1150));
                break :blk 0.53 * c.sat((0.54 + 0.32 * bark) * (0.77 * x + pickup * (x - v.bridge)));
            },
            else => blk: {
                v.bridge += (x - v.bridge) * (5300 / (sr + 5300));
                const air = 1 + 0.75 * (pickup - 0.5);
                break :blk 0.342 * (v.bridge + air * (x - v.bridge)) * (1 + 0.1 * bark);
            },
        };
    }

    pub fn tick(v: *Voice, p: []const f32, sr: f32, hz: f32, lf: f32, start: bool, gate: bool, velocity: f32, pressure: f32, model: i32) f32 {
        const kind: Model = @fromBackingInt(@intCast(clamp(model, 0, 6)));
        const freq = @max(1, hz);
        if (start or (gate and (!v.held or v.model != kind))) v.hit(p, sr, freq, velocity, kind);
        if (!gate and v.held) v.knock = 0.0025 * p[22];
        v.held = gate;
        const step = freq / sr;
        const motion = clamp(lf * p[35] * 0.01 + pressure * 0.48, -1, 1);
        const raw = switch (kind) {
            .fm => v.electric(p, step, motion),
            .analog => v.analog(p, step, motion),
            else => v.mechanical(p, sr, step, motion),
        };
        v.ring *= v.ring_loss;
        v.bell *= v.bell_loss;
        v.touch *= v.touch_loss;
        v.thud *= v.thud_loss;
        if (!gate) v.damper *= v.damper_loss;
        // Brief filtered hammer and key-off noises excite the same cabinet.
        v.seed = v.seed *% 1664525 +% 1013904223;
        const white = @as(f32, @floatFromInt(v.seed >> 8)) / 8388608 - 1;
        const noise_rate = if (gate) 5500 + 24500 * v.hardness else 3100;
        v.noise += (white - v.noise) * (noise_rate / (sr + noise_rate));
        const impact = v.noise * (v.thud * v.hardness * p[21] * 0.003 + v.knock);
        v.knock *= v.knock_loss;
        const body = 0.007 * p[18];
        const strike = raw * v.damper * (0.55 + 0.45 * v.intensity) * (1 - v.touch);
        const x = strike + impact;
        const resonated = (1 - 0.23 * body) * x + body * v.cabinet.tick(x);
        const brightness = clamp(0.1 + 0.87 * v.hardness + motion * 0.5, 0, 1);
        const sweep: f32 = if (kind == .analog) 0.15 + v.ring * v.ring else 1;
        const speed = 5 * freq + 2800 + 66400 * brightness * brightness * sweep;
        v.tone += (resonated - v.tone) * (speed / (sr + speed));
        v.dc += (v.tone - v.dc) * (85 / (sr + 85));
        // Retain the last sample briefly through a stolen card or model change.
        v.last = (v.tone - v.dc) * clamp((0.46 - step) * 20, 0, 1) + v.tail * v.touch;
        return v.last;
    }
};

fn defaults() [60]f32 {
    var p: [60]f32 = @splat(0);
    for (params, 12..) |desc, j| p[j] = @floatFromInt(desc.initial);
    for (extra, 49..) |desc, j| p[j] = @floatFromInt(desc.initial);
    return p;
}

test "Keys all mechanisms hold concert pitch, respond to velocity and let the damper close" {
    const p = defaults();
    for (std.enums.values(Model)) |kind| {
        var hard: Voice = .{};
        var soft: Voice = .{};
        const model = @backingInt(kind);
        var power: f32 = 0;
        var soft_power: f32 = 0;
        var re: f32 = 0;
        var im: f32 = 0;
        var rest: f32 = 0;
        try std.testing.expectEqual(0, hard.tick(&p, 48000, 220, 0, false, false, 1, 0, model));
        for (0..24000) |i| {
            const y = hard.tick(&p, 48000, 220, 0, i == 0, i < 12000, 0.87, 0, model);
            if (i < 12000) {
                const x = soft.tick(&p, 48000, 220, 0, i == 0, true, 0.2, 0, model);
                const angle = tau * 220.0 * @as(f32, @floatFromInt(i)) / 48000;
                power += y * y;
                soft_power += x * x;
                re += y * @cos(angle);
                im += y * @sin(angle);
            } else if (i >= 23000) rest += y * y;
        }
        const rms = @sqrt(power / 12000);
        try std.testing.expect(rms > 0.12 and rms < 0.45);
        try std.testing.expect(power > 1.2 * soft_power);
        // At least 40% of energy in the commanded fundamental over 55 cycles.
        try std.testing.expect(2 * (re * re + im * im) > 0.4 * 12000 * power);
        try std.testing.expect(@sqrt(rest / 1000) < 0.001);
    }
}

test "Keys string dispersion preserves the root, with fewer strings in the bass and on stage" {
    var p = defaults();
    p[15] = 100;
    var v: Voice = .{};
    v.hit(&p, 44100, 40, 1, .grand);
    try std.testing.expectEqual(0, v.modes[3].re[2]);
    v.hit(&p, 44100, 220, 1, .grand);
    try std.testing.expectEqual(1, v.modes[0].ratio[0]);
    try std.testing.expect(v.modes[0].ratio[3] > 4);
    try std.testing.expect(v.modes[3].re[2] > 0 and v.modes[4].re[1] > 0);
    try std.testing.expect(v.modes[3].loss[2] > v.modes[0].loss[0]);
    const grand_fourth = v.modes[0].ratio[3];
    v.hit(&p, 44100, 220, 1, .stage);
    try std.testing.expectEqual(0, v.modes[4].re[1]);
    try std.testing.expect(v.modes[0].ratio[3] > grand_fourth);
}

test "Keys both FM ratios independently shift sidebands and reject out-of-band modulation" {
    const p = defaults();
    for ([_]usize{ 49, 50 }) |index| {
        var q = p;
        q[index] = 4;
        var a: Voice = .{};
        var b: Voice = .{};
        var delta: f32 = 0;
        for (0..4096) |i| {
            const x = a.tick(&p, 44100, 330, 0, i == 0, true, 1, 0, 5);
            const y = b.tick(&q, 44100, 330, 0, i == 0, true, 1, 0, 5);
            delta += @abs(x - y);
        }
        try std.testing.expect(delta > 10);
    }
    var hot: Pair = .{};
    var clean: Pair = .{};
    for (0..200) |_| {
        try std.testing.expectEqual(clean.tick(0.05, 14, 0, 0), hot.tick(0.05, 14, 4, 1));
    }
}

test "Keys bend and switch mechanisms under load across host rates" {
    var p = defaults();
    for (params, 12..) |desc, j| p[j] = @floatFromInt(desc.max);
    for (extra, 49..) |desc, j| p[j] = @floatFromInt(desc.max);
    p[35] = 100;
    for ([_]f32{ 22050, 44100, 96000, 192000 }) |sr| {
        var v: Voice = .{};
        for (std.enums.values(Model)) |kind| {
            for (0..2048) |i| {
                const t = @as(f32, @floatFromInt(i)) / 2048;
                const hz = 27.5 * @exp2(10 * t);
                const y = v.tick(&p, sr, hz, 2 * t - 1, i == 0 and kind == .grand, true, 1, 1, @backingInt(kind));
                try std.testing.expect(@abs(y) < 6);
            }
        }
    }
}

test "Keys held notes follow a bend and live tone modulation without retriggering" {
    var p = defaults();
    p[35] = 75;
    for (std.enums.values(Model)) |kind| {
        const model = @backingInt(kind);
        var v: Voice = .{};
        for (0..2400) |i| _ = v.tick(&p, 48000, 220, 0, i == 0, true, 0.8, 0, model);
        var dry = v;
        var old: [2]f32 = @splat(0);
        var now: [2]f32 = @splat(0);
        var difference: f32 = 0;
        for (0..4800) |i| {
            const t = tau * @as(f32, @floatFromInt(i)) / 48000;
            const x = dry.tick(&p, 48000, 330, 0, false, true, 0.8, 0, model);
            const y = v.tick(&p, 48000, 330, 0.5, false, true, 0.8, 0.5, model);
            difference += @abs(x - y);
            old[0] += y * @cos(t * 220);
            old[1] += y * @sin(t * 220);
            now[0] += y * @cos(t * 330);
            now[1] += y * @sin(t * 330);
        }
        try std.testing.expect(difference > 1);
        try std.testing.expect(@abs(now[0]) + @abs(now[1]) > 8 * (@abs(old[0]) + @abs(old[1])) + 20);
    }
}
