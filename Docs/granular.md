# **MEGA Grain — Advanced Granular Synthesis & Particle Audio Engine in Zig**

Our third major development project is a universal **granular synthesis, granular delay, particle synthesis and sample manipulation suite**.

Building on MEGA Time and MEGA Space, we can reuse our audio-history buffers, fractional playback heads, modulation curves, resampling algorithms, feedback networks and spatial processing infrastructure.

Instead of treating granular synthesis as simply playing small pieces of a sample, we should treat every grain as an independently programmable sound particle, with its own pitch, amplitude, duration, envelope, filter, spatial position, playback direction and modulation.

This would give us a platform for everything from subtle granular delays to enormous evolving soundscapes, experimental drum machines and entirely new synthesis techniques.

# **Part I — Commercial research targets**

## **1. Leading granular instruments and effects**

| Research target               | Technology to study                                        |
| ----------------------------- | ---------------------------------------------------------- |
| Output Portal                 | Musical granular effects, pitch quantization and XY macros |
| Arturia Efx Fragments         | Granular delay, texture generation and modulation          |
| Unfiltered Audio SILO         | Spatial grain clouds and granular reverberation            |
| Audio Damage Quanta 2         | Polyphonic granular synthesis                              |
| New Sonic Arts Granite        | Sample-based granular textures                             |
| Dawesome Novum                | Layered spectral and granular synthesis                    |
| Dawesome MYTH                 | Sample resynthesis and modular transformation              |
| Glitchmachines Palindrome     | Granular sample morphing                                   |
| Glitchmachines Polygon        | Experimental sample processing                             |
| Lunacy BEAM                   | Modular granular and spatial effects                       |
| Arturia Pigments              | Hybrid granular and wavetable synthesis                    |
| Steinberg Padshop 2           | Granular and spectral oscillators                          |
| Native Instruments Straylight | Cinematic granular textures                                |
| Native Instruments Pharlight  | Vocal-based granular synthesis                             |
| Native Instruments Ashlight   | Dark granular sound design                                 |
| UVI Falcon                    | Hybrid sampling and granular engines                       |
| Spectrasonics Omnisphere      | Granular sound-source manipulation                         |
| Kilohearts Phase Plant        | Modular granular synthesis                                 |
| Madrona Labs Kaivo            | Granular excitation of physical resonators                 |
| Madrona Labs Sumu             | Partial-based resynthesis                                  |
| Emergence                     | Multiple granular streams                                  |
| PaulXStretch                  | Extreme spectral time stretching                           |
| Ableton Granulator III        | Performable granular sample instruments                    |

These are established research targets, not a newly verified sales ranking or an audit of their latest versions.

## **2. Hardware granular research**

| Hardware                      | Engineering inspiration                             |
| ----------------------------- | --------------------------------------------------- |
| Mutable Instruments Clouds    | Real-time granular textures                         |
| Mutable Instruments Beads     | Granular processing and feedback                    |
| Make Noise Morphagene         | Microsound, splicing and tape-like manipulation     |
| Make Noise Phonogene          | Voltage-controlled sample fragmentation             |
| Tasty Chips GR-1              | Polyphonic granular synthesis                       |
| Tasty Chips GR-MEGA           | Multilayer granular instruments                     |
| 1010music Lemondrop           | Compact granular synthesizer                        |
| Torso Electronics S-4         | Sampling, granular processing and performance       |
| Elektron Octatrack            | Sample slicing, parameter locks and live processing |
| Bastl Instruments Microgranny | Lo-fi granular sampling                             |
| Instruō Arbhar                | Multilayer granular recording                       |
| Qu-Bit Nebulae                | Granular and time-stretch processing                |
| Qu-Bit Mojave                 | Rhythmic granular effects                           |
| Hologram Microcosm            | Granular looping and microloop effects              |
| Chase Bliss MOOD              | Microlooping and temporal textures                  |
| Red Panda Particle            | Granular delay and pitch manipulation               |

Mutable Instruments is particularly useful as an engineering reference because published source code exists for several of its modules.

# **Part II — Master native product collection**

## **3. MEGA Grain device family**

| Native module        | Function                                |
| -------------------- | --------------------------------------- |
| MEGA Grain Synth     | Polyphonic granular synthesizer         |
| MEGA Grain Delay     | Real-time granular delay                |
| MEGA Grain Cloud     | Asynchronous grain-cloud synthesis      |
| MEGA Grain Space     | Three-dimensional spatial grains        |
| MEGA Grain Freeze    | Sustained audio textures                |
| MEGA Grain Stretch   | Pitch-independent time stretching       |
| MEGA Grain Morph     | Multisource granular morphing           |
| MEGA Grain Tape      | Magnetic and granular hybrid            |
| MEGA Grain Drum      | Percussive granular synthesis           |
| MEGA Grain Vocal     | Vocal and formant processing            |
| MEGA Grain Spectral  | Frequency-domain grain manipulation     |
| MEGA Grain Resonator | Grains exciting physical resonators     |
| MEGA Grain Harmonic  | Scale-locked and chord-based grains     |
| MEGA Grain Sequencer | Rhythmic grain scheduling               |
| MEGA Grain Stem      | Instrument-specific granular processing |
| MEGA Grain Swarm     | Emergent particle-based synthesis       |
| MEGA Grain Infinity  | Recursive granular feedback             |
| MEGA Grain Lab       | Programmable granular DSP environment   |

All eighteen devices should share one native granular processing engine.

## **4. Granular synthesis techniques**

| Technique                       | Characteristics                                     |
| ------------------------------- | --------------------------------------------------- |
| Synchronous granular synthesis  | Regular grain timing creates pitched structures     |
| Asynchronous granular synthesis | Stochastic grain timing creates textures            |
| Quasi-synchronous               | Regular timing with controlled randomness           |
| Pitch-synchronous               | Grains aligned to fundamental periods               |
| Formant granular synthesis      | Grain envelopes shape spectral formants             |
| Granular time stretching        | Independent source scanning and grain pitch         |
| Pulsar synthesis                | Periodic windowed waveform packets                  |
| FOF synthesis                   | Formant-oriented damped sinusoidal grains           |
| Glisson synthesis               | Individual grains have pitch trajectories           |
| Trainlet synthesis              | Grains contain impulse trains                       |
| Spectral granular synthesis     | Time-frequency-domain fragments                     |
| Particle synthesis              | Grains behave as independently moving entities      |
| Concatenative synthesis         | Select fragments according to audio features        |
| Corpus-based synthesis          | Search large sample collections for matching grains |
| Recursive granular synthesis    | Process and recapture generated grain clouds        |

The last four are particularly promising for building something beyond a conventional granular synthesizer.

# **Part III — Fundamental granular mathematics**

## **5. The anatomy of a grain**

A grain is a short, windowed fragment of audio.

\\[ g_i[n]=a_iw_i[n]x_i[p_i[n]] \\]

Where:

| Variable     | Meaning                    |
| ------------ | -------------------------- |
| \\(a_i\\)    | Grain amplitude            |
| \\(w_i[n]\\) | Grain envelope             |
| \\(x_i\\)    | Source audio               |
| \\(p_i[n]\\) | Fractional source position |
| \\(r_i\\)    | Playback rate              |
| \\(L_i\\)    | Grain duration in samples  |
| \\(t_i\\)    | Grain onset time           |

The complete output is the sum of all active grains:

\\[ y[n]=\sum\_{i=1}^{G}g_i[n-t_i] \\]

Grains extract different source regions, apply individual envelopes and overlap in the output timeline.

The source timeline and output timeline are independent. This is the key to granular synthesis.

## **6. Grain density and overlap**

If grains have an average duration \\(T_g\\) and are generated at a density of \\(\lambda\\) grains per second:

\\[ G\_{\text{average}}=\lambda T_g \\]

For example, 100 grains per second with a duration of 80 milliseconds produces approximately eight simultaneous grains.

### **Granular density laboratory**

Grain density

80 grains/s

Grain duration

100 ms

Independent streams

2

Average grains per stream

# **8.0**

Total average active grains

# **16.0**

Illustrative periodic grain scheduling. Random scheduling produces a varying instantaneous grain count.

## **7. Grain duration and perceived sound**

| Duration     | Typical sonic result                     |
| ------------ | ---------------------------------------- |
| 0.1–2 ms     | Impulse-like and audio-rate synthesis    |
| 2–10 ms      | Metallic and formant textures            |
| 10–30 ms     | Microscopic rhythmic textures            |
| 30–80 ms     | Conventional granular synthesis          |
| 80–200 ms    | Recognizable fragments and smooth clouds |
| 200–500 ms   | Granular delay and sample textures       |
| 500–2,000 ms | Macrogranular and phrase manipulation    |

Shorter grains have broader spectral envelopes. Longer grains preserve more of the original source's frequency structure.

Approximately:

\\[ \Delta f\propto\frac{1}{T_g} \\]

This is the fundamental time-frequency tradeoff.

# **Part IV — Grain window library**

## **8. Window functions**

The grain envelope determines its transient behavior, spectral leakage and overlap characteristics.

### **Hann**

\\[ w(t)=\frac12[1-\cos(2\pi t)] \\]

### **Triangle**

\\[ w(t)=1-|2t-1| \\]

### **Gaussian**

\\[ w(t)=e^{-\frac{(t-0.5)^2}{2\sigma^2}} \\]

