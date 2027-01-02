# **MEGA Wave — Advanced Wavetable & Hybrid Digital Synthesis in Native Zig**

Now that we have established the Studio Lab architecture, we should approach wavetable synthesis differently from conventional synthesizer development.

Rather than simply cloning Serum or Vital, we should build a **programmable waveform mathematics engine** that exposes every stage of digital oscillator construction as a reusable Studio Lab primitive.

Users should be able to design waveforms mathematically, draw them manually, import audio, manipulate individual harmonics, construct three-dimensional wavetable surfaces and combine these oscillators with our physically modeled analog filters, FM operators and granular engines.

The finished synthesizer becomes both a professional instrument and a native digital synthesis development platform.

# **Part I — Commercial synthesizer research**

## **1. Master research targets**

| Synthesizer                 | Engineering concepts to adopt                                                |
| --------------------------- | ---------------------------------------------------------------------------- |
| Xfer Serum / Serum 2        | Wavetable editing, spectral processing, oscillator warping, hybrid synthesis |
| Vital                       | Spectral warping, visual modulation, custom wavetables                       |
| Native Instruments Massive  | Wavetable scanning, oscillator routing, modulation                           |
| Massive X                   | Flexible oscillator transformations and routing                              |
| Arturia Pigments            | Wavetable, granular, harmonic and analog integration                         |
| Kilohearts Phase Plant      | Modular generators and audio-rate modulation                                 |
| u-he Zebra                  | Procedural waveforms and modular synthesis                                   |
| u-he Hive 2                 | Efficient wavetable synthesis and modulation                                 |
| Waldorf Nave                | Wavetable construction and speech-derived tables                             |
| Waldorf Quantum / Iridium   | Hybrid wavetable, particle and resonator synthesis                           |
| Waldorf Microwave           | Vintage wavetable architecture                                               |
| PPG Wave                    | Early digital wavetable synthesis with analog filtering                      |
| Dune 3                      | Differential unison and layered oscillators                                  |
| Synapse Audio The Legend HZ | Hybrid analog synthesis and modulation                                       |
| Reveal Sound Spire          | Complex digital oscillators and unison                                       |
| Ableton Wavetable           | Accessible waveform transformations                                          |
| Ableton Operator            | Additive waveform construction and FM                                        |
| Image-Line Harmor           | Additive resynthesis and spectral manipulation                               |
| Native Instruments Razor    | Additive spectral synthesis                                                  |
| UVI Falcon                  | Programmable hybrid synthesis                                                |
| Tone2 Icarus                | Wavetable morphing and resynthesis                                           |
| SynthMaster                 | Modular synthesis and multiple oscillator architectures                      |
| Dawesome MYTH               | Audio-derived synthesis and modular transformation                           |
| Dawesome KULT               | Nonlinear and chaotic oscillator research                                    |
| Dawesome Novum              | Spectral decomposition and granular layers                                   |
| Korg modwave                | Wavetable modulation and motion sequencing                                   |
| ASM Hydrasynth              | Wavetable scanning and oscillator mutators                                   |
| Modal Argon8                | Wavetable modifiers and digital synthesis                                    |
| Sequential Prophet VS       | Vector synthesis                                                             |
| Casio CZ series             | Phase distortion synthesis                                                   |
| Yamaha SY22 / TG33          | Vector synthesis and hybrid sound sources                                    |
| Ensoniq ESQ-1 / SQ-80       | Digital waveforms with analog filtering                                      |

These are established engineering references, not a verified current sales ranking or an exhaustive audit of their latest versions.

## **2. Native product family**

| Native module      | Primary function                                |
| ------------------ | ----------------------------------------------- |
| MEGA Wave          | Flagship hybrid wavetable synthesizer           |
| MEGA WaveTable     | Band-limited wavetable oscillator               |
| MEGA WaveForge     | Mathematical waveform construction              |
| MEGA WaveDraw      | Manual waveform editing                         |
| MEGA WaveWarp      | Phase and amplitude transformations             |
| MEGA WaveMorph     | Multidimensional wavetable interpolation        |
| MEGA WaveSpectral  | Harmonic-domain oscillator processing           |
| MEGA WaveAdditive  | Additive harmonic synthesis                     |
| MEGA WaveVector    | Multisource vector synthesis                    |
| MEGA WaveUnison    | Differential unison engine                      |
| MEGA WavePD        | Phase distortion synthesis                      |
| MEGA WaveSync      | Hard-sync oscillator architecture               |
| MEGA WaveChaos     | Nonlinear dynamical oscillators                 |
| MEGA WaveResynth   | Audio-to-wavetable conversion                   |
| MEGA WaveTerrain   | Mathematical surface synthesis                  |
| MEGA WaveVintage   | Early digital oscillator emulation              |
| MEGA WaveParticles | Granular and wavetable hybrid                   |
| MEGA WaveFormant   | Vocal and resonant spectral synthesis           |
| MEGA WaveGenetics  | Procedural waveform evolution                   |
| MEGA WaveLab       | Programmable oscillator development environment |

All twenty modules should share the same waveform representation, spectral processing, modulation and oscillator infrastructure.

# **Part II — Core wavetable mathematics**

## **3. Wavetable synthesis fundamentals**

A wavetable stores one or more periodic waveforms.

A phase accumulator determines where the oscillator reads from the waveform.

\\[ \phi[n+1]= \operatorname{fract} \left(\phi[n]+\frac{f[n]}{f_s}\right) \\]

The oscillator output is:

\\[ y[n]=W(\phi[n]) \\]

For a wavetable containing multiple frames:

\\[ y[n]=W(\phi[n],m[n]) \\]

Where \\(m\\) is the wavetable morph position.

Conceptual wavetable surface transitioning from a sine wave to a sawtooth. The highlighted frame represents an intermediate oscillator shape.

Unlike a conventional sampler, a wavetable oscillator repeatedly traverses a periodic waveform while independently moving through the table's timbral dimension.

## **4. Proposed oscillator quality specifications**

| Parameter                      | Development target                            |
| ------------------------------ | --------------------------------------------- |
| Frame resolution               | 256–8,192 samples                             |
| Frames per table               | 1–256                                         |
| Harmonic resolution            | Up to 4,095 harmonics at 8,192 samples        |
| Phase precision                | f64 or fixed-point u64                        |
| Sample storage                 | f32                                           |
| Internal spectral calculations | f64 where beneficial                          |
| Interpolation                  | Linear, cubic, sinc                           |
| Band-limiting                  | Harmonic mipmaps                              |
| Oversampling                   | 1×, 2×, 4×, 8×, 16×                           |
| Unison                         | 1–32 voices per oscillator                    |
| Oscillators                    | Configurable modular graph                    |
| Modulation                     | Audio-rate and control-rate                   |
| Morphing                       | Linear, spectral, vector and multidimensional |

These are proposed capabilities rather than measured performance limits.

# **Part III — Native waveform mathematics library**

## **5. Fundamental waveform functions**

Every waveform should be available independently of the wavetable engine. This allows Studio Lab users to construct their own oscillators directly from mathematical expressions.

| Waveform       | Mathematical representation            |
| -------------- | -------------------------------------- |
| Sine           | \\(\sin(2\pi p)\\)                     |
| Cosine         | \\(\cos(2\pi p)\\)                     |
| Sawtooth       | \\(2p-1\\)                             |
| Reverse saw    | \\(1-2p\\)                             |
| Triangle       | \\(1-4\|p-0.5\|\\)                     |
| Square         | \\(\operatorname{sgn}(\sin(2\pi p))\\) |
| Pulse          | Comparator with variable threshold     |
| Rectified sine | \\(\|\sin(2\pi p)\|\\)                 |
| Cubic sine     | \\(\sin^3(2\pi p)\\)                   |
| Exponential    | \\(2p^\alpha-1\\)                      |
| Gaussian       | \\(e^{-\alpha(p-0.5)^2}\\)             |
| Chebyshev      | \\(T_n(\cos(2\pi p))\\)                |

## **6. Native Zig waveform library**

### `waveforms.zig`

```zig
const std = @import("std");

pub const Waveform = enum {
    sine,
    cosine,
    saw,
    reverse_saw,
    triangle,
    square,
    pulse,
    rectified,
    cubic_sine,
    exponential,
    gaussian,
};

pub inline fn wrap(phase: f64) f64 {
    return phase - @floor(phase);
}

pub fn evaluate(
    waveform: Waveform,
    phase: f64,
    shape: f64,
) f64 {
    const p = wrap(phase);
    const s = @sin(2.0 * std.math.pi * p);

    return switch (waveform) {
        .sine => s,

        .cosine =>
            @cos(2.0 * std.math.pi * p),

        .saw => 2.0 * p - 1.0,

        .reverse_saw => 1.0 - 2.0 * p,

        .triangle =>
            1.0 - 4.0 * @abs(p - 0.5),

        .square =>
            if (p < 0.5) 1.0 else -1.0,

        .pulse =>
            if (p < std.math.clamp(
                shape, 0.01, 0.99,
            )) 1.0 else -1.0,

        .rectified => 2.0 * @abs(s) - 1.0,

        .cubic_sine => s * s * s,

        .exponential =>
            2.0 * std.math.pow(
                f64,
                p,
                @max(shape, 0.01),
            ) - 1.0,

        .gaussian => blk: {
            const x = p - 0.5;

            break :blk 2.0 *
                @exp(-@max(shape, 0.01) * x * x)
                - 1.0;
        },
    };
}
```

