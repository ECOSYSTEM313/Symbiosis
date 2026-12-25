# **MEGA FM — Next-Generation Native Zig FM Synthesizer**

For our native Zig DAW, I want to approach FM synthesis as an entire modular synthesis environment rather than simply recreating a Yamaha DX7.

We should combine the best architectural concepts from the Yamaha DX and FS1R families, Native Instruments FM8, Elektron Digitone, Ableton Operator, Korg opsix and modern modular synthesis, while introducing our own analog circuit models, spectral processing and procedural modulation systems.

**The central design principle: every operator is an independent synthesizer that can modulate any other operator.**

An operator could contain a sine oscillator, a wavetable, a physically modeled analog oscillator, a sample, a resonator or even a nonlinear filter.

Everything below is designed as native Zig DSP, with mathematical models and inline implementation prototypes.

# **Part I — Master synthesizer architecture**

## **1. Instrument design references**

| Instrument             | Architectural inspiration                                |
| ---------------------- | -------------------------------------------------------- |
| Yamaha DX7             | Six operators, 32 algorithms, multistage envelopes       |
| Yamaha TX81Z           | Alternative operator waveforms                           |
| Yamaha SY77 / SY99     | Hybrid FM and sample-based synthesis                     |
| Yamaha FS1R            | Formant synthesis, voiced and unvoiced operators         |
| Yamaha Reface DX       | Per-operator feedback                                    |
| Native Instruments FM8 | Flexible modulation matrix and morphing                  |
| Ableton Operator       | FM, additive waveform design and subtractive filtering   |
| Elektron Digitone      | Performance-oriented FM and sequencing                   |
| Korg opsix             | FM, ring modulation, filtering and waveshaping operators |
| Arturia DX7 V          | Expanded modulation and operator waveform controls       |
| Yamaha Montage FM-X    | Eight-operator synthesis and spectral shaping            |
| Casio CZ               | Phase distortion synthesis                               |
| Buchla 259             | Complex oscillators and nonlinear modulation             |

These are architectural references, not claims that we are reproducing their proprietary implementations.

## **2. MEGA FM master specifications**

Operators per voice

# **16**

Configurable oscillator and processing modes

Modulation matrix

# **16 × 16**

256 potential operator connections

Maximum polyphony target

# **128**

Hardware-dependent voice budget

Oversampling

# **1–16×**

Selectable anti-aliasing quality

| Subsystem             | Proposed capabilities                                    |
| --------------------- | -------------------------------------------------------- |
| Operators             | 2, 4, 6, 8, 12 or 16 active operators                    |
| Algorithms            | Classic presets, custom graphs, procedural generation    |
| Modulation            | PM, linear FM, exponential FM, through-zero FM           |
| Alternative synthesis | Ring modulation, AM, phase distortion, wavefolding       |
| Waveforms             | Sine, additive, analog, wavetable, noise, sample         |
| Envelopes             | DX-style rate/level, eight-stage, looping, custom curves |
| Feedback              | Independent operator feedback and cross-feedback         |
| Filters               | Roland, Korg, Sequential and generic DSP filters         |
| Formants              | Voiced and unvoiced synthesis                            |
| Morphing              | Four-corner patch interpolation                          |
| Stereo                | Per-operator pan, width and modulation                   |
| Tuning                | Ratios, fixed frequencies, microtonal scales             |
| Expression            | MPE, velocity, pressure, pitch and timbre                |
| Sequencing            | Per-step operator ratios, indices and algorithm changes  |
| Analysis              | Spectrum, phase, modulation and sideband visualization   |
| Resynthesis           | Audio-to-FM parameter fitting                            |
| Integration           | Native DAW device, CLAP, standalone groovebox            |

## **3. Modular voice architecture**

Sixteen independently configurable operators connected through a programmable modulation graph.

The graph compiler should remove unused operators, compile feedforward connections into an efficient execution order and explicitly handle feedback cycles.

# **Part II — Fundamental FM mathematics**

## **4. Frequency modulation versus phase modulation**

Although classic digital instruments such as the DX7 are commonly called FM synthesizers, their implementation is more accurately described as phase modulation.

We should support both methods independently.

### **Phase modulation (PM)**

\\[ y(t)=A_c\sin \left( 2\pi f_ct+I\sin(2\pi f_mt) \right) \\]

Where:

| Variable  | Meaning                     |
| --------- | --------------------------- |
| \\(A_c\\) | Carrier amplitude           |
| \\(f_c\\) | Carrier frequency           |
| \\(f_m\\) | Modulator frequency         |
| \\(I\\)   | Modulation index in radians |
| \\(t\\)   | Time                        |

### **Linear frequency modulation**

\\[ f(t)=f_c+\Delta f\sin(2\pi f_mt) \\]

\\[ y(t)=A_c\sin \left(2\pi\int_0^t f(\tau)d\tau\right) \\]

For sinusoidal modulation, the modulation index is:

\\[ I=\frac{\Delta f}{f_m} \\]

### **Exponential frequency modulation**

\\[ f(t)=f_c2^{Ix_m(t)} \\]

Exponential FM is particularly useful for analog-style modulation, although it can produce pitch shifts as modulation depth increases.

### **Through-zero FM**

\\[ f(t)=f_c+\Delta f x_m(t) \\]

Unlike conventional positive-frequency oscillators, through-zero FM allows instantaneous frequency to become negative, reversing phase direction.

This creates additional timbral possibilities without clamping the modulation waveform.

## **5. Interactive FM waveform laboratory**

### **Two-operator FM synthesis laboratory**

**Harmonic spectrum**

Carrier ratio

1.00

Modulator ratio

2.00

Modulation index

2.00 rad

Feedback

0.00

ResetMathematical waveform demonstration. Spectrum samples integer multiples of the reference frequency; inharmonic components may fall between displayed bins.

## **6. Bessel functions and FM sidebands**

One of the most fascinating properties of FM synthesis is that we can mathematically predict its harmonic structure.

\\[ \sin(\omega_ct+I\sin\omega_mt) = \sum\_{n=-\infty}^{\infty} J_n(I)\sin((\omega_c+n\omega_m)t) \\]

Where \\(J_n(I)\\) is the Bessel function of the first kind.

Sideband frequencies occur at:

\\[ f_n=f_c+nf_m \\]

Their signed amplitudes are:

\\[ A_n=A_cJ_n(I) \\]

Increasing the modulation index redistributes energy among the carrier and sidebands rather than simply increasing their amplitudes uniformly.

### **Bessel function implementation**

```zig
// bessel.zig

pub fn besselJ(
    order: u32,
    x: f64,
) f64 {
    const half = x * 0.5;

    var term: f64 = 1.0;

    for (0..order) |i| {
        const n: f64 = @floatFromInt(i + 1);
        term *= half / n;
    }

    var sum = term;

    for (1..128) |k| {
        const kf: f64 = @floatFromInt(k);
        const nf: f64 = @floatFromInt(order);

        term *= -(half * half) /
            (kf * (nf + kf));

        sum += term;

        if (@abs(term) < 1e-15)
            break;
    }

    return sum;
}
```

This series is useful for moderate modulation indices and offline spectrum analysis. Large indices require more numerically robust Bessel algorithms.

### **FM bandwidth estimation**

Carson's rule provides an approximate occupied bandwidth for sinusoidal FM:

\\[ BW\approx2(\Delta f+f_m) \\]

Or:

\\[ BW\approx2f_m(I+1) \\]

This is particularly useful for selecting oversampling requirements.

## **7. Predictive sideband analyzer**

### **FM sideband energy distribution**

Modulation index

3.00

Carrier frequency

440 Hz

Modulator frequency

220 Hz

Carrier coefficient

# **-0.2601**

Approximate bandwidth

# **1760 Hz**

Signed theoretical Bessel coefficients by sideband order. Negative-frequency components must be folded and combined coherently to obtain the final audible spectrum.

We could use this mathematics to create an intelligent FM patch designer that predicts harmonic content before rendering any audio.

# **Part III — Native Zig oscillator foundation**

## **8. Universal operator oscillator**

Every operator should have its own phase accumulator, frequency mode, waveform generator, feedback path and amplitude envelope.

### `operator_oscillator.zig`

```zig
const std = @import("std");

pub const tau: f64 = 2.0 * std.math.pi;

pub const Waveform = enum {
    sine,
    cosine,
    triangle,
    saw,
    pulse,
    half_sine,
    full_sine,
    squared_sine,
    cubed_sine,
    rectified_sine,
    folded_sine,
};

pub inline fn wrapPhase(p: f64) f64 {
    return p - @floor(p);
}

pub inline fn wavefold(x: f64) f64 {
    const p = (x + 1.0) * 0.25;
    const wrapped = p - @floor(p);

    return 1.0 -
        4.0 * @abs(wrapped - 0.5);
}

pub fn evaluateWaveform(
    waveform: Waveform,
    phase: f64,
    pulse_width: f64,
    fold_amount: f64,
) f64 {
    const p = wrapPhase(phase);
    const s = @sin(tau * p);

    return switch (waveform) {
        .sine => s,

        .cosine => @cos(tau * p),

        .triangle =>
            1.0 - 4.0 * @abs(p - 0.5),

        .saw => 2.0 * p - 1.0,

        .pulse =>
            if (p < pulse_width) 1.0 else -1.0,

        .half_sine => @max(s, 0.0),

        .full_sine => 2.0 * @abs(s) - 1.0,

        .squared_sine => 2.0 * s * s - 1.0,

        .cubed_sine => s * s * s,

        .rectified_sine => @abs(s),

        .folded_sine =>
            wavefold(s * fold_amount),
    };
}
```

