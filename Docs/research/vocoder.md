# **MEGA Vocoder — Vintage Analog, Digital, Spectral & Physical Voice Synthesis in Zig**

Vocoders deserve an entire development collection of their own. They sit at the intersection of analog filter banks, speech analysis, spectral synthesis, envelope detection, pitch tracking, physical vocal-tract modeling and musical expression.

For our native Zig DAW, I would build a universal vocoder architecture that covers everything from early telecommunications equipment and vintage Kraftwerk-style robotic voices to modern spectral morphing, polyphonic harmonization and physically modeled electronic choirs.

The important distinction is that we should develop **multiple fundamentally different vocoder architectures**, rather than one filter-bank vocoder with a collection of presets.

Our existing MEGA Spectral, MEGA Poly, MEGA Physical, MEGA FM, MEGA Wave and Studio Lab primitives provide the proposed foundation for this collection.

# **Part I — Historical and modern vocoder research**

## **1. Early electronic voice synthesis**

| Instrument or technology | Era         | Engineering research                             |
| ------------------------ | ----------- | ------------------------------------------------ |
| Homer Dudley's Vocoder   | 1930s       | Speech analysis and reconstruction               |
| Bell Labs Voder          | 1939        | Manually controlled electronic speech synthesis  |
| Siemens Synthesizer      | 1950s–60s   | Electronic speech and filter-bank synthesis      |
| Siemens vocoder systems  | 1960s       | Speech transmission and reconstruction           |
| EMS Studio Vocoder       | 1970s       | Large analog analysis and synthesis filter banks |
| EMS Vocoder 2000         | 1970s       | Musical analog vocoding                          |
| EMS Vocoder 3000         | 1970s       | Multiband voice transformation                   |
| Sennheiser VSM 201       | 1970s       | 20-channel analog vocoder                        |
| Moog 16 Channel Vocoder  | 1970s       | Analog filter banks and envelope control         |
| Bode Vocoder             | 1970s       | Modular speech analysis and synthesis            |
| Roland VP-330            | 1979        | Vocoder, electronic choir and strings            |
| Roland SVC-350           | 1979        | Rackmount analog vocoding                        |
| Korg VC-10               | 1978        | Keyboard-controlled analog vocoding              |
| Electro-Harmonix Vocoder | 1970s–80s   | Compact musical voice processing                 |
| PAiA Vocoder             | Vintage DIY | Accessible analog filter-bank architecture       |
| Dynacord SRV-66          | Vintage     | Rackmount vocoder research                       |

The Voder is particularly interesting because it was a speech synthesizer operated manually, rather than a conventional musical vocoder. We should preserve that distinction and develop both technologies.

## **2. Digital and modern hardware**

| Instrument                     | Technology to investigate                       |
| ------------------------------ | ----------------------------------------------- |
| Roland VP-550                  | Vocal ensemble and harmonization                |
| Roland VP-770                  | Expressive vocal synthesis                      |
| Roland VT-3 / VT-4             | Pitch, formant and robotic voice transformation |
| Korg MS2000                    | Digital filter-bank vocoding                    |
| Korg microKORG                 | Musical vocoder and formant processing          |
| Korg RADIAS                    | Multiband vocoding and synthesis                |
| Korg R3                        | Digital voice processing                        |
| Korg RK-100S                   | Performance-oriented vocoding                   |
| Novation Supernova II          | Programmable synthesizer vocoder                |
| Novation MiniNova              | Vocal processing and synthesis                  |
| Access Virus TI                | Integrated digital vocoding                     |
| Waldorf Q                      | Synthesizer filter-bank processing              |
| Waldorf microQ                 | Digital vocoding                                |
| Yamaha FS1R                    | Voiced and unvoiced formant synthesis           |
| Yamaha Motif XF                | Integrated vocoder                              |
| Akai Miniak                    | Multiband digital vocoding                      |
| Alesis Ion / Micron            | Synthesizer-based vocoding                      |
| Elektron Analog Heat +FX       | Complementary nonlinear voice processing        |
| Teenage Engineering OP-1 Field | Portable vocal synthesis workflow               |
| Electro-Harmonix V256          | Polyphonic vocoding and pitch processing        |
| Electro-Harmonix Voice Box     | Harmonization and vocoding                      |
| Boss VO-1                      | Performance vocoding                            |
| TC-Helicon VoiceLive           | Vocal harmony and transformation                |

Some of these instruments are adjacent voice-processing technologies rather than traditional vocoders. They are included because their synthesis and performance architectures are relevant.

## **3. Premier software vocoder research targets**

| Software                            | Features worth investigating                           |
| ----------------------------------- | ------------------------------------------------------ |
| iZotope VocalSynth 2                | Multiple vocal synthesis architectures                 |
| Arturia Vocoder V                   | Vintage analog vocoding and integrated synthesis       |
| XILS V+                             | VP-330-inspired choir and vocoding                     |
| XILS 201                            | Vintage multiband vocoding                             |
| XILS 5000                           | Large analog vocoder architecture                      |
| XILS 505                            | Paraphonic ensemble synthesis                          |
| TAL-Vocoder                         | Vintage-style filter-bank processing                   |
| Waldorf Lector                      | High-resolution filter-bank vocoding                   |
| Ableton Vocoder                     | Noise, external, modulator and pitch-tracking carriers |
| Reason BV512                        | Filter-bank and FFT-based vocoding                     |
| FL Studio Vocodex                   | Detailed band shaping and carrier synthesis            |
| Image-Line Vocoder                  | Traditional digital vocoding                           |
| Zynaptiq ORANGE VOCODER             | Multiple vocoding algorithms                           |
| Zynaptiq MORPH                      | Spectral cross-synthesis                               |
| MeldaProduction MVocoder            | High-resolution programmable vocoding                  |
| Waves OVox                          | Pitch tracking, harmony and voice synthesis            |
| Waves Morphoder                     | Musical vocoding and carrier synthesis                 |
| Native Instruments Razor            | Additive spectral vocoding                             |
| Native Instruments The Mouth        | Pitch-driven vocal transformation                      |
| Native Instruments Vokator          | Historical FFT-based vocoding                          |
| Native Instruments Reaktor          | Programmable voice synthesis                           |
| Sugar Bytes Robotronic              | Creative robotic voice processing                      |
| Polyverse Manipulator               | Pitch and formant transformation                       |
| Soundtoys Little AlterBoy           | Pitch, formant and robotic voices                      |
| Antares Auto-Tune Vocodist          | Pitch-aware vocoding                                   |
| Devious Machines Pitch Monster      | Polyphonic pitch transformation                        |
| UVI Falcon                          | Programmable synthesis and voice processing            |
| Bitwig Grid                         | Modular vocoder construction                           |
| VCV Rack                            | Modular analog-inspired vocoding                       |
| IRCAM voice-processing technologies | Spectral and physical voice research                   |

This inventory is a technical research roadmap, not a freshly verified feature-by-feature audit of current commercial products.

# **Part II — MEGA Vocoder product family**

## **4. Proposed native modules**

| Module           | Architecture                                         |
| ---------------- | ---------------------------------------------------- |
| **VOC 1939**     | Manually controlled electronic speech synthesizer    |
| **VOC 1965**     | Early communications-style vocoder                   |
| **VOC 1978**     | Vintage analog filter-bank vocoder                   |
| **VOC 201**      | 20-band analog-inspired vocoder                      |
| **VOC 330**      | Vocoder, strings and electronic choir                |
| **VOC 350**      | Rackmount-style analog vocoder                       |
| **VOC Modular**  | Independently patchable analysis and synthesis bands |
| **VOC Digital**  | High-resolution digital filter banks                 |
| **VOC 512**      | Large FFT-based vocoder                              |
| **VOC Spectral** | Complex spectral cross-synthesis                     |
| **VOC Formant**  | Independent vocal-tract resonance control            |
| **VOC Harmonic** | Pitch-aware harmonic resynthesis                     |
| **VOC Choir**    | Polyphonic electronic voices                         |
| **VOC Talkbox**  | Acoustic vocal-tract filtering                       |
| **VOC Robot**    | Robotic speech transformation                        |
| **VOC Whisper**  | Noise-excited vocal synthesis                        |
| **VOC Harmony**  | Musical voice harmonization                          |
| **VOC Physical** | Acoustic tube and vocal-fold modeling                |
| **VOC Grain**    | Granular vocal cross-synthesis                       |
| **VOC Neural**   | Neural speech feature extraction and reconstruction  |
| **VOC Morph**    | Continuous cross-synthesis between sources           |
| **VOC Spatial**  | Frequency-dependent spatial vocoding                 |
| **VOC Stem**     | Instrument-isolated vocal processing                 |
| **VOC Lab**      | Fully programmable vocoder architecture              |

# **Part III — Fundamental vocoder mathematics**

## **5. Analysis and synthesis architecture**

A traditional channel vocoder separates a modulator signal into frequency bands, measures the energy in each band and applies those envelopes to corresponding bands of a carrier signal.

For analysis band \\(i\\):

\\[ m_i[n]=H_i^{(a)}(z)m[n] \\]

Extract its amplitude envelope:

\\[ e_i[n]=LPF(|m_i[n]|) \\]

Filter the carrier:

\\[ c_i[n]=H_i^{(s)}(z)c[n] \\]

Apply the envelope and reconstruct:

\\[ \boxed{y[n]=\sum\_{i=1}^{N}g_i e_i[n]c_i[n]} \\]

Where:

- \\(m[n]\\) is the modulator, normally speech.
- \\(c[n]\\) is the carrier, normally a harmonically rich synthesizer.
- \\(H_i^{(a)}\\) is an analysis filter.
- \\(H_i^{(s)}\\) is a synthesis filter.
- \\(e_i[n]\\) is the extracted envelope.
- \\(g_i\\) is a calibration or creative band gain.

The carrier provides pitch and harmonic structure. The modulator provides articulation and spectral movement.

## **6. Choosing the number of bands**

| Bands   | Character                               |
| ------- | --------------------------------------- |
| 4       | Crude electronic speech                 |
| 8       | Strongly robotic                        |
| 10–12   | Vintage keyboard vocoder                |
| 16      | Classic musical vocoder                 |
| 20–24   | Detailed analog-style speech            |
| 32      | High-intelligibility digital vocoder    |
| 64      | Precision spectral articulation         |
| 128     | Detailed spectral processing            |
| 256–512 | FFT and high-resolution cross-synthesis |
| 1,024+  | Experimental spectral reconstruction    |

More bands do not automatically sound better. A low-band-count vocoder often has a stronger musical identity, while a high-resolution system can sound more natural but less distinctly robotic.

# **Part IV — Native analysis and synthesis filter banks**

## **7. Frequency distribution**

Our vocoder should support logarithmic, linear, ERB, Mel, Bark, harmonic and manually specified frequency distributions.

For logarithmic spacing:

\\[ f_i=f\_{\min} \left(\frac{f\_{\max}}{f\_{\min}}\right)^{i/(N-1)} \\]

### `band_distribution.zig`

```zig
pub fn logarithmicBands(
    comptime N: usize,
    minimum: f64,
    maximum: f64,
) [N]f64 {
    if (N < 2)
        @compileError("At least two bands required");

    var result: [N]f64 = undefined;

    for (&result, 0..) |*f, i| {
        const t =
            @as(f64, @floatFromInt(i)) /
            @as(f64, @floatFromInt(N - 1));

        f.* = minimum *
            @exp(@log(maximum / minimum) * t);
    }

    return result;
}
```

## **8. Bandwidth and Q calculation**

