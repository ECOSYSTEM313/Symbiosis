# **MEGA Dynamics — Vintage & Modern Compressor Library in Zig**

[View the native compressor panels in Symbiosis](EffectPanels.md#compressors)

For our native Zig DAW, we should build an entire **dynamics processing and analog compressor modeling library**, rather than a single general-purpose compressor.

Compressors have dramatically different sonic characteristics depending on their gain-control element, detector circuit, feedback topology, timing network, transformers and amplifier stages.

We can combine vintage hardware-inspired circuit models with modern digital compression, spectral dynamics, intelligent sidechaining and spatial processing.

The architecture should allow every compressor to operate as an independent rack device, a mixer channel component, a standalone CLAP plugin or a module inside SuperRack.

## **1. The compressors we have**

The twelve that are named after stars each show one way to build a compressor. Their engine is `src/fx/star.zig`, their knobs are in `src/fx/stars.zig`, and what the two harness devices add is in `src/fx/harness.zig`. The animals and landscapes came earlier and join several compressors or bands.

| Device | What it is | Turns down with | Listens to | Lets go | Leaves through | Good for |
| --- | --- | --- | --- | --- | --- | --- |
| X_01 Procyon | Many-curve VCA | VCA | Its input, peaks | One curve, or light | Discrete amplifier, chosen overtones | Claps, loops, lead guitar |
| X_02 Sirius | Feedback FET | Field-effect transistor | Its output, peaks | One curve | Class A, nickel | Snare, crushed drums, voice up front |
| X_03 Polaris | Bus glue VCA | VCA | Its input, peaks | Fixed, or two in parallel | Op-amp | Drum bus, horn section, mix |
| X_04 Regulus | Tilted-key VCA | VCA | Input or output, RMS | One curve | Discrete op-amp, steel | Toms, steel strings, buses |
| X_05 Scorpius | Optical tube | Light on a light cell | Its output, peaks | Half soon, half late | Triode, nickel | Voice, upright bass, trumpet |
| X_06 Altair | RMS VCA | VCA | Its input, RMS | Even, in dB per second | Op-amp | Kick, bass, funk guitar |
| X_07 Spica | Lookahead clean | A plain gain | The sound to come | One curve, after a hold | Nothing | Hats, speech |
| X_08 Algol | Variable tube | A pair of tubes | Its output, peaks | Six fixed pairs, or free | Push-pull tubes, nickel | Overheads, piano, strings, organ |
| X_09 Capella | Diode bridge | Diodes | Its output, peaks | One curve, or two | Three-stage class A, steel | Hand drums, electric piano, low horns |
| X_10 Canopus | Power tube sag | VCA, then a supply that gives way | Its output, peaks | One curve, or two | Push-pull tubes, steel | Long kick, synth bass |
| X_11 Deneb | Germanium | Transistor | Its output, peaks | One curve | Germanium, steel | Driven guitar |
| X_12 Arcturus | Zener limiter | Diodes, hard knee | Its output, peaks | One curve | Class A, nickel | Room microphones |
| X_13 Perseids | Drum compressor | Any of the twelve | The drum, found by itself | As the harness says | As chosen | 12 drum harnesses |
| X_14 Almanac | Instrument compressor | Any of the twelve | The instrument, found by itself | As the harness says | As chosen | 24 harnesses |
| Boa | Compressor | A plain gain | Input or output | One curve, or two | | Anything, also upward |
| Vintage D02 | Vintage compressor | Any of five parts | Depends on the part | Depends on the part | Its amplifier | One part, more freedom |
| Dual Comp D03 | Two compressors | Two of those | | | | In a row or side by side |
| 5-Band D04 | 5-band compressor | One of those for each band | | | | Buses |
| Spectral D05 | Spectral compressor | A thousand narrow gains | | | | Balance |
| Ducker D07 | Drawn ducking | A drawn curve | A beat, a hit or a gate | As drawn | | Bass under a kick |

Still missing are a compressor for separated stems, settings that suggest themselves from the sound, and any calibration against hardware. Nothing here was measured from a machine.

# **Part I — Vintage compressor circuit architecture**

## **2. Five fundamental analog compression families**

The most important engineering decision is to separate the **gain-reduction element** from the **detector and timing circuit**.

Analog compressors generally use FETs, optical cells, variable-mu tubes, VCAs or diode bridges to control gain. Their sound also depends heavily on their surrounding circuitry.

**FET**

Fast, nonlinear, aggressive

Voltage-controlled resistance

**Optical**

Smooth, program-dependent leveling

Light source → photoresistor

**Variable-Mu**

Progressive compression and tube coloration

Grid bias → tube transconductance

**VCA**

Precise, punchy and versatile

Control voltage → exponential gain

**Diode bridge**

Colored, dense vintage compression

Bias current → junction resistance

Conceptual component diagrams, not complete electrical schematics.

# **Part II — What modern dynamics offer**

## **4. Features and where we have them**

| Feature | Where |
| --- | --- |
| Knee, range, hold, lookahead, filtered key | Spica, Boa |
| Several styles in one device | Vintage D02, Procyon, Perseids, Almanac |
| Parallel compression without a comb | **MIX** of every star, delayed by the same number of frames |
| Upward and downward compression in bands | Chimera, 5-Band D04, Boa |
| Dynamics in narrow bands | Spectral D05, River Stone |
| Drawn gain curves | Ducker D07 |
| Soft clipping on a bus | **CLIP** of Perseids and Almanac, Timber |
| Settings that suit an instrument | Perseids, Almanac |

## **5. MEGA Dynamics professional feature list**

| Subsystem   | Features                                      |
| ----------- | --------------------------------------------- |
| Compression | Downward, upward, parallel, serial            |
| Expansion   | Downward and upward expansion                 |
| Limiting    | Peak, lookahead, true peak                    |
| Gating      | Threshold, hysteresis, hold, range            |
| Detection   | Peak, RMS, average, transient, spectral       |
| Topology    | Feedforward, feedback, hybrid                 |
| Timing      | Attack, release, hold, dual release, adaptive |
| Knee        | Hard, soft, variable, progressive             |
| Sidechain   | Internal, external, filtered, multiband       |
| Stereo      | Dual mono, stereo link, mid/side              |
| Analog      | FET, optical, VCA, tube, diode bridge         |
| Coloration  | Transformers, saturation, noise, bandwidth    |
| Multiband   | Independent compression and expansion         |
| Spectral    | Per-frequency-bin gain reduction              |
| Spatial     | Frequency-dependent stereo dynamics           |
| Stem        | Instrument-specific compression               |
| Modulation  | CV, LFO, envelopes, MIDI, automation          |
| Performance | Rhythmic ducking and parameter locks          |
| Metering    | Gain reduction, peak, RMS, LUFS, crest factor |
| Intelligent | Suggested settings and adaptive timing        |
| Routing     | Multiple compressors in serial or parallel    |

# **Part III — Universal compressor mathematics**

## **6. Static compression transfer function**

Let:

- $X$ be the detected input level in dB.
- $T$ be the threshold.
- $R$ be the compression ratio.
- $Y$ be the resulting output level.

$$Y= \begin{cases} X & X\leq T\\ T+\frac{X-T}{R} & X>T \end{cases}$$

The gain reduction is:

$$G_{\mathrm{dB}}=Y-X$$

Convert it into linear amplitude:

$$g=10^{G_{\mathrm{dB}}/20}$$

### **Interactive compressor transfer laboratory**

### **Compression curve designer**

DownwardUpwardExpander

Threshold

-24 dB

Ratio

4.0:1

Soft knee

6 dB

Makeup gain

0 dB

Input level

-10 dB

Dynamics gain

# **-10.50 dB**

Output level

# **-20.50 dB**

Static transfer function. Attack, release and circuit coloration are not included. Knee applies to downward mode in this prototype.

## **7. Universal gain computer in Zig**

### `gain_computer.zig`

```zig
const std = @import("std");

pub const Mode = enum {
    downward_compression,
    upward_compression,
    downward_expansion,
    upward_expansion,
};

pub inline fn dbToLinear(db: f64) f64 {
    return @exp(db * 0.11512925464970229);
}

pub inline fn linearToDb(x: f64) f64 {
    return 20.0 * @log10(
        @max(@abs(x), 1e-12),
    );
}

pub fn softPositive(
    x: f64,
    knee: f64,
) f64 {
    if (knee <= 1e-9)
        return @max(x, 0.0);

    const half = knee * 0.5;

    if (x <= -half) return 0.0;
    if (x >= half) return x;

    const d = x + half;

    return d * d / (2.0 * knee);
}

pub fn computeGain(
    level_db: f64,
    threshold_db: f64,
    ratio: f64,
    knee_db: f64,
    range_db: f64,
    mode: Mode,
) f64 {
    const r = @max(ratio, 1.0);

    const above = softPositive(
        level_db - threshold_db,
        knee_db,
    );

    const below = softPositive(
        threshold_db - level_db,
        knee_db,
    );

    const gain = switch (mode) {
        .downward_compression =>
            -above * (1.0 - 1.0 / r),

        .upward_compression =>
            below * (1.0 - 1.0 / r),

        .downward_expansion =>
            -below * (r - 1.0),

        .upward_expansion =>
            above * (r - 1.0),
    };

    const range = @abs(range_db);

    return std.math.clamp(
        gain, -range, range,
    );
}
```

This is the foundation for most modern digital dynamics processors.

# **Part IV — Detector circuits and timing networks**

## **8. Feedforward versus feedback compression**

**Feedforward**

Measures the uncompressed input. Suitable for precise modern dynamics and lookahead.

**Feedback**

Measures the gain-reduced signal. Useful for vintage program-dependent behavior.

Feedback and feedforward architectures require different gain-computer scaling. The distinction is documented extensively in the compressor design literature.

For feedforward compression:

$$G=-\left(1-\frac1R\right)(X-T)$$

For an ideal feedback compressor measuring output level $Y$:

$$G=-(R-1)(Y-T)$$

Using the feedforward coefficient in a feedback circuit would produce the wrong steady-state compression ratio.

## **9. Detector mathematics**

### **Peak detection**

$$p[n]=|x[n]|$$

### **RMS detection**

$$p[n]=\sqrt{ \frac1N\sum_{i=0}^{N-1}x[n-i]^2 }$$

### **Exponential power detection**

$$E[n]=aE[n-1]+(1-a)x[n]^2$$

$$a=e^{-1/(f_s\tau)}$$

### `detector.zig`

```zig
pub const Detector = struct {
    pub const Mode = enum {
        peak,
        rms,
        average,
    };

    mode: Mode = .rms,

    state: f64 = 0.0,

    attack_coefficient: f64 = 0.0,
    release_coefficient: f64 = 0.0,

    pub fn configure(
        self: *Detector,
        sample_rate: f64,
        attack_seconds: f64,
        release_seconds: f64,
    ) void {
        self.attack_coefficient = @exp(
            -1.0 /
            (sample_rate *
                @max(attack_seconds, 1e-9)),
        );

        self.release_coefficient = @exp(
            -1.0 /
            (sample_rate *
                @max(release_seconds, 1e-9)),
        );
    }

    pub fn process(
        self: *Detector,
        input: f64,
    ) f64 {
        const target = switch (self.mode) {
            .peak, .average => @abs(input),
            .rms => input * input,
        };

        const a =
            if (target > self.state)
                self.attack_coefficient
            else
                self.release_coefficient;

        self.state =
            target + a * (self.state - target);

        return switch (self.mode) {
            .peak, .average => self.state,
            .rms => @sqrt(
                @max(self.state, 0.0),
            ),
        };
    }
};
```

The peak and average modes currently share the same rectifier. Different timing coefficients or dedicated detector algorithms should distinguish their final behavior.

## **10. Attack and release response**

### **Compressor timing laboratory**

Attack time constant

10.00 ms

Release time constant

150 ms

Target reduction

12 dB

Exponential gain-reduction response. One time constant reaches approximately 63.2% of the target change.

Hardware manufacturers do not all define attack and release measurements identically. We should maintain explicit timing conventions in our DSP engine and calibrate vintage front-panel controls separately.

# **Part V — FET compressor modeling**

## **11. Feedback FET compressor: X_02 Sirius**

The detector hears what the transistor has already turned down. With input drive $D$, which pushes the sound over a threshold that stands still, the level before the detector is

$$x_d[n] = x[n] \cdot 10^{D/20},\qquad L[n] = 20\log_{10}\max(|y[n]|,\epsilon)$$

**The ratio of a loop.** A gain computer that hears its own output has to ask for $R-1$ dB for each dB that is still over, not for $1-1/R$:

$$G=-k\,(Y-T),\quad Y=X+G\;\Rightarrow\;\frac{\Delta Y}{\Delta X}=\frac{1}{1+k},\qquad k=R-1$$

With $k=1-1/R$ the ratio could never pass 2:1. Set to 20:1 it would be 1.95:1. A prototype that we were given had this mistake, and a test holds Sirius to a true 20:1.

**Solved for the end of the step.** With attack share $a$ per frame and the resting cut $c^*=(1-1/R)(X-T)$, a step forward would become unstable at high ratios and short attacks. The implicit step does not:

$$c[n]=c[n-1]+\frac{a\,R}{1+a\,(R-1)}\left(c^*-c[n-1]\right)$$

So the loop is about $R$ times as quick as its attack says, which is why such a compressor grabs a hit. When a second sound is the key, the loop is open, and $a$ is used as it is.

**All in** puts the ratio at 20:1, the threshold 4 dB lower and the knee at 1.5 dB, halves the release, and makes the transistor bend more unevenly.

### **Design targets**

| Parameter     | Initial modeling target            |
| ------------- | ---------------------------------- |
| Attack        | 20–800 microseconds                |
| Release       | 50–1,100 milliseconds              |
| Ratios        | 4:1, 8:1, 12:1, 20:1               |
| Detector      | Feedback                           |
| Gain element  | JFET variable resistance           |
| Input         | Drive-dependent compression        |
| Output        | Makeup amplifier                   |
| Extended mode | All-ratio-buttons behavior         |
| Color         | Gain-dependent harmonic distortion |

These are classic-style design targets; actual timing and behavior depend on the hardware revision and operating conditions.

### **JFET channel model**

In the approximate ohmic region:

$$I_D= \beta \left[ 2(V_{GS}-V_P)V_{DS} - V_{DS}^2 \right]$$

The small-signal channel conductance is:

$$g_{DS}\approx2\beta(V_{GS}-V_P)$$

$$R_{DS}\approx\frac1{g_{DS}}$$

A simplified shunt attenuator can then be represented by:

$$G=\frac{R_{DS}}{R_S+R_{DS}}$$

## **12. FET gain-cell prototype**

```zig
// fet_cell.zig

pub const FETCell = struct {
    beta: f64 = 0.002,

    pinch_off_voltage: f64 = -2.0,

    series_resistance: f64 = 10000.0,

    minimum_conductance: f64 = 1e-9,

    pub fn conductance(
        self: *const FETCell,
        gate_voltage: f64,
    ) f64 {
        return @max(
            self.minimum_conductance,
            2.0 * self.beta *
                @max(
                    gate_voltage -
                    self.pinch_off_voltage,
                    0.0,
                ),
        );
    }

    pub fn attenuation(
        self: *const FETCell,
        gate_voltage: f64,
    ) f64 {
        const g = self.conductance(
            gate_voltage,
        );

        return 1.0 /
            (1.0 + self.series_resistance * g);
    }

    pub fn process(
        self: *const FETCell,
        input: f64,
        gate_voltage: f64,
    ) f64 {
        return input *
            self.attenuation(gate_voltage);
    }
};
```

This models control-dependent attenuation but not the complete signal-dependent nonlinear JFET current. The production circuit model should solve the voltage-divider node using Kirchhoff's current law.

$$\frac{V_{\text{in}}-V_o}{R_S} -I_{\text{FET}}(V_o,V_G)=0$$

A bounded Newton solver can calculate the instantaneous output voltage, allowing distortion to emerge naturally from the device model.

## **13. All-buttons-inspired compression**

Rather than merely adding another ratio preset, create an experimental mode with:

- Variable effective ratio.
- Increased detector distortion.
- Altered attack and release.
- Gain-dependent saturation.
- Program-dependent recovery.
- Additional transient overshoot.

How a machine behaves with all buttons in would have to be found from its switching network and by measuring it.

# **Part VI — Optical compressor modeling**

## **14. Optical leveling amplifier: X_05 Scorpius**

The optical compressor is fundamentally a system with memory.

The classic optical architecture uses an electrically driven light source and a light-dependent gain-control element. Its recovery depends on the preceding signal history.

**How Scorpius lets go.** The cut has a quick half $c_f$ and a slow half $c_s$, and a memory $m$ of how long and how brightly the cell was lit:

$$c=\tfrac12 c_f+\tfrac12 c_s,\qquad \tau_s=8\,\tau_f\,(1+9m)$$

$$m[n]=m[n-1]+\left(\min\left(1,\tfrac{c_s}{12}\right)-m[n-1]\right)\left(1-e^{-1/(2.5\,\mathrm{s}\cdot f_s)}\right)$$

With $\tau_f=60$ ms, the slow half takes from 0.5 s after a short word to nearly 5 s after a long loud passage.

**KEY TOP** is a shelf from 1 kHz up to 12 dB in what the cell listens to, so that sharp sounds are held sooner. **Compress** is 3.5:1 and **Limit** 12:1, with a knee of 10 dB.

**As a divider.** Light makes the cell conduct. With illumination $L$, a series resistor and a power $p$, the gain is

$$g=\frac{1}{1+k\,L^{p}}$$

with $p=1,\;k\approx6$ for gentle leveling and $p\approx1.6,\;k\approx18$ for limiting. We set the cut in dB instead, because the ratio is then what the knob says.

## **15. Photocell memory mathematics**

Use two independent optical response states:

$$\dot L_f=\frac{u-L_f}{\tau_f}$$

$$\dot L_s=\frac{u-L_s}{\tau_s}$$

The effective optical excitation is:

$$L=w_fL_f+w_sL_s$$

Photoconductance can be approximated by:

$$g_{\text{photo}}= g_{\text{dark}}+kL^\gamma$$

### `optical_cell.zig`

```zig
const std = @import("std");

pub const OpticalCell = struct {
    fast_state: f64 = 0.0,
    slow_state: f64 = 0.0,

    attack: f64 = 0.010,

    fast_release: f64 = 0.060,
    slow_release: f64 = 2.5,

    slow_weight: f64 = 0.45,

    dark_conductance: f64 = 1e-9,
    sensitivity: f64 = 0.0002,

    gamma: f64 = 0.75,

    series_resistance: f64 = 10000.0,

    fn step(
        current: f64,
        target: f64,
        tau: f64,
        dt: f64,
    ) f64 {
        return target +
            (current - target) *
            @exp(-dt / @max(tau, 1e-9));
    }

    pub fn process(
        self: *OpticalCell,
        illumination: f64,
        dt: f64,
    ) f64 {
        const light = @max(
            illumination, 0.0,
        );

        self.fast_state = step(
            self.fast_state,
            light,
            if (light > self.fast_state)
                self.attack
            else
                self.fast_release,
            dt,
        );

        self.slow_state = step(
            self.slow_state,
            light,
            if (light > self.slow_state)
                self.attack * 8.0
            else
                self.slow_release,
            dt,
        );

        const w = std.math.clamp(
            self.slow_weight, 0.0, 1.0,
        );

        const effective =
            self.fast_state * (1.0 - w) +
            self.slow_state * w;

        const conductance =
            self.dark_conductance +
            self.sensitivity *
            std.math.pow(
                f64,
                effective,
                self.gamma,
            );

        return 1.0 /
            (1.0 +
                self.series_resistance *
                conductance);
    }
};
```

The parameter values are illustrative. This is a two-state photocell model, not a calibrated part.

## **16. Optical versus conventional release**

### **Optical recovery laboratory**

┄ Single release━ Dual release

Fast recovery

60 ms

Slow recovery

2.50 s

Slow memory contribution

45%

Illustrative two-exponential gain-reduction recovery, not measured data.

# **Part VII — Variable-mu tube compressors**

## **17. Variable tubes: X_08 Algol**

Variable-mu compressors change the amplification characteristics of a tube through its grid bias.

Unlike a perfectly linear digital gain multiplier, changing the control voltage can also change harmonic distortion and the effective compression curve.

A simplified tube current law is:

$$I_p=K \left[ \max\left( V_g+\frac{V_p}{\mu},0 \right) \right]^{3/2}$$

The small-signal transconductance is:

$$g_m= \frac32K \sqrt{ \max\left( V_g+\frac{V_p}{\mu},0 \right) }$$

This gives us a physical starting point for bias-dependent amplification.

## **18. Push-pull variable-mu gain cell**

```zig
// variable_mu.zig

const std = @import("std");

pub const VariableMu = struct {
    amplification_factor: f64 = 20.0,

    plate_voltage: f64 = 150.0,

    grid_bias: f64 = -2.0,

    current_scale: f64 = 0.001,

    input_scale: f64 = 0.25,

    output_resistance: f64 = 1000.0,

    mismatch: f64 = 0.0,

    fn plateCurrent(
        self: *const VariableMu,
        grid: f64,
    ) f64 {
        const effective = @max(
            grid +
                self.plate_voltage /
                self.amplification_factor,
            0.0,
        );

        return self.current_scale *
            effective * @sqrt(effective);
    }

    pub fn process(
        self: *const VariableMu,
        input: f64,
        reduction_voltage: f64,
    ) f64 {
        const bias =
            self.grid_bias -
            @max(reduction_voltage, 0.0);

        const x = input * self.input_scale;

        const positive =
            self.plateCurrent(bias + x);

        const negative =
            self.plateCurrent(bias - x);

        const imbalance =
            1.0 + self.mismatch;

        const dc =
            self.plateCurrent(bias) *
            (1.0 - imbalance);

        return (
            positive -
            negative * imbalance -
            dc
        ) * self.output_resistance;
    }
};
```

This is a simplified push-pull tube stage with fixed plate voltage. It is not a complete remote-cutoff tube model.

For hardware-level accuracy, we need measured tube curves, plate-load interaction, grid current, cathode bias, transformers and the actual feedback network.

### The tubes of Algol

The grid of a tube with variable gain is wound unevenly. It is like several tubes in one that are shut at different voltages $v_k$, each with a share $w_k$ of the current:

$$I(V_g)=\sum_{k=1}^{4} w_k\,\max(0,\,V_g+v_k)^{3/2},\qquad g_m(V_g)=\tfrac32\sum_k w_k\sqrt{\max(0,\,V_g+v_k)}$$

| TUBE | Shut at (volts below zero) | Shares |
| --- | --- | --- |
| Remote | 2.5, 6, 15, 38 | 0.62, 0.24, 0.10, 0.04 |
| Between | 2.5, 4, 8, 16 | 0.55, 0.30, 0.11, 0.04 |
| Sharp | 2.4, 2.6, 2.9, 3.4 | 0.40, 0.30, 0.20, 0.10 |
| Pentode | 4, 9, 22, 48 | 0.60, 0.26, 0.10, 0.04 |

These numbers are ours, chosen for how the four differ, and are no data sheet.

For a cut of $c$ dB, the grid goes to the voltage $b$ at which $g_m(b)=g_m(0)\,10^{-c/20}$. It is found by halving when the program is built, for every half dB. Two tubes push and pull, $S$ volts for a sound at full level, and the second one weaker by $u$ (**UNEVEN**):

$$y=\frac{\left[I(b+Sx)-I(b)\right]-(1-u)\left[I(b-Sx)-I(b)\right]}{(2-u)\,S\,g_m(0)}$$

So a soft sound is exactly as loud as the cut says, and a loud one bends more the further the tubes are shut. Even overtones cancel at $u=0$. Each difference is worked out without subtracting two large numbers, from $a^{3/2}-b^{3/2}=(a-b)\,\frac{a+\sqrt{ab}+b}{\sqrt a+\sqrt b}$.

**TIMES** has six fixed pairs. The last two let go of a peak soon and of a long passage late.

| TIMES | Attack | Release | Slow release |
| --- | --- | --- | --- |
| 1 | 0.2 ms | 0.3 s | |
| 2 | 0.2 ms | 0.8 s | |
| 3 | 0.4 ms | 2 s | |
| 4 | 0.8 ms | 5 s | |
| 5 | 0.4 ms | 2 s | 10 s |
| 6 | 0.2 ms | 0.3 s | 10 s |

## **19. Progressive compression ratio**

A gain computer for variable tubes can use a ratio that increases as the signal exceeds threshold.

$$R(d)=1+ (R_{\max}-1) (1-e^{-d/s})$$

Where $d$ is the amount above threshold.

For the local compression slope to follow this ratio, integrate the reciprocal ratio rather than simply substituting it into a conventional fixed-ratio equation.

```zig
pub fn progressiveGainDb(
    level_db: f64,
    threshold_db: f64,
    maximum_ratio: f64,
    softness_db: f64,
) f64 {
    const d = @max(
        level_db - threshold_db,
        0.0,
    );

    const r = @max(maximum_ratio, 1.0);
    const s = @max(softness_db, 0.001);

    const output_above =
        d / r +
        s / r *
        @log(
            r -
            (r - 1.0) * @exp(-d / s),
        );

    return output_above - d;
}
```

This is an original progressive-knee mathematical model, useful for musical mastering compression even without tube coloration.

# **Part VIII — VCA compressors**

## **20. The gain cell of Procyon, Polaris, Regulus and Altair**

The VCA compressor should become the primary workhorse of our mixing environment.

An exponential VCA gain law can be expressed as:

$$G(V_C)=e^{-kV_C}$$

Or, using decibel control:

$$G=10^{-A_{\mathrm{dB}}/20}$$

### `vca_cell.zig`

```zig
const std = @import("std");

pub const VCA = struct {
    drive: f64 = 0.0,

    control_feedthrough: f64 = 0.0,

    gain_error_db: f64 = 0.0,

    pub fn process(
        self: *const VCA,
        input: f64,
        gain_db: f64,
    ) f64 {
        const gain = @exp(
            (gain_db + self.gain_error_db) *
            0.11512925464970229,
        );

        const x = input * gain;

        const shaped =
            if (self.drive > 1e-8)
                std.math.tanh(
                    x * self.drive,
                ) / self.drive
            else
                x;

        return shaped +
            self.control_feedthrough *
            gain_db;
    }
};
```

The initial VCA is a behavioral model. A more detailed gain cell would model its translinear circuitry, control scaling, noise and gain-dependent distortion.

## **21. Bus glue: X_03 Polaris**

| Parameter      | Proposed settings                 |
| -------------- | --------------------------------- |
| Ratios         | 2:1, 4:1, 10:1                    |
| Attack         | 0.1, 0.3, 1, 3, 10, 30 ms         |
| Release        | 0.1, 0.3, 0.6, 1.2 s, auto        |
| Stereo linking | 0–100% extended control           |
| Sidechain HPF  | 20–500 Hz extended control        |
| Makeup         | Manual or compensated             |
| Mix            | Parallel compression              |
| Color          | Clean, vintage, transformer       |
| Clip           | Optional oversampled soft clipper |

**Automatic release.** Two followers run side by side, and the deeper one counts:

$$c[n]=\max\left(c_f[n],\;0.85\,c_s[n]\right)$$

The quick one lets go in 100 ms, the slow one in 1.2 s. **The slow one must also begin late**, eight times as slowly as the quick one and in no less than 80 ms. With the same attack for both, as in a prototype that we were given, the slow one is always the deeper, and the quick one is never heard. A test holds Polaris to letting go of a hit of 40 ms soon and of a tone of 4 s late.

The knee is 8 dB at 2:1, 5 dB at 4:1 and 2.5 dB at 10:1. **LINK** gives both sides the louder of the two levels:

$$L_i' = L_i+\ell\,(\max(L_1,L_2)-L_i)$$

### Many curves: X_01 Procyon

**CURVE** goes from 1:1, which only adds overtones, over 6:1 with a knee of 4 dB to **Flat**, 100:1 with a knee of 1 dB. **10 light** has a knee of 8 dB and a second release ten times as slow. **KEY BAND** lifts 6 kHz by 6 dB in what it listens to.

**HARM** adds overtones of one kind. Drive is $g=0.3+1.7\,\mathrm{color}$ and $b=0.35$:

$$y_2=\frac{\tanh(gx+b)-\tanh b}{g\,(1-\tanh^2 b)},\qquad y_3=\frac{\tanh(gx)}{g}$$

Both have a slope of 1 at rest, so turning them on does not make a soft sound louder.

### RMS: X_06 Altair

The level is a running mean of the power, so that a sine reads as loud as its peaks:

$$p[n]=p[n-1]+\alpha\,(x^2-p[n-1]),\qquad L=10\log_{10}(2p)$$

The louder the sound, the sooner the cut is there. The published times are about 15 ms for 10 dB over the threshold, 5 ms for 20 and 3 ms for 30. One power law meets all three:

$$\tau(\Delta)=\tau_{10}\left(\frac{10}{\Delta}\right)^{3/2}\qquad 15,\;5.3,\;2.9\ \mathrm{ms}$$

It lets go by the same number of dB in each second, 120 at first, however deep it was:

$$c[n]=\max\left(c^*,\;c[n-1]-\frac{120}{f_s}\right)$$

**Wide** is a knee of 10 dB, **Hard** one of 1 dB.

## **22. Tilted key: X_04 Regulus**

Music falls by about 3 dB for each octave, so a compressor that hears everything alike mostly hears the bass. **KEY TILT** turns that around in what Regulus listens to: a low shelf at 150 Hz down to -10 dB and a high shelf at 2.5 kHz up to +8 dB. **Half** is half of both.

**LISTENS** chooses between the sound before the gain and the one after it, with $1-1/R$ or $R-1$ as in section 8. **KNEE** is 0.5, 4 or 10 dB wide, and the power is averaged over 1.5 ms.

### **Frequency-weighted compressor detector**

FlatMediumStrong

Illustrative detector weighting curves. The main audio path is not directly equalized.

This would be excellent for drum buses because heavy kick-drum energy would not necessarily dominate the gain-reduction envelope.

# **Part IX — Diode bridge compressors**

## **23. Diode bridges: X_09 Capella and X_12 Arcturus**

Diode bridge compression is an important addition because it produces a different nonlinear gain-control mechanism from a FET or VCA.

The Shockley diode equation is:

$$I=I_S(e^{V/(nV_T)}-1)$$

The incremental junction resistance is approximately:

$$r_d=\frac{nV_T}{I_D}$$

A diode bridge uses bias current to alter its effective attenuation.

### `diode_bridge.zig`

```zig
pub const DiodeBridge = struct {
    temperature_kelvin: f64 = 298.15,

    ideality: f64 = 1.5,

    load_resistance: f64 = 600.0,

    bias_current: f64 = 0.001,

    pub fn junctionResistance(
        self: *const DiodeBridge,
    ) f64 {
        const vt =
            8.617333262e-5 *
            self.temperature_kelvin;

        return self.ideality * vt /
            @max(self.bias_current, 1e-12);
    }

    pub fn equivalentAttenuation(
        self: *const DiodeBridge,
    ) f64 {
        const resistance =
            2.0 * self.junctionResistance();

        return self.load_resistance /
            (self.load_resistance + resistance);
    }

    pub fn process(
        self: *const DiodeBridge,
        input: f64,
    ) f64 {
        return input *
            self.equivalentAttenuation();
    }
};
```

This is an illustrative equivalent-resistance attenuator. It is not the actual four-diode bridge circuit.

A proper implementation should use modified nodal analysis with four nonlinear junctions, bias-current sources and transformer coupling.

# **Part X — Analog coloration library**

## **24. Compressor amplifier stages**

Vintage compressor modeling should not end at gain reduction.

| Component          | Required behavior                     |
| ------------------ | ------------------------------------- |
| Input transformer  | Bandwidth, saturation, phase shift    |
| Output transformer | Load-dependent response               |
| Tube amplifier     | Bias-dependent nonlinear transfer     |
| Discrete op-amp    | Slew rate, clipping, finite bandwidth |
| FET                | Voltage-dependent channel resistance  |
| VCA                | Control feedthrough and distortion    |
| Diode bridge       | Nonlinear junction conduction         |
| Capacitor          | Frequency response and memory         |
| Power supply       | Optional voltage sag                  |
| Noise              | Thermal, shot, flicker and hum        |

### **Slew-rate limited amplifier**

$$\left|\frac{dV_o}{dt}\right|\leq SR$$

```zig
pub const Amplifier = struct {
    state: f64 = 0.0,

    gain: f64 = 1.0,

    positive_rail: f64 = 12.0,
    negative_rail: f64 = -12.0,

    slew_volts_per_second: f64 = 500000.0,

    bandwidth_hz: f64 = 50000.0,

    pub fn process(
        self: *Amplifier,
        input: f64,
        dt: f64,
    ) f64 {
        const target = @max(
            self.negative_rail,
            @min(
                self.positive_rail,
                input * self.gain,
            ),
        );

        const a = @exp(
            -6.283185307179586 *
            self.bandwidth_hz * dt,
        );

        const desired =
            target +
            (self.state - target) * a;

        const maximum_change =
            self.slew_volts_per_second * dt;

        self.state += @max(
            -maximum_change,
            @min(
                maximum_change,
                desired - self.state,
            ),
        );

        return self.state;
    }
};
```

This amplifier uses electrical voltage units. We should establish a consistent conversion between normalized digital audio and modeled circuit voltages.

For example, a selectable calibration of −18 dBFS RMS to +4 dBu could provide a useful nominal studio operating level.

# **Part XI — Complete modern stereo compressor**

## **25. Native Zig compression engine**

This prototype combines the gain computer with stereo linking, sidechain filtering, selectable topology and parallel processing.

### `compressor.zig`

```zig
const std = @import("std");
const gc = @import("gain_computer.zig");

pub const Stereo = [2]f64;

pub const Topology = enum {
    feedforward,
    feedback,
};

pub const Parameters = struct {
    threshold_db: f64 = -18.0,
    ratio: f64 = 4.0,
    knee_db: f64 = 6.0,
    range_db: f64 = 60.0,

    attack_seconds: f64 = 0.010,
    release_seconds: f64 = 0.150,

    makeup_db: f64 = 0.0,

    stereo_link: f64 = 1.0,

    sidechain_hpf: f64 = 80.0,

    mix: f64 = 1.0,

    topology: Topology = .feedforward,
};

pub const Compressor = struct {
    params: Parameters = .{},

    gain_db: Stereo = .{ 0.0, 0.0 },

    feedback_signal: Stereo =
        .{ 0.0, 0.0 },

    sidechain_low: Stereo =
        .{ 0.0, 0.0 },

    attack_coefficient: f64 = 0.0,
    release_coefficient: f64 = 0.0,
    hpf_coefficient: f64 = 0.0,

    makeup_gain: f64 = 1.0,

    pub fn configure(
        self: *Compressor,
        parameters: Parameters,
        sample_rate: f64,
    ) void {
        self.params = parameters;

        self.attack_coefficient = @exp(
            -1.0 /
            (sample_rate *
                @max(
                    parameters.attack_seconds,
                    1e-9,
                )),
        );

        self.release_coefficient = @exp(
            -1.0 /
            (sample_rate *
                @max(
                    parameters.release_seconds,
                    1e-9,
                )),
        );

        self.hpf_coefficient = @exp(
            -2.0 * std.math.pi *
            @max(parameters.sidechain_hpf, 0.0) /
            sample_rate,
        );

        self.makeup_gain = gc.dbToLinear(
            parameters.makeup_db,
        );
    }

    fn detector(
        self: *Compressor,
        channel: usize,
        input: f64,
    ) f64 {
        if (self.params.sidechain_hpf <= 0.0)
            return @abs(input);

        const a = self.hpf_coefficient;

        self.sidechain_low[channel] =
            a * self.sidechain_low[channel] +
            (1.0 - a) * input;

        return @abs(
            input - self.sidechain_low[channel],
        );
    }

    fn targetGain(
        self: *const Compressor,
        level_db: f64,
        feedback: bool,
    ) f64 {
        const r = @max(
            self.params.ratio, 1.0,
        );

        const slope =
            if (feedback)
                r - 1.0
            else
                1.0 - 1.0 / r;

        const excess = gc.softPositive(
            level_db -
                self.params.threshold_db,
            self.params.knee_db,
        );

        return -@min(
            @abs(self.params.range_db),
            slope * excess,
        );
    }

    pub fn process(
        self: *Compressor,
        input: Stereo,
        external_sidechain: ?Stereo,
    ) Stereo {
        const feedback =
            self.params.topology == .feedback and
            external_sidechain == null;

        const detector_input =
            external_sidechain orelse
            if (feedback)
                self.feedback_signal
            else
                input;

        const left = self.detector(
            0, detector_input[0],
        );

        const right = self.detector(
            1, detector_input[1],
        );

        const linked = @max(left, right);

        const link = std.math.clamp(
            self.params.stereo_link,
            0.0, 1.0,
        );

        const levels: Stereo = .{
            left + (linked - left) * link,
            right + (linked - right) * link,
        };

        var output: Stereo = undefined;

        const mix = std.math.clamp(
            self.params.mix, 0.0, 1.0,
        );

        for (0..2) |channel| {
            const target = self.targetGain(
                gc.linearToDb(levels[channel]),
                feedback,
            );

            const a =
                if (target < self.gain_db[channel])
                    self.attack_coefficient
                else
                    self.release_coefficient;

            self.gain_db[channel] =
                target +
                a * (
                    self.gain_db[channel] -
                    target
                );

            const gain = gc.dbToLinear(
                self.gain_db[channel],
            );

            const compressed =
                input[channel] * gain;

            // Feedback excludes makeup gain
            // and the parallel dry signal.
            self.feedback_signal[channel] =
                compressed;

            output[channel] =
                input[channel] * (1.0 - mix) +
                compressed *
                    self.makeup_gain * mix;
        }

        return output;
    }
};
```

This is our first complete stereo compressor prototype. It implements a peak-derived detector and gain-domain smoothing.

High-ratio feedback modes need additional stability testing, particularly at very short attack times. Production feedback designs may require detector smoothing, calibrated loop gain or an implicit solver.

# **Part XII — Modern multiband compression**

## **26. MEGA Multiband**

The multiband compressor should use our shared MEGA EQ crossover architecture.

Five independently configurable dynamics bands.

### **Proposed crossover modes**

| Mode              | Purpose                                         |
| ----------------- | ----------------------------------------------- |
| Complementary IIR | Exact neutral reconstruction with shallow bands |
| Linkwitz–Riley    | Professional multiband splitting                |
| Linear-phase FIR  | Mastering and phase-aligned reconstruction      |
| FFT spectral      | Flexible frequency-bin dynamics                 |
| Dynamic bands     | Process only selected frequency regions         |
| Hybrid            | IIR bass and spectral mid/high processing       |

Each band can select its own compressor architecture.

For example:

| Frequency band | Compressor          |
| -------------- | ------------------- |
| 20–80 Hz       | Transparent RMS     |
| 80–250 Hz      | VCA                 |
| 250–1,000 Hz   | Optical             |
| 1–5 kHz        | FET                 |
| 5–20 kHz       | Spectral compressor |

This is a particularly interesting hybrid mastering device.

## **27. Generic multiband processor**

```zig
pub fn Multiband(
    comptime Bands: usize,
    comptime Dynamics: type,
) type {
    return struct {
        const Self = @This();

        processors: [Bands]Dynamics =
            [_]Dynamics{.{}} ** Bands,

        pub fn process(
            self: *Self,
            inputs: [Bands][2]f64,
        ) [2]f64 {
            var output = [2]f64{ 0.0, 0.0 };

            for (0..Bands) |i| {
                const y =
                    self.processors[i].process(
                        inputs[i], null,
                    );

                output[0] += y[0];
                output[1] += y[1];
            }

            return output;
        }
    };
}
```

The crossover must supply appropriately reconstructed, latency-aligned bands. This function handles the dynamics and summation portion only.

# **Part XIII — Upward and downward compression**

## **28. Dual-direction compression**

This combines downward compression of louder signals with upward compression of quieter signals.

$$G_{\text{total}}= G_{\text{up}}+G_{\text{down}}$$

This is particularly effective for aggressive synthesizers, metallic percussion and heavily textured electronic sounds.

### **Dual-direction dynamics laboratory**

Upper threshold

-18 dB

Lower threshold

-42 dB

Upward ratio

3.0:1

Downward ratio

4.0:1

Amount

70%

Static dual-direction compression with a 24 dB upward-gain limit.

### `dual_direction.zig`

```zig
pub fn dualGain(
    level_db: f64,
    lower_threshold: f64,
    upper_threshold: f64,
    upward_ratio: f64,
    downward_ratio: f64,
    maximum_boost: f64,
    amount: f64,
) f64 {
    const up =
        @max(lower_threshold - level_db, 0.0) *
        (1.0 - 1.0 /
            @max(upward_ratio, 1.0));

    const down =
        @max(level_db - upper_threshold, 0.0) *
        (1.0 - 1.0 /
            @max(downward_ratio, 1.0));

    return (
        @min(up, @abs(maximum_boost)) -
        down
    ) * @max(0.0, @min(1.0, amount));
}
```

Upward compression should include a noise-floor gate and maximum gain limit. Otherwise, quiet noise and unwanted ambience can become excessively loud.

# **Part XIV — Spectral compression**

## **29. MEGA Spectral Dynamics**

Instead of applying gain reduction to an entire audio channel, spectral compression operates independently on frequency regions.

$$Y[m,k]=G[m,k]X[m,k]$$

$$G[m,k]=10^{D[m,k]/20}$$

The threshold can be a function of frequency:

$$T=T(k)$$

The ratio can also vary across the spectrum:

$$R=R(k)$$

### `spectral_compressor.zig`

```zig
pub fn spectralCompression(
    magnitude_db: []const f32,
    thresholds_db: []const f32,
    ratios: []const f32,
    previous_gain_db: []f32,
    attack_coefficient: f32,
    release_coefficient: f32,
    maximum_cut_db: f32,
) void {
    for (
        magnitude_db,
        thresholds_db,
        ratios,
        previous_gain_db,
    ) |level, threshold, ratio, *state| {
        const r = @max(ratio, 1.0);

        const target = -@min(
            @abs(maximum_cut_db),
            @max(level - threshold, 0.0) *
                (1.0 - 1.0 / r),
        );

        const a =
            if (target < state.*)
                attack_coefficient
            else
                release_coefficient;

        state.* =
            target +
            a * (state.* - target);
    }
}
```

The timing coefficients must be calculated using the STFT hop duration, not the audio sample duration.

$$a=e^{-H/(f_s\tau)}$$

A professional implementation additionally requires frequency smoothing, normalized spectral magnitudes, stereo-linked masks and transient protection.

# **Part XV — Advanced kick and bass sidechain compression**

## **30. Electronic music sidechain engine**

For techno, electro and house, we should support several fundamentally different ducking architectures.

| Mode         | Behavior                                  |
| ------------ | ----------------------------------------- |
| Classic      | Entire bass signal ducks                  |
| Low-band     | Only bass fundamentals duck               |
| Spectral     | Only overlapping frequencies duck         |
| Transient    | Duck primarily during the kick attack     |
| Envelope     | Follow a custom drawn curve               |
| MIDI trigger | Trigger without needing kick audio        |
| Lookahead    | Anticipate incoming percussion            |
| Stem         | Extract kick/drum energy from a recording |
| Mid/side     | Duck center or stereo field independently |

## **31. Frequency-selective sidechain**

Let the bass signal be:

$$x=x_L+x_H$$

Apply compression only to the low-frequency component:

$$y=g(t)x_L+x_H$$

Using our complementary band architecture:

$$y=x+(g(t)-1)x_L$$

```zig
pub inline fn frequencySelectiveDuck(
    original: f64,
    extracted_band: f64,
    gain: f64,
) f64 {
    return original +
        (gain - 1.0) * extracted_band;
}
```

This preserves the upper harmonics of a TB-303 or SH-101 bass while making room for the kick's fundamental.

## **32. Tempo-synchronized sidechain designer**

### **Kick-to-bass sidechain designer**

Tempo

132 BPM

Maximum ducking

12 dB

Hold

25 ms

Recovery time constant

180 ms

Quarter-note duration

# **454.5 ms**

Reduction before next kick

# **1.10 dB**

Copy sidechain preset

# **Part XVI — Modern transient processing**

## **33. Transient compressor and sustain shaper**

A transient processor should compare fast and slow signal envelopes rather than rely exclusively on an absolute threshold.

$$D=20\log_{10} \left( \frac{E_f+\epsilon}{E_s+\epsilon} \right)$$

Positive $D$ indicates rising transient energy.

```zig
pub const TransientShaper = struct {
    fast: f64 = 0.0,
    slow: f64 = 0.0,

    fast_coefficient: f64 = 0.95,
    slow_coefficient: f64 = 0.999,

    attack_amount: f64 = 0.0,
    sustain_amount: f64 = 0.0,

    pub fn process(
        self: *TransientShaper,
        input: f64,
    ) f64 {
        const x = @abs(input);

        self.fast =
            x + self.fast_coefficient *
            (self.fast - x);

        self.slow =
            x + self.slow_coefficient *
            (self.slow - x);

        const difference =
            20.0 * @log10(
                (self.fast + 1e-8) /
                (self.slow + 1e-8),
            );

        const transient =
            @max(difference, 0.0);

        const sustain =
            @max(-difference, 0.0);

        const gain_db = @max(
            -24.0,
            @min(
                24.0,
                transient * self.attack_amount +
                sustain * self.sustain_amount,
            ),
        );

        return input *
            @exp(
                gain_db *
                0.11512925464970229,
            );
    }
};
```

This is a relative-envelope transient shaper. The coefficients should be configured from time constants, and the gain should receive additional smoothing in production.

# **Part XVII — Lookahead and mastering limiting**

## **33b. Clean, with a look ahead: X_07 Spica**

The key is heard at once, and the sound comes $D=\lfloor\tau_{look} f_s\rfloor$ frames later. The dry part is delayed by the same $D$, so mixing the two makes no comb:

$$y[n]=\left((1-w)+w\,10^{(M-c[n])/20}\right)x[n-D]$$

**RANGE DB** is the most that may go, and **HOLD MS** keeps the cut before it lets go, so that it does not follow the wave of a bass:

$$c^*=\min\left(c_{ratio},\,R_{max}\right),\qquad c[n]=c[n-1]\ \text{while } h>0$$

## **34. Predictive peak limiting**

A lookahead limiter delays the audio while analyzing upcoming samples.

$$g[n]=\min\left(1,\frac{C}{P[n]}\right)$$

Where $C$ is the output ceiling and $P[n]$ is the maximum absolute sample magnitude within the lookahead window.

$$y[n]=g[n]x[n-D]$$

### **Reference sample-peak limiter**

```zig
pub fn LookaheadLimiter(
    comptime Delay: usize,
) type {
    if (Delay == 0)
        @compileError("Delay must be positive");

    return struct {
        const Self = @This();

        buffer: [Delay + 1][2]f64 =
            [_][2]f64{
                .{ 0.0, 0.0 },
            } ** (Delay + 1),

        write: usize = 0,

        gain: f64 = 1.0,

        ceiling: f64 = 0.891250938,

        release_coefficient: f64 = 0.999,

        pub fn process(
            self: *Self,
            input: [2]f64,
        ) [2]f64 {
            self.buffer[self.write] = input;

            var peak: f64 = 1e-12;

            for (self.buffer) |frame| {
                peak = @max(
                    peak,
                    @max(
                        @abs(frame[0]),
                        @abs(frame[1]),
                    ),
                );
            }

            const target = @min(
                1.0,
                self.ceiling / peak,
            );

            if (target < self.gain) {
                self.gain = target;
            } else {
                self.gain =
                    target +
                    self.release_coefficient *
                    (self.gain - target);
            }

            const read =
                (self.write + 1) %
                (Delay + 1);

            const delayed = self.buffer[read];

            self.write = read;

            return .{
                delayed[0] * self.gain,
                delayed[1] * self.gain,
            };
        }
    };
}
```

This reference implementation scans the entire lookahead window on every sample. A production implementation should use a monotonic maximum queue for amortized constant-time peak tracking.

It also applies instantaneous gain decreases, which can introduce distortion. A more advanced limiter needs predictive attack shaping.

**This is a sample-peak limiter, not a true-peak limiter.** True-peak control requires oversampled peak estimation and verification of the reconstructed output.

# **Part XVIII — Parallel and serial compression racks**

## **35. Multiple compressor architectures in one device**

In our rack we can allow multiple compressor engines to operate together.

**Vintage vocal chain**

FET peak control

Optical leveling

Tube output

**Techno drum bus**

VCA compression

Parallel FET

Soft clipper

**Mastering chain**

Variable-mu

Spectral dynamics

True-peak limiter

**Electro bass chain**

RMS leveling

Spectral sidechain

Transformer color

## **36. Hybrid compression**

A particularly interesting original design is to combine two detectors and two gain-control elements.

$$G_{\text{total}}= G_{\text{peak}}+ G_{\text{RMS}}$$

A fast FET-style stage catches transients while a slow optical-style stage controls overall level.

Alternatively, use parallel processing:

$$y=g_dx+ g_fF(x)+ g_oO(x)+ g_vV(x)$$

Where $F$, $O$ and $V$ represent FET, optical and VCA processing paths.

Every parallel path must be latency-aligned.

# **Part XIX — Unified compressor interface**

## **37. Vintage and modern processing workspaces**

Original vintage-style front-panel concept for the native rack.

### **MEGA Dynamics engine selector**

Vintage FET

Optical leveler

Variable-mu tube

Studio VCA

Diode bridge

Digital precision

Spectral dynamics

Fast feedback compression and FET coloration.

Proposed attack**0.02–0.8 ms**

Proposed release**50–1100 ms**

# **Part XX — Factory presets for electronic music**

## **38. Professional compression starting points**

| Application    | Engine        | Ratio   | Attack   | Release  | Target GR    |
| -------------- | ------------- | ------- | -------- | -------- | ------------ |
| Techno kick    | VCA           | 4:1     | 20 ms    | 80 ms    | 2–4 dB       |
| Electro snare  | FET           | 8:1     | 0.8 ms   | 70 ms    | 3–6 dB       |
| Drum bus       | VCA           | 4:1     | 30 ms    | 100 ms   | 2–4 dB       |
| Parallel drums | FET           | 12:1    | 0.1 ms   | 50 ms    | 10–15 dB     |
| Acid bass      | FET           | 4:1     | 0.8 ms   | 100 ms   | 2–5 dB       |
| SH-101 bass    | Optical       | Program | Program  | Dual     | 2–5 dB       |
| Sub bass       | RMS digital   | 3:1     | 30 ms    | 150 ms   | 2–3 dB       |
| Kick/bass duck | Spectral      | 4:1     | 1 ms     | 120 ms   | 3–8 dB       |
| FM percussion  | FET           | 8:1     | 0.5 ms   | 60 ms    | 3–6 dB       |
| Dub chords     | Optical       | Program | Program  | Dual     | 1–3 dB       |
| Analog pads    | Variable-mu   | 2:1     | 30 ms    | 500 ms   | 1–3 dB       |
| Vocals         | FET + optical | Serial  | Variable | Variable | 3–6 dB total |
| Mix bus        | VCA           | 2:1     | 30 ms    | Auto     | 1–2 dB       |
| Mastering      | Variable-mu   | 1.5:1   | 30 ms    | 500 ms   | 0.5–2 dB     |

These are auditioning starting points, not universal rules. Thresholds should be adjusted to achieve the desired gain reduction.

## **39. Intelligent release timing**

For rhythmic electronic music, the release time can be derived from tempo.

$$t_{\text{quarter}}=\frac{60}{BPM}$$

$$t_{\text{release}}= \frac{60}{BPM}r$$

### **Compressor tempo timing calculator**

Tempo

## **128 BPM**

| Musical division   | Duration  |
| ------------------ | --------- |
| Half note          | 937.50 ms |
| Quarter note       | 468.75 ms |
| Dotted eighth      | 351.56 ms |
| Eighth note        | 234.38 ms |
| Eighth triplet     | 156.25 ms |
| Sixteenth note     | 117.19 ms |
| Thirty-second note | 58.59 ms  |
| Sixty-fourth note  | 29.30 ms  |

A compressor's exponential release does not necessarily complete within one time constant.

# **Part XXI — Native Zig source architecture**

## **40. Master dynamics library**

```plaintext
packages/
└── mega-dynamics/
    ├── src/
    │   ├── core/
    │   │   ├── compressor.zig
    │   │   ├── gain_computer.zig
    │   │   ├── parameters.zig
    │   │   └── topology.zig
    │   │
    │   ├── detectors/
    │   │   ├── peak.zig
    │   │   ├── rms.zig
    │   │   ├── average.zig
    │   │   ├── crest_factor.zig
    │   │   ├── transient.zig
    │   │   └── spectral.zig
    │   │
    │   ├── timing/
    │   │   ├── attack_release.zig
    │   │   ├── dual_release.zig
    │   │   ├── adaptive_release.zig
    │   │   ├── hold.zig
    │   │   └── optical_memory.zig
    │   │
    │   ├── circuits/
    │   │   ├── fet_cell.zig
    │   │   ├── optical_cell.zig
    │   │   ├── variable_mu.zig
    │   │   ├── diode_bridge.zig
    │   │   ├── vca_cell.zig
    │   │   ├── transformer.zig
    │   │   ├── tube.zig
    │   │   └── amplifier.zig
    │   │
    │   ├── vintage/
    │   │   ├── fet_76.zig
    │   │   ├── optical_2.zig
    │   │   ├── optical_3.zig
    │   │   ├── tube_670.zig
    │   │   ├── variable_mu_bus.zig
    │   │   ├── vca_bus.zig
    │   │   ├── vca_2500.zig
    │   │   ├── rms_160.zig
    │   │   └── diode_33609.zig
    │   │
    │   ├── modern/
    │   │   ├── precision.zig
    │   │   ├── multiband.zig
    │   │   ├── dual_direction.zig
    │   │   ├── spectral.zig
    │   │   ├── transient.zig
    │   │   ├── expander.zig
    │   │   ├── gate.zig
    │   │   ├── limiter.zig
    │   │   └── true_peak.zig
    │   │
    │   ├── sidechain/
    │   │   ├── filter.zig
    │   │   ├── frequency_weighting.zig
    │   │   ├── spectral_ducking.zig
    │   │   ├── midi_trigger.zig
    │   │   └── motion_curve.zig
    │   │
    │   ├── routing/
    │   │   ├── stereo_link.zig
    │   │   ├── mid_side.zig
    │   │   ├── parallel.zig
    │   │   ├── serial.zig
    │   │   └── latency_alignment.zig
    │   │
    │   ├── analysis/
    │   │   ├── gain_reduction.zig
    │   │   ├── loudness.zig
    │   │   ├── crest_factor.zig
    │   │   └── intelligent_settings.zig
    │   │
    │   └── integration/
    │       ├── rack_device.zig
    │       ├── channel_strip.zig
    │       └── clap.zig
    │
    ├── reference/
    │   ├── schematics/
    │   ├── spice/
    │   └── measurements/
    ├── presets/
    ├── tests/
    └── benchmarks/
```

The semiconductor models, oversampling, FFT, convolution, delay lines and EQ filters should remain shared dependencies across the entire DAW.

# **Part XXII — Testing and hardware validation**

## **41. Static compression ratio test**

```zig
const std = @import("std");
const gc = @import("gain_computer.zig");

test "four to one compression ratio" {
    const gain = gc.computeGain(
        -4.0,  // Input level
        -20.0, // Threshold
        4.0,   // Ratio
        0.0,   // Hard knee
        60.0,  // Range
        .downward_compression,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, -12.0),
        gain,
        1e-10,
    );
}

test "unity ratio is transparent" {
    const gain = gc.computeGain(
        0.0,
        -40.0,
        1.0,
        12.0,
        60.0,
        .downward_compression,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        gain,
        1e-10,
    );
}
```

## **42. Hardware measurement protocol**

For each vintage compressor, capture the following measurements before claiming circuit accuracy.

| Measurement               | Purpose                      |
| ------------------------- | ---------------------------- |
| Input/output level sweep  | Static compression curve     |
| Sine burst                | Attack and release response  |
| Multiple burst durations  | Program-dependent memory     |
| Frequency sweep           | Audio bandwidth              |
| Sidechain frequency sweep | Detector sensitivity         |
| THD versus input level    | Amplifier distortion         |
| THD versus gain reduction | Gain-cell distortion         |
| Two-tone test             | Intermodulation              |
| Impulse response          | Transient overshoot          |
| Noise spectrum            | Noise and hum                |
| Stereo test               | Linking and channel matching |
| Temperature test          | Component drift              |
| Ratio switching           | Circuit transition behavior  |
| Bypass null test          | Neutral signal integrity     |

We should compare hardware, SPICE simulation and Zig output using the same calibrated input signals.

# **Part XXIII — Performance engineering**

## **43. Oversampling strategy**

Vintage nonlinear processing needs oversampling to reduce aliasing. Transparent linear gain processing generally does not need the same treatment.

| Processing engine         | Starting quality mode       |
| ------------------------- | --------------------------- |
| Clean digital compressor  | 1×                          |
| VCA with mild coloration  | 2×                          |
| Optical/tube              | 4×                          |
| FET nonlinear circuit     | 4×                          |
| Variable-mu               | 4–8×                        |
| Diode bridge              | 4–8×                        |
| Soft clipping             | 4–8×                        |
| True-peak analysis        | 4× or validated equivalent  |
| Offline circuit reference | 16× or adaptive integration |

These are proposed engineering defaults, not guaranteed alias-suppression specifications.

The control envelope can often operate at a different rate from the nonlinear audio circuit, provided we preserve timing accuracy and interpolate the gain-control signal appropriately.

## **44. Real-time processing budget**

### **Compressor processing workload**

Stereo compressor instances

32

Bands per compressor

1

Oversampling

1×2×4×8×16×

Sample rate

44.1k48k96k

# **12.29 million**

Channel-band sample evaluations per secondExcludes crossovers, detectors, nonlinear solver iterations and resampling. This is not a measured CPU benchmark.

# **Part XXIV — Development roadmap**

## **45. Master implementation checklist**

### **MEGA Dynamics development tracker**

0/48

Core dynamics

0/8

Gain computer

Peak and RMS detectors

Soft knee

Attack and release

Feedback/feedforward topology

Stereo linking

Sidechain filters

Parallel mix

Vintage circuits

0/8

FET gain cell

Optical memory cell

Variable-mu tube

VCA gain cell

Diode bridge

Transformer model

Amplifier stages

Hardware calibration

Vintage devices

0/9

76 FET

Optical 2

Optical 3

Variable tube

Variable-mu bus

VCA bus

Tilted-key VCA

RMS VCA

Diode bridge compressor

Modern dynamics

0/9

Multiband compressor

Upward and downward bands

Spectral compression

Transient shaper

Upward compressor

Expander

Noise gate

Lookahead limiter

True-peak limiter

Creative dynamics

0/7

MIDI sidechain

Spectral ducking

Stem compressor

Rhythmic gain curves

Mid/side dynamics

Serial compressor rack

Parallel compressor rack

Production

0/7

Oversampling

Latency compensation

SIMD optimization

CLAP integration

Native rack panels

Hardware measurement tests

Real-time benchmarks

Copy master checklist

## **46. Recommended implementation order**

| Phase | Deliverable                          | Estimated effort |
| ----- | ------------------------------------ | ---------------- |
| 1     | Universal stereo compressor          | 1–2 weeks        |
| 2     | VCA and bus compressor               | 2–3 weeks        |
| 3     | FET compressor                       | 3–5 weeks        |
| 4     | Optical compressor                   | 3–5 weeks        |
| 5     | Variable-mu and diode bridge         | 4–8 weeks        |
| 6     | Multiband, up and down               | 3–5 weeks        |
| 7     | Advanced sidechain engine            | 2–4 weeks        |
| 8     | Spectral dynamics                    | 4–8 weeks        |
| 9     | Mastering limiter                    | 3–6 weeks        |
| 10    | Hardware measurement and calibration | 8–24+ weeks      |

# **Part XXV — Engineering research library**

| Reference | For |
| --- | --- |
| [Digital Dynamic Range Compressor Design](https://eecs.qmul.ac.uk/~josh/documents/2012/GiannoulisMassbergReiss-dynamicrangecompression-JAES2012.pdf) | Compressor mathematics |
| [ngspice](https://ngspice.sourceforge.io/) | Nonlinear circuit simulation |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/) | Numerical and physical modeling |
| [ITU-R BS.1770](https://www.itu.int/rec/R-REC-BS.1770/en) | Loudness and true peak |

# **Part XXVI — Circuits, harnesses and what we decided**

## **47. What the sound leaves through**

A fixed curve bends the first millisecond of a hit just as it bends the rest. A circuit remembers. **CIRCUIT** and **IRON** put any of 13 solved stages and two transformers behind any star. They run at twice the rate together with the gain itself.

**A tube with a grid that charges.** Loud peaks put a charge on the grid, which moves the working point until it leaks away:

$$b[n]=b[n-1]+\alpha\left(\max(0,u)-b[n-1]\right),\qquad y=f(u+b_0-k\,b)-f(b_0)$$

**A germanium transistor** clips early and unevenly on low rails $V_r$, and its junction takes the top away:

$$w=V_r\left(\tanh\left(\tfrac{u}{V_r}+b_g\right)-\tanh b_g\right),\qquad y[n]=y[n-1]+\alpha_{lp}\,(w-y[n-1])$$

**A stiff rail** is straight nearly up to the end and then bends at once. **CLIP** uses it, with the ceiling $T$ up to 12 dB down:

$$y=\frac{x}{\left(1+|x/T|^3\right)^{1/3}}$$

**A transformer** fills with $\int V\,dt$, so a tone of 60 Hz fills it ten times as far as one of 600 Hz at the same level. A cheap form splits at 120 Hz and bends the lows $k$ times as hard. Ours integrates the flux and has a core that lags behind, so it needs no split:

$$\Phi[n]=\Phi[n-1]+\frac{V-V_{core}(\Phi)}{f_s}$$

**A supply that gives way: X_10 Canopus.** Both sides draw from one supply. It sinks in 18 ms and comes back in 140 ms, and the room for the sound sinks with it:

$$s[n]=s[n-1]+\alpha\left(\tfrac{|y_L|+|y_R|}{2}\,g-s[n-1]\right),\quad r=\max(0.3,\,1-k_{sag}\,s),\quad y=\frac{r}{g}\,f\!\left(\frac{g\,x}{r}\right)$$

**X_11 Deneb** drives the germanium stage 5 dB harder, behind a transistor and in front of steel.

## **48. Harnesses: X_13 Perseids and X_14 Almanac**

A harness is the whole setting for one instrument. The compressor that does the work is chosen apart from it, so the same kick setting can sound like any of the twelve. The model holds the times to what it can do: an optical one never reacts in 0.5 ms, whatever the harness asks.

**Finding the level.** The key's peaks $P$ fall by 60 dB a second. The usual level $U$ rises towards them with a time that grows from 5 ms to 1.5 s, and falls ten times more slowly. What lies 30 dB below, and silence, do not count:

$$U[n]=U[n-1]+\alpha\,(P-U[n-1])\cdot\begin{cases}1&P>U\\0.1&P\le U\end{cases}$$

The threshold is $U-\delta$, where $\delta$ is the distance at which this model loses as many dB as the harness wants. So a harness does the same to a soft and to a loud track.

**The shape of a note.** Two followers of the level in dB differ while a note begins. $f$ goes from 0 to 1:

$$f=\mathrm{clamp}\left(\frac{L_1-L_2}{12},0,1\right),\qquad \Delta_{dB}=\mathrm{PUNCH}\cdot f+\mathrm{BODY}\cdot(1-f)-\mathrm{TIGHT}\cdot o$$

$L_1$ follows at once and $L_2$ in 25 ms, and $o$ goes to 1 as the note falls from 14 to 34 dB below the usual level.

**Going past.** $y=(1-k)\,10^{0.6 S/20}\,F(x)+k\,x$, where $S$ is how many dB the loud ones lose and $k$ the harness's dry part.

**The side chain** can be the key, join it, or duck the sound by **DUCK DB** beside the compression.

### The drum harnesses

| Harness | Star | Loses | Ratio | Attack | Release | Key above | Punch | Body | Tight | Past |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Kick | Altair | 6 dB | 6:1 | 20 ms | 60 ms | 70 Hz | 3 | 1 | 6 | 30 % |
| Long kick | Canopus | 5 dB | 4:1 | 30 ms | 160 ms | 35 Hz | 2 | 3 | 0 | 30 % |
| Snare | Sirius | 7 dB | 8:1 | 12 ms | 75 ms | 110 Hz | 3 | 3 | 4 | 35 % |
| Clap and rim | Procyon | 6 dB | 6:1 | 6 ms | 60 ms | 200 Hz | 2 | 3 | 4 | 30 % |
| Toms | Regulus | 6 dB | 4:1 | 18 ms | 140 ms | 60 Hz | 3 | 2 | 12 | 20 % |
| Hats | Spica | 3 dB | 3.5:1 | 1.5 ms | 40 ms | 280 Hz | -1 | 1 | 0 | 40 % |
| Overheads | Algol | 3 dB | 3:1 | 3 ms | 200 ms | 250 Hz | 0 | 1 | 0 | 20 % |
| Room | Arcturus | 12 dB | 20:1 | 0.8 ms | 90 ms | 120 Hz | 0 | 4 | 0 | 20 % |
| Hand drums | Capella | 5 dB | 4:1 | 8 ms | 110 ms | 90 Hz | 2 | 2 | 0 | 20 % |
| Loop | Procyon | 6 dB | 6:1 | 5 ms | 90 ms | 90 Hz | 2 | 2 | 0 | 30 % |
| Drum bus | Polaris | 4 dB | 4:1 | 10 ms | 100 ms | 100 Hz | 1.5 | 1 | 0 | 20 % |
| Crush bus | Sirius | 15 dB | 12:1 | 2 ms | 85 ms | 100 Hz | 0 | 3 | 0 | 60 % |

Punch, body and tight are in dB.

### The instrument harnesses

| Harness | Star | Loses | Ratio | Attack | Release | Key above | Punch | Body | Tight | Past |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Voice | Scorpius | 5 dB | 3.5:1 | 8 ms | 80 ms | 110 Hz | 0 | 1 | 0 | 0 % |
| Voice up front | Sirius | 9 dB | 6:1 | 0.6 ms | 90 ms | 120 Hz | 0 | 2 | 0 | 15 % |
| Speech | Spica | 7 dB | 4:1 | 4 ms | 140 ms | 120 Hz | 0 | 1 | 6 | 0 % |
| Electric bass | Altair | 6 dB | 4:1 | 18 ms | 110 ms | 45 Hz | 1.5 | 1 | 0 | 0 % |
| Slap bass | Sirius | 8 dB | 6:1 | 0.5 ms | 80 ms | 60 Hz | 0 | 2 | 0 | 20 % |
| Synth bass | Canopus | 4 dB | 4:1 | 12 ms | 120 ms | 40 Hz | 1 | 1 | 0 | 0 % |
| Upright bass | Scorpius | 5 dB | 3:1 | 15 ms | 90 ms | 50 Hz | 1 | 2 | 0 | 0 % |
| Clean guitar | Scorpius | 5 dB | 3.5:1 | 12 ms | 90 ms | 90 Hz | 1.5 | 2 | 0 | 10 % |
| Funk guitar | Altair | 7 dB | 6:1 | 14 ms | 60 ms | 150 Hz | 3 | 1 | 0 | 0 % |
| Driven guitar | Deneb | 3 dB | 3:1 | 12 ms | 150 ms | 140 Hz | 1 | 0 | 0 | 0 % |
| Lead guitar | Procyon | 8 dB | 10:1 | 6 ms | 250 ms | 120 Hz | 0 | 3 | 0 | 0 % |
| Steel strings | Regulus | 4 dB | 3:1 | 15 ms | 120 ms | 130 Hz | 1.5 | 1 | 0 | 0 % |
| Piano | Algol | 3 dB | 3:1 | 20 ms | 350 ms | 80 Hz | 0 | 1 | 0 | 20 % |
| Pop piano | Procyon | 7 dB | 4:1 | 8 ms | 150 ms | 110 Hz | 1.5 | 2 | 0 | 20 % |
| Electric piano | Capella | 4 dB | 3:1 | 10 ms | 200 ms | 90 Hz | 1 | 1 | 0 | 0 % |
| Organ | Algol | 3 dB | 3:1 | 10 ms | 400 ms | 60 Hz | 0 | 0 | 0 | 0 % |
| Trumpet | Scorpius | 5 dB | 4:1 | 6 ms | 80 ms | 150 Hz | 0 | 1 | 0 | 0 % |
| Low horns | Capella | 5 dB | 4:1 | 12 ms | 180 ms | 70 Hz | 1 | 1 | 0 | 0 % |
| Saxophone | Sirius | 6 dB | 4:1 | 0.7 ms | 120 ms | 110 Hz | 0 | 1 | 0 | 0 % |
| Horn section | Polaris | 4 dB | 4:1 | 10 ms | 150 ms | 120 Hz | 1.5 | 0 | 0 | 0 % |
| Strings | Algol | 2.5 dB | 2:1 | 25 ms | 600 ms | 80 Hz | 0 | 0 | 0 | 20 % |
| Pad | Algol | 3 dB | 2.5:1 | 30 ms | 500 ms | 120 Hz | 0 | 0 | 0 | 0 % |
| Synth lead | Procyon | 5 dB | 4:1 | 5 ms | 120 ms | 100 Hz | 0 | 1 | 0 | 0 % |
| Whole mix | Polaris | 2 dB | 2:1 | 30 ms | 100 ms | 90 Hz | 0 | 0 | 0 | 0 % |

These are starting points by judgment. Nobody has listened to all of them yet.

## **49. What was proposed for speed, and what we do**

| Proposal | What we found | What we do |
| --- | --- | --- |
| $\log_2$ from the bits and a cubic | At most 0.032 dB off | Not needed so far. Every star takes less than 1 % of a core with the exact functions |
| $2^x$ from the bits and a cubic | At most 0.005 dB off | The same |
| $\tanh x\approx\frac{x(27+x^2)}{27+9x^2}$, held at $\pm3$ | 0.22 dB off near 1.5, not 0.03 | The exact one. It costs little in a vector |
| Half-band of four allpasses, for 1 frame of delay | The stopband reaches only about 50 dB at 36 kHz, not 75, and it turns the phase | `dsp.Twice`, straight in phase and 15 frames late. The dry sound waits as long, so **MIX** makes no comb |
| A choice of model once per block | Right | The model is read once per block, and each star's device is built apart |
| Atomic settings, smoothers, bypass without a click | Right | The rack has them for all devices |
| A queue of automation events, blocks split at each | Right, but a queue read into 64 places must not drop the rest | The rack has its own automation |
| Meters by `fetchMax` | Right for peaks | The panel needs the curve and the cut now, so the audio thread writes them once per block |

# **Where this could go**

The most powerful original feature would be combining vintage compressor circuits with modern frequency-selective processing.

Imagine a compressor with an optical detector controlling a physically modeled FET, a variable-mu tube output stage, MEGA EQ spectral sidechain detection and a CV modulation panel. Every component could be independently replaced or rerouted.

That would give us a **modular dynamics laboratory**, not merely another collection of vintage compressor emulations.

**Implementation status:** What is built is in section 1 and Part XXVI. All other Zig snippets are inline, uncompiled engineering prototypes. The vintage gain cells use reduced physical or behavioral equations, not complete verified hardware schematics. Actual component values, detector scaling, transformer behavior, feedback stability, anti-aliasing and hardware calibration remain to be implemented. The modern compressor is the most complete starting point and should be validated first before integrating the vintage circuit families.


Building a high-end compressor plugin in Zig requires combining well-established dynamics-processing mathematics with Zig's systems-level performance and safety features. The core of any modeled compressor lies in its **envelope detector**, **gain computer**, and **ballistics (attack/release)**, with high-end character added through **soft-knee curves**, **program-dependent release**, and **analog-inspired detector models** (RMS, VCA, optical).

Below is a technical overview of the key math and practical Zig implementations you can adapt.

---

### 1. Envelope Detection: Peak vs. RMS

The foundation is converting the audio signal into a level that drives gain reduction.

**Peak detection (branched one-pole)** – fast and transient-sensitive:

```zig
// From the JSFX dynamics reference, ported to Zig
fn peakEnvelope(input: f32, envelope: *f32, attack_coeff: f32, release_coeff: f32) void {
    const input_abs = @abs(input);
    if (input_abs > envelope.*) {
        envelope.* = attack_coeff * envelope.* + (1.0 - attack_coeff) * input_abs;
    } else {
        envelope.* = release_coeff * envelope.*;
    }
}
```
Coefficients are derived from sample rate and time constants:

```zig
const attack_coeff = @exp(-1.0 / (attack_ms * sample_rate / 1000.0));
const release_coeff = @exp(-1.0 / (release_ms * sample_rate / 1000.0));
```


**RMS detection** – more musical, less sensitive to transients. A sliding-window RMS gives a smoother, "VU-like" response:

```zig
// Running sum of squares
rms_sum -= rms_buffer[rms_pos];
rms_sum += squared;
rms_buffer[rms_pos] = squared;
rms_pos = (rms_pos + 1) % rms_size;

const envelope = @sqrt(rms_sum / @as(f32, @floatFromInt(rms_size)));
```
Window sizes typically range from 10–300 ms.

**Stereo linking** is essential for a stable image. Use either the max of both channels or a true stereo peak:

```zig
const input_level = @max(@abs(left), @abs(right));
// or
const input_level = @sqrt(left * left + right * right);
```
The same gain reduction is then applied to both channels, so compression never moves the stereo image.

---

### 2. Gain Computer: Threshold, Ratio, and Soft Knee

The gain computer translates the detected envelope (in linear or dB domain) into a gain-reduction factor.

**Hard-knee gain calculation (linear domain):**

```zig
const over = envelope / threshold_lin;
const gain = if (over > 1.0) @pow(over, ratio_inv) else 1.0;
```
where `ratio_inv = 1.0 / ratio`.

**Soft-knee (quadratic interpolation)** – the key to high-end, transparent compression. Inside the knee region, the slope transitions smoothly:

```zig
// kneeLower = threshold - kneeWidth/2, kneeUpper = threshold + kneeWidth/2
var slope: f32 = 1.0 - ratio_inv;

if (knee > 0.0 and dBsample > kneeLower and dBsample < kneeUpper) {
    slope *= ((dBsample - kneeLower) / knee) * 0.5;
    dBReduction = slope * (kneeLower - dBsample);
} else {
    dBReduction = @min(0.0, slope * (threshold - dBsample));
}
const gain_factor = dBToGain(dBReduction);
```
This produces the characteristic "nice sonic transition" of classic bus compressors.

---

### 3. Ballistics: Program-Dependent Attack and Release

High-end compressors often use **dual time-constant ballistics** (fast/slow) or **feedback** to emulate analog behavior.

**Dual attack/release envelopes** – compute both a manual and an auto-release envelope, then select or blend:

```zig
// Both envelopes are updated every sample to avoid clicks when switching
attRelTick(keyDecibels);
attRelRelTick(keyDecibels);

const envelope = if (release_ms < 6.0) attRel.envelope else attRelRel.envelope;
```


**Feedback compression** – the gain reduction is fed back into the detector, creating a natural, program-dependent response. A simple one-sample-delayed feedback factor:

```zig
const feedbackFactor = 1.0 - ((1.0 - GR) * feedback);
const keyGain = sample * feedbackFactor;
```
This is the core of classic VCA/optical feedback topologies. A feedback compressor's RMS detector time constant is effectively divided by the compression ratio, which makes it ~ratio times faster than a feedforward design for the same nominal time constant.

**Look-ahead** – delay the audio while the detector runs ahead, so the gain is already down when a transient arrives. The detector window maximum can be maintained in **O(1) amortized time** using a sliding-window aggregation over two stacks (f32-only storage).

---

### 4. Analog-Inspired Detector Models

For "modeled" plugins, the detector itself can be non-linear.

**VCA (Voltage-Controlled Amplifier)** – the control voltage is exponential in dB, so the gain factor is `10^(dB/20)`. A soft-knee VCA compressor can be modeled as:

```
y[n] = x[n] * c[n] * M
```
where `c[n]` is the control voltage and `M` is the makeup gain. A **logarithmic RMS detector** followed by an **exponential VCA** is the classic pairing.

**Optical** – the attack/release is governed by a photo-cell's non-linear resistance. A common digital approximation is a **program-dependent two-stage release**: a fast initial release followed by a slower tail, modeled with two cascaded one-poles or a variable time-constant release.

**Newton-Raphson parameter fitting** – an optical compressor can be emulated by fitting a feedforward digital compressor's parameters (threshold, ratio, attack, release) to match the optical compressor's response. This gives interpretable, creative control over the model.

---

### 5. Zig Implementation Notes

**Frameworks** – you can build on existing Zig audio plugin frameworks:
- **z-plug** – write once, get VST3 and CLAP binaries; includes logarithmic gain smoothing, mid-side stereo width, SIMD, and denormal flushing.
- **zig-vst3** – higher-level framework with reflected parameters, state, and automation.

**Performance and safety patterns** – from a production Zig compressor implementation:
- Precompute coefficients at construction; the per-sample loop has **no parameter checks**.
- **Flush denormals** at block boundaries (state below ~1e-15 → 0) to avoid denormal arithmetic in silent tails.
- **Bypass the detector entirely** when the signal is below threshold with a settled envelope, keeping `@log`/`@exp` off the common path.
- For a limiter's release, store **`distance = 1 - gain`** rather than the gain itself; accumulating toward unity stalls in f32, but distance decays with full relative precision and lands on bit-exact unity.

**Denormal-safe envelope follower** (complete, minimal Zig function):

```zig
const std = @import("std");

const EnvelopeFollower = struct {
    envelope: f32 = 0.0,
    attack_coeff: f32,
    release_coeff: f32,

    pub fn init(sample_rate: f32, attack_ms: f32, release_ms: f32) EnvelopeFollower {
        return .{
            .attack_coeff = @exp(-1.0 / (attack_ms * sample_rate / 1000.0)),
            .release_coeff = @exp(-1.0 / (release_ms * sample_rate / 1000.0)),
        };
    }

    pub fn process(self: *EnvelopeFollower, input: f32) f32 {
        const input_abs = @abs(input);
        self.envelope = if (input_abs > self.envelope)
            self.attack_coeff * self.envelope + (1.0 - self.attack_coeff) * input_abs
        else
            self.release_coeff * self.envelope;
        return self.envelope;
    }
};
```

**Soft-knee gain computer** (dB-domain, complete):

```zig
fn computeGain(
    dBsample: f32,
    threshold: f32,
    ratio: f32,
    knee: f32,
) f32 {
    const ratio_inv = 1.0 / ratio;
    const knee_width = knee * 0.5;
    const knee_lower = threshold - knee_width;
    const knee_upper = threshold + knee_width;

    var slope: f32 = 1.0 - ratio_inv;
    var dB_reduction: f32 = undefined;

    if (knee > 0.0 and dBsample > knee_lower and dBsample < knee_upper) {
        slope *= ((dBsample - knee_lower) / knee) * 0.5;
        dB_reduction = slope * (knee_lower - dBsample);
    } else {
        dB_reduction = @min(0.0, slope * (threshold - dBsample));
    }

    return @exp(dB_reduction * 0.11512925464970228); // dBToGain via exp(dB * ln(10)/20)
}
```

---

### Bottom Line

A high-end compressor in Zig is built from **layered, well-understood blocks**: a peak or RMS detector (often stereo-linked), a soft-knee gain computer, and program-dependent ballistics. The "modeling" comes from choosing detector topology (feedforward vs. feedback), non-linear detector curves (VCA/optical), and dual-time-constant release. Zig gives you the performance to run these per-sample with no compromise—precomputed coefficients, denormal flushing, and hot-path bypasses—while frameworks like z-plug handle the plugin-wrapper boilerplate.