### **Blackman**

\\[ w(t)=0.42-0.5\cos(2\pi t) +0.08\cos(4\pi t) \\]

### **Tukey**

A flat central region with cosine-shaped attack and release sections.

### **Exponential**

Useful for percussive grains, formant synthesis and decaying resonators.

Hann

Triangle

Gaussian

Blackman

Tukey

Exponential

## **9. Native Zig window functions**

### `grain_window.zig`

```zig
const std = @import("std");

pub const Window = enum {
    hann,
    triangle,
    gaussian,
    blackman,
    tukey,
    exponential,
    sine,
    rectangular,
};

pub fn evaluate(
    kind: Window,
    phase: f64,
    shape: f64,
) f64 {
    if (phase < 0.0 or phase > 1.0)
        return 0.0;

    const pi = std.math.pi;
    const t = phase;

    return switch (kind) {
        .hann =>
            0.5 - 0.5 * @cos(2.0 * pi * t),

        .triangle =>
            1.0 - @abs(2.0 * t - 1.0),

        .gaussian => blk: {
            const sigma = @max(shape, 0.01);
            const x = (t - 0.5) / sigma;

            const edge = @exp(
                -0.125 / (sigma * sigma),
            );

            break :blk @max(
                0.0,
                (@exp(-0.5 * x * x) - edge) /
                    @max(1.0 - edge, 1e-12),
            );
        },

        .blackman =>
            @max(
                0.0,
                0.42 -
                    0.5 * @cos(2.0 * pi * t) +
                    0.08 * @cos(4.0 * pi * t),
            ),

        .tukey => blk: {
            const a = std.math.clamp(
                shape, 0.001, 1.0,
            );

            const edge = a * 0.5;

            if (t < edge)
                break :blk 0.5 -
                    0.5 * @cos(pi * t / edge);

            if (t > 1.0 - edge)
                break :blk 0.5 -
                    0.5 * @cos(
                        pi * (1.0 - t) / edge,
                    );

            break :blk 1.0;
        },

        .exponential =>
            @min(1.0, t / 0.02) *
            @exp(-@max(shape, 0.0) * t) *
            @min(1.0, (1.0 - t) / 0.02),

        .sine => @sin(pi * t),

        .rectangular => 1.0,
    };
}
```

Rectangular windows intentionally permit abrupt boundaries and should be reserved for raw digital or specially aligned playback modes.

## **10. Compile-time window lookup tables**

Evaluating thousands of trigonometric functions for every audio block is unnecessary.

```zig
pub fn WindowTable(
    comptime Size: usize,
) type {
    if (Size < 2)
        @compileError("Window table too small");

    return struct {
        const Self = @This();

        values: [Size]f32 = undefined,

        pub fn configure(
            self: *Self,
            kind: Window,
            shape: f64,
        ) void {
            for (&self.values, 0..) |*v, i| {
                const phase =
                    @as(f64, @floatFromInt(i)) /
                    @as(f64, @floatFromInt(Size - 1));

                v.* = @floatCast(
                    evaluate(kind, phase, shape),
                );
            }
        }

        pub inline fn read(
            self: *const Self,
            phase: f32,
        ) f32 {
            const p =
                @max(0.0, @min(1.0, phase)) *
                @as(f32, @floatFromInt(Size - 1));

            const i: usize = @intFromFloat(p);

            const j = @min(i + 1, Size - 1);

            const t =
                p - @as(f32, @floatFromInt(i));

            return self.values[i] +
                t * (self.values[j] -
                    self.values[i]);
        }
    };
}
```

Generate these tables during device preparation or on a worker thread. Publish immutable tables to the audio engine.

# **Part V — Universal grain architecture**

## **11. Individual grain state**

Each grain should contain its own independent processing state.

### `grain.zig`

```zig
pub const Grain = struct {
    active: bool = false,

    source_id: u32 = 0,

    position: f64 = 0.0,
    rate: f64 = 1.0,

    age: u32 = 0,
    duration: u32 = 1,

    amplitude: f32 = 1.0,

    pan_left: f32 = 0.70710678,
    pan_right: f32 = 0.70710678,

    window_id: u8 = 0,

    // Optional per-grain filtering.
    filter_state: f32 = 0.0,
    filter_coefficient: f32 = 0.0,

    // Spatial state.
    spatial_position: [3]f32 = .{ 0, 0, 0 },
    spatial_velocity: [3]f32 = .{ 0, 0, 0 },

    pub inline fn phase(
        self: *const Grain,
    ) f32 {
        const denominator =
            @max(self.duration -| 1, 1);

        return @as(f32, @floatFromInt(self.age)) /
            @as(f32, @floatFromInt(denominator));
    }

    pub inline fn advance(
        self: *Grain,
    ) void {
        self.position += self.rate;
        self.age += 1;

        if (self.age >= self.duration)
            self.active = false;
    }
};
```

The full engine should distinguish parameters captured at grain birth from parameters that continue changing throughout the grain's lifetime.

| Birth parameters | Continuous parameters |
| ---------------- | --------------------- |
| Source selection | Global output gain    |
| Initial position | Spatial movement      |
| Initial pitch    | Pitch glide           |
| Duration         | Filter modulation     |
| Window type      | Global modulation     |
| Initial pan      | Particle velocity     |
| Direction        | Feedback amount       |

This prevents unnecessary discontinuities when users change global controls.

# **Part VI — Native granular scheduler**

## **12. Periodic grain scheduling**

For density \\(\lambda\\):

\\[ T\_{\text{spawn}}=\frac1\lambda \\]

At 48 kHz and 100 grains per second, a grain is generated every 480 samples.

```zig
pub const PeriodicScheduler = struct {
    phase: f64 = 0.0,

    pub fn process(
        self: *PeriodicScheduler,
        density: f64,
        sample_rate: f64,
    ) u32 {
        const rate = @max(
            0.0,
            @min(density, sample_rate),
        );

        self.phase += rate / sample_rate;

        const count: u32 =
            @intFromFloat(@floor(self.phase));

        self.phase -=
            @as(f64, @floatFromInt(count));

        return count;
    }
};
```

## **13. Asynchronous Poisson scheduling**

For random grain clouds, the time between grain events can follow an exponential distribution.

\\[ T=-\frac{\ln U}{\lambda} \\]

Where \\(U\\) is uniformly distributed between zero and one.

### `grain_rng.zig`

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

        return (
            @as(f64, @floatFromInt(x >> 11)) +
            0.5
        ) / 9007199254740992.0;
    }

    pub fn bipolar(self: *Random) f64 {
        return 2.0 * self.uniform() - 1.0;
    }
};

pub fn nextInterval(
    rng: *Random,
    density: f64,
) f64 {
    const u = @max(rng.uniform(), 1e-15);

    return -@log(u) /
        @max(density, 1e-9);
}
```

For production, use an integrated event-rate accumulator or a hazard-based scheduler when density is continuously modulated.

## **14. Musical scheduling modes**

| Scheduler           | Application                            |
| ------------------- | -------------------------------------- |
| Periodic            | Tonal granular synthesis               |
| Poisson             | Organic grain clouds                   |
| Jittered periodic   | Analog-like instability                |
| Euclidean           | Rhythmic grain patterns                |
| Polymetric          | Independent grain cycles               |
| MIDI triggered      | Playable individual grains             |
| Transient triggered | Drum and percussion processing         |
| Pitch synchronous   | Vocal and tonal processing             |
| Envelope triggered  | Dynamic grain bursts                   |
| Chaotic             | Lorenz or other nonlinear systems      |
| Particle collision  | Physically inspired events             |
| Spectral triggered  | Respond to selected frequency activity |

Our previous Torso T-1-inspired sequencing engine would be an excellent foundation for rhythmic grain scheduling.

# **Part VII — Source playback and pitch**

## **15. Grain pitch calculation**

For a source sample recorded at \\(f\_{\text{source}}\\), played in an engine operating at \\(f_s\\):

\\[ r= \frac{f\_{\text{source}}}{f_s} 2^{s/12} \\]

Where \\(s\\) is the desired pitch shift in semitones.

```zig
pub fn playbackRate(
    semitones: f64,
    source_rate: f64,
    engine_rate: f64,
    reverse: bool,
) f64 {
    const rate =
        source_rate / engine_rate *
        @exp2(semitones / 12.0);

    return if (reverse) -rate else rate;
}
```

## **16. Safe fractional sample reader**

This initial reader uses linear interpolation and explicitly handles source boundaries.

### `sample_reader.zig`

```zig
const std = @import("std");

pub fn readLinear(
    source: []const f32,
    position: f64,
) f32 {
    if (source.len == 0)
        return 0.0;

    if (!std.math.isFinite(position))
        return 0.0;

    const last: f64 =
        @floatFromInt(source.len - 1);

    if (position < 0.0 or position > last)
        return 0.0;

    const base = @floor(position);

    const i: usize = @intFromFloat(base);
    const j = @min(i + 1, source.len - 1);

    const fraction: f32 =
        @floatCast(position - base);

    return source[i] +
        fraction * (source[j] - source[i]);
}
```

### **Production interpolation modes**

| Mode                 | Use                                  |
| -------------------- | ------------------------------------ |
| Nearest              | Lo-fi and raw digital grains         |
| Linear               | Low-cost granular clouds             |
| Cubic Hermite        | General musical processing           |
| 16-tap sinc          | Standard high-quality playback       |
| 32-tap sinc          | Professional instruments             |
| 64-tap sinc          | Offline and extreme pitch processing |
| Adaptive cutoff sinc | High-speed and reverse playback      |

The band-limited resampler from MEGA Time should eventually replace this basic reader.

# **Part VIII — Complete native granular synthesizer prototype**

## **17. Grain pool and stereo renderer**

We should avoid dynamically allocating grains during audio processing.

The following prototype supports fixed-capacity grain storage, periodic spawning, source-position scatter, pitch scatter, reverse probability, stereo panning and Hann windows.

### `granular_engine.zig`

```zig
const std = @import("std");

