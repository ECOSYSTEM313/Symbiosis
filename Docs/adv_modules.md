# **MEGA Modular — Vintage & Modern Modular Synthesis Library in Zig**

Rather than building another conventional synthesizer, we should expand **Studio Lab into a comprehensive virtual modular synthesis environment**, drawing from the history of Moog, Buchla, Serge, ARP, EMS and Roland modular systems, alongside modern Eurorack manufacturers.

This is an opportunity to develop synthesis techniques that we haven't fully explored in our analog, FM, wavetable, granular and spectral engines.

The most interesting areas are West Coast synthesis, complex oscillators, function generators, low-pass gates, nonlinear feedback, stochastic modulation, resonator banks, generative sequencing and programmable control-voltage processing.

Every module should be available in three forms:

- A standalone virtual rack module with a custom front panel.
- A low-level DSP primitive accessible through Studio Lab.
- A native Zig library component that developers can embed in instruments and effects.

# **Part I — Modular synthesizer research inventory**

## **1. Historical modular systems**

| Manufacturer | System                  | Engineering targets                                      |
| ------------ | ----------------------- | -------------------------------------------------------- |
| Moog         | System 15, 35, 55       | Transistor ladders, oscillators, fixed filter banks      |
| Buchla       | 100, 200, 200e          | Complex oscillators, wavefolding, low-pass gates         |
| Serge        | Modular Music System    | Slope generators, wave multipliers, nonlinear processing |
| ARP          | 2500, 2600              | Ring modulation, voltage processors, matrix routing      |
| EMS          | VCS3, Synthi AKS        | Pin matrix, trapezoid envelopes, nonlinear feedback      |
| Roland       | System 100M, System 700 | OTA filters, analog sequencing, modulation               |
| Korg         | MS-50, PS series        | Diode filtering, resonator banks                         |
| E-mu         | Modular System          | Precision oscillators, digital control                   |
| Synton       | Fenix                   | Hybrid modular synthesis                                 |
| Wiard        | 300 Series              | Unconventional oscillator and modulation architectures   |
| Doepfer      | A-100                   | Standardized Eurorack utility architecture               |
| Cwejman      | S1 and Eurorack         | Precision analog signal processing                       |
| MOTM         | Modular synthesizers    | High-quality analog circuit design                       |
| Modcan       | A/B Series              | Analog and digital hybrid modules                        |

## **2. Modern Eurorack research targets**

| Manufacturer                 | Reference modules            | Technology                                     |
| ---------------------------- | ---------------------------- | ---------------------------------------------- |
| Mutable Instruments          | Plaits, Braids               | Multi-algorithm digital oscillators            |
| Mutable Instruments          | Rings, Elements              | Modal and physical synthesis                   |
| Mutable Instruments          | Clouds, Beads                | Granular audio processing                      |
| Mutable Instruments          | Marbles                      | Correlated random sequencing                   |
| Mutable Instruments          | Tides                        | Function generation and harmonic modulation    |
| Mutable Instruments          | Stages                       | Programmable segment generators                |
| Mutable Instruments          | Warps                        | Cross-modulation algorithms                    |
| Make Noise                   | Maths, Function              | Universal slope generators                     |
| Make Noise                   | DPO, STO                     | Complex oscillators and waveshaping            |
| Make Noise                   | Morphagene, Phonogene        | Audio memory and microsound                    |
| Make Noise                   | René                         | Cartesian sequencing                           |
| Make Noise                   | Wogglebug                    | Chaotic modulation                             |
| Make Noise                   | QPAS                         | Quad resonant filtering                        |
| Instruō                      | Cs-L, Cš-L                   | Complex oscillator synthesis                   |
| Instruō                      | Arbhar                       | Multilayer granular sampling                   |
| Instruō                      | Lubadh                       | Dual audio-memory systems                      |
| Instruō                      | Scíon                        | Biofeedback-inspired modulation                |
| Intellijel                   | Rubicon, Dixie               | Through-zero FM and precision oscillators      |
| Intellijel                   | Rainmaker                    | Multitap delay and resonant comb networks      |
| Intellijel                   | Metropolix                   | Advanced melodic sequencing                    |
| Intellijel                   | Quadrax                      | Multichannel function generation               |
| Noise Engineering            | Basimilus Iteritas           | Additive percussion and nonlinear synthesis    |
| Noise Engineering            | Manis Iteritas               | Aggressive digital oscillator processing       |
| Noise Engineering            | Loquelic Iteritas            | Complex digital oscillator algorithms          |
| ALM Busy Circuits            | Pamela's Pro Workout         | Programmable clock and modulation              |
| ALM Busy Circuits            | Akemie's Castle              | FM synthesis                                   |
| ALM Busy Circuits            | MFX                          | Compact multi-algorithm effects                |
| Xaoc Devices                 | Batumi                       | Multichannel LFOs                              |
| Xaoc Devices                 | Odessa                       | Additive harmonic synthesis                    |
| Xaoc Devices                 | Leibniz subsystem            | Binary and digital signal processing           |
| Rossum Electro-Music         | Morpheus                     | Multidimensional filter morphing               |
| Rossum Electro-Music         | Assimil8or                   | Multichannel phase-modulated sampling          |
| Rossum Electro-Music         | Panharmonium                 | Spectral resynthesis                           |
| 4ms                          | Spectral Multiband Resonator | Tunable resonator banks                        |
| 4ms                          | Spectral Multiband Processor | Frequency-selective dynamics                   |
| 4ms                          | Dual Looping Delay           | Synchronized audio memory                      |
| Qu-Bit Electronix            | Data Bender                  | Digital audio corruption                       |
| Qu-Bit Electronix            | Chord                        | Polyphonic wavetable synthesis                 |
| Qu-Bit Electronix            | Nautilus                     | Complex spatial delay                          |
| Frap Tools                   | Brenso                       | Complex analog oscillator                      |
| Frap Tools                   | Falistri                     | Function generation                            |
| Frap Tools                   | Fumana                       | Spectral filter-bank processing                |
| Schlappi Engineering         | Angle Grinder                | Quadrature oscillation and nonlinear filtering |
| Schlappi Engineering         | Three Body                   | Multiple interacting digital oscillators       |
| Joranalogue                  | Generate 3                   | Through-zero oscillator modulation             |
| Joranalogue                  | Filter 8                     | Multiphase filtering and oscillation           |
| Joranalogue                  | Orbit 3                      | Chaotic modulation                             |
| Erica Synths                 | Black and Fusion series      | Analog, digital and tube processing            |
| Befaco                       | Rampage                      | Dual slope generation                          |
| Befaco                       | Instrument Interface         | External signal processing                     |
| WMD                          | Crucible, Fracture           | Physical and granular percussion               |
| WMD                          | Performance Mixer            | Modular mixing and routing                     |
| Strymon                      | Magneto                      | Multihead tape-style audio memory              |
| Expert Sleepers              | Disting                      | Multifunction DSP architecture                 |
| Endorphin.es                 | Furthrrrr Generator          | Complex oscillators                            |
| Industrial Music Electronics | Hertz Donut                  | Nonlinear digital oscillators                  |
| Industrial Music Electronics | Piston Honda                 | Wavetable synthesis                            |
| Verbos Electronics           | Complex Oscillator           | West Coast analog synthesis                    |
| Verbos Electronics           | Bark Filter Processor        | Fixed filter-bank processing                   |
| Mannequins                   | Just Friends                 | Interacting function generators                |
| Mannequins                   | Three Sisters                | Coupled filtering                              |
| Bastl Instruments            | Ikarie                       | Stereo filtering and modulation                |
| ADDAC System                 | 112                          | Granular audio memory                          |
| Orthogonal Devices           | ER-301                       | Programmable modular DSP environment           |

This is a preliminary engineering reference catalog rather than a verified current product inventory. The native implementations below are original algorithmic designs inspired by these module families, not reproductions of proprietary firmware.

# **Part II — Master native module collection**

## **3. Proposed modular product families**

| Family              | Modules to develop                                     | Target count |
| ------------------- | ------------------------------------------------------ | ------------ |
| Oscillators         | Complex, quadrature, TZFM, additive, chaotic           | 24           |
| Waveshapers         | Folders, multipliers, rectifiers, nonlinear processors | 16           |
| Filters             | Multimode, morphing, formant, coupled, resonant        | 24           |
| Function generators | Slopes, envelopes, cycling functions                   | 16           |
| Random generators   | Noise, stochastic, correlated, chaotic                 | 16           |
| Sequencers          | Cartesian, probabilistic, generative, polymetric       | 24           |
| Clock utilities     | Division, multiplication, swing, phase                 | 16           |
| CV utilities        | Mixers, logic, quantizers, comparators                 | 24           |
| Physical synthesis  | Strings, membranes, plates, modal objects              | 16           |
| Percussion          | Analog, FM, modal, digital, granular                   | 24           |
| Audio memory        | Looping, sampling, corruption, splicing                | 16           |
| Spectral            | Filter banks, vocoders, resynthesis                    | 16           |
| Effects             | Delay, reverb, modulation, distortion                  | 24           |
| Mixing              | VCAs, crossfaders, spatial mixers, matrix routing      | 16           |
| Analysis            | Scopes, meters, tuning, spectral probes                | 12           |
| **Total proposed**  |                                                        | **284**      |

Many of these can reuse algorithms we have already designed. The new development effort should focus on the distinctive modular synthesis techniques that are still missing.

# **Part III — Modular signal architecture**

## **4. Virtual control-voltage standards**

We should support a virtual electrical environment rather than restricting everything to normalized floating-point signals.

| Signal               | Default virtual range             |
| -------------------- | --------------------------------- |
| Audio                | −5 V to +5 V nominal              |
| Bipolar modulation   | −5 V to +5 V                      |
| Unipolar modulation  | 0–10 V                            |
| Pitch                | 1 V/octave                        |
| Gate                 | 0 V or +5 V                       |
| Trigger              | Short +5 V pulse                  |
| Clock                | Rising-edge events                |
| Normalized parameter | 0–1                               |
| Digital logic        | Boolean                           |
| MIDI                 | Timestamped events                |
| Spectral             | Complex frequency frames          |
| Electrical           | Voltage and current relationships |