For a band with lower and upper boundaries:

\\[ f_c=\sqrt{f_Lf_H} \\]

\\[ Q=\frac{f_c}{f_H-f_L} \\]

For logarithmic bands with frequency ratio \\(r\\) between centers:

\\[ Q=\frac{\sqrt r}{r-1} \\]

```zig
pub fn logarithmicBandQ(
    minimum: f64,
    maximum: f64,
    bands: usize,
) f64 {
    const intervals: f64 =
        @floatFromInt(bands - 1);

    const ratio = @exp(
        @log(maximum / minimum) / intervals
    );

    return @sqrt(ratio) / (ratio - 1.0);
}
```

### **Vocoder filter-bank designer**

81216203264

Band overlap

1.00×

Individual filter Q

3.411

Copy filter-bank configurationIdealized second-order analog band-pass responses. The summed response requires separate calibration.

## **9. Topology-preserving band-pass filter**

We can reuse our state-variable filter architecture from MEGA Poly, but optimize it specifically for vocoder bands.

### `bandpass.zig`

```zig
const std = @import("std");

pub const Bandpass = struct {
    s1: f64 = 0.0,
    s2: f64 = 0.0,

    a1: f64 = 1.0,
    a2: f64 = 0.0,
    a3: f64 = 0.0,

    k: f64 = 1.0,

    pub fn configure(
        self: *Bandpass,
        frequency: f64,
        q: f64,
        sample_rate: f64,
    ) void {
        const fc = std.math.clamp(
            frequency, 5.0, sample_rate * 0.45
        );

        const g = @tan(
            std.math.pi * fc / sample_rate
        );

        self.k = 1.0 / @max(q, 0.1);

        self.a1 =
            1.0 / (1.0 + g * (g + self.k));

        self.a2 = g * self.a1;
        self.a3 = g * self.a2;
    }

    pub inline fn process(
        self: *Bandpass,
        input: f64,
    ) f64 {
        const v3 = input - self.s2;

        const v1 =
            self.a1 * self.s1 +
            self.a2 * v3;

        const v2 =
            self.s2 +
            self.a2 * self.s1 +
            self.a3 * v3;

        self.s1 = 2.0 * v1 - self.s1;
        self.s2 = 2.0 * v2 - self.s2;

        // Unity gain at center frequency.
        return v1 * self.k;
    }
};
```

For higher-order filter banks, we can cascade sections and optimize their bandwidths.

| Filter architecture | Application                       |
| ------------------- | --------------------------------- |
| 6 dB/octave skirts  | Broad spectral blending           |
| 12 dB/octave skirts | Greater band separation           |
| 24 dB/octave skirts | Precision analysis                |
| OTA band-pass       | Vintage analog modeling           |
| RLC resonator       | Early physical filter modeling    |
| Linear-phase FIR    | Precision spectral reconstruction |
| Gammatone           | Auditory-inspired analysis        |
| FFT/STFT            | High-resolution digital vocoding  |

# **Part V — Physical analog vocoder circuits**

## **10. The analog vocoder channel**

A vintage analog vocoder channel generally contains four important subsystems.

```plaintext
Modulator
    │
Analysis band-pass filter
    │
Precision rectifier
    │
RC envelope detector
    │
    └──── Control voltage ────┐
                              ▼
Carrier → Synthesis filter → VCA → Output
```

Rather than approximating every vintage channel with identical digital filters, we should model the behavior of its rectifiers, capacitors, OTAs and gain cells.

## **11. Diode rectifier behavior**

An ordinary diode rectifier has a voltage threshold that affects low-level signals.

A reduced full-wave rectifier:

\\[ y=\max(0,|x|-V_d) \\]

```zig
pub fn diodeRectifier(
    input: f64,
    forward_voltage: f64,
) f64 {
    return @max(
        0.0,
        @abs(input) - forward_voltage
    );
}
```

A precision rectifier uses an operational amplifier to reduce the effective diode threshold.

A physical model should include:

| Component             | Effect                  |
| --------------------- | ----------------------- |
| Diode forward voltage | Low-level sensitivity   |
| Op-amp gain           | Rectification accuracy  |
| Slew rate             | High-frequency tracking |
| Junction capacitance  | Switching behavior      |
| Input offset          | Envelope bias           |
| Feedback resistance   | Detector gain           |
| Capacitor leakage     | Envelope decay          |

## **12. Physical envelope capacitor**

For a rectified signal charging a capacitor through resistance:

\\[ C\frac{dV}{dt}=\frac{V\_{\mathrm{rect}}-V}{R} \\]

Separate charging and discharging resistances create independent attack and release.

### `analog_detector.zig`

```zig
pub const AnalogDetector = struct {
    voltage: f64 = 0.0,

    capacitance: f64 = 1e-6,

    attack_resistance: f64 = 2000.0,
    release_resistance: f64 = 47000.0,

    rectifier_threshold: f64 = 0.001,

    leakage_resistance: f64 = 10e6,

    pub fn process(
        self: *AnalogDetector,
        input: f64,
        dt: f64,
    ) f64 {
        const rectified = @max(
            0.0,
            @abs(input) -
                self.rectifier_threshold
        );

        const resistance =
            if (rectified > self.voltage)
                self.attack_resistance
            else
                self.release_resistance;

        const g = 1.0 / resistance;
        const leakage =
            1.0 / self.leakage_resistance;

        const total_g = g + leakage;

        const equilibrium =
            rectified * g / total_g;

        const a = @exp(
            -dt * total_g / self.capacitance
        );

        self.voltage =
            equilibrium +
            a * (self.voltage - equilibrium);

        return self.voltage;
    }
};
```

The component values are illustrative. Historical vocoder profiles should use their documented detector circuits.

## **13. Envelope detector timing**

The detector determines how well the vocoder reproduces speech articulation.

| Attack | Release   | Character                    |
| ------ | --------- | ---------------------------- |
| 0.5 ms | 10 ms     | Fast, potentially rough      |
| 2 ms   | 30 ms     | Percussive electronic speech |
| 5 ms   | 60 ms     | Balanced articulation        |
| 10 ms  | 100 ms    | Smooth robotic vocals        |
| 20 ms  | 200 ms    | Singing and pads             |
| 50 ms  | 500 ms    | Slowly evolving textures     |
| 100 ms | 2 seconds | Ambient spectral transfer    |

Low-frequency bands often need longer detector time constants to reduce ripple at the carrier or modulator frequency.

A frequency-dependent detector:

\\[ \tau_i=\tau\_{\min}+\frac{K}{f_i} \\]

```zig
pub fn detectorTime(
    frequency: f64,
    minimum_seconds: f64,
    cycles: f64,
) f64 {
    return minimum_seconds +
        cycles / @max(frequency, 20.0);
}
```

## **14. OTA-based synthesis gain cell**

The output of the envelope detector controls an amplifier.

For an idealized differential-pair OTA:

\\[ I_o=I_b\tanh\left(\frac{aV_i}{2V_T}\right) \\]

Where:

\\[ V_T=\frac{k_BT}{q} \\]

The envelope determines the bias current.

### `vocoder_vca.zig`

```zig
const std = @import("std");

pub const VocoderVCA = struct {
    temperature: f64 = 298.15,

    maximum_bias_current: f64 = 100e-6,

    input_attenuation: f64 = 0.01,

    output_resistance: f64 = 10000.0,

    control_feedthrough: f64 = 0.0001,

    pub fn process(
        self: VocoderVCA,
        carrier_voltage: f64,
        envelope: f64,
    ) f64 {
        const vt =
            1.380649e-23 *
            self.temperature /
            1.602176634e-19;

        const control = std.math.clamp(
            envelope, 0.0, 1.0
        );

        const bias =
            control * self.maximum_bias_current;

        const current =
            bias * std.math.tanh(
                carrier_voltage *
                self.input_attenuation /
                (2.0 * vt)
            );

        return current *
            self.output_resistance +
            self.control_feedthrough * control;
    }
};
```

This gives us physical saturation, temperature dependence and control feedthrough rather than ideal multiplication.

### **Vintage component research**

| Component        | Application                       |
| ---------------- | --------------------------------- |
| CA3080           | OTA gain control                  |
| LM13600          | Dual OTA                          |
| LM13700          | OTA and linearizing diodes        |
| BA662            | Analog gain cell                  |
| SSM2020          | Voltage-controlled amplification  |
| SSM2164          | Exponential VCA                   |
| CEM3360          | Dual VCA                          |
| RC4558           | Filter and detector amplification |
| TL072            | High-impedance analog stages      |
| NE5532           | Precision amplification           |
| Germanium diodes | Low-threshold rectifier research  |
| Silicon diodes   | Rectification and switching       |
| CdS photocells   | Optical envelope control          |

Exact component associations must be verified against the original hardware schematics.

# **Part VI — Complete native Zig channel vocoder**

## **15. Digital envelope follower**

For the clean digital mode, use a peak or RMS detector rather than the physical rectifier.

```zig
pub const Envelope = struct {
    value: f64 = 0.0,

    attack_coefficient: f64 = 0.0,
    release_coefficient: f64 = 0.0,

    pub fn configure(
        self: *Envelope,
        attack: f64,
        release: f64,
        sample_rate: f64,
    ) void {
        self.attack_coefficient = @exp(
            -1.0 /
            (sample_rate * @max(attack, 1e-6))
        );

        self.release_coefficient = @exp(
            -1.0 /
            (sample_rate * @max(release, 1e-6))
        );
    }

    pub inline fn process(
        self: *Envelope,
        input: f64,
    ) f64 {
        const target = @abs(input);

        const a =
            if (target > self.value)
                self.attack_coefficient
            else
                self.release_coefficient;

        self.value =
            target + a * (self.value - target);

        return self.value;
    }
};
```

## **16. Individual vocoder channel**

```zig
pub const VocoderBand = struct {
    analysis: Bandpass = .{},
    synthesis: Bandpass = .{},

    detector: Envelope = .{},

    gain: f64 = 1.0,
    threshold: f64 = 0.0001,

    frozen_envelope: f64 = 0.0,
    frozen: bool = false,

    pub fn analyze(
        self: *VocoderBand,
        modulator: f64,
    ) f64 {
        const filtered =
            self.analysis.process(modulator);

        const envelope =
            self.detector.process(filtered);

        return @max(
            envelope - self.threshold,
            0.0
        );
    }

    pub fn synthesize(
        self: *VocoderBand,
        carrier: f64,
        envelope: f64,
    ) f64 {
        const filtered =
            self.synthesis.process(carrier);

        const control =
            if (self.frozen)
                self.frozen_envelope
            else
                envelope;

        return filtered *
            control * self.gain;
    }
};
```

Separating analysis from synthesis allows us to reroute envelopes between arbitrary bands.

## **17. Universal vocoder engine**

### `vocoder.zig`

