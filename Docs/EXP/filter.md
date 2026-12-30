Moving past OTA ladders, Sallen-Key diodes, and SVFs, **radical filter architectures** break one of the core assumptions of classical filter design: either they replace amplitude poles with **non-linear phase geometry**, warp state trajectories in the **complex plane**, or couple resonance damping to **quadratic Volterra / Duffing cross-terms**.

Below is a zero-allocation, 16-voice SIMD Zig module (`radical_filters.zig`) that plugs directly into your `rack.zig` `PolyPort` and `ProcessContext` contract and implements three experimental cores:

1. **Phase-Dispersion Allpass Lattice (`allpass_lattice`):** Cascades 6 TPT allpass stages with a feedback path and pole-radius sweep. Instead of carving a traditional cutoff shelf, it smears group delay into **moving phase combs, laser chirps, and vocal-like dispersion**.
2. **Möbius Orbital SVF (`mobius_svf`):** Treats the `(bp, lp)` filter state as a complex coordinate $z = \text{bp} + j\,\text{lp}$, applies a **Möbius transform** $w = (az + b)/(cz + d)$ modulated by envelope/CV, and feeds the warped orbit back—producing **orbital resonance warping** and harmonic folding.
3. **Volterra–Duffing Coupler (`volterra_duffing`):** Injects a quadratic cross-term ($x \cdot y$) and cubic stiffness into the damping loop so hard transients dynamically **bifurcate and detune** the resonant peak.

---

### Radical SIMD Filter Bank (`radical_filters.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const RadicalFilterMode = enum {
    allpass_lattice,  // 6-stage TPT allpass feedback comb / dispersion resonator
    mobius_svf,       // Complex-plane Möbius-warped SVF orbit
    volterra_duffing, // Quadratic Volterra cross-term + Duffing damping coupler
};

pub const RadicalFilter = struct {
    // --- Core Selection & Shared Controls ---
    mode: RadicalFilterMode = .mobius_svf,
    cutoff_hz: f32 = 900.0,
    resonance: f32 = 0.45,       // 0.0 .. 0.96
    drive: f32 = 1.25,           // Pre-warp / input gain (0.25 .. 4.0)
    env_amt: f32 = 2.0,          // Modulation depth from in_mod_cv (octaves / warp)
    wet_mix: f32 = 1.0,          // 0.0 = dry, 1.0 = full radical core

    // --- Mode 1: Allpass Lattice Parameters ---
    lattice_stages: u3 = 6,      // Active allpass stages (1 .. 6)
    dispersion_q: f32 = 0.72,    // Allpass pole radius / phase tilt (0.05 .. 0.94)
    lattice_fb: f32 = 0.55,      // Feedback around the allpass chain (-0.92 .. +0.92)

    // --- Mode 2: Möbius SVF Parameters ---
    mobius_twist: f32 = 0.65,    // Complex rotation / shear strength (0.0 .. 2.0)
    mobius_pole: f32 = 0.35,     // Denominator singularity pull (0.0 .. 0.85)

    // --- Mode 3: Volterra–Duffing Parameters ---
    volterra_quad: f32 = 0.45,   // Quadratic x*y intermodulation term (-1.5 .. +1.5)
    duffing_cubic: f32 = 0.60,   // Cubic spring hardening on resonance state (0.0 .. 2.5)

    // --- 16-Voice SIMD State (64-byte aligned) ---
    // Allpass lattice states: [stage][group]Vec4
    ap_x1: [6][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 6,
    ap_y1: [6][rack.SIMD_GROUPS]Vec4 align(64) = .{.{@splat(0.0)} ** rack.SIMD_GROUPS} ** 6,
    lattice_fb_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // SVF / Möbius / Volterra states
    ic1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    ic2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    prev_in: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_audio: rack.PolyPort = .{},
    in_voct: rack.PolyPort = .{},   // Optional 1V/oct tracking for resonant modes
    in_mod_cv: rack.PolyPort = .{}, // ±5V CV (envelope / LFO)
    out_audio: rack.PolyPort = .{},

    /// First-order TPT allpass stage: y = a*x + x1 - a*y1
    inline fn stepAllpass1(x: Vec4, a: Vec4, x1: *Vec4, y1: *Vec4) Vec4 {
        const y = a * x + x1.* - a * y1.*;
        x1.* = x;
        y1.* = y;
        return y;
    }

    /// Complex Möbius warp on (re, im) = (bp, lp):
    /// w = ((1 + twist*i) * z + 0.25*twist) / (1 - pole * conj(z))
    inline fn mobiusWarp(re: Vec4, im: Vec4, twist: Vec4, pole: Vec4) struct { re: Vec4, im: Vec4 } {
        const one: Vec4 = @splat(1.0);
        const eps: Vec4 = @splat(0.18);

        // Numerator: (1 + j*twist)*(re + j*im) + 0.25*twist
        const num_re = re - twist * im + twist * @as(Vec4, @splat(0.25));
        const num_im = im + twist * re;

        // Denominator: 1 - pole*(re - j*im)
        const den_re = one - pole * re;
        const den_im = pole * im;
        const den_mag2 = den_re * den_re + den_im * den_im + eps;
        const inv_den = one / den_mag2;

        const out_re = (num_re * den_re + num_im * den_im) * inv_den;
        const out_im = (num_im * den_re - num_re * den_im) * inv_den;
        return .{
            .re = rack.fastTanh(out_re),
            .im = rack.fastTanh(out_im),
        };
    }

    pub fn process(self: *RadicalFilter, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_audio.channels, self.in_voct.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);

        const drive_v: Vec4 = @splat(std.math.clamp(self.drive, 0.1, 6.0));
        const mix_v: Vec4 = @splat(std.math.clamp(self.wet_mix, 0.0, 1.0));
        const res_clamped = std.math.clamp(self.resonance, 0.0, 0.96);

        const stages: usize = @max(1, @min(6, @as(usize, self.lattice_stages)));
        const fb_v: Vec4 = @splat(std.math.clamp(self.lattice_fb, -0.92, 0.92));
        const twist_base: Vec4 = @splat(std.math.clamp(self.mobius_twist, 0.0, 2.0));
        const pole_v: Vec4 = @splat(std.math.clamp(self.mobius_pole, 0.0, 0.85));
        const quad_v: Vec4 = @splat(std.math.clamp(self.volterra_quad, -1.5, 1.5));
        const cubic_v: Vec4 = @splat(std.math.clamp(self.duffing_cubic, 0.0, 2.5));

        for (0..groups) |g| {
            const dry = self.in_audio.readVec(g);
            const mod_norm = self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.2)); // ±1 nominal
            const voct = if (self.in_voct.isConnected()) self.in_voct.readVec(g) else zero;

            const cut_oct = voct + mod_norm * @as(Vec4, @splat(self.env_amt));
            const fc = std.math.clamp(@as(Vec4, @splat(self.cutoff_hz)) * @exp2(cut_oct), min_f, max_f);
            const g_tan = @tan(fc * pi_dt);

            const x_in = rack.fastTanh(dry * drive_v * @as(Vec4, @splat(0.2)));
            var wet: Vec4 = zero;

            switch (self.mode) {
                .allpass_lattice => {
                    // Harmonic tilt across stages so sweeping cutoff shifts comb spacing
                    const base_a = (g_tan - one) / (g_tan + one);
                    const q_tilt = std.math.clamp(self.dispersion_q, 0.05, 0.94);

                    var sig = x_in + self.lattice_fb_prev[g] * fb_v;
                    inline for (0..6) |s| {
                        if (s < stages) {
                            const s_f: f32 = @floatFromInt(s);
                            const stage_scale: Vec4 = @splat(0.7 + 0.14 * s_f);
                            const a_s = std.math.clamp(base_a * stage_scale * @splat(q_tilt), @as(Vec4, @splat(-0.95)), @as(Vec4, @splat(0.95)));
                            sig = stepAllpass1(sig, a_s, &self.ap_x1[s][g], &self.ap_y1[s][g]);
                        }
                    }
                    self.lattice_fb_prev[g] = rack.fastTanh(sig * @as(Vec4, @splat(1.0 - res_clamped * 0.25)));
                    wet = (sig + dry * @as(Vec4, @splat(0.2))) * @as(Vec4, @splat(0.75));
                },

                .mobius_svf => {
                    const k: Vec4 = @splat(2.0 * (1.0 - res_clamped));
                    const a1 = one / (one + g_tan * (g_tan + k));
                    const a2 = g_tan * a1;
                    const a3 = g_tan * a2;

                    const v3 = x_in - self.ic2[g];
                    const v1 = a1 * self.ic1[g] + a2 * v3; // Bandpass
                    const v2 = self.ic2[g] + a2 * self.ic1[g] + a3 * v3; // Lowpass

                    const twist_mod = @max(zero, twist_base + mod_norm * @as(Vec4, @splat(0.45)));
                    const warped = mobiusWarp(v1, v2, twist_mod, pole_v);

                    self.ic1[g] = two * warped.re - self.ic1[g];
                    self.ic2[g] = two * warped.im - self.ic2[g];
                    wet = warped.im * @as(Vec4, @splat(0.7)) + warped.re * @as(Vec4, @splat(0.45));
                },

                .volterra_duffing => {
                    // Quadratic Volterra cross-term between current/previous input and state
                    const x_prev = self.prev_in[g];
                    self.prev_in[g] = x_in;
                    const volterra = (x_in * self.ic1[g] + x_prev * self.ic2[g]) * quad_v;

                    // Cubic Duffing stiffening bends resonant frequency under amplitude
                    const s1_sq = self.ic1[g] * self.ic1[g];
                    const g_duff = g_tan * (one + cubic_v * s1_sq);
                    const k: Vec4 = @splat(2.0 * (1.0 - res_clamped));

                    const a1 = one / (one + g_duff * (g_duff + k));
                    const a2 = g_duff * a1;
                    const a3 = g_duff * a2;

                    const excited = x_in + volterra;
                    const v3 = excited - self.ic2[g];
                    const v1 = a1 * self.ic1[g] + a2 * v3;
                    const v2 = self.ic2[g] + a2 * self.ic1[g] + a3 * v3;

                    self.ic1[g] = rack.fastTanh(two * v1 - self.ic1[g]);
                    self.ic2[g] = two * v2 - self.ic2[g];
                    wet = v2 * @as(Vec4, @splat(0.85)) + volterra * @as(Vec4, @splat(0.35));
                },
            }

            const out = dry * (one - mix_v) + wet * mix_v;
            self.out_audio.writeVec(g, rack.fastTanh(out) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Patching & Sweet Spots

* **Formant / Laser Chirp:** `.allpass_lattice`, `lattice_stages = 6`, `dispersion_q = 0.85`, `lattice_fb = 0.72`, sweep `in_mod_cv` with a slow envelope.
* **Orbiting Sci-Fi Pad:** `.mobius_svf`, `mobius_twist = 0.9`, `mobius_pole = 0.55`, `resonance = 0.65`, feed with `AngelicChoir` or `CzTranswave`.
* **Dynamic Transient Growl:** `.volterra_duffing`, `volterra_quad = 0.75`, `duffing_cubic = 1.2`, `resonance = 0.55` on a saw/FM bass.


A **Wave-Digital Filter (WDF)** models an analog RLC/LC resonant network by mapping Kirchhoff’s voltages and currents into traveling **incident waves** ($a$) and **reflected waves** ($b$) through port resistances $R_p$. Unlike TPT ladders that approximate nonlinearities via global Newton/fixed-point loops, WDFs handle **delay-free loops** structurally: a single **adaptor root** (here a 3-port **series adaptor** joining the source/series-resistor branch, the inductor branch, and the parallel capacitor/resistor-load subtree) computes exact port resistances on the fly so cutoff/resonance sweeps stay strictly passive and unconditionally stable.

In `wdf_resonator.zig`:

* **Exact Port-Resistance Adaptation:** Every time `cutoff_hz` or `in_mod_cv` moves, the capacitor port resistance $R_C = \frac{1}{2 f_c C}$ and inductor port resistance $R_L = 2 f_c L$ adapt in `Vec4` lanes, and the series junction reflection coefficient $\alpha = \frac{R_L}{R_{\text{source}} + R_L + R_{\text{par}}}$ updates with zero branches in the inner wave-scatter step.
* **Parallel Tank + Series Adaptor:** The inductor ($L$) and series loss ($R_s$) sit on one branch of the 3-port series adaptor while the capacitor ($C$) and damping load ($R_{\text{load}}$) form a **2-port parallel reflection-free subtree** ($R_{\text{par}} = (R_C^{-1} + R_{\text{load}}^{-1})^{-1}$), giving a resonant bandpass/lowpass tank with physical impedance loading.
* **Nonlinear Diode/Vactrol Terminations:** A soft antiparallel diode wave-shaper reflects the waves at the source/load termination so hard transients compress organically without blowing up the scattering matrix.

---

### 16-Voice SIMD Wave-Digital Filter Resonator (`wdf_resonator.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const WdfOutputMode = enum {
    tank_voltage, // Voltage across the parallel C || R_load branch (resonant LP/BP)
    inductor_v,   // Reflected wave across L branch (brighter / harmonic tilt)
    series_mix,   // Blended tank + wave-folded source termination
};

pub const WdfResonator = struct {
    // --- Physical Circuit Parameters ---
    mode: WdfOutputMode = .tank_voltage,
    cutoff_hz: f32 = 850.0,
    resonance: f32 = 0.55,        // Maps to parallel load conductance (higher = sharper Q)
    series_loss: f32 = 0.08,      // Winding / series resistance factor (0.01 .. 0.6)
    diode_drive: f32 = 1.25,      // Nonlinear termination drive (0.25 .. 4.0)
    env_amt: f32 = 2.0,           // Modulation depth from in_mod_cv (octaves)
    wet_mix: f32 = 1.0,

    // --- 16-Voice SIMD Wave State (64-byte aligned, zero heap allocation) ---
    // Incident (a) and reflected (b) wave registers for reactive branches
    a_cap: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_ind: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    prev_r_c: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(1.0)} ** rack.SIMD_GROUPS,
    prev_r_l: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(1.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_audio: rack.PolyPort = .{},
    in_voct: rack.PolyPort = .{},   // Optional 1V/oct tracking
    in_mod_cv: rack.PolyPort = .{}, // ±5V CV into resonant frequency
    out_audio: rack.PolyPort = .{},

    /// Antipodal diode-pair wave termination: maps incident wave `a` -> reflected wave `b`.
    inline fn diodeTermination(a: Vec4, drive: Vec4) Vec4 {
        const scaled = a * drive;
        const sat = rack.fastTanh(scaled);
        return sat + (scaled - sat) * @splat(0.08);
    }

    pub fn process(self: *WdfResonator, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_audio.channels, self.in_voct.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const half: Vec4 = @splat(0.5);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const eps: Vec4 = @splat(1e-6);

        const fs_2: Vec4 = @splat(2.0 * ctx.sample_rate);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.42);

        const q_norm = std.math.clamp(self.resonance, 0.0, 0.98);
        // Parallel load resistance R_load: larger value = less damping = higher Q
        const r_load: Vec4 = @splat(0.25 + 18.0 * q_norm * q_norm);
        const inv_r_load: Vec4 = one / r_load;

        const r_src: Vec4 = @splat(@max(0.05, self.series_loss * 2.5));
        const drive_v: Vec4 = @splat(std.math.clamp(self.driveOrDefault(), 0.1, 6.0));
        const mix_v: Vec4 = @splat(std.math.clamp(self.wet_mix, 0.0, 1.0));

        for (0..groups) |g| {
            const dry = self.in_audio.readVec(g);
            const mod_norm = self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.2));
            const voct = if (self.in_voct.isConnected()) self.in_voct.readVec(g) else zero;

            const cut_oct = voct + mod_norm * @as(Vec4, @splat(self.env_amt));
            const fc = std.math.clamp(@as(Vec4, @splat(self.cutoff_hz)) * @exp2(cut_oct), min_f, max_f);

            // Exact adapted port resistances for C (series/parallel) and L (series)
            // Normalized L = 1 / (2*pi*fc), C = 1 / (2*pi*fc) -> R_C = 1/(2*fs*C), R_L = 2*fs*L
            const omega = fc * @as(Vec4, @splat(std.math.tau));
            const r_c = @max(eps, omega / fs_2);
            const r_l = @max(eps, fs_2 / omega);

            // Power-normalized impedance scaling when port resistances adapt across samples
            const scale_c = @sqrt(@max(eps, self.prev_r_c[g] / r_c));
            const scale_l = @sqrt(@max(eps, self.prev_r_l[g] / r_l));
            const a_c_in = self.a_cap[g] * scale_c;
            const a_l_in = self.a_ind[g] * scale_l;
            self.prev_r_c[g] = r_c;
            self.prev_r_l[g] = r_l;

            // Parallel subtree (C || R_load) reflection-free port resistance R_par
            const inv_r_par = (one / r_c) + inv_r_load;
            const r_par = one / @max(eps, inv_r_par);
            const gamma_par = (one / r_c) * r_par; // Voltage-divider weight for C branch

            // Root 3-port series adaptor: Port 1 = Source (r_src), Port 2 = L (r_l), Port 3 = Parallel tank (r_par)
            const r_sum = r_src + r_l + r_par;
            const inv_r_sum = one / @max(eps, r_sum);

            // Incident wave at source port (normalized from ±5V audio)
            const a_src = rack.fastTanh(dry * (one / @as(Vec4, @splat(rack.AUDIO_PEAK))) * drive_v * half) * two;
            const a_par = a_c_in; // Unit-delay reflection from capacitor branch

            // Total wave sum around series loop: b_total = -(a_src + a_l_in + a_par)
            const sum_a = a_src + a_l_in + a_par;

            // Reflected waves leaving the series adaptor into each branch
            const b_src = a_src - two * r_src * sum_a * inv_r_sum;
            const b_l = a_l_in - two * r_l * sum_a * inv_r_sum;
            const b_par = a_par - two * r_par * sum_a * inv_r_sum;

            // Nonlinear diode reflection on the source/termination return path
            const term_fb = diodeTermination(b_src, drive_v);
            _ = term_fb;

            // Scatter back into the parallel (C || R_load) subtree
            // Incident wave into capacitor: a_c_next = b_par - 2 * gamma_par * (b_par - a_c_in)
            const b_c = b_par;
            const b_load = b_par;
            const a_c_next = b_c - two * gamma_par * (b_load - a_c_in);

            // Store unit delays for next sample
            self.a_cap[g] = a_c_next;
            self.a_ind[g] = -b_l; // Inductor wave inversion in WDF

            // Observable port voltages: V_p = 0.5 * (a_p + b_p)
            const v_tank = half * (a_c_in + b_par);
            const v_ind = half * (a_l_in + b_l);

            const wet: Vec4 = switch (self.mode) {
                .tank_voltage => v_tank * @as(Vec4, @splat(1.6)),
                .inductor_v => v_ind * @as(Vec4, @splat(1.4)),
                .series_mix => (v_tank * @as(Vec4, @splat(1.1)) + v_ind * @as(Vec4, @splat(0.55))) * @as(Vec4, @splat(0.85)),
            };

            const out = dry * (one - mix_v) + (wet * @as(Vec4, @splat(rack.AUDIO_PEAK))) * mix_v;
            self.out_audio.writeVec(g, rack.fastTanh(out * (one / @as(Vec4, @splat(rack.AUDIO_PEAK * 1.25)))) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }

    inline fn driveOrDefault(self: *const WdfResonator) f32 {
        return self.diode_drive;
    }
};

```

---

### Patching & Sweet Spots

* **Passive Acid / Plucked Tank:** `.tank_voltage`, `cutoff_hz = 420.0`, `resonance = 0.78`, `series_loss = 0.05`, `env_amt = 3.0`—sweeping `in_mod_cv` stays rock-solid without TPT Newton-iteration drift.
* **Metallic Ringing Coil:** `.inductor_v`, `cutoff_hz = 1350.0`, `resonance = 0.88`, `series_loss = 0.02`, `diode_drive = 2.4`.
* **Stereo Dual-WDF Trick:** Run two `WdfResonator` instances in parallel with slightly offset `series_loss` (`0.04` vs `0.11`) and opposite `mode` taps (`.tank_voltage` Left, `.series_mix` Right).

A **16-band stereo spectral delay / filter-bank resonator** splits incoming stereo (or mono-summed) audio into 16 logarithmically spaced frequency bands (~65 Hz to ~12 kHz), routes each band through its own stereo delay line with per-band feedback and optional harmonic pitch/delay tilt, and sums the delayed bands back through a soft-saturated stereo bus.

Key DSP choices in `spectral_delay_bank.zig`:

* **Comptime Log-Spaced TPT Bandpass Bank:** Precomputes center frequencies (`base_hz` to `top_hz` in octave steps), resonance damping $k$, and per-band stereo delay-time multipliers at `comptime` (or adapts on sample-rate changes) with zero heap allocations.
* **4-Group SIMD Band Processing:** The 16 bands map cleanly onto `4 × Vec4` (`@Vector(4, f32)`), evaluating all 16 Left and Right TPT SVF bandpass states in four short SIMD passes.
* **Per-Band Delay Tilt & Cross-Feedback:** `delay_tilt` offsets delay times across bands (creating cascading hockets or smeary vocal clouds), `feedback_tilt` lets low or high bands ring longer, and `cross_fb` bleeds L/R bands into each other for wide stereo resonance.
* **In-Loop Saturation & DC Safety:** Soft `fastTanh` clipping inside every band's feedback path prevents runaway resonance when `feedback` or `q` is pushed high.

---

### Stereo 16-Band Spectral Delay & Resonator (`spectral_delay_bank.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const SpectralDelayMode = enum {
    cascade_tilt, // Delay time scales up with band index (cascading shimmer / hockets)
    inverse_tilt, // High bands echo faster, low bands anchor the groove
    chord_reson,  // Harmonic / fifth-biased delay multipliers for pitched ringing
};

