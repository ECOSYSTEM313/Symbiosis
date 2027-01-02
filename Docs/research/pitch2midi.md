# **MEGA Pitch — Monophonic & Polyphonic Audio-to-MIDI Engine in Zig**

This should become a universal audio-to-musical-event conversion system inside our DAW, capable of transforming a human voice, acoustic guitar, piano, violin, bass guitar, wind instrument or even a polyphonic recording into editable MIDI, sheet music and tracker sequences.

I would design it as both a **real-time audio-to-MIDI device** and an **offline transcription workstation**.

The real-time device would allow a musician to sing into a microphone and control one of our physically modeled synthesizers. The offline workstation would analyze recordings with more computationally expensive algorithms, reconstruct chords, identify individual notes and generate editable musical clips.

Combined with MEGA Harmony, MEGA Score, MEGA Lyric and our stem separation engine, this becomes a complete acoustic-to-digital composition workflow.

## **1. Native device collection**

| Device            | Function                                     |
| ----------------- | -------------------------------------------- |
| **Pitch Mono**    | Low-latency monophonic pitch tracking        |
| **Pitch Poly**    | Simultaneous multiple-note detection         |
| **Pitch Voice**   | Singing, humming and whistling recognition   |
| **Pitch Guitar**  | Acoustic and electric guitar transcription   |
| **Pitch Bass**    | Low-frequency fundamental tracking           |
| **Pitch Piano**   | Polyphonic keyboard transcription            |
| **Pitch Strings** | Bowed and plucked string tracking            |
| **Pitch Wind**    | Brass and woodwind tracking                  |
| **Pitch Drum**    | Percussion onset-to-MIDI conversion          |
| **Pitch Express** | Continuous pitch, vibrato and MPE extraction |
| **Pitch Harmony** | Chord recognition and harmonization          |
| **Pitch Stem**    | Independent instrument transcription         |
| **Pitch Score**   | Automatic sheet music transcription          |
| **Pitch Neural**  | Machine-learning-based note recognition      |
| **Pitch Lab**     | Programmable pitch detection algorithms      |

## **2. Universal signal architecture**

The critical architectural decision is to separate **pitch estimation**, **note recognition** and **musical event generation**. A detected frequency is not necessarily a new musical note. Vibrato, slides, noise, consonants and harmonics must be interpreted before generating MIDI events.

# **Part I — Commercial and academic research targets**

## **3. Leading audio-to-MIDI technologies**

| Product                  | Engineering features to investigate                           |
| ------------------------ | ------------------------------------------------------------- |
| Celemony Melodyne        | Polyphonic Direct Note Access, note segmentation, pitch drift |
| Ableton Live             | Convert Harmony, Melody and Drums to MIDI                     |
| Vochlea Dubler 2         | Real-time voice-to-MIDI, beatboxing and expression            |
| Jam Origin MIDI Guitar 2 | Polyphonic guitar-to-MIDI without specialized pickups         |
| Jam Origin MIDI Bass     | Low-frequency instrument tracking                             |
| Spotify Basic Pitch      | Neural polyphonic transcription and pitch bends               |
| NeuralNote               | Audio-to-MIDI transcription using Basic Pitch                 |
| Samplab                  | Polyphonic audio analysis and note manipulation               |
| Antares Auto-Tune        | Real-time vocal pitch estimation                              |
| Synchro Arts RePitch     | Vocal note segmentation and pitch analysis                    |
| Waves Tune               | Vocal pitch contour tracking                                  |
| Zynaptiq PITCHMAP        | Polyphonic spectral pitch processing                          |
| RipX DAW                 | Individual note manipulation within recordings                |
| SpectraLayers            | Spectral decomposition and source separation                  |
| Sonic Visualiser         | Audio feature visualization and analysis                      |
| Praat                    | Speech acoustics and fundamental frequency                    |
| Transcribe!              | Instrument transcription assistance                           |

## **4. Hardware research**

| Hardware                    | Modeling direction                     |
| --------------------------- | -------------------------------------- |
| Roland GR-300               | Vintage guitar-controlled synthesis    |
| Roland GR-55                | Guitar pitch tracking and synthesis    |
| Roland GI-20                | Guitar-to-MIDI conversion              |
| Roland GK pickup systems    | Independent string signals             |
| Fishman TriplePlay          | Polyphonic guitar MIDI performance     |
| BOSS SY-1000                | Guitar-driven synthesis                |
| Sonuus G2M                  | Monophonic guitar-to-MIDI              |
| Sonuus B2M                  | Bass-to-MIDI                           |
| Korg X-911                  | Vintage guitar synthesizer             |
| Electro-Harmonix Microsynth | Analog pitch-related synthesis         |
| Akai EWI                    | Expressive breath-controlled synthesis |

These are architectural research targets, not a newly verified audit of current product versions.

A particularly useful distinction is that specialized guitar pickups provide independent signals for each string. Ordinary microphone-based polyphonic tracking must solve the much harder problem of separating overlapping harmonic structures from a mixed signal.

# **Part II — Master feature specification**

## **5. Professional device capabilities**

| Category             | Features                                                     |
| -------------------- | ------------------------------------------------------------ |
| Monophonic detection | YIN, MPM, autocorrelation, cepstrum, spectral estimation     |
| Polyphonic detection | Harmonic summation, NMF, sparse decomposition, neural models |
| Note recognition     | Onset, sustain, release, repeated-note detection             |
| Pitch expression     | Vibrato, bends, slides, pitch drift                          |
| Dynamics             | Velocity, pressure, amplitude envelopes                      |
| Timbre               | Brightness, spectral centroid, harmonicity                   |
| Voice analysis       | Voicing, breath, consonant rejection                         |
| Instrument profiles  | Guitar, bass, piano, violin, brass, voice                    |
| MIDI output          | MIDI 1.0, MPE, MIDI 2.0, native note events                  |
| Musical correction   | Scale lock, chord lock, tuning correction                    |
| Transcription        | Editable piano roll and sheet music                          |
| Live performance     | Synth triggering, harmonization, octave layers               |
| Offline processing   | High-resolution transcription and note repair                |
| Visualization        | Pitch contour, spectrogram, confidence, active notes         |
| Integration          | MEGA Score, Harmony, Lyric, Tracker and Studio Lab           |

# **Part III — Pitch detection mathematics**

## **6. Frequency and periodicity**

A periodic signal satisfies:

\\[ x(t)=x(t+T) \\]

Its fundamental frequency is:

\\[ f_0=\frac{1}{T} \\]

In discrete audio:

\\[ f_0=\frac{f_s}{\tau} \\]

Where:

- \\(f_s\\) is the sampling frequency.
- \\(\tau\\) is the period measured in samples.
- \\(f_0\\) is the estimated fundamental frequency.

At 48 kHz:

| Musical note | Frequency | Period in samples |
| ------------ | --------- | ----------------- |
| E1           | 41.20 Hz  | 1,165.0           |
| A2           | 110 Hz    | 436.36            |
| A3           | 220 Hz    | 218.18            |
| C4           | 261.63 Hz | 183.47            |
| A4           | 440 Hz    | 109.09            |
| A5           | 880 Hz    | 54.55             |

This explains why tracking bass instruments is particularly challenging. A low-frequency detector needs more signal history to establish reliable periodicity.

## **7. Pitch-to-MIDI conversion**

\\[ m=69+12\log_2\left(\frac{f}{440}\right) \\]

The nearest MIDI note:

\\[ n=\operatorname{round}(m) \\]

The deviation in cents:

\\[ c=100(m-n) \\]

### `pitch_math.zig`

```zig
const std = @import("std");

pub const Pitch = struct {
    frequency: f64,
    midi: f64,
    note: u8,
    cents: f64,
};

pub fn frequencyToPitch(hz: f64) ?Pitch {
    if (!std.math.isFinite(hz) or hz <= 0.0)
        return null;

    const midi = 69.0 +
        12.0 * @log2(hz / 440.0);

    const nearest = @round(midi);

    if (nearest < 0.0 or nearest > 127.0)
        return null;

    return .{
        .frequency = hz,
        .midi = midi,
        .note = @intFromFloat(nearest),
        .cents = 100.0 * (midi - nearest),
    };
}

pub fn midiToFrequency(note: f64) f64 {
    return 440.0 *
        @exp2((note - 69.0) / 12.0);
}
```

## **8. Interactive pitch conversion laboratory**

Detected frequency

440.0 Hz

A4 tuning reference

440 Hz

# **A4**

MIDI note

### **69**

Continuous pitch

### **69.000**

Period at 48 kHz

### **109.1**

Mathematical pitch conversion demonstration, not live microphone analysis.

# **Part IV — Monophonic pitch detection algorithms**

## **9. Algorithm comparison**

| Algorithm                 | Advantages                              | Limitations                       |
| ------------------------- | --------------------------------------- | --------------------------------- |
| Zero crossing             | Extremely inexpensive                   | Sensitive to harmonics and noise  |
| Autocorrelation           | Reliable periodicity detection          | Octave ambiguity                  |
| AMDF                      | Simple difference-based tracking        | Noise sensitivity                 |
| YIN                       | Strong general-purpose pitch estimation | Requires signal history           |
| McLeod Pitch Method       | Accurate musical pitch estimation       | Peak selection complexity         |
| Cepstrum                  | Detects harmonic periodicity            | FFT and window latency            |
| Harmonic product spectrum | Efficient harmonic detection            | Subharmonic errors                |
| SWIPE                     | Spectral pitch estimation               | Greater computational cost        |
| pYIN                      | Probabilistic temporal tracking         | Additional processing and latency |
| CREPE                     | Learned monophonic tracking             | Neural inference requirements     |

