//! Adapted from the supplied Romulus1 research, with independent per-voice state.
const std = @import("std");

inline fn fastTanh(x: f64) f64 {
    const c = std.math.clamp(x, -3.0, 3.0);
    const c2 = c * c;
    return c * (27.0 + c2) / (27.0 + 9.0 * c2);
}

// Exact derivative of the clamped rational saturator used by the implicit solve.
fn slope(x: f64) f64 {
    if (@abs(x) >= 3) return 0;
    const r = (9 - x * x) / (9 + 3 * x * x);
    return r * r;
}
pub const VcaMode = enum(u8) {
    linear,
    exponential,
};

pub const Vca2000 = struct {
    cv_smooth: f64 = 0.0,
    drive: f64 = 1.0, // >1.0 pushes the OTA input stage into warm saturation

    /// Maps normalized CV [0.0, 1.0] to an exact 80 dB exponential curve
    /// that cleanly hits 0.0 at cv=0 and 1.0 at cv=1 (no -80 dB noise floor leak).
    inline fn expCurve80dB(cv: f64) f64 {
        const floor = 1e-4; // -80 dB
        const raw = std.math.pow(f64, 10.0, (cv - 1.0) * 4.0);
        return (raw - floor) / (1.0 - floor);
    }

    /// `cv`: control voltage in [0.0, 1.0] (clamped safely)
    /// `inv_sr`: 1.0 / sample_rate
    pub inline fn tick(
        self: *Vca2000,
        input: f32,
        cv: f64,
        mode: VcaMode,
        inv_sr: f64,
    ) f32 {
        const clamped_cv = std.math.clamp(cv, 0.0, 1.0);

        // ~0.5 ms 1-pole CV smoother to prevent clicks on stepped automation
        const alpha = 1.0 - @exp(-inv_sr / 0.0005);
        self.cv_smooth += alpha * (clamped_cv - self.cv_smooth);

        const gain = switch (mode) {
            .linear => self.cv_smooth,
            .exponential => expCurve80dB(self.cv_smooth),
        };

        // Model SSM2020/OTA input headroom before gain scaling
        const shaped_in = fastTanh(@as(f64, input) * self.drive);
        return @floatCast(shaped_in * gain);
    }
};

pub const EnvStage = enum(u8) {
    idle,
    delay,
    attack,
    decay,
    sustain,
    release,
};

pub const EnvParams = struct {
    delay_sec: f64 = 0.0,
    attack_sec: f64 = 0.005,
    decay_sec: f64 = 0.250,
    sustain: f64 = 0.6, // [0.0, 1.0]
    release_sec: f64 = 0.400,
};

pub const TransientGen = struct {
    stage: EnvStage = .idle,
    level: f64 = 0.0,
    delay_remaining_sec: f64 = 0.0,
    prev_gate: bool = false,

    // Analog RC overshoot constants:
    // Attack targets 1.2 so reaching 1.0 takes `tau * ln(1.2 / 0.2) = tau * ln(6)`
    const ATTACK_TARGET: f64 = 1.2;
    const LN_ATTACK_RATIO: f64 = @log(6.0); // ~1.791759
    // Decay/Release settle to -60 dB (0.001) in `tau * ln(1000)`
    const LN_DECAY_RATIO: f64 = @log(1000.0); // ~6.907755

    inline fn rcCoeff(time_sec: f64, ratio: f64, inv_sr: f64) f64 {
        const t = @max(time_sec, 0.0005); // 0.5 ms floor prevents clicks
        const tau = t / ratio;
        return @exp(-inv_sr / tau);
    }

    pub inline fn tick(self: *TransientGen, gate: bool, p: EnvParams, inv_sr: f64) f64 {
        const rising = gate and !self.prev_gate;
        const falling = !gate and self.prev_gate;
        self.prev_gate = gate;

        if (rising) {
            if (p.delay_sec > 0.0) {
                self.delay_remaining_sec = p.delay_sec;
                self.stage = .delay;
            } else {
                self.stage = .attack;
            }
        } else if (falling) {
            // Dropping gate during delay cancels the envelope before attack fires
            self.stage = if (self.level == 0) .idle else .release;
        }

        const sustain = std.math.clamp(p.sustain, 0.0, 1.0);

        switch (self.stage) {
            .idle => {
                self.level = 0.0;
            },
            .delay => {
                self.level *= rcCoeff(p.release_sec, LN_DECAY_RATIO, inv_sr);
                self.delay_remaining_sec -= inv_sr;
                if (self.delay_remaining_sec <= 0.0) {
                    self.stage = .attack;
                }
            },
            .attack => {
                const coeff = rcCoeff(p.attack_sec, LN_ATTACK_RATIO, inv_sr);
                self.level = ATTACK_TARGET + (self.level - ATTACK_TARGET) * coeff;
                if (self.level >= 1.0) {
                    self.level = 1.0;
                    self.stage = .decay;
                }
            },
            .decay => {
                const coeff = rcCoeff(p.decay_sec, LN_DECAY_RATIO, inv_sr);
                self.level = sustain + (self.level - sustain) * coeff;
                if (@abs(self.level - sustain) <= 1e-4) {
                    self.level = sustain;
                    self.stage = .sustain;
                }
            },
            .sustain => {
                self.level += (sustain - self.level) * (1 - @exp(-inv_sr / 0.001));
            },
            .release => {
                const coeff = rcCoeff(p.release_sec, LN_DECAY_RATIO, inv_sr);
                self.level *= coeff;
                if (self.level <= 1e-5) {
                    self.level = 0.0;
                    self.stage = .idle;
                }
            },
        }

        return self.level;
    }
};

