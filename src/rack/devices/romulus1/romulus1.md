The **E-mu 2000 VCA** and **2350 Dual Delayed Transient Generator** round out the core voice architecture:

* **2000 VCA:** Supports both **Linear** (ideal for audio-rate AM/ring-like modulation and CV scaling) and **Exponential** (80 dB musical gain curve for amplitude shaping) responses, with a subtle SSM2020-style OTA soft-clipper on the audio input and a 1-pole CV smoother to eliminate zipper noise.
* **2350 Dual Delayed Transient Generator:** Two independent **DADSR** (Delay, Attack, Decay, Sustain, Release) envelopes per module. Rather than linear ramps, analog transient generators charge and discharge an RC capacitor—using an overshoot target (`1.2`) on Attack gives the punchy, concave-down E-mu transient while guaranteeing finite-time completion.

---

### Native Zero-Allocation Zig Implementation (`emu_vca_env.zig`)

```zig
const std = @import("std");

inline fn fastTanh(x: f64) f64 {
    const c = std.math.clamp(x, -3.0, 3.0);
    const c2 = c * c;
    return c * (27.0 + c2) / (27.0 + 9.0 * c2);
}

// ============================================================================
// 1. E-mu 2000 VCA (Linear & Exponential Modes + OTA Saturation)
// ============================================================================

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

// ============================================================================
// 2. E-mu 2350 Dual Delayed Transient Generator (DADSR)
// ============================================================================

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
            self.stage = if (self.stage == .delay) .idle else .release;
        }

        const sustain = std.math.clamp(p.sustain, 0.0, 1.0);

        switch (self.stage) {
            .idle => {
                self.level = 0.0;
            },
            .delay => {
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
                if (self.level <= sustain + 1e-4) {
                    self.level = sustain;
                    self.stage = .sustain;
                }
            },
            .sustain => {
                self.level = sustain;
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

// ============================================================================
// Unit Tests
// ============================================================================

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

```

### Integration Tip for Your Zig DAW

For maximum speed on the audio thread, hoist the `rcCoeff()` `@exp(...)` calls out of `tick()` into a `prepareBlock(p: EnvParams, inv_sr: f64)` helper called once per 64-sample audio block—eliminating per-sample transcendental math while keeping sample-accurate stage transitions.

Here is a complete, zero-allocation **E-mu Modular Voice** (`emu_voice.zig`) that wires dual `Vco2200` oscillators, the `Emu2350` dual DADSR, the 2x-oversampled `Vcf2100Os2x` SSM2040 filter, and the `Vca2000` into a 16-slot bipolar modulation matrix—supporting both control-rate envelopes and audio-rate FM/PWM.