const Grain = @import("grain.zig").Grain;
const Random = @import("grain_rng.zig").Random;

const Scheduler =
    @import("scheduler.zig").PeriodicScheduler;

const WindowTable =
    @import("grain_window.zig").WindowTable;

const readLinear =
    @import("sample_reader.zig").readLinear;

pub fn GranularEngine(
    comptime MaxGrains: usize,
) type {
    if (MaxGrains == 0)
        @compileError("Empty grain pool");

    return struct {
        const Self = @This();

        grains: [MaxGrains]Grain =
            [_]Grain{.{}} ** MaxGrains,

        rng: Random = .{},
        scheduler: Scheduler = .{},

        window: WindowTable(1024) = .{},

        sample_rate: f64 = 48000.0,
        source_rate: f64 = 48000.0,

        density: f64 = 40.0,
        duration_ms: f64 = 80.0,

        position: f64 = 0.5,
        position_scatter: f64 = 0.1,

        pitch_semitones: f64 = 0.0,
        pitch_scatter: f64 = 0.0,

        reverse_probability: f64 = 0.0,
        stereo_spread: f64 = 1.0,

        amplitude: f32 = 0.2,

        dropped_grains: u64 = 0,

        pub fn prepare(
            self: *Self,
            sample_rate: f64,
            source_rate: f64,
        ) void {
            self.sample_rate = sample_rate;
            self.source_rate = source_rate;

            self.window.configure(.hann, 0.5);

            for (&self.grains) |*g|
                g.* = .{};
        }

        fn spawn(
            self: *Self,
            source_length: usize,
        ) void {
            if (source_length < 2)
                return;

            var slot: ?*Grain = null;

            for (&self.grains) |*g| {
                if (!g.active) {
                    slot = g;
                    break;
                }
            }

            const g = slot orelse {
                self.dropped_grains +%= 1;
                return;
            };

            const duration = @max(
                2.0,
                @min(
                    self.duration_ms * 0.001 *
                        self.sample_rate,
                    self.sample_rate * 2.0,
                ),
            );

            const samples: u32 =
                @intFromFloat(@round(duration));

            const pitch =
                self.pitch_semitones +
                self.pitch_scatter *
                    self.rng.bipolar();

            var rate =
                self.source_rate /
                self.sample_rate *
                @exp2(pitch / 12.0);

            if (self.rng.uniform() <
                self.reverse_probability)
            {
                rate = -rate;
            }

            const normalized_position =
                std.math.clamp(
                    self.position +
                        self.position_scatter *
                        self.rng.bipolar(),
                    0.0,
                    1.0,
                );

            const last: f64 =
                @floatFromInt(source_length - 1);

            const travel =
                @as(f64, @floatFromInt(samples - 1)) *
                rate;

            // Keep the entire grain inside the source.
            const low = @max(0.0, -travel);
            const high = @min(last, last - travel);

            if (high < low)
                return;

            const start = std.math.clamp(
                normalized_position * last,
                low,
                high,
            );

            const pan = std.math.clamp(
                self.rng.bipolar() *
                    self.stereo_spread,
                -1.0,
                1.0,
            );

            const angle =
                (pan + 1.0) *
                std.math.pi * 0.25;

            g.* = .{
                .active = true,
                .position = start,
                .rate = rate,
                .duration = samples,
                .amplitude = self.amplitude,

                .pan_left = @floatCast(
                    @cos(angle),
                ),

                .pan_right = @floatCast(
                    @sin(angle),
                ),
            };
        }

        pub fn process(
            self: *Self,
            source: []const f32,
        ) [2]f32 {
            const count = self.scheduler.process(
                self.density,
                self.sample_rate,
            );

            for (0..count) |_|
                self.spawn(source.len);

            var left: f32 = 0.0;
            var right: f32 = 0.0;

            for (&self.grains) |*g| {
                if (!g.active)
                    continue;

                const sample = readLinear(
                    source,
                    g.position,
                );

                const envelope =
                    self.window.read(g.phase());

                const y =
                    sample *
                    envelope *
                    g.amplitude;

                left += y * g.pan_left;
                right += y * g.pan_right;

                g.advance();
            }

            return .{ left, right };
        }
    };
}
```

### **Example configuration**

```zig
const Engine = GranularEngine(256);

var synth = Engine{};

synth.prepare(48000.0, 48000.0);

synth.density = 65.0;
synth.duration_ms = 120.0;

synth.position = 0.45;
synth.position_scatter = 0.18;

synth.pitch_semitones = -12.0;
synth.pitch_scatter = 0.15;

synth.reverse_probability = 0.25;
synth.stereo_spread = 0.85;

synth.amplitude = 0.15;
```

This establishes a concrete stereo granular synthesis kernel. It assumes a stable mono source and valid prepared parameters. Polyphony, high-quality resampling, automatic normalization and parameter-event integration are subsequent stages.

# **Part IX — Grain-cloud designer**

## **18. Programmable sound particles**

### **MEGA Grain — particle cloud designer**

● Pitch up● Pitch down● Reverse

Density

60 grains/s

Duration

100 ms

Source position

50%

Position scatter

40%

Pitch scatter

±7 st

Reverse probability

20%

Stereo spread

80%

Ambient cloudGlitch swarmTonal texture

Export grain preset JSONParameter visualization using representative particles, not an audio-rendering engine.

# **Part X — Granular amplitude normalization**

## **19. Preventing grain-cloud overload**

A granular cloud with hundreds of simultaneous grains can produce significant gain increases.

For approximately uncorrelated grains:

\\[ E[y^2]\approx G a^2 E[w^2]E[x^2] \\]

For a Hann window:

\\[ E[w^2]=\frac38 \\]

An approximate energy normalization is:

\\[ a=\frac1{\sqrt{G(3/8)}} \\]

For highly correlated grains, amplitude can instead grow approximately linearly with grain count.

We should offer multiple normalization modes.

| Mode                     | Application                        |
| ------------------------ | ---------------------------------- |
| Fixed gain               | Vintage and experimental synthesis |
| Energy normalization     | Random grain clouds                |
| Amplitude normalization  | Highly correlated grains           |
| Window-sum normalization | Overlap-add reconstruction         |
| Adaptive RMS             | Dynamic texture generation         |
| Peak protection          | Performance and feedback safety    |

### **Native normalization kernel**

```zig
pub const Normalization = enum {
    fixed,
    energy,
    amplitude,
};

pub fn grainGain(
    expected_overlap: f64,
    mode: Normalization,
) f64 {
    const n = @max(expected_overlap, 1.0);

    return switch (mode) {
        .fixed => 1.0,
        .energy => 1.0 / @sqrt(n),
        .amplitude => 1.0 / n,
    };
}
```

Smooth normalization changes over time. Instantaneous normalization based on active grain count can create unwanted amplitude modulation whenever a grain begins or ends.

# **Part XI — Granular time stretching**

## **20. Independent source scanning**

Granular time stretching separates two rates:

\\[ r_p=2^{s/12} \\]

\\[ r_s=\frac1\alpha \\]

Where:

- \\(r_p\\) determines grain pitch.
- \\(r_s\\) determines source scan speed.
- \\(\alpha\\) is the desired duration multiplier.

For an output grain hop of \\(H_o\\), the source hop is:

\\[ H_i=\frac{H_o}{\alpha} \\]

For example, to stretch audio four times without changing pitch, individual grains play at normal pitch while their starting positions advance at one-quarter speed.

## **21. Native source scanner**

```zig
pub const SourceScanner = struct {
    position: f64 = 0.0,

    stretch_ratio: f64 = 4.0,

    pub fn next(
        self: *SourceScanner,
        output_hop: f64,
        source_rate: f64,
        output_rate: f64,
    ) f64 {
        const current = self.position;

        const ratio =
            @max(self.stretch_ratio, 0.001);

        self.position +=
            output_hop / ratio *
            source_rate / output_rate;

        return current;
    }
};
```

For ordinary time stretching, use correlated grain placement, overlap normalization and transient-aware scheduling. Random source-position scatter is more appropriate for creative textures than transparent audio stretching.

# **Part XII — MEGA Grain Delay**

## **22. Real-time granular effects**

A granular delay continuously records incoming audio into a circular history buffer.

Each grain reads a different portion of the recent past.

\\[ p_i=W-D_i \\]

Where \\(W\\) is the absolute write position and \\(D_i\\) is the grain's initial delay.

```plaintext
Audio input
    │
    ▼
Input filter and saturation
    │
    ▼
