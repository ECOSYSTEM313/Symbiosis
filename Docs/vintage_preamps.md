# **MEGA Master & MEGA Preamp — Vintage Studio Electronics in Native Zig**

[View the native preamp panels in Symbiosis](EffectPanels.md#preamps)

We should now build the recording, mixing and mastering electronics that complement our synthesizer collection. This means going beyond conventional saturation plugins and modeling the actual behavior of transformers, vacuum tubes, discrete transistor amplifiers, inductive equalizers, gain stages, mixing consoles and mastering processors.

The goal is to recreate the engineering principles behind classic recording studios while developing a modern, precision mastering environment inside our native Zig DAW.

I would divide this into three interconnected product families:

| Engine           | Purpose                                                         |
| ---------------- | --------------------------------------------------------------- |
| **MEGA Preamp**  | Vintage microphone, instrument and line-level amplification     |
| **MEGA Console** | Recording consoles, channel strips, summing and bus electronics |
| **MEGA Master**  | Analog-inspired and modern precision mastering                  |

All three should consume the shared `dsp-electronics`, `dsp-physical`, `dsp-circuit`, MEGA Dynamics, MEGA EQ and MEGA Tape libraries we have been designing.

The emphasis in this development run will be component behavior, circuit mathematics, nonlinear signal processing and reusable Zig kernels rather than simply creating presets that imitate vintage equipment.

# **Part I — Historical recording electronics**

## **1. The major preamplifier design families**

There are several fundamentally different amplifier architectures worth preserving.

| Architecture                   | Characteristic behavior                                          |
| ------------------------------ | ---------------------------------------------------------------- |
| Transformer-coupled tube       | Magnetic saturation, tube nonlinearity, impedance interaction    |
| Transformerless tube           | Tube transfer characteristics without magnetic input coloration  |
| Discrete Class A transistor    | Asymmetric nonlinear amplification and bias-dependent headroom   |
| Discrete Class AB              | Push-pull amplification and crossover behavior                   |
| Discrete operational amplifier | Feedback-dependent distortion and transient response             |
| Germanium transistor           | Temperature sensitivity, leakage and soft nonlinear behavior     |
| JFET                           | High input impedance and nonlinear voltage-controlled conduction |
| Transformerless solid state    | Low noise, wide bandwidth and precision amplification            |
| Hybrid tube/solid state        | Combined voltage amplification and modern buffering              |
| Magnetic amplifier             | Saturable magnetic core behavior                                 |
| Passive line amplifier         | Transformer and impedance coloration without active gain         |

A major engineering requirement is that these architectures remain genuinely different. We should not implement every preamplifier using the same `tanh()` function with different drive settings.

## **2. Master vintage preamplifier research inventory**

### **1930s–1960s: Tube and broadcast electronics**

These designs are particularly interesting because many were built for radio broadcasting, recording studios, film production and professional telecommunications before modern recording consoles became standardized.

| Hardware reference   | Component modeling targets                           |
| -------------------- | ---------------------------------------------------- |
| Telefunken V72       | Pentode amplification, transformers, feedback        |
| Telefunken V76       | Variable feedback, switched gain, tube amplification |
| Telefunken V77       | Broadcast tube amplification                         |
| Telefunken V78       | High-gain tube electronics                           |
| RCA BA-2             | Transformer-coupled tube amplification               |
| RCA BA-21A           | Broadcast microphone amplification                   |
| RCA OP-6             | Portable high-gain tube preamplification             |
| Western Electric 106 | Early vacuum-tube amplification                      |
| Western Electric 124 | Transformer-coupled amplifier research               |
| Altec 1566A          | Tube microphone amplification                        |
| Altec 1567A          | Tube mixing and summing                              |
| Universal Audio 610  | Tube gain stages and passive equalization            |
| EMI REDD.47          | Tube console amplification                           |
| EMI REDD.37          | Vintage console signal paths                         |
| Ampex 350            | Tape recording amplifier electronics                 |
| Ampex 351            | Tube recording and playback amplification            |
| Collins 356A         | Broadcast amplifier architecture                     |

The V76 is an especially valuable research target because its gain switching combines input attenuation with changes to amplifier feedback. This is more sophisticated than simply increasing the signal before a fixed saturation stage.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.atomheartstudio.com\&sz=32)

atomheartstudio.com



### **1960s–1980s: Discrete transistor electronics**

| Hardware reference | Engineering targets                                    |
| ------------------ | ------------------------------------------------------ |
| Neve 1073          | Discrete transistor stages, transformers, inductive EQ |
| Neve 1081          | Multiband equalization and discrete amplification      |
| Neve 1272          | Line amplification and transformer loading             |
| Neve 1066          | Vintage channel amplification                          |
| Neve 1084          | Expanded equalizer topology                            |
| API 312            | 2520 discrete op-amp and transformers                  |
| API 512            | Discrete microphone amplification                      |
| API 2520           | Discrete operational amplifier                         |
| EMI TG12345        | Transistor console electronics                         |
| Helios Type 69     | Discrete amplification and equalization                |
| Trident A-Range    | Discrete console and EQ architecture                   |
| Trident Series 80  | Channel-strip amplification                            |
| Quad Eight AM-10   | Discrete operational amplification                     |
| Electrodyne 610    | Discrete amplifier and inductive EQ                    |
| Langevin AM-16     | Vintage transistor amplification                       |
| Spectra Sonics 101 | Discrete studio amplifier                              |
| Harrison 32C       | Console filtering and amplification                    |
| MCI JH-400         | Analog console electronics                             |
| SSL 4000 E         | Integrated channel-strip architecture                  |
| SSL 4000 G         | Console summing and bus dynamics                       |
| Studer 169         | Broadcast console electronics                          |
| Studer 961         | Precision analog mixing                                |

The original Neve 1073 documentation includes separate microphone and line-input transformers, sensitivity switching and discrete amplifier boards. The API 312 takes a different approach, built around input/output transformers and a 2520 discrete operational amplifier. These are excellent candidates for separate circuit models.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://medias.audiofanzine.com\&sz=32)

medias.audiofanzine.com+2



### **Modern high-end analog electronics**

| Hardware reference                                   | Modeling direction                                |
| ---------------------------------------------------- | ------------------------------------------------- |
| Chandler Limited Germanium Preamp                    | Germanium transistor behavior and feedback        |
| Chandler Limited REDD.47                             | Vintage tube architecture                         |
| Chandler Limited TG2                                 | EMI-inspired transistor amplification             |
| Manley VoxBox                                        | Tube channel-strip architecture                   |
| Manley Dual Mono Microphone Preamplifier             | Tube amplification                                |
| Avalon VT-737sp                                      | Tube amplification and optical dynamics           |
| Millennia HV-3                                       | Precision transformerless amplification           |
| Grace Design m801                                    | Transparent amplification                         |
| GML 8304                                             | Precision discrete amplification                  |
| Earthworks 1024                                      | Wide-bandwidth amplification                      |
| Focusrite ISA 110                                    | Transformer-coupled precision channel strip       |
| Rupert Neve Designs Shelford Channel                 | Transformer and modern discrete electronics       |
| Rupert Neve Designs Portico II Master Buss Processor | Bus amplification, dynamics and stereo processing |
| Thermionic Culture Vulture                           | Configurable valve nonlinearities                 |
| Overstayer Modular Channel                           | Nonlinear parallel signal processing              |
| SPL GainStation 1                                    | Hybrid amplification                              |
| DW Fearn VT-2                                        | High-voltage tube amplification                   |

This is a preliminary research inventory. Individual component values, revisions and internal circuit arrangements still need to be verified before implementing hardware-specific profiles.

# **Part II — Native product collection**

## **3. MEGA Preamp modules**

| Native module   | Architecture                                   |
| --------------- | ---------------------------------------------- |
| PRE 1935        | Early broadcast tube amplification             |
| PRE 1947        | Transformer-coupled triode                     |
| PRE 1955        | European broadcast pentode                     |
| PRE 1960        | American tube console                          |
| PRE 1967        | British studio tube amplifier                  |
| PRE 1970        | Discrete Class A transistor                    |
| PRE 1971        | Discrete operational amplifier                 |
| PRE Germanium   | Temperature-sensitive transistor amplification |
| PRE Silicon     | Silicon transistor amplifier                   |
| PRE JFET        | High-impedance nonlinear amplifier             |
| PRE Pentode     | Screen-grid tube modeling                      |
| PRE Triode      | Single-ended tube amplification                |
| PRE PushPull    | Balanced tube amplification                    |
| PRE Transformer | Magnetic core and winding behavior             |
| PRE Direct      | Transformerless precision amplification        |
| PRE Hybrid      | Tube and solid-state stages                    |
| PRE Tape        | Vintage tape recording amplifier               |
| PRE Broadcast   | Historical radio electronics                   |
| PRE Master      | Low-distortion mastering line amplifier        |
| PRE Lab         | Fully programmable circuit architecture        |

