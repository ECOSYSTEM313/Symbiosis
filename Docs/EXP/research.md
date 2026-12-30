A **Pitch-Locked Chaotic Attractor** polysynth turns nonlinear differential equations into a playable musical instrument.

Pure chaotic oscillators (like **Chua’s Circuit** and the **Lorenz Attractor**) normally drift in pitch and can't track a keyboard. This **16-voice SIMD** Zig module (`chaos_attractor.zig`) solves that with two mechanisms:

1. **Frequency-Scaled Time-Stepping:** Scales the ODE integration step directly to `in_voct` using 4x oversampled **Heun’s Method (RK2)** so the attractor’s natural limit cycle tracks 1V/oct without numerical blowups.
2. **Injection-Locking:** Injects a reference sine wave (`in_voct`) into the attractor’s state derivative. At low `lock_amt`, the voice is free-running chaos; as you turn `lock_amt` up, the chaotic orbit snaps into **harmonic and subharmonic entrainment** with your keyboard.
3. **Bifurcation Morphing:** Sweeping `chaos` (manually or via the modulation envelope) pushes the circuit smoothly from a pure pitched limit cycle $\to$ period-doubling subharmonics $\to$ full double-scroll / butterfly chaos.

Because each attractor has a 3D state `(x, y, z)`, tapping `x` for Left and `y` for Right gives you **natural stereo phase-orbit width** for free.

---

### Pitch-Locked Chaotic Attractor Polysynth (`chaos_attractor.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const AttractorModel = enum {
    chua,   // Chua's Circuit: woody growls, period-doubling subharmonics, double-scroll chaos
    lorenz, // Lorenz Attractor: breathy, metallic butterfly turbulence & vocal swirls
};

pub const ChaosEnvParams = struct {
    attack_s: f32 = 0.008,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.50,
    release_s: f32 = 0.40,
};

pub const ChaosAttractor = struct {
    // Unique initial seeds per voice so all 16 SIMD lanes start on distinct orbits
    const SEED_X: [4]Vec4 = .{
        .{ 0.11, -0.17, 0.23, -0.13 },
        .{ -0.21, 0.15, -0.19, 0.27 },
        .{ 0.14, -0.25, 0.18, -0.22 },
        .{ -0.16, 0.24, -0.12, 0.20 },
    };

    // --- Attractor & Bifurcation Parameters ---
    model: AttractorModel = .chua,
    oct_offset: f32 = 0.0,       // Octaves (-2 .. +2)
    chaos: f32 = 0.55,           // Bifurcation morph: 0.0 = limit cycle, 0.5 = period-doubling, 1.0 = full chaos
    chaos_env_amt: f32 = 0.35,   // Mod Env -> Bifurcation morph (e.g. chaotic attack settling into tone)
    lock_amt: f32 = 0.45,        // Injection-locking strength (0.0 = free chaos, 1.0 = tight 1V/oct lock)
    lock_env_amt: f32 = 0.0,     // Mod Env -> Injection-lock (negative = loose attack, locked sustain)
    stereo_orbit: f32 = 0.75,    // 0.0 = mono X, 1.0 = X (Left) / Y (Right) stereo phase orbit

    // --- Envelopes (Mod Env: Chaos/Lock, Amp Env: VCA) ---
    mod_env: ChaosEnvParams = .{ .attack_s = 0.010, .decay_s = 0.35, .sustain = 0.20, .release_s = 0.35 },
    amp_env: ChaosEnvParams = .{ .attack_s = 0.008, .decay_s = 0.40, .sustain = 0.80, .release_s = 0.50 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    // 3D Attractor coordinates (x, y, z)
    sx: [rack.SIMD_GROUPS]Vec4 align(64) = SEED_X,
    sy: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.1)} ** rack.SIMD_GROUPS,
    sz: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.1)} ** rack.SIMD_GROUPS,

    // Reference 1V/oct injection-lock oscillator phase
    ref_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // 1-pole DC blocker states (L/R)
    dc_x_l: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_y_l: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_x_r: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_y_r: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Dual ADSR states
    m_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    m_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_chaos_cv: rack.PolyPort = .{}, // ±5V bifurcation CV
    in_lock_cv: rack.PolyPort = .{},  // ±5V injection-lock CV
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: ChaosEnvParams,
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

    /// Piecewise-linear Chua diode nonlinearity: h(x) = m1*x + 0.5*(m0 - m1)*(|x+1| - |x-1|)
    inline fn chuaDiode(x: Vec4) Vec4 {
        const one: Vec4 = @splat(1.0);
        const m1: Vec4 = @splat(-0.7142857);
        const half_diff: Vec4 = @splat(-0.2142857); // 0.5 * (-1.1428571 - -0.7142857)
        return m1 * x + half_diff * (@abs(x + one) - @abs(x - one));
    }

    /// 1-pole DC blocker: y[n] = x[n] - x[n-1] + R * y[n-1]
    inline fn dcBlock(x: Vec4, x_prev: *Vec4, y_prev: *Vec4) Vec4 {
        const r: Vec4 = @splat(0.995);
        const y = x - x_prev.* + r * y_prev.*;
        x_prev.* = x;
        y_prev.* = y;
        return y;
    }

    pub fn process(self: *ChaosAttractor, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_left.channels = channels;
        self.out_right.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const half: Vec4 = @splat(0.5);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const tau_vec: Vec4 = @splat(std.math.tau);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.40);

        const orbit_mix: Vec4 = @splat(std.math.clamp(self.stereo_orbit, 0.0, 1.0));

        for (0..groups) |g| {
            // 1. Gate & Dual Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const me = stepAdsr(&self.m_env[g], &self.m_atk[g], gate, rising, self.mod_env, ctx.sample_time);
            const ae = stepAdsr(&self.a_env[g], &self.a_atk[g], gate, rising, self.amp_env, ctx.sample_time);

            // 2. Pitch, Reference Injection Oscillator & Modulated Controls
            const voct = self.in_voct.readVec(g);
            const freq = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.oct_offset))), min_f, max_f);

            var rp = self.ref_phase[g] + freq * dt_vec;
            rp -= @floor(rp);
            self.ref_phase[g] = @select(f32, rising, zero, rp);

            const chaos_v = std.math.clamp(
                @as(Vec4, @splat(self.chaos)) +
                    me * @as(Vec4, @splat(self.chaos_env_amt)) +
                    self.in_chaos_cv.readVec(g) * @as(Vec4, @splat(0.1)),
                zero,
                one,
            );
            const lock_v = std.math.clamp(
                @as(Vec4, @splat(self.lock_amt)) +
                    me * @as(Vec4, @splat(self.lock_env_amt)) +
                    self.in_lock_cv.readVec(g) * @as(Vec4, @splat(0.1)),
                zero,
                one,
            );

            // Re-seed gently on note-on if an orbit ever collapsed near zero
            var x = @select(f32, rising, SEED_X[g], self.sx[g]);
            var y = @select(f32, rising, @as(Vec4, @splat(0.1)), self.sy[g]);
            var z = @select(f32, rising, @as(Vec4, @splat(0.1)), self.sz[g]);

            const ref_sin = @sin(self.ref_phase[g] * tau_vec);

            // 3. 4x Oversampled Heun's Method (RK2) ODE Integration
            var out_x: Vec4 = zero;
            var out_y: Vec4 = zero;

            if (self.model == .chua) {
                // Chua's Circuit: alpha sweeps 8.2 (limit cycle) -> 15.8 (double-scroll chaos)
                const alpha = @as(Vec4, @splat(8.2)) + chaos_v * @as(Vec4, @splat(7.6));
                const beta: Vec4 = @splat(28.0);
                const inj = ref_sin * lock_v * @as(Vec4, @splat(9.5));

                // Calibrated step size (4 substeps per audio sample, clamped for RK2 stability)
                const h = @min(@as(Vec4, @splat(0.032)), (freq * @as(Vec4, @splat(1.82)) * dt_vec) * @as(Vec4, @splat(0.25)));

                inline for (0..4) |_| {
                    // Predictor (k1)
                    const dx1 = alpha * (y - x - chuaDiode(x)) + inj;
                    const dy1 = x - y + z;
                    const dz1 = -beta * y;

                    const xp = x + h * dx1;
                    const yp = y + h * dy1;
                    const zp = z + h * dz1;

                    // Corrector (k2)
                    const dx2 = alpha * (yp - xp - chuaDiode(xp)) + inj;
                    const dy2 = xp - yp + zp;
                    const dz2 = -beta * yp;

                    x = std.math.clamp(x + half * h * (dx1 + dx2), @as(Vec4, @splat(-6.0)), @as(Vec4, @splat(6.0)));
                    y = std.math.clamp(y + half * h * (dy1 + dy2), @as(Vec4, @splat(-6.0)), @as(Vec4, @splat(6.0)));
                    z = std.math.clamp(z + half * h * (dz1 + dz2), @as(Vec4, @splat(-12.0)), @as(Vec4, @splat(12.0)));
                }

                out_x = x * @as(Vec4, @splat(0.45));
                out_y = y * @as(Vec4, @splat(1.35));
            } else {
                // Lorenz Attractor: rho sweeps 16.0 (pre-chaos) -> 42.0 (intense butterfly turbulence)
                const sigma: Vec4 = @splat(10.0);
                const rho = @as(Vec4, @splat(16.0)) + chaos_v * @as(Vec4, @splat(26.0));
                const beta: Vec4 = @splat(2.6666667);
                const inj = ref_sin * lock_v * @as(Vec4, @splat(65.0));

                const h = @min(@as(Vec4, @splat(0.012)), (freq * @as(Vec4, @splat(0.76)) * dt_vec) * @as(Vec4, @splat(0.25)));

                inline for (0..4) |_| {
                    const dx1 = sigma * (y - x) + inj;
                    const dy1 = x * (rho - z) - y;
                    const dz1 = x * y - beta * z;

                    const xp = x + h * dx1;
                    const yp = y + h * dy1;
                    const zp = z + h * dz1;

                    const dx2 = sigma * (yp - xp) + inj;
                    const dy2 = xp * (rho - zp) - yp;
                    const dz2 = xp * yp - beta * zp;

                    x = std.math.clamp(x + half * h * (dx1 + dx2), @as(Vec4, @splat(-45.0)), @as(Vec4, @splat(45.0)));
                    y = std.math.clamp(y + half * h * (dy1 + dy2), @as(Vec4, @splat(-45.0)), @as(Vec4, @splat(45.0)));
                    z = std.math.clamp(z + half * h * (dz1 + dz2), @as(Vec4, @splat(-5.0)), @as(Vec4, @splat(85.0)));
                }

                out_x = x * @as(Vec4, @splat(0.055));
                out_y = y * @as(Vec4, @splat(0.055));
            }

            self.sx[g] = x;
            self.sy[g] = y;
            self.sz[g] = z;

            // 4. DC Block, Stereo Orbit Blend & VCA (±5V)
            const l_clean = dcBlock(out_x, &self.dc_x_l[g], &self.dc_y_l[g]);
            const r_clean = dcBlock(out_y, &self.dc_x_r[g], &self.dc_y_r[g]);

            const sig_l = rack.fastTanh(l_clean * ae * @as(Vec4, @splat(1.2)));
            const sig_r = rack.fastTanh((l_clean * (one - orbit_mix) + r_clean * orbit_mix) * ae * @as(Vec4, @splat(1.2)));

            self.out_left.writeVec(g, sig_l * @as(Vec4, @splat(rack.AUDIO_PEAK)));
            self.out_right.writeVec(g, sig_r * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot Presets

* **Subharmonic Chua Bass:** `model = .chua`, `oct_offset = -1.0`, `chaos = 0.42` (period-doubling sweet spot), `chaos_env_amt = 0.45`, `lock_amt = 0.65`, `mod_env = { .attack_s = 0.004, .decay_s = 0.18, .sustain = 0.1, .release_s = 0.2 }` — starts with a gritty chaotic growl on the attack and locks into a fat subharmonic bass.
* **Breathy Lorenz Butterfly Pad:** `model = .lorenz`, `chaos = 0.55`, `lock_amt = 0.35`, `stereo_orbit = 1.0`, `amp_env = { .attack_s = 0.45, .decay_s = 0.8, .sustain = 0.85, .release_s = 1.4 }` — wide, swirling, semi-pitched stereo turbulence.
* **Bifurcation Lead (Loose Attack $\to$ Locked Sustain):** `model = .chua`, `chaos = 0.78`, `lock_amt = 0.70`, `lock_env_amt = -0.60`, `mod_env.decay_s = 0.12` — every note blooms out of raw chaos and snaps into pitch.


**Pulsar Synthesis** (Curtis Roads) and **FOF — Formant-Wave-Function** (Xavier Rodet, IRCAM) both generate resonant vocal and metallic formants *without a traditional filter*. Instead of filtering a continuous oscillator, each fundamental cycle fires a windowed **pulsaret** followed by a variable silence gap:

* **Variable Pulsaret Duty Cycle:** Compressing the pulsaret window (`duty` $\to 0.05$) raises the formant frequency directly in the time domain.
* **True FOF Mode vs. Ratio Pulsar Mode:** In **Ratio Mode**, the pulsaret carrier tracks the keyboard (`f0 * formant_ratio`); in **Fixed-Hz FOF Mode**, the carrier stays anchored to a fixed formant frequency (`formant_hz`), producing realistic vocal vowels across the entire keyboard.
* **Comptime Window LUTs:** Four 256-point windows (`hann`, `gaussian`, `fof_exp`, `tukey`) generated at `comptime` shape the spectral sidelobes and formant bandwidth.
* **Stochastic Pulse Masking & Stereo Scatter:** A per-lane `xorshift32` PRNG probabilistically drops individual pulses (`mask_prob`) for rhythmic subharmonic grit and scatters surviving pulsarets across the stereo field (`stereo_scatter`).

---

### 16-Voice SIMD Pulsar + FOF Microsound Engine (`pulsar_fof.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const PulsarWindow = enum(u2) {
    hann,     // Classic smooth cosine bell
    gaussian, // Ultra-clean formant peak, minimal spectral sidelobes
    fof_exp,  // IRCAM FOF: crisp cosine attack skirt + exponential decay tail
    tukey,    // Flat-top window with rounded edges (bright, punchy)
};

