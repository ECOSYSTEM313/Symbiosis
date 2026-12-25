# **MEGA Drive — Distortion, Overdrive & Amplifier Modeling in Zig**

The next major component of our native Zig audio workstation should be a comprehensive **nonlinear audio processing and amplifier modeling library**.

Rather than building a collection of simple waveshapers with different presets, we should model the individual electrical components, clipping circuits, amplifier stages, tone stacks, transformers, speakers and cabinet responses that give analog equipment its distinctive character.

This library can serve our modular rack, MEGA FM, MEGA Dynamics, MEGA EQ, analog synthesizers, guitar processing and standalone groovebox.

The objective is to develop four complementary processing families:

- **Vintage Drive:** Physically motivated models of classic distortion, fuzz and overdrive pedals.
- **Amplifier Lab:** Modular tube, transistor and hybrid amplifier circuits.
- **Modern Drive:** Multiband, spectral, digital and experimental distortion.
- **Cabinet Lab:** Speaker modeling, cabinet convolution, microphone placement and room simulation.

# **Part I — Master distortion and amplifier collection**

## **1. Classic overdrive pedals**

| Hardware inspiration   | Circuit characteristics                            | Proposed device   |
| ---------------------- | -------------------------------------------------- | ----------------- |
| Ibanez TS808           | Feedback diode clipping, midrange emphasis         | Green Drive       |
| Ibanez TS9             | Tube Screamer family with output-stage differences | Green Drive II    |
| Boss SD-1              | Asymmetric feedback clipping                       | Yellow Drive      |
| Boss OD-1              | Asymmetric overdrive                               | Vintage OD        |
| Boss BD-2 Blues Driver | Cascaded nonlinear amplifier stages                | Blue Drive        |
| Klon Centaur           | Clean/dirty blending, diode clipping               | Gold Drive        |
| Marshall Bluesbreaker  | Low-gain feedback clipping                         | British Drive     |
| Paul Cochrane Timmy    | Flexible bass and treble shaping                   | Transparent Drive |
| Fulltone OCD           | MOSFET-based clipping                              | MOS Drive         |
| DOD 250                | Op-amp amplification and shunt clipping            | Classic 250       |
| MXR Distortion+        | Germanium diode clipping                           | Germanium Drive   |
| Analogman King of Tone | Cascaded overdrive channels                        | Royal Drive       |
| Nobels ODR-1           | Broad tonal shaping                                | Natural Drive     |

## **2. Distortion pedals**

| Hardware inspiration     | Modeling direction                                         |
| ------------------------ | ---------------------------------------------------------- |
| Boss DS-1                | Amplifier stages, hard clipping and tone network           |
| Boss DS-2                | Switchable distortion and frequency shaping                |
| Pro Co RAT               | High-gain op-amp, diode clipping and low-pass tone control |
| Boss MT-2 Metal Zone     | Cascaded gain and active midrange EQ                       |
| Boss HM-2 Heavy Metal    | Distortion and aggressive resonant EQ                      |
| MXR Distortion III       | Amplifier and clipping stages                              |
| Marshall Guv'nor         | High-gain clipping and three-band EQ                       |
| Mesa Boogie Throttle Box | High-gain amplifier-inspired distortion                    |
| Tech 21 SansAmp          | Analog amplifier and speaker-response approximation        |
| Diezel VH4 pedal         | Cascaded high-gain preamp stages                           |
| Friedman BE-OD           | High-gain British amplifier voicing                        |

## **3. Fuzz pedals**

| Hardware inspiration                | Modeling direction                    |
| ----------------------------------- | ------------------------------------- |
| Dallas-Arbiter Fuzz Face            | Two-transistor feedback circuit       |
| Tone Bender MkII                    | Three-transistor fuzz                 |
| Tone Bender MkIII                   | Transistor fuzz and tone network      |
| Electro-Harmonix Big Muff Pi        | Cascaded transistor clipping stages   |
| Electro-Harmonix Green Russian Muff | Alternative gain and tone voicing     |
| Maestro FZ-1                        | Early germanium transistor fuzz       |
| Univox Super-Fuzz                   | Nonlinear octave generation           |
| Roger Mayer Octavia                 | Full-wave octave fuzz                 |
| Z.Vex Fuzz Factory                  | Adjustable bias and unstable feedback |
| Shin-ei Companion FY-2              | Aggressive transistor clipping        |
| Fender Blender                      | Octave fuzz and tone shaping          |
| Mosrite Fuzzrite                    | Cascaded transistor fuzz              |

## **4. Studio saturation and coloration**

These processors will be particularly useful for electronic music production.

| Reference                  | Processing concept                        |
| -------------------------- | ----------------------------------------- |
| Thermionic Culture Vulture | Triode and pentode saturation             |
| Elektron Analog Heat       | Multiple analog distortion characters     |
| Sherman Filterbank         | Nonlinear resonant filters and overdrive  |
| Elektrix Filter Factory    | Filter-based distortion                   |
| Soundtoys Decapitator      | Analog-inspired saturation                |
| Soundtoys Radiator         | Vintage amplifier coloration              |
| FabFilter Saturn 2         | Multiband saturation and modulation       |
| iZotope Trash              | Multiband waveshaping and convolution     |
| Ableton Roar               | Modular saturation and feedback           |
| Ableton Saturator          | Digital waveshaping                       |
| Reason Scream 4            | Multiple distortion algorithms            |
| Reason Osmium              | Modular multiband distortion              |
| D16 Devastor               | Filtered nonlinear processing             |
| D16 Redoptor               | Tube-inspired distortion                  |
| Native Instruments Driver  | Resonant filter distortion                |
| XLN Audio RC-20            | Noise, distortion and vintage degradation |

These are engineering reference families, not claims of exact circuit equivalence. Component choices and circuit revisions require individual verification.

# **Part II — Amplifier modeling collection**

## **5. Classic guitar amplifiers**

| Amplifier family           | Modeling priorities                                         |
| -------------------------- | ----------------------------------------------------------- |
| Fender Tweed Deluxe 5E3    | Cathode bias, interactive controls, power-stage compression |
| Fender Bassman 5F6-A       | Tube preamp, cathode follower, long-tail phase inverter     |
| Fender Twin Reverb AB763   | Clean headroom, tone stack, spring reverb                   |
| Fender Deluxe Reverb       | Smaller power stage and dynamic breakup                     |
| Marshall JTM45             | Early British tube architecture                             |
| Marshall Plexi 1959        | Cascaded and blended gain stages                            |
| Marshall JCM800 2203       | High-gain British preamp                                    |
| Marshall JCM900            | Hybrid high-gain architectures                              |
| Vox AC15                   | EL84 power stage and chime                                  |
| Vox AC30 Top Boost         | Interactive tone stack and power-stage saturation           |
| Orange OR120               | Distinctive gain and tone architecture                      |
| Orange Rockerverb          | Modern high-gain tube processing                            |
| Mesa Boogie Mark IIC+      | Cascaded gain and post-distortion EQ                        |
| Mesa Boogie Dual Rectifier | High gain, rectifier behavior and power supply              |
| Peavey 5150                | Cascaded high-gain preamp                                   |
| Soldano SLO-100            | High-gain tube stages                                       |
| Dumble Overdrive Special   | Cascaded overdrive and tone shaping                         |
| Hiwatt DR103               | High-headroom British amplifier                             |
| Roland JC-120              | Solid-state amplification and stereo chorus                 |
| Sunn Model T               | High-powered tube amplifier                                 |

## **6. Bass amplifier collection**

| Reference                 | Primary characteristics                      |
| ------------------------- | -------------------------------------------- |
| Ampeg SVT                 | Tube preamp and powerful tube output         |
| Ampeg B-15                | Vintage low-power tube coloration            |
| Fender Bassman            | Warm tube amplification                      |
| Gallien-Krueger 800RB     | Solid-state bass amplification               |
| Acoustic 360              | Vintage transistor bass amplification        |
| Orange AD200              | Tube bass saturation                         |
| Darkglass-style amplifier | Modern multiband bass distortion             |
| SansAmp Bass Driver       | Parallel clean and distorted bass processing |

## **7. Electronic music amplifier models**

We should also create amplifier models specifically for synthesizers, drum machines and line-level audio.

| Proposed device  | Character                                  |
| ---------------- | ------------------------------------------ |
| Detroit Preamp   | Discrete transistor saturation             |
| Acid Burner      | Diode clipping with resonant filtering     |
| Warehouse Amp    | Aggressive tube and transformer saturation |
| Electro Drive    | Frequency-selective MOSFET distortion      |
| Drum Console     | High-headroom transistor coloration        |
| Sub Destroyer    | Parallel bass harmonic generation          |
| Tape Channel     | Magnetic saturation and bandwidth shaping  |
| Digital Furnace  | Bit crushing, folding and aliasing         |
| Valve Master     | Gentle tube mastering saturation           |
| Feedback Reactor | Resonant nonlinear feedback                |

# **Part III — Master signal architecture**

## **8. Modular amplifier signal path**

Configurable amplifier architecture. Individual hardware designs use different stage orders and feedback paths.

Each stage should be replaceable. We could combine a Tube Screamer-inspired input circuit, a Fender tone stack, a Marshall-inspired power amplifier and a custom cabinet.

## **9. Modeling accuracy levels**