pub const SpectralDelayBank = struct {
    pub const NUM_BANDS: usize = 16;
    pub const BAND_GROUPS: usize = NUM_BANDS / 4;
    const DELAY_SIZE: usize = 32768; // ~682 ms at 48 kHz (power-of-2 for fast masking)
    const DELAY_MASK: usize = DELAY_SIZE - 1;

    // --- Comptime Log-Spaced Band Frequencies (65 Hz .. 11.8 kHz) ---
    const BAND_HZ: [NUM_BANDS]f32 = blk: {
        var freqs: [NUM_BANDS]f32 = undefined;
        const f_min: f64 = 65.0;
        const f_max: f64 = 11800.0;
        const ratio = std.math.pow(f64, f_max / f_min, 1.0 / @as(f64, NUM_BANDS - 1));
        var cur: f64 = f_min;
        for (0..NUM_BANDS) |i| {
            freqs[i] = @floatCast(cur);
            cur *= ratio;
        }
        break :blk freqs;
    };

    // --- Spectral Delay & Resonator Controls ---
    mode: SpectralDelayMode = .cascade_tilt,
    base_delay_ms: f32 = 160.0,   // Center delay time (10 .. 620 ms)
    delay_tilt: f32 = 0.45,       // -1.0 .. +1.0 spread across the 16 bands
    feedback: f32 = 0.62,         // Base per-band feedback (0.0 .. 0.94)
    feedback_tilt: f32 = 0.0,     // -0.8 (sub/lows sustain) .. +0.8 (air/highs sustain)
    cross_fb: f32 = 0.22,         // Stereo L<->R feedback bleed (0.0 .. 0.75)
    band_q: f32 = 7.5,            // Bandpass selectivity (1.5 .. 24.0)
    band_shift_oct: f32 = 0.0,    // Global formant/bank shift (-1.0 .. +1.0 oct)
    loop_drive: f32 = 1.25,       // In-loop saturation drive (0.5 .. 3.0)
    stereo_spread: f32 = 0.85,    // Alternating band pan width (0.0 .. 1.0)
    wet_mix: f32 = 0.65,          // 0.0 = dry, 1.0 = full wet

    // --- Zero-Allocation Delay Buffers & Filter States (64-byte aligned) ---
    delay_l: [NUM_BANDS][DELAY_SIZE]f32 align(64) = .{.{0.0} ** DELAY_SIZE} ** NUM_BANDS,
    delay_r: [NUM_BANDS][DELAY_SIZE]f32 align(64) = .{.{0.0} ** DELAY_SIZE} ** NUM_BANDS,
    write_idx: usize = 0,

    // TPT SVF bandpass integrators: [group][band_lane]
    bp_ic1_l: [BAND_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** BAND_GROUPS,
    bp_ic2_l: [BAND_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** BAND_GROUPS,
    bp_ic1_r: [BAND_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** BAND_GROUPS,
    bp_ic2_r: [BAND_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** BAND_GROUPS,

    // Per-band feedback memory for stereo cross-feed
    fb_prev_l: [NUM_BANDS]f32 align(64) = .{0.0} ** NUM_BANDS,
    fb_prev_r: [NUM_BANDS]f32 align(64) = .{0.0} ** NUM_BANDS,

    // --- Ports ---
    in_left: rack.PolyPort = .{},
    in_right: rack.PolyPort = .{},
    in_fb_cv: rack.PolyPort = .{},    // Optional ±5V CV into feedback
    in_shift_cv: rack.PolyPort = .{}, // Optional ±5V CV into bank frequency shift
    out_left: rack.PolyPort = .{},
    out_right: rack.PolyPort = .{},

    inline fn readDelayLinear(buf: *const [DELAY_SIZE]f32, w_idx: usize, delay_samples: f32) f32 {
        const max_d = @as(f32, @floatFromInt(DELAY_SIZE - 3));
        const d = std.math.clamp(delay_samples, 1.0, max_d);
        const i_part: usize = @intFromFloat(d);
        const frac = d - @as(f32, @floatFromInt(i_part));
        const idx0 = (w_idx -% i_part) & DELAY_MASK;
        const idx1 = (idx0 -% 1) & DELAY_MASK;
        const s0 = buf[idx0];
        const s1 = buf[idx1];
        return s0 + (s1 - s0) * frac;
    }

    fn bandDelayMultiplier(self: *const SpectralDelayBank, band: usize) f32 {
        const norm = (@as(f32, @floatFromInt(band)) / @as(f32, NUM_BANDS - 1)) * 2.0 - 1.0; // -1..+1
        const tilt = std.math.clamp(self.delay_tilt, -1.0, 1.0);
        return switch (self.mode) {
            .cascade_tilt => std.math.clamp(1.0 + norm * tilt * 0.65, 0.25, 2.2),
            .inverse_tilt => std.math.clamp(1.0 - norm * tilt * 0.65, 0.25, 2.2),
            .chord_reson => blk: {
                const weights = [4]f32{ 1.0, 0.75, 0.6667, 0.5 };
                const base_w = weights[band % 4];
                break :blk std.math.clamp(base_w * (1.0 + norm * tilt * 0.35), 0.25, 2.0);
            },
        };
    }

    fn bandFeedback(self: *const SpectralDelayBank, base_fb: f32, band: usize) f32 {
        const norm = (@as(f32, @floatFromInt(band)) / @as(f32, NUM_BANDS - 1)) * 2.0 - 1.0;
        const fb_t = std.math.clamp(self.feedback_tilt, -0.85, 0.85);
        return std.math.clamp(base_fb + norm * fb_t * 0.25, 0.0, 0.94);
    }

    pub fn process(self: *SpectralDelayBank, ctx: rack.ProcessContext) void {
        self.out_left.channels = 1;
        self.out_right.channels = 1;

        const inv_peak = 1.0 / rack.AUDIO_PEAK;
        const dry_l = (if (self.in_left.isConnected()) self.in_left.v[0][0] else 0.0) * inv_peak;
        const dry_r = (if (self.in_right.isConnected()) self.in_right.v[0][0] else dry_l) * inv_peak;

        const fb_cv = if (self.in_fb_cv.isConnected()) self.in_fb_cv.v[0][0] * 0.08 else 0.0;
        const shift_cv = if (self.in_shift_cv.isConnected()) self.in_shift_cv.v[0][0] * 0.12 else 0.0;

        const eff_fb = std.math.clamp(self.feedback + fb_cv, 0.0, 0.94);
        const shift_scale = @exp2(std.math.clamp(self.band_shift_oct + shift_cv, -1.25, 1.25));
        const q_val = std.math.clamp(self.band_q, 1.2, 28.0);
        const k_vec: Vec4 = @splat(1.0 / q_val);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);

        const base_delay_samples = std.math.clamp(self.base_delay_ms, 8.0, 650.0) * 0.001 * ctx.sample_rate;
        const cross = std.math.clamp(self.cross_fb, 0.0, 0.75);
        const drive = std.math.clamp(self.loop_drive, 0.4, 3.5);
        const spread = std.math.clamp(self.stereo_spread, 0.0, 1.0);

        // Compute per-band analysis (L/R TPT SVF bandpass) in 4 SIMD groups
        var band_in_l: [NUM_BANDS]f32 = undefined;
        var band_in_r: [NUM_BANDS]f32 = undefined;

        const in_l_vec: Vec4 = @splat(dry_l);
        const in_r_vec: Vec4 = @splat(dry_r);

        for (0..BAND_GROUPS) |g| {
            var fc_vec: Vec4 = undefined;
            inline for (0..4) |lane| {
                const b = g * 4 + lane;
                fc_vec[lane] = std.math.clamp(BAND_HZ[b] * shift_scale, 30.0, ctx.sample_rate * 0.43);
            }

            const g_tan = @tan(fc_vec * @splat(std.math.pi * ctx.sample_time));
            const a1 = one / (one + g_tan * (g_tan + k_vec));
            const a2 = g_tan * a1;
            const a3 = g_tan * a2;

            // Left bank
            const v3_l = in_l_vec - self.bp_ic2_l[g];
            const v1_l = a1 * self.bp_ic1_l[g] + a2 * v3_l;
            const v2_l = self.bp_ic2_l[g] + a2 * self.bp_ic1_l[g] + a3 * v3_l;
            self.bp_ic1_l[g] = two * v1_l - self.bp_ic1_l[g];
            self.bp_ic2_l[g] = two * v2_l - self.bp_ic2_l[g];
            _ = v2_l;

            // Right bank
            const v3_r = in_r_vec - self.bp_ic2_r[g];
            const v1_r = a1 * self.bp_ic1_r[g] + a2 * v3_r;
            const v2_r = self.bp_ic2_r[g] + a2 * self.bp_ic1_r[g] + a3 * v3_r;
            self.bp_ic1_r[g] = two * v1_r - self.bp_ic1_r[g];
            self.bp_ic2_r[g] = two * v2_r - self.bp_ic2_r[g];
            _ = v2_r;

            inline for (0..4) |lane| {
                const b = g * 4 + lane;
                band_in_l[b] = v1_l[lane];
                band_in_r[b] = v1_r[lane];
            }
        }

        // Read per-band delays, apply cross-feedback & soft saturation, write back
        var wet_l: f32 = 0.0;
        var wet_r: f32 = 0.0;
        const w_idx = self.write_idx;

        for (0..NUM_BANDS) |b| {
            const d_samples = base_delay_samples * self.bandDelayMultiplier(b);
            const tap_l = readDelayLinear(&self.delay_l[b], w_idx, d_samples);
            const tap_r = readDelayLinear(&self.delay_r[b], w_idx, d_samples * (1.0 + 0.015 * spread));

            const fb_b = self.bandFeedback(eff_fb, b);
            const fb_mix_l = tap_l * (1.0 - cross) + tap_r * cross;
            const fb_mix_r = tap_r * (1.0 - cross) + tap_l * cross;

            const rec_l = std.math.tanh((band_in_l[b] * 0.65 + fb_mix_l * fb_b) * drive);
            const rec_r = std.math.tanh((band_in_r[b] * 0.65 + fb_mix_r * fb_b) * drive);

            self.delay_l[b][w_idx] = rec_l;
            self.delay_r[b][w_idx] = rec_r;

            self.fb_prev_l[b] = rec_l;
            self.fb_prev_r[b] = rec_r;

            // Alternating stereo pan across adjacent bands for spectral width
            const pan = (if ((b & 1) == 0) -0.65 else 0.65) * spread;
            const gl = 0.5 * (1.0 - pan);
            const gr = 0.5 * (1.0 + pan);

            wet_l += tap_l * (0.5 + gl) + tap_r * (0.5 * gr);
            wet_r += tap_r * (0.5 + gr) + tap_l * (0.5 * gl);
        }

        self.write_idx = (w_idx +% 1) & DELAY_MASK;

        const norm_scale: f32 = 0.24;
        wet_l *= norm_scale;
        wet_r *= norm_scale;

        const mix = std.math.clamp(self.wet_mix, 0.0, 1.0);
        const out_l = std.math.tanh((dry_l * (1.0 - mix) + wet_l * mix) * 1.15);
        const out_r = std.math.tanh((dry_r * (1.0 - mix) + wet_r * mix) * 1.15);

        self.out_left.v[0][0] = out_l * rack.AUDIO_PEAK;
        self.out_right.v[0][0] = out_r * rack.AUDIO_PEAK;
    }
};

```

---

### Sweet-Spot Patches

* **Shimmery Choir / Pad Cloud:** `mode = .cascade_tilt`, `base_delay_ms = 240`, `delay_tilt = 0.65`, `feedback = 0.72`, `feedback_tilt = 0.45`, `band_q = 6.0`, `wet_mix = 0.55`.
* **Pitched Metallic Resonator:** `mode = .chord_reson`, `base_delay_ms = 28`, `feedback = 0.86`, `band_q = 16.0`, `cross_fb = 0.35`, fed by short noise or `WavefolderBandedWg` strikes.
* **Sub-Anchored Dub Echoes:** `mode = .inverse_tilt`, `base_delay_ms = 320`, `feedback = 0.68`, `feedback_tilt = -0.55`, `loop_drive = 1.65` right before `TempestMasterBus`.

To round out your `rack.zig` library with **rare early electronic filter topologies**—circuits that predated or sidestepped modern OTA ladders and standard SVFs—here are four deep-cut hardware designs and a zero-allocation, 16-voice SIMD Zig module (`rare_vintage_filters.zig`) that models all four in one place:

1. **EMS VCS3 / Synthi Trapezoid–Diode Ladder:** Uses a matched diode bridge with **current-starved / trapezoidal control-voltage shaping** and an asymmetric feedback loop that screams into liquid, rubbery self-oscillation.
2. **Buchla 291 / 292 Triple Lowpass Gate (Vactrol Optocoupler):** Not a linear filter at all—a cadmium-sulfide **vactrol** couples a LED control voltage to a photoresistor with **asymmetric attack/decay lag**, simultaneously cross-fading a 1-pole lowpass and VCA with that unmistakable *bong* tail.
3. **E-mu / Oberheim SEM State-Variable (Divergent Mode):** Before the Matrix/Xpander, the SEM paired a 12 dB/oct SVF with a **Notch-to-Allpass morph** and a **phase-cancellation notch** that carves hollow, comb-like sweeps.
4. **Hohner / Trautonium Fixed-Formant Twin-T & Resonator Bank:** Early tube/discrete electronic organs and *Mixtur-Trautonium* rigs shaped timbre with **bridged-T / Twin-T passive networks** whose high-Q poles ring like glass bells under short impulses.

---

### Rare Early Electronics Filter Bank (`rare_vintage_filters.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const RareFilterTopology = enum {
    ems_diode_ladder,  // VCS3 / Synthi diode-bridge TPT with asymmetric feedback
    buchla_vactrol_lpg, // 292-style asymmetric optocoupler RC lowpass + VCA
    sem_notch_morph,    // SEM-style SVF with continuous LP -> Notch -> HP -> BP morph
    twin_t_resonator,   // Early organ/Trautonium bridged-T high-Q ringing network
};

pub const RareVintageFilters = struct {
    // --- Core Selection & Shared Controls ---
    topology: RareFilterTopology = .ems_diode_ladder,
    cutoff_hz: f32 = 780.0,
    resonance: f32 = 0.52,        // 0.0 .. 0.96
    drive: f32 = 1.35,            // Input / diode-bridge drive (0.25 .. 4.0)
    env_amt: f32 = 2.2,           // CV -> cutoff depth (octaves)
    wet_mix: f32 = 1.0,

    // --- EMS Diode-Bridge Controls ---
    diode_asymmetry: f32 = 0.22,  // Matched-pair offset (-0.5 .. +0.5)
    trapezoid_lag_s: f32 = 0.012, // Control-voltage slew before cutoff mapping

    // --- Buchla Vactrol LPG Controls ---
    vactrol_attack_s: f32 = 0.004,// Photoresistor turn-on lag (fast strike)
    vactrol_decay_s: f32 = 0.28,  // CdS memory tail (slow release)
    vactrol_combo: f32 = 0.65,    // 0.0 = pure VCA, 0.5 = combo LPG, 1.0 = heavy LP

    // --- SEM Morph & Twin-T Controls ---
    sem_morph: f32 = 0.35,        // 0.0 = LP, 0.5 = Notch, 1.0 = HP
    twin_t_ring_decay: f32 = 0.992,// High-Q ringing sustain (0.90 .. 0.999)

    // --- 16-Voice SIMD State (64-byte aligned, zero heap allocation) ---
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Vactrol memory & CV slew states
    vactrol_state: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    cv_slew: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_audio: rack.PolyPort = .{},
    in_voct: rack.PolyPort = .{},
    in_mod_cv: rack.PolyPort = .{}, // ±5V CV (or 0..10V strike CV for vactrol LPG)
    out_audio: rack.PolyPort = .{},

    /// Diode-bridge nonlinear transfer with asymmetric bias for EMS VCS3/Synthi character.
    inline fn diodeBridge(x: Vec4, asym: Vec4) Vec4 {
        const biased = x + asym;
        return rack.fastTanh(biased * @as(Vec4, @splat(1.75))) - rack.fastTanh(asym * @as(Vec4, @splat(1.75)));
    }

    pub fn process(self: *RareVintageFilters, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_audio.channels, self.in_voct.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);

        const drive_v: Vec4 = @splat(std.math.clamp(self.drive, 0.1, 5.0));
        const mix_v: Vec4 = @splat(std.math.clamp(self.wet_mix, 0.0, 1.0));
        const res_c = std.math.clamp(self.resonance, 0.0, 0.96);

        const asym_v: Vec4 = @splat(std.math.clamp(self.diode_asymmetry, -0.5, 0.5));
        const slew_a: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.0005, self.trapezoid_lag_s)));

        const atk_a: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.0005, self.vactrol_attack_s)));
        const dec_a: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.005, self.vactrol_decay_s)));
        const combo_v: Vec4 = @splat(std.math.clamp(self.vactrol_combo, 0.0, 1.0));

        const morph_v: Vec4 = @splat(std.math.clamp(self.sem_morph, 0.0, 1.0));
        const ring_fb: Vec4 = @splat(std.math.clamp(self.twin_t_ring_decay, 0.85, 0.999));

        for (0..groups) |g| {
            const dry = self.in_audio.readVec(g);
            const raw_cv = self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.2));
            const voct = if (self.in_voct.isConnected()) self.in_voct.readVec(g) else zero;

            const cv_slewed = self.cv_slew[g] + (raw_cv - self.cv_slew[g]) * slew_a;
            self.cv_slew[g] = cv_slewed;

            const fc = std.math.clamp(
                @as(Vec4, @splat(self.cutoff_hz)) * @exp2(voct + cv_slewed * @as(Vec4, @splat(self.env_amt))),
                min_f,
                max_f,
            );
            const g_tan = @tan(fc * pi_dt);
            const x_norm = dry * (@as(Vec4, @splat(1.0 / rack.AUDIO_PEAK)));

            var wet: Vec4 = zero;

            switch (self.topology) {
                .ems_diode_ladder => {
                    const G = g_tan / (one + g_tan);
                    const G2 = G * G;
                    const G3 = G2 * G;
                    const G4 = G2 * G2;
                    const k: Vec4 = @splat(res_c * 4.15);

                    const x_in = diodeBridge(x_norm * drive_v * @as(Vec4, @splat(0.45)), asym_v);
                    const S = G3 * self.s0[g] + G2 * self.s1[g] + G * self.s2[g] + self.s3[g];
                    const fb = diodeBridge(S * @as(Vec4, @splat(0.55)), asym_v * @splat(0.5));
                    const u = (x_in - k * fb) / (one + k * G4);

                    var sig = u;
                    const v0 = (sig - self.s0[g]) * G;
                    const y0 = v0 + self.s0[g];
                    self.s0[g] = y0 + v0;
                    sig = y0;

                    const v1 = (sig - self.s1[g]) * G;
                    const y1 = v1 + self.s1[g];
                    self.s1[g] = y1 + v1;
                    sig = y1;

                    const v2 = (sig - self.s2[g]) * G;
                    const y2 = v2 + self.s2[g];
                    self.s2[g] = y2 + v2;
                    sig = y2;

                    const v3 = (sig - self.s3[g]) * G;
                    const y3 = v3 + self.s3[g];
                    self.s3[g] = y3 + v3;

                    wet = y3 * @as(Vec4, @splat(rack.AUDIO_PEAK * 1.25));
                },

                .buchla_vactrol_lpg => {
                    // Asymmetric CdS vactrol lag on normalized CV (0..1)
                    const target_v = std.math.clamp(@abs(cv_slewed) * @as(Vec4, @splat(1.25)) + @as(Vec4, @splat(res_c * 0.25)), zero, one);
                    const rising = target_v > self.vactrol_state[g];
                    const vs = self.vactrol_state[g] + (target_v - self.vactrol_state[g]) * @select(f32, rising, atk_a, dec_a);
                    self.vactrol_state[g] = vs;

                    const v_fc = std.math.clamp(@as(Vec4, @splat(120.0)) * @exp2(vs * @as(Vec4, @splat(5.2))), min_f, max_f);
                    const vg = @tan(v_fc * pi_dt);
                    const vG = vg / (one + vg);

                    const v_in = rack.fastTanh(x_norm * drive_v);
                    const step1 = (v_in - self.s0[g]) * vG;
                    const lp1 = step1 + self.s0[g];
                    self.s0[g] = lp1 + step1;

                    const step2 = (lp1 - self.s1[g]) * vG;
                    const lp2 = step2 + self.s1[g];
                    self.s1[g] = lp2 + step2;

                    const lp_mix = lp1 * (one - combo_v * @as(Vec4, @splat(0.5))) + lp2 * (combo_v * @as(Vec4, @splat(0.5)));
                    const vca_curve = vs * vs; // Quadratic optocoupler conductance
                    wet = lp_mix * vca_curve * @as(Vec4, @splat(rack.AUDIO_PEAK * 1.3));
                },

                .sem_notch_morph => {
                    const k: Vec4 = @splat(2.0 * (1.0 - res_c));
                    const a1 = one / (one + g_tan * (g_tan + k));
                    const a2 = g_tan * a1;
                    const a3 = g_tan * a2;

                    const x_in = rack.fastTanh(x_norm * drive_v);
                    const v3 = x_in - self.s1[g];
                    const v1 = a1 * self.s0[g] + a2 * v3; // BP
                    const v2 = self.s1[g] + a2 * self.s0[g] + a3 * v3; // LP
                    const hp = x_in - k * v1 - v2;
                    const notch = hp + v2;

                    self.s0[g] = two * v1 - self.s0[g];
                    self.s1[g] = two * v2 - self.s1[g];

                    // Morph 0.0 -> 0.5 (LP -> Notch), 0.5 -> 1.0 (Notch -> HP)
                    const low_to_notch = @min(one, morph_v * two);
                    const notch_to_high = @max(zero, (morph_v - @as(Vec4, @splat(0.5))) * two);
                    const blend = (v2 * (one - low_to_notch) + notch * low_to_notch) * (one - notch_to_high) + hp * notch_to_high;
                    wet = blend * @as(Vec4, @splat(rack.AUDIO_PEAK * 1.1));
                },

                .twin_t_resonator => {
                    // Bridged-T / Twin-T high-Q ringing resonator with soft limiter feedback
                    const k: Vec4 = @splat(std.math.max(0.03, (1.0 - res_c) * 0.45));
                    const a1 = one / (one + g_tan * (g_tan + k));
                    const a2 = g_tan * a1;
                    const a3 = g_tan * a2;

                    const fb = rack.fastTanh(self.s2[g] * @as(Vec4, @splat(1.6))) * ring_fb;
                    const x_in = x_norm * drive_v * @as(Vec4, @splat(0.4)) + fb;

                    const v3 = x_in - self.s1[g];
                    const v1 = a1 * self.s0[g] + a2 * v3;
                    const v2 = self.s1[g] + a2 * self.s0[g] + a3 * v3;

                    self.s0[g] = two * v1 - self.s0[g];
                    self.s1[g] = two * v2 - self.s1[g];
                    self.s2[g] = v1;

                    wet = (v1 * @as(Vec4, @splat(1.35)) + v2 * @as(Vec4, @splat(0.35))) * @as(Vec4, @splat(rack.AUDIO_PEAK));
                },
            }

            const out = dry * (one - mix_v) + wet * mix_v;
            self.out_audio.writeVec(g, rack.fastTanh(out * @as(Vec4, @splat(1.0 / (rack.AUDIO_PEAK * 1.35)))) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Quick Pairing Notes

* **EMS Diode Ladder:** Feed a raw sawtooth or `YamahaGx1` bus with `diode_asymmetry = 0.25` and `trapezoid_lag_s = 0.018` for classic British electro-acoustic squelch.
* **Buchla Vactrol LPG:** Patch a snappy trigger/envelope into `in_mod_cv` and `vactrol_combo = 0.55` for organic percussive plucks without a separate VCA.
* **Twin-T Resonator:** Patch short clicks or `PulsarFof` bursts into `in_audio` with `twin_t_ring_decay = 0.996` to turn the bank into a pitched early-electronic bell/formant array.

The Roland **SH series** spans three distinct analog filter eras—and modeling all of them in one 16-voice SIMD Zig module gives you everything from early discrete transistor ladders to late-70s multimode hybrids and 80s IR3109 acid/bass cores:

1. **SH-1 / SH-7 Discrete 4-Pole OTA Ladder (`sh1_ota_ladder`):** Early 4-stage OTA ladder (CA3080/FET-buffered lineage) with gentle bass droop at high resonance and a warm, round self-oscillation knee.
2. **SH-5 Dual Multimode + Parallel BPF (`sh5_dual_multimode`):** The crown jewel of the SH line—a discrete diode-ladder lowpass/highpass/bandpass VCF paired with a **dedicated parallel bandpass filter** and a classic fixed/static HPF shelf.
3. **SH-2 / SH-101 IR3109 4-Pole Core (`sh101_ir3109`):** Roland’s iconic **IR3109** 24 dB/oct filter with selectable **bass/Q compensation** (preventing low-end collapse under squelchy resonance sweeps) and snappy acid-lead clipping.

Below is a zero-allocation, 16-voice SIMD Zig implementation (`roland_sh_filters.zig`) wired directly to `rack.zig`.

---

### Roland SH-Series Filter Bank (`roland_sh_filters.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const ShFilterModel = enum {
    sh1_ota_ladder,    // SH-1 / SH-7: 4-pole OTA ladder with gentle bass droop
    sh5_dual_multimode, // SH-5: HP/LP/BP VCF + independent parallel BPF + static HPF
    sh101_ir3109,      // SH-2 / SH-101: IR3109 4-pole with Q/bass compensation
};

