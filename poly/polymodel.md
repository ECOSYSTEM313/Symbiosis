The **Roland Jupiter-8** (1981) gets its lush, widescreen, hi-fi character from a very specific signal path—distinctly cleaner and more open than a Moog or Prophet:

1. **Dual VCOs + Cross-Mod (X-Mod) & Hard Sync:** VCO-2 modulates VCO-1’s pitch exponentially (`xmod`) for metallic brass/bell textures, and VCO-1 can hard-sync VCO-2 with fractional-overshoot phase reset to prevent aliasing jitter.
2. **Pre-Filter 6 dB/oct Highpass:** A non-resonant 1-pole HPF sits directly in front of the lowpass filter—crucial for carving out sub-mud on big polyphonic pads and brass.
3. **IR3109 Quad-OTA Lowpass Filter (12 dB / 24 dB):** On the real Jupiter-8, the **12 dB/oct** switch taps the output after the *second* OTA stage (`y1`) while keeping the *4-pole* resonance feedback loop intact. That quirk gives the JP-8 its silky, airy 12 dB/oct sheen that still self-oscillates cleanly.
4. **Per-Voice Analog Drift:** Subtle static component tolerances across all 16 SIMD voice lanes recreate the natural, living chorus of 8 discrete analog voice cards.

Below is a **16-voice SIMD** implementation (`jupiter8.zig`) that plugs directly into your `rack.zig` `PolyPort` and `ProcessContext` contract with zero heap allocation.

---

### Roland Jupiter-8 Voice Engine (`jupiter8.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const Jp8Wave = enum {
    saw,
    pulse,
    triangle,
    sine,
};

pub const Jp8Slope = enum {
    db24, // 4-pole IR3109 output (y3)
    db12, // 2-pole tap inside the 4-pole IR3109 feedback loop (y1)
};

pub const Jp8EnvParams = struct {
    attack_s: f32 = 0.01,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.65,
    release_s: f32 = 0.35,
};