pub const PulsaretWave = enum {
    sine,    // Pure FOF / Pulsar formant carrier
    fm_bell, // 2-op phase-modulated pulsaret for metallic/alien microsound
    saw_sin, // Harmonics-rich saw/sine blend inside the window
};

pub const PulsarEnvParams = struct {
    attack_s: f32 = 0.008,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.55,
    release_s: f32 = 0.40,
};

pub const PulsarFof = struct {
    const WIN_SIZE: usize = 256;
    const WIN_MASK: usize = WIN_SIZE - 1;

    // --- Comptime Window LUTs (4 x 256 floats = 4 KB, fits in L1 cache) ---
    const WINDOWS: [4][WIN_SIZE]f32 = blk: {
        @setEvalBranchQuota(50000);
        var tbl: [4][WIN_SIZE]f32 = undefined;
        for (0..WIN_SIZE) |i| {
            const x = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(WIN_SIZE - 1));

            // 0: Hann
            tbl[0][i] = @floatCast(0.5 * (1.0 - @cos(std.math.tau * x)));

            // 1: Gaussian (sigma = 0.17)
            const g_arg = (x - 0.5) / 0.17;
            tbl[1][i] = @floatCast(@exp(-0.5 * g_arg * g_arg));

            // 2: IRCAM FOF Exponential Skirt (fast 10% cosine rise, exponential decay)
            const rise = if (x < 0.10) 0.5 * (1.0 - @cos(std.math.pi * (x / 0.10))) else 1.0;
            const decay = @exp(-5.2 * x);
            tbl[2][i] = @floatCast(rise * decay);

            // 3: Tukey (alpha = 0.4)
            const tukey = if (x < 0.2)
                0.5 * (1.0 - @cos(std.math.pi * (x / 0.2)))
            else if (x > 0.8)
                0.5 * (1.0 - @cos(std.math.pi * ((1.0 - x) / 0.2)))
            else
                1.0;
            tbl[3][i] = @floatCast(tukey);
        }
        break :blk tbl;
    };

    // Unique per-lane PRNG seeds for independent stochastic pulse masking
    const RNG_SEEDS: [4]@Vector(4, u32) = .{
        .{ 0x1357_9BDF, 0x2468_ACE1, 0x9E37_79B9, 0x85EB_CA6B },
        .{ 0xC2B2_AE35, 0x27D4_EB2F, 0x1656_67B1, 0xD3A2_646C },
        .{ 0xFD70_46C5, 0xB55A_4F09, 0x4A39_B70D, 0x12F3_5E7B },
        .{ 0x7F4A_7C15, 0x6C62_272E, 0xE703_7ED1, 0x3C6E_F372 },
    };

    // --- Pulsar & FOF Parameters ---
    window: PulsarWindow = .fof_exp,
    wave: PulsaretWave = .sine,
    oct_offset: f32 = 0.0,

    // Duty cycle (0.04 .. 1.0): smaller duty = narrower pulsaret = higher formant
    duty: f32 = 0.35,
    duty_env_amt: f32 = -0.22,   // Negative = tighter, brighter formant on attack

    // Formant carrier settings
    fof_fixed_formant: bool = false, // False = ratio to f0 (Pulsar), True = fixed Hz (IRCAM FOF)
    formant_ratio: f32 = 2.0,        // Cycles of carrier per pulsaret in Ratio mode (1.0 .. 12.0)
    formant_hz: f32 = 950.0,         // Fixed formant frequency in FOF mode (150 .. 6000 Hz)
    formant_env_oct: f32 = 1.8,      // Mod Env -> Formant pitch sweep (octaves)
    fm_index: f32 = 0.85,            // Used when wave == .fm_bell

    // Stochastic Pulse Masking & Stereo Microsound Scatter
    mask_prob: f32 = 0.0,        // 0.0 = every pulse fires, 0.5 = 50% randomly muted
    stereo_scatter: f32 = 0.45,  // Random per-pulse stereo panning (0.0 = center, 1.0 = full L/R)

    // --- Envelopes ---
    mod_env: PulsarEnvParams = .{ .attack_s = 0.012, .decay_s = 0.40, .sustain = 0.30, .release_s = 0.35 },
    amp_env: PulsarEnvParams = .{ .attack_s = 0.008, .decay_s = 0.45, .sustain = 0.80, .release_s = 0.50 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    fund_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    pulse_active: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(true)} ** rack.SIMD_GROUPS,
    pulse_pan: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    rng: [rack.SIMD_GROUPS]@Vector(4, u32) = RNG_SEEDS,

    // Dual ADSR States
    m_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    m_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_duty_cv: rack.PolyPort = .{},    // ±5V CV into pulsaret duty cycle
    in_formant_cv: rack.PolyPort = .{}, // ±5V CV into formant frequency (1V/oct)
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn stepXorshift(state: *@Vector(4, u32)) Vec4 {
        var x = state.*;
        x ^= x << @as(@Vector(4, u5), @splat(13));
        x ^= x >> @as(@Vector(4, u5), @splat(17));
        x ^= x << @as(@Vector(4, u5), @splat(5));
        state.* = x;

        var out: Vec4 = undefined;
        inline for (0..4) |lane| {
            // Normalize u32 -> [0.0, 1.0)
            out[lane] = @as(f32, @floatFromInt(x[lane] >> 8)) * (1.0 / 16777216.0);
        }
        return out;
    }

    inline fn sampleWindow(win: PulsarWindow, u_vec: Vec4) Vec4 {
        const w_idx: usize = @intFromEnum(win);
        var out: Vec4 = undefined;
        inline for (0..4) |lane| {
            const pos = std.math.clamp(u_vec[lane], 0.0, 0.9999) * @as(f32, @floatFromInt(WIN_SIZE - 1));
            const i0: usize = @intFromFloat(pos);
            const i1: usize = @min(WIN_SIZE - 1, i0 + 1);
            const frac = pos - @as(f32, @floatFromInt(i0));
            const a = WINDOWS[w_idx][i0];
            const b = WINDOWS[w_idx][i1];
            out[lane] = a + (b - a) * frac;
        }
        return out;
    }

    inline fn stepAdsr(
        env: *Vec4,
        atk: *@Vector(4, bool),
        gate: @Vector(4, bool),
        rising: @Vector(4, bool),
        p: PulsarEnvParams,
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

    pub fn process(self: *PulsarFof, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_left.channels = channels;
        self.out_right.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const half: Vec4 = @splat(0.5);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const tau_vec: Vec4 = @splat(std.math.tau);
        const min_f: Vec4 = @splat(12.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.42);

        const mask_thresh: Vec4 = @splat(std.math.clamp(self.mask_prob, 0.0, 0.98));
        const scatter: Vec4 = @splat(std.math.clamp(self.stereo_scatter, 0.0, 1.0));

        for (0..groups) |g| {
            // 1. Gate & Dual Envelopes
            const gate = if (self.in_gate.isConnected())
                self.in_gate.readVec(g) >= one
            else
                @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const me = stepAdsr(&self.m_env[g], &self.m_atk[g], gate, rising, self.mod_env, ctx.sample_time);
            const ae = stepAdsr(&self.a_env[g], &self.a_atk[g], gate, rising, self.amp_env, ctx.sample_time);

            // 2. Fundamental Pulsar Period Phase
            const voct = self.in_voct.readVec(g);
            const f0 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.oct_offset))), min_f, max_f);

            const p_raw = self.fund_phase[g] + f0 * dt_vec;
            const wrapped = (p_raw >= one) | rising;
            const p_next = @select(f32, rising, zero, p_raw - @floor(p_raw));
            self.fund_phase[g] = p_next;

            // 3. Stochastic Pulse Masking & Stereo Scatter (evaluated on period wrap)
            const r1 = stepXorshift(&self.rng[g]);
            const r2 = stepXorshift(&self.rng[g]);
            const next_active = r1 >= mask_thresh;
            const next_pan = (r2 * two - one) * scatter;

            const active = @select(bool, wrapped, next_active, self.pulse_active[g]);
            const pan = @select(f32, wrapped, next_pan, self.pulse_pan[g]);
            self.pulse_active[g] = active;
            self.pulse_pan[g] = pan;

            // 4. Variable Pulsaret Duty Cycle & Window Lookup
            const duty_v = std.math.clamp(
                @as(Vec4, @splat(self.duty)) +
                    me * @as(Vec4, @splat(self.duty_env_amt)) +
                    self.in_duty_cv.readVec(g) * @as(Vec4, @splat(0.08)),
                @as(Vec4, @splat(0.04)),
                one,
            );

            const in_pulse = (p_next < duty_v) & active;
            const u = std.math.clamp(p_next / duty_v, zero, one); // Normalized pulsaret phase [0, 1]
            const win_amp = @select(f32, in_pulse, sampleWindow(self.window, u), zero);

            // 5. Pulsaret Carrier (Ratio Pulsar Mode vs. Fixed-Hz IRCAM FOF Mode)
            const f_mod = @exp2(me * @as(Vec4, @splat(self.formant_env_oct)) + self.in_formant_cv.readVec(g));
            const carrier_cycles = if (self.fof_fixed_formant) blk: {
                // Fixed-Hz FOF: carrier phase = (f_formant / f0) * fund_phase
                const f_form = std.math.clamp(@as(Vec4, @splat(self.formant_hz)) * f_mod, @as(Vec4, @splat(80.0)), max_f);
                break :blk (f_form / f0) * p_next;
            } else blk: {
                // Ratio Pulsar: carrier runs at formant_ratio cycles inside the pulsaret window
                const mult = std.math.clamp(@as(Vec4, @splat(self.formant_ratio)) * f_mod, @as(Vec4, @splat(0.5)), @as(Vec4, @splat(24.0)));
                break :blk u * mult;
            };

            const carrier: Vec4 = switch (self.wave) {
                .sine => @sin(carrier_cycles * tau_vec),
                .fm_bell => blk: {
                    const mod = @sin(carrier_cycles * @as(Vec4, @splat(2.414)) * tau_vec) * @as(Vec4, @splat(self.fm_index));
                    break :blk @sin((carrier_cycles + mod) * tau_vec);
                },
                .saw_sin => blk: {
                    const frac = carrier_cycles - @floor(carrier_cycles);
                    const saw = two * frac - one;
                    const sin_v = @sin(carrier_cycles * tau_vec);
                    break :blk (saw + sin_v) * half;
                },
            };

            // 6. VCA & Per-Pulse Stereo Panning (±5V)
            const mono = rack.fastTanh(carrier * win_amp * ae * @as(Vec4, @splat(1.25)));
            const gain_l = @sqrt(std.math.clamp(half * (one - pan), zero, one)) * @as(Vec4, @splat(1.4142));
            const gain_r = @sqrt(std.math.clamp(half * (one + pan), zero, one)) * @as(Vec4, @splat(1.4142));

            self.out_left.writeVec(g, mono * gain_l * @as(Vec4, @splat(rack.AUDIO_PEAK)));
            self.out_right.writeVec(g, mono * gain_r * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot Microsound Presets

* **IRCAM FOF Vocal Choir:** `fof_fixed_formant = true`, `window = .fof_exp`, `wave = .sine`, `formant_hz = 750.0` (warm "Ah" vowel), `duty = 0.45`, `formant_env_oct = 0.6`, `mask_prob = 0.0`, `amp_env = { .attack_s = 0.25, .decay_s = 0.6, .sustain = 0.85, .release_s = 0.9 }`
* **Elastic Techno Pulsar Acid:** `fof_fixed_formant = false`, `window = .gaussian`, `wave = .saw_sin`, `duty = 0.55`, `duty_env_amt = -0.45`, `formant_ratio = 2.0`, `formant_env_oct = 2.2`, `mod_env.decay_s = 0.22`
* **Stochastic Glitch Percussion / Insect Swarm:** `fof_fixed_formant = false`, `window = .tukey`, `wave = .fm_bell`, `fm_index = 1.6`, `duty = 0.14`, `mask_prob = 0.42`, `stereo_scatter = 0.95`

**Scanned Synthesis** (Bill Verplank, Max Mathews, and Rob Shaw, 2000) separates *timbral evolution* from *pitch*. Instead of running a physical model at audio rate, you simulate a **64-mass spring-damper ring** at a slow, tactile sub-audio rate (~15–150 Hz) where you can physically pluck, strike, or bow it—then **scan** the ring's spatial displacement at audio rate (`in_voct`) as a continuously morphing wavetable.

Key design details in `scanned_synth.zig`:

* **L1-Resident 16-Voice Physics:** All 16 voices' 64-mass rings (`pos` and `vel`) occupy only **8 KB total** (`align(64)`), updating every 16 audio samples via symplectic Euler integration with a centering spring to prevent DC drift.
* **Pluck / Hammer & Stick-Slip Bow Exciters:** On note-on, a raised-cosine spatial impulse strikes or plucks the ring; while the gate is held, an optional **Helmholtz stick-slip bow** continuously injects nonlinear friction energy at `bow_pos`.
* **Dual-Tap Stereo Scanning:** Reading the same physical ring with a phase-offset second scanner (`stereo_offset`) using **4-point Hermite interpolation** produces lush, organic stereo width with zero extra physics cost.

---

### 16-Voice Scanned Synthesis Polysynth (`scanned_synth.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const ScannedExciter = enum {
    pluck,     // Displaces mass positions (bright, guitar/rubber-band snap)
    hammer,    // Injects velocity impulse (warm, piano/mallet bloom)
    bow,       // Continuous stick-slip friction while gate is held
    pluck_bow, // Initial pluck followed by sustained bowing
};