These are our internal conventions, not universal hardware standards. Individual modules can declare different ranges.

### `modular_signal.zig`

```zig
pub const SignalKind = enum {
    audio,
    bipolar_cv,
    unipolar_cv,
    pitch_cv,
    gate,
    trigger,
    clock,
    logic,
    midi,
    spectral,
};

pub fn voltsToAudio(volts: f32) f32 {
    return volts * 0.2;
}

pub fn audioToVolts(audio: f32) f32 {
    return audio * 5.0;
}

pub fn pitchToFrequency(
    volts: f64,
    reference_hz: f64,
) f64 {
    return reference_hz * @exp2(volts);
}

pub fn frequencyToPitch(
    frequency: f64,
    reference_hz: f64,
) f64 {
    return @log2(
        @max(frequency, 1e-9) /
        @max(reference_hz, 1e-9),
    );
}
```

Unlike physical hardware, our virtual environment can also expose spectral frames, musical notes, particle data and other structured signals through Studio Lab.

# **Part IV — West Coast synthesis**

## **5. Buchla-inspired complex oscillator**

Research targets: Buchla 259, 261e, Make Noise DPO, Frap Tools Brenso, Instruō Cs-L and Verbos Complex Oscillator.

The complex oscillator is one of the most important modular synthesis architectures.

Instead of generating a harmonically rich sawtooth and removing frequencies with a filter, West Coast synthesis often begins with a simple waveform and adds complexity through modulation and nonlinear transformations.

### **Core mathematics**

\\[ f_c(t)=f_0+\Delta f\sin(2\pi f_mt) \\]

\\[ \phi_c[n+1]= \operatorname{fract} \left(\phi_c[n]+\frac{f_c[n]}{f_s}\right) \\]

\\[ y[n]=F\left(\sin(2\pi\phi_c[n])\right) \\]

Where \\(F\\) is a nonlinear wavefolder.

### `complex_oscillator.zig`

```zig
const std = @import("std");
const tau = 2.0 * std.math.pi;

pub fn fold(x: f64) f64 {
    const p = x + 1.0 -
        4.0 * @floor((x + 1.0) / 4.0);

    return 1.0 - @abs(p - 2.0);
}

pub const ComplexOscillator = struct {
    carrier_phase: f64 = 0.0,
    modulator_phase: f64 = 0.0,

    frequency: f64 = 110.0,
    ratio: f64 = 2.0,

    fm_depth_hz: f64 = 100.0,
    pm_depth_cycles: f64 = 0.0,

    fold_drive: f64 = 2.0,
    fold_modulation: f64 = 0.5,
    symmetry: f64 = 0.0,

    pub fn process(
        self: *ComplexOscillator,
        sample_rate: f64,
    ) [3]f64 {
        const modulator =
            @sin(tau * self.modulator_phase);

        const frequency =
            self.frequency +
            self.fm_depth_hz * modulator;

        const carrier = @sin(
            tau * (
                self.carrier_phase +
                self.pm_depth_cycles * modulator
            ),
        );

        const drive = @max(
            0.0,
            self.fold_drive +
            self.fold_modulation * modulator,
        );

        const shaped = fold(
            carrier * drive + self.symmetry,
        );

        self.carrier_phase +=
            frequency / sample_rate;

        self.modulator_phase +=
            self.frequency * self.ratio /
            sample_rate;

        self.carrier_phase -=
            @floor(self.carrier_phase);

        self.modulator_phase -=
            @floor(self.modulator_phase);

        return .{
            carrier,
            modulator,
            shaped,
        };
    }
};
```

This establishes a generic complex oscillator with through-zero frequency movement, phase modulation and dynamic wavefolding.

The wavefolder and modulation stages require oversampling or other anti-aliasing methods before production use.

## **6. Complex oscillator expansion**

The production module should expose independent outputs and modulation inputs for sine, triangle, saw, pulse, suboscillator, FM, PM, synchronization, fold amount, symmetry, harmonic balance, amplitude modulation and ring modulation.

It should also support replacing either oscillator with any of our existing MEGA Wave, MEGA FM or analog oscillator primitives.

# **Part V — Serge-inspired wave multipliers**

## **7. Multistage wavefolding**

Research targets: Serge Wave Multipliers, Buchla 259, Intellijel Bifold and Joranalogue Fold 6.

A multistage wavefolder produces complex harmonic structures by repeatedly reflecting the waveform when it crosses nonlinear thresholds.

**1× drive**

**2× drive**

**4× drive**

**8× drive**

Ideal mathematical folding at increasing drive levels. Analog wavefolders generally have smoother, circuit-dependent transitions.

## **8. Smooth analog-style folding**

An idealized smooth fold can be constructed using soft rectification.

\\[ R(x)=\sqrt{x^2+\epsilon^2} \\]

\\[ F(x)=x-2R\_+(x-T)+2R\_+(-x-T) \\]

Where:

\\[ R\_+(x)=\frac{x+\sqrt{x^2+\epsilon^2}}2 \\]

```zig
pub fn softPositive(
    x: f64,
    softness: f64,
) f64 {
    const s = @max(softness, 1e-9);

    return 0.5 *
        (x + @sqrt(x * x + s * s));
}

pub fn softFold(
    input: f64,
    threshold: f64,
    softness: f64,
) f64 {
    const t = @max(threshold, 0.001);

    return input -
        2.0 * softPositive(
            input - t, softness,
        ) +
        2.0 * softPositive(
            -input - t, softness,
        );
}

pub fn cascadeFolder(
    input: f64,
    drive: f64,
    thresholds: []const f64,
    softness: f64,
) f64 {
    var x = input * drive;

    for (thresholds) |threshold| {
        x = softFold(
            x, threshold, softness,
        );
    }

    return x;
}
```

This is a behavioral folding model. For faithful Buchla or Serge circuit modeling, we would need to solve the actual diode, transistor and op-amp networks using MEGA Circuit.

# **Part VI — Universal function generators**

## **9. Maths and Serge DUSG-inspired slope generator**

Research targets: Make Noise Maths, Serge Dual Universal Slope Generator, Befaco Rampage, Frap Tools Falistri and Joranalogue Contour 1.

A universal slope generator can function as an envelope, oscillator, slew limiter, portamento generator, clock divider, envelope follower or nonlinear modulation source.

This makes it arguably more useful than a conventional ADSR in a modular environment.

The linear slope equation is:

\\[ \frac{dy}{dt}= \begin{cases} R\_{\mathrm{rise}},&x>y\\\ -R\_{\mathrm{fall}},&x\<y \end{cases} \\]

For exponential movement:

\\[ y[n+1]=x+(y[n]-x)e^{-1/(f_s\tau)} \\]

### `slope_generator.zig`

```zig
const std = @import("std");

pub const SlopeGenerator = struct {
    value: f64 = 0.0,

    rise_seconds: f64 = 0.1,
    fall_seconds: f64 = 0.3,

    curvature: f64 = 0.0,

    pub fn process(
        self: *SlopeGenerator,
        target: f64,
        sample_rate: f64,
    ) f64 {
        const delta = target - self.value;

        const seconds =
            if (delta > 0.0)
                self.rise_seconds
            else
                self.fall_seconds;

        const time = @max(seconds, 1e-6);

        const linear_step =
            1.0 / (sample_rate * time);

        const exponential_step =
            @abs(delta) *
            (1.0 - @exp(
                -1.0 / (sample_rate * time),
            ));

        const curve = std.math.clamp(
            self.curvature, 0.0, 1.0,
        );

        const step =
            linear_step * (1.0 - curve) +
            exponential_step * curve;

        self.value += std.math.clamp(
            delta, -step, step,
        );

        return self.value;
    }
};
```

The rise and fall times here describe normalized linear travel or exponential time constants, depending on curvature. They are not identical envelope-duration definitions.

## **10. Cycling function generator**

```zig
pub const CyclingFunction = struct {
    slope: SlopeGenerator = .{},

    rising: bool = true,
    cycling: bool = true,

    pub fn trigger(
        self: *CyclingFunction,
    ) void {
        self.rising = true;
    }

    pub fn process(
        self: *CyclingFunction,
        sample_rate: f64,
    ) f64 {
        const target: f64 =
            if (self.rising) 1.0 else 0.0;

        const y = self.slope.process(
            target, sample_rate,
        );

        if (self.rising and y >= 0.9999) {
            self.rising = false;
        } else if (
            !self.rising and
            y <= 0.0001 and
            self.cycling
        ) {
            self.rising = true;
        }

        return y;
    }
};
```

### **Function generator laboratory**

Rise

30 ms

Fall

70 ms

Illustrative curvature

1.00

Idealized envelope shape, rather than a numerical simulation of the slope generator above.

## **11. Function generator module family**

| Module              | Function                             |
| ------------------- | ------------------------------------ |
| Universal Slope     | Independent rise and fall            |
| Dual Function       | Two interacting slope generators     |
| Quad Function       | Four independent or linked functions |
| Cycling Envelope    | Envelope functioning as oscillator   |
| Voltage Slew        | Voltage-controlled portamento        |
| Burst Generator     | Multiple triggered cycles            |
| Function Sequencer  | Sequential envelope segments         |
| Quadrature Function | Four phase-offset modulation outputs |
| Harmonic Function   | Related modulation frequencies       |
| Function Swarm      | Interacting modulation populations   |

These modules should support end-of-rise and end-of-cycle triggers so that functions can trigger one another.

# **Part VII — Buchla low-pass gates**

## **12. Optical low-pass gate**

Research targets: Buchla 292, Make Noise Optomix, Make Noise LxD and Natural Gate.

A low-pass gate combines amplitude attenuation with frequency-dependent damping. It produces a characteristic plucked or struck sound because the amplitude and brightness decay together.

A reduced optical model:

\\[ \frac{dL}{dt}= \frac{L\_{\mathrm{target}}-L}{\tau} \\]

\\[ R\_{\mathrm{LDR}}= K(L+\epsilon)^{-\gamma} \\]

For a simple RC filter:

