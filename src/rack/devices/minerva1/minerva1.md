# Minerva1 • Triangle cores, filter and control circuits

**Research build 0.1 · Zig 0.14.1 · Mono DSP core · No external DSP dependencies**

Start with two triangle cores feeding one resonant filter. Sweep Color through its midpoint while holding frequency fixed. The saw, triangle and square share timing, so their phase relationships survive modulation. For a second experiment, feed an isolated pitched signal to the `Poly` tracker and route its two generated banks back through the filter.

This independent model uses published circuit drawings and operating notes. The numerical results describe software. The original study had no measured transfer curves or per-unit calibration data. The [Minerva1 guide](../../../../Rack/Minerva1/README.md) describes the four-voice rack implementation and its differences from the mono experiment.

## 1 · Evidence map

| Circuit study | Evidence and interpretation | Included here |
|---|---|---|
| Teaching modules | The Old Tech photograph is useful for identifying modules. Exact internal schematics remain unverified. | Independent callable building blocks. No claim of component identity. |
| Triangle timing and waveshaping | New England Synthesizer Museum redraw sheets 3–4 show control mixers, exponential converters, timing networks, LM748 integrators, transistor Schmitt stages, E112 switching and saw generation. The service guide identifies three filter taps. | Control mixer, exponential response, oscillators 2 and 3, continuous color, nonlinear filter surrogate. |
| Switching and processing | The studio manual describes independent switch dwell times, separate HP and LP, sampler, envelope, modulator and ring modulation. | A/B switch, sample/hold, ring product and routing equations. |
| Manual controller | The manual controller section describes 16 adjustable sources with retained, momentary and pulse outputs. | Single-key state machine. Manual switches and internal note generator remain outside this build. |
| Sequencer | The sequencer manual separates the stage slider, pitch selection, octave and interval scaling. It gives 13 pitch indicators and a 12–60 tones/octave range. | Interval calculation. No full sequencer transport. |
| Performance voice | Secondary description lists dual VCO, selectable LP/BP/HP and sample or track hold. | Corresponding controls can be assembled from the shared blocks. The circuit identity is unverified. |
| Two-bank pitch tracker | The schematic set shows an input conditioning path, servo loops, top octave dividers, phase roll, keyboard memory and output filter. | One shared two-bank behavioral experiment. No verified electrical distinction between finishes. |

## 2 · Reproduce and integrate

To reproduce the reference experiment, save the Zig block from Appendix A as `eml.zig` and the measurement program from Appendix B in a separate file alongside it. The original notebook targets Zig 0.14.1.

~~~sh
zig test eml.zig
zig test eml.zig -O ReleaseFast
zig run bench.zig > response.csv
~~~

~~~zig
const eml = @import("eml.zig");
pub fn render(voice: *eml.Voice, dst: []f32, fs: f64, gate_gain: f64) void {
    const patch = eml.Controls{
        .hz = 110, .ratio = 1.006, .color = -0.56,
        .cutoff = 880, .q = 2.3, .mode = -1, .drive = 0.7,
    };
    for (dst) |*sample| {
        sample.* = @floatCast(0.12 * gate_gain * voice.tick(fs, patch));
    }
}
~~~

Initialize one persistent eml.Voice per desired mono chain with .{}. Supply finite parameters and positive host rate, preferably 44.1–96 kHz. Apply a smoothed amplitude envelope in the host. The oscillator runs continuously. Output can exceed unity. Use conservative monitoring levels. Reset on invalid host data. The example demonstrates routing and is separate from the tested code.

Voice internally advances four substeps per host frame. It shares a pitch converter between the two oscillators and sets B to a ratio of A. It also mirrors the Color setting on B. These are patch decisions. For duophony, allocate two Expo states and supply independent keyboard voltages to two Osc states. Mix them before a common Filter, preserving one filter state for the pair. A per-note filter produces different intermodulation. The auxiliary modules are callable separately. They are not all hardwired into Voice.

## 3 · Control voltage and exponential conversion

The redraw shows a noninverting control summer with 10 kΩ input branches, a 1 kΩ shunt, and nominal closed-loop gain 1 + 10k/1k. With ideal voltage sources at the wipers, Kirchhoff's current law gives

    V+ = Σ(Vi/Ri) / (1/Rshunt + Σ(1/Ri))
    Vout = 11 V+ = 11 ΣVi / (10 + N)

For two connected sources at 1 and 2 V the ideal output is 2.75 V. Include a grounded wiper as zero. Omit an open branch. For a more accurate pot model replace Ri by 10 kΩ + Rp·p·(1−p) for a pot driven by ideal endpoints, where p is position from 0 to 1. A patched source impedance changes that result. Do not reuse this gain equation for the audio mixer without checking its topology.

