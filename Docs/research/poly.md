# **MEGA Poly — The Vintage & Modern Polyphonic Synthesizer Encyclopedia**

For this development run, I want to concentrate on the great polyphonic synthesizers, particularly the rare instruments from the 1970s and 1980s that had unusual oscillator architectures, independent voice circuits, programmable harmonic generators and distinctive modulation systems.

We have already established the foundations for Roland, Korg, Sequential, Buchla, Serge, FM, wavetable and modular synthesis. Now we need to bring those technologies together into a **universal polyphonic synthesis engine written natively in Zig**.

Rather than making fifty unrelated synthesizers, we should build interchangeable oscillator boards, filter boards, voice cards, modulation systems, keyboard controllers and analog output stages.

Every instrument should also be fully editable through Studio Lab.

# **Part I — Master polyphonic synthesizer research inventory**

## **1. The early polyphonic pioneers**

| Instrument           | Era        | Architecture to investigate                        |
| -------------------- | ---------- | -------------------------------------------------- |
| Hammond Novachord    | 1939       | Polyphonic vacuum-tube synthesis                   |
| Yamaha GX-1          | 1975       | Multiple expressive analog voice architectures     |
| Polymoog             | 1975       | Divide-down oscillators and per-note articulation  |
| Oberheim Four Voice  | 1975       | Four independently programmable SEM voices         |
| Oberheim Eight Voice | 1977       | Eight independent SEM voice cards                  |
| Yamaha CS-80         | 1977       | Dual-layer analog voices and polyphonic aftertouch |
| Yamaha CS-60         | 1977       | Expressive analog polyphony                        |
| Yamaha CS-50         | 1977       | Four-voice analog architecture                     |
| Korg PS-3100         | 1977       | Fully polyphonic synthesis and resonators          |
| Korg PS-3300         | 1977       | Three fully polyphonic synthesizer sections        |
| Korg PS-3200         | 1978       | Programmable fully polyphonic synthesis            |
| Sequential Prophet-5 | 1978       | Programmable analog voice cards                    |
| Roland Jupiter-4     | 1978       | Analog polyphony, modulation and ensemble          |
| ARP Quadra           | 1978       | Multiple specialized synthesis sections            |
| Crumar Performer     | 1979       | Polyphonic brass and string synthesis              |
| Synton 3000          | Late 1970s | Modular polyphonic research                        |
| E-mu Audity          | 1980       | Rare digitally controlled analog polyphony         |
| Moog Memorymoog      | 1982       | Three oscillators per analog voice                 |

## **2. The golden age of analog polysynths**