Shared audio-history buffer
    │
    ├── Grain stream A
    ├── Grain stream B
    ├── Grain stream C
    └── Grain stream D
              │
              ▼
      Stereo grain mixer
              │
              ├── Filtered feedback → recording buffer
              │
              ▼
       MEGA Space / Output
```

### **Grain delay controls**

| Parameter     | Proposed capability                  |
| ------------- | ------------------------------------ |
| Delay         | 1 ms–32 bars                         |
| Density       | 1–1,000 grains/s                     |
| Grain size    | 0.5–2,000 ms                         |
| Feedback      | Filtered and bounded                 |
| Pitch         | ±48 semitones                        |
| Pitch scatter | Continuous or harmonic               |
| Time scatter  | Random history positions             |
| Reverse       | Probability-based                    |
| Freeze        | Immutable captured region            |
| Sync          | Musical divisions                    |
| Stereo        | Per-grain panning                    |
| Spatial       | Three-dimensional grain trajectories |
| Color         | Tape, diode, tube and digital        |
| Diffusion     | Additional allpass or FDN processing |
| Ducking       | External or internal sidechain       |

## **23. Causal grain placement**

For a live circular buffer, a grain must not read future samples or overwritten history.

Assume the write position advances by one sample per output sample.

During grain playback:

\\[ D[n]=D_0+(1-r)n \\]

If \\(r>1\\), the grain approaches the write head.

If \\(r<1\\), the grain moves farther into recorded history.

```zig
pub fn validLiveGrain(
    initial_delay: f64,
    rate: f64,
    duration_samples: u32,
    capacity: usize,
    available_history: usize,
    guard_samples: f64,
) bool {
    const n: f64 =
        @floatFromInt(duration_samples -| 1);

    const final_delay =
        initial_delay + (1.0 - rate) * n;

    const minimum = @min(
        initial_delay,
        final_delay,
    );

    const maximum = @max(
        initial_delay,
        final_delay,
    );

    const cap: f64 = @floatFromInt(capacity);

    const available: f64 =
        @floatFromInt(available_history);

    return minimum >= guard_samples and
        maximum <= cap - guard_samples and
        initial_delay <= available - guard_samples;
}
```

This check assumes constant playback rate and one recorded sample per output sample. Pitch glides, frozen write heads and variable-rate recording require additional trajectory validation.

# **Part XIII — Harmonic granular synthesis**

## **24. Scale-locked grain pitches**

Rather than randomly detuning grains, we can quantize their pitches to musical scales.

\\[ s_i\in S \\]

Where \\(S\\) is a set of allowed pitch intervals.

### **Musical grain families**

| Family         | Intervals in semitones   |
| -------------- | ------------------------ |
| Octaves        | −24, −12, 0, 12, 24      |
| Power chords   | −12, −5, 0, 7, 12        |
| Minor triad    | 0, 3, 7, 12              |
| Major triad    | 0, 4, 7, 12              |
| Minor seventh  | 0, 3, 7, 10              |
| Diminished     | 0, 3, 6, 9               |
| Whole tone     | 0, 2, 4, 6, 8, 10        |
| Harmonic minor | 0, 2, 3, 5, 7, 8, 11     |
| Phrygian       | 0, 1, 3, 5, 7, 8, 10     |
| Chromatic      | All twelve pitch classes |

### **Native harmonic quantizer**

```zig
pub fn quantizeInterval(
    semitones: f64,
    allowed: []const f64,
) f64 {
    if (allowed.len == 0)
        return semitones;

    var best = allowed[0];
    var distance = @abs(semitones - best);

    for (allowed[1..]) |note| {
        const d = @abs(semitones - note);

        if (d < distance) {
            best = note;
            distance = d;
        }
    }

    return best;
}
```

For scale-aware processing across multiple octaves, generate the complete allowed interval set before rendering.

The source pitch must also be known if the resulting grain is expected to land on a specific absolute musical note.

## **25. Harmonic cloud synthesizer**

Imagine eight independent grain streams:

| Stream | Pitch  | Character       |
| ------ | ------ | --------------- |
| 1      | −24 st | Deep subtexture |
| 2      | −12 st | Bass            |
| 3      | 0 st   | Fundamental     |
| 4      | +3 st  | Minor third     |
| 5      | +7 st  | Fifth           |
| 6      | +12 st | Octave          |
| 7      | +19 st | Upper fifth     |
| 8      | +24 st | Air texture     |

Every stream can have independent density, duration, pan, filtering and modulation.

This could become a granular chord instrument connected directly to our harmony and voice-leading engine.

# **Part XIV — Pulsar and formant synthesis**

## **26. Pulsar synthesis**

Pulsar synthesis generates short waveform packets separated by silence.

\\[ y(t)= \sum_n w(t-nT_0) \sin[2\pi f_c(t-nT_0)] \\]

The pulse repetition rate determines the fundamental frequency, while the internal waveform frequency and grain duration shape the spectrum.

For a repetition frequency \\(f_0\\) and duty ratio \\(d\\):

\\[ T_g=\frac{d}{f_0} \\]

### `pulsar.zig`

```zig
const std = @import("std");

pub const Pulsar = struct {
    phase: f64 = 0.0,

    fundamental: f64 = 110.0,
    carrier_frequency: f64 = 1500.0,

    duty: f64 = 0.25,

    pub fn process(
        self: *Pulsar,
        sample_rate: f64,
    ) f64 {
        const d = std.math.clamp(
            self.duty, 0.001, 1.0,
        );

        const f0 = @max(self.fundamental, 1e-6);

        var output: f64 = 0.0;

        if (self.phase < d) {
            const local = self.phase / d;
            const time = self.phase / f0;

            const window =
                0.5 - 0.5 *
                @cos(2.0 * std.math.pi * local);

            output =
                window *
                @sin(
                    2.0 * std.math.pi *
                    self.carrier_frequency * time,
                );
        }

        self.phase += f0 / sample_rate;
        self.phase -= @floor(self.phase);

        return output;
    }
};
```

This is a direct sampled pulsar oscillator. Short pulses and high carrier frequencies require band-limiting or oversampling.

## **27. FOF synthesis**

FOF, or *fonction d'onde formantique*, uses overlapping damped sinusoidal events to generate formant structures.

A simplified formant grain is:

\\[ g(t)= A e^{-bt} \sin(2\pi f_ct) \\]

For a long exponentially damped sinusoid, an approximate relationship between bandwidth and decay is:

\\[ b\approx\pi B \\]

Where \\(B\\) is the approximate half-power bandwidth in hertz.

```zig
const std = @import("std");

pub fn formantGrain(
    time: f64,
    frequency: f64,
    bandwidth: f64,
    amplitude: f64,
    attack_seconds: f64,
) f64 {
    if (time < 0.0)
        return 0.0;

    const attack = @min(
        1.0,
        time / @max(attack_seconds, 1e-6),
    );

    const decay = @exp(
        -std.math.pi *
        @max(bandwidth, 0.0) *
        time,
    );

    return amplitude *
        attack *
        decay *
        @sin(
            2.0 * std.math.pi *
            frequency * time,
        );
}
```

Multiple formant grain streams can approximate vocal vowels, brass-like sounds and resonant electronic textures.

This would complement the formant operators in MEGA FM.

## **28. Glisson synthesis**

A glisson is a grain whose frequency changes during its lifetime.

For a linear frequency sweep:

\\[ f(t)=f_0+kt \\]

The integrated phase is:

\\[ \phi(t)=2\pi \left(f_0t+\frac12kt^2\right) \\]

```zig
const std = @import("std");

pub fn glisson(
    time: f64,
    duration: f64,
    start_hz: f64,
    end_hz: f64,
) f64 {
    if (duration <= 0.0 or
        time < 0.0 or time >= duration)
        return 0.0;

    const k =
        (end_hz - start_hz) / duration;

    const phase =
        2.0 * std.math.pi *
        (start_hz * time +
            0.5 * k * time * time);

    const window =
        0.5 - 0.5 *
        @cos(
            2.0 * std.math.pi *
            time / duration,
        );

    return window * @sin(phase);
}
```

This is particularly useful for laser sounds, metallic percussion, insect-like textures and futuristic sound effects.

# **Part XV — MEGA Grain Space**

## **29. Three-dimensional particle synthesis**

Every grain can exist at an independent location in virtual space.

\\[ \mathbf p_i(t)= \mathbf p_i(0)+\mathbf v_i t \\]

A more advanced model includes acceleration:

\\[ \mathbf p_i(t)= \mathbf p_i(0)+\mathbf v_i t+ \frac12\mathbf a_i t^2 \\]

Each particle can affect:

- Stereo or surround position.
- Distance attenuation.
- Doppler pitch.
- Air absorption.
- Reflection sends.
- Reverberation depth.
- Binaural localization.

Conceptual three-dimensional grain field. Actual localization requires an appropriate speaker or binaural decoder.

## **30. Native particle physics**

### `grain_particle.zig`

```zig
pub const Vec3 = @Vector(3, f32);

pub const Particle = struct {
    position: Vec3 = @splat(0.0),
    velocity: Vec3 = @splat(0.0),

    mass: f32 = 1.0,
    drag: f32 = 0.1,

    pub fn advance(
        self: *Particle,
        force: Vec3,
        dt: f32,
    ) void {
        const inverse_mass =
            1.0 / @max(self.mass, 1e-6);

        const acceleration =
            force *
            @as(Vec3, @splat(inverse_mass));

        self.velocity +=
            acceleration *
            @as(Vec3, @splat(dt));

        const damping =
            @exp(-@max(self.drag, 0.0) * dt);

        self.velocity *=
            @as(Vec3, @splat(damping));

        self.position +=
            self.velocity *
            @as(Vec3, @splat(dt));
    }
};