A matched transistor pair motivates the control law. With thermal voltage VT = kBT/q and ideality n,

    I2/I1 ≈ exp(ΔVBE/(n VT))
    ΔVBE per octave = n VT ln 2
    u = (Vcontrol − Vzero) / VperOctave
    ftarget = fref · 2^u

At 300 K with n = 1, VT ≈ 25.85 mV and the ideal junction change per octave is about 17.92 mV. This is an internal differential voltage. External volts per octave depends on the divider, summing ratios and trimmers. Keep it configurable. Fit VperOctave from (V2−V1)/log2(f2/f1). Work in octaves at the Zig boundary to avoid assuming a control standard.

The redraw shows feedback compensation around the current-to-voltage output stages. A parallel RC gives Z(s) = R/(1+sRC). For a held target, the exact one-pole update is

    y[n] = y[n−1] + (1 − exp(−1/(Fs RC))) (target − y[n−1])

| Path | R | C | RC | Nominal pole |
|---|---:|---:|---:|---:|
| Oscillator converter | 150 kΩ | 470 pF | 70.5 μs | 2.26 kHz |
| Filter converter | 37.4 kΩ | 1 nF | 37.4 μs | 4.26 kHz |

Expo applies this pole after exponentiation. A fast downward step and a fast upward step trace different trajectories in cents. These RC values describe a feedback branch. Finite amplifier bandwidth, loading and the rest of the loop can move the overall response. The redraw is marked draft. Verify values on the target revision.

## 4 · Triangle core, Schmitt trigger and switched saw

In the timing schematic an integrator and switching network determine timing. Model the timing capacitor voltage v with a discrete comparator direction d ∈ {−1,+1}.

    C dv/dt = d I
    v = +H  →  d = −1
    v = −H  →  d = +1
    T = 4HC/I
    f = I/(4HC)

The normalized state x = v/H travels between −1 and +1. For a design example H = 2 V and C = 1 nF require 3.52 μA at 440 Hz. These are illustrative values. In a physical octave network compute the effective capacitance for each switch connection including parasitics. Doubling effective C halves pitch at constant current. The redraw shows multiple timing and trim capacitors. Do not sum every marked capacitor across every switch position.

For unequal currents, T = 2HC(1/Iup + 1/Idown). Our parameter a controls asymmetry while preserving the nominal period.

    T_up = (1+a)/(2f)               T_down = (1−a)/(2f)
    Δx per sample = d·4f / (Fs·(1+d·a))
    square duty = (1+a)/2          square mean = a

The DC term matters. A skewed square biased into a nonlinear filter can create even harmonics. Remove DC at the final bus if required. Removing it before the nonlinear stage changes the sound.

### Intra-sample events

A naive implementation clips the triangle to its limits once per sample. That loses overshoot and detunes the oscillator. Instead let m be the positive slope magnitude in normalized units per sample. The next crossing occurs after (1−d·x)/m sample units. Take the smaller of that time and the unused interval, then integrate.

    Atri = Δt (x + d m Δt / 2)
    Asquare = d Δt
    Asaw = d Atri

Sum the areas and reverse direction at every hit. With f ≤ 0.45 Fs and |a| ≤ 0.4, a full period exceeds two samples. At most two threshold hits fit inside a sample, so three segments suffice. The returned waves are interval averages. This suppresses some high-frequency images but does not make discontinuities perfectly band-limited.

### Why a switched saw is different

A triangle alone cannot distinguish the two times per period at which it crosses zero. The Schmitt state supplies that missing bit. Steering the triangle between opposite gains produces d·x. Each half-cycle now rises, but with a reset at **both** turning points. This yields twice the desired fundamental. For a same-frequency saw, offset each branch by one half-range and choose which transition wraps.

    normalized saw = 0.5 (d x + d)

With d = +1, x rises from −1 to +1, so saw runs from 0 to +1. With d = −1 it runs from −1 to 0. Only the top reversal wraps. The physical reference has switched feedback and bias paths. This equivalent transfer fixes the reset phase by convention. Verify polarity and phase on an oscilloscope. The implementation uses 0.5·(Asaw + Asquare) for each segment.

Color is a piecewise linear center-tapped interpolation in this prototype. At −1 choose saw, at 0 triangle, at +1 square. Midpoint and endpoint levels are normalized. Measure the actual tap wiring, taper, source resistance and waveform phase before claiming a panel match. A nonzero switching delay tD at each crossing would add about 2tD to an ideal period if the integrator is held while switching. Continued integration during delay needs a different overshoot model.