pub const ScannedEnvParams = struct {
    attack_s: f32 = 0.008,
    decay_s: f32 = 0.45,
    sustain: f32 = 0.75,
    release_s: f32 = 0.60,
};

pub const ScannedSynth = struct {
    pub const NUM_MASSES: usize = 64;
    const MASS_MASK: usize = NUM_MASSES - 1;
    const PHYS_DIV: u8 = 16; // Update mass-spring physics every 16 audio samples (~3 kHz at 48 kHz)

    // --- Physical Ring Parameters ---
    stiffness: f32 = 0.28,       // Spring tension between neighbors (0.02 .. 0.48; higher = faster morph)
    damping: f32 = 0.018,        // Velocity friction (0.001 .. 0.15; lower = longer harmonic animation)
    centering: f32 = 0.012,      // Restoring spring to 0.0 (prevents ring DC drift & adds elastic bounce)
    nonlinearity: f32 = 0.25,    // Cubic Duffing spring stiffness (0.0 = linear, 1.0 = metallic/woody)

    // --- Exciter Parameters ---
    exciter: ScannedExciter = .pluck_bow,
    strike_pos: f32 = 0.25,      // Normalized ring position (0.0 .. 1.0)
    strike_width: f32 = 0.18,    // Spatial width of hammer/pluck (0.05 .. 0.5)
    strike_force: f32 = 0.90,    // Initial strike/pluck amplitude
    bow_pos: f32 = 0.62,         // Normalized bow contact point (0.0 .. 1.0)
    bow_force: f32 = 0.35,       // Stick-slip friction force (0.0 .. 1.0)
    bow_vel: f32 = 0.42,         // Target bow speed

    // --- Audio-Rate Scanner & Output ---
    oct_offset: f32 = 0.0,
    stereo_offset: f32 = 0.25,   // Phase offset between Left & Right scanners (0.0 .. 0.5)
    amp_env: ScannedEnvParams = .{},

    // --- 16-Voice Physical State (64-byte aligned, 8 KB total -> L1 cache) ---
    pos: [16][NUM_MASSES]f32 align(64) = .{.{0.0} ** NUM_MASSES} ** 16,
    vel: [16][NUM_MASSES]f32 align(64) = .{.{0.0} ** NUM_MASSES} ** 16,
    phys_tick: u8 = 0,

    // --- 16-Voice SIMD Scanner, DC Blocker & VCA State ---
    scan_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_x_l: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_y_l: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_x_r: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_y_r: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{},
    in_stiff_cv: rack.PolyPort = .{}, // ±5V CV into spring stiffness
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    /// 4-point Hermite interpolation around the circular 64-mass ring.
    inline fn scanHermite(ring: *const [NUM_MASSES]f32, phase: f32) f32 {
        const p = phase - @floor(phase);
        const scaled = p * @as(f32, @floatFromInt(NUM_MASSES));
        const i0: usize = @as(usize, @intFromFloat(scaled)) & MASS_MASK;
        const frac = scaled - @floor(scaled);

        const im1 = (i0 -% 1) & MASS_MASK;
        const i1 = (i0 +% 1) & MASS_MASK;
        const i2 = (i0 +% 2) & MASS_MASK;

        const xm1 = ring[im1];
        const x0 = ring[i0];
        const x1 = ring[i1];
        const x2 = ring[i2];

        const c0 = x0;
        const c1 = 0.5 * (x1 - xm1);
        const c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
        const c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);

        return ((c3 * frac + c2) * frac + c1) * frac + c0;
    }

    inline fn dcBlock(x: Vec4, x_prev: *Vec4, y_prev: *Vec4) Vec4 {
        const r: Vec4 = @splat(0.995);
        const y = x - x_prev.* + r * y_prev.*;
        x_prev.* = x;
        y_prev.* = y;
        return y;
    }

    /// Injects a raised-cosine spatial pluck or hammer strike into voice `v`.
    fn exciteStrike(self: *ScannedSynth, v: usize, amp: f32) void {
        const center = std.math.clamp(self.strike_pos, 0.0, 1.0) * @as(f32, @floatFromInt(NUM_MASSES));
        const half_w = @max(1.5, std.math.clamp(self.strike_width, 0.04, 0.5) * @as(f32, @floatFromInt(NUM_MASSES)) * 0.5);

        for (0..NUM_MASSES) |i| {
            // Circular shortest distance on the 64-mass ring
            var dist = @abs(@as(f32, @floatFromInt(i)) - center);
            if (dist > 32.0) dist = 64.0 - dist;

            if (dist < half_w) {
                const win = 0.5 * (1.0 + @cos(std.math.pi * (dist / half_w)));
                if (self.exciter == .pluck or self.exciter == .pluck_bow) {
                    self.pos[v][i] = std.math.clamp(self.pos[v][i] * 0.25 + win * amp, -2.0, 2.0);
                    self.vel[v][i] *= 0.25;
                } else if (self.exciter == .hammer) {
                    self.vel[v][i] = std.math.clamp(self.vel[v][i] + win * amp * 0.65, -2.0, 2.0);
                }
            }
        }
    }

    /// Steps the 64-mass spring-damper ring for voice `v` (Symplectic Euler + Stick-Slip Bow).
    fn stepPhysics(self: *ScannedSynth, v: usize, gate_held: bool, eff_stiff: f32) void {
        const k = std.math.clamp(eff_stiff, 0.01, 0.46);
        const damp = std.math.clamp(self.damping, 0.0005, 0.25);
        const cent = std.math.clamp(self.centering, 0.001, 0.15);
        const nl = std.math.clamp(self.nonlinearity, 0.0, 1.0) * 0.18;

        const bow_active = gate_held and (self.exciter == .bow or self.exciter == .pluck_bow) and self.bow_force > 0.001;
        const bow_idx: usize = @as(usize, @intFromFloat(std.math.clamp(self.bow_pos, 0.0, 0.999) * @as(f32, @floatFromInt(NUM_MASSES)))) & MASS_MASK;

        const p_arr = &self.pos[v];
        const v_arr = &self.vel[v];

        // 1. Compute forces & update velocities
        for (0..NUM_MASSES) |i| {
            const p = p_arr[i];
            const p_l = p_arr[(i -% 1) & MASS_MASK];
            const p_r = p_arr[(i +% 1) & MASS_MASK];

            const laplacian = p_l + p_r - 2.0 * p;
            // Linear + optional cubic Duffing spring force
            var force = k * laplacian - cent * p - nl * (p * p * p) - damp * v_arr[i];

            // Stick-slip bow friction applied across 3 adjacent masses around bow_idx
            if (bow_active) {
                const d_idx = @min((i -% bow_idx) & MASS_MASK, (bow_idx -% i) & MASS_MASK);
                if (d_idx <= 1) {
                    const weight: f32 = if (d_idx == 0) 1.0 else 0.5;
                    const dv = self.bow_vel - v_arr[i];
                    // Helmholtz-style stick-slip friction curve
                    force += weight * self.bow_force * 0.22 * dv * @exp(-2.8 * dv * dv);
                }
            }

            v_arr[i] = std.math.clamp(v_arr[i] + force, -2.5, 2.5);
        }

        // 2. Update positions
        for (0..NUM_MASSES) |i| {
            p_arr[i] = std.math.clamp(p_arr[i] + v_arr[i], -2.5, 2.5);
        }
    }

    pub fn process(self: *ScannedSynth, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_left.channels = channels;
        self.out_right.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const min_f: Vec4 = @splat(14.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const a_atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.001, self.amp_env.attack_s * 0.45)));
        const a_dec_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.amp_env.decay_s * 0.35)));
        const a_rel_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.amp_env.release_s * 0.35)));
        const a_sus: Vec4 = @splat(std.math.clamp(self.amp_env.sustain, 0.0, 1.0));

        const do_phys = (self.phys_tick == 0);
        self.phys_tick = (self.phys_tick +% 1) % PHYS_DIV;
        const st_off = std.math.clamp(self.stereo_offset, 0.0, 0.5);

        for (0..groups) |g| {
            // 1. Gate, Velocity & Amp ADSR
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

            var is_atk = (self.a_atk[g] | rising) & gate;
            var ae = self.a_env[g];
            ae = @select(f32, is_atk, @min(one, ae + (@as(Vec4, @splat(1.05)) - ae) * a_atk_c), @select(f32, gate, ae + (a_sus - ae) * a_dec_c, ae * (one - a_rel_c)));
            self.a_atk[g] = is_atk & (ae < @as(Vec4, @splat(0.995)));
            self.a_env[g] = ae;

            // 2. Exciter Strikes & Sub-Audio Physics Step
            const stiff_cv = self.in_stiff_cv.readVec(g) * @as(Vec4, @splat(0.05));
            inline for (0..4) |lane| {
                const v_idx = g * 4 + lane;
                if (v_idx < channels) {
                    if (rising[lane] and self.exciter != .bow) {
                        self.exciteStrike(v_idx, self.strike_force * (0.35 + 0.65 * vel[lane]));
                    }
                    if (do_phys) {
                        self.stepPhysics(v_idx, gate[lane], self.stiffness + stiff_cv[lane]);
                    }
                }
            }

            // 3. Audio-Rate Wavetable Scanning (Dual-Tap Stereo Hermite)
            const voct = self.in_voct.readVec(g);
            const freq = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.oct_offset))), min_f, max_f);

            var p = self.scan_phase[g] + freq * dt_vec;
            p -= @floor(p);
            self.scan_phase[g] = p;

            var raw_l: Vec4 = zero;
            var raw_r: Vec4 = zero;
            inline for (0..4) |lane| {
                const v_idx = g * 4 + lane;
                if (v_idx < channels) {
                    raw_l[lane] = scanHermite(&self.pos[v_idx], p[lane]);
                    raw_r[lane] = scanHermite(&self.pos[v_idx], p[lane] + st_off);
                }
            }

            // 4. DC Block, VCA & Soft Saturation (±5V)
            const clean_l = dcBlock(raw_l, &self.dc_x_l[g], &self.dc_y_l[g]);
            const clean_r = dcBlock(raw_r, &self.dc_x_r[g], &self.dc_y_r[g]);

            const out_l = rack.fastTanh(clean_l * ae * @as(Vec4, @splat(1.35)));
            const out_r = rack.fastTanh(clean_r * ae * @as(Vec4, @splat(1.35)));

            self.out_left.writeVec(g, out_l * @as(Vec4, @splat(rack.AUDIO_PEAK)));
            self.out_right.writeVec(g, out_r * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Sweet-Spot Scanned Synthesis Presets

* **Bowed Rubber-Band Cello Pad:** `exciter = .bow`, `stiffness = 0.18`, `damping = 0.015`, `centering = 0.008`, `nonlinearity = 0.15`, `bow_force = 0.55`, `bow_vel = 0.45`, `stereo_offset = 0.25`, `amp_env = { .attack_s = 0.25, .decay_s = 0.6, .sustain = 0.85, .release_s = 1.2 }`
* **Plucked Elastic Bass:** `exciter = .pluck`, `oct_offset = -1.0`, `stiffness = 0.36`, `damping = 0.025`, `strike_width = 0.12`, `nonlinearity = 0.45`, `amp_env = { .attack_s = 0.004, .decay_s = 0.40, .sustain = 0.15, .release_s = 0.30 }`
* **Struck Metallic Membrane:** `exciter = .hammer`, `stiffness = 0.44`, `damping = 0.006`, `centering = 0.035`, `nonlinearity = 0.85`, `strike_width = 0.08`, `stereo_offset = 0.33`


Pairing a **Buchla 259 / Serge West Coast Wavefolder** with a **4-Mode Banded Waveguide** (Georg Essl & Perry Cook) bridges analog harmonic folding with physical percussion modeling.

Instead of a single delay line, the Banded Waveguide splits the signal into **4 parallel bandpass-filtered delay lines** tuned to the exact inharmonic resonant modes of a bar, plate, or bell. Because all 4 modes of a voice pack into a single `@Vector(4, f32)` (`Vec4`), one SIMD pass computes all 4 physical modes—bandpass filtering, damping, and feedback—simultaneously.

Below is a zero-allocation, 16-voice polyphonic Zig implementation (`wavefolder_banded_wg.zig`) that plugs directly into `rack.zig`.

---

### West Coast Wavefolder $\to$ 4-Mode Banded Waveguide (`wavefolder_banded_wg.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const ResonatorGeometry = enum {
    uniform_bar,  // Marimba / vibraphone bar: 1.0, 2.756, 5.404, 8.933
    metal_plate,  // Buchla bell / struck plate: 1.0, 1.59, 2.14, 2.65
    tubular_bell, // Chime / titanium pipe: 1.0, 2.0, 2.76, 4.07
    harmonic,     // Plucked / overblown string: 1.0, 2.0, 3.0, 4.0
};