```zig
const std = @import("std");

// Import the modules built in previous steps
const emu_osc = @import("emu_modular.zig");
const emu_vcf = @import("vcf2100_os2x.zig");
const emu_vca = @import("emu_vca_env.zig");

pub const Vco2200 = emu_osc.Vco2200;
pub const Vcf2100Os2x = emu_vcf.Vcf2100Os2x;
pub const Vca2000 = emu_vca.Vca2000;
pub const VcaMode = emu_vca.VcaMode;
pub const Emu2350 = emu_vca.Emu2350;
pub const EnvParams = emu_vca.EnvParams;

// ============================================================================
// 1. Bipolar Modulation Matrix (16 Fixed Slots, Zero-Allocation)
// ============================================================================

pub const ModSource = enum(u8) {
    none = 0,
    env_a,
    env_b,
    vco1_sine, // Audio-rate FM / filter FM
    vco2_tri,  // Audio-rate FM / PWM
    vco2_saw,
    velocity,
    mod_wheel,
    keytrack,  // Centered at middle C (MIDI 60 = 0.0, +/- 1.0 per octave)
};

pub const ModDest = enum(u8) {
    vco1_pitch_oct = 0, // 1V/oct pitch modulation (octaves)
    vco2_pitch_oct,
    vco1_pw,            // Pulse width offset
    vco2_pw,
    vcf_cutoff_oct,     // 1V/oct filter cutoff modulation (octaves)
    vcf_res,            // Resonance offset
    vca_gain,           // Additive VCA CV
};

pub const NUM_MOD_SOURCES = @typeInfo(ModSource).@"enum".fields.len;
pub const NUM_MOD_DESTS = @typeInfo(ModDest).@"enum".fields.len;

pub const ModSlot = struct {
    src: ModSource = .none,
    dst: ModDest = .vcf_cutoff_oct,
    /// Bipolar depth (e.g., +4.0 = +4 octaves on cutoff, -0.3 = PWM depth)
    amount: f32 = 0.0,
};

pub const ModMatrix = struct {
    pub const MAX_SLOTS = 16;
    slots: [MAX_SLOTS]ModSlot = [_]ModSlot{.{}} ** MAX_SLOTS,
    active_count: u8 = 0,

    pub fn add(self: *ModMatrix, src: ModSource, dst: ModDest, amount: f32) void {
        if (self.active_count >= MAX_SLOTS) return;
        self.slots[self.active_count] = .{ .src = src, .dst = dst, .amount = amount };
        self.active_count += 1;
    }

    pub inline fn evaluate(
        self: *const ModMatrix,
        sources: *const [NUM_MOD_SOURCES]f32,
    ) [NUM_MOD_DESTS]f32 {
        var dests = [_]f32{0.0} ** NUM_MOD_DESTS;
        for (self.slots[0..self.active_count]) |slot| {
            if (slot.src == .none or slot.amount == 0.0) continue;
            dests[@intFromEnum(slot.dst)] += sources[@intFromEnum(slot.src)] * slot.amount;
        }
        return dests;
    }
};

// ============================================================================
// 2. Patch Parameters (Shared Read-Only Across Voices)
// ============================================================================

pub const OscMix = struct {
    saw: f32 = 1.0,
    pulse: f32 = 0.0,
    tri: f32 = 0.0,
    sine: f32 = 0.0,
    pw: f32 = 0.5,
    semi_offset: f32 = 0.0, // Semitones relative to note pitch
    detune_cents: f32 = 0.0,
    sync_gate: bool = false, // Enable E-mu 2200 synchronous gating
};

pub const VoiceParams = struct {
    vco1: OscMix = .{ .saw = 0.8, .pulse = 0.4, .pw = 0.5 },
    vco2: OscMix = .{ .saw = 0.6, .tri = 0.3, .semi_offset = -12.0, .detune_cents = 6.0 },
    vco2_level: f32 = 0.7,

    vcf_cutoff_hz: f64 = 800.0,
    vcf_res: f64 = 0.35,
    vcf_drive: f64 = 1.25,

    vca_mode: VcaMode = .exponential,
    vca_drive: f64 = 1.0,

    env_a: EnvParams = .{ .attack_sec = 0.005, .decay_sec = 0.30, .sustain = 0.7, .release_sec = 0.35 },
    env_b: EnvParams = .{ .delay_sec = 0.0, .attack_sec = 0.015, .decay_sec = 0.45, .sustain = 0.2, .release_sec = 0.40 },

    matrix: ModMatrix = .{},
};

// ============================================================================
// 3. Complete E-mu Modular Synth Voice
// ============================================================================

pub const EmuVoice = struct {
    vco1: Vco2200 = .{},
    vco2: Vco2200 = .{},
    vcf: Vcf2100Os2x = .{},
    vca: Vca2000 = .{},
    env: Emu2350 = .{},

    // 1-sample feedback cache for audio-rate oscillator modulation
    prev_vco1_sine: f32 = 0.0,
    prev_vco2_tri: f32 = 0.0,
    prev_vco2_saw: f32 = 0.0,

    // Voice note state
    midi_note: u8 = 60,
    base_freq_hz: f64 = 261.625565,
    keytrack_oct: f32 = 0.0,
    velocity: f32 = 0.0,
    gate: bool = false,

    pub fn noteOn(self: *EmuVoice, midi_note: u8, velocity: f32) void {
        self.midi_note = midi_note;
        self.velocity = std.math.clamp(velocity, 0.0, 1.0);
        self.keytrack_oct = (@as(f32, @floatFromInt(midi_note)) - 60.0) / 12.0;
        self.base_freq_hz = 440.0 * @exp2((@as(f64, @floatFromInt(midi_note)) - 69.0) / 12.0);
        self.gate = true;
    }

    pub fn noteOff(self: *EmuVoice) void {
        self.gate = false;
    }

    pub inline fn isActive(self: *const EmuVoice) bool {
        return self.gate or self.env.env_a.stage != .idle;
    }

    /// Single-sample voice tick (zero allocations, audio-rate modulation ready)
    pub inline fn tick(
        self: *EmuVoice,
        p: *const VoiceParams,
        mod_wheel: f32,
        inv_sr: f64,
    ) f32 {
        // 1. Tick E-mu 2350 Dual DADSR
        const env_a = self.env.env_a.tick(self.gate, p.env_a, inv_sr);
        const env_b = self.env.env_b.tick(self.gate, p.env_b, inv_sr);

        // 2. Populate modulation source bus
        var srcs = [_]f32{0.0} ** NUM_MOD_SOURCES;
        srcs[@intFromEnum(ModSource.env_a)] = @floatCast(env_a);
        srcs[@intFromEnum(ModSource.env_b)] = @floatCast(env_b);
        srcs[@intFromEnum(ModSource.vco1_sine)] = self.prev_vco1_sine;
        srcs[@intFromEnum(ModSource.vco2_tri)] = self.prev_vco2_tri;
        srcs[@intFromEnum(ModSource.vco2_saw)] = self.prev_vco2_saw;
        srcs[@intFromEnum(ModSource.velocity)] = self.velocity;
        srcs[@intFromEnum(ModSource.mod_wheel)] = mod_wheel;
        srcs[@intFromEnum(ModSource.keytrack)] = self.keytrack_oct;

        const mod = p.matrix.evaluate(&srcs);

        // 3. Compute 1V/oct oscillator frequencies & pulse widths
        const vco1_oct = (p.vco1.semi_offset + p.vco1.detune_cents * 0.01) / 12.0 +
            mod[@intFromEnum(ModDest.vco1_pitch_oct)];
        const vco2_oct = (p.vco2.semi_offset + p.vco2.detune_cents * 0.01) / 12.0 +
            mod[@intFromEnum(ModDest.vco2_pitch_oct)];

        const f1 = self.base_freq_hz * @exp2(@as(f64, vco1_oct));
        const f2 = self.base_freq_hz * @exp2(@as(f64, vco2_oct));

        const pw1 = @as(f64, p.vco1.pw + mod[@intFromEnum(ModDest.vco1_pw)]);
        const pw2 = @as(f64, p.vco2.pw + mod[@intFromEnum(ModDest.vco2_pw)]);

        const gate1 = if (p.vco1.sync_gate) self.gate else true;
        const gate2 = if (p.vco2.sync_gate) self.gate else true;

        const o1 = self.vco1.tick(f1, pw1, gate1, inv_sr);
        const o2 = self.vco2.tick(f2, pw2, gate2, inv_sr);

        // Cache audio-rate mod sources for next sample
        self.prev_vco1_sine = o1.sine;
        self.prev_vco2_tri = o2.tri;
        self.prev_vco2_saw = o2.saw;

        // 4. Mix VCO1 + VCO2 into E-mu 2100 SSM2040 2x-Oversampled VCF
        const mix1 = o1.saw * p.vco1.saw + o1.pulse * p.vco1.pulse + o1.tri * p.vco1.tri + o1.sine * p.vco1.sine;
        const mix2 = (o2.saw * p.vco2.saw + o2.pulse * p.vco2.pulse + o2.tri * p.vco2.tri + o2.sine * p.vco2.sine) * p.vco2_level;
        const vcf_in = (mix1 + mix2) * 0.5;

        self.vcf.core.drive = p.vcf_drive;
        const cutoff_hz = p.vcf_cutoff_hz * @exp2(@as(f64, mod[@intFromEnum(ModDest.vcf_cutoff_oct)]));
        const res = p.vcf_res + @as(f64, mod[@intFromEnum(ModDest.vcf_res)]);
        const vcf_out = self.vcf.tick(vcf_in, cutoff_hz, res, inv_sr);

        // 5. Shape amplitude through E-mu 2000 VCA
        // Env A is hard-normalled to VCA CV (scaled by velocity), plus matrix additive CV
        self.vca.drive = p.vca_drive;
        const vca_cv = env_a * @as(f64, self.velocity) + @as(f64, mod[@intFromEnum(ModDest.vca_gain)]);
        return self.vca.tick(vcf_out, vca_cv, p.vca_mode, inv_sr);
    }

    /// Accumulates a block of audio directly into an output buffer (for polyphonic summing)
    pub fn processBlockAccum(
        self: *EmuVoice,
        p: *const VoiceParams,
        mod_wheel: f32,
        out: []f32,
        inv_sr: f64,
    ) void {
        if (!self.isActive()) return;
        for (out) |*dst| {
            dst.* += self.tick(p, mod_wheel, inv_sr);
        }
    }
};

// ============================================================================
// Unit Test: Classic E-mu Bass Patch (Env B -> Cutoff, VCO2 Tri -> VCO1 PWM)
// ============================================================================

test "EmuVoice renders finite audio and idles cleanly after noteOff" {
    var params = VoiceParams{};
    params.matrix.add(.env_b, .vcf_cutoff_oct, 3.5);     // Filter envelope sweep
    params.matrix.add(.keytrack, .vcf_cutoff_oct, 0.5);  // 50% keyboard tracking
    params.matrix.add(.vco2_tri, .vco1_pw, 0.25);        // Audio-rate PWM

    var voice = EmuVoice{};
    const inv_sr = 1.0 / 48000.0;
    var buf = [_]f32{0.0} ** 128;

    voice.noteOn(48, 0.9); // C3
    voice.processBlockAccum(&params, 0.0, &buf, inv_sr);

    var energy: f32 = 0.0;
    for (buf) |s| {
        try std.testing.expect(std.math.isFinite(s));
        energy += @abs(s);
    }
    try std.testing.expect(energy > 0.1);

    // Release and verify voice returns to idle
    voice.noteOff();
    for (0..300) |_| {
        @memset(&buf, 0.0);
        voice.processBlockAccum(&params, 0.0, &buf, inv_sr);
    }
    try std.testing.expect(!voice.isActive());
}

```

