# **MEGA Antiquity — Forgotten Electronic Instruments & Vintage Synthesis in Native Zig**

This time, I want to go much deeper than the usual Moog, Roland, Korg and Sequential synthesizers.

Some of the most fascinating electronic instruments were developed between the 1920s and early 1980s, before the industry settled on conventional subtractive synthesis. Engineers, composers, physicists and experimental musicians were inventing entirely different approaches to generating and organizing sound.

Many of these instruments are extremely rare, were produced in tiny quantities, existed only as laboratory prototypes or were permanently installed in electronic music studios.

Our goal should be to **recover these forgotten synthesis architectures as native Zig DSP primitives**, while also extending their original capabilities through Studio Lab.

This would give our DAW an identity beyond conventional commercial synthesizer emulations.

# **Part I — The forgotten history of electronic synthesis**

## **1. Master historical research inventory**

| Instrument                                    | Era          | Technology to recover                                  |
| --------------------------------------------- | ------------ | ------------------------------------------------------ |
| Telharmonium                                  | 1890s–1900s  | Electromechanical additive synthesis                   |
| Audion Piano                                  | 1910s        | Vacuum-tube oscillation                                |
| Theremin                                      | 1920s        | Heterodyne oscillators                                 |
| Sphärophon                                    | 1920s        | Radio-frequency electronic synthesis                   |
| Ondes Martenot                                | 1920s        | Continuous pitch and resonant loudspeakers             |
| Trautonium                                    | 1930s        | Relaxation oscillators and continuous pitch            |
| Rhythmicon                                    | 1930s        | Harmonic polyrhythmic generation                       |
| Variophone                                    | 1930s        | Optical waveform synthesis                             |
| ANS Synthesizer                               | 1930s–1950s  | Photo-optical spectral synthesis                       |
| Hammond Novachord                             | 1939         | Polyphonic tube synthesis                              |
| Hammond Solovox                               | 1940s        | Electronic solo synthesis                              |
| Clavioline                                    | 1940s        | Electronic oscillators and formant filtering           |
| Electronic Sackbut                            | 1940s        | Expressive electronic modulation                       |
| Melochord                                     | 1940s        | Electronic tone generation                             |
| Monochord                                     | 1950s        | Continuous-pitch electronic synthesis                  |
| Mixtur-Trautonium                             | 1950s        | Subharmonic synthesis                                  |
| RCA Mark II                                   | 1950s        | Programmable electronic composition                    |
| Siemens Synthesizer                           | 1950s–1960s  | Studio-scale electronic sound generation               |
| Daphne Oram's Oramics                         | 1950s–1960s  | Drawn optical sound synthesis                          |
| Hugh Le Caine's Special Purpose Tape Recorder | 1950s        | Multitrack variable-speed tape synthesis               |
| Philips electronic music studio               | 1950s        | Pulse generators, filters and tape processing          |
| Buchla 100                                    | 1960s        | Voltage-controlled experimental synthesis              |
| Moog modular                                  | 1960s        | Voltage-controlled subtractive synthesis               |
| EMS VCS3                                      | 1969         | Matrix patching and nonlinear feedback                 |
| EMS Synthi 100                                | 1970s        | Large-scale programmable synthesis                     |
| Buchla 200                                    | 1970s        | Complex oscillators and stochastic control             |
| Serge Modular                                 | 1970s        | Universal voltage processing                           |
| RMI Harmonic Synthesizer                      | 1970s        | Digital additive synthesis                             |
| RMI Keyboard Computer                         | 1970s        | Digital waveform synthesis                             |
| EMS Synthi Hi-Fli                             | 1970s        | Analog experimental signal processing                  |
| EML ElectroComp                               | 1970s        | Unconventional analog modulation                       |
| Steiner-Parker Synthacon                      | 1970s        | Diode-based multimode filtering                        |
| Dewanatron                                    | 2000s onward | Modern continuation of experimental analog electronics |

These instruments span several fundamentally different synthesis traditions. Some were commercial products; others were unique research instruments.

## **2. Particularly valuable historical discoveries**