| Level | Technique                         | Application                    |
| ----- | --------------------------------- | ------------------------------ |
| 1     | Static waveshaping                | Low-cost effects               |
| 2     | Filtered waveshaping              | Pedal-style distortion         |
| 3     | Stateful nonlinear processing     | Dynamic saturation             |
| 4     | Reduced circuit equations         | Physical component modeling    |
| 5     | Wave digital filters              | Interconnected analog circuits |
| 6     | Nonlinear modified nodal analysis | Detailed circuit simulation    |
| 7     | Neural amplifier modeling         | Learned amplifier behavior     |
| 8     | Hybrid physical/neural            | Advanced hardware matching     |

We should support all eight approaches through a shared DSP architecture rather than insisting that every distortion use the same modeling technique.

# **Part IV — Fundamental nonlinear mathematics**

## **10. Universal waveshaping library**

A distortion is fundamentally a nonlinear transformation:

\\[ y=f(x) \\]

Unlike a linear amplifier, its gain depends on the instantaneous signal amplitude.

### **Core transfer functions**

| Algorithm           | Mathematical model                              |
| ------------------- | ----------------------------------------------- |
| Hard clipping       | \\(\operatorname{clamp}(x,-1,1)\\)              |
| Soft clipping       | \\(\tanh(x)\\)                                  |
| Arctangent          | \\(\frac{2}{\pi}\arctan(x)\\)                   |
| Rational saturation | \\(\frac{x}{1+\|x\|}\\)                         |
| Cubic saturation    | \\(x-x^3/3\\) within its operating range        |
| Exponential         | \\(\operatorname{sgn}(x)(1-e^{-\|x\|})\\)       |
| Asymmetric          | Different positive and negative transfer curves |
| Full rectification  | \\(\|x\|\\)                                     |
| Half rectification  | \\(\max(x,0)\\)                                 |
| Wavefolding         | Periodic reflection                             |
| Sine shaping        | \\(\sin(x)\\)                                   |
| Bit crushing        | Quantized amplitude                             |

## **11. Interactive nonlinear transfer laboratory**

### **MEGA Drive waveshaper laboratory**

Tube-style tanh

Drive

3.00×

DC bias

0.00

Wet mix

100%

Mathematical transfer and waveform demonstration, without oversampling or audio playback.

## **12. Native Zig waveshaper**

### `waveshaper.zig`

```zig
const std = @import("std");

pub const Shape = enum {
    clean,
    hard_clip,
    soft_clip,
    arctangent,
    rational,
    exponential,
    cubic,
    sine,
    foldback,
    full_rectifier,
    half_rectifier,
};

pub inline fn fold(x: f64) f64 {
    const p = (x + 1.0) * 0.25;
    const q = p - @floor(p);

    return 1.0 - 4.0 * @abs(q - 0.5);
}

pub inline fn process(
    x: f64,
    shape: Shape,
) f64 {
    return switch (shape) {
        .clean => x,

        .hard_clip =>
            std.math.clamp(x, -1.0, 1.0),

        .soft_clip =>
            std.math.tanh(x),

        .arctangent =>
            2.0 / std.math.pi *
            std.math.atan(x),

        .rational =>
            x / (1.0 + @abs(x)),

        .exponential =>
            if (x >= 0.0)
                1.0 - @exp(-x)
            else
                @exp(x) - 1.0,

        .cubic => blk: {
            const v = std.math.clamp(
                x, -1.0, 1.0,
            );

            break :blk
                1.5 * v - 0.5 * v * v * v;
        },

        .sine => @sin(x),

        .foldback => fold(x),

        .full_rectifier => @abs(x),

        .half_rectifier => @max(x, 0.0),
    };
}
```

These algorithms should be available as low-cost modules throughout the DAW.

# **Part V — Physical semiconductor models**

## **13. Diode clipping mathematics**

The Shockley diode equation is:

\\[ I_D=I_S \left( e^{V_D/(nV_T)}-1 \right) \\]

Where:

\\[ V_T=\frac{k_BT}{q} \\]

At approximately room temperature:

\\[ V_T\approx25.7\text{ mV} \\]

Unlike a hard clipper, a diode begins conducting progressively.

### **Typical diode families**

| Diode type | Approximate forward-voltage region | Character                   |
| ---------- | ---------------------------------- | --------------------------- |
| Germanium  | 0.2–0.4 V                          | Earlier conduction          |
| Schottky   | 0.2–0.5 V                          | Low-voltage clipping        |
| Silicon    | 0.5–0.8 V                          | Conventional pedal clipping |
| Red LED    | 1.5–2.0 V                          | Higher headroom             |
| Green LED  | 1.8–3.3 V                          | Higher clipping threshold   |
| Zener      | Device-dependent                   | Reverse-breakdown clipping  |

Forward voltage depends on current and temperature; these are illustrative operating ranges, not fixed clipping thresholds.

## **14. Native diode primitive**

### `diode.zig`

```zig
pub const Diode = struct {
    saturation_current: f64 = 2.0e-9,
    ideality: f64 = 1.8,
    temperature_kelvin: f64 = 298.15,

    pub const Evaluation = struct {
        current: f64,
        conductance: f64,
    };

    pub fn evaluate(
        self: Diode,
        voltage: f64,
    ) Evaluation {
        const vt =
            8.617333262e-5 *
            self.temperature_kelvin;

        const scale = self.ideality * vt;

        const u = voltage / scale;

        // Linear continuation avoids exponential
        // overflow while preserving the derivative.
        if (u > 40.0) {
            const e = @exp(@as(f64, 40.0));

            return .{
                .current =
                    self.saturation_current *
                    (e * (1.0 + u - 40.0) - 1.0),

                .conductance =
                    self.saturation_current *
                    e / scale,
            };
        }

        const e = @exp(u);

        return .{
            .current =
                self.saturation_current *
                (e - 1.0),

            .conductance =
                self.saturation_current *
                e / scale,
        };
    }
};
```

This primitive can be reused in distortion pedals, diode bridge compressors, diode ladders and wavefolders.

# **Part VI — Physically modeled diode clipping**

## **15. Antiparallel diode circuit**

Resistor-fed antiparallel diode clipping circuit.

Kirchhoff's current law gives:

\\[ \frac{V\_{\text{in}}-V_o}{R} = I\_{D1}(V_o)-I\_{D2}(-V_o) \\]

For identical diodes:

\\[ I\_{\text{pair}}= 2I_S\sinh \left( \frac{V_o}{nV_T} \right) \\]

This nonlinear equation can be solved numerically.

## **16. Bounded Newton diode solver**

### `diode_clipper.zig`

```zig
const Diode = @import("diode.zig").Diode;

pub const DiodeClipper = struct {
    positive: Diode = .{},
    negative: Diode = .{},

    resistance: f64 = 4700.0,

    previous: f64 = 0.0,
    failures: u64 = 0,

    pub fn process(
        self: *DiodeClipper,
        input: f64,
    ) f64 {
        const r = @max(self.resistance, 1.0);

        var low = @min(input, 0.0);
        var high = @max(input, 0.0);

        var y = @max(
            low,
            @min(high, self.previous),
        );

        for (0..32) |_| {
            const p = self.positive.evaluate(y);
            const n = self.negative.evaluate(-y);

            const residual =
                (y - input) / r +
                p.current - n.current;

            if (@abs(residual) < 1e-10 or
                high - low < 1e-10)
            {
                self.previous = y;
                return y;
            }

            if (residual > 0.0)
                high = y
            else
                low = y;

            const derivative =
                1.0 / r +
                p.conductance +
                n.conductance;

            const candidate =
                y - residual / derivative;

            // Safeguarded Newton iteration.
            y = if (candidate > low and
                candidate < high)
                candidate
            else
                0.5 * (low + high);
        }

        self.failures +%= 1;

        self.previous = 0.5 * (low + high);

        return self.previous;
    }
};
```

This is substantially more physically meaningful than simply applying `tanh()` to a signal.

It models a specific nonlinear electrical circuit under the assumption of finite inputs and valid diode parameters.

## **17. Diode clipping laboratory**

### **Physical diode clipping designer**

GermaniumSiliconLED

Series resistance

4.7 kΩ

Input voltage

3.0 V

Asymmetric germanium negative branch

Numerically solved static clipping curves using illustrative diode parameters, not measured component data.

# **Part VII — Feedback overdrive circuits**

## **18. Tube Screamer-inspired overdrive**

A Tube Screamer-style circuit differs fundamentally from a simple hard-clipping distortion.

The clipping diodes are placed in the amplifier feedback network. Frequency-dependent gain causes different portions of the audio spectrum to enter clipping at different levels.

A simplified small-signal non-inverting amplifier has:

\\[ A_v=1+\frac{R_f}{R_g} \\]

With a capacitor in the ground-side feedback branch:

\\[ Z_g(s)=R_g+\frac1{sC} \\]

\\[ H(s)=1+\frac{R_f}{Z_g(s)} \\]

The characteristic transition frequency is:

\\[ f_c=\frac1{2\pi R_gC} \\]

For illustrative values of 4.7 kΩ and 47 nF:

\\[ f_c\approx720.5\text{ Hz} \\]

This frequency-dependent gain is a major contributor to the familiar mid-focused overdrive character.

## **19. Nonlinear feedback amplifier**

Assuming an ideal op-amp and a resistive ground branch, the feedback current is:

\\[ I_f= \frac{V_o-V_i}{R_f} + I_D(V_o-V_i) \\]