Saw, pulse, rectification and wavefolding introduce additional high-frequency content. These raw functions require band-limiting or oversampling before production use.

## **9. Operator frequency control**

We should support several frequency modes rather than limiting operators to integer harmonic ratios.

\\[ f_i=f_0r_i2^{c_i/1200} \\]

Where \\(r_i\\) is the frequency ratio and \\(c_i\\) is detuning in cents.

```zig
// operator_frequency.zig

pub const FrequencyMode = enum {
    ratio,
    fixed,
    keyboard_scaled,
};

pub const FrequencyControl = struct {
    mode: FrequencyMode = .ratio,

    ratio: f64 = 1.0,
    fixed_hz: f64 = 440.0,

    detune_cents: f64 = 0.0,
    keyboard_tracking: f64 = 1.0,

    reference_hz: f64 = 440.0,

    pub fn frequency(
        self: *const FrequencyControl,
        note_hz: f64,
    ) f64 {
        const base = switch (self.mode) {
            .ratio =>
                note_hz * self.ratio,

            .fixed =>
                self.fixed_hz,

            .keyboard_scaled =>
                self.reference_hz *
                @exp2(
                    self.keyboard_tracking *
                    @log2(
                        @max(note_hz, 1e-9) /
                        self.reference_hz,
                    ),
                ) * self.ratio,
        };

        return base *
            @exp2(self.detune_cents / 1200.0);
    }
};
```

### **Useful frequency ratios**

| Carrier | Modulator | Typical character                         |
| ------- | --------- | ----------------------------------------- |
| 1       | 1         | Rich harmonic tones                       |
| 1       | 2         | Odd-harmonic and reed-like tones          |
| 1       | 3         | Hollow, bright timbres                    |
| 1       | 0.5       | Subharmonic relationships                 |
| 1       | 1.414     | Metallic and inharmonic                   |
| 1       | 1.618     | Complex inharmonic textures               |
| 1       | 2.756     | Bell-like textures                        |
| 1       | 7         | Bright percussion                         |
| 1       | 12        | High-frequency metallic energy            |
| 1       | Fixed Hz  | Keyboard-dependent spectral relationships |

The actual timbre also depends on modulation index, envelope and waveform.

# **Part IV — Advanced operator design**

## **10. Universal operator modes**

This is where MEGA FM can move beyond traditional FM synthesis.

| Mode                 | Mathematical operation         |
| -------------------- | ------------------------------ |
| Phase modulation     | \\(\sin(\phi+Ix)\\)            |
| Linear FM            | \\(f=f_0+Dx\\)                 |
| Exponential FM       | \\(f=f_0 2^{Dx}\\)             |
| Through-zero FM      | Signed instantaneous frequency |
| Ring modulation      | \\(y=ab\\)                     |
| Amplitude modulation | \\(y=a(1+Db)\\)                |
| Phase distortion     | Nonlinear phase mapping        |
| Wavefolding          | Repeated waveform reflection   |
| Waveshaping          | Nonlinear amplitude mapping    |
| Filter operator      | Audio-rate resonant filtering  |
| Resonator operator   | Tuned modal response           |
| Wavetable operator   | Periodic table interpolation   |
| Sample operator      | Sample playback or looping     |
| Noise operator       | Stochastic modulation          |
| Formant operator     | Resonant spectral envelope     |
| Additive operator    | Configurable harmonic series   |

## **11. Core operator implementation**

```zig
// operator.zig

const std = @import("std");

const oscillator =
    @import("operator_oscillator.zig");

const FrequencyControl =
    @import("operator_frequency.zig")
        .FrequencyControl;

pub const OperatorMode = enum {
    phase_mod,
    linear_fm,
    exponential_fm,
    through_zero,
    ring_mod,
    amplitude_mod,
    phase_distortion,
    wavefold,
};

pub const Operator = struct {
    enabled: bool = true,

    phase: f64 = 0.0,

    frequency: FrequencyControl = .{},

    waveform: oscillator.Waveform = .sine,

    mode: OperatorMode = .phase_mod,

    level: f64 = 1.0,

    pulse_width: f64 = 0.5,
    fold_amount: f64 = 1.0,

    feedback: f64 = 0.0,

    previous: f64 = 0.0,
    previous2: f64 = 0.0,

    pub fn process(
        self: *Operator,
        note_hz: f64,
        modulation: f64,
        envelope: f64,
        dt: f64,
    ) f64 {
        if (!self.enabled)
            return 0.0;

        const base =
            self.frequency.frequency(note_hz);

        const feedback_signal =
            0.5 *
            (self.previous + self.previous2) *
            self.feedback;

        const m = modulation + feedback_signal;

        var hz = base;

        var phase_offset: f64 = 0.0;

        switch (self.mode) {
            .phase_mod => {
                phase_offset = m / oscillator.tau;
            },

            .linear_fm => {
                hz = @max(0.0, base + m);
            },

            .through_zero => {
                hz = base + m;
            },

            .exponential_fm => {
                hz = base * @exp2(
                    std.math.clamp(m, -12.0, 12.0),
                );
            },

            else => {},
        }

        const increment = std.math.clamp(
            hz * dt,
            -0.45,
            0.45,
        );

        self.phase = oscillator.wrapPhase(
            self.phase + increment,
        );

        var p = oscillator.wrapPhase(
            self.phase + phase_offset,
        );

        if (self.mode == .phase_distortion) {
            const pivot = std.math.clamp(
                0.5 + m * 0.25,
                0.01,
                0.99,
            );

            p = if (p < pivot)
                0.5 * p / pivot
            else
                0.5 +
                0.5 * (p - pivot) /
                (1.0 - pivot);
        }

        var signal = oscillator.evaluateWaveform(
            self.waveform,
            p,
            self.pulse_width,
            self.fold_amount,
        );

        signal = switch (self.mode) {
            .ring_mod =>
                signal * m,

            .amplitude_mod =>
                signal * (1.0 + m),

            .wavefold =>
                oscillator.wavefold(
                    signal *
                    @max(1.0, 1.0 + m),
                ),

            else => signal,
        };

        self.previous2 = self.previous;
        self.previous = signal;

        return signal *
            envelope *
            self.level;
    }
};
```

The modulation units are mode-dependent: radians for PM, hertz for linear FM, octaves for exponential FM and dimensionless values for amplitude modulation.

The production modulation graph must preserve these distinctions.

# **Part V — Programmable FM algorithms**

## **12. Beyond the classic 32 algorithms**

Instead of hardcoding the DX7's algorithms, we can represent every algorithm as a directed graph.

**Serial stack**

Complex evolving spectra

**Parallel carriers**

Layered independent timbres

**Multi-modulator**

Multiple spectral sources driving one carrier

**Cross-feedback network**

Metallic and chaotic textures

An operator can be a carrier, a modulator or both simultaneously.

## **13. Interactive modulation matrix**

### **Six-operator matrix prototype**

Rows are destinations; columns are modulation sources. Select a cell to edit its modulation depth.

To / From

OP1

OP2

OP3

OP4

OP5

OP6

OP1

·

·

·

·

·

·

OP2

2.0

·

·

·

·

·

OP3

·

2.0

·

·

·

·

OP4

·

·

2.0

·

·

·

OP5

·

·

·

·

·

·

OP6

·

·

·

·

·

·

OP1 → OP2

2.00 rad

Audible carriers

OP1

OP2

OP3

OP4

OP5

OP6

Serial stackParallel pairsClear

&#x20;Copy algorithm JSONEditable algorithm data prototype, not a running audio synthesizer.

## **14. Native modulation graph**

```zig
// modulation_graph.zig

pub const MaxOperators = 16;
pub const MaxEdges = 256;

pub const ModulationKind = enum {
    phase,
    frequency_hz,
    frequency_octaves,
    amplitude,
    pulse_width,
    filter_cutoff,
    wavefold,
};

pub const Connection = struct {
    source: u8,
    destination: u8,

    amount: f64,

    kind: ModulationKind = .phase,

    delayed: bool = false,
};

pub const Algorithm = struct {
    operator_count: u8 = 6,

    edges: [MaxEdges]Connection = undefined,
    edge_count: usize = 0,

    carrier_gains: [MaxOperators]f64 =
        @splat(0.0),

    pub fn connect(
        self: *Algorithm,
        edge: Connection,
    ) !void {
        if (self.operator_count > MaxOperators)
            return error.InvalidOperatorCount;

        if (self.edge_count >= MaxEdges)
            return error.GraphFull;

        if (edge.source >= self.operator_count or
            edge.destination >= self.operator_count)
        {
            return error.InvalidOperator;
        }

        if (edge.source == edge.destination and
            !edge.delayed)
        {
            return error.InstantaneousFeedback;
        }

        self.edges[self.edge_count] = edge;
        self.edge_count += 1;
    }
};
```

The connection structure is significantly more powerful than a simple scalar matrix because each connection can target a different synthesis parameter.

## **15. Graph compiler and topological sorting**

Feedforward operator connections should be evaluated in dependency order.

Feedback connections must use explicitly delayed signals or a specialized implicit solver.