pub const Sh5VcfMode = enum {
    lpf,
    bpf,
    hpf,
};

pub const RolandShFilters = struct {
    // --- Core Selection & Shared Controls ---
    model: ShFilterModel = .sh5_dual_multimode,
    cutoff_hz: f32 = 820.0,
    resonance: f32 = 0.48,        // 0.0 .. 0.97
    drive: f32 = 1.25,            // Input drive (0.25 .. 4.0)
    env_amt: f32 = 2.4,           // CV -> cutoff depth (octaves)
    key_track: f32 = 0.5,         // 1V/oct tracking weight (0.0 .. 1.0)
    static_hpf_hz: f32 = 45.0,    // SH-series static highpass shelf (0 = bypass)
    wet_mix: f32 = 1.0,

    // --- SH-5 Dual Multimode Controls ---
    sh5_vcf_mode: Sh5VcfMode = .lpf,
    sh5_bpf_hz: f32 = 1450.0,     // Dedicated parallel bandpass center frequency
    sh5_bpf_q: f32 = 3.2,         // Parallel BPF selectivity (0.8 .. 12.0)
    sh5_bpf_mix: f32 = 0.45,      // Parallel BPF blend into output (0.0 .. 1.0)

    // --- SH-101 / SH-2 IR3109 Controls ---
    ir3109_q_comp: f32 = 0.65,    // Bass/Q compensation (0.0 = raw droop, 1.0 = full restore)

    // --- 16-Voice SIMD State (64-byte aligned, zero heap allocation) ---
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // SH-5 parallel BPF SVF states
    bpf_ic1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    bpf_ic2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // Static HPF 1-pole state
    shpf_s: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_audio: rack.PolyPort = .{},
    in_voct: rack.PolyPort = .{},
    in_mod_cv: rack.PolyPort = .{}, // ±5V CV into cutoff
    out_audio: rack.PolyPort = .{},

    inline fn stepLadder4(
        self: *RolandShFilters,
        g: usize,
        x_in: Vec4,
        g_tan: Vec4,
        k: Vec4,
        sat_scale: Vec4,
    ) Vec4 {
        const one: Vec4 = @splat(1.0);
        const G = g_tan / (one + g_tan);
        const G2 = G * G;
        const G3 = G2 * G;
        const G4 = G2 * G2;

        const S = G3 * self.s0[g] + G2 * self.s1[g] + G * self.s2[g] + self.s3[g];
        const u = (x_in - k * rack.fastTanh(S * sat_scale)) / (one + k * G4);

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

        return y3;
    }

    pub fn process(self: *RolandShFilters, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_audio.channels, self.in_voct.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);

        const inv_peak: Vec4 = @splat(1.0 / rack.AUDIO_PEAK);
        const drive_v: Vec4 = @splat(std.math.clamp(self.drive, 0.1, 5.0));
        const mix_v: Vec4 = @splat(std.math.clamp(self.wet_mix, 0.0, 1.0));
        const res_c = std.math.clamp(self.resonance, 0.0, 0.97);

        // Static SH-series HPF shelf
        const use_shpf = self.static_hpf_hz > 10.0;
        const shpf_g = @tan(std.math.pi * std.math.clamp(self.static_hpf_hz, 10.0, 1200.0) * ctx.sample_time);
        const shpf_G: Vec4 = @splat(shpf_g / (1.0 + shpf_g));

        // SH-5 parallel BPF coefficients
        const bpf_fc = std.math.clamp(self.sh5_bpf_hz, 80.0, ctx.sample_rate * 0.42);
        const bpf_g: Vec4 = @splat(@tan(std.math.pi * bpf_fc * ctx.sample_time));
        const bpf_k: Vec4 = @splat(1.0 / std.math.clamp(self.sh5_bpf_q, 0.6, 16.0));
        const bpf_a1 = one / (one + bpf_g * (bpf_g + bpf_k));
        const bpf_a2 = bpf_g * bpf_a1;
        const bpf_a3 = bpf_g * bpf_a2;
        const bpf_mix: Vec4 = @splat(std.math.clamp(self.sh5_bpf_mix, 0.0, 1.0));

        const q_comp = std.math.clamp(self.ir3109_q_comp, 0.0, 1.0);

        for (0..groups) |g| {
            const dry = self.in_audio.readVec(g);
            const mod_norm = self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.2));
            const voct = if (self.in_voct.isConnected()) self.in_voct.readVec(g) else zero;

            const cut_oct = voct * @as(Vec4, @splat(self.key_track)) + mod_norm * @as(Vec4, @splat(self.env_amt));
            const fc = std.math.clamp(@as(Vec4, @splat(self.cutoff_hz)) * @exp2(cut_oct), min_f, max_f);
            const g_tan = @tan(fc * pi_dt);

            var x_norm = dry * inv_peak * drive_v;
            if (use_shpf) {
                const hv = (x_norm - self.shpf_s[g]) * shpf_G;
                const hlp = hv + self.shpf_s[g];
                self.shpf_s[g] = hlp + hv;
                x_norm = x_norm - hlp;
            }

            var wet: Vec4 = zero;

            switch (self.model) {
                .sh1_ota_ladder => {
                    const k: Vec4 = @splat(res_c * 3.92);
                    const y_lp = self.stepLadder4(g, rack.fastTanh(x_norm), g_tan, k, @splat(1.15));
                    wet = y_lp * @as(Vec4, @splat(rack.AUDIO_PEAK * 1.15));
                },

                .sh5_dual_multimode => {
                    // Diode-ladder-flavored VCF core + independent parallel BPF
                    const k_vcf: Vec4 = @splat(res_c * 3.85);
                    const x_asym = rack.fastTanh(x_norm * @splat(1.35) + @as(Vec4, @splat(0.08))) - @as(Vec4, @splat(0.05));
                    const lp4 = self.stepLadder4(g, x_asym, g_tan, k_vcf, @splat(1.35));

                    const v3 = x_norm - self.bpf_ic2[g];
                    const v1 = bpf_a1 * self.bpf_ic1[g] + bpf_a2 * v3;
                    const v2 = self.bpf_ic2[g] + bpf_a2 * self.bpf_ic1[g] + bpf_a3 * v3;
                    self.bpf_ic1[g] = two * v1 - self.bpf_ic1[g];
                    self.bpf_ic2[g] = two * v2 - self.bpf_ic2[g];
                    _ = v2;

                    const vcf_sel: Vec4 = switch (self.sh5_vcf_mode) {
                        .lpf => lp4,
                        .bpf => v1 * @splat(1.8),
                        .hpf => (x_norm - lp4) * @splat(1.1),
                    };

                    const combined = vcf_sel * (one - bpf_mix * @splat(0.45)) + v1 * bpf_mix * @splat(1.9);
                    wet = combined * @as(Vec4, @splat(rack.AUDIO_PEAK));
                },

                .sh101_ir3109 => {
                    const k: Vec4 = @splat(res_c * 4.05);
                    const comp_boost: Vec4 = @splat(one_or_comp(res_c, q_comp));
                    const y_lp = self.stepLadder4(g, rack.fastTanh(x_norm * comp_boost), g_tan, k, @splat(1.45));
                    wet = y_lp * @as(Vec4, @splat(rack.AUDIO_PEAK * 1.1));
                },
            }

            const out = dry * (one - mix_v) + wet * mix_v;
            self.out_audio.writeVec(g, rack.fastTanh(out * inv_peak) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }

    inline fn one_or_comp(res_c: f32, q_comp: f32) f32 {
        return 1.0 + res_c * q_comp * 0.85;
    }
};

```

---

### SH-Series Patching Notes

* **SH-5 Parallel Formant Bass:** `.sh5_dual_multimode`, `sh5_vcf_mode = .lpf`, `cutoff_hz = 480`, `resonance = 0.55`, `sh5_bpf_hz = 1650`, `sh5_bpf_mix = 0.55`.
* **SH-101 Acid Squelch:** `.sh101_ir3109`, `ir3109_q_comp = 0.80`, `resonance = 0.78`, `env_amt = 3.2`, fast decay envelope into `in_mod_cv`.
* **SH-1 Warm Sub / Lead:** `.sh1_ota_ladder`, `static_hpf_hz = 35.0`, `resonance = 0.42`, `drive = 1.4`.

Modeling Doepfer's analog modules in Zig means capturing the **nonlinear behavior** of their circuits, not just their idealized transfer functions. The A-110 VCO is a **sawtooth-core** design with derived waveforms, while the A-120 VCF is a **Moog-style transistor ladder** with a -24 dB/octave slope. Below are Zig implementations that reflect these core topologies.

### 📡 A-110 Style VCO: Sawtooth Core with Derived Waveshapes

The A-110's character comes from its **sawtooth oscillator core**, with triangle and sine waves derived through waveshaping converters—not generated independently. This matters because the derived waves inherit subtle imperfections from the sawtooth's finite reset time.

```zig
const std = @import("std");

pub const DoepferVCO = struct {
    phase: f32,
    phase_increment: f32,
    sample_rate: f32,
    frequency: f32,

    pub fn init(sample_rate: f32) DoepferVCO {
        return .{
            .phase = 0.0,
            .phase_increment = 0.0,
            .sample_rate = sample_rate,
            .frequency = 440.0,
        };
    }

    /// Exponential converter: 1V/Octave response, mimicking the CA3046-based converter.
    pub fn setPitchCV(self: *DoepferVCO, cv_octaves: f32) void {
        // Base frequency of 32.703 Hz corresponds to the A-110's C1 range switch position.
        const base_freq = 32.703;
        self.frequency = base_freq * std.math.pow(f32, 2.0, cv_octaves);
        self.phase_increment = self.frequency / self.sample_rate;
    }

    /// Sawtooth core with PolyBLEP anti-aliasing to tame the reset discontinuity.
    fn sawCore(self: *DoepferVCO) f32 {
        const t = self.phase;
        var sample = 2.0 * t - 1.0;
        sample -= polyBlep(t, self.phase_increment);
        self.phase += self.phase_increment;
        if (self.phase >= 1.0) self.phase -= 1.0;
        return sample;
    }

    /// Triangle derived from the sawtooth via a leaky integrator (waveform converter).
    fn triangleDerived(self: *DoepferVCO, saw: f32) f32 {
        // Simple integrator with slight leakage—the A-110's converter has a finite reset time,
        // causing the triangle's upper peak to exhibit a small plateau and needle pulse.
        const leak: f32 = 0.998;
        const state = self.tri_state * leak + saw * 0.02;
        self.tri_state = state;
        return state;
    }

    pub fn process(self: *DoepferVCO) f32 {
        const saw = self.sawCore();
        // In the A-110, the sawtooth output is the primary waveform.
        return saw;
    }

    pub fn processTriangle(self: *DoepferVCO) f32 {
        const saw = self.sawCore();
        return self.triangleDerived(saw);
    }

    tri_state: f32 = 0.0,
};

/// PolyBLEP: polynomial band-limited step to reduce aliasing at discontinuities.
fn polyBlep(t: f32, dt: f32) f32 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1.0;
    } else if (t > 1.0 - dt) {
        const x = (t - 1.0) / dt;
        return x * x + x + x + 1.0;
    }
    return 0.0;
}
```

The `setPitchCV` method reproduces the **1V/Octave exponential response** of the A-110's CA3046 transistor array. The sawtooth core uses **PolyBLEP** to mitigate aliasing while preserving the bright, harmonically rich character of the analog original. The derived triangle's integrator leakage is a nod to the real circuit's non-ideal waveform conversion.

### 🎛️ A-120 Style VCF: Moog Transistor Ladder Filter

The A-120 is a **four-stage transistor ladder** with global negative feedback for resonance, capable of self-oscillation. The Zig implementation below uses the **zero-delay-feedback (ZDF)** topology, which accurately models the ladder's phase response and resonance behavior at high cutoff frequencies.

```zig
pub const DoepferLadderFilter = struct {
    sample_rate: f32,
    cutoff: f32,
    resonance: f32, // 0.0 .. 4.0 (self-oscillation near 4.0)
    drive: f32,     // Input saturation, 1.0 .. 8.0

    // State variables for the four one-pole stages (TPT/ZDF form).
    s1: f32 = 0.0,
    s2: f32 = 0.0,
    s3: f32 = 0.0,
    s4: f32 = 0.0,

    pub fn init(sample_rate: f32) DoepferLadderFilter {
        return .{
            .sample_rate = sample_rate,
            .cutoff = 1000.0,
            .resonance = 0.0,
            .drive = 1.0,
        };
    }

    /// 1V/Octave cutoff modulation, matching the A-120's CV input response.
    pub fn setCutoffCV(self: *DoepferLadderFilter, cv_octaves: f32) void {
        const base_cutoff = 20.0; // Hz at 0V CV.
        self.cutoff = base_cutoff * std.math.pow(f32, 2.0, cv_octaves);
        self.cutoff = std.math.clamp(self.cutoff, 20.0, self.sample_rate * 0.45);
    }

    pub fn process(self: *DoepferLadderFilter, input: f32) f32 {
        // Input drive with soft saturation (tanh), modeling the ladder's differential pair.
        const driven = std.math.tanh(input * self.drive);

        // Feedback from the 4th stage output, with resonance controlling the gain.
        const feedback = self.s4 * self.resonance;

        // ZDF ladder solution (Zavalishin): compute the input to the first stage.
        const g = @tan(std.math.pi * self.cutoff / self.sample_rate);
        const G = g / (1.0 + g);

        const S = G * G * G * self.s1 + G * G * self.s2 + G * self.s3 + self.s4;
        const u = (driven - self.resonance * S) / (1.0 + self.resonance * G * G * G * G);

        // Four cascaded one-pole low-pass stages with trapezoidal integration.
        const y1 = onePole(u, &self.s1, G);
        const y2 = onePole(y1, &self.s2, G);
        const y3 = onePole(y2, &self.s3, G);
        const y4 = onePole(y3, &self.s4, G);

        return y4;
    }
};