The inverting node remains approximately equal to the input voltage.

Therefore:

\\[ I_f=\frac{V_i}{R_g} \\]

### `feedback_overdrive.zig`

```zig
const Diode = @import("diode.zig").Diode;

pub const FeedbackOverdrive = struct {
    diode: Diode = .{},

    feedback_resistance: f64 = 100000.0,
    ground_resistance: f64 = 4700.0,

    previous_drop: f64 = 0.0,

    pub fn process(
        self: *FeedbackOverdrive,
        input: f64,
    ) f64 {
        const rg = @max(
            self.ground_resistance, 1.0,
        );

        const rf = @max(
            self.feedback_resistance, 1.0,
        );

        const target_current = input / rg;

        const linear_drop =
            target_current * rf;

        var low = @min(0.0, linear_drop);
        var high = @max(0.0, linear_drop);

        var v = @max(
            low,
            @min(high, self.previous_drop),
        );

        for (0..32) |_| {
            const p = self.diode.evaluate(v);
            const n = self.diode.evaluate(-v);

            const residual =
                v / rf +
                p.current -
                n.current -
                target_current;

            if (@abs(residual) < 1e-10 or
                high - low < 1e-10)
                break;

            if (residual > 0.0)
                high = v
            else
                low = v;

            const derivative =
                1.0 / rf +
                p.conductance +
                n.conductance;

            const next =
                v - residual / derivative;

            v = if (next > low and next < high)
                next
            else
                0.5 * (low + high);
        }

        self.previous_drop = v;

        return input + v;
    }
};
```

This implements a resistive nonlinear feedback stage. The actual Tube Screamer circuit also requires its frequency-dependent feedback impedance, coupling capacitors, tone control, buffers and amplifier limits.

## **20. Asymmetric Boss-style clipping**

Asymmetric clipping can be modeled using different diode counts in each branch.

For \\(N\\) identical series diodes:

\\[ I_N(V)=I_S \left( e^{V/(NnV_T)}-1 \right) \\]

```zig
pub fn seriesDiodeCurrent(
    diode: Diode,
    voltage: f64,
    count: u8,
) Diode.Evaluation {
    const n: f64 = @floatFromInt(
        @max(count, 1),
    );

    const result = diode.evaluate(voltage / n);

    return .{
        .current = result.current,
        .conductance =
            result.conductance / n,
    };
}
```

One diode in the positive branch and two in the negative branch produces different clipping behavior in each polarity.

Asymmetric clipping generally introduces additional even-order harmonics and DC components.

# **Part VIII — Fuzz transistor modeling**

## **21. BJT transistor mathematics**

The Ebers–Moll model provides a useful starting point for bipolar transistor simulation.

For a simplified forward-active transistor:

\\[ I_C=I_S \left( e^{V\_{BE}/V_T}-1 \right) \\]

\\[ I_B\approx\frac{I_C}{\beta} \\]

\\[ I_E=I_C+I_B \\]

For a common-emitter amplifier:

\\[ V_C=V\_{CC}-R_CI_C \\]

A realistic fuzz circuit also needs transistor saturation, cutoff, reverse operation, emitter degeneration, bias interaction and coupling capacitors.

## **22. Reduced common-emitter fuzz stage**

### `transistor_stage.zig`

```zig
pub const TransistorStage = struct {
    supply: f64 = 9.0,

    collector_resistance: f64 = 10000.0,

    saturation_current: f64 = 1e-14,
    thermal_voltage: f64 = 0.02569,

    base_bias: f64 = 0.62,

    input_scale: f64 = 0.08,

    saturation_voltage: f64 = 0.15,

    pub fn collectorVoltage(
        self: *const TransistorStage,
        base_voltage: f64,
    ) f64 {
        const exponent = @max(
            -40.0,
            @min(
                40.0,
                base_voltage /
                    self.thermal_voltage,
            ),
        );

        const current =
            self.saturation_current *
            @max(@exp(exponent) - 1.0, 0.0);

        return @max(
            self.saturation_voltage,
            @min(
                self.supply,
                self.supply -
                    self.collector_resistance *
                    current,
            ),
        );
    }

    pub fn process(
        self: *const TransistorStage,
        input: f64,
    ) f64 {
        const dc =
            self.collectorVoltage(self.base_bias);

        const signal =
            self.collectorVoltage(
                self.base_bias +
                    input * self.input_scale,
            );

        return signal - dc;
    }
};
```

This is a reduced common-emitter stage with an idealized base drive and hard saturation boundary. It is not yet a complete Fuzz Face transistor network.

## **23. Fuzz Face modeling requirements**

The Fuzz Face should be one of our flagship circuit models because of its interactive behavior.

| Component               | Required behavior                      |
| ----------------------- | -------------------------------------- |
| Q1 transistor           | Input amplification and bias           |
| Q2 transistor           | Main nonlinear amplification           |
| Feedback resistor       | Interaction between transistor stages  |
| Input capacitor         | Frequency-dependent input response     |
| Emitter capacitor       | Frequency-dependent gain               |
| Fuzz potentiometer      | Variable emitter degeneration          |
| Volume potentiometer    | Output loading                         |
| Guitar pickup impedance | Interaction with source circuit        |
| Battery                 | Supply voltage and internal resistance |
| Germanium leakage       | Temperature-sensitive bias drift       |

A Fuzz Face can respond differently to a guitar pickup than to a buffered line-level source. Our virtual pedal should optionally model the source impedance instead of assuming an ideal voltage source.

## **24. Big Muff-inspired architecture**

```plaintext
Input transistor amplifier
           │
           ▼
Transistor clipping stage A
           │
           ▼
Transistor clipping stage B
           │
           ▼
Passive tone network
           │
           ▼
Output recovery amplifier
```

We can reuse the BJT stage and diode solver to develop this model, but the two clipping stages should eventually be solved as their actual transistor-feedback circuits.

# **Part IX — Tube amplifier modeling**

## **25. Triode plate-current model**

A simplified triode law is:

\\[ I_p=K \left[ \max\left( V\_{gk}+\frac{V\_{pk}}{\mu}, 0 \right) \right]^{3/2} \\]

Where:

- \\(V\_{gk}\\) is grid-to-cathode voltage.
- \\(V\_{pk}\\) is plate-to-cathode voltage.
- \\(\mu\\) is amplification factor.
- \\(K\\) controls the current scale.

The plate load creates a nonlinear implicit equation:

\\[ \frac{V_B-V_p}{R_p} = I_p(V_g,V_p) \\]

Unlike the fixed-plate-voltage tube approximation in our compressor library, this model solves the actual load-line intersection.

## **26. Native nonlinear triode solver**

### `triode.zig`

```zig
pub const Triode = struct {
    mu: f64 = 100.0,

    current_scale: f64 = 0.0008,

    supply_voltage: f64 = 250.0,
    plate_resistance: f64 = 100000.0,

    grid_bias: f64 = -1.5,

    input_scale: f64 = 1.0,

    previous_plate: f64 = 150.0,

    pub const Evaluation = struct {
        current: f64,
        derivative: f64,
    };

    fn evaluate(
        self: *const Triode,
        grid: f64,
        plate: f64,
    ) Evaluation {
        const mu = @max(self.mu, 1.0);

        const u = @max(
            grid + plate / mu,
            0.0,
        );

        const root = @sqrt(u);

        return .{
            .current =
                self.current_scale *
                u * root,

            .derivative =
                1.5 * self.current_scale *
                root / mu,
        };
    }

    pub fn solvePlate(
        self: *Triode,
        grid: f64,
    ) f64 {
        const r = @max(
            self.plate_resistance, 1.0,
        );

        var low: f64 = 0.0;
        var high = self.supply_voltage;

        var plate = @max(
            low,
            @min(high, self.previous_plate),
        );

        for (0..24) |_| {
            const e = self.evaluate(grid, plate);

            const residual =
                (plate - self.supply_voltage) / r +
                e.current;

            if (@abs(residual) < 1e-10)
                break;

            if (residual > 0.0)
                high = plate
            else
                low = plate;

            const derivative =
                1.0 / r + e.derivative;

            const next =
                plate - residual / derivative;

            plate =
                if (next > low and next < high)
                    next
                else
                    0.5 * (low + high);
        }

        self.previous_plate = plate;

        return plate;
    }

    pub fn process(
        self: *Triode,
        input: f64,
        quiescent_plate: f64,
    ) f64 {
        const grid =
            self.grid_bias +
            input * self.input_scale;

        return self.solvePlate(grid) -
            quiescent_plate;
    }
};
```

The quiescent plate voltage should be calculated during initialization using `solvePlate(grid_bias)`.

The model uses a simplified triode current law. For high-accuracy 12AX7, 12AT7, 12AU7 and other tube models, we should fit more complete equations to measured characteristic curves.

## **27. Tube load-line laboratory**

### **Triode load-line designer**

Supply voltage

250 V

Plate resistance

100 kΩ

Grid bias

-1.50 V

Amplification factor μ

100

Operating plate voltage

# **211.5 V**

Operating plate current

# **0.385 mA**

Reduced theoretical tube characteristics using illustrative parameters.

## **28. Tube model collection**