```zig
pub fn Vocoder(comptime Bands: usize) type {
    if (Bands < 2)
        @compileError("Invalid band count");

    return struct {
        const Self = @This();

        bands: [Bands]VocoderBand =
            [_]VocoderBand{.{}} ** Bands,

        envelopes: [Bands]f64 =
            [_]f64{0.0} ** Bands,

        output_gain: f64 = 1.0,

        formant_shift_bands: f64 = 0.0,

        dry_wet: f64 = 1.0,

        pub fn configure(
            self: *Self,
            sample_rate: f64,
            minimum_hz: f64,
            maximum_hz: f64,
            q: f64,
        ) void {
            const frequencies =
                logarithmicBands(
                    Bands,
                    minimum_hz,
                    maximum_hz
                );

            for (
                &self.bands,
                frequencies
            ) |*band, frequency| {
                band.analysis.configure(
                    frequency, q, sample_rate
                );

                band.synthesis.configure(
                    frequency, q, sample_rate
                );

                band.detector.configure(
                    0.003,
                    0.060,
                    sample_rate
                );
            }
        }

        fn readEnvelope(
            self: *const Self,
            position: f64,
        ) f64 {
            const maximum: f64 =
                @floatFromInt(Bands - 1);

            if (position < 0.0 or
                position > maximum)
                return 0.0;

            const i: usize =
                @intFromFloat(@floor(position));

            const j = @min(i + 1, Bands - 1);

            const t =
                position -
                @as(f64, @floatFromInt(i));

            return self.envelopes[i] +
                t * (
                    self.envelopes[j] -
                    self.envelopes[i]
                );
        }

        pub fn process(
            self: *Self,
            modulator: f64,
            carrier: f64,
        ) f64 {
            // Analyze every band first.
            for (
                &self.bands,
                &self.envelopes
            ) |*band, *env| {
                env.* = band.analyze(modulator);
            }

            var output: f64 = 0.0;

            // Apply remapped analysis envelopes.
            for (&self.bands, 0..) |*band, i| {
                const position =
                    @as(f64, @floatFromInt(i)) -
                    self.formant_shift_bands;

                const env =
                    self.readEnvelope(position);

                output += band.synthesize(
                    carrier, env
                );
            }

            const wet = output * self.output_gain;

            return modulator +
                self.dry_wet * (wet - modulator);
        }

        pub fn freeze(
            self: *Self,
            enabled: bool,
        ) void {
            for (
                &self.bands,
                self.envelopes
            ) |*band, env| {
                if (enabled and !band.frozen) {
                    band.frozen_envelope = env;
                }

                band.frozen = enabled;
            }
        }
    };
}
```

### **Example configuration**

```zig
var vocoder = Vocoder(20){};

vocoder.configure(
    48000.0,
    100.0,
    8000.0,
    4.0
);

vocoder.output_gain = 4.0;
vocoder.formant_shift_bands = 1.5;
vocoder.dry_wet = 1.0;

// Audio callback:
const output = vocoder.process(
    microphone_sample,
    synthesizer_sample
);
```

This is a functional architectural prototype for a mono channel vocoder. Band calibration, input normalization, stereo synthesis, parameter smoothing and anti-aliasing remain necessary.

The output gain is illustrative, not a universal normalization factor.

# **Part VII — Carrier synthesis**

## **18. Why the carrier matters**

A vocoder cannot transfer spectral information into frequencies that are absent from its carrier.

A pure sine wave contains only one fundamental frequency. A sawtooth contains a much richer harmonic series and therefore generally produces more intelligible vocoding.

**Sine**

**Triangle**

**Square**

**Sawtooth**

**Pulse — 20% duty**

**White noise**

Illustrative normalized harmonic spectra. Noise represents broadband average spectral content rather than discrete harmonics.

## **19. Universal carrier library**

| Carrier                   | Sound                                     |
| ------------------------- | ----------------------------------------- |
| Analog saw                | Classic robotic voice                     |
| Analog pulse              | Hollow electronic voice                   |
| PWM                       | Animated vocal textures                   |
| Dual saw                  | Thick musical vocoding                    |
| Supersaw                  | Large electronic choirs                   |
| Divide-down               | Vintage ensemble voices                   |
| White noise               | Whispered speech                          |
| Pink noise                | Softer whispers                           |
| FM                        | Metallic and digital speech               |
| Wavetable                 | Evolving vocal textures                   |
| Additive                  | Precisely controlled harmonics            |
| Phase distortion          | Vintage digital voice                     |
| Granular                  | Fragmented vocal textures                 |
| Physical string           | Resonant musical speech                   |
| Modal bank                | Metallic robotic voices                   |
| External audio            | Cross-synthesis                           |
| Drum machine              | Rhythmic spectral articulation            |
| Self carrier              | Voice transformation                      |
| Pitch-tracking oscillator | Automatic monophonic vocoding             |
| Neural excitation         | Experimental natural voice reconstruction |

All of these carriers can come directly from our existing synthesis engines.

## **20. Band-limited additive carrier**

A flexible carrier can be constructed from individual harmonics.

\\[ c(t)=\sum\_{h=1}^{H}A_h \sin(2\pi hf_0t+\phi_h) \\]

For a sawtooth-like spectrum:

\\[ A_h\propto\frac1h \\]

### `additive_carrier.zig`

```zig
const std = @import("std");

pub fn AdditiveCarrier(
    comptime Harmonics: usize,
) type {
    return struct {
        const Self = @This();

        phase: f64 = 0.0,
        frequency: f64 = 110.0,

        rolloff: f64 = 1.0,
        odd_even: f64 = 1.0,

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) f64 {
            var output: f64 = 0.0;

            for (1..Harmonics + 1) |h| {
                const harmonic: f64 =
                    @floatFromInt(h);

                const frequency =
                    self.frequency * harmonic;

                if (frequency >=
                    sample_rate * 0.45)
                    break;

                var amplitude = @exp(
                    -self.rolloff * @log(harmonic)
                );

                if (h % 2 == 0)
                    amplitude *= self.odd_even;

                output += amplitude *
                    @sin(
                        2.0 * std.math.pi *
                        harmonic * self.phase
                    );
            }

            self.phase +=
                self.frequency / sample_rate;

            self.phase -= @floor(self.phase);

            return output;
        }
    };
}
```

For production polyphony, use precomputed band-limited tables or SIMD harmonic oscillators rather than recalculating every harmonic amplitude on every sample.

# **Part VIII — Voiced and unvoiced speech**

## **21. The source-filter model of speech**

Human speech can be approximated as an excitation source passing through a changing vocal tract.

\\[ S(z)=E(z)V(z)R(z) \\]

Where:

- \\(E(z)\\) represents vocal excitation.
- \\(V(z)\\) represents the vocal tract.
- \\(R(z)\\) represents lip radiation.

Voiced speech uses periodic vocal-fold excitation. Unvoiced speech uses turbulent noise.

| Sound         | Excitation                              |
| ------------- | --------------------------------------- |
| A, E, I, O, U | Primarily periodic                      |
| M, N          | Voiced with nasal resonance             |
| S, SH         | High-frequency turbulence               |
| F, TH         | Broadband turbulent noise               |
| H             | Breath noise                            |
| P, T, K       | Short pressure-release transients       |
| Z, V          | Mixed periodic and turbulent excitation |

Traditional vocoders can struggle with consonants because their harmonic carrier does not contain appropriate noise excitation.

## **22. Zero-crossing analysis**

A simple initial voiced/unvoiced feature:

\\[ ZCR=\frac1N \sum_n \mathbf1[ \operatorname{sgn}(x_n) \ne \operatorname{sgn}(x\_{n-1}) ] \\]

```zig
pub fn zeroCrossingRate(
    samples: []const f32,
) f64 {
    if (samples.len < 2)
        return 0.0;

    var count: usize = 0;

    for (1..samples.len) |i| {
        if ((samples[i] >= 0.0) !=
            (samples[i - 1] >= 0.0))
        {
            count += 1;
        }
    }

    return
        @as(f64, @floatFromInt(count)) /
        @as(f64, @floatFromInt(samples.len - 1));
}
```

Zero-crossing rate alone is not a reliable voicing classifier. Combine it with periodicity, spectral flatness and high-frequency energy.

## **23. Spectral flatness**

\\[ SF= \frac{ \exp\left(\frac1N\sum_i\ln P_i\right) }{ \frac1N\sum_iP_i } \\]

A noise-like spectrum generally has higher flatness than a strongly harmonic spectrum.

```zig
pub fn spectralFlatness(
    power: []const f64,
) f64 {
    if (power.len == 0)
        return 0.0;

    var logarithmic: f64 = 0.0;
    var arithmetic: f64 = 0.0;

    for (power) |p| {
        const x = @max(p, 1e-20);

        logarithmic += @log(x);
        arithmetic += x;
    }

    const n: f64 =
        @floatFromInt(power.len);

    return @exp(logarithmic / n) /
        (arithmetic / n);
}
```

Silence should be detected separately because a spectrum containing only the numerical floor would otherwise appear perfectly flat.

## **24. Adaptive excitation mixture**

For voicing confidence \\(v\\):

\\[ c[n]= \sqrt v\\,c\_{\mathrm{periodic}}[n] + \sqrt{1-v}\\,c\_{\mathrm{noise}}[n] \\]

```zig
pub fn mixedExcitation(
    periodic: f64,
    noise: f64,
    voicing: f64,
) f64 {
    const v = @max(
        0.0, @min(1.0, voicing)
    );

    return @sqrt(v) * periodic +
        @sqrt(1.0 - v) * noise;
}
```

This is an equal-power mixture assuming appropriately normalized, approximately uncorrelated excitation sources.

The advanced version should calculate a different voicing probability for every frequency band.

# **Part IX — Sibilance and consonant preservation**

## **25. Dedicated high-frequency voice channel**

Many vintage vocoders use dedicated circuitry for unvoiced speech and high-frequency consonants.

We should provide several modes:

| Mode        | Processing                                    |
| ----------- | --------------------------------------------- |
| Original    | Mix filtered original consonants              |
| Noise       | Use consonant envelopes to excite noise       |
| Hybrid      | Blend original consonants and noise           |
| Synthesized | Reconstruct consonants from spectral features |
| Spectral    | Preserve selected complex spectral components |
| Muted       | Remove consonants for smooth pads             |

### `sibilance.zig`

```zig
pub const SibilanceChannel = struct {
    low: f64 = 0.0,

    cutoff: f64 = 4500.0,

    detector: Envelope = .{},

    amount: f64 = 0.3,

    original_mix: f64 = 0.5,

    pub fn process(
        self: *SibilanceChannel,
        voice: f64,
        filtered_noise: f64,
        sample_rate: f64,
    ) f64 {
        const a = @exp(
            -6.283185307179586 *
            self.cutoff / sample_rate
        );

        self.low =
            voice + a * (self.low - voice);

        const high = voice - self.low;

        const envelope =
            self.detector.process(high);

        const synthesized =
            filtered_noise * envelope;

        return self.amount *
            (
                high * self.original_mix +
                synthesized *
                    (1.0 - self.original_mix)
            );
    }
};
```

Configure the detector for fast attack and release, and band-limit the supplied noise to the consonant frequency range.

This is particularly important for intelligible electro and robotic spoken-word vocals.

# **Part X — Formant shifting and vocal identity**

## **26. Formants are independent of pitch**

The fundamental frequency determines perceived musical pitch. Formants are spectral resonances primarily associated with vocal-tract geometry.

Approximate illustrative vowel formants:

| Vowel | F1     | F2       | F3       |
| ----- | ------ | -------- | -------- |
| AH    | 730 Hz | 1,090 Hz | 2,440 Hz |
| EH    | 530 Hz | 1,840 Hz | 2,480 Hz |
| EE    | 270 Hz | 2,290 Hz | 3,010 Hz |
| OH    | 570 Hz | 840 Hz   | 2,410 Hz |
| OO    | 300 Hz | 870 Hz   | 2,240 Hz |
| UH    | 440 Hz | 1,020 Hz | 2,240 Hz |

These are approximate vowel examples. Real formants vary substantially between speakers, languages and articulation.

**AH**

**EE**

**OH**

**OO**