### Architecture Highlights

* **Audio-Rate Modulation Built-In:** Caching `prev_vco1_sine`, `prev_vco2_tri`, and `prev_vco2_saw` lets you patch VCO2 into VCO1's pitch (exponential FM), VCO1's pulse width (audio-rate PWM), or the 2100 VCF cutoff (filter FM) through the exact same `ModMatrix` as envelopes and keytracking.
* **Polyphony-Ready:** `VoiceParams` is read-only and shared across all voices, while `EmuVoice.processBlockAccum` skips idle voices and sums active voices directly into your DAW's track bus buffer.

To get exact, pitch-stable self-oscillation out of a 4-pole SSM2040 OTA ladder without the pitch droop or instability of unit-delay feedback, solve the entire 4-stage nonlinear cascade as a **1D root-finding problem** on the feedback output $y_4$, wrapped in a **2x polyphase IIR half-band oversampler**.

### Why 1D Newton-Raphson Works So Well Here

For four cascaded TPT 1-pole OTA stages with $G = \frac{g}{1+g}$ and $t_i = \tanh(x_i)$:


$$y_i = s_i + G\,(t_i - s_i), \qquad \frac{\partial y_i}{\partial x_i} = G\,(1 - t_i^2)$$

Because the only feedback loop closes from $y_4$ back into $x_1 = u_{\text{in}} - k \cdot y_4$, the residual $F(y_4) = y_4^{\text{calc}}(y_4) - y_4 = 0$ has an exact, cheap analytic derivative:


$$J(y_4) = -k \prod_{i=1}^{4} G\,(1 - t_i^2) - 1$$

Since $k \ge 0$, $G \in (0, 1)$, and $1 - t_i^2 \ge 0$, the Jacobian is **strictly $J \le -1.0$ everywhere**—it can never divide by zero or flip sign, and 2 iterations starting from the previous sample's $y_4$ converge to near machine precision at $2\times$ sample rate.

---

### Native Zig Implementation (`vcf2100_os2x.zig`)

```zig
const std = @import("std");

/// Fast Padé approximant for tanh(x) with exact derivative `1 - t*t`
inline fn fastTanh(x: f64) f64 {
    const c = std.math.clamp(x, -3.0, 3.0);
    const c2 = c * c;
    return c * (27.0 + c2) / (27.0 + 9.0 * c2);
}

// ============================================================================
// 1. Polyphase IIR Half-Band 2x Upsampler / Downsampler (HIIR-style)
//    Two parallel 2-stage allpass branches: ~80 dB stopband, ~1.5-sample latency.
// ============================================================================

const Allpass1 = struct {
    z: f64 = 0.0,
    coeff: f64,

    pub inline fn tick(self: *Allpass1, x: f64) f64 {
        const y = self.coeff * (x - self.z) + self.z;
        // Standard 1st-order allpass: y[n] = a*(x[n] - y[n-1]) + x[n-1]
        // Using transposed direct form II for single state variable:
        const out = self.z + self.coeff * x;
        self.z = x - self.coeff * out;
        _ = y;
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

// ============================================================================
// 2. E-mu 2100 / SSM2040 Nonlinear ZDF Core (2-Iteration Newton-Raphson)
// ============================================================================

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
            const d0 = G * (1.0 - t0 * t0);

            const t1 = fastTanh(y0);
            const y1 = self.s[1] + G * (t1 - self.s[1]);
            const d1 = G * (1.0 - t1 * t1);

            const t2 = fastTanh(y1);
            const y2 = self.s[2] + G * (t2 - self.s[2]);
            const d2 = G * (1.0 - t2 * t2);

            const t3 = fastTanh(y2);
            const y3 = self.s[3] + G * (t3 - self.s[3]);
            const d3 = G * (1.0 - t3 * t3);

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

// ============================================================================
// 3. 2x Oversampled E-mu 2100 Wrapper (Drop-in Replacement)
// ============================================================================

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

// ============================================================================
// Unit Tests
// ============================================================================

test "Vcf2100Os2x self-oscillates cleanly at k = 4.0 without diverging" {
    var vcf = Vcf2100Os2x{};
    const inv_sr = 1.0 / 48000.0;

    var peak: f32 = 0.0;
    for (0..4096) |i| {
        // Tiny impulse to kick-start self-oscillation
        const in_sample: f32 = if (i == 0) 0.05 else 0.0;
        const out = vcf.tick(in_sample, 1000.0, 1.02, inv_sr);
        try std.testing.expect(std.math.isFinite(out));
        if (i > 2048) peak = @max(peak, @abs(out));
    }

    // Should sustain a bounded, non-zero sine oscillation
    try std.testing.expect(peak > 0.05 and peak < 1.5);
}

```