pub fn distance(
    a: Vec3,
    b: Vec3,
) f32 {
    const d = a - b;

    return @sqrt(@reduce(.Add, d * d));
}
```

Particle physics can run at a lower control rate, such as 100–500 Hz, with interpolated audio-rate parameters.

## **31. Doppler pitch modulation**

For a stationary listener and a source moving directly toward or away from the listener:

\\[ f'=f\frac{c}{c-v_s} \\]

Where positive \\(v_s\\) represents motion toward the listener.

```zig
pub fn dopplerRatio(
    approaching_velocity: f32,
    sound_speed: f32,
) f32 {
    const c = @max(sound_speed, 1.0);

    const v = @max(
        -0.5 * c,
        @min(0.5 * c, approaching_velocity),
    );

    return c / (c - v);
}
```

This is an instantaneous approximation. A physically consistent moving-source renderer should use propagation delays; do not apply this pitch correction a second time if the variable-delay model already produces Doppler shifting.

## **32. Ambisonic grain encoding**

Reuse the first-order Ambisonic engine from MEGA Space.

```zig
pub fn spatialGrain(
    sample: f32,
    azimuth: f32,
    elevation: f32,
    distance_m: f32,
) [4]f32 {
    const attenuation =
        1.0 / @max(distance_m, 1.0);

    const x = sample * attenuation;

    const horizontal = @cos(elevation);

    // ACN ordering, SN3D normalization.
    return .{
        x,

        x * @sin(azimuth) * horizontal,

        x * @sin(elevation),

        x * @cos(azimuth) * horizontal,
    };
}
```

Instead of running a separate HRTF convolution for every grain, encode the entire cloud into an Ambisonic bus and decode that bus to headphones or speakers.

This is substantially more scalable.

# **Part XVI — MEGA Grain Swarm**

## **33. Emergent granular synthesis**

This could become one of our most original instruments.

Rather than assigning random parameters independently, grains could follow collective behavioral rules inspired by particle systems and Craig Reynolds' boids algorithm.

| Rule       | Musical interpretation                  |
| ---------- | --------------------------------------- |
| Attraction | Grains converge on a source position    |
| Repulsion  | Grains spread across the stereo field   |
| Alignment  | Grains adopt similar pitch trajectories |
| Cohesion   | Grain clouds form related textures      |
| Orbit      | Cyclic movement around tonal centers    |
| Collision  | Generate new grains                     |
| Gravity    | Move grains toward lower pitch regions  |
| Turbulence | Introduce chaotic modulation            |
| Lifetime   | Grain birth, evolution and decay        |
| Mutation   | Change parameters across generations    |

### **Particle attraction**

\\[ \mathbf F= k(\mathbf p\_{\text{target}}-\mathbf p) \\]

```zig
pub fn attraction(
    position: Vec3,
    target: Vec3,
    strength: f32,
) Vec3 {
    return (target - position) *
        @as(Vec3, @splat(strength));
}
```

### **Particle repulsion**

```zig
pub fn repulsion(
    a: Vec3,
    b: Vec3,
    radius: f32,
    strength: f32,
) Vec3 {
    const delta = a - b;

    const squared =
        @reduce(.Add, delta * delta);

    if (squared < 1e-12 or
        squared >= radius * radius)
        return @splat(0.0);

    const d = @sqrt(squared);

    const force =
        strength * (1.0 - d / radius);

    return delta *
        @as(Vec3, @splat(force / d));
}
```

For hundreds or thousands of particles, use a spatial hash or uniform grid instead of comparing every particle with every other particle.

The particle system could control more than physical position. Its coordinates could map to pitch, sample position, grain density and filter frequency.

# **Part XVII — Multisource granular morphing**

## **34. Four-source morphing architecture**

Inspired by vector synthesis, we can create a four-corner granular instrument.

For normalized coordinates \\(x,y\\):

\\[ w_A=(1-x)(1-y) \\]

\\[ w_B=x(1-y) \\]

\\[ w_C=(1-x)y \\]

\\[ w_D=xy \\]

```zig
pub fn morphWeights(
    x: f32,
    y: f32,
) [4]f32 {
    const a = @max(0.0, @min(1.0, x));
    const b = @max(0.0, @min(1.0, y));

    return .{
        (1.0 - a) * (1.0 - b),
        a * (1.0 - b),
        (1.0 - a) * b,
        a * b,
    };
}
```

We can use these weights in two fundamentally different ways.

| Mode              | Processing                                |
| ----------------- | ----------------------------------------- |
| Amplitude morph   | Mix simultaneous grain streams            |
| Probability morph | Select grain sources according to weights |
| Spectral morph    | Interpolate spectral envelopes            |
| Temporal morph    | Interpolate source scan trajectories      |
| Parameter morph   | Blend complete granular configurations    |

Probability morphing is especially efficient because each grain reads only one source.

# **Part XVIII — Spectral granular synthesis**

## **35. Time-frequency grains**

Traditional grains are fragments of time-domain audio.

Spectral grains are fragments of a time-frequency representation:

\\[ X[m,k]=STFT(x[n]) \\]

A spectral grain can select a limited region of frames and bins:

\\[ G_i[m,k]= W_i[m,k]X[m,k] \\]

This allows individual grains to contain only certain harmonics, frequency regions or transient components.

| Spectral grain mode | Result                           |
| ------------------- | -------------------------------- |
| Harmonic grains     | Pitched partial clusters         |
| Noise grains        | Aperiodic textures               |
| Transient grains    | Percussive attacks               |
| Formant grains      | Vocal spectral regions           |
| Bass grains         | Low-frequency particles          |
| Spectral freeze     | Sustained frequency content      |
| Spectral scatter    | Displaced time-frequency regions |
| Spectral morph      | Hybrid source timbres            |

## **36. Spectral grain mask**

```zig
pub fn gaussianMask(
    bin: f64,
    center_bin: f64,
    bandwidth_bins: f64,
) f64 {
    const sigma =
        @max(bandwidth_bins, 1e-6);

    const distance =
        (bin - center_bin) / sigma;

    return @exp(
        -0.5 * distance * distance,
    );
}
```

A full implementation needs complex spectral state, phase propagation, conjugate symmetry, overlap-add reconstruction and latency compensation.

For high-density spectral granular processing, it is usually more efficient to accumulate grain contributions into shared spectral frames than to perform a separate inverse FFT for every grain.

# **Part XIX — Concatenative and corpus-based synthesis**

## **37. Intelligent grain selection**

This is where granular synthesis intersects with audio analysis and machine learning.

Instead of choosing a random source position, we can search an entire sample library for fragments matching a desired sound.

```plaintext
Audio sample library
        │
        ▼
Segmentation into grains
        │
        ▼
Feature extraction
        │
        ▼
Searchable feature database
        │
        ▼
Target sound or modulation trajectory
        │
        ▼
Nearest-neighbor grain selection
        │
        ▼
Granular reconstruction
```

## **38. Grain feature representation**

```zig
pub const GrainFeatures = struct {
    source_id: u32,

    start_sample: u64,
    length_samples: u32,

    rms: f32,
    peak: f32,

    spectral_centroid: f32,
    spectral_spread: f32,
    spectral_flatness: f32,

    fundamental_hz: f32,
    pitch_confidence: f32,

    transient_strength: f32,

    mfcc: [13]f32,
};
```

A search engine could select grains according to:

| Feature            | Musical control              |
| ------------------ | ---------------------------- |
| Spectral centroid  | Brightness                   |
| Fundamental        | Pitch                        |
| RMS                | Intensity                    |
| Flatness           | Noise versus tonal character |
| Transient strength | Percussiveness               |
| MFCC               | Timbre similarity            |
| Duration           | Temporal texture             |
| Source identity    | Instrument family            |

## **39. Weighted feature distance**

\\[ d(\mathbf a,\mathbf b)= \sqrt{ \sum_iw_i(a_i-b_i)^2 } \\]

```zig
pub fn featureDistance(
    comptime N: usize,
    a: [N]f32,
    b: [N]f32,
    weights: [N]f32,
) f32 {
    var sum: f32 = 0.0;

    for (0..N) |i| {
        const d = a[i] - b[i];

        sum +=
            @max(weights[i], 0.0) *
            d * d;
    }

    return @sqrt(sum);
}
```

Normalize features across the corpus before computing distances. Otherwise, a feature expressed in thousands of hertz could dominate one expressed between zero and one.

For large sample collections, use approximate nearest-neighbor search and perform expensive queries outside the real-time audio callback.

This could eventually connect to our proposed intelligent sample browser inspired by XO and Atlas.

# **Part XX — Granular resynthesis and audio reconstruction**

## **40. Reconstructing sounds from particles**

A particularly advanced instrument could analyze a target sound and reconstruct it using grains from unrelated source material.

For example:

| Target audio     | Grain corpus            | Result                         |
| ---------------- | ----------------------- | ------------------------------ |
| Human voice      | Metallic percussion     | Mechanical speech-like texture |
| String orchestra | Synthesizer samples     | Hybrid orchestral synthesis    |
| Drum loop        | Field recordings        | Organic percussion             |
| Acid bassline    | Vocal fragments         | Formant-rich bass              |
| Piano melody     | Industrial noise        | Tonal industrial texture       |
| Entire song      | Analog synth recordings | Experimental resynthesis       |

A reconstruction objective could minimize a combination of spectral, temporal and harmonic errors.

\\[ \mathcal L= \lambda_s\mathcal L\_{\text{spectral}} +\lambda_e\mathcal L\_{\text{envelope}} +\lambda_p\mathcal L\_{\text{pitch}} +\lambda_t\mathcal L\_{\text{transient}} \\]

An offline optimizer would select source grains, pitch shifts, timing, amplitude and windows.

This is closely related to our proposed MEGA Genetics audio-to-synth patch-fitting engine.

# **Part XXI — Granular physical modeling**

## **41. Grains as physical exciters**

Instead of outputting grains directly, use them to excite simulated physical objects.

```plaintext
Grain generator
      │
      ├── Steel plate
      ├── String waveguide
      ├── Membrane
      ├── Spring
      ├── Resonant tube
      └── Modal resonator bank
                  │
                  ▼
             Audio output