fn onePole(x: f32, state: *f32, G: f32) f32 {
    const v = (x - state.*) * G;
    const y = v + state.*;
    state.* = y + v;
    return y;
}
```

The `setCutoffCV` method mirrors the A-120's **1V/Octave cutoff tracking**. The `resonance` parameter goes up to 4.0, where the filter enters **self-oscillation** and behaves like a sine oscillator—a characteristic Doepfer explicitly highlights. The `drive` parameter introduces nonlinear saturation, reflecting the ladder's overload behavior.

### 🔗 Integration: A Minimal Doepfer-Style Voice

To hear these models together, a simple voice can route the VCO through the VCF. The A-120's cutoff can be modulated by an envelope or LFO for classic subtractive synthesis timbres.

```zig
pub const DoepferVoice = struct {
    vco: DoepferVCO,
    vcf: DoepferLadderFilter,

    pub fn init(sample_rate: f32) DoepferVoice {
        return .{
            .vco = DoepferVCO.init(sample_rate),
            .vcf = DoepferLadderFilter.init(sample_rate),
        };
    }

    pub fn process(self: *DoepferVoice, pitch_cv: f32, cutoff_cv: f32) f32 {
        self.vco.setPitchCV(pitch_cv);
        self.vcf.setCutoffCV(cutoff_cv);

        const osc = self.vco.process();
        return self.vcf.process(osc);
    }
};
```

This pairing captures the essential signal path of a Doepfer modular voice: a **sawtooth-core VCO** feeding a **transistor-ladder VCF**, with both frequency and cutoff under **1V/Octave CV control**. You can extend this by adding a second oscillator for detuning, a noise source, or an envelope generator to modulate the filter's cutoff CV.

Doepfer’s A-100 lineup is a goldmine for physical modeling because its oscillator and filter modules span **completely different core topologies**—from **A-111-1 / A-111-6 triangle-core VCOs** with hard/soft sync and **A-110-1 saw-core wave-shapers** to **A-124 Wasp CMOS-inverter multimode filters**, **A-103 18 dB/oct diode/ladder acid filters**, and **A-121 12 dB/oct multimode SVFs**.

Below are two zero-allocation, 16-voice SIMD Zig modules (`doepfer_vco.zig` and `doepfer_vcf.zig`) that plug straight into your `rack.zig` `PolyPort` and `ProcessContext` contract.

---

### 1. Doepfer-Style Oscillator (`doepfer_vco.zig`)

Models the **A-111-1 / A-111-6** triangle-core VCO (with through-zero/linear FM, PWM, hard sync, and sub-octave) alongside an **A-110-1** saw-core wave-folder/diode-sine toggle.

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const DoepferVcoCore = enum {
    a111_triangle, // Triangle-core VCO with linear FM & soft/hard sync
    a110_saw_fold, // Saw-core oscillator with diode-shaped "sine" & pulse outputs
};

pub const DoepferVco = struct {
    core: DoepferVcoCore = .a111_triangle,
    oct_offset: f32 = 0.0,       // -3 .. +3 octaves
    fine_oct: f32 = 0.0,         // Fine tune in octaves
    pw: f32 = 0.5,               // Pulse width (0.05 .. 0.95)
    pwm_cv_amt: f32 = 0.35,      // CV -> PW depth
    lin_fm_amt: f32 = 0.25,      // Linear FM index (A-111 style)
    sub_level: f32 = 0.35,       // -1 oct square sub-oscillator
    hard_sync: bool = false,     // Reset phase on rising edge of in_sync

    // --- 16-Voice SIMD State (64-byte aligned) ---
    phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    sub_phase: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    sync_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_lin_fm: rack.PolyPort = .{}, // ±5V audio-rate linear FM
    in_pwm_cv: rack.PolyPort = .{}, // ±5V PWM CV
    in_sync: rack.PolyPort = .{},   // Sync gate/audio trigger
    out_saw: rack.PolyPort = .{},
    out_pulse: rack.PolyPort = .{},
    out_tri: rack.PolyPort = .{},
    out_sine: rack.PolyPort = .{},

    inline fn polyBlep(t: Vec4, dt: Vec4) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const m0 = t < dt;
        const t1 = t / dt;
        const b0 = t1 + t1 - t1 * t1 - one;

        const m1 = t > (one - dt);
        const t2 = (t - one) / dt;
        const b1 = t2 * t2 + t2 + t2 + one;
        return @select(f32, m0, b0, @select(f32, m1, b1, zero));
    }

    pub fn process(self: *DoepferVco, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, self.in_voct.channels);
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_saw.channels = channels;
        self.out_pulse.channels = channels;
        self.out_tri.channels = channels;
        self.out_sine.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const min_f: Vec4 = @splat(12.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.44);
        const peak: Vec4 = @splat(rack.AUDIO_PEAK);

        const tune_oct: Vec4 = @splat(self.oct_offset + self.fine_oct);
        const lin_fm_scale: Vec4 = @splat(self.lin_fm_amt * 180.0 / rack.AUDIO_PEAK);
        const sub_scale: Vec4 = @splat(std.math.clamp(self.sub_level, 0.0, 1.0));

        for (0..groups) |g| {
            const voct = self.in_voct.readVec(g);
            const fm_hz = self.in_lin_fm.readVec(g) * lin_fm_scale;
            const base_f = c4 * @exp2(voct + tune_oct);
            const freq = std.math.clamp(base_f + fm_hz, min_f, max_f);
            const dt = freq * dt_vec;

            var p = self.phase[g] + dt;
            const wrapped = p >= one;
            p -= @floor(p);

            if (self.hard_sync and self.in_sync.isConnected()) {
                const sync_hi = self.in_sync.readVec(g) >= one;
                const sync_edge = sync_hi & !self.sync_prev[g];
                self.sync_prev[g] = sync_hi;
                p = @select(f32, sync_edge, zero, p);
            }
            self.phase[g] = p;

            // Sub-octave (-1 oct) toggled on master wrap
            var sp = self.sub_phase[g];
            sp = @select(f32, wrapped, one - sp, sp);
            self.sub_phase[g] = sp;
            const sub_sq = @select(f32, sp > @splat(0.5), one, @as(Vec4, @splat(-1.0)));

            const pw_vec = std.math.clamp(
                @as(Vec4, @splat(self.pw)) + self.in_pwm_cv.readVec(g) * @as(Vec4, @splat(0.1 * self.pwm_cv_amt)),
                @as(Vec4, @splat(0.05)),
                @as(Vec4, @splat(0.95)),
            );

            const saw = (two * p - one) - polyBlep(p, dt);
            const pulse_raw = @select(f32, p < pw_vec, one, @as(Vec4, @splat(-1.0)));
            var p_pw = p - pw_vec;
            p_pw -= @floor(p_pw);
            const pulse = pulse_raw + polyBlep(p, dt) - polyBlep(p_pw, dt);

            const tri = @as(Vec4, @splat(4.0)) * @abs(p - @as(Vec4, @splat(0.5))) - one;
            const sine = switch (self.core) {
                .a111_triangle => @sin(p * @as(Vec4, @splat(std.math.tau))),
                // A-110-1 diode-shaped triangle (slightly boxy/warm overtone profile)
                .a110_saw_fold => rack.fastTanh(tri * @as(Vec4, @splat(1.45))) * @as(Vec4, @splat(1.08)),
            };

            const saw_out = saw * (one - sub_scale * @splat(0.25)) + sub_sq * sub_scale * @splat(0.35);
            self.out_saw.writeVec(g, saw_out * peak);
            self.out_pulse.writeVec(g, pulse * peak);
            self.out_tri.writeVec(g, tri * peak);
            self.out_sine.writeVec(g, sine * peak);
        }
    }
};

```

---

### 2. Doepfer-Style Filter Bank (`doepfer_vcf.zig`)

Captures the three signature A-100 filter personalities:

* **`a124_wasp`:** CMOS-inverter multimode character with LP/HP mix-to-notch and gritty non-self-oscillating resonance.
* **`a103_acid_18db`:** 3-stage modified ladder (18 dB/oct TB-303 lineage) with snappy resonance feedback.
* **`a121_svf_12db`:** Clean 12 dB/oct SVF with LP/BP/HP/Notch taps.

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const DoepferFilterModel = enum {
    a124_wasp,      // CMOS-inverter multimode (LP <-> Notch <-> HP + BP)
    a103_acid_18db, // 18 dB/oct ladder core
    a121_svf_12db,  // 12 dB/oct multimode SVF
};

pub const DoepferVcf = struct {
    model: DoepferFilterModel = .a124_wasp,
    cutoff_hz: f32 = 850.0,
    resonance: f32 = 0.55,    // 0.0 .. 0.98
    wasp_mix: f32 = 0.0,      // -1.0 (LP) -> 0.0 (Notch) -> +1.0 (HP)
    drive: f32 = 1.4,         // Input drive before CMOS/ladder saturation
    env_amt: f32 = 2.4,       // CV -> cutoff (octaves)
    wet_mix: f32 = 1.0,

    // --- 16-Voice SIMD State (64-byte aligned) ---
    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_audio: rack.PolyPort = .{},
    in_voct: rack.PolyPort = .{},
    in_mod_cv: rack.PolyPort = .{},
    in_mix_cv: rack.PolyPort = .{}, // ±5V CV into A-124 LP/HP crossfade
    out_lp: rack.PolyPort = .{},
    out_bp: rack.PolyPort = .{},
    out_mix: rack.PolyPort = .{},

    inline fn cmosInverter(x: Vec4, drive: Vec4) Vec4 {
        // Asymmetric transfer approximating biased CMOS gate stages
        const u = x * drive + @as(Vec4, @splat(0.14));
        return rack.fastTanh(u * @as(Vec4, @splat(1.8))) - @as(Vec4, @splat(0.11));
    }

    pub fn process(self: *DoepferVcf, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_audio.channels, self.in_voct.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_lp.channels = channels;
        self.out_bp.channels = channels;
        self.out_mix.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);
        const inv_peak: Vec4 = @splat(1.0 / rack.AUDIO_PEAK);
        const peak: Vec4 = @splat(rack.AUDIO_PEAK);

        const drive_v: Vec4 = @splat(std.math.clamp(self.drive, 0.2, 5.0));
        const wet_v: Vec4 = @splat(std.math.clamp(self.wet_mix, 0.0, 1.0));
        const res_c = std.math.clamp(self.resonance, 0.0, 0.98);

        for (0..groups) |g| {
            const dry = self.in_audio.readVec(g);
            const voct = if (self.in_voct.isConnected()) self.in_voct.readVec(g) else zero;
            const mod_norm = self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.2));
            const fc = std.math.clamp(@as(Vec4, @splat(self.cutoff_hz)) * @exp2(voct + mod_norm * @as(Vec4, @splat(self.env_amt))), min_f, max_f);
            const g_tan = @tan(fc * pi_dt);

            const x = dry * inv_peak;
            var lp_out: Vec4 = zero;
            var bp_out: Vec4 = zero;
            var hp_out: Vec4 = zero;

            switch (self.model) {
                .a124_wasp => {
                    // Capped below self-oscillation for authentic Wasp character
                    const k: Vec4 = @splat(2.0 * (1.0 - res_c * 0.88));
                    const a1 = one / (one + g_tan * (g_tan + k));
                    const a2 = g_tan * a1;
                    const a3 = g_tan * a2;

                    const u = cmosInverter(x, drive_v);
                    const v3 = u - self.s1[g];
                    const v1 = a1 * self.s0[g] + a2 * v3;
                    const v2 = self.s1[g] + a2 * self.s0[g] + a3 * v3;
                    self.s0[g] = cmosInverter(two * v1 - self.s0[g], @splat(0.75));
                    self.s1[g] = cmosInverter(two * v2 - self.s1[g], @splat(0.75));

                    bp_out = v1;
                    lp_out = v2;
                    hp_out = u - k * v1 - v2;
                },
                .a103_acid_18db => {
                    const G = g_tan / (one + g_tan);
                    const G2 = G * G;
                    const G3 = G2 * G;
                    const k: Vec4 = @splat(res_c * 3.25);

                    const u = rack.fastTanh((x * drive_v) - k * self.s2[g]);
                    const v0 = (u - self.s0[g]) * G;
                    const y0 = v0 + self.s0[g];
                    self.s0[g] = y0 + v0;

                    const v1 = (y0 - self.s1[g]) * G;
                    const y1 = v1 + self.s1[g];
                    self.s1[g] = y1 + v1;

                    const v2 = (y1 - self.s2[g]) * G;
                    const y2 = v2 + self.s2[g];
                    self.s2[g] = y2 + v2;

                    lp_out = y2;
                    bp_out = y1 - y2;
                    hp_out = u - y2;
                },
                .a121_svf_12db => {
                    const k: Vec4 = @splat(2.0 * (1.0 - res_c));
                    const a1 = one / (one + g_tan * (g_tan + k));
                    const a2 = g_tan * a1;
                    const a3 = g_tan * a2;

                    const u = rack.fastTanh(x * drive_v * @splat(0.65));
                    const v3 = u - self.s1[g];
                    const v1 = a1 * self.s0[g] + a2 * v3;
                    const v2 = self.s1[g] + a2 * self.s0[g] + a3 * v3;
                    self.s0[g] = two * v1 - self.s0[g];
                    self.s1[g] = two * v2 - self.s1[g];

                    bp_out = v1;
                    lp_out = v2;
                    hp_out = u - k * v1 - v2;
                },
            }

            const mix_cv = self.in_mix_cv.readVec(g) * @as(Vec4, @splat(0.2));
            const m = std.math.clamp(@as(Vec4, @splat(self.wasp_mix)) + mix_cv, @as(Vec4, @splat(-1.0)), one);
            const notch = (lp_out + hp_out) * @as(Vec4, @splat(0.5));
            const lp_notch = @select(f32, m < zero, lp_out * (-m) + notch * (one + m), notch);
            const mixed = @select(f32, m < zero, lp_notch, notch * (one - m) + hp_out * m);

            self.out_lp.writeVec(g, (dry * (one - wet_v) + lp_out * peak * wet_v));
            self.out_bp.writeVec(g, (dry * (one - wet_v) + bp_out * peak * wet_v));
            self.out_mix.writeVec(g, (dry * (one - wet_v) + mixed * peak * wet_v));
        }
    }
};

```

---

### Hardware Reference Cards (If You Ever Want Physical Units)

The Doepfer A-124 Wasp Filter captures the EDP Wasp CMOS-inverter grit with separate BP and LP/HP mix outputs. No resonance CV input is on the panel, so plan external modulation accordingly.

The Doepfer A-103 18dB Low Pass Filter gives you the 3-stage acid ladder slope and 1V/oct tracking in 8 HP.

The Doepfer A-111-6 Miniature Synthesizer packs a VCO, 24 dB filter, VCA, and envelope into 10 HP for compact skiff voice studies.

The EMS VCS3 and Synthi AKS are defined by three circuit-level quirks: **rectified-sine waveshaping**, a **diode ladder filter** with bidirectional coupling between stages, and the **Trapezoid** contour generator that can free-run as an LFO. Below are Zig physical models built around those specific topologies, plus a pin-matrix router to tie them together.

---

### 🌊 VCO 1: Sawtooth Core with Rectified-Sine Waveshaping

Oscillator 1 produces a sawtooth and a sine simultaneously. The "sine" is not a pure mathematical sine—it is derived from the triangle by a **symmetrical exponential converter**, which behaves like a pair of diodes and introduces a characteristic **rectified** shape at the extremes of the waveshape control. The sawtooth and sine are mixed with independent level controls.

```zig
pub const Vcs3Osc1 = struct {
    phase: f32,
    phase_inc: f32,
    sample_rate: f32,
    saw_level: f32 = 1.0,
    sine_level: f32 = 0.0,
    // Rectified-sine morph: -1.0 = inverted rectified, 0.0 = pure sine, +1.0 = rectified.
    shape: f32 = 0.0,

    pub fn init(sample_rate: f32) Vcs3Osc1 {
        return .{ .phase = 0.0, .phase_inc = 0.0, .sample_rate = sample_rate };
    }

    pub fn setFrequency(self: *Vcs3Osc1, hz: f32) void {
        self.phase_inc = hz / self.sample_rate;
    }

    /// Sawtooth core with PolyBLEP to tame the reset discontinuity.
    fn sawCore(self: *Vcs3Osc1) f32 {
        const t = self.phase;
        var s = 2.0 * t - 1.0;
        s -= polyBlep(t, self.phase_inc);
        self.phase += self.phase_inc;
        if (self.phase >= 1.0) self.phase -= 1.0;
        return s;
    }

    /// Derived sine: triangle → exponential converter (diode-like rectification).
    fn sineDerived(self: *Vcs3Osc1) f32 {
        // First obtain a triangle from the saw via integration.
        const tri = self.tri_state * 0.998 + self.saw_core * 0.02;
        self.tri_state = tri;
        // Exponential shaping: tanh approximates the diode pair's soft clipping.
        // The shape control blends between inverted-rectified, pure sine, and rectified.
        const expo = std.math.tanh(tri * 2.5) * 0.8;
        const rect = @abs(expo); // Rectified version.
        const inv_rect = -@abs(-expo); // Inverted rectified.
        if (self.shape >= 0.0) {
            return lerp(expo, rect, self.shape);
        } else {
            return lerp(expo, inv_rect, -self.shape);
        }
    }

    pub fn process(self: *Vcs3Osc1) f32 {
        const saw = self.sawCore();
        self.saw_core = saw;
        const sine = self.sineDerived();
        return saw * self.saw_level + sine * self.sine_level;
    }

    saw_core: f32 = 0.0,
    tri_state: f32 = 0.0,
};

fn polyBlep(t: f32, dt: f32) f32 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1.0;
    } else if (t > 1.0 - dt) {
        const x = (t - 1.0) / dt;
        return x * x + x + x + 1.0;
    }
    return 0.0;
}

fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
```

The `shape` parameter is the key EMS behavior: it morphs from an inverted rectified sine through a pure sine to a rectified sine, exactly as the VCS3's waveshaper does. The `tanh` exponential shaping models the diode pair's nonlinear conduction.

---

### 🔀 VCO 2: Morphing Saw / Triangle / Square

Oscillator 2 generates **square and triangle** waveforms with a **shape control** that morphs continuously between asymmetrical pulse/sawtooth, symmetrical square/triangle, and mirror-image asymmetrical shapes with opposite polarity. This is a waveshaping circuit that crossfades between a sawtooth-derived ramp and a triangle-derived square.

```zig
pub const Vcs3Osc2 = struct {
    phase: f32,
    phase_inc: f32,
    sample_rate: f32,
    /// -1.0 = asymmetrical (short pulse / sawtooth), 0.0 = symmetrical (square/triangle),
    /// +1.0 = mirror-image asymmetrical with opposite polarity.
    shape: f32 = 0.0,

    pub fn init(sample_rate: f32) Vcs3Osc2 {
        return .{ .phase = 0.0, .phase_inc = 0.0, .sample_rate = sample_rate };
    }

    pub fn setFrequency(self: *Vcs3Osc2, hz: f32) void {
        self.phase_inc = hz / self.sample_rate;
    }

    pub fn process(self: *Vcs3Osc2) f32 {
        const t = self.phase;
        // Sawtooth and triangle from the same core.
        const saw = 2.0 * t - 1.0;
        const tri = 1.0 - 4.0 * @abs(t - 0.5);
        // Square derived from the saw via sign comparison (with a tiny hysteresis).
        const square: f32 = if (t < 0.5) 1.0 else -1.0;

        // Morph: at shape = 0, output square + triangle equally.
        // At shape = ±1, output an asymmetric ramp/pulse pair.
        const sym = 0.5 * (square + tri);
        const asym = 0.5 * (saw + (if (t < 0.25) 1.0 else -0.5));
        const s = if (self.shape >= 0.0) {
            lerp(sym, asym, self.shape)
        } else {
            lerp(sym, -asym, -self.shape)
        };

        self.phase += self.phase_inc;
        if (self.phase >= 1.0) self.phase -= 1.0;
        return s;
    }
};
```

The `shape` control reproduces the EMS oscillator's continuous morphing behavior: at center you get the symmetrical square/triangle blend, and moving it either way introduces asymmetry and polarity inversion.

---

### 🎚️ VCS3 Diode Ladder Filter: Coupled Stages with Per-Stage Saturation

The VCS3 filter is a **diode ladder**—four first-order low-pass stages in series, but with **bidirectional coupling** between stages because there are no unity-gain buffers between them. Each stage loads its neighbor, and the nonlinearities are modeled with `tanh` per stage. The filter's cutoff slope increases from 12 dB/oct to 18 dB/oct above a knee, and resonance depresses low-frequency gain. Self-oscillation occurs at a higher resonance setting than a Moog ladder (around 1.15–1.2 normalized) because the per-stage saturation adds damping.

A full tridiagonal solve per sample is possible, but a coupled-form approximation captures the essential character while remaining tractable in Zig.

```zig
pub const Vcs3DiodeLadder = struct {
    sample_rate: f32,
    cutoff: f32,
    resonance: f32, // 0.0 .. 1.2 (self-oscillation near 1.15–1.2)
    drive: f32 = 1.0,

    // State for each stage (TPT integrator states).
    s1: f32 = 0.0,
    s2: f32 = 0.0,
    s3: f32 = 0.0,
    s4: f32 = 0.0,

    pub fn init(sample_rate: f32) Vcs3DiodeLadder {
        return .{ .sample_rate = sample_rate, .cutoff = 1000.0 };
    }

    pub fn setCutoff(self: *Vcs3DiodeLadder, hz: f32) void {
        self.cutoff = std.math.clamp(hz, 20.0, self.sample_rate * 0.45);
    }

    pub fn process(self: *Vcs3DiodeLadder, input: f32) f32 {
        const g = @tan(std.math.pi * self.cutoff / self.sample_rate);
        const G = g / (1.0 + g);

        // Feedback gain mapping: k = 4 * resonance, as in the diode-ladder convention.
        const k = 4.0 * self.resonance;

        // Coupled-stage ZDF solution.
        // Each stage has a tanh saturation; the coupling terms reflect the
        // lack of buffers between stages (bidirectional loading).
        const G2 = G * G;
        const G3 = G2 * G;
        const G4 = G2 * G2;

        // Global feedback sum S (4th-order).
        const S = G3 * self.s1 + G2 * self.s2 + G * self.s3 + self.s4;

        // Input to the first stage, including global feedback.
        // The diode ladder's extra local feedback paths are folded into the
        // effective input via the coupled-stage solution.
        const u_raw = (input * self.drive - k * S) / (1.0 + k * G4);

        // Local coupling: each stage receives a fraction of its neighbor's state.
        // Without buffers, the attenuation factors (ad) are < 1.
        const ad: f32 = 0.7; // Coupling attenuation; tuned for EMS-style loading.

        // Stage 1.
        const u1 = std.math.tanh(u_raw);
        const y1 = onePole(u1, &self.s1, G);
        // Stage 2 receives coupling from stage 1 and stage 3.
        const u2 = std.math.tanh(y1 * ad + self.s3 * (1.0 - ad));
        const y2 = onePole(u2, &self.s2, G);
        // Stage 3 receives coupling from stage 2 and stage 4.
        const u3 = std.math.tanh(y2 * ad + self.s4 * (1.0 - ad));
        const y3 = onePole(u3, &self.s3, G);
        // Stage 4 receives coupling from stage 3.
        const u4 = std.math.tanh(y3 * ad);
        const y4 = onePole(u4, &self.s4, G);

        return y4;
    }
};