\\[ f_c=\frac1{2\pi RC} \\]

### `lowpass_gate.zig`

```zig
const std = @import("std");

pub const LowpassGate = struct {
    light: f64 = 0.0,
    filter_state: f64 = 0.0,

    attack: f64 = 0.002,
    release: f64 = 0.15,

    minimum_cutoff: f64 = 30.0,
    maximum_cutoff: f64 = 18000.0,

    brightness_curve: f64 = 1.4,
    amplitude_curve: f64 = 0.8,

    pub fn process(
        self: *LowpassGate,
        input: f64,
        control: f64,
        sample_rate: f64,
    ) f64 {
        const target = std.math.clamp(
            control, 0.0, 1.0,
        );

        const time =
            if (target > self.light)
                self.attack
            else
                self.release;

        const a = @exp(
            -1.0 /
            (sample_rate * @max(time, 1e-6)),
        );

        self.light =
            target + a * (self.light - target);

        const brightness = std.math.pow(
            f64,
            self.light,
            self.brightness_curve,
        );

        const cutoff = @min(
            sample_rate * 0.45,
            self.minimum_cutoff +
            brightness *
            (self.maximum_cutoff -
                self.minimum_cutoff),
        );

        const coefficient = @exp(
            -2.0 * std.math.pi *
            cutoff / sample_rate,
        );

        self.filter_state =
            input + coefficient *
            (self.filter_state - input);

        const gain = std.math.pow(
            f64,
            self.light,
            self.amplitude_curve,
        );

        return self.filter_state * gain;
    }
};
```

This is a functional low-pass gate approximation. A more advanced version should use multiple optical memory states and circuit-specific filtering.

### **Additional modes**

| Mode     | Processing                          |
| -------- | ----------------------------------- |
| VCA      | Amplitude only                      |
| VCF      | Brightness only                     |
| Combined | Amplitude and brightness            |
| Strike   | Short excitation with optical decay |
| Damp     | External damping control            |
| Vintage  | Slow optical memory                 |
| Modern   | Fast electronic response            |
| Dual     | Two interacting low-pass gates      |

# **Part VIII — Stochastic and chaotic synthesis**

## **13. Buchla Source of Uncertainty**

Research targets: Buchla 266, Make Noise Wogglebug, Mutable Instruments Marbles and Verbos Random Sampling.

We should build a universal random modulation engine rather than treating randomness as a single noise generator.

| Random process     | Application                  |
| ------------------ | ---------------------------- |
| White noise        | Independent random values    |
| Pink noise         | Frequency-weighted noise     |
| Brownian motion    | Wandering modulation         |
| Gaussian noise     | Component variation          |
| Sample-and-hold    | Stepped modulation           |
| Track-and-hold     | Gated continuous modulation  |
| Random walk        | Melodic and timbral drift    |
| Poisson process    | Irregular trigger generation |
| Ornstein–Uhlenbeck | Mean-reverting drift         |
| Markov chain       | State-dependent randomness   |
| Logistic map       | Deterministic chaos          |
| Lorenz attractor   | Multidimensional modulation  |
| Rössler attractor  | Chaotic trajectories         |
| Correlated random  | Related modulation channels  |
| Repeating random   | Loopable generative patterns |

## **14. Deterministic random-number generator**

```zig
pub const Random = struct {
    state: u64 = 0x123456789ABCDEF,

    pub fn uniform(self: *Random) f64 {
        var x = self.state;

        if (x == 0)
            x = 1;

        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;

        self.state = x;

        return @as(
            f64,
            @floatFromInt(x >> 11),
        ) / 9007199254740992.0;
    }

    pub fn bipolar(self: *Random) f64 {
        return 2.0 * self.uniform() - 1.0;
    }

    pub fn gaussian(self: *Random) f64 {
        const u = @max(
            self.uniform(), 1e-12,
        );

        const v = self.uniform();

        return @sqrt(-2.0 * @log(u)) *
            @cos(6.283185307179586 * v);
    }
};
```

Every module should support deterministic seeds so that projects and offline renders can reproduce their random behavior.

## **15. Mean-reverting random modulation**

Unlike an unrestricted random walk, an Ornstein–Uhlenbeck process tends to return toward its mean.

\\[ dX=\theta(\mu-X)dt+\sigma dW \\]

Its exact discrete update is:

\\[ X\_{n+1}= \mu+(X_n-\mu)e^{-\theta dt} +\sigma \sqrt{\frac{1-e^{-2\theta dt}}{2\theta}}Z \\]

### `random_drift.zig`

```zig
pub const RandomDrift = struct {
    value: f64 = 0.0,

    mean: f64 = 0.0,
    reversion: f64 = 0.5,
    volatility: f64 = 0.2,

    rng: Random = .{},

    pub fn process(
        self: *RandomDrift,
        dt: f64,
    ) f64 {
        const theta =
            @max(self.reversion, 1e-6);

        const a = @exp(-theta * dt);

        const variance =
            @max(0.0,
                (1.0 - a * a) /
                (2.0 * theta));

        self.value =
            self.mean +
            a * (self.value - self.mean) +
            self.volatility *
            @sqrt(variance) *
            self.rng.gaussian();

        return self.value;
    }
};
```

Applications include analog oscillator drift, slowly evolving modulation, tape instability, random stereo movement and humanized sequencers.

## **16. Logistic chaos**

\\[ x\_{n+1}=rx_n(1-x_n) \\]

As \\(r\\) approaches 4, the system exhibits increasingly complex behavior.

```zig
pub const LogisticMap = struct {
    state: f64 = 0.371,

    parameter: f64 = 3.85,

    pub fn step(
        self: *LogisticMap,
    ) f64 {
        const r = @max(
            0.0,
            @min(4.0, self.parameter),
        );

        self.state =
            r * self.state *
            (1.0 - self.state);

        return 2.0 * self.state - 1.0;
    }
};
```

## **17. Lorenz attractor module**

Research targets: Joranalogue Orbit 3 and experimental chaos synthesizers.

\\[ \dot{x}=\sigma(y-x) \\]

\\[ \dot{y}=x(\rho-z)-y \\]

\\[ \dot{z}=xy-\beta z \\]

Projected Lorenz attractor: three interacting continuous states can become three related modulation outputs.

### `lorenz.zig`

```zig
pub const Vec3 = @Vector(3, f64);

pub const Lorenz = struct {
    state: Vec3 = .{ 0.1, 0.0, 0.0 },

    sigma: f64 = 10.0,
    rho: f64 = 28.0,
    beta: f64 = 8.0 / 3.0,

    fn derivative(
        self: *const Lorenz,
        p: Vec3,
    ) Vec3 {
        return .{
            self.sigma * (p[1] - p[0]),

            p[0] * (self.rho - p[2]) -
                p[1],

            p[0] * p[1] -
                self.beta * p[2],
        };
    }

    pub fn step(
        self: *Lorenz,
        dt: f64,
    ) Vec3 {
        const h = @max(
            0.0, @min(dt, 0.005),
        );

        const half: Vec3 = @splat(h * 0.5);
        const full: Vec3 = @splat(h);

        const k1 = self.derivative(self.state);

        const k2 = self.derivative(
            self.state + half * k1,
        );

        const k3 = self.derivative(
            self.state + half * k2,
        );

        const k4 = self.derivative(
            self.state + full * k3,
        );

        const two: Vec3 = @splat(2.0);
        const sixth: Vec3 = @splat(h / 6.0);

        self.state += sixth *
            (k1 + two * k2 + two * k3 + k4);

        return self.state;
    }
};
```

The three outputs can independently modulate oscillator pitch, filter cutoff and stereo position while remaining mathematically related.

# **Part IX — Mutable Instruments Marbles-inspired generation**

## **18. Correlated random sequencing**

The important idea behind this family of modules is not merely generating random notes. It is controlling the relationship between randomness, repetition and musical structure.

We should support repeatable random sequences, adjustable probability, pitch quantization, clock jitter, rhythmic variation and related CV channels.

### `random_memory.zig`

```zig
pub fn RandomMemory(
    comptime Capacity: usize,
) type {
    if (Capacity == 0)
        @compileError("Empty random memory");

    return struct {
        const Self = @This();

        memory: [Capacity]f64 =
            [_]f64{0.0} ** Capacity,

        index: usize = 0,

        mutation_probability: f64 = 0.25,

        rng: Random = .{},

        pub fn initialize(
            self: *Self,
        ) void {
            for (&self.memory) |*value|
                value.* = self.rng.uniform();
        }

        pub fn step(
            self: *Self,
        ) f64 {
            if (self.rng.uniform() <
                self.mutation_probability)
            {
                self.memory[self.index] =
                    self.rng.uniform();
            }

            const output =
                self.memory[self.index];

            self.index =
                (self.index + 1) % Capacity;

            return output;
        }
    };
}
```

At zero mutation, the sequence repeats exactly. At full mutation, it generates new random values on every step.

Connect this to our harmony engine to produce scale-locked evolving sequences.

# **Part X — Cartesian and multidimensional sequencers**

## **19. René-inspired Cartesian sequencing**

Traditional sequencers move along a single dimension. Cartesian sequencing allows independent movement across X and Y coordinates.

\\[ i=x+Wy \\]

Where \\(W\\) is the width of the sequence grid.

### **MEGA Cartesian — 4 × 4 pitch grid**

0,00

1,03

2,07

3,010

0,112

1,17

2,13

3,10

0,25

1,28

2,212

3,215

0,37

1,310

2,314

3,319

Clock X

Clock Y

Current pitch offset

### **0 semitones**

Tap a cell to change its pitch. Independent X and Y clocks move through the grid.Export sequence

### `cartesian_sequencer.zig`

```zig
pub const Step = struct {
    pitch: i16 = 0,
    gate: bool = true,
    velocity: f32 = 1.0,
    probability: f32 = 1.0,
};

pub fn Cartesian(
    comptime Width: usize,
    comptime Height: usize,
) type {
    if (Width == 0 or Height == 0)
        @compileError("Invalid grid");

    return struct {
        const Self = @This();

        steps: [Width * Height]Step =
            [_]Step{.{}} ** (Width * Height),

        x: usize = 0,
        y: usize = 0,

        pub fn clockX(self: *Self) void {
            self.x = (self.x + 1) % Width;
        }

        pub fn clockY(self: *Self) void {
            self.y = (self.y + 1) % Height;
        }

        pub fn current(
            self: *const Self,
        ) Step {
            return self.steps[
                self.x + self.y * Width
            ];
        }
    };
}
```