## 5 · Nonlinear multimode filter

The service guide names LP, BP and HP test points and gives filter tracking and AC null adjustments. This evidence does not identify every internal device or prove a specific filter topology. Use a two-integrator state-variable surrogate with simultaneous taps. The following equations are a design choice.

    h = u − k b − l                 k = 1/Q
    db/dt = ω0 tanh(h)             dl/dt = ω0 b

At small signal tanh(h) ≈ h. The shared denominator is D(s) = s² + kω0s + ω0². The LP, BP and HP numerators are ω0², ω0s and s². At resonance each magnitude is Q. The LP and HP have opposite phase there, so equal summing gives cancellation in the linear case. A continuous two-section mode control moves from LP through BP to HP. For a three-way switch use only −1, 0, +1. An arbitrary intermediate blend can change perceived loudness.

### Implicit trapezoidal solve

Prewarp the target frequency with g = tan(π fc/Fs). Let z1 and z2 be integrator histories. Current samples must satisfy

    b = z1 + g tanh(h)
    l = z2 + g b
    r = u − z2 − (k+g) z1
    B = (k+g)g
    F(h) = h + B tanh(h) − r = 0
    F′(h) = 1 + B(1−tanh²(h))

F′ ≥ 1 for positive g and k. There is a single real solution in [r−B,r+B] since |tanh| ≤ 1. Initialize h = r/(1+B). Apply Newton's step h − F/F′ inside the bracket. Bisect if a step leaves it. Stop at residual below 10⁻¹² or after 40 iterations. Update both histories only after solving.

    z1 ← clamp(2b−z1, −8, 8)
    z2 ← clamp(2l−z2, −8, 8)

The normalized state guards are engineering limits. The test initially exceeded 100 in low-pass magnitude at Q = 20 even with a small residual. Convergence alone did not limit stored energy. The guards bound the next history, not each instantaneous tap. They are not measured supply rails. Drive input is bounded to ±16, Q to 0.5–20 and cutoff to 1 Hz through 0.22 times the internal rate. For a future component fit, replace the guards with smooth measured rail currents inside both node equations and derive the resulting 2×2 Jacobian. The present circuit does not implement autonomous self-oscillation.

### Filter measurement

The included bench injects individual sine probes at 48 kHz directly into Filter with fc = 1000 Hz and Q = 2. It discards 4,800 samples and measures the next 4,800 with coherent sine/cosine projections. For N retained samples, gain is 20 log10(2|Σ y[n]exp(−jωn)|/(N·drive)). This measures fundamental gain relative to the driven input. It excludes all harmonics. The bench bypasses Voice and its oversampling.

| Frequency | LP, 0.00001 drive | LP, 2 drive | HP, 2 drive |
|---:|---:|---:|---:|
| 100 Hz | +0.076 dB | +0.076 dB | −39.948 dB |
| 500 Hz | +2.037 dB | +2.378 dB | −8.620 dB |
| 1 kHz | +6.021 dB | −4.334 dB | +3.825 dB |
| 2 kHz | −10.093 dB | −16.900 dB | +1.075 dB |
| 8 kHz | −37.698 dB | −43.095 dB | +0.098 dB |

The apparent 10.35 dB change at 1 kHz is a consequence of the chosen nonlinear placement. It is a falsifiable prediction to compare against a matched hardware sweep.

## 6 · Patchable modules

### Electronic switch and ring modulator

A two-state switch spends tA and tB seconds on its inputs. Switching rate is 1/(tA+tB), duty is tA/(tA+tB). Retain elapsed overshoot when changing state. The manual specifies independent dwell adjustments over a 300:1 range. An optional panel law is t = tmin·300^p with p in [0,1]. The endpoints need measurement. Switch.tick accepts actual times and requires at least one internal step per dwell. Audio-rate switching produces sidebands. Put it before decimation.

For a balanced multiplier use sin(a)sin(b) = [cos(a−b)−cos(a+b)]/2. The included ring uses tanh(x)tanh(y)+εx. ε is adjustable carrier bleed. A 440 Hz carrier and 137 Hz modulator at low amplitude yield 303 Hz and 577 Hz. With ε nonzero, also expect 440 Hz. The nonlinear input curves are a design assumption. Compare suppressed carrier and high-order sidebands at three levels to fit the balance and saturation independently.

For separate high-pass and low-pass filters, allocate two independent Filter instances. Series band-pass is LP_high(HP_low(x)). Parallel rejection is LP_low(x)+HP_high(x). Reverse the corner assignments between those two configurations. Phase and resonance matter for the parallel sum. The shared multimode surrogate is useful for these routing experiments while the 200 circuit is unverified.