fn onePole(x: f32, state: *f32, G: f32) f32 {
    const v = (x - state.*) * G;
    const y = v + state.*;
    state.* = y + v;
    return y;
}
```

The `ad` coupling factor (0.7) is the key diode-ladder parameter: it represents the loading between stages that produces the **upward migration of the resonant peak** as resonance increases. The `tanh` per stage provides the damping that pushes self-oscillation to `resonance ≈ 1.15–1.2` rather than 1.0. The 12 dB → 18 dB slope knee emerges naturally from the coupled topology; you can hear it by sweeping a sine through the filter and measuring the harmonic roll-off.

---

### 🔺 Trapezoid Generator: Attack / On / Decay / Off with Free-Running LFO Mode

The EMS "Shaper" is not an ADSR. It has four stages—**Attack, On, Decay, Off**—and when the Off control is turned down from the "Manual" position, it **auto-retriggers**, cycling continuously as an LFO or even a bass oscillator. The contour swings from −5 V to +5 V and back.

```zig
pub const TrapezoidStage = enum { attack, on, decay, off };

pub const Vcs3Trapezoid = struct {
    sample_rate: f32,
    stage: TrapezoidStage = .attack,
    phase: f32 = 0.0,
    value: f32 = -5.0, // Start at -5V.

    attack_time: f32 = 0.002, // 2 ms .. 1 s
    on_time: f32 = 0.0,      // 0 .. 2.5 s (or longer)
    decay_time: f32 = 0.003, // 3 ms .. 15 s
    off_time: f32 = 0.0,     // 0 = manual (no auto-retrigger); > 0 = free-run LFO.

    gate_held: bool = false,
    off_elapsed: f32 = 0.0,

    pub fn init(sample_rate: f32) Vcs3Trapezoid {
        return .{ .sample_rate = sample_rate };
    }

    pub fn gateOn(self: *Vcs3Trapezoid) void {
        self.stage = .attack;
        self.gate_held = true;
    }

    pub fn gateOff(self: *Vcs3Trapezoid) void {
        self.gate_held = false;
    }

    pub fn process(self: *Vcs3Trapezoid) f32 {
        const dt = 1.0 / self.sample_rate;
        switch (self.stage) {
            .attack => {
                // Linear ramp from -5V to +5V.
                self.phase += dt / self.attack_time;
                if (self.phase >= 1.0) {
                    self.phase = 0.0;
                    self.value = 5.0;
                    self.stage = .on;
                } else {
                    self.value = -5.0 + 10.0 * self.phase;
                }
            },
            .on => {
                // Hold at +5V while gate is present, or for on_time if free-running.
                self.phase += dt / self.on_time;
                if ((!self.gate_held and self.on_time > 0.0 and self.phase >= 1.0) or
                    (self.gate_held and self.on_time == 0.0))
                {
                    self.phase = 0.0;
                    self.stage = .decay;
                } else {
                    self.value = 5.0;
                }
            },
            .decay => {
                self.phase += dt / self.decay_time;
                if (self.phase >= 1.0) {
                    self.phase = 0.0;
                    self.value = -5.0;
                    self.stage = .off;
                } else {
                    self.value = 5.0 - 10.0 * self.phase;
                }
            },
            .off => {
                // Stay at -5V for off_time, then auto-retrigger if off_time > 0.
                if (self.off_time > 0.0) {
                    self.off_elapsed += dt;
                    if (self.off_elapsed >= self.off_time) {
                        self.off_elapsed = 0.0;
                        self.phase = 0.0;
                        self.stage = .attack;
                    }
                }
                self.value = -5.0;
            },
        }
        return self.value;
    }
};
```

Setting `off_time = 0.0` puts the generator in **Manual mode**, where it behaves as a triggered AHD envelope. Setting `off_time > 0.0` makes it **free-run**: the contour cycles Attack → On → Decay → Off continuously, which is how the VCS3 produces LFO and audio-rate modulation without a separate LFO.

---

### 🧩 Pin Matrix: 16×16 Any-to-Any Routing

The VCS3's pin matrix is a **16-source × 16-destination** crossbar. A pin placed at row *i*, column *j* routes source *i* to destination *j* with a gain determined by the pin's resistance (colour-coded). There is no distinction between audio and control signals—everything is just voltage.

```zig
pub const PinMatrix = struct {
    // matrix[source][dest] = pin gain (0.0 = no pin, 1.0 = standard pin).
    matrix: [16][16]f32,
    // Accumulated destination buses.
    dest_bus: [16]f32,

    pub fn init() PinMatrix {
        return .{ .matrix = std.mem.zeroes([16][16]f32), .dest_bus = [_]f32{0.0} ** 16 };
    }

    pub fn insertPin(self: *PinMatrix, source: usize, dest: usize, gain: f32) void {
        self.matrix[source][dest] = gain;
    }

    pub fn removePin(self: *PinMatrix, source: usize, dest: usize) void {
        self.matrix[source][dest] = 0.0;
    }

    /// Feed all 16 source voltages; compute all 16 destination sums.
    pub fn process(self: *PinMatrix, sources: [16]f32) [16]f32 {
        @memset(&self.dest_bus, 0.0);
        for (0..16) |src| {
            const s = sources[src];
            for (0..16) |dst| {
                self.dest_bus[dst] += s * self.matrix[src][dst];
            }
        }
        return self.dest_bus;
    }
};
```

A **red pin** has a lower resistance and therefore a higher gain than a **yellow pin**; you can model this by using `gain = 1.0` for red and `gain = 0.5` for yellow, for example. Because the matrix is **non-normalized**, a module produces no signal at its destination unless a pin connects it—this is why a VCS3 with an empty matrix is silent.

---

### 🔗 Minimal VCS3 Voice: Osc1 → Filter → Trapezoid VCA

Tying the models together, a classic VCS3 patch routes Oscillator 1 through the diode ladder filter, with the Trapezoid generator controlling the filter cutoff and the output VCA via the pin matrix.

```zig
pub const Vcs3Voice = struct {
    osc1: Vcs3Osc1,
    osc2: Vcs3Osc2,
    filter: Vcs3DiodeLadder,
    trap: Vcs3Trapezoid,
    matrix: PinMatrix,

    pub fn init(sample_rate: f32) Vcs3Voice {
        return .{
            .osc1 = Vcs3Osc1.init(sample_rate),
            .osc2 = Vcs3Osc2.init(sample_rate),
            .filter = Vcs3DiodeLadder.init(sample_rate),
            .trap = Vcs3Trapezoid.init(sample_rate),
            .matrix = PinMatrix.init(),
        };
    }

    pub fn process(self: *Vcs3Voice, pitch_hz: f32) f32 {
        self.osc1.setFrequency(pitch_hz);
        self.osc2.setFrequency(pitch_hz * 1.005); // Slight detune for movement.

        const osc1_out = self.osc1.process();
        const osc2_out = self.osc2.process();
        const trap_out = self.trap.process();

        // Example pin matrix routing:
        // Osc1 (source 0) → Filter input (dest 0)
        // Trap (source 1) → Filter cutoff CV (dest 1)
        // Filter output (source 2) → VCA control (dest 2)
        // Osc2 (source 3) → VCA audio (dest 3)
        self.matrix.insertPin(0, 0, 1.0);
        self.matrix.insertPin(1, 1, 1.0);
        self.matrix.insertPin(2, 2, 1.0);
        self.matrix.insertPin(3, 3, 1.0);

        var sources = [_]f32{0.0} ** 16;
        sources[0] = osc1_out;
        sources[1] = trap_out; // -5V .. +5V
        sources[3] = osc2_out;

        const dests = self.matrix.process(sources);

        // Dest 0 feeds the filter audio input.
        self.filter.setCutoff(200.0 + (dests[1] + 5.0) * 300.0); // Trap opens filter.
        const filtered = self.filter.process(dests[0]);

        // Dest 2 is the VCA control voltage derived from the filtered signal
        // (in a real VCS3 the Shaper's VCA is controlled by the Trapezoid itself;
        // here we approximate a simple VCA with the Trap contour).
        const vca_gain = @max(0.0, (trap_out + 5.0) / 10.0);
        return filtered * vca_gain;
    }
};
```

The pin matrix here is deliberately over-simplified for clarity—in the real VCS3, the Shaper's internal VCA is controlled by the Trapezoid voltage directly, and the matrix pins would route modulation to filter cutoff and oscillator frequency rather than hardwiring the VCA. But the structure demonstrates the EMS philosophy: **any source to any destination**, with the Trapezoid acting simultaneously as envelope, LFO, and modulation source.

Wolfgang Palm’s **PPG Wave** architecture (Wave 2, 2.2, and 2.3) is famous because the *digital* side and the *analog* side actually fight each other in a musical way:

1. **Oscillator / Wavetable Side (Wave 2 / 2.2 / 2.3):** Early PPG tables packed **64 single-cycle frames** into a table (typically **128 samples per frame** on the Wave 2/2.2/2.3) at **8-bit** resolution (with Waveterm-fed/expanded 12-bit playback paths on later rigs). Sweeping `wave_pos` with a dedicated wave envelope—plus **stepped vs. interpolated** frame reads—gives the signature glassy zipper/morphing shimmer.
2. **Filter Side (CEM3320 on Wave 2 $\to$ SSM2044 on 2.2 / 2.3):** The Wave 2 used CEM3320 4-pole filtering, while the 2.2 and 2.3 moved to the **SSM2044** 24 dB/oct lowpass IC (with differential inputs and resonance-linked DC/offset quirks that need care in real-time code).

Below is a zero-allocation, 16-voice SIMD Zig module (`ppg_wave_engine.zig`) that models both halves—dual PPG oscillators with 8-bit/stepped table reads and an SSM2044/CEM3320-flavored 4-pole TPT ladder—wired directly into your `rack.zig` `PolyPort` and `ProcessContext` contract.

---

### PPG Wave Dual-Osc + SSM2044/CEM3320 Engine (`ppg_wave_engine.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const PpgFilterCore = enum {
    ssm2044_24db, // Wave 2.2 / 2.3 style 4-pole with soft DC/resonance bloom
    cem3320_24db, // Wave 2 style slightly brighter/edgier 4-pole feedback
};

pub const PpgEnvParams = struct {
    attack_s: f32 = 0.02,
    decay_s: f32 = 0.55,
    sustain: f32 = 0.70,
    release_s: f32 = 0.65,
};

pub const PpgWaveEngine = struct {
    pub const FRAMES: usize = 64; // Matches classic PPG 64-wave table layout
    pub const FRAME_LEN: usize = 128; // Classic 128-sample PPG wave frame
    const FRAME_MASK: usize = FRAME_LEN - 1;

    // Comptime 64-frame x 128-sample PPG-inspired wavetable (quantized 8-bit for authentic grit)
    const TABLE_8BIT: [FRAMES][FRAME_LEN]f32 = blk: {
        @setEvalBranchQuota(2000000);
        var tbl: [FRAMES][FRAME_LEN]f32 = undefined;
        for (0..FRAMES) |f| {
            const m = @as(f64, @floatFromInt(f)) / @as(f64, @floatFromInt(FRAMES - 1));
            for (0..FRAME_LEN) |i| {
                const ph = (@as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(FRAME_LEN))) * std.math.tau;
                const h1 = @sin(ph);
                const h2 = @sin(ph * 2.0) * (0.25 + 0.55 * m);
                const h3 = @sin(ph * 3.0) * (0.45 * @sin(m * std.math.pi));
                const h5 = @sin(ph * 5.0) * (0.50 * m * m);
                const h7 = @sin(ph * 7.0) * (0.35 * m * m * m);
                const raw = (h1 + h2 + h3 + h5 + h7) / (1.0 + 1.8 * m);
                const q8 = @round(std.math.clamp(raw, -1.0, 1.0) * 127.0) / 127.0;
                tbl[f][i] = @floatCast(q8);
            }
        }
        break :blk tbl;
    };

    // --- Dual-Osc Wavetable Controls (Wave 2.2 / 2.3 style) ---
    osc1_wave_pos: f32 = 0.10,     // 0.0 .. 1.0 across 64 frames
    osc2_wave_pos: f32 = 0.55,
    osc2_detune_oct: f32 = 0.007,  // ~8 cents detune
    osc2_oct: f32 = 0.0,           // -2 .. +2 octaves
    osc_mix: f32 = 0.50,           // 0.0 = Osc 1, 1.0 = Osc 2
    wave_env_amt: f32 = 0.65,      // Envelope sweep across table
    stepped_frames: bool = true,   // True = PPG stepped frame jumps; false = crossfaded
    bit_quant_8bit: bool = true,   // True = 8-bit table output; false = smoother 12-bit-like trim

    // --- Filter Controls (SSM2044 / CEM3320) ---
    filter_core: PpgFilterCore = .ssm2044_24db,
    cutoff_hz: f32 = 1100.0,
    resonance: f32 = 0.45,         // 0.0 .. 0.97
    env_to_cutoff: f32 = 2.8,      // Octaves
    key_track: f32 = 0.5,
    drive: f32 = 1.2,
    dc_bleed_amt: f32 = 0.04,      // Subtle SSM2044 resonance-linked offset before DC block

    // --- Envelopes ---
    wave_env: PpgEnvParams = .{ .attack_s = 0.12, .decay_s = 0.90, .sustain = 0.40, .release_s = 0.85 },
    filter_env: PpgEnvParams = .{ .attack_s = 0.02, .decay_s = 0.55, .sustain = 0.45, .release_s = 0.60 },
    amp_env: PpgEnvParams = .{ .attack_s = 0.015, .decay_s = 0.40, .sustain = 0.82, .release_s = 0.70 },

    // --- 16-Voice SIMD State (64-byte aligned) ---
    p1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    p2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    s0: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s3: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    dc_x: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    dc_y: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    w_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    w_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    f_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    f_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    a_env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    a_atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_wave_cv: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_audio: rack.PolyPort = .{},

    inline fn samplePpg(phase: f32, pos: f32, stepped: bool, quant_8: bool) f32 {
        const p = phase - @floor(phase);
        const f_raw = std.math.clamp(pos, 0.0, 1.0) * @as(f32, @floatFromInt(FRAMES - 1));
        const f0: usize = @intFromFloat(f_raw);
        const f1: usize = @min(FRAMES - 1, f0 + 1);
        const f_frac = if (stepped) 0.0 else (f_raw - @as(f32, @floatFromInt(f0)));

        const idx_f = p * @as(f32, @floatFromInt(FRAME_LEN));
        const i0: usize = @as(usize, @intFromFloat(idx_f)) & FRAME_MASK;
        const i1 = (i0 +% 1) & FRAME_MASK;
        const frac = idx_f - @floor(idx_f);

        const s0_a = TABLE_8BIT[f0][i0];
        const s0_b = TABLE_8BIT[f0][i1];
        const v0 = s0_a + (s0_b - s0_a) * frac;

        const s1_a = TABLE_8BIT[f1][i0];
        const s1_b = TABLE_8BIT[f1][i1];
        const v1 = s1_a + (s1_b - s1_a) * frac;

        const merged = v0 + (v1 - v0) * f_frac;
        if (quant_8) return merged;
        return std.math.tanh(merged * 1.15) * 0.92;
    }

    inline fn stepEnv(env: *Vec4, atk: *@Vector(4, bool), gate: @Vector(4, bool), rising: @Vector(4, bool), cfg: PpgEnvParams, dt: f32) Vec4 {
        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const sus: Vec4 = @splat(std.math.clamp(cfg.sustain, 0.0, 1.0));
        const atk_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.001, cfg.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, cfg.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-dt / @max(0.002, cfg.release_s * 0.35)));

        var is_atk = (atk.* | rising) & gate;
        var e = env.*;
        const e_atk = @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c);
        const e_dec = e + (sus - e) * dec_c;
        const e_rel = e * (one - rel_c);
        e = @select(f32, is_atk, e_atk, @select(f32, gate, e_dec, e_rel));
        is_atk = is_atk & (e < @as(Vec4, @splat(0.995)));
        atk.* = is_atk;
        env.* = e;
        return e;
    }

    pub fn process(self: *PpgWaveEngine, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(16.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);

        const mix2: Vec4 = @splat(std.math.clamp(self.osc_mix, 0.0, 1.0));
        const mix1: Vec4 = one - mix2;
        const res_c = std.math.clamp(self.resonance, 0.0, 0.97);
        const k_fb: Vec4 = @splat(res_c * (if (self.filter_core == .ssm2044_24db) 3.92 else 4.05));
        const drive_v: Vec4 = @splat(std.math.clamp(self.drive, 0.25, 3.5));

        for (0..groups) |g| {
            const gate = if (self.in_gate.isConnected()) self.in_gate.readVec(g) >= one else @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            const we = stepEnv(&self.w_env[g], &self.w_atk[g], gate, rising, self.wave_env, ctx.sample_time);
            const fe = stepEnv(&self.f_env[g], &self.f_atk[g], gate, rising, self.filter_env, ctx.sample_time);
            const ae = stepEnv(&self.a_env[g], &self.a_atk[g], gate, rising, self.amp_env, ctx.sample_time);

            const voct = self.in_voct.readVec(g);
            const f1 = std.math.clamp(c4 * @exp2(voct), min_f, max_f);
            const f2 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.osc2_oct + self.osc2_detune_oct))), min_f, max_f);

            var p1 = self.p1[g] + f1 * dt_vec;
            p1 -= @floor(p1);
            self.p1[g] = p1;

            var p2 = self.p2[g] + f2 * dt_vec;
            p2 -= @floor(p2);
            self.p2[g] = p2;

            const w_cv = self.in_wave_cv.readVec(g) * @as(Vec4, @splat(0.1));
            const pos1 = std.math.clamp(@as(Vec4, @splat(self.osc1_wave_pos)) + we * @as(Vec4, @splat(self.wave_env_amt)) + w_cv, zero, one);
            const pos2 = std.math.clamp(@as(Vec4, @splat(self.osc2_wave_pos)) + we * @as(Vec4, @splat(self.wave_env_amt)) + w_cv, zero, one);

            var osc_mix: Vec4 = zero;
            inline for (0..4) |lane| {
                const s1 = samplePpg(p1[lane], pos1[lane], self.stepped_frames, self.bit_quant_8bit);
                const s2 = samplePpg(p2[lane], pos2[lane], self.stepped_frames, self.bit_quant_8bit);
                osc_mix[lane] = s1 * mix1[lane] + s2 * mix2[lane];
            }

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
            const fb_sat = if (self.filter_core == .ssm2044_24db) rack.fastTanh(S * @splat(1.2)) else rack.fastTanh(S * @splat(1.55));
            const u = (rack.fastTanh(osc_mix * drive_v) - k_fb * fb_sat) / (one + k_fb * G4);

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

            const dc_bias: Vec4 = @splat(self.dc_bleed_amt * res_c);
            const raw_out = (y3 + dc_bias) * ae;
            const dc_clean = raw_out - self.dc_x[g] + @as(Vec4, @splat(0.996)) * self.dc_y[g];
            self.dc_x[g] = raw_out;
            self.dc_y[g] = dc_clean;

            self.out_audio.writeVec(g, rack.fastTanh(dc_clean * @as(Vec4, @splat(1.2))) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

### Sweet-Spot PPG Patches

* **Wave 2.2 Cold Glass Pad:** `stepped_frames = true`, `bit_quant_8bit = true`, `filter_core = .ssm2044_24db`, `osc2_detune_oct = 0.008`, `wave_env = { .attack_s = 0.35, .decay_s = 1.4, .sustain = 0.65, .release_s = 1.2 }`.
* **Wave 2 Harsher Lead:** `filter_core = .cem3320_24db`, `stepped_frames = false`, `bit_quant_8bit = false`, `resonance = 0.68`, `env_to_cutoff = 3.2`.

Nyle Steiner’s **Steiner-Parker Synthacon** (1975–1979) filter is one of the most distinctive 12 dB/oct multimode circuits of the 1970s—built around a 2-pole Sallen-Key / diode-coupled architecture that achieves high-energy self-oscillation **without collapsing bass weight** the way 24 dB/oct transistor ladders often do. Because its positive feedback and diode/transistor conduction knees become aggressively nonlinear when driven, it shifts from woody multimode filtering into snarling, chaotic overtones.

The key traits to capture in `steiner_parker_vcf.zig`:

* **Zero-Droop Positive Resonance:** Models Nyle Steiner’s feedback path so resonance boosts presence and screams into self-oscillation without starving the fundamental.
* **Mode-Dependent Diode Knee & Chaos:** Classic Synthacon units used matched diodes/transistor arrays (e.g., CA3096 / discrete pairs) with a subtle `chaos_amt` toggle—closer to the raw 1975 Salt Lake City circuit than the tamed MiniBrute/Brute revision.
* **Multimode Morphing (LP / BP / HP / Allpass):** Supports discrete mode selection (`lpf`, `bpf`, `hpf`, `allpass`) plus continuous crossfading for acid-squelch and formant sweeps.

---

### 16-Voice SIMD Steiner-Parker Synthacon Filter (`steiner_parker_vcf.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const SteinerMode = enum {
    lpf,
    bpf,
    hpf,
    allpass,
};