## **4. Universal preamplifier signal architecture**

```plaintext
Digital audio
     │
     ▼
Voltage calibration
     │
     ▼
Source impedance
     │
     ▼
Input pad / impedance network
     │
     ▼
Input transformer
     │
     ▼
Voltage amplification
     │
     ├──── Negative feedback
     │
     ▼
Nonlinear gain stage
     │
     ▼
Coupling capacitor
     │
     ▼
Output amplifier
     │
     ▼
Output transformer
     │
     ▼
Load impedance
     │
     ▼
Output calibration
```

Every stage should be independently configurable through Studio Lab.

# **Part III — Analog voltage and gain calibration**

## **5. Converting digital audio into virtual voltage**

Before modeling physical components, we need a consistent relationship between digital amplitude and electrical voltage.

The dBu reference is:

\\[ V\_{\mathrm{RMS}}=0.775\cdot10^{dBu/20} \\]

At +4 dBu:

\\[ V\_{\mathrm{RMS}}\approx1.228\text{ V} \\]

For a sine wave:

\\[ V\_{\mathrm{peak}}=\sqrt2V\_{\mathrm{RMS}} \\]

### `calibration.zig`

```zig
const std = @import("std");

pub fn dbToGain(db: f64) f64 {
    return @exp(db * @log(10.0) / 20.0);
}

pub fn gainToDb(gain: f64) f64 {
    return 20.0 *
        @log10(@max(@abs(gain), 1e-15));
}

pub fn dbuToVolts(dbu: f64) f64 {
    return 0.775 * dbToGain(dbu);
}

pub fn voltsToDbu(rms: f64) f64 {
    return gainToDb(rms / 0.775);
}

pub const Calibration = struct {
    reference_dbfs: f64 = -18.0,
    reference_dbu: f64 = 4.0,

    pub fn voltsPerUnit(self: Calibration) f64 {
        return @sqrt(2.0) *
            dbuToVolts(self.reference_dbu) /
            dbToGain(self.reference_dbfs);
    }

    pub fn toVolts(
        self: Calibration,
        sample: f64,
    ) f64 {
        return sample * self.voltsPerUnit();
    }

    pub fn toDigital(
        self: Calibration,
        volts: f64,
    ) f64 {
        return volts / self.voltsPerUnit();
    }
};
```

This convention maps a sine wave with a digital peak level of −18 dBFS to +4 dBu RMS.

### **Proposed calibration profiles**

| Digital reference | Analog reference | Application                    |
| ----------------- | ---------------- | ------------------------------ |
| −24 dBFS          | +4 dBu           | Extended headroom              |
| −20 dBFS          | +4 dBu           | Broadcast and studio alignment |
| −18 dBFS          | +4 dBu           | Default analog modeling        |
| −14 dBFS          | +4 dBu           | Creative saturation            |
| −12 dBFS          | +4 dBu           | Reduced virtual headroom       |

These should be selectable calibration conventions, not mandatory recording levels.

# **Part IV — Transformer physical modeling**

## **6. Ideal transformer behavior**

An audio transformer changes voltage, current and impedance.

For turns ratio:

\\[ n=\frac{N_s}{N_p} \\]

\\[ V_s=nV_p \\]

\\[ I_s=\frac{I_p}{n} \\]

A secondary load reflects into the primary as:

\\[ Z_p=\frac{Z_s}{n^2} \\]

### `transformer_ideal.zig`

```zig
pub const IdealTransformer = struct {
    primary_turns: f64 = 500.0,
    secondary_turns: f64 = 1000.0,

    pub fn ratio(self: IdealTransformer) f64 {
        return self.secondary_turns /
            self.primary_turns;
    }

    pub fn secondaryVoltage(
        self: IdealTransformer,
        primary_voltage: f64,
    ) f64 {
        return primary_voltage * self.ratio();
    }

    pub fn reflectedLoad(
        self: IdealTransformer,
        secondary_impedance: f64,
    ) f64 {
        const n = self.ratio();

        return secondary_impedance / (n * n);
    }
};
```

## **7. Source impedance and transformer loading**

A microphone or instrument source is not an ideal voltage generator.

For a source resistance \\(R_s\\) and input impedance \\(Z_i\\):

\\[ V_i=V_s\frac{Z_i}{R_s+Z_i} \\]

```zig
pub fn loadedVoltage(
    source_voltage: f64,
    source_resistance: f64,
    load_resistance: f64,
) f64 {
    return source_voltage *
        load_resistance /
        (source_resistance + load_resistance);
}
```

For reactive sources and loads, we need complex impedance or a time-domain circuit model.

This is especially important for passive guitar pickups, ribbon microphones and transformer-coupled equipment.

## **8. Real transformer equivalent circuit**

Simplified transformer equivalent circuit. Secondary winding resistance, interwinding capacitance and other parasitics can be added to the network.

The physical model should contain:

| Component                    | Audible influence                             |
| ---------------------------- | --------------------------------------------- |
| Primary winding resistance   | Signal loss and thermal noise                 |
| Secondary winding resistance | Output loading                                |
| Magnetizing inductance       | Low-frequency response                        |
| Leakage inductance           | High-frequency response                       |
| Interwinding capacitance     | Resonance and phase response                  |
| Core loss resistance         | Frequency-dependent loss                      |
| Magnetic saturation          | Nonlinear low-frequency behavior              |
| Hysteresis                   | Magnetic memory and distortion                |
| DC magnetization             | Asymmetric saturation                         |
| Load impedance               | Frequency response and distortion interaction |

## **9. Faraday's law and magnetic flux**

\\[ V=N\frac{d\Phi}{dt} \\]

For a magnetic core with cross-sectional area \\(A\\):

\\[ \Phi=AB \\]

Therefore:

\\[ \frac{dB}{dt}=\frac{V}{NA} \\]

For sinusoidal excitation:

\\[ B\_{\mathrm{peak}}= \frac{V\_{\mathrm{peak}}}{2\pi fNA} \\]

This explains why transformers tend to approach magnetic saturation more easily at low frequencies.

### **Transformer magnetic flux laboratory**

Primary peak voltage

4.0 V

Frequency

50 Hz

Primary turns

500

Core cross section

1.0 cm²

Calculated peak flux density

# **0.2546 T**

Dashed lines illustrate ±1.5 T, not a universal core saturation limit. Actual limits depend on magnetic material and construction.

## **10. Nonlinear magnetizing inductance**

A useful reduced magnetic constitutive relationship is:

\\[ B(H)=\mu_0H+B_s\tanh(H/H_0) \\]

The differential permeability is:

\\[ \frac{dB}{dH}= \mu_0+ \frac{B_s}{H_0} \left[1-\tanh^2(H/H_0)\right] \\]

As the core approaches saturation, differential permeability decreases.

### `magnetic_core.zig`

```zig
const std = @import("std");

pub const MagneticCore = struct {
    saturation_flux: f64 = 1.5,
    field_scale: f64 = 80.0,

    pub const mu0 = 1.25663706212e-6;

    pub fn fluxDensity(
        self: MagneticCore,
        field: f64,
    ) f64 {
        return mu0 * field +
            self.saturation_flux *
            std.math.tanh(
                field / self.field_scale,
            );
    }

    pub fn permeability(
        self: MagneticCore,
        field: f64,
    ) f64 {
        const t = std.math.tanh(
            field / self.field_scale,
        );

        return mu0 +
            self.saturation_flux /
            self.field_scale *
            (1.0 - t * t);
    }

    pub fn inductance(
        self: MagneticCore,
        turns: f64,
        area: f64,
        path_length: f64,
        field: f64,
    ) f64 {
        return turns * turns *
            area / path_length *
            self.permeability(field);
    }
};
```

This model describes anhysteretic saturation. It does not yet reproduce a magnetic hysteresis loop.

## **11. Magnetic hysteresis using distributed play operators**

For a computationally efficient magnetic-memory approximation:

\\[ p_i[n]= \operatorname{clamp} \left( p_i[n-1], H[n]-r_i, H[n]+r_i \right) \\]

A weighted sum of these states produces history-dependent magnetization.