**I would implement YIN and MPM first**, then use spectral analysis to resolve difficult octave errors.

## **10. Normalized autocorrelation**

\\[ R(\tau)= \frac{\sum_nx[n]x[n+\tau]} {\sqrt{\sum_nx[n]^2 \sum_nx[n+\tau]^2}} \\]

### `autocorrelation.zig`

```zig
pub fn normalizedCorrelation(
    signal: []const f32,
    lag: usize,
) f64 {
    if (lag >= signal.len)
        return 0.0;

    var cross: f64 = 0.0;
    var energy_a: f64 = 0.0;
    var energy_b: f64 = 0.0;

    for (0..signal.len - lag) |i| {
        const a: f64 = signal[i];
        const b: f64 = signal[i + lag];

        cross += a * b;
        energy_a += a * a;
        energy_b += b * b;
    }

    const denominator =
        @sqrt(energy_a * energy_b);

    if (denominator < 1e-15)
        return 0.0;

    return cross / denominator;
}
```

The detector searches for correlation peaks within the configured instrument frequency range.

# **Part V — Native Zig YIN detector**

## **11. Difference function**

The YIN algorithm calculates:

\\[ d(\tau)= \sum\_{j=0}^{W-1} (x_j-x\_{j+\tau})^2 \\]

Then normalizes the difference function:

\\[ d'(\tau)= \frac{d(\tau)} {\frac{1}{\tau}\sum\_{j=1}^{\tau}d(j)} \\]

A small normalized difference indicates a likely period.

Illustrative normalized difference curve showing periodic minima.

## **12. Subsample interpolation**

Integer lag estimation is insufficient for accurate musical pitch.

Given a minimum at index \\(k\\), parabolic interpolation estimates its fractional position:

\\[ \delta= \frac{y\_{k-1}-y\_{k+1}} {2(y\_{k-1}-2y_k+y\_{k+1})} \\]

\\[ \tau=k+\delta \\]

```zig
pub fn parabolicOffset(
    left: f64,
    center: f64,
    right: f64,
) f64 {
    const denominator =
        2.0 * (left - 2.0 * center + right);

    if (@abs(denominator) < 1e-15)
        return 0.0;

    return @max(-0.5, @min(
        0.5,
        (left - right) / denominator,
    ));
}
```

## **13. Complete reference YIN kernel**

### `yin.zig`

```zig
const std = @import("std");

pub const Estimate = struct {
    frequency: f64,
    confidence: f64,
    period: f64,
};

pub fn detectYin(
    signal: []const f32,
    scratch: []f64,
    sample_rate: f64,
    minimum_hz: f64,
    maximum_hz: f64,
    threshold: f64,
) ?Estimate {
    if (minimum_hz <= 0.0 or
        maximum_hz <= minimum_hz or
        maximum_hz >= sample_rate * 0.5)
        return null;

    const min_lag: usize = @max(
        2,
        @as(usize, @intFromFloat(
            @ceil(sample_rate / maximum_hz),
        )),
    );

    const max_lag: usize = @intFromFloat(
        @floor(sample_rate / minimum_hz),
    );

    if (max_lag <= min_lag or
        scratch.len <= max_lag or
        signal.len <= max_lag)
        return null;

    const window = signal.len - max_lag;

    if (window < max_lag)
        return null;

    var energy: f64 = 0.0;

    for (signal[0..window]) |sample| {
        const x: f64 = sample;
        energy += x * x;
    }

    if (energy / @as(f64, @floatFromInt(window))
        < 1e-8)
        return null;

    scratch[0] = 1.0;

    var cumulative: f64 = 0.0;

    for (1..max_lag + 1) |lag| {
        var difference: f64 = 0.0;

        for (0..window) |i| {
            const a: f64 = signal[i];
            const b: f64 = signal[i + lag];

            const delta = a - b;
            difference += delta * delta;
        }

        cumulative += difference;

        scratch[lag] =
            if (cumulative > 1e-20)
                difference *
                    @as(f64, @floatFromInt(lag)) /
                    cumulative
            else
                1.0;
    }

    var lag = min_lag;

    while (lag <= max_lag) : (lag += 1) {
        if (scratch[lag] >= threshold)
            continue;

        while (lag < max_lag and
            scratch[lag + 1] < scratch[lag])
        {
            lag += 1;
        }

        const offset =
            if (lag > 0 and lag < max_lag)
                parabolicOffset(
                    scratch[lag - 1],
                    scratch[lag],
                    scratch[lag + 1],
                )
            else
                0.0;

        const period =
            @as(f64, @floatFromInt(lag)) +
            offset;

        return .{
            .frequency = sample_rate / period,
            .confidence = std.math.clamp(
                1.0 - scratch[lag], 0.0, 1.0,
            ),
            .period = period,
        };
    }

    return null;
}
```

This implementation requires preallocated scratch memory and finite, validated input parameters.

The confidence value is a periodicity heuristic, not a calibrated probability that the detected note is correct.

### **Suggested initial profiles**

| Profile        | Minimum pitch | Maximum pitch | YIN threshold |
| -------------- | ------------- | ------------- | ------------- |
| Voice          | 65 Hz         | 1,200 Hz      | 0.15          |
| Bass guitar    | 30 Hz         | 500 Hz        | 0.15          |
| Guitar         | 75 Hz         | 1,500 Hz      | 0.12          |
| Violin         | 180 Hz        | 3,000 Hz      | 0.12          |
| Whistling      | 300 Hz        | 4,000 Hz      | 0.10          |
| Universal mono | 30 Hz         | 4,000 Hz      | 0.15          |

These are proposed starting configurations, not measured optimal settings.

# **Part VI — McLeod Pitch Method**

## **14. Normalized square difference function**

MPM uses a normalized periodicity function:

\\[ NSDF(\tau)= \frac{ 2\sum_nx[n]x[n+\tau] }{ \sum_nx[n]^2+ \sum_nx[n+\tau]^2 } \\]

### `mpm.zig`

```zig
pub fn nsdf(
    signal: []const f32,
    lag: usize,
) f64 {
    if (lag >= signal.len)
        return 0.0;

    var correlation: f64 = 0.0;
    var energy: f64 = 0.0;

    for (0..signal.len - lag) |i| {
        const a: f64 = signal[i];
        const b: f64 = signal[i + lag];

        correlation += a * b;
        energy += a * a + b * b;
    }

    if (energy < 1e-15)
        return 0.0;

    return 2.0 * correlation / energy;
}
```

The complete MPM detector must identify positive-lobe peaks, select an appropriate early peak relative to the strongest candidate, and refine the result through interpolation.

MPM is an excellent second detector because it provides another periodicity estimate against which YIN can be compared.

## **15. Hybrid detector agreement**

Instead of averaging every frequency estimate, compare them in logarithmic pitch space.

\\[ D(f_1,f_2)= 1200\left|\log_2\frac{f_1}{f_2}\right| \\]

```zig
pub fn pitchDistanceCents(
    a: f64,
    b: f64,
) f64 {
    return 1200.0 *
        @abs(@log2(a / b));
}
```

If two independent detectors agree within a small number of cents, increase the combined confidence.

If they disagree by approximately 1,200 cents, investigate a possible octave error.

# **Part VII — Latency engineering**

## **16. The fundamental latency problem**

The amount of signal history needed depends strongly on the lowest frequency being tracked.

For \\(K\\) observed periods:

\\[ T\_{\mathrm{analysis}}=\frac{K}{f\_{\min}} \\]

### **Pitch tracking latency laboratory**

Lowest fundamental

82 Hz

Observed periods

2

Analysis hop size

64128256512

Signal history

# **24.39 ms**

History samples at 48 kHz

# **1171**

Analysis update interval

### **2.67 ms**

Analysis updates/sec

### **375.0**

Signal history and update interval are not measured end-to-end latency. Audio buffers, computation and note confirmation introduce additional delay.

## **17. Adaptive multirate detection**

A fixed 4,096-sample analysis window is not ideal for every instrument.

| Frequency range | Proposed history at 48 kHz | Duration |
| --------------- | -------------------------- | -------- |
| 30–80 Hz        | 4,096 samples              | 85.33 ms |
| 80–200 Hz       | 2,048 samples              | 42.67 ms |
| 200–500 Hz      | 1,024 samples              | 21.33 ms |
| 500–1,500 Hz    | 512 samples                | 10.67 ms |
| 1,500–4,000 Hz  | 256 samples                | 5.33 ms  |

A production engine should maintain several analysis resolutions simultaneously.

Low-frequency processing can also run on anti-aliased, decimated audio. This reduces computational cost without eliminating the physical need to observe sufficient waveform history.

# **Part VIII — Polyphonic pitch detection**

## **18. Why polyphonic tracking is harder**

A monophonic instrument can be approximated by a single harmonic series:

\\[ x(t)=\sum\_{h=1}^{H} A_h\cos(2\pi hf_0t+\phi_h) \\]

A polyphonic signal contains multiple harmonic series:

\\[ x(t)= \sum\_{v=1}^{V} \sum\_{h=1}^{H_v} A\_{v,h}\cos(2\pi hf_vt+\phi\_{v,h}) \\]

The problem is determining which spectral components belong to each fundamental.

For example, the second harmonic of C3 is C4. A naive detector might report both C3 and C4 even when only C3 is being played.

Three simultaneous harmonic series. Their partials can overlap, making individual fundamental estimation ambiguous.

## **19. Polyphonic algorithm families**

| Algorithm                        | Application                                      |
| -------------------------------- | ------------------------------------------------ |
| Harmonic summation               | Fast multiple-pitch candidate generation         |
| Harmonic product spectrum        | Fundamental estimation                           |
| Iterative spectral subtraction   | Separate overlapping harmonic structures         |
| Constant-Q transform             | Musical-frequency analysis                       |
| Nonnegative matrix factorization | Instrument template decomposition                |
| Sparse pursuit                   | Select a small number of active pitches          |
| Probabilistic latent models      | Multiple-source estimation                       |
| Neural transcription             | Learned note, onset and pitch-bend recognition   |
| Hybrid spectral-neural           | Confidence refinement and instrument constraints |

I would build three independent polyphonic backends: harmonic pursuit, template-based NMF and neural transcription.

# **Part IX — Spectral harmonic summation**

## **20. Harmonic candidate scoring**

Given a magnitude spectrum \\(X(f)\\), evaluate a candidate fundamental:

\\[ S(f_0)= \sum\_{h=1}^{H} w_hX(hf_0) \\]

A common harmonic weighting:

\\[ w_h=\frac{1}{h^\alpha} \\]

### `harmonic_salience.zig`

```zig
pub fn magnitudeAt(
    spectrum: []const f32,
    bin: f64,
) f64 {
    if (spectrum.len < 2 or bin < 0.0)
        return 0.0;

    const maximum: f64 =
        @floatFromInt(spectrum.len - 1);

    if (bin > maximum)
        return 0.0;

    const i: usize =
        @intFromFloat(@floor(bin));

    const j = @min(i + 1, spectrum.len - 1);

    const t = bin -
        @as(f64, @floatFromInt(i));

    const a: f64 = spectrum[i];
    const b: f64 = spectrum[j];

    return a + t * (b - a);
}

pub fn harmonicSalience(
    spectrum: []const f32,
    fundamental: f64,
    sample_rate: f64,
    fft_size: usize,
    harmonics: usize,
) f64 {
    if (fundamental <= 0.0)
        return 0.0;

    const bin_hz =
        sample_rate /
        @as(f64, @floatFromInt(fft_size));

    var score: f64 = 0.0;
    var weight_sum: f64 = 0.0;

    for (1..harmonics + 1) |h| {
        const harmonic: f64 = @floatFromInt(h);

        const frequency =
            fundamental * harmonic;

        if (frequency >= sample_rate * 0.5)
            break;

        const weight = 1.0 / @sqrt(harmonic);

        score += weight * magnitudeAt(
            spectrum,
            frequency / bin_hz,
        );

        weight_sum += weight;
    }

    return if (weight_sum > 0.0)
        score / weight_sum
    else
        0.0;
}
```

## **21. Generate a complete pitch salience map**

```zig
pub fn calculatePitchMap(
    spectrum: []const f32,
    sample_rate: f64,
    fft_size: usize,
    output: *[128]f64,
) void {
    for (output, 0..) |*score, note| {
        const midi: f64 =
            @floatFromInt(note);

        score.* = harmonicSalience(
            spectrum,
            midiToFrequency(midi),
            sample_rate,
            fft_size,
            12,
        );
    }
}
```

This produces a 128-note candidate map.

However, harmonic summation alone is not sufficient for reliable polyphonic transcription. It needs spectral whitening, harmonic competition, octave suppression and temporal note tracking.

# **Part X — Nonnegative matrix factorization**

## **22. Instrument template decomposition**

NMF is particularly useful when we know something about the instrument being recorded.

Represent a magnitude spectrogram as:

\\[ V\approx WH \\]

Where:

- \\(V\\) is the observed spectrogram.
- \\(W\\) contains spectral templates for individual notes.
- \\(H\\) contains their time-varying activations.

The optimization problem:

\\[ \min\_{H\geq0} \frac12\\|V-WH\\|\_F^2+ \lambda\\|H\\|\_1 \\]

The sparsity term discourages the engine from activating unnecessarily large numbers of notes.

## **23. Native single-frame template solver**

The following uses multiplicative updates with fixed nonnegative templates.

### `nmf.zig`

```zig
pub fn solveActivations(
    comptime Bins: usize,
    comptime Notes: usize,
    templates: *const [Notes][Bins]f32,
    observed: *const [Bins]f32,
    activation: *[Notes]f32,
    iterations: usize,
    sparsity: f32,
) void {
    var reconstruction: [Bins]f32 =
        undefined;

    for (activation) |*a| {
        a.* = @max(a.*, 1e-8);
    }

    for (0..iterations) |_| {
        @memset(&reconstruction, 0.0);

        for (0..Notes) |n| {
            for (0..Bins) |k| {
                reconstruction[k] +=
                    templates[n][k] *
                    activation[n];
            }
        }

        for (0..Notes) |n| {
            var numerator: f32 = 0.0;
            var denominator: f32 = 0.0;

            for (0..Bins) |k| {
                const w = templates[n][k];

                numerator += w * observed[k];

                denominator +=
                    w * reconstruction[k];
            }

            activation[n] *= numerator /
                @max(
                    denominator + sparsity,
                    1e-12,
                );
        }
    }
}
```

This kernel assumes nonnegative, consistently normalized templates and observations, and nonnegative sparsity.

For production, use SIMD dot products, warm-start activations from previous frames and evaluate convergence.

## **24. Instrument-specific template libraries**

We have a unique advantage because we are also developing our own synthesizers and physical instruments.

We can generate spectral templates directly from those instruments.

| Template family | Required variation                |
| --------------- | --------------------------------- |
| Piano           | Pitch, velocity, hammer hardness  |
| Acoustic guitar | String, fret, pluck position      |
| Electric guitar | Pickup position, articulation     |
| Bass guitar     | String, pluck, slap               |
| Violin          | Bow pressure, position, velocity  |
| Flute           | Breath pressure and register      |
| Brass           | Lip tension and excitation        |
| Voice           | Vowel, register and phonation     |
| Synthesizer     | Oscillator, filter and modulation |

Measured recordings would still be necessary to make these profiles robust against real instruments and recording conditions.

# **Part XI — Physical acoustic instrument models**

## **25. String inharmonicity**

Real strings do not always produce perfectly integer-spaced harmonics.

String stiffness introduces inharmonicity:

\\[ f_h=h f\_{\mathrm{ideal}} \sqrt{1+Bh^2} \\]

If we define \\(f_1\\) as the measured first partial:

\\[ f_h= hf_1 \sqrt{\frac{1+Bh^2}{1+B}} \\]

Where \\(B\\) is the inharmonicity coefficient.

### `string_model.zig`

```zig
pub fn stringPartialFrequency(
    fundamental: f64,
    harmonic: usize,
    stiffness: f64,
) f64 {
    const h: f64 = @floatFromInt(harmonic);
    const b = @max(stiffness, 0.0);

    return fundamental * h *
        @sqrt(
            (1.0 + b * h * h) /
            (1.0 + b),
        );
}
```

This is particularly important for piano transcription.

## **26. Pluck position and harmonic amplitude**

For an ideal string displaced at relative position \\(p\\):

\\[ A_h\propto \frac{\sin(\pi hp)}{h^2} \\]

```zig
const std = @import("std");

pub fn pluckedStringAmplitude(
    harmonic: usize,
    pluck_position: f64,
) f64 {
    if (harmonic == 0)
        return 0.0;

    const h: f64 =
        @floatFromInt(harmonic);

    return @abs(
        @sin(std.math.pi * h * pluck_position),
    ) / (h * h);
}
```

This is a reduced ideal-string displacement model. Pickup response, body resonance, damping and excitation type further shape the observed spectrum.

## **27. Physical harmonic profiles**

| Instrument  | Acoustic behavior to model                          |
| ----------- | --------------------------------------------------- |
| Piano       | Stiff strings, multiple detuned strings, soundboard |
| Guitar      | Pluck position, string damping, body resonance      |
| Bass        | Long periods, strong low harmonics                  |
| Violin      | Bowed Helmholtz motion and body resonances          |
| Clarinet    | Strong odd harmonics in lower registers             |
| Flute       | Air-jet excitation and breath noise                 |
| Trumpet     | Nonlinear lip excitation                            |
| Saxophone   | Reed excitation and bore resonances                 |
| Human voice | Glottal excitation and vocal-tract formants         |
| Bells       | Inharmonic modal frequencies                        |

This allows us to develop **instrument-aware pitch detection**, rather than assuming every acoustic instrument produces an identical harmonic spectrum.

# **Part XII — Note onset detection**

## **28. Pitch is not the same as note onset**

A vocalist can sustain A4 while continuously varying the pitch. A pianist can strike A4 repeatedly without changing its fundamental frequency.

Therefore, note onset detection must operate independently of pitch detection.

Spectral flux:

\\[ F_t= \sum_k \max(0,M_t[k]-M\_{t-1}[k]) \\]

```zig
pub fn spectralFlux(
    previous: []const f32,
    current: []const f32,
) f64 {
    var flux: f64 = 0.0;

    const count =
        @min(previous.len, current.len);

    for (0..count) |i| {
        flux += @max(
            0.0,
            @as(f64, current[i]) -
            @as(f64, previous[i]),
        );
    }

    return flux;
}
```

A professional onset detector should use several features:

| Feature                       | Detects                      |
| ----------------------------- | ---------------------------- |
| Energy increase               | Strong attacks               |
| Spectral flux                 | Changes in frequency content |
| Complex spectral difference   | Phase and magnitude changes  |
| High-frequency content        | Percussive attacks           |
| Harmonic activation change    | New pitched notes            |
| Pitch discontinuity           | Melodic note transitions     |
| Instrument-specific transient | Plucks, strikes, tonguing    |

# **Part XIII — Note tracking state machine**

## **29. Convert continuous pitch into discrete notes**

\#chatgpt-mermaid-\_r_fgc\_{font-family:-apple-system-body,ui-sans-serif,-apple-system,system-ui,"Segoe UI",Helvetica,"Apple Color Emoji",Arial,sans-serif,"Segoe UI Emoji","Segoe UI Symbol";font-size:16px;fill:rgb(237, 237, 237);}@keyframes edge-animation-frame{from{stroke-dashoffset:0;}}@keyframes dash{to{stroke-dashoffset:0;}}#chatgpt-mermaid-\_r_fgc\_ .edge-animation-slow{stroke-dasharray:9,5!important;stroke-dashoffset:900;animation:dash 50s linear infinite;stroke-linecap:round;}#chatgpt-mermaid-\_r_fgc\_ .edge-animation-fast{stroke-dasharray:9,5!important;stroke-dashoffset:900;animation:dash 20s linear infinite;stroke-linecap:round;}#chatgpt-mermaid-\_r_fgc\_ .error-icon{fill:rgb(48, 48, 48);}#chatgpt-mermaid-\_r_fgc\_ .error-text{fill:rgb(237, 237, 237);stroke:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ .edge-thickness-normal{stroke-width:1px;}#chatgpt-mermaid-\_r_fgc\_ .edge-thickness-thick{stroke-width:3.5px;}#chatgpt-mermaid-\_r_fgc\_ .edge-pattern-solid{stroke-dasharray:0;}#chatgpt-mermaid-\_r_fgc\_ .edge-thickness-invisible{stroke-width:0;fill:none;}#chatgpt-mermaid-\_r_fgc\_ .edge-pattern-dashed{stroke-dasharray:3;}#chatgpt-mermaid-\_r_fgc\_ .edge-pattern-dotted{stroke-dasharray:2;}#chatgpt-mermaid-\_r_fgc\_ .marker{fill:rgb(175, 175, 175);stroke:rgb(175, 175, 175);}#chatgpt-mermaid-\_r_fgc\_ .marker.cross{stroke:rgb(175, 175, 175);}#chatgpt-mermaid-\_r_fgc\_ svg{font-family:-apple-system-body,ui-sans-serif,-apple-system,system-ui,"Segoe UI",Helvetica,"Apple Color Emoji",Arial,sans-serif,"Segoe UI Emoji","Segoe UI Symbol";font-size:16px;}#chatgpt-mermaid-\_r_fgc\_ p{margin:0;}#chatgpt-mermaid-\_r_fgc\_ defs [id$="-barbEnd"]{fill:rgb(175, 175, 175);stroke:rgb(175, 175, 175);}#chatgpt-mermaid-\_r_fgc\_ g.stateGroup text{fill:rgb(31, 78, 148);stroke:none;font-size:10px;}#chatgpt-mermaid-\_r_fgc\_ g.stateGroup text{fill:rgb(237, 237, 237);stroke:none;font-size:10px;}#chatgpt-mermaid-\_r_fgc\_ g.stateGroup .state-title{font-weight:bolder;fill:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ g.stateGroup rect{fill:rgb(9, 23, 44);stroke:rgb(31, 78, 148);}#chatgpt-mermaid-\_r_fgc\_ g.stateGroup line{stroke:rgb(175, 175, 175);stroke-width:1;}#chatgpt-mermaid-\_r_fgc\_ .transition{stroke:rgb(175, 175, 175);stroke-width:1;fill:none;}#chatgpt-mermaid-\_r_fgc\_ .stateGroup .composit{fill:transparent;border-bottom:1px;}#chatgpt-mermaid-\_r_fgc\_ .stateGroup .alt-composit{fill:#e0e0e0;border-bottom:1px;}#chatgpt-mermaid-\_r_fgc\_ .state-note{stroke:rgb(58, 132, 63);fill:rgb(48, 48, 48);}#chatgpt-mermaid-\_r_fgc\_ .state-note text{fill:rgb(237, 237, 237);stroke:none;font-size:10px;}#chatgpt-mermaid-\_r_fgc\_ .stateLabel .box{stroke:none;stroke-width:0;fill:rgb(9, 23, 44);opacity:0.5;}#chatgpt-mermaid-\_r_fgc\_ .edgeLabel .label rect{fill:rgb(9, 23, 44);opacity:0.5;}#chatgpt-mermaid-\_r_fgc\_ .edgeLabel{background-color:rgb(0, 0, 0);text-align:center;}#chatgpt-mermaid-\_r_fgc\_ .edgeLabel p{background-color:rgb(0, 0, 0);}#chatgpt-mermaid-\_r_fgc\_ .edgeLabel rect{opacity:0.5;background-color:rgb(0, 0, 0);fill:rgb(0, 0, 0);}#chatgpt-mermaid-\_r_fgc\_ .edgeLabel .label text{fill:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ .label div .edgeLabel{color:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ .stateLabel text{fill:rgb(237, 237, 237);font-size:10px;font-weight:bold;}#chatgpt-mermaid-\_r_fgc\_ .node circle.state-start{fill:rgb(175, 175, 175);stroke:rgb(175, 175, 175);}#chatgpt-mermaid-\_r_fgc\_ .node .fork-join{fill:rgb(175, 175, 175);stroke:rgb(175, 175, 175);}#chatgpt-mermaid-\_r_fgc\_ .node circle.state-end{fill:rgb(31, 78, 148);stroke:transparent;stroke-width:1.5;}#chatgpt-mermaid-\_r_fgc\_ .end-state-inner{fill:transparent;stroke-width:1.5;}#chatgpt-mermaid-\_r_fgc\_ .node rect{fill:rgb(9, 23, 44);stroke:rgb(31, 78, 148);stroke-width:1px;}#chatgpt-mermaid-\_r_fgc\_ .node polygon{fill:rgb(9, 23, 44);stroke:rgb(31, 78, 148);stroke-width:1px;}#chatgpt-mermaid-\_r_fgc\_ [id$="-barbEnd"]{fill:rgb(175, 175, 175);}#chatgpt-mermaid-\_r_fgc\_ .statediagram-cluster rect{fill:rgb(9, 23, 44);stroke:rgb(31, 78, 148);stroke-width:1px;}#chatgpt-mermaid-\_r_fgc\_ .cluster-label,#chatgpt-mermaid-\_r_fgc\_ .nodeLabel{color:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ .statediagram-cluster rect.outer{rx:5px;ry:5px;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-state .divider{stroke:rgb(31, 78, 148);}#chatgpt-mermaid-\_r_fgc\_ .statediagram-state .title-state{rx:5px;ry:5px;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-cluster.statediagram-cluster .inner{fill:transparent;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-cluster.statediagram-cluster-alt .inner{fill:rgb(48, 48, 48);}#chatgpt-mermaid-\_r_fgc\_ .statediagram-cluster .inner{rx:0;ry:0;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-state rect.basic{rx:5px;ry:5px;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-state rect.divider{stroke-dasharray:10,10;fill:rgb(48, 48, 48);}#chatgpt-mermaid-\_r_fgc\_ .note-edge{stroke-dasharray:5;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-note rect{fill:rgb(48, 48, 48);stroke:rgb(58, 132, 63);stroke-width:1px;rx:0;ry:0;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-note rect{fill:rgb(48, 48, 48);stroke:rgb(58, 132, 63);stroke-width:1px;rx:0;ry:0;}#chatgpt-mermaid-\_r_fgc\_ .statediagram-note text{fill:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ .statediagram-note .nodeLabel{color:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ .statediagram .edgeLabel{color:red;}#chatgpt-mermaid-\_r_fgc\_ [id$="-dependencyStart"],#chatgpt-mermaid-\_r_fgc\_ [id$="-dependencyEnd"]{fill:rgb(175, 175, 175);stroke:rgb(175, 175, 175);stroke-width:1;}#chatgpt-mermaid-\_r_fgc\_ .statediagramTitleText{text-anchor:middle;font-size:18px;fill:rgb(237, 237, 237);}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].statediagram-cluster rect{fill:rgb(9, 23, 44);stroke:url(#chatgpt-mermaid-\_r_fgc\_-gradient);stroke-width:1;}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].statediagram-cluster rect.outer{rx:5px;ry:5px;filter:drop-shadow( 1px 2px 2px rgba(185,185,185,1));}#chatgpt-mermaid-\_r_fgc\_ .node .neo-node{stroke:rgb(31, 78, 148);}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node rect,#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].cluster rect,#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node polygon{stroke:url(#chatgpt-mermaid-\_r_fgc\_-gradient);filter:drop-shadow( 1px 2px 2px rgba(185,185,185,1));}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].swimlane.cluster rect{filter:none;}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node path{stroke:url(#chatgpt-mermaid-\_r_fgc\_-gradient);stroke-width:1px;}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node .outer-path{filter:drop-shadow( 1px 2px 2px rgba(185,185,185,1));}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node .neo-line path{stroke:rgb(31, 78, 148);filter:none;}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node circle{stroke:url(#chatgpt-mermaid-\_r_fgc\_-gradient);filter:drop-shadow( 1px 2px 2px rgba(185,185,185,1));}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].node circle .state-start{fill:#000000;}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].icon-shape .icon{fill:url(#chatgpt-mermaid-\_r_fgc\_-gradient);filter:drop-shadow( 1px 2px 2px rgba(185,185,185,1));}#chatgpt-mermaid-\_r_fgc\_ [data-look="neo"].icon-shape .icon-neo path{stroke:url(#chatgpt-mermaid-\_r_fgc\_-gradient);filter:drop-shadow( 1px 2px 2px rgba(185,185,185,1));}#chatgpt-mermaid-\_r_fgc\_ :root{--mermaid-font-family:-apple-system-body,ui-sans-serif,-apple-system,system-ui,"Segoe UI",Helvetica,"Apple Color Emoji",Arial,sans-serif,"Segoe UI Emoji","Segoe UI Symbol";}SilenceCandidateActiveReleasePitch detectedStable confirmationConfidence lostVibrato or pitch bendNew pitch or onsetSignal weakensSignal returnsRelease confirmed

The tracker needs hysteresis so that minor pitch fluctuations do not produce repeated MIDI note-on and note-off events.

## **30. Native monophonic note tracker**

### `note_tracker.zig`

```zig
const std = @import("std");

pub const Observation = struct {
    midi: f64,
    confidence: f64,
    rms: f64,
    onset: bool = false,
};

pub const Event = union(enum) {
    note_on: struct {
        note: u8,
        velocity: u8,
    },

    note_off: u8,

    pitch_bend: f64,
};

pub const NoteTracker = struct {
    active_note: ?u8 = null,
    candidate: ?u8 = null,

    candidate_frames: u32 = 0,
    silent_frames: u32 = 0,

    attack_frames: u32 = 2,
    release_frames: u32 = 3,

    confidence_threshold: f64 = 0.85,
    minimum_rms: f64 = 0.003,

    transition_semitones: f64 = 0.75,

    pub fn process(
        self: *NoteTracker,
        observation: Observation,
    ) [2]?Event {
        var result: [2]?Event = .{ null, null };

        const valid =
            std.math.isFinite(observation.midi) and
            observation.confidence >=
                self.confidence_threshold and
            observation.rms >= self.minimum_rms and
            observation.midi >= 0.0 and
            observation.midi <= 127.0;

        if (!valid) {
            self.candidate = null;
            self.candidate_frames = 0;
            self.silent_frames +|= 1;

            if (self.silent_frames >=
                self.release_frames)
            {
                if (self.active_note) |note| {
                    result[0] = .{ .note_off = note };
                    self.active_note = null;
                }
            }

            return result;
        }

        self.silent_frames = 0;

        const nearest: u8 =
            @intFromFloat(@round(observation.midi));

        if (self.active_note) |active| {
            const deviation =
                observation.midi -
                @as(f64, @floatFromInt(active));

            if (@abs(deviation) <
                self.transition_semitones and
                !observation.onset)
            {
                self.candidate = null;
                self.candidate_frames = 0;

                result[0] = .{
                    .pitch_bend = deviation,
                };

                return result;
            }
        }

        if (self.candidate == nearest) {
            self.candidate_frames +|= 1;
        } else {
            self.candidate = nearest;
            self.candidate_frames = 1;
        }

        if (self.candidate_frames <
            self.attack_frames)
            return result;

        const velocity = rmsToVelocity(
            observation.rms,
        );

        const on = Event{
            .note_on = .{
                .note = nearest,
                .velocity = velocity,
            },
        };

        if (self.active_note) |previous| {
            result[0] = .{ .note_off = previous };
            result[1] = on;
        } else {
            result[0] = on;
        }

        self.active_note = nearest;
        self.candidate = null;
        self.candidate_frames = 0;

        return result;
    }
};
```

This is an initial monophonic state machine. Production repeated-note detection should latch onset events through the confirmation interval, and the transition logic should support separate legato, glissando and retrigger policies.

# **Part XIV — Velocity and expressive performance**

## **31. Amplitude-to-velocity conversion**

MIDI velocity should generally be mapped logarithmically rather than directly from linear audio amplitude.

\\[ L=20\log\_{10}(A) \\]

\\[ v=1+126 \left[ \operatorname{clamp} \left( \frac{L-L\_{\min}}{L\_{\max}-L\_{\min}}, 0,1 \right) \right]^\gamma \\]

```zig
pub fn rmsToVelocity(rms: f64) u8 {
    const db =
        20.0 * @log10(@max(rms, 1e-9));

    const normalized = @max(
        0.0,
        @min(1.0, (db + 60.0) / 54.0),
    );

    return @intFromFloat(
        @round(
            1.0 + 126.0 * @sqrt(normalized),
        ),
    );
}
```

For acoustic instruments, velocity should ideally be estimated from attack energy rather than sustained RMS alone.

## **32. Continuous expression extraction**

Our device should generate much more than ordinary note events.

| Audio feature         | MIDI or native destination |
| --------------------- | -------------------------- |
| Fundamental frequency | Note pitch                 |
| Pitch deviation       | Pitch bend                 |
| Amplitude envelope    | Expression or pressure     |
| Spectral centroid     | Timbre / filter cutoff     |
| Breath intensity      | Breath controller          |
| Vibrato               | Per-note pitch modulation  |
| Harmonicity           | Oscillator waveform morph  |
| Attack strength       | Velocity                   |
| Spectral flatness     | Noise amount               |
| Formant movement      | Vocal filter modulation    |
| Transient brightness  | Filter envelope            |
| Audio roughness       | FM index or distortion     |

This would allow a human voice to control a synthesizer almost as if it were an expressive acoustic instrument.

## **33. Spectral centroid**

\\[ C= \frac{\sum_kf_kM_k} {\sum_kM_k} \\]

```zig
pub fn spectralCentroid(
    magnitude: []const f32,
    bin_hz: f64,
) f64 {
    var weighted: f64 = 0.0;
    var total: f64 = 0.0;

    for (magnitude, 0..) |value, k| {
        const amplitude: f64 = @max(value, 0.0);

        weighted += amplitude *
            @as(f64, @floatFromInt(k)) *
            bin_hz;

        total += amplitude;
    }

    return if (total > 1e-12)
        weighted / total
    else
        0.0;
}
```

Map the centroid logarithmically into a normalized timbre control and smooth it before applying it to synthesis parameters.

# **Part XV — Pitch bends and MPE**

## **34. MIDI pitch bend encoding**

MIDI 1.0 pitch bend uses a 14-bit value:

\\[ b\in[0,16383] \\]

The center value is 8192.

For pitch deviation \\(\Delta p\\) and configured bend range \\(R\\):

\\[ b\approx8192+ 8192\frac{\Delta p}{R} \\]

```zig
pub fn encodePitchBend(
    semitones: f64,
    range: f64,
) u14 {
    if (range <= 0.0)
        return 8192;

    const value =
        8192.0 +
        8192.0 * semitones / range;

    return @intFromFloat(
        @round(@max(
            0.0,
            @min(16383.0, value),
        )),
    );
}
```

The receiving instrument must use the same bend range.

## **35. Polyphonic expression**

Ordinary channel-wide pitch bend cannot independently bend several notes on the same MIDI channel.

For polyphonic acoustic tracking, support:

| Output mode | Behavior                                               |
| ----------- | ------------------------------------------------------ |
| MIDI 1.0    | Discrete notes and channel expression                  |
| MPE         | Independent member-channel expression                  |
| MIDI 2.0    | Supported per-note pitch and expression messages       |
| CLAP        | Native note IDs and note-expression events             |
| Native Zig  | Continuous frequency and arbitrary per-note parameters |
| CV/Gate     | Pitch and gate control through suitable hardware       |

Our internal engine should use continuous pitch and stable note IDs, translating into external protocols only at the output boundary.

# **Part XVI — Polyphonic voice tracking**

## **36. Frame-to-frame note association**

A polyphonic detector generates a set of pitch candidates each analysis frame.

\\[ P_t=\\{p_1,p_2,\ldots,p_N\\} \\]

We must associate those candidates with previously active notes.

A matching cost:

\\[ C\_{ij}= w_p|p_i-p_j| +w_a|A_i-A_j| +w_hD\_{\mathrm{harmonic}} +w_oD\_{\mathrm{onset}} \\]

Use greedy matching for a lightweight prototype and a Hungarian assignment or min-cost matching algorithm for more complex polyphonic tracking.

```zig
pub const TrackedVoice = struct {
    id: u64,

    active: bool = false,

    pitch: f64 = 0.0,
    anchor_note: u8 = 60,

    amplitude: f64 = 0.0,
    confidence: f64 = 0.0,

    onset_sample: i64 = 0,
    last_seen_sample: i64 = 0,

    missing_frames: u16 = 0,

    expression: f32 = 0.0,
    timbre: f32 = 0.0,
};

pub const PitchCandidate = struct {
    pitch: f64,
    amplitude: f64,
    confidence: f64,
};

pub fn associationCost(
    voice: TrackedVoice,
    candidate: PitchCandidate,
) f64 {
    return
        2.0 * @abs(voice.pitch - candidate.pitch) +
        0.5 * @abs(
            voice.amplitude - candidate.amplitude,
        ) +
        0.5 * (1.0 - candidate.confidence);
}
```

A complete association engine must support unmatched candidates, disappearing voices, repeated notes and explicit maximum matching distances.

# **Part XVII — Neural pitch transcription**

## **37. Machine-learning research targets**

| Architecture      | Application                               |
| ----------------- | ----------------------------------------- |
| CREPE             | Monophonic fundamental frequency          |
| pYIN              | Probabilistic monophonic tracking         |
| Basic Pitch       | Lightweight polyphonic note transcription |
| Onsets and Frames | Piano transcription                       |
| MT3               | Multi-instrument transcription            |
| YourMT3+          | Multi-instrument transcription research   |
| RMVPE             | Vocal fundamental estimation              |
| SPICE             | Learned pitch estimation                  |
| DDSP              | Harmonic and noise decomposition          |

### **Recommended engineering strategy**

Start with deterministic DSP for live monophonic tracking. Use Basic Pitch-style inference for general-purpose offline polyphonic transcription. Add instrument-specific neural models when we have sufficient training and validation data.

## **38. Neural model outputs**

A useful transcription model can predict three separate matrices:

\\[ O\_{t,n}=\text{onset activation} \\]

\\[ A\_{t,n}=\text{note activation} \\]

\\[ P\_{t,k}=\text{fine pitch activation} \\]

Where \\(t\\) is time, \\(n\\) is a discrete note and \\(k\\) is a higher-resolution pitch bin.

```zig
pub const NeuralPitchFrame = struct {
    sample_position: i64,

    onset: [128]f32,
    activation: [128]f32,

    // Three pitch bins per semitone.
    fine_pitch: [384]f32,
};
```

This is our proposed model interface, not the exact tensor layout of Basic Pitch.

## **39. Native inference interface**

```zig
pub const TranscriptionBackend = struct {
    context: *anyopaque,

    analyze: *const fn (
        context: *anyopaque,
        audio: []const f32,
        output: []NeuralPitchFrame,
    ) usize,

    reset: *const fn (
        context: *anyopaque,
    ) void,

    latency_samples: u32,
};
```

Initial development could use Python and PyTorch for training, ONNX Runtime through its C interface for deployment, and native Zig for preprocessing, event decoding and DAW integration.

Long term, we could implement specialized native inference kernels for the models we actually use.

Neural inference should initially run on background workers rather than inside the audio callback.

# **Part XVIII — Audio-to-MIDI editor prototype**

## **40. Transcription review workstation**

The user should be able to inspect detected notes before committing them to a MIDI clip.

### **MEGA Pitch — Transcription editor**

Demo recording

MonophonicPolyphonic

Detection confidence threshold

65%

Timing quantization

Off1/81/161/32

Accepted notes

# **12**

Rejected notes

# **2**

Export transcription event dataDemonstration using synthetic note candidates. It does not analyze microphone audio or execute a transcription model.

The production editor should support:

| Editing operation    | Function                              |
| -------------------- | ------------------------------------- |
| Accept/reject        | Remove false detections               |
| Split note           | Separate repeated articulations       |
| Merge notes          | Repair fragmented sustained notes     |
| Octave correction    | Resolve harmonic detection errors     |
| Reassign instrument  | Correct source identification         |
| Adjust onset         | Repair transient timing               |
| Adjust release       | Correct note duration                 |
| Edit pitch contour   | Preserve or simplify vibrato          |
| Quantize notation    | Clean up sheet music                  |
| Preserve performance | Retain original timing and expression |
| Convert to MIDI clip | Commit editable musical events        |

# **Part XIX — Vocal performance tracking**

## **41. Specialized voice mode**

Voice tracking introduces challenges not normally found in synthesizer recordings.

| Vocal behavior | Required processing                               |
| -------------- | ------------------------------------------------- |
| Vibrato        | Preserve continuous pitch movement                |
| Portamento     | Avoid unnecessary note retriggers                 |
| Breath         | Suppress false pitched notes                      |
| Sibilance      | Detect unvoiced consonants                        |
| Vocal fry      | Handle irregular periodicity                      |
| Falsetto       | Avoid octave errors                               |
| Diphthongs     | Track changing spectral envelopes                 |
| Melisma        | Recognize multiple notes per syllable             |
| Rap            | Detect rhythmic syllables without requiring pitch |
| Humming        | Track weak upper harmonic content                 |

## **42. Separate pitch contour from note identity**

Discrete MIDI notes

Continuous vocal pitch

We should preserve both representations, just as MEGA Score preserves written rhythm independently of performed rhythm.

## **43. Vibrato analysis**

A simplified vibrato model:

\\[ p(t)=p_0+ A_v\sin(2\pi f_vt+\phi) \\]

Extract:

- Average note pitch.
- Vibrato depth in cents.
- Vibrato rate in hertz.
- Vibrato onset time.
- Pitch drift.
- Portamento duration.

These parameters can directly control our analog, FM, physical and wavetable synthesizers.

# **Part XX — Instrument-specific transcription**

## **44. Guitar string assignment**

For standard guitar tuning, the open-string MIDI notes are:

\\[ E_2,A_2,D_3,G_3,B_3,E_4 \\]

\\[ [40,45,50,55,59,64] \\]

A note is playable on a string if:

\\[ 0\leq n-n\_{\mathrm{open}}\leq F\_{\max} \\]

```zig
pub fn possibleGuitarStrings(
    midi_note: i16,
    maximum_fret: i16,
) u6 {
    const tuning = [6]i16{
        40, 45, 50, 55, 59, 64,
    };

    var mask: u6 = 0;

    for (tuning, 0..) |open, i| {
        const fret = midi_note - open;

        if (fret >= 0 and fret <= maximum_fret) {
            mask |= @as(u6, 1) <<
                @as(u3, @intCast(i));
        }
    }

    return mask;
}
```

This could connect directly to our MEGA Score tablature editor.

A more advanced solver should consider simultaneous string availability, fret span, hand position and previous fingering. The result is a plausible fingering, not necessarily the original guitarist's exact fingering.

## **45. Piano-specific transcription**

Piano tracking should model:

| Feature                    | Reason                                 |
| -------------------------- | -------------------------------------- |
| String inharmonicity       | Stretched partial frequencies          |
| Multiple strings           | Beating and detuning                   |
| Sustain pedal              | Notes continue after key release       |
| Sympathetic resonance      | Unstruck strings can vibrate           |
| Hammer transients          | Reliable onset detection               |
| Velocity-dependent spectra | Dynamic timbre                         |
| Repeated notes             | New attacks during sustained resonance |

The piano transcription model should distinguish estimated key-release timing from audible acoustic decay.

# **Part XXI — Harmony and scale-aware tracking**

## **46. Three pitch correction modes**

| Mode        | Behavior                                    |
| ----------- | ------------------------------------------- |
| Chromatic   | Detect and output nearest chromatic note    |
| Scale aware | Prefer notes in a selected scale            |
| Chord aware | Prefer notes compatible with active harmony |

For candidate note \\(n\\):

\\[ J(n)= |p-n|+ \lambda_s I\_{\mathrm{outside\ scale}}+ \lambda_c I\_{\mathrm{outside\ chord}} \\]

```zig
pub fn harmonicPitchCost(
    detected_pitch: f64,
    candidate: u8,
    scale_mask: u12,
    chord_mask: u12,
    scale_penalty: f64,
    chord_penalty: f64,
) f64 {
    const pc: u4 =
        @intCast(candidate % 12);

    const bit =
        @as(u12, 1) << pc;

    var cost = @abs(
        detected_pitch -
        @as(f64, @floatFromInt(candidate)),
    );

    if ((scale_mask & bit) == 0)
        cost += scale_penalty;

    if ((chord_mask & bit) == 0)
        cost += chord_penalty;

    return cost;
}
```

This integrates directly with MEGA Harmony.

For transcription accuracy, harmonic constraints should be optional. They should never silently erase intentional chromatic notes from the original performance.

# **Part XXII — DAW integration**

## **47. Audio-to-composition workflow**

```plaintext
Audio recording
      │
      ├── MEGA Stem
      │      ├── Vocals
      │      ├── Bass
      │      ├── Drums
      │      └── Other instruments
      │
      ▼
MEGA Pitch
      │
      ├── Pitch contours
      ├── Note events
      ├── Onset events
      └── Expression curves
      │
      ├── Piano roll
      ├── MEGA Score
      ├── MEGA Harmony
      ├── MEGA Tracker
      └── MEGA Lyric
```

This would allow users to record a musical idea with their voice, convert it to MIDI, harmonize it, generate supporting basslines, write lyrics and automatically produce a readable musical score.

## **48. Native event representation**

```zig
pub const AudioNote = struct {
    id: u64,

    source_track_id: u64,

    start_sample: i64,
    end_sample: i64,

    midi_pitch: f64,

    velocity: u8,
    confidence: f32,

    instrument_id: ?u32 = null,

    pitch_curve_id: ?u64 = null,
    expression_curve_id: ?u64 = null,
    timbre_curve_id: ?u64 = null,

    lyric_syllable_id: ?u64 = null,
};
```

The DAW converts these sample positions through its authoritative tempo map into our existing 960,000 PPQ musical time representation.

Offline transcription should preserve the original sample positions even after the user quantizes the MIDI clip.

# **Part XXIII — Original performance instruments**

## **49. Voice-controlled synthesis**

The most interesting feature is using detected audio characteristics to control our existing instruments.

| Device              | Mapping                                                |
| ------------------- | ------------------------------------------------------ |
| Voice Acid          | Vocal pitch controls TB-303-style oscillator           |
| Voice FM            | Pitch and brightness control FM operators              |
| Voice Buchla        | Vocal amplitude controls lowpass gates                 |
| Voice Wave          | Formant movement controls wavetable position           |
| Voice Grain         | Syllable density controls granular synthesis           |
| Voice Choir         | One voice generates polyphonic harmonies               |
| Voice Physical      | Vocal pitch excites physical resonators                |
| Guitar Orchestra    | Guitar notes trigger layered orchestral instruments    |
| Bass Modular        | Bass pitch controls modular synthesizers               |
| Acoustic Tracker    | Detected notes generate tracker events                 |
| Beatbox Drum        | Vocal percussion triggers drum machines                |
| Spectral Controller | Audio features become modulation signals               |
| Harmonic Follower   | Detect chords and drive other instruments              |
| Voice Counterpoint  | Generate independent melodies from singing             |
| Acoustic Morph      | Blend original instrument with synthesized replacement |

## **50. Voice-to-synth modulation example**

```zig
pub const VoiceControl = struct {
    frequency: f64,
    gate: bool,

    amplitude: f64,
    brightness: f64,
    voicing: f64,

    vibrato_cents: f64,
};

pub const SynthControl = struct {
    oscillator_hz: f64,
    filter_cutoff: f64,
    vca_gain: f64,
    fm_index: f64,
    noise_amount: f64,
};

pub fn mapVoiceToSynth(
    voice: VoiceControl,
) SynthControl {
    const brightness =
        @max(0.0, @min(1.0, voice.brightness));

    const voicing =
        @max(0.0, @min(1.0, voice.voicing));

    return .{
        .oscillator_hz = voice.frequency,

        .filter_cutoff =
            100.0 * @exp2(brightness * 7.0),

        .vca_gain =
            if (voice.gate)
                voice.amplitude
            else
                0.0,

        .fm_index = brightness * 4.0,

        .noise_amount = 1.0 - voicing,
    };
}
```

This creates an expressive audio-controlled synthesizer rather than simply converting a microphone signal into keyboard notes.

# **Part XXIV — Real-time performance engineering**

## **51. SIMD acceleration**

The YIN difference function is particularly suitable for SIMD processing.

```zig
pub fn differenceSIMD(
    a: []const f32,
    b: []const f32,
) f64 {
    const Lanes = 8;
    const Vec = @Vector(Lanes, f32);

    const count = @min(a.len, b.len);

    var accumulator: Vec = @splat(0.0);

    var i: usize = 0;

    while (i + Lanes <= count) : (i += Lanes) {
        const x: Vec = a[i..][0..Lanes].*;
        const y: Vec = b[i..][0..Lanes].*;

        const delta = x - y;

        accumulator += delta * delta;
    }

    var result: f64 =
        @reduce(.Add, accumulator);

    while (i < count) : (i += 1) {
        const delta: f64 =
            @as(f64, a[i]) - @as(f64, b[i]);

        result += delta * delta;
    }

    return result;
}
```

For large windows, FFT-based correlation and decimated analysis may outperform direct SIMD lag scanning.

## **52. Thread architecture**

| Thread                 | Responsibility                           |
| ---------------------- | ---------------------------------------- |
| Audio callback         | Capture samples and consume ready events |
| Low-latency DSP worker | Monophonic pitch and onset analysis      |
| Spectral worker        | FFT and polyphonic candidate extraction  |
| Neural worker          | Model inference                          |
| Transcription worker   | Note segmentation and optimization       |
| UI thread              | Pitch contour and editor rendering       |
| Asset worker           | Offline clip analysis and caching        |

The audio thread should never wait for a neural model or spectral worker.

Use bounded single-producer/single-consumer queues, preallocated buffers and timestamped results. Live MIDI events must not be emitted into the past; estimated acoustic onset timestamps can be preserved separately for recorded clip correction.

## **53. Proposed performance targets**

| Mode                       | Engineering target                           |
| -------------------------- | -------------------------------------------- |
| High-register monophonic   | 5–15 ms detection latency                    |
| General vocal tracking     | 15–35 ms                                     |
| Low bass tracking          | 40–100 ms                                    |
| Polyphonic live tracking   | 30–100 ms, instrument dependent              |
| Offline transcription      | Faster than real time where practical        |
| Continuous pitch precision | Within 5 cents on clean sustained test tones |
| Polyphony                  | Up to 16 live candidate voices initially     |
| Audio-thread allocations   | Zero                                         |
| Native platforms           | x86-64 and ARM64                             |
| Plugin interface           | CLAP audio-to-note processing                |

These are development targets, not benchmark results. Actual latency and accuracy will depend on the algorithm, signal, audio hardware and processing configuration.

# **Part XXV — Native Studio Lab primitives**

## **54. Programmable pitch analysis**

| Primitive               | Function                      |
| ----------------------- | ----------------------------- |
| `pitch.yin`             | YIN fundamental detection     |
| `pitch.mpm`             | McLeod periodicity detection  |
| `pitch.autocorrelation` | Periodic signal analysis      |
| `pitch.cepstrum`        | Spectral periodicity          |
| `pitch.harmonic.sum`    | Harmonic salience             |
| `pitch.poly.nmf`        | Template-based decomposition  |
| `pitch.poly.neural`     | Neural transcription          |
| `pitch.confidence`      | Candidate confidence          |
| `pitch.track`           | Temporal note association     |
| `pitch.segment`         | Note onset and release        |
| `pitch.to_midi`         | Frequency conversion          |
| `pitch.bend`            | Continuous expression         |
| `pitch.quantize`        | Musical pitch correction      |
| `pitch.vibrato`         | Vibrato extraction            |
| `pitch.onset`           | Attack detection              |
| `pitch.velocity`        | Dynamic expression            |
| `pitch.timbre`          | Spectral brightness           |
| `pitch.voicing`         | Periodic/noise classification |
| `pitch.string.assign`   | Guitar fingering candidates   |
| `pitch.harmony`         | Chord recognition             |
| `pitch.export`          | Musical event conversion      |

### **Proposed Studio Lab device**

```plaintext
device VoiceToAnalog {

    input = microphone;

    analysis {
        mode = monophonic;
        detector = hybrid(yin, mpm);

        range = 65 Hz .. 1200 Hz;

        confidence = 85%;
        onset_confirmation = 2 frames;
    }

    tracking {
        preserve_vibrato = true;
        preserve_glides = true;

        scale = harmony.active_scale;
        scale_lock = false;
    }

    expression {
        amplitude -> vca.gain;
        brightness -> filter.cutoff;
        pitch -> oscillator.frequency;
        breath -> noise.level;
    }

    instrument {
        oscillator = analog.cem3340;
        filter = analog.ir3109;
        amplifier = analog.ota_vca;
    }

    output {
        audio = stereo;
        midi = mpe;
        record = score_clip;
    }
}
```

This is proposed DSL syntax, not executable Zig.

# **Part XXVI — Native repository architecture**

```plaintext
packages/
├── dsp-analysis/
│   ├── autocorrelation.zig
│   ├── fft.zig
│   ├── stft.zig
│   ├── constant_q.zig
│   ├── spectral_flux.zig
│   ├── centroid.zig
│   └── harmonicity.zig
│
├── mega-pitch/
│   ├── mono/
│   │   ├── yin.zig
│   │   ├── mpm.zig
│   │   ├── amdf.zig
│   │   ├── cepstrum.zig
│   │   └── hybrid.zig
│   │
│   ├── poly/
│   │   ├── harmonic_salience.zig
│   │   ├── spectral_pursuit.zig
│   │   ├── nmf.zig
│   │   ├── templates.zig
│   │   └── candidate_selection.zig
│   │
│   ├── acoustic/
│   │   ├── string_model.zig
│   │   ├── piano_model.zig
│   │   ├── guitar_model.zig
│   │   ├── voice_model.zig
│   │   └── wind_model.zig
│   │
│   ├── tracking/
│   │   ├── note_tracker.zig
│   │   ├── poly_tracker.zig
│   │   ├── association.zig
│   │   ├── onset.zig
│   │   ├── release.zig
│   │   └── confidence.zig
│   │
│   ├── expression/
│   │   ├── velocity.zig
│   │   ├── pitch_bend.zig
│   │   ├── vibrato.zig
│   │   ├── portamento.zig
│   │   ├── breath.zig
│   │   └── timbre.zig
│   │
│   ├── neural/
│   │   ├── inference.zig
│   │   ├── preprocessing.zig
│   │   ├── activation.zig
│   │   └── note_decoder.zig
│   │
│   ├── transcription/
│   │   ├── note_segmentation.zig
│   │   ├── quantization.zig
│   │   ├── score_export.zig
│   │   ├── guitar_tablature.zig
│   │   └── expression_curves.zig
│   │
│   ├── midi/
│   │   ├── events.zig
│   │   ├── mpe.zig
│   │   └── midi2.zig
│   │
│   ├── editor/
│   ├── profiles/
│   ├── presets/
│   ├── tests/
│   └── benchmarks/
│
├── mega-stem/
├── mega-score/
├── mega-harmony/
├── mega-lyric/
├── mega-tracker/
└── studio-lab/
```

# **Part XXVII — Academic and open-source research**

## **55. Core research papers**

| Research                                                                                                             | Application                       |
| -------------------------------------------------------------------------------------------------------------------- | --------------------------------- |
| de Cheveigné and Kawahara — YIN (2002)                                                                               | Monophonic fundamental estimation |
| McLeod and Wyvill — A Smarter Way to Find Pitch (2005)                                                               | Musical pitch tracking            |
| Mauch and Dixon — pYIN (2014)                                                                                        | Probabilistic pitch estimation    |
| Camacho and Harris — SWIPE (2008)                                                                                    | Spectral pitch estimation         |
| Klapuri — Multiple Fundamental Frequency Estimation                                                                  | Polyphonic harmonic analysis      |
| Lee and Seung — NMF algorithms                                                                                       | Spectral decomposition            |
| Kim et al. — CREPE (2018)                                                                                            | Neural monophonic pitch tracking  |
| Hawthorne et al. — Onsets and Frames                                                                                 | Piano transcription               |
| Bittner et al. — A Lightweight Instrument-Agnostic Model for Polyphonic Note Transcription and Multipitch Estimation | Basic Pitch                       |
| Gardner et al. — MT3                                                                                                 | Multi-instrument transcription    |

## **56. Open-source engineering references**

| Project                                                                              | Application                                  |
| ------------------------------------------------------------------------------------ | -------------------------------------------- |
| [Spotify Basic Pitch](https://github.com/spotify/basic-pitch?utm_source=chatgpt.com) | Polyphonic transcription                     |
| [NeuralNote](https://github.com/DamRsn/NeuralNote?utm_source=chatgpt.com)            | Audio-to-MIDI plugin architecture            |
| [CREPE](https://github.com/marl/crepe?utm_source=chatgpt.com)                        | Neural pitch estimation                      |
| [aubio](https://github.com/aubio/aubio?utm_source=chatgpt.com)                       | Pitch and onset detection                    |
| [Essentia](https://github.com/MTG/essentia?utm_source=chatgpt.com)                   | Music information retrieval                  |
| [librosa](https://github.com/librosa/librosa?utm_source=chatgpt.com)                 | Spectral analysis and transcription research |
| [Praat](https://github.com/praat/praat?utm_source=chatgpt.com)                       | Acoustic voice analysis                      |
| [MT3](https://github.com/magenta/mt3?utm_source=chatgpt.com)                         | Multi-instrument transcription               |
| [mir_eval](https://github.com/craffel/mir_eval?utm_source=chatgpt.com)               | Transcription evaluation                     |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime?utm_source=chatgpt.com)      | Neural inference                             |
| [CLAP](https://github.com/free-audio/clap?utm_source=chatgpt.com)                    | Native plugin integration                    |

Review source-code, model-weight and training-dataset licenses separately before commercial distribution.

# **Part XXVIII — Professional validation**

## **57. Pitch detection tests**

```zig
const std = @import("std");

test "A4 converts to MIDI 69" {
    const pitch =
        frequencyToPitch(440.0).?;

    try std.testing.expectEqual(
        @as(u8, 69),
        pitch.note,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        pitch.cents,
        1e-10,
    );
}

test "octave pitch distance" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 1200.0),
        pitchDistanceCents(440.0, 880.0),
        1e-9,
    );
}

test "YIN detects clean A4" {
    var signal: [2048]f32 = undefined;
    var scratch: [1024]f64 = undefined;

    for (&signal, 0..) |*x, i| {
        const t =
            @as(f64, @floatFromInt(i)) /
            48000.0;

        x.* = @floatCast(
            0.5 * @sin(
                2.0 * std.math.pi * 440.0 * t,
            ),
        );
    }

    const result = detectYin(
        &signal,
        &scratch,
        48000.0,
        80.0,
        1200.0,
        0.15,
    ) orelse return error.NoPitchDetected;

    try std.testing.expectApproxEqAbs(
        @as(f64, 440.0),
        result.frequency,
        1.0,
    );
}

test "pitch bend center" {
    try std.testing.expectEqual(
        @as(u14, 8192),
        encodePitchBend(0.0, 2.0),
    );
}

test "ideal string harmonic" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 880.0),
        stringPartialFrequency(
            440.0, 2, 0.0,
        ),
        1e-9,
    );
}
```

## **58. Evaluation metrics**

For note transcription, measure precision and recall.

\\[ Precision=\frac{TP}{TP+FP} \\]

\\[ Recall=\frac{TP}{TP+FN} \\]

\\[ F_1= \frac{2\cdot Precision\cdot Recall} {Precision+Recall} \\]

| Metric                  | Engineering objective          |
| ----------------------- | ------------------------------ |
| Raw pitch accuracy      | Correct voiced-frame frequency |
| Chroma accuracy         | Correct pitch class            |
| Octave error rate       | Minimize octave mistakes       |
| Voicing recall          | Detect pitched frames          |
| Voicing false alarms    | Reject noise and silence       |
| Note onset F1           | Correct note attacks           |
| Note offset F1          | Correct note releases          |
| Polyphonic precision    | Minimize false notes           |
| Polyphonic recall       | Recover actual notes           |
| Pitch-bend error        | Preserve expressive pitch      |
| Onset latency           | Responsive live performance    |
| CPU usage               | Real-time operation            |
| Block-size independence | Deterministic processing       |
| Stuck-note count        | Zero                           |

## **59. Dataset research**

| Dataset                             | Application                               |
| ----------------------------------- | ----------------------------------------- |
| MAESTRO                             | Piano transcription                       |
| MAPS                                | Piano note recognition                    |
| GuitarSet                           | Guitar transcription and string analysis  |
| MedleyDB                            | Multi-instrument and melody analysis      |
| MusicNet                            | Classical instrument transcription        |
| MIR-1K                              | Singing voice research                    |
| iKala                               | Vocal melody extraction                   |
| MDB-stem-synth                      | Fundamental-frequency evaluation          |
| Slakh2100                           | Synthetic multitrack transcription        |
| Original MEGA instrument recordings | Controlled synthetic training and testing |

Dataset permissions and commercial-use rights require individual review.

# **Part XXIX — Development roadmap**

| Priority | Deliverable                               |
| -------- | ----------------------------------------- |
| P0       | Audio input and analysis ring buffers     |
| P0       | Native YIN detector                       |
| P0       | Native MPM detector                       |
| P0       | Pitch confidence and octave correction    |
| P0       | Monophonic note tracking                  |
| P0       | MIDI and CLAP note output                 |
| P0       | Velocity and pitch-bend extraction        |
| P0       | Voice-to-synth device                     |
| P0       | Offline MIDI clip generation              |
| P1       | Spectral onset detection                  |
| P1       | Harmonic salience mapping                 |
| P1       | Polyphonic candidate tracking             |
| P1       | NMF instrument templates                  |
| P1       | Basic Pitch-style inference integration   |
| P1       | Transcription review editor               |
| P1       | MPE expression                            |
| P1       | MEGA Score and Harmony integration        |
| P2       | Instrument-specific acoustic models       |
| P2       | Guitar string and fret assignment         |
| P2       | Piano pedal and resonance modeling        |
| P2       | Vocal syllable alignment                  |
| P2       | Stem-based multi-instrument transcription |
| P2       | Native neural inference optimization      |
| P2       | Studio Lab programmable audio analysis    |

# **Part XXX — The flagship device**

## **MEGA Pitch Universal**

## **MEGA PITCH**

UNIVERSAL

MODE

POLY

SOURCE

GUITAR

OUTPUT

MPE

Sensitivity

72%

Confidence

85%

Response

Fast

Expression

90%

C3

E3

G3

B3

Illustrative device interface · Active pitch candidates

The flagship device would have six interchangeable analysis engines:

| Engine        | Purpose                                        |
| ------------- | ---------------------------------------------- |
| **Classic**   | Lightweight autocorrelation and periodicity    |
| **Precision** | Hybrid YIN and MPM                             |
| **Spectral**  | Multiple fundamental estimation                |
| **Physical**  | Instrument-aware acoustic templates            |
| **Neural**    | Learned polyphonic transcription               |
| **Hybrid**    | Combine spectral, physical and neural evidence |

The real differentiator for our DAW would be allowing users to choose whether detected audio becomes MIDI notes, written notation, tracker events, continuous modulation signals or an expressive performance controlling a native synthesizer.

**Implementation status:** The Zig code is an uncompiled collection of reference kernels, not yet a complete working plugin. Monophonic YIN is the most complete detector presented here. MPM peak selection, robust polyphonic candidate suppression, neural inference, audio capture, complete event scheduling and real-world validation remain to be implemented. I selected 48 kHz analysis, English-independent acoustic tracking, CLAP integration and separate live/offline processing modes as initial architectural defaults.

## **Recommended next collection — MEGA Vocal**

Now that we have designed lyric sequencing, physical vocoders and audio-to-MIDI tracking, we have the foundation for a much larger native vocal production suite.

| Module         | Technology                             |
| -------------- | -------------------------------------- |
| Vocal Tune     | Real-time pitch correction             |
| Vocal Editor   | Melodyne-style note editing            |
| Vocal Align    | Automatic vocal timing alignment       |
| Vocal Harmony  | Intelligent multivoice harmonization   |
| Vocal Double   | Artificial double tracking             |
| Vocal Formant  | Independent vocal identity processing  |
| Vocal Breath   | Breath detection and control           |
| Vocal De-Esser | Adaptive consonant processing          |
| Vocal Choir    | Polyphonic vocal reconstruction        |
| Vocal Synth    | Lyric-driven singing synthesis         |
| Vocal Morph    | Voice and timbre transformation        |
| Vocal Physical | Vocal-fold and acoustic tract modeling |

The mathematical focus would be PSOLA, phase-coherent pitch shifting, formant preservation, dynamic time warping, glottal modeling and expressive vocal resynthesis — completing the connection between our songwriting tools and native audio production engine.