pub const WavefolderBandedWg = struct {
    pub const MAX_VOICES: usize = 16;
    const DELAY_SIZE: usize = 1024; // Supports fundamentals down to ~47 Hz at 48 kHz
    const DELAY_MASK: usize = DELAY_SIZE - 1;

    // Mode frequency ratios for each physical geometry (packed into Vec4)
    fn modeRatios(geo: ResonatorGeometry) Vec4 {
        return switch (geo) {
            .uniform_bar => .{ 1.0, 2.756, 5.404, 8.933 },
            .metal_plate => .{ 1.0, 1.59, 2.14, 2.65 },
            .tubular_bell => .{ 1.0, 2.0, 2.76, 4.07 },
            .harmonic => .{ 1.0, 2.0, 3.0, 4.0 },
        };
    }

    // --- West Coast Exciter & Wavefolder Parameters ---
    oct_offset: f32 = 0.0,
    fold_drive: f32 = 2.8,      // Wavefolder gain (1.0 = clean sine .. 6.5 = dense Buchla folding)
    fold_symmetry: f32 = 0.18,  // Asymmetric DC bias before folding (adds even harmonics)
    exciter_fm_ratio: f32 = 1.414, // Complex oscillator modulator ratio
    exciter_fm_index: f32 = 0.45,  // Linear FM depth on strike
    strike_decay_s: f32 = 0.035,   // Vactrol-style LPG strike burst duration
    mallet_click: f32 = 0.25,      // Short noise transient mixed into the wavefolder

    // --- 4-Mode Banded Waveguide Parameters ---
    geometry: ResonatorGeometry = .metal_plate,
    mode_spread: f32 = 1.0,     // Stretches/compresses inharmonicity (0.5 .. 1.5)
    decay: f32 = 0.992,         // Base loop feedback (0.85 .. 0.9985)
    brightness: f32 = 0.70,     // High-mode damping balance (0.0 = woody, 1.0 = glassy metal)
    mode_q: f32 = 18.0,         // Bandpass selectivity per mode (6.0 .. 40.0)
    exciter_mix: f32 = 0.22,    // Direct wavefolder bleed mixed with resonator output
    stereo_width: f32 = 0.75,   // Pans modes [0,2] Left and [1,3] Right

    // --- Per-Voice State (64-byte aligned, zero heap allocation) ---
    // Delay lines stored as [voice][sample]Vec4 so all 4 modes are contiguous in one SIMD load
    delay_buf: [MAX_VOICES][DELAY_SIZE]Vec4 align(64) = .{.{@splat(0.0)} ** DELAY_SIZE} ** MAX_VOICES,
    write_idx: [MAX_VOICES]usize = .{0} ** MAX_VOICES,

    // 4-Mode TPT Bandpass SVF states (one Vec4 per voice = all 4 modes in parallel)
    bp_ic1: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,
    bp_ic2: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,

    // Exciter Oscillator & Vactrol Strike State
    car_phase: [MAX_VOICES]f32 = .{0.0} ** MAX_VOICES,
    mod_phase: [MAX_VOICES]f32 = .{0.0} ** MAX_VOICES,
    strike_env: [MAX_VOICES]f32 = .{0.0} ** MAX_VOICES,
    click_env: [MAX_VOICES]f32 = .{0.0} ** MAX_VOICES,
    gate_prev: [MAX_VOICES]bool = .{false} ** MAX_VOICES,

    rng_state: u32 = 0xB259_40DE,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{},
    in_fold_cv: rack.PolyPort = .{}, // ±5V CV into wavefolder drive
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn nextNoise(self: *WavefolderBandedWg) f32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        return (@as(f32, @floatFromInt(x)) * (2.0 / 4294967295.0)) - 1.0;
    }

    /// Buchla 259-inspired 2-stage sine wavefolder with asymmetric bias.
    inline fn wavefold(x: f32, drive: f32, sym: f32) f32 {
        const s1 = @sin((x * drive + sym) * std.math.pi * 0.5);
        const s2 = @sin((s1 * 1.45 - sym * 0.5) * std.math.pi * 0.5);
        return std.math.tanh(s2 * 1.2);
    }

    /// Reads 4 independent fractional delay lengths in parallel for one voice.
    inline fn readDelay4(buf: *const [DELAY_SIZE]Vec4, w_idx: usize, delays: Vec4) Vec4 {
        var out: Vec4 = undefined;
        inline for (0..4) |m| {
            const d = std.math.clamp(delays[m], 2.0, @as(f32, @floatFromInt(DELAY_SIZE - 2)));
            const i_part: usize = @intFromFloat(d);
            const frac = d - @as(f32, @floatFromInt(i_part));
            const idx0 = (w_idx -% i_part) & DELAY_MASK;
            const idx1 = (idx0 -% 1) & DELAY_MASK;
            const a = buf[idx0][m];
            const b = buf[idx1][m];
            out[m] = a + (b - a) * frac;
        }
        return out;
    }

    pub fn process(self: *WavefolderBandedWg, ctx: rack.ProcessContext) void {
        const channels: u8 = @min(MAX_VOICES, @max(1, @max(self.in_voct.channels, self.in_gate.channels)));
        self.out_left.channels = channels;
        self.out_right.channels = channels;

        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(25.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.42);

        const base_ratios = modeRatios(self.geometry);
        // Apply mode_spread around fundamental (mode 0 stays 1.0)
        const spread_v: Vec4 = @splat(std.math.clamp(self.mode_spread, 0.4, 1.8));
        const ratios = one + (base_ratios - one) * spread_v;

        // Mode-dependent feedback damping (higher modes decay faster as brightness drops)
        const base_fb = std.math.clamp(self.decay, 0.70, 0.9985);
        const bright = std.math.clamp(self.brightness, 0.0, 1.0);
        const mode_damp = Vec4{
            base_fb,
            base_fb * (0.96 + 0.038 * bright),
            base_fb * (0.92 + 0.075 * bright),
            base_fb * (0.87 + 0.120 * bright),
        };

        const k_bp: Vec4 = @splat(1.0 / std.math.clamp(self.mode_q, 2.0, 50.0));
        const strike_dec = @exp(-ctx.sample_time / @max(0.003, self.strike_decay_s));
        const click_dec = @exp(-ctx.sample_time / 0.0025);

        // Stereo pan weights for the 4 modes: [0, 2] -> Left, [1, 3] -> Right
        const w = std.math.clamp(self.stereo_width, 0.0, 1.0);
        const pan_l = Vec4{ 0.5 + 0.4 * w, 0.5 - 0.4 * w, 0.5 + 0.35 * w, 0.5 - 0.35 * w };
        const pan_r = one - pan_l;

        for (0..channels) |v| {
            const g = v / 4;
            const lane = v % 4;

            // 1. Trigger, Velocity & Vactrol-Style Strike Envelopes
            const gate = self.in_gate.isConnected() and self.in_gate.v[g][lane] >= 1.0;
            const rising = gate and !self.gate_prev[v];
            self.gate_prev[v] = gate;

            if (rising) {
                const vel = if (self.in_velocity.isConnected())
                    std.math.clamp(self.in_velocity.v[g][lane] * 0.1, 0.0, 1.0)
                else
                    0.85;
                self.strike_env[v] = 0.35 + 0.65 * vel;
                self.click_env[v] = self.strike_env[v];
                self.car_phase[v] = 0.0;
                self.mod_phase[v] = 0.0;
            }

            self.strike_env[v] *= strike_dec;
            self.click_env[v] *= click_dec;

            // 2. West Coast Complex Oscillator + Buchla Wavefolder Exciter
            const voct = if (self.in_voct.isConnected()) self.in_voct.v[g][lane] else 0.0;
            const f0 = std.math.clamp(rack.FREQ_C4 * @exp2(voct + self.oct_offset), 48.0, ctx.sample_rate * 0.25);

            self.mod_phase[v] += (f0 * self.exciter_fm_ratio) * ctx.sample_time;
            if (self.mod_phase[v] >= 1.0) self.mod_phase[v] -= 1.0;
            const fm_mod = @sin(self.mod_phase[v] * std.math.tau) * self.exciter_fm_index * self.strike_env[v];

            self.car_phase[v] += f0 * ctx.sample_time;
            if (self.car_phase[v] >= 1.0) self.car_phase[v] -= 1.0;
            const core_osc = @sin((self.car_phase[v] + fm_mod) * std.math.tau);

            const fold_cv = if (self.in_fold_cv.isConnected()) self.in_fold_cv.v[g][lane] * 0.4 else 0.0;
            const eff_drive = std.math.clamp(self.fold_drive * self.strike_env[v] + fold_cv, 0.5, 8.0);
            const raw_exc = core_osc * self.strike_env[v] + self.nextNoise() * self.click_env[v] * self.mallet_click;
            const folded = wavefold(raw_exc, eff_drive, self.fold_symmetry);

            // 3. 4-Mode Banded Waveguide (All 4 Modes Computed in Parallel via Vec4)
            const mode_freqs = std.math.clamp(@as(Vec4, @splat(f0)) * ratios, min_f, max_f);
            const delay_samples = @as(Vec4, @splat(ctx.sample_rate)) / mode_freqs;

            const delayed = readDelay4(&self.delay_buf[v], self.write_idx[v], delay_samples);

            // Inject wavefolder exciter into all 4 modes + apply loop feedback
            const loop_in = @as(Vec4, @splat(folded * 0.35)) + delayed * mode_damp;

            // 4-Mode TPT Bandpass SVF (isolates each physical mode inside its waveguide)
            const g_tan = @tan(mode_freqs * pi_dt);
            const a1 = one / (one + g_tan * (g_tan + k_bp));
            const a2 = g_tan * a1;
            const a3 = g_tan * a2;

            const v3 = loop_in - self.bp_ic2[v];
            const v1 = a1 * self.bp_ic1[v] + a2 * v3; // Bandpass output
            const v2 = self.bp_ic2[v] + a2 * self.bp_ic1[v] + a3 * v3;

            self.bp_ic1[v] = two * v1 - self.bp_ic1[v];
            self.bp_ic2[v] = two * v2 - self.bp_ic2[v];

            // Soft-clip inside the loop so high-energy wavefolder strikes compress organically
            const mode_out = rack.fastTanh(v1 * @as(Vec4, @splat(1.15)));
            self.delay_buf[v][self.write_idx[v]] = mode_out;
            self.write_idx[v] = (self.write_idx[v] +% 1) & DELAY_MASK;

            // 4. Stereo Mode Summing + Direct Wavefolder Bleed (±5V)
            const res_l = @reduce(.Add, mode_out * pan_l) * 0.65;
            const res_r = @reduce(.Add, mode_out * pan_r) * 0.65;

            const em = std.math.clamp(self.exciter_mix, 0.0, 1.0);
            const out_l = std.math.tanh(res_l + folded * em * 0.6);
            const out_r = std.math.tanh(res_r + folded * em * 0.6);

            self.out_left.v[g][lane] = out_l * rack.AUDIO_PEAK;
            self.out_right.v[g][lane] = out_r * rack.AUDIO_PEAK;
        }
    }
};