## **20. Three-dimensional sequencing**

We can extend Cartesian sequencing into a 3D musical grid.

\\[ i=x+W(y+Hz) \\]

A 4×4×4 sequencer contains 64 positions. Each axis could be driven by an independent clock, envelope, random process or MIDI event.

This would connect particularly well to our Torus harmony engine.

| Dimension | Musical interpretation         |
| --------- | ------------------------------ |
| X         | Scale degree                   |
| Y         | Octave or chord                |
| Z         | Rhythmic variation             |
| W         | Timbre or instrument selection |

The result could be a multidimensional generative composition module rather than simply another step sequencer.

# **Part XI — Advanced clock and rhythm modules**

## **21. Pamela-inspired programmable modulation**

Research targets: Pamela's Pro Workout, 4ms Quad Clock Distributor, Tempi, Batumi and Metropolix.

The clock engine should generate synchronized triggers, gates, envelopes, LFOs and probabilistic patterns from one master transport.

For a clock ratio \\(r\\):

\\[ f\_{\mathrm{clock}}= \frac{BPM}{60}r \\]

### `clock_lane.zig`

```zig
pub const ClockLane = struct {
    phase: f64 = 0.0,

    ratio: f64 = 1.0,
    probability: f64 = 1.0,

    rng: Random = .{},

    pub fn process(
        self: *ClockLane,
        bpm: f64,
        sample_rate: f64,
    ) bool {
        const increment = @max(
            0.0,
            @min(
                1.0,
                bpm * self.ratio /
                (60.0 * sample_rate),
            ),
        );

        self.phase += increment;

        if (self.phase >= 1.0) {
            self.phase -= @floor(self.phase);

            return self.rng.uniform() <
                self.probability;
        }

        return false;
    }
};
```

This is a basic free-running clock lane. Production synchronization should derive phase from the DAW's sample-accurate tempo map, including transport seeks and loop boundaries.

## **22. Euclidean rhythm generator**

```zig
pub fn euclidean(
    step: u32,
    length: u32,
    pulses: u32,
    rotation: u32,
) bool {
    if (length == 0)
        return false;

    const p: u64 = @min(pulses, length);
    const n: u64 = length;

    const i =
        (@as(u64, step) + rotation) % n;

    return ((i + 1) * p) / n !=
        (i * p) / n;
}
```

### **Rhythm examples**

Four-on-the-floor

E(4,16)

Tresillo

E(3,8)

Five-pulse pattern

E(5,16)

Dense percussion

E(7,16)

Polymetric pattern

E(5,12)

## **23. Clock module inventory**

| Module            | Capability                             |
| ----------------- | -------------------------------------- |
| Master Clock      | DAW and external clock synchronization |
| Clock Divider     | Integer subdivisions                   |
| Clock Multiplier  | Faster subdivisions                    |
| Rational Clock    | Arbitrary ratios                       |
| Swing Clock       | Alternating timing offsets             |
| Groove Clock      | User-defined timing templates          |
| Euclidean Clock   | Distributed trigger patterns           |
| Burst Clock       | Multiple events per trigger            |
| Probability Clock | Conditional events                     |
| Phase Clock       | Phase-offset modulation                |
| Polymetric Clock  | Independent lane lengths               |
| Random Clock      | Stochastic timing                      |
| Clock Matrix      | Interconnected clock routing           |
| Fractal Clock     | Nested rhythmic subdivisions           |
| Harmonic Clock    | Frequency-related clocks               |
| Clock Morph       | Transition between rhythmic structures |

# **Part XII — Multimode and morphing filters**

## **24. Joranalogue Filter 8-inspired multiphase filter**

A cascade of four one-pole filters can produce several simultaneous filter responses.

For ideal linear stages:

\\[ H(s)=\frac{1}{(1+s/\omega_c)^4} \\]

Intermediate stage outputs provide different slopes.

| Output               | Response              |
| -------------------- | --------------------- |
| Stage 1              | 6 dB/octave low-pass  |
| Stage 2              | 12 dB/octave low-pass |
| Stage 3              | 18 dB/octave low-pass |
| Stage 4              | 24 dB/octave low-pass |
| Weighted combination | Band-pass             |
| Binomial combination | High-pass             |
| Phase combinations   | Allpass and notch     |

### `multiphase_filter.zig`

```zig
const std = @import("std");

pub const MultiPhaseFilter = struct {
    state: [4]f64 = .{ 0, 0, 0, 0 },

    g: f64 = 0.1,

    pub fn configure(
        self: *MultiPhaseFilter,
        cutoff: f64,
        sample_rate: f64,
    ) void {
        const f = std.math.clamp(
            cutoff, 1.0, sample_rate * 0.45,
        );

        const t = @tan(
            std.math.pi * f / sample_rate,
        );

        self.g = t / (1.0 + t);
    }

    pub fn process(
        self: *MultiPhaseFilter,
        input: f64,
    ) [8]f64 {
        var x = input;
        var y: [4]f64 = undefined;

        for (&self.state, 0..) |*s, i| {
            const v = self.g * (x - s.*);

            y[i] = v + s.*;

            s.* = y[i] + v;

            x = y[i];
        }

        const hp4 =
            input -
            4.0 * y[0] +
            6.0 * y[1] -
            4.0 * y[2] +
            y[3];

        const ap4 =
            input -
            8.0 * y[0] +
            24.0 * y[1] -
            32.0 * y[2] +
            16.0 * y[3];

        return .{
            y[0],
            y[1],
            y[2],
            y[3],
            hp4,
            y[0] - y[1],
            y[1] - y[2],
            ap4,
        };
    }
};
```

This is a linear TPT filter cascade with simultaneous outputs, not a complete Filter 8 emulation. Resonance, self-oscillation and nonlinear feedback are additional development tasks.

# **Part XIII — Rossum Morpheus-inspired filter morphing**

## **25. Multidimensional filter surfaces**

Rather than morphing only between low-pass, band-pass and high-pass responses, we could construct entire filter-response spaces.

A filter response becomes:

\\[ H(f,x,y,z) \\]

Where the three coordinates select different resonant structures.

Imagine eight filter configurations located at the corners of a cube.

Original filter cube concept. Each corner represents a different prepared filter response.

### **Trilinear interpolation**

```zig
pub fn morphCube(
    outputs: [8]f64,
    x: f64,
    y: f64,
    z: f64,
) f64 {
    const a = @max(0.0, @min(1.0, x));
    const b = @max(0.0, @min(1.0, y));
    const c = @max(0.0, @min(1.0, z));

    var result: f64 = 0.0;

    for (outputs, 0..) |output, i| {
        const wx =
            if (i & 1 != 0) a else 1.0 - a;

        const wy =
            if (i & 2 != 0) b else 1.0 - b;

        const wz =
            if (i & 4 != 0) c else 1.0 - c;

        result += output * wx * wy * wz;
    }

    return result;
}
```

This first approach interpolates outputs from eight independently stable filters.

A more efficient production engine could interpolate pole frequencies, damping and gains, but it must preserve stability. Directly interpolating arbitrary high-order IIR coefficients is not generally safe.

# **Part XIV — Fixed filter banks and spectral processing**

## **26. Moog 914 and Buchla 296-inspired filter banks**

Research targets: Moog 914, Buchla 296, Serge Resonant EQ, Verbos Bark Filter Processor, Frap Tools Fumana and 4ms Spectral Multiband Resonator.

A fixed filter bank divides the signal into multiple resonant frequency regions.

A programmable version could support 8, 12, 16, 24, 32 or 64 bands.

### **Resonator mathematics**

\\[ y[n]= b x[n]+ 2r\cos(\omega)y[n-1] -r^2y[n-2] \\]

\\[ r=e^{-6.9078/(f_sT\_{60})} \\]

### `resonator.zig`

```zig
const std = @import("std");

pub const Resonator = struct {
    y1: f64 = 0.0,
    y2: f64 = 0.0,

    a1: f64 = 0.0,
    a2: f64 = 0.0,

    gain: f64 = 0.01,

    pub fn configure(
        self: *Resonator,
        frequency: f64,
        decay: f64,
        sample_rate: f64,
    ) void {
        const f = std.math.clamp(
            frequency,
            1.0,
            sample_rate * 0.45,
        );

        const r = @exp(
            -6.907755278982137 /
            (sample_rate * @max(decay, 0.001)),
        );

        self.a1 =
            2.0 * r *
            @cos(
                2.0 * std.math.pi *
                f / sample_rate,
            );

        self.a2 = -r * r;
    }

    pub fn process(
        self: *Resonator,
        input: f64,
    ) f64 {
        const y =
            self.gain * input +
            self.a1 * self.y1 +
            self.a2 * self.y2;

        self.y2 = self.y1;
        self.y1 = y;

        return y;
    }
};
```

## **27. Programmable resonator bank**

```zig
pub fn ResonatorBank(
    comptime Bands: usize,
) type {
    return struct {
        const Self = @This();

        resonators: [Bands]Resonator =
            [_]Resonator{.{}} ** Bands,

        levels: [Bands]f64 =
            [_]f64{1.0} ** Bands,

        pub fn process(
            self: *Self,
            input: f64,
        ) f64 {
            var output: f64 = 0.0;

            for (
                &self.resonators,
                self.levels,
            ) |*resonator, level| {
                output +=
                    resonator.process(input) *
                    level;
            }

            return output;
        }
    };
}
```

The resonator excitation gain must be calibrated for frequency and decay time. A bank of resonators is also not necessarily a complementary crossover bank.

### **Advanced filter-bank modes**