| Tube          | Typical modeling application   |
| ------------- | ------------------------------ |
| 12AX7 / ECC83 | High-gain preamp               |
| 12AT7 / ECC81 | Driver and phase inverter      |
| 12AU7 / ECC82 | Lower-gain amplification       |
| 5751          | Alternative preamp gain        |
| EF86          | Pentode preamp                 |
| EL84          | Small British power amplifiers |
| EL34          | British power amplifier        |
| 6V6           | Small American amplifier       |
| 6L6GC         | American power amplifier       |
| KT66          | Vintage British amplifier      |
| KT88          | High-power tube amplifier      |
| 6550          | High-headroom bass amplifier   |
| 300B          | Single-ended tube coloration   |

Pentodes and beam tetrodes require additional screen-grid and plate-current models. They should not simply reuse triode parameters.

# **Part X — Power amplifier and dynamic behavior**

## **29. Push-pull power amplifier**

A simplified push-pull output stage uses two nonlinear amplifiers driven in opposite polarity.

\\[ y=F(b+x)-F(b-x) \\]

Where \\(b\\) is the bias point.

Changing the bias alters the conduction angle and crossover distortion.

### `push_pull.zig`

```zig
pub const PushPull = struct {
    bias: f64 = 0.2,
    drive: f64 = 1.0,

    mismatch: f64 = 0.0,

    output_gain: f64 = 1.0,

    fn conduction(x: f64) f64 {
        const u = @max(x, 0.0);
        return u * @sqrt(u);
    }

    pub fn process(
        self: *const PushPull,
        input: f64,
    ) f64 {
        const x = input * self.drive;

        const a = conduction(self.bias + x);

        const b = conduction(self.bias - x) *
            (1.0 + self.mismatch);

        const dc =
            -self.mismatch *
            conduction(self.bias);

        return (a - b - dc) *
            self.output_gain;
    }
};
```

This is a behavioral conduction model. A full power amplifier must include output loading, voltage limits, tube current curves and transformer behavior.

## **30. Power supply sag**

Power supply sag creates dynamic compression because increased current consumption reduces the available supply voltage.

\\[ C\frac{dV_B}{dt} = \frac{V_S-V_B}{R_S}-I\_{\text{load}} \\]

For a constant load over one integration step:

\\[ V\_{\infty}=V_S-R_SI\_{\text{load}} \\]

\\[ V_B[n]=V\_{\infty} +(V_B[n-1]-V\_{\infty}) e^{-\Delta t/(R_SC)} \\]

### `power_supply.zig`

```zig
pub const PowerSupply = struct {
    nominal_voltage: f64 = 400.0,

    voltage: f64 = 400.0,

    source_resistance: f64 = 150.0,
    capacitance: f64 = 47e-6,

    pub fn process(
        self: *PowerSupply,
        load_current: f64,
        dt: f64,
    ) f64 {
        const r = @max(
            self.source_resistance, 1e-6,
        );

        const c = @max(
            self.capacitance, 1e-12,
        );

        const target = @max(
            0.0,
            self.nominal_voltage -
                r * @max(load_current, 0.0),
        );

        const a = @exp(-dt / (r * c));

        self.voltage =
            target +
            (self.voltage - target) * a;

        return self.voltage;
    }
};
```

This can become a shared component for tube amplifiers, vintage compressors, transistor fuzz pedals and physically modeled synthesizers.

## **31. Power supply dynamics laboratory**

### **Tube amplifier power supply sag**

Supply resistance

200 Ω

Filter capacitor

47 µF

Additional load current

120 mA

Steady-state voltage drop

# **24.0 V**

RC time constant

# **9.4 ms**

Simplified supply response to a current pulse. Rectifier conduction and mains ripple are not included.

# **Part XI — Analog tone stacks**

## **32. Passive tone control modeling**

Tone stacks are a major part of amplifier identity.

A Fender, Marshall and Vox tone stack may have similar controls but substantially different transfer functions and interactions.

| Tone stack    | Characteristics                  |
| ------------- | -------------------------------- |
| Fender TMB    | Broad midrange scoop             |
| Marshall TMB  | British midrange voicing         |
| Vox Top Boost | Interactive bass and treble      |
| James         | Passive bass and treble shelving |
| Baxandall     | Active shelving topology         |
| Big Muff      | Low-pass/high-pass blending      |
| RAT           | Variable low-pass filter         |
| Tube Screamer | Active treble shaping            |
| Presence      | Power amplifier feedback shaping |
| Resonance     | Low-frequency feedback shaping   |

For authentic modeling, we should derive their transfer functions from actual resistor, capacitor and potentiometer networks.

## **33. Big Muff-style tone network**

A useful initial model consists of parallel low-pass and high-pass paths.

\\[ H(s)=(1-m)H\_{LP}(s)+mH\_{HP}(s) \\]

The overlap or gap between the two cutoff frequencies determines the midrange scoop.

### `muff_tone.zig`

```zig
const std = @import("std");

pub const OnePole = struct {
    state: f64 = 0.0,
    coefficient: f64 = 0.0,

    pub fn configure(
        self: *OnePole,
        frequency: f64,
        sample_rate: f64,
    ) void {
        const fc = std.math.clamp(
            frequency,
            1.0,
            sample_rate * 0.45,
        );

        self.coefficient = @exp(
            -2.0 * std.math.pi *
            fc / sample_rate,
        );
    }

    pub fn lowpass(
        self: *OnePole,
        input: f64,
    ) f64 {
        self.state =
            input +
            self.coefficient *
            (self.state - input);

        return self.state;
    }
};

pub const MuffTone = struct {
    low: OnePole = .{},
    high: OnePole = .{},

    tone: f64 = 0.5,

    pub fn process(
        self: *MuffTone,
        input: f64,
    ) f64 {
        const l = self.low.lowpass(input);

        const h =
            input - self.high.lowpass(input);

        const t = std.math.clamp(
            self.tone, 0.0, 1.0,
        );

        return l * (1.0 - t) + h * t;
    }
};
```

This captures the general low-pass/high-pass blending concept. The original passive network also includes potentiometer loading and interaction between branches.

# **Part XII — Transformer and magnetic saturation**

## **34. Magnetic flux**

Faraday's law relates voltage to magnetic flux:

\\[ v=N\frac{d\Phi}{dt} \\]

Therefore:

\\[ \Phi(t)=\frac1N\int v(t)\\,dt \\]

This is one reason transformer saturation can be especially prominent at low frequencies: a given voltage produces greater flux excursion at lower frequencies.

A physical transformer model should include:

| Component              | Model                               |
| ---------------------- | ----------------------------------- |
| Magnetizing inductance | Nonlinear flux-current relationship |
| Leakage inductance     | Frequency-dependent coupling        |
| Winding resistance     | Copper losses                       |
| Parasitic capacitance  | High-frequency behavior             |
| Core saturation        | Nonlinear permeability              |
| Hysteresis             | Magnetic memory                     |
| Load impedance         | Reflected secondary load            |
| Eddy currents          | Frequency-dependent loss            |

## **35. Reduced magnetic saturation prototype**

```zig
const std = @import("std");

pub const MagneticCore = struct {
    flux: f64 = 0.0,

    turns: f64 = 1000.0,

    flux_limit: f64 = 0.001,

    leakage_seconds: f64 = 0.5,

    previous_magnetic: f64 = 0.0,

    pub fn process(
        self: *MagneticCore,
        voltage: f64,
        dt: f64,
    ) f64 {
        const turns = @max(self.turns, 1.0);
        const limit = @max(self.flux_limit, 1e-9);

        const tau = @max(
            self.leakage_seconds, 1e-6,
        );

        const a = @exp(-dt / tau);

        self.flux =
            a * self.flux +
            (1.0 - a) *
                voltage * tau / turns;

        const magnetic =
            limit *
            std.math.tanh(self.flux / limit);

        const output =
            turns *
            (magnetic - self.previous_magnetic) /
            @max(dt, 1e-12);

        self.previous_magnetic = magnetic;

        return output;
    }
};
```

This is an experimental flux-dependent coloration processor, not a complete electromagnetic transformer simulation.

For more advanced physical modeling, investigate Jiles–Atherton and Preisach hysteresis models.

# **Part XIII — Tape saturation**

## **36. Analog tape processing architecture**

Tape saturation should be its own instrument-quality effect rather than another static clipping curve.

```plaintext
Input amplifier
      │
      ▼
Record pre-emphasis
      │
      ▼
Magnetic recording model
      │
      ▼
Hysteresis / saturation
      │
      ▼
Wow and flutter
      │
      ▼
Playback head response
      │
      ▼
Playback de-emphasis
      │
      ▼
Output amplifier
```

### **Tape feature inventory**

| Feature             | Modeling approach                   |
| ------------------- | ----------------------------------- |
| Saturation          | Nonlinear magnetization             |
| Hysteresis          | Stateful magnetic model             |
| Head bump           | Low-frequency resonant response     |
| High-frequency loss | Tape speed-dependent filtering      |
| Bias                | Record-stage calibration            |
| Wow                 | Slow delay modulation               |
| Flutter             | Faster delay modulation             |
| Scrape flutter      | Stochastic high-rate modulation     |
| Hiss                | Shaped noise                        |
| Crosstalk           | Frequency-dependent channel leakage |
| Dropout             | Randomized amplitude loss           |
| Tape compression    | Level-dependent magnetic response   |

## **37. Stateful magnetic memory approximation**