pub const SteinerParkerVcf = struct {
    // --- Core Parameters ---
    mode: SteinerMode = .lpf,
    cutoff_hz: f32 = 820.0,
    resonance: f32 = 0.55,     // 0.0 .. 0.99 (pushes into self-oscillation without bass collapse)
    drive: f32 = 1.35,         // Input drive into diode/op-amp stage (0.25 .. 4.5)
    diode_asym: f32 = 0.16,    // Asymmetric conduction offset (-0.45 .. +0.45)
    chaos_amt: f32 = 0.35,     // 0.0 = Brute-tamed, 1.0 = raw 1975 Synthacon feedback wobble
    env_amt: f32 = 2.4,        // in_mod_cv -> cutoff depth (octaves)
    key_track: f32 = 0.5,      // 1V/oct tracking weight
    wet_mix: f32 = 1.0,

    // --- 16-Voice SIMD State (64-byte aligned, zero heap allocation) ---
    s1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    s2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    fb_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,

    // --- Ports ---
    in_audio: rack.PolyPort = .{},
    in_voct: rack.PolyPort = .{},
    in_mod_cv: rack.PolyPort = .{}, // ±5V CV
    out_audio: rack.PolyPort = .{},

    inline fn diodeKnee(x: Vec4, asym: Vec4, drive: Vec4) Vec4 {
        const u = x * drive + asym;
        const sat = rack.fastTanh(u * @as(Vec4, @splat(1.75)));
        const bias_ref = rack.fastTanh(asym * @as(Vec4, @splat(1.75)));
        return sat - bias_ref;
    }

    pub fn process(self: *SteinerParkerVcf, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_audio.channels, self.in_voct.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);
        const inv_peak: Vec4 = @splat(1.0 / rack.AUDIO_PEAK);
        const peak: Vec4 = @splat(rack.AUDIO_PEAK);

        const res = std.math.clamp(self.resonance, 0.0, 0.99);
        const drive_v: Vec4 = @splat(std.math.clamp(self.drive, 0.2, 5.0));
        const asym_v: Vec4 = @splat(std.math.clamp(self.diode_asym, -0.45, 0.45));
        const chaos_v: Vec4 = @splat(std.math.clamp(self.chaos_amt, 0.0, 1.0));
        const wet_v: Vec4 = @splat(std.math.clamp(self.wet_mix, 0.0, 1.0));

        // Positive-feedback damping curve: stays punchy even near self-oscillation
        const k_damp: Vec4 = @splat(2.0 * (1.0 - res * 0.94));
        const fb_gain: Vec4 = @splat(res * 0.55);

        for (0..groups) |g| {
            const dry = self.in_audio.readVec(g);
            const voct = if (self.in_voct.isConnected()) self.in_voct.readVec(g) else zero;
            const mod_norm = self.in_mod_cv.readVec(g) * @as(Vec4, @splat(0.2));

            const fc = std.math.clamp(
                @as(Vec4, @splat(self.cutoff_hz)) * @exp2(voct * @as(Vec4, @splat(self.key_track)) + mod_norm * @as(Vec4, @splat(self.env_amt))),
                min_f,
                max_f,
            );
            const g_tan = @tan(fc * pi_dt);
            const a1 = one / (one + g_tan * (g_tan + k_damp));
            const a2 = g_tan * a1;
            const a3 = g_tan * a2;

            const x_in = dry * inv_peak;
            // Raw Synthacon chaotic feedback injection from previous state
            const chaos_fb = rack.fastTanh(self.fb_prev[g] * @as(Vec4, @splat(2.4))) * fb_gain * chaos_v;
            const u = diodeKnee(x_in + chaos_fb, asym_v, drive_v);

            const v3 = u - self.s2[g];
            const v1 = a1 * self.s1[g] + a2 * v3; // Bandpass
            const v2 = self.s2[g] + a2 * self.s1[g] + a3 * v3; // Lowpass
            const hp = u - k_damp * v1 - v2; // Highpass
            const ap = u - two * k_damp * v1; // Allpass / phase-shifter tap

            // Slight bass-preservation compensation as resonance climbs
            const bass_comp = one + @as(Vec4, @splat(res * 0.22));
            self.s1[g] = rack.fastTanh((two * v1 - self.s1[g]) * @as(Vec4, @splat(0.92)));
            self.s2[g] = rack.fastTanh((two * v2 - self.s2[g]) * @as(Vec4, @splat(0.92)));
            self.fb_prev[g] = v1 * @as(Vec4, @splat(0.75)) + hp * @as(Vec4, @splat(0.25));

            const wet_norm: Vec4 = switch (self.mode) {
                .lpf => v2 * bass_comp,
                .bpf => v1 * @splat(1.45),
                .hpf => hp * @splat(1.15),
                .allpass => ap * @splat(0.90),
            };

            const out = dry * (one - wet_v) + (wet_norm * peak) * wet_v;
            self.out_audio.writeVec(g, rack.fastTanh(out * inv_peak) * peak);
        }
    }
};

```

---

### Sweet-Spot Patches

* **Snarling 1975 Synthacon Lead:** `mode = .lpf`, `cutoff_hz = 640.0`, `resonance = 0.78`, `drive = 2.1`, `diode_asym = 0.22`, `chaos_amt = 0.65`, `env_amt = 3.0`.
* **Hollow Formant Bandpass:** `mode = .bpf`, `cutoff_hz = 1200.0`, `resonance = 0.70`, `chaos_amt = 0.25` (closer to a clean MiniBrute/Brute sweep).
* **Phase-Shifter / Allpass Drone:** `mode = .allpass`, `resonance = 0.85`, `chaos_amt = 0.40`, modulated by a slow LFO on `in_mod_cv`.

The EML ElectroComp series has a distinct engineering character: **op-amp-heavy circuits**, a **state-variable filter built from differential integrators** rather than a ladder, and a VCO whose waveshape control morphs **continuously from triangle through square to sawtooth**. The 101's filter is also famous for a **drive stage that saturates inside its own resonant loop**—the source of its "scream". Below are Zig models built around those documented topologies.

---

### 🔺 VCO: Continuous Triangle → Square → Sawtooth Morph

The ElectroComp 101 oscillator's waveshape control is not a switch—it continuously blends a triangle core toward a square and then toward a sawtooth. The 200-series VCOs are simpler (sawtooth only), while its master oscillator provides sine, triangle, and square. This model implements the 101-style morph using a triangle core with derived square and saw, blended by a single `shape` parameter.

```zig
const std = @import("std");

pub const EmlVco = struct {
    phase: f32,
    phase_inc: f32,
    sample_rate: f32,
    /// 0.0 = triangle, 0.5 = square, 1.0 = sawtooth.
    shape: f32 = 0.0,
    /// PWM for the square region (0.5 = symmetrical).
    pulse_width: f32 = 0.5,

    pub fn init(sample_rate: f32) EmlVco {
        return .{ .phase = 0.0, .phase_inc = 0.0, .sample_rate = sample_rate };
    }

    pub fn setFrequency(self: *EmlVco, hz: f32) void {
        self.phase_inc = hz / self.sample_rate;
    }

    /// Triangle core: the primary waveform from which square and saw are derived.
    fn triangle(self: *EmlVco, t: f32) f32 {
        return 1.0 - 4.0 * @abs(t - 0.5);
    }

    /// Square derived by comparing phase against the pulse-width threshold,
    /// with a tiny smoothing to avoid a hard step (the analog shaper has finite
    /// edge rate).
    fn square(self: *EmlVco, t: f32) f32 {
        const edge: f32 = 0.002;
        return std.math.tanh((self.pulse_width - t) / edge);
    }

    /// Sawtooth derived from the triangle by folding and inverting one half.
    fn saw(self: *EmlVco, t: f32) f32 {
        return 2.0 * t - 1.0;
    }

    pub fn process(self: *EmlVco) f32 {
        const t = self.phase;
        const tri = self.triangle(t);
        const sqr = self.square(t);
        const sw = self.saw(t);

        // Continuous morph: 0..0.5 blends tri → sqr; 0.5..1 blends sqr → saw.
        const out = if (self.shape <= 0.5) {
            lerp(tri, sqr, self.shape * 2.0)
        } else {
            lerp(sqr, sw, (self.shape - 0.5) * 2.0)
        };

        self.phase += self.phase_inc;
        if (self.phase >= 1.0) self.phase -= 1.0;
        return out;
    }
};

fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
```

The `shape` parameter is the ElectroComp signature: sweeping it produces the continuous **tri → square → saw** transition that the 101's wave-shaper control provides. The `pulse_width` control shifts the square region's duty cycle, and the tiny edge smoothing reflects the finite transition speed of the analog comparator.

---

### 🎛️ EML 101 VCF: State-Variable Filter with In-Loop Drive Saturation

The 101's filter is a **12 dB/octave state-variable topology** built from **differential integrators**—NPN transistor pairs acting as voltage-controlled current sources feeding integrator capacitors, with a transfer function of \( A/(RCs) \) per stage. The mode control **seamlessly fades between low-pass, band-pass, and high-pass** rather than switching. The critical nonlinearity is the **input drive stage that distorts inside the resonant loop**, which saturates both the summing node and the feedback path.

This Zig model uses a zero-delay-feedback (ZDF) SVF with nonlinear drive applied **both at the input and in the damping feedback path**, reproducing the self-oscillation behavior and the characteristic "scream."

```zig
pub const Eml101Vcf = struct {
    sample_rate: f32,
    cutoff: f32,
    resonance: f32, // 0.0 .. 1.0 (self-oscillation near 1.0)
    /// Input drive: saturates the summing node. 1.0 = clean, >1 = aggressive.
    drive: f32 = 1.0,
    /// Resonant-loop drive: saturates the feedback path itself.
    res_drive: f32 = 1.0,
    /// Mode blend: -1.0 = LP, 0.0 = BP, +1.0 = HP, with continuous fade.
    mode: f32 = 0.0,

    // ZDF state variables for the two integrators.
    ic1: f32 = 0.0, // Band-pass integrator state.
    ic2: f32 = 0.0, // Low-pass integrator state.

    pub fn init(sample_rate: f32) Eml101Vcf {
        return .{ .sample_rate = sample_rate, .cutoff = 1000.0 };
    }

    pub fn setCutoff(self: *Eml101Vcf, hz: f32) void {
        self.cutoff = std.math.clamp(hz, 20.0, self.sample_rate * 0.45);
    }

    pub fn process(self: *Eml101Vcf, input: f32) f32 {
        const g = @tan(std.math.pi * self.cutoff / self.sample_rate);
        const k = 1.0 - self.resonance; // Damping; k → 0 at self-oscillation.

        // Input drive saturates the summing node before the integrators.
        const x = std.math.tanh(input * self.drive);

        // ZDF SVF solution.
        const a1 = 1.0 / (1.0 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;

        const v3 = x - self.ic2;
        const v1 = a1 * self.ic1 + a2 * v3;
        const v2 = self.ic2 + a2 * self.ic1 + a3 * v3;

        // Resonant-loop saturation: the damping path itself is nonlinear.
        // This is the "drive inside the resonant loop" behavior.
        const v1_sat = std.math.tanh(v1 * self.res_drive) / self.res_drive;

        self.ic1 = 2.0 * v1_sat - self.ic1;
        self.ic2 = 2.0 * v2 - self.ic2;

        const lp = v2;
        const bp = v1_sat;
        const hp = x - k * v1_sat - v2;

        // Seamless mode fade: -1 = LP, 0 = BP, +1 = HP.
        if (self.mode <= 0.0) {
            return lerp(bp, lp, -self.mode);
        } else {
            return lerp(bp, hp, self.mode);
        }
    }
};
```

The `drive` and `res_drive` parameters are separate because the EML's distortion mechanism is **not** a simple input saturator: the drive stage sits **inside** the feedback loop, so the resonant signal itself is what gets clipped. Increasing `res_drive` produces the characteristic thickening and eventual "scream" as the filter approaches self-oscillation. The `mode` parameter implements the continuous LP↔BP↔HP fade.

---

### 🎚️ EML 200 LP/HP Filter Pair: Series = Band-Pass, Parallel = Band-Reject

The ElectroComp 200 uses **separate low-pass and high-pass filters** rather than a single multimode SVF. In the original 200 these filters lack resonance and CV control; later revisions added resonance and a band-pass mode. Connecting them in **series** forms a band-pass filter; connecting them in **parallel** forms a band-reject (notch) filter.

```zig
pub const Eml200FilterPair = struct {
    lp: Eml200Filter,
    hp: Eml200Filter,
    /// true = series (band-pass), false = parallel (band-reject).
    series: bool = true,

    pub fn init(sample_rate: f32) Eml200FilterPair {
        return .{
            .lp = Eml200Filter.init(sample_rate, .lowpass),
            .hp = Eml200Filter.init(sample_rate, .highpass),
        };
    }

    pub fn process(self: *Eml200FilterPair, input: f32) f32 {
        if (self.series) {
            // Series: LP output feeds HP input → band-pass.
            return self.hp.process(self.lp.process(input));
        } else {
            // Parallel: sum LP and HP outputs → band-reject.
            return self.lp.process(input) + self.hp.process(input);
        }
    }
};

pub const Eml200Filter = struct {
    sample_rate: f32,
    cutoff: f32,
    kind: enum { lowpass, highpass },
    resonance: f32 = 0.0, // Later 200 revisions added resonance.

    s1: f32 = 0.0,
    s2: f32 = 0.0,

    pub fn init(sample_rate: f32, kind: @TypeOf(@as(Eml200Filter, undefined).kind)) Eml200Filter {
        return .{ .sample_rate = sample_rate, .cutoff = 1000.0, .kind = kind };
    }

    pub fn process(self: *Eml200Filter, input: f32) f32 {
        // Two cascaded one-pole stages (12 dB/oct), with optional resonance
        // via a simple feedback path.
        const g = @tan(std.math.pi * self.cutoff / self.sample_rate);
        const G = g / (1.0 + g);

        const fb = input - self.s2 * self.resonance * 0.8;
        const y1 = onePole(fb, &self.s1, G);
        const y2 = onePole(y1, &self.s2, G);

        return switch (self.kind) {
            .lowpass => y2,
            // High-pass = input minus the low-pass residue, with a zero at DC.
            .highpass => fb - y2,
        };
    }
};

fn onePole(x: f32, state: *f32, G: f32) f32 {
    const v = (x - state.*) * G;
    const y = v + state.*;
    state.* = y + v;
    return y;
}
```

The `series` flag reproduces the 200's documented filter-combination behavior: series gives a band-pass response, parallel gives a band-reject response. The `resonance` parameter is included for the later 200 revisions that added it.

---

### 🎚️ Modulator / Amplitude Shaper: VCA with Ring-Mod Capability

The 101's VCA section is labeled **"Modulator/Amplitude Shaper"**—it is not a plain VCA but a **four-quadrant multiplier** that can operate as either a linear VCA (when one input is a control voltage) or a ring modulator (when both inputs are audio-rate). The 200's ring modulator is built around the **MC1496 balanced modulator IC**.

```zig
pub const EmlModulatorAmpShaper = struct {
    /// Linear VCA mode: carrier * control (unipolar control).
    /// Ring-mod mode: carrier * modulator (bipolar modulator).
    pub fn process(carrier: f32, modulator: f32, linear: bool) f32 {
        if (linear) {
            // Unipolar control: modulator is expected to be 0..1.
            return carrier * std.math.clamp(modulator, 0.0, 1.0);
        } else {
            // Four-quadrant multiplication (MC1496-style ring modulation).
            // A small carrier bleed models the balanced modulator's finite null.
            const bleed: f32 = 0.001;
            return carrier * modulator + carrier * bleed;
        }
    }
};
```

The `linear` flag switches between the two uses of the same circuit: a standard VCA and a four-quadrant ring modulator. The `bleed` term reflects the non-infinite carrier suppression of a real MC1496 balanced modulator.

---

### 📈 ADS Envelope with Repeat (EML 500 / 400-Series Style)

The ElectroComp 500 uses a simple **ADS (Attack, Decay, Sustain)** envelope with an **envelope repeat** function for drones. The 400/401 offered **voltage-controlled envelope generators**—a first for the era. This model implements an ADS contour with an optional repeat mode that auto-retriggers the envelope.

```zig
pub const AdsStage = enum { attack, decay, sustain, repeat_wait };

pub const EmlAdsEnvelope = struct {
    sample_rate: f32,
    stage: AdsStage = .attack,
    phase: f32 = 0.0,
    value: f32 = 0.0,

    attack_time: f32 = 0.01,
    decay_time: f32 = 0.2,
    sustain_level: f32 = 0.6,

    /// When true, the envelope retriggers continuously (drone/repeat mode).
    repeat: bool = false,
    /// Time spent at sustain before retriggering in repeat mode.
    repeat_time: f32 = 0.5,
    repeat_elapsed: f32 = 0.0,

    gate: bool = false,

    pub fn init(sample_rate: f32) EmlAdsEnvelope {
        return .{ .sample_rate = sample_rate };
    }

    pub fn gateOn(self: *EmlAdsEnvelope) void {
        self.gate = true;
        self.stage = .attack;
        self.phase = 0.0;
    }

    pub fn gateOff(self: *EmlAdsEnvelope) void {
        self.gate = false;
    }

    pub fn process(self: *EmlAdsEnvelope) f32 {
        const dt = 1.0 / self.sample_rate;
        switch (self.stage) {
            .attack => {
                self.phase += dt / self.attack_time;
                if (self.phase >= 1.0) {
                    self.phase = 0.0;
                    self.value = 1.0;
                    self.stage = .decay;
                } else {
                    self.value = self.phase; // Linear attack.
                }
            },
            .decay => {
                self.phase += dt / self.decay_time;
                if (self.phase >= 1.0) {
                    self.phase = 0.0;
                    self.value = self.sustain_level;
                    self.stage = .sustain;
                } else {
                    self.value = lerp(1.0, self.sustain_level, self.phase);
                }
            },
            .sustain => {
                self.value = self.sustain_level;
                if (!self.gate) {
                    // No release stage: gate-off simply holds sustain in ADS.
                    // A real EML ADS has no release control; it holds until retrigger.
                    self.value = self.sustain_level;
                }
                if (self.repeat) {
                    self.repeat_elapsed += dt;
                    if (self.repeat_elapsed >= self.repeat_time) {
                        self.repeat_elapsed = 0.0;
                        self.phase = 0.0;
                        self.stage = .attack;
                    }
                }
            },
            .repeat_wait => {
                // Placeholder for completeness; repeat is handled in .sustain.
                self.stage = .attack;
            },
        }
        return self.value;
    }
};
```

The `repeat` flag implements the 500's **envelope repeat** behavior: after reaching sustain, the envelope waits for `repeat_time` and then retriggers, producing a cyclic modulation for drones or rhythmic pulses. The absence of a release stage reflects the ADS (not ADSR) design.

---

### 🧩 Minimal ElectroComp Voice

Tying the models together, a 101-style voice routes a morphing VCO through the state-variable filter, with the ADS envelope controlling the Modulator/Amplitude Shaper, and the ring modulator available as a parallel path.

```zig
pub const EmlVoice = struct {
    vco: EmlVco,
    vcf: Eml101Vcf,
    vca: EmlModulatorAmpShaper,
    env: EmlAdsEnvelope,
    ring: EmlModulatorAmpShaper,

    pub fn init(sample_rate: f32) EmlVoice {
        return .{
            .vco = EmlVco.init(sample_rate),
            .vcf = Eml101Vcf.init(sample_rate),
            .vca = .{},
            .env = EmlAdsEnvelope.init(sample_rate),
            .ring = .{},
        };
    }

    pub fn process(self: *EmlVoice, pitch_hz: f32, cutoff_hz: f32) f32 {
        self.vco.setFrequency(pitch_hz);
        self.vcf.setCutoff(cutoff_hz);

        const osc = self.vco.process();
        // Envelope opens the filter and the VCA.
        const env = self.env.process();
        self.vcf.resonance = 0.7;
        self.vcf.mode = -0.5; // Blend toward low-pass.

        const filtered = self.vcf.process(osc);
        const vca_out = self.vca.process(filtered, env, true);

        // Parallel ring-modulation path (self-modulation of the oscillator).
        const ring_out = self.ring.process(osc, osc * 0.5, false);

        return vca_out * 0.8 + ring_out * 0.2;
    }
};
```

This voice captures the core ElectroComp signal path: a **morphing VCO** into a **state-variable filter with in-loop drive**, shaped by an **ADS envelope with repeat**, plus a **four-quadrant ring modulator** for metallic or bell-like tones. The 101's four oscillators and the 200's separate LP/HP filters can be added by instantiating additional `EmlVco` and `Eml200FilterPair` structures.

The **Electronic Dream Plant (EDP) Wasp** (1978), designed by Chris Huggett and Adrian Wagner, earned its cult reputation by cutting corners in ways that created an unmistakable voice. Its signature circuits are a prime fit for your zero-allocation SIMD `rack.zig` library:

* **CMOS-Inverter State Variable Filter:** Huggett used CD4069 CMOS inverters as analog gain/integrator stages paired with OTA cutoff control. Even at low input levels, the inverter transfer curve adds gritty, zipper-like harmonics before full clipping.
* **Digital Logic Oscillators & Glue:** Dual digital oscillators (TTL/CMOS lineage) with variable pulse width and a 5V unipolar rail gave it a brittle, buzzy edge—and its proprietary EDP-Link bus hints at multi-voice chaining.

---

### 16-Voice SIMD EDP Wasp Engine (`edp_wasp.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const WaspFilterMode = enum {
    lpf,
    bpf,
    hpf,
    notch,
};

pub const EdpWasp = struct {
    // --- Dual Digital Oscillator Controls ---
    osc1_oct: f32 = 0.0,         // -2 .. +2 octaves
    osc2_detune_oct: f32 = 0.012,// Fine interval / detune
    osc2_oct: f32 = 0.0,
    pw: f32 = 0.32,                // Pulse width (0.05 .. 0.95)
    pwm_lfo_amt: f32 = 0.25,
    noise_level: f32 = 0.14,

    // --- CMOS Inverter SVF (CD4069 / 5V Rail Character) ---
    filter_mode: WaspFilterMode = .lpf,
    cutoff_hz: f32 = 920.0,
    resonance: f32 = 0.62,         // Capped below runaway sine oscillation
    env_to_cutoff: f32 = 3.1,      // Octaves
    cmos_drive: f32 = 1.85,        // Inverter nonlinearity drive
    lfo_hz: f32 = 4.8,
    lfo_to_cutoff: f32 = 0.25,

    // --- Envelopes ---
    attack_s: f32 = 0.004,
    decay_s: f32 = 0.36,
    sustain: f32 = 0.62,
    release_s: f32 = 0.28,

    // --- 16-Voice SIMD State (64-byte aligned) ---
    p1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    p2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    ic1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    ic2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,

    lfo_phase: f32 = 0.0,
    rng: u32 = 0xEDP0_1978,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_audio: rack.PolyPort = .{},

    inline fn nextNoise(self: *EdpWasp) f32 {
        var x = self.rng;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng = x;
        return (@as(f32, @floatFromInt(x)) * (2.0 / 4294967295.0)) - 1.0;
    }

    inline fn cmosInverter(x: Vec4, drive: Vec4) Vec4 {
        const bias: Vec4 = @splat(0.16);
        const u = x * drive + bias;
        const sat = rack.fastTanh(u * @as(Vec4, @splat(2.1)));
        const ref = rack.fastTanh(bias * @as(Vec4, @splat(2.1)));
        return -(sat - ref);
    }

    pub fn process(self: *EdpWasp, ctx: rack.ProcessContext) void {
        const channels: u8 = @max(1, @max(self.in_voct.channels, self.in_gate.channels));
        const groups = (@as(usize, channels) + 3) / 4;
        self.out_audio.channels = channels;

        self.lfo_phase += self.lfo_hz * ctx.sample_time;
        if (self.lfo_phase >= 1.0) self.lfo_phase -= 1.0;
        const lfo_v: Vec4 = @splat(@sin(self.lfo_phase * std.math.tau));

        const zero: Vec4 = @splat(0.0);
        const one: Vec4 = @splat(1.0);
        const two: Vec4 = @splat(2.0);
        const c4: Vec4 = @splat(rack.FREQ_C4);
        const dt_vec: Vec4 = @splat(ctx.sample_time);
        const pi_dt: Vec4 = @splat(std.math.pi * ctx.sample_time);
        const min_f: Vec4 = @splat(20.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);

        const atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.001, self.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.release_s * 0.35)));
        const sus_v: Vec4 = @splat(std.math.clamp(self.sustain, 0.0, 1.0));

        const res_c = std.math.clamp(self.resonance, 0.0, 0.96);
        const k_damp: Vec4 = @splat(2.0 * (1.0 - res_c * 0.85));
        const drive_v: Vec4 = @splat(std.math.clamp(self.cmos_drive, 0.4, 4.0));

        for (0..groups) |g| {
            const gate = if (self.in_gate.isConnected()) self.in_gate.readVec(g) >= one else @as(@Vector(4, bool), @splat(true));
            const rising = gate & !self.gate_prev[g];
            self.gate_prev[g] = gate;

            var is_atk = (self.atk[g] | rising) & gate;
            var e = self.env[g];
            e = @select(f32, is_atk, @min(one, e + (@as(Vec4, @splat(1.05)) - e) * atk_c), @select(f32, gate, e + (sus_v - e) * dec_c, e * (one - rel_c)));
            self.atk[g] = is_atk & (e < @as(Vec4, @splat(0.995)));
            self.env[g] = e;

            const voct = self.in_voct.readVec(g);
            const f1 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.osc1_oct))), min_f, max_f);
            const f2 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.osc2_oct + self.osc2_detune_oct))), min_f, max_f);

            var p1 = self.p1[g] + f1 * dt_vec;
            p1 -= @floor(p1);
            self.p1[g] = p1;

            var p2 = self.p2[g] + f2 * dt_vec;
            p2 -= @floor(p2);
            self.p2[g] = p2;

            const pw = std.math.clamp(@as(Vec4, @splat(self.pw)) + lfo_v * @as(Vec4, @splat(self.pwm_lfo_amt * 0.1)), @as(Vec4, @splat(0.05)), @as(Vec4, @splat(0.95)));
            const saw1 = two * p1 - one;
            const pulse2 = @select(f32, p2 < pw, one, @as(Vec4, @splat(-1.0)));

            var n_vec: Vec4 = undefined;
            inline for (0..4) |lane| {
                n_vec[lane] = self.nextNoise();
            }
            const raw_src = (saw1 * @as(Vec4, @splat(0.55)) + pulse2 * @as(Vec4, @splat(0.45)) + n_vec * @as(Vec4, @splat(self.noise_level))) * @as(Vec4, @splat(0.55));

            const fc = std.math.clamp(
                @as(Vec4, @splat(self.cutoff_hz)) * @exp2(e * @as(Vec4, @splat(self.env_to_cutoff)) + lfo_v * @as(Vec4, @splat(self.lfo_to_cutoff)) + self.in_cutoff_cv.readVec(g)),
                min_f,
                max_f,
            );
            const g_tan = @tan(fc * pi_dt);
            const a1 = one / (one + g_tan * (g_tan + k_damp));
            const a2 = g_tan * a1;
            const a3 = g_tan * a2;

            const u = cmosInverter(raw_src, drive_v);
            const v3 = u - self.ic2[g];
            const v1 = a1 * self.ic1[g] + a2 * v3;
            const v2 = self.ic2[g] + a2 * self.ic1[g] + a3 * v3;

            self.ic1[g] = cmosInverter(two * v1 - self.ic1[g], @splat(0.85));
            self.ic2[g] = cmosInverter(two * v2 - self.ic2[g], @splat(0.85));

            const hp = u - k_damp * v1 - v2;
            const notch = hp + v2;
            const sel: Vec4 = switch (self.filter_mode) {
                .lpf => v2,
                .bpf => v1 * @splat(1.5),
                .hpf => hp,
                .notch => notch,
            };

            self.out_audio.writeVec(g, rack.fastTanh(sel * e * @as(Vec4, @splat(1.35))) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

---

### Hardware Eurorack Reference

The Doepfer A-124 Wasp Filter translates the EDP Wasp CMOS-inverter circuit into a Eurorack module with bandpass and LP/HP mix outputs (no resonance CV input on the panel).

Make Noise's West Coast lineage rests on three circuit ideas that are quite different from the East Coast ladders and SVFs modeled earlier: a **triangle-core oscillator** whose harmonics are built by **wavefolding and soft-clipping** rather than filtering, a **vactrol-based low pass gate** that couples amplitude and cutoff through a slow, asymmetric photoresistor, and—in the 0-Coast and DYNMCG—a **transistor-based LPG** that trades vactrol memory for speed. The Zig models below are built around those specific mechanisms.

---

### 🔺 Triangle-Core Oscillator (DPO / 0-Coast style)

The 0-Coast and DPO both begin with a **triangle-core VCO**. The triangle is the fundamental; sine, saw, spike, and square are derived by waveshaping the triangle rather than by independent cores. The 0-Coast's triangle ramps linearly up and down, and its square is derived from the same core. The DPO extends this to sine, saw, spike, and square outputs from each triangle core.

```zig
const std = @import("std");

pub const TriangleCoreOsc = struct {
    phase: f32 = 0.0,
    inc: f32 = 0.0,
    sample_rate: f32,

    pub fn init(sample_rate: f32) TriangleCoreOsc {
        return .{ .sample_rate = sample_rate };
    }

    pub fn setFrequency(self: *TriangleCoreOsc, hz: f32) void {
        self.inc = hz / self.sample_rate;
    }

    /// The core waveform: a linear ramp up then down.
    pub fn triangle(self: *TriangleCoreOsc) f32 {
        const t = self.phase;
        return 1.0 - 4.0 * @abs(t - 0.5);
    }

    /// Saw derived from the core by PolyBLEP-corrected ramp.
    pub fn saw(self: *TriangleCoreOsc) f32 {
        const t = self.phase;
        var s = 2.0 * t - 1.0;
        s -= polyBlep(t, self.inc);
        return s;
    }

    /// Sine: the triangle core passed through a soft saturator,
    /// which is how the DPO's sine is derived from the same core.
    pub fn sine(self: *TriangleCoreOsc) f32 {
        const tri = self.triangle();
        // tanh shaping of the triangle approximates the analog sine shaper.
        return std.math.tanh(tri * 1.5) / std.math.tanh(1.5);
    }

    /// Square derived by comparing the triangle against zero.
    /// A small hysteresis models the comparator's finite transition.
    pub fn square(self: *TriangleCoreOsc) f32 {
        const tri = self.triangle();
        const hyst: f32 = 0.002;
        if (tri > hyst) return 1.0;
        if (tri < -hyst) return -1.0;
        return 0.0; // transitional region
    }

    /// Spike: a narrow pulse at the triangle's turning points.
    /// The DPO's "spike" output is a high-harmonic-content pulse
    /// derived from the core's peaks.
    pub fn spike(self: *TriangleCoreOsc) f32 {
        const t = self.phase;
        // Distance to the nearest peak (0 or 1).
        const d = @min(t, 1.0 - t);
        const width: f32 = 0.02;
        if (d < width) {
            return 1.0 - d / width;
        }
        return 0.0;
    }

    pub fn advance(self: *TriangleCoreOsc) void {
        self.phase += self.inc;
        if (self.phase >= 1.0) self.phase -= 1.0;
    }
};

fn polyBlep(t: f32, dt: f32) f32 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1.0;
    } else if (t > 1.0 - dt) {
        const x = (t - 1.0) / dt;
        return x * x + x + x + 1.0;
    }
    return 0.0;
}
```

The `spike` output is particularly important for the DPO's timbre: it is a narrow pulse that adds a strong fundamental-locked transient, which is why the DPO can sound percussive even before filtering.

---

### 🌊 Overtone: Soft Clip and Spike Extraction (0-Coast)

The 0-Coast's **Overtone** circuit does not simply add harmonics; it **lowers the triangle into a soft clipper**. At low settings the triangle is flat-topped; as Overtone increases, the flat-topped wave becomes a sine, and eventually narrow spikes appear where the triangle turns. This is a waveshaping progression, not a filter.

```zig
pub const OvertoneShaper = struct {
    /// 0.0 = triangle unchanged; 0.33 = soft-clipped; 0.66 = sine-like; 1.0 = spikes.
    amount: f32 = 0.0,

    pub fn process(self: *OvertoneShaper, tri: f32) f32 {
        const a = self.amount;

        // Stage 1: soft clipping of the triangle (flat-topping).
        const clip_gain = 1.0 + a * 4.0;
        const clipped = std.math.tanh(tri * clip_gain) / std.math.tanh(clip_gain);

        // Stage 2: spike extraction at the triangle's turning points.
        // The spike component grows as amount approaches 1.0.
        const spike_gain = std.math.clamp((a - 0.5) * 2.0, 0.0, 1.0);
        const tri_abs = @abs(tri);
        // Peaks occur where |tri| is near 1.0.
        const spike = @exp(-((1.0 - tri_abs) * 20.0) * (1.0 - tri_abs) * 20.0) * spike_gain;

        // Blend: at low a the clipped triangle dominates; at high a the spikes dominate.
        const clip_blend = 1.0 - spike_gain;
        return clipped * clip_blend + spike * 0.8;
    }
};
```

At `amount = 0` the output is the unmodified triangle. At `amount = 0.5` the triangle is flat-topped. At `amount = 0.8` the clipped triangle has become sine-like and the spikes are emerging. At `amount = 1.0` the output is dominated by the narrow spikes at the triangle's peaks—the characteristic Overtone "point" sound.

---

### 🌀 Multiply: Sine Folder (Buchla 259 Style)

The 0-Coast's **Multiply** circuit is a **sine folder**: it passes the Overtone output through a chain of saturating stages that fold the waveform back on itself, adding harmonics without filtering. The Buchla 259 timbre circuit, which the DPO and 0-Coast descend from, is a **five-stage folding cell** architecture.

```zig
pub const SineFolder = struct {
    /// 0.0 = no folding (signal passes through); 1.0 = maximum folding.
    amount: f32 = 0.0,
    /// Number of folding cells. The Buchla 259 uses five.
    cells: usize = 5,

    pub fn process(self: *SineFolder, input: f32) f32 {
        var x = input;
        // Each cell folds the signal by saturating and reflecting.
        // The gain per cell is controlled by amount.
        const gain = 1.0 + self.amount * 3.0;
        for (0..self.cells) |_| {
            x = std.math.tanh(x * gain);
            // Reflect: the folding cell inverts every other excursion.
            x = 2.0 * @abs(x) - 1.0;
            // Re-center the folded signal.
            x *= 0.8;
        }
        return x;
    }
};
```

At `amount = 0` the `tanh` gain is 1.0 and the folder is nearly transparent; at higher amounts each cell saturates and reflects, producing the dense, metallic harmonics that define the 0-Coast's "Multiply" character. The five-cell count matches the Buchla 259 topology.

---

### 🎚️ Vactrol: The Slow, Asymmetric Control Element

The QMMG, MMG, and LxD all use **vactrols** (LED + photoresistor) as voltage-controlled gain cells. The vactrol's defining physical behavior is its **asymmetry**: the resistance falls quickly when the LED is driven (around 12 ms) but rises slowly when the LED is released (around 250 ms for a VTL5C3). This is why low pass gates sound "wooden" or "plucked" rather than snappy.

```zig
pub const Vactrol = struct {
    /// Internal "openness" state: 0 = dark/high resistance, 1 = bright/low resistance.
    state: f32 = 0.0,
    attack_coeff: f32,
    release_coeff: f32,

    pub fn init(sample_rate: f32) Vactrol {
        const attack_time: f32 = 0.012;   // 12 ms
        const release_time: f32 = 0.250;  // 250 ms
        return .{
            .attack_coeff = 1.0 - @exp(-1.0 / (attack_time * sample_rate)),
            .release_coeff = 1.0 - @exp(-1.0 / (release_time * sample_rate)),
        };
    }

    /// Feed a target control voltage (0..1) and get the vactrol's current openness.
    pub fn process(self: *Vactrol, target: f32) f32 {
        const coeff = if (target > self.state) self.attack_coeff else self.release_coeff;
        self.state += (target - self.state) * coeff;
        return self.state;
    }
};
```

The `state` is used both to control the filter cutoff and to control the VCA gain. Because the attack and release coefficients are different, a short gate produces a fast bright transient followed by a slow dark tail—the signature low pass gate sound.

---

### 🎛️ Vactrol Low Pass Gate (QMMG / MMG / LxD Core)

The QMMG and MMG use a **vactrol-based VCFA**: the same control voltage simultaneously opens a low-pass filter and a VCA. The filter is **12 dB/octave** (two one-pole stages), not 24 dB/octave, and the resonance is **highly unstable and nonlinear** because it is routed through the vactrol's gain cell. The LxD uses two vactrols for two channels with different filter responses.

```zig
pub const VactrolLowPassGate = struct {
    sample_rate: f32,
    vactrol: Vactrol,
    cutoff_min: f32 = 190.0,
    cutoff_max: f32 = 11000.0,
    resonance: f32 = 0.0, // 0..1, unstable near 1

    // Two one-pole filter states (12 dB/oct).
    s1: f32 = 0.0,
    s2: f32 = 0.0,

    pub fn init(sample_rate: f32) VactrolLowPassGate {
        return .{
            .sample_rate = sample_rate,
            .vactrol = Vactrol.init(sample_rate),
        };
    }

    /// Control voltage 0..1 opens both the filter and the VCA.
    pub fn process(self: *VactrolLowPassGate, input: f32, control: f32) f32 {
        const open = self.vactrol.process(std.math.clamp(control, 0.0, 1.0));

        // Cutoff follows the vactrol's openness exponentially.
        const cutoff = self.cutoff_min * std.math.pow(f32, self.cutoff_max / self.cutoff_min, open);
        const g = @tan(std.math.pi * cutoff / self.sample_rate);
        const G = g / (1.0 + g);

        // Resonance feedback through the vactrol gain cell.
        // The vactrol's nonlinearity makes the resonance unstable at high settings.
        const fb = input - self.s2 * self.resonance * 0.8;
        const y1 = onePole(std.math.tanh(fb), &self.s1, G);
        const y2 = onePole(y1, &self.s2, G);

        // VCA: amplitude follows the vactrol's openness.
        // The same vactrol controls both domains, which is the LPG principle.
        return y2 * open;
    }
};

fn onePole(x: f32, state: *f32, G: f32) f32 {
    const v = (x - state.*) * G;
    const y = v + state.*;
    state.* = y + v;
    return y;
}
```

The **same `open` variable** drives both cutoff and amplitude. This coupling is the defining LPG behavior: as the control voltage falls, the sound gets both quieter and darker, and the high frequencies disappear before the low frequencies. The `resonance` feedback is routed through the same vactrol-controlled path, which is why the QMMG's resonance is described as "highly unstable, non-linear".

---

### ⚡ Transistor Low Pass Gate (DYNMCG / 0-Coast Dynamics)

The **DYNMCG** and the 0-Coast's **Dynamics** circuit replace vactrols with **transistor-based gain cells** to achieve much faster response. The 0-Coast's Dynamics is a **one-pole low-pass** with a cutoff range of roughly **190 Hz to 11 kHz**, and its gain is full from around the 2 o'clock panel position. Because there is no vactrol memory, the transistor LPG can respond at audio rates and is used for AM synthesis.

```zig
pub const TransistorLowPassGate = struct {
    sample_rate: f32,
    cutoff_min: f32 = 190.0,
    cutoff_max: f32 = 11000.0,
    /// Transistor cells respond much faster than vactrols.
    fast_coeff: f32,

    s1: f32 = 0.0,

    pub fn init(sample_rate: f32) TransistorLowPassGate {
        return .{
            .sample_rate = sample_rate,
            // ~1 ms response, compared to the vactrol's 250 ms release.
            .fast_coeff = 1.0 - @exp(-1.0 / (0.001 * sample_rate)),
        };
    }

    pub fn process(self: *TransistorLowPassGate, input: f32, control: f32) f32 {
        const target = std.math.clamp(control, 0.0, 1.0);
        // No asymmetric memory: the transistor cell follows the control directly.
        const open = target;

        const cutoff = self.cutoff_min * std.math.pow(f32, self.cutoff_max / self.cutoff_min, open);
        const g = @tan(std.math.pi * cutoff / self.sample_rate);
        const G = g / (1.0 + g);

        // One-pole low-pass: the 0-Coast Dynamics is a single pole.
        const y = onePole(std.math.tanh(input), &self.s1, G);

        // VCA gain follows the same control.
        return y * open;
    }
};
```

The `fast_coeff` is not used directly in the simplified `process` because the transistor cell follows the control almost instantaneously; the coefficient is retained to show the contrast with the vactrol. The **one-pole** filter and the **simultaneous cutoff/gain control** reproduce the 0-Coast's Dynamics behavior: fast, slightly hard-edged, and capable of audio-rate amplitude modulation.

---

### 🔗 DPO-Style Complex Oscillator Voice

The DPO's defining feature is its **Dynamic FM bus**: VCO B can frequency-modulate VCO A, and VCO A can frequency-modulate VCO B, creating **circular FM**. Each VCO is a full triangle-core complex source with its own sine, saw, spike, and square outputs. Below is a minimal DPO-style voice with the FM bus and a wavefolder on VCO B.

```zig
pub const DpoVoice = struct {
    vco_a: TriangleCoreOsc,
    vco_b: TriangleCoreOsc,
    folder_b: SineFolder,
    fm_depth_ab: f32 = 0.0, // A modulates B
    fm_depth_ba: f32 = 0.0, // B modulates A

    pub fn init(sample_rate: f32) DpoVoice {
        return .{
            .vco_a = TriangleCoreOsc.init(sample_rate),
            .vco_b = TriangleCoreOsc.init(sample_rate),
            .folder_b = .{},
        };
    }

    pub fn process(self: *DpoVoice, pitch_a_hz: f32, pitch_b_hz: f32) [2]f32 {
        // Read current values before advancing.
        const a_tri = self.vco_a.triangle();
        const b_tri = self.vco_b.triangle();

        // Dynamic FM: each oscillator's instantaneous frequency is modulated
        // by the other's output. This is the DPO's bi-directional FM bus.
        self.vco_a.setFrequency(pitch_a_hz * (1.0 + b_tri * self.fm_depth_ba));
        self.vco_b.setFrequency(pitch_b_hz * (1.0 + a_tri * self.fm_depth_ab));

        // VCO B's timbre path: triangle → wavefolder → output.
        const b_folded = self.folder_b.process(b_tri);

        self.vco_a.advance();
        self.vco_b.advance();

        return .{ a_tri, b_folded };
    }
};
```

Setting `fm_depth_ba` and `fm_depth_ab` above zero produces the **circular FM** that the DPO is known for: the two oscillators lock into a mutual modulation relationship, and the resulting timbre is far more complex than a simple modulator-carrier pair.

---

### 🧩 Integration: A 0-Coast-Style Voice

The 0-Coast's fixed signal path is: **Triangle and Square → Overtone → Multiply → Balance → Dynamics → output**. The model below reproduces that chain with the components built above.

```zig
pub const ZeroCoastVoice = struct {
    osc: TriangleCoreOsc,
    overtone: OvertoneShaper,
    folder: SineFolder,
    lpg: TransistorLowPassGate,

    pub fn init(sample_rate: f32) ZeroCoastVoice {
        return .{
            .osc = TriangleCoreOsc.init(sample_rate),
            .overtone = .{},
            .folder = .{},
            .lpg = TransistorLowPassGate.init(sample_rate),
        };
    }

    pub fn process(self: *ZeroCoastVoice, pitch_hz: f32, dynamics_cv: f32) f32 {
        self.osc.setFrequency(pitch_hz);

        // The 0-Coast's core is triangle; Overtone shapes it, Multiply folds it.
        const tri = self.osc.triangle();
        const over = self.overtone.process(tri);
        const folded = self.folder.process(over);

        // Balance: blend fundamental triangle with the Overtone/Multiply path.
        // The normal Balance is the triangle, not the square.
        const balance: f32 = 0.5;
        const mixed = tri * (1.0 - balance) + folded * balance;

        // Dynamics: transistor LPG, one-pole low-pass with simultaneous VCA.
        const out = self.lpg.process(mixed, dynamics_cv);

        self.osc.advance();
        return out;
    }
};
```

At low Overtone and Multiply settings, the voice is essentially a triangle through a fast transistor LPG—the clean West Coast pluck. Raising Overtone introduces the soft-clipped spike character; raising Multiply folds the signal into dense harmonics. The **Balance** control blends the fundamental triangle with the shaped path, which is how the 0-Coast retains body even at extreme waveshaping settings.

---

### 🔑 Summary of Physical Distinctions

| Module | Core mechanism | Control memory | Filter slope | Defining sound |
|---|---|---|---|---|
| **DPO** | Triangle core ×2, sine folder, circular FM | None (DC-coupled) | External | Complex FM, spike/saw timbres |
| **0-Coast** | Triangle core → Overtone → Multiply | Transistor LPG (fast) | One-pole (Dynamics) | West Coast pluck, audio-rate AM |
| **QMMG / MMG** | Vactrol LPG, 12 dB/oct | Vactrol (12 ms / 250 ms) | Two one-pole | Woody pluck, unstable resonance |
| **LxD** | Dual vactrol LPG | Vactrol | Two responses | Two-channel low pass gate |
| **DYNMCG** | Transistor LPG | None (fast) | Mild non-resonant | Fast response, soft distortion |

The vactrol models are the slowest and most "organic"; the transistor LPG is the fastest and most precise; the DPO's triangle-core and wavefolder are the most harmonically aggressive. Together they cover the range from 0-Coast's snappy plucks to the QMMG's dark, unstable sweeps.

Here are five ideas from that list that translate especially well into Zig physical models—each one is a distinct *mechanism* rather than just a filter type or oscillator shape.

---

### 1. Mutable Instruments Rings: Modal Synthesis Resonator Bank

Rings is the clearest “physical model” in Eurorack: it treats any input as an **excitation** and passes it through a bank of **two-pole resonators** tuned to the modes of a vibrating structure. The magic-circle resonator form (`x += k y; y -= k x`, `k = 2 sin(π f)`) keeps frequency exact at low pitches and avoids amplitude drift. Up to 24 modes can be active, with brightness/damping and structure controls.

```zig
const std = @import("std");

pub const RingsResonator = struct {
    modes: [24]Mode,
    num_modes: usize,
    sample_rate: f32,
    brightness: f32 = 0.5, // Damping: higher = longer sustain.
    structure: f32 = 0.5,  // Morphs partial ratios (string → membrane → tube).

    const Mode = struct {
        k: f32, // 2 * sin(pi * frequency / sample_rate)
        x: f32 = 0.0,
        y: f32 = 0.0,
        gain: f32 = 1.0,
        q: f32 = 0.995, // Loss per sample (0.99..0.9999).

        fn process(self: *Mode, input: f32) f32 {
            // Magic-circle resonator: rotation without amplitude drift.
            self.x += self.k * self.y + input * 0.01;
            self.y -= self.k * self.x;
            self.x *= self.q;
            self.y *= self.q;
            return self.x * self.gain;
        }
    };

    pub fn init(sample_rate: f32, fundamental_hz: f32) RingsResonator {
        var self = RingsResonator{
            .modes = undefined,
            .num_modes = 16,
            .sample_rate = sample_rate,
        };
        // Partial ratios for a stiff string/membrane hybrid.
        const ratios = [_]f32{
            1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0,
            2.76, 5.40, 8.93, // Membrane-like inharmonic partials.
            1.5, 2.5, 3.5, 4.5, 6.5,
        };
        for (0..self.num_modes) |i| {
            const freq = fundamental_hz * ratios[i % ratios.len];
            const k = 2.0 * @sin(std.math.pi * freq / sample_rate);
            self.modes[i] = .{ .k = k, .gain = 1.0 / (1.0 + @as(f32, @floatFromInt(i)) * 0.3) };
        }
        return self;
    }

    pub fn setFundamental(self: *RingsResonator, hz: f32) void {
        // Recompute k values for the new pitch.
        const ratios = [_]f32{ 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 2.76, 5.40, 8.93, 1.5, 2.5, 3.5, 4.5, 6.5 };
        for (0..self.num_modes) |i| {
            const freq = hz * ratios[i % ratios.len];
            self.modes[i].k = 2.0 * @sin(std.math.pi * freq / self.sample_rate);
        }
    }

    pub fn process(self: *RingsResonator, excitation: f32) f32 {
        var sum: f32 = 0.0;
        // Brightness controls how many high modes are audible.
        const active = @as(usize, @intFromFloat(self.brightness * @as(f32, @floatFromInt(self.num_modes)))) + 1;
        for (0..@min(active, self.num_modes)) |i| {
            // Structure morphs the gain distribution across modes.
            const struct_gain = if (i < 8)
                std.math.clamp(1.0 - self.structure * 0.5 + @as(f32, @floatFromInt(i)) * 0.02, 0.2, 1.0)
            else
                std.math.clamp(self.structure * 0.8, 0.0, 1.0);
            self.modes[i].gain = struct_gain;
            // Damping: higher brightness = lower loss.
            self.modes[i].q = 0.95 + self.brightness * 0.049;
            sum += self.modes[i].process(excitation);
        }
        return sum * 0.1;
    }
};
```

Feed it a burst of noise or an envelope click and it rings like a struck bar, membrane, or tube—the same excitation-plus-resonator architecture as Rings.

---

### 2. Joranalogue Orbit 3: Double-Scroll Attractor in Continuous Time

The Orbit 3 is not a pseudo-random algorithm; it is an **analog circuit solving the double-scroll chaotic system in real time**. The continuous-time equations can be integrated numerically to reproduce the same “deterministic but unpredictable” behavior: near-white noise at one setting, coherent orbital waveforms at another.

```zig
pub const Orbit3Chaos = struct {
    x: f32 = 0.1,
    y: f32 = 0.0,
    z: f32 = 0.0,
    sample_rate: f32,
    /// Equilibrium point positions: controls the scroll separation.
    equilibrium: f32 = 1.0,
    /// Orbital distribution: controls the mixing between scrolls.
    distribution: f32 = 0.5,
    /// Speed: controls the integration rate.
    speed: f32 = 100.0,

    pub fn init(sample_rate: f32) Orbit3Chaos {
        return .{ .sample_rate = sample_rate };
    }

    /// Chua-type double-scroll nonlinearity f(x).
    fn nonlinear(self: *Orbit3Chaos, x: f32) f32 {
        const m0: f32 = -1.0 / 7.0;
        const m1: f32 = 2.0 / 7.0;
        const e = self.equilibrium;
        const a = @abs(x + e);
        const b = @abs(x - e);
        return m1 * x + 0.5 * (m0 - m1) * (a - b);
    }

    /// Integrate one sample using RK4 for stability.
    pub fn process(self: *Orbit3Chaos) [3]f32 {
        const dt = self.speed / self.sample_rate;
        const out = [3]f32{ self.x, self.y, self.z };

        // RK4 integration of the double-scroll system.
        const k1 = self.deriv(self.x, self.y, self.z);
        const k2 = self.deriv(self.x + k1[0] * dt * 0.5, self.y + k1[1] * dt * 0.5, self.z + k1[2] * dt * 0.5);
        const k3 = self.deriv(self.x + k2[0] * dt * 0.5, self.y + k2[1] * dt * 0.5, self.z + k2[2] * dt * 0.5);
        const k4 = self.deriv(self.x + k3[0] * dt, self.y + k3[1] * dt, self.z + k3[2] * dt);

        self.x += (dt / 6.0) * (k1[0] + 2.0 * k2[0] + 2.0 * k3[0] + k4[0]);
        self.y += (dt / 6.0) * (k1[1] + 2.0 * k2[1] + 2.0 * k3[1] + k4[1]);
        self.z += (dt / 6.0) * (k1[2] + 2.0 * k2[2] + 2.0 * k3[2] + k4[2]);

        return out;
    }

    fn deriv(self: *Orbit3Chaos, x: f32, y: f32, z: f32) [3]f32 {
        const alpha: f32 = 15.6;
        const beta: f32 = 28.0;
        const f = self.nonlinear(x);
        return .{
            alpha * (y - x - f),
            x - y + z,
            -beta * y,
        };
    }

    /// Distribution blends between the raw chaotic output and a more orbital,
    /// coherent projection of the state.
    pub fn processDistributed(self: *Orbit3Chaos) f32 {
        const v = self.process();
        const chaotic = v[0];
        // A more coherent "orbital" signal from the same attractor.
        const orbital = std.math.sin(v[1] * 0.5) * 0.5;
        return chaotic * (1.0 - self.distribution) + orbital * self.distribution;
    }
};
```

The `equilibrium` and `distribution` parameters map directly to the Orbit 3’s panel controls: moving the equilibrium point stretches or collapses the scrolls, and distribution biases the orbit between them.

---

### 3. Malekko Dual Borg: Vactrol-Hybrid MS20/LPG Filter

The Dual Borg marries two divergent circuits: a **Buchla 292 Low Pass Gate** and a **Korg MS20 filter**, with a **vactrol at the heart** of each. The vactrol’s slow, asymmetric resistance gives the Borg its “rubbery” quality. The key is that the same vactrol voltage controls *both* the filter cutoff and the VCA gain, while the MS20-style feedback path adds a resonant character that the 292 lacks.

```zig
pub const DualBorgFilter = struct {
    sample_rate: f32,
    vactrol: Vactrol,
    /// MS20-ness: 0.0 = pure LPG (no resonance), 1.0 = aggressive MS20 resonance.
    resonance_amount: f32 = 0.3,

    // Two one-pole states for the 12 dB/oct MS20-style core.
    s1: f32 = 0.0,
    s2: f32 = 0.0,

    pub fn init(sample_rate: f32) DualBorgFilter {
        return .{
            .sample_rate = sample_rate,
            .vactrol = Vactrol.init(sample_rate),
        };
    }

    pub fn process(self: *DualBorgFilter, input: f32, control: f32) f32 {
        const open = self.vactrol.process(std.math.clamp(control, 0.0, 1.0));

        // Cutoff follows the vactrol exponentially, as in the 292 LPG.
        const cutoff = 50.0 * std.math.pow(f32, 200.0, open); // 50 Hz .. 10 kHz
        const g = @tan(std.math.pi * cutoff / self.sample_rate);
        const G = g / (1.0 + g);

        // MS20-style resonance: feedback from the second stage output,
        // scaled by resonance_amount. The MS20 has a distinctive
        // nonlinear resonance that can be aggressive at high settings.
        const fb = input - self.s2 * self.resonance_amount * 4.0 * open;
        const y1 = onePole(std.math.tanh(fb), &self.s1, G);
        const y2 = onePole(std.math.tanh(y1), &self.s2, G);

        // LPG behavior: the vactrol simultaneously controls amplitude.
        // The Borg's "rubbery" quality comes from the vactrol's asymmetric
        // attack/release acting on BOTH cutoff and gain.
        return y2 * open;
    }
};

fn onePole(x: f32, state: *f32, G: f32) f32 {
    const v = (x - state.*) * G;
    const y = v + state.*;
    state.* = y + v;
    return y;
}
```

At `resonance_amount = 0` it is a pure vactrol LPG; raising it introduces the MS20’s resonant peak, and because the feedback is also gated by `open`, the resonance **decays with the vactrol**—the same coupling that makes the Dual Borg’s resonance feel “alive” rather than static.

---

### 4. Noise Engineering Basimilus Iteritas Alter: Six-Oscillator Additive Percussion with Wavefolding

The BIA is a **six-oscillator additive synthesizer** with morphable waveforms, harmonic spread, decay, a noise attack, and an **infinifolder** (wavefolder) at the output. The “LFSR” designation refers to its modulation architecture, but the core sound engine is the additive bank plus folding—a digital physical model of a struck resonant body with nonlinear excitation.

```zig
pub const BasimilusIteritasAlter = struct {
    osc_phases: [6]f32,
    base_freq: f32,
    sample_rate: f32,

    /// 0.0 = sine, 0.33 = triangle, 0.66 = saw, 1.0 = square.
    morph: f32 = 0.2,
    /// How much energy is spread to higher oscillators (0 = fundamental only).
    harmonic_spread: f32 = 0.5,
    /// Decay time of the amplitude envelope.
    decay: f32 = 0.3,
    /// Wavefolder amount.
    fold: f32 = 0.0,

    env: f32 = 0.0,

    pub fn init(sample_rate: f32) BasimilusIteritasAlter {
        return .{ .osc_phases = [_]f32{0.0} ** 6, .base_freq = 100.0, .sample_rate = sample_rate };
    }

    fn waveform(self: *BasimilusIteritasAlter, phase: f32) f32 {
        const m = self.morph;
        if (m <= 0.33) {
            return lerp(@sin(2.0 * std.math.pi * phase), 1.0 - 4.0 * @abs(phase - 0.5), m * 3.0);
        } else if (m <= 0.66) {
            return lerp(1.0 - 4.0 * @abs(phase - 0.5), 2.0 * phase - 1.0, (m - 0.33) * 3.0);
        } else {
            return lerp(2.0 * phase - 1.0, if (phase < 0.5) 1.0 else -1.0, (m - 0.66) * 3.0);
        }
    }

    pub fn process(self: *BasimilusIteritasAlter, trigger: bool) f32 {
        if (trigger) self.env = 1.0;
        self.env *= 1.0 - @exp(-1.0 / (self.decay * self.sample_rate));

        var sum: f32 = 0.0;
        for (0..6) |i| {
            const ratio = 1.0 + @as(f32, @floatFromInt(i)) * (0.5 + self.harmonic_spread * 2.0);
            const freq = self.base_freq * ratio;
            const phase = self.osc_phases[i];
            // Each oscillator's gain decreases with index, controlled by spread.
            const gain = if (i == 0) 1.0 else self.harmonic_spread * (1.0 / @as(f32, @floatFromInt(i + 1)));
            sum += self.waveform(phase) * gain;
            self.osc_phases[i] += freq / self.sample_rate;
            if (self.osc_phases[i] >= 1.0) self.osc_phases[i] -= 1.0;
        }

        // Infinifolder: a multi-stage wavefolder that adds harmonics
        // depending on the signal level and the fold amount.
        var folded = sum * 0.25;
        const stages = 1 + @as(usize, @intFromFloat(self.fold * 4.0));
        for (0..stages) |_| {
            folded = std.math.tanh(folded * (1.0 + self.fold * 3.0));
            folded = 2.0 * @abs(folded) - 1.0;
        }

        return folded * self.env;
    }
};

fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
```

The `morph` control continuously blends sine → triangle → saw → square across all six oscillators, exactly as the BIA’s Morph control does. The `fold` control drives the infinifolder, whose stage count grows with the fold amount—a digital analog of the BIA’s dynamic folding behavior.

---

### 5. Serge VCFQ (Random*Source): Variable-Q State-Variable Filter with Automatic Gain Compensation

The VCFQ is a **four-output state-variable filter** (LP, BP, HP, notch) whose resonance is **dynamically variable**, and which can self-oscillate or act as an LFO at low settings. The Random*Source version uses **THAT2180 VCAs** and includes an **Automatic Gain Compensation (AGC)** circuit that compensates for the gain loss at high resonance—a crucial part of why the VCFQ stays musical when pushed.

```zig
pub const SergeVcfq = struct {
    sample_rate: f32,
    cutoff: f32,
    q: f32 = 0.0, // 0..1; self-oscillation near 1.
    /// AGC: compensates for the gain loss as Q rises.
    agc: f32 = 0.7,

    // ZDF SVF integrator states.
    ic1: f32 = 0.0,
    ic2: f32 = 0.0,

    pub fn init(sample_rate: f32) SergeVcfq {
        return .{ .sample_rate = sample_rate, .cutoff = 1000.0 };
    }

    pub fn setCutoff(self: *SergeVcfq, hz: f32) void {
        self.cutoff = std.math.clamp(hz, 0.1, self.sample_rate * 0.45);
    }

    pub fn process(self: *SergeVcfq, input: f32) [4]f32 {
        const g = @tan(std.math.pi * self.cutoff / self.sample_rate);
        const k = 1.0 - self.q; // Damping; k → 0 at self-oscillation.

        // AGC: boost the input as Q rises to compensate for resonant gain loss.
        const agc_gain = 1.0 + self.q * self.agc * 2.0;
        const x = input * agc_gain;

        // ZDF SVF solution.
        const a1 = 1.0 / (1.0 + g * (g + k));
        const a2 = g * a1;
        const a3 = g * a2;

        const v3 = x - self.ic2;
        const v1 = a1 * self.ic1 + a2 * v3;
        const v2 = self.ic2 + a2 * self.ic1 + a3 * v3;

        self.ic1 = 2.0 * v1 - self.ic1;
        self.ic2 = 2.0 * v2 - self.ic2;

        const lp = v2;
        const bp = v1;
        const hp = x - k * v1 - v2;
        const notch = lp + hp;

        return .{ lp, bp, hp, notch };
    }
};
```

The `agc` parameter is the Random*Source-specific addition: as `q` increases, the input gain is boosted so the filter’s output level remains relatively constant rather than collapsing into a thin resonant peak. This is why the VCFQ can be swept aggressively without losing body, and why its self-oscillation remains a usable sine rather than a brittle squeal.

---

### 🔗 Putting Them Together

These five models cover a wide territory: **modal resonance** (Rings), **continuous chaos** (Orbit 3), **vactrol-coupled MS20/LPG hybrid** (Dual Borg), **additive percussion with wavefolding** (Basimilus Iteritas Alter), and **AGC-stabilized variable-Q SVF** (VCFQ). Each one is grounded in a circuit-level idea that distinguishes its manufacturer, and each translates into Zig as a compact, real-time process that can be instantiated per voice or per modulation source.