### Sample, track and hold

The sampler captures a control voltage. A rising edge in sample mode captures x once. In track mode the switch follows x while closed. With open-switch resistance R and capacitance C, stored voltage decays as v[n] = v[n−1] exp(−1/(Fs RC)). Pass leak = 1/(RC) in inverse seconds. Use zero for an ideal hold. A later acquisition-time model can use a second one-pole with τ = Ron C while tracking.

### Manual voltage controller

Manual.tick accepts one optional 4-bit key index and attenuation. On each new press, capture that preset, emit a one-sample pulse, and make the live port follow its preset times attenuation. Release zeros the live voltage and leaves the sampled one intact. Calibrate the two outputs separately. The test uses 0.98 only as an example. For longer triggers, stretch the edge with a countdown. A held control can shift cutoff continuously while the live output controls a VCA.

### Microtonal controller

For a 13-position selector, let j = LED number − 1, from 0 through 12. Treat rest as a separate flag. For N equal intervals per octave and stage offset o,

    pitchOct = o + j/N
    f = fref · 2^pitchOct
    cents per step = 1200/N

At N = 12 the last position is one octave above the first. At N = 60 the same row spans 240 cents. The wider scale setting does not add LEDs. quantize accepts an already selected integer, so the UI must convert the slider position to an index. A simple provisional law is round(12p), with hysteresis around boundaries to avoid chatter. The helper also accepts extended indices for longer patterns. Preserve V2 as an independent unquantized routing option. Do not hard-code the manual's inconsistent phrase equating two octaves and triple frequency. Two equal-tempered octaves multiply frequency by four.

### Dual-oscillator performance variation

Use the two Osc cores with hard endpoint selections, three discrete filter positions, and Sampler in track mode. A repeated contour can be built by charging toward target A with τa and discharging toward S with τd. For a rising transition from y0 to threshold T below A, elapsed time is −τa ln((A−T)/(A−y0)). Choose explicit thresholds so state transitions finish in finite time. A dedicated looping envelope, noise generator and LFO switch are future work.

### Pitch follower and dual banks

The service block diagram includes frequency and phase feedback plus an extra phase-roll path. Poly.tick is a reduced test model. Feed a clean bipolar periodic waveform at the internal rate. Arm below −0.05, retrigger above +0.05, and estimate frequency from successive rising events separated by P samples. Initialize on the first valid period and smooth subsequent readings.

    fnew = fold + 0.35 (Fs/P − fold)
    fi,j = fnew · 2^((i + j·c/100)/12)
    phasei,j ← frac(phasei,j + fi,j/Fs)

Here i = 0…12 and j = 0 or 1. Two u16 masks select pitches by bit position. c is a small offset in cents for bank two. The normalized square sum is muted after 50 ms without qualifying crossings. Accepted periods correspond to 25–3000 Hz. Multiple edges from a complex input can mislead the tracker. A stream of invalid fast edges can retain a stale pitch. Sum before low-pass filtering and decimation. Two masks of 1 select both unisons. At 440 Hz and 5 cents apart the nominal beat rate is about 1.27 Hz.

For a closer model measure actual top-octave divisor ratios and recovery from a pitch jump. Replace ideal ratios with common-clock counter states. If clock Fc feeds divisor Di, frequency is Fc/Di when Di spans a full cycle. A toggle every Di counts instead yields Fc/(2Di). Verify that convention on the schematic before fitting. A future phase servo can use wrapped error e = wrap(φref−φfeedback), integrate I ← I + Ki e Δt, and update clock frequency with Ffeedforward + Kp e + I. Compare lock time, overshoot, unlocked behavior and phase drift. The prototype does not simulate the original PLL, integer dividers, keyboard latch circuitry or output filter.

## 7 · Host, aliasing and verification

Voice runs the nonlinear chain at 4×. A 129-tap Blackman-windowed sinc has normalized cutoff 0.11 cycles/internal sample and unity DC gain. Read at internal phase zero. FIR group delay alone is 64 internal samples or 16 host frames. The oscillator's interval averaging affects phase too. For an external dry/wet effect add a matched interpolator and measure end-to-end latency before host reporting. Current Voice is a generator. Auxiliary blocks do not oversample themselves.

The decimator reduces but cannot erase aliasing already created above internal Nyquist. For a production version, compare an 8× or 16× reference, add event-located BLEP corrections to discontinuities, profile nonlinear solves and cache steady coefficients. Run drive and cutoff automation against swept input. State clipping and square banks deserve special attention. No audio-thread heap allocation is required by the core. CPU budgets, plugin plumbing, loudness controls and M3 benchmarks remain unmeasured.