```

This follows the broader synthesis direction explored by instruments such as Kaivo.

### **Damped modal resonator**

\\[ y[n]= 2r\cos(\omega)y[n-1] -r^2y[n-2]+bx[n] \\]

Where:

\\[ r=e^{-6.9078/(f_sT\_{60})} \\]

### `modal_resonator.zig`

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
        rt60: f64,
        sample_rate: f64,
    ) void {
        const f = std.math.clamp(
            frequency,
            1.0,
            sample_rate * 0.45,
        );

        const r = @exp(
            -6.907755278982137 /
            (sample_rate * @max(rt60, 0.001)),
        );

        const omega =
            2.0 * std.math.pi *
            f / sample_rate;

        self.a1 = 2.0 * r * @cos(omega);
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

Resonator excitation gain must be calibrated because peak response varies with frequency and decay.

We can reuse the physical plate modes, spring dispersion and acoustic models from MEGA Space.

# **Part XXII — Granular drum synthesis**

## **42. Designing percussion from microsound**

Granular synthesis can generate drums without relying on conventional analog drum-machine circuits.

| Instrument            | Grain architecture                    |
| --------------------- | ------------------------------------- |
| Kick                  | Low-frequency descending glissons     |
| Snare                 | Noise grains and damped resonators    |
| Clap                  | Multiple staggered noise-grain bursts |
| Hi-hat                | Short metallic grains                 |
| Ride                  | Dense inharmonic grain cloud          |
| Shaker                | Stochastic short grains               |
| Cowbell               | Two or more tonal grain streams       |
| Tom                   | Descending resonant grains            |
| Rimshot               | Very short impulse-like grains        |
| Industrial percussion | Metal samples and modal banks         |
| Electro zap           | Rapid frequency-swept glissons        |
| Texture drum          | Field-recording fragments             |

## **43. Granular clap generator**

A clap can be synthesized as multiple short bursts followed by a decaying noise tail.

\\[ e(t)= \sum_i a_i e^{-(t-t_i)/\tau_i} u(t-t_i) \\]

```zig
pub fn clapEnvelope(time: f64) f64 {
    const offsets = [4]f64{
        0.0, 0.011, 0.023, 0.036,
    };

    var output: f64 = 0.0;

    for (offsets) |offset| {
        const t = time - offset;

        if (t >= 0.0) {
            const attack =
                @min(1.0, t / 0.0005);

            output +=
                attack * @exp(-t / 0.006);
        }
    }

    if (time >= 0.036) {
        const t = time - 0.036;

        output += 0.35 *
            @min(1.0, t / 0.001) *
            @exp(-t / 0.08);
    }

    return output;
}
```

Multiply this envelope by filtered noise, sampled grains or a mixture of both.

For a more advanced drum instrument, combine MEGA Grain with our Roland drum-machine models, FM percussion and MEGA Drive saturation.

# **Part XXIII — Recursive granular feedback**

## **44. Self-evolving granular instruments**

The output of a granular processor can be recorded back into its source buffer.

\\[ b[n]=x[n]+\beta F(y[n-D]) \\]

\\[ y[n]=G(b[n]) \\]

Where \\(G\\) is the granular engine and \\(F\\) is a feedback processing chain.

### **Feedback processing options**

| Processor         | Result                         |
| ----------------- | ------------------------------ |
| Low-pass filter   | Darkening textures             |
| High-pass filter  | Gradually thinning textures    |
| Tape saturation   | Analog-style accumulation      |
| Pitch shifting    | Evolving harmonics             |
| Reverse           | Recursive temporal inversion   |
| Wavefolding       | Increasing spectral complexity |
| Reverb            | Spatial diffusion              |
| Spectral freeze   | Persistent harmonic layers     |
| Random modulation | Evolving grain trajectories    |
| Resonators        | Increasing tonal organization  |

### **Reduced feedback conditioner**

```zig
const std = @import("std");