/// Complete E-mu 2350 Dual Delayed Transient Generator module
pub const Emu2350 = struct {
    env_a: TransientGen = .{},
    env_b: TransientGen = .{},
};

// Unit Tests

test "2350 DADSR transitions cleanly through Delay -> Attack -> Decay -> Sustain -> Release" {
    var env = TransientGen{};
    const sr: f64 = 48000.0;
    const inv_sr = 1.0 / sr;

    const p = EnvParams{
        .delay_sec = 0.010, // 480 samples
        .attack_sec = 0.010,
        .decay_sec = 0.020,
        .sustain = 0.5,
        .release_sec = 0.020,
    };

    // 1. Trigger gate: should stay in .delay for ~480 samples
    _ = env.tick(true, p, inv_sr);
    try std.testing.expectEqual(EnvStage.delay, env.stage);

    for (0..485) |_| _ = env.tick(true, p, inv_sr);
    try std.testing.expectEqual(EnvStage.attack, env.stage);

    // 2. Finish attack + decay -> should settle at sustain (0.5)
    for (0..3000) |_| _ = env.tick(true, p, inv_sr);
    try std.testing.expectEqual(EnvStage.sustain, env.stage);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), env.level, 1e-3);

    // 3. Drop gate -> release back to .idle (0.0)
    _ = env.tick(false, p, inv_sr);
    try std.testing.expectEqual(EnvStage.release, env.stage);

    for (0..2000) |_| _ = env.tick(false, p, inv_sr);
    try std.testing.expectEqual(EnvStage.idle, env.stage);
    try std.testing.expectEqual(@as(f64, 0.0), env.level);
}

test "2000 VCA linear vs exponential response" {
    var vca_lin = Vca2000{};
    var vca_exp = Vca2000{};
    const inv_sr = 1.0 / 48000.0;

    // Settle CV smoother at 0.5
    var out_lin: f32 = 0.0;
    var out_exp: f32 = 0.0;
    for (0..512) |_| {
        out_lin = vca_lin.tick(0.5, 0.5, .linear, inv_sr);
        out_exp = vca_exp.tick(0.5, 0.5, .exponential, inv_sr);
    }

    // Exponential at CV=0.5 (-40 dB = 0.01) must be much quieter than linear (0.5)
    try std.testing.expect(out_lin > 0.2);
    try std.testing.expect(out_exp < 0.01);
}

const Allpass1 = struct {
    z: f64 = 0.0,
    coeff: f64,

    pub inline fn tick(self: *Allpass1, x: f64) f64 {
        // Standard 1st-order allpass: y[n] = a*(x[n] - y[n-1]) + x[n-1]
        // Using transposed direct form II for single state variable:
        const out = self.z + self.coeff * x;
        self.z = x - self.coeff * out;
        return out;
    }
};