```zig
// graph_compiler.zig

const graph = @import("modulation_graph.zig");

pub const ExecutionPlan = struct {
    order: [graph.MaxOperators]u8 =
        @splat(0),

    count: usize = 0,
};

pub fn compile(
    algorithm: *const graph.Algorithm,
) !ExecutionPlan {
    const n: usize = algorithm.operator_count;

    if (n == 0 or n > graph.MaxOperators)
        return error.InvalidOperatorCount;

    var degree: [graph.MaxOperators]usize =
        @splat(0);

    var emitted: [graph.MaxOperators]bool =
        @splat(false);

    for (algorithm.edges[0..algorithm.edge_count])
        |edge|
    {
        if (!edge.delayed)
            degree[edge.destination] += 1;
    }

    var plan = ExecutionPlan{};

    while (plan.count < n) {
        var selected: ?usize = null;

        for (0..n) |i| {
            if (!emitted[i] and degree[i] == 0) {
                selected = i;
                break;
            }
        }

        const node = selected orelse
            return error.InstantaneousCycle;

        emitted[node] = true;

        plan.order[plan.count] =
            @intCast(node);

        plan.count += 1;

        for (
            algorithm.edges[0..algorithm.edge_count]
        ) |edge| {
            if (!edge.delayed and
                edge.source == node)
            {
                degree[edge.destination] -= 1;
            }
        }
    }

    return plan;
}
```

Compile the graph outside the audio callback whenever the algorithm changes.

The production compiler should additionally perform dead-operator elimination, connection packing, constant folding and execution-plan specialization.

# **Part VI — Feedback synthesis**

## **16. Operator self-feedback**

Feedback FM is capable of generating waveforms that resemble sawtooth, pulse and noise-like signals.

\\[ y[n]= \sin\left( \phi[n]+\beta y[n-1] \right) \\]

A two-sample averaged feedback signal is often useful:

\\[ y[n]= \sin\left( \phi[n]+ \frac{\beta}{2} (y[n-1]+y[n-2]) \right) \\]

```zig
// feedback_operator.zig

const std = @import("std");

pub const FeedbackOperator = struct {
    previous: f64 = 0.0,
    previous2: f64 = 0.0,

    feedback: f64 = 0.0,

    pub fn process(
        self: *FeedbackOperator,
        phase: f64,
        modulation: f64,
    ) f64 {
        const history =
            0.5 *
            (self.previous + self.previous2);

        const output = @sin(
            2.0 * std.math.pi * phase +
            modulation +
            self.feedback * history,
        );

        self.previous2 = self.previous;
        self.previous = output;

        return output;
    }
};
```

## **17. Zero-delay implicit feedback**

For an experimental feedback mode, we could solve:

\\[ y=\sin(\phi+\beta y) \\]

Using Newton-Raphson:

\\[ R(y)=y-\sin(\phi+\beta y) \\]