[Buchla 100 Series | Vintage Synth Explorer](https://images.openai.com/static-rsc-4/7_2hvhoJac2nuuWEciJHdk81kUaw275M4XZDSc_PZtcumjHrLKk_oxp7ZYZcq5MpUuYOAiwnuf3lkUx-x_qkwkR45iVKsZiM54ujlg6Xb3HRYGgKVVwoMF6tW4mbkh86f6i3d7mzYdfMwUm2iQ9iSjgaRg0KrzwHxitcNUyrNUs?purpose=inline)

[**Buchla Series 100**](https://nmc.emuseum.com/objects/199/buchla-100?utm_source=chatgpt.com)

An extraordinary collection of experimental voltage processors, touch-sensitive controllers, sequencers, frequency shifters and waveform generators. Surviving schematics make this a particularly promising reconstruction project.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://nmc.emuseum.com\&sz=32)

National Music Centre+1



[Oskar Sala  | FERMATE](https://images.openai.com/static-rsc-4/xWgS0VP9sF0PeyMmlET8dDtOEG5RAVps_2Xj0LSF695fzCmIgEmuLlJZCoAnZ8xDbU_Vd2PVL_o3ym62gJ11SKQ8UU0wcbKNBHMXy8tN7oGoeJNDWbKOmeXpKlxn8nOR8hE0jeJbbTqtOgANJEzM3pw4gAlHwFBnoo2bFUi3miM?purpose=inline)

[**Mixtur-Trautonium**](https://www.digital.deutsches-museum.de/s/musikinstrumente/page/mixturtrautonium?utm_source=chatgpt.com)

Instead of constructing harmonics above a fundamental, Oskar Sala generated multiple integer-related subharmonics below a master frequency. This creates a fundamentally different approach to musical harmony and timbre.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.digital.deutsches-museum.de\&sz=32)

DMD Omeka



[What Is an Electronic Sackbut? - IEEE Spectrum](https://images.openai.com/static-rsc-4/-IFhUDjM9TYJYhGj5JYJKZDT_EoRcpx0huJeiH6If448Y2wp5xN9Epp_xuwgYiHDiMtCNLGHFXAd41f1_DboFz1seH0brExoW5411LkS77ngdRhtiQwyLnbltb0zItGUmmJpRWbLQInTgGvqvghRynTHGiKpbFsG0rQOdrz6Y88?purpose=inline)

[**Electronic Sackbut**](https://ingenium.ca/publications/en/2025/08/a-complete-draft-of-the-1948-electronic-sackbut-circuit-schematic/?utm_source=chatgpt.com)

An expressive voltage-controlled instrument developed between 1945 and 1948. Ingenium published a reconstructed circuit schematic in 2025, making this an especially interesting target for our circuit modeling engine.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.hughlecaine.com\&sz=32)

Electronic Sackbut (1945-1973)+1



[Каждый из них — чудо света: 9 удивительных музыкальных инструментов | Вокруг Света](https://images.openai.com/static-rsc-4/Gj8EjMR_Vbf440xfxteSxhb3BhOBnFj-WBcfFtUx264R10uLQcwnn-5jXYRfkU-2u03lXDdjcprw9nI7JwnNLsA-Q0HWdL9whRCPpQGyv6w7ELfcVwX3jXL3RPnMHAEy9w4blraZ-CLa2XYxiQ946IVpb4HYubfk6m5Rs_WF9WM?purpose=inline)

**ANS Synthesizer**

A graphical composition system that transforms visual patterns into sound through optical tone generation. An ideal historical foundation for our spectral editor.

[8 Daphne Oram and the Oramics machine, with a 'neume cutting block' . ©... | Download Scientific Diagram](https://images.openai.com/static-rsc-4/6P08sgiL5D3iAJlvBJ5ycgzZfj-z4r2K4IL_PLc0ZNBnKt3ALDUBs8Kl9o7ZFWvcxX22zxrnRmwEH3ZcFJND0mrrx7fYytYwbwUVkUzgJAj7DdgfEJjQsP2VKqiZ9E-cN7AX-UhQ6z33O12XixZK_pg0NLnZ-1mmKlYd9xgH084?purpose=inline)

**Oramics Machine**

Drawn waveforms and optical control tracks become sound and modulation. We could reconstruct the concept using our waveform mathematics and automation editors.

[Novachord Restoration Project](https://images.openai.com/static-rsc-4/1nafuJ98Y_zbZ721hgQ52_nOSGhDBzX0-NhrFj13uxdlODgzIo18Wm4v7Ps62hQqQ124dhEXqiIwCU0tc3iK72dz2hZEDwz757eeH6QEXBM4DdBRTAZO8pfgJztKXy3Nrc4R_MRtpXlfot6_L2NfEHMMBO5N0SWJj6zeAioyLIc?purpose=inline)

**Hammond Novachord**

A remarkable early polyphonic electronic keyboard containing 169 vacuum tubes. Its divider architecture, resonant filtering and tube electronics deserve a dedicated native instrument.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://artsandculture.google.com\&sz=32)

Google Arts & Culture



The ANS and Oramics instruments are documented in the [Bob Moog Foundation's synthesis timeline](https://moogfoundation.org/timeline/?utm_source=chatgpt.com).&#x20;

[image](https://www.google.com/s2/favicons?domain=https://moogfoundation.org\&sz=32)

The Bob Moog Foundation



# **Part II — The complete historical Buchla library**

## **3. Buchla Series 100: The Electric Music Box**

The original Buchla systems contain several unusual modules that receive considerably less attention than the later 259 complex oscillator and 292 low-pass gate.

The [Historic Buchla schematic archive](https://fluxmonkey.com/historicBuchla/Buchla100Home.htm?utm_source=chatgpt.com) is an excellent starting point. It includes additional early schematics located in 2023.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://fluxmonkey.com\&sz=32)

Historic Buchla



| Model | Historical module               | Native implementation                 |
| ----- | ------------------------------- | ------------------------------------- |
| 106   | Mixer                           | Dual summing network                  |
| 107   | Voltage-controlled mixer        | Multichannel CV mixer                 |
| 110   | Dual voltage-controlled gate    | Analog gain cells                     |
| 111   | Dual ring modulator             | Balanced modulation                   |
| 112   | Touch-controlled voltage source | Expressive touch controller           |
| 113   | Touch-controlled voltage source | Spatial touch surface                 |
| 114   | Touch-controlled voltage source | Programmable touch plates             |
| 120   | Distributor                     | Voltage distribution matrix           |
| 123   | Sequential voltage source       | Eight-stage CV sequencer              |
| 132   | Waveform synthesizer            | Nonlinear waveform construction       |
| 140   | Timing pulse generator          | Voltage-controlled timing             |
| 144   | Dual square-wave generator      | Relaxation oscillators                |
| 146   | Sequential voltage source       | Sixteen-stage multichannel sequencing |
| 148   | Harmonic generator              | Harmonic waveform generation          |
| 150   | Frequency counter               | Frequency measurement                 |
| 156   | Control-voltage processor       | Mixing, inversion and scaling         |
| 157   | Control-voltage inverter        | Bipolar voltage processing            |
| 158   | Dual sine/saw oscillator        | Analog oscillator pair                |
| 160   | White noise generator           | Analog noise modeling                 |
| 165   | Dual random voltage source      | Stochastic control                    |
| 172   | Dual signal leveler             | Automatic level control               |
| 176   | Dual hiss cutter                | Dynamic noise suppression             |
| 180   | Dual attack generator           | Voltage-controlled envelope           |
| 185   | Frequency shifter               | Single-sideband modulation            |
| 190   | Dual reverberator               | Spring tank modeling                  |
| 191   | Sharp cutoff filter             | Steep analog filtering                |
| 192   | Dual low-pass filter            | Analog filtering                      |
| 194   | Band-pass filter                | Resonant filtering                    |
| 195   | Octave formant filter           | Fixed spectral shaping                |
| 196   | Phase shifter                   | Quadrature phase processing           |

The historical module names and functions are supported by the surviving catalog and schematic archives, although some descriptions differ between sources and revisions.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://vintagesynth.com\&sz=32)

Vintage Synth Explorer+3



## **4. Buchla Series 200 and experimental systems**

| Model | Research target                             |
| ----- | ------------------------------------------- |
| 208   | Music Easel programmable sound source       |
| 217   | Multiple touch-controlled voltage source    |
| 218   | Touch-activated voltage source              |
| 221   | Kinesthetic input                           |
| 227   | System interface and spatial mixing         |
| 230   | Envelope detection                          |
| 242   | Programmable pulser                         |
| 246   | Sequential voltage source                   |
| 248   | Multiple arbitrary function generator, MARF |
| 256   | Control-voltage processing                  |
| 257   | Voltage mathematics                         |
| 258   | Dual oscillator                             |
| 259   | Complex waveform generator                  |
| 265   | Programmable complex waveform generator     |
| 266   | Source of Uncertainty                       |
| 270   | Preamplifier research                       |
| 277   | Signal delay research                       |
| 281   | Quad function generator                     |
| 285   | Frequency shifting and balanced modulation  |
| 288   | Time-domain processing                      |
| 291   | Voltage-controlled filtering                |
| 292   | Quad low-pass gate                          |
| 296   | Programmable spectral processor             |
| 300   | Computer-controlled modular synthesis       |
| 400   | Computer-assisted synthesis                 |
| 700   | Digital waveshaping synthesis               |

This is a preliminary research backlog. Several of these models are obscure enough that original documentation should be checked individually before implementation.

The **248 MARF, 265, 296, 300, 400 and 700** are especially interesting because they move beyond ordinary analog synthesis toward programmable electronic composition.

# **Part III — Vacuum tubes and early electronic oscillators**

## **5. Gas-discharge relaxation oscillator**

**Historical inspiration:** Trautonium, early electronic tone generators and neon-lamp oscillators.

A capacitor charges through a resistor until a gas-discharge device reaches its ignition voltage. The device then conducts until the voltage falls below its extinction threshold.

During charging:

\\[ V(t)=V_s+(V_0-V_s)e^{-t/(RC)} \\]

For an ideal instantaneous discharge:

\\[ T=RC\ln\left( \frac{V_s-V\_{\mathrm{off}}} {V_s-V\_{\mathrm{on}}} \right) \\]

\\[ f=\frac1T \\]

### `gas_discharge.zig`

```zig
const std = @import("std");

pub const GasOscillator = struct {
    voltage: f64 = 50.0,
    conducting: bool = false,

    supply: f64 = 100.0,
    ignition: f64 = 80.0,
    extinction: f64 = 50.0,

    resistance: f64 = 100_000.0,
    discharge_resistance: f64 = 100.0,

    capacitance: f64 = 10e-9,

    pub fn process(
        self: *GasOscillator,
        dt: f64,
    ) f64 {
        const c = @max(self.capacitance, 1e-15);
        const r = @max(self.resistance, 1.0);
        const rd = @max(
            self.discharge_resistance, 1.0,
        );

        const g_charge = 1.0 / r;

        const g_discharge =
            if (self.conducting)
                1.0 / rd
            else
                0.0;

        const g = g_charge + g_discharge;

        const target =
            self.supply * g_charge / g;

        const tau = c / g;

        self.voltage =
            target +
            (self.voltage - target) *
            @exp(-dt / tau);

        if (!self.conducting and
            self.voltage >= self.ignition)
        {
            self.conducting = true;
        } else if (
            self.conducting and
            self.voltage <= self.extinction
        ) {
            self.conducting = false;
        }

        const span = @max(
            self.ignition - self.extinction,
            1e-6,
        );

        return 2.0 *
            (self.voltage - self.extinction) /
            span - 1.0;
    }
};
```

This is a hybrid switched-circuit approximation. A more accurate implementation should calculate fractional threshold-crossing times within each integration step.

### **Native module variants**

| Module               | Technology                           |
| -------------------- | ------------------------------------ |
| Neon Oscillator      | Gas-discharge relaxation             |
| Thyratron Oscillator | Controlled gas-discharge switching   |
| Tube Pulse Generator | Vacuum-tube switching                |
| Relaxation VCO       | Voltage-controlled charging          |
| Relaxation LFO       | Low-frequency charging               |
| Spark Texture        | Stochastic discharge modeling        |
| Coupled Neon Bank    | Interacting relaxation oscillators   |
| Neon Rhythm          | Threshold-controlled rhythmic events |

These models could produce unusual oscillations, unstable rhythmic relationships and historically distinctive waveforms.

# **Part IV — Mixtur-Trautonium subharmonic synthesis**

## **6. Inverting the harmonic series**

Traditional additive synthesis generates:

\\[ f_n=nf_0 \\]

Subharmonic synthesis instead generates:

\\[ f_n=\frac{f_0}{n} \\]

**Harmonic series**

Fundamental: 120 Hz

H1

120 Hz

H2

240 Hz

H3

360 Hz

H4

480 Hz

H5

600 Hz

H6

720 Hz

**Subharmonic series**

Master: 720 Hz

S1

720 Hz

S2

360 Hz

S3

240 Hz

S4

180 Hz

S5

144 Hz

S6

120 Hz

Sala's Mixtur-Trautonium could generate up to four subharmonics per playing manual using synchronized integer frequency relationships.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.digital.deutsches-museum.de\&sz=32)

DMD Omeka



## **7. Native subharmonic divider bank**

### `subharmonic.zig`

```zig
pub fn SubharmonicBank(comptime Voices: usize) type {
    return struct {
        const Self = @This();

        master_phase: f64 = 0.0,

        frequency: f64 = 440.0,

        divisors: [Voices]u32 =
            [_]u32{1} ** Voices,

        counters: [Voices]u32 =
            [_]u32{0} ** Voices,

        gains: [Voices]f64 =
            [_]f64{0.25} ** Voices,

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) f64 {
            const increment = @max(
                0.0,
                @min(0.49,
                    self.frequency / sample_rate),
            );

            self.master_phase += increment;

            if (self.master_phase >= 1.0) {
                self.master_phase -= 1.0;

                for (
                    &self.counters,
                    self.divisors,
                ) |*counter, divisor| {
                    const d = @max(divisor, 1);

                    counter.* =
                        (counter.* + 1) % d;
                }
            }

            var output: f64 = 0.0;

            for (0..Voices) |i| {
                const d = @max(
                    self.divisors[i], 1,
                );

                const phase = (
                    @as(f64, @floatFromInt(
                        self.counters[i] % d,
                    )) +
                    self.master_phase
                ) / @as(f64, @floatFromInt(d));

                output += self.gains[i] *
                    (2.0 * phase - 1.0);
            }

            return output;
        }
    };
}
```

This creates phase-related subharmonic sawtooth oscillators. The raw saw outputs still need anti-aliasing.

## **8. Subharmonic chord laboratory**

Master oscillator

480 Hz

Subharmonic 1

1/4 · 120.00 Hz

Subharmonic 2

1/5 · 96.00 Hz

Subharmonic 3

1/6 · 80.00 Hz

Subharmonic 4

1/8 · 60.00 Hz

Mixture AMixture BPrime mixtureDense mixture

Copy subharmonic patchIllustrative sinusoidal mixture showing the frequency relationships. The Zig oscillator above produces sawtooth outputs.

## **9. Modern extensions**

We could expand this technology into subharmonic FM, undertone chord generators, fractional-ratio divider banks, subharmonic sequencing, undertone resonators and subharmonic wavetable synthesis.

This would be particularly interesting for unconventional electro basslines and dark, inharmonic techno textures.

# **Part V — Theremin and heterodyne synthesis**

## **10. Radio-frequency oscillators**

The Theremin produces an audible beat frequency from two high-frequency oscillators.

\\[ x(t)=\cos(2\pi f_1t)\cos(2\pi f_2t) \\]

Using the product identity:

\\[ x(t)= \frac12\cos(2\pi(f_1-f_2)t) + \frac12\cos(2\pi(f_1+f_2)t) \\]

After low-pass filtering:

\\[ f\_{\mathrm{audio}}=|f_1-f_2| \\]

The interesting part is that the player's hand changes the capacitance of the variable oscillator.

For an ideal LC oscillator:

\\[ f=\frac1{2\pi\sqrt{LC}} \\]

## **11. Reduced native heterodyne oscillator**

We do not need to simulate hundreds of kilohertz of radio-frequency oscillation for ordinary audio output. We can directly integrate the difference frequency.

```zig
const std = @import("std");

pub const Heterodyne = struct {
    phase: f64 = 0.0,

    fixed_frequency: f64 = 250_000.0,

    inductance: f64 = 1e-3,
    capacitance: f64 = 405.285e-12,

    pub fn process(
        self: *Heterodyne,
        hand_capacitance: f64,
        sample_rate: f64,
    ) f64 {
        const c = @max(
            self.capacitance + hand_capacitance,
            1e-15,
        );

        const variable_frequency =
            1.0 / (
                2.0 * std.math.pi *
                @sqrt(self.inductance * c)
            );

        const difference =
            self.fixed_frequency -
            variable_frequency;

        self.phase += difference / sample_rate;
        self.phase -= @floor(self.phase);

        return @sin(
            2.0 * std.math.pi * self.phase,
        );
    }
};
```

The default LC values are illustrative, not extracted from an original Theremin schematic.

A complete instrument should include nonlinear antenna response, oscillator coupling, pitch calibration, volume-antenna dynamics and analog waveshaping.

### **Related instruments to develop**

| Instrument         | Distinctive feature                      |
| ------------------ | ---------------------------------------- |
| Theremin           | Contactless pitch and amplitude          |
| Ondes Martenot     | Ribbon-controlled expressive pitch       |
| Clavivox           | Keyboard-controlled heterodyne synthesis |
| Sphärophon         | Early electronic oscillator architecture |
| Electronic Sackbut | Multidimensional pressure control        |

# **Part VI — Hugh Le Caine's experimental instruments**

## **12. A forgotten electronic music laboratory**

Hugh Le Caine deserves an entire instrument collection.

His work included the Electronic Sackbut, Sonde, Polyphone and Special Purpose Tape Recorder. His instruments explored expressive voltage control, multiple tone generation and tape-based composition long before these concepts became mainstream.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://spectrum.ieee.org\&sz=32)

IEEE Spectrum+1



| Instrument                    | Native development direction          |
| ----------------------------- | ------------------------------------- |
| Electronic Sackbut            | Multidimensional expressive synthesis |
| Sonde                         | Large oscillator-bank composition     |
| Polyphone                     | Polyphonic electronic synthesis       |
| Special Purpose Tape Recorder | Multiple variable-speed audio sources |
| Oscillator laboratory         | Independent waveform generation       |
| Touch control                 | Pressure-sensitive modulation         |

## **13. Electronic Sackbut-inspired expressive control**

The Sackbut's design associated different physical gestures with pitch, loudness and timbre. This is remarkably similar in concept to modern multidimensional expressive controllers.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.hughlecaine.com\&sz=32)

Electronic Sackbut (1945-1973)+1



```zig
pub const ExpressiveGesture = struct {
    note: f64 = 60.0,

    vertical_pressure: f64 = 0.0,
    lateral_pressure: f64 = 0.0,
    forward_pressure: f64 = 0.0,
};

pub const ExpressiveParameters = struct {
    frequency: f64,
    amplitude: f64,
    timbre: f64,
};

pub fn mapGesture(
    gesture: ExpressiveGesture,
) ExpressiveParameters {
    const bend =
        gesture.lateral_pressure * 2.0;

    const frequency =
        440.0 * @exp2(
            (gesture.note + bend - 69.0) / 12.0,
        );

    const pressure = @max(
        0.0,
        @min(1.0, gesture.vertical_pressure),
    );

    return .{
        .frequency = frequency,
        .amplitude = pressure * pressure,

        .timbre = @max(
            0.0,
            @min(1.0, gesture.forward_pressure),
        ),
    };
}
```

This is our modern gesture mapping, not the historical instrument's measured control law.

The same controller could operate from MPE keyboards, touchscreen gestures, pressure-sensitive surfaces or Studio Lab modulation sources.

# **Part VII — Photo-optical synthesis**

## **14. ANS-inspired graphical sound synthesis**

The ANS is one of the most exciting historical instruments for our native DAW because it combines visual composition with additive synthesis.

Imagine drawing directly onto a time-frequency canvas. Every horizontal row represents an oscillator frequency, while the brightness of the drawing determines amplitude.

Original graphical score concept inspired by photo-optical synthesis. Curves become evolving frequency trajectories.

The mathematical model is:

\\[ y(t)= \sum\_{k=0}^{N-1} A_k(t)\sin(2\pi f_kt+\phi_k) \\]

Use logarithmically distributed frequencies:

\\[ f_k=f\_{\min}2^{k/B} \\]

Where \\(B\\) is the number of frequency divisions per octave.

## **15. Native optical tone bank**

### `optical_bank.zig`

```zig
const std = @import("std");

pub fn OpticalBank(comptime Bands: usize) type {
    return struct {
        const Self = @This();

        phases: [Bands]f64 =
            [_]f64{0.0} ** Bands,

        amplitudes: [Bands]f64 =
            [_]f64{0.0} ** Bands,

        frequencies: [Bands]f64 =
            [_]f64{0.0} ** Bands,

        pub fn prepare(
            self: *Self,
            minimum_hz: f64,
            bands_per_octave: f64,
        ) void {
            for (&self.frequencies, 0..) |*f, i| {
                f.* = minimum_hz *
                    @exp2(
                        @as(f64, @floatFromInt(i)) /
                        bands_per_octave,
                    );
            }
        }

        pub fn process(
            self: *Self,
            optical_column: *const [Bands]f32,
            sample_rate: f64,
        ) f64 {
            var output: f64 = 0.0;

            const smoothing =
                1.0 - @exp(
                    -1.0 / (sample_rate * 0.005),
                );

            for (0..Bands) |i| {
                const target = @max(
                    0.0,
                    @min(1.0,
                        optical_column[i]),
                );

                self.amplitudes[i] +=
                    smoothing *
                    (target - self.amplitudes[i]);

                const f = self.frequencies[i];

                if (f < sample_rate * 0.45) {
                    output +=
                        self.amplitudes[i] *
                        @sin(
                            2.0 * std.math.pi *
                            self.phases[i],
                        );
                }

                self.phases[i] +=
                    f / sample_rate;

                self.phases[i] -=
                    @floor(self.phases[i]);
            }

            return output /
                @sqrt(@as(
                    f64, @floatFromInt(Bands),
                ));
        }
    };
}
```

The normalization is an energy-oriented starting point, not a guaranteed peak limiter.

### **Optical synthesis feature targets**

| Feature             | Proposed implementation                         |
| ------------------- | ----------------------------------------------- |
| Drawn spectrum      | Paint oscillator amplitudes                     |
| Image import        | Convert pixel brightness into sound             |
| Image layers        | Independent oscillator populations              |
| Optical blur        | Frequency and temporal diffusion                |
| Optical distortion  | Warp the graphical score                        |
| Optical feedback    | Generate new patterns from audio                |
| Spectral brush      | Draw resonant harmonic structures               |
| Image sequencing    | Animate multiple graphical scores               |
| Optical FM          | Modulate frequency coordinates                  |
| Optical terrain     | Convert geometric surfaces into spectra         |
| Optical stereo      | Independent left/right image channels           |
| Optical resynthesis | Convert audio spectrograms into editable scores |

This could become a flagship instrument called **MEGA Photonics**.

# **Part VIII — Daphne Oram's Oramics**

## **16. Drawing the entire instrument**

Unlike a conventional piano roll, Oramics-inspired synthesis could use drawn curves to control every aspect of an instrument.

| Optical track | Parameter        |
| ------------- | ---------------- |
| Track 1       | Pitch            |
| Track 2       | Amplitude        |
| Track 3       | Waveform         |
| Track 4       | Vibrato          |
| Track 5       | Filter cutoff    |
| Track 6       | Resonance        |
| Track 7       | Harmonic content |
| Track 8       | Noise balance    |
| Track 9       | Spatial position |
| Track 10      | Effects          |

This ten-track arrangement is our modern extension, not the original film-track assignment.

## **17. Native optical curve reader**

```zig
pub fn readOpticalTrack(
    track: []const f32,
    position: f64,
) f32 {
    if (track.len == 0)
        return 0.0;

    const p = @max(
        0.0, @min(1.0, position),
    ) * @as(f64, @floatFromInt(
        track.len - 1,
    ));

    const i: usize =
        @intFromFloat(@floor(p));

    const j = @min(
        i + 1, track.len - 1,
    );

    const t: f32 =
        @floatCast(p - @floor(p));

    return track[i] +
        t * (track[j] - track[i]);
}
```

We could use our existing MEGA Motion curve editor to draw these tracks, then add simulated optical characteristics:

- Film grain and imperfections.
- Optical blur.
- Transport instability.
- Photocell nonlinear response.
- Exposure-dependent modulation.
- Mechanical scanning.
- Variable playback speed.

The resulting instrument would combine graphical composition, vintage transport physics and modern modulation.

# **Part IX — The Rhythmicon**

## **18. Harmonic rhythm synthesis**

The Rhythmicon explored relationships between musical pitch and rhythmic frequency.

We can construct a bank of clocks related by integer ratios:

\\[ r_n=nr_0 \\]

And associate those clocks with harmonic oscillator frequencies:

\\[ f_n=nf_0 \\]

This produces interlocking polyrhythms that follow mathematical harmonic relationships.

1:1

2:1

3:1

4:1

5:1

6:1

7:1

8:1

Eight harmonic clock divisions across one common rhythmic period.

### `rhythmicon.zig`

```zig
pub fn Rhythmicon(comptime Voices: usize) type {
    return struct {
        const Self = @This();

        phases: [Voices]f64 =
            [_]f64{0.0} ** Voices,

        base_rate: f64 = 1.0,

        pub fn process(
            self: *Self,
            sample_rate: f64,
        ) [Voices]bool {
            var triggers: [Voices]bool =
                [_]bool{false} ** Voices;

            for (&self.phases, 0..) |*phase, i| {
                const ratio: f64 =
                    @floatFromInt(i + 1);

                phase.* += @min(
                    1.0,
                    self.base_rate *
                    ratio / sample_rate,
                );

                if (phase.* >= 1.0) {
                    phase.* -= @floor(phase.*);
                    triggers[i] = true;
                }
            }

            return triggers;
        }
    };
}
```

### **Modern Rhythmicon extensions**

| Module               | Function                       |
| -------------------- | ------------------------------ |
| Harmonic Rhythmicon  | Integer-related clocks         |
| Undertone Rhythmicon | Subharmonic clock divisions    |
| Prime Rhythmicon     | Prime-number clock ratios      |
| Fibonacci Rhythmicon | Fibonacci-related rhythms      |
| Spectral Rhythmicon  | Frequency-dependent triggering |
| Euclidean Rhythmicon | Euclidean harmonic rhythms     |
| Spatial Rhythmicon   | Independent spatial voices     |
| Chaos Rhythmicon     | Slowly evolving clock ratios   |

This would be a natural addition to our algorithmic MIDI composition engine and standalone groovebox.

# **Part X — Hammond Novachord**

## **19. Early polyphonic tube synthesis**

The Novachord should not be approached as a modern synthesizer with a generic tube saturation effect.

Its character comes from the interaction of tone generation, octave division, resonant filtering, articulation and tube electronics.

### **Proposed architecture**

```plaintext
Master tone generators
         │
         ▼
Octave divider network
         │
         ▼
Individual note articulation
         │
         ▼
Polyphonic summing
         │
         ▼
Resonant formant networks
         │
         ▼
Tube amplifier
         │
         ▼
Speaker / cabinet response
```

## **20. Divide-down tone generation**

```zig
pub const OctaveDivider = struct {
    counter: u32 = 0,
    previous: bool = false,

    pub fn process(
        self: *OctaveDivider,
        master_gate: bool,
    ) [6]f64 {
        if (master_gate and !self.previous)
            self.counter +%= 1;

        self.previous = master_gate;

        var output: [6]f64 = undefined;

        for (&output, 0..) |*v, i| {
            const shift: u5 = @intCast(i);

            v.* =
                if ((self.counter >> shift) & 1 != 0)
                    1.0
                else
                    -1.0;
        }

        return output;
    }
};
```

The first output divides the master clock by two, with each successive output dividing by another factor of two.

This primitive can also support early electronic organs, string machines, frequency dividers and vintage rhythm generators.

### **Additional tube-era instruments**

| Instrument         | Native synthesis direction          |
| ------------------ | ----------------------------------- |
| Hammond Solovox    | Monophonic tube synthesis           |
| Clavioline         | Oscillator and formant network      |
| Jennings Univox    | Early electronic keyboard           |
| Hohner Multimonica | Electronic tone generation          |
| Ondioline          | Expressive keyboard and filtering   |
| Electronium        | Experimental electronic performance |
| Wurlitzer Sideman  | Electromechanical rhythm sequencing |

# **Part XI — Buchla 248 MARF**

## **21. Multiple Arbitrary Function Generator**

The MARF represents a different philosophy from the standard step sequencer.

Rather than sequencing only notes, it treats time, voltage and transitions as programmable musical material.

Our native interpretation should allow every stage to define a target voltage, duration, interpolation curve, pulse behavior and next-stage selection.

```zig
pub const FunctionStage = struct {
    target_voltage: f64 = 0.0,
    duration_seconds: f64 = 0.1,

    curvature: f64 = 1.0,

    next_stage: u16 = 0,

    emit_pulse: bool = true,
    wait_for_trigger: bool = false,
};
```

## **22. Arbitrary function interpolation**

\\[ V(t)=V_0+(V_1-V_0) \left(\frac{t}{T}\right)^\alpha \\]

```zig
const std = @import("std");

pub fn arbitraryFunction(
    start: f64,
    target: f64,
    elapsed: f64,
    duration: f64,
    curvature: f64,
) f64 {
    const t = std.math.clamp(
        elapsed / @max(duration, 1e-9),
        0.0,
        1.0,
    );

    const shaped = std.math.pow(
        f64,
        t,
        @max(curvature, 0.01),
    );

    return start +
        shaped * (target - start);
}
```

### **Native MARF-inspired expansion**

| Feature                         | Application                   |
| ------------------------------- | ----------------------------- |
| Independent voltage lanes       | Pitch, timbre, amplitude      |
| Independent duration lanes      | Irregular rhythmic structures |
| Conditional jumps               | Generative composition        |
| Stage loops                     | Repeating motifs              |
| External stage addressing       | CV-controlled sequencing      |
| Interpolated transitions        | Complex envelopes             |
| Random branching                | Stochastic composition        |
| Nested functions                | Multiscale modulation         |
| Audio-rate functions            | Arbitrary waveform generation |
| Function-to-function modulation | Interacting control systems   |

This could become the most powerful modulation primitive in Studio Lab.

# **Part XII — Buchla 296 programmable spectral processor**

## **23. The analog spectral workstation**

Rather than treating a filter bank as an equalizer, imagine treating every frequency band as an independent voltage-controlled instrument.

Our 296-inspired architecture should provide:

| Per-band feature | Function                            |
| ---------------- | ----------------------------------- |
| Band-pass output | Isolated spectral region            |
| Envelope output  | Frequency-dependent modulation      |
| Gain CV input    | Voltage-controlled spectral shaping |
| Excitation input | Independent resonance               |
| Freeze           | Hold spectral amplitude             |
| Pan              | Spatial frequency distribution      |
| Cross-modulation | One band controls another           |
| Feedback         | Recursive spectral processing       |

### **Native envelope-transfer primitive**

```zig
pub const SpectralChannel = struct {
    envelope: f64 = 0.0,

    attack: f64 = 0.005,
    release: f64 = 0.1,

    pub fn process(
        self: *SpectralChannel,
        analysis_band: f64,
        synthesis_band: f64,
        sample_rate: f64,
    ) f64 {
        const target = @abs(analysis_band);

        const time =
            if (target > self.envelope)
                self.attack
            else
                self.release;

        const a = @exp(
            -1.0 /
            (sample_rate * @max(time, 1e-6)),
        );

        self.envelope =
            target +
            a * (self.envelope - target);

        return synthesis_band * self.envelope;
    }
};
```

Connect this primitive to a bank of analog band-pass filters from our existing library.

The result is a foundation for analog vocoding, spectral cross-synthesis, frequency-dependent envelopes and unusual modular feedback systems.

# **Part XIII — EMS experimental electronics**

## **24. Forgotten EMS instruments**

| Instrument                     | Engineering focus                  |
| ------------------------------ | ---------------------------------- |
| VCS3                           | Matrix patching and feedback       |
| Synthi AKS                     | Portable synthesis and sequencing  |
| Synthi 100                     | Large-scale matrix routing         |
| Synthi Hi-Fli                  | Experimental instrument processing |
| Synthi Sequencer 256           | Digital sequencing                 |
| Synthi Vocoder                 | Analog spectral analysis           |
| EMS Pitch-to-Voltage Converter | Audio-controlled synthesis         |
| EMS Random Voltage Generator   | Stochastic control                 |

## **25. Trapezoid generator**

The EMS trapezoid envelope is particularly useful because it combines envelope generation with cyclic timing.

Its four conceptual stages are attack, on, decay and off.

```zig
pub const Trapezoid = struct {
    phase: f64 = 0.0,

    attack: f64 = 0.1,
    on: f64 = 0.2,
    decay: f64 = 0.3,
    off: f64 = 0.4,

    pub fn process(
        self: *Trapezoid,
        dt: f64,
    ) f64 {
        const a = @max(self.attack, 1e-6);
        const d = @max(self.decay, 1e-6);
        const on = @max(self.on, 0.0);
        const off = @max(self.off, 0.0);

        const period = a + on + d + off;

        self.phase += dt;
        self.phase -= period *
            @floor(self.phase / period);

        const t = self.phase;

        if (t < a)
            return t / a;

        if (t < a + on)
            return 1.0;

        if (t < a + on + d)
            return 1.0 -
                (t - a - on) / d;

        return 0.0;
    }
};
```

This is an idealized cycling trapezoid, not a circuit-level EMS envelope model.

## **26. EMS pin-matrix architecture**

A virtual matrix should model more than cable routing.

We could assign each connection an effective resistance, attenuation, polarity and optional nonlinear behavior.

For a simplified resistive summing junction:

\\[ V\_{\mathrm{out}}= \frac{\sum_i G_iV_i} {G_L+\sum_iG_i} \\]

\\[ G_i=\frac1{R_i} \\]

```zig
pub fn resistiveMix(
    voltages: []const f64,
    resistances: []const f64,
    load_resistance: f64,
) f64 {
    var current: f64 = 0.0;

    var conductance: f64 =
        1.0 / @max(load_resistance, 1e-9);

    for (voltages, resistances) |v, r| {
        const g = 1.0 / @max(r, 1e-9);

        current += v * g;
        conductance += g;
    }

    return current / conductance;
}
```

This models an ideal passive resistive summing node, not the complete EMS matrix circuitry.

MEGA Circuit could eventually solve actual matrix loading and interactions between connected analog modules.

# **Part XIV — Harald Bode and forgotten modulation techniques**

## **27. Bode-inspired processing laboratory**

Harald Bode's electronic instrument and signal-processing work is an important historical research direction.

| Technology             | Native module                |
| ---------------------- | ---------------------------- |
| Frequency shifting     | Bode Shift                   |
| Ring modulation        | Balanced Modulator           |
| Quadrature oscillation | Phase Generator              |
| Vocoding               | Analog Spectral Transfer     |
| Modular processing     | Voltage Processing Matrix    |
| Barber-pole effects    | Continuous spectral movement |
| Formant processing     | Resonant Voice Bank          |

## **28. Recursive frequency shifting**

For a feedback frequency shifter:

\\[ f_k=f_0+k\Delta f \\]

Unlike ordinary pitch-shifting feedback, this progressively moves frequencies by equal increments rather than musical intervals.

```zig
const std = @import("std");

pub const BodeMixer = struct {
    phase: f64 = 0.0,

    shift_hz: f64 = 10.0,

    pub fn process(
        self: *BodeMixer,
        in_phase: f64,
        quadrature: f64,
        sample_rate: f64,
    ) [2]f64 {
        const angle =
            2.0 * std.math.pi * self.phase;

        const c = @cos(angle);
        const s = @sin(angle);

        self.phase +=
            self.shift_hz / sample_rate;

        self.phase -= @floor(self.phase);

        return .{
            in_phase * c - quadrature * s,
            in_phase * c + quadrature * s,
        };
    }
};
```

This produces upper and lower frequency-shifted outputs from a prepared quadrature signal.

The Hilbert-transform or analog allpass quadrature network remains a separate required primitive.

# **Part XV — Electromechanical synthesis**

## **29. Telharmonium and tonewheel synthesis**

Before modern electronic oscillators, rotating machinery was used to generate electrical musical signals.

We can model the interaction of a rotating magnetic structure and pickup coil using Faraday's law:

\\[ V=-N\frac{d\Phi}{dt} \\]

A periodic magnetic flux:

\\[ \Phi(\theta)= \sum\_{h=1}^{H} A_h\cos(h\theta+\phi_h) \\]

For constant angular velocity:

\\[ V= N\omega \sum\_{h=1}^{H} hA_h\sin(h\theta+\phi_h) \\]

### `magnetic_wheel.zig`

```zig
const std = @import("std");

pub const MagneticWheel = struct {
    phase: f64 = 0.0,

    rpm: f64 = 1200.0,

    teeth: u32 = 12,

    flux: f64 = 1e-6,

    turns: f64 = 1000.0,

    pub fn process(
        self: *MagneticWheel,
        sample_rate: f64,
    ) f64 {
        const frequency =
            self.rpm / 60.0 *
            @as(f64, @floatFromInt(self.teeth));

        const omega =
            2.0 * std.math.pi * frequency;

        const voltage =
            self.turns *
            self.flux *
            omega *
            @sin(
                2.0 * std.math.pi *
                self.phase,
            );

        self.phase +=
            frequency / sample_rate;

        self.phase -= @floor(self.phase);

        return voltage;
    }
};
```

This is an ideal sinusoidal magnetic pickup model.

A more advanced version could incorporate mechanical speed variation, tooth geometry, pickup distance, magnetic saturation, motor noise and leakage between adjacent tone generators.

# **Part XVI — Other obscure synthesizers worth recovering**

## **30. Rare analog and experimental hardware**

These instruments should form our second historical research batch.

| Instrument or system                   | Distinctive research direction                 |
| -------------------------------------- | ---------------------------------------------- |
| Triadex Muse                           | Digital logic composition                      |
| Sal-Mar Construction                   | Interactive computer-controlled synthesis      |
| MUSYS                                  | Computer-assisted electronic composition       |
| GROOVE system                          | Real-time computer control of analog synthesis |
| Synket                                 | Experimental performance synthesis             |
| Electronic Music Studios Synthi 100    | Large modular matrix                           |
| Synthesis Technology MOTM predecessors | Precision analog architecture                  |
| E-mu Modular                           | Precision voltage control                      |
| Aries 300                              | Modular synthesis                              |
| Polyfusion                             | Modular analog electronics                     |
| PAiA 2700 / 4700                       | Experimental affordable modular synthesis      |
| Elektor Formant                        | DIY analog synthesis                           |
| Digisound 80                           | Modular analog synthesis                       |
| ETI International 4600                 | Matrix-based modular synthesis                 |
| Powertran Transcendent 2000            | DIY analog synthesis                           |
| Dewtron                                | Early modular electronic instruments           |
| Electronic Music Laboratories EML 101  | Unconventional oscillator relationships        |
| EML 200                                | Modular electronic processing                  |
| EML 400/401                            | Sequencing and synthesis                       |
| Steiner-Parker Synthacon               | Distinctive diode filtering                    |
| Steiner-Parker EVI                     | Expressive electronic wind control             |
| Synton Syrinx                          | Multiple resonant filter structures            |
| Octave Cat                             | Oscillator interaction and analog synthesis    |
| OSCar                                  | Additive digital waveform generation           |
| Crumar GDS                             | Digital additive synthesis                     |
| Crumar Synergy                         | Digital oscillator-bank synthesis              |
| Con Brio ADS                           | Early digital workstation synthesis            |
| New England Digital Synclavier         | Digital FM and additive synthesis              |
| Fairlight CMI                          | Sampling and graphical composition             |
| Technos Acxel                          | Resynthesis and harmonic editing               |
| Publison DHM 89                        | Early digital pitch and time processing        |
| Publison Infernal Machine 90           | Experimental digital audio processing          |
| Marshall Time Modulator                | Analog delay-based processing                  |
| Eventide Instant Phaser                | Early studio phase processing                  |
| EMT 250                                | Early digital reverberation                    |
| Eventide SP2016                        | Vintage digital spatial processing             |

This inventory extends beyond the earliest electronic period into rare late-1970s and 1980s technologies. It is a research backlog rather than a verified list of circuit specifications.

# **Part XVII — Triadex Muse-inspired logic composition**

## **31. Music generated from binary state**

The Muse-inspired direction is particularly appropriate for our Zig modular environment.

Instead of storing a conventional sequence, generate notes by combining bits from counters and shift registers.

### **Linear feedback shift register**

```zig
pub const ShiftRegister = struct {
    state: u16 = 0xACE1,

    pub fn clock(
        self: *ShiftRegister,
    ) u16 {
        const feedback =
            ((self.state >> 0) ^
             (self.state >> 2) ^
             (self.state >> 3) ^
             (self.state >> 5)) & 1;

        self.state =
            (self.state >> 1) |
            (feedback << 15);

        return self.state;
    }

    pub fn note(
        self: *const ShiftRegister,
        scale: []const u8,
    ) u8 {
        if (scale.len == 0)
            return 0;

        return scale[
            @as(usize, self.state) % scale.len
        ];
    }
};
```

This is a generic 16-bit LFSR-based composition primitive, not a reconstruction of the original Muse logic.

We could expand it with user-programmable feedback taps, Boolean functions, counter matrices, binary rhythm generation and cellular automata.

# **Part XVIII — The early electronic music studio**

## **32. Reconstruct the laboratory, not just the instrument**

Some of the most interesting early electronic music was produced using test equipment rather than recognizable synthesizers.

The WDR Cologne studio, BBC Radiophonic Workshop, GRM, Philips studio and other experimental facilities provide inspiration for an entirely different DAW workspace.

| Laboratory equipment      | Native module                   |
| ------------------------- | ------------------------------- |
| Laboratory sine generator | Precision oscillator            |
| Pulse generator           | Programmable pulse source       |
| Function generator        | Mathematical waveform source    |
| Noise generator           | Calibrated noise                |
| Sweep generator           | Frequency trajectory            |
| Frequency counter         | Frequency analyzer              |
| Oscilloscope              | Signal visualization            |
| Ring modulator            | Balanced modulation             |
| Variable filter           | Resonant filtering              |
| Fixed filter bank         | Spectral processing             |
| Tape recorder             | Audio memory                    |
| Tape loop                 | Recursive composition           |
| Tape splicer              | Segment rearrangement           |
| Variable-speed motor      | Pitch and time transformation   |
| Patch panel               | Arbitrary routing               |
| Relay switch              | Event-controlled routing        |
| Stepping relay            | Sequential switching            |
| Photoelectric reader      | Graphical synthesis             |
| Paper tape reader         | Programmed events               |
| Analog computer           | Differential equation synthesis |
| Magnetic drum             | Rotating audio memory           |
| Spring tank               | Mechanical reverberation        |
| Plate transducer          | Modal reverberation             |
| Tube amplifier            | Nonlinear electronics           |

The user should be able to construct an entire virtual 1950s electronic music laboratory inside the DAW.

## **33. Analog computer synthesis**

An analog computer can solve differential equations using integrators, summing amplifiers and multipliers.

A simple harmonic oscillator follows:

\\[ \dot{x}=v \\]

\\[ \dot{v}=-\omega^2x \\]

More interesting nonlinear oscillations arise from equations such as the Van der Pol oscillator:

\\[ \ddot{x} -\mu(1-x^2)\dot{x} +\omega^2x=0 \\]

### `van_der_pol.zig`

```zig
const std = @import("std");

pub const VanDerPol = struct {
    x: f64 = 0.1,
    v: f64 = 0.0,

    frequency: f64 = 110.0,

    mu: f64 = 1.0,

    fn derivative(
        self: *const VanDerPol,
        state: @Vector(2, f64),
    ) @Vector(2, f64) {
        const x = state[0];
        const v = state[1];

        return .{
            v,
            self.mu * (1.0 - x * x) * v - x,
        };
    }

    pub fn process(
        self: *VanDerPol,
        sample_rate: f64,
    ) f64 {
        const h = @min(
            0.02,
            2.0 * std.math.pi *
            self.frequency / sample_rate,
        );

        const p: @Vector(2, f64) =
            .{ self.x, self.v };

        const half: @Vector(2, f64) =
            @splat(h * 0.5);

        const full: @Vector(2, f64) =
            @splat(h);

        const k1 = self.derivative(p);
        const k2 = self.derivative(p + half * k1);
        const k3 = self.derivative(p + half * k2);
        const k4 = self.derivative(p + full * k3);

        const two: @Vector(2, f64) =
            @splat(2.0);

        const scale: @Vector(2, f64) =
            @splat(h / 6.0);

        const next = p + scale *
            (k1 + two * k2 + two * k3 + k4);

        self.x = next[0];
        self.v = next[1];

        return self.x * 0.5;
    }
};
```

This uses a normalized Van der Pol equation and RK4 integration. The frequency parameter controls simulation speed, not exact musical pitch. The step cap also limits achievable simulation speed; production code should use bounded substeps and pitch calibration.

### **Experimental differential equation modules**

| Equation           | Synthesis potential                   |
| ------------------ | ------------------------------------- |
| Van der Pol        | Self-sustaining nonlinear oscillation |
| Duffing            | Nonlinear resonant oscillation        |
| Lorenz             | Chaotic modulation                    |
| Rössler            | Chaotic oscillation                   |
| Chua               | Electronic chaos                      |
| FitzHugh–Nagumo    | Excitable pulse systems               |
| Lotka–Volterra     | Interacting modulation                |
| Kuramoto           | Coupled oscillator synchronization    |
| Stuart–Landau      | Nonlinear oscillator populations      |
| Double pendulum    | Complex modulation trajectories       |
| Reaction-diffusion | Evolving spectral surfaces            |
| Coupled springs    | Physical resonator networks           |

These could form a dedicated **MEGA Analog Computer** instrument.

# **Part XIX — Historical instrument workspaces**

## **34. The proposed Antiquity collection**

[Fallece Don Buchla, pionero de los sintetizadores](https://images.openai.com/static-rsc-4/7SZQD0kaQTACL10isrrXnD-AewKvQ11oJYaXCe7OfWXqV2t7XaSi69d2VSCmPBM9lPazk2-sBdwcazZjLk9Nqm964D02J862qBAD5VNnSAZZsf-pH5uTU4P6mIVUwj__Phd7nhF0Lw35pel0Y9UkgRG7d5h-CG6BzRq8LiYdo8Y?purpose=inline)

**Electric Music Box**

Buchla 100 and 200-inspired modular synthesis.

[Serge Modular - Paperface 50 System (helios/Tempo Di Roma)](https://images.openai.com/static-rsc-4/s32lsH3Ntp054Ug4cESdbROeEi3slj7un0nv40-8uaumo5c9xBjuWqdl9Cr0Tso7WHHfpx2KFcZ3s05YqoIQXkWdN4Ivukx2qXzwP4Wm3XHDZ_HmTumSNPPr6C8z0-LjgOuQo2r5Ou6_t5xmnVz0d1_E00aHLPgfYISeAOULPtk?purpose=inline)

**Voltage Laboratory**

Serge-inspired analog mathematics and slope generation.

[Synthi 100 · Grainger Museum Online](https://images.openai.com/static-rsc-4/ITKNGmWvN7XtI9SFJpPikLNEirV9_8XQEtrGmpC63v3Qc7voKZQjnGELbdzVeS54BCqqio6F1X9NIUEdYMbydwq8PBLtsO_UhKtE04dhK4AhxwaFgyz19qOoxT0n3IxGPdOIUVlKi03-dPDBqKPPJs94r3qAbBRwhvTELSzJATY?purpose=inline)

**Matrix Laboratory**

EMS-style routing and experimental feedback.

[Who Really Invented the Synthesizer? - Perfect Circuit](https://images.openai.com/static-rsc-4/ZO0h9M4U05JFehmHXRW7ZtpYrZM6MiBLcReqH2hYK5-dfxRYzDyzeIPvl298aaO1zldRI-zyFeXOq3WWbJ36FtnTbJ_18srAab72daJAINfH0O96HFMUuj_fvWS51pxGdSC6yIg5_i2B9yuOX14mMfikV8FdTuENl9cNogNe2pM?purpose=inline)

**Photonics**

Optical additive synthesis and graphical scores.

[WDR Electronic Music Studio, Werner Meyer-Eppler, Robert Beyer & Herbert Eimert, Germany, 1951 – 120 Years of Electronic Music](https://images.openai.com/static-rsc-4/YckXN7HvAR_LRAfgZrgEkeyVG-EiYr4-7J-q6eUuOYRNwbB0tORwTGstsNWu9hlU73d1wgnesV3Ft9FU4k2kd7lTY6Vr2-WlMUAAPLQLOEzfscumIacq4GxclLKHLYTuPAnhrEfRh_Abb-7Bbkts0ucj1mxlNEPfrVnpywVr-Io?purpose=inline)

**Radiophonic Laboratory**

Test equipment, tape manipulation and musique concrète.

[Analoge Computer: Rechnen als Raketenwissenschaft](https://images.openai.com/static-rsc-4/X8pIqFPMqaGq1Q6Z3vQTdfSMY1kY5xKG-8PdP7HX97_o0Ro6icqjZQ0I8Np4B18K-XAqv0JTn8EetXhN5XAG-6-0xIncWGNEGPnwFnLQgykXwn4Z4h5niU3-FJzpNfoQRFoKtp78ySUTnPDvFF_x6mSQJm6PIsnV0bI_4vVvXbI?purpose=inline)

**Analog Computer**

Programmable differential equations and nonlinear synthesis.

[Laurens Hammond (January 11, 1895 — July 1, 1973), American engineer, inventor |                  World Biographical Encyclopedia](https://images.openai.com/static-rsc-4/jOmB5FJp8LBWwil1SkcWZJpnyQI-8Zo59mLKKJLNI2rYRXANxjnXacFKlCbouyTe4ZkpztwS7iZ1kXybJBWDqO8bQGUlPLSTI6wBdCei3G6U_YpevXaDS62ObFgW23Qab3gXdUVZesEfsydQg4EgPfw86dFHstYYEB26lnYaYwA?purpose=inline)

**Tube Orchestra**

Early polyphonic electronic instruments.

[The ‘RCA Synthesiser I & II’	Harry Olson & Herbert Belar, USA, 1951 – 120 Years of Electronic Music](https://images.openai.com/static-rsc-4/JOfb90Wg4Lva2gpb7htvTVlFXj_TwsEVaiyluxnr7pqIPT2yzOiqHzVVQFWSNNmvrG-4qT5YarzlPMyb22xjX26vE7YAe2kN-H0Fc2Ad5ZgCfs9d0rwW_LPGZCN6XoDRlWUyeN5GxibKR7enBGfpXMpPHhT3UqAqKJo-CrwkOpI?purpose=inline)

**Electronic Composer**

Early programmable electronic composition systems.

These are historical visual references for the proposed instrument environments, not completed software interfaces.

# **Part XX — Native primitive inventory**

## **35. First 60 historical DSP primitives**

| Family            | Primitives                                                                                   |
| ----------------- | -------------------------------------------------------------------------------------------- |
| Gas discharge     | Neon oscillator, thyratron, relaxation VCO, discharge envelope, coupled discharge            |
| Vacuum tubes      | Triode, pentode approximation, tube oscillator, tube mixer, tube VCA                         |
| Heterodyne        | LC oscillator, capacitive control, beat oscillator, balanced mixer, antenna mapping          |
| Subharmonics      | Integer divider, undertone bank, synchronized mixture, subharmonic chord, divider modulation |
| Electromechanical | Magnetic wheel, motor, magnetic pickup, rotary modulation, mechanical drift                  |
| Optical           | Photocell, optical scanner, optical waveform, image reader, film transport                   |
| Buchla control    | Arbitrary function, programmable pulse, voltage processor, touch plate, random voltage       |
| Spectral          | Formant bank, envelope transfer, band VCA, harmonic generator, spectral matrix               |
| EMS               | Trapezoid, resistive mixer, pin matrix, nonlinear routing, feedback processor                |
| Logic             | Shift register, counter, bit selector, logic sequencer, binary rhythm                        |
| Analog computer   | Integrator, differentiator, summing amplifier, multiplier, nonlinear solver                  |
| Historical studio | Tape splice, tape loop, sweep generator, relay switch, variable-speed playback               |

All sixty should be registered in Studio Lab, with historical instrument patches assembled from these primitives.

# **Part XXI — Factory experimental patches**

## **36. Original sounds from forgotten technologies**

| Patch                 | Architecture                                        |
| --------------------- | --------------------------------------------------- |
| Detroit 1930          | Gas-discharge oscillator and formant bank           |
| Undertone Machine     | Four synchronized subharmonic oscillators           |
| Neon Acid             | Relaxation oscillator and diode filter              |
| Radiophonic Electro   | Ring modulation, tape splicing and pulse generators |
| Optical City          | Drawn spectral score and analog filters             |
| Soviet Photonics      | Large optical oscillator bank                       |
| Mechanical Orchestra  | Magnetic wheels and tube amplifiers                 |
| Buchla Uncertainty    | Random voltage and arbitrary functions              |
| MARF Detroit          | Multilane function sequencing                       |
| Analog Organism       | Coupled Van der Pol oscillators                     |
| Electronic Insects    | Subharmonic oscillators and frequency shifting      |
| Cosmic Laboratory     | Heterodyne synthesis and spring reverb              |
| Tape Mathematics      | Multiple independently controlled tape loops        |
| 1958 Computer         | Logic sequencing and vacuum-tube synthesis          |
| Binary West Coast     | Shift registers and wave multipliers                |
| Optical Rumble        | Low-frequency graphical synthesis                   |
| Neon Percussion       | Triggered gas-discharge oscillators                 |
| Undertone Dub         | Subharmonic chords and magnetic echo                |
| Sackbut Expressive    | Pressure-controlled oscillator and resonators       |
| Spectral Electric Box | Programmable analog filter bank                     |
| Forgotten Future      | Early digital oscillators and analog processing     |
| Electronic Life       | Differential equations and stochastic control       |
| Mechanical Techno     | Harmonic clock bank and magnetic synthesis          |
| Infinite Radiophonic  | Frequency-shifting tape feedback                    |

# **Part XXII — Native Zig repository**

```plaintext
packages/
└── mega-antiquity/
    ├── src/
    │   ├── gas_discharge/
    │   │   ├── neon.zig
    │   │   ├── thyratron.zig
    │   │   └── relaxation.zig
    │   ├── vacuum_tube/
    │   │   ├── triode.zig
    │   │   ├── pentode.zig
    │   │   └── tube_oscillator.zig
    │   ├── heterodyne/
    │   │   ├── lc_oscillator.zig
    │   │   ├── antenna.zig
    │   │   └── beat_frequency.zig
    │   ├── subharmonic/
    │   │   ├── divider.zig
    │   │   ├── mixture.zig
    │   │   └── undertone_bank.zig
    │   ├── optical/
    │   │   ├── photocell.zig
    │   │   ├── optical_bank.zig
    │   │   ├── image_score.zig
    │   │   └── film_transport.zig
    │   ├── electromechanical/
    │   │   ├── tonewheel.zig
    │   │   ├── magnetic_pickup.zig
    │   │   └── motor.zig
    │   ├── buchla/
    │   │   ├── series100/
    │   │   ├── series200/
    │   │   ├── marf.zig
    │   │   └── spectral_processor.zig
    │   ├── ems/
    │   │   ├── trapezoid.zig
    │   │   ├── pin_matrix.zig
    │   │   └── voltage_processor.zig
    │   ├── analog_computer/
    │   │   ├── integrator.zig
    │   │   ├── van_der_pol.zig
    │   │   ├── duffing.zig
    │   │   ├── chua.zig
    │   │   └── kuramoto.zig
    │   ├── logic/
    │   │   ├── shift_register.zig
    │   │   ├── rhythmicon.zig
    │   │   └── logic_composer.zig
    │   └── integration/
    │       ├── studio_lab.zig
    │       ├── primitive_registry.zig
    │       └── clap.zig
    ├── historical-reference/
    ├── schematics/
    ├── circuit-netlists/
    ├── measurements/
    ├── factory-instruments/
    ├── factory-patches/
    └── tests/
```

# **Part XXIII — Historical research archive**

## **37. Where to find the genuinely obscure material**

| Resource                                                                                                                                                              | Research value                                      |
| --------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| [Historic Buchla](https://fluxmonkey.com/historicBuchla/Buchla100Home.htm?utm_source=chatgpt.com)                                                                     | Early Buchla schematics and module documentation    |
| [120 Years of Electronic Music](https://120years.net/?utm_source=chatgpt.com)                                                                                         | Rare and experimental electronic instruments        |
| [National Music Centre](https://nmc.emuseum.com/?utm_source=chatgpt.com)                                                                                              | Surviving historical instruments                    |
| [Ingenium Publications](https://ingenium.ca/publications/en/?utm_source=chatgpt.com)                                                                                  | Historical reconstruction and conservation research |
| [Electronic Sackbut schematic](https://ingenium.ca/publications/en/2025/08/a-complete-draft-of-the-1948-electronic-sackbut-circuit-schematic/?utm_source=chatgpt.com) | Reconstructed 1948 circuit                          |
| [Hugh Le Caine Archive](https://www.hughlecaine.com/?utm_source=chatgpt.com)                                                                                          | Experimental instrument documentation               |
| [Deutsches Museum Mixtur-Trautonium](https://www.digital.deutsches-museum.de/s/musikinstrumente/page/mixturtrautonium?utm_source=chatgpt.com)                         | Subharmonic synthesis history                       |
| [Bob Moog Foundation](https://moogfoundation.org/timeline/?utm_source=chatgpt.com)                                                                                    | Historical synthesis timeline                       |
| [World Radio History](https://www.worldradiohistory.com/?utm_source=chatgpt.com)                                                                                      | Historical engineering and audio publications       |
| [Internet Archive](https://archive.org/?utm_source=chatgpt.com)                                                                                                       | Scanned manuals, catalogs and publications          |
| [Google Patents](https://patents.google.com/?utm_source=chatgpt.com)                                                                                                  | Original electronic instrument patents              |
| [Daphne Oram Archive](https://www.daphneoram.org/?utm_source=chatgpt.com)                                                                                             | Optical synthesis and electronic composition        |
| [UbuWeb](https://www.ubu.com/?utm_source=chatgpt.com)                                                                                                                 | Experimental electronic music references            |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                                                                                   | Modern mathematical modeling research               |

For the genuinely rare instruments, original patents, museum conservation documents and service schematics are often more useful than modern synthesizer reviews.

## **38. Historical reconstruction accuracy levels**

Every vintage module should declare its reconstruction status.

| Level                           | Meaning                                             |
| ------------------------------- | --------------------------------------------------- |
| H0 — Inspired                   | Original algorithm based on historical concepts     |
| H1 — Documented                 | Architecture supported by original documentation    |
| H2 — Circuit modeled            | Component-level or reduced circuit equations        |
| H3 — SPICE validated            | Compared against reference circuit simulation       |
| H4 — Hardware calibrated        | Compared against measurements of surviving hardware |
| H5 — Historically reconstructed | Documented revision with extensive validation       |

This is particularly important for instruments where only a handful of original examples survive.

We should not advertise a generic wavefolder as an accurate Buchla 132 or a generic divider bank as an exact Trautonium reconstruction.

# **Part XXIV — Development priorities**

## **39. First twelve instruments to develop**

| Priority | Instrument                    | Reason                                           |
| -------- | ----------------------------- | ------------------------------------------------ |
| 1        | Buchla 100 collection         | Surviving schematics and reusable primitives     |
| 2        | Mixtur-Trautonium             | Unusual subharmonic synthesis                    |
| 3        | Buchla 248-inspired MARF      | Universal programmable modulation                |
| 4        | ANS-inspired Photonics        | Graphical spectral composition                   |
| 5        | Electronic Sackbut            | Expressive synthesis and reconstructed schematic |
| 6        | EMS Matrix Laboratory         | Nonlinear routing and feedback                   |
| 7        | Rhythmicon                    | Harmonic polyrhythmic composition                |
| 8        | Buchla 296-inspired processor | Analog spectral manipulation                     |
| 9        | Oramics-inspired instrument   | Drawn waveform and modulation synthesis          |
| 10       | Novachord                     | Tube-era polyphonic architecture                 |
| 11       | Analog Computer               | Differential equation synthesis                  |
| 12       | Radiophonic Laboratory        | Complete historical electronic music workflow    |

**Implementation status:** The code above is original, uncompiled Zig prototype material. The historical research establishes promising architectures and identifies surviving documentation, but I have not yet extracted every component value or validated the algorithms against original hardware. Most prototypes currently qualify as H0 or H1. The proposed product names, parameter defaults and modern extensions are our own design choices.

# **Where I would take this next**

There are four particularly deep historical paths remaining.

| Research collection                     | Focus                                                                                    |
| --------------------------------------- | ---------------------------------------------------------------------------------------- |
| **Buchla & Serge Circuit Encyclopedia** | Individual transistor, diode, OTA, wave multiplier and voltage-processing circuits       |
| **Forgotten Digital Synthesizers**      | Crumar GDS, Synergy, Con Brio, Buchla 700, Technos Acxel and early digital resynthesis   |
| **Electronic Music Laboratories**       | BBC Radiophonic Workshop, WDR Cologne, GRM, RCA and Siemens                              |
| **Experimental Analog Computers**       | Nonlinear oscillators, chaos circuits, differential equations and cybernetic instruments |

I would prioritize the **Buchla & Serge Circuit Encyclopedia** next, going module by module through the original schematics and developing the actual nonlinear equations in Zig.

That would give us something much more interesting than another virtual analog synthesizer: an extensible software museum of electronic synthesis technologies, where forgotten instruments become building blocks for entirely new ones.

# **MEGA West Coast — Buchla & Serge Circuit Encyclopedia**

The next step is to move beyond behavioral oscillator models and start developing a reusable library of the actual electronic principles that made early Buchla and Serge instruments so unusual.

These instruments represent a different philosophy from traditional subtractive synthesis. A capacitor is a memory element, a comparator is a rhythm generator, a nonlinear amplifier is a harmonic generator, and a voltage-controlled integrator can become an oscillator, envelope, sequencer or mathematical processor.

Our goal is to expose all of these components through native Zig and Studio Lab, allowing users to construct their own virtual analog circuits.

I would focus primarily on the original 1960s and 1970s designs, including obscure modules that have rarely received dedicated software emulations.

## **1. Historical circuit research targets**

### **Buchla Series 100**

| Model   | Research target                  | Priority |
| ------- | -------------------------------- | -------- |
| 110     | Voltage-controlled gates         | P1       |
| 111     | Balanced ring modulators         | P1       |
| 112–114 | Touch-controlled voltage sources | P2       |
| 123     | Sequential voltage source        | P1       |
| 132     | Waveform synthesizer             | P0       |
| 140     | Timing pulse generator           | P0       |
| 144     | Dual square-wave generator       | P0       |
| 146     | Sequential voltage source        | P1       |
| 148     | Harmonic generator               | P0       |
| 156     | Control-voltage processor        | P0       |
| 158     | Dual sine/saw oscillator         | P0       |
| 160     | White noise generator            | P1       |
| 165     | Dual random voltage source       | P0       |
| 172     | Dual signal leveler              | P2       |
| 176     | Dual hiss cutter                 | P2       |
| 180     | Dual attack generator            | P0       |
| 185     | Frequency shifter                | P1       |
| 190     | Dual reverberator                | P2       |
| 191     | Sharp cutoff filter              | P1       |
| 192     | Dual low-pass filter             | P1       |
| 194     | Band-pass filter                 | P1       |
| 195     | Octave formant filter            | P0       |
| 196     | Phase shifter                    | P1       |

### **Buchla Series 200**

| Model | Research target                            |
| ----- | ------------------------------------------ |
| 208   | Music Easel programmable sound source      |
| 217   | Touch-controlled voltage source            |
| 218   | Touch keyboard                             |
| 221   | Kinesthetic input                          |
| 227   | Spatial mixing                             |
| 230   | Envelope detection                         |
| 242   | Programmable pulser                        |
| 246   | Sequential voltage source                  |
| 248   | Multiple arbitrary function generator      |
| 256   | Control-voltage processing                 |
| 257   | Voltage mathematics                        |
| 258   | Dual oscillator                            |
| 259   | Complex waveform generator                 |
| 266   | Source of Uncertainty                      |
| 281   | Quad function generator                    |
| 285   | Frequency shifting and balanced modulation |
| 291   | Voltage-controlled filtering               |
| 292   | Quad low-pass gate                         |
| 296   | Programmable spectral processor            |

### **Serge Modular Music System**

| Module family                         | Engineering focus                           |
| ------------------------------------- | ------------------------------------------- |
| NTO — New Timbral Oscillator          | Precision analog oscillator and waveshaping |
| PCO — Precision Oscillator            | Analog frequency generation                 |
| DUSG — Dual Universal Slope Generator | Voltage-controlled integration              |
| DSG — Dual Slope Generator            | Triggered and cycling functions             |
| VCM — Wave Multipliers                | Multistage nonlinear processing             |
| TWS — Triple Waveshaper               | Nonlinear waveform transformations          |
| VCFQ                                  | Resonant filtering and oscillation          |
| VCF2                                  | Multimode filtering                         |
| Variable Bandwidth Filter             | Independent bandwidth control               |
| Resonant Equalizer                    | Interacting fixed-frequency resonances      |
| Wilson Analog Delay                   | Clock-controlled analog delay               |
| Smooth and Stepped Generator          | Stochastic voltage processing               |
| Noise Source                          | Analog noise generation                     |
| Random Source                         | Random voltage generation                   |
| Universal Audio Processor             | Voltage-controlled audio processing         |
| Dual Comparator                       | Threshold and pulse processing              |
| Divide-by-N Comparator                | Subharmonic and rhythmic generation         |
| Analog Shift Register                 | Clocked voltage memory                      |
| Programmer                            | Addressable voltage storage                 |
| Sequential Switch                     | Voltage-controlled routing                  |
| Waveform Animator                     | Phase and waveform manipulation             |
| Frequency Shifter                     | Quadrature modulation                       |
| Ring Modulator                        | Balanced multiplication                     |
| Precision Adder                       | Musical voltage mathematics                 |

These tables establish our research backlog. Exact module revisions and circuit topologies must be confirmed from surviving documentation before claiming hardware-specific accuracy.

## **2. Important discoveries from the original circuit archives**

There are several important differences between early Buchla designs and the more familiar modern recreations.

| Circuit                  | Documented historical details                                        |
| ------------------------ | -------------------------------------------------------------------- |
| Buchla 158 Rev. A, 1968  | Discrete transistor oscillator architecture                          |
| Buchla 158 Rev. B, 1970  | Introduced the UA726 temperature-controlled transistor pair          |
| Buchla 258, 1970/1973    | Voltage-controlled waveform shaping, sine-to-saw and sine-to-square  |
| Buchla 259, 1977–1978    | Separate oscillator, symmetry, timbre, order and modulation circuits |
| Buchla 292, July 1970    | Early diode-based low-pass gate                                      |
| Buchla 292, October 1970 | Later low-pass gate circuit                                          |
| Buchla 292C, 1977        | Remotely switchable operating modes                                  |
| Buchla 194               | Four fixed-frequency filtered outputs                                |
| Buchla 208 Random        | Four coordinated pseudorandom control voltages                       |

[image](https://www.google.com/s2/favicons?domain=https://fluxmonkey.com\&sz=32)

Historic Buchla+5

One particularly exciting discovery is that **the earliest Buchla 292 did not use the familiar vactrol decay mechanism**. The archived July 1970 circuit used diodes. This gives us two fundamentally different historical low-pass gate architectures to investigate.

Another important distinction is the wavefolder:

- The Buchla 259 uses parallel folding cells and a summing network.
- The middle section of the Serge Wave Multipliers uses cascaded nonlinear stages.

These should not be modeled as the same wavefolder with different presets.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.dafx17.eca.ed.ac.uk\&sz=32)

dafx17.eca.ed.ac.uk+1



### **Primary schematic archive**

| Resource                                                                                                                                                                          | Contents                                           |
| --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| [Buchla Series 100 archive](https://fluxmonkey.com/historicBuchla/Buchla100Home.htm?utm_source=chatgpt.com)                                                                       | Original module documentation and early schematics |
| [Early hand-drawn 158 schematic](https://fluxmonkey.com/historicBuchla/buchlaSchematics_100Manual/158sawSineOsc-Buchla100Manual_OliverosPapers.pdf?utm_source=chatgpt.com#page=1) | Pauline Oliveros manual                            |
| [158 Revision D schematic](https://manuals.fdiskc.com/flat/Buchla%20100%20Series%20Schematics.pdf?utm_source=chatgpt.com#page=21)                                                 | Later CBS production circuit                       |
| [258 oscillator archive](https://fluxmonkey.com/historicBuchla/258-oscillator.htm?utm_source=chatgpt.com)                                                                         | 1970 and 1973 circuits                             |
| [259 complex oscillator archive](https://fluxmonkey.com/historicBuchla/259-complex.htm?utm_source=chatgpt.com)                                                                    | Four major circuit sections                        |
| [292 low-pass gate archive](https://fluxmonkey.com/historicBuchla/292-lopassgate.htm?utm_source=chatgpt.com)                                                                      | Diode and later gate revisions                     |
| [Series 200 schematic collection](https://manuals.fdiskc.com/flat/Buchla%20200%20Series%20Schematics.pdf?utm_source=chatgpt.com#page=1)                                           | Original engineering drawings                      |
| [Virtual Analog Buchla 259 Wavefolder](https://www.dafx17.eca.ed.ac.uk/papers/DAFx17_paper_82.pdf?utm_source=chatgpt.com#page=2)                                                  | DAFx 2017 circuit modeling research                |
| [A Digital Model of the Buchla Lowpass-Gate](https://dafx.de/paper-archive/2013/papers/44.dafx2013_submission_56.pdf?utm_source=chatgpt.com#page=2)                               | DAFx 2013 circuit modeling research                |

These resources are considerably more useful for our purposes than modern plugin reviews.

# **Part I — Universal vintage semiconductor library**

## **3. Physical constants and thermal behavior**

Before modeling individual modules, we should establish a shared semiconductor library.

The thermal voltage is:

\\[ V_T=\frac{k_BT}{q} \\]

At approximately 25°C:

\\[ V_T\approx25.69\text{ mV} \\]

### `semiconductor.zig`

```zig
pub const boltzmann: f64 = 1.380649e-23;
pub const electron_charge: f64 = 1.602176634e-19;

pub fn thermalVoltage(
    temperature_kelvin: f64,
) f64 {
    return boltzmann *
        temperature_kelvin /
        electron_charge;
}

pub fn celsiusToKelvin(celsius: f64) f64 {
    return celsius + 273.15;
}

pub fn resistorCurrent(
    voltage_a: f64,
    voltage_b: f64,
    resistance: f64,
) f64 {
    return (voltage_a - voltage_b) /
        @max(resistance, 1e-12);
}
```

Temperature should be a shared environmental parameter across the entire virtual modular rack.

This allows us to simulate warm-up, oscillator drift and temperature-dependent nonlinear behavior.

## **4. Silicon diode model**

The Shockley diode equation:

\\[ I_D=I_S \left(e^{V_D/(nV_T)}-1\right) \\]

Its differential conductance:

\\[ G_D= \frac{I_S}{nV_T} e^{V_D/(nV_T)} \\]

```zig
pub const Junction = struct {
    saturation_current: f64 = 2e-9,
    ideality: f64 = 1.8,
    temperature: f64 = 298.15,

    pub const Evaluation = struct {
        current: f64,
        conductance: f64,
    };

    pub fn evaluate(
        self: Junction,
        voltage: f64,
    ) Evaluation {
        const scale =
            self.ideality *
            thermalVoltage(self.temperature);

        const x = voltage / scale;

        // Linear continuation avoids exponential
        // overflow while preserving the derivative.
        if (x > 40.0) {
            const e = @exp(40.0);

            return .{
                .current =
                    self.saturation_current *
                    (e * (1.0 + x - 40.0) - 1.0),

                .conductance =
                    self.saturation_current *
                    e / scale,
            };
        }

        const e = @exp(x);

        return .{
            .current =
                self.saturation_current * (e - 1.0),

            .conductance =
                self.saturation_current * e / scale,
        };
    }
};
```

This primitive will be useful for diode gates, waveshapers, clippers, comparators and nonlinear feedback networks.

## **5. Ebers–Moll transistor model**

For a bipolar junction transistor:

\\[ I_F=I\_{ES} \left(e^{V\_{BE}/V_T}-1\right) \\]

\\[ I_R=I\_{CS} \left(e^{V\_{BC}/V_T}-1\right) \\]

\\[ I_C=\alpha_FI_F-I_R \\]

\\[ I_E=-I_F+\alpha_RI_R \\]

\\[ I_B=-I_C-I_E \\]

### `bjt.zig`

```zig
pub const BJT = struct {
    emitter_junction: Junction = .{
        .saturation_current = 1e-14,
        .ideality = 1.0,
    },

    collector_junction: Junction = .{
        .saturation_current = 1e-14,
        .ideality = 1.0,
    },

    alpha_forward: f64 = 0.99,
    alpha_reverse: f64 = 0.5,

    pub const Currents = struct {
        collector: f64,
        base: f64,
        emitter: f64,
    };

    pub fn evaluate(
        self: BJT,
        collector: f64,
        base: f64,
        emitter: f64,
    ) Currents {
        const forward =
            self.emitter_junction.evaluate(
                base - emitter,
            ).current;

        const reverse =
            self.collector_junction.evaluate(
                base - collector,
            ).current;

        const ic =
            self.alpha_forward * forward -
            reverse;

        const ie =
            -forward +
            self.alpha_reverse * reverse;

        return .{
            .collector = ic,
            .emitter = ie,
            .base = -ic - ie,
        };
    }
};
```

For a physically consistent Ebers–Moll model, the saturation currents and transport coefficients must satisfy the reciprocity relationship. The illustrative defaults above require calibration.

Additional transistor behavior to implement includes Early effect, junction capacitance, charge storage, base resistance, leakage and temperature-dependent saturation current.

### **Vintage semiconductor inventory**

| Component       | Research application                          |
| --------------- | --------------------------------------------- |
| 2N3565          | Early discrete Buchla circuits                |
| 2N3638          | Vintage PNP stages                            |
| 2N3904 / 2N3906 | General transistor processing                 |
| UA726           | Temperature-controlled exponential conversion |
| CA3046          | Matched transistor arrays                     |
| CA3080          | Operational transconductance amplifier        |
| LM13700         | Dual OTA and linearizing diodes               |
| LM301           | Vintage operational amplifier                 |
| LM3900          | Norton current-differencing amplifier         |
| LM502           | Vintage multiplier research                   |
| CD4000 series   | Clocking, logic and sequencing                |
| VTL5C series    | Optical control elements                      |

This is a component research inventory, not a claim that every listed component was used in every original module.

# **Part II — Vintage exponential converters**

## **6. Buchla 158 and 258 pitch-control architecture**

A matched transistor pair can transform a control voltage into an exponentially related current.

\\[ I\_{\mathrm{out}}= I\_{\mathrm{ref}} e^{\Delta V/V_T} \\]

For one octave:

\\[ \Delta V=V_T\ln 2 \\]

At 25°C, this is approximately 17.8 mV at the transistor junction.

An external control-voltage scaling network converts the much larger incoming pitch voltage into this small differential voltage.

### `exponential_converter.zig`

```zig
pub const ExponentialConverter = struct {
    reference_current: f64 = 1e-6,

    calibration_temperature: f64 = 298.15,
    temperature: f64 = 298.15,

    volts_per_octave: f64 = 1.2,

    offset_volts: f64 = 0.0,
    scale_error: f64 = 0.0,

    compensation: f64 = 1.0,

    pub fn current(
        self: ExponentialConverter,
        control_voltage: f64,
    ) f64 {
        const vt =
            thermalVoltage(self.temperature);

        const calibration_vt =
            thermalVoltage(
                self.calibration_temperature,
            );

        const junction_voltage =
            (control_voltage + self.offset_volts) *
            calibration_vt * @log(2.0) /
            self.volts_per_octave *
            (1.0 + self.scale_error);

        const temperature_correction =
            1.0 + self.compensation *
            (vt / calibration_vt - 1.0);

        const exponent =
            junction_voltage *
            temperature_correction / vt;

        return self.reference_current *
            @exp(@max(-30.0,
                @min(30.0, exponent)));
    }
};
```

The 1.2 V/octave default is a proposed Buchla-oriented profile. Individual historical modules and calibration revisions must be checked.

## **7. UA726-inspired thermal stabilization**

The UA726 is particularly interesting because its temperature-controlled transistor pair changes the way an oscillator responds to ambient temperature.

A reduced thermal model:

\\[ C\_{\mathrm{th}}\frac{dT}{dt} = P-\frac{T-T_a}{R\_{\mathrm{th}}} \\]

Where \\(P\\) is heater power.

```zig
pub const HeatedTransistorPair = struct {
    temperature: f64 = 298.15,
    ambient: f64 = 298.15,

    target_temperature: f64 = 333.15,

    thermal_resistance: f64 = 150.0,
    thermal_capacitance: f64 = 0.1,

    heater_gain: f64 = 0.1,
    maximum_power: f64 = 0.5,

    pub fn process(
        self: *HeatedTransistorPair,
        dt: f64,
    ) f64 {
        const error_temperature =
            self.target_temperature -
            self.temperature;

        const power = @max(
            0.0,
            @min(
                self.maximum_power,
                error_temperature *
                    self.heater_gain,
            ),
        );

        const target =
            self.ambient +
            power * self.thermal_resistance;

        const tau =
            self.thermal_resistance *
            self.thermal_capacitance;

        self.temperature =
            target +
            (self.temperature - target) *
            @exp(-dt / @max(tau, 1e-9));

        return self.temperature;
    }
};
```

This is a phenomenological thermal control model, not a transistor-level UA726 reconstruction. The heater parameters are illustrative.

We could give vintage oscillators a genuine virtual warm-up period instead of applying arbitrary random pitch drift.

# **Part III — Buchla 158 oscillator**

## **8. Current-controlled capacitor oscillator**

A constant current charging a capacitor produces a linear voltage ramp:

\\[ \frac{dV}{dt}=\frac IC \\]

For a ramp spanning \\(\Delta V\\):

\\[ f=\frac{I}{C\Delta V} \\]

The oscillator resets when its capacitor reaches a threshold.

### `ramp_core.zig`

```zig
pub const RampCore = struct {
    voltage: f64 = 0.0,

    capacitance: f64 = 1e-9,

    lower_threshold: f64 = 0.0,
    upper_threshold: f64 = 5.0,

    leakage_current: f64 = 0.0,

    pub fn process(
        self: *RampCore,
        current: f64,
        dt: f64,
    ) f64 {
        const span =
            self.upper_threshold -
            self.lower_threshold;

        const slope =
            @max(0.0,
                current - self.leakage_current) /
            @max(self.capacitance, 1e-15);

        self.voltage += slope * dt;

        const phase =
            (self.voltage -
                self.lower_threshold) / span;

        const wrapped =
            phase - @floor(phase);

        self.voltage =
            self.lower_threshold +
            wrapped * span;

        return 2.0 * wrapped - 1.0;
    }
};
```

This is an ideal current-controlled ramp with instantaneous reset. Finite transistor reset time, comparator hysteresis and anti-aliasing remain necessary.

## **9. Transistor differential-pair sine shaping**

A differential transistor pair produces a saturating transfer characteristic:

\\[ I\_{\mathrm{diff}}= I_T\tanh\left( \frac{V_d}{2V_T} \right) \\]

A triangle wave passed through a carefully adjusted differential pair can approximate a sinusoid.

```zig
const std = @import("std");

pub fn differentialPair(
    voltage: f64,
    tail_current: f64,
    temperature: f64,
) f64 {
    const vt = thermalVoltage(temperature);

    return tail_current *
        std.math.tanh(
            voltage / (2.0 * vt),
        );
}

pub fn triangleToSine(
    triangle: f64,
    drive: f64,
) f64 {
    const d = @max(drive, 1e-6);

    return std.math.tanh(triangle * d) /
        std.math.tanh(d);
}
```

The tanh approximation is not an exact sine converter. Hardware calibration should minimize residual third, fifth and higher harmonics.

## **10. Native 158-inspired oscillator assembly**

```zig
pub const Oscillator158 = struct {
    converter: ExponentialConverter = .{},
    core: RampCore = .{},

    shape: f64 = 0.0,
    sine_drive: f64 = 1.2,

    pub fn process(
        self: *Oscillator158,
        pitch_cv: f64,
        fm_current: f64,
        sample_rate: f64,
    ) f64 {
        const current =
            self.converter.current(pitch_cv) +
            fm_current;

        const saw = self.core.process(
            current,
            1.0 / sample_rate,
        );

        const triangle =
            1.0 - 2.0 * @abs(saw);

        const sine = triangleToSine(
            triangle,
            self.sine_drive,
        );

        const m = @max(
            0.0, @min(1.0, self.shape),
        );

        return sine + m * (saw - sine);
    }
};
```

This gives us a circuit-inspired oscillator assembled from a current converter, capacitor ramp and nonlinear shaping stage.

It is not yet a reconstruction of the specific 158 waveform-shaping network.

# **Part IV — Buchla 259 parallel wavefolder**

## **11. The topology that makes the 259 different**

The published DAFx analysis identifies five distinct folding cells operating in parallel, combined with a direct signal branch. This differs substantially from a conventional cascaded wavefolder.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.dafx17.eca.ed.ac.uk\&sz=32)

dafx17.eca.ed.ac.uk



A generalized mathematical representation is:

\\[ y(x)=a_0x+ \sum\_{i=1}^{5}a_iF_i(x) \\]

Each folding cell has its own threshold, gain and polarity.

## **12. Parallel folding cell**

A useful piecewise-linear primitive is the bipolar dead-zone function:

\\[ F_T(x)= \begin{cases} x-T,&x>T\\\ 0,&|x|\leq T\\\ x+T,&x<-T \end{cases} \\]

```zig
pub fn foldingCell(
    input: f64,
    threshold: f64,
) f64 {
    const t = @max(threshold, 0.0);

    return @max(input - t, 0.0) +
        @min(input + t, 0.0);
}

pub const FoldingBranch = struct {
    threshold: f64,
    gain: f64,
};

pub const ParallelFolder = struct {
    direct_gain: f64 = 1.0,

    branches: [5]FoldingBranch = .{
        .{ .threshold = 0.2, .gain = -2.0 },
        .{ .threshold = 0.4, .gain =  2.0 },
        .{ .threshold = 0.6, .gain = -2.0 },
        .{ .threshold = 0.8, .gain =  2.0 },
        .{ .threshold = 1.0, .gain = -2.0 },
    },

    pub fn process(
        self: *const ParallelFolder,
        input: f64,
    ) f64 {
        var output =
            self.direct_gain * input;

        for (self.branches) |branch| {
            output += branch.gain *
                foldingCell(
                    input,
                    branch.threshold,
                );
        }

        return output;
    }
};
```

These thresholds and gains demonstrate the parallel topology. They are not the measured resistor-derived coefficients of the original 259.

## **13. Antiderivative anti-aliasing for the folding cells**

A particularly useful modern technique is first-order antiderivative anti-aliasing, or ADAA.

For a nonlinear function \\(f(x)\\), let:

\\[ F'(x)=f(x) \\]

Then:

\\[ y[n]= \frac{F(x[n])-F(x[n-1])} {x[n]-x[n-1]} \\]

The antiderivative of our bipolar dead-zone is:

\\[ F(x)= \frac12 \left[ \max(|x|-T,0) \right]^2 \\]

```zig
pub fn cellIntegral(
    x: f64,
    threshold: f64,
) f64 {
    const v =
        @max(@abs(x) - threshold, 0.0);

    return 0.5 * v * v;
}

pub const ADAAFoldingCell = struct {
    previous: f64 = 0.0,
    initialized: bool = false,

    pub fn process(
        self: *ADAAFoldingCell,
        input: f64,
        threshold: f64,
    ) f64 {
        if (!self.initialized) {
            self.previous = input;
            self.initialized = true;

            return foldingCell(
                input, threshold,
            );
        }

        const difference =
            input - self.previous;

        const output =
            if (@abs(difference) < 1e-7)
                foldingCell(
                    0.5 *
                        (input + self.previous),
                    threshold,
                )
            else
                (
                    cellIntegral(input, threshold) -
                    cellIntegral(
                        self.previous, threshold,
                    )
                ) / difference;

        self.previous = input;

        return output;
    }
};
```

For the complete parallel folder, the direct branch should receive compatible half-sample averaging to match the ADAA branches.

Rapidly changing folding thresholds also require additional treatment; the simple divided difference assumes a fixed nonlinear transfer function over the integration interval.

# **Part V — Serge Wave Multipliers**

## **14. Three different nonlinear processors**

The Serge Wave Multipliers should be treated as a collection of distinct nonlinear circuits, not simply a three-channel distortion module.

Our research architecture should separate:

| Section           | Modeling direction                               |
| ----------------- | ------------------------------------------------ |
| Upper multiplier  | Nonlinear amplification and harmonic enhancement |
| Middle multiplier | Cascaded folding stages                          |
| Lower multiplier  | Rectification and waveform transformation        |

The precise transfer functions must be derived from the relevant original circuit revisions.

## **15. Cascaded transistor and diode folding**

Unlike the parallel Buchla architecture:

\\[ y=F_3(F_2(F_1(x))) \\]

Each stage changes the input to the following stage.

```zig
pub const SergeFolder = struct {
    thresholds: [3]f64 = .{
        0.7, 0.5, 0.35,
    },

    gains: [3]f64 = .{
        1.5, 1.3, 1.1,
    },

    softness: f64 = 0.015,

    pub fn process(
        self: *const SergeFolder,
        input: f64,
    ) f64 {
        var x = input;

        for (
            self.thresholds,
            self.gains,
        ) |threshold, gain| {
            x = softFold(
                x * gain,
                threshold,
                self.softness,
            );
        }

        return x;
    }
};
```

Here `softFold` is the smooth folding primitive from our previous modular synthesis library.

### **Parallel versus cascaded folding**

Parallel folding

Cascaded folding

Illustrative outputs from the proposed parallel and cascaded models, not measurements of original hardware.

We should expose both architectures independently in Studio Lab.

# **Part VI — Buchla 292 low-pass gate revisions**

## **16. Optical memory model**

A vactrol consists of a light-emitting element and a light-dependent resistor.

The resistance changes with illumination and retains a history of previous excitation.

A two-state approximation:

\\[ L=wL_f+(1-w)L_s \\]

\\[ R=K(L+\epsilon)^{-\gamma} \\]

### `vactrol.zig`

```zig
const std = @import("std");

pub const Vactrol = struct {
    fast: f64 = 0.0,
    slow: f64 = 0.0,

    fast_attack: f64 = 0.002,
    fast_release: f64 = 0.045,

    slow_attack: f64 = 0.025,
    slow_release: f64 = 0.6,

    fast_weight: f64 = 0.7,

    resistance_scale: f64 = 2000.0,
    exponent: f64 = 0.8,

    minimum_resistance: f64 = 200.0,
    maximum_resistance: f64 = 10e6,

    fn update(
        state: f64,
        target: f64,
        attack: f64,
        release: f64,
        dt: f64,
    ) f64 {
        const time =
            if (target > state)
                attack
            else
                release;

        return target +
            (state - target) *
            @exp(-dt / @max(time, 1e-6));
    }

    pub fn process(
        self: *Vactrol,
        illumination: f64,
        dt: f64,
    ) f64 {
        const light =
            @max(illumination, 0.0);

        self.fast = update(
            self.fast,
            light,
            self.fast_attack,
            self.fast_release,
            dt,
        );

        self.slow = update(
            self.slow,
            light,
            self.slow_attack,
            self.slow_release,
            dt,
        );

        const effective =
            self.fast * self.fast_weight +
            self.slow * (1.0 - self.fast_weight);

        const resistance =
            self.resistance_scale *
            std.math.pow(
                f64,
                effective + 1e-6,
                -self.exponent,
            );

        return std.math.clamp(
            resistance,
            self.minimum_resistance,
            self.maximum_resistance,
        );
    }
};
```

This provides two independent decay mechanisms, giving the optical element short-term response and longer-term memory.

## **17. Two-pole low-pass gate**

The DAFx 2013 Buchla model establishes that the combined gate mode has two noncoincident poles and resistance-dependent attenuation.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://dafx.de\&sz=32)

dafx.de



Our reduced implementation can therefore be more sophisticated than a single low-pass filter followed by a VCA.

```zig
pub const GateMode = enum {
    vca,
    lowpass,
    combined,
};

pub const OpticalGate292 = struct {
    optical: Vactrol = .{},

    state1: f64 = 0.0,
    state2: f64 = 0.0,

    capacitor1: f64 = 10e-9,
    capacitor2: f64 = 2.2e-9,

    load_resistance: f64 = 10_000.0,

    mode: GateMode = .combined,

    pub fn process(
        self: *OpticalGate292,
        input: f64,
        control: f64,
        sample_rate: f64,
    ) f64 {
        const dt = 1.0 / sample_rate;

        const resistance =
            self.optical.process(control, dt);

        const gain =
            self.load_resistance /
            (self.load_resistance + resistance);

        const tau1 =
            resistance * self.capacitor1;

        const tau2 =
            resistance * self.capacitor2;

        self.state1 =
            input +
            (self.state1 - input) *
            @exp(-dt / @max(tau1, 1e-9));

        self.state2 =
            self.state1 +
            (self.state2 - self.state1) *
            @exp(-dt / @max(tau2, 1e-9));

        return switch (self.mode) {
            .vca => input * gain,
            .lowpass => self.state2,
            .combined => self.state2 * gain,
        };
    }
};
```

This is a reduced two-pole surrogate. The capacitor and load values are illustrative, not transcribed from the original 292 schematic.

## **18. Early diode gate research**

The early diode version deserves a separate implementation.

A forward-biased diode has an approximate small-signal resistance:

\\[ r_d=\frac{nV_T}{I_D} \\]

A control current can therefore change the effective resistance of a signal-processing network.

```zig
pub fn diodeDynamicResistance(
    bias_current: f64,
    ideality: f64,
    temperature: f64,
) f64 {
    return ideality *
        thermalVoltage(temperature) /
        @max(bias_current, 1e-12);
}
```

The actual diode gate should be solved using its documented topology rather than simply replacing a vactrol with this resistance.

### **Proposed historical gate profiles**

| Profile         | Technology                                         |
| --------------- | -------------------------------------------------- |
| Gate 1970A      | Early diode-based architecture                     |
| Gate 1970B      | Later optical architecture                         |
| Gate 1977C      | Switchable optical gate                            |
| Gate Fast       | Modern electronic control                          |
| Gate Memory     | Extended optical persistence                       |
| Gate Percussion | Short excitation and natural damping               |
| Gate Material   | Physically inspired amplitude and brightness decay |

# **Part VII — Serge Universal Slope Generator**

## **19. Current-controlled integration**

The DUSG is one of the most important circuits to reconstruct because it can perform so many different musical functions.

Its fundamental operation is controlled charging and discharging:

\\[ C\frac{dV}{dt}=I \\]

For a fixed voltage excursion:

\\[ T\_{\mathrm{rise}}= \frac{C\Delta V}{I\_{\mathrm{rise}}} \\]

\\[ T\_{\mathrm{fall}}= \frac{C\Delta V}{I\_{\mathrm{fall}}} \\]

When cycling:

\\[ f= \frac1{T\_{\mathrm{rise}}+T\_{\mathrm{fall}}} \\]

## **20. Physical slope primitive**

```zig
pub const CurrentSlope = struct {
    voltage: f64 = 0.0,

    capacitance: f64 = 100e-9,

    rise_current: f64 = 10e-6,
    fall_current: f64 = 5e-6,

    pub fn process(
        self: *CurrentSlope,
        target: f64,
        dt: f64,
    ) f64 {
        const delta =
            target - self.voltage;

        const current =
            if (delta >= 0.0)
                self.rise_current
            else
                self.fall_current;

        const step =
            @max(current, 0.0) * dt /
            @max(self.capacitance, 1e-15);

        self.voltage +=
            @max(-step, @min(step, delta));

        return self.voltage;
    }
};
```

Unlike the earlier normalized envelope generator, this primitive operates in actual virtual volts, amperes and farads.

## **21. Voltage-controlled rise and fall**

```zig
pub fn modulatedCurrent(
    reference: f64,
    control_voltage: f64,
    sensitivity: f64,
) f64 {
    const exponent =
        @max(-20.0,
            @min(20.0,
                control_voltage * sensitivity));

    return reference * @exp2(exponent);
}
```

Connect separate exponential converters to the rise and fall currents.

This allows audio-rate modulation of slope, oscillation frequency and envelope duration.

## **22. Slope-based module collection**

| Module               | Construction                        |
| -------------------- | ----------------------------------- |
| Slew limiter         | Follow an external voltage          |
| AD envelope          | Rise to threshold, then fall        |
| AR envelope          | Follow gate voltage                 |
| Cycling oscillator   | Alternate upper/lower thresholds    |
| Pulse delay          | Trigger when rise completes         |
| Clock divider        | Respond only after cycle completion |
| Burst generator      | Count completed cycles              |
| Envelope follower    | Rectifier and asymmetric slope      |
| Portamento           | Pitch voltage through slew          |
| Waveshaper           | Audio-rate slew limiting            |
| Frequency multiplier | Trigger and threshold network       |
| Quadrature generator | Coupled slope generators            |

These should all be derived from the same current-integration kernel.

# **Part VIII — Buchla 257 voltage mathematics**

## **23. Analog computation as musical processing**

One of the most valuable aspects of vintage Buchla systems is their emphasis on mathematical control-voltage relationships.

A generalized voltage processor:

\\[ V_o=aV_1+bV_2+cV_1V_2+d \\]

We can construct multiplication, scaling, offset, crossfading, inversion and nonlinear modulation from this expression.

```zig
pub const VoltageProcessor = struct {
    gain_a: f64 = 1.0,
    gain_b: f64 = 0.0,

    product_gain: f64 = 0.0,
    offset: f64 = 0.0,

    pub fn process(
        self: VoltageProcessor,
        a: f64,
        b: f64,
    ) f64 {
        return self.gain_a * a +
            self.gain_b * b +
            self.product_gain * a * b +
            self.offset;
    }
};
```

## **24. Gilbert-cell multiplier**

A reduced transistor multiplier can be represented by:

\\[ I_o= I_T \tanh\left(\frac{V_x}{2V_T}\right) \tanh\left(\frac{V_y}{2V_T}\right) \\]

```zig
const std = @import("std");

pub fn gilbertMultiplier(
    x: f64,
    y: f64,
    tail_current: f64,
    temperature: f64,
) f64 {
    const scale =
        2.0 * thermalVoltage(temperature);

    return tail_current *
        std.math.tanh(x / scale) *
        std.math.tanh(y / scale);
}
```

At small input amplitudes, the circuit behaves approximately as a multiplier. At larger amplitudes, it transitions into nonlinear switching behavior.

This creates an interesting continuum between ring modulation, amplitude modulation and harmonic generation.

# **Part IX — Serge Smooth and Stepped Generator**

## **25. Coupled analog control processes**

The Smooth and Stepped Generator is particularly valuable for creating complex voltage relationships.

Our inspired implementation should expose:

- A continuously slewed voltage.
- A clocked voltage-memory output.
- A comparison output.
- Coupling between smooth and stepped signals.
- External sampling and hold controls.

```zig
pub const SmoothStepped = struct {
    smooth: CurrentSlope = .{},

    stepped: f64 = 0.0,

    previous_clock: bool = false,

    pub const Outputs = struct {
        smooth: f64,
        stepped: f64,
        compare: bool,
    };

    pub fn process(
        self: *SmoothStepped,
        input: f64,
        clock: bool,
        dt: f64,
    ) Outputs {
        const continuous =
            self.smooth.process(input, dt);

        if (clock and !self.previous_clock)
            self.stepped = continuous;

        self.previous_clock = clock;

        return .{
            .smooth = continuous,
            .stepped = self.stepped,
            .compare =
                continuous > self.stepped,
        };
    }
};
```

This is an original functional interpretation, not a schematic-derived Serge SSG model.

### **Experimental applications**

| Patch                    | Result                         |
| ------------------------ | ------------------------------ |
| Noise → smooth generator | Slowly evolving random voltage |
| Smooth → stepped         | Quantized random modulation    |
| Comparator → clock       | Self-generated events          |
| Stepped → oscillator     | Irregular melodic movement     |
| Oscillator → smooth      | Nonlinear waveform processing  |
| Smooth → rise current    | Recursive modulation           |
| Stepped → filter         | Random timbral sequencing      |

# **Part X — Analog shift registers**

## **26. Clocked voltage memory**

Before digital memory became inexpensive, analog voltage-storage circuits could retain a series of sampled voltages.

This enables a musical canon: each output reproduces a previous voltage from the input sequence.

```zig
pub fn AnalogShiftRegister(
    comptime Stages: usize,
) type {
    if (Stages == 0)
        @compileError("Empty shift register");

    return struct {
        const Self = @This();

        voltages: [Stages]f64 =
            [_]f64{0.0} ** Stages,

        previous_clock: bool = false,

        leakage_tau: f64 = 120.0,
        transfer_gain: f64 = 0.999,

        pub fn process(
            self: *Self,
            input: f64,
            clock: bool,
            dt: f64,
        ) [Stages]f64 {
            const leakage =
                @exp(-dt /
                    @max(self.leakage_tau, 1e-6));

            for (&self.voltages) |*v|
                v.* *= leakage;

            if (clock and !self.previous_clock) {
                var i: usize = Stages - 1;

                while (i > 0) : (i -= 1) {
                    self.voltages[i] =
                        self.voltages[i - 1] *
                        self.transfer_gain;
                }

                self.voltages[0] = input;
            }

            self.previous_clock = clock;

            return self.voltages;
        }
    };
}
```

The leakage and transfer losses introduce analog-style voltage degradation.

For musical pitch applications, a precision mode should disable these imperfections.

# **Part XI — Buchla 208 Music Easel random generator**

## **27. Correlated pseudorandom voltage generation**

The archived 208 random circuit provides four related pseudorandom outputs from one clock source.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.fluxmonkey.com\&sz=32)

buchla fan



Instead of generating four independent random numbers, we can derive them from different portions of one evolving binary state.

```zig
pub const EaselRandom = struct {
    state: u16 = 0xACE1,

    pub fn clock(
        self: *EaselRandom,
    ) [4]f64 {
        if (self.state == 0)
            self.state = 1;

        const feedback =
            (
                self.state ^
                (self.state >> 2) ^
                (self.state >> 3) ^
                (self.state >> 5)
            ) & 1;

        self.state =
            (self.state >> 1) |
            (feedback << 15);

        var output: [4]f64 = undefined;

        for (&output, 0..) |*v, i| {
            const shift: u4 =
                @intCast(i * 3);

            const bits =
                (self.state >> shift) & 0xF;

            v.* =
                @as(f64, @floatFromInt(bits)) /
                15.0 * 10.0;
        }

        return output;
    }
};
```

The overlapping bit windows introduce relationships between outputs.

This is an original LFSR-based approximation. The original CMOS logic and resistor-weighted voltage conversion still need to be reconstructed.

# **Part XII — Buchla 194 fixed filter bank**

## **28. An unusual early spectral processor**

The archived 194 implementation describes four frequency regions:

| Output   | Nominal region |
| -------- | -------------- |
| Low      | Below 200 Hz   |
| Low-mid  | 200–900 Hz     |
| High-mid | 900 Hz–4 kHz   |
| High     | Above 4 kHz    |

[image](https://www.google.com/s2/favicons?domain=https://fluxmonkey.com\&sz=32)

buchla fan

For a first prototype, we can create complementary bands from three one-pole filters.

```zig
pub const FixedBank194 = struct {
    states: [3]f64 = .{ 0, 0, 0 },

    coefficients: [3]f64 = .{ 0, 0, 0 },

    pub fn prepare(
        self: *FixedBank194,
        sample_rate: f64,
    ) void {
        const frequencies =
            [3]f64{ 200.0, 900.0, 4000.0 };

        for (
            &self.coefficients,
            frequencies,
        ) |*a, frequency| {
            a.* = @exp(
                -6.283185307179586 *
                frequency / sample_rate,
            );
        }
    }

    pub fn process(
        self: *FixedBank194,
        input: f64,
    ) [4]f64 {
        for (
            &self.states,
            self.coefficients,
        ) |*state, a| {
            state.* =
                input +
                a * (state.* - input);
        }

        return .{
            self.states[0],

            self.states[1] -
                self.states[0],

            self.states[2] -
                self.states[1],

            input - self.states[2],
        };
    }
};
```

The four outputs sum to the original input, making this an especially useful processing primitive.

However, this complementary architecture does not reproduce the actual transistor filter responses of the 194.

# **Part XIII — Serge Resonant Equalizer**

## **29. Interacting spectral resonances**

The Serge Resonant EQ should be approached as a creative resonant instrument rather than an ordinary graphic equalizer.

A useful initial architecture consists of multiple resonators with adjustable excitation, damping and cross-coupling.

\\[ \ddot{x_i} +2\gamma_i\dot{x_i} +\omega_i^2x_i = b_iu+\sum_jK\_{ij}x_j \\]

Where \\(K\_{ij}\\) controls interaction between resonant modes.

For the initial stable implementation, use independent resonators from our previous MEGA Modular library.

```zig
pub fn ResonantEQ(comptime Bands: usize) type {
    return struct {
        const Self = @This();

        modes: [Bands]Resonator =
            [_]Resonator{.{}} ** Bands,

        levels: [Bands]f64 =
            [_]f64{0.0} ** Bands,

        dry_gain: f64 = 1.0,

        pub fn process(
            self: *Self,
            input: f64,
        ) f64 {
            var output =
                input * self.dry_gain;

            for (
                &self.modes,
                self.levels,
            ) |*mode, level| {
                output +=
                    mode.process(input) * level;
            }

            return output;
        }
    };
}
```

This is an original parallel resonant equalizer. The coupled network and exact Serge circuit remain future research.

### **Experimental extensions**

| Mode          | Behavior                           |
| ------------- | ---------------------------------- |
| Resonant EQ   | Independent spectral boosts        |
| Resonant Comb | Harmonically spaced resonances     |
| Undertone EQ  | Subharmonic frequency distribution |
| Chord EQ      | Musical chord tuning               |
| Formant EQ    | Vocal-like resonance clusters      |
| Coupled EQ    | Interacting resonators             |
| Feedback EQ   | Recursive spectral excitation      |
| Spatial EQ    | Independent resonance positioning  |

# **Part XIV — Circuit-level simulation infrastructure**

## **30. Modified nodal analysis**

To progress from these reduced models to actual circuit reconstruction, we need a general circuit representation.

For a discretized electrical network:

\\[ \mathbf A\mathbf x=\mathbf b \\]

For nonlinear devices:

\\[ \mathbf F(\mathbf x)=0 \\]

Use Newton iteration:

\\[ \mathbf J(\mathbf x_k) \Delta\mathbf x=-\mathbf F(\mathbf x_k) \\]

\\[ \mathbf x\_{k+1}= \mathbf x_k+\lambda\Delta\mathbf x \\]

Where \\(\lambda\\) is a damping factor.

## **31. Capacitor companion model**

Using backward Euler:

\\[ I_C[n]= C\frac{V[n]-V[n-1]}{\Delta t} \\]

This can be represented by a conductance:

\\[ G_C=\frac C{\Delta t} \\]

And a history-dependent current source.

```zig
pub const Capacitor = struct {
    capacitance: f64,
    previous_voltage: f64 = 0.0,

    pub const Companion = struct {
        conductance: f64,
        history_current: f64,
    };

    pub fn companion(
        self: Capacitor,
        dt: f64,
    ) Companion {
        const g =
            self.capacitance /
            @max(dt, 1e-15);

        return .{
            .conductance = g,

            .history_current =
                -g * self.previous_voltage,
        };
    }

    pub fn commit(
        self: *Capacitor,
        voltage: f64,
    ) void {
        self.previous_voltage = voltage;
    }
};
```

The capacitor state should only be committed after the nonlinear circuit solve has successfully completed.

## **32. Nonlinear diode stamping**

For a diode between two circuit nodes, linearize its current around the current Newton estimate:

\\[ I_D(V)\approx G_DV+I\_{\mathrm{eq}} \\]

\\[ I\_{\mathrm{eq}}=I_D(V_k)-G_DV_k \\]

```zig
pub const DiodeCompanion = struct {
    conductance: f64,
    equivalent_current: f64,
};

pub fn linearizeDiode(
    diode: Junction,
    voltage: f64,
) DiodeCompanion {
    const evaluation =
        diode.evaluate(voltage);

    return .{
        .conductance =
            evaluation.conductance,

        .equivalent_current =
            evaluation.current -
            evaluation.conductance * voltage,
    };
}
```

These primitives allow us to begin assembling circuit-specific residuals and Jacobians.

## **33. Circuit solver requirements**

| Requirement         | Implementation                            |
| ------------------- | ----------------------------------------- |
| Linear resistors    | Conductance stamping                      |
| Capacitors          | BE or trapezoidal companion models        |
| Inductors           | Current-state companion models            |
| Voltage sources     | Additional MNA unknowns                   |
| Diodes              | Nonlinear residual and derivative         |
| Transistors         | Multi-terminal Jacobian                   |
| Op-amps             | Controlled sources and dynamic states     |
| Comparators         | Hybrid switching events                   |
| Optical devices     | Coupled optical/electrical state          |
| Switches            | Conductance or topology changes           |
| Newton solver       | Bounded damped iterations                 |
| Convergence failure | Retain valid state and report diagnostics |
| Oversampling        | Configurable circuit substeps             |
| Optimization        | Specialized sparse matrix structures      |

For small fixed-topology circuits, we should eventually generate specialized Zig equations rather than solving a general dense matrix for every audio sample.

# **Part XV — Vintage analog imperfections**

## **34. Component variation**

The virtual instrument should preserve the individual identity of its circuit components.

A resistor nominally rated at 100 kΩ with a 5% tolerance might be assigned a fixed manufacturing deviation:

\\[ R=R_0(1+\epsilon) \\]

Temperature adds another component:

\\[ R(T)=R_0[1+\alpha(T-T_0)] \\]

```zig
pub const VintageResistor = struct {
    nominal: f64 = 100_000.0,

    manufacturing_error: f64 = 0.0,

    temperature_coefficient: f64 = 100e-6,

    reference_temperature: f64 = 298.15,

    pub fn resistance(
        self: VintageResistor,
        temperature: f64,
    ) f64 {
        return @max(
            1e-6,

            self.nominal *
            (1.0 + self.manufacturing_error) *
            (
                1.0 +
                self.temperature_coefficient *
                (
                    temperature -
                    self.reference_temperature
                )
            ),
        );
    }
};
```

Manufacturing errors should be generated once per virtual module and saved with its state, not randomized every sample.

## **35. Thermal resistor noise**

The Johnson–Nyquist noise relationship is:

\\[ V\_{\mathrm{RMS}}= \sqrt{4k_BTRB} \\]

Where \\(B\\) is the effective noise bandwidth.

```zig
pub fn resistorNoiseRms(
    resistance: f64,
    temperature: f64,
    bandwidth: f64,
) f64 {
    return @sqrt(
        4.0 * boltzmann *
        @max(temperature, 0.0) *
        @max(resistance, 0.0) *
        @max(bandwidth, 0.0),
    );
}
```

A physical noise implementation must account for the actual circuit bandwidth and noise transfer function.

### **Additional vintage behavior**

| Imperfection          | Modeling technique                  |
| --------------------- | ----------------------------------- |
| Resistor tolerance    | Fixed component deviation           |
| Capacitor tolerance   | Fixed capacitance deviation         |
| Capacitor leakage     | Parallel conductance                |
| Dielectric absorption | Multiple RC memory branches         |
| Transistor mismatch   | Junction parameter variation        |
| Thermal drift         | Temperature-dependent equations     |
| Power-supply ripple   | Periodic rail modulation            |
| Hum                   | Coupled mains-frequency signal      |
| Flicker noise         | Low-frequency stochastic process    |
| Shot noise            | Current-dependent noise             |
| Optical aging         | Slow sensitivity variation          |
| Contact resistance    | Variable patch connection impedance |
| Ground leakage        | Coupled reference nodes             |
| Clock feedthrough     | Switching-related signal injection  |

These characteristics should be optional. A pristine mathematical circuit can be just as useful as an imperfect historical model.

# **Part XVI — Rare modules requiring further archival research**

## **36. The genuinely difficult-to-find Buchla circuits**

The historical archive specifically identifies several modules for which documentation remains incomplete.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.fluxmonkey.com\&sz=32)

Historic Buchla



| Model                        | Research challenge              | Proposed starting point               |
| ---------------------------- | ------------------------------- | ------------------------------------- |
| 117 Dual Proximity Detector  | Sensor circuitry                | Capacitive proximity model            |
| 155 Dual Integrator          | Original integration network    | Voltage-controlled integration        |
| 157 Control Voltage Inverter | Missing circuit details         | Precision analog inversion            |
| 172 Dual Signal Leveler      | Original dynamics topology      | Analog gain control                   |
| 176 Dual Hiss Cutter         | Original detector and filtering | Frequency-dependent noise suppression |

These are particularly interesting preservation targets.

### **Additional unusual Buchla-inspired modules**

| Module                    | Native technology                  |
| ------------------------- | ---------------------------------- |
| 132 Waveform Synthesizer  | Programmable nonlinear shaping     |
| 148 Harmonic Generator    | Harmonic signal generation         |
| 195 Octave Formant Filter | Octave-related spectral processing |
| 196 Phase Shifter         | Vintage allpass networks           |
| 221 Kinesthetic Input     | Physical gesture simulation        |
| 242 Programmable Pulser   | Complex timing relationships       |
| 248 MARF                  | Arbitrary voltage trajectories     |
| 256 Voltage Processor     | Nonlinear control mapping          |
| 257 Voltage Mathematics   | Analog computation                 |
| 266 Source of Uncertainty | Multiple stochastic distributions  |
| 296 Spectral Processor    | Independent spectral control       |

For the undocumented modules, we should clearly distinguish historical facts from our own speculative reconstructions.

# **Part XVII — Studio Lab circuit designer**

## **37. Build custom vintage electronics inside the DAW**

The circuit designer should expose electrical terminals separately from ordinary audio and CV ports.

```plaintext
Circuit schematic
       │
       ▼
Electrical netlist
       │
       ▼
Topology validation
       │
       ▼
Modified nodal analysis
       │
       ▼
Nonlinear equation generation
       │
       ├── Offline SPICE reference
       ├── Native numerical solver
       └── Specialized Zig generation
                    │
                    ▼
             Studio Lab module
```

### **Electrical component registry**

```zig
pub const ComponentKind = enum {
    resistor,
    capacitor,
    inductor,

    diode,
    bjt_npn,
    bjt_pnp,
    jfet,
    mosfet,

    ota,
    opamp,
    comparator,

    vactrol,
    transformer,

    voltage_source,
    current_source,

    switch_device,
    potentiometer,
};
```

### **Circuit metadata**

```zig
pub const HistoricalCircuit = struct {
    manufacturer: []const u8,
    model: []const u8,
    revision: []const u8,

    year: ?u16,

    schematic_reference: []const u8,

    accuracy: enum {
        inspired,
        documented,
        circuit_modeled,
        spice_validated,
        hardware_calibrated,
    },

    temperature_kelvin: f64 = 298.15,

    oversampling: u8 = 4,

    maximum_solver_iterations: u8 = 12,
};
```

Every factory vintage module should carry this metadata.

Users could select different historical revisions, inspect the schematic and see exactly which parts of the model are documented and which remain approximations.

# **Part XVIII — Original West Coast factory instruments**

## **38. Complete synthesizer collection**

| Instrument            | Architecture                                          |
| --------------------- | ----------------------------------------------------- |
| Electric Box 1966     | Early discrete oscillator, voltage processor and gate |
| Electric Box 1970     | 258-inspired oscillator and early diode gate          |
| Electric Box 1977     | Parallel wavefolder and optical gate                  |
| Paperface Laboratory  | Serge-inspired slope and waveshaping                  |
| Analog Mathematics    | Voltage multipliers and nonlinear functions           |
| Optical Organism      | Interacting vactrol gates and random voltages         |
| Uncertainty Machine   | Correlated stochastic modulation                      |
| Spectral Electric Box | Programmable filter banks                             |
| Voltage Memory        | Analog shift registers and sequencing                 |
| Thermal Oscillator    | Temperature-dependent transistor synthesis            |
| Complex Percussion    | Parallel and cascaded wavefolding                     |
| Resonant Laboratory   | Interacting analog resonances                         |
| Easel Experimental    | Complex oscillator, pulser and random logic           |
| MARF Composer         | Programmable voltage and timing functions             |
| West Coast Universal  | Fully editable Studio Lab instrument                  |

## **39. Experimental factory patches**

| Patch                   | Circuit combination                                |
| ----------------------- | -------------------------------------------------- |
| Detroit Electric Box    | 158 oscillator → parallel folder → optical gate    |
| Paperface Acid          | DUSG → complex oscillator → diode ladder           |
| Neon Easel              | Gas oscillator → wave multiplier → random gate     |
| Undertone West          | Trautonium divider → optical gate                  |
| Electronic Insects      | High-rate slope modulation and nonlinear folding   |
| Cosmic MARF             | Arbitrary functions → resonator bank               |
| Thermal Drift           | Heated transistor pair → frequency modulation      |
| Analog Counterpoint     | Shift register → three oscillator voices           |
| Optical Dub             | Optical gate → tape feedback → spring              |
| Serge Feedback Organism | Smooth/stepped modulation and resonant EQ          |
| Warehouse Voltage       | Random clock → nonlinear voltage mathematics       |
| 1970 Percussion         | Diode gate and resonant excitation                 |
| Forgotten Frequencies   | Fixed filter bank and frequency shifting           |
| Electric Mathematics    | Gilbert multiplier and differential equations      |
| Detroit Uncertainty     | Correlated random voltages and harmonic sequencing |

# **Part XIX — Native Zig repository architecture**

```plaintext
packages/
├── dsp-circuit/
│   ├── constants.zig
│   ├── semiconductor.zig
│   ├── resistor.zig
│   ├── capacitor.zig
│   ├── inductor.zig
│   ├── diode.zig
│   ├── bjt.zig
│   ├── jfet.zig
│   ├── ota.zig
│   ├── opamp.zig
│   ├── comparator.zig
│   ├── vactrol.zig
│   ├── thermal.zig
│   ├── noise.zig
│   ├── mna.zig
│   ├── jacobian.zig
│   ├── newton.zig
│   └── netlist.zig
│
└── mega-west-coast/
    ├── src/
    │   ├── buchla100/
    │   │   ├── gate110.zig
    │   │   ├── ring111.zig
    │   │   ├── waveform132.zig
    │   │   ├── pulse140.zig
    │   │   ├── square144.zig
    │   │   ├── harmonic148.zig
    │   │   ├── integrator155.zig
    │   │   ├── voltage156.zig
    │   │   ├── oscillator158.zig
    │   │   ├── noise160.zig
    │   │   ├── random165.zig
    │   │   ├── envelope180.zig
    │   │   ├── filter194.zig
    │   │   └── formant195.zig
    │   │
    │   ├── buchla200/
    │   │   ├── easel208.zig
    │   │   ├── pulser242.zig
    │   │   ├── marf248.zig
    │   │   ├── voltage257.zig
    │   │   ├── oscillator258.zig
    │   │   ├── complex259.zig
    │   │   ├── parallel_folder.zig
    │   │   ├── uncertainty266.zig
    │   │   ├── function281.zig
    │   │   ├── diode_gate292.zig
    │   │   ├── optical_gate292.zig
    │   │   └── spectral296.zig
    │   │
    │   ├── serge/
    │   │   ├── nto.zig
    │   │   ├── pco.zig
    │   │   ├── dusg.zig
    │   │   ├── wave_multipliers.zig
    │   │   ├── triple_waveshaper.zig
    │   │   ├── smooth_stepped.zig
    │   │   ├── vcfq.zig
    │   │   ├── resonant_eq.zig
    │   │   ├── analog_shift_register.zig
    │   │   └── wilson_delay.zig
    │   │
    │   ├── vintage/
    │   │   ├── tolerances.zig
    │   │   ├── power_supply.zig
    │   │   ├── thermal_drift.zig
    │   │   ├── transistor_matching.zig
    │   │   └── component_aging.zig
    │   │
    │   └── integration/
    │       ├── primitive_registry.zig
    │       ├── circuit_editor.zig
    │       ├── studio_lab.zig
    │       └── clap.zig
    │
    ├── reference/
    │   ├── schematics/
    │   ├── patents/
    │   ├── datasheets/
    │   ├── manuals/
    │   └── research-papers/
    │
    ├── netlists/
    ├── spice-validation/
    ├── measurements/
    ├── factory-patches/
    ├── tests/
    └── benchmarks/
```

# **Part XX — Professional circuit validation**

## **40. Testing requirements**

| Test                  | Acceptance criterion                 |
| --------------------- | ------------------------------------ |
| Diode current         | Match analytical Shockley curve      |
| Diode derivative      | Match numerical differentiation      |
| BJT terminal currents | Satisfy Kirchhoff's current law      |
| Capacitor charging    | Match analytical RC response         |
| Exponential converter | Correct octave scaling               |
| Thermal model         | Stable warm-up behavior              |
| Oscillator            | Correct pitch across supported range |
| Sine shaper           | Quantified harmonic distortion       |
| Parallel folder       | Match reference transfer curve       |
| Cascaded folder       | Match individual stage responses     |
| ADAA                  | Reduced aliasing versus raw folding  |
| Optical gate          | Correct measured attack and decay    |
| Diode gate            | Correct current-dependent response   |
| Slope generator       | Correct current-to-time relationship |
| Shift register        | Correct clocked voltage storage      |
| Random generator      | Deterministic seeded operation       |
| Fixed filter bank     | Correct frequency response           |
| Nonlinear solver      | Bounded convergence behavior         |
| Real-time execution   | No callback allocations              |

### **Example Zig tests**

```zig
const std = @import("std");

test "thermal voltage at room temperature" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 0.02569),
        thermalVoltage(298.15),
        0.00002,
    );
}

test "exponential converter octave scaling" {
    const converter = ExponentialConverter{};

    const a = converter.current(0.0);
    const b = converter.current(1.2);

    try std.testing.expectApproxEqAbs(
        @as(f64, 2.0),
        b / a,
        1e-9,
    );
}

test "transistor current conservation" {
    const transistor = BJT{};

    const i = transistor.evaluate(
        5.0, 0.65, 0.0,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        i.collector + i.base + i.emitter,
        1e-12,
    );
}

test "folding cell antiderivative" {
    const x: f64 = 0.8;
    const threshold: f64 = 0.3;
    const h: f64 = 1e-6;

    const derivative =
        (
            cellIntegral(x + h, threshold) -
            cellIntegral(x - h, threshold)
        ) / (2.0 * h);

    try std.testing.expectApproxEqAbs(
        foldingCell(x, threshold),
        derivative,
        1e-6,
    );
}
```

# **Part XXI — Research and implementation roadmap**

## **41. Development phases**

| Phase | Deliverable                                 | Priority |
| ----- | ------------------------------------------- | -------- |
| 1     | Semiconductor and passive component library | P0       |
| 2     | Exponential converter and thermal models    | P0       |
| 3     | Current-controlled oscillator cores         | P0       |
| 4     | Buchla 158 and 258 research models          | P0       |
| 5     | Buchla 259 parallel folding circuit         | P0       |
| 6     | Serge cascaded wave multipliers             | P0       |
| 7     | Optical and diode low-pass gates            | P0       |
| 8     | DUSG current-controlled slope               | P0       |
| 9     | Voltage mathematics and analog memory       | P1       |
| 10    | Music Easel random logic                    | P1       |
| 11    | Fixed and resonant filter banks             | P1       |
| 12    | Original schematic transcription            | P1       |
| 13    | SPICE validation and parameter fitting      | P1       |
| 14    | Specialized circuit code generation         | P2       |
| 15    | Studio Lab schematic editor                 | P2       |
| 16    | Hardware measurement and calibration        | Ongoing  |

## **42. Historical reconstruction policy**

We should maintain separate versions of each module:

| Edition      | Purpose                                           |
| ------------ | ------------------------------------------------- |
| Heritage     | Historically documented circuit revision          |
| Precision    | Idealized circuit without component imperfections |
| Extended     | Original topology with expanded modulation        |
| Experimental | New combinations of vintage circuits              |
| Laboratory   | Fully editable electrical components              |

For example, our 259-inspired oscillator could offer the original-style parallel folder, a precision mathematical folder and an experimental hybrid that places Serge folding stages inside each parallel branch.

That is where this project becomes more than preservation.

**Implementation status:** The code above is original, uncompiled Zig prototype material. I verified several important Buchla circuit revisions and located relevant original schematics and academic models. I have not yet transcribed complete schematics into executable netlists, verified the Serge circuit revisions individually, or performed SPICE and hardware comparisons. The component defaults, transfer coefficients and experimental extensions are proposed engineering choices. Historical documents and third-party code also require licensing review before commercial distribution.

# **Next vintage research collection — Forgotten Digital Synthesizers**

There is another enormous collection of rare electronic instruments that would complement these West Coast circuits perfectly.

| Instrument                     | Unusual technology                       |
| ------------------------------ | ---------------------------------------- |
| Buchla 400                     | Computer-assisted electronic synthesis   |
| Buchla 700                     | Digital waveshaping                      |
| Crumar GDS                     | Large digital oscillator banks           |
| Digital Keyboards Synergy      | Programmable additive synthesis          |
| Con Brio ADS 100/200           | Early digital synthesis workstation      |
| RMI Harmonic Synthesizer       | Early digital additive synthesis         |
| RMI Keyboard Computer          | Digital waveform generation              |
| Technos Acxel                  | Editable harmonic resynthesis            |
| New England Digital Synclavier | Digital FM and additive synthesis        |
| PPG Wavecomputer 360           | Early wavetable synthesis                |
| PPG Wave 2                     | Digital oscillators and analog filtering |
| Fairlight CMI                  | Graphical synthesis and sampling         |
| E-mu Emulator I                | Early digital sampling                   |
| E-mu Audity                    | Rare hybrid synthesis architecture       |
| Casio VZ                       | Interactive phase distortion             |
| Yamaha GS1                     | Early commercial FM synthesis            |
| Yamaha DX1                     | Advanced FM performance architecture     |
| Yamaha FVX-1                   | Advanced FM tone generation              |
| Kawai K5                       | Additive synthesis                       |
| Kawai K5000                    | Advanced harmonic synthesis              |
| Seiko DS-250                   | Digital additive synthesis               |
| Seiko DS-310                   | Programmable harmonic generation         |
| Bell Labs Digital Synthesizer  | Large-scale computer synthesis           |
| IRCAM 4X                       | Real-time programmable digital audio     |
| IRCAM 4i                       | Experimental digital signal processing   |
| EMS MUSYS                      | Computer-assisted synthesis              |
| Sal-Mar Construction           | Interactive electronic composition       |

Many of these instruments offer synthesis architectures that remain unusual even by modern standards.

I would develop them into **MEGA Digital Archaeology**, with native Zig implementations of early digital oscillator banks, programmable harmonic processors, fixed-point arithmetic, digital waveshaping, optical interfaces, graphical resynthesis and vintage converter models.

Combined with MEGA Antiquity, MEGA West Coast and Studio Lab, we could build an editable software museum of electronic music technology spanning more than a century.