```zig
const std = @import("std");

pub const TapeMemory = struct {
    magnetization: f64 = 0.0,

    drive: f64 = 2.0,
    memory: f64 = 0.2,

    response_seconds: f64 = 0.0001,

    pub fn process(
        self: *TapeMemory,
        input: f64,
        dt: f64,
    ) f64 {
        const target = std.math.tanh(
            input * self.drive +
                self.memory *
                self.magnetization,
        );

        const a = @exp(
            -dt /
            @max(self.response_seconds, 1e-9),
        );

        self.magnetization =
            target +
            a * (self.magnetization - target);

        return self.magnetization;
    }
};
```

This provides nonlinear memory but is not a calibrated physical tape hysteresis model.

# **Part XIV — Modern distortion synthesis**

## **38. Chebyshev harmonic distortion**

Chebyshev polynomials allow us to design distortion around specific harmonic orders.

\\[ T_n(\cos\theta)=\cos(n\theta) \\]

The recurrence relation is:

\\[ T\_{n+1}(x)=2xT_n(x)-T\_{n-1}(x) \\]

This lets us create an adjustable harmonic generator.

### `chebyshev.zig`

```zig
pub fn HarmonicDrive(
    comptime Harmonics: usize,
) type {
    return struct {
        const Self = @This();

        amplitudes: [Harmonics]f64 =
            @splat(0.0),

        pub fn process(
            self: *const Self,
            input: f64,
        ) f64 {
            const x = @max(
                -1.0, @min(1.0, input),
            );

            var previous: f64 = 1.0;
            var current: f64 = x;

            var output: f64 = 0.0;

            for (self.amplitudes) |gain| {
                output += gain * current;

                const next =
                    2.0 * x * current - previous;

                previous = current;
                current = next;
            }

            return output;
        }
    };
}
```

For a unit-amplitude cosine input, this generates the corresponding harmonic series. Complex signals also produce intermodulation.

## **39. Harmonic distortion designer**

### **Eight-order harmonic distortion**

H1

1.00

H2

0.30

H3

0.20

H4

0.00

H5

0.10

H6

0.00

H7

0.00

H8

0.00

Even characterOdd characterComplex

Copy harmonic coefficientsIdeal harmonic synthesis for a sinusoidal input. Not a measured tube or transistor response.

## **40. Bit crushing and sample-rate reduction**

These should be independent processing controls.

Amplitude quantization:

\\[ y=\frac{\operatorname{round}(Qx)}{Q} \\]

Sample-rate reduction:

\\[ y[n]=x[kM],\qquad kM\leq n<(k+1)M \\]

### `digital_destroyer.zig`

```zig
pub const DigitalDestroyer = struct {
    bits: u8 = 8,

    rate_ratio: f64 = 0.25,

    phase: f64 = 1.0,
    held: f64 = 0.0,

    pub fn process(
        self: *DigitalDestroyer,
        input: f64,
    ) f64 {
        self.phase += @max(
            0.0,
            @min(1.0, self.rate_ratio),
        );

        if (self.phase >= 1.0) {
            self.phase -= @floor(self.phase);

            const bits = @max(
                @as(u8, 2),
                @min(@as(u8, 24), self.bits),
            );

            const levels = @exp2(
                @as(f64, @floatFromInt(bits - 1)),
            );

            const x = @max(
                -1.0, @min(1.0, input),
            );

            self.held =
                @round(x * levels) / levels;
        }

        return self.held;
    }
};
```

Additional modern modes should include dither, sample-clock jitter, nonlinear quantization, μ-law companding and optional reconstruction filtering.

# **Part XV — MEGA Multiband Distortion**

## **41. Frequency-selective nonlinear processing**

Inspired by Saturn, Trash, Roar and our MEGA EQ architecture, every frequency band should be able to contain a different distortion circuit.

### **Per-band processing features**

| Parameter  | Capability                       |
| ---------- | -------------------------------- |
| Crossover  | Variable frequency and slope     |
| Drive      | Independent input gain           |
| Circuit    | Any supported distortion model   |
| Bias       | Symmetry and operating point     |
| Dynamics   | Envelope-dependent drive         |
| Tone       | Pre/post EQ                      |
| Stereo     | Mid, side, left, right or stereo |
| Feedback   | Local nonlinear feedback         |
| Mix        | Independent dry/wet              |
| Modulation | LFO, envelope, CV, MIDI          |
| Output     | Independent gain and pan         |

## **42. Parallel delta distortion**

We can reuse the complementary processing principle from MEGA EQ.

\\[ y=x+\sum_i m_i[P_i(b_i)-b_i] \\]

This ensures a neutral signal path when all bands are bypassed, provided the dry and processed paths are correctly latency-aligned.

```zig
pub fn mixDistortionBands(
    comptime N: usize,
    original: f64,
    extracted: [N]f64,
    distorted: [N]f64,
    mix: [N]f64,
) f64 {
    var output = original;

    for (0..N) |i| {
        const m = @max(
            0.0, @min(1.0, mix[i]),
        );

        output += m *
            (distorted[i] - extracted[i]);
    }

    return output;
}
```

A nonlinear band can generate harmonics outside its original crossover region. We should offer optional post-distortion band limiting rather than always removing those new harmonics.

# **Part XVI — Dynamic and intelligent distortion**

## **43. Envelope-dependent saturation**

A distortion can respond dynamically to the input envelope.

\\[ d(t)=d_0+d_1E(t) \\]

\\[ y(t)=F(d(t)x(t)) \\]

This creates touch-sensitive distortion that changes with playing intensity.

```zig
const std = @import("std");

pub const DynamicDrive = struct {
    envelope: f64 = 0.0,

    base_drive: f64 = 1.0,
    sensitivity: f64 = 3.0,

    attack: f64 = 0.005,
    release: f64 = 0.1,

    pub fn process(
        self: *DynamicDrive,
        input: f64,
        dt: f64,
    ) f64 {
        const target = @abs(input);

        const tau =
            if (target > self.envelope)
                self.attack
            else
                self.release;

        self.envelope =
            target +
            (self.envelope - target) *
            @exp(-dt / @max(tau, 1e-9));

        const drive = @max(
            0.001,
            self.base_drive +
                self.sensitivity *
                self.envelope,
        );

        return std.math.tanh(
            drive * input,
        );
    }
};
```

We can expand this into transient-only distortion, sustain-only saturation, velocity-controlled distortion and external sidechain-controlled drive.

## **44. Creative nonlinear feedback**

\\[ y[n]=F(x[n]+\beta y[n-D]) \\]

```zig
const std = @import("std");

pub fn FeedbackDrive(
    comptime Delay: usize,
) type {
    if (Delay == 0)
        @compileError("Delay must be positive");

    return struct {
        const Self = @This();

        buffer: [Delay]f64 = @splat(0.0),
        index: usize = 0,

        feedback: f64 = 0.5,
        drive: f64 = 2.0,

        pub fn process(
            self: *Self,
            input: f64,
        ) f64 {
            const delayed =
                self.buffer[self.index];

            const y = std.math.tanh(
                self.drive *
                (input + self.feedback * delayed),
            );

            self.buffer[self.index] = y;

            self.index =
                (self.index + 1) % Delay;

            return y;
        }
    };
}
```

Even when the feedback coefficient is below unity, the nonlinear stage's incremental gain can make the loop self-oscillate. That can be musically useful, but it should be explicitly controlled.

# **Part XVII — Cutting-edge anti-aliasing**

## **45. Antiderivative anti-aliasing (ADAA)**

Oversampling is not our only option.

For a memoryless nonlinear function \\(f(x)\\), define its antiderivative:

\\[ F(x)=\int f(x)\\,dx \\]

First-order ADAA approximates the nonlinear output as:

\\[ y[n]= \frac{F(x[n])-F(x[n-1])} {x[n]-x[n-1]} \\]

When the denominator approaches zero, evaluate the original function near the midpoint.

For hyperbolic tangent:

\\[ f(x)=\tanh(x) \\]

\\[ F(x)=\ln(\cosh(x)) \\]

A numerically stable expression is:

\\[ \ln(\cosh x)= |x|+\ln(1+e^{-2|x|})-\ln2 \\]

### `adaa_tanh.zig`

```zig
const std = @import("std");

pub const ADAATanh = struct {
    previous: f64 = 0.0,
    initialized: bool = false,

    fn antiderivative(x: f64) f64 {
        const a = @abs(x);

        return a +
            @log(1.0 + @exp(-2.0 * a)) -
            0.6931471805599453;
    }

    pub fn process(
        self: *ADAATanh,
        input: f64,
    ) f64 {
        if (!self.initialized) {
            self.initialized = true;
            self.previous = input;

            return std.math.tanh(input);
        }

        const old = self.previous;
        const difference = input - old;

        self.previous = input;

        if (@abs(difference) < 1e-5)
            return std.math.tanh(
                0.5 * (input + old),
            );

        return (
            antiderivative(input) -
            antiderivative(old)
        ) / difference;
    }
};
```

ADAA can substantially reduce aliasing for suitable waveshapers. It also introduces frequency-response and phase effects that need to be considered when mixing dry and wet paths.

It is not automatically applicable to every stateful nonlinear circuit.

## **46. Oversampling requirements**

| Algorithm                 | Proposed starting strategy      |
| ------------------------- | ------------------------------- |
| Gentle tube saturation    | 2×–4×                           |
| Hard clipping             | 4×–8×                           |
| Diode clipping            | 4×–8×                           |
| Transistor fuzz           | 4×–8×                           |
| High-gain amplifier       | 4×–8×                           |
| Wavefolding               | ADAA plus oversampling          |
| Chebyshev distortion      | Harmonic-dependent oversampling |
| Feedback distortion       | Oversampled feedback loop       |
| Vintage bit crusher       | Intentional aliasing mode       |
| Offline circuit rendering | 16× or adaptive integration     |