pub const GrainFeedback = struct {
    low_state: f64 = 0.0,

    coefficient: f64 = 0.8,
    feedback: f64 = 0.6,

    pub fn process(
        self: *GrainFeedback,
        input: f64,
        delayed_wet: f64,
    ) f64 {
        const a = std.math.clamp(
            self.coefficient, 0.0, 0.9999,
        );

        self.low_state =
            delayed_wet +
            a * (self.low_state - delayed_wet);

        const gain = std.math.clamp(
            self.feedback, 0.0, 0.98,
        );

        return input +
            gain *
            std.math.tanh(self.low_state);
    }
};
```

This bounds the returned feedback contribution, but it does not guarantee that the entire granular network has a gain below unity. Grain overlap, correlated signals and additional processing must also be controlled.

# **Part XXIV — Original flagship features**

## **45. Beyond existing granular plugins**

| Original module    | Innovation                                               |
| ------------------ | -------------------------------------------------------- |
| Harmonic Swarm     | Grain particles organize around chord tones              |
| Gravity Synth      | Virtual gravity controls grain pitch and position        |
| Particle Orchestra | Thousands of spatially distributed sound particles       |
| Grain Genetics     | Evolving grain configurations                            |
| Stem Cloud         | Separate granular streams for individual instruments     |
| Spectral Swarm     | Particles occupy time-frequency space                    |
| Grain Circuit      | Analog circuits inside grain-processing paths            |
| Temporal Organism  | Grain clouds evolve according to interacting rules       |
| Grain Terrain      | Source scanning follows procedural mathematical surfaces |
| Torus Grain        | Harmonic navigation through toroidal geometry            |
| Grain Collision    | Particle interactions generate new sound events          |
| Granular Vocoder   | Vocal spectral envelopes control grain clouds            |
| Magnetic Particles | Tape hysteresis combined with granular recording         |
| Grain Architecture | Acoustic objects excited by granular sound               |
| Corpus Orchestra   | Searchable multisample resynthesis                       |
| Infinite Memory    | Recursive audio-memory mutation                          |

### **The particularly powerful idea: Grain Terrain**

Given your interest in procedural mathematics and native 3D engines, we could use mathematical surfaces to control audio particles.

For example:

\\[ z(x,y)= \sin(ax)\cos(by) \\]

Map the surface dimensions to synthesis parameters:

| Surface dimension | Audio parameter |
| ----------------- | --------------- |
| X                 | Sample position |
| Y                 | Grain pitch     |
| Z                 | Grain amplitude |
| Surface gradient  | Playback rate   |
| Surface curvature | Grain duration  |
| Particle velocity | Density         |
| Surface material  | Grain filter    |

This would allow procedural terrain generation and sound synthesis to share mathematical infrastructure.

# **Part XXV — Native granular workstation**

## **46. Interface concept**

Original interface concept for the native granular workstation.

## **47. Six operating workspaces**

| Workspace  | Purpose                                     |
| ---------- | ------------------------------------------- |
| Synth      | Conventional polyphonic granular instrument |
| Delay      | Live audio manipulation                     |
| Cloud      | Dense asynchronous sound textures           |
| Swarm      | Particle physics and emergent synthesis     |
| Spectral   | Frequency-domain grain processing           |
| Laboratory | Custom grain scheduling and routing         |

### **Master parameter inventory**

| Section    | Controls                                     |
| ---------- | -------------------------------------------- |
| Source     | Sample, live input, oscillator, stem, corpus |
| Position   | Scan, offset, scatter, loop region           |
| Grain      | Duration, density, window, shape             |
| Pitch      | Root, interval, scale, scatter, glide        |
| Direction  | Forward, reverse, alternating                |
| Timing     | Free, sync, Euclidean, MIDI                  |
| Spatial    | Pan, width, distance, azimuth, elevation     |
| Particle   | Gravity, attraction, drag, turbulence        |
| Filter     | Cutoff, resonance, type, per-grain variation |
| Feedback   | Amount, filtering, saturation, delay         |
| Morph      | Source weights, probability, XY control      |
| Modulation | LFO, envelope, CV, MPE, random               |
| Spectral   | Bin selection, freeze, blur, harmonic mask   |
| Dynamics   | Normalization, compression, ducking          |
| Output     | Gain, mix, channel layout                    |
| Quality    | Interpolation, grain limit, oversampling     |

# **Part XXVI — Factory sound collection**

## **48. Techno, electro and house**

| Preset                | Processing concept                         |
| --------------------- | ------------------------------------------ |
| Detroit Particle Bass | Octave-down grains and analog filtering    |
| Warehouse Dust        | Dense short percussion grains              |
| Acid Fragments        | TB-303 source with rhythmic reverse grains |
| Electro Robot         | Pulsar synthesis and formant resonators    |
| 909 Shrapnel          | Metallic micrograins                       |
| 808 Cloud             | Subharmonic grain streams                  |
| Dub Particles         | Long granular delay and tape feedback      |
| Deep House Strings    | Slow scanning and stereo clouds            |
| Motor City Shuffle    | Euclidean grain scheduling                 |
| Industrial Swarm      | Metal samples and particle turbulence      |
| Microhouse Generator  | Sparse rhythmic fragments                  |
| Underground Texture   | Cassette coloration and random scanning    |
| Cosmic Chords         | Scale-locked granular streams              |
| Warehouse Transition  | Accelerating density and pitch             |
| Digital Acid          | Short grains with wavefolding              |

## **49. Cinematic and experimental**

| Preset              | Processing concept                        |
| ------------------- | ----------------------------------------- |
| Frozen Orchestra    | Sustained granular strings                |
| Galactic Choir      | Formant grains and shimmer                |
| Alien Atmosphere    | Spectral scatter and slow particle motion |
| Crystal Rain        | High-pitched spatial grains               |
| Magnetic Memory     | Tape degradation and recursive feedback   |
| Black Hole          | Reverse grains and long reverb            |
| Ancient Machine     | Modal metal resonators                    |
| Quantum Swarm       | Chaotic particle movement                 |
| Liquid Architecture | Multisource granular morphing             |
| Ocean of Voices     | Vocal corpus synthesis                    |
| Solar Wind          | High-density noise particles              |
| Infinite Cathedral  | Granular FDN feedback                     |
| Synthetic Forest    | Field-recording grains                    |
| Planetary Orbit     | Orbiting spatial grain streams            |
| Time Fracture       | Independent multiband grain timelines     |

# **Part XXVII — Native Zig source architecture**

```plaintext
packages/
└── mega-grain/
    ├── src/
    │   ├── core/
    │   │   ├── grain.zig
    │   │   ├── grain_pool.zig
    │   │   ├── granular_engine.zig
    │   │   ├── parameters.zig
    │   │   └── normalization.zig
    │   │
    │   ├── windows/
    │   │   ├── grain_window.zig
    │   │   ├── window_table.zig
    │   │   └── custom_window.zig
    │   │
    │   ├── sources/
    │   │   ├── sample_reader.zig
    │   │   ├── live_buffer.zig
    │   │   ├── source_scanner.zig
    │   │   ├── oscillator_source.zig
    │   │   ├── stem_source.zig
    │   │   └── source_registry.zig
    │   │
    │   ├── scheduling/
    │   │   ├── periodic.zig
    │   │   ├── poisson.zig
    │   │   ├── euclidean.zig
    │   │   ├── polymetric.zig
    │   │   ├── pitch_sync.zig
    │   │   └── transient_sync.zig
    │   │
    │   ├── synthesis/
    │   │   ├── synchronous.zig
    │   │   ├── asynchronous.zig
    │   │   ├── pulsar.zig
    │   │   ├── fof.zig
    │   │   ├── glisson.zig
    │   │   └── trainlet.zig
    │   │
    │   ├── effects/
    │   │   ├── granular_delay.zig
    │   │   ├── granular_freeze.zig
    │   │   ├── granular_stretch.zig
    │   │   ├── granular_feedback.zig
    │   │   └── granular_reverb.zig
    │   │
    │   ├── particles/
    │   │   ├── particle.zig
    │   │   ├── swarm.zig
    │   │   ├── attraction.zig
    │   │   ├── repulsion.zig
    │   │   ├── turbulence.zig
    │   │   ├── spatial_hash.zig
    │   │   └── terrain_mapping.zig
    │   │
    │   ├── spatial/
    │   │   ├── panning.zig
    │   │   ├── doppler.zig
    │   │   ├── distance.zig
    │   │   └── ambisonics.zig
    │   │
    │   ├── harmonic/
    │   │   ├── pitch_quantizer.zig
    │   │   ├── chord_cloud.zig
    │   │   └── voice_leading.zig
    │   │
    │   ├── spectral/
    │   │   ├── spectral_grain.zig
    │   │   ├── spectral_mask.zig
    │   │   ├── spectral_freeze.zig
    │   │   └── partial_cloud.zig
    │   │
    │   ├── corpus/
    │   │   ├── segmentation.zig
    │   │   ├── grain_features.zig
    │   │   ├── feature_database.zig
    │   │   ├── similarity_search.zig
    │   │   └── concatenative.zig
    │   │
    │   ├── physical/
    │   │   ├── resonator_excitation.zig
    │   │   ├── modal_bank.zig
    │   │   └── waveguide_excitation.zig
    │   │
    │   ├── morph/
    │   │   ├── vector_morph.zig
    │   │   ├── probability_morph.zig
    │   │   └── spectral_morph.zig
    │   │
    │   ├── resynthesis/
    │   │   ├── target_analysis.zig
    │   │   ├── grain_selection.zig
    │   │   ├── spectral_loss.zig
    │   │   └── optimizer.zig
    │   │
    │   └── integration/
    │       ├── polyphonic_voice.zig
    │       ├── rack_device.zig
    │       ├── native_daw.zig
    │       └── clap.zig
    │
    ├── presets/
    ├── corpora/
    ├── tests/
    └── benchmarks/
```

The FFT, resampling, audio memory, random-number generation, spatial encoding and modulation primitives should live in shared DSP packages wherever possible.

# **Part XXVIII — High-performance Zig engineering**

## **50. Data-oriented grain storage**

The initial prototype uses an array of grain structures.

For high-density processing, a Structure of Arrays layout may improve SIMD utilization and cache behavior.

```zig
pub fn GrainBank(
    comptime Capacity: usize,
) type {
    return struct {
        position: [Capacity]f64 =
            [_]f64{0.0} ** Capacity,

        rate: [Capacity]f64 =
            [_]f64{1.0} ** Capacity,

        amplitude: [Capacity]f32 =
            [_]f32{0.0} ** Capacity,

        age: [Capacity]u32 =
            [_]u32{0} ** Capacity,

        duration: [Capacity]u32 =
            [_]u32{1} ** Capacity,

        pan_left: [Capacity]f32 =
            [_]f32{0.0} ** Capacity,

        pan_right: [Capacity]f32 =
            [_]f32{0.0} ** Capacity,

        source_id: [Capacity]u32 =
            [_]u32{0} ** Capacity,

        active_count: usize = 0,
    };
}
```

Maintain a dense active-grain region using swap-removal or another bounded allocation-free strategy.

Avoid scanning thousands of inactive grains every sample.

## **51. SIMD grain advancement**

```zig
pub fn advancePositions(
    comptime Lanes: usize,
    positions: @Vector(Lanes, f64),
    rates: @Vector(Lanes, f64),
) @Vector(Lanes, f64) {
    return positions + rates;
}
```

Source interpolation is more challenging because independent grains often read unrelated memory addresses. Grouping grains by source and processing mode may provide greater performance gains than vectorizing arithmetic alone.

## **52. Granular processing budget**

### **Native granular DSP workload**

Simultaneous grains

128

Sample rate

44.1k48k96k192k

Interpolation taps

24163264

Source channels

MonoStereo

Grain updates per second

# **6.14M**

Source tap evaluations per second

# **24.58M**

Theoretical workload, excluding filtering, spatial processing, scheduling and memory-access overhead.

## **53. CPU versus GPU**

| Task                             | Preferred execution           |
| -------------------------------- | ----------------------------- |
| Low-latency grain playback       | CPU                           |
| Grain scheduling                 | CPU                           |
| Per-grain interpolation          | CPU SIMD                      |
| Stereo mixing                    | CPU SIMD                      |
| Particle simulation              | CPU or GPU depending on scale |
| Massive offline grain rendering  | GPU candidate                 |
| Spectral analysis                | CPU or GPU                    |
| Corpus embedding generation      | GPU candidate                 |
| Corpus nearest-neighbor search   | Background CPU or accelerator |
| Offline resynthesis optimization | CPU/GPU hybrid                |
| Real-time audio callback         | CPU                           |

For our standalone groovebox, prioritize ARM64 NEON optimization, predictable memory access and fixed-capacity grain pools.

GPU acceleration is more attractive for offline resynthesis and enormous particle systems than for ordinary 64-sample real-time audio blocks.

# **Part XXIX — Professional testing**

## **54. Native Zig unit tests**

### **Window endpoints**

```zig
const std = @import("std");