[MATRIXSYNTH: Oberheim OB-X Vintage Polyphonic Synthesizer SN 800504](https://images.openai.com/static-rsc-4/Kc0TsPyzIlFOv6LEjadoVeYdDWKEoqGq1tdf0CFTaJl_Y4vi76O6zyvnoT9-Fv6a-t9UvnK6IbXlLDm1YidInHjN4K5xK6BKpz_J-nQTi_6TeGcnkK3giCYM4ZrPVWiZo_p-VRpNCz3dyrqKz1KF8K965UNGWheTDccDcDqd0sE?purpose=inline)

**Oberheim OB-X**

[History of the Yamaha CS-80 Analog Polyphonic Synthesizer - Perfect Circuit](https://images.openai.com/static-rsc-4/cdab0BY3QF_Voo_grnd-7PQmpRZViYDkW3H21BzQfmVzwUf72skW37oj7GvjGxRcirJyImwzYvWGtZqJFJq6-tE5Ut9SDivbosMgM4_tkz_NLjvpMny0o0tmSPM3nWxpV9erd_krRi8OrpG_Fyqg8BNaKTyBnT-GL9AwzAF0ohs?purpose=inline)

**Yamaha CS-80**

[Moog Memorymoog photo gallery - Syntaur](https://images.openai.com/static-rsc-4/Y8Gm2DEWeK9vovZhTo04DToqYJrbXqlNls5kBUY-2K9_At0bbpITNdr3vJB-8NglL35lEIET7TeRhLBNEulUudCMboBt2BIQ6W-RrzbXd0AMbJvSLuZHn3WYIh6QSYh8uXpb5l-aRkjWKAt3ItKDZaYkY_2LB6ankZGGf94AkaQ?purpose=inline)

**Memorymoog**

[Roland Jupiter-8 JP-8 Analog Polyphonic Synthesizer Synth JP8– Retro Gear Shop](https://images.openai.com/static-rsc-4/MndmHCYq84YHTOjqIxuoyE_F073Gnh0Z4hRtb8PMEH_bY6MxQDlLdcGbJEczY7LQ523NLuIZ53WTUqrY4fDly7eAVKkVBl-mvpTqXq-8S1LVrLEiJ_cEPscd-ydDVZpN4e4fIM09Qa9l-r870i2aY59pERS1hZdBneCbTOehCFo?purpose=inline)

**Jupiter-8**

[Vintage Keyboards and Synthesizers | Page 2 of 2 | Capital Audio Rental](https://images.openai.com/static-rsc-4/fAtsr6bqFoAoOk1FMULY45-A0WpfWjla-DZoTdMCuDoTd_GI_SDhepqUMlUVVNY_s6Eq8lEwuoirWrHdU24XzEPkMWUZv87mo6r8X2kyaO0YImG-C3FtHBa5rSW9P1sJ72-axn75S9bA3RMCwWQkjwSCRbOyr74ldpNu5613NY4?purpose=inline)

**Prophet T8**

[EBOARDMUSEUM - Elka Synthex](https://images.openai.com/static-rsc-4/DrWpRwVbBKKiyq6VlOb_m3U5mYW32poYdUCNCRENvNztRP6DxcOeAXZ5oJo6wvsd0FvhxSlHtUP284aMYQ34ObVe_18rQcrhbuBezRaVmV1WTc1vjyNM05X-Bw2HtcgprxZbMD9DsZW4rmas4MlGR04lbrEFtbBHMMhTKuzbZbE?purpose=inline)

**Elka Synthex**

| Manufacturer   | Instruments                     | Core research                                          |
| -------------- | ------------------------------- | ------------------------------------------------------ |
| Oberheim       | OB-X, OB-Xa, OB-8               | SEM-derived and Curtis-based voice architectures       |
| Oberheim       | Matrix-6, Matrix-12, Xpander    | Programmable modulation and multimode filtering        |
| Roland         | Jupiter-4, Jupiter-6, Jupiter-8 | Discrete and integrated analog voices                  |
| Roland         | Juno-6, Juno-60, Juno-106       | DCOs, suboscillators and BBD chorus                    |
| Roland         | JX-3P, JX-8P, JX-10             | Dual-DCO synthesis                                     |
| Roland         | MKS-70, MKS-80                  | Rackmount polyphonic architectures                     |
| Sequential     | Prophet-5, Prophet-600, T8      | SSM and Curtis voice circuits                          |
| Sequential     | Prophet-10                      | Dual-bank analog synthesis                             |
| Sequential     | Six-Trak, Multi-Trak            | Integrated synthesizer voice chips                     |
| Korg           | Polysix, Trident                | Analog polyphony and ensemble                          |
| Korg           | Poly-61, Poly-800               | Digitally controlled synthesis                         |
| Moog           | Memorymoog                      | Three-VCO transistor-ladder voices                     |
| Elka           | Synthex                         | Digitally controlled oscillators and multimode filters |
| Rhodes         | Chroma, Chroma Polaris          | Flexible voice configurations                          |
| Akai           | AX60, AX73, VX90                | Integrated analog voice architectures                  |
| Akai           | VX600                           | Programmable modulation and expressive control         |
| Siel           | Opera 6, DK600                  | Italian analog polyphony                               |
| Crumar         | Bit One, Bit 99                 | Digitally controlled analog synthesis                  |
| Cheetah        | MS6                             | Multitimbral analog rack synthesis                     |
| Marion Systems | MSR-2                           | Integrated analog voice systems                        |
| Alesis         | Andromeda A6                    | Extensive analog voice and modulation architecture     |

## **3. Rare digital and hybrid polysynths**

These are especially important because they contain synthesis architectures that are less frequently explored in modern virtual analog instruments.

| Instrument                     | Distinctive technology                             |
| ------------------------------ | -------------------------------------------------- |
| Crumar GDS                     | Large programmable digital oscillator banks        |
| Digital Keyboards Synergy      | Digital additive and FM-related synthesis          |
| Con Brio ADS 100/200           | Early programmable digital synthesis               |
| RMI Harmonic Synthesizer       | Digital harmonic waveform construction             |
| PPG Wavecomputer 360           | Early wavetable synthesis                          |
| PPG Wave 2.2/2.3               | Digital wavetables with analog filtering           |
| Waldorf Microwave I            | Wavetable oscillators and analog filters           |
| Waldorf Wave                   | Extensive wavetable synthesis                      |
| Kawai K3                       | Digital waveform and additive synthesis            |
| Kawai K5                       | Multisource additive synthesis                     |
| Kawai K5000                    | Advanced harmonic envelopes and formants           |
| Korg DW-6000/8000              | Digital waveforms with analog filtering            |
| Korg DSS-1                     | Sampling, waveform construction and analog filters |
| Korg Wavestation               | Vector synthesis and wave sequencing               |
| Ensoniq ESQ-1                  | Three digital oscillators and analog filtering     |
| Ensoniq SQ-80                  | Digital waveforms and flexible modulation          |
| Ensoniq VFX                    | Transwave synthesis                                |
| Ensoniq Fizmo                  | Evolving transwave textures                        |
| Sequential Prophet VS          | Four-source vector synthesis                       |
| Casio CZ-1                     | Phase distortion and expressive polyphony          |
| Casio VZ-1                     | Interactive phase distortion                       |
| Yamaha DX1/DX5                 | Layered FM synthesis                               |
| Yamaha SY77/SY99               | Advanced FM and sampled-waveform integration       |
| Yamaha FS1R                    | Voiced and unvoiced formant synthesis              |
| Yamaha VP1                     | Rare physical modeling synthesis                   |
| Technics WSA1                  | Acoustic modeling and digital excitation           |
| Technos Acxel                  | Graphical harmonic resynthesis                     |
| Seiko DS-250                   | Programmable digital harmonic synthesis            |
| New England Digital Synclavier | Additive, FM and sampling architecture             |
| Fairlight CMI                  | Digital sampling and graphical synthesis           |
| Hartmann Neuron                | Model-based digital sound transformation           |
| Cheetah MS800                  | Unusual digital waveform synthesis                 |

## **4. Modern polyphonic research targets**

| Instrument              | Engineering concepts                                |
| ----------------------- | --------------------------------------------------- |
| Sequential Prophet-6    | Modern discrete analog polyphony                    |
| Sequential Prophet-10   | Vintage-oriented voice variation                    |
| Sequential Rev2         | Extensive modulation and DCO polyphony              |
| Sequential Trigon-6     | Three oscillators and ladder filtering              |
| Oberheim OB-6           | SEM-inspired polyphonic filtering                   |
| Oberheim OB-X8          | Multiple vintage analog filter personalities        |
| Oberheim TEO-5          | Through-zero FM and analog polyphony                |
| Moog One                | Multitimbral analog synthesis                       |
| Moog Muse               | Modern analog voice architecture                    |
| Arturia PolyBrute       | Continuous patch morphing                           |
| Arturia PolyBrute 12    | Multidimensional expressive keyboard control        |
| Novation Peak/Summit    | Digital oscillators and analog processing           |
| UDO Super 6             | Binaural synthesis                                  |
| UDO Super Gemini        | Dual-layer binaural synthesis                       |
| Waldorf Quantum/Iridium | Multiple hybrid synthesis engines                   |
| ASM Hydrasynth          | Oscillator mutators and polyphonic expression       |
| Modal 002               | Digital oscillators and analog filters              |
| Modal 008               | Extensive analog modulation                         |
| Korg Prologue           | Analog voices and programmable digital oscillator   |
| Korg Multi/Poly         | Multiple modeled analog voice architectures         |
| Expressive E Osmose     | Per-note multidimensional expression                |
| Schmidt Eightvoice      | Extensive analog oscillator and filter architecture |

These inventories are engineering research targets rather than a verified audit of every hardware revision.

# **Part II — Universal polyphonic architecture**

## **5. MEGA Poly product family**

| Native instrument | Synthesis architecture                              |
| ----------------- | --------------------------------------------------- |
| POLY SEM          | Oberheim-inspired independent voice cards           |
| POLY MATRIX       | Xpander-inspired programmable modulation            |
| POLY GX           | Yamaha GX-1 and CS-80-inspired expressive synthesis |
| POLY MEMORY       | Three-VCO ladder-filter synthesis                   |
| POLY JUPITER      | Roland-inspired analog polyphony                    |
| POLY CHORUS       | Juno and vintage ensemble synthesis                 |
| POLY PROPHET      | SSM and Curtis voice architectures                  |
| POLY SPECTRUM     | Korg PS-series fully polyphonic synthesis           |
| POLY SYNTHEX      | Italian digital-controlled analog synthesis         |
| POLY CHROMA       | Reconfigurable analog voice architecture            |
| POLY WAVE         | PPG and Waldorf-inspired hybrid synthesis           |
| POLY VECTOR       | Prophet VS and Wavestation-inspired synthesis       |
| POLY HARMONIC     | Kawai and Synergy-inspired additive synthesis       |
| POLY TRANSWAVE    | Ensoniq-inspired evolving digital oscillators       |
| POLY BINAURAL     | Independent stereo voice circuits                   |
| POLY EXPRESSIVE   | CS-80, T8 and MPE-oriented synthesis                |
| POLY STRING       | Divide-down and ensemble synthesis                  |
| POLY PHYSICAL     | Polyphonic acoustic modeling                        |
| POLY LAB          | User-programmable voice cards                       |
| POLY UNIVERSAL    | All synthesis architectures combined                |

## **6. Voice card architecture**

The important distinction is that each voice should represent an independent synthesizer, not simply another oscillator playing a different note.

Each voice card owns its oscillator phases, filter states, envelope states, calibration data, modulation values and note expression.

This architecture allows us to reproduce the subtle differences between individual analog voice cards.

## **7. Master voice card descriptor**

```zig
pub const OscillatorKind = enum {
    discrete_vco,
    cem3340,
    ssm2030,
    dco,
    wavetable,
    additive,
    fm,
    phase_distortion,
    transwave,
    physical,
};

pub const FilterKind = enum {
    sem,
    transistor_ladder,
    diode_ladder,
    ir3109,
    cem3320,
    ssm2040,
    ssm2044,
    yamaha_dual,
    multimode,
    resonator_bank,
};

pub const VoiceCardSpec = struct {
    oscillators: [4]OscillatorKind,
    oscillator_count: u8,

    filters: [2]FilterKind,
    filter_count: u8,

    envelope_count: u8,
    lfo_count: u8,

    stereo: bool = false,
    polyphonic_aftertouch: bool = true,

    oscillator_sync: bool = false,
    cross_modulation: bool = false,

    oversampling: u8 = 4,
};
```

This descriptor belongs to the graph compiler. The runtime should use a prepared, specialized processing plan rather than switching between every possible oscillator and filter type on every sample.

# **Part III — Oberheim SEM and early polyphony**

## **8. Oberheim Four Voice and Eight Voice**

[MATRIXSYNTH: Oberheim SEM Vintage Synthesizer Expander](https://images.openai.com/static-rsc-4/TzwGuTLYxoNJLJRQ6VGJ5QFiLIZ5tTfbkSbHgGApNHu7BKGBUjFWYsoOT_hD1ab2PcFlpYHTt_vXCPoFxK-ThOe7i_bBG8DbITj5t9GfNguZAIk5q26OrY56X1NuJipysWhN73e_z-6Hvdt9dcZSAQ-AoycOlsIA_NfgLS1ke9M?purpose=inline)

[The Most Expensive Synths | From the Archives | Reverb News](https://images.openai.com/static-rsc-4/cilslaoHvFhPm_Vw9maeuQ9jND5xQzHoVdCx4OdRpdy1tvG6D5VuWb_RwH1WrRbYD0d9eoVWNWeH0wwlqX8LqD5Qf8Fb4hDE7qxUp_rcWkum1LefovOl7ebl-QEsCg2sqZtoIkGx5SuNdRbWa5yFRskFTUSviaahBCLZ2rdeXkM?purpose=inline)

[Products](https://images.openai.com/static-rsc-4/OXN-G2mg-qNkKKNLvwEyhk6iTnaANS6O378W5aF7EvYG70guvvpkSpm7Sd7LfPWuZnQjkfU6AW_XHhGDJMQr94b9Ci9pgiOIWFwphmft05MQnbGz8ZCC_dvD1YyHpGXF3YEGf_uRGYrzwYWbKybe2uoOqdj-s1zJCfnGSSIk-OU?purpose=inline)

9

The early Oberheim systems are particularly interesting because each SEM can be treated as a separately configured synthesizer.

Our native interpretation should allow different oscillator tuning, pulse width, filter mode, resonance, envelope settings and stereo position on every voice.

### **SEM-inspired voice architecture**

| Component   | Native model                                |
| ----------- | ------------------------------------------- |
| VCO 1       | Discrete saw/pulse oscillator               |
| VCO 2       | Independent oscillator with synchronization |
| Mixer       | Analog summing                              |
| VCF         | Two-pole state-variable filter              |
| Filter mode | Low-pass, notch, high-pass and band-pass    |
| Envelopes   | Two independent envelope generators         |
| VCA         | Analog gain cell                            |
| LFO         | Per-voice modulation                        |

## **9. Native SEM multimode filter**

A topology-preserving transform state-variable filter provides a useful mathematical foundation.

\\[ g=\tan\left(\frac{\pi f_c}{f_s}\right) \\]

\\[ k=\frac1Q \\]

\\[ a_1=\frac1{1+g(g+k)} \\]

```zig
const std = @import("std");

pub const SEMFilter = struct {
    ic1: f64 = 0.0,
    ic2: f64 = 0.0,

    g: f64 = 0.1,
    k: f64 = 1.0,

    pub const Outputs = struct {
        low: f64,
        band: f64,
        high: f64,
        notch: f64,
    };

    pub fn configure(
        self: *SEMFilter,
        cutoff: f64,
        resonance: f64,
        sample_rate: f64,
    ) void {
        const f = std.math.clamp(
            cutoff, 5.0, sample_rate * 0.45,
        );

        self.g = @tan(
            std.math.pi * f / sample_rate,
        );

        const q = std.math.clamp(
            resonance, 0.5, 20.0,
        );

        self.k = 1.0 / q;
    }

    pub fn process(
        self: *SEMFilter,
        input: f64,
    ) Outputs {
        const a1 =
            1.0 / (
                1.0 +
                self.g * (self.g + self.k)
            );

        const a2 = self.g * a1;
        const a3 = self.g * a2;

        const v3 = input - self.ic2;

        const v1 =
            a1 * self.ic1 + a2 * v3;

        const v2 =
            self.ic2 +
            a2 * self.ic1 +
            a3 * v3;

        self.ic1 = 2.0 * v1 - self.ic1;
        self.ic2 = 2.0 * v2 - self.ic2;

        const high =
            input - self.k * v1 - v2;

        return .{
            .low = v2,
            .band = v1,
            .high = high,
            .notch = high + v2,
        };
    }
};
```

This is a linear SEM-inspired filter, not a transistor-level recreation. The original OTA stages, saturation and resonance behavior should be modeled separately.

## **10. Continuous filter mode**

```zig
pub fn semMorph(
    outputs: SEMFilter.Outputs,
    mode: f64,
) f64 {
    const m = @max(0.0, @min(1.0, mode));

    if (m < 0.5) {
        const t = m * 2.0;

        return outputs.low +
            t * (outputs.notch - outputs.low);
    }

    const t = (m - 0.5) * 2.0;

    return outputs.notch +
        t * (outputs.high - outputs.notch);
}
```

━ Low-pass━ Notch━ High-pass

Idealized two-pole responses at a 1 kHz cutoff.

# **Part IV — Oberheim Xpander and Matrix-12**

## **11. Programmable analog filter architecture**

The Xpander and Matrix-12 represent a particularly important step toward programmable analog synthesis.

Rather than having one fixed low-pass response, they derive multiple filter modes from combinations of internal filter stages.

For four ideal cascaded stages:

\\[ L(s)=\frac1{1+s/\omega_c} \\]

A generalized output is:

\\[ H(s)=\sum\_{k=0}^{4}c_kL(s)^k \\]

This gives us a programmable pole-mixing architecture.

## **12. Native pole-mixing library**

```zig
pub const PoleMix = [5]f64;

pub const FilterModes = struct {
    pub const lowpass6: PoleMix =
        .{ 0, 1, 0, 0, 0 };

    pub const lowpass12: PoleMix =
        .{ 0, 0, 1, 0, 0 };

    pub const lowpass18: PoleMix =
        .{ 0, 0, 0, 1, 0 };

    pub const lowpass24: PoleMix =
        .{ 0, 0, 0, 0, 1 };

    pub const highpass6: PoleMix =
        .{ 1, -1, 0, 0, 0 };

    pub const highpass12: PoleMix =
        .{ 1, -2, 1, 0, 0 };

    pub const highpass24: PoleMix =
        .{ 1, -4, 6, -4, 1 };

    pub const bandpass12: PoleMix =
        .{ 0, 1, -1, 0, 0 };

    pub const bandpass24: PoleMix =
        .{ 0, 0, 1, -2, 1 };

    pub const allpass24: PoleMix =
        .{ 1, -8, 24, -32, 16 };
};

pub fn mixPoles(
    input: f64,
    stages: [4]f64,
    coefficients: PoleMix,
) f64 {
    var output = input * coefficients[0];

    for (stages, 0..) |stage, i| {
        output +=
            stage * coefficients[i + 1];
    }

    return output;
}
```

These are mathematically derived combinations of ideal cascaded stages. They are not the exact fifteen historical Xpander filter modes or their original gain compensation.

## **13. Matrix modulation architecture**

The modulation system should support arbitrary connections between sources and destinations.

```zig
pub const ModSource = enum {
    velocity,
    release_velocity,
    key_tracking,
    aftertouch,
    pitch_bend,

    envelope_1,
    envelope_2,
    envelope_3,

    lfo_1,
    lfo_2,
    lfo_3,

    random,
    voice_number,
    macro_1,
    macro_2,
};

pub const ModDestination = enum {
    osc1_pitch,
    osc2_pitch,
    osc3_pitch,

    osc1_level,
    osc2_level,

    pulse_width,
    oscillator_morph,

    filter_cutoff,
    filter_resonance,
    filter_drive,

    amplifier_gain,
    stereo_pan,

    envelope_attack,
    envelope_decay,

    lfo_rate,
};

pub const ModRoute = struct {
    source: ModSource,
    destination: ModDestination,

    amount: f64,

    enabled: bool = true,
};
```

The production compiler should group routes by destination, distinguish audio-rate and control-rate sources, and apply modulation in the destination's proper units.

For example, pitch modulation should operate in semitones or octaves rather than adding arbitrary normalized values to frequency.

# **Part V — Yamaha GX-1 and CS-80**

## **14. The expressive dual-layer architecture**

[History of the Synthesizer, Part 1](https://images.openai.com/static-rsc-4/QRnGuk_RMZx7EQ0adfHjPznDu5pVOi5Tf55u8rIgo0tKH3LeDKwtYLfRkmOa-f3lO3Tiz1cSsJi2iPDVO6quDsK9nA89un3OTbLMT5kgIlL9oJRxhoaqqqIjtU9OJlkha7_Oy3ZjWkh9FzXmDxu6AXJ_FyY_6dozHze-fGvAg3M?purpose=inline)

[Yamaha CS-80 Synthesizer](https://images.openai.com/static-rsc-4/do14-CdMSqD_UWn2w3UosamLgl3ouGRR5CDofs3vdY9HkWBDq4LnDNRYsZHAwzY3CLl3Zpl01ljnNcbcnoXTpqxq77m6BrV55HcUOS9q8AoLdJLIzzVEcXeKyuskanvTUQ9Ba_5iclOMfgQ0r72-TQ-D4HNr6Q8DZdCkAxs6nw0?purpose=inline)

[History of the Yamaha CS-80 Analog Polyphonic Synthesizer - Perfect Circuit](https://images.openai.com/static-rsc-4/GL81C7SHMvfmHVmjNxePzCY7cw-yyk-VE5hueWeMhiNB8s35dAQm9oWBkSoSKs8k9X6kAS3CbZpkqeNFjA0JXuzJOeNV9yCktWB-5zDAB4MspMq_6zg8Jpuf4ebX0Ln__ERFxcvLXbnKhK3H1ZoIPIFJcEU9u6tHesO6G1oxOTM?purpose=inline)

9

The CS-80 is an especially important research target because its identity is not solely determined by its oscillators and filters.

Its expressive keyboard, independent synthesis layers, ribbon controller, touch response and ring modulation are fundamental parts of the instrument.

| Component           | Development target                           |
| ------------------- | -------------------------------------------- |
| Voice architecture  | Two synthesis layers per note                |
| Oscillators         | Independent analog waveform generation       |
| Filters             | Resonant high-pass and low-pass sections     |
| Filter envelopes    | Initial level and attack level behavior      |
| Amplitude envelopes | Independent layer articulation               |
| Keyboard            | Polyphonic aftertouch                        |
| Ribbon              | Continuous global pitch control              |
| Ring modulation     | Expressive nonlinear modulation              |
| Performance         | Independent layer balance                    |
| Vintage variation   | Individual oscillator and filter calibration |

## **15. Dual-layer polyphonic voice**

```zig
pub fn DualLayerVoice(
    comptime Layer: type,
) type {
    return struct {
        const Self = @This();

        layer_a: Layer = .{},
        layer_b: Layer = .{},

        balance: f64 = 0.5,

        pub fn process(
            self: *Self,
            frequency: f64,
            pressure: f64,
            sample_rate: f64,
        ) f64 {
            const a = self.layer_a.process(
                frequency,
                pressure,
                sample_rate,
            );

            const b = self.layer_b.process(
                frequency,
                pressure,
                sample_rate,
            );

            const m = @max(
                0.0,
                @min(1.0, self.balance),
            );

            return a * (1.0 - m) + b * m;
        }
    };
}
```

The generic `Layer` type can contain analog oscillators, digital oscillators, physical models or any Studio Lab-compatible synthesis graph.

## **16. Yamaha-inspired dual-filter network**

Unlike many conventional polysynths, a serial high-pass and low-pass combination can independently control the lower and upper boundaries of a sound.

\\[ H\_{\mathrm{total}}(z)= H\_{\mathrm{HP}}(z)H\_{\mathrm{LP}}(z) \\]

```zig
pub const DualFilter = struct {
    highpass: SEMFilter = .{},
    lowpass: SEMFilter = .{},

    pub fn process(
        self: *DualFilter,
        input: f64,
    ) f64 {
        const high =
            self.highpass.process(input).high;

        return self.lowpass.process(high).low;
    }
};
```

Both sections should have independent cutoff, resonance, envelope modulation and keyboard tracking.

The eventual Yamaha model should replace these generic SVF sections with documented Yamaha filter circuitry, including research into the IG00156 filter and associated voice components.

## **17. Per-note expression**

```zig
pub const NoteExpression = struct {
    note_id: u32,

    pressure: f64 = 0.0,
    timbre: f64 = 0.5,

    pitch_bend_semitones: f64 = 0.0,

    velocity: f64 = 1.0,
    release_velocity: f64 = 0.0,
};

pub fn expressivePitch(
    note: f64,
    expression: NoteExpression,
) f64 {
    return 440.0 * @exp2(
        (
            note +
            expression.pitch_bend_semitones -
            69.0
        ) / 12.0,
    );
}

pub fn expressiveCutoff(
    base_hz: f64,
    pressure: f64,
    pressure_depth_octaves: f64,
) f64 {
    return base_hz * @exp2(
        pressure * pressure_depth_octaves,
    );
}
```

This makes the expressive architecture available to MIDI polyphonic aftertouch, MPE and MIDI 2.0 instruments.

# **Part VI — Moog Memorymoog**

## **18. Three-oscillator polyphonic synthesis**

The Memorymoog is a natural target for our existing CEM3340 and transistor-ladder research.

Each voice should contain three independent oscillators, analog mixing, a nonlinear four-pole ladder filter and independent filter and amplifier envelopes.

### **Three-oscillator mixer**

```zig
const std = @import("std");

pub const TripleMixer = struct {
    gains: [3]f64 = .{ 0.5, 0.5, 0.5 },

    noise_gain: f64 = 0.0,

    drive: f64 = 1.5,

    pub fn process(
        self: TripleMixer,
        oscillators: [3]f64,
        noise: f64,
    ) f64 {
        var x = noise * self.noise_gain;

        for (oscillators, self.gains) |v, g| {
            x += v * g;
        }

        const d = @max(self.drive, 1e-6);

        return std.math.tanh(d * x) / d;
    }
};
```

The mixer is important because driving the filter harder changes its harmonic behavior.

## **19. Nonlinear transistor-ladder equations**

A reduced transistor-ladder model:

\\[ \dot y_1= \omega_c \left[ S(x-ky_4)-S(y_1) \right] \\]

\\[ \dot y_i= \omega_c \left[ S(y\_{i-1})-S(y_i) \right] \\]

Where:

\\[ S(x)=\frac{\tanh(dx)}d \\]

### **Native four-stage ladder**

```zig
const std = @import("std");

pub const Ladder = struct {
    state: @Vector(4, f64) = @splat(0.0),

    cutoff: f64 = 1000.0,
    resonance: f64 = 2.0,
    drive: f64 = 1.0,

    fn sat(self: *const Ladder, x: f64) f64 {
        const d = @max(self.drive, 1e-6);

        return std.math.tanh(d * x) / d;
    }

    fn derivative(
        self: *const Ladder,
        s: @Vector(4, f64),
        input: f64,
        omega: f64,
    ) @Vector(4, f64) {
        const u =
            input - self.resonance * s[3];

        return .{
            omega * (self.sat(u) - self.sat(s[0])),

            omega * (self.sat(s[0]) - self.sat(s[1])),

            omega * (self.sat(s[1]) - self.sat(s[2])),

            omega * (self.sat(s[2]) - self.sat(s[3])),
        };
    }

    pub fn process(
        self: *Ladder,
        input: f64,
        sample_rate: f64,
    ) f64 {
        const dt = 1.0 / sample_rate;

        const omega =
            2.0 * std.math.pi *
            std.math.clamp(
                self.cutoff,
                5.0,
                sample_rate * 0.08,
            );

        const half: @Vector(4, f64) =
            @splat(dt * 0.5);

        const full: @Vector(4, f64) =
            @splat(dt);

        const k1 = self.derivative(
            self.state, input, omega,
        );

        const k2 = self.derivative(
            self.state + half * k1,
            input, omega,
        );

        const k3 = self.derivative(
            self.state + half * k2,
            input, omega,
        );

        const k4 = self.derivative(
            self.state + full * k3,
            input, omega,
        );

        const two: @Vector(4, f64) = @splat(2.0);
        const sixth: @Vector(4, f64) = @splat(dt / 6.0);

        self.state += sixth *
            (k1 + two * k2 + two * k3 + k4);

        return self.state[3];
    }
};
```

This reference RK4 implementation is intended to operate at an oversampled internal rate. The conservative cutoff bound limits numerical stress, but does not establish stability for arbitrary resonance and drive values.

For the production engine, I would prioritize an implicit trapezoidal solver with an analytical Jacobian.

# **Part VII — Korg PS-series fully polyphonic synthesis**

## **20. A fundamentally different approach to polyphony**

[GEARLOUNGE](https://images.openai.com/static-rsc-4/R5Jypr7kkFdArxvsTLL7wbTKliZ6cKLp2H3d7x8VNQ7N_TV4gDxpVXLSnb_Hw0Jgbo83hPT7_03uOgrWc3xw-ojIwcDb6gR93Z1lE2OYgIomErSGfb-r3CK98EaxeGONdKJTTsw3a2i410Hm_MAThT3ToFv21ESRe5ONdX2RC8k?purpose=inline)

[Korg PS-3100 - What To Know & Where To Buy | Equipboard](https://images.openai.com/static-rsc-4/RdhcmKh36NZgnt2VXAmLlVVzCSvz32IsdS36EcYuBAvBCMgDPkYOUNFzf6gAfm316ZCOx0RtdeROZ3A55AyICpQnNfJbWQYtLtEK6VV4OmvK2BfKQAo3PPgnQD7y8TOqeLjb0WpP35EX7mxfjjEZr42x5QN1dAZ-YtGVMqhoURI?purpose=inline)

[Ps-3200 - Korg Ps-3200 - Audiofanzine](https://images.openai.com/static-rsc-4/p_pRn_qtVW0xiOdNgKKKByDuFr1ImlMy8Gzxm3vj_hGz3nvaKNXTpdKCoDt6GPObz3qUNLyQAqAuTEDi33axI0LbpjM5R11CgHMvRg7Xe-5Ksr0PK205nrW0WumcX-dTRqOf_zjZ99GI4dLb2XaLrMtig-1dKyqPjrLiYTh68Js?purpose=inline)

10

The PS-series instruments are particularly interesting because their architecture differs from conventional six- or eight-voice synthesizers.

A fully polyphonic system can provide articulation for every keyboard note without relying on ordinary dynamic voice stealing.

The PS-3300 effectively combines three fully polyphonic synthesizer sections.

### **Native architecture**

```plaintext
12 master pitch-class generators
              │
              ▼
      Octave divider bank
              │
      48 independent notes
              │
              ▼
    Per-note articulation
              │
              ▼
      Per-note filtering
              │
              ▼
        Section mixer
              │
              ▼
   Resonators / Modulation
```

## **21. Native divide-down pitch generator**

```zig
pub const DividerTone = struct {
    phase: f64 = 0.0,
    counter: u64 = 0,

    pub fn advance(
        self: *DividerTone,
        frequency: f64,
        sample_rate: f64,
    ) void {
        self.phase += frequency / sample_rate;

        const cycles: u64 =
            @intFromFloat(@floor(self.phase));

        self.phase -=
            @as(f64, @floatFromInt(cycles));

        self.counter +%= cycles;
    }

    pub fn square(
        self: *const DividerTone,
        octave_division: u6,
    ) f64 {
        if (octave_division == 0) {
            return if (self.phase < 0.5)
                1.0
            else
                -1.0;
        }

        const bit = octave_division - 1;

        return if (
            (self.counter >> bit) & 1 != 0
        )
            1.0
        else
            -1.0;
    }
};
```

This produces phase-related octave divisions from a master oscillator. Anti-aliasing must be added to the square-wave outputs.

## **22. Fully polyphonic note bank**

```zig
pub const NoteArticulation = struct {
    gate: bool = false,
    envelope: f64 = 0.0,

    attack: f64 = 0.01,
    release: f64 = 0.15,

    filter: SEMFilter = .{},

    pub fn process(
        self: *NoteArticulation,
        oscillator: f64,
        sample_rate: f64,
    ) f64 {
        const target: f64 =
            if (self.gate) 1.0 else 0.0;

        const time =
            if (self.gate)
                self.attack
            else
                self.release;

        self.envelope =
            target +
            (self.envelope - target) *
            @exp(
                -1.0 /
                (sample_rate * @max(time, 1e-6)),
            );

        const filtered =
            self.filter.process(oscillator).low;

        return filtered * self.envelope;
    }
};
```

For a 48-note, three-section instrument:

\\[ 48\times3=144 \\]

That gives us 144 independently articulated note-section paths.

This is entirely practical as a development target on modern processors, provided the oscillator bank, filters and envelopes are optimized appropriately.

## **23. PS-3300-inspired resonator network**

The resonator section should be separate from the individual note filters.

```plaintext
Polyphonic section A ──► Resonator bank A
Polyphonic section B ──► Resonator bank B
Polyphonic section C ──► Resonator bank C
                              │
                              ▼
                         Stereo mixer
```

Our previously developed modal resonator and fixed filter-bank primitives can power these sections.

The historical center frequencies, bandwidths and modulation topology should be researched before assigning an authentic PS-3300 profile.

# **Part VIII — Elka Synthex and Italian polysynths**

## **24. Digitally controlled analog oscillators**

The Italian polysynths deserve a dedicated collection.

| Instrument         | Research focus                                                 |
| ------------------ | -------------------------------------------------------------- |
| Elka Synthex       | DCOs, ring modulation and multimode filtering                  |
| Siel Opera 6       | Analog polyphonic voice circuits                               |
| Siel DK600         | Digitally controlled analog synthesis                          |
| Crumar Bit One     | DCO architecture and analog voice filtering                    |
| Crumar Bit 99      | Programmable polyphonic synthesis                              |
| Crumar Trilogy     | Multiple synthesis sections                                    |
| Crumar Stratus     | String and synthesizer architecture                            |
| Crumar Spirit      | Unconventional monophonic modulation as a polyphonic extension |
| Jen SX-series      | Early Italian oscillator and filter research                   |
| Farfisa Soundmaker | Hybrid polyphonic synthesis sections                           |

## **25. Clock-controlled DCO model**

A simplified timer-controlled oscillator:

\\[ N=\operatorname{round} \left(\frac{f\_{\mathrm{clock}}}{f_0}\right) \\]

\\[ f\_{\mathrm{actual}}= \frac{f\_{\mathrm{clock}}}{N} \\]

```zig
pub const DigitalTimer = struct {
    clock_hz: f64 = 8_000_000.0,

    pub fn frequency(
        self: DigitalTimer,
        requested_hz: f64,
    ) f64 {
        const target = @max(
            requested_hz, 0.01,
        );

        const divisor = @max(
            1.0,
            @round(self.clock_hz / target),
        );

        return self.clock_hz / divisor;
    }
};
```

The clock frequency is illustrative. Different DCO designs use different counter arrangements, clock division and analog waveform generation circuits.

## **26. DCO capacitor amplitude compensation**

For a current-charged ramp:

\\[ \Delta V=\frac{I}{Cf} \\]

If the current remains constant, ramp amplitude changes with frequency.

To maintain constant amplitude:

\\[ I=Cf\Delta V \\]

```zig
pub fn compensatedRampCurrent(
    frequency: f64,
    capacitance: f64,
    voltage_span: f64,
) f64 {
    return frequency *
        capacitance *
        voltage_span;
}
```

This is one of the underlying principles we should investigate in vintage DCO designs: digital timing does not necessarily imply digital waveform generation.

# **Part IX — Rhodes Chroma and reconfigurable voice cards**

## **27. Programmable analog signal topology**

The Rhodes Chroma is a particularly interesting historical reference for Studio Lab because its paired synthesis channels can be configured in different relationships.

We should develop a universal dual-channel voice with programmable routing.

| Configuration    | Signal path                                      |
| ---------------- | ------------------------------------------------ |
| Parallel         | Oscillator A → Filter A; Oscillator B → Filter B |
| Series           | Oscillator mixer → Filter A → Filter B           |
| Cross modulation | Oscillator A modulates Oscillator B              |
| Ring modulation  | Oscillator A × Oscillator B                      |
| Dual resonance   | Independent filters with mixed outputs           |
| Split            | Separate oscillator frequency ranges             |
| Stereo           | Independent left and right processing            |
| Feedback         | Explicit delayed feedback between channels       |

```zig
pub const VoiceRouting = enum {
    parallel,
    series,
    ring_modulation,
    stereo,
};

pub const ReconfigurableVoice = struct {
    filter_a: SEMFilter = .{},
    filter_b: SEMFilter = .{},

    routing: VoiceRouting = .parallel,

    pub fn process(
        self: *ReconfigurableVoice,
        a: f64,
        b: f64,
    ) [2]f64 {
        return switch (self.routing) {
            .parallel => blk: {
                const x = self.filter_a.process(a).low;
                const y = self.filter_b.process(b).low;

                const mixed = 0.5 * (x + y);

                break :blk .{ mixed, mixed };
            },

            .series => blk: {
                const x = self.filter_a.process(
                    0.5 * (a + b),
                ).low;

                const y = self.filter_b.process(x).low;

                break :blk .{ y, y };
            },

            .ring_modulation => blk: {
                const x = self.filter_a.process(a * b).low;

                const y = self.filter_b.process(x).low;

                break :blk .{ y, y };
            },

            .stereo => .{
                self.filter_a.process(a).low,
                self.filter_b.process(b).low,
            },
        };
    }
};
```

This is an original programmable topology rather than a reproduction of the Chroma's complete historical configuration set.

In production, changing routing should occur through graph compilation and state-aware transitions rather than abruptly switching active signal paths.

# **Part X — Forgotten digital additive polysynths**

## **28. Crumar GDS, Synergy and Con Brio**

[Crumar GDS](https://images.openai.com/static-rsc-4/wzozb99aL08CNGfsF9hKmKTLlDRfctDDXFxYaDlYQGgu81dptmb0cDU4KS15TtvXtv1Wa-wvkhPaHUJT3TlMecsuxLTBSkJdGfRm0LUwq9fEyesq3fX3kYP4rsiXQPhCcxRVHUyMVLmmhq_UdrfGbA27FGFkIAuPdVRolHtAKns?purpose=inline)

**Crumar GDS**

[MATRIXSYNTH: Digital Keyboards Synergy Vintage Polyphonic Synthesizer](https://images.openai.com/static-rsc-4/Ehvq4-eKUYBABfpn_FSlOwkdh1LNIb0hh1W-Qz7EKpEabA19RiyK7cQnEdIpMKvERnOc6WUb1Et3JQmN6-oZZwvUYpONtxwDhZrDmiW1kIv5Yd7rxAGLVpul3H754iHYw3wUMPvUnIHWExz5MsVInXiChW1W-aTaxh5eM1fkSCA?purpose=inline)

**Synergy**

[1970 – 1980 – 120 Years of Electronic Music](https://images.openai.com/static-rsc-4/_lazvjK19u6n0AFPNwJvgvXSRi3jWmMCXHxp_KoQ6cTWNySQvYzN6YqxoY-r8gLD78dM36b2BdyjK4fkNC1lqQrFEXH3GqyeBxmeUjJ-xn2ABAc6SXKTg27aY-RckqTi3WtGFxSBjFW2zclqKI7GWzEY1bwondk8SL3sC_EgTiI?purpose=inline)

**Con Brio ADS**

These instruments point toward an alternative polyphonic architecture: instead of allocating a fixed number of identical analog voice cards, allocate a pool of digital oscillators to notes and timbres.

A single note might use 8, 16, 32 or 64 oscillators, depending on its harmonic complexity.

\\[ y_v(t)= \sum\_{h=1}^{H_v} A\_{v,h}(t) \sin(2\pi f\_{v,h}t+\phi\_{v,h}) \\]

Every partial can have its own envelope.

## **29. Native harmonic envelope voice**

```zig
const std = @import("std");

pub const Partial = struct {
    phase: f64 = 0.0,

    ratio: f64 = 1.0,

    amplitude: f64 = 0.0,
    target: f64 = 0.0,

    attack: f64 = 0.01,
    release: f64 = 0.3,
};

pub fn AdditiveVoice(
    comptime Partials: usize,
) type {
    return struct {
        const Self = @This();

        partials: [Partials]Partial =
            [_]Partial{.{}} ** Partials,

        frequency: f64 = 110.0,

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) f64 {
            var output: f64 = 0.0;

            for (&self.partials) |*p| {
                const time =
                    if (p.target > p.amplitude)
                        p.attack
                    else
                        p.release;

                p.amplitude =
                    p.target +
                    (p.amplitude - p.target) *
                    @exp(
                        -1.0 /
                        (sample_rate *
                            @max(time, 1e-6)),
                    );

                const f =
                    self.frequency * p.ratio;

                if (@abs(f) < sample_rate * 0.45) {
                    output += p.amplitude *
                        @sin(
                            2.0 * std.math.pi *
                            p.phase,
                        );
                }

                p.phase += f / sample_rate;
                p.phase -= @floor(p.phase);
            }

            return output;
        }
    };
}
```

Configure the harmonic ratios and amplitude targets before use. The default partials are intentionally silent.

## **30. Kawai K5000-inspired harmonic modulation**

The K5000 is particularly valuable as a reference for independently evolving harmonic amplitudes and formant shaping.

Instead of controlling only oscillator pitch and filter cutoff, expose the entire harmonic structure as a programmable modulation destination.

```zig
pub fn harmonicEnvelope(
    harmonic: usize,
    time: f64,
    fundamental_decay: f64,
    spectral_decay: f64,
    rolloff: f64,
) f64 {
    const h = @as(
        f64,
        @floatFromInt(@max(harmonic, 1)),
    );

    const tau =
        @max(fundamental_decay, 1e-6) /
        @exp(
            @max(spectral_decay, 0.0) *
            @log(h),
        );

    const initial =
        @exp(-rolloff * @log(h));

    return initial * @exp(-time / tau);
}
```

Higher harmonics can decay faster than the fundamental, naturally creating evolving brightness without using a conventional low-pass filter.

Illustrative harmonic decay surface: each partial has its own time-dependent amplitude.

### **Additive synthesis expansion**

| Module               | Capability                                    |
| -------------------- | --------------------------------------------- |
| Harmonic Envelope    | Independent amplitude trajectory per harmonic |
| Harmonic Pitch       | Independent partial frequency                 |
| Harmonic Formant     | Fixed-frequency spectral shaping              |
| Harmonic Morph       | Interpolate two spectra                       |
| Harmonic Freeze      | Preserve a spectral state                     |
| Harmonic Sequencer   | Animate partial populations                   |
| Harmonic FM          | Modulate selected partials                    |
| Harmonic Stereo      | Pan individual partials                       |
| Harmonic Resynthesis | Reconstruct analyzed audio                    |
| Harmonic Genetics    | Generate and evolve spectra                   |

# **Part XI — Ensoniq and transwave synthesis**

## **31. Evolving digital waveform memory**

The Ensoniq VFX and Fizmo are especially interesting because transwave-style synthesis uses evolving digital waveform material rather than simply crossfading between a few conventional oscillator shapes.

Our implementation should support continuous frame scanning, discontinuous frame selection, cyclic motion, independent playback direction and modulation of the scan trajectory.

```zig
pub const TranswaveScan = struct {
    position: f64 = 0.0,

    speed: f64 = 0.1,

    direction: f64 = 1.0,

    mode: enum {
        loop,
        ping_pong,
        one_shot,
    } = .loop,

    pub fn process(
        self: *TranswaveScan,
        sample_rate: f64,
    ) f64 {
        self.position +=
            self.speed *
            self.direction /
            sample_rate;

        switch (self.mode) {
            .loop => {
                self.position -=
                    @floor(self.position);
            },

            .ping_pong => {
                if (self.position > 1.0) {
                    self.position =
                        2.0 - self.position;

                    self.direction = -1.0;
                } else if (self.position < 0.0) {
                    self.position = -self.position;
                    self.direction = 1.0;
                }
            },

            .one_shot => {
                self.position = @max(
                    0.0,
                    @min(1.0, self.position),
                );
            },
        }

        return self.position;
    }
};
```

This scanner assumes the per-sample movement is no greater than one complete table traversal. Larger movements need a general reflected-phase mapping.

Connect it to the band-limited wavetable reader developed in MEGA Wave.

## **32. ESQ-1 and SQ-80 voice architecture**

| Component            | Development target                         |
| -------------------- | ------------------------------------------ |
| Oscillators          | Three independent digital waveform sources |
| Oscillator envelopes | Independent source amplitude               |
| Modulation           | Oscillator synchronization and modulation  |
| Filter               | Curtis-style analog low-pass               |
| Envelopes            | Multistage programmable envelopes          |
| LFOs                 | Multiple independent modulation sources    |
| Performance          | Velocity and expressive modulation         |

This architecture is excellent for industrial, electro, early digital bass and atmospheric pads.

# **Part XII — Binaural polyphonic synthesis**

## **33. Beyond ordinary stereo panning**

Inspired by modern UDO instruments, we should develop a true dual-path voice architecture.

A conventional stereo synthesizer often generates a mono voice and pans it.

A binaural-style synthesizer can instead maintain two related but independently evolving synthesis paths.

\\[ y_L=F_L(O_L(t)) \\]

\\[ y_R=F_R(O_R(t)) \\]

Each side can have different oscillator phases, tuning, filter cutoff, envelope timing and modulation.

## **34. Stereo differential calibration**

```zig
pub const BinauralParameters = struct {
    frequency_left: f64,
    frequency_right: f64,

    cutoff_left: f64,
    cutoff_right: f64,
};

pub fn binauralParameters(
    frequency: f64,
    cutoff: f64,
    detune_cents: f64,
    filter_spread_octaves: f64,
) BinauralParameters {
    const pitch_ratio =
        @exp2(detune_cents / 2400.0);

    const filter_ratio =
        @exp2(filter_spread_octaves * 0.5);

    return .{
        .frequency_left =
            frequency / pitch_ratio,

        .frequency_right =
            frequency * pitch_ratio,

        .cutoff_left =
            cutoff / filter_ratio,

        .cutoff_right =
            cutoff * filter_ratio,
    };
}
```

This creates symmetric differences around the nominal frequency and cutoff.

Independent left/right synthesis is not the same as HRTF-based binaural spatialization. We can optionally add the MEGA Space HRTF engine after voice synthesis.

# **Part XIII — Analog voice card calibration**

## **35. What makes vintage polyphony sound alive**

One of the biggest mistakes in virtual analog polyphonic synthesis is making every voice mathematically identical.

We need to distinguish three kinds of variation.

| Variation               | Behavior                                         |
| ----------------------- | ------------------------------------------------ |
| Manufacturing tolerance | Fixed difference between voice cards             |
| Thermal drift           | Slowly changing component behavior               |
| Note variation          | Changes associated with individual note triggers |

A virtual eight-voice instrument should retain its eight individual calibration profiles.

```zig
pub const VoiceCalibration = struct {
    osc1_cents: f64 = 0.0,
    osc2_cents: f64 = 0.0,
    osc3_cents: f64 = 0.0,

    filter_cutoff_octaves: f64 = 0.0,
    resonance_error: f64 = 0.0,

    envelope_time_ratio: f64 = 1.0,

    pulse_width_offset: f64 = 0.0,

    vca_gain_db: f64 = 0.0,

    pan_offset: f64 = 0.0,

    temperature_kelvin: f64 = 298.15,
};
```

## **36. Vintage voice calibration generator**

Reuse the deterministic Gaussian random generator from MEGA Modular.

```zig
pub fn generateCalibration(
    rng: *Random,
    vintage: f64,
) VoiceCalibration {
    const amount = @max(
        0.0,
        @min(1.0, vintage),
    );

    return .{
        .osc1_cents =
            rng.gaussian() * 3.0 * amount,

        .osc2_cents =
            rng.gaussian() * 3.0 * amount,

        .osc3_cents =
            rng.gaussian() * 3.0 * amount,

        .filter_cutoff_octaves =
            rng.gaussian() * 0.08 * amount,

        .resonance_error =
            rng.gaussian() * 0.03 * amount,

        .envelope_time_ratio =
            @exp(rng.gaussian() * 0.08 * amount),

        .pulse_width_offset =
            rng.gaussian() * 0.01 * amount,

        .vca_gain_db =
            rng.gaussian() * 0.5 * amount,

        .pan_offset =
            rng.gaussian() * 0.1 * amount,
    };
}
```

The deviations are illustrative engineering choices, not measurements from vintage instruments.

Production profiles should use bounded distributions fitted to measured voice-card behavior.

## **37. Virtual calibration laboratory**

### **MEGA Poly — virtual voice calibration**

4 voices6 voices8 voices12 voices16 voices

Vintage variation

60%

Stereo spread

40%

| Voice | Pitch    | Cutoff     | Envelope |
| ----- | -------- | ---------- | -------- |
| 1     | 1.20 ct  | -0.075 oct | 0.938×   |
| 2     | -2.20 ct | 0.035 oct  | 1.064×   |
| 3     | 2.83 ct  | 0.017 oct  | 0.996×   |
| 4     | -2.99 ct | -0.063 oct | 0.941×   |
| 5     | 2.65 ct  | 0.088 oct  | 1.065×   |
| 6     | -1.87 ct | -0.083 oct | 0.992×   |
| 7     | 0.77 ct  | 0.050 oct  | 0.943×   |
| 8     | 0.45 ct  | -0.000 oct | 1.067×   |

Export illustrative voice calibrationDeterministic example calibration values, not measurements or output from the Gaussian Zig implementation.

# **Part XIV — Professional voice allocation**

## **38. Voice allocation modes**

Different polysynths behave differently when the number of held notes exceeds the available voice count.

| Mode               | Behavior                                       |
| ------------------ | ---------------------------------------------- |
| Round robin        | Cycle through physical voice cards             |
| Oldest note        | Steal the oldest active note                   |
| Quietest           | Steal the voice with the lowest envelope level |
| Released first     | Prioritize voices already in release           |
| Repeated note      | Reuse a matching note's voice                  |
| Lowest priority    | Preserve higher notes                          |
| Highest priority   | Preserve lower notes                           |
| Last-note priority | Prioritize recent performance                  |
| Fixed voice        | Assign notes to predetermined cards            |
| Random             | Randomize card selection                       |
| Chord              | Allocate multiple voices per key               |
| Unison             | Stack available voices                         |
| Fully polyphonic   | Dedicated voice for each key                   |

## **39. Native voice allocator**

```zig
pub const VoiceStatus = enum {
    free,
    held,
    sustained,
    releasing,
};

pub const VoiceSlot = struct {
    status: VoiceStatus = .free,

    note_id: u64 = 0,
    note: u8 = 0,

    age: u64 = 0,

    envelope_level: f32 = 0.0,
};

pub fn VoiceAllocator(
    comptime Count: usize,
) type {
    if (Count == 0)
        @compileError("Voice count must be positive");

    return struct {
        const Self = @This();

        voices: [Count]VoiceSlot =
            [_]VoiceSlot{.{}} ** Count,

        serial: u64 = 0,

        pub fn choose(
            self: *const Self,
        ) usize {
            for (self.voices, 0..) |v, i| {
                if (v.status == .free)
                    return i;
            }

            var released: ?usize = null;

            for (self.voices, 0..) |v, i| {
                if (v.status != .releasing)
                    continue;

                if (released) |r| {
                    if (v.envelope_level <
                        self.voices[r].envelope_level)
                    {
                        released = i;
                    }
                } else {
                    released = i;
                }
            }

            if (released) |r|
                return r;

            var oldest: usize = 0;

            for (self.voices, 0..) |v, i| {
                if (v.age < self.voices[oldest].age)
                    oldest = i;
            }

            return oldest;
        }

        pub fn noteOn(
            self: *Self,
            note_id: u64,
            note: u8,
        ) usize {
            const i = self.choose();

            self.serial +%= 1;

            self.voices[i] = .{
                .status = .held,
                .note_id = note_id,
                .note = note,
                .age = self.serial,
            };

            return i;
        }

        pub fn noteOff(
            self: *Self,
            note_id: u64,
            sustain: bool,
        ) void {
            for (&self.voices) |*v| {
                if (v.note_id == note_id and
                    v.status == .held)
                {
                    v.status =
                        if (sustain)
                            .sustained
                        else
                            .releasing;
                }
            }
        }

        pub fn releaseSustain(
            self: *Self,
        ) void {
            for (&self.voices) |*v| {
                if (v.status == .sustained)
                    v.status = .releasing;
            }
        }
    };
}
```

This establishes allocation metadata. The actual DSP voice manager must additionally detect completed releases, mark voices free, trigger envelopes and handle click-free voice stealing.

Unique note IDs are important when multiple notes of the same MIDI pitch overlap.

## **40. Click-free voice stealing**

When stealing an active voice, immediately resetting its oscillator and filter states can produce an audible discontinuity.

A short transition can be represented as:

\\[ y[n]=(1-m[n])y\_{\mathrm{old}}[n]+m[n]y\_{\mathrm{new}}[n] \\]

The best initial implementation is a small preallocated pool of retiring voices, each receiving a short fade while the replacement voice begins.

At 48 kHz, a 2 ms transition lasts 96 samples.

# **Part XV — Vintage envelopes and keyboard behavior**

## **41. Exponential analog envelope model**

Instead of using arbitrary linear ADSR segments, we should model capacitor charging toward a target voltage.

\\[ V[n+1]=V_T+ (V[n]-V_T)e^{-1/(f_s\tau)} \\]

```zig
pub const AnalogEnvelope = struct {
    value: f64 = 0.0,

    attack: f64 = 0.01,
    decay: f64 = 0.2,
    sustain: f64 = 0.7,
    release: f64 = 0.3,

    stage: enum {
        idle,
        attack,
        decay,
        sustain,
        release,
    } = .idle,

    pub fn trigger(
        self: *AnalogEnvelope,
        reset: bool,
    ) void {
        if (reset)
            self.value = 0.0;

        self.stage = .attack;
    }

    pub fn noteOff(
        self: *AnalogEnvelope,
    ) void {
        self.stage = .release;
    }

    pub fn process(
        self: *AnalogEnvelope,
        sample_rate: f64,
    ) f64 {
        switch (self.stage) {
            .idle => return 0.0,

            .attack => {
                const target = 1.5;

                const tau =
                    @max(self.attack, 1e-6) /
                    @log(3.0);

                self.value =
                    target +
                    (self.value - target) *
                    @exp(-1.0 / (sample_rate * tau));

                if (self.value >= 1.0) {
                    self.value = 1.0;
                    self.stage = .decay;
                }
            },

            .decay => {
                const target = self.sustain;

                const tau =
                    @max(self.decay, 1e-6) /
                    @log(1000.0);

                self.value =
                    target +
                    (self.value - target) *
                    @exp(-1.0 / (sample_rate * tau));

                if (@abs(self.value - target) < 0.001) {
                    self.value = target;
                    self.stage = .sustain;
                }
            },

            .sustain => {
                self.value = self.sustain;
            },

            .release => {
                const tau =
                    @max(self.release, 1e-6) /
                    @log(1000.0);

                self.value *=
                    @exp(-1.0 / (sample_rate * tau));

                if (self.value < 0.0001) {
                    self.value = 0.0;
                    self.stage = .idle;
                }
            },
        }

        return self.value;
    }
};
```

Attack time is calibrated for charging from zero to the attack threshold. Decay and release parameters use exponential time conventions; actual stage completion depends on starting level and termination threshold.

## **42. Envelope family research**

| Historical family         | Modeling focus                             |
| ------------------------- | ------------------------------------------ |
| CEM3310                   | Voltage-controlled ADSR                    |
| SSM2050                   | Vintage envelope generation                |
| Roland discrete envelopes | RC and switching behavior                  |
| Yamaha CS envelopes       | Initial level and attack level             |
| Oberheim SEM              | Independent analog envelopes               |
| Buchla 281                | Function generators and cycling            |
| Serge DUSG                | Current-controlled rise and fall           |
| Ensoniq                   | Programmable multistage envelopes          |
| Kawai K5000               | Per-harmonic envelopes                     |
| Casio CZ                  | Independent multistage synthesis envelopes |

# **Part XVI — Polyphonic patch morphing**

## **43. Arturia PolyBrute-inspired continuous morphing**

A professional polysynth should allow continuous transitions between two complete patches.

However, different parameters require different interpolation rules.

| Parameter           | Interpolation                     |
| ------------------- | --------------------------------- |
| Oscillator level    | Linear or energy-aware            |
| Cutoff frequency    | Logarithmic                       |
| Envelope duration   | Logarithmic                       |
| Pitch               | Semitone or octave domain         |
| Pan                 | Constant-power angle              |
| Resonance           | Stable bounded parameter mapping  |
| Oscillator waveform | Wavetable or signal morph         |
| Filter topology     | Parallel processing and crossfade |
| Voice count         | Discrete transition               |
| Modulation routing  | Graph union or dual graph         |

### **Native logarithmic morph**

\\[ p(m)=p_A^{1-m}p_B^m \\]

```zig
pub fn logarithmicMorph(
    a: f64,
    b: f64,
    amount: f64,
) f64 {
    const t = @max(
        0.0,
        @min(1.0, amount),
    );

    const x = @max(a, 1e-9);
    const y = @max(b, 1e-9);

    return @exp(
        @log(x) * (1.0 - t) +
        @log(y) * t,
    );
}
```

## **44. Polyphonic patch morph laboratory**

Patch A

**Detroit Brass**

Bright, short analog articulation

Patch B

**Cosmic Strings**

Dark, evolving ensemble

A: 65%B: 35%

Filter cutoff

3122 Hz

Attack

0.039 s

Release

0.41 s

Resonance

0.41

Chorus

31%

Export morphed parameters

Our Studio Lab architecture should eventually support morphing between entire voice graphs, not just parameter values.

# **Part XVII — Native vintage component encyclopedia**

## **45. Oscillator and filter chip research**

| Component | Synthesis function                           |
| --------- | -------------------------------------------- |
| CEM3340   | Voltage-controlled oscillator                |
| CEM3345   | Voltage-controlled oscillator variant        |
| SSM2030   | Vintage VCO                                  |
| CEM3374   | Dual oscillator architecture                 |
| SSM2040   | Four-pole analog filtering                   |
| SSM2044   | Four-pole low-pass filtering                 |
| CEM3320   | Configurable analog filtering                |
| CEM3372   | Signal processing and filter/VCA integration |
| CEM3379   | Integrated signal processor                  |
| CEM3394   | Integrated synthesizer voice                 |
| CEM3396   | Integrated waveform and signal processing    |
| IR3109    | Quad OTA filter architecture                 |
| IR3R05    | Integrated Roland filter/VCA research        |
| 80017A    | Roland hybrid filter/VCA module              |
| NJM2069   | Korg filter/VCA architecture                 |
| IG00156   | Yamaha filter research                       |
| CA3080    | Operational transconductance amplifier       |
| LM13600   | Dual OTA                                     |
| LM13700   | Dual OTA with linearizing diodes             |
| BA662     | Roland gain cell                             |
| BA6110    | OTA gain processing                          |
| SSM2020   | Voltage-controlled amplifier                 |
| SSM2164   | Quad exponential VCA                         |
| CEM3360   | Dual voltage-controlled amplifier            |
| CEM3330   | Dual VCA architecture                        |
| CEM3310   | ADSR envelope generation                     |
| SSM2050   | Envelope generation                          |
| MN3007    | BBD chorus                                   |
| MN3207    | Low-voltage BBD chorus                       |

This should become a shared semiconductor and integrated-circuit library, with original datasheets, application circuits, revision metadata and validated DSP implementations.

# **Part XVIII — The universal polysynth voice**

## **46. Studio Lab voice primitives**

| Primitive              | Function                               |
| ---------------------- | -------------------------------------- |
| `poly.allocate`        | Voice allocation                       |
| `poly.release`         | Note release management                |
| `poly.expression`      | Per-note expression                    |
| `poly.calibration`     | Persistent voice-card tolerances       |
| `poly.oscillator_bank` | Multiple oscillator instances          |
| `poly.divider_bank`    | Fully polyphonic divide-down synthesis |
| `poly.filter_bank`     | Independent voice filtering            |
| `poly.layer`           | Layered synthesis                      |
| `poly.unison`          | Multiple voices per note               |
| `poly.binaural`        | Independent stereo voice paths         |
| `poly.matrix`          | Per-voice modulation routing           |
| `poly.morph`           | Continuous patch morphing              |
| `poly.mix`             | Voice summing                          |
| `poly.retire`          | Click-free voice retirement            |
| `poly.card`            | User-defined synthesis voice           |

## **47. Generic polyphonic rendering**

```zig
pub fn PolySynth(
    comptime Voice: type,
    comptime Count: usize,
) type {
    return struct {
        const Self = @This();

        voices: [Count]Voice =
            [_]Voice{.{}} ** Count,

        allocator: VoiceAllocator(Count) = .{},

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) [2]f64 {
            var left: f64 = 0.0;
            var right: f64 = 0.0;

            for (
                &self.voices,
                &self.allocator.voices,
            ) |*voice, *slot| {
                if (slot.status == .free)
                    continue;

                const frame =
                    voice.process(sample_rate);

                left += frame[0];
                right += frame[1];

                slot.envelope_level =
                    voice.envelopeLevel();

                if (
                    slot.status == .releasing and
                    voice.isFinished()
                ) {
                    slot.status = .free;
                }
            }

            return .{ left, right };
        }
    };
}
```

The `Voice` type supplies its own oscillator, filter, envelope and modulation architecture.

This lets us use the same polyphonic container for an Oberheim-style voice, a physical modeling instrument or a 128-partial additive synthesizer.

# **Part XIX — Native Zig data-oriented optimization**

## **48. Structure-of-arrays voice processing**

For large voice counts, we should consider storing compatible oscillator and filter states in contiguous arrays.

```zig
pub fn OscillatorBank(
    comptime Voices: usize,
) type {
    return struct {
        const Self = @This();

        phases: [Voices]f64 =
            [_]f64{0.0} ** Voices,

        frequencies: [Voices]f64 =
            [_]f64{0.0} ** Voices,

        amplitudes: [Voices]f64 =
            [_]f64{0.0} ** Voices,

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) [Voices]f64 {
            var output: [Voices]f64 = undefined;

            for (0..Voices) |i| {
                output[i] =
                    self.amplitudes[i] *
                    @sin(
                        6.283185307179586 *
                        self.phases[i],
                    );

                self.phases[i] +=
                    self.frequencies[i] /
                    sample_rate;

                self.phases[i] -=
                    @floor(self.phases[i]);
            }

            return output;
        }
    };
}
```

The next optimization is SIMD processing across compatible voices.

```zig
pub fn advanceVoicePhases(
    comptime Lanes: usize,
    phases: @Vector(Lanes, f64),
    increments: @Vector(Lanes, f64),
) @Vector(Lanes, f64) {
    const p = phases + increments;

    return p - @floor(p);
}
```

We should group voices by processing topology and oversampling requirements.

A fully programmable synthesizer should not force every voice through its most expensive possible processing path.

## **49. Polyphonic processing budget**

### **Polyphonic DSP workload estimator**

Active notes

16

Oscillators per layer

3

Partials per oscillator

1

Oversampling

1×2×4×8×16×

Layers

1234

Sample rate

44.1k48k96k

Oscillator instances

# **96**

Partial updates/sec

# **18.43M**

Operation-count estimate only. Actual CPU usage depends on oscillator algorithms, SIMD efficiency, filters, nonlinear solvers and memory access.

### **Performance engineering targets**

| Technique                 | Application                            |
| ------------------------- | -------------------------------------- |
| SIMD across voices        | Oscillators, envelopes and filters     |
| SIMD across partials      | Additive synthesis                     |
| Shared immutable tables   | Wavetable oscillators                  |
| Dense active voice lists  | Skip silent voices                     |
| Adaptive quality          | Select appropriate oversampling        |
| Cached coefficients       | Avoid unnecessary filter recalculation |
| Control-rate modulation   | Reduce expensive parameter processing  |
| Sample-accurate events    | Correct note timing                    |
| Specialized voice kernels | Remove unused processing               |
| Shared global effects     | Avoid redundant reverbs and delays     |
| ARM64 NEON                | Groovebox and mobile deployment        |
| Background compilation    | Uninterrupted Studio Lab editing       |

# **Part XX — Factory polysynth sound library**

## **50. Detroit techno and electro collection**

| Preset              | Voice architecture                          |
| ------------------- | ------------------------------------------- |
| Motor City Brass    | Dual SEM oscillator and resonant filter     |
| Detroit 1984        | Jupiter-style analog voice                  |
| Warehouse Chords    | Three-VCO ladder-filter synthesis           |
| Underground Strings | Divide-down oscillators and BBD ensemble    |
| Cosmic CS           | Dual-layer expressive analog synthesis      |
| Electro Skyline     | Digital oscillator and analog filter        |
| Belleville Pad      | Differential voice calibration and chorus   |
| Matrix Dreams       | Multimode filter and extensive modulation   |
| Deep Detroit        | SSM-style filter and slow envelopes         |
| Motor City Digital  | Ensoniq-inspired hybrid oscillator          |
| Analog Orchestra    | Three fully polyphonic synthesis sections   |
| Industrial Brass    | Cross modulation and nonlinear filtering    |
| Detroit Vector      | Four-source vector morphing                 |
| Cosmic Harmonics    | Independent additive envelopes              |
| Warehouse Poly Acid | Polyphonic diode-ladder synthesis           |
| Night Drive         | Binaural analog-style voices                |
| Magnetic Strings    | DCO ensemble and tape processing            |
| Subterranean Chords | Three oscillators and ladder resonance      |
| Electronic Soul     | Expressive dual-layer synthesis             |
| Motor City 2099     | Transwave synthesis and spectral modulation |
| Forgotten Future    | Early digital oscillator-bank synthesis     |
| Italian Disco       | Synthex-inspired analog polyphony           |
| Analog Counterpoint | Independently programmed SEM voices         |
| Harmonic Detroit    | K5000-inspired additive synthesis           |
| Cosmic Dub          | Analog chords, tape echo and spring reverb  |

## **51. Proposed starting patch parameters**

| Parameter         | Detroit Brass | Warehouse Pad | Electro Bass |
| ----------------- | ------------- | ------------- | ------------ |
| Voices            | 8             | 12            | 4            |
| Oscillators       | 2             | 3             | 2            |
| Waveforms         | Saw/pulse     | Saw/triangle  | Pulse/saw    |
| Detune            | 5 cents       | 12 cents      | 2 cents      |
| Cutoff            | 2.8 kHz       | 1.4 kHz       | 850 Hz       |
| Attack            | 15 ms         | 800 ms        | 3 ms         |
| Decay             | 350 ms        | 1.8 s         | 180 ms       |
| Sustain           | 65%           | 85%           | 35%          |
| Release           | 250 ms        | 3 s           | 100 ms       |
| Vintage variation | 35%           | 60%           | 15%          |
| Chorus            | 10%           | 45%           | 0%           |
| Tape drive        | Low           | Moderate      | Moderate     |

These are original sound-design starting points rather than copied factory presets.

# **Part XXI — Native repository architecture**

```plaintext
packages/
├── dsp-polyphony/
│   ├── allocator.zig
│   ├── voice_pool.zig
│   ├── voice_retirement.zig
│   ├── expression.zig
│   ├── calibration.zig
│   ├── unison.zig
│   ├── layer.zig
│   ├── modulation.zig
│   └── polyphonic_mixer.zig
│
└── mega-poly/
    ├── src/
    │   ├── oberheim/
    │   │   ├── sem.zig
    │   │   ├── four_voice.zig
    │   │   ├── eight_voice.zig
    │   │   ├── obx.zig
    │   │   ├── obxa.zig
    │   │   ├── ob8.zig
    │   │   ├── xpander.zig
    │   │   └── matrix12.zig
    │   │
    │   ├── yamaha/
    │   │   ├── gx1.zig
    │   │   ├── cs80.zig
    │   │   ├── dual_filter.zig
    │   │   ├── expressive_layer.zig
    │   │   └── ribbon.zig
    │   │
    │   ├── moog/
    │   │   ├── memorymoog.zig
    │   │   ├── polymoog.zig
    │   │   ├── ladder.zig
    │   │   └── triple_vco.zig
    │   │
    │   ├── roland/
    │   │   ├── jupiter4.zig
    │   │   ├── jupiter6.zig
    │   │   ├── jupiter8.zig
    │   │   ├── juno.zig
    │   │   ├── jx.zig
    │   │   └── mks.zig
    │   │
    │   ├── korg/
    │   │   ├── ps3100.zig
    │   │   ├── ps3200.zig
    │   │   ├── ps3300.zig
    │   │   ├── polysix.zig
    │   │   ├── trident.zig
    │   │   ├── dw8000.zig
    │   │   └── divider_bank.zig
    │   │
    │   ├── sequential/
    │   │   ├── prophet5.zig
    │   │   ├── prophet10.zig
    │   │   ├── prophet600.zig
    │   │   ├── prophet_t8.zig
    │   │   └── prophet_vs.zig
    │   │
    │   ├── italian/
    │   │   ├── synthex.zig
    │   │   ├── bit_one.zig
    │   │   ├── opera6.zig
    │   │   └── performer.zig
    │   │
    │   ├── chroma/
    │   │   ├── voice_routing.zig
    │   │   ├── chroma.zig
    │   │   └── polaris.zig
    │   │
    │   ├── digital/
    │   │   ├── synergy.zig
    │   │   ├── con_brio.zig
    │   │   ├── kawai_k5.zig
    │   │   ├── kawai_k5000.zig
    │   │   ├── ppg_wave.zig
    │   │   ├── esq1.zig
    │   │   ├── transwave.zig
    │   │   └── harmonic_bank.zig
    │   │
    │   ├── modern/
    │   │   ├── binaural.zig
    │   │   ├── patch_morph.zig
    │   │   ├── hybrid_voice.zig
    │   │   └── expressive_voice.zig
    │   │
    │   └── integration/
    │       ├── studio_lab.zig
    │       ├── primitive_registry.zig
    │       ├── native_daw.zig
    │       └── clap.zig
    │
    ├── schematics/
    ├── hardware_profiles/
    ├── measurements/
    ├── factory_patches/
    ├── tests/
    └── benchmarks/
```

The manufacturer-specific files should primarily assemble shared primitives and provide historically documented calibration profiles. Avoid duplicating oscillator and filter implementations across instruments.

# **Part XXII — Research archive**

## **52. Engineering resources**

| Resource                                                                                              | Research application                                |
| ----------------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| [Synthfool](https://www.synthfool.com/?utm_source=chatgpt.com)                                        | Vintage synthesizer service documentation           |
| [120 Years of Electronic Music](https://120years.net/?utm_source=chatgpt.com)                         | Rare historical instruments                         |
| [Vintage Synth Explorer](https://www.vintagesynth.com/?utm_source=chatgpt.com)                        | Instrument architecture overview                    |
| [World Radio History](https://www.worldradiohistory.com/?utm_source=chatgpt.com)                      | Historical electronics publications                 |
| [Google Patents](https://patents.google.com/?utm_source=chatgpt.com)                                  | Original synthesis and circuit patents              |
| [Internet Archive](https://archive.org/?utm_source=chatgpt.com)                                       | Historical manuals and catalogs                     |
| [Electric Druid](https://electricdruid.net/?utm_source=chatgpt.com)                                   | Synthesizer chips, oscillators and circuit analysis |
| [Open Music Labs](https://www.openmusiclabs.com/?utm_source=chatgpt.com)                              | Analog and digital synthesizer research             |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                   | Virtual analog modeling research                    |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com) | Filters, oscillators and physical models            |
| [Spectral Audio Signal Processing](https://www.dsprelated.com/freebooks/sasp/?utm_source=chatgpt.com) | Additive and spectral synthesis                     |
| [ngspice](https://ngspice.sourceforge.io/?utm_source=chatgpt.com)                                     | Circuit simulation                                  |
| [Surge XT](https://github.com/surge-synthesizer/surge?utm_source=chatgpt.com)                         | Polyphonic hybrid synthesis architecture            |
| [CLAP](https://github.com/free-audio/clap?utm_source=chatgpt.com)                                     | Native plugin interoperability                      |

These are research starting points. Their current availability, individual historical documents and licensing conditions have not been freshly verified for this run.

# **Part XXIII — Professional validation**

## **53. Native Zig tests**

```zig
const std = @import("std");

test "binaural detuning preserves geometric center" {
    const p = binauralParameters(
        440.0,
        1000.0,
        20.0,
        0.5,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 440.0),
        @sqrt(
            p.frequency_left *
            p.frequency_right,
        ),
        1e-9,
    );
}

test "voice allocator selects free voice" {
    var allocator = VoiceAllocator(4){};

    const a = allocator.noteOn(1, 60);
    const b = allocator.noteOn(2, 64);

    try std.testing.expect(a != b);
}

test "logarithmic frequency morph" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 200.0),
        logarithmicMorph(
            100.0, 400.0, 0.5,
        ),
        1e-9,
    );
}

test "DCO timer frequency" {
    const timer = DigitalTimer{
        .clock_hz = 8_000_000.0,
    };

    try std.testing.expectApproxEqAbs(
        @as(f64, 1000.0),
        timer.frequency(1000.0),
        1e-9,
    );
}
```

## **54. Master validation requirements**

| Test                  | Acceptance requirement                          |
| --------------------- | ----------------------------------------------- |
| Voice allocation      | Correct priority and note identity              |
| Repeated notes        | Independent overlapping note handling           |
| Sustain pedal         | Correct deferred note releases                  |
| Voice stealing        | Controlled transition without unintended clicks |
| Oscillator tuning     | Correct pitch and detuning                      |
| Voice calibration     | Persistent reproducible differences             |
| Thermal drift         | Bounded temperature-dependent variation         |
| Filter response       | Match reference transfer functions              |
| Filter saturation     | Compare nonlinear harmonic spectra              |
| Envelope timing       | Match defined time conventions                  |
| Polyphonic expression | Independent note modulation                     |
| Layering              | Correct independent synthesis paths             |
| Divide-down           | Correct octave relationships                    |
| Additive synthesis    | Correct partial frequencies and amplitudes      |
| Transwave scanning    | Continuous frame traversal                      |
| Patch morphing        | Correct endpoints and stable transitions        |
| Stereo synthesis      | Correct channel independence                    |
| Aliasing              | Quantified unwanted spectral energy             |
| Real-time safety      | Zero callback allocations                       |
| CPU performance       | Meet audio deadlines                            |
| Project restoration   | Reproduce saved instrument state                |

# **Part XXIV — Development roadmap**

## **55. Recommended first twelve polysynths**

| Priority | Native instrument | Why build it                                 |
| -------- | ----------------- | -------------------------------------------- |
| 1        | POLY SEM          | Establish independent analog voice cards     |
| 2        | POLY MATRIX       | Universal modulation and filter mixing       |
| 3        | POLY GX           | Expressive dual-layer synthesis              |
| 4        | POLY MEMORY       | Three-oscillator nonlinear ladder voices     |
| 5        | POLY JUPITER      | Classic Roland analog polyphony              |
| 6        | POLY SPECTRUM     | Fully polyphonic divide-down architecture    |
| 7        | POLY SYNTHEX      | DCO and multimode filter architecture        |
| 8        | POLY CHROMA       | Reconfigurable voice routing                 |
| 9        | POLY HARMONIC     | Large additive oscillator banks              |
| 10       | POLY TRANSWAVE    | Evolving digital hybrid synthesis            |
| 11       | POLY BINAURAL     | Independent stereo synthesis                 |
| 12       | POLY UNIVERSAL    | All architectures exposed through Studio Lab |

## **56. First engineering milestone**

### **MEGA Poly v0.1**

0/15

Persistent voice-card calibration

Sample-accurate note allocator

Independent oscillator banks

SEM multimode filter

Four-pole nonlinear ladder

Analog ADSR envelopes

Per-note modulation matrix

Click-free voice retirement

Dual-layer voice container

Stereo differential synthesis

Fully polyphonic divider bank

Additive partial bank

Studio Lab voice-card editor

CLAP instrument wrapper

Spectral and real-time validation

Copy development backlog

# **Part XXV — Where the real innovation begins**

Once we have these voice architectures, we can start building polysynths that never existed as physical hardware.

| Original instrument             | Architecture                                         |
| ------------------------------- | ---------------------------------------------------- |
| **Buchla Polyphonic Orchestra** | Complex oscillators and optical gates per voice      |
| **Serge PolyMath**              | Independent nonlinear function networks              |
| **Jupiter Matrix**              | Roland oscillators with Xpander-style modulation     |
| **Memory Wave**                 | Wavetable oscillators and nonlinear ladder filters   |
| **CS-80 Spectral**              | Expressive dual-layer additive synthesis             |
| **Poly Trautonium**             | Subharmonic divider banks per note                   |
| **Optical Prophet**             | SSM-style oscillators and optical articulation       |
| **PS-6600**                     | Six fully polyphonic synthesis sections              |
| **Poly Terrain**                | Independent mathematical surface oscillators         |
| **Poly Photonics**              | Per-note optical spectral synthesis                  |
| **Poly Reactor**                | Coupled nonlinear oscillators and resonators         |
| **Poly Physical**               | Acoustic materials and physical voice cards          |
| **Poly Genesis**                | Procedurally generated synthesis architectures       |
| **Poly Circuit**                | User-designed electrical voice cards                 |
| **Poly Infinite**               | Polyphonic granular, spectral and feedback synthesis |

The flagship **MEGA Poly Universal** could allow every voice card to have a different synthesis architecture.

Voice one could be an Oberheim SEM. Voice two could be a Buchla complex oscillator. Voice three could be a Kawai additive bank. Voice four could be a Moog ladder synthesizer.

The allocator would distribute notes across these cards according to musical rules, creating an entirely new category of heterogeneous polyphonic synthesis.

That is something I would particularly like to develop for our native DAW.

**Implementation status:** The code snippets are uncompiled Zig reference prototypes. They establish concrete foundations for voice allocation, calibration, filtering, additive synthesis, layered voices and expressive polyphony. They do not yet constitute complete hardware emulations. Original schematics, component values, anti-aliasing, solver stability, voice lifecycle integration and performance benchmarks remain necessary.

# **Recommended next deep-dive — Forgotten string machines and electronic orchestras**

There is another category of vintage polyphonic instruments that deserves its own collection, especially for Detroit techno, electro, disco and atmospheric music.

| Instrument                 | Technology                           |
| -------------------------- | ------------------------------------ |
| ARP Solina String Ensemble | Triple-modulated ensemble            |
| Eminent 310 Unique         | Early electronic string architecture |
| Roland RS-101              | Divide-down string synthesis         |
| Roland RS-202              | Analog ensemble processing           |
| Roland RS-505 Paraphonic   | Strings, bass and synthesizer layers |
| Roland VP-330              | Vocoder and electronic human voices  |
| Korg Lambda ES-50          | Multisection ensemble synthesis      |
| Korg Delta DL-50           | String and synthesizer hybrid        |
| Korg Sigma KP-30           | Expressive preset synthesis          |
| Yamaha SS-30               | Vintage string synthesis             |
| Yamaha SK-50D              | Multisection electronic orchestra    |
| Crumar Multiman            | Electronic orchestral synthesis      |
| Crumar Performer           | Strings and brass                    |
| Logan String Melody II     | Polyphonic string articulation       |
| Elka Rhapsody 490/610      | Vintage ensemble synthesis           |
| Farfisa Polychrome         | Electronic orchestral textures       |
| Hohner String Performer    | String and ensemble processing       |
| Freeman String Symphonizer | Early electronic string ensemble     |
| Godwin String Concert      | Rare Italian string machine          |
| Moog Opus 3                | Strings, brass and organ             |
| Moog Polymoog              | Fully polyphonic resonant synthesis  |
| Siel Orchestra             | Multisection ensemble instrument     |
| ARP Omni/Omni-2            | Strings and polyphonic synthesis     |

We could build **MEGA Ensemble**, combining divide-down oscillators, top-octave generators, analog keying circuits, BBD chorus, phase-shift networks, formant banks, electronic choirs, vintage brass and physically modeled orchestral layers.

This would recover an entire generation of electronic instruments that sound fundamentally different from ordinary modern unison polysynths.