| Mode              | Application                      |
| ----------------- | -------------------------------- |
| Fixed frequency   | Vintage spectral shaping         |
| Musical           | Scale-tuned resonances           |
| Chord             | Resonators tuned to chord notes  |
| Harmonic          | Integer-related resonances       |
| Inharmonic        | Bells and metallic sounds        |
| Formant           | Vocal synthesis                  |
| Bark              | Perceptual frequency bands       |
| ERB               | Auditory filter modeling         |
| Spectral transfer | Vocoding                         |
| Dynamic           | Independent band envelopes       |
| Spatial           | Different pan positions per band |
| Feedback          | Interacting resonator networks   |

This is also an ideal bridge into our future MEGA Physical engine.

# **Part XV — Modern digital percussion**

## **28. Noise Engineering-inspired percussion oscillator**

Research targets: Basimilus Iteritas, Manis Iteritas, BIA Alia and similar digital percussion modules.

The fundamental architecture combines multiple oscillators with independent amplitude envelopes, harmonic or inharmonic frequency distributions and nonlinear processing.

\\[ y(t)= F\left( \sum\_{i=1}^{N} A_i e^{-t/\tau_i} \sin(2\pi f_it+\phi_i) \right) \\]

### `percussion_voice.zig`

```zig
const std = @import("std");

pub const Partial = struct {
    phase: f64 = 0.0,
    amplitude: f64 = 0.0,
    ratio: f64 = 1.0,
    decay: f64 = 0.1,
};

pub fn Percussion(
    comptime Partials: usize,
) type {
    return struct {
        const Self = @This();

        partials: [Partials]Partial =
            [_]Partial{.{}} ** Partials,

        frequency: f64 = 55.0,

        pitch_envelope: f64 = 0.0,
        pitch_decay: f64 = 0.025,

        fold_drive: f64 = 1.5,

        pub fn trigger(
            self: *Self,
            velocity: f64,
        ) void {
            self.pitch_envelope = 2.0;

            for (&self.partials) |*p| {
                p.amplitude = velocity;
                p.phase = 0.0;
            }
        }

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) f64 {
            const fundamental =
                self.frequency *
                @exp2(self.pitch_envelope);

            self.pitch_envelope *= @exp(
                -1.0 /
                (sample_rate *
                    @max(self.pitch_decay, 1e-6)),
            );

            var output: f64 = 0.0;

            for (&self.partials) |*p| {
                const frequency =
                    fundamental * p.ratio;

                if (frequency <
                    sample_rate * 0.45)
                {
                    output += p.amplitude *
                        @sin(
                            2.0 * std.math.pi *
                            p.phase,
                        );
                }

                p.phase +=
                    frequency / sample_rate;

                p.phase -= @floor(p.phase);

                p.amplitude *= @exp(
                    -1.0 /
                    (sample_rate *
                        @max(p.decay, 1e-6)),
                );
            }

            return fold(
                output * self.fold_drive,
            );
        }
    };
}
```

Configure the partial ratios and decay times before use. The default configuration contains identical partials, so meaningful percussion presets require individual settings.

### **Percussion configurations**

| Instrument      | Fundamental | Partial ratios            | Decay character       |
| --------------- | ----------- | ------------------------- | --------------------- |
| Deep kick       | 48 Hz       | 1, 2, 3                   | Long fundamental      |
| Electro kick    | 65 Hz       | 1, 1.5, 3                 | Short metallic attack |
| Metallic snare  | 180 Hz      | 1, 1.47, 2.31, 4.19       | Mixed decay           |
| Cowbell         | 540 Hz      | 1, 1.48                   | Medium                |
| FM tom          | 110 Hz      | 1, 2.1, 3.7               | Descending pitch      |
| Industrial drum | 90 Hz       | 1, 2.73, 5.13, 7.41       | Inharmonic            |
| Cymbal          | 300 Hz      | 1, 1.41, 2.17, 3.93, 6.21 | Long upper partials   |
| Laser           | 220 Hz      | 1, 2, 5                   | Fast pitch sweep      |

These are original starting parameters rather than measured hardware presets.

# **Part XVI — Quadrature and multiphase oscillators**

## **29. Quadrature oscillator**

Research targets: Buchla 281-related function architectures, Joranalogue Filter 8, Batumi and quadrature modulation modules.

A quadrature oscillator provides four signals separated by 90 degrees.

\\[ x_k(t)= \sin\left(2\pi ft+\frac{k\pi}{2}\right) \\]

### `quadrature.zig`

```zig
const std = @import("std");

pub const Quadrature = struct {
    phase: f64 = 0.0,
    frequency: f64 = 1.0,

    pub fn process(
        self: *Quadrature,
        sample_rate: f64,
    ) [4]f64 {
        const angle =
            2.0 * std.math.pi * self.phase;

        const s = @sin(angle);
        const c = @cos(angle);

        self.phase +=
            self.frequency / sample_rate;

        self.phase -= @floor(self.phase);

        return .{ s, c, -s, -c };
    }
};
```

━ 0°━ 90°━ 180°━ 270°

Applications include four-channel panning, stereo chorus, frequency shifting, vector synthesis, sequential modulation and rotating filter networks.

# **Part XVII — Digital logic and binary synthesis**

## **30. Xaoc Leibniz-inspired digital subsystem**

This is a particularly interesting direction for Studio Lab because software can expose individual bits without requiring separate hardware.

Convert an audio or CV signal into a binary representation, manipulate the bits and convert it back.

### `binary_processor.zig`

```zig
const std = @import("std");

pub fn encode(input: f64) u8 {
    const x = std.math.clamp(
        input, -1.0, 1.0,
    );

    return @intFromFloat(
        @round((x + 1.0) * 127.5),
    );
}

pub fn decode(input: u8) f64 {
    return @as(
        f64,
        @floatFromInt(input),
    ) / 127.5 - 1.0;
}

pub fn reverseBits(input: u8) u8 {
    return @bitReverse(input);
}

pub fn grayCode(input: u8) u8 {
    return input ^ (input >> 1);
}

pub fn rotateBits(
    input: u8,
    amount: u3,
) u8 {
    if (amount == 0)
        return input;

    const inverse: u3 =
        @intCast(8 - @as(u4, amount));

    return (input << amount) |
        (input >> inverse);
}
```

## **31. Binary processing laboratory**

### **MEGA Binary — 8-bit signal processor**

1

0

1

0

1

1

0

1

| Unsigned value | 173    |
| -------------- | ------ |
| Bipolar audio  | 0.3569 |
| Bit reversed   | 181    |
| Gray code      | 251    |
| XOR 0x55       | 248    |
| Inverted       | 82     |

Toggle individual bits to inspect their effect on the encoded signal.

### **Proposed binary modules**

| Module           | Processing                              |
| ---------------- | --------------------------------------- |
| Binary Encoder   | Audio to digital bits                   |
| Binary Decoder   | Digital bits to audio                   |
| Bit Router       | Rearrange bit positions                 |
| Bit Mask         | Enable or disable selected bits         |
| XOR Processor    | Digital cross-modulation                |
| Gray Encoder     | Gray-code transformation                |
| Shift Register   | Clocked binary memory                   |
| LFSR             | Pseudorandom sequences                  |
| Binary Counter   | Digital rhythm generation               |
| Bit Terrain      | Binary patterns as waveform surfaces    |
| Binary Sequencer | Digital-state composition               |
| Bit Genetics     | Evolving digital signal transformations |

These would be excellent for electro percussion, experimental synthesis and raw digital textures.

# **Part XVIII — Audio corruption and memory manipulation**

## **32. Data Bender-inspired processing**

Research targets: Qu-Bit Data Bender, Make Noise Morphagene, Instruō Lubadh and Unfiltered Audio Sandman.

We can expose audio memory itself as a programmable synthesis object.

| Operation         | Effect                        |
| ----------------- | ----------------------------- |
| Address offset    | Read different memory regions |
| Address reverse   | Reverse playback              |
| Address repeat    | Stutter                       |
| Address quantize  | Stepped playback              |
| Address scramble  | Randomized fragments          |
| Bit flip          | Digital corruption            |
| Buffer freeze     | Hold recorded memory          |
| Buffer splice     | Rearrange recorded sections   |
| Buffer overwrite  | Replace selected regions      |
| Clock reduction   | Sample-rate degradation       |
| Playback mutation | Randomized read rates         |
| Recursive memory  | Record processed output       |

### `memory_address.zig`

```zig
pub const AddressMode = enum {
    forward,
    reverse,
    repeat,
    quantized,
    xor_scramble,
};

pub fn mapAddress(
    index: usize,
    length: usize,
    mode: AddressMode,
    parameter: usize,
) usize {
    if (length == 0)
        return 0;

    const i = index % length;

    return switch (mode) {
        .forward => i,

        .reverse => length - 1 - i,

        .repeat =>
            i % @max(
                1, @min(parameter, length),
            ),

        .quantized => blk: {
            const step = @max(parameter, 1);

            break :blk (i / step) * step;
        },

        .xor_scramble =>
            (i ^ parameter) % length,
    };
}
```

The complete module should use immutable capture regions or safe circular-buffer history validation. Address jumps need short crossfades unless raw digital discontinuities are explicitly desired.

# **Part XIX — Modular utility processors**

Utility modules are less glamorous than oscillators, but they are what make complex modular systems possible.

## **33. Voltage-controlled crossfader**

\\[ y=(1-m)x_1+mx_2 \\]

```zig
pub fn crossfade(
    a: f64,
    b: f64,
    amount: f64,
) f64 {
    const m = @max(
        0.0, @min(1.0, amount),
    );

    return a + m * (b - a);
}
```

## **34. Polarizer and attenuverter**

```zig
pub fn attenuvert(
    input: f64,
    amount: f64,
    offset: f64,
) f64 {
    return input * amount + offset;
}
```

## **35. Analog logic**

Analog logic modules use continuous voltages instead of Boolean values.

\\[ OR(a,b)=\max(a,b) \\]

\\[ AND(a,b)=\min(a,b) \\]

```zig
pub fn analogLogic(
    a: f64,
    b: f64,
) [4]f64 {
    return .{
        @max(a, b),
        @min(a, b),
        @abs(a - b),
        -a,
    };
}
```

These represent maximum, minimum, absolute difference and inversion.

## **36. Schmitt trigger**