The test set covers full-cycle averages at 997 Hz, ideal current, small-signal gain, 144,000 driven filter steps across four sample rates and three Q values, switch duty, CV routing, sample/track, 400 Hz tracking and timeout, FIR DC gain, voice energy, controller behavior and saw fundamental. The driven residual is |h+kb+l−u|. A low residual indicates the algebraic loop was solved. It is not a hardware-error metric.

## 8 · Calibration plan

1. Establish instrument revision, patch, gain, tuning and recording rate. Save isolated, level-calibrated waveforms for each Color endpoint and midpoint. Measure high and low turning voltages, duty, polarity, reset timing and frequency against control voltage. Determine H and C independently where possible. Frequency alone identifies I/(HC), not each physical quantity.
2. Fit log2(f) against voltage at several octave settings. Repeat after warmup. Use the service guide’s low F and upper C checks near 87.3 and 1046.5 Hz. Estimate RC from the 63.2% point of a converter step and keep pitch drift separate from jitter.
3. Record filter sweeps at low drive for each mode and resonance setting. Estimate fc from band-pass peak and Q from peak frequency divided by half-power bandwidth. Compare complex phase first, then harmonic levels versus input. Sweep resonance with muted input to test oscillation and control feedthrough. A failed match is evidence to revise topology before fitting more parameters.
4. Record alternating switch times, sample droop, ring bleed and pitch tracking with a known pitch step. Evaluate a held-out patch after fitting. Save measurements per serial number. Keep common model settings and per-unit trims separate.

## Reference shelf