pub const HalfBand2x = struct {
    // 4th-order elliptic half-band polyphase coefficients (transition ~0.1 * fs)
    up_a0: Allpass1 = .{ .coeff = 0.0771150798 },
    up_a1: Allpass1 = .{ .coeff = 0.4820706250 },
    up_b0: Allpass1 = .{ .coeff = 0.2659685265 },
    up_b1: Allpass1 = .{ .coeff = 0.7793078944 },

    dn_a0: Allpass1 = .{ .coeff = 0.0771150798 },
    dn_a1: Allpass1 = .{ .coeff = 0.4820706250 },
    dn_b0: Allpass1 = .{ .coeff = 0.2659685265 },
    dn_b1: Allpass1 = .{ .coeff = 0.7793078944 },
    dn_delay: f64 = 0.0,

    /// Splits 1 input sample into 2 oversampled samples [s0, s1]
    pub inline fn upsample(self: *HalfBand2x, x: f64) [2]f64 {
        const even = self.up_a1.tick(self.up_a0.tick(x));
        const odd = self.up_b1.tick(self.up_b0.tick(x));
        return .{ even, odd };
    }

    /// Combines 2 oversampled samples [s0, s1] back into 1 base-rate sample
    pub inline fn downsample(self: *HalfBand2x, s0: f64, s1: f64) f64 {
        const a = self.dn_a1.tick(self.dn_a0.tick(s0));
        const b = self.dn_b1.tick(self.dn_b0.tick(self.dn_delay));
        self.dn_delay = s1;
        return 0.5 * (a + b);
    }
};

pub const Vcf2100Core = struct {
    s: [4]f64 = .{ 0.0, 0.0, 0.0, 0.0 },
    last_y4: f64 = 0.0,
    drive: f64 = 1.25,

    /// Single-sample tick at the oversampled rate (`inv_sr_2x = 1.0 / (2.0 * sr)`).
    /// `res` in [0.0, 1.05]: 1.0 = exact self-oscillation threshold (k = 4.0).
    pub inline fn tick(self: *Vcf2100Core, input: f64, cutoff_hz: f64, res: f64, inv_sr_2x: f64) f64 {
        const fc = std.math.clamp(cutoff_hz * inv_sr_2x, 0.0001, 0.45);
        const g = @tan(std.math.pi * fc);
        const G = g / (1.0 + g);

        // Allow slight overdrive past 4.0 so self-oscillation blooms cleanly
        const k = std.math.clamp(res, 0.0, 1.05) * 4.0;
        const u_in = input * self.drive;

        // Seed Newton-Raphson from previous sample's output
        var y4 = self.last_y4;
        var y: [4]f64 = undefined;

        // 2-iteration Newton-Raphson solver for F(y4) = y_calc(y4) - y4 = 0
        inline for (0..2) |_| {
            const x0 = u_in - k * y4;
            const t0 = fastTanh(x0);
            const y0 = self.s[0] + G * (t0 - self.s[0]);
            const d0 = G * slope(x0);

            const t1 = fastTanh(y0);
            const y1 = self.s[1] + G * (t1 - self.s[1]);
            const d1 = G * slope(y0);

            const t2 = fastTanh(y1);
            const y2 = self.s[2] + G * (t2 - self.s[2]);
            const d2 = G * slope(y1);

            const t3 = fastTanh(y2);
            const y3 = self.s[3] + G * (t3 - self.s[3]);
            const d3 = G * slope(y2);

            const residual = y3 - y4;
            const jacobian = -k * (d0 * d1 * d2 * d3) - 1.0;

            y4 -= residual / jacobian;
            y = .{ y0, y1, y2, y3 };
        }

        // Final evaluation at converged y4 to keep trapezoidal states exact
        const x0 = u_in - k * y4;
        y[0] = self.s[0] + G * (fastTanh(x0) - self.s[0]);
        y[1] = self.s[1] + G * (fastTanh(y[0]) - self.s[1]);
        y[2] = self.s[2] + G * (fastTanh(y[1]) - self.s[2]);
        y[3] = self.s[3] + G * (fastTanh(y[2]) - self.s[3]);

        // Update trapezoidal integrator states: s[n+1] = 2*y[n] - s[n]
        inline for (0..4) |i| {
            self.s[i] = 2.0 * y[i] - self.s[i];
        }

        self.last_y4 = y[3];
        return y[3];
    }
};