A Schmitt trigger introduces hysteresis so that noisy signals do not repeatedly cross a single threshold.

```zig
pub const Schmitt = struct {
    high: bool = false,

    upper: f64 = 2.0,
    lower: f64 = 0.8,

    pub fn process(
        self: *Schmitt,
        input: f64,
    ) bool {
        if (!self.high and
            input >= self.upper)
        {
            self.high = true;
        } else if (
            self.high and
            input <= self.lower
        ) {
            self.high = false;
        }

        return self.high;
    }
};
```

## **37. Sample-and-hold**

```zig
pub const SampleHold = struct {
    held: f64 = 0.0,
    previous_gate: bool = false,

    pub fn process(
        self: *SampleHold,
        input: f64,
        gate: bool,
    ) f64 {
        if (gate and !self.previous_gate)
            self.held = input;

        self.previous_gate = gate;

        return self.held;
    }
};
```

## **38. Voltage-controlled matrix mixer**

\\[ \mathbf y=\mathbf A\mathbf x \\]

```zig
pub fn MatrixMixer(
    comptime Inputs: usize,
    comptime Outputs: usize,
) type {
    return struct {
        const Self = @This();

        coefficients: [Outputs][Inputs]f64 =
            [_][Inputs]f64{
                [_]f64{0.0} ** Inputs,
            } ** Outputs,

        pub fn process(
            self: *const Self,
            input: [Inputs]f64,
        ) [Outputs]f64 {
            var output: [Outputs]f64 =
                [_]f64{0.0} ** Outputs;

            for (0..Outputs) |o| {
                for (0..Inputs) |i| {
                    output[o] +=
                        self.coefficients[o][i] *
                        input[i];
                }
            }

            return output;
        }
    };
}
```

The matrix mixer can process audio, CV or modulation signals, provided the units and rates are compatible.

Feedback connections require separate stability analysis.

## **39. Master utility collection**

| Module            | Function                           |
| ----------------- | ---------------------------------- |
| Attenuator        | Scale voltage                      |
| Attenuverter      | Scale and invert                   |
| Offset            | Add constant voltage               |
| VCA               | Voltage-controlled gain            |
| Ring modulator    | Bipolar multiplication             |
| Rectifier         | Full-wave or half-wave             |
| Comparator        | Threshold detection                |
| Schmitt trigger   | Hysteretic comparison              |
| Sample-and-hold   | Capture signal on trigger          |
| Track-and-hold    | Follow signal while gate is active |
| Slew limiter      | Limit signal movement              |
| Crossfader        | Interpolate two signals            |
| Sequential switch | Cycle through sources              |
| Voltage switch    | Select source by CV                |
| Logic             | Boolean operations                 |
| Analog logic      | Continuous min/max                 |
| Quantizer         | Musical pitch mapping              |
| Window comparator | Detect voltage range               |
| Multiplier        | Multiply multiple signals          |
| Divider           | Mathematical division              |
| Matrix mixer      | Arbitrary signal routing           |
| Precision adder   | Combine pitch voltages             |
| Voltage memory    | Store control states               |
| Probability gate  | Randomized event routing           |

# **Part XX — A universal multi-algorithm oscillator**

## **40. Mutable Instruments Plaits-inspired architecture**

Rather than recreating Plaits firmware, we should develop our own multi-algorithm oscillator using the engines we have already designed.

| Engine                | Synthesis method               |
| --------------------- | ------------------------------ |
| 01 — Analog           | Virtual analog oscillator pair |
| 02 — Complex          | FM and wavefolding             |
| 03 — Wavetable        | Band-limited table synthesis   |
| 04 — Additive         | Harmonic bank                  |
| 05 — FM               | Multioperator modulation       |
| 06 — Phase Distortion | Nonlinear phase mapping        |
| 07 — Formant          | Vocal spectral synthesis       |
| 08 — Terrain          | Mathematical surfaces          |
| 09 — Chaos            | Nonlinear dynamical system     |
| 10 — Pulsar           | Windowed waveform packets      |
| 11 — Granular         | Sample-based microsound        |
| 12 — Chord            | Harmonic oscillator population |
| 13 — Swarm            | Detuned oscillator particles   |
| 14 — Modal            | Excited resonator bank         |
| 15 — String           | Digital waveguide              |
| 16 — Membrane         | Percussive physical model      |
| 17 — Metallic         | Inharmonic additive synthesis  |
| 18 — Noise            | Filtered stochastic synthesis  |
| 19 — Kick             | Pitch-envelope percussion      |
| 20 — Snare            | Noise and modal hybrid         |
| 21 — Hi-hat           | Metallic oscillator network    |
| 22 — Binary           | Digital logic synthesis        |
| 23 — Spectral         | Partial-based resynthesis      |
| 24 — Custom           | User-defined Studio Lab graph  |

Every algorithm could expose a standardized set of macro controls.

```zig
pub const MacroParameters = struct {
    pitch_hz: f64 = 110.0,

    harmonics: f32 = 0.5,
    timbre: f32 = 0.5,
    morph: f32 = 0.5,

    decay: f32 = 0.5,
    modulation: f32 = 0.0,

    level: f32 = 1.0,
};
```

The macros have algorithm-specific mappings. For example, `harmonics` might control FM ratio in one engine and partial distribution in another.

This could become **MEGA Macro**, a universal oscillator with expandable synthesis algorithms.

# **Part XXI — Native modular rack concept**

## **41. Factory module lineup**

Original eight-module rack concept for the native DAW. Modules can expose their internal graphs through Studio Lab.

## **42. Studio Lab primitive registration**

Each module should expose a hierarchy of reusable algorithms.

| High-level module  | Internal primitives                    |
| ------------------ | -------------------------------------- |
| Complex Oscillator | Phase, sine, FM, PM, symmetry, fold    |
| Universal Slope    | Slew, curvature, comparator, trigger   |
| Optical Gate       | Optical memory, RC filter, VCA         |
| Random Voltage     | RNG, Gaussian, drift, memory           |
| Chaos              | Differential equations, RK4 integrator |
| Cartesian          | Grid addressing, clock, note events    |
| Resonator Bank     | Resonator, frequency map, mixer        |
| Binary             | Quantizer, bitwise operations, decoder |
| Percussion         | Partial bank, decay, pitch envelope    |
| Filter Cube        | Filter bank, interpolation             |
| Audio Memory       | Buffer, address map, resampler         |
| Matrix             | Multiply, accumulate, routing          |

The high-level modules should be editable graphs wherever possible. The individual DSP kernels should remain ordinary Zig functions and state structures.

# **Part XXII — Original modular instruments**

## **43. Factory patch collection**

| Patch                  | Modules                                                    |
| ---------------------- | ---------------------------------------------------------- |
| Detroit West Coast     | Complex oscillator → wavefolder → optical gate             |
| Buchla Acid            | Complex oscillator → diode ladder → slope generator        |
| Serge Feedback Machine | Wave multiplier → nonlinear feedback → resonator           |
| Electro Binary         | Oscillator → XOR processor → FM percussion                 |
| Warehouse Uncertainty  | Random memory → quantizer → complex oscillator             |
| Cosmic Cartography     | Cartesian sequencer → vector oscillator                    |
| Industrial Resonator   | Noise → modal bank → distortion                            |
| Generative Detroit     | Euclidean clock → random sequence → analog voice           |
| Digital Organism       | Lorenz attractor → wavetable morph → granular delay        |
| Metallic Percussion    | Partial oscillator → wavefolder → resonator bank           |
| Dub Mathematics        | Slope generator → filter cube → tape echo                  |
| Optical Orchestra      | Multiple oscillators → optical gates → spatial mixer       |
| Harmonic Swarm         | Random drift → unison oscillator population                |
| Fractal Rhythm         | Nested clocks → percussion modules                         |
| Infinite Machine       | Audio memory → spectral processing → feedback matrix       |
| Detroit 2099           | Binary synthesis → through-zero FM → vintage digital delay |

## **44. Example West Coast synthesizer patch**

```plaintext
Master Clock
    │
    ├── Euclidean Rhythm
    │        │
    │        └── Universal Slope ────────┐
    │                                    │
    └── Random Memory                    │
             │                           │
             ▼                           │
        Pitch Quantizer                  │
             │                           │
             ▼                           │
      Complex Oscillator                 │
             │                           │
             ▼                           │
      Multistage Wavefolder              │
             │                           │
             ▼                           ▼
           Optical Low-Pass Gate ◄────── CV
                     │
                     ▼
              Resonator Bank
                     │
                     ▼
                Tape Echo
                     │
                     ▼
                 Stereo Out
```

This patch alone combines stochastic composition, West Coast synthesis, physical resonance and magnetic delay.

# **Part XXIII — Native Zig repository architecture**