These are raw waveform functions. Discontinuous waveforms require band-limiting before they can be used as professional audio oscillators.

## **7. Waveform laboratory**

### **MEGA WaveForge — oscillator mathematics**

saw

Shape

0.50

Harmonic limit

16

Fourier harmonic reconstruction

Export waveform parametersMathematical waveform and harmonic visualization, not live audio playback.

# **Part IV — Additive waveform construction**

## **8. Fourier synthesis**

Any sufficiently well-behaved periodic waveform can be represented as a sum of harmonically related sinusoids.

\\[ W(p)=a_0+ \sum\_{h=1}^{H} A_h\sin(2\pi hp+\theta_h) \\]

This representation gives us direct control over harmonic amplitude and phase.

### **Classic harmonic distributions**

| Waveform       | Harmonic amplitudes            |
| -------------- | ------------------------------ |
| Sine           | Fundamental only               |
| Sawtooth       | \\(1/h\\), all harmonics       |
| Square         | \\(1/h\\), odd harmonics       |
| Triangle       | \\(1/h^2\\), odd harmonics     |
| Bright digital | \\(1/\sqrt h\\)                |
| Impulse-like   | Approximately equal amplitudes |
| Organ          | Selected harmonic drawbars     |
| Formant        | Gaussian harmonic clusters     |
| Hollow         | Suppressed even harmonics      |
| Metallic       | Irregular harmonic amplitudes  |

## **9. Native additive generator**

### `additive.zig`

```zig
const std = @import("std");

pub const Harmonic = struct {
    amplitude: f64 = 0.0,
    phase: f64 = 0.0,
};

pub fn evaluate(
    harmonics: []const Harmonic,
    phase: f64,
    harmonic_limit: usize,
) f64 {
    var result: f64 = 0.0;

    const count = @min(
        harmonics.len,
        harmonic_limit,
    );

    for (harmonics[0..count], 1..) |h, i| {
        const number: f64 =
            @floatFromInt(i);

        result += h.amplitude *
            @sin(
                2.0 * std.math.pi *
                number * phase + h.phase,
            );
    }

    return result;
}
```

For ordinary wavetable oscillators, use this function during table generation rather than evaluating hundreds of sine functions every audio sample.

## **10. Procedural harmonic spectrum generator**

```zig
const std = @import("std");

pub const SpectrumShape = struct {
    rolloff: f64 = 1.0,

    odd_gain: f64 = 1.0,
    even_gain: f64 = 1.0,

    formant_center: f64 = 8.0,
    formant_width: f64 = 3.0,
    formant_amount: f64 = 0.0,

    pub fn amplitude(
        self: SpectrumShape,
        harmonic: usize,
    ) f64 {
        if (harmonic == 0)
            return 0.0;

        const h: f64 =
            @floatFromInt(harmonic);

        const base =
            1.0 / std.math.pow(
                f64, h, self.rolloff,
            );

        const parity =
            if (harmonic % 2 == 0)
                self.even_gain
            else
                self.odd_gain;

        const distance =
            (h - self.formant_center) /
            @max(self.formant_width, 0.01);

        const formant =
            @exp(-0.5 * distance * distance);

        return base * parity *
            (1.0 + self.formant_amount * formant);
    }
};
```

This could generate thousands of original oscillator families without requiring prerecorded wavetable assets.

# **Part V — Professional anti-aliasing**

## **11. The biggest wavetable engineering challenge**

A waveform containing harmonics above Nyquist will generate aliasing.

For oscillator frequency \\(f_0\\):

\\[ H\_{\max}= \left\lfloor \frac{f_s}{2f_0} \right\rfloor \\]

At a sample rate of 48 kHz:

| Fundamental | Maximum theoretical harmonic |
| ----------- | ---------------------------- |
| 55 Hz       | 436                          |
| 110 Hz      | 218                          |
| 220 Hz      | 109                          |
| 440 Hz      | 54                           |
| 880 Hz      | 27                           |
| 1,760 Hz    | 13                           |
| 3,520 Hz    | 6                            |
| 7,040 Hz    | 3                            |
| 14,080 Hz   | 1                            |

In practice, leave a guard band below Nyquist.

## **12. Harmonic mipmaps**

The same concept used in 3D texture mipmapping can be applied to oscillator waveforms.

Generate progressively band-limited versions of each wavetable frame.

**Level 0**

64 harmonics

**Level 1**

16 harmonics

**Level 2**

4 harmonics

**Level 3**

1 harmonics

Higher-pitched notes select progressively simpler versions of the same waveform.

### **Table generation pipeline**

```plaintext
Original waveform
       │
       ▼
      FFT
       │
       ├── Preserve harmonics 1–1023 → IFFT
       ├── Preserve harmonics 1–511  → IFFT
       ├── Preserve harmonics 1–255  → IFFT
       ├── Preserve harmonics 1–127  → IFFT
       ├── Preserve harmonics 1–63   → IFFT
       ├── Preserve harmonics 1–31   → IFFT
       ├── Preserve harmonics 1–15   → IFFT
       ├── Preserve harmonics 1–7    → IFFT
       ├── Preserve harmonics 1–3    → IFFT
       └── Preserve fundamental     → IFFT
```

Our existing MEGA Spectral FFT engine can generate these levels on a background worker.

## **13. Native harmonic limit calculation**

```zig
pub fn harmonicLimit(
    frequency: f64,
    sample_rate: f64,
    table_size: usize,
) usize {
    if (table_size < 4)
        return 0;

    const f = @abs(frequency);

    const maximum = table_size / 2 - 1;

    if (f < 1e-9)
        return maximum;

    const allowed = @floor(
        0.45 * sample_rate / f,
    );

    return @intFromFloat(
        @max(
            0.0,
            @min(
                allowed,
                @as(f64, @floatFromInt(maximum)),
            ),
        ),
    );
}
```

## **14. Spectral truncation**

Using our existing complex FFT representation:

```zig
pub fn truncateHarmonics(
    spectrum: []Complex,
    limit: usize,
) void {
    const n = spectrum.len;

    if (n < 4)
        return;

    const h = @min(limit, n / 2 - 1);

    // Remove DC.
    spectrum[0] = .{};

    // Remove frequencies above the limit.
    for (h + 1..n - h) |k| {
        spectrum[k] = .{};
    }
}
```

This assumes a full complex FFT spectrum generated from a real waveform.

The production implementation should also support tapered harmonic cutoffs and smooth transitions between mipmap levels.

**Important:** Band-limited tables alone do not eliminate aliasing from subsequent phase modulation, hard sync, wavefolding or audio-rate wavetable morphing. Those operations require their own anti-aliasing strategies.

# **Part VI — Native wavetable oscillator**

## **15. Wavetable storage**

### `wavetable.zig`

```zig
const std = @import("std");

pub fn Wavetable(
    comptime Size: usize,
    comptime Frames: usize,
    comptime Levels: usize,
) type {
    if (Size < 4 or Frames == 0 or Levels == 0)
        @compileError("Invalid wavetable dimensions");

    return struct {
        const Self = @This();

        data: [Levels][Frames][Size]f32 =
            undefined,

        harmonic_limits: [Levels]usize =
            undefined,

        fn readFrame(
            self: *const Self,
            level: usize,
            frame: usize,
            phase: f64,
        ) f32 {
            const p =
                (phase - @floor(phase)) *
                @as(f64, @floatFromInt(Size));

            const i: usize =
                @intFromFloat(@floor(p));

            const j = (i + 1) % Size;

            const t: f32 =
                @floatCast(p - @floor(p));

            const a = self.data[level][frame][i];
            const b = self.data[level][frame][j];

            return a + t * (b - a);
        }

        pub fn read(
            self: *const Self,
            level: usize,
            phase: f64,
            morph: f64,
        ) f32 {
            const m =
                std.math.clamp(morph, 0.0, 1.0) *
                @as(f64, @floatFromInt(Frames - 1));

            const a: usize =
                @intFromFloat(@floor(m));

            const b = @min(a + 1, Frames - 1);

            const t: f32 =
                @floatCast(m - @floor(m));

            const x = self.readFrame(
                level, a, phase,
            );

            const y = self.readFrame(
                level, b, phase,
            );

            return x + t * (y - x);
        }

        pub fn selectLevel(
            self: *const Self,
            limit: usize,
        ) ?usize {
            // Levels ordered richest to simplest.
            for (self.harmonic_limits, 0..) |h, i| {
                if (h <= limit)
                    return i;
            }

            return null;
        }
    };
}
```

Tables must be fully initialized before publication. Large tables should be heap-allocated outside the audio callback and shared across all synthesizer voices.

## **16. Oscillator state**

### `oscillator.zig`