- [Triangle timing schematic redraw, draft 1, sheets 3 and 4](https://manuals.fdiskc.com/tree/EML/EML%20101%20Schematic%20Re-Draw%20%28%20Draft%201%20%29.pdf)
- [Oscillator and filter service notes, oscillator linearity and filter tracking sections](https://synthfool.com/docs/EML/100_series/eml101_service.pdf)
- [Studio manual including the manual controller](https://synthfool.com/docs/EML/eml200manual.pdf)
- [Sequencer manual, quantizer and scaling sections](https://static1.squarespace.com/static/5b8ede67f8370ad56d7d0d50/t/61bbc80ddd56640b05187092/1639697168192/EML%2B400%2BManual.pdf)
- [Performance voice feature description](https://www.vintagesynth.com/eml/electrocomp-500)
- [Pitch tracker schematic set, especially block diagram, converter, servo and divider sheets](https://www.synthfool.com/docs/EML/PolyboxSchemos.PDF)
- Old Tech reference photographs — [Teaching modules](https://www.oldtech.com/synth/EMLEduMod.html), [Timing core](https://www.oldtech.com/synth/EML101.html), [Switching modules](https://www.oldtech.com/synth/EML200.html), [Manual controller](https://www.oldtech.com/synth/EML300.html), [Sequencer](https://www.oldtech.com/synth/EML400401.html), [Performance voice](https://www.oldtech.com/synth/EML500.html), [black](https://www.oldtech.com/synth/EMLPolyBoxB.html) and [orange](https://www.oldtech.com/synth/EMLPolyBoxO.html) versions of the pitch tracker.

## Appendix A · Complete DSP core and tests

~~~zig
const std = @import("std");
const pi = std.math.pi;
const clamp = std.math.clamp;
const tanh = std.math.tanh;
fn mix(a: f64, b: f64, t: f64) f64 {
    return a + t * (b - a);
}
pub const Expo = struct {
    value: f64 = 0,
    pub fn tick(s: *Expo, fs: f64, base: f64, oct: f64, filter: bool) f64 {
        const tau: f64 = if (filter) 37400 * 1e-9 else 150000 * 470e-12;
        s.value += (1 - @exp(-1 / (tau * fs))) * (base * @exp2(clamp(oct, -16, 16)) - s.value);
        return s.value;
    }
};
pub fn cvMixer(wipers: []const f64) f64 {
    var sum: f64 = 0;
    for (wipers) |w| sum += w;
    return 11 * sum / (10 + @as(f64, @floatFromInt(wipers.len)));
}
pub const Waves = struct {
    tri: f64 = 0,
    saw: f64 = 0,
    square: f64 = 0,
    pub fn color(w: Waves, c: f64) f64 {
        const x = clamp(c, -1, 1);
        return if (x < 0) mix(w.tri, w.saw, -x) else mix(w.tri, w.square, x);
    }
};
pub const Osc = struct {
    x: f64 = -1,
    dir: f64 = 1,
    pub fn current(hz: f64, cap: f64, threshold: f64) f64 {
        return 4 * threshold * cap * hz;
    }
    pub fn tick(s: *Osc, fs: f64, hz: f64, skew: f64) Waves {
        // Exact areas through comparator reversals within one time step.
        var left: f64 = 1;
        var w: Waves = .{};
        const asym = clamp(skew, -0.4, 0.4);
        for (0..3) |_| {
            const d = s.dir;
            const slope = 4 * clamp(hz, 0.001, 0.45 * fs) / fs / (1 + d * asym);
            const until = @max(0, (1 - d * s.x) / slope);
            const dt = @min(left, until);
            const area = dt * (s.x + 0.5 * d * slope * dt);
            w.tri += area;
            w.saw += 0.5 * d * (area + dt);
            w.square += d * dt;
            s.x += d * slope * dt;
            left -= dt;
            if (dt >= until) {
                s.x = d;
                s.dir = -d;
            }
            if (left <= 0) break;
        }
        return w;
    }
};
pub const Taps = struct {
    lp: f64,
    bp: f64,
    hp: f64,
    residual: f64,
    pub fn mode(t: Taps, m: f64) f64 {
        const x = clamp(m, -1, 1);
        return if (x < 0) mix(t.bp, t.lp, -x) else mix(t.bp, t.hp, x);
    }
};
pub const Filter = struct {
    z1: f64 = 0,
    z2: f64 = 0,
    pub fn tick(s: *Filter, fs: f64, input: f64, fc: f64, q: f64, drive: f64) Taps {
        const g = @tan(pi * clamp(fc, 1, fs * 0.22) / fs);
        const k = 1 / clamp(q, 0.5, 20);
        const u = clamp(input * drive, -16, 16);
        const a = k + g;
        const r = u - s.z2 - a * s.z1;
        const b = a * g;
        var h = r / (1 + b);
        var lo = r - b;
        var hi = r + b;
        for (0..40) |_| {
            const t = tanh(h);
            const f = h + b * t - r;
            if (@abs(f) < 1e-12) break;
            if (f > 0) hi = h else lo = h;
            const proposal = h - f / (1 + b * (1 - t * t));
            h = if (proposal >= lo and proposal <= hi) proposal else (lo + hi) / 2;
        }
        const band = s.z1 + g * tanh(h);
        const low = s.z2 + g * band;
        s.z1 = clamp(2 * band - s.z1, -8, 8);
        s.z2 = clamp(2 * low - s.z2, -8, 8);
        return .{ .lp = low, .bp = band, .hp = h, .residual = h + k * band + low - u };
    }
};
pub const Sampler = struct {
    last: bool = false,
    v: f64 = 0,
    pub fn tick(s: *Sampler, fs: f64, x: f64, gate: bool, track: bool, leak: f64) f64 {
        if (gate and (track or !s.last)) s.v = x else s.v *= @exp(-@max(0, leak) / fs);
        s.last = gate;
        return s.v;
    }
};
pub const Switch = struct {
    elapsed: f64 = 0,
    second: bool = false,
    pub fn tick(s: *Switch, fs: f64, x: f64, y: f64, ta: f64, tb: f64) f64 {
        const len = @max(1 / fs, if (s.second) tb else ta);
        const v = if (s.second) y else x;
        s.elapsed += 1 / fs;
        if (s.elapsed >= len) {
            s.elapsed = @min(1 / fs, s.elapsed - len);
            s.second = !s.second;
        }
        return v;
    }
};
pub fn ring(x: f64, y: f64, balance: f64) f64 {
    return tanh(x) * tanh(y) + balance * x;
}
pub fn quantize(index: i32, divisions: f64, octave: i32) f64 {
    return @as(f64, @floatFromInt(octave)) + @as(f64, @floatFromInt(index)) / clamp(divisions, 12, 60);
}
pub const Poly = struct {
    phase: [2][13]f64 = @splat(@splat(0)),
    rate: f64 = 0,
    age: f64 = 0,
    armed: bool = false,
    seen: bool = false,
    pub fn tick(s: *Poly, fs: f64, input: f64, masks: [2]u16, roll_cents: f64) f64 {
        s.age += 1;
        if (input < -0.05) s.armed = true;
        if (s.armed and input > 0.05) {
            if (s.seen and s.age >= fs / 3000 and s.age <= fs / 25)
                s.rate = mix(s.rate, fs / s.age, if (s.rate == 0) @as(f64, 1) else 0.35);
            s.age = 0;
            s.seen = true;
            s.armed = false;
        }
        if (s.age > fs / 20) {
            s.rate = 0;
            s.seen = false;
        }
        if (s.rate == 0) return 0;
        var y: f64 = 0;
        var n: f64 = 0;
        for (&s.phase, masks, 0..) |*bank, mask, j| {
            for (bank, 0..) |*p, i| {
                const semi = @as(f64, @floatFromInt(i)) + (if (j == 1) roll_cents / 100 else 0);
                p.* += s.rate * @exp2(semi / 12) / fs;
                p.* -= @floor(p.*);
                if (mask & (@as(u16, 1) << @intCast(i)) != 0) {
                    y += if (p.* < 0.5) @as(f64, 1) else -1;
                    n += 1;
                }
            }
        }
        return y / @max(1, n);
    }
};
const coeff = blk: {
    @setEvalBranchQuota(5000);
    var h: [129]f64 = undefined;
    var sum: f64 = 0;
    for (&h, 0..) |*v, i| {
        const n = @as(f64, @floatFromInt(i)) - 64;
        const a = pi * n / 64;
        v.* = (if (n == 0) 0.22 else @sin(0.22 * pi * n) / (pi * n)) * (0.42 + 0.5 * @cos(a) + 0.08 * @cos(2 * a));
        sum += v.*;
    }
    for (&h) |*v| v.* /= sum;
    break :blk h;
};
pub const Decimator = struct {
    data: [256]f64 = @splat(0),
    p: usize = 0,
    pub fn push(s: *Decimator, x: f64) void {
        s.p = (s.p + 255) & 255;
        s.data[s.p] = x;
    }
    pub fn read(s: *const Decimator) f64 {
        var y: f64 = 0;
        for (coeff, 0..) |c, i| y += c * s.data[(s.p + i) & 255];
        return y;
    }
};
pub const Controls = struct {
    hz: f64 = 220,
    ratio: f64 = 1.004,
    color: f64 = 0.25,
    skew: f64 = 0,
    cutoff: f64 = 1200,
    q: f64 = 2,
    mode: f64 = -1,
    drive: f64 = 1,
    ring_mix: f64 = 0,
    fm_oct: f64 = 0,
    filter_oct: f64 = 0,
};
pub const Voice = struct {
    a: Osc = .{},
    b: Osc = .{},
    exp: Expo = .{},
    vcf: Expo = .{},
    filter: Filter = .{},
    fir: Decimator = .{},
    pub fn tick(s: *Voice, fs: f64, p: Controls) f64 {
        const rate = 4 * fs;
        var y: f64 = 0;
        for (0..4) |i| {
            const hz = s.exp.tick(rate, p.hz, p.fm_oct, false);
            const x = s.a.tick(rate, hz, p.skew).color(p.color);
            const z = s.b.tick(rate, hz * p.ratio, 0).color(-p.color);
            const signal = mix(0.5 * (x + z), ring(x, z, 0), clamp(p.ring_mix, 0, 1));
            const fc = s.vcf.tick(rate, p.cutoff, p.filter_oct, true);
            s.fir.push(s.filter.tick(rate, signal, fc, p.q, p.drive).mode(p.mode));
            if (i == 0) y = s.fir.read();
        }
        return y;
    }
};
test "timing and full-cycle areas" {
    try std.testing.expectApproxEqAbs(@as(f64, 3.52e-6), Osc.current(440, 1e-9, 2), 1e-15);
    for ([_]f64{ 0, 0.3, -0.2 }) |sk| {
        var o: Osc = .{};
        var sum: f64 = 0;
        var sq: f64 = 0;
        for (0..48000) |_| {
            const w = o.tick(48000, 997, sk);
            sum += w.tri;
            sq += w.square;
        }
        try std.testing.expect(@abs(o.x + 1) < 1e-8 and @abs(sum) < 1e-6 and @abs(sq / 48000 - sk) < 1e-8);
    }
}
test "filter small-signal cutoff and nonlinear residual" {
    var s: Filter = .{};
    var power: f64 = 0;
    var worst: f64 = 0;
    for (0..9600) |i| {
        const t = 2 * pi * @as(f64, @floatFromInt(i)) / 48;
        const v = s.tick(48000, 1e-5 * @sin(t), 1000, 1, 1);
        if (i >= 4800) power += v.lp * v.lp;
    }
    try std.testing.expectApproxEqAbs(@as(f64, 1), @sqrt(power / 2400) * 1e5, 1e-6);
    for ([_]f64{ 32000, 44100, 48000, 96000 }) |fs| {
        for ([_]f64{ 0.5, 2, 20 }) |q| {
            s = .{};
            for (0..12000) |i| {
                const x = @sin(@as(f64, @floatFromInt(i)) * 0.74);
                const v = s.tick(fs, x, fs * 0.219, q, 14);
                worst = @max(worst, @abs(v.residual));
                try std.testing.expect(@abs(v.residual) < 1e-9 and @abs(v.lp) < 16);
            }
        }
    }
    std.debug.print("Worst residual {e}\n", .{worst});
}
test "control functions" {
    var s: Sampler = .{};
    _ = s.tick(48000, 1, true, false, 0);
    try std.testing.expect(s.tick(48000, 2, true, false, 0) == 1 and s.tick(48000, 2, true, true, 0) == 2);
    try std.testing.expect(quantize(19, 19, 0) == 1 and cvMixer(&.{ 1, 2 }) == 2.75);
    var sw: Switch = .{};
    var a: f64 = 0;
    for (0..1000) |_| a += sw.tick(1000, 1, 0, 0.002, 0.003);
    try std.testing.expect(a == 400);
}
test "two-bank lock and dropout" {
    var p: Poly = .{};
    for (0..1200) |i| _ = p.tick(48000, if (i % 120 < 60) 1 else -1, .{ 1, 2 }, 3);
    try std.testing.expect(p.rate == 400);
    for (0..2500) |_| _ = p.tick(48000, 0, .{ 1, 2 }, 3);
    try std.testing.expect(p.rate == 0);
}
test "decimation and voice" {
    var v: Voice = .{};
    var power: f64 = 0;
    for (0..4096) |_| {
        const y = v.tick(48000, .{});
        power += y * y;
    }
    try std.testing.expect(power > 1 and power < 1e5);
    var d: Decimator = .{};
    for (0..129) |_| d.push(1);
    try std.testing.expect(@abs(d.read() - 1) < 1e-12);
}

pub const Manual = struct {
    presets: [16]f64 = @splat(0),
    sampled: f64 = 0,
    last: ?u4 = null,
    pub const Ports = struct { held: f64, live: f64, pulse: bool };
    pub fn tick(s: *Manual, key: ?u4, attenuation: f64) Ports {
        const pulse = key != null and s.last != key;
        s.last = key;
        if (pulse) s.sampled = s.presets[key.?];
        return .{ .held = s.sampled, .live = if (key) |i| s.presets[i] * attenuation else 0, .pulse = pulse };
    }
};
test "controller separates live and retained voltage" {
    var m: Manual = .{};
    m.presets[9] = 2;
    const a = m.tick(9, 0.98);
    const b = m.tick(null, 0.98);
    try std.testing.expect(a.pulse and a.live == 1.96 and b.held == 2 and b.live == 0 and !b.pulse);
}
test "saw has one wrap per triangle cycle and correct fundamental" {
    var o: Osc = .{};
    var re: f64 = 0;
    var im: f64 = 0;
    var wraps: usize = 0;
    var prev: f64 = 0;
    for (0..4800) |i| {
        const w = o.tick(48000, 1000, 0);
        const t = 2 * pi * @as(f64, @floatFromInt(i)) / 48;
        if (prev - w.saw > 1) wraps += 1;
        prev = w.saw;
        re += w.saw * @cos(t);
        im += w.saw * @sin(t);
        try std.testing.expect(w.color(-1) == w.saw or @abs(w.color(-1) - w.saw) < 1e-12);
    }
    try std.testing.expect(wraps == 100);
    try std.testing.expectApproxEqAbs(@as(f64, 2.0 / pi), @sqrt(re * re + im * im) / 2400, 0.001);
}

~~~

## Appendix B · Measurement program

~~~zig
const std = @import("std");
const eml = @import("eml.zig");
pub fn main() !void {
    const out = std.io.getStdOut().writer();
    try out.writeAll("drive,hz,lp_dB,bp_dB,hp_dB\n");
    for ([_]f64{ 0.00001, 2 }) |drive| {
        for ([_]f64{ 100, 250, 500, 1000, 2000, 4000, 8000, 12000 }) |hz| {
            var filter: eml.Filter = .{};
            var re: [3]f64 = @splat(0);
            var im: [3]f64 = @splat(0);
            for (0..9600) |i| {
                const t = 2 * std.math.pi * hz * @as(f64, @floatFromInt(i)) / 48000;
                const r = filter.tick(48000, @sin(t), 1000, 2, drive);
                if (i < 4800) continue;
                for ([_]f64{ r.lp, r.bp, r.hp }, 0..) |v, j| {
                    re[j] += v * @cos(t);
                    im[j] += v * @sin(t);
                }
            }
            try out.print("{d:.5},{d:.0}", .{ drive, hz });
            for (re, im) |x, y| try out.print(",{d:.4}", .{20 * @log10(@sqrt(x * x + y * y) / (2400 * drive))});
            try out.writeByte('\n');
        }
    }
}
~~~