```plaintext
packages/
└── mega-modular/
    ├── src/
    │   ├── core/
    │   │   ├── signal.zig
    │   │   ├── module.zig
    │   │   ├── registry.zig
    │   │   ├── ports.zig
    │   │   └── calibration.zig
    │   │
    │   ├── oscillators/
    │   │   ├── complex.zig
    │   │   ├── quadrature.zig
    │   │   ├── through_zero.zig
    │   │   ├── macro.zig
    │   │   └── swarm.zig
    │   │
    │   ├── waveshaping/
    │   │   ├── wavefolder.zig
    │   │   ├── wave_multiplier.zig
    │   │   ├── symmetry.zig
    │   │   └── cross_modulation.zig
    │   │
    │   ├── functions/
    │   │   ├── slope.zig
    │   │   ├── cycling.zig
    │   │   ├── segments.zig
    │   │   └── burst.zig
    │   │
    │   ├── optical/
    │   │   ├── lowpass_gate.zig
    │   │   ├── vactrol.zig
    │   │   └── strike.zig
    │   │
    │   ├── random/
    │   │   ├── rng.zig
    │   │   ├── gaussian.zig
    │   │   ├── drift.zig
    │   │   ├── memory.zig
    │   │   ├── markov.zig
    │   │   └── correlation.zig
    │   │
    │   ├── chaos/
    │   │   ├── logistic.zig
    │   │   ├── lorenz.zig
    │   │   ├── rossler.zig
    │   │   └── coupled.zig
    │   │
    │   ├── sequencing/
    │   │   ├── cartesian.zig
    │   │   ├── multidimensional.zig
    │   │   ├── euclidean.zig
    │   │   ├── probability.zig
    │   │   └── generative.zig
    │   │
    │   ├── clocks/
    │   │   ├── master.zig
    │   │   ├── divider.zig
    │   │   ├── multiplier.zig
    │   │   ├── groove.zig
    │   │   └── polymeter.zig
    │   │
    │   ├── filters/
    │   │   ├── multiphase.zig
    │   │   ├── filter_cube.zig
    │   │   ├── coupled.zig
    │   │   └── fixed_bank.zig
    │   │
    │   ├── physical/
    │   │   ├── resonator.zig
    │   │   ├── modal_bank.zig
    │   │   └── excitation.zig
    │   │
    │   ├── percussion/
    │   │   ├── additive_drum.zig
    │   │   ├── metallic.zig
    │   │   ├── fm_drum.zig
    │   │   └── noise_drum.zig
    │   │
    │   ├── binary/
    │   │   ├── encoder.zig
    │   │   ├── decoder.zig
    │   │   ├── bit_router.zig
    │   │   ├── shift_register.zig
    │   │   └── lfsr.zig
    │   │
    │   ├── memory/
    │   │   ├── address_map.zig
    │   │   ├── splice.zig
    │   │   ├── corruption.zig
    │   │   └── looping.zig
    │   │
    │   ├── utilities/
    │   │   ├── attenuverter.zig
    │   │   ├── comparator.zig
    │   │   ├── sample_hold.zig
    │   │   ├── analog_logic.zig
    │   │   ├── matrix.zig
    │   │   └── crossfade.zig
    │   │
    │   └── integration/
    │       ├── studio_lab.zig
    │       ├── rack_device.zig
    │       ├── native_daw.zig
    │       └── clap.zig
    │
    ├── panels/
    ├── factory-patches/
    ├── presets/
    ├── hardware-references/
    ├── tests/
    └── benchmarks/
```

# **Part XXIV — Open-source engineering research**

## **45. Important source repositories**

Several existing modular environments provide valuable references for DSP architecture and module development.