```zig
pub const Oscillator = struct {
    phase: f64 = 0.0,

    frequency: f64 = 110.0,
    morph: f64 = 0.0,

    amplitude: f32 = 1.0,

    pub fn process(
        self: *Oscillator,
        table: anytype,
        sample_rate: f64,
        phase_modulation: f64,
        frequency_modulation: f64,
    ) f32 {
        const frequency =
            self.frequency + frequency_modulation;

        const read_phase =
            self.phase + phase_modulation;

        const limit = harmonicLimit(
            frequency,
            sample_rate,
            table.data[0][0].len,
        );

        const output =
            if (table.selectLevel(limit)) |level|
                table.read(
                    level,
                    read_phase,
                    self.morph,
                )
            else
                0.0;

        self.phase += frequency / sample_rate;
        self.phase -= @floor(self.phase);

        return output * self.amplitude;
    }
};
```

This supports negative-frequency phase movement, linear FM, phase modulation and wavetable scanning.

Phase modulation here is measured in cycles. Our Studio Lab unit system should explicitly convert radians to cycles when connecting MEGA FM operators.

This prototype selects mipmap levels abruptly. Production playback should crossfade compatible levels and account for modulation bandwidth when selecting the harmonic limit.

# **Part VII — MEGA WaveWarp**

## **17. Oscillator transformation architecture**

Modern digital synthesizers become particularly powerful when the original waveform can be transformed dynamically.

We should support transformations in four separate domains.

| Domain    | Transformation examples                      |
| --------- | -------------------------------------------- |
| Phase     | Bend, sync, PWM, skew, phase distortion      |
| Amplitude | Fold, clip, rectify, saturate, quantize      |
| Harmonic  | Stretch, tilt, rotate, isolate, redistribute |
| Temporal  | Reverse, fragment, repeat, phase reset       |

Each transformation should be available as a Studio Lab primitive.

## **18. Phase bending**

A simple phase transformation:

\\[ p'=p^\alpha \\]

Changing \\(\alpha\\) redistributes the time spent traversing different waveform regions.

```zig
const std = @import("std");

pub fn bendPhase(
    phase: f64,
    amount: f64,
) f64 {
    const p = phase - @floor(phase);

    const exponent =
        @exp2(
            std.math.clamp(amount, -4.0, 4.0),
        );

    return std.math.pow(
        f64, p, exponent,
    );
}
```

## **19. Phase symmetry and PWM**

Map an adjustable breakpoint to the midpoint of the waveform.

\\[ p'= \begin{cases} \frac{p}{2b},&p\<b\\\ \frac12+\frac{p-b}{2(1-b)},&p\geq b \end{cases} \\]

```zig
const std = @import("std");

pub fn symmetry(
    phase: f64,
    breakpoint: f64,
) f64 {
    const p = phase - @floor(phase);

    const b = std.math.clamp(
        breakpoint, 0.001, 0.999,
    );

    return if (p < b)
        0.5 * p / b
    else
        0.5 + 0.5 * (p - b) / (1.0 - b);
}
```

Applied to a square wave, this produces pulse-width modulation. Applied to a sine, triangle or complex waveform, it produces more general phase distortion.

## **20. Waveform folding**

A periodic triangle mapping can repeatedly fold a signal back into a bounded amplitude range.

```zig
pub fn wavefold(
    input: f64,
    drive: f64,
) f64 {
    const x = input * @max(drive, 0.0);

    const p = (x + 1.0) -
        4.0 * @floor((x + 1.0) / 4.0);

    return 1.0 - @abs(p - 2.0);
}
```

## **21. Chebyshev harmonic generation**

Chebyshev polynomials satisfy:

\\[ T_n(\cos\theta)=\cos(n\theta) \\]

This makes them useful for controlled harmonic generation.

\\[ T_0(x)=1 \\]

\\[ T_1(x)=x \\]

\\[ T\_{n+1}(x)=2xT_n(x)-T\_{n-1}(x) \\]

```zig
pub fn chebyshev(
    input: f64,
    order: usize,
) f64 {
    const x = @max(
        -1.0,
        @min(1.0, input),
    );

    if (order == 0)
        return 1.0;

    var previous: f64 = 1.0;
    var current: f64 = x;

    for (1..order) |_| {
        const next =
            2.0 * x * current - previous;

        previous = current;
        current = next;
    }

    return current;
}
```

With a sinusoidal input, the polynomial produces a corresponding harmonic. With a complex input, the resulting spectrum contains more complicated intermodulation products.

## **22. Master oscillator modifier library**

| Modifier         | Result                                 |
| ---------------- | -------------------------------------- |
| Bend positive    | Compress part of the phase cycle       |
| Bend negative    | Expand part of the phase cycle         |
| Asymmetry        | Redistribute waveform symmetry         |
| PWM              | Variable waveform duty                 |
| Sync             | Multiple waveform traversals per cycle |
| Mirror           | Reflect phase segments                 |
| Reverse          | Reverse waveform traversal             |
| Flip             | Invert selected waveform regions       |
| Rectify          | Introduce additional even harmonics    |
| Fold             | Repeated amplitude folding             |
| Saturate         | Smooth nonlinear harmonic generation   |
| Clip             | Hard amplitude limiting                |
| Quantize         | Reduce amplitude precision             |
| Sample hold      | Reduce phase resolution                |
| Phase ripple     | Periodic phase perturbation            |
| Phase chaos      | Nonlinear phase movement               |
| Formant          | Windowed carrier synthesis             |
| Harmonic stretch | Remap partial frequencies              |
| Harmonic mirror  | Reverse spectral ordering              |
| Spectral tilt    | Adjust harmonic rolloff                |
| Spectral comb    | Periodically suppress harmonics        |
| Spectral rotate  | Redistribute harmonic coefficients     |
| Phase scramble   | Randomize harmonic phases              |
| Spectral blur    | Smooth harmonic amplitudes             |
| Spectral freeze  | Preserve a harmonic configuration      |
| FM               | Frequency modulation                   |
| PM               | Phase modulation                       |
| AM               | Amplitude modulation                   |
| Ring             | Bipolar multiplication                 |
| Feedback         | Recursive oscillator modulation        |

Some modifiers are suitable for offline table generation. Others require real-time processing. Noninteger harmonic stretching, for example, generally requires a nonperiodic additive or partial oscillator rather than a single-cycle wavetable.

# **Part VIII — MEGA WaveMorph**

## **23. Multidimensional wavetable synthesis**

Traditional wavetable oscillators use one phase coordinate and one morph coordinate.

We can extend this into multidimensional waveform spaces.

\\[ y=W(p,x,y) \\]

Or even:

\\[ y=W(p,x,y,z) \\]

This allows users to navigate entire families of oscillator timbres.

| Dimension | Possible parameter       |
| --------- | ------------------------ |
| Phase     | Position within waveform |
| X         | Harmonic brightness      |
| Y         | Waveform symmetry        |
| Z         | Formant position         |
| W         | Nonlinear distortion     |
| Time      | Procedural evolution     |

Storing every combination would consume excessive memory. Instead, use sparse control frames, procedural generation and interpolation.

## **24. Four-corner vector synthesis**

For four source oscillators:

\\[ W=(1-x)(1-y)A+ x(1-y)B+ (1-x)yC+ xyD \\]

```zig
pub fn vectorMorph(
    sources: [4]f32,
    x: f32,
    y: f32,
) f32 {
    const a = @max(0.0, @min(1.0, x));
    const b = @max(0.0, @min(1.0, y));

    return
        sources[0] * (1.0 - a) * (1.0 - b) +
        sources[1] * a * (1.0 - b) +
        sources[2] * (1.0 - a) * b +
        sources[3] * a * b;
}
```

This can be used with wavetable oscillators, analog oscillators, FM operators, granular streams or physical models.

## **25. Spectral morphing**

Instead of interpolating time-domain samples, interpolate harmonic amplitudes and phases.

\\[ A_h(m)=(1-m)A\_{h,A}+mA\_{h,B} \\]

For phase interpolation, use the shortest angular distance.

```zig
const std = @import("std");

pub fn morphPhase(
    a: f64,
    b: f64,
    amount: f64,
) f64 {
    const tau = 2.0 * std.math.pi;

    var delta = b - a;

    delta -= tau *
        @floor(
            (delta + std.math.pi) / tau,
        );

    return a +
        delta *
        std.math.clamp(amount, 0.0, 1.0);
}
```

Spectral morphing can preserve harmonic structure more effectively than simple waveform crossfading, especially when the source waveforms have been phase-aligned.

# **Part IX — MEGA WaveUnison**

## **26. Differential unison**

Instead of simply duplicating the same oscillator with different pitches, every unison voice should be independently configurable.

| Voice property | Independent variation     |
| -------------- | ------------------------- |
| Pitch          | Detune in cents           |
| Phase          | Initial phase and drift   |
| Pan            | Stereo distribution       |
| Morph          | Wavetable position        |
| Warp           | Oscillator transformation |
| Filter         | Cutoff and resonance      |
| Envelope       | Timing variation          |
| Amplitude      | Voice weighting           |
| Circuit        | Component tolerances      |
| Modulation     | Independent LFOs          |

The pitch ratio for detuning by \\(c\\) cents is:

\\[ r=2^{c/1200} \\]

## **27. Native unison distribution**

```zig
const std = @import("std");

pub const UnisonVoice = struct {
    pitch_ratio: f64,
    morph_offset: f64,

    pan_left: f32,
    pan_right: f32,

    gain: f32,
};

pub fn configureUnison(
    voices: []UnisonVoice,
    detune_cents: f64,
    stereo_width: f64,
    morph_spread: f64,
) void {
    if (voices.len == 0)
        return;

    const count: f64 =
        @floatFromInt(voices.len);

    for (voices, 0..) |*voice, i| {
        const index: f64 =
            @floatFromInt(i);

        const position =
            if (voices.len == 1)
                0.0
            else
                2.0 * index / (count - 1.0) - 1.0;

        const pan = std.math.clamp(
            position * stereo_width,
            -1.0, 1.0,
        );

        const angle =
            (pan + 1.0) *
            std.math.pi * 0.25;

        voice.* = .{
            .pitch_ratio =
                @exp2(
                    position * detune_cents / 1200.0,
                ),

            .morph_offset =
                position * morph_spread,

            .pan_left = @floatCast(@cos(angle)),
            .pan_right = @floatCast(@sin(angle)),

            .gain = @floatCast(1.0 / count),
        };
    }
}
```

Amplitude normalization by voice count is a conservative starting point for correlated oscillators. Energy normalization can be offered as an alternative for less-correlated voices.

## **28. Advanced unison distributions**

| Distribution | Character                                  |
| ------------ | ------------------------------------------ |
| Linear       | Uniform detuning                           |
| Gaussian     | Dense central pitch                        |
| Exponential  | Wider outer voices                         |
| Golden ratio | Irregular beating                          |
| Random       | Organic ensemble                           |
| Harmonic     | Chord-like oscillator stacks               |
| Octave       | Layered octave voices                      |
| Cluster      | Groups of tightly detuned oscillators      |
| Vintage      | Component-dependent drift                  |
| Swarm        | Continuously evolving oscillator positions |

The unison engine can reuse the particle physics from MEGA Grain to create moving oscillator populations.

# **Part X — MEGA WaveTerrain**

## **29. Mathematical surface synthesis**

This is one of the most interesting original directions for our synthesizer.

Instead of reading a one-dimensional waveform, construct a two-dimensional mathematical terrain and move a virtual oscillator across its surface.

\\[ z=F(x,y) \\]

The oscillator output is the height of the surface at its current coordinates.

For a circular trajectory:

\\[ x(t)=r\cos(2\pi f_1t) \\]

\\[ y(t)=r\sin(2\pi f_2t) \\]

\\[ s(t)=F(x(t),y(t)) \\]

The resulting waveform depends on both the terrain and the path across it.

The terrain supplies the waveform; the orange trajectory determines how it is traversed.

## **30. Native terrain functions**

```zig
const std = @import("std");

pub const Terrain = enum {
    sine_grid,
    radial,
    saddle,
    interference,
    gaussian,
    polynomial,
    spiral,
};

pub fn terrain(
    kind: Terrain,
    x: f64,
    y: f64,
    shape: f64,
) f64 {
    const k = @max(shape, 0.01);

    const radius =
        @sqrt(x * x + y * y);

    return switch (kind) {
        .sine_grid =>
            @sin(k * x) * @cos(k * y),

        .radial =>
            @sin(k * radius),

        .saddle =>
            std.math.tanh(k * (x * x - y * y)),

        .interference =>
            0.5 * (
                @sin(k * x) +
                @sin(k * y)
            ),

        .gaussian =>
            2.0 * @exp(
                -k * (x * x + y * y),
            ) - 1.0,

        .polynomial =>
            std.math.tanh(
                k * (x * x * x - 3.0 * x * y * y),
            ),

        .spiral =>
            @sin(
                k * radius +
                3.0 * std.math.atan2(y, x),
            ),
    };
}
```

## **31. Terrain oscillator**

```zig
const std = @import("std");

pub const TerrainOscillator = struct {
    phase_x: f64 = 0.0,
    phase_y: f64 = 0.0,

    frequency: f64 = 110.0,

    ratio_x: f64 = 1.0,
    ratio_y: f64 = 2.0,

    radius_x: f64 = 1.0,
    radius_y: f64 = 1.0,

    offset_x: f64 = 0.0,
    offset_y: f64 = 0.0,

    shape: f64 = 4.0,

    kind: Terrain = .sine_grid,

    pub fn process(
        self: *TerrainOscillator,
        sample_rate: f64,
    ) f64 {
        const tau = 2.0 * std.math.pi;

        const x = self.offset_x +
            self.radius_x *
            @cos(tau * self.phase_x);

        const y = self.offset_y +
            self.radius_y *
            @sin(tau * self.phase_y);

        const output = terrain(
            self.kind, x, y, self.shape,
        );

        self.phase_x +=
            self.frequency * self.ratio_x /
            sample_rate;

        self.phase_y +=
            self.frequency * self.ratio_y /
            sample_rate;

        self.phase_x -= @floor(self.phase_x);
        self.phase_y -= @floor(self.phase_y);

        return output;
    }
};
```

Integer-related trajectory frequencies produce periodic patterns. Irrational ratios can produce quasiperiodic structures.

Complex terrain functions can generate substantial high-frequency energy, so the real-time oscillator needs oversampling or a band-limited representation.

## **32. Procedural terrain families**

| Terrain                  | Musical potential                    |
| ------------------------ | ------------------------------------ |
| Polynomial surface       | Smooth evolving timbres              |
| Trigonometric grid       | Harmonic interference                |
| Gaussian field           | Pulsar-like waveforms                |
| Radial ripples           | Formant textures                     |
| Perlin noise             | Organic digital textures             |
| Simplex noise            | Smooth irregular movement            |
| Fractal terrain          | Multiscale complexity                |
| Voronoi cells            | Metallic discontinuities             |
| Mandelbrot-derived field | Experimental synthesis               |
| Torus                    | Periodic multidimensional modulation |
| Superformula             | Procedural harmonic shapes           |
| Signed distance field    | Geometric waveform construction      |
| Reaction-diffusion       | Evolving waveform patterns           |
| Fluid field              | Dynamic timbral movement             |
| User-drawn mesh          | Custom geometric synthesis           |

We could even reuse mathematical surface-generation concepts from your Zig game-engine development, while keeping the actual audio processing independent of the graphics engine.

# **Part XI — MEGA WavePD**

## **33. Casio-inspired phase distortion synthesis**

Phase distortion modifies the phase trajectory of an oscillator before evaluating a sinusoidal waveform.

\\[ y(t)=\cos(2\pi F(p(t))) \\]

A linear phase trajectory produces a sine or cosine. A nonlinear trajectory introduces harmonics.

The breakpoint function from our symmetry primitive already establishes the foundation for CZ-inspired phase distortion.

```zig
const std = @import("std");

pub fn phaseDistortion(
    phase: f64,
    distortion: f64,
) f64 {
    const d = std.math.clamp(
        distortion, 0.0, 1.0,
    );

    const breakpoint =
        0.5 - 0.49 * d;

    const warped =
        symmetry(phase, breakpoint);

    return @cos(
        2.0 * std.math.pi * warped,
    );
}
```

At zero distortion, this produces a cosine. Increasing distortion introduces asymmetric phase movement and additional harmonics.

This is a generic phase-distortion oscillator, not a complete reproduction of the Casio CZ oscillator circuitry or digital algorithms.

## **34. Phase distortion oscillator families**

| Family         | Transformation                      |
| -------------- | ----------------------------------- |
| PD Saw         | Asymmetric phase trajectory         |
| PD Square      | Segmented phase progression         |
| PD Pulse       | Narrow phase window                 |
| PD Double Sine | Repeated phase segments             |
| PD Resonant    | Windowed high-frequency oscillation |
| PD Formant     | Variable carrier frequency          |
| PD Fold        | Reflected phase progression         |
| PD Sync        | Repeated phase resets               |
| PD Vector      | Morph between distortion curves     |
| PD Chaos       | Nonlinear time-varying phase        |

The existing MEGA Motion multisegment curve editor could become a custom phase-distortion designer.

# **Part XII — MEGA WaveFormant**

## **35. Harmonic formant synthesis**

Vocal-like sounds can be constructed by shaping harmonic amplitudes around resonant frequency regions.

\\[ A_h= \frac1{h^\alpha} \sum_i g_i e^{-\frac12 \left(\frac{hf_0-F_i}{B_i}\right)^2} \\]

Where:

- \\(F_i\\) is the formant center frequency.
- \\(B_i\\) is the Gaussian width parameter.
- \\(g_i\\) is the formant strength.
- \\(f_0\\) is the fundamental.

### **Illustrative vowel targets**

| Vowel | F1     | F2       | F3       |
| ----- | ------ | -------- | -------- |
| A     | 730 Hz | 1,090 Hz | 2,440 Hz |
| E     | 530 Hz | 1,840 Hz | 2,480 Hz |
| I     | 270 Hz | 2,290 Hz | 3,010 Hz |
| O     | 570 Hz | 840 Hz   | 2,410 Hz |
| U     | 300 Hz | 870 Hz   | 2,240 Hz |

Actual vowel formants vary considerably with speaker, articulation and vocal register.

## **36. Native formant spectrum**

```zig
pub const Formant = struct {
    frequency: f64,
    width: f64,
    gain: f64,
};

pub fn formantAmplitude(
    harmonic_frequency: f64,
    formants: []const Formant,
) f64 {
    var amplitude: f64 = 0.0;

    for (formants) |formant| {
        const distance =
            (harmonic_frequency -
                formant.frequency) /
            @max(formant.width, 1.0);

        amplitude +=
            formant.gain *
            @exp(-0.5 * distance * distance);
    }

    return amplitude;
}
```

For pitch-independent formants, harmonic amplitudes must change when the fundamental changes. A single static wavetable transposed across the keyboard would shift its formants along with pitch.

This suggests using either dynamically generated spectral tables, a formant filter bank or additive synthesis for the highest-quality mode.

# **Part XIII — MEGA WaveResynth**

## **37. Audio-to-wavetable conversion**

Users should be able to drag any audio sample into MEGA Wave and generate an oscillator.

However, simply dividing a recording into equal-length frames often produces poor results because the frames do not align with the source's fundamental periods.

A professional conversion pipeline should be:

```plaintext
Imported audio
      │
      ▼
DC removal and normalization
      │
      ▼
Fundamental frequency estimation
      │
      ▼
Pitch-synchronous cycle extraction
      │
      ▼
Fractional resampling
      │
      ▼
Phase alignment
      │
      ▼
Spectral analysis
      │
      ▼
Frame interpolation
      │
      ▼
Band-limited mipmap generation
      │
      ▼
Playable wavetable
```

## **38. Source analysis modes**

| Mode              | Best source material                    |
| ----------------- | --------------------------------------- |
| Single cycle      | Existing oscillator waveforms           |
| Fixed pitch       | Stable synthesizer notes                |
| Pitch synchronous | Vocals and acoustic instruments         |
| Spectral          | Complex evolving sounds                 |
| Transient         | Percussive waveform extraction          |
| Noise             | Random texture generation               |
| Formant           | Vocal and resonant instruments          |
| Stem              | Isolated instruments from our separator |
| Morph             | Multiple unrelated source recordings    |
| Procedural        | Mathematically generated waveforms      |

## **39. Native pitch-synchronous cycle extraction**

```zig
const std = @import("std");

pub fn extractCycle(
    source: []const f32,
    start: f64,
    period_samples: f64,
    destination: []f32,
) void {
    if (source.len < 2 or
        destination.len == 0)
        return;

    const count: f64 =
        @floatFromInt(destination.len);

    const last: f64 =
        @floatFromInt(source.len - 1);

    for (destination, 0..) |*sample, i| {
        const position = start +
            period_samples *
            @as(f64, @floatFromInt(i)) /
            count;

        if (!std.math.isFinite(position) or
            position < 0.0 or position > last)
        {
            sample.* = 0.0;
            continue;
        }

        const index: usize =
            @intFromFloat(@floor(position));

        const next =
            @min(index + 1, source.len - 1);

        const fraction: f32 =
            @floatCast(position - @floor(position));

        sample.* =
            source[index] +
            fraction *
            (source[next] - source[index]);
    }
}
```

This is the initial extraction kernel. The production version should use our band-limited resampler, reliable pitch tracking and cycle-boundary optimization.

## **40. Phase alignment between frames**

For two periodic waveforms \\(A\\) and \\(B\\), find the circular offset maximizing correlation:

\\[ d^\*= \arg\max_d \sum\_{n=0}^{N-1} A[n]B[(n+d)\bmod N] \\]

This prevents unrelated phase offsets from causing excessive cancellation during wavetable morphing.

For large tables, use FFT-based circular cross-correlation.

### **Additional waveform repair tools**

| Tool                     | Purpose                               |
| ------------------------ | ------------------------------------- |
| Remove DC                | Center waveform                       |
| Normalize peak           | Standardize amplitude                 |
| Normalize RMS            | Reduce frame loudness variation       |
| Seam repair              | Reduce cycle-boundary discontinuities |
| Phase align              | Improve morphing                      |
| Spectral denoise         | Remove unwanted harmonics             |
| Fundamental lock         | Stabilize waveform pitch              |
| Harmonic reconstruction  | Rebuild missing partials              |
| Frame smoothing          | Reduce abrupt timbral changes         |
| Minimum-phase conversion | Experimental phase reconstruction     |
| Cycle averaging          | Extract stable oscillator shape       |

# **Part XIV — MEGA WaveVintage**

## **41. Vintage digital synthesis**

Early digital synthesizers often have distinctive characteristics resulting from limited waveform memory, converter resolution, interpolation and analog reconstruction.

We should model these as configurable architectures rather than merely adding bit crushing.

| Hardware inspiration  | Modeling target                               |
| --------------------- | --------------------------------------------- |
| PPG Wave 2.2 / 2.3    | Early wavetable scanning and analog filtering |
| Waldorf Microwave I   | Digital oscillators and analog filter path    |
| Ensoniq ESQ-1         | Short digital waveforms and analog filtering  |
| Ensoniq SQ-80         | Extended waveform collection                  |
| Sequential Prophet VS | Digital vector oscillators                    |
| Korg DW-8000          | Digital waveforms and analog filters          |
| Kawai K3              | Additive waveform construction                |
| Casio CZ-101          | Phase distortion                              |
| Casio VZ series       | Interactive phase distortion                  |
| Yamaha SY77           | Advanced FM and sampled-waveform integration  |
| Yamaha TG33           | Vector synthesis                              |
| Korg Wavestation      | Wave sequencing and vector synthesis          |
| Roland D-50           | Sampled attacks and synthesized sustain       |
| Roland JD-800         | Digital sample-based synthesis                |

## **42. Vintage oscillator profile**

```zig
pub const VintageProfile = struct {
    waveform_samples: u32 = 256,

    amplitude_bits: u8 = 8,
    phase_bits: u8 = 16,

    interpolation: enum {
        nearest,
        linear,
        cubic,
    } = .nearest,

    internal_sample_rate: f64 = 32000.0,

    reconstruction_cutoff: f64 = 12000.0,

    converter_drive: f64 = 1.0,

    intentional_aliasing: bool = false,

    analog_filter_enabled: bool = true,
};
```

These default values describe an original creative vintage profile, not any particular historical instrument.

Authentic hardware profiles require documented or measured oscillator architecture, converter behavior and filter circuitry.

# **Part XV — Wave sequencing**

## **43. Beyond wavetable scanning**

Inspired by the Korg Wavestation and modern motion-sequencing instruments, a wave sequence should allow each step to specify a different oscillator source.

```zig
pub const WaveStep = struct {
    source_id: u32,

    frame_position: f32 = 0.0,

    duration_beats: f64 = 0.25,

    pitch_semitones: f32 = 0.0,
    gain: f32 = 1.0,

    pan: f32 = 0.0,

    crossfade: f32 = 0.1,

    probability: f32 = 1.0,

    reverse: bool = false,
};
```

A sequence could transition between a sampled attack, a wavetable sustain, an FM texture and a granular tail.

| Lane        | Independent sequencing    |
| ----------- | ------------------------- |
| Waveform    | Source selection          |
| Timing      | Step duration             |
| Pitch       | Musical interval          |
| Morph       | Wavetable position        |
| Warp        | Oscillator transformation |
| Filter      | Cutoff and resonance      |
| Gate        | Articulation              |
| Probability | Conditional playback      |
| Pan         | Stereo movement           |
| Effects     | Processing changes        |

Each lane could have a different length, enabling polymetric oscillator sequencing.

This should reuse the MEGA Motion and algorithmic MIDI scheduling engines.

# **Part XVI — Hybrid oscillator graph**

## **44. The universal oscillator**

MEGA Wave should not be limited to wavetable oscillators.

Every oscillator slot could contain a different synthesis architecture.

```zig
pub const OscillatorKind = enum {
    analog_vco,
    digital_dco,

    wavetable,
    additive,

    fm_operator,
    phase_distortion,

    terrain,
    pulsar,

    granular,
    sample,

    modal,
    noise,

    external_audio,
    custom_studio_lab,
};
```

### **Example hybrid voice**

The oscillator graph should allow audio-rate connections between generators.

| Connection                   | Operation                       |
| ---------------------------- | ------------------------------- |
| Oscillator A → B phase       | PM                              |
| Oscillator A → B frequency   | Linear FM                       |
| Oscillator A → B pitch       | Exponential FM                  |
| Oscillator A → B amplitude   | AM                              |
| Oscillator A × B             | Ring modulation                 |
| Oscillator A → B morph       | Audio-rate wavetable modulation |
| Oscillator A → B sync        | Hard sync                       |
| Oscillator A → B warp        | Dynamic waveform transformation |
| Oscillator A → filter cutoff | Audio-rate filter modulation    |

Use the typed graph compiler and feedback-island architecture from Studio Lab.

# **Part XVII — Procedural waveform genetics**

## **45. Generate new oscillator families automatically**

Instead of relying entirely on manually designed wavetables, we could create a procedural waveform generator that evolves according to a compact genetic representation.

```zig
pub const WaveGenome = struct {
    seed: u64,

    harmonic_rolloff: f32 = 1.0,

    odd_even_balance: f32 = 0.5,

    spectral_tilt: f32 = 0.0,

    formant_center: f32 = 8.0,
    formant_width: f32 = 3.0,

    phase_randomness: f32 = 0.0,

    phase_bend: f32 = 0.0,

    fold_amount: f32 = 0.0,

    symmetry: f32 = 0.5,

    spectral_comb: f32 = 0.0,

    terrain_amount: f32 = 0.0,
};
```

A genome describes how to generate a waveform rather than storing thousands of raw samples.

## **46. Genome morphing**

```zig
pub fn morphGenome(
    a: WaveGenome,
    b: WaveGenome,
    amount: f32,
) WaveGenome {
    const t = @max(
        0.0,
        @min(1.0, amount),
    );

    var result = a;

    inline for (
        @typeInfo(WaveGenome).@"struct".fields
    ) |field| {
        if (field.type == f32) {
            @field(result, field.name) =
                @field(a, field.name) +
                t * (
                    @field(b, field.name) -
                    @field(a, field.name)
                );
        }
    }

    return result;
}
```

The seed remains unchanged during this continuous morph. Randomized mutations should use a separate deterministic random-number generator.

### **Evolution criteria**

| Criterion            | Desired behavior                  |
| -------------------- | --------------------------------- |
| Spectral centroid    | Target brightness                 |
| Harmonic rolloff     | Target warmth                     |
| Odd/even ratio       | Target waveform character         |
| Crest factor         | Control peak behavior             |
| Spectral flatness    | Tonal versus noisy character      |
| Waveform continuity  | Avoid unintended discontinuities  |
| Morph continuity     | Smooth transitions                |
| Aliasing energy      | Penalize unwanted frequencies     |
| Reference similarity | Match a target recording          |
| Diversity            | Avoid repetitive generated sounds |

The optimizer should run offline or on a worker thread. Generated tables can then be published to the oscillator engine.

# **Part XVIII — Studio Lab integration**

## **47. Expose every oscillator primitive**

This is where MEGA Wave becomes more than a synthesizer.

| Studio Lab primitive  | Inputs                  | Output            |
| --------------------- | ----------------------- | ----------------- |
| `wave.phase`          | Frequency, reset        | Phase             |
| `wave.sine`           | Phase                   | Audio             |
| `wave.table.read`     | Table, phase, morph     | Audio             |
| `wave.phase.bend`     | Phase, amount           | Phase             |
| `wave.phase.symmetry` | Phase, breakpoint       | Phase             |
| `wave.phase.sync`     | Phase, ratio            | Phase             |
| `wave.fold`           | Audio, drive            | Audio             |
| `wave.chebyshev`      | Audio, order            | Audio             |
| `wave.additive`       | Harmonic bank, phase    | Audio             |
| `wave.vector`         | Four sources, XY        | Audio             |
| `wave.terrain`        | Coordinates, shape      | Audio             |
| `wave.formant`        | Frequency, formant bank | Harmonic weights  |
| `wave.unison`         | Pitch, spread           | Voice parameters  |
| `wave.spectral.morph` | Two spectra, amount     | Spectrum          |
| `wave.table.generate` | Wave genome             | Table asset       |
| `wave.table.import`   | Audio asset             | Table asset       |
| `wave.sequence`       | Clock, step data        | Oscillator events |
| `wave.resynth`        | Audio asset             | Table asset       |

The table generation and resynthesis nodes should execute outside the real-time audio graph. Oscillator read nodes consume immutable prepared assets.

## **48. Example custom Studio Lab oscillator**

Imagine a user wants to build a new oscillator that combines terrain synthesis, phase distortion and analog filtering.

```plaintext
Pitch input
    │
    ▼
Phase accumulator
    │
    ▼
Phase distortion ◄── Envelope
    │
    ├── Sine ───────────────► X coordinate
    └── Cosine ─────────────► Y coordinate
                                  │
                                  ▼
                          Terrain function
                                  │
                                  ▼
                              Wavefold
                                  │
                                  ▼
                            Analog filter
                                  │
                                  ▼
                                 VCA
```

The user could select this entire graph and save it as a new oscillator primitive.

### **Generated native Zig equivalent**

```zig
pub const TerrainVoice = struct {
    oscillator: TerrainOscillator = .{},

    fold_drive: f64 = 1.5,

    pub fn process(
        self: *TerrainVoice,
        frequency: f64,
        sample_rate: f64,
    ) f64 {
        self.oscillator.frequency = frequency;

        const x = self.oscillator.process(
            sample_rate,
        );

        return wavefold(x, self.fold_drive);
    }
};
```

This snippet implements the terrain and folding portion of the graph. The complete generated module would additionally include the phase distortion, analog filter, envelope and VCA states.

## **49. Proposed Studio Lab CodeBox**

```zig
param frequency: hz = 110;
param bend: normalized = 0.3;
param shape: normalized = 0.5;
param drive: linear = 1.5;

state phase: cycles = 0;

audio fn process() -> f32 {
    phase = fract(
        phase + frequency / sample_rate
    );

    const p = wave.bend(phase, bend);

    const x = cos(tau * p);
    const y = sin(tau * p * 2);

    const z =
        sin(x * shape * 8) *
        cos(y * shape * 8);

    return wave.fold(z, drive);
}
```

This is proposed restricted Studio Lab language syntax, not standard Zig.

It demonstrates how musicians could construct entirely new oscillator architectures without implementing their own plugin ABI, GUI or audio engine.

# **Part XIX — Flagship synthesizer interface**

## **50. MEGA Wave workstation**

Original MEGA Wave interface concept with three hybrid oscillators, analog filtering, modulation and the shared native effects rack.

## **51. Operating workspaces**

| Workspace   | Purpose                                   |
| ----------- | ----------------------------------------- |
| Synth       | Main performance instrument               |
| WaveForge   | Mathematical waveform creation            |
| WaveDraw    | Manual waveform and curve editing         |
| Spectral    | Harmonic amplitude and phase editing      |
| Terrain     | Procedural surface synthesis              |
| Resynthesis | Audio-to-wavetable conversion             |
| Matrix      | Oscillator and modulation routing         |
| Sequence    | Wave sequencing and motion                |
| Vintage     | Historical digital architectures          |
| Lab         | Complete Studio Lab graph and code editor |

## **52. Professional feature inventory**

| Section          | Features                                           |
| ---------------- | -------------------------------------------------- |
| Oscillators      | Wavetable, analog, FM, additive, granular, terrain |
| Wavetable editor | Draw, import, generate, normalize, interpolate     |
| Spectral editor  | Harmonic amplitude, phase, tilt, filtering         |
| Warp engine      | Phase, amplitude and spectral transformations      |
| Unison           | Independent pitch, pan, morph and warp             |
| Filters          | Analog circuit models, digital and spectral        |
| Envelopes        | ADSR, multistage, looping, tempo sync              |
| LFOs             | Drawable curves, chaos, audio-rate                 |
| Modulation       | Matrix, drag-and-drop, per-voice modulation        |
| Polyphony        | Voice allocation, legato, glide, MPE               |
| Sequencing       | Wave sequences, arpeggiator, parameter locks       |
| Effects          | All previously developed MEGA DSP engines          |
| Presets          | Morphing, randomization, mutation                  |
| Analysis         | Waveform, spectrum, phase, aliasing                |
| Development      | Visual graph, Zig editor, custom primitives        |
| Export           | Native modules, wavetable assets, CLAP             |

# **Part XX — Factory oscillator collection**

## **53. Procedural waveform library**

We should be able to generate a substantial factory library without manually drawing every frame.

| Collection               | Proposed tables |
| ------------------------ | --------------- |
| Classic analog           | 64              |
| Vintage digital          | 64              |
| FM-derived               | 128             |
| Phase distortion         | 64              |
| Harmonic and additive    | 128             |
| Vocal and formant        | 64              |
| Metallic and industrial  | 128             |
| Electro bass             | 128             |
| Techno bass              | 128             |
| Ambient and evolving     | 128             |
| Geometric terrain        | 128             |
| Chaotic and experimental | 128             |
| Percussive               | 64              |
| Organ and drawbar        | 32              |
| Spectral resynthesis     | 128             |
| Procedural noise         | 64              |
| **Total target**         | **1,568**       |

These are proposed generation targets, not existing assets. A curated library of excellent tables is more valuable than thousands of nearly identical procedural variations.

## **54. Detroit techno and electro presets**

| Preset               | Synthesis architecture                       |
| -------------------- | -------------------------------------------- |
| Detroit Digital Bass | Wavetable and analog OTA filter              |
| Motor City Strings   | Differential unison and BBD chorus           |
| Electro Robot        | Phase distortion and formant synthesis       |
| Warehouse Acid       | Warped wavetable and diode ladder            |
| Underground FM       | FM-modulated wavetable oscillator            |
| 1984 Computer        | Vintage digital oscillator and analog filter |
| Deep Detroit Chords  | Vector morph and tape echo                   |
| Industrial Fold      | Terrain oscillator and wavefolding           |
| Cosmic Strings       | Spectral morph and ensemble                  |
| Magnetic Bass        | Digital oscillator and tape saturation       |
| Robot Talk           | Formant oscillator and vocoder               |
| Warehouse Rumble     | Sub oscillator and nonlinear feedback        |
| Digital 303          | Phase-distorted saw and acid filter          |
| Liquid Electro       | Audio-rate wavetable scanning                |
| Polymetric Machine   | Independent wave-sequence lanes              |
| Metallic 909         | Inharmonic partials and short envelopes      |
| Motor City Pad       | Four-corner vector synthesis                 |
| Subterranean         | Harmonic sub-bass and optical compression    |
| Quantum Acid         | Chaotic phase modulation                     |
| Galactic Terrain     | Geometric surface synthesis                  |
| Broken Mainframe     | Vintage converter and phase quantization     |
| Cosmic Fifth         | Harmonic unison and pitch echo               |
| Detroit Particle     | Granular and wavetable hybrid                |
| Infinite Warehouse   | Spectral freeze and long FDN reverb          |

# **Part XXI — High-performance Zig architecture**

## **55. Fixed-point phase accumulators**

A 64-bit unsigned integer can represent one complete oscillator cycle.

The accumulator wraps naturally using Zig's wrapping arithmetic.

\\[ \Delta= \frac{f}{f_s}2^{64} \\]

```zig
pub const FixedPhase = struct {
    phase: u64 = 0,

    increment: u64 = 0,

    pub fn configure(
        self: *FixedPhase,
        frequency: f64,
        sample_rate: f64,
    ) void {
        const ratio = @max(
            0.0,
            @min(0.49, frequency / sample_rate),
        );

        self.increment =
            @intFromFloat(
                ratio * 18446744073709551616.0,
            );
    }

    pub inline fn advance(
        self: *FixedPhase,
    ) void {
        self.phase +%= self.increment;
    }

    pub inline fn index2048(
        self: *const FixedPhase,
    ) usize {
        return @intCast(self.phase >> 53);
    }

    pub inline fn fraction2048(
        self: *const FixedPhase,
    ) f32 {
        const bits =
            (self.phase >> 29) & 0xFFFFFF;

        return
            @as(f32, @floatFromInt(bits)) /
            16777216.0;
    }
};
```

This provides efficient indexing for a 2,048-sample wavetable.

The reference implementation supports positive frequencies. Through-zero FM requires signed phase increments or an equivalent wrapping representation.

## **56. SIMD oscillator bank**

```zig
pub fn advancePhases(
    comptime Lanes: usize,
    phases: @Vector(Lanes, f64),
    increments: @Vector(Lanes, f64),
) @Vector(Lanes, f64) {
    const next = phases + increments;

    return next - @floor(next);
}
```

SIMD can accelerate oscillator phase updates, envelopes, gain calculations and compatible filter banks.

Wavetable lookup is more complicated because different voices may read unrelated memory addresses. Benchmark scalar lookup, gather instructions and voice grouping before choosing a final implementation.

## **57. Wavetable memory requirements**

A table containing \\(F\\) frames, \\(N\\) samples per frame and \\(L\\) mipmap levels requires:

\\[ M=4FNL \\]

Assuming f32 storage.

### **Wavetable memory budget**

Frames per table

163264128256

Samples per frame

5121024204840968192

Mipmap levels

10

Loaded tables

4

Memory per table

# **10.00 MiB**

Total memory

# **40.00 MiB**

Assumes every mipmap level has the same sample count. Shared assets and progressively smaller mipmaps can substantially reduce memory consumption.

For our future ARM64 groovebox, memory efficiency will be particularly important.

## **58. Optimization priorities**

| Technique                        | Benefit                         |
| -------------------------------- | ------------------------------- |
| Shared immutable tables          | No duplication per voice        |
| Fixed-point phase                | Efficient indexing              |
| Power-of-two table sizes         | Efficient wrapping              |
| Progressively smaller mipmaps    | Reduced memory                  |
| Lazy table generation            | Avoid unused assets             |
| SIMD voice processing            | Parallel oscillator updates     |
| Cached modulation coefficients   | Lower CPU overhead              |
| Fused warp kernels               | Fewer intermediate operations   |
| Control-rate spectral generation | Avoid per-sample FFTs           |
| Selective oversampling           | Reduce nonlinear aliasing       |
| Dense active voice pools         | Skip inactive voices            |
| Background table generation      | Uninterrupted playback          |
| Graph specialization             | Remove unused oscillator paths  |
| ARM64 NEON                       | Mobile and embedded performance |

# **Part XXII — Native repository architecture**

```plaintext
packages/
├── dsp-wave/
│   ├── phase.zig
│   ├── fixed_phase.zig
│   ├── waveforms.zig
│   ├── interpolation.zig
│   ├── harmonic_bank.zig
│   ├── bandlimit.zig
│   ├── mipmap.zig
│   └── table_asset.zig
│
└── mega-wave/
    ├── src/
    │   ├── core/
    │   │   ├── oscillator.zig
    │   │   ├── oscillator_graph.zig
    │   │   ├── voice.zig
    │   │   └── polyphony.zig
    │   │
    │   ├── wavetable/
    │   │   ├── wavetable.zig
    │   │   ├── table_builder.zig
    │   │   ├── frame_interpolation.zig
    │   │   ├── mipmap_builder.zig
    │   │   └── asset_cache.zig
    │   │
    │   ├── additive/
    │   │   ├── harmonic_generator.zig
    │   │   ├── spectral_shape.zig
    │   │   ├── chebyshev.zig
    │   │   └── additive_bank.zig
    │   │
    │   ├── warp/
    │   │   ├── phase_bend.zig
    │   │   ├── symmetry.zig
    │   │   ├── sync.zig
    │   │   ├── wavefold.zig
    │   │   ├── spectral_warp.zig
    │   │   └── warp_graph.zig
    │   │
    │   ├── morph/
    │   │   ├── linear.zig
    │   │   ├── spectral.zig
    │   │   ├── vector.zig
    │   │   └── multidimensional.zig
    │   │
    │   ├── terrain/
    │   │   ├── surfaces.zig
    │   │   ├── polynomial.zig
    │   │   ├── noise_field.zig
    │   │   ├── fractal.zig
    │   │   ├── trajectory.zig
    │   │   └── terrain_oscillator.zig
    │   │
    │   ├── synthesis/
    │   │   ├── phase_distortion.zig
    │   │   ├── formant.zig
    │   │   ├── pulsar.zig
    │   │   ├── chaotic.zig
    │   │   └── hybrid.zig
    │   │
    │   ├── unison/
    │   │   ├── distribution.zig
    │   │   ├── differential.zig
    │   │   ├── drift.zig
    │   │   └── swarm.zig
    │   │
    │   ├── resynthesis/
    │   │   ├── pitch_detection.zig
    │   │   ├── cycle_extraction.zig
    │   │   ├── phase_alignment.zig
    │   │   ├── spectral_analysis.zig
    │   │   └── audio_to_table.zig
    │   │
    │   ├── vintage/
    │   │   ├── converter.zig
    │   │   ├── phase_quantization.zig
    │   │   ├── vintage_profiles.zig
    │   │   └── wave_memory.zig
    │   │
    │   ├── sequencing/
    │   │   ├── wave_step.zig
    │   │   ├── wave_sequence.zig
    │   │   └── motion_lanes.zig
    │   │
    │   ├── genetics/
    │   │   ├── genome.zig
    │   │   ├── mutation.zig
    │   │   ├── crossover.zig
    │   │   └── optimizer.zig
    │   │
    │   └── integration/
    │       ├── primitive_registry.zig
    │       ├── studio_lab.zig
    │       ├── native_daw.zig
    │       └── clap.zig
    │
    ├── factory-wavetables/
    ├── presets/
    ├── examples/
    ├── tests/
    └── benchmarks/
```

# **Part XXIII — Professional validation**

## **59. Native Zig tests**

### **Phase wrapping**

```zig
const std = @import("std");

test "phase wraps correctly" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 0.25),
        wrap(1.25),
        1e-12,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.75),
        wrap(-0.25),
        1e-12,
    );
}
```

### **Vector morph endpoints**

```zig
test "vector morph selects corners" {
    const sources = [4]f32{
        0.1, 0.2, 0.3, 0.4,
    };

    try std.testing.expectApproxEqAbs(
        sources[0],
        vectorMorph(sources, 0, 0),
        1e-6,
    );

    try std.testing.expectApproxEqAbs(
        sources[3],
        vectorMorph(sources, 1, 1),
        1e-6,
    );
}
```

### **Harmonic limits**

```zig
test "harmonic limit at 440 Hz" {
    const limit = harmonicLimit(
        440.0,
        48000.0,
        2048,
    );

    try std.testing.expectEqual(
        @as(usize, 49),
        limit,
    );
}
```

## **60. Production validation matrix**

| Test                 | Acceptance requirement                |
| -------------------- | ------------------------------------- |
| Pitch accuracy       | Correct oscillator frequency          |
| Phase wrapping       | No discontinuities from indexing      |
| Table interpolation  | Accurate periodic interpolation       |
| Frame morphing       | Correct endpoints                     |
| Mipmap generation    | No unintended retained harmonics      |
| Mipmap switching     | No audible clicks                     |
| Alias measurement    | Controlled out-of-band folding        |
| FM                   | Correct modulation sidebands          |
| Phase distortion     | Correct phase mapping                 |
| Hard sync            | Accurate fractional reset timing      |
| Unison               | Correct detuning and stereo placement |
| Terrain              | Finite bounded output                 |
| Formants             | Correct spectral peak locations       |
| Audio import         | Accurate cycle extraction             |
| Phase alignment      | Reduced morph cancellation            |
| Polyphony            | Independent voice state               |
| Voice stealing       | Controlled transitions                |
| Asset replacement    | Safe immutable publication            |
| Parameter automation | Block-size-independent timing         |
| Real-time allocation | Zero callback allocations             |
| Performance          | Meet audio-thread deadline            |

# **Part XXIV — Research and engineering resources**

## **61. Essential mathematical research**

| Reference                                    | Engineering application                           |
| -------------------------------------------- | ------------------------------------------------- |
| Julius O. Smith                              | Band-limited interpolation and spectral synthesis |
| Tim Stilson and Julius Smith                 | Alias-free classical oscillator synthesis         |
| Vesa Välimäki                                | Digital oscillator anti-aliasing                  |
| Eli Brandt — *Hard Sync Without Aliasing*    | Band-limited hard sync                            |
| Jean-Claude Risset                           | Additive and spectral synthesis                   |
| John Chowning                                | FM synthesis                                      |
| Curtis Roads — *The Computer Music Tutorial* | Wavetable, granular and terrain synthesis         |
| Xavier Serra                                 | Spectral modeling synthesis                       |
| Udo Zölzer — *DAFX*                          | Digital audio processing                          |
| Miller Puckette                              | Computer music and waveform synthesis             |
| Michael McNabb                               | Digital synthesis and waveform interpolation      |

## **62. Open-source research library**

| Resource                                                                                              | Engineering value                          |
| ----------------------------------------------------------------------------------------------------- | ------------------------------------------ |
| [Vital](https://github.com/mtytel/vital?utm_source=chatgpt.com)                                       | Wavetable synthesizer architecture         |
| [Surge XT](https://github.com/surge-synthesizer/surge?utm_source=chatgpt.com)                         | Hybrid oscillators, modulation and filters |
| [Odin 2](https://github.com/TheWaveWarden/odin2?utm_source=chatgpt.com)                               | Multiple oscillator architectures          |
| [Helm](https://github.com/mtytel/helm?utm_source=chatgpt.com)                                         | Synthesizer and modulation design          |
| [Mutable Instruments](https://github.com/pichenettes/eurorack?utm_source=chatgpt.com)                 | Embedded oscillator algorithms             |
| [DaisySP](https://github.com/electro-smith/DaisySP?utm_source=chatgpt.com)                            | Embedded DSP primitives                    |
| [Signalsmith DSP](https://github.com/Signalsmith-Audio/dsp?utm_source=chatgpt.com)                    | DSP mathematics and interpolation          |
| [FAUST](https://github.com/grame-cncm/faust?utm_source=chatgpt.com)                                   | Mathematical DSP implementation            |
| [SuperCollider](https://github.com/supercollider/supercollider?utm_source=chatgpt.com)                | Programmable synthesis                     |
| [Csound](https://github.com/csound/csound?utm_source=chatgpt.com)                                     | Wavetable and experimental synthesis       |
| [SMS Tools](https://github.com/MTG/sms-tools?utm_source=chatgpt.com)                                  | Spectral analysis and resynthesis          |
| [Spectral Audio Signal Processing](https://www.dsprelated.com/freebooks/sasp/?utm_source=chatgpt.com) | Fourier analysis                           |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com) | Interpolation and oscillator mathematics   |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                   | Advanced DSP research                      |
| [CLAP](https://github.com/free-audio/clap?utm_source=chatgpt.com)                                     | Plugin interoperability                    |

These repositories are research starting points. Review their individual licenses before incorporating any source code into our native Zig libraries.

# **Part XXV — Master implementation roadmap**

## **63. Development priorities**

| Phase | Deliverable                            | Priority |
| ----- | -------------------------------------- | -------- |
| 1     | Phase accumulator and waveform library | P0       |
| 2     | Additive waveform generation           | P0       |
| 3     | FFT-based wavetable mipmaps            | P0       |
| 4     | Fractional table interpolation         | P0       |
| 5     | Polyphonic wavetable oscillator        | P0       |
| 6     | Phase and amplitude warping            | P0       |
| 7     | Differential unison                    | P0       |
| 8     | Studio Lab primitive registration      | P0       |
| 9     | Wavetable and harmonic editor          | P1       |
| 10    | Vector and spectral morphing           | P1       |
| 11    | Audio-to-wavetable conversion          | P1       |
| 12    | Phase distortion and formants          | P1       |
| 13    | Terrain synthesis                      | P1       |
| 14    | Wave sequencing                        | P1       |
| 15    | Vintage digital profiles               | P2       |
| 16    | Procedural waveform genetics           | P2       |
| 17    | Granular and spectral hybrids          | P2       |
| 18    | Multidimensional waveform surfaces     | P2       |
| 19    | Reference-audio optimization           | P3       |
| 20    | CLAP, ARM64 and hardware deployment    | Ongoing  |

## **64. First Studio Lab primitive release**

### **MEGA Wave v0.1 — primitive backlog**

0/20

Phase accumulator

Sine oscillator

Additive harmonic generator

Wavetable reader

Harmonic mipmap generator

Frame morph

Phase bend

Phase symmetry

Phase distortion

Wavefolder

Chebyshev waveshaper

Vector mixer

Unison distributor

Terrain function

Terrain oscillator

Formant generator

Spectral morph

Audio cycle extractor

Waveform genome

Wave sequence scheduler

Copy development backlog

# **Part XXVI — The complete MEGA synthesis ecosystem**

We now have the architectural foundations for an unusually comprehensive native synthesis platform.

| Engine        | Fundamental synthesis technology            |
| ------------- | ------------------------------------------- |
| MEGA Analog   | Electrical circuit modeling                 |
| MEGA FM       | Frequency and phase modulation              |
| MEGA Wave     | Wavetable and procedural waveform synthesis |
| MEGA Grain    | Microsound and particle synthesis           |
| MEGA Spectral | Frequency-domain synthesis                  |
| MEGA Additive | Harmonic and partial synthesis              |
| MEGA Tape     | Magnetic memory and nonlinear coloration    |
| MEGA Echo     | Delay and resonant networks                 |
| MEGA Space    | Acoustic simulation                         |
| MEGA Motion   | Programmable modulation                     |
| MEGA Time     | Audio-memory manipulation                   |
| MEGA Dynamics | Envelope and gain processing                |
| MEGA Drive    | Nonlinear circuit processing                |
| Studio Lab    | User-programmable DSP architecture          |

The long-term flagship instrument could be **MEGA Universal**, where every oscillator, filter, envelope, modulator and effect is a replaceable Studio Lab graph.

Users would no longer be limited to the synthesis architectures we choose to ship. They could create their own.

**Implementation status:** The Zig code above consists of original, uncompiled reference prototypes. The oscillator kernels, waveform functions, harmonic generation, terrain mathematics and morphing establish concrete starting points. Production anti-aliasing, mipmap crossfading, audio-rate modulation bandwidth estimation, asset management, polyphony and hardware benchmarks remain unfinished. The commercial research inventory has not been freshly verified, and the module names, capacities and factory library sizes are proposed design decisions.

# **Next project — MEGA Physical**

The next major synthesis technology I would develop is **physical modeling and acoustic instrument synthesis**.

This is the largest synthesis category we have not yet developed into a dedicated universal engine.

| Research target              | Technology to develop                    |
| ---------------------------- | ---------------------------------------- |
| AAS Chromaphone              | Coupled acoustic resonators              |
| AAS String Studio            | Physical string synthesis                |
| AAS Lounge Lizard            | Electric piano modeling                  |
| Modartt Pianoteq             | Physical piano synthesis                 |
| SWAM instruments             | Expressive acoustic modeling             |
| Madrona Labs Kaivo           | Granular physical excitation             |
| Mutable Instruments Rings    | Modal and sympathetic resonance          |
| Mutable Instruments Elements | Exciter-resonator architecture           |
| Ableton Collision            | Mallets and resonant objects             |
| Ableton Tension              | Physical string modeling                 |
| Ableton Electric             | Electric piano synthesis                 |
| Logic Sculpture              | Material-based string synthesis          |
| Yamaha VL1                   | Virtual acoustic wind instruments        |
| Korg Prophecy                | Physical and nonlinear synthesis         |
| Korg Z1                      | Multiple physical modeling architectures |
| Plasmonic                    | Resonant and waveguide synthesis         |

We could develop native Zig primitives for strings, membranes, plates, bells, marimbas, vibraphones, electric pianos, bowed instruments, brass, woodwinds, springs, sympathetic resonators and coupled physical objects.

The particularly exciting opportunity is connecting these physical models to Studio Lab, allowing users to construct imaginary instruments from materials, geometry, excitation methods and acoustic properties rather than simply selecting existing instrument presets.