## **47. Why oversampling matters**

### **Distortion aliasing laboratory**

■ Harmonic■ Folded alias

Input frequency

7000 Hz

Maximum harmonic order

9

Oversampling

1×2×4×8×16×

Illustrative odd-harmonic series at 48 kHz output. Assumes ideal low-pass filtering before decimation. Actual nonlinear spectra contain additional harmonics.

# **Part XVIII — Speaker and cabinet physical modeling**

## **48. Electromechanical loudspeaker equations**

A loudspeaker is an electrical, mechanical and acoustic system.

Electrical equation:

\\[ v=Ri+L\frac{di}{dt}+Bl\dot x \\]

Mechanical equation:

\\[ M\ddot x+R_m\dot x+Kx=Bl\\,i \\]

Where:

| Variable  | Meaning               |
| --------- | --------------------- |
| \\(R\\)   | Voice coil resistance |
| \\(L\\)   | Voice coil inductance |
| \\(Bl\\)  | Motor force factor    |
| \\(M\\)   | Moving mass           |
| \\(R_m\\) | Mechanical damping    |
| \\(K\\)   | Suspension stiffness  |
| \\(x\\)   | Cone displacement     |

The resonant frequency is approximately:

\\[ f_s=\frac1{2\pi}\sqrt{\frac KM} \\]

## **49. Native loudspeaker model**

### `speaker.zig`

```zig
pub const Speaker = struct {
    resistance: f64 = 6.5,
    inductance: f64 = 0.0005,

    force_factor: f64 = 7.0,

    mass: f64 = 0.025,
    damping: f64 = 1.5,
    stiffness: f64 = 2500.0,

    current: f64 = 0.0,
    displacement: f64 = 0.0,
    velocity: f64 = 0.0,

    pub fn process(
        self: *Speaker,
        voltage: f64,
        dt: f64,
    ) f64 {
        const r = @max(
            self.resistance, 1e-6,
        );

        const l = @max(
            self.inductance, 1e-9,
        );

        const m = @max(
            self.mass, 1e-9,
        );

        const bl = self.force_factor;

        // Backward Euler coupled update.
        const a = l / dt + r;
        const b = m / dt +
            self.damping +
            self.stiffness * dt;

        const rhs_i =
            voltage + l / dt * self.current;

        const rhs_v =
            m / dt * self.velocity -
            self.stiffness *
                self.displacement;

        const determinant =
            a * b + bl * bl;

        const current =
            (rhs_i * b - bl * rhs_v) /
            determinant;

        const velocity =
            (a * rhs_v + bl * rhs_i) /
            determinant;

        self.current = current;
        self.velocity = velocity;

        self.displacement += dt * velocity;

        return velocity;
    }
};
```

This solves a coupled linear electromechanical system using backward Euler. The returned cone velocity is an intermediate physical quantity, not a complete microphone signal.

A more advanced model should include nonlinear suspension stiffness, displacement-dependent motor strength, thermal voice-coil compression, cone breakup and acoustic radiation.

## **50. Cabinet collection**

| Cabinet         | Configuration                 |
| --------------- | ----------------------------- |
| American Combo  | 1×12 open back                |
| American Twin   | 2×12 open back                |
| British Classic | 4×12 closed back              |
| British Blue    | 2×12 open back                |
| Modern Metal    | 4×12 closed back              |
| Vintage Bass    | 1×15                          |
| Bass Stack      | 8×10                          |
| Studio Bass     | 4×10                          |
| Small Radio     | Small full-range speaker      |
| Lo-Fi Cabinet   | Band-limited vintage speaker  |
| Synth Monitor   | Full-range studio response    |
| Custom          | User-defined impulse response |

## **51. Microphone collection**

| Microphone inspiration | Modeling focus                            |
| ---------------------- | ----------------------------------------- |
| Shure SM57             | Dynamic microphone voicing                |
| Sennheiser MD421       | Dynamic microphone with broad response    |
| Royer R-121            | Ribbon response                           |
| Neumann U87            | Condenser response                        |
| AKG C414               | Condenser response and polar patterns     |
| Electro-Voice RE20     | Dynamic microphone and proximity behavior |
| Room pair              | Stereo room impulse responses             |

We should support multiple virtual microphones, distance, off-axis angle, speaker-center position, polarity, delay alignment and independent blending.

## **52. Virtual cabinet positioning**

### **Cabinet microphone designer**

DynamicRibbonCondenser

Center-to-edge position

30%

Distance

8 cm

Off-axis angle

15°

Direct propagation delay: 0.233 ms. Placement visualization is schematic; actual response requires measured or modeled acoustic data.Copy microphone configuration

Cabinet impulse responses should use our shared partitioned FFT convolution engine.

For realistic continuous microphone movement, use a measured grid of impulse responses with appropriate time alignment and interpolation.

# **Part XIX — Neural amplifier modeling**

## **53. Modern amplifier capture technology**

We should investigate neural amplifier modeling alongside traditional circuit simulation.

Relevant engineering references include:

| Technology             | Research direction                    |
| ---------------------- | ------------------------------------- |
| Neural Amp Modeler     | Learned amplifier and pedal responses |
| IK Multimedia TONEX    | Hardware capture workflow             |
| Kemper Profiling       | Amplifier response profiling          |
| Neural DSP Quad Cortex | Neural capture and modular processing |
| AIDA-X                 | Neural amplifier inference            |
| RTNeural               | Efficient real-time neural DSP        |
| WaveNet-style models   | Dilated causal convolution            |
| LSTM / GRU             | Stateful nonlinear system modeling    |

The distinction is important:

**Circuit modeling** simulates the electrical system.

**Neural capture** learns an approximation of the system's input/output behavior.

A capture may reproduce one amplifier setting very accurately but does not necessarily provide physically meaningful access to every knob or internal component.

## **54. Recurrent neural amplifier mathematics**

A simple recurrent nonlinear audio model is:

\\[ h[n]=\tanh(W_xx[n]+W_hh[n-1]+b) \\]

\\[ y[n]=W_yh[n]+b_y \\]

### **Native recurrent inference prototype**

```zig
const std = @import("std");

pub fn NeuralDrive(
    comptime Hidden: usize,
) type {
    return struct {
        const Self = @This();

        state: [Hidden]f32 = @splat(0.0),

        input_weights: [Hidden]f32 =
            @splat(0.0),

        recurrent_weights: [Hidden][Hidden]f32 =
            [_][Hidden]f32{@splat(0.0)} ** Hidden,

        bias: [Hidden]f32 = @splat(0.0),

        output_weights: [Hidden]f32 =
            @splat(0.0),

        output_bias: f32 = 0.0,

        pub fn process(
            self: *Self,
            input: f32,
        ) f32 {
            var next: [Hidden]f32 = undefined;

            for (0..Hidden) |i| {
                var sum =
                    self.input_weights[i] *
                    input +
                    self.bias[i];

                for (0..Hidden) |j| {
                    sum +=
                        self.recurrent_weights[i][j] *
                        self.state[j];
                }

                next[i] = std.math.tanh(sum);
            }

            self.state = next;

            var output = self.output_bias;

            for (0..Hidden) |i| {
                output +=
                    self.output_weights[i] *
                    self.state[i];
            }

            return output;
        }
    };
}
```

This is a basic recurrent inference kernel, not a trained amplifier model or a Neural Amp Modeler-compatible implementation.

## **55. Hardware capture workflow**

```plaintext
Generate calibrated test signal
             │
             ▼
Send through physical amplifier
             │
             ▼
Record amplifier output
             │
             ▼
Align input and output
             │
             ▼
Train nonlinear neural model
             │
             ▼
Export model weights
             │
             ▼
Native Zig real-time inference
             │
             ▼
Compare against unseen test audio
```

We could train models using Python and PyTorch while keeping the finished DAW entirely native Zig.

For our long-term architecture, the most interesting approach is **hybrid physical/neural modeling**:

\\[ y=F\_{\text{physical}}(x)+F\_{\text{neural residual}}(x) \\]

The physical model supplies meaningful controls, while a smaller neural model learns residual behavior that is difficult to reproduce analytically.

# **Part XX — Wave digital filter circuit engine**

## **56. Why WDF matters**

Wave digital filters are particularly valuable for modeling analog pedals and amplifiers because they represent interconnected circuit components using incident and reflected waves.

\\[ a=v+Ri \\]

\\[ b=v-Ri \\]

The physical quantities can be reconstructed:

\\[ v=\frac{a+b}{2} \\]

\\[ i=\frac{a-b}{2R} \\]

## **57. Fundamental WDF components**

### **Adapted resistor**

For an adapted resistor:

\\[ b=0 \\]

### **Adapted capacitor**

Using the trapezoidal transformation:

\\[ R_C=\frac1{2Cf_s} \\]

The reflected wave is the previous incident wave.

### **Adapted inductor**

\\[ R_L=2Lf_s \\]

The reflected wave is the negative previous incident wave.

### `wdf_components.zig`