| Resource                                                                                              | Engineering value                                                      |
| ----------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------- |
| [Mutable Instruments Eurorack](https://github.com/pichenettes/eurorack?utm_source=chatgpt.com)        | Digital oscillators, physical modeling, granular synthesis, modulation |
| [VCV Rack](https://github.com/VCVRack/Rack?utm_source=chatgpt.com)                                    | Modular runtime and plugin architecture                                |
| [VCV Fundamental](https://github.com/VCVRack/Fundamental?utm_source=chatgpt.com)                      | Foundational modular DSP                                               |
| [Befaco](https://github.com/VCVRack/Befaco?utm_source=chatgpt.com)                                    | Software implementations of modular concepts                           |
| [Bogaudio](https://github.com/bogaudio/BogaudioModules?utm_source=chatgpt.com)                        | Extensive utility and synthesis modules                                |
| [Bidoo](https://github.com/sebastien-bouffier/Bidoo?utm_source=chatgpt.com)                           | Experimental modular DSP                                               |
| [Surge XT](https://github.com/surge-synthesizer/surge?utm_source=chatgpt.com)                         | Oscillators, filters and modulation                                    |
| [DaisySP](https://github.com/electro-smith/DaisySP?utm_source=chatgpt.com)                            | Embedded real-time DSP                                                 |
| [Audible Instruments](https://github.com/VCVRack/AudibleInstruments?utm_source=chatgpt.com)           | Modular adaptations of Mutable algorithms                              |
| [ChowDSP WDF](https://github.com/Chowdhury-DSP/chowdsp_wdf?utm_source=chatgpt.com)                    | Wave digital circuit modeling                                          |
| [FAUST](https://github.com/grame-cncm/faust?utm_source=chatgpt.com)                                   | Mathematical DSP implementation                                        |
| [SuperCollider](https://github.com/supercollider/supercollider?utm_source=chatgpt.com)                | Programmable synthesis graphs                                          |
| [Csound](https://github.com/csound/csound?utm_source=chatgpt.com)                                     | Extensive synthesis algorithm library                                  |
| [Orca](https://github.com/hundredrabbits/Orca?utm_source=chatgpt.com)                                 | Experimental generative sequencing                                     |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com) | Physical synthesis and delay mathematics                               |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                   | Advanced audio research                                                |

Repository availability and licensing have not been freshly verified. We should study the algorithms and documentation, while checking licenses before incorporating any third-party source.

# **Part XXV — Professional engineering requirements**

## **46. Real-time modular graph scheduling**

The modular runtime needs several execution rates.

| Rate                | Processing                              |
| ------------------- | --------------------------------------- |
| Audio rate          | Oscillators, filters, VCAs, FM          |
| Control rate        | Slow modulation, particle movement      |
| Event rate          | MIDI, clocks, triggers                  |
| Spectral frame rate | FFT and spectral modules                |
| Background          | Asset generation, analysis, compilation |
| UI rate             | Oscilloscopes, meters, panel rendering  |

A particularly important requirement is support for **single-sample feedback islands**.

A modular patch might connect a filter output back into an oscillator's FM input. We cannot simply process each module as an independent 64-sample block without changing the feedback behavior.

The Studio Lab compiler should identify feedback islands and schedule those portions of the graph sample by sample, while retaining efficient block processing everywhere else.

## **47. Testing priorities**

| Test               | Requirement                                     |
| ------------------ | ----------------------------------------------- |
| Pitch CV           | Accurate 1 V/octave tracking                    |
| Complex oscillator | Correct modulation behavior                     |
| Through-zero FM    | Continuous phase movement                       |
| Wavefolder         | Bounded output and controlled aliasing          |
| Function generator | Correct rise and fall behavior                  |
| Optical gate       | Amplitude and brightness decay                  |
| Random generator   | Reproducible seeded sequences                   |
| Gaussian generator | Correct statistical distribution                |
| Chaos              | Finite trajectories within supported parameters |
| Clock              | Sample-accurate event timing                    |
| Euclidean          | Correct number of pulses                        |
| Cartesian          | Correct multidimensional addressing             |
| Filter bank        | Measured frequency response                     |
| Resonator          | Correct decay and tuning                        |
| Binary             | Exact bit operations                            |
| Matrix             | Correct signal routing                          |
| Feedback           | Stability or controlled nonlinear oscillation   |
| Hot reload         | Preserve compatible module state                |
| Allocation         | Zero callback allocations                       |
| Performance        | Meet audio processing deadlines                 |

### **Example native tests**

```zig
const std = @import("std");

test "one volt doubles frequency" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 220.0),
        pitchToFrequency(1.0, 110.0),
        1e-10,
    );
}

test "Euclidean rhythm has five pulses" {
    var count: u32 = 0;

    for (0..16) |i| {
        if (euclidean(
            @intCast(i), 16, 5, 0,
        )) {
            count += 1;
        }
    }

    try std.testing.expectEqual(
        @as(u32, 5), count,
    );
}

test "bit reversal is reversible" {
    const value: u8 = 173;

    try std.testing.expectEqual(
        value,
        reverseBits(reverseBits(value)),
    );
}

test "sample hold captures rising edge" {
    var hold = SampleHold{};

    _ = hold.process(0.25, false);

    try std.testing.expectEqual(
        @as(f64, 0.75),
        hold.process(0.75, true),
    );

    try std.testing.expectEqual(
        @as(f64, 0.75),
        hold.process(0.10, true),
    );
}
```

# **Part XXVI — First 40 native modular releases**

I would prioritize these modules because they offer the greatest number of possible combinations without requiring us to finish all 284 proposed modules.

| #  | Module                  | Inspiration                |
| -- | ----------------------- | -------------------------- |
| 1  | Complex Oscillator      | Buchla 259 / DPO           |
| 2  | Universal Slope         | Serge DUSG / Maths         |
| 3  | Dual Slope              | Rampage / Falistri         |
| 4  | Wave Multiplier         | Serge                      |
| 5  | Multistage Folder       | Buchla / Bifold            |
| 6  | Optical Gate            | Buchla 292                 |
| 7  | Quadrature Oscillator   | Batumi / Filter 8          |
| 8  | Through-Zero Oscillator | Rubicon / Generate 3       |
| 9  | Source of Uncertainty   | Buchla 266                 |
| 10 | Correlated Random       | Marbles                    |
| 11 | Chaos Generator         | Orbit 3                    |
| 12 | Random Memory           | Marbles-inspired           |
| 13 | Cartesian Sequencer     | René                       |
| 14 | 3D Sequencer            | Original                   |
| 15 | Master Clock            | Pamela-inspired            |
| 16 | Euclidean Clock         | Algorithmic                |
| 17 | Polymetric Clock        | Original                   |
| 18 | Multiphase Filter       | Filter 8                   |
| 19 | Filter Cube             | Morpheus                   |
| 20 | Fixed Filter Bank       | Moog 914                   |
| 21 | Spectral Filter Bank    | Buchla 296                 |
| 22 | Modal Resonator         | Rings                      |
| 23 | Physical Exciter        | Elements                   |
| 24 | Additive Percussion     | Noise Engineering-inspired |
| 25 | Metallic Percussion     | Crucible-inspired          |
| 26 | Macro Oscillator        | Plaits-inspired            |
| 27 | Harmonic Oscillator     | Odessa-inspired            |
| 28 | Binary Encoder          | Leibniz-inspired           |
| 29 | Binary Processor        | Leibniz-inspired           |
| 30 | Digital Memory          | Data Bender-inspired       |
| 31 | Microsound Memory       | Morphagene-inspired        |
| 32 | Voltage Matrix          | EMS / ARP                  |
| 33 | Analog Logic            | Serge-inspired             |
| 34 | Sample-and-Hold         | Classic modular            |
| 35 | Voltage Quantizer       | Musical CV                 |
| 36 | Sequential Switch       | Classic modular            |
| 37 | Voltage Slew            | Classic modular            |
| 38 | Stereo Crossfader       | Modern modular             |
| 39 | Quad VCA                | Classic modular            |
| 40 | Custom DSP Module       | Studio Lab                 |

# **Part XXVII — Additional research projects**

There are several modular synthesis categories that deserve their own dedicated development guides.

| Project               | Research focus                                                   |
| --------------------- | ---------------------------------------------------------------- |
| **MEGA Physical**     | Strings, membranes, plates, tubes, acoustic objects              |
| **MEGA West Coast**   | Detailed Buchla and Serge circuit modeling                       |
| **MEGA Percussion**   | Analog, digital, FM, modal and granular drum synthesis           |
| **MEGA Generative**   | Advanced stochastic composition and modular sequencing           |
| **MEGA Logic**        | Binary synthesis, cellular automata and digital logic            |
| **MEGA Sampler**      | Assimil8or, ER-301, Octatrack and Morphagene-inspired processing |
| **MEGA Resonance**    | Coupled filters, resonators and physical feedback                |
| **MEGA Experimental** | Chaos, reaction-diffusion, nonlinear dynamical synthesis         |

## **My recommended next development direction**

**MEGA Physical and MEGA Resonance should be developed together.**

Study Mutable Instruments Rings and Elements, AAS Chromaphone, Plasmonic, 4ms Spectral Multiband Resonator, Make Noise QPAS and the acoustic modeling work behind digital waveguides.

The resulting primitives would allow us to construct instruments from mathematical materials and geometry:

- Steel plates, bells and metallic objects.
- Wooden bars, marimbas and vibraphones.
- Plucked, struck and bowed strings.
- Drum membranes and cymbals.
- Acoustic tubes, reeds and brass.
- Coupled resonators and sympathetic strings.
- Imaginary instruments with physically impossible materials.
- Granular, FM and analog excitation of physical objects.

Combined with Studio Lab, this would allow users to design their own synthesis algorithms, electrical circuits and virtual acoustic instruments within the same DAW.

**Implementation status:** The Zig snippets are original, uncompiled reference prototypes. They establish approximately twenty foundational DSP and control-processing kernels, but the complete modules, hardware calibration, anti-aliasing, polyphonic integration and real-time performance validation remain unfinished. The 284-module catalog and first 40 releases are proposed development targets, not completed software.

The **Formanta Polivoks** (1982–1990) gets its unmistakable snarl from two hardware quirks: **programmable op-amps** (KR140UD1208 / K140UD12 lineage, similar in spirit to an LM4250) abused as variable-slew integrators in a 12 dB/oct LP/BP circuit, and **hot oscillator mixers** that compress the resonance peak when driven hard.

Below is a zero-allocation, 16-voice SIMD Zig module (`formanta_polivoks.zig`) wired directly to `rack.zig`, pairing a dual-VCO Polivoks oscillator core with the two-integrator LP/BP filter and input-level resonance suppression.

### Formanta Polivoks Dual-VCO + 12 dB LP/BP Engine (`formanta_polivoks.zig`)

```zig
const std = @import("std");
const rack = @import("rack.zig");
const Vec4 = rack.Vec4;

pub const PolivoksMode = enum {
    lpf,
    bpf,
};

pub const FormantaPolivoks = struct {
    // --- Dual Oscillator & Mixer Controls ---
    vco1_oct: f32 = 0.0,
    vco2_oct: f32 = 0.0,
    vco2_detune_oct: f32 = 0.011,
    vco1_level: f32 = 0.75,
    vco2_level: f32 = 0.65,
    pw: f32 = 0.42,
    pwm_lfo_amt: f32 = 0.18,

    // --- UD1208-Style 12 dB Filter & Resonance ---
    mode: PolivoksMode = .lpf,
    cutoff_hz: f32 = 760.0,
    resonance: f32 = 0.68,       // 0.0 .. 1.0 (upper quarter screams/self-oscillates)
    env_to_cutoff: f32 = 2.9,
    key_track: f32 = 0.62,         // Median tracking on sampled units; original had fixed internal scaling
    slew_grit: f32 = 0.78,         // Programmable op-amp slew limiting & clipping
    input_duck_res: f32 = 0.55,    // Hot input tames resonance peak like hardware
    fm_feedback: f32 = 0.12,       // Audio/filter-to-cutoff rubbery feedback

    // --- Envelopes & LFO ---
    attack_s: f32 = 0.005,
    decay_s: f32 = 0.42,
    sustain: f32 = 0.55,
    release_s: f32 = 0.30,
    lfo_hz: f32 = 4.2,
    lfo_to_cutoff: f32 = 0.22,

    // --- 16-Voice SIMD State (64-byte aligned) ---
    p1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    p2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    int1: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    int2: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    fb_prev: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    env: [rack.SIMD_GROUPS]Vec4 align(64) = .{@splat(0.0)} ** rack.SIMD_GROUPS,
    atk: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    gate_prev: [rack.SIMD_GROUPS]@Vector(4, bool) = .{@splat(false)} ** rack.SIMD_GROUPS,
    lfo_phase: f32 = 0.0,

    // --- Ports ---
    in_voct: rack.PolyPort = .{},
    in_gate: rack.PolyPort = .{},
    in_cutoff_cv: rack.PolyPort = .{},
    out_audio: rack.PolyPort = .{},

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

    inline fn ud1208SlewClip(x: Vec4, grit: Vec4) Vec4 {
        const drive: Vec4 = @splat(1.0 + grit * 2.8);
        const asym: Vec4 = @splat(0.09 * grit);
        const sat = rack.fastTanh(x * drive + asym) - rack.fastTanh(asym);
        return sat * @as(Vec4, @splat(1.0 / 1.15));
    }

    pub fn process(self: *FormantaPolivoks, ctx: rack.ProcessContext) void {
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
        const min_f: Vec4 = @splat(18.0);
        const max_f: Vec4 = @splat(ctx.sample_rate * 0.43);

        const atk_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.001, self.attack_s * 0.45)));
        const dec_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.decay_s * 0.35)));
        const rel_c: Vec4 = @splat(1.0 - @exp(-ctx.sample_time / @max(0.002, self.release_s * 0.35)));
        const sus_v: Vec4 = @splat(std.math.clamp(self.sustain, 0.0, 1.0));

        const res_base = std.math.clamp(self.resonance, 0.0, 1.0);
        const grit_v: Vec4 = @splat(std.math.clamp(self.slew_grit, 0.0, 1.0));
        const mix_hotness = std.math.clamp((self.vco1_level + self.vco2_level) * 0.5, 0.0, 1.2);
        const fm_fb_v: Vec4 = @splat(std.math.clamp(self.fm_feedback, 0.0, 0.6));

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
            const f1 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.vco1_oct))), min_f, max_f);
            const f2 = std.math.clamp(c4 * @exp2(voct + @as(Vec4, @splat(self.vco2_oct + self.vco2_detune_oct))), min_f, max_f);

            var p1 = self.p1[g] + f1 * dt_vec;
            p1 -= @floor(p1);
            self.p1[g] = p1;

            var p2 = self.p2[g] + f2 * dt_vec;
            p2 -= @floor(p2);
            self.p2[g] = p2;

            const saw1 = (two * p1 - one) - polyBlep(p1, dt_vec);
            const pw = std.math.clamp(@as(Vec4, @splat(self.pw)) + lfo_v * @as(Vec4, @splat(self.pwm_lfo_amt * 0.1)), @as(Vec4, @splat(0.05)), @as(Vec4, @splat(0.95)));
            const pulse2_raw = @select(f32, p2 < pw, one, @as(Vec4, @splat(-1.0)));
            var p2_pw = p2 - pw;
            p2_pw -= @floor(p2_pw);
            const pulse2 = pulse2_raw + polyBlep(p2, dt_vec) - polyBlep(p2_pw, dt_vec);

            const mix_in = (saw1 * @as(Vec4, @splat(self.vco1_level)) + pulse2 * @as(Vec4, @splat(self.vco2_level))) * @as(Vec4, @splat(0.65));
            const fb_oct = self.fb_prev[g] * fm_fb_v;

            const fc = std.math.clamp(
                @as(Vec4, @splat(self.cutoff_hz)) * @exp2(e * @as(Vec4, @splat(self.env_to_cutoff)) + lfo_v * @as(Vec4, @splat(self.lfo_to_cutoff)) + voct * @as(Vec4, @splat(self.key_track)) + self.in_cutoff_cv.readVec(g) + fb_oct),
                min_f,
                max_f,
            );
            const h_step = @min(@as(Vec4, @splat(0.95)), fc * dt_vec * @as(Vec4, @splat(std.math.tau * 0.5)));

            // Input level ducks effective resonance on hot mixes, while screaming at low drive
            const duck = one - @as(Vec4, @splat(mix_hotness * self.input_duck_res * 0.35));
            const k_res: Vec4 = @splat(res_base * 2.25) * duck;

            const err = mix_in - k_res * ud1208SlewClip(self.int2[g], grit_v) - self.int1[g];
            const i1_next = ud1208SlewClip(self.int1[g] + h_step * err, grit_v);
            const i2_next = ud1208SlewClip(self.int2[g] + h_step * i1_next, grit_v);
            self.int1[g] = i1_next;
            self.int2[g] = i2_next;

            const tap = switch (self.mode) {
                .lpf => i2_next,
                .bpf => i1_next * @splat(1.35),
            };
            self.fb_prev[g] = tap * (@as(Vec4, @splat(1.0 / rack.AUDIO_PEAK)));

            self.out_audio.writeVec(g, rack.fastTanh(tap * e * @as(Vec4, @splat(1.4))) * @as(Vec4, @splat(rack.AUDIO_PEAK)));
        }
    }
};

```

### Hardware & Software Reference Cards

The Erica Synths Black Polivoks VCF V2 Eurorack Module (10 HP) keeps the Soviet IC core while adding buffered inputs and click-free LP/BP switching.

The Erica Synths Polivoks VCO DIY Kit pairs triangle, saw, and pulse outputs with exponential FM for hardware A/B checks.

Polivox is a Kontakt library option if you want quick Formanta sample references outside your rack.