```zig
pub fn HysteresisBank(comptime N: usize) type {
    return struct {
        const Self = @This();

        memory: [N]f64 =
            [_]f64{0.0} ** N,

        thresholds: [N]f64 =
            [_]f64{1.0} ** N,

        weights: [N]f64 =
            [_]f64{0.0} ** N,

        pub fn process(
            self: *Self,
            field: f64,
        ) f64 {
            var magnetization: f64 = 0.0;

            for (0..N) |i| {
                const r = self.thresholds[i];

                self.memory[i] = @max(
                    field - r,
                    @min(
                        field + r,
                        self.memory[i],
                    ),
                );

                magnetization +=
                    self.weights[i] *
                    self.memory[i];
            }

            return magnetization;
        }
    };
}
```

The thresholds and weights should be fitted to measured hysteresis loops.

For higher-fidelity transformer research, we should investigate Jiles–Atherton, Preisach and energy-based magnetic models.

# **Part V — Vacuum-tube amplification**

## **12. Triode plate-current model**

A simplified space-charge model:

\\[ I_p= K \left[ V_g+\frac{V_p}{\mu} \right]\_+^{3/2} \\]

Where:

- \\(V_g\\) is grid-to-cathode voltage.
- \\(V_p\\) is plate-to-cathode voltage.
- \\(\mu\\) is amplification factor.
- \\(K\\) is a fitted perveance parameter.

### `triode.zig`

```zig
pub const Triode = struct {
    amplification: f64 = 100.0,

    perveance: f64 = 0.001,

    pub fn plateCurrent(
        self: Triode,
        grid_voltage: f64,
        plate_voltage: f64,
    ) f64 {
        const u = @max(
            0.0,
            grid_voltage +
            plate_voltage /
                self.amplification,
        );

        return self.perveance *
            u * @sqrt(u);
    }

    pub fn transconductance(
        self: Triode,
        grid_voltage: f64,
        plate_voltage: f64,
    ) f64 {
        const u = @max(
            0.0,
            grid_voltage +
            plate_voltage /
                self.amplification,
        );

        return 1.5 *
            self.perveance *
            @sqrt(u);
    }

    pub fn plateConductance(
        self: Triode,
        grid_voltage: f64,
        plate_voltage: f64,
    ) f64 {
        return self.transconductance(
            grid_voltage,
            plate_voltage,
        ) / self.amplification;
    }
};
```

This is a reduced triode equation. More accurate models should incorporate Koren-style equations, grid conduction and measured characteristic curves.

## **13. Solving the tube load line**

For a plate resistor \\(R_p\\) and supply \\(V_B\\):

\\[ V_p=V_B-R_pI_p \\]

Substituting the tube equation:

\\[ F(V_p)= \frac{V_p-V_B}{R_p} +I_p(V_g,V_p)=0 \\]

The derivative:

\\[ F'(V_p)= \frac1{R_p} +\frac{\partial I_p}{\partial V_p} \\]

### **Native implicit tube-stage solver**

```zig
pub const TubeStage = struct {
    tube: Triode = .{},

    supply: f64 = 250.0,
    plate_resistance: f64 = 100_000.0,

    grid_bias: f64 = -1.5,

    plate_voltage: f64 = 150.0,

    failures: u64 = 0,

    pub fn process(
        self: *TubeStage,
        input: f64,
    ) f64 {
        const vg = input + self.grid_bias;

        var lo: f64 = 0.0;
        var hi: f64 = self.supply;

        const at_zero =
            -self.supply /
                self.plate_resistance +
            self.tube.plateCurrent(vg, 0.0);

        if (at_zero > 0.0) {
            // Reduced tube model is outside
            // its supported operating region.
            self.failures +%= 1;
            return self.plate_voltage;
        }

        var vp = @max(
            lo,
            @min(hi, self.plate_voltage),
        );

        for (0..24) |_| {
            const current =
                self.tube.plateCurrent(vg, vp);

            const residual =
                (vp - self.supply) /
                    self.plate_resistance +
                current;

            if (@abs(residual) < 1e-10) {
                self.plate_voltage = vp;
                return vp;
            }

            if (residual > 0.0) {
                hi = vp;
            } else {
                lo = vp;
            }

            const derivative =
                1.0 / self.plate_resistance +
                self.tube.plateConductance(
                    vg, vp,
                );

            const candidate =
                vp - residual / derivative;

            vp = if (
                candidate > lo and
                candidate < hi
            )
                candidate
            else
                0.5 * (lo + hi);
        }

        self.failures +%= 1;

        return self.plate_voltage;
    }
};
```

This solves a static resistor-loaded triode stage using safeguarded Newton iteration.

A complete tube preamplifier also requires cathode bias, coupling capacitors, grid current, power-supply dynamics and output loading.

## **14. Cathode bias and bypass capacitors**

The cathode voltage is approximately:

\\[ V_k=I_kR_k \\]

With a bypass capacitor:

\\[ C_k\frac{dV_k}{dt} = I_k-\frac{V_k}{R_k} \\]

```zig
pub const CathodeBias = struct {
    voltage: f64 = 0.0,

    resistance: f64 = 1500.0,
    capacitance: f64 = 22e-6,

    pub fn process(
        self: *CathodeBias,
        cathode_current: f64,
        dt: f64,
    ) f64 {
        const target =
            cathode_current *
            self.resistance;

        const tau =
            self.resistance *
            self.capacitance;

        self.voltage =
            target +
            (self.voltage - target) *
            @exp(-dt / @max(tau, 1e-12));

        return self.voltage;
    }
};
```

Cathode voltage changes the effective grid-to-cathode voltage:

\\[ V\_{gk}=V_g-V_k \\]

This creates signal-dependent bias movement and dynamic compression.

For accurate simulation, the cathode voltage and plate current should be solved together.

## **15. Grid current and blocking distortion**

When the grid approaches positive voltage relative to the cathode, grid current can charge the input coupling capacitor.

A simplified grid conduction law:

\\[ I_g= I_s \left( e^{V\_{gk}/V_T^\*}-1 \right) \\]

For positive grid voltage only.

```zig
pub fn gridCurrent(
    grid_to_cathode: f64,
    saturation_current: f64,
    voltage_scale: f64,
) f64 {
    if (grid_to_cathode <= 0.0)
        return 0.0;

    const exponent = @min(
        30.0,
        grid_to_cathode /
            @max(voltage_scale, 1e-6),
    );

    return saturation_current *
        (@exp(exponent) - 1.0);
}
```

The coupling capacitor then retains a temporary bias shift.

This produces recovery behavior that a static waveshaper cannot reproduce.

## **16. Vintage tube research library**

| Tube          | Research application            |
| ------------- | ------------------------------- |
| 12AX7 / ECC83 | High-gain triode                |
| 12AU7 / ECC82 | Lower-gain triode               |
| 12AT7 / ECC81 | Higher-current triode           |
| 6SN7          | Medium-gain dual triode         |
| 6SL7          | High-gain dual triode           |
| 6072 / 12AY7  | Low-noise voltage amplification |
| EF86          | Audio pentode                   |
| EF804S        | Broadcast pentode               |
| E83F          | Pentode amplification           |
| 6386          | Variable-mu gain control        |
| 6BA6          | Remote-cutoff pentode           |
| 6L6           | Power amplification             |
| EL84          | Power pentode                   |
| EL34          | Power pentode                   |

Each tube should have a parameter file containing measured plate curves, transconductance, amplification factor, capacitances and supported operating regions.

# **Part VI — Pentode amplification**

## **17. Screen-grid behavior**

Unlike a triode, a pentode's plate current is strongly influenced by its screen-grid voltage.

A simplified behavioral relationship:

\\[ I_p= K [V_g+\alpha V_s]\_+^\gamma \frac{V_p}{V_p+V_k} \\]

The last term approximates the low-plate-voltage knee.

```zig
const std = @import("std");

pub const Pentode = struct {
    perveance: f64 = 0.00001,

    screen_coupling: f64 = 0.02,

    exponent: f64 = 1.5,

    knee_voltage: f64 = 20.0,

    pub fn plateCurrent(
        self: Pentode,
        grid_voltage: f64,
        screen_voltage: f64,
        plate_voltage: f64,
    ) f64 {
        const control = @max(
            0.0,
            grid_voltage +
            self.screen_coupling *
                screen_voltage,
        );

        const vp = @max(plate_voltage, 0.0);

        return self.perveance *
            std.math.pow(
                f64,
                control,
                self.exponent,
            ) *
            vp / (vp + self.knee_voltage);
    }
};
```

This is an original reduced pentode surrogate. It is not a validated model of any specific broadcast tube.

Pentode screen-current behavior, screen-supply impedance and secondary emission are important additional research areas.

# **Part VII — Discrete Class A transistor amplification**

## **18. Common-emitter transistor stage**

For a simplified forward-active BJT:

\\[ I_C= I_S e^{V\_{BE}/V_T} \\]

With emitter degeneration:

\\[ V\_{BE}=V_B-I_ER_E \\]

Assuming:

\\[ I_E\approx I_C(1+1/\beta) \\]

The nonlinear equation becomes:

\\[ I_C= I_S \exp\left( \frac{ V_B-I_C(1+1/\beta)R_E }{V_T} \right) \\]

Emitter degeneration introduces local negative feedback and changes both gain and distortion.

## **19. Native implicit transistor stage**

```zig
pub const ClassAStage = struct {
    supply: f64 = 24.0,

    collector_resistance: f64 = 2200.0,
    emitter_resistance: f64 = 220.0,

    saturation_current: f64 = 1e-14,

    beta: f64 = 150.0,

    bias_voltage: f64 = 1.5,

    temperature: f64 = 298.15,

    collector_current: f64 = 0.003,

    pub fn process(
        self: *ClassAStage,
        input: f64,
    ) f64 {
        const vt =
            1.380649e-23 *
            self.temperature /
            1.602176634e-19;

        const vb =
            input + self.bias_voltage;

        const re =
            self.emitter_resistance *
            (1.0 + 1.0 / self.beta);

        // Solve in log-current coordinates.
        var u = @log(
            @max(
                self.collector_current,
                1e-18,
            ),
        );

        const log_is =
            @log(self.saturation_current);

        for (0..16) |_| {
            const current = @exp(u);

            const residual =
                u - log_is -
                (vb - current * re) / vt;

            const derivative =
                1.0 + current * re / vt;

            if (@abs(residual) < 1e-10)
                break;

            const step = residual / derivative;

            u -= @max(
                -2.0,
                @min(2.0, step),
            );
        }

        const current = @exp(u);

        // Approximate saturation boundary.
        const maximum_current =
            self.supply /
            (self.collector_resistance + re);

        self.collector_current =
            @min(current, maximum_current);

        return self.supply -
            self.collector_current *
            self.collector_resistance;
    }
};
```

This is a useful starting point for discrete amplifier modeling, but it is restricted to a simplified forward-active model with approximate saturation.

A complete Neve-inspired amplifier requires multiple coupled transistor stages, actual feedback networks and transformer loading.

# **Part VIII — Germanium transistor modeling**

## **20. Why germanium behaves differently**

Germanium transistors generally require different leakage, temperature and junction parameters from silicon devices.

| Property                | Germanium modeling emphasis         |
| ----------------------- | ----------------------------------- |
| Bandgap                 | Lower than silicon                  |
| Leakage                 | Often substantially higher          |
| Temperature sensitivity | Strong                              |
| Current gain            | Device-dependent variation          |
| Junction voltage        | Different operating characteristics |
| Noise                   | Device and bias dependent           |
| Saturation              | Requires measured curves            |

Rather than imposing a generic soft-clipping curve, we should use semiconductor-specific parameters.

```zig
pub const SemiconductorMaterial = struct {
    bandgap_ev: f64,
    reference_saturation_current: f64,
    temperature_exponent: f64,
};

pub const silicon = SemiconductorMaterial{
    .bandgap_ev = 1.12,
    .reference_saturation_current = 1e-14,
    .temperature_exponent = 3.0,
};

pub const germanium = SemiconductorMaterial{
    .bandgap_ev = 0.66,
    .reference_saturation_current = 1e-8,
    .temperature_exponent = 3.0,
};
```

The saturation-current values are illustrative and should not be treated as universal material constants.

Reuse the temperature-dependent saturation-current equations from our previous physical electronics library.

# **Part IX — JFET amplification**

## **21. JFET transfer characteristic**

For a simplified n-channel JFET operating in its saturation region:

\\[ I_D= I\_{DSS} \left( 1-\frac{V\_{GS}}{V_P} \right)^2 \\]

Where \\(V_P\\) is the negative pinch-off voltage.

```zig
pub const JFET = struct {
    idss: f64 = 0.005,

    pinch_off: f64 = -3.0,

    pub fn drainCurrent(
        self: JFET,
        gate_source: f64,
    ) f64 {
        const x = @max(
            0.0,
            @min(
                1.0,
                1.0 -
                gate_source /
                    self.pinch_off,
            ),
        );

        return self.idss * x * x;
    }
};
```

This reduced model assumes reverse-biased gate operation and sufficient drain-source voltage.

For accurate amplifier modeling, include the triode region, channel-length modulation, gate conduction and parasitic capacitances.

JFET stages are particularly valuable for high-impedance instrument inputs and microphone electronics.

# **Part X — Discrete operational amplifiers**

## **22. Feedback-dependent distortion**

For a linear amplifier with open-loop gain \\(A\\) and feedback factor \\(\beta\\):

\\[ G\_{\mathrm{closed}}= \frac{A}{1+A\beta} \\]

For large open-loop gain:

\\[ G\_{\mathrm{closed}}\approx\frac1\beta \\]

Negative feedback also modifies the nonlinear transfer function.

A reduced saturating amplifier:

\\[ y= V_s\tanh \left[ \frac{A(x-\beta y)}{V_s} \right] \\]

This is an implicit nonlinear equation.

## **23. Native nonlinear feedback amplifier**

```zig
const std = @import("std");

pub const FeedbackAmplifier = struct {
    open_loop_gain: f64 = 1000.0,

    feedback: f64 = 0.1,

    output_limit: f64 = 12.0,

    pub fn process(
        self: FeedbackAmplifier,
        input: f64,
    ) f64 {
        const rail = self.output_limit;

        var lo = -rail;
        var hi = rail;

        var y = @max(
            lo,
            @min(
                hi,
                input /
                @max(self.feedback, 1e-9),
            ),
        );

        for (0..24) |_| {
            const u =
                self.open_loop_gain *
                (input - self.feedback * y) /
                rail;

            const t = std.math.tanh(u);

            const residual =
                y - rail * t;

            if (@abs(residual) < 1e-10)
                return y;

            if (residual > 0.0) {
                hi = y;
            } else {
                lo = y;
            }

            const derivative =
                1.0 +
                self.open_loop_gain *
                self.feedback *
                (1.0 - t * t);

            const candidate =
                y - residual / derivative;

            y = if (
                candidate > lo and
                candidate < hi
            )
                candidate
            else
                0.5 * (lo + hi);
        }

        return y;
    }
};
```

This is a static feedback amplifier surrogate. To model an API-style discrete amplifier properly, we must add differential input stages, voltage amplification, frequency compensation, output transistors, current limits and dynamic feedback.

# **Part XI — Class AB and crossover distortion**

## **24. Push-pull output stages**

A push-pull amplifier uses complementary devices to amplify positive and negative signal excursions.

An underbiased output stage can introduce a nonlinear dead zone around zero.

\\[ y(x)= \begin{cases} x-d,&x>d\\\ 0,&|x|\leq d\\\ x+d,&x<-d \end{cases} \\]

```zig
pub fn crossoverStage(
    input: f64,
    dead_zone: f64,
) f64 {
    const d = @max(dead_zone, 0.0);

    return @max(input - d, 0.0) +
        @min(input + d, 0.0);
}
```

A correctly biased Class AB stage should have much less crossover distortion.

Exaggerated crossover distortion transfer curve. A real transistor output stage has a smoother, bias-dependent transition.

Production modeling should solve the complementary transistor conduction currents and thermal bias network rather than use this idealized dead zone.

# **Part XII — Analog harmonic control**

## **25. Even and odd harmonic generation**

A general nonlinear transfer function can be expressed as:

\\[ y=a_1x+a_2x^2+a_3x^3+a_4x^4+\cdots \\]

Even-order terms introduce asymmetry and even harmonics. Odd-order terms can produce symmetric compression and odd harmonics.

Chebyshev polynomials are particularly useful for controlled harmonic generation.

\\[ T_2(x)=2x^2-1 \\]

\\[ T_3(x)=4x^3-3x \\]

\\[ T_4(x)=8x^4-8x^2+1 \\]

\\[ T_5(x)=16x^5-20x^3+5x \\]

## **26. Native harmonic processor**

```zig
pub const HarmonicProcessor = struct {
    gains: [5]f64 = .{
        1.0, 0.02, 0.01, 0.0, 0.0,
    },

    pub fn process(
        self: HarmonicProcessor,
        input: f64,
    ) f64 {
        const x = @max(
            -1.0, @min(1.0, input),
        );

        var previous: f64 = 1.0;
        var current: f64 = x;

        var output: f64 = 0.0;

        for (self.gains) |gain| {
            output += gain * current;

            const next =
                2.0 * x * current - previous;

            previous = current;
            current = next;
        }

        return output;
    }
};
```

For a unit-amplitude sine or cosine, these terms generate specific harmonic orders. For arbitrary musical signals, they also generate intermodulation products.

This is useful for mastering-grade creative harmonic enhancement, but it is not a substitute for circuit modeling.

## **27. Harmonic design laboratory**

### **Mastering harmonic generator**

Second harmonic

8.0%

Third harmonic

4.0%

Fourth harmonic

1.0%

Fifth harmonic

0.5%

Calculated THD for a unit sinusoid

# **9.01%**

Export harmonic coefficientsIllustrative harmonic synthesis. The THD value does not predict distortion on complex musical material.

# **Part XIII — Mastering-grade analog equalizers**

## **28. Master equalizer research collection**

| Hardware reference               | Technology                                   |
| -------------------------------- | -------------------------------------------- |
| Pultec EQP-1A                    | Passive LC equalization and makeup amplifier |
| Pultec MEQ-5                     | Passive midrange equalization                |
| EMI RS56                         | Vintage passive equalization                 |
| Manley Massive Passive           | Multiband interactive passive EQ             |
| SPL Passeq                       | Passive mastering equalization               |
| GML 8200                         | Precision parametric equalization            |
| GML 9500                         | Mastering parametric EQ                      |
| Sontec MES-432                   | Precision mastering equalization             |
| Massenburg DesignWorks MDWEQ     | Precision digital EQ                         |
| Dangerous Music BAX EQ           | Broad shelving equalization                  |
| Bettermaker Mastering Equalizer  | Digitally controlled analog EQ               |
| Chandler Limited Curve Bender    | Vintage-inspired stepped equalization        |
| Chandler Limited Little Devil EQ | Discrete analog EQ                           |
| API 550A                         | Proportional-Q equalization                  |
| API 5500                         | Stereo analog equalization                   |
| Millennia NSEQ-2                 | Dual amplifier architecture and precision EQ |
| Weiss EQ1                        | Digital mastering equalization               |

The original Pultec architecture consists of a passive equalizing network followed by amplification that compensates for insertion loss. Its distinctive low-frequency boost and attenuation interaction is also an important creative modeling target.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://funkwerkes.com\&sz=32)

funkwerkes.com+1



## **29. Inductor and capacitor resonance**

The resonant frequency of an ideal LC network:

\\[ f_0=\frac1{2\pi\sqrt{LC}} \\]

For a series RLC circuit:

\\[ Q=\frac1R\sqrt{\frac LC} \\]

```zig
const std = @import("std");

pub fn lcFrequency(
    inductance: f64,
    capacitance: f64,
) f64 {
    return 1.0 /
        (
            2.0 * std.math.pi *
            @sqrt(
                inductance * capacitance,
            )
        );
}

pub fn seriesRlcQ(
    resistance: f64,
    inductance: f64,
    capacitance: f64,
) f64 {
    return @sqrt(
        inductance / capacitance,
    ) / resistance;
}

pub fn capacitorForFrequency(
    frequency: f64,
    inductance: f64,
) f64 {
    const omega =
        2.0 * std.math.pi * frequency;

    return 1.0 /
        (omega * omega * inductance);
}
```

## **30. Native RLC circuit solver**

For a series RLC circuit:

\\[ L\frac{dI}{dt} = V_i-RI-V_C \\]

\\[ C\frac{dV_C}{dt}=I \\]

Using trapezoidal integration, define:

\\[ h=\frac{\Delta t}{2} \\]

\\[ a=1+\frac{hR}{L} +\frac{h^2}{LC} \\]

The resulting update can be solved directly.

```zig
pub const SeriesRLC = struct {
    current: f64 = 0.0,

    capacitor_voltage: f64 = 0.0,

    previous_input: f64 = 0.0,

    resistance: f64 = 1000.0,
    inductance: f64 = 0.1,
    capacitance: f64 = 100e-9,

    pub const Outputs = struct {
        resistor: f64,
        capacitor: f64,
        inductor: f64,
    };

    pub fn process(
        self: *SeriesRLC,
        input: f64,
        dt: f64,
    ) Outputs {
        const h = dt * 0.5;

        const l = self.inductance;
        const c = self.capacitance;
        const r = self.resistance;

        const a =
            1.0 +
            h * r / l +
            h * h / (l * c);

        const rhs =
            self.current +
            h / l *
            (
                input +
                self.previous_input -
                r * self.current -
                2.0 * self.capacitor_voltage -
                h * self.current / c
            );

        const next_current = rhs / a;

        self.capacitor_voltage +=
            h / c *
            (self.current + next_current);

        self.current = next_current;
        self.previous_input = input;

        const vr = r * self.current;

        return .{
            .resistor = vr,
            .capacitor =
                self.capacitor_voltage,

            .inductor =
                input -
                vr -
                self.capacitor_voltage,
        };
    }
};
```

This is a genuine reduced physical circuit model with separate resistor, capacitor and inductor voltages.

The Pultec network itself is more complex and must be transcribed from its schematic.

## **31. Pultec-inspired low-frequency boost and cut**

For a first functional approximation, combine two shelves with different turnover frequencies:

\\[ H(z)= H\_{\mathrm{boost}}(z) H\_{\mathrm{attenuation}}(z) \\]

If the attenuation shelf acts over a wider frequency region than the boost shelf, their interaction can produce a bass lift followed by a broad dip.

━ Boost━ Attenuation━ Combined

Conceptual Pultec-style response. This is an illustrative curve, not a measured or circuit-simulated hardware response.

Our eventual passive equalizer should calculate the interactions between resistors, inductors, capacitors, switches and amplifier loading directly.

## **32. Proportional-Q equalization**

Some vintage console equalizers use narrower bandwidth as boost or attenuation increases.

An original control law:

\\[ Q=Q\_{\min}+ (Q\_{\max}-Q\_{\min}) \left( \frac{|G\_{\mathrm{dB}}|}{G\_{\max}} \right)^\alpha \\]

```zig
const std = @import("std");

pub fn proportionalQ(
    gain_db: f64,
    maximum_gain: f64,
    minimum_q: f64,
    maximum_q: f64,
    curvature: f64,
) f64 {
    const amount = @min(
        1.0,
        @abs(gain_db) /
            @max(maximum_gain, 1e-6),
    );

    return minimum_q +
        (maximum_q - minimum_q) *
        std.math.pow(
            f64,
            amount,
            curvature,
        );
}
```

This can feed the bell filters from MEGA EQ.

The curve should be fitted separately for each historical equalizer.

# **Part XIV — Mastering compressor research**

## **33. Analog and digital mastering dynamics**

| Hardware reference                | Research architecture                |
| --------------------------------- | ------------------------------------ |
| Fairchild 670                     | Variable-mu tube compression         |
| Manley Variable Mu                | Stereo tube compression              |
| Chandler Limited TG1              | Diode-bridge compression             |
| Neve 33609                        | Diode-bridge dynamics                |
| Neve 2254                         | Vintage bridge compression           |
| SSL G Series Bus Compressor       | VCA bus dynamics                     |
| API 2500                          | VCA compression and detector shaping |
| Pendulum OCL-2                    | Optical compression                  |
| Pendulum ES-8                     | Tube dynamics                        |
| Tube-Tech SMC 2B                  | Multiband optical compression        |
| Tube-Tech LCA 2B                  | Tube compression                     |
| Shadow Hills Mastering Compressor | Optical and discrete dynamics        |
| Elysia Alpha Compressor           | Precision mastering dynamics         |
| Weiss DS1-MK3                     | Digital mastering compression        |
| Maselec MLA-2                     | Stereo mastering compression         |
| Maselec MLA-3                     | Multiband dynamics                   |
| Crane Song STC-8                  | Discrete mastering dynamics          |
| Dangerous Music Compressor        | Precision analog dynamics            |
| Drawmer 1973                      | Multiband compression                |

Our previous MEGA Dynamics library provides the fundamental gain computers and detector models. Now we should concentrate on the specialized behavior needed for mastering.

## **34. Variable-mu gain law**

A variable-mu tube changes its effective transconductance as the control bias changes.

For a simplified triode:

\\[ g_m= \frac32K \sqrt{ V_g+\frac{V_p}{\mu} } \\]

A reduced voltage gain:

\\[ A_v= -\frac{g_mR_L} {1+R_L/r_p} \\]

Where:

\\[ r_p=\frac{\mu}{g_m} \\]

```zig
pub fn tubeVoltageGain(
    transconductance: f64,
    amplification: f64,
    load: f64,
) f64 {
    const gm =
        @max(transconductance, 1e-12);

    const plate_resistance =
        amplification / gm;

    return -gm * load /
        (1.0 + load / plate_resistance);
}
```

A real variable-mu compressor requires a remote-cutoff tube characteristic, balanced gain stages and a sidechain-controlled bias network.

The generic triode equation alone will not reproduce the behavior of a 6386 gain-control tube.

## **35. Program-dependent release**

Vintage mastering compressors often exhibit multiple release mechanisms.

A two-state control voltage:

\\[ E=wE_f+(1-w)E_s \\]

Where the slow state represents longer-term program history.

```zig
pub const ProgramRelease = struct {
    fast: f64 = 0.0,
    slow: f64 = 0.0,

    attack: f64 = 0.01,

    fast_release: f64 = 0.15,
    slow_release: f64 = 1.5,

    slow_weight: f64 = 0.3,

    fn follow(
        state: f64,
        target: f64,
        attack: f64,
        release: f64,
        dt: f64,
    ) f64 {
        const tau = if (target > state)
            attack
        else
            release;

        return target +
            (state - target) *
            @exp(-dt / @max(tau, 1e-6));
    }

    pub fn process(
        self: *ProgramRelease,
        target_reduction: f64,
        dt: f64,
    ) f64 {
        const target =
            @max(target_reduction, 0.0);

        self.fast = follow(
            self.fast,
            target,
            self.attack,
            self.fast_release,
            dt,
        );

        self.slow = follow(
            self.slow,
            target,
            self.attack,
            self.slow_release,
            dt,
        );

        return
            self.fast *
                (1.0 - self.slow_weight) +
            self.slow *
                self.slow_weight;
    }
};
```

This is a generic dual-time-constant detector, not an exact Fairchild time-constant circuit.

## **36. Mastering stereo linking**

A mastering compressor must avoid unintended stereo image movement.

Possible detector linking methods include:

\\[ D\_{\max}=\max(D_L,D_R) \\]

\\[ D\_{\mathrm{RMS}}= \sqrt{\frac{D_L^2+D_R^2}{2}} \\]

```zig
pub fn stereoDetector(
    left: f64,
    right: f64,
    link: f64,
) [2]f64 {
    const l = @abs(left);
    const r = @abs(right);

    const shared = @max(l, r);

    const m = @max(
        0.0, @min(1.0, link),
    );

    return .{
        l + m * (shared - l),
        r + m * (shared - r),
    };
}
```

At full linking, both channels receive the same detector input. Their gain-control states should also remain synchronized.

# **Part XV — Analog console summing**

## **37. What makes analog summing different?**

Ideal digital summing is simply:

\\[ y[n]=\sum_i x_i[n] \\]

There is nothing inherently inferior about this operation.

Analog summing introduces additional physical mechanisms:

| Mechanism          | Modeling direction                     |
| ------------------ | -------------------------------------- |
| Summing resistors  | Impedance and thermal noise            |
| Bus amplifier      | Nonlinear amplification                |
| Channel crosstalk  | Frequency-dependent coupling           |
| Fader loading      | Gain-dependent circuit behavior        |
| Power rails        | Shared headroom and supply interaction |
| Transformers       | Magnetic behavior                      |
| Channel tolerances | Persistent channel variation           |
| Bus saturation     | Signal-dependent harmonic generation   |

We should model these mechanisms individually rather than add arbitrary distortion to every channel.

## **38. Passive resistive summing**

\\[ V\_{\mathrm{bus}}= \frac{ \sum_i V_i/R_i }{ 1/R_L+\sum_i1/R_i } \\]

```zig
pub fn passiveSum(
    channels: []const f64,
    resistances: []const f64,
    load: f64,
) f64 {
    var current: f64 = 0.0;

    var conductance: f64 =
        1.0 / load;

    for (channels, resistances) |x, r| {
        current += x / r;
        conductance += 1.0 / r;
    }

    return current / conductance;
}
```

This represents a passive summing node. Active virtual-earth summing has a different transfer relationship.

## **39. Active summing amplifier**

For an ideal inverting summing amplifier:

\\[ V_o=-R_f\sum_i\frac{V_i}{R_i} \\]

```zig
pub fn activeSum(
    channels: []const f64,
    resistances: []const f64,
    feedback_resistance: f64,
) f64 {
    var current: f64 = 0.0;

    for (channels, resistances) |x, r| {
        current += x / r;
    }

    return -feedback_resistance *
        current;
}
```

The resulting voltage can feed a nonlinear amplifier model with finite output current and headroom.

## **40. Console crosstalk**

A simple channel coupling model:

\\[ y_i=x_i+\sum\_{j\ne i}c\_{ij}x_j \\]

A crosstalk level of −80 dB corresponds to an amplitude ratio of:

\\[ c=10^{-80/20}=0.0001 \\]

```zig
pub fn adjacentCrosstalk(
    left_neighbor: f64,
    channel: f64,
    right_neighbor: f64,
    coupling_db: f64,
) f64 {
    const gain = dbToGain(coupling_db);

    return channel +
        gain *
        (left_neighbor + right_neighbor);
}
```

The production version should support frequency-dependent crosstalk, channel layout and correlated power-supply noise.

### **Console profiles**

| Profile            | Primary architecture                         |
| ------------------ | -------------------------------------------- |
| British 1970       | Transformer and discrete Class A             |
| American 1971      | Discrete operational amplifiers              |
| Broadcast 1955     | Tube amplification                           |
| British 1980       | Integrated channel processing                |
| German Precision   | Low-distortion broadcast electronics         |
| Tape Studio        | Recording amplifiers and magnetic processing |
| Modern Transparent | Minimal coloration                           |
| Experimental       | User-defined electrical network              |

# **Part XVI — MEGA Master mastering workstation**

## **41. Modern mastering research targets**

| Plugin reference             | Feature targets                             |
| ---------------------------- | ------------------------------------------- |
| iZotope Ozone                | Integrated mastering workflow and analysis  |
| FabFilter Pro-L 2            | Lookahead limiting and true-peak management |
| FabFilter Pro-Q 4            | Precision and spectral equalization         |
| DMG Audio Limitless          | Multiband limiting                          |
| DMG Audio Equilibrium        | Flexible precision equalization             |
| Tokyo Dawn Labs Limiter 6 GE | Modular peak and dynamics control           |
| TDR Kotelnikov GE            | Precision mastering compression             |
| Newfangled Audio Elevate     | Perceptual multiband limiting               |
| Newfangled Audio Saturate    | Spectrally informed clipping                |
| Kazrog KClip 3               | Oversampled clipping                        |
| StandardCLIP                 | Precision clipping                          |
| sonible smart:limit          | Adaptive mastering dynamics                 |
| Soundtheory Gullfoss         | Adaptive spectral balance                   |
| Soundtheory Kraftur          | Multiband nonlinear processing              |
| oeksound soothe2             | Dynamic resonance suppression               |
| Mastering The Mix REFERENCE  | Reference-track comparison                  |
| ADPTR AUDIO Metric AB        | Reference and analysis workflow             |
| Youlean Loudness Meter       | Loudness measurement                        |
| Voxengo SPAN                 | Spectrum analysis                           |
| Weiss MM-1                   | Mastering loudness processing               |

These are architectural research targets, not a current feature-by-feature competitive audit.

## **42. Master native module lineup**

| Module              | Function                              |
| ------------------- | ------------------------------------- |
| Master Pre          | Analog line amplification             |
| Master Transformer  | Magnetic coloration                   |
| Master Passive EQ   | Inductive and passive equalization    |
| Master Precision EQ | High-resolution digital EQ            |
| Master Tilt         | Broad tonal balancing                 |
| Master Dynamic EQ   | Frequency-selective dynamics          |
| Master Mu           | Variable-mu compression               |
| Master VCA          | Precision bus compression             |
| Master Optical      | Optical gain control                  |
| Master Spectral     | Adaptive spectral processing          |
| Master Multiband    | Independent frequency-band dynamics   |
| Master Harmonics    | Controlled nonlinear enhancement      |
| Master Tape         | Mastering tape machine                |
| Master Width        | Frequency-dependent stereo processing |
| Master Mono         | Low-frequency stereo management       |
| Master Transient    | Attack and sustain control            |
| Master Clip         | Oversampled peak clipping             |
| Master Limit        | Lookahead true-peak limiting          |
| Master Dither       | Final quantization processing         |
| Master Reference    | Reference-track comparison            |
| Master Meter        | Loudness and peak analysis            |
| Master Codec        | Distribution-format preview           |
| Master Assistant    | Analysis-based suggestions            |
| Master Album        | Multi-track album mastering           |

# **Part XVII — Precision mastering equalization**

## **43. Mid-side processing**

Use an orthonormal transform:

\\[ M=\frac{L+R}{\sqrt2} \\]

\\[ S=\frac{L-R}{\sqrt2} \\]

The inverse:

\\[ L=\frac{M+S}{\sqrt2} \\]

\\[ R=\frac{M-S}{\sqrt2} \\]

```zig
pub fn encodeMS(
    left: f64,
    right: f64,
) [2]f64 {
    const k = 0.7071067811865476;

    return .{
        (left + right) * k,
        (left - right) * k,
    };
}

pub fn decodeMS(
    mid: f64,
    side: f64,
) [2]f64 {
    const k = 0.7071067811865476;

    return .{
        (mid + side) * k,
        (mid - side) * k,
    };
}
```

This preserves total squared signal magnitude.

## **44. Frequency-dependent stereo width**

Rather than applying one width value across the spectrum:

\\[ S'(f)=W(f)S(f) \\]

A mastering processor can independently control bass, midrange and high-frequency width.

```zig
pub fn widthBands(
    comptime Bands: usize,
    mid: [Bands]f64,
    side: [Bands]f64,
    widths: [Bands]f64,
) [2]f64 {
    var m: f64 = 0.0;
    var s: f64 = 0.0;

    for (0..Bands) |i| {
        m += mid[i];
        s += side[i] * widths[i];
    }

    return decodeMS(m, s);
}
```

The frequency bands must come from a properly designed reconstruction filter bank.

For mastering, we should offer minimum-phase, linear-phase and complementary crossover options.

## **45. Bass mono management**

A simple bass mono processor attenuates the low-frequency side signal:

\\[ S'=S-(1-w)S\_{\mathrm{low}} \\]

```zig
pub const BassMono = struct {
    low_state: f64 = 0.0,

    cutoff: f64 = 100.0,

    width: f64 = 0.0,

    pub fn process(
        self: *BassMono,
        left: f64,
        right: f64,
        sample_rate: f64,
    ) [2]f64 {
        const ms = encodeMS(left, right);

        const a = @exp(
            -6.283185307179586 *
            self.cutoff /
            sample_rate,
        );

        self.low_state =
            ms[1] +
            a * (self.low_state - ms[1]);

        const side =
            ms[1] -
            (1.0 - self.width) *
            self.low_state;

        return decodeMS(ms[0], side);
    }
};
```

This is a gentle first-order implementation. Steeper filters can provide stronger separation but introduce different phase and transient behavior.

# **Part XVIII — Mastering saturation and clipping**

## **46. Anti-aliased saturation**

Nonlinear processing generates harmonics above Nyquist, which can fold back into the audible spectrum.

We need two primary strategies:

- Oversampling with proper interpolation and decimation filters.
- Antiderivative anti-aliasing for suitable memoryless nonlinear functions.

For soft saturation:

\\[ f(x)=\frac{\tanh(dx)}d \\]

Its antiderivative:

\\[ F(x)=\frac{\ln\cosh(dx)}{d^2} \\]

### **Native ADAA saturation**

```zig
const std = @import("std");

pub fn logCosh(x: f64) f64 {
    const a = @abs(x);

    return a +
        @log(1.0 + @exp(-2.0 * a)) -
        @log(2.0);
}

pub const ADAASaturator = struct {
    previous: f64 = 0.0,

    initialized: bool = false,

    drive: f64 = 1.0,

    fn transfer(
        self: ADAASaturator,
        x: f64,
    ) f64 {
        return std.math.tanh(
            self.drive * x,
        ) / self.drive;
    }

    fn integral(
        self: ADAASaturator,
        x: f64,
    ) f64 {
        return logCosh(
            self.drive * x,
        ) / (self.drive * self.drive);
    }

    pub fn process(
        self: *ADAASaturator,
        input: f64,
    ) f64 {
        if (!self.initialized) {
            self.previous = input;
            self.initialized = true;

            return self.transfer(input);
        }

        const difference =
            input - self.previous;

        const y = if (
            @abs(difference) < 1e-7
        )
            self.transfer(
                0.5 *
                (input + self.previous),
            )
        else
            (
                self.integral(input) -
                self.integral(self.previous)
            ) / difference;

        self.previous = input;

        return y;
    }
};
```

This assumes positive, fixed drive during each integration interval.

ADAA introduces frequency-response and timing considerations, so dry/wet paths must be aligned.

## **47. Mastering clipper**

A continuously adjustable soft-knee clipper can preserve the linear signal below a chosen knee.

Let \\(C\\) be the clipping ceiling and \\(K\\) the knee width.

For:

\\[ |x|\leq C-K \\]

The response remains linear.

Above the knee:

\\[ y= \operatorname{sgn}(x) \left[ C-K+K\tanh \left( \frac{|x|-(C-K)}K \right) \right] \\]

```zig
const std = @import("std");

pub fn softClip(
    input: f64,
    ceiling: f64,
    knee: f64,
) f64 {
    const k = @max(
        1e-9,
        @min(knee, ceiling),
    );

    const threshold = ceiling - k;
    const magnitude = @abs(input);

    if (magnitude <= threshold)
        return input;

    const output =
        threshold +
        k * std.math.tanh(
            (magnitude - threshold) / k,
        );

    return if (input < 0.0)
        -output
    else
        output;
}
```

## **48. Clipping curve laboratory**

Input drive

2.92 dB

Ceiling

-1.94 dBFS

Soft knee

0.15

Illustrative sample-domain clipping. True-peak compliance requires oversampled reconstruction and output verification.

### **Master Clip processing modes**

| Mode        | Architecture                         |
| ----------- | ------------------------------------ |
| Hard        | Exact amplitude clipping             |
| Soft        | Smooth saturation knee               |
| Cubic       | Polynomial clipping                  |
| Tube        | Asymmetric transfer                  |
| Transformer | Magnetic-memory saturation           |
| Multiband   | Frequency-selective clipping         |
| Spectral    | Frequency-aware nonlinear processing |
| Transient   | Attack-selective clipping            |
| Mid-side    | Independent spatial clipping         |
| Precision   | Oversampled mastering clipping       |

# **Part XIX — True-peak limiting**

## **49. Why sample peaks are insufficient**

Digital samples can all remain below 0 dBFS while the reconstructed continuous-time waveform exceeds that level.

A true-peak estimator approximates the reconstructed waveform through interpolation.

The limiting architecture should be:

```plaintext
Input
  │
  ├──► Oversampled peak detector
  │              │
  │              ▼
  │       Lookahead envelope
  │              │
  ▼              ▼
Delay ────────► Gain
                 │
                 ▼
          Output verification
```

For a detected peak \\(P\\) and ceiling \\(C\\):

\\[ g\_{\mathrm{required}}= \min\left(1,\frac CP\right) \\]

## **50. Native limiting gain computer**

```zig
pub fn limiterGain(
    detected_peak: f64,
    ceiling_db: f64,
) f64 {
    const ceiling =
        dbToGain(ceiling_db);

    return @min(
        1.0,
        ceiling /
        @max(detected_peak, 1e-15),
    );
}
```

## **51. Instant attack and controlled release**

```zig
pub const LimiterEnvelope = struct {
    gain: f64 = 1.0,

    release_seconds: f64 = 0.08,

    pub fn process(
        self: *LimiterEnvelope,
        required_gain: f64,
        sample_rate: f64,
    ) f64 {
        const target = @max(
            0.0,
            @min(1.0, required_gain),
        );

        if (target < self.gain) {
            self.gain = target;
        } else {
            const a = @exp(
                -1.0 /
                (
                    sample_rate *
                    @max(
                        self.release_seconds,
                        1e-6,
                    )
                ),
            );

            self.gain =
                target +
                a * (self.gain - target);
        }

        return self.gain;
    }
};
```

This is only the gain-envelope kernel.

A complete mastering limiter must include a lookahead buffer, an efficient sliding-window peak detector, gain-envelope planning, interpolation filtering, stereo linking and output true-peak validation.

## **52. Limiter algorithms to develop**

| Algorithm            | Purpose                           |
| -------------------- | --------------------------------- |
| Sample peak          | Basic limiting                    |
| True peak            | Reconstructed peak management     |
| Lookahead            | Anticipatory gain control         |
| Adaptive release     | Program-dependent recovery        |
| Multistage           | Distribute gain reduction         |
| Multiband            | Frequency-selective peak control  |
| Spectral             | Perceptually distributed limiting |
| Transient preserving | Protect attack characteristics    |
| Low-frequency aware  | Reduce bass waveform distortion   |
| Mid-side aware       | Preserve stereo stability         |
| Offline optimal      | Noncausal envelope planning       |
| Broadcast            | Delivery specification compliance |

For offline mastering, we can use longer analysis windows and noncausal optimization without imposing those costs on the live audio engine.

# **Part XX — Loudness measurement**

## **53. Mastering meter architecture**

A professional loudness meter should implement the ITU-R BS.1770 measurement method, with appropriate EBU R128 functionality where required.

The main components are:

| Measurement            | Purpose                              |
| ---------------------- | ------------------------------------ |
| Sample peak            | Maximum digital sample               |
| True peak              | Estimated reconstructed peak         |
| RMS                    | Average signal magnitude             |
| Momentary loudness     | 400 ms loudness                      |
| Short-term loudness    | 3-second loudness                    |
| Integrated loudness    | Gated program loudness               |
| Loudness range         | Program-level variation              |
| Crest factor           | Peak-to-RMS relationship             |
| Peak-to-loudness ratio | Peak relative to integrated loudness |
| Stereo correlation     | Channel relationship                 |
| DC offset              | Signal bias                          |
| Spectral balance       | Frequency distribution               |

## **54. Loudness mathematics**

After K-weighting, calculate the weighted mean-square energy:

\\[ E=\sum_iG_i \frac1N\sum\_{n=0}^{N-1}x_i[n]^2 \\]

Then:

\\[ L_K=-0.691+10\log\_{10}(E) \\]

For integrated loudness, BS.1770 uses an absolute gate at −70 LKFS and a relative gate 10 LU below the preliminary gated loudness.

### **Native loudness energy kernel**

```zig
pub fn energyToLoudness(
    energy: f64,
) f64 {
    return -0.691 +
        10.0 *
        @log10(@max(energy, 1e-30));
}

pub fn integratedLoudness(
    block_energies: []const f64,
) ?f64 {
    var sum: f64 = 0.0;
    var count: usize = 0;

    // Absolute gate.
    for (block_energies) |energy| {
        if (energyToLoudness(energy) >= -70.0) {
            sum += energy;
            count += 1;
        }
    }

    if (count == 0)
        return null;

    const preliminary =
        energyToLoudness(
            sum /
            @as(f64, @floatFromInt(count)),
        );

    const relative_gate =
        preliminary - 10.0;

    const gate =
        @max(-70.0, relative_gate);

    sum = 0.0;
    count = 0;

    for (block_energies) |energy| {
        if (energyToLoudness(energy) >= gate) {
            sum += energy;
            count += 1;
        }
    }

    if (count == 0)
        return null;

    return energyToLoudness(
        sum /
        @as(f64, @floatFromInt(count)),
    );
}
```

This implements the energy-gating calculation only. A standards-compliant meter must also implement the specified K-weighting filters, channel weights, block lengths, block overlap and true-peak measurement requirements.

## **55. Loudness normalization**

For a measured integrated loudness \\(L_m\\) and target \\(L_t\\):

\\[ G\_{\mathrm{dB}}=L_t-L_m \\]

```zig
pub fn normalizationGain(
    measured_lufs: f64,
    target_lufs: f64,
) f64 {
    return dbToGain(
        target_lufs - measured_lufs,
    );
}
```

Normalization does not inherently require compression.

If the gain increase would exceed the selected peak ceiling, the user should be offered peak management, a lower loudness target or a revised mix.

## **56. Mastering loudness calculator**

Measured integrated loudness

-18.0 LUFS

Target loudness

-12.0 LUFS

Measured true peak

-3.0 dBTP

Output ceiling

-1.0 dBTP

Required gain

# **+6.0 dB**

Predicted true peak

# **3.0 dBTP**

Peak reduction required

## **4.0 dB**

Gain-only loudness at ceiling

## **-16.0 LUFS**

Gain alone would exceed the selected peak ceiling. Peak management or a lower target is required. Final integrated loudness may change after dynamics processing and gating.

# **Part XXI — Dither and final quantization**

## **57. Quantization noise**

For a normalized signed PCM signal with \\(B\\) bits:

\\[ \Delta=2^{1-B} \\]

Without dither, quantization error can become correlated with the audio signal, creating low-level distortion.

Triangular probability density function dither:

\\[ d=\Delta(U_1-U_2) \\]

Where \\(U_1,U_2\\) are independent uniform random variables between zero and one.

## **58. Native TPDF dither**

Using our existing deterministic random generator:

```zig
pub const TPDFDither = struct {
    rng: Random = .{},

    pub fn process(
        self: *TPDFDither,
        input: f64,
        bits: u8,
    ) f64 {
        const b = @max(
            2,
            @min(bits, 24),
        );

        const scale = @exp2(
            @as(f64, @floatFromInt(b)) -
            1.0,
        );

        const step = 1.0 / scale;

        const dither =
            (
                self.rng.uniform() -
                self.rng.uniform()
            ) * step;

        const quantized =
            @round(
                (input + dither) * scale,
            ) / scale;

        return @max(
            -1.0,
            @min(
                1.0 - step,
                quantized,
            ),
        );
    }
};
```

Dither belongs at the final integer PCM quantization stage.

Do not repeatedly dither intermediate floating-point processing stages.

## **59. Noise-shaped dither**

Noise shaping uses feedback to redistribute quantization noise.

A simple first-order form:

\\[ v[n]=x[n]-ae[n-1] \\]

\\[ y[n]=Q(v[n]+d[n]) \\]

\\[ e[n]=y[n]-v[n] \\]

```zig
pub const NoiseShapedDither = struct {
    dither: TPDFDither = .{},

    previous_error: f64 = 0.0,

    shaping: f64 = 0.85,

    pub fn process(
        self: *NoiseShapedDither,
        input: f64,
        bits: u8,
    ) f64 {
        const corrected =
            input -
            self.shaping *
            self.previous_error;

        const output =
            self.dither.process(
                corrected,
                bits,
            );

        self.previous_error =
            output - corrected;

        return output;
    }
};
```

This is a basic first-order noise shaper. Production mastering algorithms require overload handling, stable error feedback and perceptually designed noise-transfer functions.

# **Part XXII — Reference-track analysis and intelligent mastering**

## **60. Spectral comparison**

Compare the averaged spectrum of a mix against a reference:

\\[ D(f)= 20\log\_{10}|X\_{\mathrm{ref}}(f)| - 20\log\_{10}|X\_{\mathrm{mix}}(f)| \\]

The raw difference should not be directly applied as an EQ curve.

Instead:

\\[ G(f)= \alpha\\, \operatorname{smooth}[D(f)] \\]

Subject to gain limits and frequency-dependent confidence.

```zig
pub fn referenceCorrection(
    mix_magnitude: f64,
    reference_magnitude: f64,
    strength: f64,
    maximum_db: f64,
) f64 {
    const difference =
        20.0 * @log10(
            @max(reference_magnitude, 1e-12) /
            @max(mix_magnitude, 1e-12),
        );

    return @max(
        -maximum_db,
        @min(
            maximum_db,
            difference * strength,
        ),
    );
}
```

This should feed the existing MEGA Spectral and MEGA EQ engines.

Reference material should be loudness matched, and comparisons should account for instrumentation, arrangement and musical style.

## **61. Intelligent mastering feature extraction**

```zig
pub const MasterFeatures = struct {
    integrated_lufs: f64,

    short_term_max_lufs: f64,

    true_peak_dbtp: f64,

    crest_factor_db: f64,

    loudness_range_lu: f64,

    stereo_correlation: f64,

    low_band_energy: f64,
    mid_band_energy: f64,
    high_band_energy: f64,

    spectral_centroid: f64,

    transient_density: f64,

    dc_offset: f64,

    clipping_fraction: f64,
};
```

The mastering assistant should identify potential issues and propose reversible processing changes.

| Detected characteristic         | Possible suggestion                 |
| ------------------------------- | ----------------------------------- |
| Excessive low-frequency energy  | Broad bass correction               |
| Narrow spectral resonance       | Dynamic EQ                          |
| High transient peaks            | Clipping or transient management    |
| Excessive limiting              | Reduce gain or revise dynamics      |
| Unstable low-frequency stereo   | Bass-side attenuation               |
| DC offset                       | DC blocking                         |
| Low crest factor                | Avoid further heavy compression     |
| Large tonal difference          | Reference comparison                |
| Excessive high-frequency energy | Broad shelving or spectral dynamics |

The system should not automatically assume that every deviation is a problem. Intentional distortion, extreme dynamics and unusual spectral balance can be artistic choices.

# **Part XXIII — The native mastering environment**

## **62. MEGA Master interface concept**

### **MEGA MASTER**

ANALOG / PRECISION