```zig
pub const Capacitor = struct {
    capacitance: f64,

    port_resistance: f64 = 0.0,

    state: f64 = 0.0,

    pub fn configure(
        self: *Capacitor,
        sample_rate: f64,
    ) void {
        self.port_resistance =
            1.0 /
            (2.0 * self.capacitance *
                sample_rate);
    }

    pub fn reflected(
        self: *const Capacitor,
    ) f64 {
        return self.state;
    }

    pub fn incident(
        self: *Capacitor,
        wave: f64,
    ) void {
        self.state = wave;
    }
};

pub const Inductor = struct {
    inductance: f64,

    port_resistance: f64 = 0.0,

    state: f64 = 0.0,

    pub fn configure(
        self: *Inductor,
        sample_rate: f64,
    ) void {
        self.port_resistance =
            2.0 * self.inductance *
            sample_rate;
    }

    pub fn reflected(
        self: *const Inductor,
    ) f64 {
        return -self.state;
    }

    pub fn incident(
        self: *Inductor,
        wave: f64,
    ) void {
        self.state = wave;
    }
};
```

These primitives are only the foundation. The circuit engine also needs series and parallel adaptors, nonlinear one-port elements, multiport adaptors and a correct scattering schedule.

# **Part XXI — Unified pedalboard architecture**

## **58. Native Zig amplifier rack**

Original pedalboard and amplifier rack interface concept.

## **59. Universal processing stage**

```zig
const std = @import("std");

const waveshaper =
    @import("waveshaper.zig");

const DiodeClipper =
    @import("diode_clipper.zig").DiodeClipper;

const FeedbackOverdrive =
    @import("feedback_overdrive.zig")
        .FeedbackOverdrive;

const TransistorStage =
    @import("transistor_stage.zig")
        .TransistorStage;

pub const Stage = union(enum) {
    gain: f64,

    shape: waveshaper.Shape,

    diode: DiodeClipper,

    feedback_od: FeedbackOverdrive,

    transistor: TransistorStage,

    pub fn process(
        self: *Stage,
        input: f64,
    ) f64 {
        return switch (self.*) {
            .gain => |g| input * g,

            .shape => |s|
                waveshaper.process(input, s),

            .diode => |*d|
                d.process(input),

            .feedback_od => |*d|
                d.process(input),

            .transistor => |*t|
                t.process(input),
        };
    }
};

pub fn DriveRack(
    comptime MaxStages: usize,
) type {
    return struct {
        const Self = @This();

        stages: [MaxStages]Stage = undefined,

        count: usize = 0,

        pub fn append(
            self: *Self,
            stage: Stage,
        ) !void {
            if (self.count >= MaxStages)
                return error.RackFull;

            self.stages[self.count] = stage;
            self.count += 1;
        }

        pub fn process(
            self: *Self,
            input: f64,
        ) f64 {
            var signal = input;

            for (self.stages[0..self.count]) |*s| {
                signal = s.process(signal);
            }

            return signal;
        }
    };
}
```

This initial rack is a serial, allocation-free, scalar processing chain.

The production version should use the existing native rack graph compiler for parallel paths, stereo processing, feedback, latency compensation and oversampling boundaries.

# **Part XXII — Factory distortion presets**

## **60. Guitar and bass collection**

| Preset             | Signal chain                                           |
| ------------------ | ------------------------------------------------------ |
| American Clean     | Clean tube preamp → open-back cabinet                  |
| Tweed Breakup      | Triode stages → cathode-biased power stage             |
| British Crunch     | Feedback OD → British tone stack → EL34-inspired stage |
| Classic Metal      | High-gain preamp → closed-back cabinet                 |
| Modern Djent       | Tight overdrive → cascaded tube stages → noise gate    |
| Vintage Fuzz       | Germanium transistor stages → vintage cabinet          |
| Psychedelic Octave | Rectification → fuzz → spring reverb                   |
| Blues Lead         | Asymmetric clipping → tube amplifier                   |
| Doom Wall          | Cascaded fuzz → dark tone stack                        |
| Bass Authority     | Clean sub → distorted midrange → bass cabinet          |
| Studio Bass        | Tube preamp → optical compressor → transformer         |

## **61. Techno, electro and house collection**

| Preset              | Signal chain                                               |
| ------------------- | ---------------------------------------------------------- |
| Detroit Acid        | Feedback overdrive → TB-303 filter → transistor saturation |
| 909 Destroyer       | Parallel FET compressor → diode clipping                   |
| Warehouse Kick      | Tube saturation → hard clipper → MEGA EQ                   |
| Electro Bass        | Asymmetric MOS-style shaping → mono sub                    |
| Industrial FM       | Wavefolding → resonant feedback                            |
| Dub Techno          | Tape saturation → filtered feedback delay                  |
| 808 Harmonics       | Sub extraction → Chebyshev harmonic generator              |
| Metallic Percussion | Diode clipping → spectral resonance control                |
| Analog Heat         | Parallel saturation → transformer coloration               |
| Crunchy Hi-Hats     | Frequency-selective digital distortion                     |
| Broken Drum Machine | Bit crushing → sample-rate reduction                       |
| Acid Reactor        | Resonant filter → nonlinear feedback                       |
| Console Glue        | VCA compression → gentle transistor saturation             |
| Underground Master  | Variable-mu compression → tape coloration                  |
| Cybernetic Voice    | Octave distortion → vocoder → cabinet                      |
| Spectral Furnace    | Five-band independently modulated distortion               |

# **Part XXIII — Native Zig source architecture**

## **62. Master nonlinear DSP library**

```plaintext
packages/
└── mega-drive/
    ├── src/
    │   ├── core/
    │   │   ├── drive_rack.zig
    │   │   ├── stage.zig
    │   │   └── parameters.zig
    │   │
    │   ├── electronics/
    │   │   ├── diode.zig
    │   │   ├── bjt.zig
    │   │   ├── jfet.zig
    │   │   ├── mosfet.zig
    │   │   ├── triode.zig
    │   │   ├── pentode.zig
    │   │   ├── opamp.zig
    │   │   ├── transformer.zig
    │   │   └── power_supply.zig
    │   │
    │   ├── circuits/
    │   │   ├── diode_clipper.zig
    │   │   ├── feedback_overdrive.zig
    │   │   ├── transistor_stage.zig
    │   │   ├── cathode_follower.zig
    │   │   ├── common_cathode.zig
    │   │   ├── phase_inverter.zig
    │   │   └── push_pull.zig
    │   │
    │   ├── pedals/
    │   │   ├── green_drive.zig
    │   │   ├── yellow_drive.zig
    │   │   ├── gold_drive.zig
    │   │   ├── rat_drive.zig
    │   │   ├── germanium_drive.zig
    │   │   ├── transistor_fuzz.zig
    │   │   ├── muff_fuzz.zig
    │   │   └── octave_fuzz.zig
    │   │
    │   ├── amplifiers/
    │   │   ├── american_tweed.zig
    │   │   ├── american_clean.zig
    │   │   ├── british_45.zig
    │   │   ├── british_1959.zig
    │   │   ├── british_800.zig
    │   │   ├── british_chime.zig
    │   │   ├── modern_high_gain.zig
    │   │   └── vintage_bass.zig
    │   │
    │   ├── tone_stacks/
    │   │   ├── fender_tmb.zig
    │   │   ├── marshall_tmb.zig
    │   │   ├── vox_top_boost.zig
    │   │   ├── james.zig
    │   │   ├── baxandall.zig
    │   │   └── muff_tone.zig
    │   │
    │   ├── modern/
    │   │   ├── waveshaper.zig
    │   │   ├── chebyshev.zig
    │   │   ├── wavefolder.zig
    │   │   ├── bitcrusher.zig
    │   │   ├── multiband.zig
    │   │   ├── dynamic_drive.zig
    │   │   └── feedback_drive.zig
    │   │
    │   ├── magnetic/
    │   │   ├── flux_core.zig
    │   │   ├── hysteresis.zig
    │   │   ├── tape.zig
    │   │   └── head_response.zig
    │   │
    │   ├── cabinet/
    │   │   ├── speaker.zig
    │   │   ├── enclosure.zig
    │   │   ├── microphone.zig
    │   │   ├── impulse_response.zig
    │   │   └── cabinet_mixer.zig
    │   │
    │   ├── numerical/
    │   │   ├── newton.zig
    │   │   ├── mna.zig
    │   │   ├── wdf_components.zig
    │   │   ├── wdf_adaptors.zig
    │   │   └── circuit_solver.zig
    │   │
    │   ├── antialias/
    │   │   ├── adaa.zig
    │   │   ├── oversampling.zig
    │   │   └── decimation.zig
    │   │
    │   ├── neural/
    │   │   ├── recurrent.zig
    │   │   ├── lstm.zig
    │   │   ├── wavenet.zig
    │   │   ├── model_loader.zig
    │   │   └── capture.zig
    │   │
    │   └── integration/
    │       ├── rack_device.zig
    │       ├── clap.zig
    │       └── preset.zig
    │
    ├── reference/
    │   ├── schematics/
    │   ├── spice/
    │   ├── tube_curves/
    │   ├── measurements/
    │   └── captures/
    │
    ├── cabinets/
    ├── presets/
    ├── tests/
    └── benchmarks/
```

The electronics, numerical solvers, FFT, oversampling and convolution packages should ultimately be shared with our analog synthesizers and vintage compressors.

# **Part XXIV — Professional testing**

## **63. Numerical circuit validation**

### **Symmetric diode test**