Illustrative vowel spectral envelopes using Gaussian resonances.

## **27. Formant shifting in semitones**

For a formant shift of \\(s\\) semitones:

\\[ f'\_i=f_i2^{s/12} \\]

In a logarithmic filter bank, this corresponds to a fractional band displacement:

\\[ \Delta i= \frac{s}{12} \frac{N-1}{\log_2(f\_{\max}/f\_{\min})} \\]

```zig
pub fn formantShiftToBands(
    semitones: f64,
    minimum_hz: f64,
    maximum_hz: f64,
    bands: usize,
) f64 {
    const octaves =
        @log2(maximum_hz / minimum_hz);

    return
        semitones / 12.0 *
        @as(f64, @floatFromInt(bands - 1)) /
        octaves;
}
```

This connects directly to the fractional envelope reader in our vocoder engine.

## **28. Spectral envelope stretching**

Instead of shifting every formant by the same amount, stretch or compress their distribution around a pivot frequency.

\\[ f'=f_p\left(\frac f{f_p}\right)^\alpha \\]

```zig
pub fn stretchFormant(
    frequency: f64,
    pivot: f64,
    stretch: f64,
) f64 {
    return pivot *
        @exp(
            stretch *
            @log(frequency / pivot)
        );
}
```

This creates more unusual vocal identities than ordinary formant shifting.

# **Part XI — Programmable band routing matrix**

## **29. The modular vocoder**

One of the most powerful features we can introduce is an arbitrary matrix connecting every analysis band to every synthesis band.

\\[ \mathbf e'=\mathbf M\mathbf e \\]

The ordinary vocoder uses an identity matrix:

\\[ M\_{ij}= \begin{cases} 1&i=j\\\ 0&i\ne j \end{cases} \\]

But we can also reverse, rotate, blur, randomize and harmonically redistribute the envelopes.

### **VOC Modular — band routing matrix**

NormalExport modulation matrixIllustrative 12-band envelope-routing configurations.

## **30. Native envelope matrix**

```zig
pub fn EnvelopeMatrix(
    comptime Bands: usize,
) type {
    return struct {
        const Self = @This();

        weights: [Bands][Bands]f64 =
            [_][Bands]f64{
                [_]f64{0.0} ** Bands
            } ** Bands,

        pub fn identity(self: *Self) void {
            for (0..Bands) |i| {
                @memset(&self.weights[i], 0.0);
                self.weights[i][i] = 1.0;
            }
        }

        pub fn reverse(self: *Self) void {
            for (0..Bands) |i| {
                @memset(&self.weights[i], 0.0);

                self.weights[i][
                    Bands - 1 - i
                ] = 1.0;
            }
        }

        pub fn process(
            self: *const Self,
            input: [Bands]f64,
        ) [Bands]f64 {
            var output: [Bands]f64 =
                [_]f64{0.0} ** Bands;

            for (0..Bands) |i| {
                for (0..Bands) |j| {
                    output[i] +=
                        self.weights[i][j] *
                        input[j];
                }
            }

            return output;
        }
    };
}
```

For 128 or more bands, compile sparse routing matrices whenever possible.

A fully connected matrix has quadratic processing cost:

\\[ O(N^2) \\]

At 512 bands, this would require 262,144 multiply-accumulate operations per matrix evaluation. Envelope routing should generally run at control or spectral-frame rate.

## **31. Original routing algorithms**

| Algorithm  | Effect                                       |
| ---------- | -------------------------------------------- |
| Identity   | Conventional vocoding                        |
| Reverse    | Inverted spectral articulation               |
| Rotate     | Circular frequency redistribution            |
| Stretch    | Expand or contract spectral structure        |
| Mirror     | Symmetrical formant movement                 |
| Blur       | Smooth neighboring envelopes                 |
| Harmonic   | Route envelopes to musical intervals         |
| Random     | Experimental spectral speech                 |
| Diffusion  | Spread spectral energy gradually             |
| Feedback   | Recursive envelope memory                    |
| Sequential | Animate routing over time                    |
| Euclidean  | Rhythmic band activation                     |
| Genetic    | Procedurally evolve routing matrices         |
| Spatial    | Assign analysis bands to different locations |

This is where the vocoder becomes a modular instrument in its own right.

# **Part XII — FFT spectral vocoder**

## **32. Frequency-domain cross-synthesis**

A spectral vocoder operates on short-time Fourier transforms.

\\[ M[k,n]=STFT(m) \\]

\\[ C[k,n]=STFT(c) \\]

A basic magnitude-transfer vocoder:

\\[ Y[k,n]= |M[k,n]| e^{j\angle C[k,n]} \\]

However, direct bin-by-bin magnitude replacement can remove the carrier's harmonic structure and produce unstable or unnatural results.

A better initial approach transfers the **smoothed spectral envelope** rather than the complete modulator spectrum.

\\[ G[k,n]= \frac{E_M[k,n]} {E_C[k,n]+\epsilon} \\]

\\[ Y[k,n]=G[k,n]C[k,n] \\]

## **33. Spectral envelope transfer kernel**

Using our existing complex FFT primitives:

```zig
pub const Complex = struct {
    re: f64,
    im: f64,

    pub fn scale(
        self: Complex,
        gain: f64,
    ) Complex {
        return .{
            .re = self.re * gain,
            .im = self.im * gain,
        };
    }
};

pub fn spectralVocode(
    modulator_envelope: []const f64,
    carrier_envelope: []const f64,
    carrier: []const Complex,
    output: []Complex,
    strength: f64,
    maximum_gain_db: f64,
) void {
    const maximum_gain = @exp(
        maximum_gain_db *
        @log(10.0) / 20.0
    );

    for (
        modulator_envelope,
        carrier_envelope,
        carrier,
        output
    ) |m, c, bin, *out| {
        const ratio = @max(
            0.0,
            @min(
                maximum_gain,
                m / @max(c, 1e-9)
            )
        );

        const gain =
            1.0 + strength * (ratio - 1.0);

        out.* = bin.scale(gain);
    }
}
```

This assumes nonnegative, consistently normalized amplitude envelopes and a strength between zero and one.

## **34. Spectral envelope extraction**

We should implement several methods.

| Method                 | Character                                 |
| ---------------------- | ----------------------------------------- |
| Moving average         | Fast and simple                           |
| Gaussian smoothing     | Smooth spectral transfer                  |
| Median smoothing       | Robust against narrow peaks               |
| ERB smoothing          | Perceptually spaced                       |
| Cepstral liftering     | Separate spectral envelope from harmonics |
| LPC                    | Vocal-tract approximation                 |
| Neural envelope        | Learned speech representation             |
| Harmonic interpolation | Pitch-aware envelope extraction           |

### **Cepstral envelope mathematics**

\\[ c[q]=IFFT(\log(|X[k]|+\epsilon)) \\]

Retain low-quefrency coefficients:

\\[ \tilde c[q]=w[q]c[q] \\]

Reconstruct:

\\[ E[k]=\exp(\Re\\{FFT(\tilde c[q])\\}) \\]

This separates the slowly varying spectral envelope from the finer harmonic structure.

The lifter must preserve the appropriate symmetric cepstral coefficients for a real spectral envelope.

## **35. FFT resolution modes**

At 48 kHz:

| FFT size | Bin spacing | Frame duration |
| -------- | ----------- | -------------- |
| 256      | 187.5 Hz    | 5.33 ms        |
| 512      | 93.75 Hz    | 10.67 ms       |
| 1,024    | 46.88 Hz    | 21.33 ms       |
| 2,048    | 23.44 Hz    | 42.67 ms       |
| 4,096    | 11.72 Hz    | 85.33 ms       |
| 8,192    | 5.86 Hz     | 170.67 ms      |

Frame duration is not necessarily the exact plugin latency; latency depends on framing, window alignment and synthesis scheduling.

I would use 1,024- or 2,048-point STFT processing as the initial spectral vocoder configuration, with multiresolution analysis available later.

# **Part XIII — Linear predictive coding vocoder**

## **36. Classic digital speech synthesis**

Linear predictive coding is an important historical speech-processing architecture.

It models the current speech sample as a weighted combination of previous samples:

\\[ x[n]\approx-\sum\_{k=1}^{P}a_kx[n-k] \\]

The corresponding vocal-tract synthesis filter:

\\[ H(z)= \frac{G} {1+\sum\_{k=1}^{P}a_kz^{-k}} \\]

Unlike a conventional band vocoder, LPC estimates a compact all-pole model of the vocal tract.

This is particularly useful for vintage digital speech, robotic announcements and synthetic vocal instruments.

## **37. Autocorrelation**

\\[ R[k]=\sum\_{n=k}^{N-1}x[n]x[n-k] \\]

```zig
pub fn autocorrelation(
    comptime Order: usize,
    samples: []const f64,
) [Order + 1]f64 {
    var result: [Order + 1]f64 =
        [_]f64{0.0} ** (Order + 1);

    for (0..Order + 1) |lag| {
        if (lag >= samples.len)
            break;

        for (lag..samples.len) |i| {
            result[lag] +=
                samples[i] * samples[i - lag];
        }
    }

    return result;
}
```

Apply windowing and optional pre-emphasis before analysis.

## **38. Levinson–Durbin recursion**

Reflection coefficient:

\\[ \kappa_m= -\frac{ R[m]+\sum\_{j=1}^{m-1}a_jR[m-j] }{E\_{m-1}} \\]

Prediction error update:

\\[ E_m=E\_{m-1}(1-\kappa_m^2) \\]

### `lpc_analysis.zig`

```zig
pub fn levinsonDurbin(
    comptime Order: usize,
    r: [Order + 1]f64,
) struct {
    coefficients: [Order + 1]f64,
    reflection: [Order]f64,
    error_power: f64,
} {
    var a: [Order + 1]f64 =
        [_]f64{0.0} ** (Order + 1);

    var reflection: [Order]f64 =
        [_]f64{0.0} ** Order;

    a[0] = 1.0;

    var prediction_error =
        @max(r[0], 1e-12);

    for (1..Order + 1) |m| {
        var residual = r[m];

        for (1..m) |j| {
            residual += a[j] * r[m - j];
        }

        const k = @max(
            -0.999,
            @min(
                0.999,
                -residual / prediction_error
            )
        );

        const previous = a;

        for (1..m) |j| {
            a[j] =
                previous[j] +
                k * previous[m - j];
        }

        a[m] = k;
        reflection[m - 1] = k;

        prediction_error *=
            1.0 - k * k;

        prediction_error =
            @max(prediction_error, 1e-12);
    }

    return .{
        .coefficients = a,
        .reflection = reflection,
        .error_power = prediction_error,
    };
}
```

## **39. LPC synthesis filter**

```zig
pub fn LPCSynth(comptime Order: usize) type {
    return struct {
        const Self = @This();

        coefficients: [Order + 1]f64 =
            [_]f64{0.0} ** (Order + 1),

        history: [Order]f64 =
            [_]f64{0.0} ** Order,

        excitation_gain: f64 = 1.0,

        pub fn process(
            self: *Self,
            excitation: f64,
        ) f64 {
            var output =
                excitation *
                self.excitation_gain;

            for (0..Order) |i| {
                output -=
                    self.coefficients[i + 1] *
                    self.history[i];
            }

            var i = Order;

            while (i > 1) {
                i -= 1;
                self.history[i] =
                    self.history[i - 1];
            }

            if (Order > 0)
                self.history[0] = output;

            return output;
        }
    };
}
```

For time-varying LPC synthesis, a lattice filter or line spectral frequency representation is preferable. Arbitrarily interpolating direct-form LPC coefficients can produce unstable intermediate filters.

### **LPC research profiles**

| Profile                | Modeling direction                |
| ---------------------- | --------------------------------- |
| Early digital speech   | Low sample rate and low LPC order |
| Speak & Spell-inspired | Quantized speech parameters       |
| Vintage computer voice | Pulse/noise excitation            |
| Telecommunications     | Narrowband speech                 |
| Musical LPC            | MIDI-controlled excitation        |
| High-resolution LPC    | Detailed vocal-tract envelope     |
| Experimental LPC       | Arbitrary carrier excitation      |

# **Part XIV — Pitch tracking and musical vocoding**

## **40. Automatic carrier pitch**

A pitch-tracking vocoder extracts the fundamental frequency from the incoming voice and drives an oscillator bank.

For autocorrelation:

\\[ f_0=\frac{f_s}{\tau\_{\mathrm{peak}}} \\]

For improved performance, implement YIN, normalized autocorrelation or the McLeod Pitch Method.

### **YIN difference function**

\\[ d(\tau)= \sum\_{j=0}^{W-1} [x_j-x\_{j+\tau}]^2 \\]

The cumulative mean normalized difference:

\\[ d'(\tau)= \frac{d(\tau)} {\frac1\tau\sum\_{j=1}^{\tau}d(j)} \\]

```zig
pub fn yinDifference(
    samples: []const f64,
    output: []f64,
) void {
    if (output.len == 0 or
        samples.len <= output.len)
        return;

    const window =
        samples.len - output.len;

    output[0] = 1.0;

    var cumulative: f64 = 0.0;

    for (1..output.len) |lag| {
        var difference: f64 = 0.0;

        for (0..window) |i| {
            const delta =
                samples[i] -
                samples[i + lag];

            difference += delta * delta;
        }

        cumulative += difference;

        output[lag] =
            if (cumulative > 1e-20)
                difference *
                    @as(f64, @floatFromInt(lag)) /
                    cumulative
            else
                1.0;
    }
}
```

The complete tracker must select the first suitable minimum within a valid pitch range, refine the lag using interpolation and calculate confidence.

## **41. Musical scale quantization**

\\[ m=69+12\log_2(f/440) \\]

```zig
pub fn frequencyToMidi(
    frequency: f64,
) f64 {
    return 69.0 +
        12.0 * @log2(
            @max(frequency, 1e-9) / 440.0
        );
}

pub fn midiToFrequency(
    note: f64,
) f64 {
    return 440.0 *
        @exp2((note - 69.0) / 12.0);
}
```

Connect this to our existing MIDI composition and scale engine.

The vocoder should support automatic harmonization using:

| Mode               | Behavior                       |
| ------------------ | ------------------------------ |
| Chromatic          | Nearest semitone               |
| Scale lock         | Quantize to selected scale     |
| Chord lock         | Follow current MIDI chord      |
| Fixed interval     | Thirds, fifths and octaves     |
| Diatonic harmony   | Scale-dependent intervals      |
| Counterpoint       | Independent melodic voices     |
| Voice leading      | Minimize harmonic movement     |
| Microtonal         | User-defined tuning            |
| Classical patterns | Generate structured harmonies  |
| Torus harmony      | Experimental harmonic geometry |

# **Part XV — Polyphonic vocoder and electronic choir**

## **42. Shared analysis, independent synthesis**

For a polyphonic vocoder, we should not duplicate the analysis filter bank for every MIDI note.

Analyze the voice once:

\\[ \mathbf e[n]=A(m[n]) \\]

Then apply the same envelopes to multiple independent synthesis voices:

\\[ y[n]= \sum\_{v=1}^{V} \sum\_{i=1}^{N} e_i[n]c\_{v,i}[n] \\]

```plaintext
                 Voice analysis
                       │
             Shared band envelopes
                       │
      ┌────────────────┼────────────────┐
      ▼                ▼                ▼
 Carrier C3        Carrier G3        Carrier E4
 Synthesis bank    Synthesis bank    Synthesis bank
      │                │                │
      └────────────────┼────────────────┘
                       ▼
              Polyphonic stereo mix
```

If every synthesis bank is linear and identical, we can sum the carriers before the synthesis filters and reduce CPU cost dramatically.

Independent filter banks become necessary when each voice has different formants, envelopes, nonlinearities or spatial processing.

## **43. Electronic choir architecture**

Inspired by the VP-330, vintage string ensembles and modern vocal synthesis:

| Layer    | Synthesis                       |
| -------- | ------------------------------- |
| Bass     | Low periodic excitation         |
| Tenor    | Midrange vocal resonances       |
| Alto     | Independent formant profile     |
| Soprano  | Higher vocal resonances         |
| Breath   | Filtered noise                  |
| Ensemble | Triple BBD modulation           |
| Strings  | Divide-down waveform generation |
| Body     | Resonant acoustic filtering     |
| Space    | Chamber or plate reverb         |

### **Choir voice variation**

```zig
pub const ChoirVoice = struct {
    pitch_cents: f64 = 0.0,

    formant_semitones: f64 = 0.0,

    breath_amount: f64 = 0.05,

    vibrato_rate: f64 = 5.0,
    vibrato_depth_cents: f64 = 8.0,

    vibrato_phase: f64 = 0.0,

    pan: f64 = 0.0,

    pub fn frequency(
        self: *ChoirVoice,
        base_hz: f64,
        sample_rate: f64,
    ) f64 {
        const vibrato =
            self.vibrato_depth_cents *
            @sin(
                6.283185307179586 *
                self.vibrato_phase
            );

        self.vibrato_phase +=
            self.vibrato_rate / sample_rate;

        self.vibrato_phase -=
            @floor(self.vibrato_phase);

        return base_hz *
            @exp2(
                (self.pitch_cents + vibrato) /
                1200.0
            );
    }
};
```

Each choir voice should have persistent differences in vibrato, formants, articulation, breath and stereo position.

This creates a more convincing ensemble than simply duplicating identical oscillators.

# **Part XVI — Physical vocal-tract synthesis**

## **44. The vocal tract as an acoustic tube**

This is where our previous MEGA Physical research becomes particularly useful.

A simplified vocal tract can be modeled as a sequence of tubes with different cross-sectional areas.

For tube section \\(i\\):

\\[ Z_i=\frac{\rho c}{A_i} \\]

At a boundary between sections:

\\[ r_i=\frac{Z\_{i+1}-Z_i}{Z\_{i+1}+Z_i} \\]

Equivalently:

\\[ r_i=\frac{A_i-A\_{i+1}}{A_i+A\_{i+1}} \\]

## **45. Vocal-tract scattering junction**

```zig
pub fn tractJunction(
    forward: f64,
    backward: f64,
    area_left: f64,
    area_right: f64,
) [2]f64 {
    const a = @max(area_left, 1e-9);
    const b = @max(area_right, 1e-9);

    const r = (a - b) / (a + b);

    return .{
        r * forward +
            (1.0 - r) * backward,

        (1.0 + r) * forward -
            r * backward,
    };
}
```

The first output travels backward into the left section; the second travels forward into the right section.

This pressure-wave junction conserves acoustic power for positive areas under the ideal lossless model.

## **46. Native vocal-tract waveguide**

### `vocal_tract.zig`

```zig
pub fn VocalTract(
    comptime Sections: usize,
) type {
    if (Sections < 2)
        @compileError("Insufficient tract sections");

    return struct {
        const Self = @This();

        area: [Sections]f64 =
            [_]f64{1e-4} ** Sections,

        forward: [Sections]f64 =
            [_]f64{0.0} ** Sections,

        backward: [Sections]f64 =
            [_]f64{0.0} ** Sections,

        loss: f64 = 0.995,

        glottal_reflection: f64 = 0.75,
        lip_reflection: f64 = -0.85,

        pub fn process(
            self: *Self,
            excitation: f64,
        ) f64 {
            var next_f: [Sections]f64 =
                undefined;

            var next_b: [Sections]f64 =
                undefined;

            next_f[0] =
                excitation +
                self.glottal_reflection *
                self.backward[0];

            for (0..Sections - 1) |i| {
                const scattered =
                    tractJunction(
                        self.forward[i],
                        self.backward[i + 1],
                        self.area[i],
                        self.area[i + 1]
                    );

                next_b[i] =
                    scattered[0] * self.loss;

                next_f[i + 1] =
                    scattered[1] * self.loss;
            }

            const last = Sections - 1;

            const output =
                self.forward[last] *
                (1.0 + self.lip_reflection);

            next_b[last] =
                self.lip_reflection *
                self.forward[last];

            self.forward = next_f;
            self.backward = next_b;

            return output;
        }
    };
}
```

Each section represents one sample of propagation in each direction.

The approximate total tract length is:

\\[ L=\frac{Nc}{f_s} \\]

For a 24-section tract at 48 kHz:

\\[ L=\frac{24\times343}{48000} \approx0.1715\text{ m} \\]

That is approximately 17.15 cm, a plausible adult vocal-tract length.

This is a simplified fixed-length tube model. Production improvements include frequency-dependent radiation, nasal branching, wall losses, fractional delays and energy-aware area modulation.

## **47. Physical vowel geometry**

Instead of assigning only three formant frequencies, users could directly manipulate vocal-tract cross-sectional areas.

### **VOC Physical — vocal-tract geometry**

AHEEOHOO

Tract length

17 cm

Uniform closed-open tube fundamental for comparison

# **504.4 Hz**

Export tract geometryOriginal illustrative area profiles, not measured human anatomy. The actual nonuniform tract resonances differ from the uniform-tube estimate.

# **Part XVII — Glottal excitation**

## **48. Vocal-fold waveform modeling**

Human vocal excitation is not an ordinary sawtooth oscillator.

The vocal folds produce a periodic airflow waveform with an opening phase, closing phase and closed interval.

Important parameters:

| Parameter             | Physical meaning                  |
| --------------------- | --------------------------------- |
| Fundamental frequency | Vocal-fold vibration rate         |
| Open quotient         | Fraction of period spent open     |
| Speed quotient        | Opening versus closing duration   |
| Closure sharpness     | High-frequency excitation         |
| Breathiness           | Turbulent noise                   |
| Jitter                | Period variation                  |
| Shimmer               | Amplitude variation               |
| Pressure              | Excitation intensity              |
| Vocal tension         | Oscillation and register behavior |

## **49. Reduced glottal pulse**

A simple Rosenberg-style waveform:

\\[ U(\phi)= \begin{cases} \frac12[1-\cos(\pi\phi/T_o)] & 0\leq\phi\<T_o\\\ \cos[\frac{\pi}{2}(\phi-T_o)/T_c] & T_o\leq\phi\<T_o+T_c\\\ 0 & \text{otherwise} \end{cases} \\]

```zig
const std = @import("std");

pub fn glottalPulse(
    phase: f64,
    opening: f64,
    closing: f64,
) f64 {
    const p = phase - @floor(phase);

    const to = std.math.clamp(
        opening, 0.01, 0.98
    );

    const tc = std.math.clamp(
        closing, 0.01, 0.99 - to
    );

    if (p < to) {
        return 0.5 *
            (
                1.0 -
                @cos(std.math.pi * p / to)
            );
    }

    if (p < to + tc) {
        return @cos(
            std.math.pi * 0.5 *
            (p - to) / tc
        );
    }

    return 0.0;
}
```

For a more realistic voice, investigate the Liljencrants–Fant glottal model and two-mass vocal-fold models.

## **50. Lip radiation**

Acoustic radiation at the lips approximately emphasizes the derivative of airflow over part of the speech frequency range.

A simple discrete approximation:

\\[ y[n]=x[n]-x[n-1] \\]

```zig
pub const LipRadiation = struct {
    previous: f64 = 0.0,

    pub fn process(
        self: *LipRadiation,
        input: f64,
    ) f64 {
        const output =
            input - self.previous;

        self.previous = input;

        return output;
    }
};
```

This is a simplified radiation approximation, not a complete frequency-dependent acoustic radiation model.

# **Part XVIII — Yamaha FS1R-inspired formant synthesis**

## **51. Independent voiced and unvoiced operators**

The FS1R is particularly valuable because it extends beyond ordinary FM synthesis into formant shaping using voiced and unvoiced operator structures.

Our original architecture could support:

- 16 voiced formant operators.
- 16 unvoiced formant operators.
- Independent center frequency, bandwidth and amplitude.
- FM or additive excitation.
- Noise excitation.
- Per-formant envelopes.
- Formant sequences.
- Pitch-dependent or fixed-frequency resonances.
- Independent spectral morphing.

These counts are proposed design choices, not the historical FS1R operator specification.

## **52. Formant operator**

```zig
pub const FormantOperator = struct {
    resonator: Bandpass = .{},

    voiced_amount: f64 = 1.0,

    amplitude: f64 = 1.0,

    pub fn process(
        self: *FormantOperator,
        periodic: f64,
        noise: f64,
    ) f64 {
        const excitation =
            mixedExcitation(
                periodic,
                noise,
                self.voiced_amount
            );

        return self.amplitude *
            self.resonator.process(excitation);
    }
};
```

A formant sequence is essentially a time-dependent collection of resonance frequencies, bandwidths and amplitudes.

\\[ F_i(t)= \\{f_i(t),Q_i(t),A_i(t),v_i(t)\\} \\]

This could become a new sequencing data type inside Studio Lab.

## **53. Phoneme sequencing**

```zig
pub const Phoneme = struct {
    formants_hz: [5]f64,

    bandwidths_hz: [5]f64,

    amplitudes: [5]f64,

    voicing: f64,

    duration_seconds: f64,
};
```

The instrument could sequence vowels, consonants, breath sounds and abstract spectral shapes using the same infrastructure as our MIDI and modulation sequencers.

This enables an original formant groovebox for rhythmic electronic speech.

# **Part XIX — Vocoder freeze, memory and spectral sequencing**

## **54. Independent envelope memory**

A vocoder does not need to continuously follow the incoming voice.

It can capture a spectral envelope and use it as a static or evolving synthesis filter.

| Mode     | Behavior                               |
| -------- | -------------------------------------- |
| Freeze   | Capture current envelopes              |
| Hold     | Update only when triggered             |
| Decay    | Slowly release captured envelopes      |
| Memory   | Store multiple spectral snapshots      |
| Sequence | Play captured spectra rhythmically     |
| Morph    | Interpolate spectral snapshots         |
| Reverse  | Reverse recorded envelope motion       |
| Stretch  | Slow down vocal articulation           |
| Random   | Select stored spectral frames          |
| Granular | Recombine fragments of spectral motion |

## **55. Spectral snapshot morphing**

For two captured amplitude envelopes:

\\[ e_i(t)= (1-t)e\_{A,i}+te\_{B,i} \\]

Alternatively, logarithmic interpolation:

\\[ e_i(t)= \exp[ (1-t)\ln e\_{A,i} +t\ln e\_{B,i} ] \\]

```zig
pub fn morphEnvelopes(
    comptime Bands: usize,
    a: [Bands]f64,
    b: [Bands]f64,
    amount: f64,
    logarithmic: bool,
) [Bands]f64 {
    const t = @max(
        0.0, @min(1.0, amount)
    );

    if (t == 0.0) return a;
    if (t == 1.0) return b;

    var output: [Bands]f64 = undefined;

    for (0..Bands) |i| {
        output[i] =
            if (logarithmic)
                @exp(
                    (1.0 - t) *
                    @log(@max(a[i], 1e-12)) +
                    t *
                    @log(@max(b[i], 1e-12))
                )
            else
                a[i] + t * (b[i] - a[i]);
    }

    return output;
}
```

This allows us to capture spoken words and turn their spectral characteristics into playable synthesizer presets.

# **Part XX — Advanced spectral morphing**

## **56. Beyond traditional vocoding**

A conventional vocoder transfers one source's amplitude envelope to another source.

A more advanced cross-synthesis engine can independently interpolate:

| Property             | Transformation                   |
| -------------------- | -------------------------------- |
| Spectral magnitude   | Tonal morph                      |
| Spectral envelope    | Formant morph                    |
| Harmonic frequencies | Pitch-structure morph            |
| Phase                | Coherent waveform transformation |
| Transients           | Articulation morph               |
| Noise                | Texture morph                    |
| Stereo position      | Spatial morph                    |
| Temporal envelope    | Rhythm morph                     |

A particularly interesting original architecture would separate both input signals into harmonic, transient and residual components:

\\[ x=x_H+x_T+x_R \\]

Then apply different morphing amounts to each:

\\[ y= M_H(a_H,b_H)+ M_T(a_T,b_T)+ M_R(a_R,b_R) \\]

This would combine our stem separation, spectral synthesis and vocoder technologies.

### **Creative cross-synthesis examples**

| Modulator  | Carrier          | Result                          |
| ---------- | ---------------- | ------------------------------- |
| Voice      | Analog saw       | Classic electro vocal           |
| Drum loop  | Analog pad       | Rhythmic synthesizer texture    |
| Rain       | FM synth         | Evolving metallic ambience      |
| Piano      | Granular cloud   | Spectral atmospheric instrument |
| Cymbal     | Bass synthesizer | Metallic bass articulation      |
| Choir      | Wavetable        | Animated vocal pad              |
| Kick drum  | Noise            | Percussive spectral texture     |
| Speech     | Physical strings | Talking string instrument       |
| Guitar     | Electronic choir | Hybrid orchestral voice         |
| Entire mix | Another mix      | Experimental cross-synthesis    |

# **Part XXI — MEGA Neural Vocoder**

## **57. Neural voice reconstruction**

Neural vocoders are a separate class of technology from traditional musical channel vocoders.

They generally reconstruct a waveform from acoustic features such as Mel spectrograms, pitch and voicing.

\\[ \hat x=G\_\theta(M,f_0,v) \\]

Where \\(G\_\theta\\) is a trained neural generator.

### **Research architectures**

| Model             | Engineering relevance                              |
| ----------------- | -------------------------------------------------- |
| WaveNet           | Autoregressive waveform generation                 |
| WaveRNN           | Efficient recurrent waveform synthesis             |
| Parallel WaveGAN  | Parallel neural vocoding                           |
| MelGAN            | Lightweight adversarial synthesis                  |
| HiFi-GAN          | High-quality waveform reconstruction               |
| Multi-band MelGAN | Efficient subband generation                       |
| LPCNet            | Linear prediction and neural excitation            |
| NSF               | Neural source-filter synthesis                     |
| DDSP              | Differentiable harmonic and noise synthesis        |
| BigVGAN           | High-fidelity neural waveform synthesis            |
| Vocos             | Frequency-domain neural vocoding                   |
| WORLD             | Non-neural speech analysis and synthesis reference |

For our platform, **DDSP and LPCNet-style architectures are especially interesting** because they combine interpretable DSP primitives with learned models.

## **58. Differentiable harmonic and noise synthesis**

A useful hybrid model:

\\[ y[n]= \sum\_{h=1}^{H} A_h[n]\sin(\phi_h[n]) + F\_\theta(z)w[n] \\]

The neural network predicts:

- Fundamental frequency.
- Harmonic amplitudes.
- Noise filter coefficients.
- Formant parameters.
- Voicing confidence.
- Transient excitation.
- Spectral residuals.

Our native Zig synthesis engine generates the waveform.

This avoids requiring a large neural network to directly generate every audio sample.

### **Native inference descriptor**

```zig
pub const NeuralVoiceFrame = struct {
    fundamental_hz: f32,

    voicing: f32,

    harmonic_amplitudes: [128]f32,

    noise_bands: [64]f32,

    formants_hz: [5]f32,

    formant_bandwidths: [5]f32,

    amplitude: f32,
};
```

Initially, use Python and PyTorch for training, an appropriate inference runtime for deployment, and native Zig for the synthesis stage.

Voice reconstruction models should be trained using appropriately licensed or consented recordings.

# **Part XXII — Advanced original vocoder modules**

## **59. Master feature inventory**

| Module             | Function                                 |
| ------------------ | ---------------------------------------- |
| VOC Analog         | Physical analog filter-bank processing   |
| VOC Precision      | High-resolution digital filter banks     |
| VOC OTA            | Nonlinear transconductance vocoder       |
| VOC Tube           | Tube gain-cell and filter coloration     |
| VOC Optical        | Optical envelope-controlled gain         |
| VOC RLC            | Physical inductive filter banks          |
| VOC LPC            | Linear predictive speech synthesis       |
| VOC FFT            | Frequency-domain vocoding                |
| VOC Cepstral       | Cepstral envelope transfer               |
| VOC ERB            | Auditory-inspired filter-bank vocoding   |
| VOC Harmonic       | Harmonic-aware envelope transfer         |
| VOC Pitch          | Automatic pitch-tracking carrier         |
| VOC Formant        | Independent formant processing           |
| VOC Vowel          | Programmable vowel resonances            |
| VOC Phoneme        | Sequenced electronic articulation        |
| VOC Glottal        | Physical vocal-fold excitation           |
| VOC Tract          | Acoustic vocal-tract waveguide           |
| VOC Nasal          | Branched nasal resonance                 |
| VOC Breath         | Turbulent excitation                     |
| VOC Whisper        | Noise-driven speech synthesis            |
| VOC Robot          | Fixed-pitch robotic voice                |
| VOC Choir          | Polyphonic electronic choir              |
| VOC Harmony        | Musical harmonization                    |
| VOC Ensemble       | Divide-down and BBD vocal ensemble       |
| VOC Talkbox        | Vocal-tract carrier filtering            |
| VOC Matrix         | Arbitrary band routing                   |
| VOC Shift          | Frequency-band displacement              |
| VOC Stretch        | Spectral envelope stretching             |
| VOC Freeze         | Static spectral capture                  |
| VOC Memory         | Multiple stored vocal spectra            |
| VOC Sequence       | Rhythmic spectral sequencing             |
| VOC Morph          | Cross-synthesis                          |
| VOC Grain          | Granular envelope reconstruction         |
| VOC Spectral Delay | Independent envelope delays              |
| VOC Feedback       | Recursive spectral articulation          |
| VOC Swarm          | Independent particle-based voices        |
| VOC Spatial        | Spatially distributed synthesis bands    |
| VOC Stem           | Instrument-specific vocal processing     |
| VOC Dynamics       | Frequency-dependent articulation control |
| VOC Neural         | Learned voice reconstruction             |
| VOC Lab            | Fully programmable voice synthesis       |

# **Part XXIII — Native Studio Lab integration**

## **60. Exposed DSP primitives**

| Primitive                  | Function                   |
| -------------------------- | -------------------------- |
| `voice.analyze.bandpass`   | Frequency-band analysis    |
| `voice.analyze.envelope`   | Amplitude tracking         |
| `voice.analyze.pitch`      | Fundamental frequency      |
| `voice.analyze.voicing`    | Periodicity classification |
| `voice.analyze.formants`   | Resonance estimation       |
| `voice.analyze.lpc`        | Linear prediction          |
| `voice.analyze.cepstrum`   | Spectral envelope          |
| `voice.excite.periodic`    | Harmonic excitation        |
| `voice.excite.noise`       | Turbulent excitation       |
| `voice.excite.glottal`     | Vocal-fold waveform        |
| `voice.tract.section`      | Acoustic propagation       |
| `voice.tract.scatter`      | Impedance scattering       |
| `voice.tract.radiation`    | Lip radiation              |
| `voice.matrix.route`       | Envelope redistribution    |
| `voice.matrix.morph`       | Spectral interpolation     |
| `voice.synthesis.band`     | Carrier band synthesis     |
| `voice.synthesis.lpc`      | All-pole reconstruction    |
| `voice.synthesis.spectral` | FFT cross-synthesis        |
| `voice.synthesis.formant`  | Formant operator           |
| `voice.synthesis.choir`    | Polyphonic voice bank      |
| `voice.memory.freeze`      | Spectral capture           |
| `voice.memory.sequence`    | Spectral sequencing        |
| `voice.neural.predict`     | Learned acoustic features  |

## **61. Example programmable vocoder**

Proposed Studio Lab language:

```plaintext
instrument DetroitRobot {

    input modulator = microphone;

    carrier = polyphonic {
        oscillator = analog.saw;
        voices = 8;
        detune = 4 cents;
        suboscillator = 15%;
    }

    analysis {
        bands = 20;
        distribution = logarithmic;
        range = 100 Hz .. 8000 Hz;

        detector {
            attack = 3 ms;
            release = 65 ms;
            type = analog_rc;
        }
    }

    synthesis {
        filter = ota_bandpass;
        gain_cell = analog_ota;
        formant_shift = -2 semitones;
    }

    unvoiced {
        source = white_noise;
        amount = 25%;
        cutoff = 4500 Hz;
    }

    matrix = identity;

    effects {
        ensemble = vintage_bbd;
        saturation = discrete_class_a;
        delay = magnetic_echo;
    }

    output = stereo;
}
```

This is proposed DSL syntax, not executable Zig.

Users should be able to open the module and replace any component with another native primitive.

# **Part XXIV — Detroit techno and electro factory library**

## **62. Original factory presets**

| Preset                   | Architecture                               |
| ------------------------ | ------------------------------------------ |
| Motor City Robot         | 16-band analog vocoder                     |
| Detroit 1982             | Vintage filter bank and saw carrier        |
| Underground Transmission | Narrowband LPC speech                      |
| Cybotron Future          | Pulse carrier and metallic formants        |
| Electric Commander       | Fixed-pitch robotic synthesis              |
| Warehouse Android        | 20-band vocoder and tube saturation        |
| Cosmic Choir             | Polyphonic vocoder and BBD ensemble        |
| Motor City Strings       | Divide-down carrier and vocal envelopes    |
| Electronic Soul          | Warm polyphonic vocal harmonies            |
| Industrial Machine       | FM carrier and nonlinear OTA stages        |
| Alien Language           | Reversed band matrix                       |
| Radio From Mars          | Narrowband LPC and tape                    |
| Detroit Whisper          | Noise carrier and spectral shaping         |
| Analog Computer          | Eight-band vocoder and quantized envelopes |
| Galactic Announcement    | Deep formants and plate reverb             |
| Electro Parliament       | Thick polyphonic saw carrier               |
| Subterranean Choir       | Low-register formants and tape echo        |
| Machine Counterpoint     | Independent harmonic voices                |
| Cosmic Messenger         | Spectral morphing and wavetable carrier    |
| Robotic Acid             | Resonant acid synthesizer carrier          |
| Talking 808              | Drum-driven spectral articulation          |
| Metallic 909             | Percussion carrier and voice envelopes     |
| Warehouse Ghost          | Spectral freeze and granular processing    |
| Mechanical Orchestra     | Physical resonator carrier                 |
| Detroit 3026             | Hybrid LPC, FM and spectral vocoding       |
| Synthetic Human          | Physical glottal and vocal-tract synthesis |
| Infinite Voice           | Recursive spectral memory                  |
| Magnetic Choir           | Analog vocoder and tape saturation         |
| Broken Broadcast         | Quantized LPC and clock artifacts          |
| Future Language          | Neural excitation and physical vocal tract |

## **63. Starting patch configurations**

| Parameter        | Classic Electro | Electronic Choir | Robot Broadcast | Cosmic Voice |
| ---------------- | --------------- | ---------------- | --------------- | ------------ |
| Bands            | 16              | 24               | 8               | 64           |
| Carrier          | Saw/pulse       | Divide-down      | Pulse           | Wavetable    |
| Polyphony        | 4               | 16               | 1               | 8            |
| Attack           | 3 ms            | 12 ms            | 2 ms            | 20 ms        |
| Release          | 50 ms           | 180 ms           | 30 ms           | 250 ms       |
| Formant shift    | −2 st           | 0 st             | −4 st           | +3 st        |
| Noise excitation | 20%             | 10%              | 30%             | 15%          |
| Ensemble         | 10%             | 65%              | 0%              | 35%          |
| Saturation       | Moderate        | Low              | Moderate        | Low          |
| Reverb           | Plate           | Hall             | Short room      | Shimmer      |

These are original creative starting points, not copied hardware factory presets.

# **Part XXV — Real-time performance engineering**

## **64. Filter-bank computational budget**

A traditional mono vocoder with \\(N\\) bands requires at least \\(2N\\) filters: one analysis bank and one synthesis bank.

At 48 kHz:

| Bands | Filter instances | Filter updates/sec |
| ----- | ---------------- | ------------------ |
| 8     | 16               | 768,000            |
| 16    | 32               | 1.536 million      |
| 20    | 40               | 1.92 million       |
| 32    | 64               | 3.072 million      |
| 64    | 128              | 6.144 million      |
| 128   | 256              | 12.288 million     |
| 512   | 1,024            | 49.152 million     |

These are filter update counts, not CPU benchmarks. Stereo synthesis, higher-order filters and independent polyphonic banks increase the workload.

## **65. SIMD filter-bank processing**

The vocoder is particularly well suited to data-oriented processing because every band performs similar calculations.

```zig
pub fn BandBank(
    comptime Lanes: usize,
) type {
    const Vec = @Vector(Lanes, f64);

    return struct {
        const Self = @This();

        s1: Vec = @splat(0.0),
        s2: Vec = @splat(0.0),

        a1: Vec = @splat(1.0),
        a2: Vec = @splat(0.0),
        a3: Vec = @splat(0.0),

        k: Vec = @splat(1.0),

        pub inline fn process(
            self: *Self,
            input: f64,
        ) Vec {
            const x: Vec = @splat(input);
            const two: Vec = @splat(2.0);

            const v3 = x - self.s2;

            const v1 =
                self.a1 * self.s1 +
                self.a2 * v3;

            const v2 =
                self.s2 +
                self.a2 * self.s1 +
                self.a3 * v3;

            self.s1 = two * v1 - self.s1;
            self.s2 = two * v2 - self.s2;

            return v1 * self.k;
        }
    };
}
```

### **SIMD envelope multiplication**

```zig
pub fn synthesizeBands(
    comptime Lanes: usize,
    carrier: @Vector(Lanes, f64),
    envelopes: @Vector(Lanes, f64),
    gains: @Vector(Lanes, f64),
) f64 {
    return @reduce(
        .Add,
        carrier * envelopes * gains
    );
}
```

This architecture is appropriate for ARM64 NEON and x86-64 vector instruction sets, subject to benchmarking and compiler code generation.

## **66. Multirate processing**

| Subsystem                 | Proposed rate                   |
| ------------------------- | ------------------------------- |
| Carrier oscillator        | Audio rate                      |
| Analysis filter bank      | Audio rate                      |
| Envelope detector         | Audio or decimated control rate |
| Envelope routing matrix   | 500–4,000 Hz                    |
| Formant modulation        | 500–4,000 Hz                    |
| Pitch tracking            | Frame-based                     |
| LPC analysis              | Frame-based                     |
| Spectral processing       | STFT hop rate                   |
| Neural feature prediction | Model-dependent                 |
| Analog nonlinear stages   | Oversampled audio rate          |
| User interface            | 60–120 Hz                       |

Interpolate control-rate envelopes before applying them to audio signals to avoid stepping artifacts.

## **67. Production optimization priorities**

| Technique                   | Benefit                         |
| --------------------------- | ------------------------------- |
| Shared analysis bank        | Efficient polyphonic synthesis  |
| SIMD across bands           | Filter-bank acceleration        |
| Cached coefficients         | Eliminate repeated trigonometry |
| Sparse matrices             | Efficient band routing          |
| Control-rate envelopes      | Lower modulation cost           |
| Shared carrier tables       | Efficient oscillator generation |
| Local oversampling          | Reduce nonlinear aliasing       |
| Energy-based band sleeping  | Skip inactive synthesis bands   |
| Multiresolution FFT         | Better frequency/time tradeoffs |
| Background neural inference | Protect real-time audio         |
| Fixed-capacity buffers      | Zero audio-thread allocations   |
| Deterministic state         | Reliable project restoration    |

# **Part XXVI — Native repository architecture**

```plaintext
packages/
├── dsp-voice/
│   ├── analysis/
│   │   ├── pitch.zig
│   │   ├── yin.zig
│   │   ├── autocorrelation.zig
│   │   ├── voicing.zig
│   │   ├── spectral_flatness.zig
│   │   ├── formants.zig
│   │   ├── lpc.zig
│   │   └── cepstrum.zig
│   │
│   ├── excitation/
│   │   ├── periodic.zig
│   │   ├── noise.zig
│   │   ├── glottal.zig
│   │   ├── vocal_folds.zig
│   │   └── turbulence.zig
│   │
│   ├── physical/
│   │   ├── vocal_tract.zig
│   │   ├── scattering.zig
│   │   ├── nasal_tract.zig
│   │   ├── radiation.zig
│   │   └── articulation.zig
│   │
│   └── synthesis/
│       ├── lpc_synth.zig
│       ├── lattice.zig
│       ├── formant_operator.zig
│       ├── phoneme.zig
│       └── choir.zig
│
├── mega-vocoder/
│   ├── core/
│   │   ├── vocoder.zig
│   │   ├── band.zig
│   │   ├── envelope.zig
│   │   └── band_distribution.zig
│   │
│   ├── analog/
│   │   ├── rectifier.zig
│   │   ├── detector.zig
│   │   ├── ota_filter.zig
│   │   ├── ota_vca.zig
│   │   └── component_profiles.zig
│   │
│   ├── digital/
│   │   ├── filterbank.zig
│   │   ├── fft_vocoder.zig
│   │   ├── lpc_vocoder.zig
│   │   └── cepstral_vocoder.zig
│   │
│   ├── carrier/
│   │   ├── analog.zig
│   │   ├── additive.zig
│   │   ├── wavetable.zig
│   │   ├── fm.zig
│   │   ├── noise.zig
│   │   └── external.zig
│   │
│   ├── modulation/
│   │   ├── band_matrix.zig
│   │   ├── formant_shift.zig
│   │   ├── spectral_stretch.zig
│   │   ├── freeze.zig
│   │   └── envelope_sequence.zig
│   │
│   ├── polyphony/
│   │   ├── voice_bank.zig
│   │   ├── harmony.zig
│   │   ├── choir.zig
│   │   └── ensemble.zig
│   │
│   ├── spectral/
│   │   ├── cross_synthesis.zig
│   │   ├── spectral_morph.zig
│   │   ├── spectral_memory.zig
│   │   └── harmonic_transfer.zig
│   │
│   ├── neural/
│   │   ├── feature_extraction.zig
│   │   ├── inference.zig
│   │   └── neural_excitation.zig
│   │
│   ├── profiles/
│   ├── presets/
│   ├── tests/
│   ├── benchmarks/
│   └── integration/
│       ├── native_daw.zig
│       ├── studio_lab.zig
│       └── clap.zig
│
├── mega-physical/
├── mega-poly/
├── mega-wave/
├── mega-fm/
├── mega-spectral/
└── mega-ensemble/
```

# **Part XXVII — Technical research library**

## **68. Academic foundations**

| Research                                                              | Application                               |
| --------------------------------------------------------------------- | ----------------------------------------- |
| Homer Dudley — *Remaking Speech*                                      | Historical vocoder architecture           |
| James Flanagan — *Speech Analysis, Synthesis and Perception*          | Speech acoustics                          |
| Gunnar Fant — *Acoustic Theory of Speech Production*                  | Source-filter speech model                |
| John Makhoul — *Linear Prediction: A Tutorial Review*                 | LPC mathematics                           |
| Atal and Hanauer — Speech analysis and synthesis by linear prediction | Digital speech synthesis                  |
| Itakura and Saito                                                     | Spectral modeling and LPC                 |
| Liljencrants and Fant                                                 | Glottal waveform modeling                 |
| Rosenberg                                                             | Glottal pulse synthesis                   |
| de Cheveigné and Kawahara — YIN                                       | Fundamental frequency estimation          |
| McLeod and Wyvill                                                     | Musical pitch detection                   |
| Kawahara — STRAIGHT                                                   | Speech analysis and resynthesis           |
| Morise et al. — WORLD                                                 | Speech vocoding                           |
| Valin and Skoglund — LPCNet                                           | Neural speech synthesis                   |
| Engel et al. — DDSP                                                   | Differentiable synthesis                  |
| Kong et al. — HiFi-GAN                                                | Neural waveform reconstruction            |
| Julius O. Smith                                                       | Digital waveguides and acoustic synthesis |
| Stefan Bilbao                                                         | Numerical physical modeling               |

## **69. Open-source engineering references**

| Repository                                                                                            | Research use                             |
| ----------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| [WORLD](https://github.com/mmorise/World?utm_source=chatgpt.com)                                      | Speech analysis and synthesis            |
| [LPCNet](https://github.com/xiph/LPCNet?utm_source=chatgpt.com)                                       | Neural and linear predictive synthesis   |
| [DDSP](https://github.com/magenta/ddsp?utm_source=chatgpt.com)                                        | Differentiable harmonic and noise models |
| [HiFi-GAN](https://github.com/jik876/hifi-gan?utm_source=chatgpt.com)                                 | Neural vocoder research                  |
| [Vocos](https://github.com/gemelo-ai/vocos?utm_source=chatgpt.com)                                    | Frequency-domain neural synthesis        |
| [Praat](https://github.com/praat/praat?utm_source=chatgpt.com)                                        | Phonetics, pitch and formant analysis    |
| [aubio](https://github.com/aubio/aubio?utm_source=chatgpt.com)                                        | Pitch and onset analysis                 |
| [Essentia](https://github.com/MTG/essentia?utm_source=chatgpt.com)                                    | Audio feature extraction                 |
| [FAUST](https://github.com/grame-cncm/faust?utm_source=chatgpt.com)                                   | Filter banks and physical synthesis      |
| [Stanford STK](https://github.com/thestk/stk?utm_source=chatgpt.com)                                  | Voice and physical synthesis             |
| [Csound](https://github.com/csound/csound?utm_source=chatgpt.com)                                     | Vocoding and formant synthesis           |
| [SuperCollider](https://github.com/supercollider/supercollider?utm_source=chatgpt.com)                | Programmable synthesis                   |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                   | Audio DSP research                       |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com) | Acoustic modeling                        |
| [Spectral Audio Signal Processing](https://www.dsprelated.com/freebooks/sasp/?utm_source=chatgpt.com) | Spectral synthesis                       |

These are established research starting points. Repository contents, maintenance status and licensing should be reviewed before incorporating third-party code.

# **Part XXVIII — Professional validation**

## **70. Native Zig tests**

```zig
const std = @import("std");

test "MIDI frequency reference" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 440.0),
        midiToFrequency(69.0),
        1e-10
    );
}

test "equal area tract junction" {
    const result = tractJunction(
        1.0, 0.0,
        1e-4, 1e-4
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        result[0],
        1e-12
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 1.0),
        result[1],
        1e-12
    );
}

test "identity envelope matrix" {
    var matrix = EnvelopeMatrix(4){};

    matrix.identity();

    const input = [4]f64{
        0.1, 0.3, 0.7, 1.0
    };

    const output = matrix.process(input);

    try std.testing.expectEqual(
        input,
        output
    );
}

test "formant shift octave" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 1.0),
        formantShiftToBands(
            12.0, 100.0, 800.0, 4
        ),
        1e-12
    );
}

test "spectral morph endpoints" {
    const a = [2]f64{ 0.1, 0.9 };
    const b = [2]f64{ 0.8, 0.2 };

    try std.testing.expectEqual(
        a,
        morphEnvelopes(2, a, b, 0.0, true)
    );

    try std.testing.expectEqual(
        b,
        morphEnvelopes(2, a, b, 1.0, true)
    );
}
```

## **71. Measurement requirements**

| Test                    | Engineering objective                  |
| ----------------------- | -------------------------------------- |
| Filter response         | Correct center frequency and bandwidth |
| Band calibration        | Consistent spectral transfer           |
| Envelope timing         | Accurate attack and release            |
| Silence response        | No unwanted carrier leakage            |
| Carrier normalization   | Consistent level across waveforms      |
| Speech intelligibility  | Consonant and vowel recognition        |
| Formant accuracy        | Correct resonance displacement         |
| Pitch tracking          | Low octave-error rate                  |
| Voicing detection       | Correct periodic/noise classification  |
| LPC stability           | Bounded time-varying synthesis         |
| Spectral reconstruction | Correct STFT overlap-add               |
| Physical scattering     | Acoustic power conservation            |
| Nonlinear aliasing      | Quantified unwanted spectral energy    |
| Polyphonic operation    | Correct note allocation                |
| Stereo coherence        | Stable spatial reproduction            |
| Latency                 | Accurate reporting and compensation    |
| Automation              | Smooth parameter transitions           |
| CPU performance         | Meet real-time deadlines               |
| Project recall          | Deterministic restoration              |

# **Part XXIX — Recommended development roadmap**

## **72. MEGA Vocoder implementation priorities**

| Priority | Deliverable                       | Engineering value               |
| -------- | --------------------------------- | ------------------------------- |
| 1        | TPT band-pass filter bank         | Core synthesis foundation       |
| 2        | Peak and RMS envelope detectors   | Speech articulation             |
| 3        | 8/16/20/32-band vocoder           | First playable instruments      |
| 4        | Polyphonic carrier engine         | Musical performance             |
| 5        | Unvoiced excitation channel       | Speech intelligibility          |
| 6        | Formant shifting                  | Voice transformation            |
| 7        | Programmable band matrix          | Modular differentiation         |
| 8        | Physical OTA gain cells           | Vintage analog character        |
| 9        | Analog RC detectors               | Component-level behavior        |
| 10       | Electronic choir and BBD ensemble | Vintage vocal instruments       |
| 11       | FFT vocoder                       | High-resolution cross-synthesis |
| 12       | Spectral freeze and memory        | Creative synthesis              |
| 13       | LPC vocoder                       | Vintage digital speech          |
| 14       | Pitch tracking and harmony        | Automatic musical voices        |
| 15       | Formant operators                 | Independent voice synthesis     |
| 16       | Physical vocal tract              | Acoustic speech synthesis       |
| 17       | Glottal and vocal-fold models     | Natural excitation              |
| 18       | Spectral morphing                 | Advanced cross-synthesis        |
| 19       | Neural excitation                 | Learned voice reconstruction    |
| 20       | Studio Lab integration            | User-designed instruments       |

# **Part XXX — Original flagship instruments**

The most exciting direction is combining the vocoder with the other synthesis technologies we have been developing.

| Original instrument        | Architecture                                           |
| -------------------------- | ------------------------------------------------------ |
| **VOC Buchla**             | Complex oscillator, wavefolder and optical vocoder     |
| **VOC Jupiter**            | Polyphonic Roland-style carrier and analog filter bank |
| **VOC Prophet**            | SSM/Curtis voice cards and spectral articulation       |
| **VOC Acid**               | Diode-ladder carrier and rhythmic vocoding             |
| **VOC FM Orchestra**       | Independent FM carriers for every vocal band           |
| **VOC Physical Orchestra** | Strings, plates and tubes excited by speech            |
| **VOC Magnetic**           | Analog vocoder with physical transformer and tape      |
| **VOC Spectral Terrain**   | Procedural surfaces controlling vocal spectra          |
| **VOC Genetics**           | Procedurally generated formant architectures           |
| **VOC Counterpoint**       | Musical voice-leading and independent articulation     |
| **VOC Particle**           | Granular and particle-based vocal synthesis            |
| **VOC Sympathetic**        | Vocal excitation of coupled resonators                 |
| **VOC Organism**           | Interacting vocal-fold and vocal-tract models          |
| **VOC Universal**          | All voice synthesis architectures in one instrument    |

**Implementation status:** The Zig functions are uncompiled reference prototypes. The traditional channel-vocoder architecture is the most complete starting point. LPC, spectral and physical vocal-tract kernels require further integration, parameter validation and stability testing. Historical hardware profiles and neural models have not been calibrated or trained. All component defaults and vocal-tract geometries are illustrative.

# **Recommended next collection — MEGA Pitch & Voice**

The natural follow-up to vocoders is a dedicated pitch and vocal transformation suite, covering technologies we have not yet implemented in sufficient depth.

| Research target           | Technology                                     |
| ------------------------- | ---------------------------------------------- |
| Celemony Melodyne         | Note segmentation and polyphonic pitch editing |
| Antares Auto-Tune         | Real-time pitch correction                     |
| Synchro Arts RePitch      | Detailed vocal pitch editing                   |
| Synchro Arts VocAlign     | Automatic timing alignment                     |
| Eventide H910             | Vintage digital pitch shifting                 |
| Eventide H949             | Harmonization and delay                        |
| Eventide H3000            | Programmable pitch and modulation              |
| Soundtoys Little AlterBoy | Pitch and formant transformation               |
| Soundtoys MicroShift      | Stereo pitch modulation                        |
| Polyverse Manipulator     | Experimental voice transformation              |
| Zynaptiq PITCHMAP         | Polyphonic spectral pitch mapping              |
| Waves Tune                | Vocal correction                               |
| TC-Helicon                | Intelligent harmonization                      |
| IRCAM                     | Advanced voice transformation                  |
| Yamaha Vocaloid           | Singing synthesis                              |
| Synthesizer V             | Neural singing synthesis                       |

The mathematical focus would be **PSOLA, TD-PSOLA, phase vocoders, WSOLA, pitch-synchronous granular synthesis, polyphonic pitch estimation, harmonic tracking, formant preservation, dynamic time warping and intelligent harmony generation**.

That would give our native DAW a comprehensive voice production environment extending from vintage robotic speech to modern precision vocal editing and original synthetic singing instruments.