// 3. 2x Oversampled E-mu 2100 Wrapper (Drop-in Replacement)

pub const Vcf2100Os2x = struct {
    hb: HalfBand2x = .{},
    core: Vcf2100Core = .{},

    pub inline fn tick(self: *Vcf2100Os2x, input: f32, cutoff_hz: f64, res: f64, inv_sr: f64) f32 {
        const inv_sr_2x = inv_sr * 0.5;
        const up = self.hb.upsample(@as(f64, input));
        const o0 = self.core.tick(up[0], cutoff_hz, res, inv_sr_2x);
        const o1 = self.core.tick(up[1], cutoff_hz, res, inv_sr_2x);
        return @floatCast(self.hb.downsample(o0, o1));
    }
};

// Unit Tests

test "Vcf2100Os2x self-oscillates cleanly at k = 4.08 without diverging" {
    var vcf = Vcf2100Os2x{};
    const inv_sr = 1.0 / 48000.0;

    var peak: f32 = 0.0;
    for (0..24000) |i| {
        // Tiny impulse to kick-start self-oscillation
        const in_sample: f32 = if (i == 0) 0.05 else 0.0;
        const out = vcf.tick(in_sample, 1000.0, 1.02, inv_sr);
        try std.testing.expect(std.math.isFinite(out));
        if (i > 20000) peak = @max(peak, @abs(out));
    }

    // Should sustain a bounded, non-zero sine oscillation
    try std.testing.expect(peak > 0.05 and peak < 1.5);
}
inline fn polyBlep(t: f64, dt: f64) f64 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1.0;
    } else if (t > 1.0 - dt) {
        const x = (t - 1.0) / dt;
        return x * x + x + x + 1.0;
    }
    return 0.0;
}

pub const Vco2200Out = struct {
    saw: f32,
    pulse: f32,
    tri: f32,
    sine: f32,
};

pub const Vco2200 = struct {
    phase: f64 = 0.0,
    /// Synchronous gating state: finishes current cycle when gate drops low
    running: bool = true,
    prev_gate: bool = true,

    /// `freq_hz`: pitch after 1V/oct exponential summing
    /// `pw`: pulse width in [0.02, 0.98]
    /// `gate`: synchronous gate input (true = run, false = finish cycle & halt)
    pub inline fn tick(self: *Vco2200, freq_hz: f64, pw: f64, gate: bool, inv_sr: f64) Vco2200Out {
        // Synchronous gate rising edge: immediately restart cycle (pulse rises)
        if (gate and !self.prev_gate) {
            self.running = true;
            self.phase = 0.0;
        }
        self.prev_gate = gate;

        if (!self.running) {
            return .{ .saw = 0, .pulse = 0, .tri = 0, .sine = 0 };
        }

        const dt = std.math.clamp(freq_hz * inv_sr, 0.0, 0.45);
        const clamped_pw = std.math.clamp(pw, 0.02, 0.98);

        // E-mu 2200 phase relationship:
        // Sawtooth ramps down (+1 -> -1) or resets at 0; pulse rises as saw resets,
        // and falls at `clamped_pw`.
        var saw = 1.0 - 2.0 * self.phase;
        saw += polyBlep(self.phase, dt);

        var pulse: f64 = if (self.phase < clamped_pw) 1.0 else -1.0;
        pulse += polyBlep(self.phase, dt);
        pulse -= polyBlep(@mod(self.phase - clamped_pw + 1.0, 1.0), dt);

        // Wave converter: folded triangle -> diode/transistor sine shaper
        const tri = 2.0 * @abs(2.0 * self.phase - 1.0) - 1.0;
        const sine = 1.5 * tri - 0.5 * tri * tri * tri;

        self.phase += dt;
        if (self.phase >= 1.0) {
            self.phase -= 1.0;
            // If gate is low at cycle completion, halt synchronously
            if (!gate) {
                self.running = false;
                self.phase = 0.0;
            }
        }

        return .{
            .saw = @floatCast(saw),
            .pulse = @floatCast(pulse),
            .tri = @floatCast(tri),
            .sine = @floatCast(sine),
        };
    }
};