\\[ R'(y)=1-\beta\cos(\phi+\beta y) \\]

\\[ y\_{k+1}=y_k-\frac{R(y_k)}{R'(y_k)} \\]

```zig
pub fn implicitFeedback(
    phase_radians: f64,
    feedback: f64,
    initial: f64,
) ?f64 {
    var y = initial;

    // Restrict to a contraction region.
    const beta = @max(
        -0.95,
        @min(0.95, feedback),
    );

    for (0..12) |_| {
        const angle =
            phase_radians + beta * y;

        const residual =
            y - @sin(angle);

        if (@abs(residual) < 1e-10)
            return y;

        const derivative =
            1.0 - beta * @cos(angle);

        if (@abs(derivative) < 1e-10)
            return null;

        y -= residual / derivative;

        y = @max(-1.0, @min(1.0, y));
    }

    return null;
}
```

This is an experimental nonlinear oscillator, not classic DX feedback. Above certain feedback strengths, multiple solutions and discontinuous branches become possible.

## **18. Feedback mode collection**

| Mode           | Behavior                             |
| -------------- | ------------------------------------ |
| Classic        | One-sample delayed feedback          |
| Averaged       | Two-sample feedback smoothing        |
| Filtered       | Low-pass filter inside feedback loop |
| Resonant       | Tuned filter inside feedback loop    |
| Saturated      | Nonlinear feedback waveshaping       |
| Cross-feedback | Feedback between multiple operators  |
| Implicit       | Algebraically solved feedback        |
| Chaotic        | Experimental high-feedback networks  |

Our existing Korg-35 and Roland OTA filters could be inserted into feedback paths to produce entirely new synthesis structures.

# **Part VII — Advanced waveform synthesis**

## **19. Additive operator waveform designer**

Instead of restricting an operator to a fixed waveform, we can construct it from an arbitrary harmonic series.

\\[ x(p)= \sum\_{n=1}^{N} A_n\sin(2\pi np+\phi_n) \\]

### **Custom operator harmonic designer**

H1

1.00

H2

0.50

H3

0.25

H4

0.13

H5

0.00

H6

0.00

H7

0.00

H8

0.00

SineSawSquareMetallic

Copy harmonic coefficients

### `additive_operator.zig`

```zig
const std = @import("std");

pub fn AdditiveOperator(
    comptime Harmonics: usize,
) type {
    return struct {
        const Self = @This();

        amplitudes: [Harmonics]f64 =
            @splat(0.0),

        phases: [Harmonics]f64 =
            @splat(0.0),

        pub fn evaluate(
            self: *const Self,
            phase: f64,
            frequency: f64,
            sample_rate: f64,
        ) f64 {
            var output: f64 = 0.0;

            for (0..Harmonics) |i| {
                const n: f64 =
                    @floatFromInt(i + 1);

                if (n * @abs(frequency) >=
                    sample_rate * 0.5)
                {
                    break;
                }

                output +=
                    self.amplitudes[i] *
                    @sin(
                        2.0 * std.math.pi *
                        n * phase +
                        self.phases[i],
                    );
            }

            return output;
        }
    };
}
```

This harmonic limit protects an unmodulated additive oscillator. Audio-rate phase modulation creates additional sidebands, so it still requires further anti-aliasing.

For production, generate mipmapped wavetables from the harmonic coefficients.

## **20. Spectral waveform shaping**

Inspired by FM-X-style spectral controls, we can apply independent harmonic rolloff, odd/even balance, spectral tilt and formant weighting.

\\[ A_n= n^{-\alpha} E_n \exp\left[ -\frac{(nf_0-f_F)^2}{2\sigma_F^2} \right] \\]

```zig
pub fn harmonicWeight(
    harmonic: usize,
    fundamental: f64,
    rolloff: f64,
    odd_gain: f64,
    even_gain: f64,
    formant_hz: f64,
    bandwidth_hz: f64,
) f64 {
    const n: f64 = @floatFromInt(harmonic);

    const tilt =
        @exp(-rolloff * @log(n));

    const parity =
        if (harmonic % 2 == 0)
            even_gain
        else
            odd_gain;

    const distance =
        (n * fundamental - formant_hz) /
        @max(bandwidth_hz, 1.0);

    const formant =
        @exp(-0.5 * distance * distance);

    return tilt * parity * formant;
}
```

The harmonic argument must be at least one.

This gives us spectral controls that can be modulated independently of the FM algorithm.

# **Part VIII — Phase distortion and wavefolding**

## **21. Casio-inspired phase distortion**

Phase distortion changes the shape of an oscillator by warping the rate at which its waveform is traversed.

\\[ p'= \begin{cases} \frac{p}{2a} & p\<a\\\ \frac12+\frac{p-a}{2(1-a)} & p\geq a \end{cases} \\]

\\[ y=\cos(2\pi p') \\]

### **Phase distortion laboratory**

Phase breakpoint

0.20

At 0.5 the mapping is linear. Moving the breakpoint changes harmonic content.

```zig
const std = @import("std");

pub fn phaseDistortion(
    phase: f64,
    breakpoint: f64,
) f64 {
    const p = phase - @floor(phase);

    const a = std.math.clamp(
        breakpoint, 0.001, 0.999,
    );

    const warped = if (p < a)
        0.5 * p / a
    else
        0.5 +
        0.5 * (p - a) / (1.0 - a);

    return @cos(
        2.0 * std.math.pi * warped,
    );
}
```

## **22. Buchla-inspired wavefolding**

A wavefolder reflects a signal back into its operating range when it exceeds a threshold.

\\[ F(x)=1- \left| ((x+1)\bmod4)-2 \right| \\]

### **Nonlinear wavefolder**

Fold amount

3.00×

Asymmetric bias

0.00

Wavefolding can operate before or after phase modulation, producing substantially different spectra.

A more advanced version should use diode-based nonlinear folding stages from our analog circuit library.

# **Part IX — FS1R-inspired formant synthesis**

## **23. Voiced and unvoiced operators**

The Yamaha FS1R is one of the most interesting directions for expanding FM synthesis.

We should develop two operator classes:

| Operator class | Source                                     |
| -------------- | ------------------------------------------ |
| Voiced         | Periodic oscillator or harmonic excitation |
| Unvoiced       | Filtered noise excitation                  |

A formant is a concentration of spectral energy around a resonant frequency.

A vowel-like spectrum can be approximated using:

\\[ A(f)= \sum\_{i=1}^{K} g_i \exp\left( -\frac{(f-F_i)^2}{2\sigma_i^2} \right) \\]

### **Example vowel formants**

These are illustrative adult-vocal starting values, not universal physiological constants.

| Vowel | F1     | F2       | F3       |
| ----- | ------ | -------- | -------- |
| A     | 730 Hz | 1,090 Hz | 2,440 Hz |
| E     | 530 Hz | 1,840 Hz | 2,480 Hz |
| I     | 270 Hz | 2,290 Hz | 3,010 Hz |
| O     | 570 Hz | 840 Hz   | 2,410 Hz |
| U     | 300 Hz | 870 Hz   | 2,240 Hz |

## **24. Formant morphing laboratory**

### **Vocal formant synthesis**

Vowel AA

Vowel BI

Vowel morph

40%

Fundamental

110 Hz

Formant 1**490 Hz**

Formant 2**1467 Hz**

Formant 3**2654 Hz**

## **25. Formant operator implementation**

```zig
// formant_operator.zig

pub const Formant = struct {
    frequency: f64,
    bandwidth: f64,
    gain: f64,
};

pub const FormantOperator = struct {
    formants: [3]Formant = .{
        .{
            .frequency = 730.0,
            .bandwidth = 90.0,
            .gain = 1.0,
        },
        .{
            .frequency = 1090.0,
            .bandwidth = 130.0,
            .gain = 0.65,
        },
        .{
            .frequency = 2440.0,
            .bandwidth = 200.0,
            .gain = 0.35,
        },
    },

    pub fn spectralEnvelope(
        self: *const FormantOperator,
        frequency: f64,
    ) f64 {
        var result: f64 = 0.0;

        for (self.formants) |formant| {
            const d =
                (frequency - formant.frequency) /
                @max(formant.bandwidth, 1.0);

            result +=
                formant.gain *
                @exp(-0.5 * d * d);
        }

        return result;
    }
};
```

For a real-time implementation, we could either generate formant-weighted additive wavetables or pass a periodic excitation through our existing Korg PS-series resonator bank.

The latter approach is especially useful for choir, speech-like textures and robotic vocals.

# **Part X — Next-generation operator envelopes**

## **26. Multistage envelope architecture**

A conventional ADSR is not sufficient for a cutting-edge FM instrument.

Every operator should have its own programmable envelope.

Required features include DX-style rate/level envelopes, arbitrary breakpoints, exponential and logarithmic curves, tempo synchronization, looping, velocity scaling, key scaling and independent release segments.

### **Programmable operator envelope**

Stage 1

0.08s

Level

1.00

Stage 2

0.25s

Level

0.45

Stage 3

0.40s

Level

0.80

Stage 4

0.30s

Level

0.30

Stage 5

0.60s

Level

0.00

Curve exponent

2.00

## **27. Native multistage envelope**

```zig
// multistage_envelope.zig

const std = @import("std");

pub const Segment = struct {
    target: f64,
    duration: f64,
    curvature: f64 = 1.0,
};

pub fn Envelope(
    comptime MaxSegments: usize,
) type {
    return struct {
        const Self = @This();

        segments: [MaxSegments]Segment =
            undefined,

        count: usize = 0,

        stage: usize = 0,

        elapsed: f64 = 0.0,
        start: f64 = 0.0,
        value: f64 = 0.0,

        active: bool = false,

        sustain_stage: ?usize = null,
        release_stage: ?usize = null,

        gate: bool = false,

        pub fn noteOn(self: *Self) void {
            self.stage = 0;
            self.elapsed = 0.0;
            self.start = self.value;
            self.active = self.count > 0;
            self.gate = true;
        }

        pub fn noteOff(self: *Self) void {
            self.gate = false;

            if (self.release_stage) |stage| {
                if (stage < self.count) {
                    self.stage = stage;
                    self.elapsed = 0.0;
                    self.start = self.value;
                    self.active = true;
                }
            }
        }

        pub fn process(
            self: *Self,
            dt: f64,
        ) f64 {
            if (!self.active)
                return self.value;

            var remaining = dt;

            for (0..MaxSegments + 1) |_| {
                if (self.stage >= self.count) {
                    self.active = false;
                    break;
                }

                const segment =
                    self.segments[self.stage];

                const duration =
                    @max(segment.duration, 1e-9);

                const available =
                    @max(duration - self.elapsed, 0.0);

                const consumed =
                    @min(remaining, available);

                self.elapsed += consumed;
                remaining -= consumed;

                const p = std.math.clamp(
                    self.elapsed / duration,
                    0.0,
                    1.0,
                );

                const shaped = std.math.pow(
                    f64,
                    p,
                    @max(segment.curvature, 0.01),
                );

                self.value =
                    self.start +
                    (segment.target - self.start) *
                    shaped;

                if (p < 1.0)
                    break;

                self.value = segment.target;

                if (self.gate and
                    self.sustain_stage == self.stage)
                {
                    break;
                }

                self.stage += 1;
                self.elapsed = 0.0;
                self.start = self.value;

                if (remaining <= 0.0)
                    break;
            }

            return self.value;
        }
    };
}
```

This implementation consumes remaining fractional sample time when crossing envelope segments.

Looping envelopes, tempo-based segments and continuously modulated segment durations are logical extensions.

## **28. Operator key scaling**

Higher notes often need less modulation depth to avoid becoming excessively bright.

\\[ G(n)=2^{s(n-n_0)/12} \\]

```zig
pub fn keyScaling(
    note: f64,
    breakpoint: f64,
    left_slope: f64,
    right_slope: f64,
) f64 {
    const distance =
        (note - breakpoint) / 12.0;

    const slope =
        if (distance < 0.0)
            left_slope
        else
            right_slope;

    return @exp2(distance * slope);
}
```

This should be available for operator level, modulation index, feedback, envelope duration, formant frequency and filter cutoff.

# **Part XI — Anti-aliasing and high-resolution synthesis**

## **29. Why FM aliasing is difficult**

Even if every oscillator is a pure sine wave, FM can generate sidebands above Nyquist.

For example:

\\[ f_c=4000\text{ Hz} \\]

\\[ f_m=6000\text{ Hz} \\]

\\[ I=5 \\]

The approximate upper occupied frequency is:

\\[ f\_{\text{upper}}\approx f_c+(I+1)f_m \\]

\\[ f\_{\text{upper}}\approx40,000\text{ Hz} \\]

At 48 kHz, substantial energy may fold back into the audible range.

## **30. Adaptive oversampling estimator**

### **FM oversampling estimator**

Carrier frequency

4000 Hz

Modulator frequency

6000 Hz

Modulation index

5.0

Host sample rate

44.1 kHz48 kHz96 kHz

Estimated upper frequency

# **40.0 kHz**

Suggested oversampling

# **2×**

1×

21.6 kHz

2×

43.2 kHz

4×

86.4 kHz

8×

172.8 kHz

16×

345.6 kHz

Heuristic for two sinusoidal operators. Deep modulation graphs, feedback and nonlinear waveforms require additional spectral analysis.

```zig
pub fn estimateOversampling(
    carrier_hz: f64,
    modulator_hz: f64,
    index: f64,
    sample_rate: f64,
) u8 {
    const upper =
        @abs(carrier_hz) +
        (@abs(index) + 1.0) *
        @abs(modulator_hz);

    const factors = [_]u8{
        1, 2, 4, 8, 16,
    };

    for (factors) |factor| {
        const rate =
            sample_rate *
            @as(f64, @floatFromInt(factor));

        if (upper <= rate * 0.45)
            return factor;
    }

    return 16;
}
```

Oversampling should be selected at the voice or graph level, not independently for every connected operator unless we implement explicit sample-rate conversion between operators.

Changing oversampling while a note is active also changes the behavior of sample-delayed feedback. We should either maintain a fixed physical feedback delay or transition between separately initialized engines.

## **31. Anti-aliasing quality modes**

| Mode     | Proposed processing                            |
| -------- | ---------------------------------------------- |
| Vintage  | Optional intentional aliasing and quantization |
| Eco      | Sine-focused synthesis with limited modulation |
| Standard | 2× oversampling                                |
| High     | 4× oversampling                                |
| Ultra    | 8× oversampling                                |
| Render   | 16× oversampling and high-quality decimation   |
| Adaptive | Graph-dependent oversampling                   |

The oversampled signal must be low-pass filtered before downsampling. Simply evaluating more samples and discarding them is insufficient.

# **Part XII — Complete FM voice engine**

## **32. Initial executable graph design**

The following prototype implements a general PM network using the algorithm and execution-plan structures defined earlier.

Other modulation kinds will eventually be handled through typed modulation buses.

```zig
// fm_voice.zig

const std = @import("std");

const Operator =
    @import("operator.zig").Operator;

const graph =
    @import("modulation_graph.zig");

const ExecutionPlan =
    @import("graph_compiler.zig")
        .ExecutionPlan;

pub const FMVoice = struct {
    operators: [graph.MaxOperators]Operator =
        [_]Operator{.{}} ** graph.MaxOperators,

    current: [graph.MaxOperators]f64 =
        @splat(0.0),

    previous: [graph.MaxOperators]f64 =
        @splat(0.0),

    envelopes: [graph.MaxOperators]f64 =
        @splat(1.0),

    pan: [graph.MaxOperators]f64 =
        @splat(0.0),

    note_hz: f64 = 440.0,

    velocity: f64 = 1.0,

    pub fn process(
        self: *FMVoice,
        algorithm: *const graph.Algorithm,
        plan: *const ExecutionPlan,
        dt: f64,
    ) [2]f64 {
        self.current = @splat(0.0);

        for (plan.order[0..plan.count]) |node| {
            var modulation: f64 = 0.0;

            for (
                algorithm.edges[0..algorithm.edge_count]
            ) |edge| {
                if (edge.destination != node)
                    continue;

                // Initial PM-only graph implementation.
                if (edge.kind != .phase)
                    continue;

                const source =
                    if (edge.delayed)
                        self.previous[edge.source]
                    else
                        self.current[edge.source];

                modulation +=
                    source * edge.amount;
            }

            self.operators[node].mode = .phase_mod;

            self.current[node] =
                self.operators[node].process(
                    self.note_hz,
                    modulation,
                    self.envelopes[node],
                    dt,
                );
        }

        var left: f64 = 0.0;
        var right: f64 = 0.0;

        for (0..algorithm.operator_count) |i| {
            const signal =
                self.current[i] *
                algorithm.carrier_gains[i];

            const p = std.math.clamp(
                self.pan[i], -1.0, 1.0,
            );

            const angle =
                (p + 1.0) *
                std.math.pi * 0.25;

            left += signal * @cos(angle);
            right += signal * @sin(angle);
        }

        self.previous = self.current;

        return .{
            left * self.velocity,
            right * self.velocity,
        };
    }
};
```

This is the core of our first general-purpose FM synthesizer prototype.

For efficiency, the graph compiler should replace the repeated edge scanning with contiguous per-operator connection ranges.

## **33. Creating a six-operator electric piano**

```zig
const graph =
    @import("modulation_graph.zig");

pub fn electricPianoAlgorithm()
    !graph.Algorithm
{
    var algorithm = graph.Algorithm{
        .operator_count = 6,
    };

    // First carrier stack.
    try algorithm.connect(.{
        .source = 2,
        .destination = 1,
        .amount = 1.2,
    });

    try algorithm.connect(.{
        .source = 1,
        .destination = 0,
        .amount = 2.4,
    });

    // Second carrier stack.
    try algorithm.connect(.{
        .source = 4,
        .destination = 3,
        .amount = 1.8,
    });

    // Independent attack component.
    try algorithm.connect(.{
        .source = 5,
        .destination = 5,
        .amount = 0.4,
        .delayed = true,
    });

    algorithm.carrier_gains[0] = 0.55;
    algorithm.carrier_gains[3] = 0.30;
    algorithm.carrier_gains[5] = 0.08;

    return algorithm;
}
```

Suggested operator configuration:

| Operator | Ratio | Role                 | Envelope        |
| -------- | ----- | -------------------- | --------------- |
| 1        | 1.0   | Main body            | Medium decay    |
| 2        | 1.0   | Harmonic modulation  | Fast decay      |
| 3        | 7.0   | Metallic attack      | Very fast decay |
| 4        | 1.0   | Secondary body       | Long decay      |
| 5        | 3.0   | Secondary modulation | Medium decay    |
| 6        | 8.0   | Attack transient     | Very fast decay |

This is an original electric-piano starting patch, not a factory DX7 preset.

# **Part XIII — Analog FM hybrid synthesis**

## **34. Integrating our analog circuit collection**

We already have a substantial proposed library of Roland, Korg and Sequential circuit models. FM synthesis can become the excitation source for those filters.

**FM Acid**

Metallic acid bass and evolving resonance.

FM operators

TB-303 ladder

BA662 VCA

**FM Prophet**

Complex digital harmonics with warm subtractive shaping.

6 operators

SSM2040

Analog VCA

**FM MS-20**

Aggressive nonlinear bass and industrial percussion.

4 operators

Korg HPF

Korg LPF

**FM Juno**

Wide evolving digital-analog pads.

8 operators

IR3109

BBD chorus

**FM Formant**

Choirs, vocal textures and robotic speech.

Voiced / noise

PS resonators

MEGA EQ

We should also allow analog filters inside operator modulation paths.

For example:

\\[ y_c= \sin\left( \phi_c+ I F\_{\text{Korg35}}(y_m) \right) \\]

Filtering the modulator changes the spectrum of the carrier without directly filtering the carrier itself.

This is a particularly interesting direction for original synthesis research.

## **35. Filtered modulation operator**

```zig
pub fn FilteredModulator(
    comptime Filter: type,
) type {
    return struct {
        const Self = @This();

        filter: Filter = .{},

        amount: f64 = 1.0,

        pub fn process(
            self: *Self,
            modulation: f64,
            dt: f64,
        ) f64 {
            return self.filter.process(
                modulation,
                dt,
            ) * self.amount;
        }
    };
}
```

Any filter exposing the appropriate scalar interface can become part of the FM graph.

The filter state must be independent for each voice and each modulation connection that uses it.

# **Part XIV — Procedural FM patch generation**

## **36. Intelligent algorithm generator**

This could be one of the defining features of our synthesizer.

Instead of randomly assigning every parameter, generate patches according to musical and spectral constraints.

| Generation category | Constraints                                             |
| ------------------- | ------------------------------------------------------- |
| Bass                | Low carrier ratios, moderate index, controlled feedback |
| Bell                | Inharmonic ratios, independent exponential decays       |
| Electric piano      | Harmonic body, short high-ratio modulation              |
| Brass               | Increasing modulation index during attack               |
| Pad                 | Slow envelopes, detuned carriers, evolving ratios       |
| Kick                | Rapid pitch decay, low-frequency carrier                |
| Snare               | Noise plus inharmonic oscillators                       |
| Hi-hat              | High ratios, cross modulation, short envelopes          |
| Acid                | Dynamic index, analog filter, accent modulation         |
| Drone               | Long feedback loops and slowly changing parameters      |
| Vocal               | Formant envelopes and voiced/unvoiced operators         |
| Metallic            | Irrational ratios and cross-feedback                    |

## **37. Procedural ratio generator**

We can organize ratios into mathematically meaningful families.

```zig
pub const RatioFamily = enum {
    harmonic,
    subharmonic,
    prime,
    fibonacci,
    irrational,
    metallic,
};

pub fn generateRatio(
    family: RatioFamily,
    index: usize,
) f64 {
    const primes = [_]f64{
        2, 3, 5, 7, 11, 13, 17, 19,
    };

    const fibonacci = [_]f64{
        1, 2, 3, 5, 8, 13, 21, 34,
    };

    const irrational = [_]f64{
        1.41421356237,
        1.61803398875,
        1.73205080757,
        2.23606797750,
        3.14159265359,
    };

    const metallic = [_]f64{
        1.0, 1.37, 2.76, 4.07,
        5.43, 6.8, 8.21,
    };

    return switch (family) {
        .harmonic =>
            @floatFromInt(index + 1),

        .subharmonic =>
            1.0 /
            @as(f64, @floatFromInt(index + 1)),

        .prime =>
            primes[index % primes.len],

        .fibonacci =>
            fibonacci[index % fibonacci.len],

        .irrational =>
            irrational[index % irrational.len],

        .metallic =>
            metallic[index % metallic.len],
    };
}
```

The metallic family is an illustrative sound-design collection, not a measured set of physical modal frequencies.

## **38. Procedural patch laboratory**

### **Procedural FM patch generator**

Detroit FM Bass

Mutation amount

15%

| Operator | Ratio | Attack | Decay  |
| -------- | ----- | ------ | ------ |
| OP1      | 1.000 | 5 ms   | 319 ms |
| OP2      | 1.975 | 9 ms   | 154 ms |
| OP3      | 0.493 | 5 ms   | 372 ms |
| OP4      | 0.990 | 19 ms  | 208 ms |

&#x20;Generate variationCopy patch

Deterministic parameter-generation demonstration. Generated patches require auditioning and aliasing checks.

# **Part XV — FM morphing engine**

## **39. Four-corner synthesis morphing**

A patch can contain hundreds of parameters. Instead of switching abruptly between presets, interpolate compatible parameters.

\\[ P(x,y)= (1-x)(1-y)P_A+ x(1-y)P_B+ (1-x)yP_C+ xyP_D \\]

For frequency and time parameters, logarithmic interpolation is often preferable.

\\[ p=\exp\left(\sum_iw_i\ln p_i\right) \\]

```zig
pub fn morphWeights(
    x: f64,
    y: f64,
) [4]f64 {
    const a = @max(0.0, @min(1.0, x));
    const b = @max(0.0, @min(1.0, y));

    return .{
        (1.0 - a) * (1.0 - b),
        a * (1.0 - b),
        (1.0 - a) * b,
        a * b,
    };
}

pub fn morphLinear(
    values: [4]f64,
    weights: [4]f64,
) f64 {
    var output: f64 = 0.0;

    for (values, weights) |v, w|
        output += v * w;

    return output;
}

pub fn morphLogarithmic(
    values: [4]f64,
    weights: [4]f64,
) f64 {
    var output: f64 = 0.0;

    for (values, weights) |v, w|
        output +=
            @log(@max(v, 1e-9)) * w;

    return @exp(output);
}
```

### **Parameter interpolation policies**

| Parameter         | Interpolation                             |
| ----------------- | ----------------------------------------- |
| Operator level    | Linear amplitude or decibel               |
| Frequency ratio   | Logarithmic                               |
| Envelope duration | Logarithmic                               |
| Modulation index  | Linear                                    |
| Filter cutoff     | Logarithmic                               |
| Feedback          | Bounded linear                            |
| Pan               | Equal-power mapping                       |
| Waveform          | Crossfade                                 |
| Algorithm         | Graph transition or dual-engine crossfade |
| Filter topology   | Dual-engine crossfade                     |

Graph morphing must not accidentally introduce instantaneous feedback cycles. Compatible algorithms can use a precompiled union graph; incompatible algorithms should use separate voice engines.

# **Part XVI — Audio-to-FM resynthesis**

## **40. Automatically convert recordings into FM patches**

This is a major opportunity to combine MEGA FM with our stem separation and spectral analysis engines.

```plaintext
Recorded audio
      │
      ▼
Instrument separation
      │
      ▼
Pitch and harmonic analysis
      │
      ▼
Transient / envelope extraction
      │
      ▼
Candidate FM algorithms
      │
      ▼
Parameter optimization
      │
      ▼
Editable FM synthesizer patch
```

The goal is not merely to play back the sample. It is to approximate the sound using an editable synthesis architecture.

## **41. Optimization objective**

Let \\(x\\) represent the original sound and \\(\hat x\_\theta\\) represent a synthesized candidate.

A useful loss combines waveform and spectral similarity:

\\[ \mathcal L(\theta)= \lambda_1 \left\\| |STFT(x)|- |STFT(\hat x\_\theta)| \right\\|\_1 \\]

\\[ + \lambda_2 \left\\| \log(|STFT(x)|+\epsilon)- \log(|STFT(\hat x\_\theta)|+\epsilon) \right\\|\_1 \\]

\\[ + \lambda_3 \left\\|E(x)-E(\hat x\_\theta)\right\\|\_1 + \lambda_4 C(\theta) \\]

Where \\(C(\theta)\\) penalizes unnecessary operator complexity.

Potential optimization algorithms:

| Algorithm              | Application                       |
| ---------------------- | --------------------------------- |
| Grid search            | Initial operator ratio candidates |
| Differential evolution | Continuous parameter fitting      |
| CMA-ES                 | Complex interacting FM parameters |
| Genetic algorithms     | Operator graph evolution          |
| Gradient descent       | Differentiable synthesis          |
| Bayesian optimization  | Expensive patch evaluations       |
| Neural encoder         | Predict initial patch parameters  |

## **42. Native spectral loss function**

```zig
pub fn spectralLoss(
    target: []const f64,
    estimate: []const f64,
) f64 {
    if (target.len == 0 or
        target.len != estimate.len)
    {
        return 1e30;
    }

    var linear: f64 = 0.0;
    var logarithmic: f64 = 0.0;

    for (target, estimate) |a, b| {
        const x = @max(a, 0.0);
        const y = @max(b, 0.0);

        linear += @abs(x - y);

        logarithmic += @abs(
            @log(x + 1e-8) -
            @log(y + 1e-8),
        );
    }

    const count: f64 =
        @floatFromInt(target.len);

    return (
        linear + 0.25 * logarithmic
    ) / count;
}
```

A complete fitting engine would evaluate several FFT resolutions, pitch regions and envelope stages.

The optimization should run offline or on background workers, never in the real-time audio callback.

# **Part XVII — FM drum synthesis**

## **43. FM percussion engine**

FM is exceptionally powerful for electronic percussion because modulation indices and oscillator frequencies can evolve rapidly.

### **Kick drum**

\\[ f(t)=f\_{\text{end}}+ (f\_{\text{start}}-f\_{\text{end}}) e^{-t/\tau_p} \\]

\\[ A(t)=e^{-t/\tau_a} \\]

\\[ y(t)=A(t) \sin\left( \phi(t)+I(t)\sin(r\phi(t)) \right) \\]

### `fm_kick.zig`

```zig
const std = @import("std");

pub const FMKick = struct {
    phase: f64 = 0.0,
    mod_phase: f64 = 0.0,

    time: f64 = 0.0,

    active: bool = false,

    start_hz: f64 = 180.0,
    end_hz: f64 = 48.0,

    pitch_decay: f64 = 0.025,
    amplitude_decay: f64 = 0.25,

    mod_ratio: f64 = 2.0,
    mod_index: f64 = 1.5,
    mod_decay: f64 = 0.012,

    pub fn trigger(self: *FMKick) void {
        self.phase = 0.0;
        self.mod_phase = 0.0;
        self.time = 0.0;
        self.active = true;
    }

    pub fn process(
        self: *FMKick,
        dt: f64,
    ) f64 {
        if (!self.active)
            return 0.0;

        const frequency =
            self.end_hz +
            (self.start_hz - self.end_hz) *
            @exp(
                -self.time /
                @max(self.pitch_decay, 1e-6),
            );

        const amplitude =
            @exp(
                -self.time /
                @max(self.amplitude_decay, 1e-6),
            );

        const index =
            self.mod_index *
            @exp(
                -self.time /
                @max(self.mod_decay, 1e-6),
            );

        self.phase += frequency * dt;
        self.phase -= @floor(self.phase);

        self.mod_phase +=
            frequency * self.mod_ratio * dt;

        self.mod_phase -=
            @floor(self.mod_phase);

        const tau = 2.0 * std.math.pi;

        const output =
            amplitude *
            @sin(
                tau * self.phase +
                index *
                @sin(tau * self.mod_phase),
            );

        self.time += dt;

        if (amplitude < 1e-6)
            self.active = false;

        return output;
    }
};
```

## **44. FM kick waveform laboratory**

### **FM kick drum designer**

Start frequency

180 Hz

Fundamental

48 Hz

Pitch decay

25 ms

Amplitude decay

250 ms

Attack modulation

1.50

## **45. Complete FM drum machine collection**

| Instrument      | Proposed synthesis                        |
| --------------- | ----------------------------------------- |
| Kick            | Pitch-swept FM carrier                    |
| Sub kick        | Sine plus low-index modulation            |
| Industrial kick | FM plus transistor saturation             |
| Snare           | Inharmonic oscillators and filtered noise |
| Clap            | Multiple staggered noise envelopes        |
| Hi-hat          | High-ratio metallic FM                    |
| Ride            | Multiple long-decay inharmonic operators  |
| Cowbell         | Two-frequency metallic oscillator         |
| Tom             | Pitch-swept modal/FM synthesis            |
| Rimshot         | Short high-frequency resonators           |
| Shaker          | Modulated filtered noise                  |
| Laser           | Extreme pitch and modulation-index sweeps |
| Metallic impact | Cross-feedback operator network           |

These can be exported as independent drum modules for our groovebox.

# **Part XVIII — Performance sequencer integration**

## **46. Operator parameter locks**

Taking inspiration from Elektron's performance workflow, every sequencer step should be capable of modifying individual FM parameters.

```zig
pub const ParameterLock = struct {
    operator: u8,

    parameter: Parameter,

    value: f32,

    pub const Parameter = enum {
        ratio,
        level,
        feedback,
        modulation_index,
        attack,
        decay,
        release,
        waveform,
        pan,
        phase_offset,
        formant_frequency,
        fold_amount,
    };
};

pub const FMStep = struct {
    note: u8 = 60,

    velocity: f32 = 1.0,
    probability: f32 = 1.0,

    gate: f32 = 0.8,

    ratchets: u8 = 1,

    locks: [32]ParameterLock = undefined,
    lock_count: u8 = 0,
};
```

This can connect directly to our algorithmic MIDI composition engine.

A single repeating bass note could evolve into an entirely different FM sound on every step without loading another preset.

## **47. Audio-rate and musical modulation sources**

| Source             | Typical destination            |
| ------------------ | ------------------------------ |
| LFO                | Operator ratio, index, pan     |
| Envelope           | Operator amplitude or feedback |
| Step sequencer     | Algorithm parameters           |
| Euclidean rhythm   | Operator gates                 |
| Random walk        | Detuning and spectral drift    |
| Sample-and-hold    | Ratios and waveform selection  |
| Velocity           | Modulation index               |
| MPE pressure       | Feedback and formant movement  |
| MPE timbre         | Spectral tilt                  |
| Audio input        | FM or ring modulation          |
| Stem envelope      | Rhythmic operator modulation   |
| MEGA EQ analyzer   | Frequency-dependent modulation |
| Chaotic oscillator | Evolving complex textures      |

# **Part XIX — Experimental chaotic synthesis**

## **48. Lorenz attractor modulation**

Chaotic differential equations can produce continuously evolving, deterministic modulation signals.

The Lorenz system is:

\\[ \dot x=\sigma(y-x) \\]

\\[ \dot y=x(\rho-z)-y \\]

\\[ \dot z=xy-\beta z \\]

Typical parameters are:

\\[ \sigma=10,\quad \rho=28,\quad \beta=\frac83 \\]

Projected Lorenz attractor generated from numerical integration.

### `lorenz.zig`

```zig
pub const Lorenz = struct {
    const Vec = @Vector(3, f64);

    state: Vec = .{ 0.1, 0.0, 0.0 },

    sigma: f64 = 10.0,
    rho: f64 = 28.0,
    beta: f64 = 8.0 / 3.0,

    speed: f64 = 1.0,

    fn derivative(
        self: *const Lorenz,
        s: Vec,
    ) Vec {
        return .{
            self.sigma * (s[1] - s[0]),

            s[0] * (self.rho - s[2]) -
                s[1],

            s[0] * s[1] -
                self.beta * s[2],
        };
    }

    pub fn process(
        self: *Lorenz,
        dt: f64,
    ) Vec {
        const h: Vec =
            @splat(@min(dt * self.speed, 0.005));

        const half: Vec = @splat(0.5);
        const two: Vec = @splat(2.0);
        const sixth: Vec = @splat(1.0 / 6.0);

        const s = self.state;

        const k1 = self.derivative(s);

        const k2 = self.derivative(
            s + h * half * k1,
        );

        const k3 = self.derivative(
            s + h * half * k2,
        );

        const k4 = self.derivative(
            s + h * k3,
        );

        self.state += h * sixth *
            (k1 + two * k2 + two * k3 + k4);

        return .{
            self.state[0] / 20.0,
            self.state[1] / 30.0,
            (self.state[2] - 25.0) / 25.0,
        };
    }
};
```

The integration step is deliberately bounded for this prototype. A production version should subdivide large time steps instead of silently slowing the simulation.

We can assign the three outputs to modulation index, oscillator detuning and feedback, creating evolving textures that do not simply repeat like conventional LFOs.

# **Part XX — High-performance Zig implementation**

## **49. SIMD operator banks**

For polyphonic FM, the most important optimization is processing the same operator across multiple independent voices.

```zig
const std = @import("std");

pub fn SIMDOperator(
    comptime Lanes: usize,
) type {
    return struct {
        const Self = @This();
        const Vec = @Vector(Lanes, f64);

        phase: Vec = @splat(0.0),
        frequency: Vec = @splat(440.0),
        amplitude: Vec = @splat(1.0),

        pub fn process(
            self: *Self,
            modulation: Vec,
            dt: f64,
        ) Vec {
            const h: Vec = @splat(dt);

            const tau: Vec =
                @splat(2.0 * std.math.pi);

            self.phase += self.frequency * h;
            self.phase -= @floor(self.phase);

            return @sin(
                tau * self.phase +
                modulation,
            ) * self.amplitude;
        }
    };
}
```

Whether vectorized sine operations produce efficient machine code depends on the target architecture and compiler backend.

We should benchmark polynomial approximations, lookup tables and native trigonometric operations.

## **50. Fast sine approximation**

A fifth-order Taylor approximation can be used after reducing the input to a limited interval.

\\[ \sin(x)\approx x-\frac{x^3}{6}+\frac{x^5}{120} \\]

A higher-quality polynomial is appropriate for production FM, particularly when operators are nested deeply.

```zig
const std = @import("std");

pub inline fn fastSine(
    radians: f64,
) f64 {
    const pi: f64 = std.math.pi;
    const tau: f64 = 2.0 * pi;

    var x =
        radians -
        tau * @floor(
            (radians + pi) / tau,
        );

    if (x > pi * 0.5)
        x = pi - x
    else if (x < -pi * 0.5)
        x = -pi - x;

    const x2 = x * x;

    return x * (
        1.0 + x2 * (
            -1.0 / 6.0 + x2 * (
                1.0 / 120.0 + x2 * (
                    -1.0 / 5040.0 +
                    x2 / 362880.0
                )
            )
        )
    );
}
```

This is a ninth-order approximation with range reduction. It should be benchmarked for both error and performance against `@sin`.

## **51. Voice processing budget**

### **FM computational workload estimator**

Active voices

32

Operators per voice

8

Oversampling

1×2×4×8×16×

Sample rate

44.1k48k96k

# **49.15 million**

Operator evaluations per second

Active operator instances

**256**

Internal sample rate

**192 kHz**

Excludes envelope processing, graph routing, filtering, resampling and effects. This is a workload estimate, not a CPU benchmark.

At 32 voices, eight operators, 4× oversampling and 48 kHz, we are already evaluating approximately 49 million operators per second.

This is why graph compilation, SIMD, dead-operator elimination and efficient waveform evaluation matter.

## **52. Real-time engineering requirements**

| Technique                   | Purpose                                       |
| --------------------------- | --------------------------------------------- |
| Structure of arrays         | SIMD-friendly voice processing                |
| Compiled algorithms         | Remove graph traversal overhead               |
| Packed connections          | Reduce memory traffic                         |
| Precomputed coefficients    | Avoid unnecessary transcendental functions    |
| Voice culling               | Skip silent voices                            |
| Operator culling            | Skip disconnected operators                   |
| Shared immutable wavetables | Reduce memory                                 |
| Fixed-size voice pools      | No real-time allocations                      |
| Parameter smoothing         | Click-free automation                         |
| Worker-thread compilation   | Safe graph updates                            |
| Adaptive voice budget       | Avoid audio dropouts                          |
| Offline rendering mode      | Maximum quality without real-time constraints |

GPU acceleration may be useful for offline resynthesis and very large additive banks. For ordinary real-time FM, CPU SIMD is the better initial target because of its low scheduling overhead and feedback dependencies.

# **Part XXI — Vintage digital hardware emulation**

## **53. Optional DX-style digital character**

A modern FM engine should offer pristine synthesis and optional vintage digital behavior.

Potential character parameters include:

| Parameter             | Effect                         |
| --------------------- | ------------------------------ |
| Phase resolution      | Quantized phase accumulation   |
| Sine-table resolution | Waveform lookup artifacts      |
| Amplitude resolution  | Quantized operator levels      |
| Envelope resolution   | Stepped envelope changes       |
| DAC resolution        | Output quantization            |
| Internal sample rate  | Vintage spectral character     |
| Output filtering      | Reconstruction filter response |
| Feedback resolution   | Quantized feedback             |
| Noise floor           | Low-level hardware noise       |

```zig
pub fn quantize(
    input: f64,
    bits: u8,
) f64 {
    const b = @max(
        @as(u8, 2),
        @min(@as(u8, 24), bits),
    );

    const levels =
        @exp2(
            @as(f64, @floatFromInt(b - 1)),
        );

    return @round(input * levels) / levels;
}

pub fn quantizePhase(
    phase: f64,
    bits: u8,
) f64 {
    const levels = @exp2(
        @as(f64, @floatFromInt(
            @min(bits, 24),
        )),
    );

    const p = phase - @floor(phase);

    return @floor(p * levels) / levels;
}
```

These are generic digital-character controls. Authentic DX7 emulation would require reproducing its specific fixed-point arithmetic, logarithmic waveform representation, envelope rates, feedback scaling and hardware timing.

# **Part XXII — Factory sound design collection**

## **54. Electronic music patch library**

| Patch               | Synthesis architecture                              |
| ------------------- | --------------------------------------------------- |
| Detroit FM Bass     | Four operators, harmonic ratios, fast index decay   |
| Underground Electro | Six operators, cross modulation, mono sub           |
| FM Acid             | Dual carriers through TB-303 filter                 |
| Digital 101         | Sine modulation with SH-101-style subtractive chain |
| Warehouse Stab      | Multiple carriers with short envelopes              |
| Dub Chord Machine   | FM chord bank, analog filter and BBD delay          |
| Metallic 909        | Inharmonic ratios and feedback                      |
| Industrial Kick     | Pitch-swept FM with saturation                      |
| Cybernetic Snare    | Noise and high-ratio FM                             |
| Glass Bell          | Inharmonic serial stacks                            |
| Electric Keys       | Six-operator dual-stack architecture                |
| Analog DX Pad       | FM through SSM2040 and chorus                       |
| Spectral Strings    | Additive operators and slow modulation              |
| Alien Choir         | Voiced/unvoiced formant synthesis                   |
| Robot Voice         | Formant morphing and ring modulation                |
| Cosmic Drone        | Chaotic cross-feedback                              |
| Crystal Arpeggio    | Bright high-ratio modulation                        |
| Subharmonic Organ   | Fractional ratios and additive carriers             |
| Vector FM           | Four-corner algorithm morphing                      |
| Harmonic Rain       | Procedural operator envelopes                       |

# **Part XXIII — Master repository architecture**

## **55. Native Zig source organization**

```plaintext
packages/
└── mega-fm/
    ├── src/
    │   ├── core/
    │   │   ├── operator.zig
    │   │   ├── fm_voice.zig
    │   │   ├── modulation_graph.zig
    │   │   ├── graph_compiler.zig
    │   │   ├── execution_plan.zig
    │   │   └── parameter_bus.zig
    │   │
    │   ├── oscillators/
    │   │   ├── sine.zig
    │   │   ├── additive.zig
    │   │   ├── wavetable.zig
    │   │   ├── analog.zig
    │   │   ├── sample.zig
    │   │   └── noise.zig
    │   │
    │   ├── synthesis/
    │   │   ├── phase_modulation.zig
    │   │   ├── linear_fm.zig
    │   │   ├── exponential_fm.zig
    │   │   ├── through_zero.zig
    │   │   ├── phase_distortion.zig
    │   │   ├── wavefold.zig
    │   │   ├── ring_mod.zig
    │   │   ├── feedback.zig
    │   │   └── formant.zig
    │   │
    │   ├── envelopes/
    │   │   ├── dx_rate_level.zig
    │   │   ├── multistage.zig
    │   │   ├── looping.zig
    │   │   └── key_scaling.zig
    │   │
    │   ├── modulation/
    │   │   ├── lfo.zig
    │   │   ├── random_walk.zig
    │   │   ├── lorenz.zig
    │   │   ├── parameter_locks.zig
    │   │   └── morphing.zig
    │   │
    │   ├── algorithms/
    │   │   ├── classic.zig
    │   │   ├── custom.zig
    │   │   ├── procedural.zig
    │   │   └── validation.zig
    │   │
    │   ├── hybrid/
    │   │   ├── analog_filters.zig
    │   │   ├── resonator_operator.zig
    │   │   ├── filtered_modulation.zig
    │   │   └── stem_modulation.zig
    │   │
    │   ├── percussion/
    │   │   ├── kick.zig
    │   │   ├── snare.zig
    │   │   ├── hihat.zig
    │   │   ├── metallic.zig
    │   │   └── modal.zig
    │   │
    │   ├── resynthesis/
    │   │   ├── spectral_loss.zig
    │   │   ├── harmonic_analysis.zig
    │   │   ├── ratio_estimation.zig
    │   │   ├── optimizer.zig
    │   │   └── patch_fitting.zig
    │   │
    │   ├── performance/
    │   │   ├── simd_operator.zig
    │   │   ├── voice_bank.zig
    │   │   ├── oversampling.zig
    │   │   └── decimator.zig
    │   │
    │   ├── vintage/
    │   │   ├── quantization.zig
    │   │   ├── fixed_point.zig
    │   │   └── dac.zig
    │   │
    │   └── integration/
    │       ├── native_device.zig
    │       ├── clap.zig
    │       └── midi.zig
    │
    ├── presets/
    ├── tests/
    └── benchmarks/
```

The existing analog, FFT, MIDI, convolution, oversampling and MEGA EQ packages should remain shared dependencies.

# **Part XXIV — Numerical validation**

## **56. Fundamental DSP tests**

### **Sine approximation accuracy**

```zig
const std = @import("std");

test "fast sine approximation" {
    for (0..10000) |i| {
        const x =
            @as(f64, @floatFromInt(i)) /
            10000.0 *
            2.0 * std.math.pi;

        try std.testing.expectApproxEqAbs(
            @sin(x),
            fastSine(x),
            0.00001,
        );
    }
}
```

### **Bessel energy conservation**

For ideal sinusoidal PM:

\\[ J_0(I)^2+ 2\sum\_{n=1}^{\infty}J_n(I)^2=1 \\]

```zig
test "Bessel coefficient energy" {
    const index: f64 = 3.0;

    const j0 = besselJ(0, index);

    var energy = j0 * j0;

    for (1..32) |n| {
        const j = besselJ(
            @intCast(n),
            index,
        );

        energy += 2.0 * j * j;
    }

    try std.testing.expectApproxEqAbs(
        @as(f64, 1.0),
        energy,
        1e-10,
    );
}
```

### **Graph cycle detection**

```zig
test "reject instantaneous graph cycle" {
    const graph =
        @import("modulation_graph.zig");

    const compiler =
        @import("graph_compiler.zig");

    var algorithm = graph.Algorithm{
        .operator_count = 2,
    };

    try algorithm.connect(.{
        .source = 0,
        .destination = 1,
        .amount = 1.0,
    });

    try algorithm.connect(.{
        .source = 1,
        .destination = 0,
        .amount = 1.0,
    });

    try std.testing.expectError(
        error.InstantaneousCycle,
        compiler.compile(&algorithm),
    );
}
```

### **Professional acceptance criteria**

| Test              | Proposed target                                     |
| ----------------- | --------------------------------------------------- |
| Oscillator tuning | Within 0.1 cent for unmodulated digital oscillators |
| PM sidebands      | Agreement with theoretical Bessel coefficients      |
| Graph execution   | Deterministic dependency order                      |
| Feedback          | Bounded output and finite states                    |
| Anti-aliasing     | Measured alias energy across pitch/index sweeps     |
| Envelope timing   | Within one internal sample                          |
| Voice allocation  | No stuck notes                                      |
| Automation        | Smooth parameter transitions                        |
| Patch morphing    | No discontinuities or invalid cycles                |
| Real-time memory  | Zero audio-thread allocations                       |
| CPU performance   | No deadline misses in reference workloads           |
| Offline rendering | Deterministic for fixed seed and configuration      |

# **Part XXV — Development roadmap**

## **57. Master implementation tracker**

### **MEGA FM development tracker**

0/42

**FM foundation**

Sine oscillator

Phase modulation

Linear and exponential FM

Through-zero FM

Operator frequency control

16-operator graph

Graph compiler

Feedback processing

**Advanced synthesis**

Additive operators

Wavetable operators

Phase distortion

Wavefolding

Ring modulation

Formant synthesis

Noise operators

Analog filter operators

**Musical control**

DX rate/level envelopes

Multistage envelopes

Key scaling

MPE expression

Operator parameter locks

Algorithm morphing

Procedural patch generator

**Hybrid instruments**

Roland filter integration

Korg filter integration

Sequential filter integration

FM percussion bank

Chaotic modulation

Stem-driven modulation

**Intelligent synthesis**

Spectral analysis

Bessel sideband prediction

Audio-to-FM fitting

Genetic algorithm generation

Neural patch prediction

**Production**

SIMD voice processing

Oversampling and decimation

Voice allocation

Vintage digital modes

CLAP integration

Native DAW device

Numerical tests

Performance benchmarks

&#x20;Copy development checklist

## **58. Implementation priorities**

| Phase | Deliverable                         | Estimated developer effort |
| ----- | ----------------------------------- | -------------------------- |
| 1     | Core oscillator and PM graph        | 1–3 weeks                  |
| 2     | Envelopes and polyphonic voice bank | 2–3 weeks                  |
| 3     | Anti-aliasing and feedback          | 2–4 weeks                  |
| 4     | Alternative operator modes          | 3–5 weeks                  |
| 5     | Analog filter integration           | 2–4 weeks                  |
| 6     | Formant and additive synthesis      | 3–6 weeks                  |
| 7     | Procedural patch generation         | 2–4 weeks                  |
| 8     | Morphing and parameter locks        | 3–5 weeks                  |
| 9     | FM percussion collection            | 2–4 weeks                  |
| 10    | SIMD and embedded optimization      | 3–6 weeks                  |
| 11    | Audio-to-FM resynthesis             | 6–16 weeks                 |
| 12    | Neural patch generation             | Research-dependent         |

# **Part XXVI — Engineering reference library**

| Reference                                                                                                                                         | Research direction                      |
| ------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------- |
| [John Chowning — The Synthesis of Complex Audio Spectra by Means of Frequency Modulation](https://doi.org/10.2307/3680843?utm_source=chatgpt.com) | Fundamental FM synthesis mathematics    |
| [Dexed](https://github.com/asb2m10/dexed?utm_source=chatgpt.com)                                                                                  | Open-source DX-style implementation     |
| [Yamaha Synth](https://yamahasynth.com/?utm_source=chatgpt.com)                                                                                   | FM-X and Yamaha synthesis architecture  |
| [Korg opsix](https://www.korg.com/us/products/synthesizers/opsix/?utm_source=chatgpt.com)                                                         | Alternative operator architectures      |
| [Elektron](https://www.elektron.se/?utm_source=chatgpt.com)                                                                                       | FM performance and parameter sequencing |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com)                                             | Oscillators and physical modeling       |
| [Spectral Audio Signal Processing](https://www.dsprelated.com/freebooks/sasp/?utm_source=chatgpt.com)                                             | Spectral analysis and resynthesis       |
| [NIST Digital Library of Mathematical Functions](https://dlmf.nist.gov/10?utm_source=chatgpt.com)                                                 | Bessel functions                        |
| [CLAP SDK](https://github.com/free-audio/clap?utm_source=chatgpt.com)                                                                             | Plugin integration                      |
| [Zig Language Reference](https://ziglang.org/documentation/master/?utm_source=chatgpt.com)                                                        | Native systems implementation           |

These are starting references for further engineering study; their latest revisions were not independently checked in this response.

# **Final product vision**

I would organize MEGA FM into eight synthesis workspaces sharing one native engine.

**FM Classic**

Six-operator and eight-operator traditional synthesis.

**FM Matrix**

Sixteen operators with freely programmable modulation.

**FM Analog**

Digital operators combined with nonlinear analog circuits.

**FM Spectral**

Additive, wavetable and harmonic waveform synthesis.

**FM Formant**

Vocal, choir and voiced/unvoiced synthesis.

**FM Percussion**

Electronic drums and metallic physical textures.

**FM Chaos**

Feedback networks and chaotic modulation.

**FM Resynthesis**

Convert recorded instruments into editable FM patches.

The most exciting direction is not simply making a more powerful DX7. It is building an instrument where **FM, analog circuit modeling, additive synthesis, phase distortion, physical modeling, spectral processing and procedural composition all become parts of the same programmable synthesis graph.**

Combined with MEGA EQ, our stem separation engine and our analog instrument library, this could become one of the flagship native instruments in our Zig DAW.

**Implementation status:** The code above consists of uncompiled inline engineering prototypes. The initial voice engine implements PM routing; the other modulation types require typed routing integration. Full oversampling, decimation, polyphonic allocation, envelope integration, graph optimization and audio-to-FM fitting remain to be completed. The 16-operator architecture, 128-voice ceiling and quality modes are proposed design targets, not measured capabilities.