### Practical Performance Notes

* **Why the Final Pass Matters:** Updating `self.s[i] = 2.0 * y[i] - self.s[i]` using the converged `y4` (rather than the pre-update `y` from iteration 2) prevents tiny energy leaks that otherwise cause self-oscillation to decay or drift flat at high frequencies.
* **PDC Reporting:** The 4th-order polyphase half-band pair introduces roughly **1.5 samples** of group delay at low frequencies—negligible for a synth voice, or reportable as `self_latency = 2` in your `PdcSolver` if used as a parallel insert effect.

The **E-mu Systems Modular** (1972–1980), designed by Dave Rossum and Scott Wedge, is architecturally distinct from Moog and ARP systems of the era. Later revisions became the testbed for Rossum’s **SSM (Solid State Micro Technology)** integrated circuits—most famously the **SSM2040** 4-pole OTA filter and **SSM2020** dual VCA.

To model it faithfully in native Zig, focus on three signature modules and their specific circuit behaviors:

| E-mu Module | Core Hardware Architecture | Key Behavioral Quirks to Model |
| --- | --- | --- |
| **2200 VCO** | Sawtooth-core (`1200` submodule) + Wave Converter | Pulse rises on sawtooth reset, falls at PWM threshold. **Synchronous Gating**: when gated off, it finishes the current cycle before halting; when gated on, it fires a rising edge immediately. |
| **2100 VCF LP** | 24 dB/oct 4-pole OTA lowpass (later SSM2040) | Unlike a Moog transistor ladder, each OTA stage saturates independently via a differential pair ($\tanh$), giving smoother self-oscillation and a distinct midrange bite. |
| **2140 Resonant Filter** | 2-pole State Variable Filter (SSM2020-based) | Simultaneous LP, BP, and HP outputs routed into an onboard 3-channel mixer, allowing continuous morphing into notch, allpass, or custom 2-pole curves. |