pub const Vcf2140 = struct {
    ic1eq: f64 = 0.0,
    ic2eq: f64 = 0.0,

    pub const Mix = struct {
        lp: f32 = 1.0,
        bp: f32 = 0.0,
        hp: f32 = 0.0,
    };

    /// `q`: filter Q in [0.5, 20.0]
    pub inline fn tick(self: *Vcf2140, input: f32, cutoff_hz: f64, q: f64, mix: Mix, inv_sr: f64) f32 {
        const fc = std.math.clamp(cutoff_hz * inv_sr, 0.0002, 0.45);
        const g = @tan(std.math.pi * fc);
        const k = 1.0 / std.math.clamp(q, 0.5, 25.0);

        const a1 = 1.0 / (1.0 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;

        // Soft-clip input to model SSM2020 headroom
        const v0 = fastTanh(@as(f64, input));
        const v3 = v0 - self.ic2eq;
        const v1 = a1 * self.ic1eq + a2 * v3;
        const v2 = self.ic2eq + a2 * self.ic1eq + a3 * v3;

        self.ic1eq = 2.0 * v1 - self.ic1eq;
        self.ic2eq = 2.0 * v2 - self.ic2eq;

        const lp = v2;
        const bp = v1;
        const hp = v0 - k * v1 - v2;

        // E-mu 2140 onboard 3-tap mixer (e.g. lp=1, hp=1 -> Notch; lp=1, bp=-2k, hp=1 -> Allpass)
        const out = lp * mix.lp + bp * mix.bp + hp * mix.hp;
        return @floatCast(out);
    }
};

// Unit Tests

test "E-mu 2200 synchronous gating halts only at cycle boundary" {
    var vco = Vco2200{};
    const inv_sr = 1.0 / 48000.0;

    // Run partway through a 480 Hz cycle (100 samples/cycle)
    for (0..50) |_| _ = vco.tick(480.0, 0.5, true, inv_sr);
    try std.testing.expect(vco.running);

    // Drop gate low: must STILL be running until the cycle finishes
    _ = vco.tick(480.0, 0.5, false, inv_sr);
    try std.testing.expect(vco.running);

    // Finish remaining 50 samples: should now halt cleanly at phase 0
    for (0..55) |_| _ = vco.tick(480.0, 0.5, false, inv_sr);
    try std.testing.expect(!vco.running);
}

test "Romulus1 implicit slope matches the actual clipped transfer" {
    for ([_]f64{ -4, -2.9, -1.5, -0.2, 0, 0.8, 2, 2.99, 4 }) |x| {
        const e = 1e-6;
        try std.testing.expectApproxEqAbs(slope(x), (fastTanh(x + e) - fastTanh(x - e)) / (2 * e), 1e-8);
    }
}

test "Romulus1 delayed retrigger keeps discharging and an early release cancels the attack" {
    var env = TransientGen{};
    const dt = 1.0 / 48000.0;
    const p = EnvParams{ .delay_sec = 0.01, .release_sec = 0.1 };
    for (0..1200) |_| _ = env.tick(true, p, dt);
    const first = env.tick(false, p, dt);
    for (0..120) |_| _ = env.tick(true, p, dt);
    try std.testing.expect(env.level > 0 and env.level < first);
    const during = env.level;
    try std.testing.expect(env.tick(false, p, dt) > 0 and env.level < during);
    for (0..12000) |_| _ = env.tick(false, p, dt);
    try std.testing.expect(env.stage == .idle and env.level == 0);
}

test "Romulus1 two filter paths stay finite during high resonance cutoff sweeps" {
    for ([_]f64{ 44100, 48000, 96000 }) |rate| {
        var low = Vcf2100Os2x{};
        var multi = Vcf2140{};
        for (0..12000) |i| {
            const t = @as(f64, @floatFromInt(i)) / 12000;
            const fc = 24 * @exp2(10 * t);
            const x: f32 = @floatCast(3 * @sin(2 * std.math.pi * t * 71));
            const a = low.tick(x, fc, 1.05, 1 / rate);
            const b = multi.tick(x, fc, 20, .{ .lp = 0.2, .bp = 0.6, .hp = 0.2 }, 1 / rate);
            try std.testing.expect(@abs(a) < 2 and @abs(b) < 32);
        }
    }
}