test "Hann window endpoints" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        evaluate(.hann, 0.0, 0.5),
        1e-12,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 1.0),
        evaluate(.hann, 0.5, 0.5),
        1e-12,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        evaluate(.hann, 1.0, 0.5),
        1e-12,
    );
}
```

### **Periodic grain scheduling**

```zig
test "100 grains per second" {
    var scheduler = PeriodicScheduler{};

    var count: u64 = 0;

    for (0..48000) |_| {
        count += scheduler.process(
            100.0,
            48000.0,
        );
    }

    // Allow one event of boundary error
    // from floating-point phase accumulation.
    try std.testing.expect(
        count >= 99 and count <= 100,
    );
}
```

### **Morph weight conservation**

```zig
test "morph weights sum to one" {
    const weights = morphWeights(
        0.37,
        0.81,
    );

    var sum: f32 = 0.0;

    for (weights) |w|
        sum += w;

    try std.testing.expectApproxEqAbs(
        @as(f32, 1.0),
        sum,
        1e-6,
    );
}
```

## **55. Validation matrix**

| Test                    | Expected behavior                   |
| ----------------------- | ----------------------------------- |
| Window response         | Correct shape and endpoints         |
| Grain lifetime          | Exact configured sample count       |
| Pitch accuracy          | Correct source playback rate        |
| Reverse playback        | Correct reversed sample order       |
| Source boundaries       | No invalid memory access            |
| Grain scheduling        | Correct average density             |
| Poisson distribution    | Correct statistical event intervals |
| Polyphonic playback     | Independent voice state             |
| Window overlap          | Stable amplitude reconstruction     |
| High-speed resampling   | Controlled aliasing                 |
| Live buffer safety      | No future or overwritten reads      |
| Freeze                  | Stable immutable source region      |
| Stereo pan              | Correct energy distribution         |
| Spatial encoding        | Correct channel order and gain      |
| Feedback stress         | Bounded finite output               |
| Parameter automation    | No unintended discontinuities       |
| Transport seek          | Defined state reconstruction        |
| Random determinism      | Repeatable seeded output            |
| Block-size independence | Consistent event scheduling         |
| Real-time allocation    | Zero callback allocations           |
| CPU stress              | Meet audio deadlines                |

# **Part XXX — Engineering research library**

## **56. Academic references**

| Researcher or publication                  | Engineering application                   |
| ------------------------------------------ | ----------------------------------------- |
| Dennis Gabor — *Theory of Communication*   | Time-frequency sound representation       |
| Iannis Xenakis — *Formalized Music*        | Stochastic sound masses                   |
| Curtis Roads — *Microsound*                | Comprehensive granular synthesis          |
| Barry Truax — Real-Time Granular Synthesis | Asynchronous granular processing          |
| Curtis Roads and Alberto de Campo          | Pulsar synthesis                          |
| Xavier Rodet                               | FOF and formant synthesis                 |
| Diemo Schwarz                              | Corpus-based concatenative synthesis      |
| Miller Puckette                            | Real-time synthesis and signal processing |
| Julius O. Smith                            | Resampling, filters and physical modeling |
| Craig Reynolds — Flocks, Herds and Schools | Emergent particle behavior                |
| Jean Laroche and Mark Dolson               | Phase-vocoder time scaling                |
| Werner Verhelst and Marc Roelands          | WSOLA time stretching                     |

## **57. Open-source engineering references**

| Repository                                                                                             | Research value                                     |
| ------------------------------------------------------------------------------------------------------ | -------------------------------------------------- |
| [Mutable Instruments Eurorack](https://github.com/pichenettes/eurorack?utm_source=chatgpt.com)         | Clouds granular processing and physical synthesis  |
| [SuperCollider](https://github.com/supercollider/supercollider?utm_source=chatgpt.com)                 | Grain scheduling, TGrains and granular instruments |
| [Csound](https://github.com/csound/csound?utm_source=chatgpt.com)                                      | Granular, FOF and pulsar-related synthesis         |
| [Pure Data](https://github.com/pure-data/pure-data?utm_source=chatgpt.com)                             | Modular real-time DSP                              |
| [DaisySP](https://github.com/electro-smith/DaisySP?utm_source=chatgpt.com)                             | Embedded DSP                                       |
| [Signalsmith Stretch](https://github.com/Signalsmith-Audio/signalsmith-stretch?utm_source=chatgpt.com) | Time and pitch manipulation                        |
| [PaulXStretch](https://github.com/essej/paulxstretch?utm_source=chatgpt.com)                           | Extreme spectral stretching                        |
| [Rubber Band](https://github.com/breakfastquay/rubberband?utm_source=chatgpt.com)                      | Professional stretching                            |
| [FAUST](https://faust.grame.fr/?utm_source=chatgpt.com)                                                | Mathematical DSP prototyping                       |
| [Essentia](https://github.com/MTG/essentia?utm_source=chatgpt.com)                                     | Audio feature extraction                           |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com)  | Waveguides, interpolation and resonators           |
| [Spectral Audio Signal Processing](https://www.dsprelated.com/freebooks/sasp/?utm_source=chatgpt.com)  | STFT and spectral processing                       |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                    | Advanced digital audio effects research            |

These are research starting points. Individual licenses, current repository status and sample-library rights need verification before incorporating code or assets.

# **Part XXXI — Master implementation backlog**

### **MEGA Grain development tracker**

0/53

Granular foundation0/8

Grain state

Fixed-capacity grain pool

Window library

Window lookup tables

Fractional source reader

Periodic scheduler

Poisson scheduler

Amplitude normalization

Granular synthesizer0/8

Polyphonic voices

Source scanning

Pitch scatter

Position scatter

Reverse grains

Multisource playback

Per-grain filtering

MPE modulation

Live effects0/7Advanced synthesis0/7Particle engine0/7Spectral and corpus0/8Production0/8Copy complete development backlog

## **58. Recommended development phases**

| Phase | Deliverable                                | Estimated developer effort |
| ----- | ------------------------------------------ | -------------------------- |
| 1     | Grain pool, windows and sample playback    | 1–2 weeks                  |
| 2     | Scheduling and polyphonic synthesis        | 2–3 weeks                  |
| 3     | Granular delay and freeze                  | 2–4 weeks                  |
| 4     | High-quality resampling and normalization  | 2–4 weeks                  |
| 5     | Harmonic clouds and source morphing        | 2–3 weeks                  |
| 6     | Pulsar, FOF and glisson synthesis          | 2–4 weeks                  |
| 7     | Granular physical resonators               | 3–6 weeks                  |
| 8     | Spatial particles and swarm synthesis      | 4–8 weeks                  |
| 9     | Spectral granular processing               | 4–8 weeks                  |
| 10    | Corpus-based synthesis                     | 4–12 weeks                 |
| 11    | Audio resynthesis and optimization         | 8–20 weeks                 |
| 12    | Factory presets and performance refinement | Ongoing                    |

These are preliminary estimates for initial usable engines, not commercial product parity.

# **Final product direction**

**MEGA Grain Synth**

Professional polyphonic granular synthesis.

**MEGA Grain Delay**

Live granular delay and feedback.

**MEGA Grain Cloud**

Dense, evolving musical textures.

**MEGA Grain Swarm**

Emergent particle-based synthesis.

**MEGA Grain Space**

Three-dimensional spatial grains.

**MEGA Grain Spectral**

Time-frequency particle manipulation.

**MEGA Grain Corpus**

Intelligent sample-fragment synthesis.

**MEGA Grain Lab**

Programmable granular sound design.

## **The bigger architectural opportunity**

Our native audio workstation is gradually developing a collection of complementary synthesis and processing engines.

| Engine        | Fundamental technology            |
| ------------- | --------------------------------- |
| Analog        | Electrical circuit simulation     |
| MEGA FM       | Phase and frequency modulation    |
| MEGA Drive    | Nonlinear signal processing       |
| MEGA Tape     | Magnetic memory                   |
| MEGA Dynamics | Amplitude and envelope processing |
| MEGA EQ       | Frequency and spatial processing  |
| MEGA Space    | Acoustic and feedback networks    |
| MEGA Time     | Programmable audio timelines      |
| MEGA Motion   | Multidimensional modulation       |
| MEGA Grain    | Microsound and particle synthesis |
| MEGA Spectral | Time-frequency processing — next  |

The most original direction would be combining MEGA Grain with physical modeling, procedural geometry, harmonic composition and spatial audio into a unified **particle synthesis environment**.

Users could construct sound clouds with thousands of particles, assign physical behavior to them, organize their pitches into chords, move them through virtual acoustic spaces and feed the resulting sound into our physically modeled analog circuits.

**Implementation status:** The Zig snippets are uncompiled engineering prototypes. The grain pool, scheduling, window functions, fractional sample playback, pulsar synthesis, formant grains, glissons and particle primitives establish the initial foundation. High-quality resampling, complete polyphony, live-buffer integration, spectral reconstruction, corpus search and production optimization remain unfinished. The proposed capacities, module names and development estimates are architectural choices, not measured benchmarks.

## **Next research project — #4 MEGA Spectral**

The next project in our development sequence should cover:

- Soothe-inspired adaptive resonance suppression.
- Gullfoss-inspired perceptual spectral balancing.
- Trackspacer-inspired frequency-selective sidechaining.
- Spectral compression and expansion.
- Spectral transient shaping.
- Spectral freezing, blurring and morphing.
- Independent frequency-bin delays.
- Harmonic isolation and partial tracking.
- FFT-based resynthesis.
- Spectral vocoding.
- Intelligent instrument masking.
- Native SIMD FFT and STFT processing.
- CPU and GPU spectral processing architectures.

This will provide the mathematical foundation for many of our most advanced audio restoration, mastering, pitch-processing and resynthesis modules.