```

---

### Sweet-Spot Presets

* **Buchla 259 Metallic Plate / Gamelan:** `geometry = .metal_plate`, `fold_drive = 4.2`, `fold_symmetry = 0.25`, `strike_decay_s = 0.025`, `decay = 0.996`, `brightness = 0.85`, `mode_q = 24.0`, `stereo_width = 0.85`
* **Woody West Coast Marimba:** `geometry = .uniform_bar`, `fold_drive = 1.6`, `mallet_click = 0.45`, `strike_decay_s = 0.015`, `decay = 0.982`, `brightness = 0.30`, `mode_q = 14.0`
* **Overblown Titanium Pipe:** `geometry = .tubular_bell`, `fold_drive = 5.5`, `exciter_fm_ratio = 2.76`, `exciter_fm_index = 0.9`, `mode_spread = 1.12`, `decay = 0.997`, `brightness = 0.90`

Shrinking a **4×4 Hadamard Feedback Delay Network (FDN)** down to audio-rate waveguide lengths (`sample_rate / freq`) turns a reverb topology into a playable, pitch-tracked physical cavity.

Key architectural details in `micro_fdn_body.zig`:

* **4×4 Orthogonal Hadamard Matrix:** Mixes all 4 waveguide delay lines using only additions, subtractions, and a `0.5` scale—preserving energy while coupling the 4 resonant modes into a unified physical body.
* **Inharmonic Waveguide Ratios:** Each of the 4 delay lines is tuned to a selectable geometry (`harmonic_cavity`, `metallic_pipe`, `glass_plate`, `spring_coil`) with a continuous `ratio_spread` control.
* **In-Loop Allpass Dispersion & Damping:** A 1st-order allpass filter and 1-pole lowpass damper sit inside all 4 FDN lanes simultaneously (`Vec4`), stretching upper overtones (stiffness) while letting high frequencies decay naturally.
* **Internal + External Exciter:** Includes a built-in mallet/pluck impulse and continuous breath/bow noise, plus an `in_exciter` `PolyPort` so you can feed any other module (like your wavefolder or drum voices) directly into the 16-voice resonant body.

---

### Pitch-Tracked 4×4 Hadamard Micro-FDN Polysynth (`micro_fdn_body.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const FdnGeometry = enum {
    harmonic_cavity, // Cello / acoustic body: 1.0, 2.0, 3.0, 4.0
    metallic_pipe,   // Titanium chime / tube: 1.0, 1.414, 1.732, 2.236
    glass_plate,     // Resonant plate / bell: 1.0, 1.27, 1.618, 2.13
    spring_coil,     // Tight spring tank:     1.0, 1.13, 1.37, 1.79
};