---

### Core Math & Discretization

1. **2200 VCO (Anti-Aliased Saw-Core + Sync Gate):**
* Use a phase accumulator $\phi \in [0, 1)$ with **PolyBLEP** residual correction at the sawtooth reset ($\phi = 0$) and the pulse falling edge ($\phi = \text{pw}$).
* Derive Triangle by folding the sawtooth ($2\vert{}2\phi - 1\vert{} - 1$) and Sine by passing the triangle through a smooth odd-harmonic shaper approximating the 2200's diode/transistor wave converter:

$$y_{\text{sine}} = \frac{3}{2}x - \frac{1}{2}x^3 \quad (\text{or } \sin(\tfrac{\pi}{2}x) \text{ with soft-clip trim})$$




2. **2100 VCF (ZDF 4-Pole OTA Ladder):**
* Using the **Trapezoidal (TPT / Zero-Delay Feedback)** integrator with $g = \tan(\pi f_c / f_s)$ and $G = \frac{g}{1 + g}$:

$$u = \frac{x - k \cdot S}{1 + k \cdot G^4}$$



where $S = G^3 s_1 + G^2 s_2 + G s_3 + s_4$ is the combined state of the four 1-pole stages, and $k \in [0, 4]$ is the resonance feedback gain. Applying fast `tanh` saturation at the input and feedback path captures the SSM2040's OTA clipping without requiring heavy Newton-Raphson loops.


3. **2140 Resonant Filter (Cytomic ZDF SVF + Mixer):**
* With $g = \tan(\pi f_c / f_s)$, damping $k = 1/Q$:

$$a_1 = \frac{1}{1 + g(g + k)}, \quad a_2 = g a_1, \quad a_3 = g a_2$$


* Yields phase-coherent `lp`, `bp`, and `hp` taps in a single pass, which sum through the 2140's bipolar mixer weights (`mix_lp`, `mix_bp`, `mix_hp`).



---

### Native Zero-Allocation Zig Prototype (`emu_modular.zig`)

This prototype uses `f64` internal filter states for rock-solid high-Q stability at audio-rate modulation and zero heap allocations:

```zig
const std = @import("std");

/// Fast Padé approximant for tanh(x), accurate for OTA differential-pair saturation
inline fn fastTanh(x: f64) f64 {
    const clamped = std.math.clamp(x, -3.0, 3.0);
    const x2 = clamped * clamped;
    return clamped * (27.0 + x2) / (27.0 + 9.0 * x2);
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

// ============================================================================
// 1. E-mu 2200 VCO (Saw-Core + Wave Converter + Synchronous Gating)
// ============================================================================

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
            return .{ .saw = -1.0, .pulse = -1.0, .tri = -1.0, .sine = 0.0 };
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

// ============================================================================
// 2. E-mu 2100 24dB/oct Lowpass VCF (SSM2040-Style ZDF 4-Pole OTA Ladder)
// ============================================================================

pub const Vcf2100 = struct {
    s: [4]f64 = .{ 0.0, 0.0, 0.0, 0.0 },
    drive: f64 = 1.2, // Subtle SSM2040 OTA input saturation

    /// `cutoff_hz`: 20 Hz .. 0.45 * sr
    /// `res`: resonance in [0.0, 1.0] (1.0 = self-oscillation at k = 4.0)
    pub inline fn tick(self: *Vcf2100, input: f32, cutoff_hz: f64, res: f64, inv_sr: f64) f32 {
        const fc = std.math.clamp(cutoff_hz * inv_sr, 0.0002, 0.45);
        const g = @tan(std.math.pi * fc);
        const G = g / (1.0 + g);
        const G2 = G * G;
        const G3 = G2 * G;
        const G4 = G2 * G2;

        // Resonance feedback (0 .. 3.98 for controlled self-oscillation)
        const k = std.math.clamp(res, 0.0, 1.0) * 3.98;

        // Zero-delay feedback state sum
        const S = G3 * self.s[0] + G2 * self.s[1] + G * self.s[2] + self.s[3];

        // Solve linear ZDF input, then apply OTA differential-pair saturation
        const u_lin = (@as(f64, input) * self.drive - k * S) / (1.0 + k * G4);
        var x = fastTanh(u_lin);

        // 4 cascaded TPT 1-pole OTA stages with subtle per-stage saturation
        inline for (0..4) |i| {
            const v = (x - self.s[i]) * G;
            const y = v + self.s[i];
            self.s[i] = y + v;
            x = fastTanh(y);
        }

        return @floatCast(x);
    }
};

// ============================================================================
// 3. E-mu 2140 Resonant Filter (SSM2020-Style ZDF 2-Pole SVF + Output Mixer)
// ============================================================================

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

// ============================================================================
// Unit Tests
// ============================================================================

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

test "E-mu 2100 and 2140 remain finite under high Q" {
    var vcf2100 = Vcf2100{};
    var vcf2140 = Vcf2140{};
    const inv_sr = 1.0 / 48000.0;

    for (0..256) |i| {
        const imp: f32 = if (i == 0) 1.0 else 0.0;
        const y1 = vcf2100.tick(imp, 1200.0, 0.99, inv_sr);
        const y2 = vcf2140.tick(imp, 1200.0, 20.0, .{ .lp = 1.0, .hp = 1.0 }, inv_sr);
        try std.testing.expect(std.math.isFinite(y1));
        try std.testing.expect(std.math.isFinite(y2));
    }
}

```

### Next Steps for Production Quality

* **2x–4x Oversampling:** Both the 2100 OTA ladder and 2140 SVF benefit from 2x oversampling when driven hard or swept at audio rate (FM), which also eliminates warping near Nyquist from the $\tan(\pi f_c / f_s)$ bilinear transform.
* **SIMD Voice Packing:** Since all three structs are flat, branch-minimal, and `f64`/`f32` native, you can easily widen `Vco2200` and `Vcf2100` to `@Vector(4, f64)` to run 4-voice polyphony in a single instruction stream.