pub const Jupiter8 = struct {
    // Subtle per-voice analog component tolerances (pitch cents & filter cutoff %)
    const VOICE_PITCH_DRIFT: [4]Vec4 = .{
        .{ -0.0025, 0.0018, -0.0012, 0.0030 },
        .{ 0.0022, -0.0028, 0.0015, -0.0009 },
        .{ -0.0019, 0.0026, -0.0031, 0.0011 },
        .{ 0.0014, -0.0016, 0.0024, -0.0021 },
    };
    const VOICE_FILTER_DRIFT: [4]Vec4 = .{
        .{ 0.985, 1.018, 0.992, 1.022 },
        .{ 1.012, 0.980, 1.008, 0.994 },
        .{ 0.988, 1.015, 0.978, 1.010 },
        .{ 1.020, 0.990, 1.014, 0.984 },
    };

    // --- VCO-1 & VCO-2 Parameters ---
    vco1_wave: Jp8Wave = .saw,
    vco2_wave: Jp8Wave = .saw,
    vco1_oct: f32 = 0.0,         // Octaves (-2 .. +2)
    vco2_oct: f32 = 0.0,         // Octaves (-2 .. +2)
    vco2_detune: f32 = 0.012,    // Fine detune in octaves (~14 cents default)
    vco_mix: f32 = 0.5,          // 0.0 = VCO-1, 0.5 = 50/50, 1.0 = VCO-2
    pw: f32 = 0.5,               // Base pulse width (0.05 .. 0.95)
    pwm_env1_amt: f32 = 0.0,     // ENV-1 -> Pulse Width Modulation (-0.45 .. +0.45)
    xmod_amt: f32 = 0.0,         // VCO-2 -> VCO-1 Cross-Modulation (0.0 .. 2.5)
    hard_sync: bool = false,     // Sync VCO-2 phase to VCO-1
    pitch_env1_amt: f32 = 0.0,   // ENV-1 -> VCO-2 Pitch (classic sync sweep)
    analog_drift: f32 = 1.0,     // 0.0 = digital precision, 1.0 = 1981 voice-card drift

    // --- Highpass & IR3109 Lowpass Filter Parameters ---
    hpf_hz: f32 = 45.0,          // Pre-filter 6 dB/oct HPF (20 Hz .. 4000 Hz)
    cutoff_hz: f32 = 950.0,      // IR3109 base cutoff (25 Hz .. 18 kHz)
    resonance: f32 = 0.25,       // 0.0 .. 0.96 (self-oscillates smoothly near 1.0)
    slope: Jp8Slope = .db24,     // 12 dB/oct or 24 dB/oct
    env1_filter_amt: f32 = 3.2,  // ENV-1 -> Filter cutoff (octaves)
    key_follow: f32 = 0.65,      // 1V/oct keyboard tracking (0.0 .. 1.0)

    // --- Dual Envelopes (ENV-1: Mod/Filter, ENV-2: VCA) ---
    env1_params: Jp8EnvParams = .{ .attack_s = 0.015, .decay_s = 0.55, .sustain = 0.45, .release_s = 0.40 },
    env2_params: Jp8EnvParams = .{ .attack_s = 0.010, .decay_s = 0.35, .sustain = 0.80, .release_s = 0.45 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    p1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    p2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    vco2_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // 1-pole HPF state
    hp_s: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // IR3109 4-pole OTA ladder states
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Dual ADSR states
    env1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    env1_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    env2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    env2_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    in_pwm_cv: rack.PolyPort = .{},
    out_audio: rack.PolyPort = .{},

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);

        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    inline fn evalWave(wave: Jp8Wave, p: Vec4, dt: Vec4, pw_vec: Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        return switch (wave) {
            .saw => (two * p - one) - polyBlep(p, dt),
            .pulse => blk: {
                const raw = @select(f32, p < pw_vec, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - pw_vec;
                p_pw -= @floor(p_pw);
                break :blk raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
            },
            .triangle => @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one,
            .sine => @sin(p * @as(Vec4, @splat(std.math.tau))),
        };
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: Jp8EnvParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        // Exponential RC-style curves (authentic to Roland analog EGs)
        const atk_coeff: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_coeff: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_coeff: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        // Overshoot target slightly (1.05) on attack so exponential curve hits 1.0 crisply
        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_coeff);
        const e_dec = e + (sus - e) * dec_coeff;
        const e_rel = e + (zero - e) * rel_coeff;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    pub fn process(self: *Jupiter8, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(12.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const mix2: Vec4 = @splat(std.math.clamp(self.vco_mix, 0.0, 1.0));
        const mix1: Vec4 = one - mix2;
        const drift_amt: Vec4 = @splat(self.analog_drift);

        // Pre-filter 6 dB/oct HPF coefficient
        const hp_g = @tan(std.math.pi * std.math.clamp(self.hpf_hz, 15.0, ctx.sample_rate * 0.4) * ctx.sample_time);
        const hp_G: Vec4 = @splat(hp_g / (1.0 + hp_g));

        // IR3109 resonance k in [0.0, 3.92] (self-oscillation at k = 4.0)
        const k: Vec4 = @splat(std.math.clamp(self.resonance, 0.0, 0.98) * 4.0);

        for (0..groups) |g| {
            // 1. Gate & Dual Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= @as(Vec4, @splat(1.0))
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const e1 = stepAdsr(&self.env1[g], &self.env1_atk[g], gate, rising, self.env1_params, ctx.sample_time);
            const e2 = stepAdsr(&self.env2[g], &self.env2_atk[g], gate, rising, self.env2_params, ctx.sample_time);

            // 2. Pitch, Drift & Cross-Mod (VCO-2 -> VCO-1)
            const voct = self.in_voct.readVec(g);
            const v_drift = VOICE_PITCH_DRIFT[g] * drift_amt;

            const xmod = self.vco2_prev[g] * @as(Vec4, @splat(self.xmod_amt));
            const pitch1 = voct + @as(Vec4, @splat(self.vco1_oct)) + v_drift + xmod;
            const pitch2 = voct + @as(Vec4, @splat(self.vco2_oct + self.vco2_detune)) - v_drift +
                e1 * @as(Vec4, @splat(self.pitch_env1_amt));

            const f1 = std.math.clamp(c4 * @exp2(pitch1), min_f, max_f);
            const f2 = std.math.clamp(c4 * @exp2(pitch2), min_f, max_f);

            const dt1 = f1 * dt_vec;
            const dt2 = f2 * dt_vec;

            // Advance VCO-1 & VCO-2 with optional fractional Hard Sync
            const p1_raw = self.p1[g] + dt1;
            const p1_next = p1_raw - @floor(p1_raw);

            var p2_next = self.p2[g] + dt2;
            p2_next -= @floor(p2_next);

            if (self.hard_sync) {
                const wrapped = p1_raw >= one;
                const overshoot = (p1_raw - one) * (dt2 / @max(dt1, @as(Vec4, @splat(1e-6))));
                p2_next = @select(f32, wrapped, overshoot - @floor(overshoot), p2_next);
            }

            self.p1[g] = p1_next;
            self.p2[g] = p2_next;

            const pw_vec = std.math.clamp(
                @as(Vec4, @splat(self.pw)) +
                    e1 * @as(Vec4, @splat(self.pwm_env1_amt)) +
                    self.in_pwm_cv.readVec(g) * @as(Vec4, @splat(0.08)),
                @as(Vec4, @splat(0.05)),
                @as(Vec4, @splat(0.95)),
            );

            const osc1 = evalWave(self.vco1_wave, p1_next, dt1, pw_vec);
            const osc2 = evalWave(self.vco2_wave, p2_next, dt2, pw_vec);
            self.vco2_prev[g] = osc2;

            // Subtle headroom scaling before the HPF/IR3109
            const vco_sum = (osc1 * mix1 + osc2 * mix2) * @as(Vec4, @splat(0.85));

            // 3. Pre-Filter 6 dB/oct TPT Highpass Filter
            const hp_v = (vco_sum - self.hp_s[g]) * hp_G;
            const hp_lp = hp_v + self.hp_s[g];
            self.hp_s[g] = hp_lp + hp_v;
            const hp_out = vco_sum - hp_lp;

            // 4. IR3109 4-Pole OTA Lowpass Filter (12 dB/oct or 24 dB/oct)
            const f_drift = one + (VOICE_FILTER_DRIFT[g] - one) * drift_amt;
            const cutoff_oct = e1 * @as(Vec4, @splat(self.env1_filter_amt)) +
                voct * @as(Vec4, @splat(self.key_follow)) +
                self.in_cutoff_cv.readVec(g);

            const fc = std.math.clamp(
                @as(Vec4, @splat(self.cutoff_hz)) * f_drift * @exp2(cutoff_oct),
                @as(Vec4, @splat(20.0)),
                max_f,
            );

            const g_tan = @tan(fc * pi_dt);
            const G = g_tan / (one + g_tan);
            const G2 = G * G;
            const G3 = G2 * G;
            const G4 = G2 * G2;

            const S = G3 * self.s0[g] + G2 * self.s1[g] + G * self.s2[g] + self.s3[g];
            // IR3109 OTA feedback uses clean, silky saturation
            const u = (hp_out - k * rack.fastTanh(S)) / (one + k * G4);

            // 4 cascaded 1-pole TPT OTA stages
            const v0 = (u - self.s0[g]) * G;
            const y0 = v0 + self.s0[g];
            self.s0[g] = y0 + v0;

            const v1 = (y0 - self.s1[g]) * G;
            const y1 = v1 + self.s1[g];
            self.s1[g] = y1 + v1;

            const v2 = (y1 - self.s2[g]) * G;
            const y2 = v2 + self.s2[g];
            self.s2[g] = y2 + v2;

            const v3 = (y2 - self.s3[g]) * G;
            const y3 = v3 + self.s3[g];
            self.s3[g] = y3 + v3;

            // JP-8 circuit quirk: 12 dB mode taps y1 inside the 4-pole feedback loop
            const filt_out = switch (self.slope) {
                .db24 => y3,
                .db12 => y1,
            };

            // 5. VCA (ENV-2) & Output Stage (±5V)
            const out = rack.fastTanh(filt_out * e2 * @as(Vec4, @splat(1.15)));
            self.out_audio.writeVec(g, out * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Classic Jupiter-8 Presets

* **1981 Poly Brass:** `vco1_wave = .saw`, `vco2_wave = .saw`, `vco2_detune = 0.012`, `slope = .db24`, `hpf_hz = 65`, `cutoff_hz = 520`, `resonance = 0.22`, `env1_filter_amt = 3.6`, `env1_params = { .attack_s = 0.035, .decay_s = 0.65, .sustain = 0.45, .release_s = 0.35 }`
* **Silky 12 dB/oct Strings & Pad:** `vco1_wave = .saw`, `vco2_wave = .pulse`, `pwm_env1_amt = 0.25`, `slope = .db12`, `hpf_hz = 110`, `cutoff_hz = 1400`, `resonance = 0.18`, `env1_filter_amt = 2.0`, `env2_params = { .attack_s = 0.45, .decay_s = 0.8, .sustain = 0.85, .release_s = 1.2 }`
* **X-Mod Metallic Bell / Arpeggio:** `vco1_wave = .sine`, `vco2_wave = .sine`, `vco2_oct = 1.0`, `vco2_detune = 0.585` (fifth), `xmod_amt = 1.35`, `vco_mix = 0.15`, `slope = .db12`, `cutoff_hz = 2800`, `env1_params = { .attack_s = 0.004, .decay_s = 0.40, .sustain = 0.1, .release_s = 0.6 }`
* **Hard-Sync Electro Lead:** `vco1_wave = .saw`, `vco2_wave = .saw`, `hard_sync = true`, `vco_mix = 0.85`, `pitch_env1_amt = 2.2`, `slope = .db24`, `cutoff_hz = 1800`, `resonance = 0.35`

If you want to push this even closer to the classic Roland stereo hardware sound, we can add a **Roland BBD Stereo Chorus (Juno-60 / Dimension-D style)** module or a **JP-8 Arpeggiator + Voice Allocator** next.


The **Yamaha CS-80** (1977) doesn't sound like any other poly-synth because of its custom **Yamaha IG-series IC architecture** and expressive signal routing. Rather than a generic 24 dB ladder, its widescreen *Blade Runner* sound comes from five specific component-level behaviors:

1. **IG00153 VCO + Post-Filter Sine Bypass:** Generates PolyBLEP Sawtooth, PWM Square, and a pure Sine wave—but the **Sine wave bypasses both filters** and injects directly into the VCA. That lets you crank the resonant Highpass filter to thin out the sawtooth while keeping massive sub-bass weight underneath.
2. **IG00156 Series Resonant HPF $\to$ LPF:** Two discrete 12 dB/oct State Variable filters wired in series, *each with its own resonance* and inter-stage transistor saturation. Sweeping a resonant HPF into a resonant LPF creates vocal, brassy formants.
3. **5-Stage IL / AL Filter Envelope:** Instead of a standard ADSR, the CS-80 filter envelope has **Initial Level (`il`)** and **Attack Level (`al`)**—allowing the filter to start open, dip, swell, and settle back to the base cutoff.
4. **Dedicated Ring Modulator:** A built-in sine carrier with its own pitch-sweep envelope (`rm_depth`, `rm_speed`), famous for Vangelis's metallic swells and sci-fi bells.
5. **Per-Voice Polyphonic Aftertouch (`in_aftertouch`):** Independent 16-channel pressure routing to Brilliance (HPF + LPF), Vibrato depth, and VCA level, plus static voice-card thermal drift.

Below is a **16-voice SIMD** component model (`cs80.zig`) representing one full CS-80 Channel (layer two instances through `Mix` for the full dual-channel CS-80). It plugs directly into `rack.zig` with zero heap allocation.

---

### Yamaha CS-80 Component-Level Voice Engine (`cs80.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const Cs80FilterEnv = struct {
    il: f32 = -0.3,        // Initial Level (-1.0 .. +1.0)
    al: f32 = 1.0,         // Attack Peak Level (-1.0 .. +1.0)
    attack_s: f32 = 0.08,  // Time from IL -> AL
    decay_s: f32 = 0.65,   // Time from AL -> 0.0 (base cutoff)
    release_s: f32 = 0.55, // Time from current -> IL on note-off
};

pub const Cs80AmpEnv = struct {
    attack_s: f32 = 0.04,
    decay_s: f32 = 0.40,
    sustain: f32 = 0.75,
    release_s: f32 = 0.85,
};

pub const Cs80Voice = struct {
    // 1977 discrete voice-card thermal tolerances (pitch & filter cutoff drift)
    const VOICE_PITCH_DRIFT: [4]Vec4 = .{
        .{ -0.0038, 0.0029, -0.0019, 0.0042 },
        .{ 0.0031, -0.0040, 0.0024, -0.0015 },
        .{ -0.0027, 0.0035, -0.0044, 0.0018 },
        .{ 0.0021, -0.0024, 0.0033, -0.0030 },
    };
    const VOICE_FILTER_DRIFT: [4]Vec4 = .{
        .{ 0.975, 1.028, 0.988, 1.032 },
        .{ 1.018, 0.970, 1.012, 0.990 },
        .{ 0.982, 1.022, 0.968, 1.016 },
        .{ 1.026, 0.985, 1.020, 0.978 },
    };

    // --- IG00153 Oscillator & Sub-Oscillator ---
    oct_offset: f32 = 0.0,        // Octaves (-2 .. +2)
    saw_level: f32 = 0.85,        // Sawtooth into HPF -> LPF
    sqr_level: f32 = 0.55,        // PWM Square into HPF -> LPF
    pw: f32 = 0.5,                // Base pulse width (0.08 .. 0.92)
    pwm_lfo_amt: f32 = 0.22,      // Sub-oscillator -> PWM depth
    sine_bypass_level: f32 = 0.4, // Post-filter pure sine mixed at VCA (CS-80 signature)
    noise_level: f32 = 0.0,       // White noise into filters
    analog_drift: f32 = 1.0,      // Voice-card thermal drift scale

    // --- IG00156 Series Resonant HPF -> LPF ---
    hpf_hz: f32 = 95.0,           // 12 dB/oct resonant Highpass cutoff
    hpf_res: f32 = 0.35,          // HPF resonance (0.0 .. 0.95)
    lpf_hz: f32 = 1100.0,         // 12 dB/oct resonant Lowpass cutoff
    lpf_res: f32 = 0.45,          // LPF resonance (0.0 .. 0.95)
    brilliance: f32 = 0.0,        // Global offset to BOTH HPF & LPF (-2.0 .. +2.0 oct)
    filter_env_oct: f32 = 3.2,    // IL/AL envelope depth into LPF (and 0.35x into HPF)
    key_follow: f32 = 0.5,        // 1V/oct keyboard tracking

    // --- Envelopes ---
    vcf_env: Cs80FilterEnv = .{},
    vca_env: Cs80AmpEnv = .{},

    // --- Sub-Oscillator (Vibrato / PWM) & Polyphonic Aftertouch ---
    lfo_hz: f32 = 5.4,            // Classic CS-80 vibrato speed
    at_to_brilliance: f32 = 2.2,  // Poly-AT -> Filter cutoff (octaves)
    at_to_vibrato: f32 = 0.045,   // Poly-AT -> Pitch vibrato depth (octaves)
    at_to_vca: f32 = 0.35,        // Poly-AT -> VCA swell

    // --- Dedicated Ring Modulator ---
    rm_depth: f32 = 0.0,          // 0.0 = bypass, 1.0 = full ring modulation
    rm_freq_hz: f32 = 180.0,      // Base RM carrier frequency
    rm_env_oct: f32 = 2.5,        // RM pitch sweep on note-on (octaves)
    rm_attack_s: f32 = 0.05,      // RM envelope attack
    rm_decay_s: f32 = 0.65,       // RM envelope decay

    // --- 16-Voice SIMD State (64-byte aligned) ---
    vco_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    lfo_phase: f32 = 0.0,
    rm_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // IG00156 Series Filter States (HPF ic1/ic2, LPF ic1/ic2)
    hp_ic1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    hp_ic2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    lp_ic1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    lp_ic2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Filter IL/AL, VCA, and RM Envelope States
    f_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    f_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    rm_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    rm_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    rng_state: u32 = 0xC580_1977,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_aftertouch: rack.PolyPort = .{}, // 0..10V per-voice polyphonic pressure
    in_ribbon: rack.PolyPort = .{},     // ±5V ribbon pitch bend (1V/oct)
    out_audio: rack.PolyPort = .{},

    inline fn nextNoise(self: *Cs80Voice) f32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        return (@as(f32, @floatFromInt(x)) * (2.0 / 4294967295.0)) - 1.0;
    }

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    /// CS-80 5-stage IL/AL Filter Envelope: IL -> AL (attack) -> 0.0 (decay) -> IL (release).
    inline fn stepFilterEnv(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: Cs80FilterEnv,
        dt: f32,
    ) Vec4 {
        const il_v: Vec4 = @splat(p.il);
        const al_v: Vec4 = @splat(p.al);
        const zero: Vec4 = @splat(0.0);

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.attack_s * 0.4)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.003, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.003, p.release_s * 0.35)));

        // Snap to IL on new note trigger
        var e = @select(f32, rising, il_v, env.*);
        var is_atk = (atk.* | rising) & gate;

        const e_atk = e + (al_v - e) * atk_c;
        const e_dec = e + (zero - e) * dec_c;
        const e_rel = e + (il_v - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        // End attack once within 1% of AL
        is_atk = is_atk & (@abs(al_v - e) > @as(Vec4, @splat(0.015)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    pub fn process(self: *Cs80Voice, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        // Global Sub-Oscillator (LFO)
        self.lfo_phase += self.lfo_hz * ctx.sample_time;
        if (self.lfo_phase >= 1.0) self.lfo_phase -= 1.0;
        const lfo_sin: Vec4 = @splat(@sin(self.lfo_phase * std.math.tau));

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const tenth: Vec4 = @splat(0.1);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const tau_vec: Vec4 = @splat(std.math.tau);
        const min_f: Vec4 = @splat(15.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const drift_amt: Vec4 = @splat(self.analog_drift);
        const k_hp: Vec4 = @splat(2.0 * (1.0 - std.math.clamp(self.hpf_res, 0.0, 0.96)));
        const k_lp: Vec4 = @splat(2.0 * (1.0 - std.math.clamp(self.lpf_res, 0.0, 0.96)));

        // VCA ADSR coefficients
        const a_atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.001, self.vca_env.attack_s * 0.45)));
        const a_dec_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.vca_env.decay_s * 0.35)));
        const a_rel_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.vca_env.release_s * 0.35)));
        const a_sus: Vec4 = @splat(std.math.clamp(self.vca_env.sustain, 0.0, 1.0));

        // RM Envelope coefficients
        const rm_atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.rm_attack_s * 0.4)));
        const rm_dec_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.005, self.rm_decay_s * 0.35)));

        const pw_vec = std.math.clamp(
            @as(Vec4, @splat(self.pw)) + lfo_sin * @as(Vec4, @splat(self.pwm_lfo_amt)),
            @as(Vec4, @splat(0.06)),
            @as(Vec4, @splat(0.94)),
        );

        for (0..groups) |g| {
            // 1. Gate & Polyphonic Aftertouch (0..10V -> 0..1)
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const at = if (self.in_aftertouch.isConnected())
                std.math.clamp(self.in_aftertouch.readVec(g) * tenth, zero, one)
            else
                zero;

            // 2. Step Filter (IL/AL), VCA, and RM Envelopes
            const f_e = stepFilterEnv(&self.f_env[g], &self.f_atk[g], gate, rising, self.vcf_env, ctx.sample_time);

            var is_a_atk = (self.a_atk[g] | rising) & gate;
            var a_e = self.a_env[g];
            a_e = @select(f32, is_a_atk, @min(one, a_e + (@as(Vec4, @splat(1.05)) - a_e) * a_atk_c), @select(f32, gate, a_e + (a_sus - a_e) * a_dec_c, a_e * (one - a_rel_c)));
            self.a_atk[g] = is_a_atk & (a_e < @as(Vec4, @splat(0.995)));
            self.a_env[g] = a_e;

            var is_rm_atk = (self.rm_atk[g] | rising) & gate;
            var rm_e = self.rm_env[g];
            rm_e = @select(f32, is_rm_atk, @min(one, rm_e + (@as(Vec4, @splat(1.05)) - rm_e) * rm_atk_c), rm_e * (one - rm_dec_c));
            self.rm_atk[g] = is_rm_atk & (rm_e < @as(Vec4, @splat(0.99)));
            self.rm_env[g] = rm_e;

            // 3. IG00153 VCO (1V/oct + Ribbon + Poly-AT Vibrato + Thermal Drift)
            const voct = self.in_voct.readVec(g);
            const ribbon = self.in_ribbon.readVec(g);
            const vibrato = lfo_sin * (at * @as(Vec4, @splat(self.at_to_vibrato)));
            const pitch = voct + ribbon + @as(Vec4, @splat(self.oct_offset)) + vibrato + VOICE_PITCH_DRIFT[g] * drift_amt;

            const freq = std.math.clamp(c4 * @exp2(pitch), min_f, max_f);
            const dt = freq * dt_vec;

            var p = self.vco_phase[g] + dt;
            p -= @floor(p);
            self.vco_phase[g] = p;

            const saw = (two * p - one) - polyBlep(p, dt);
            const raw_sqr = @select(f32, p < pw_vec, one, @as(Vec4, @splat(-1.0)));
            var p_pw = p - pw_vec;
            p_pw -= @floor(p_pw);
            const sqr = raw_sqr + polyBlep(p, dt) - polyBlep(p_pw, dt);
            const sine = @sin(p * tau_vec);

            const noise_v: Vec4 = if (self.noise_level > 0.001) @splat(self.nextNoise() * self.noise_level) else zero;
            const pre_filt = (saw * @as(Vec4, @splat(self.saw_level)) +
                sqr * @as(Vec4, @splat(self.sqr_level)) +
                noise_v) * @as(Vec4, @splat(0.65));

            // 4. IG00156 Stage 1: 12 dB/oct Resonant Highpass Filter
            const f_drift = one + (VOICE_FILTER_DRIFT[g] - one) * drift_amt;
            const global_mod = @as(Vec4, @splat(self.brilliance)) +
                voct * @as(Vec4, @splat(self.key_follow)) +
                at * @as(Vec4, @splat(self.at_to_brilliance));

            const fc_hp = std.math.clamp(
                @as(Vec4, @splat(self.hpf_hz)) * f_drift * @exp2(global_mod + f_e * @as(Vec4, @splat(self.filter_env_oct * 0.35))),
                min_f,
                max_f,
            );
            const g_hp = @tan(fc_hp * pi_dt);
            const a1_hp = one / (one + g_hp * (g_hp + k_hp));
            const a2_hp = g_hp * a1_hp;
            const a3_hp = g_hp * a2_hp;

            const v3_hp = pre_filt - self.hp_ic2[g];
            const v1_hp = a1_hp * self.hp_ic1[g] + a2_hp * v3_hp;
            const v2_hp = self.hp_ic2[g] + a2_hp * self.hp_ic1[g] + a3_hp * v3_hp;
            self.hp_ic1[g] = rack.fastTanh(two * v1_hp - self.hp_ic1[g]);
            self.hp_ic2[g] = two * v2_hp - self.hp_ic2[g];

            // Inter-stage discrete transistor soft saturation between HPF and LPF
            const hp_out = rack.fastTanh(pre_filt - k_hp * v1_hp - v2_hp);

            // 5. IG00156 Stage 2: 12 dB/oct Resonant Lowpass Filter
            const fc_lp = std.math.clamp(
                @as(Vec4, @splat(self.lpf_hz)) * f_drift * @exp2(global_mod + f_e * @as(Vec4, @splat(self.filter_env_oct))),
                min_f,
                max_f,
            );
            const g_lp = @tan(fc_lp * pi_dt);
            const a1_lp = one / (one + g_lp * (g_lp + k_lp));
            const a2_lp = g_lp * a1_lp;
            const a3_lp = g_lp * a2_lp;

            const v3_lp = hp_out - self.lp_ic2[g];
            const v1_lp = a1_lp * self.lp_ic1[g] + a2_lp * v3_lp;
            const v2_lp = self.lp_ic2[g] + a2_lp * self.lp_ic1[g] + a3_lp * v3_lp;
            self.lp_ic1[g] = rack.fastTanh(two * v1_lp - self.lp_ic1[g]);
            self.lp_ic2[g] = two * v2_lp - self.lp_ic2[g];

            const lp_out = v2_lp;

            // 6. VCA + Post-Filter Sine Bypass + Poly-AT Swell
            const vca_gain = a_e * (one + at * @as(Vec4, @splat(self.at_to_vca)));
            var voice_out = (lp_out + sine * @as(Vec4, @splat(self.sine_bypass_level))) * vca_gain;

            // 7. Dedicated Ring Modulator (Post-VCA, Vangelis Style)
            if (self.rm_depth > 0.001) {
                const rm_hz = std.math.clamp(
                    @as(Vec4, @splat(self.rm_freq_hz)) * @exp2(rm_e * @as(Vec4, @splat(self.rm_env_oct))),
                    @as(Vec4, @splat(5.0)),
                    max_f,
                );
                var rp = self.rm_phase[g] + rm_hz * dt_vec;
                rp -= @floor(rp);
                self.rm_phase[g] = rp;

                const rm_car = @sin(rp * tau_vec);
                const rmd: Vec4 = @splat(std.math.clamp(self.rm_depth, 0.0, 1.0));
                voice_out = voice_out * (one - rmd) + (voice_out * rm_car) * rmd;
            }

            self.out_audio.writeVec(g, rack.fastTanh(voice_out * @as(Vec4, @splat(1.1))) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Classic CS-80 Presets

* **Blade Runner Poly Brass:** `saw_level = 0.9`, `sqr_level = 0.45`, `sine_bypass_level = 0.5`, `hpf_hz = 120`, `hpf_res = 0.45`, `lpf_hz = 520`, `lpf_res = 0.42`, `filter_env_oct = 3.6`, `vcf_env = { .il = -0.4, .al = 1.0, .attack_s = 0.14, .decay_s = 0.85, .release_s = 0.65 }`, `at_to_brilliance = 2.4`
* **Vangelis Ring-Mod Swell:** `saw_level = 0.6`, `sine_bypass_level = 0.6`, `rm_depth = 0.75`, `rm_freq_hz = 140`, `rm_env_oct = 3.0`, `rm_attack_s = 0.12`, `rm_decay_s = 0.9`, `vca_env = { .attack_s = 0.25, .decay_s = 0.8, .sustain = 0.7, .release_s = 1.4 }`
* **Expressive Resonant HPF Strings:** `saw_level = 0.85`, `sqr_level = 0.65`, `pwm_lfo_amt = 0.30`, `sine_bypass_level = 0.25`, `hpf_hz = 280`, `hpf_res = 0.55`, `lpf_hz = 2200`, `lpf_res = 0.25`, `vca_env = { .attack_s = 0.55, .decay_s = 0.6, .sustain = 0.85, .release_s = 1.3 }`

The **Roland Juno-60** (MN3009 256-stage BBD) and **SDD-320 Dimension-D** (MN3007 1024-stage BBD) owe their lush stereo width to three analog quirks: **anti-phase triangle-wave LFO modulation**, a **compander + pre/post anti-aliasing filter stack** that compresses and warms transients before they hit the bucket-brigade chips, and subtle **clock-rate-coupled BBD noise**.

Below is a zero-allocation stereo Zig module (`bbd_chorus.zig`) that plugs directly into your `rack.zig` `PolyPort` and `ProcessContext` contract. If `in_right` is left unpatched, `in_left` automatically normals to both channels for classic mono-to-stereo synth widening.

---

### Roland BBD Stereo Chorus (`bbd_chorus.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");

pub const BbdMode = enum {
    juno_1,      // Mode I: slow (~0.51 Hz), wide stereo triangle sweep
    juno_2,      // Mode II: faster (~0.86 Hz), deeper lush shimmer
    dimension_d, // Mode I+II / Dim-D: dual-LFO subtle spatial width + cross-feed
    custom,      // Uses manual rate_hz, depth_ms, and base_delay_ms
};

pub const BbdChorus = struct {
    const BUF_SIZE: usize = 2048; // ~42 ms at 48 kHz
    const BUF_MASK: usize = BUF_SIZE - 1;

    // Parameters
    mode: BbdMode = .juno_1,
    mix: f32 = 0.5,             // 0.0 = dry, 0.5 = classic 50/50 Juno mix, 1.0 = wet vibrato
    rate_hz: f32 = 0.51,        // Custom mode LFO rate (0.1 .. 8.0 Hz)
    base_delay_ms: f32 = 3.4,   // Custom mode center delay (1.2 .. 12.0 ms)
    depth_ms: f32 = 1.9,        // Custom mode sweep depth (0.0 .. 5.0 ms)
    bbd_bw_hz: f32 = 9800.0,    // Pre/post BBD anti-aliasing filter cutoff (4 kHz .. 16 kHz)
    compander: f32 = 0.55,      // Analog compander warmth & saturation (0.0 .. 1.0)
    clock_noise: f32 = 0.015,   // Authentic Juno BBD hiss + subtle clock whine (0.0 .. 0.1)

    // Dual Bucket-Brigade Delay Lines (64-byte aligned)
    buf_l: [BUF_SIZE]f32 align(64) = .{0.0} ** BUF_SIZE,
    buf_r: [BUF_SIZE]f32 align(64) = .{0.0} ** BUF_SIZE,
    write_idx: usize = 0,

    // LFO & Virtual BBD Clock Phases
    lfo1_phase: f32 = 0.0,
    lfo2_phase: f32 = 0.25,
    clk_phase_l: f32 = 0.0,
    clk_phase_r: f32 = 0.0,

    // Compander Envelope Followers (L/R)
    env_l: f32 = 0.0,
    env_r: f32 = 0.0,

    // Pre-BBD & Post-BBD 2-Pole Butterworth TPT SVF States (L/R)
    pre_l_ic1: f32 = 0.0,
    pre_l_ic2: f32 = 0.0,
    pre_r_ic1: f32 = 0.0,
    pre_r_ic2: f32 = 0.0,

    post_l_ic1: f32 = 0.0,
    post_l_ic2: f32 = 0.0,
    post_r_ic1: f32 = 0.0,
    post_r_ic2: f32 = 0.0,

    rng_state: u32 = 0xBBD6_0320,

    // Ports
    in_left: rack.PolyPort = .{},
    in_right: rack.PolyPort = .{}, // Optional: normals to in_left when unpatched
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn nextNoise(self: *BbdChorus) f32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        return (@as(f32, @floatFromInt(x)) * (2.0 / 4294967295.0)) - 1.0;
    }

    /// 4-point Hermite fractional delay read for zipper-free BBD pitch modulation.
    inline fn readHermite(buf: *const [BUF_SIZE]f32, write_idx: usize, delay_samples: f32) f32 {
        const clamped = std.math.clamp(delay_samples, 2.0, @as(f32, @floatFromInt(BUF_SIZE - 4)));
        const int_part: usize = @intFromFloat(clamped);
        const frac: f32 = clamped - @as(f32, @floatFromInt(int_part));

        const i0 = (write_idx -% int_part) & BUF_MASK;
        const im1 = (i0 +% 1) & BUF_MASK;
        const i1 = (i0 -% 1) & BUF_MASK;
        const i2 = (i0 -% 2) & BUF_MASK;

        const xm1 = buf[im1];
        const x0 = buf[i0];
        const x1 = buf[i1];
        const x2 = buf[i2];

        const c0 = x0;
        const c1 = 0.5 * (x1 - xm1);
        const c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
        const c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);

        return ((c3 * frac + c2) * frac + c1) * frac + c0;
    }

    /// 2-pole Butterworth TPT Lowpass (k = sqrt(2)) for BBD anti-aliasing & reconstruction.
    inline fn stepButterworthLp(x: f32, ic1: *f32, ic2: *f32, g: f32) f32 {
        const k: f32 = 1.41421356;
        const a1 = 1.0 / (1.0 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;

        const v3 = x - ic2.*;
        const v1 = a1 * ic1.* + a2 * v3;
        const v2 = ic2.* + a2 * ic1.* + a3 * v3;

        ic1.* = 2.0 * v1 - ic1.*;
        ic2.* = 2.0 * v2 - ic2.*;
        return v2;
    }

    pub fn process(self: *BbdChorus, ctx: rack.ProcessContext) void {
        self.out_left.channels = 1;
        self.out_right.channels = 1;

        // 1. Read Inputs (mono-to-stereo normaling if right is unpatched)
        const dry_l = if (self.in_left.isConnected()) self.in_left.v[0][0] * 0.2 else 0.0;
        const dry_r = if (self.in_right.isConnected()) self.in_right.v[0][0] * 0.2 else dry_l;

        // 2. Mode Parameters (Juno-60 I, II, Dimension-D, or Custom)
        var rate: f32 = self.rate_hz;
        var base_ms: f32 = self.base_delay_ms;
        var depth: f32 = self.depth_ms;
        var cross_feed: f32 = 0.0;

        switch (self.mode) {
            .juno_1 => {
                rate = 0.51;
                base_ms = 3.4;
                depth = 1.9;
            },
            .juno_2 => {
                rate = 0.86;
                base_ms = 3.2;
                depth = 2.2;
            },
            .dimension_d => {
                rate = 0.42;
                base_ms = 5.2;
                depth = 1.6;
                cross_feed = 0.22; // Subtle Dimension-D spatial cross-blend
            },
            .custom => {},
        }

        // 3. Anti-Phase Triangle LFOs (authentic to Juno-60)
        self.lfo1_phase += rate * ctx.sample_time;
        if (self.lfo1_phase >= 1.0) self.lfo1_phase -= 1.0;
        var lfo_l = 4.0 * @abs(self.lfo1_phase - 0.5) - 1.0;
        var lfo_r = -lfo_l;

        if (self.mode == .dimension_d) {
            // Secondary subtle LFO for Dimension-D movement without obvious pitch wobble
            self.lfo2_phase += (rate * 2.31) * ctx.sample_time;
            if (self.lfo2_phase >= 1.0) self.lfo2_phase -= 1.0;
            const lfo2 = @sin(self.lfo2_phase * std.math.tau) * 0.35;
            lfo_l = std.math.clamp(lfo_l * 0.75 + lfo2, -1.0, 1.0);
            lfo_r = std.math.clamp(lfo_r * 0.75 - lfo2, -1.0, 1.0);
        }

        // 4. Compander Pre-Stage (Envelope follower + soft compression before BBD)
        const env_alpha = 1.0 - @exp(-ctx.sample_time / 0.015);
        self.env_l += (@abs(dry_l) - self.env_l) * env_alpha;
        self.env_r += (@abs(dry_r) - self.env_r) * env_alpha;

        const comp_amt = std.math.clamp(self.compander, 0.0, 1.0);
        const comp_l = dry_l / (1.0 + self.env_l * comp_amt * 1.4);
        const comp_r = dry_r / (1.0 + self.env_r * comp_amt * 1.4);

        // Pre-BBD Anti-Aliasing Lowpass + BBD Transistor Warmth
        const bw_fc = std.math.clamp(self.bbd_bw_hz, 2500.0, ctx.sample_rate * 0.42);
        const g_bw = @tan(std.math.pi * bw_fc * ctx.sample_time);

        const pre_l = std.math.tanh(stepButterworthLp(comp_l, &self.pre_l_ic1, &self.pre_l_ic2, g_bw) * (1.0 + comp_amt * 0.6));
        const pre_r = std.math.tanh(stepButterworthLp(comp_r, &self.pre_r_ic1, &self.pre_r_ic2, g_bw) * (1.0 + comp_amt * 0.6));

        // 5. Write into Dual BBD Lines & Read Modulated Taps
        self.buf_l[self.write_idx] = pre_l;
        self.buf_r[self.write_idx] = pre_r;

        const delay_ms_l = @max(0.5, base_ms + lfo_l * depth);
        const delay_ms_r = @max(0.5, base_ms + lfo_r * depth);

        var bbd_l = readHermite(&self.buf_l, self.write_idx, delay_ms_l * 0.001 * ctx.sample_rate);
        var bbd_r = readHermite(&self.buf_r, self.write_idx, delay_ms_r * 0.001 * ctx.sample_rate);
        self.write_idx = (self.write_idx +% 1) & BUF_MASK;

        // 6. Subtle BBD Clock Noise (MN3009 256-stage clock = 256 / (2 * delay_s))
        if (self.clock_noise > 0.0001) {
            const clk_hz_l = std.math.clamp(128.0 / (delay_ms_l * 0.001), 4000.0, ctx.sample_rate * 0.45);
            const clk_hz_r = std.math.clamp(128.0 / (delay_ms_r * 0.001), 4000.0, ctx.sample_rate * 0.45);
            self.clk_phase_l += clk_hz_l * ctx.sample_time;
            if (self.clk_phase_l >= 1.0) self.clk_phase_l -= 1.0;
            self.clk_phase_r += clk_hz_r * ctx.sample_time;
            if (self.clk_phase_r >= 1.0) self.clk_phase_r -= 1.0;

            const whine_l = @sin(self.clk_phase_l * std.math.tau) * 0.25;
            const whine_r = @sin(self.clk_phase_r * std.math.tau) * 0.25;
            bbd_l += (self.nextNoise() * 0.75 + whine_l) * self.clock_noise;
            bbd_r += (self.nextNoise() * 0.75 + whine_r) * self.clock_noise;
        }

        // 7. Post-BBD Reconstruction Lowpass + Compander Expansion
        const post_l = stepButterworthLp(bbd_l, &self.post_l_ic1, &self.post_l_ic2, g_bw);
        const post_r = stepButterworthLp(bbd_r, &self.post_r_ic1, &self.post_r_ic2, g_bw);

        var wet_l = post_l * (1.0 + self.env_l * comp_amt * 1.15);
        var wet_r = post_r * (1.0 + self.env_r * comp_amt * 1.15);

        // Optional Dimension-D inverted stereo cross-feed
        if (cross_feed > 0.0) {
            const tmp_l = wet_l - wet_r * cross_feed;
            const tmp_r = wet_r - wet_l * cross_feed;
            wet_l = tmp_l;
            wet_r = tmp_r;
        }

        // 8. Wet/Dry Mix & Output (±5V)
        const m = std.math.clamp(self.mix, 0.0, 1.0);
        const out_l = std.math.tanh((dry_l * (1.0 - m) + wet_l * m) * 1.15);
        const out_r = std.math.tanh((dry_r * (1.0 - m) + wet_r * m) * 1.15);

        self.out_left.v[0][0] = out_l * rack.AUDIO_PEAK;
        self.out_right.v[0][0] = out_r * rack.AUDIO_PEAK;
    }
};

```

---

### Quick Patching Tips

* **Instant Juno-60 Pad:** Patch `Jupiter8.out_audio` or `SequentialPoly.out_audio` into `BbdChorus.in_left` (leave `in_right` unpatched), set `mode = .juno_1`, `mix = 0.5`, `clock_noise = 0.015`.
* **Wide Dimension-D Drum Bus:** Patch your stereo drum mix into `in_left` and `in_right`, set `mode = .dimension_d`, `mix = 0.35`, `bbd_bw_hz = 12000`.

Starting with the **Crumar Bit One / Bit 99**, expanded from 2 to **4 DCOs** (`crumar_bit4x.zig`) while physically modeling the exact hardware quirks that gave it its dark, glassy Italo-disco and coldwave character:

* **Intel 8253 PIT Master-Clock DCOs:** Real Bit One oscillators are clocked by programmable interval timers dividing a ~2 MHz master clock. Quantizing the oscillator period to discrete master-clock ticks recreates that subtle, glassy high-register pitch stepping and rock-solid DCO phase lock.
* **CEM3328 4-Pole Lowpass Filter:** Unlike the clean Roland IR3109, the Curtis CEM3328 hits its differential input stage hot, producing a dark, gritty mid-bass crunch and punchy resonance.
* **Modernized Expansions:** 4 independent DCOs (Saw, Triangle, PWM Pulse), per-oscillator octave/detune/level, **velocity-to-filter & VCA** (the Bit One's killer feature over the Juno-106), and **dual independent LFOs** (LFO 1 to Pitch/PWM, LFO 2 to Filter Cutoff).

---

### Expanded Crumar Bit-4X Voice Engine (`crumar_bit4x.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const BitWave = enum {
    saw,
    triangle,
    pulse,
};

pub const DcoParams = struct {
    wave: BitWave = .saw,
    oct: f32 = 0.0,       // Octaves (-2 .. +2)
    detune: f32 = 0.0,    // Fine detune in octaves (e.g. 0.008 ~= 10 cents)
    level: f32 = 0.5,     // Oscillator mix level (0.0 .. 1.0)
    pw: f32 = 0.5,        // Base pulse width (0.06 .. 0.94)
};

pub const BitEnvParams = struct {
    attack_s: f32 = 0.008,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.55,
    release_s: f32 = 0.35,
};

pub const CrumarBit4X = struct {
    // --- 4x Expanded Intel 8253-Clocked DCOs ---
    dcos: [4]DcoParams = .{
        .{ .wave = .saw, .oct = 0.0, .detune = -0.008, .level = 0.85, .pw = 0.5 },
        .{ .wave = .saw, .oct = 0.0, .detune = 0.009, .level = 0.85, .pw = 0.5 },
        .{ .wave = .pulse, .oct = -1.0, .detune = -0.004, .level = 0.55, .pw = 0.35 },
        .{ .wave = .triangle, .oct = 1.0, .detune = 0.005, .level = 0.30, .pw = 0.5 },
    },
    master_clock_hz: f32 = 2_000_000.0, // 8253 PIT clock (lower = grittier high-note stepping)
    clock_quant_enable: bool = true,    // Authentic Bit One integer period division

    // --- CEM3328 4-Pole Resonant Lowpass Filter ---
    cutoff_hz: f32 = 680.0,
    resonance: f32 = 0.32,       // 0.0 .. 0.97
    cem_drive: f32 = 0.45,       // Hot differential input saturation into CEM3328
    env_to_cutoff: f32 = 3.4,    // Filter envelope depth (octaves)
    vel_to_cutoff: f32 = 2.0,    // Bit One velocity -> filter brightness (octaves)
    vel_to_amp: f32 = 0.65,      // Bit One velocity -> VCA dynamics (0.0 .. 1.0)
    key_track: f32 = 0.5,        // 1V/oct keyboard tracking

    // --- Dual Independent LFOs (Bit One Architecture) ---
    lfo1_hz: f32 = 5.2,          // LFO 1: Pitch vibrato & PWM
    lfo1_to_pitch: f32 = 0.006,  // Octaves
    lfo1_to_pwm: f32 = 0.22,     // Pulse width modulation depth

    lfo2_hz: f32 = 0.65,         // LFO 2: Slow filter sweep / movement
    lfo2_to_cutoff: f32 = 0.45,  // Octaves

    // --- Envelopes ---
    filter_env: BitEnvParams = .{ .attack_s = 0.012, .decay_s = 0.55, .sustain = 0.40, .release_s = 0.40 },
    amp_env: BitEnvParams = .{ .attack_s = 0.008, .decay_s = 0.35, .sustain = 0.80, .release_s = 0.45 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    phase: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,

    // CEM3328 4-Pole TPT Ladder States
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Dual ADSR States
    f_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    f_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    lfo1_phase: f32 = 0.0,
    lfo2_phase: f32 = 0.0,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{}, // 0..10V per-voice velocity
    in_cutoff_cv: rack.PolyPort = .{},
    out_audio: rack.PolyPort = .{},

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    inline fn evalDcoWave(wave: BitWave, p: Vec4, dt: Vec4, pw_vec: Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        return switch (wave) {
            .saw => (two * p - one) - polyBlep(p, dt),
            .triangle => @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one,
            .pulse => blk: {
                const raw = @select(f32, p < pw_vec, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - pw_vec;
                p_pw -= @floor(p_pw);
                break :blk raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
            },
        };
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: BitEnvParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e + (zero - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    pub fn process(self: *CrumarBit4X, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        // 1. Step Dual LFOs
        self.lfo1_phase += self.lfo1_hz * ctx.sample_time;
        if (self.lfo1_phase >= 1.0) self.lfo1_phase -= 1.0;
        const lfo1_val: Vec4 = @splat(@sin(self.lfo1_phase * std.math.tau));

        self.lfo2_phase += self.lfo2_hz * ctx.sample_time;
        if (self.lfo2_phase >= 1.0) self.lfo2_phase -= 1.0;
        const lfo2_val: Vec4 = @splat(4.0 * @abs(self.lfo2_phase - 0.5) - 1.0); // Triangle LFO 2

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const mclk: Vec4 = @splat(@max(100_000.0, self.master_clock_hz));
        const k: Vec4 = @splat(std.math.clamp(self.resonance, 0.0, 0.97) * 4.0);
        const drive_gain: Vec4 = @splat(1.0 + self.cem_drive * 2.4);

        for (0..groups) |g| {
            // 2. Gate, Velocity & Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const vel = if (self.in_velocity.isConnected())
                std.math.clamp(self.in_velocity.readVec(g) * @as(Vec4, @splat(0.1)), zero, one)
            else
                @as(Vec4, @splat(0.8));

            const fe = stepAdsr(&self.f_env[g], &self.f_atk[g], gate, rising, self.filter_env, ctx.sample_time);
            const ae = stepAdsr(&self.a_env[g], &self.a_atk[g], gate, rising, self.amp_env, ctx.sample_time);

            // 3. 4x Clock-Divided DCO Bank
            const voct = self.in_voct.readVec(g);
            const pitch_mod = lfo1_val * @as(Vec4, @splat(self.lfo1_to_pitch));
            var dco_sum: Vec4 = zero;

            inline for (0..4) |osc_i| {
                const d = self.dcos[osc_i];
                if (d.level > 0.001) {
                    const raw_f = std.math.clamp(
                        c4 * @exp2(voct + @as(Vec4, @splat(d.oct + d.detune)) + pitch_mod),
                        min_f,
                        max_f,
                    );

                    // Intel 8253 PIT integer clock-division quantization
                    const eff_f = if (self.clock_quant_enable) blk: {
                        const ticks = @max(one, @round(mclk / raw_f));
                        break :blk mclk / ticks;
                    } else raw_f;

                    const dt = eff_f * dt_vec;
                    var p = self.phase[osc_i][g] + dt;
                    p -= @floor(p);
                    self.phase[osc_i][g] = p;

                    const pw_vec = std.math.clamp(
                        @as(Vec4, @splat(d.pw)) + lfo1_val * @as(Vec4, @splat(self.lfo1_to_pwm)),
                        @as(Vec4, @splat(0.06)),
                        @as(Vec4, @splat(0.94)),
                    );

                    dco_sum += evalDcoWave(d.wave, p, dt, pw_vec) * @as(Vec4, @splat(d.level));
                }
            }

            // 4. CEM3328 4-Pole Resonant Lowpass Filter (Hot Differential Input)
            const pre_filt = rack.fastTanh(dco_sum * @as(Vec4, @splat(0.35)) * drive_gain);

            const cut_oct = fe * @as(Vec4, @splat(self.env_to_cutoff)) +
                vel * @as(Vec4, @splat(self.vel_to_cutoff)) +
                lfo2_val * @as(Vec4, @splat(self.lfo2_to_cutoff)) +
                voct * @as(Vec4, @splat(self.key_track)) +
                self.in_cutoff_cv.readVec(g);

            const fc = std.math.clamp(@as(Vec4, @splat(self.cutoff_hz)) * @exp2(cut_oct), @as(Vec4, @splat(20.0)), max_f);
            const g_tan = @tan(fc * pi_dt);
            const G = g_tan / (one + g_tan);
            const G2 = G * G;
            const G3 = G2 * G;
            const G4 = G2 * G2;

            const S = G3 * self.s0[g] + G2 * self.s1[g] + G * self.s2[g] + self.s3[g];
            const u = (pre_filt - k * rack.fastTanh(S * @as(Vec4, @splat(1.1)))) / (one + k * G4);

            // 4 cascaded CEM3328 OTA stages
            const v0 = (u - self.s0[g]) * G;
            const y0 = v0 + self.s0[g];
            self.s0[g] = y0 + v0;

            const v1 = (y0 - self.s1[g]) * G;
            const y1 = v1 + self.s1[g];
            self.s1[g] = y1 + v1;

            const v2 = (y1 - self.s2[g]) * G;
            const y2 = v2 + self.s2[g];
            self.s2[g] = y2 + v2;

            const v3 = (y2 - self.s3[g]) * G;
            const y3 = v3 + self.s3[g];
            self.s3[g] = y3 + v3;

            // 5. Velocity-Scaled VCA & Output (±5V)
            const vca_vel = one - @as(Vec4, @splat(self.vel_to_amp)) * (one - vel);
            const out = rack.fastTanh(y3 * ae * vca_vel * @as(Vec4, @splat(1.25)));
            self.out_audio.writeVec(g, out * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot Presets

* **Italo-Disco / Coldwave Brass:** `cutoff_hz = 460`, `resonance = 0.38`, `cem_drive = 0.55`, `env_to_cutoff = 3.8`, `vel_to_cutoff = 2.2`, `lfo1_to_pwm = 0.25`, `filter_env = { .attack_s = 0.02, .decay_s = 0.5, .sustain = 0.35, .release_s = 0.3 }`
* **Darkwave Glassy Pad:** `dcos[0..3]` mixed across Saw + Pulse + Triangle (+1 oct), `master_clock_hz = 1_200_000.0` (extra glassy stepping), `cutoff_hz = 900`, `lfo2_hz = 0.35`, `lfo2_to_cutoff = 0.85`, `amp_env = { .attack_s = 0.45, .decay_s = 0.8, .sustain = 0.85, .release_s = 1.1 }`

The **Rhodes Chroma** (1982)—built from ARP’s final R&D before ARP folded—was the most flexible analog polysynth of its era. Instead of a fixed signal path, every voice could **dynamically re-patch** its oscillators, filters, sync, ring-mod, and FM into distinct modular topologies.

This expanded **16-voice SIMD** implementation (`rhodes_chroma.zig`) upgrades the Chroma from 2 to **4 oscillators** (organized as **Bank A: Osc 1+2** and **Bank B: Osc 3+4**) feeding **dual ARP-style resonant filters (Filter A & Filter B)** with switchable **Parallel, Series, HPF $\to$ LPF Formant, Ring-Mod, Hard-Sync, Cross-Mod, and Filter-FM** routing. It plugs directly into `rack.zig` with zero heap allocation and stereo outputs (`out_left`, `out_right`).

---

### Expanded Rhodes Chroma 4-Osc Modular Polysynth (`rhodes_chroma.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const ChromaWave = enum {
    saw,
    pulse,
    triangle,
};

/// Dynamic per-voice modular routing topologies (Chroma's signature feature).
pub const ChromaTopology = enum {
    dual_parallel,  // Bank A -> Filt A (L), Bank B -> Filt B (R)
    series_lpf,     // (Bank A + Bank B) -> Filt A (LP) -> Filt B (LP) (48 dB/oct)
    series_hpf_lpf, // (Bank A + Bank B) -> Filt A (HP) -> Filt B (LP) (vocal formant)
    ring_mod,       // (Bank A * Bank B) -> Filt A + Filt B parallel
    hard_sync,      // Osc 2 syncs to Osc 1, Osc 4 syncs to Osc 3 -> Dual Filters
    vco_xmod,       // Bank B modulates Bank A pitch (FM) -> Series Filters
    filter_fm,      // Bank A -> Filt A (audio-rate cutoff FM by Bank B) -> Filt B
};

pub const OscParams = struct {
    wave: ChromaWave = .saw,
    oct: f32 = 0.0,
    detune: f32 = 0.0, // Octaves (0.008 ~= 10 cents)
    level: f32 = 0.65,
    pw: f32 = 0.5,
};

pub const EnvParams = struct {
    attack_s: f32 = 0.008,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.60,
    release_s: f32 = 0.35,
};

pub const RhodesChroma = struct {
    // --- Modular Routing & Stereo Spread ---
    topology: ChromaTopology = .dual_parallel,
    mod_depth: f32 = 0.65,       // Depth for Ring-Mod, X-Mod, or Filter-FM depending on topology
    stereo_spread: f32 = 0.65,   // 0.0 = mono sum, 1.0 = Filt A hard Left / Filt B hard Right

    // --- 4x Expanded ARP Oscillators (Bank A: 0..1, Bank B: 2..3) ---
    oscs: [4]OscParams = .{
        .{ .wave = .saw, .oct = 0.0, .detune = -0.008, .level = 0.85, .pw = 0.5 },
        .{ .wave = .pulse, .oct = 0.0, .detune = 0.009, .level = 0.70, .pw = 0.35 },
        .{ .wave = .saw, .oct = -1.0, .detune = -0.005, .level = 0.80, .pw = 0.5 },
        .{ .wave = .triangle, .oct = 1.0, .detune = 0.006, .level = 0.45, .pw = 0.5 },
    },
    env_to_sync_pitch: f32 = 1.8, // Env A -> synced oscillators (Osc 2 & 4) in hard_sync mode

    // --- Dual ARP-Style Resonant Filters (Filter A & Filter B) ---
    filt_a_hz: f32 = 900.0,
    filt_a_res: f32 = 0.35,
    filt_a_env_oct: f32 = 3.2,
    filt_a_key_track: f32 = 0.5,

    filt_b_hz: f32 = 1400.0,
    filt_b_res: f32 = 0.28,
    filt_b_env_oct: f32 = 2.6,
    filt_b_key_track: f32 = 0.5,

    // --- Dual Envelopes (Env A: Filter/Mod, Env B: VCA/Filter B) ---
    env_a: EnvParams = .{ .attack_s = 0.012, .decay_s = 0.55, .sustain = 0.45, .release_s = 0.40 },
    env_b: EnvParams = .{ .attack_s = 0.008, .decay_s = 0.40, .sustain = 0.80, .release_s = 0.50 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    phase: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    bank_b_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Filter A (4-Pole TPT Ladder / 2-Pole HPF) & Filter B (4-Pole TPT Ladder)
    fa_s: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    fb_s: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    hp_ic1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    hp_ic2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Dual ADSR States
    ea_val: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    ea_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    eb_val: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    eb_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    inline fn evalWave(wave: ChromaWave, p: Vec4, dt: Vec4, pw: f32) Vec4 {
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pw_v: Vec4 = @splat(std.math.clamp(pw, 0.05, 0.95));
        return switch (wave) {
            .saw => (two * p - one) - polyBlep(p, dt),
            .triangle => @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one,
            .pulse => blk: {
                const raw = @select(f32, p < pw_v, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - pw_v;
                p_pw -= @floor(p_pw);
                break :blk raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
            },
        };
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: EnvParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e + (zero - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    /// 4-pole ARP-style TPT OTA Ladder Filter.
    inline fn stepLadder4(x: Vec4, fc: Vec4, res: f32, pi_dt: Vec4, st: *[4][rack.SIMD_GROUPS]Vec4, g: usize) Vec4 {
        const one: Vec4 = @splat(1.0);
        const g_tan = @tan(fc * pi_dt);
        const G = g_tan / (one + g_tan);
        const G2 = G * G;
        const G3 = G2 * G;
        const G4 = G2 * G2;
        const k: Vec4 = @splat(std.math.clamp(res, 0.0, 0.97) * 4.0);

        const S = G3 * st[0][g] + G2 * st[1][g] + G * st[2][g] + st[3][g];
        const u = (x - k * rack.fastTanh(S)) / (one + k * G4);

        var sig = u;
        inline for (0..4) |i| {
            const v = (sig - st[i][g]) * G;
            const y = v + st[i][g];
            st[i][g] = y + v;
            sig = y;
        }
        return sig;
    }

    pub fn process(self: *RhodesChroma, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_left.channels = channels;
        self.out_right.channels = channels;

        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const spread = std.math.clamp(self.stereo_spread, 0.0, 1.0);
        const pan_main: Vec4 = @splat(0.5 + 0.5 * spread);
        const pan_cross: Vec4 = @splat(0.5 - 0.5 * spread);

        for (0..groups) |g| {
            // 1. Gate & Dual Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const ea = stepAdsr(&self.ea_val[g], &self.ea_atk[g], gate, rising, self.env_a, ctx.sample_time);
            const eb = stepAdsr(&self.eb_val[g], &self.eb_atk[g], gate, rising, self.env_b, ctx.sample_time);

            // 2. 4x Oscillators (Bank A: 0 & 1, Bank B: 2 & 3)
            const voct = self.in_voct.readVec(g);
            const xmod_v = if (self.topology == .vco_xmod)
                self.bank_b_prev[g] * @as(Vec4, @splat(self.mod_depth * 1.8))
            else
                @as(Vec4, @splat(0.0));

            const sync_pitch = if (self.topology == .hard_sync)
                ea * @as(Vec4, @splat(self.env_to_sync_pitch))
            else
                @as(Vec4, @splat(0.0));

            var osc_out: [4]Vec4 = undefined;
            var wrapped_master: [2]@Vector(4, bool) = undefined;
            var master_overshoot: [2]Vec4 = undefined;
            var master_dt: [2]Vec4 = undefined;

            inline for (0..4) |i| {
                const o = self.oscs[i];
                const is_bank_a = i < 2;
                const is_slave = (i == 1 or i == 3);
                const bank_idx = i / 2;

                var pitch = voct + @as(Vec4, @splat(o.oct + o.detune));
                if (is_bank_a) pitch += xmod_v;
                if (is_slave) pitch += sync_pitch;

                const freq = std.math.clamp(c4 * @exp2(pitch), min_f, max_f);
                const dt = freq * dt_vec;
                const p_raw = self.phase[i][g] + dt;
                var p_next = p_raw - @floor(p_raw);

                if (!is_slave) {
                    wrapped_master[bank_idx] = p_raw >= one;
                    master_overshoot[bank_idx] = p_raw - one;
                    master_dt[bank_idx] = @max(dt, @as(Vec4, @splat(1e-6)));
                } else if (self.topology == .hard_sync) {
                    const ov = master_overshoot[bank_idx] * (dt / master_dt[bank_idx]);
                    p_next = @select(f32, wrapped_master[bank_idx], ov - @floor(ov), p_next);
                }

                self.phase[i][g] = p_next;
                osc_out[i] = evalWave(o.wave, p_next, dt, o.pw) * @as(Vec4, @splat(o.level));
            }

            const bank_a = (osc_out[0] + osc_out[1]) * @as(Vec4, @splat(0.45));
            const bank_b = (osc_out[2] + osc_out[3]) * @as(Vec4, @splat(0.45));
            self.bank_b_prev[g] = bank_b;

            // 3. Filter Cutoff Frequencies
            const cv_cut = self.in_cutoff_cv.readVec(g);
            const fm_cut = if (self.topology == .filter_fm)
                bank_b * @as(Vec4, @splat(self.mod_depth * 3.0))
            else
                @as(Vec4, @splat(0.0));

            const fc_a = std.math.clamp(
                @as(Vec4, @splat(self.filt_a_hz)) * @exp2(ea * @as(Vec4, @splat(self.filt_a_env_oct)) + voct * @as(Vec4, @splat(self.filt_a_key_track)) + cv_cut + fm_cut),
                @as(Vec4, @splat(20.0)),
                max_f,
            );
            const fc_b = std.math.clamp(
                @as(Vec4, @splat(self.filt_b_hz)) * @exp2(eb * @as(Vec4, @splat(self.filt_b_env_oct)) + voct * @as(Vec4, @splat(self.filt_b_key_track)) + cv_cut),
                @as(Vec4, @splat(20.0)),
                max_f,
            );

            // 4. Dynamic Per-Voice Signal Routing
            var out_a: Vec4 = undefined;
            var out_b: Vec4 = undefined;

            switch (self.topology) {
                .dual_parallel, .hard_sync => {
                    out_a = stepLadder4(bank_a, fc_a, self.filt_a_res, pi_dt, &self.fa_s, g);
                    out_b = stepLadder4(bank_b, fc_b, self.filt_b_res, pi_dt, &self.fb_s, g);
                },
                .series_lpf, .vco_xmod => {
                    const sum = (bank_a + bank_b) * @as(Vec4, @splat(0.65));
                    const mid = stepLadder4(sum, fc_a, self.filt_a_res, pi_dt, &self.fa_s, g);
                    const fin = stepLadder4(mid, fc_b, self.filt_b_res, pi_dt, &self.fb_s, g);
                    out_a = fin;
                    out_b = fin;
                },
                .series_hpf_lpf => {
                    const sum = (bank_a + bank_b) * @as(Vec4, @splat(0.65));
                    // Filter A as 12 dB/oct resonant HPF -> Filter B as 24 dB/oct LPF
                    const g_hp = @tan(fc_a * pi_dt);
                    const k_hp: Vec4 = @splat(2.0 * (1.0 - std.math.clamp(self.filt_a_res, 0.0, 0.96)));
                    const a1 = one / (one + g_hp * (g_hp + k_hp));
                    const a2 = g_hp * a1;
                    const a3 = g_hp * a2;
                    const v3 = sum - self.hp_ic2[g];
                    const v1 = a1 * self.hp_ic1[g] + a2 * v3;
                    const v2 = self.hp_ic2[g] + a2 * self.hp_ic1[g] + a3 * v3;
                    self.hp_ic1[g] = rack.fastTanh(two * v1 - self.hp_ic1[g]);
                    self.hp_ic2[g] = two * v2 - self.hp_ic2[g];
                    const hp_out = rack.fastTanh(sum - k_hp * v1 - v2);

                    const fin = stepLadder4(hp_out, fc_b, self.filt_b_res, pi_dt, &self.fb_s, g);
                    out_a = fin;
                    out_b = fin;
                },
                .ring_mod => {
                    const rm_mix: Vec4 = @splat(std.math.clamp(self.mod_depth, 0.0, 1.0));
                    const rm = (bank_a * bank_b) * @as(Vec4, @splat(2.2));
                    const sig_a = bank_a * (one - rm_mix) + rm * rm_mix;
                    const sig_b = bank_b * (one - rm_mix) + rm * rm_mix;
                    out_a = stepLadder4(sig_a, fc_a, self.filt_a_res, pi_dt, &self.fa_s, g);
                    out_b = stepLadder4(sig_b, fc_b, self.filt_b_res, pi_dt, &self.fb_s, g);
                },
                .filter_fm => {
                    const mid = stepLadder4(bank_a, fc_a, self.filt_a_res, pi_dt, &self.fa_s, g);
                    const fin = stepLadder4(mid, fc_b, self.filt_b_res, pi_dt, &self.fb_s, g);
                    out_a = mid;
                    out_b = fin;
                },
            }

            // 5. Stereo Spread & VCA (Env B)
            const left = rack.fastTanh((out_a * pan_main + out_b * pan_cross) * eb * @as(Vec4, @splat(1.2)));
            const right = rack.fastTanh((out_b * pan_main + out_a * pan_cross) * eb * @as(Vec4, @splat(1.2)));

            self.out_left.writeVec(g, left * @as(Vec4, @splat(rack.AUDIO_PEAK)));
            self.out_right.writeVec(g, right * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot Chroma Patches

* **Widescreen Stereo Dual-Filter Brass:** `topology = .dual_parallel`, `stereo_spread = 0.75`, `filt_a_hz = 620`, `filt_b_hz = 1150`, `filt_a_res = 0.35`, `filt_b_res = 0.25`, `env_a.attack_s = 0.035`
* **ARP Vocal Formant Pad:** `topology = .series_hpf_lpf`, `filt_a_hz = 180`, `filt_a_res = 0.62`, `filt_b_hz = 1600`, `filt_b_res = 0.45`, `env_b.attack_s = 0.35`, `env_b.release_s = 1.1`
* **Metallic Audio-Rate Filter-FM Clang:** `topology = .filter_fm`, `mod_depth = 0.85`, `oscs[2].oct = 0.585` (fifth), `filt_a_hz = 750`, `filt_a_res = 0.72`, `filt_b_hz = 2800`

The **Elka Synthex** (1981) stood out from every other Italian and American polysynth because it paired **ultra-stable crystal-clocked DCOs** (with ring modulation and cross-mod) with a **CEM3320 multimode filter** configured via pole-mixing—giving it 5 distinct filter slopes (**24 dB LP, 12 dB LP, 12 dB BP, 6 dB BP, and 12 dB HP**) from a single 4-pole Curtis chip.

This expanded **16-voice SIMD** implementation (`elka_synthex.zig`) doubles the original 2-DCO architecture to **4 DCOs** (Bank A: DCO 1+2, Bank B: DCO 3+4), adds **cross-mod**, **ring-mod**, and **dual LFOs**, and models all 5 CEM3320 multimode filter taps using exact pole-mixing. It plugs directly into `rack.zig` with zero heap allocation.

---

### Expanded Elka Synthex 4-DCO Polysynth (`elka_synthex.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const SynthexWave = enum {
    saw,
    triangle,
    pulse,
};

/// Exact 5-mode CEM3320 pole-mixing filter configurations from the Elka Synthex.
pub const Cem3320Mode = enum {
    lp24, // 24 dB/oct Lowpass (y3)
    lp12, // 12 dB/oct Lowpass (y1)
    bp12, // 12 dB/oct Bandpass (y1 - 2*y2 + y3)
    bp6,  //  6 dB/oct Bandpass (y0 - y1)
    hp12, // 12 dB/oct Highpass (u - 2*y0 + y1)
};

pub const SynthexDcoParams = struct {
    wave: SynthexWave = .saw,
    oct: f32 = 0.0,    // Octaves (-2 .. +2)
    detune: f32 = 0.0, // Fine detune in octaves (0.008 ~= 10 cents)
    level: f32 = 0.7,  // Mix level (0.0 .. 1.0)
    pw: f32 = 0.5,     // Base pulse width (0.06 .. 0.94)
};

pub const SynthexEnvParams = struct {
    attack_s: f32 = 0.008,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.60,
    release_s: f32 = 0.35,
};

pub const ElkaSynthex = struct {
    // --- 4x Expanded Crystal-Clocked DCOs (Bank A: 0..1, Bank B: 2..3) ---
    dcos: [4]SynthexDcoParams = .{
        .{ .wave = .saw, .oct = 0.0, .detune = -0.006, .level = 0.85, .pw = 0.5 },
        .{ .wave = .pulse, .oct = 0.0, .detune = 0.007, .level = 0.75, .pw = 0.30 },
        .{ .wave = .saw, .oct = -1.0, .detune = -0.004, .level = 0.65, .pw = 0.5 },
        .{ .wave = .triangle, .oct = 1.0, .detune = 0.005, .level = 0.40, .pw = 0.5 },
    },

    // --- Synthex Cross-Mod, Ring-Mod & Noise ---
    ring_mod_mix: f32 = 0.0,  // 0.0 = clean DCOs, 1.0 = Bank A * Bank B ring mod
    xmod_pitch: f32 = 0.0,    // Bank B -> Bank A exponential pitch cross-mod (octaves)
    xmod_pw: f32 = 0.0,       // Bank B -> Bank A pulse-width cross-mod (Laser Harp grit)
    noise_level: f32 = 0.0,   // White noise into CEM3320

    // --- CEM3320 Multimode Filter (5 Slopes) ---
    filter_mode: Cem3320Mode = .lp24,
    cutoff_hz: f32 = 820.0,
    resonance: f32 = 0.32,    // 0.0 .. 0.97
    env_to_cutoff: f32 = 3.4, // Filter envelope depth (octaves)
    key_track: f32 = 0.5,     // 1V/oct keyboard tracking

    // --- Dual LFOs (Pitch/PWM & Filter) ---
    lfo1_hz: f32 = 5.4,
    lfo1_to_pitch: f32 = 0.005,
    lfo1_to_pwm: f32 = 0.25,

    lfo2_hz: f32 = 0.55,
    lfo2_to_cutoff: f32 = 0.35,

    // --- Envelopes ---
    filter_env: SynthexEnvParams = .{ .attack_s = 0.010, .decay_s = 0.50, .sustain = 0.45, .release_s = 0.40 },
    amp_env: SynthexEnvParams = .{ .attack_s = 0.006, .decay_s = 0.35, .sustain = 0.80, .release_s = 0.45 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    phase: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    bank_b_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // CEM3320 4-Pole TPT Ladder States
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Dual ADSR States
    f_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    f_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    lfo1_phase: f32 = 0.0,
    lfo2_phase: f32 = 0.0,
    rng_state: u32 = 0xE1CA_1981,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_audio: rack.PolyPort = .{},

    inline fn nextNoise(self: *ElkaSynthex) f32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        return (@as(f32, @floatFromInt(x)) * (2.0 / 4294967295.0)) - 1.0;
    }

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    inline fn evalWave(wave: SynthexWave, p: Vec4, dt: Vec4, pw_vec: Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        return switch (wave) {
            .saw => (two * p - one) - polyBlep(p, dt),
            .triangle => @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one,
            .pulse => blk: {
                const raw = @select(f32, p < pw_vec, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - pw_vec;
                p_pw -= @floor(p_pw);
                break :blk raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
            },
        };
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: SynthexEnvParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e + (zero - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    pub fn process(self: *ElkaSynthex, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        // 1. Step Dual LFOs
        self.lfo1_phase += self.lfo1_hz * ctx.sample_time;
        if (self.lfo1_phase >= 1.0) self.lfo1_phase -= 1.0;
        const lfo1_val: Vec4 = @splat(@sin(self.lfo1_phase * std.math.tau));

        self.lfo2_phase += self.lfo2_hz * ctx.sample_time;
        if (self.lfo2_phase >= 1.0) self.lfo2_phase -= 1.0;
        const lfo2_val: Vec4 = @splat(4.0 * @abs(self.lfo2_phase - 0.5) - 1.0);

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const k: Vec4 = @splat(std.math.clamp(self.resonance, 0.0, 0.97) * 4.0);
        const rm_mix: Vec4 = @splat(std.math.clamp(self.ring_mod_mix, 0.0, 1.0));

        for (0..groups) |g| {
            // 2. Gate & Dual Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const fe = stepAdsr(&self.f_env[g], &self.f_atk[g], gate, rising, self.filter_env, ctx.sample_time);
            const ae = stepAdsr(&self.a_env[g], &self.a_atk[g], gate, rising, self.amp_env, ctx.sample_time);

            // 3. 4x Crystal-Clocked DCOs (Bank A: 0..1, Bank B: 2..3)
            const voct = self.in_voct.readVec(g);
            const pitch_lfo = lfo1_val * @as(Vec4, @splat(self.lfo1_to_pitch));
            const b_prev = self.bank_b_prev[g];

            var bank_a: Vec4 = zero;
            var bank_b: Vec4 = zero;

            inline for (0..4) |i| {
                const d = self.dcos[i];
                if (d.level > 0.001) {
                    const is_bank_a = i < 2;
                    var pitch = voct + @as(Vec4, @splat(d.oct + d.detune)) + pitch_lfo;
                    if (is_bank_a) {
                        pitch += b_prev * @as(Vec4, @splat(self.xmod_pitch));
                    }

                    const freq = std.math.clamp(c4 * @exp2(pitch), min_f, max_f);
                    const dt = freq * dt_vec;
                    var p = self.phase[i][g] + dt;
                    p -= @floor(p);
                    self.phase[i][g] = p;

                    var pw_v = @as(Vec4, @splat(d.pw)) + lfo1_val * @as(Vec4, @splat(self.lfo1_to_pwm));
                    if (is_bank_a) {
                        pw_v += b_prev * @as(Vec4, @splat(self.xmod_pw * 0.4));
                    }
                    pw_v = std.math.clamp(pw_v, @as(Vec4, @splat(0.06)), @as(Vec4, @splat(0.94)));

                    const sig = evalWave(d.wave, p, dt, pw_v) * @as(Vec4, @splat(d.level));
                    if (is_bank_a) {
                        bank_a += sig;
                    } else {
                        bank_b += sig;
                    }
                }
            }

            bank_a *= @as(Vec4, @splat(0.5));
            bank_b *= @as(Vec4, @splat(0.5));
            self.bank_b_prev[g] = bank_b;

            // Optional Ring Modulator (Bank A * Bank B) + White Noise
            const clean_sum = (bank_a + bank_b) * @as(Vec4, @splat(0.65));
            const ring_sig = (bank_a * bank_b) * @as(Vec4, @splat(1.85));
            const noise_v: Vec4 = if (self.noise_level > 0.001) @splat(self.nextNoise() * self.noise_level) else zero;
            const pre_filt = clean_sum * (one - rm_mix) + ring_sig * rm_mix + noise_v;

            // 4. CEM3320 4-Pole TPT Core with Exact 5-Mode Pole-Mixing
            const cut_oct = fe * @as(Vec4, @splat(self.env_to_cutoff)) +
                lfo2_val * @as(Vec4, @splat(self.lfo2_to_cutoff)) +
                voct * @as(Vec4, @splat(self.key_track)) +
                self.in_cutoff_cv.readVec(g);

            const fc = std.math.clamp(@as(Vec4, @splat(self.cutoff_hz)) * @exp2(cut_oct), @as(Vec4, @splat(20.0)), max_f);
            const g_tan = @tan(fc * pi_dt);
            const G = g_tan / (one + g_tan);
            const G2 = G * G;
            const G3 = G2 * G;
            const G4 = G2 * G2;

            const S = G3 * self.s0[g] + G2 * self.s1[g] + G * self.s2[g] + self.s3[g];
            const u = (pre_filt - k * rack.fastTanh(S)) / (one + k * G4);

            const v0 = (u - self.s0[g]) * G;
            const y0 = v0 + self.s0[g];
            self.s0[g] = y0 + v0;

            const v1 = (y0 - self.s1[g]) * G;
            const y1 = v1 + self.s1[g];
            self.s1[g] = y1 + v1;

            const v2 = (y1 - self.s2[g]) * G;
            const y2 = v2 + self.s2[g];
            self.s2[g] = y2 + v2;

            const v3 = (y2 - self.s3[g]) * G;
            const y3 = v3 + self.s3[g];
            self.s3[g] = y3 + v3;

            // Pole-mixing tap selection (all 5 Synthex filter modes)
            const filt_out: Vec4 = switch (self.filter_mode) {
                .lp24 => y3,
                .lp12 => y1,
                .bp12 => (y1 - two * y2 + y3) * @as(Vec4, @splat(2.4)),
                .bp6 => (y0 - y1) * @as(Vec4, @splat(1.8)),
                .hp12 => u - two * y0 + y1,
            };

            // 5. VCA & Output Stage (±5V)
            const out = rack.fastTanh(filt_out * ae * @as(Vec4, @splat(1.2)));
            self.out_audio.writeVec(g, out * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Iconic Synthex Presets

* **Jean-Michel Jarre "Laser Harp":** `dcos[0].wave = .pulse`, `dcos[0].pw = 0.25`, `dcos[2].wave = .saw`, `xmod_pw = 0.85`, `ring_mod_mix = 0.25`, `filter_mode = .bp12`, `cutoff_hz = 1200`, `resonance = 0.62`, `env_to_cutoff = 2.8`, `filter_env = { .attack_s = 0.004, .decay_s = 0.35, .sustain = 0.2, .release_s = 0.45 }`
* **Widescreen Italian 12 dB Strings:** `filter_mode = .lp12`, `cutoff_hz = 1400`, `resonance = 0.20`, `lfo1_to_pwm = 0.32`, `amp_env = { .attack_s = 0.45, .decay_s = 0.8, .sustain = 0.85, .release_s = 1.2 }` (patch into `BbdChorus` for the full Synthex stereo chorus).
* **Metallic Ring-Mod Bell:** `ring_mod_mix = 0.90`, `dcos[2].oct = 0.585` (fifth), `filter_mode = .hp12`, `cutoff_hz = 650`, `resonance = 0.48`, `amp_env = { .attack_s = 0.004, .decay_s = 0.55, .sustain = 0.0, .release_s = 0.7 }`

A **lock-free 16-voice MIDI-to-CV polyphonic voice allocator** bridges your MIDI/UI thread and your real-time `rack.zig` audio thread with zero mutexes and zero heap allocations.

Key architectural details in `midi_allocator.zig`:

* **Lock-Free SPSC Ring Buffer:** Uses `std.atomic.Value(usize)` with `.acquire`/`.release` memory ordering and 64-byte cache-line separation between `head` and `tail` to prevent false sharing.
* **Smart Voice Stealing:** Prioritizes stealing already-released voices first (oldest release), then falls back to the configured policy (`oldest`, `lowest`, or `highest`) when all 16 voices are held.
* **Variable Unison & Stereo Spread:** Allocates `unison_count` (`1..16`) voices per note with symmetric detune spread (`unison_detune_cents`) and outputs a per-voice stereo pan CV (`out_pan`) for instant widescreen pads.
* **SIMD Polyphonic Portamento:** Smooths all 16 voice 1V/oct channels in parallel using `@Vector(4, f32)`, supporting both constant-time glide and legato-only portamento.

---

### Lock-Free 16-Voice MIDI-to-CV Allocator (`midi_allocator.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const StealPolicy = enum {
    oldest,       // Steal the oldest active voice (classic Roland/Sequential)
    lowest_note,  // Steal the lowest held pitch
    highest_note, // Steal the highest held pitch
};

pub const MidiEvent = union(enum) {
    note_on: struct { note: u7, velocity: u7 },
    note_off: struct { note: u7 },
    poly_aftertouch: struct { note: u7, pressure: u7 },
    channel_aftertouch: u7,
    pitch_bend: i14, // -8192 .. +8191
    sustain_pedal: bool,
    all_notes_off: void,
};

/// Zero-allocation, cache-line-padded SPSC ring buffer for MIDI -> Audio thread.
pub fn SpscQueue(comptime T: type, comptime CAPACITY: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(CAPACITY));
    const MASK = CAPACITY - 1;

    return struct {
        const Self = @This();

        buf: [CAPACITY]T = undefined,
        head: std.atomic.Value(usize) align(64) = std.atomic.Value(usize).init(0),
        tail: std.atomic.Value(usize) align(64) = std.atomic.Value(usize).init(0),

        /// Producer thread (MIDI / UI): returns false if queue is full.
        pub fn push(self: *Self, item: T) bool {
            const h = self.head.load(.monotonic);
            const next = (h +% 1) & MASK;
            if (next == self.tail.load(.acquire)) return false;
            self.buf[h] = item;
            self.head.store(next, .release);
            return true;
        }

        /// Consumer thread (Audio): returns null if queue is empty.
        pub fn pop(self: *Self) ?T {
            const t = self.tail.load(.monotonic);
            if (t == self.head.load(.acquire)) return null;
            const item = self.buf[t];
            self.tail.store((t +% 1) & MASK, .release);
            return item;
        }
    };
}

const VoiceSlot = struct {
    note: u7 = 60,
    gate: bool = false,
    sustained: bool = false,     // Held by CC64 sustain pedal after key release
    age: u64 = 0,                // Monotonic timestamp for voice stealing
    unison_detune_oct: f32 = 0.0,
    unison_pan: f32 = 0.0,       // -1.0 (L) .. +1.0 (R)
    target_voct: f32 = 0.0,
    velocity_v: f32 = 0.0,       // 0.0 .. 10.0V
    aftertouch_v: f32 = 0.0,     // 0.0 .. 10.0V
    retrig_timer: f32 = 0.0,     // 1 ms retrigger pulse on stolen/re-triggered voice
};

pub const MidiVoiceAllocator = struct {
    pub const MAX_VOICES: usize = 16;

    // --- Allocator Parameters ---
    polyphony: u5 = 16,             // Active voice limit (1 .. 16)
    steal_policy: StealPolicy = .oldest,
    unison_count: u5 = 1,           // Voices stacked per note (1 .. 16)
    unison_detune_cents: f32 = 14.0,// Total detune spread across unison voices (cents)
    unison_stereo_spread: f32 = 0.8,// Pan spread across unison voices (0.0 .. 1.0)
    glide_time_s: f32 = 0.0,        // Polyphonic portamento time (0.0 = instant)
    legato_glide: bool = false,     // True = only glide when another key is already held
    pitch_bend_semitones: f32 = 2.0,// Pitch wheel range (± semitones)

    // --- Lock-Free MIDI Input Queue ---
    queue: SpscQueue(MidiEvent, 256) = .{},

    // --- Internal State ---
    voices: [MAX_VOICES]VoiceSlot = .{.{}} ** MAX_VOICES,
    clock_tick: u64 = 0,
    sustain_down: bool = false,
    pitch_bend_oct: f32 = 0.0,
    channel_at_v: f32 = 0.0,
    active_keys: u8 = 0,

    // SIMD smoothed 1V/oct state for polyphonic portamento (64-byte aligned)
    cur_voct: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Polyphonic Output Ports (16-channel SIMD) ---
    out_voct: rack.PolyPort = .{},       // 1V/oct (C4 / MIDI 60 = 0.0V)
    out_gate: rack.PolyPort = .{},       // 10.0V high, 0.0V low
    out_velocity: rack.PolyPort = .{},   // 0.0 .. 10.0V
    out_aftertouch: rack.PolyPort = .{}, // 0.0 .. 10.0V (Poly-AT + Channel-AT)
    out_retrig: rack.PolyPort = .{},     // 10.0V 1ms pulse on voice steal/retrigger
    out_pan: rack.PolyPort = .{},        // -5.0V (L) .. +5.0V (R) unison pan CV

    /// Call from MIDI / UI thread (lock-free).
    pub fn pushEvent(self: *MidiVoiceAllocator, ev: MidiEvent) bool {
        return self.queue.push(ev);
    }

    inline fn midiNoteToVoct(note: u7) f32 {
        return (@as(f32, @floatFromInt(note)) - 60.0) / 12.0;
    }

    fn findVoiceToAllocate(self: *const MidiVoiceAllocator, max_v: usize, target_note: u7, allow_same_note: bool) usize {
        // 1. Reuse a voice already playing this exact note (prevents double-stacking on fast retrigger)
        if (allow_same_note) {
            for (0..max_v) |i| {
                if (self.voices[i].note == target_note and !self.voices[i].gate) return i;
            }
        }

        // 2. Prefer oldest released (inactive) voice
        var best_idx: ?usize = null;
        var oldest_age: u64 = std.math.maxInt(u64);
        for (0..max_v) |i| {
            if (!self.voices[i].gate and !self.voices[i].sustained) {
                if (self.voices[i].age < oldest_age) {
                    oldest_age = self.voices[i].age;
                    best_idx = i;
                }
            }
        }
        if (best_idx) |idx| return idx;

        // 3. All voices active -> apply configured StealPolicy
        var steal_idx: usize = 0;
        switch (self.steal_policy) {
            .oldest => {
                var min_age: u64 = std.math.maxInt(u64);
                for (0..max_v) |i| {
                    if (self.voices[i].age < min_age) {
                        min_age = self.voices[i].age;
                        steal_idx = i;
                    }
                }
            },
            .lowest_note => {
                var min_note: u7 = 127;
                for (0..max_v) |i| {
                    if (self.voices[i].note < min_note) {
                        min_note = self.voices[i].note;
                        steal_idx = i;
                    }
                }
            },
            .highest_note => {
                var max_note: u7 = 0;
                for (0..max_v) |i| {
                    if (self.voices[i].note > max_note) {
                        max_note = self.voices[i].note;
                        steal_idx = i;
                    }
                }
            },
        }
        return steal_idx;
    }

    fn handleNoteOn(self: *MidiVoiceAllocator, note: u7, velocity: u7) void {
        if (velocity == 0) {
            self.handleNoteOff(note);
            return;
        }

        const max_v: usize = std.math.clamp(self.polyphony, 1, MAX_VOICES);
        const u_count: usize = std.math.clamp(self.unison_count, 1, max_v);
        const base_voct = midiNoteToVoct(note);
        const vel_v = (@as(f32, @floatFromInt(velocity)) / 127.0) * 10.0;
        const should_glide = self.glide_time_s > 0.0005 and (!self.legato_glide or self.active_keys > 0);

        self.active_keys +|= 1;

        for (0..u_count) |u| {
            const idx = self.findVoiceToAllocate(max_v, note, u_count == 1);
            self.clock_tick +%= 1;

            // Symmetric unison detune & stereo pan spread in [-1.0, +1.0]
            const norm_pos: f32 = if (u_count > 1)
                (@as(f32, @floatFromInt(u)) / @as(f32, @floatFromInt(u_count - 1))) * 2.0 - 1.0
            else
                0.0;

            const detune_oct = (norm_pos * (self.unison_detune_cents * 0.5)) / 1200.0;
            const pan = norm_pos * std.math.clamp(self.unison_stereo_spread, 0.0, 1.0);

            var v = &self.voices[idx];
            v.note = note;
            v.gate = true;
            v.sustained = false;
            v.age = self.clock_tick;
            v.unison_detune_oct = detune_oct;
            v.unison_pan = pan;
            v.target_voct = base_voct + detune_oct;
            v.velocity_v = vel_v;
            v.aftertouch_v = self.channel_at_v;
            v.retrig_timer = 0.001; // 1 ms retrigger pulse

            // Snap pitch immediately if portamento is off or legato condition not met
            if (!should_glide) {
                self.cur_voct[idx / 4][idx % 4] = v.target_voct;
            }
        }
    }

    fn handleNoteOff(self: *MidiVoiceAllocator, note: u7) void {
        self.active_keys -|= 1;
        const max_v: usize = std.math.clamp(self.polyphony, 1, MAX_VOICES);
        for (0..max_v) |i| {
            if (self.voices[i].note == note and self.voices[i].gate) {
                if (self.sustain_down) {
                    self.voices[i].sustained = true;
                } else {
                    self.voices[i].gate = false;
                }
            }
        }
    }

    fn handleSustain(self: *MidiVoiceAllocator, down: bool) void {
        self.sustain_down = down;
        if (!down) {
            const max_v: usize = std.math.clamp(self.polyphony, 1, MAX_VOICES);
            for (0..max_v) |i| {
                if (self.voices[i].sustained) {
                    self.voices[i].sustained = false;
                    self.voices[i].gate = false;
                }
            }
        }
    }

    /// Audio-thread sample tick: drains lock-free MIDI queue and writes 16-channel SIMD CVs.
    pub fn process(self: *MidiVoiceAllocator, ctx: rack.ProcessContext) void {
        // 1. Drain all pending MIDI events lock-free
        while (self.queue.pop()) |ev| {
            switch (ev) {
                .note_on => |e| self.handleNoteOn(e.note, e.velocity),
                .note_off => |e| self.handleNoteOff(e.note),
                .poly_aftertouch => |e| {
                    const v = (@as(f32, @floatFromInt(e.pressure)) / 127.0) * 10.0;
                    for (&self.voices) |*slot| {
                        if (slot.note == e.note and slot.gate) slot.aftertouch_v = v;
                    }
                },
                .channel_aftertouch => |p| {
                    self.channel_at_v = (@as(f32, @floatFromInt(p)) / 127.0) * 10.0;
                    for (&self.voices) |*slot| {
                        if (slot.gate) slot.aftertouch_v = @max(slot.aftertouch_v, self.channel_at_v);
                    }
                },
                .pitch_bend => |pb| {
                    const norm = @as(f32, @floatFromInt(pb)) / 8192.0;
                    self.pitch_bend_oct = (norm * self.pitch_bend_semitones) / 12.0;
                },
                .sustain_pedal => |down| self.handleSustain(down),
                .all_notes_off => {
                    self.active_keys = 0;
                    self.sustain_down = false;
                    for (&self.voices) |*slot| {
                        slot.gate = false;
                        slot.sustained = false;
                    }
                },
            }
        }

        // 2. Configure PolyPort channel counts
        const ch: u8 = std.math.clamp(self.polyphony, 1, MAX_VOICES);
        const groups = (@as(usize, ch) + 3) / 4;
        self.out_voct.channels = ch;
        self.out_gate.channels = ch;
        self.out_velocity.channels = ch;
        self.out_aftertouch.channels = ch;
        self.out_retrig.channels = ch;
        self.out_pan.channels = ch;

        // 3. SIMD Polyphonic Portamento & CV Output Pack
        const glide_alpha: Vec4 = if (self.glide_time_s > 0.0005)
            @splat(1.0 - @exp(-ctx.sample_time / (self.glide_time_s * 0.35)))
        else
            @splat(1.0);
        const pb_vec: Vec4 = @splat(self.pitch_bend_oct);

        for (0..groups) |g| {
            var target_v: Vec4 = @splat(0.0);
            var gate_v: Vec4 = @splat(0.0);
            var vel_v: Vec4 = @splat(0.0);
            var at_v: Vec4 = @splat(0.0);
            var retrig_v: Vec4 = @splat(0.0);
            var pan_v: Vec4 = @splat(0.0);

            inline for (0..4) |lane| {
                const idx = g * 4 + lane;
                var slot = &self.voices[idx];

                target_v[lane] = slot.target_voct;
                gate_v[lane] = if (slot.gate) 10.0 else 0.0;
                vel_v[lane] = slot.velocity_v;
                at_v[lane] = slot.aftertouch_v;
                pan_v[lane] = slot.unison_pan * rack.AUDIO_PEAK;

                if (slot.retrig_timer > 0.0) {
                    retrig_v[lane] = 10.0;
                    slot.retrig_timer = @max(0.0, slot.retrig_timer - ctx.sample_time);
                }
            }

            // Smooth all 4 voices in parallel
            const smoothed = self.cur_voct[g] + (target_v - self.cur_voct[g]) * glide_alpha;
            self.cur_voct[g] = smoothed;

            self.out_voct.writeVec(g, smoothed + pb_vec);
            self.out_gate.writeVec(g, gate_v);
            self.out_velocity.writeVec(g, vel_v);
            self.out_aftertouch.writeVec(g, at_v);
            self.out_retrig.writeVec(g, retrig_v);
            self.out_pan.writeVec(g, pan_v);
        }
    }
};

```

---

### Patching into Your Polysynths

* **4-Voice Unison Jupiter-8 / Sequential Lead:** Set `polyphony = 16`, `unison_count = 4`, `unison_detune_cents = 18.0`, `glide_time_s = 0.06`, `legato_glide = true`. Patch `out_voct` $\to$ `in_voct` and `out_gate` $\to$ `in_gate`.
* **Expressive CS-80 Poly-AT:** Patch `out_aftertouch` $\to$ `Cs80Voice.in_aftertouch` and `out_voct` / `out_gate` normally—each of the 16 SIMD lanes receives independent per-note pressure.

The **Crumar GDS** (1980) and **DKI Synergy** (1982)—based on Hal Alles’s Bell Labs digital synthesizer architecture—combined **additive harmonic synthesis** with **digital phase modulation (PM)** years before the Yamaha DX7. Their unmistakable *Tron*-era sheen comes from three hardware traits:

1. **Additive + PM Hybrid Banks:** Each voice stacks multiple harmonic partials whose phases can modulate one another—producing bell-like, glassy, and choral timbres that pure sine FM or subtractive synths can't easily replicate.
2. **Multi-Stage Breakpoint Envelopes:** Instead of a fixed ADSR, the GDS/Synergy used multi-segment rate/level envelopes per oscillator bank, allowing harmonic partials to swell, dip, and crossfade dynamically over the life of a held note.
3. **12-Bit Fixed-Point Grit:** Early 1980s digital hardware used 12-bit table lookups and a 12-bit DAC (~32 kHz internal sample clock), introducing subtle metallic shimmer and quantization crunch on quiet decay tails.

Below is an expanded **16-voice SIMD** Zig implementation (`crumar_gds.zig`) with **4 harmonic/PM banks**, **5-stage rate/level envelopes per bank**, and **12-bit fixed-point DAC + clock grit**. It plugs directly into `rack.zig` with zero heap allocation.

---

### Expanded Crumar GDS / Synergy Additive + PM Polysynth (`crumar_gds.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const GdsTopology = enum {
    additive_4bank, // Bank 0 + Bank 1 + Bank 2 + Bank 3 (pure additive)
    dual_pm_pair,   // (Bank 0 -> Bank 1) + (Bank 2 -> Bank 3) (Synergy hybrid)
    cascade_pm,     // Bank 0 -> Bank 1 -> Bank 2 -> Bank 3 (deep Tron bells/brass)
    mod_to_three,   // Bank 0 -> (Bank 1 + Bank 2 + Bank 3) (1 modulator, 3 harmonic carriers)
};

/// 5-stage GDS/Synergy-style multi-breakpoint envelope (levels in 0..1, times in seconds).
/// Stage 0: 0 -> L0 (Attack) | Stage 1: L0 -> L1 | Stage 2: L1 -> L2 | Stage 3: L2 -> L3 (Sustain) | Release: cur -> 0
pub const MultiStageEnv = struct {
    levels: [4]f32 = .{ 1.0, 0.7, 0.85, 0.55 }, // L0, L1, L2, L3 (sustain)
    times_s: [4]f32 = .{ 0.02, 0.18, 0.35, 0.45 }, // T0, T1, T2, T3
    release_s: f32 = 0.60,
};

/// One harmonic bank: fundamental ratio + 4 additive partial weights (1x, 2x, 3x, 4x of bank ratio).
pub const HarmonicBankParams = struct {
    ratio: f32 = 1.0,                     // Base harmonic ratio (e.g. 1.0, 2.0, 3.0, 1.414)
    detune_oct: f32 = 0.0,                // Fine detune in octaves (0.004 ~= 5 cents)
    partials: [4]f32 = .{ 1.0, 0.0, 0.0, 0.0 }, // Additive partial weights [1st, 2nd, 3rd, 4th]
    level: f32 = 0.75,                    // Bank output / modulation level (0.0 .. 1.0)
    pm_index: f32 = 0.6,                  // Phase modulation depth when acting as modulator
    env: MultiStageEnv = .{},
};

pub const CrumarGds = struct {
    // --- Comptime 12-Bit Fixed-Point Sine Table (1024 entries, quantized to [-2047, 2047]) ---
    const TABLE_SIZE: usize = 1024;
    const SINE_12BIT: [TABLE_SIZE]f32 = blk: {
        @setEvalBranchQuota(20000);
        var tbl: [TABLE_SIZE]f32 = undefined;
        for (0..TABLE_SIZE) |i| {
            const ph = (@as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(TABLE_SIZE))) * std.math.tau;
            const q12 = @round(@sin(ph) * 2047.0) / 2047.0;
            tbl[i] = @floatCast(q12);
        }
        break :blk tbl;
    };

    // --- Global Parameters ---
    topology: GdsTopology = .dual_pm_pair,
    dac_bits: f32 = 12.0,         // Fixed-point DAC bit depth (8.0 .. 16.0; 12.0 = authentic GDS)
    clock_grit_hz: f32 = 32000.0, // Internal digital sample clock (0.0 = bypass, 32 kHz = Synergy)
    brightness_cv_amt: f32 = 1.0, // Scales PM index & upper partials via in_mod_cv

    // --- 4x Expanded Additive + PM Harmonic Banks ---
    banks: [4]HarmonicBankParams = .{
        // Bank 0: Fundamental + warm 2nd/3rd harmonics (Modulator in dual_pm_pair)
        .{
            .ratio = 1.0,
            .detune_oct = -0.003,
            .partials = .{ 1.0, 0.35, 0.15, 0.05 },
            .level = 0.85,
            .pm_index = 1.2,
            .env = .{ .levels = .{ 1.0, 0.65, 0.80, 0.45 }, .times_s = .{ 0.015, 0.20, 0.40, 0.50 }, .release_s = 0.55 },
        },
        // Bank 1: Main carrier body
        .{
            .ratio = 1.0,
            .detune_oct = 0.003,
            .partials = .{ 1.0, 0.25, 0.0, 0.0 },
            .level = 0.90,
            .pm_index = 0.8,
            .env = .{ .levels = .{ 1.0, 0.85, 0.75, 0.70 }, .times_s = .{ 0.012, 0.15, 0.30, 0.40 }, .release_s = 0.70 },
        },
        // Bank 2: Upper glassy bell harmonics (Modulator 2)
        .{
            .ratio = 3.0,
            .detune_oct = 0.005,
            .partials = .{ 0.8, 0.4, 0.2, 0.1 },
            .level = 0.55,
            .pm_index = 1.6,
            .env = .{ .levels = .{ 1.0, 0.45, 0.60, 0.20 }, .times_s = .{ 0.008, 0.12, 0.28, 0.35 }, .release_s = 0.45 },
        },
        // Bank 3: Shimmering choir/bell carrier
        .{
            .ratio = 2.0,
            .detune_oct = -0.004,
            .partials = .{ 1.0, 0.5, 0.25, 0.12 },
            .level = 0.65,
            .pm_index = 0.5,
            .env = .{ .levels = .{ 0.9, 1.0, 0.65, 0.55 }, .times_s = .{ 0.06, 0.25, 0.45, 0.55 }, .release_s = 0.85 },
        },
    },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    phase: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,

    // Multi-stage envelope state per bank & SIMD group
    env_val: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    env_stage: [4][rack.SIMD_GROUPS]@Vector(4, u8) = .{.{@splat(4)} ** rack.SIMD_GROUPS} ** 4, // 0..3 = active, 4 = release
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // Digital clock S&H state for 32 kHz Synergy grit
    clk_acc: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    clk_hold: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{}, // 0..10V
    in_mod_cv: rack.PolyPort = .{},   // ±5V brightness / PM index CV
    out_audio: rack.PolyPort = .{},

    /// Fast 12-bit table lookup (no interpolation = authentic early-80s digital shimmer).
    inline fn lookup12Bit(phase_vec: Vec4) Vec4 {
        var out: Vec4 = undefined;
        inline for (0..4) |lane| {
            const p = phase_vec[lane] - @floor(phase_vec[lane]);
            const idx: usize = @intFromFloat(p * @as(f32, @floatFromInt(TABLE_SIZE)));
            out[lane] = SINE_12BIT[idx & (TABLE_SIZE - 1)];
        }
        return out;
    }

    /// Evaluates one additive harmonic bank (4 partials) with optional phase modulation.
    inline fn evalBank(base_phase: Vec4, pm: Vec4, p: HarmonicBankParams) Vec4 {
        const ph = base_phase + pm;
        var sum: Vec4 = @splat(0.0);
        if (p.partials[0] > 0.001) sum += lookup12Bit(ph) * @as(Vec4, @splat(p.partials[0]));
        if (p.partials[1] > 0.001) sum += lookup12Bit(ph * @as(Vec4, @splat(2.0))) * @as(Vec4, @splat(p.partials[1]));
        if (p.partials[2] > 0.001) sum += lookup12Bit(ph * @as(Vec4, @splat(3.0))) * @as(Vec4, @splat(p.partials[2]));
        if (p.partials[3] > 0.001) sum += lookup12Bit(ph * @as(Vec4, @splat(4.0))) * @as(Vec4, @splat(p.partials[3]));
        return sum * @as(Vec4, @splat(0.5 * p.level));
    }

    /// Steps the 5-stage multi-breakpoint envelope for 4 SIMD lanes.
    inline fn stepMultiEnv(
        val: *Vec4,
        stage: *@Vector(4, u8),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: MultiStageEnv,
        dt: f32,
    ) Vec4 {
        var v = val.*;
        var st = stage.*;

        inline for (0..4) |lane| {
            if (rising[lane]) {
                st[lane] = 0;
            } else if (!gate[lane]) {
                st[lane] = 4; // Release
            }

            const s = st[lane];
            if (s < 4) {
                const target = std.math.clamp(p.levels[s], 0.0, 1.0);
                const t_s = @max(0.002, p.times_s[s]);
                const step = dt / t_s;
                const diff = target - v[lane];
                if (@abs(diff) <= step) {
                    v[lane] = target;
                    if (s < 3) st[lane] = s + 1; // Advance to next breakpoint (hold at stage 3)
                } else {
                    v[lane] += std.math.copysign(step, diff);
                }
            } else {
                const rel_c = 1.0 - @exp(-dt / @max(0.003, p.release_s * 0.35));
                v[lane] *= (1.0 - rel_c);
            }
        }

        val.* = v;
        stage.* = st;
        return v;
    }

    pub fn process(self: *CrumarGds, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const q_steps: Vec4 = @splat(@exp2(std.math.clamp(self.dac_bits, 6.0, 16.0) - 1.0));
        const inv_q_steps: Vec4 = one / q_steps;
        const use_clk = self.clock_grit_hz > 1000.0 and self.clock_grit_hz < ctx.sample_rate;
        const clk_inc: Vec4 = @splat(self.clock_grit_hz * ctx.sample_time);

        for (0..groups) |g| {
            // 1. Gate, Velocity & Brightness CV
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const vel = if (self.in_velocity.isConnected())
                std.math.clamp(self.in_velocity.readVec(g) * @as(Vec4, @splat(0.1)), zero, one)
            else
                @as(Vec4, @splat(0.85));

            const mod_scale = @max(
                zero,
                one + self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.15 * self.brightness_cv_amt)),
            );

            // 2. Advance 4 Bank Phases & Multi-Stage Envelopes
            const voct = self.in_voct.readVec(g);
            var e: [4]Vec4 = undefined;

            inline for (0..4) |b| {
                const bp = self.banks[b];
                e[b] = stepMultiEnv(&self.env_val[b][g], &self.env_stage[b][g], gate, rising, bp.env, ctx.sample_time);

                const freq = std.math.clamp(
                    c4 * @exp2(voct + @as(Vec4, @splat(bp.detune_oct))) * @as(Vec4, @splat(bp.ratio)),
                    min_f,
                    max_f,
                );
                var p = self.phase[b][g] + freq * dt_vec;
                p -= @floor(p);
                // Phase-lock on note-on for crisp digital attack
                self.phase[b][g] = @select(f32, rising, zero, p);
            }

            // 3. Evaluate Additive + PM Topology
            var mix: Vec4 = zero;
            switch (self.topology) {
                .additive_4bank => {
                    inline for (0..4) |b| {
                        mix += evalBank(self.phase[b][g], zero, self.banks[b]) * e[b];
                    }
                    mix *= @as(Vec4, @splat(0.45));
                },
                .dual_pm_pair => {
                    const m0 = evalBank(self.phase[0][g], zero, self.banks[0]) * e[0] * @as(Vec4, @splat(self.banks[0].pm_index)) * mod_scale;
                    const c1 = evalBank(self.phase[1][g], m0, self.banks[1]) * e[1];

                    const m2 = evalBank(self.phase[2][g], zero, self.banks[2]) * e[2] * @as(Vec4, @splat(self.banks[2].pm_index)) * mod_scale;
                    const c3 = evalBank(self.phase[3][g], m2, self.banks[3]) * e[3];

                    mix = (c1 + c3) * @as(Vec4, @splat(0.65));
                },
                .cascade_pm => {
                    const b0 = evalBank(self.phase[0][g], zero, self.banks[0]) * e[0] * @as(Vec4, @splat(self.banks[0].pm_index)) * mod_scale;
                    const b1 = evalBank(self.phase[1][g], b0, self.banks[1]) * e[1] * @as(Vec4, @splat(self.banks[1].pm_index)) * mod_scale;
                    const b2 = evalBank(self.phase[2][g], b1, self.banks[2]) * e[2] * @as(Vec4, @splat(self.banks[2].pm_index)) * mod_scale;
                    mix = evalBank(self.phase[3][g], b2, self.banks[3]) * e[3];
                },
                .mod_to_three => {
                    const m0 = evalBank(self.phase[0][g], zero, self.banks[0]) * e[0] * @as(Vec4, @splat(self.banks[0].pm_index)) * mod_scale;
                    const c1 = evalBank(self.phase[1][g], m0, self.banks[1]) * e[1];
                    const c2 = evalBank(self.phase[2][g], m0, self.banks[2]) * e[2];
                    const c3 = evalBank(self.phase[3][g], m0, self.banks[3]) * e[3];
                    mix = (c1 + c2 + c3) * @as(Vec4, @splat(0.45));
                },
            }

            // 4. Velocity Scaling + 12-Bit Fixed-Point DAC Quantization
            var sig = rack.fastTanh(mix * (@as(Vec4, @splat(0.4)) + vel * @as(Vec4, @splat(0.75))));
            sig = @round(sig * q_steps) * inv_q_steps;

            // 5. Optional 32 kHz Synergy Internal Clock S&H Grit
            if (use_clk) {
                const next_acc = self.clk_acc[g] + clk_inc;
                const ticked = next_acc >= one;
                self.clk_acc[g] = next_acc - @floor(next_acc);
                const held = @select(f32, ticked, sig, self.clk_hold[g]);
                self.clk_hold[g] = held;
                sig = held;
            }

            self.out_audio.writeVec(g, sig * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot GDS / Synergy Presets

* **Wendy Carlos *Tron* Digital Brass:** `topology = .dual_pm_pair`, `dac_bits = 12.0`, `clock_grit_hz = 32000.0`, `banks[0].pm_index = 1.4`, `banks[0].env.levels = .{ 1.0, 0.5, 0.75, 0.4 }` (gives that signature mid-note brass bloom).
* **Glassy 12-Bit Additive Choir:** `topology = .additive_4bank`, `dac_bits = 11.0`, set `banks[0..3].ratio = 1.0, 2.0, 3.0, 4.0` with staggered attack times (`0.08s`, `0.22s`, `0.35s`, `0.50s`) so upper harmonics bloom sequentially.
* **Bell Labs Metallic Gong:** `topology = .cascade_pm`, `banks[0].ratio = 1.414`, `banks[1].ratio = 2.73`, `banks[2].ratio = 1.0`, `banks[3].ratio = 1.0`, `banks[0].pm_index = 2.2`, `clock_grit_hz = 22000.0`.

The **Crumar Trilogy** (1980) was a bizarre, massive Italian hybrid: it bolted a discrete **CEM3320 analog polysynth** directly onto a **divide-down transistor organ** and a **classic Italian string machine** (like the Crumar Performer).

This expanded **16-voice SIMD** implementation (`crumar_trilogy.zig`) upgrades the synth section from 2 to **4 oscillators** feeding a **CEM3320 4-pole filter**, while physically modeling the **phase-locked divide-down organ footages** (`16'`, `8'`, `4'`, `2'`) and a **global 3-phase BBD Ensemble Chorus** (120°-offset dual-LFO delay lines) on the string bus. It plugs directly into `rack.zig` with zero heap allocation and stereo outputs (`out_left`, `out_right`).

---

### Expanded Crumar Trilogy Hybrid Polysynth (`crumar_trilogy.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const TrilogyWave = enum {
    saw,
    pulse,
    triangle,
};

pub const SynthOscParams = struct {
    wave: TrilogyWave = .saw,
    oct: f32 = 0.0,    // Octaves (-2 .. +2)
    detune: f32 = 0.0, // Fine detune in octaves
    level: f32 = 0.65,
    pw: f32 = 0.5,
};

pub const AdsrParams = struct {
    attack_s: f32 = 0.01,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.65,
    release_s: f32 = 0.35,
};

pub const CrumarTrilogy = struct {
    const ENS_BUF_SIZE: usize = 1024; // ~21 ms at 48 kHz
    const ENS_BUF_MASK: usize = ENS_BUF_SIZE - 1;

    // --- Section 1: Expanded 4-Osc CEM3320 Polysynth ---
    synth_level: f32 = 0.85,
    oscs: [4]SynthOscParams = .{
        .{ .wave = .saw, .oct = 0.0, .detune = -0.008, .level = 0.85, .pw = 0.5 },
        .{ .wave = .pulse, .oct = 0.0, .detune = 0.009, .level = 0.70, .pw = 0.35 },
        .{ .wave = .saw, .oct = -1.0, .detune = -0.004, .level = 0.60, .pw = 0.5 },
        .{ .wave = .triangle, .oct = 1.0, .detune = 0.005, .level = 0.35, .pw = 0.5 },
    },
    cutoff_hz: f32 = 780.0,
    resonance: f32 = 0.32,      // CEM3320 resonance (0.0 .. 0.97)
    env_to_cutoff: f32 = 3.2,   // Filter envelope depth (octaves)
    key_track: f32 = 0.5,
    synth_f_env: AdsrParams = .{ .attack_s = 0.015, .decay_s = 0.55, .sustain = 0.45, .release_s = 0.40 },
    synth_a_env: AdsrParams = .{ .attack_s = 0.010, .decay_s = 0.35, .sustain = 0.80, .release_s = 0.45 },

    // --- Section 2: Divide-Down Italian Organ (Phase-Locked Footages) ---
    organ_level: f32 = 0.45,
    organ_16: f32 = 0.70,       // 16' sub-octave square
    organ_8: f32 = 0.85,        // 8' fundamental square
    organ_4: f32 = 0.60,        // 4' octave square
    organ_2: f32 = 0.35,        // 2' super-octave square
    organ_tone_hz: f32 = 2800.0,// Warm Italian transistor organ tone filter
    organ_release_s: f32 = 0.04,

    // --- Section 3: Italian String Machine + 3-Phase BBD Ensemble ---
    string_level: f32 = 0.65,
    string_8: f32 = 0.85,       // 8' cello/viola divide-down saw
    string_4: f32 = 0.65,       // 4' violin divide-down saw
    string_attack_s: f32 = 0.35,// Classic slow string swell
    string_release_s: f32 = 0.95,
    ensemble_depth: f32 = 0.75, // 3-phase BBD chorus depth (0.0 .. 1.0)
    ensemble_mix: f32 = 0.85,   // 0.0 = dry strings, 1.0 = full 3-phase stereo ensemble
    ensemble_all: bool = false, // Modernized option: route Organ + Synth through Ensemble too

    // --- 16-Voice SIMD State (64-byte aligned) ---
    synth_phase: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    // Single master phase per voice for phase-locked divide-down Organ & Strings (runs at 16' rate)
    div_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // CEM3320 4-Pole TPT Ladder States
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Synth ADSRs, Organ Gate Env, and String AR Env
    sf_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    sf_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    sa_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    sa_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    org_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    str_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // Global Bus Tone Filters & 3-Phase BBD Ensemble State
    organ_lp_state: f32 = 0.0,
    str_hp_state: f32 = 0.0,
    ens_buf: [ENS_BUF_SIZE]f32 align(64) = .{0.0} ** ENS_BUF_SIZE,
    ens_write: usize = 0,
    ens_lfo_slow: f32 = 0.0, // ~0.6 Hz lush sweep
    ens_lfo_fast: f32 = 0.0, // ~6.0 Hz Solina/Performer vibrato shimmer

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_left: rack.PolyPort = .{},  // Stereo Master Left (1 ch)
    out_right: rack.PolyPort = .{}, // Stereo Master Right (1 ch)

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    inline fn evalSynthWave(wave: TrilogyWave, p: Vec4, dt: Vec4, pw: f32) Vec4 {
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pw_v: Vec4 = @splat(std.math.clamp(pw, 0.06, 0.94));
        return switch (wave) {
            .saw => (two * p - one) - polyBlep(p, dt),
            .triangle => @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one,
            .pulse => blk: {
                const raw = @select(f32, p < pw_v, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - pw_v;
                p_pw -= @floor(p_pw);
                break :blk raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
            },
        };
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: AdsrParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e + (zero - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    inline fn readDelayLinear(buf: *const [ENS_BUF_SIZE]f32, write_idx: usize, delay_samples: f32) f32 {
        const d = std.math.clamp(delay_samples, 1.0, @as(f32, @floatFromInt(ENS_BUF_SIZE - 2)));
        const i_part: usize = @intFromFloat(d);
        const frac: f32 = d - @as(f32, @floatFromInt(i_part));
        const idx0 = (write_idx -% i_part) & ENS_BUF_MASK;
        const idx1 = (idx0 -% 1) & ENS_BUF_MASK;
        return buf[idx0] + (buf[idx1] - buf[idx0]) * frac;
    }

    pub fn process(self: *CrumarTrilogy, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_left.channels = 1;
        self.out_right.channels = 1;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const half: Vec4 = @splat(0.5);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const k_cem: Vec4 = @splat(std.math.clamp(self.resonance, 0.0, 0.97) * 4.0);

        // Organ & String AR coefficients
        const org_atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / 0.002));
        const org_rel_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.003, self.organ_release_s * 0.35)));
        const str_atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.005, self.string_attack_s * 0.45)));
        const str_rel_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.010, self.string_release_s * 0.35)));

        var synth_bus: f32 = 0.0;
        var organ_bus: f32 = 0.0;
        var string_bus: f32 = 0.0;

        for (0..groups) |g| {
            // Active-lane mask (prevents inactive lanes above `channels` from summing)
            var lane_mask: Vec4 = zero;
            inline for (0..4) |lane| {
                if (g * 4 + lane < channels) lane_mask[lane] = 1.0;
            }

            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const voct = self.in_voct.readVec(g);

            // =================================================================
            // 1. EXPANDED 4-OSC CEM3320 SYNTH SECTION
            // =================================================================
            if (self.synth_level > 0.001) {
                const fe = stepAdsr(&self.sf_env[g], &self.sf_atk[g], gate, rising, self.synth_f_env, ctx.sample_time);
                const ae = stepAdsr(&self.sa_env[g], &self.sa_atk[g], gate, rising, self.synth_a_env, ctx.sample_time);

                var osc_sum: Vec4 = zero;
                inline for (0..4) |i| {
                    const o = self.oscs[i];
                    if (o.level > 0.001) {
                        const f = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(o.oct + o.detune))), min_f, max_f);
                        const dt = f * dt_vec;
                        var p = self.synth_phase[i][g] + dt;
                        p -= @floor(p);
                        self.synth_phase[i][g] = p;
                        osc_sum += evalSynthWave(o.wave, p, dt, o.pw) * @as(Vec4, @splat(o.level));
                    }
                }

                // CEM3320 4-Pole TPT Ladder
                const fc = std.math.clamp(
                    @as(Vec4, @splat(self.cutoff_hz)) * @exp2(fe * @as(Vec4, @splat(self.env_to_cutoff)) + voct * @as(Vec4, @splat(self.key_track)) + self.in_cutoff_cv.readVec(g)),
                    @as(Vec4, @splat(20.0)),
                    max_f,
                );
                const g_tan = @tan(fc * pi_dt);
                const G = g_tan / (one + g_tan);
                const G2 = G * G;
                const G3 = G2 * G;
                const G4 = G2 * G2;

                const S = G3 * self.s0[g] + G2 * self.s1[g] + G * self.s2[g] + self.s3[g];
                const u = (osc_sum * @as(Vec4, @splat(0.42)) - k_cem * rack.fastTanh(S)) / (one + k_cem * G4);

                const v0 = (u - self.s0[g]) * G;
                const y0 = v0 + self.s0[g];
                self.s0[g] = y0 + v0;

                const v1 = (y0 - self.s1[g]) * G;
                const y1 = v1 + self.s1[g];
                self.s1[g] = y1 + v1;

                const v2 = (y1 - self.s2[g]) * G;
                const y2 = v2 + self.s2[g];
                self.s2[g] = y2 + v2;

                const v3 = (y2 - self.s3[g]) * G;
                const y3 = v3 + self.s3[g];
                self.s3[g] = y3 + v3;

                synth_bus += @reduce(.Add, y3 * ae * lane_mask);
            }

            // =================================================================
            // 2 & 3. SHARED PHASE-LOCKED DIVIDE-DOWN ORGAN & STRING ENGINE
            // =================================================================
            if (self.organ_level > 0.001 or self.string_level > 0.001) {
                // Master 16' phase (one octave below C4)
                const f16 = std.math.clamp(c4 * @exp2(voct - one), min_f, max_f * @as(Vec4, @splat(0.125)));
                var p16 = self.div_phase[g] + f16 * dt_vec;
                p16 -= @floor(p16);
                self.div_phase[g] = p16;

                // Exact octave-locked phases derived from the same divide-down counter
                const p8 = p16 * two - @floor(p16 * two);
                const p4 = p16 * @as(Vec4, @splat(4.0)) - @floor(p16 * @as(Vec4, @splat(4.0)));
                const p2 = p16 * @as(Vec4, @splat(8.0)) - @floor(p16 * @as(Vec4, @splat(8.0)));

                // --- Italian Organ Footages (16', 8', 4', 2' phase-locked squares) ---
                if (self.organ_level > 0.001) {
                    const oe = @select(f32, gate, self.org_env[g] + (one - self.org_env[g]) * org_atk_c, self.org_env[g] * (one - org_rel_c));
                    self.org_env[g] = oe;

                    const sq16 = @select(f32, p16 < half, one, @as(Vec4, @splat(-1.0)));
                    const sq8 = @select(f32, p8 < half, one, @as(Vec4, @splat(-1.0)));
                    const sq4 = @select(f32, p4 < half, one, @as(Vec4, @splat(-1.0)));
                    const sq2 = @select(f32, p2 < half, one, @as(Vec4, @splat(-1.0)));

                    const org_mix = (sq16 * @as(Vec4, @splat(self.organ_16)) +
                        sq8 * @as(Vec4, @splat(self.organ_8)) +
                        sq4 * @as(Vec4, @splat(self.organ_4)) +
                        sq2 * @as(Vec4, @splat(self.organ_2))) * @as(Vec4, @splat(0.25));

                    organ_bus += @reduce(.Add, org_mix * oe * lane_mask);
                }

                // --- String Machine (8' + 4' bright divide-down sawtooths) ---
                if (self.string_level > 0.001) {
                    const se = @select(f32, gate, self.str_env[g] + (one - self.str_env[g]) * str_atk_c, self.str_env[g] * (one - str_rel_c));
                    self.str_env[g] = se;

                    const saw8 = two * p8 - one;
                    const saw4 = two * p4 - one;
                    const str_mix = (saw8 * @as(Vec4, @splat(self.string_8)) + saw4 * @as(Vec4, @splat(self.string_4))) * @as(Vec4, @splat(0.35));

                    string_bus += @reduce(.Add, str_mix * se * lane_mask);
                }
            }
        }

        // Normalize polyphonic sums
        const voice_norm: f32 = 0.28;
        const s_sig = synth_bus * voice_norm * self.synth_level;

        // Warm 1-pole organ tone lowpass
        const org_alpha = std.math.clamp(
            (std.math.tau * self.organ_tone_hz * ctx.sample_time) / (1.0 + std.math.tau * self.organ_tone_hz * ctx.sample_time),
            0.01,
            0.99,
        );
        self.organ_lp_state += org_alpha * (organ_bus * voice_norm * self.organ_level - self.organ_lp_state);
        const o_sig = self.organ_lp_state;

        // String formant highpass (~280 Hz) to carve out mud before the Ensemble
        const str_hp_alpha = std.math.clamp(std.math.tau * 280.0 * ctx.sample_time, 0.005, 0.5);
        const raw_str = string_bus * voice_norm * self.string_level;
        self.str_hp_state += str_hp_alpha * (raw_str - self.str_hp_state);
        const str_sig = raw_str - self.str_hp_state;

        // =====================================================================
        // 4. GLOBAL 3-PHASE BBD STRING ENSEMBLE CHORUS (Solina / Crumar Style)
        // =====================================================================
        const ens_in = if (self.ensemble_all) (str_sig + o_sig + s_sig) else str_sig;
        self.ens_buf[self.ens_write] = ens_in;

        self.ens_lfo_slow += 0.62 * ctx.sample_time;
        if (self.ens_lfo_slow >= 1.0) self.ens_lfo_slow -= 1.0;
        self.ens_lfo_fast += 5.95 * ctx.sample_time;
        if (self.ens_lfo_fast >= 1.0) self.ens_lfo_fast -= 1.0;

        const base_ms: f32 = 5.5;
        const depth = std.math.clamp(self.ensemble_depth, 0.0, 1.0);
        const phase_offsets = [3]f32{ 0.0, std.math.tau / 3.0, (2.0 * std.math.tau) / 3.0 };

        var taps: [3]f32 = undefined;
        inline for (0..3) |t| {
            const slow = @sin(self.ens_lfo_slow * std.math.tau + phase_offsets[t]) * (2.2 * depth);
            const fast = @sin(self.ens_lfo_fast * std.math.tau + phase_offsets[t]) * (0.45 * depth);
            const d_samples = (base_ms + slow + fast) * 0.001 * ctx.sample_rate;
            taps[t] = readDelayLinear(&self.ens_buf, self.ens_write, d_samples);
        }
        self.ens_write = (self.ens_write +% 1) & ENS_BUF_MASK;

        // Stereo spread of the 3 ensemble taps (Tap 0 Left, Tap 1 Center, Tap 2 Right)
        const ens_l = (taps[0] * 0.7 + taps[1] * 0.5) * 0.85;
        const ens_r = (taps[2] * 0.7 + taps[1] * 0.5) * 0.85;

        const em = std.math.clamp(self.ensemble_mix, 0.0, 1.0);
        const dry_bus = if (self.ensemble_all) ens_in * (1.0 - em) else (s_sig + o_sig + str_sig * (1.0 - em));

        const out_l = std.math.tanh((dry_bus + ens_l * em) * 1.15);
        const out_r = std.math.tanh((dry_bus + ens_r * em) * 1.15);

        self.out_left.v[0][0] = out_l * rack.AUDIO_PEAK;
        self.out_right.v[0][0] = out_r * rack.AUDIO_PEAK;
    }
};

```

---

### Sweet-Spot Trilogy Presets

* **1980 Italian Cosmic Disco Pad:** `synth_level = 0.75`, `organ_level = 0.35`, `string_level = 0.80`, `cutoff_hz = 620`, `resonance = 0.38`, `string_attack_s = 0.45`, `ensemble_depth = 0.80`, `ensemble_mix = 0.90`
* **Darkwave Cathedral Organ + Strings:** `synth_level = 0.0`, `organ_level = 0.85`, `organ_16 = 0.9`, `organ_8 = 0.8`, `organ_4 = 0.5`, `organ_tone_hz = 2200`, `string_level = 0.70`, `ensemble_all = true`, `ensemble_mix = 0.65`
* **Massive 3-Layer Prog Brass:** `synth_level = 1.0`, `organ_level = 0.45`, `string_level = 0.45`, `cutoff_hz = 500`, `env_to_cutoff = 3.8`, `synth_f_env.attack_s = 0.04`, `string_attack_s = 0.12`, `ensemble_all = false`

To build a **Mega Korg** polysynth in Zig, we can fuse the four most iconic vintage Korg circuit topologies into a single **16-voice SIMD** engine (`korg_mega.zig`):

1. **Korg PE-1000 (1976):** Unlike divide-down string machines, the PE-1000 gave every key its own discrete oscillator and percussive AR/AD articulation—producing an organic, drifting ensemble with harpsichord/clavichord/brass bite.
2. **Korg Mono/Poly (1981):** 4 independent VCOs per voice with **Cross-Mod (X-Mod)** and **Hard Sync**, plus a **Polysix Sub-Oscillator**.
3. **Switchable Korg Filter Core:**
* **Korg35 Sallen-Key HPF $\to$ LPF** (MS-20 / PS-3100): Cascaded 2-pole filters with asymmetric diode clipping in the resonance loop for raw, screaming bite.
* **SSM2044 4-Pole Ladder** (Polysix / Trident): Thick, dark, syrupy 24 dB/oct lowpass.


4. **PS-3100 / PS-3300 3-Band Resonator + Polysix BBD Ensemble:** A global triple-bandpass acoustic formant bank feeding a 3-phase stereo BBD Ensemble chorus.

---

### Mega Korg 4-Osc Hybrid Polysynth (`korg_mega.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const KorgWave = enum {
    saw,
    pulse,
    triangle,
    pe1000_reed, // Bright nasal PE-1000 ensemble wave (narrow pulse + saw blend)
};

pub const KorgFilterModel = enum {
    korg35_sallen_key, // MS-20 / PS-3100: Cascaded HPF -> LPF with diode-clipped resonance
    polysix_ssm2044,   // Polysix / Trident: Thick, dark 4-pole SSM2044 lowpass
};

pub const KorgOscParams = struct {
    wave: KorgWave = .saw,
    oct: f32 = 0.0,
    detune: f32 = 0.0, // Octaves (0.008 ~= 10 cents)
    level: f32 = 0.70,
    pw: f32 = 0.5,
};

pub const KorgEnvParams = struct {
    attack_s: f32 = 0.006,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.55,
    release_s: f32 = 0.40,
};

pub const KorgMega = struct {
    const ENS_BUF_SIZE: usize = 1024;
    const ENS_BUF_MASK: usize = ENS_BUF_SIZE - 1;

    // PE-1000 independent per-key oscillator drift (organic non-divide-down chorus)
    const PE_DRIFT: [4]Vec4 = .{
        .{ -0.0040, 0.0032, -0.0021, 0.0046 },
        .{ 0.0035, -0.0042, 0.0025, -0.0016 },
        .{ -0.0028, 0.0037, -0.0045, 0.0019 },
        .{ 0.0022, -0.0025, 0.0034, -0.0031 },
    };

    // --- 4x Mono/Poly & PE-1000 Oscillators ---
    oscs: [4]KorgOscParams = .{
        .{ .wave = .pe1000_reed, .oct = 0.0, .detune = -0.007, .level = 0.85, .pw = 0.28 },
        .{ .wave = .saw, .oct = 0.0, .detune = 0.008, .level = 0.80, .pw = 0.5 },
        .{ .wave = .pulse, .oct = -1.0, .detune = -0.004, .level = 0.55, .pw = 0.40 },
        .{ .wave = .triangle, .oct = 1.0, .detune = 0.006, .level = 0.35, .pw = 0.5 },
    },
    sub_level: f32 = 0.30,       // Polysix -1 oct square sub-oscillator
    xmod_amt: f32 = 0.0,         // Mono/Poly Osc 2 -> Osc 1 exponential FM
    hard_sync: bool = false,     // Mono/Poly Osc 1 syncs to Osc 2
    pe_perc_transient: f32 = 0.35, // PE-1000 harpsichord/clav percussive attack ping
    analog_drift: f32 = 0.85,    // PE-1000 per-key pitch drift scale

    // --- Switchable Korg35 / SSM2044 Filter ---
    filter_model: KorgFilterModel = .korg35_sallen_key,
    hpf_hz: f32 = 65.0,          // Korg35 HPF cutoff (active in korg35_sallen_key mode)
    hpf_res: f32 = 0.20,         // Korg35 HPF peak (0.0 .. 0.95)
    lpf_hz: f32 = 900.0,         // Main LPF cutoff
    lpf_res: f32 = 0.42,         // Main LPF resonance (0.0 .. 0.97)
    korg35_grit: f32 = 0.65,     // Diode clipping intensity in Korg35 feedback path
    env_to_cutoff: f32 = 3.2,    // Filter envelope depth (octaves)
    key_track: f32 = 0.5,

    // --- Envelopes & LFO ---
    filter_env: KorgEnvParams = .{ .attack_s = 0.008, .decay_s = 0.50, .sustain = 0.40, .release_s = 0.45 },
    amp_env: KorgEnvParams = .{ .attack_s = 0.006, .decay_s = 0.40, .sustain = 0.75, .release_s = 0.55 },
    lfo_hz: f32 = 5.4,
    lfo_to_pwm: f32 = 0.22,
    lfo_to_cutoff: f32 = 0.25,

    // --- Global PS-3100 / PS-3300 3-Band Resonator Bank ---
    resonator_mix: f32 = 0.40,   // 0.0 = bypass, 1.0 = full 3-band acoustic formant body
    res_hz: [3]f32 = .{ 380.0, 1150.0, 2950.0 },
    res_q: f32 = 3.8,            // Bandpass resonance Q (1.0 .. 12.0)

    // --- Global Polysix / PE-1000 3-Phase BBD Ensemble ---
    ensemble_mix: f32 = 0.55,
    ensemble_depth: f32 = 0.75,

    // --- 16-Voice SIMD State (64-byte aligned) ---
    phase: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,
    psub: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    osc2_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    perc_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Korg35 Sallen-Key HPF & LPF States
    k35_hp_s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    k35_hp_s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    k35_lp_s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    k35_lp_s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // SSM2044 4-Pole Ladder States
    ssm_s: [4][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 4,

    // Dual ADSR States
    f_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    f_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // Global LFO, PS-3100 3-Band Resonator, and BBD Ensemble States
    lfo_phase: f32 = 0.0,
    res_ic1: [3]f32 = .{ 0.0, 0.0, 0.0 },
    res_ic2: [3]f32 = .{ 0.0, 0.0, 0.0 },
    ens_buf: [ENS_BUF_SIZE]f32 align(64) = .{0.0} ** ENS_BUF_SIZE,
    ens_write: usize = 0,
    ens_lfo_slow: f32 = 0.0,
    ens_lfo_fast: f32 = 0.0,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_left: rack.PolyPort = .{},  // Stereo Master Left (1 ch)
    out_right: rack.PolyPort = .{}, // Stereo Master Right (1 ch)

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const mask_start = t < dt;
        const t1 = t / dt;
        const blep_start = t1 + t1 - t1 * t1 - one;

        const mask_end = t > (one - dt);
        const t2 = (t - one) / dt;
        const blep_end = t2 * t2 + t2 + t2 + one;

        return @select(f32, mask_start, blep_start, @select(f32, mask_end, blep_end, zero));
    }

    inline fn evalWave(wave: KorgWave, p: Vec4, dt: Vec4, pw_vec: Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const saw = (two * p - one) - polyBlep(p, dt);
        return switch (wave) {
            .saw => saw,
            .triangle => @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one,
            .pulse => blk: {
                const raw = @select(f32, p < pw_vec, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - pw_vec;
                p_pw -= @floor(p_pw);
                break :blk raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
            },
            .pe1000_reed => blk: {
                // Bright PE-1000 ensemble wave: narrow 22% pulse mixed with sawtooth
                const narrow: Vec4 = @splat(0.22);
                const raw = @select(f32, p < narrow, one, @as(Vec4, @splat(-1.0)));
                var p_pw = p - narrow;
                p_pw -= @floor(p_pw);
                const pls = raw + polyBlep(p, dt) - polyBlep(p_pw, dt);
                break :blk saw * @as(Vec4, @splat(0.55)) + pls * @as(Vec4, @splat(0.45));
            },
        };
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: KorgEnvParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e + (zero - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    /// Korg35 asymmetric diode-clipped feedback cell.
    inline fn korg35Diode(x: Vec4, grit: Vec4) Vec4 {
        const drive = @as(Vec4, @splat(1.0)) + grit * @as(Vec4, @splat(3.0));
        const bias = grit * @as(Vec4, @splat(0.20));
        return (rack.fastTanh(x * drive + bias) - rack.fastTanh(bias)) / drive;
    }

    inline fn stepKorg35Hp(x: Vec4, g_tan: Vec4, k: Vec4, grit: Vec4, s1: *Vec4, s2: *Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const G = g_tan / (one + g_tan);
        const one_m_G = one - G;
        const fb_lin = one_m_G * s2.* - G * one_m_G * s1.*;
        const u = (x + k * korg35Diode(fb_lin, grit)) / (one - k * G * one_m_G);

        const v1 = (u - s1.*) * G;
        const y1 = v1 + s1.*;
        s1.* = y1 + v1;
        const hp1 = u - y1;

        const v2 = (hp1 - s2.*) * G;
        const y2 = v2 + s2.*;
        s2.* = y2 + v2;
        return hp1 - y2;
    }

    inline fn stepKorg35Lp(x: Vec4, g_tan: Vec4, k: Vec4, grit: Vec4, s1: *Vec4, s2: *Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const G = g_tan / (one + g_tan);
        const one_m_G = one - G;
        const fb_lin = one_m_G * (one_m_G * s1.*) - one_m_G * s2.*;
        const u = (x + k * korg35Diode(fb_lin, grit)) / (one - k * G * one_m_G);

        const v1 = (u - s1.*) * G;
        const y1 = v1 + s1.*;
        s1.* = y1 + v1;

        const v2 = (y1 - s2.*) * G;
        const y2 = v2 + s2.*;
        s2.* = y2 + v2;
        return y2;
    }

    inline fn readDelayLinear(buf: *const [ENS_BUF_SIZE]f32, write_idx: usize, delay_samples: f32) f32 {
        const d = std.math.clamp(delay_samples, 1.0, @as(f32, @floatFromInt(ENS_BUF_SIZE - 2)));
        const i_part: usize = @intFromFloat(d);
        const frac: f32 = d - @as(f32, @floatFromInt(i_part));
        const idx0 = (write_idx -% i_part) & ENS_BUF_MASK;
        const idx1 = (idx0 -% 1) & ENS_BUF_MASK;
        return buf[idx0] + (buf[idx1] - buf[idx0]) * frac;
    }

    pub fn process(self: *KorgMega, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_left.channels = 1;
        self.out_right.channels = 1;

        // Global LFO
        self.lfo_phase += self.lfo_hz * ctx.sample_time;
        if (self.lfo_phase >= 1.0) self.lfo_phase -= 1.0;
        const lfo_sin: Vec4 = @splat(@sin(self.lfo_phase * std.math.tau));

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const perc_decay: Vec4 = @splat(@exp(-ctx.sample_time / 0.028));
        const k35_hp_k: Vec4 = @splat(std.math.clamp(self.hpf_res, 0.0, 0.96) * 1.92);
        const k35_lp_k: Vec4 = @splat(std.math.clamp(self.lpf_res, 0.0, 0.96) * 1.92);
        const ssm_k: Vec4 = @splat(std.math.clamp(self.lpf_res, 0.0, 0.97) * 4.0);
        const grit_v: Vec4 = @splat(std.math.clamp(self.korg35_grit, 0.0, 1.0));

        var poly_sum: f32 = 0.0;

        for (0..groups) |g| {
            var lane_mask: Vec4 = zero;
            inline for (0..4) |lane| {
                if (g * 4 + lane < channels) lane_mask[lane] = 1.0;
            }

            // 1. Gate, Velocity & Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const vel = if (self.in_velocity.isConnected())
                std.math.clamp(self.in_velocity.readVec(g) * @as(Vec4, @splat(0.1)), zero, one)
            else
                @as(Vec4, @splat(0.85));

            const fe = stepAdsr(&self.f_env[g], &self.f_atk[g], gate, rising, self.filter_env, ctx.sample_time);
            const ae = stepAdsr(&self.a_env[g], &self.a_atk[g], gate, rising, self.amp_env, ctx.sample_time);

            // PE-1000 fast percussive transient envelope (harpsichord/clav pluck)
            const pe = @select(f32, rising, one, self.perc_env[g] * perc_decay);
            self.perc_env[g] = pe;

            // 2. 4x Mono/Poly & PE-1000 Oscillators + Polysix Sub-Osc
            const voct = self.in_voct.readVec(g);
            const drift = PE_DRIFT[g] * @as(Vec4, @splat(self.analog_drift));
            var osc_sum: Vec4 = zero;

            // Evaluate Osc 2 first so it can drive X-Mod & Hard Sync into Osc 1
            const o1 = self.oscs[1];
            const f_o1 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(o1.oct + o1.detune)) - drift), min_f, max_f);
            const dt_o1 = f_o1 * dt_vec;
            const p1_raw = self.phase[1][g] + dt_o1;
            const p1_next = p1_raw - @floor(p1_raw);
            self.phase[1][g] = p1_next;
            const pw1 = std.math.clamp(@as(Vec4, @splat(o1.pw)) + lfo_sin * @as(Vec4, @splat(self.lfo_to_pwm)), @as(Vec4, @splat(0.06)), @as(Vec4, @splat(0.94)));
            const sig1 = evalWave(o1.wave, p1_next, dt_o1, pw1);
            self.osc2_prev[g] = sig1;
            osc_sum += sig1 * @as(Vec4, @splat(o1.level));

            // Osc 0 (receives X-Mod and Hard Sync from Osc 1)
            const o0 = self.oscs[0];
            const xmod = sig1 * @as(Vec4, @splat(self.xmod_amt));
            const f_o0 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(o0.oct + o0.detune)) + drift + xmod), min_f, max_f);
            const dt_o0 = f_o0 * dt_vec;
            var p0_next = self.phase[0][g] + dt_o0;
            p0_next -= @floor(p0_next);
            if (self.hard_sync) {
                const wrapped = p1_raw >= one;
                const ov = (p1_raw - one) * (dt_o0 / @max(dt_o1, @as(Vec4, @splat(1e-6))));
                p0_next = @select(f32, wrapped, ov - @floor(ov), p0_next);
            }
            self.phase[0][g] = p0_next;
            const pw0 = std.math.clamp(@as(Vec4, @splat(o0.pw)) + lfo_sin * @as(Vec4, @splat(self.lfo_to_pwm)), @as(Vec4, @splat(0.06)), @as(Vec4, @splat(0.94)));
            osc_sum += evalWave(o0.wave, p0_next, dt_o0, pw0) * @as(Vec4, @splat(o0.level));

            // Osc 2 & Osc 3
            inline for (2..4) |i| {
                const oi = self.oscs[i];
                if (oi.level > 0.001) {
                    const fi = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(oi.oct + oi.detune)) + drift), min_f, max_f);
                    const dti = fi * dt_vec;
                    var pi = self.phase[i][g] + dti;
                    pi -= @floor(pi);
                    self.phase[i][g] = pi;
                    const pwi = std.math.clamp(@as(Vec4, @splat(oi.pw)) + lfo_sin * @as(Vec4, @splat(self.lfo_to_pwm)), @as(Vec4, @splat(0.06)), @as(Vec4, @splat(0.94)));
                    osc_sum += evalWave(oi.wave, pi, dti, pwi) * @as(Vec4, @splat(oi.level));
                }
            }

            // Polysix -1 Oct Square Sub-Oscillator
            if (self.sub_level > 0.001) {
                const f_sub = std.math.clamp(c4 * @exp2(voct - one), min_f, max_f);
                var ps = self.psub[g] + f_sub * dt_vec;
                ps -= @floor(ps);
                self.psub[g] = ps;
                const sub_sq = @select(f32, ps < @as(Vec4, @splat(0.5)), one, @as(Vec4, @splat(-1.0)));
                osc_sum += sub_sq * @as(Vec4, @splat(self.sub_level));
            }

            const pre_filt = osc_sum * @as(Vec4, @splat(0.36));

            // 3. Switchable Korg35 Sallen-Key or Polysix SSM2044 Filter
            const cut_oct = fe * @as(Vec4, @splat(self.env_to_cutoff)) +
                pe * @as(Vec4, @splat(self.pe_perc_transient * 2.5)) +
                lfo_sin * @as(Vec4, @splat(self.lfo_to_cutoff)) +
                voct * @as(Vec4, @splat(self.key_track)) +
                self.in_cutoff_cv.readVec(g);

            const fc_lp = std.math.clamp(@as(Vec4, @splat(self.lpf_hz)) * @exp2(cut_oct), @as(Vec4, @splat(20.0)), max_f);
            var filt_out: Vec4 = undefined;

            if (self.filter_model == .korg35_sallen_key) {
                const fc_hp = std.math.clamp(@as(Vec4, @splat(self.hpf_hz)) * @exp2(voct * @as(Vec4, @splat(self.key_track * 0.5))), min_f, max_f);
                const hp_out = stepKorg35Hp(pre_filt, @tan(fc_hp * pi_dt), k35_hp_k, grit_v, &self.k35_hp_s1[g], &self.k35_hp_s2[g]);
                filt_out = stepKorg35Lp(hp_out, @tan(fc_lp * pi_dt), k35_lp_k, grit_v, &self.k35_lp_s1[g], &self.k35_lp_s2[g]);
            } else {
                // Polysix SSM2044 4-Pole Ladder with syrupy input saturation
                const g_tan = @tan(fc_lp * pi_dt);
                const G = g_tan / (one + g_tan);
                const G2 = G * G;
                const G3 = G2 * G;
                const G4 = G2 * G2;
                const S = G3 * self.ssm_s[0][g] + G2 * self.ssm_s[1][g] + G * self.ssm_s[2][g] + self.ssm_s[3][g];
                const u = (rack.fastTanh(pre_filt * @as(Vec4, @splat(1.35))) - ssm_k * rack.fastTanh(S)) / (one + ssm_k * G4);

                var x = u;
                inline for (0..4) |s_i| {
                    const v = (x - self.ssm_s[s_i][g]) * G;
                    const y = v + self.ssm_s[s_i][g];
                    self.ssm_s[s_i][g] = y + v;
                    x = y;
                }
                filt_out = x;
            }

            // VCA + PE-1000 percussive transient boost
            const vca = (ae + pe * @as(Vec4, @splat(self.pe_perc_transient * 0.45))) * (@as(Vec4, @splat(0.35)) + vel * @as(Vec4, @splat(0.65)));
            poly_sum += @reduce(.Add, filt_out * vca * lane_mask);
        }

        const bus_mono = std.math.tanh(poly_sum * 0.30);

        // =====================================================================
        // 4. GLOBAL PS-3100 / PS-3300 3-BAND ACOUSTIC RESONATOR BANK
        // =====================================================================
        var res_sum: f32 = 0.0;
        const k_res = 1.0 / std.math.clamp(self.res_q, 0.8, 14.0);
        inline for (0..3) |b| {
            const r_fc = std.math.clamp(self.res_hz[b], 80.0, ctx.sample_rate * 0.42);
            const g_r = @tan(std.math.pi * r_fc * ctx.sample_time);
            const a1 = 1.0 / (1.0 + g_r * (g_r + k_res));
            const a2 = g_r * a1;
            const a3 = g_r * a2;

            const v3 = bus_mono - self.res_ic2[b];
            const v1 = a1 * self.res_ic1[b] + a2 * v3;
            const v2 = self.res_ic2[b] + a2 * self.res_ic1[b] + a3 * v3;
            self.res_ic1[b] = 2.0 * v1 - self.res_ic1[b];
            self.res_ic2[b] = 2.0 * v2 - self.res_ic2[b];
            res_sum += v1;
        }

        const rm = std.math.clamp(self.resonator_mix, 0.0, 1.0);
        const post_res = bus_mono * (1.0 - rm * 0.5) + (res_sum * 0.55) * rm;

        // =====================================================================
        // 5. GLOBAL POLYSIX / PE-1000 3-PHASE BBD ENSEMBLE CHORUS
        // =====================================================================
        self.ens_buf[self.ens_write] = post_res;

        self.ens_lfo_slow += 0.58 * ctx.sample_time;
        if (self.ens_lfo_slow >= 1.0) self.ens_lfo_slow -= 1.0;
        self.ens_lfo_fast += 5.85 * ctx.sample_time;
        if (self.ens_lfo_fast >= 1.0) self.ens_lfo_fast -= 1.0;

        const depth = std.math.clamp(self.ensemble_depth, 0.0, 1.0);
        const phase_offsets = [3]f32{ 0.0, std.math.tau / 3.0, (2.0 * std.math.tau) / 3.0 };
        var taps: [3]f32 = undefined;
        inline for (0..3) |t| {
            const slow = @sin(self.ens_lfo_slow * std.math.tau + phase_offsets[t]) * (2.1 * depth);
            const fast = @sin(self.ens_lfo_fast * std.math.tau + phase_offsets[t]) * (0.42 * depth);
            taps[t] = readDelayLinear(&self.ens_buf, self.ens_write, (5.2 + slow + fast) * 0.001 * ctx.sample_rate);
        }
        self.ens_write = (self.ens_write +% 1) & ENS_BUF_MASK;

        const ens_l = (taps[0] * 0.7 + taps[1] * 0.5) * 0.85;
        const ens_r = (taps[2] * 0.7 + taps[1] * 0.5) * 0.85;

        const em = std.math.clamp(self.ensemble_mix, 0.0, 1.0);
        const out_l = std.math.tanh((post_res * (1.0 - em) + ens_l * em) * 1.15);
        const out_r = std.math.tanh((post_res * (1.0 - em) + ens_r * em) * 1.15);

        self.out_left.v[0][0] = out_l * rack.AUDIO_PEAK;
        self.out_right.v[0][0] = out_r * rack.AUDIO_PEAK;
    }
};

```

---

### Sweet-Spot Mega Korg Presets

* **PE-1000 Harpsichord / Ensemble Strings:** `filter_model = .korg35_sallen_key`, `pe_perc_transient = 0.65`, `resonator_mix = 0.55`, `res_hz = .{ 420, 1300, 3100 }`, `ensemble_mix = 0.70`, `amp_env = { .attack_s = 0.004, .decay_s = 0.65, .sustain = 0.25, .release_s = 0.50 }`
* **Polysix Syrupy SSM2044 Pad:** `filter_model = .polysix_ssm2044`, `sub_level = 0.55`, `lpf_hz = 540`, `lpf_res = 0.48`, `resonator_mix = 0.20`, `ensemble_mix = 0.65`, `amp_env.attack_s = 0.35`
* **Mono/Poly Screaming X-Mod Lead:** `filter_model = .korg35_sallen_key`, `xmod_amt = 1.2`, `hard_sync = true`, `hpf_hz = 140`, `hpf_res = 0.65`, `lpf_hz = 1400`, `lpf_res = 0.78`, `korg35_grit = 0.90`

Fusing **Casio CZ Phase Distortion (PD)** with **Ensoniq Transwaves (VFX / Fizmo / SQ-80)** creates a hybrid digital engine that neither company ever built: instead of warping the phase of a static cosine wave, you warp the phase of a **morphing multi-frame wavetable**—and optionally apply **CZ Resonant Windowed Sync** directly on top of it.

Key hardware behaviors modeled in `cz_transwave.zig`:

* **Casio CZ Phase Distortion (DCW):** Piecewise-linear phase warping (`saw`, `square`, `pulse`, `double_sine`) plus the famous **CZ Resonant Windowed Sync** (`res_saw`, `res_tri`), which generates screaming digital filter sweeps with zero filter CPU cost.
* **Ensoniq Transwave Bank (`comptime` 16-Frame Table):** A 16-frame $\times$ 256-sample wavetable generated at compile time, morphing smoothly from pure sine $\to$ warm harmonics $\to$ nasal vocal formants $\to$ glassy metallic bells. Sweeping `wave_pos` with the DCW envelope or LFO produces classic Ensoniq evolving pads.
* **Dual-Line Architecture (Line 1 + Line 2) & Ring Mod:** Just like the CZ-101/CZ-1, each of the 16 SIMD voices runs two independent PD-Transwave lines with detune, octave offset, and **Ring Modulation**.
* **Ensoniq DOC / OTTO 12-Bit Grit:** Optional bit-depth quantization and non-interpolated table lookup for that crunchy late-80s digital shimmer.

---

### Casio CZ Phase Distortion + Ensoniq Transwave Engine (`cz_transwave.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const CzPdShape = enum {
    saw,         // Classic CZ piecewise-linear phase warp
    square,      // Dual-knee flat-top phase warp
    pulse,       // Asymmetric narrow-knee warp
    double_sine, // Compressed double-hump phase warp
    res_saw,     // CZ Resonant Windowed Sync (Sawtooth window)
    res_tri,     // CZ Resonant Windowed Sync (Triangle window)
};

pub const CzEnvParams = struct {
    attack_s: f32 = 0.015,
    decay_s: f32 = 0.55,
    sustain: f32 = 0.45,
    release_s: f32 = 0.50,
};

pub const CzTranswave = struct {
    const NUM_FRAMES: usize = 16;
    const FRAME_SIZE: usize = 256;
    const FRAME_MASK: usize = FRAME_SIZE - 1;

    // --- Comptime 16-Frame Ensoniq-Style Transwave Table ---
    // Morphs from pure cosine (Frame 0, classic CZ) -> organ -> vocal formant -> metallic bell (Frame 15)
    const TRANSWAVE: [NUM_FRAMES][FRAME_SIZE]f32 = blk: {
        @setEvalBranchQuota(200000);
        var tbl: [NUM_FRAMES][FRAME_SIZE]f32 = undefined;
        for (0..NUM_FRAMES) |f| {
            const morph = @as(f64, @floatFromInt(f)) / @as(f64, @floatFromInt(NUM_FRAMES - 1));
            for (0..FRAME_SIZE) |i| {
                const ph = (@as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(FRAME_SIZE))) * std.math.tau;

                // Frame 0: Pure -cos(ph) (exact Casio CZ base wave)
                var s = -@cos(ph);

                // Mid-morph: Add warm odd/even organ & formant partials
                const h2 = -@cos(ph * 2.0) * (0.45 * morph);
                const h3 = -@cos(ph * 3.0) * (0.35 * @sin(morph * std.math.pi));
                const h5 = -@cos(ph * 5.0) * (0.28 * morph * morph);
                const h7 = -@cos(ph * 7.0) * (0.22 * morph * morph);
                // Upper-morph: Glassy Ensoniq VFX bell/formant cluster (9th & 13th)
                const h9 = -@cos(ph * 9.0) * (0.18 * morph * morph * morph);
                const h13 = -@cos(ph * 13.0) * (0.14 * morph * morph * morph);

                s = (s + h2 + h3 + h5 + h7 + h9 + h13) / (1.0 + morph * 1.15);
                tbl[f][i] = @floatCast(s);
            }
        }
        break :blk tbl;
    };

    // --- Line 1 & Line 2 Parameters (CZ Dual-Line Architecture) ---
    line1_shape: CzPdShape = .res_saw,
    line2_shape: CzPdShape = .saw,
    line2_oct: f32 = 0.0,         // Octaves (-2 .. +2)
    line2_detune: f32 = 0.008,    // Fine detune in octaves (~10 cents)
    line_mix: f32 = 0.5,          // 0.0 = Line 1, 0.5 = 50/50, 1.0 = Line 2
    ring_mod_mix: f32 = 0.0,      // 0.0 = clean mix, 1.0 = Line 1 * Line 2 Ring Mod

    // --- Phase Distortion (DCW) & Transwave Index Controls ---
    dcw_base: f32 = 0.20,         // Base Phase Distortion depth (0.0 .. 1.0)
    dcw_env_amt: f32 = 0.75,      // DCW Envelope -> Phase Distortion depth
    wave_pos: f32 = 0.15,         // Base Ensoniq Transwave frame (0.0 = pure CZ cosine .. 1.0 = metallic)
    wave_env_amt: f32 = 0.75,     // DCW Envelope -> Transwave frame sweep
    wave_lfo_amt: f32 = 0.20,     // LFO -> Transwave frame shimmer

    // --- Ensoniq DOC / OTTO Digital Character ---
    dac_bits: f32 = 12.0,         // 8.0 .. 16.0 (12.0 = crunchy ESQ-1/VFX)
    raw_aliasing: bool = false,   // True = disable intra-frame interpolation for gritty DOC aliasing

    // --- Envelopes & LFO ---
    dcw_env: CzEnvParams = .{ .attack_s = 0.015, .decay_s = 0.65, .sustain = 0.35, .release_s = 0.50 },
    dca_env: CzEnvParams = .{ .attack_s = 0.008, .decay_s = 0.45, .sustain = 0.75, .release_s = 0.65 },
    lfo_hz: f32 = 1.8,

    // --- 16-Voice SIMD State (64-byte aligned) ---
    p1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    p2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    dcw_e: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dcw_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    dca_e: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dca_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    lfo_phase: f32 = 0.0,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{},
    in_wave_cv: rack.PolyPort = .{}, // ±5V CV into Transwave position
    in_dcw_cv: rack.PolyPort = .{},  // ±5V CV into Phase Distortion depth
    out_audio: rack.PolyPort = .{},

    /// Applies Casio CZ Phase Distortion warp to a normalized phase [0, 1).
    inline fn warpPhase(p: f32, dcw: f32, shape: CzPdShape) f32 {
        const d = std.math.clamp(dcw, 0.0, 0.98);
        return switch (shape) {
            .saw => blk: {
                const knee = 0.5 - 0.47 * d;
                break :blk if (p < knee)
                    p * (0.5 / knee)
                else
                    0.5 + (p - knee) * (0.5 / (1.0 - knee));
            },
            .square => blk: {
                const knee = 0.5 - 0.46 * d;
                if (p < 0.5) {
                    const p2 = p * 2.0;
                    break :blk if (p2 < knee) (p2 * (0.5 / knee)) * 0.5 else 0.5;
                } else {
                    const p2 = (p - 0.5) * 2.0;
                    break :blk if (p2 < knee) 0.5 + (p2 * (0.5 / knee)) * 0.5 else 1.0;
                }
            },
            .pulse => blk: {
                const knee = 0.5 - 0.47 * d;
                const w = 1.0 - 0.45 * d;
                if (p >= w) break :blk 0.0;
                const pn = p / w;
                break :blk if (pn < knee) pn * (0.5 / knee) else 0.5 + (pn - knee) * (0.5 / (1.0 - knee));
            },
            .double_sine => blk: {
                const knee = 0.5 - 0.45 * d;
                const warped = if (p < knee) p * (0.5 / knee) else 0.5 + (p - knee) * (0.5 / (1.0 - knee));
                const doubled = warped * 2.0;
                break :blk doubled - @floor(doubled);
            },
            .res_saw, .res_tri => blk: {
                // Resonant carrier frequency scales 1x .. 12x with DCW
                const res_mult = 1.0 + d * 11.0;
                const cp = p * res_mult;
                break :blk cp - @floor(cp);
            },
        };
    }

    /// Reads the 16-frame Ensoniq Transwave with frame morphing and optional raw DOC aliasing.
    inline fn sampleTranswave(phase: f32, wave_pos: f32, raw_alias: bool) f32 {
        const f_pos = std.math.clamp(wave_pos, 0.0, 1.0) * @as(f32, @floatFromInt(NUM_FRAMES - 1));
        const f0: usize = @intFromFloat(f_pos);
        const f1: usize = @min(NUM_FRAMES - 1, f0 + 1);
        const f_frac = f_pos - @as(f32, @floatFromInt(f0));

        const p = phase - @floor(phase);
        const s_pos = p * @as(f32, @floatFromInt(FRAME_SIZE));
        const i0: usize = @as(usize, @intFromFloat(s_pos)) & FRAME_MASK;

        if (raw_alias) {
            const v0 = TRANSWAVE[f0][i0];
            const v1 = TRANSWAVE[f1][i0];
            return v0 + (v1 - v0) * f_frac;
        }

        const i1 = (i0 +% 1) & FRAME_MASK;
        const s_frac = s_pos - @floor(s_pos);

        const v0 = TRANSWAVE[f0][i0] + (TRANSWAVE[f0][i1] - TRANSWAVE[f0][i0]) * s_frac;
        const v1 = TRANSWAVE[f1][i0] + (TRANSWAVE[f1][i1] - TRANSWAVE[f1][i0]) * s_frac;
        return v0 + (v1 - v0) * f_frac;
    }

    inline fn evalLine(p_vec: Vec4, dcw_vec: Vec4, wpos_vec: Vec4, shape: CzPdShape, raw_alias: bool) Vec4 {
        var out: Vec4 = undefined;
        inline for (0..4) |lane| {
            const p = p_vec[lane];
            const warped = warpPhase(p, dcw_vec[lane], shape);
            var sig = sampleTranswave(warped, wpos_vec[lane], raw_alias);

            // Apply CZ Resonant Windowing when in res_saw or res_tri mode
            if (shape == .res_saw) {
                sig = (sig - 1.0) * (1.0 - p) + (1.0 - p) * 0.5;
            } else if (shape == .res_tri) {
                const win = 1.0 - @abs(2.0 * p - 1.0);
                sig = (sig - 1.0) * win + win * 0.5;
            }
            out[lane] = sig;
        }
        return out;
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: CzEnvParams,
        dt: f32,
    ) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(p.sustain, 0.0, 1.0));

        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, p.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, p.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;

        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e + (zero - e) * rel_c;

        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));

        atk.* = is_atk;
        env.* = e;
        return e;
    }

    pub fn process(self: *CzTranswave, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        // Global LFO for Transwave scanning
        self.lfo_phase += self.lfo_hz * ctx.sample_time;
        if (self.lfo_phase >= 1.0) self.lfo_phase -= 1.0;
        const lfo_tri: Vec4 = @splat(4.0 * @abs(self.lfo_phase - 0.5) - 1.0);

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const mix2: Vec4 = @splat(std.math.clamp(self.line_mix, 0.0, 1.0));
        const mix1: Vec4 = one - mix2;
        const rm_m: Vec4 = @splat(std.math.clamp(self.ring_mod_mix, 0.0, 1.0));

        const q_steps: Vec4 = @splat(@exp2(std.math.clamp(self.dac_bits, 6.0, 16.0) - 1.0));
        const inv_q_steps: Vec4 = one / q_steps;

        for (0..groups) |g| {
            // 1. Gate, Velocity & Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const vel = if (self.in_velocity.isConnected())
                std.math.clamp(self.in_velocity.readVec(g) * @as(Vec4, @splat(0.1)), zero, one)
            else
                @as(Vec4, @splat(0.85));

            const dcw_e = stepAdsr(&self.dcw_e[g], &self.dcw_atk[g], gate, rising, self.dcw_env, ctx.sample_time);
            const dca_e = stepAdsr(&self.dca_e[g], &self.dca_atk[g], gate, rising, self.dca_env, ctx.sample_time);

            // 2. Advance Dual-Line Phases
            const voct = self.in_voct.readVec(g);
            const f1 = std.math.clamp(c4 * @exp2(voct), min_f, max_f);
            const f2 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.line2_oct + self.line2_detune))), min_f, max_f);

            var p1 = self.p1[g] + f1 * dt_vec;
            p1 -= @floor(p1);
            var p2 = self.p2[g] + f2 * dt_vec;
            p2 -= @floor(p2);

            // Phase-lock on note-on for crisp Casio CZ attack
            self.p1[g] = @select(f32, rising, zero, p1);
            self.p2[g] = @select(f32, rising, zero, p2);

            // 3. Modulated DCW Depth & Transwave Frame Index
            const dcw_val = std.math.clamp(
                @as(Vec4, @splat(self.dcw_base)) +
                    dcw_e * @as(Vec4, @splat(self.dcw_env_amt)) +
                    self.in_dcw_cv.readVec(g) * @as(Vec4, @splat(0.1)),
                zero,
                one,
            );
            const wpos_val = std.math.clamp(
                @as(Vec4, @splat(self.wave_pos)) +
                    dcw_e * @as(Vec4, @splat(self.wave_env_amt)) +
                    lfo_tri * @as(Vec4, @splat(self.wave_lfo_amt)) +
                    self.in_wave_cv.readVec(g) * @as(Vec4, @splat(0.1)),
                zero,
                one,
            );

            // 4. Evaluate Line 1 & Line 2 (PD-Warped Transwaves) + Ring Mod
            const sig1 = evalLine(self.p1[g], dcw_val, wpos_val, self.line1_shape, self.raw_aliasing);
            const sig2 = evalLine(self.p2[g], dcw_val, wpos_val, self.line2_shape, self.raw_aliasing);

            const clean_mix = sig1 * mix1 + sig2 * mix2;
            const ring_sig = sig1 * sig2 * @as(Vec4, @splat(1.4));
            const combined = clean_mix * (one - rm_m) + ring_sig * rm_m;

            // 5. DCA Envelope, Velocity & Ensoniq 12-Bit DAC Quantization
            var out = rack.fastTanh(combined * dca_e * (@as(Vec4, @splat(0.35)) + vel * @as(Vec4, @splat(0.75))));
            out = @round(out * q_steps) * inv_q_steps;

            self.out_audio.writeVec(g, out * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot Hybrid Presets

* **CZ-101 Resonant Acid Bass:** `line1_shape = .res_saw`, `line2_shape = .saw`, `wave_pos = 0.0`, `wave_env_amt = 0.0` (pure CZ cosine), `dcw_base = 0.12`, `dcw_env_amt = 0.85`, `dcw_env = { .attack_s = 0.004, .decay_s = 0.25, .sustain = 0.15, .release_s = 0.2 }`
* **Ensoniq Fizmo / VFX Evolving Glass Pad:** `line1_shape = .double_sine`, `line2_shape = .res_tri`, `line2_oct = 1.0`, `wave_pos = 0.2`, `wave_env_amt = 0.75`, `wave_lfo_amt = 0.25`, `lfo_hz = 0.45`, `dac_bits = 12.0`, `dca_env = { .attack_s = 0.45, .decay_s = 0.8, .sustain = 0.85, .release_s = 1.3 }`
* **Crunchy 12-Bit Ring-Mod Bell:** `line1_shape = .res_saw`, `line2_shape = .pulse`, `line2_oct = 0.585` (fifth), `ring_mod_mix = 0.85`, `raw_aliasing = true`, `dac_bits = 10.0`, `dcw_env.decay_s = 0.40`

The Korg Z1's physical modelling engine, part of its **MOSS (Multi-Oscillator Synthesis System)**, is famous for its expressive, real-time simulations of acoustic instruments. While the exact algorithms are proprietary, we can implement the *types* of models the Z1 offered using established physical modelling techniques like **Karplus-Strong**, **digital waveguides**, and **nonlinear exciters**. 

Below are Zig implementations of the core physical models that define the Z1's sonic character. These are simplified, real-time models designed to capture the essence of each instrument family.

### 🎸 Plucked String Model (Karplus-Strong)
The Z1's plucked string model simulates a guitar or pizzicato violin. The classic Karplus-Strong algorithm is a perfect fit: a noise burst is fed into a delay line with a low-pass filter in the feedback path. 

```zig
const std = @import("std");

pub const KarplusStrong = struct {
    buffer: []f32,
    index: usize,
    feedback: f32,
    damp: f32,

    pub fn init(allocator: std.mem.Allocator, sample_rate: f32, frequency: f32) !KarplusStrong {
        // Delay length = sample_rate / frequency - 0.5 (for the averaging filter)
        const delay_samples = @max(2, @as(usize, @intFromFloat(sample_rate / frequency - 0.5)));
        var buffer = try allocator.alloc(f32, delay_samples);
        // Excite the string with noise.
        for (buffer) |*sample| {
            sample.* = (std.crypto.random.float(f32) * 2.0 - 1.0) * 0.5;
        }
        return .{
            .buffer = buffer,
            .index = 0,
            .feedback = 0.996, // Controls decay time.
            .damp = 0.5,       // Averaging factor for the low-pass filter.
        };
    }

    pub fn deinit(self: *KarplusStrong, allocator: std.mem.Allocator) void {
        allocator.free(self.buffer);
    }

    pub fn process(self: *KarplusStrong) f32 {
        const current = self.buffer[self.index];
        const next_index = (self.index + 1) % self.buffer.len;
        const next = self.buffer[next_index];
        // Low-pass filter (averaging) and feedback.
        const filtered = (current + next) * self.damp * self.feedback;
        self.buffer[self.index] = filtered;
        self.index = next_index;
        return current;
    }
};
```

The `feedback` and `damp` parameters are your primary controls for decay and brightness. The Z1's plucked string model also included parameters for **string dispersion** and **harmonic content**, which you can approximate by adding a short all-pass filter in the feedback loop or by adjusting the initial noise spectrum.

### 🎺 Brass Model (Waveguide with Nonlinear Exciter)
The Z1's brass model family (Brass1/2/3, Horn1/2, ReedBrass) simulated variations in bore shape and length, with parameters for **lip pressure** and **character**. A practical Zig implementation uses a waveguide with a nonlinear exciter to represent the lip-reed interaction.

```zig
pub const BrassModel = struct {
    waveguide: []f32,
    index: usize,
    pressure: f32, // Simulates lip pressure.
    bell_filter: f32,
    bell_coeff: f32,

    pub fn init(allocator: std.mem.Allocator, delay_samples: usize) !BrassModel {
        var waveguide = try allocator.alloc(f32, delay_samples);
        @memset(waveguide, 0.0);
        return .{
            .waveguide = waveguide,
            .index = 0,
            .pressure = 0.7,
            .bell_filter = 0.0,
            .bell_coeff = 0.3, // Controls bell brightness.
        };
    }

    pub fn deinit(self: *BrassModel, allocator: std.mem.Allocator) void {
        allocator.free(self.waveguide);
    }

    pub fn process(self: *BrassModel, breath: f32) f32 {
        const delayed = self.waveguide[self.index];
        // Nonlinear lip excitation: breath pressure minus the returning wave.
        const excitation = std.math.tanh(breath * self.pressure - delayed);
        // Simple bell filter (low-pass) to shape the output.
        self.bell_filter = self.bell_filter + self.bell_coeff * (excitation - self.bell_filter);
        // Feedback into the waveguide with slight loss.
        self.waveguide[self.index] = excitation * 0.99;
        self.index = (self.index + 1) % self.waveguide.len;
        return self.bell_filter;
    }
};
```

The `breath` input acts as the player's air stream. The `pressure` parameter controls how hard the lips press, and the `bell_coeff` shapes the resonant character of the instrument's bell. By varying the waveguide length, you can emulate the different bore shapes of the Z1's brass variants.

### 🪕 Bowed String Model (Waveguide with Friction Excitation)
The Z1's bowed string model, used for sustained, expressive textures, can be approximated with a waveguide and a stick-slip friction exciter.

```zig
pub const BowedString = struct {
    waveguide: []f32,
    index: usize,
    friction: f32, // Controls bow pressure/speed.
    string_damp: f32,

    pub fn init(allocator: std.mem.Allocator, delay_samples: usize) !BowedString {
        var waveguide = try allocator.alloc(f32, delay_samples);
        @memset(waveguide, 0.0);
        return .{
            .waveguide = waveguide,
            .index = 0,
            .friction = 0.8,
            .string_damp = 0.995,
        };
    }

    pub fn deinit(self: *BowedString, allocator: std.mem.Allocator) void {
        allocator.free(self.waveguide);
    }

    pub fn process(self: *BowedString, bow_velocity: f32) f32 {
        const delayed = self.waveguide[self.index];
        // Stick-slip friction model: a simple nonlinearity.
        const excitation = std.math.tanh(bow_velocity * self.friction - delayed * 2.0);
        self.waveguide[self.index] = excitation * self.string_damp;
        self.index = (self.index + 1) % self.waveguide.len;
        return delayed;
    }
};
```

The `bow_velocity` input mimics the player's bow speed. The `friction` parameter adjusts the bow pressure, and `string_damp` controls the sustain of the string.

### 🎷 Reed Model (Waveguide with Nonlinear Bore)
The Z1's reed model is similar in structure to the brass model but often uses a different bore filter and a reed stiffness parameter.

```zig
pub const ReedModel = struct {
    waveguide: []f32,
    index: usize,
    reed_stiffness: f32,
    bore_damp: f32,

    pub fn init(allocator: std.mem.Allocator, delay_samples: usize) !ReedModel {
        var waveguide = try allocator.alloc(f32, delay_samples);
        @memset(waveguide, 0.0);
        return .{
            .waveguide = waveguide,
            .index = 0,
            .reed_stiffness = 0.6,
            .bore_damp = 0.4,
        };
    }

    pub fn deinit(self: *ReedModel, allocator: std.mem.Allocator) void {
        allocator.free(self.waveguide);
    }

    pub fn process(self: *ReedModel, breath: f32) f32 {
        const delayed = self.waveguide[self.index];
        // Reed excitation with stiffness.
        const excitation = std.math.tanh(breath * self.reed_stiffness - delayed);
        // Bore low-pass filter.
        self.waveguide[self.index] = excitation * (1.0 - self.bore_damp) + delayed * self.bore_damp;
        self.index = (self.index + 1) % self.waveguide.len;
        return delayed;
    }
};
```

The `reed_stiffness` parameter controls how easily the reed oscillates, and `bore_damp` shapes the darkness of the bore's resonance, which is key for distinguishing clarinet-like from saxophone-like timbres.

### 🔧 Using These Models in a Polyphonic Context
The Z1 was the first multitimbral physical modelling synth, with **12-voice polyphony** and **two MOSS oscillators per voice**. To build a simple polyphonic voice, you can instantiate multiple model instances and mix their outputs.

```zig
const Voice = struct {
    pluck: KarplusStrong,
    bow: BowedString,
    // ... other models.

    pub fn init(allocator: std.mem.Allocator, sample_rate: f32, frequency: f32) !Voice {
        return .{
            .pluck = try KarplusStrong.init(allocator, sample_rate, frequency),
            .bow = try BowedString.init(allocator, @intFromFloat(sample_rate / frequency)),
        };
    }

    pub fn deinit(self: *Voice, allocator: std.mem.Allocator) void {
        self.pluck.deinit(allocator);
        self.bow.deinit(allocator);
    }

    pub fn process(self: *Voice, bow_velocity: f32) f32 {
        const pluck_signal = self.pluck.process();
        const bow_signal = self.bow.process(bow_velocity);
        // Simple mix.
        return (pluck_signal * 0.7) + (bow_signal * 0.3);
    }
};
```

For a more complete system, you can explore the open-source Zig projects mentioned in the search results, such as **worldsynth** (which includes physical modeling engines for Karplus-Strong, bow, blow, and strike) and **stzlib** (which implements waveguide models inspired by Perry Cook's STK).

These Zig models provide a solid foundation for recreating the Z1's physical modelling spirit. By adjusting parameters like delay length, feedback, and nonlinear excitation curves, you can explore a wide range of realistic and expressive sounds.