```zig
const std = @import("std");

const DiodeClipper =
    @import("diode_clipper.zig").DiodeClipper;

test "symmetric diode clipping" {
    var positive = DiodeClipper{};
    var negative = DiodeClipper{};

    for (0..100) |i| {
        const x =
            @as(f64, @floatFromInt(i)) * 0.1;

        const a = positive.process(x);
        const b = negative.process(-x);

        try std.testing.expectApproxEqAbs(
            a,
            -b,
            1e-6,
        );
    }
}

test "diode clipper remains finite" {
    var clipper = DiodeClipper{};

    for (0..10000) |i| {
        const n: f64 = @floatFromInt(i);

        const x = 10.0 * @sin(n * 0.17);

        const y = clipper.process(x);

        try std.testing.expect(
            std.math.isFinite(y),
        );
    }
}
```

## **64. Professional validation matrix**

| Test                         | Purpose                                   |
| ---------------------------- | ----------------------------------------- |
| DC transfer sweep            | Validate clipping curves                  |
| Frequency sweep              | Measure amplifier and tone-stack response |
| THD versus level             | Characterize saturation                   |
| Individual harmonic analysis | Identify nonlinear signature              |
| Two-tone intermodulation     | Test complex signal distortion            |
| Aliasing sweep               | Verify oversampling and ADAA              |
| Transient response           | Test amplifier memory                     |
| Supply sag                   | Validate dynamic compression              |
| Bias sweep                   | Measure operating-point changes           |
| Temperature sweep            | Test semiconductor behavior               |
| Impedance sweep              | Validate source/load interaction          |
| Cabinet impulse response     | Verify convolution                        |
| Neural capture comparison    | Measure unseen-signal accuracy            |
| Silence test                 | Detect unwanted oscillation or DC         |
| Automation stress            | Detect clicks and instability             |
| Solver convergence           | Detect failed nonlinear iterations        |
| Real-time allocation         | Ensure zero callback allocations          |
| CPU benchmark                | Measure worst-case processing time        |

## **65. Hardware calibration workflow**

For each vintage device:

1. Obtain the correct schematic and hardware revision.
2. Transcribe component values into a circuit representation.
3. Establish DC operating points.
4. Build an offline SPICE reference.
5. Derive a reduced real-time model.
6. Compare Zig and SPICE transfer functions.
7. Measure actual hardware.
8. Fit component tolerances and nonlinear parameters.
9. Validate with unseen audio.
10. Create regression tests and versioned calibration profiles.

This is the same engineering methodology we should use for our Roland, Korg, Sequential and vintage compressor libraries.

# **Part XXV — Master development tracker**

### **MEGA Drive development tracker**

0/58

**Nonlinear foundation**

0/8

Static waveshapers

Shockley diode model

Antiparallel diode solver

Feedback clipping

BJT model

JFET and MOSFET models

Triode load-line solver

Pentode model

**Vintage pedals**

0/10

Tube Screamer-style OD

Boss asymmetric OD

Klon-style parallel OD

RAT-style distortion

DS-1-style distortion

Fuzz Face

Tone Bender

Big Muff

Octave fuzz

Metal distortion

**Amplifiers**

0/12

American Tweed

American Clean

British JTM

British Plexi

British JCM

Vox-style chime

Modern high gain

Vintage bass amp

Power supply sag

Phase inverter

Push-pull output

Transformer

**Modern distortion**

0/9

Chebyshev harmonics

Wavefolding

Bit crushing

Multiband drive

Dynamic drive

Feedback distortion

Mid/side distortion

Stem distortion

Spectral distortion

**Cabinet lab**

0/6

Electromechanical speaker

Nonlinear suspension

Cabinet convolution

Microphone positioning

Multi-microphone mixing

User IR import

**Advanced modeling**

0/7

Wave digital filters

Nonlinear MNA

ADAA

Oversampling

Neural amplifier inference

Hardware capture

Hybrid physical/neural

**Production**

0/6

Native rack integration

CLAP plugin

Preset library

SPICE validation

Hardware calibration

Real-time benchmarks

&#x20;Copy development checklist

## **66. Recommended development order**

| Phase | Deliverable                               | Estimated effort |
| ----- | ----------------------------------------- | ---------------- |
| 1     | Waveshapers, diode solver, ADAA           | 1–3 weeks        |
| 2     | Overdrive and distortion pedal collection | 3–6 weeks        |
| 3     | Transistor fuzz models                    | 3–6 weeks        |
| 4     | Triode preamp library                     | 3–5 weeks        |
| 5     | Passive tone stacks                       | 2–4 weeks        |
| 6     | Power amplifier and supply models         | 4–8 weeks        |
| 7     | Cabinet convolution and microphone mixing | 3–6 weeks        |
| 8     | Multiband and dynamic distortion          | 3–5 weeks        |
| 9     | Transformer and tape modeling             | 4–12 weeks       |
| 10    | WDF circuit engine                        | 6–16 weeks       |
| 11    | Neural amplifier inference                | 4–8 weeks        |
| 12    | Hardware capture and calibration          | Ongoing          |

These are preliminary developer-effort estimates, not measured project schedules.

# **Part XXVI — Engineering research library**

| Resource                                                                                              | Engineering application                  |
| ----------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| [ElectroSmash](https://www.electrosmash.com/?utm_source=chatgpt.com)                                  | Detailed guitar pedal circuit analysis   |
| [The Valve Wizard](https://www.valvewizard.co.uk/?utm_source=chatgpt.com)                             | Tube amplifier circuit design            |
| [Duncan Amps](https://www.duncanamps.com/?utm_source=chatgpt.com)                                     | Tone stacks and tube amplifier resources |
| [Neural Amp Modeler](https://github.com/sdatkinson/neural-amp-modeler?utm_source=chatgpt.com)         | Neural amplifier training                |
| [Neural Amp Modeler Core](https://github.com/sdatkinson/NeuralAmpModelerCore?utm_source=chatgpt.com)  | Native inference reference               |
| [RTNeural](https://github.com/jatinchowdhury18/RTNeural?utm_source=chatgpt.com)                       | Real-time neural inference               |
| [ChowDSP WDF](https://github.com/Chowdhury-DSP/chowdsp_wdf?utm_source=chatgpt.com)                    | Wave digital filter implementation       |
| [Chow Tape Model](https://github.com/jatinchowdhury18/AnalogTapeModel?utm_source=chatgpt.com)         | Physical tape modeling                   |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                   | Digital audio effects research papers    |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com) | Physical and numerical modeling          |
| [ngspice](https://ngspice.sourceforge.io/?utm_source=chatgpt.com)                                     | Circuit simulation                       |
| [DaisySP](https://github.com/electro-smith/DaisySP?utm_source=chatgpt.com)                            | Embedded DSP reference                   |
| [GuitarML](https://github.com/GuitarML?utm_source=chatgpt.com)                                        | Neural guitar amplifier research         |

These are established starting references; I have not independently checked their latest versions or licensing changes in this response.

# **Final product collection**

**MEGA Overdrive**

Vintage feedback clipping and musical gain stages.

**MEGA Distortion**

Hard clipping, diode circuits and high-gain processing.

**MEGA Fuzz**

Germanium, silicon and experimental transistor circuits.

**MEGA Valve**

Triode, pentode and power amplifier modeling.

**MEGA Amp**

Modular guitar and bass amplifier workstation.

**MEGA Cabinet**

Speaker physics, convolution and microphone placement.

**MEGA Magnetic**

Tape, transformer and magnetic saturation.

**MEGA Harmonics**

Programmable harmonic generation.

**MEGA Destroyer**

Digital degradation, folding and experimental distortion.

**MEGA Multiband**

Frequency-selective nonlinear processing.

**MEGA Capture**

Neural amplifier and pedal modeling.

**MEGA Circuit Lab**

User-designed nonlinear electrical circuits.

## **The bigger architectural opportunity**

We now have enough proposed DSP infrastructure to develop a **universal native Zig analog circuit engine**.

| Existing project        | Shared nonlinear components                 |
| ----------------------- | ------------------------------------------- |
| Roland synthesizers     | OTA, BJT, diode and VCA                     |
| Korg synthesizers       | Diode, transistor and nonlinear feedback    |
| Sequential synthesizers | Curtis and SSM-style analog circuits        |
| MEGA FM                 | Wavefolding and nonlinear operator feedback |
| MEGA EQ                 | Harmonic excitation and analog coloration   |
| MEGA Dynamics           | FET, tube, optical and transformer models   |
| MEGA Drive              | Pedals, amplifiers and nonlinear circuits   |
| Native Rack             | Modular circuit and DSP routing             |

Rather than maintaining separate implementations of a diode, transistor or tube inside every plugin, we should build a reusable electronics library with consistent physical units, numerical solvers, calibration data and real-time processing interfaces.

That would eventually allow us to create a graphical circuit laboratory where users assemble resistors, capacitors, diodes, transistors, tubes and transformers into their own functioning audio effects.

**Implementation status:** All code is presented inline in Markdown and Zig, consistent with our prototyping workflow. The snippets have not been compiled or hardware-validated. The diode and triode solvers represent reduced electrical models, while the transistor, magnetic, tape and power amplifier models contain behavioral approximations. The named vintage devices are planned modeling targets, not completed emulations. Full circuit transcription, calibrated component parameters, oversampling integration, cabinet datasets and trained neural weights remain necessary.