pub const MicroFdnBody = struct {
    pub const MAX_VOICES: usize = 16;
    const DELAY_SIZE: usize = 1024; // Supports fundamentals down to ~47 Hz at 48 kHz
    const DELAY_MASK: usize = DELAY_SIZE - 1;

    fn geometryRatios(geo: FdnGeometry) Vec4 {
        return switch (geo) {
            .harmonic_cavity => .{ 1.0, 2.0, 3.0, 4.0 },
            .metallic_pipe => .{ 1.0, 1.4142, 1.7320, 2.2361 },
            .glass_plate => .{ 1.0, 1.2720, 1.6180, 2.1300 },
            .spring_coil => .{ 1.0, 1.1300, 1.3700, 1.7900 },
        };
    }

    // --- Resonant Body & FDN Parameters ---
    geometry: FdnGeometry = .metallic_pipe,
    oct_offset: f32 = 0.0,       // Octaves (-2 .. +2)
    ratio_spread: f32 = 1.0,     // 0.0 = unison 4-line comb, 1.0 = full geometry ratios
    decay: f32 = 0.991,          // FDN loop feedback (0.75 .. 0.9985)
    damping: f32 = 0.35,         // In-loop 1-pole lowpass damping (0.0 = bright, 0.95 = dark wood)
    dispersion: f32 = 0.42,      // Allpass dispersion coeff (-0.85 .. +0.85; stretches upper partials)
    loop_drive: f32 = 1.15,      // Nonlinear saturation inside the Hadamard feedback path
    stereo_width: f32 = 0.80,    // Stereo separation of FDN taps [0,2] Left vs [1,3] Right

    // --- Internal Exciter Parameters ---
    strike_level: f32 = 0.85,    // Percussive mallet/pluck burst on note-on
    strike_decay_s: f32 = 0.008, // Burst length (0.002 = hard mallet, 0.03 = soft felt)
    bow_noise: f32 = 0.0,        // Continuous filtered noise excitation while gate is held
    ext_exciter_gain: f32 = 1.0, // Gain for external `in_exciter` PolyPort

    // --- Per-Voice State (64-byte aligned, zero heap allocation) ---
    // Contiguous Vec4 delay lines: all 4 FDN channels read/written in one SIMD slot
    delay_buf: [MAX_VOICES][DELAY_SIZE]Vec4 align(64) = .{.{@splat(0.0)} ** DELAY_SIZE} ** MAX_VOICES,
    write_idx: [MAX_VOICES]usize = .{0} ** MAX_VOICES,

    // In-loop 1-pole damping & 1st-order allpass dispersion states (4 lanes per voice)
    damp_state: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,
    ap_x1: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,
    ap_y1: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,

    // Output DC blocker states (4 lanes per voice)
    dc_x1: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,
    dc_y1: [MAX_VOICES]Vec4 align(64) = .{@splat(0.0)} ** MAX_VOICES,

    // Exciter & Gate States
    strike_env: [MAX_VOICES]f32 = .{0.0} ** MAX_VOICES,
    bow_env: [MAX_VOICES]f32 = .{0.0} ** MAX_VOICES,
    gate_prev: [MAX_VOICES]bool = .{false} ** MAX_VOICES,
    rng_state: u32 = 0xFD44_4410,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_velocity: rack.PolyPort = .{},
    in_disp_cv: rack.PolyPort = .{}, // ±5V CV into allpass dispersion
    in_exciter: rack.PolyPort = .{}, // Optional external audio exciter (mono or 16-ch poly)
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn nextNoise(self: *MicroFdnBody) f32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        return (@as(f32, @floatFromInt(x)) * (2.0 / 4294967295.0)) - 1.0;
    }

    /// Energy-preserving 4x4 Hadamard orthogonal mixing matrix (zero multiplies except 0.5).
    inline fn hadamard4(x: Vec4) Vec4 {
        const a = x[0] + x[1];
        const b = x[0] - x[1];
        const c = x[2] + x[3];
        const d = x[2] - x[3];
        return Vec4{ a + c, b + d, a - c, b - d } * @as(Vec4, @splat(0.5));
    }

    /// Reads 4 independent fractional delay lengths in parallel using 4-point Hermite interpolation.
    inline fn readHermite4(buf: *const [DELAY_SIZE]Vec4, w_idx: usize, delays: Vec4) Vec4 {
        var out: Vec4 = undefined;
        inline for (0..4) |m| {
            const d = std.math.clamp(delays[m], 2.0, @as(f32, @floatFromInt(DELAY_SIZE - 4)));
            const i_part: usize = @intFromFloat(d);
            const frac = d - @as(f32, @floatFromInt(i_part));

            const i0 = (w_idx -% i_part) & DELAY_MASK;
            const im1 = (i0 +% 1) & DELAY_MASK;
            const i1 = (i0 -% 1) & DELAY_MASK;
            const i2 = (i0 -% 2) & DELAY_MASK;

            const xm1 = buf[im1][m];
            const x0 = buf[i0][m];
            const x1 = buf[i1][m];
            const x2 = buf[i2][m];

            const c0 = x0;
            const c1 = 0.5 * (x1 - xm1);
            const c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
            const c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);

            out[m] = ((c3 * frac + c2) * frac + c1) * frac + c0;
        }
        return out;
    }

    pub fn process(self: *MicroFdnBody, ctx: rack.ProcessContext) void {
        const channels: u8 = @min(MAX_VOICES, @max(1, @max(self.in_voct.channels, self.in_gate.channels)));
        self.out_left.channels = channels;
        self.out_right.channels = channels;

        const one: Vec4 = @splat(1.0);
        const base_ratios = geometryRatios(self.geometry);
        const spread_v: Vec4 = @splat(std.math.clamp(self.ratio_spread, 0.0, 1.5));
        const ratios = one + (base_ratios - one) * spread_v;

        const fb_gain: Vec4 = @splat(std.math.clamp(self.decay, 0.50, 0.9985));
        const damp_c: Vec4 = @splat(std.math.clamp(self.damping, 0.0, 0.96));
        const one_m_damp: Vec4 = one - damp_c;
        const drive_v: Vec4 = @splat(std.math.clamp(self.loop_drive, 0.5, 3.0));
        const inv_drive: Vec4 = one / drive_v;

        const strike_dec = @exp(-ctx.sample_time / @max(0.001, self.strike_decay_s));
        const bow_atk = 1.0 - @exp(-ctx.sample_time / 0.08);
        const bow_rel = 1.0 - @exp(-ctx.sample_time / 0.12);

        const w = std.math.clamp(self.stereo_width, 0.0, 1.0);
        const pan_l = Vec4{ 0.5 + 0.45 * w, 0.5 - 0.45 * w, 0.5 + 0.35 * w, 0.5 - 0.35 * w };
        const pan_r = one - pan_l;

        // Asymmetric injection weights so all 4 modes excite cleanly without phase cancellation
        const inj_weights = Vec4{ 0.55, -0.45, 0.50, -0.40 };

        for (0..channels) |v| {
            const g = v / 4;
            const lane = v % 4;

            // 1. Trigger, Velocity & Exciter Envelopes
            const gate = self.in_gate.isConnected() and self.in_gate.v[g][lane] >= 1.0;
            const rising = gate and !self.gate_prev[v];
            self.gate_prev[v] = gate;

            if (rising) {
                const vel = if (self.in_velocity.isConnected())
                    std.math.clamp(self.in_velocity.v[g][lane] * 0.1, 0.0, 1.0)
                else
                    0.85;
                self.strike_env[v] = 0.35 + 0.65 * vel;
            }
            self.strike_env[v] *= strike_dec;

            const bow_target: f32 = if (gate) 1.0 else 0.0;
            const bow_c = if (gate) bow_atk else bow_rel;
            self.bow_env[v] += (bow_target - self.bow_env[v]) * bow_c;

            // Internal noise burst + continuous bow noise + optional external exciter
            const n = self.nextNoise();
            var exc = n * (self.strike_env[v] * self.strike_level + self.bow_env[v] * self.bow_noise * 0.18);
            if (self.in_exciter.isConnected()) {
                const ext_v = if (self.in_exciter.channels > 1) self.in_exciter.v[g][lane] else self.in_exciter.v[0][0];
                exc += (ext_v * 0.2) * self.ext_exciter_gain;
            }

            // 2. Pitch-Tracked 4-Line Waveguide Delays
            const voct = if (self.in_voct.isConnected()) self.in_voct.v[g][lane] else 0.0;
            const f0 = std.math.clamp(rack.FREQ_C4 * @exp2(voct + self.oct_offset), 48.0, ctx.sample_rate * 0.25);
            const delays = @as(Vec4, @splat(ctx.sample_rate / f0)) / ratios;

            // 3. Read 4 Delayed Waveguide Taps
            const delayed = readHermite4(&self.delay_buf[v], self.write_idx[v], delays);

            // 4. In-Loop 1-Pole Lowpass Damping (all 4 lanes in parallel)
            const damped = delayed * one_m_damp + self.damp_state[v] * damp_c;
            self.damp_state[v] = damped;

            // 5. In-Loop 1st-Order Allpass Dispersion (stretches upper partials)
            const disp_cv = if (self.in_disp_cv.isConnected()) self.in_disp_cv.v[g][lane] * 0.1 else 0.0;
            const ap_a: Vec4 = @splat(std.math.clamp(self.dispersion + disp_cv, -0.88, 0.88));
            const ap_out = ap_a * damped + self.ap_x1[v] - ap_a * self.ap_y1[v];
            self.ap_x1[v] = damped;
            self.ap_y1[v] = ap_out;

            // 6. 4x4 Hadamard Mixing + Feedback + Soft Saturation
            const mixed = hadamard4(ap_out) * fb_gain;
            const sat = rack.fastTanh(mixed * drive_v) * inv_drive;

            // Write excited signal back into the 4-line FDN
            const next_in = sat + @as(Vec4, @splat(exc)) * inj_weights;
            self.delay_buf[v][self.write_idx[v]] = next_in;
            self.write_idx[v] = (self.write_idx[v] +% 1) & DELAY_MASK;

            // 7. DC Block & Stereo Tap Summing (±5V)
            const dc_clean = ap_out - self.dc_x1[v] + @as(Vec4, @splat(0.995)) * self.dc_y1[v];
            self.dc_x1[v] = ap_out;
            self.dc_y1[v] = dc_clean;

            const out_l = std.math.tanh(@reduce(.Add, dc_clean * pan_l) * 0.85);
            const out_r = std.math.tanh(@reduce(.Add, dc_clean * pan_r) * 0.85);

            self.out_left.v[g][lane] = out_l * rack.AUDIO_PEAK;
            self.out_right.v[g][lane] = out_r * rack.AUDIO_PEAK;
        }
    }
};

```

---

### Sweet-Spot Micro-FDN Presets

* **Struck Titanium Pipe / Bell:** `geometry = .metallic_pipe`, `decay = 0.996`, `damping = 0.18`, `dispersion = 0.55`, `strike_level = 0.95`, `strike_decay_s = 0.004`, `stereo_width = 0.90`
* **Bowed Glass Cavity Drone:** `geometry = .glass_plate`, `decay = 0.992`, `damping = 0.30`, `dispersion = 0.65`, `strike_level = 0.15`, `bow_noise = 0.75`, `loop_drive = 1.4`
* **Dub Spring-Tank Pluck:** `geometry = .spring_coil`, `decay = 0.988`, `damping = 0.25`, `dispersion = -0.72` (negative dispersion gives that classic upward spring chirp), `strike_decay_s = 0.006`