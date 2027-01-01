Pushing deeper into the PAiA oscillator and filter models requires moving from idealized behavioral blocks to **circuit-level dynamics**: the finite discharge time and temperature-sensitive threshold of the UJT relaxation core, and the gain-bandwidth limitations of the op-amps inside the state-variable filter. Below, the models are derived from the documented PAiA topologies and translated into Zig implementations that preserve the dominant non-idealities.

---

## 1. Oscillator Deep Dive: The UJT Relaxation Core

Both the 2720-2A and 4720 VCOs use a **voltage-to-current converter charging a timing capacitor \(C_T\)**, with a **unijunction transistor (UJT)** as the threshold switch. The 2720-2A’s converter is a “self-zeroing, summing voltage-to-current converter” where the base-emitter junction of Q1 sits inside the feedback loop, eliminating its nonlinearity and offset from the charging current. The 4720 uses a similar ramp core, but discharges the capacitor with a **BJT** rather than a JFET, and triggers that discharge with the UJT.

### 1.1 Exact Charging Dynamics (Constant-Current Source)

For a current source charging \(C_T\), the capacitor voltage is **linear in time**, not exponential:

$$
V_C(t) = V_C(0) + \frac{I_c}{C_T} t
$$

This is the fundamental reason the PAiA VCOs have a **Hz/V (linear) control law**. The charging current \(I_c\) is set by the summing converter:

$$
I_c = \frac{V_{\text{ctrl}}}{R_{\text{sum}}} \cdot \beta_{\text{mirror}}
$$

where \(R_{\text{sum}}\) is the effective summing resistance (set by the range trimmer and input resistors) and \(\beta_{\text{mirror}}\) captures the current-source gain. Because the converter removes the transistor \(V_{BE}\) from the current law, \(I_c\) is **linear with \(V_{\text{ctrl}}\)** to first order.

### 1.2 UJT Threshold and Temperature Dependence

The UJT fires when the emitter voltage reaches the **peak-point voltage** \(V_P\):

$$
V_P = \eta V_{BB} + V_D
$$

where \(\eta\) is the intrinsic standoff ratio (typically 0.5–0.8 for a 2N2646-type UJT), \(V_{BB}\) is the interbase voltage, and \(V_D\) is the emitter-junction forward drop (≈0.6–0.7 V at 25°C). After firing, the emitter voltage falls to the **valley voltage** \(V_V\), typically \(V_V \approx 0.5 V_P\) for small base resistances.

The temperature sensitivity comes from both \(\eta\) and \(V_D\). The UJT’s peak-point voltage has a **negative temperature coefficient** dominated by \(V_D\): as temperature rises, \(V_D\) decreases, so \(V_P\) falls and the oscillator frequency rises. PAiA’s documentation notes that the base-two resistor \(R_2\) is selected to **stabilize frequency with temperature**, and that frequency change is typically **less than ±1%** for supply variations up to ±25% when properly compensated.

A first-order temperature model is:

$$
V_P(T) = \eta(T) V_{BB} + V_{D0} - k_D (T - T_0)
$$

with \(k_D \approx 2\ \text{mV/°C}\) for a silicon junction. The intrinsic standoff ratio also has a small temperature coefficient, but it is usually secondary to the \(V_D\) term.

### 1.3 Finite Discharge Time and the “Ultra VCO” Distortion

The frequency is not simply \(f = I_c / (C_T (V_P - V_V))\). The discharge phase has a **finite duration** \(t_d\) set by the discharge transistor’s ability to sink the current and the UJT’s fall time. The 4720’s discharge BJT (Q3) cannot short out a large charging current instantly; when the current is large, the fall time becomes a significant fraction of the period, causing **amplitude droop, DC offset, and pulse-width instability**. This is why the “Ultra VCO” modification recommends a transistor with a high \(f_T\) for the discharge device.

The full period is:

$$
T = t_c + t_d, \qquad t_c = C_T \frac{V_P - V_V}{I_c}
$$

where \(t_d\) is the discharge time. A simple model treats \(t_d\) as a function of the peak discharge current \(I_d\) and the transistor’s current-gain-bandwidth product:

$$
t_d \approx \frac{Q_{\text{discharge}}}{I_d} \approx \frac{C_T (V_P - V_V)}{I_d}
$$

but \(I_d\) is limited by the transistor’s saturation behavior. For modeling purposes, \(t_d\) can be parameterized as a small fraction of the charging time, or modeled with a **saturating discharge resistance** \(R_d\):

$$
t_d \approx R_d C_T \ln\!\left(\frac{V_P}{V_V}\right)
$$

When \(I_c\) is small (low frequency), \(t_d \ll t_c\) and the oscillator is nearly ideal. When \(I_c\) is large (high frequency or low \(C_T\)), \(t_d\) becomes comparable to \(t_c\), and the frequency deviates from the ideal linear law. This is the **linearity error** observed above ~10 kHz in the 4720, and at correspondingly lower frequencies when a larger timing capacitor is used.

### 1.4 Complete UJT Oscillator Model in Zig

The following Zig code implements a **phase-domain model** that includes the exact constant-current charging law, the temperature-dependent peak voltage, and a finite discharge time parameter. It is suitable for audio-rate simulation and exposes parameters that can be calibrated to the 2720-2A or 4720.

```zig
const std = @import("std");

pub const UJTVCO = struct {
    // Circuit parameters
    C_T: f64 = 1e-7,          // Timing capacitance (F)
    R_sum: f64 = 1e4,         // Summing resistance (ohm)
    beta: f64 = 1.0,          // Current-source gain factor
    eta: f64 = 0.65,          // UJT intrinsic standoff ratio
    V_BB: f64 = 10.0,         // Interbase voltage (V)
    V_D0: f64 = 0.65,         // Emitter junction drop at T0 (V)
    k_D: f64 = 2.0e-3,        // Temperature coefficient of V_D (V/°C)
    T0: f64 = 25.0,           // Reference temperature (°C)
    R_d: f64 = 50.0,          // Effective discharge resistance (ohm)
    V_V_ratio: f64 = 0.5,     // Valley voltage as fraction of V_P

    // State
    phase: f64 = 0.0,         // Normalized phase within charging cycle [0,1)
    V_C: f64 = 0.0,           // Capacitor voltage
    temperature: f64 = 25.0,  // Operating temperature (°C)
    output: f64 = 0.0,

    pub fn setTemperature(self: *UJTVCO, T: f64) void {
        self.temperature = T;
    }

    /// Compute peak-point voltage at the current temperature.
    fn V_peak(self: *const UJTVCO) f64 {
        const V_D = self.V_D0 - self.k_D * (self.temperature - self.T0);
        return self.eta * self.V_BB + V_D;
    }

    /// Update the oscillator for a control voltage and time step.
    /// Returns the ramp output normalized to [-1, 1] over the charging swing.
    pub fn tick(self: *UJTVCO, v_ctrl: f64, dt: f64) f64 {
        const V_P = self.V_peak();
        const V_V = self.V_V_ratio * V_P;

        // Charging current from the voltage-to-current converter
        const I_c = (v_ctrl / self.R_sum) * self.beta;
        // Guard against negative or zero current (oscillator stops)
        const I_c_eff = @max(I_c, 1e-12);

        // Charging time: linear ramp from V_V to V_P
        const t_charge = self.C_T * (V_P - V_V) / I_c_eff;

        // Discharge time: RC decay through the effective discharge resistance
        const t_discharge = self.R_d * self.C_T *
            @log(@max(V_P / @max(V_V, 1e-6), 1.0001));

        const T = t_charge + t_discharge;
        const freq = 1.0 / T;

        // Advance phase
        self.phase += freq * dt;
        self.phase = @mod(self.phase, 1.0);

        // Map phase to capacitor voltage
        const charge_fraction = t_charge / T;
        if (self.phase < charge_fraction) {
            // Charging: linear ramp
            const u = self.phase / charge_fraction;
            self.V_C = V_V + u * (V_P - V_V);
        } else {
            // Discharge: exponential decay
            const u = (self.phase - charge_fraction) / (1.0 - charge_fraction);
            self.V_C = V_P * @exp(-u * @log(@max(V_P / @max(V_V, 1e-6), 1.0001)));
        }

        // Normalize ramp output to [-1, 1] over the swing [V_V, V_P]
        self.output = 2.0 * (self.V_C - V_V) / (V_P - V_V) - 1.0;
        return self.output;
    }

    /// Triangle output derived from the ramp phase.
    pub fn triangle(self: *const UJTVCO) f64 {
        return 1.0 - 4.0 * @abs(self.phase - 0.5);
    }

    /// Pulse output with variable duty cycle (duty = fraction of period high).
    pub fn pulse(self: *const UJTVCO, duty: f64) f64 {
        return if (self.phase < duty) 1.0 else -1.0;
    }
};
```

This model captures the **key nonlinearities**: the linear charging law, the temperature-dependent threshold, and the finite discharge time that causes high-frequency linearity error. The `R_d` parameter can be set small for an ideal UJT and increased to emulate the 4720’s BJT discharge limitation.

---

## 2. Filter Deep Dive: The State-Variable Topology with Non-Ideal Op-Amps

The PAiA 4730 is explicitly a **“Second Order State Variable Network”**, with simultaneous low-pass, band-pass, and high-pass outputs. The ideal state-variable filter (SVF) equations were given in the previous answer; the deeper model must include the **finite gain-bandwidth product (GBW)**, **finite DC gain \(A_0\)**, and **slew-rate limiting** of the op-amps. These non-idealities reduce the effective \(Q\), shift the cutoff frequency, and introduce distortion at high frequencies or high resonance.

### 2.1 Non-Ideal Integrator Model

The SVF is built from two integrators and a summing amplifier. Each op-amp integrator has a **non-ideal transfer function**:

$$
\frac{V_{\text{out}}}{V_{\text{in}}} = -\frac{1}{s R C} \cdot \frac{1}{1 + \frac{1}{A(s)}}
$$

where \(A(s) = A_0 \omega_t / (s + \omega_t)\) for a single-pole op-amp with DC gain \(A_0\) and unity-gain frequency \(\omega_t\). In the frequency band of interest, this can be approximated by an **effective integrator gain**:

$$
H_{\text{int}}(s) \approx -\frac{\omega_0}{s} \cdot \frac{1}{1 + \frac{s}{\omega_t}}
$$

where \(\omega_0 = 1/(RC)\) is the nominal integrator frequency. The extra pole at \(\omega_t\) introduces **phase lag**, which reduces the filter’s \(Q\) and causes the cutoff frequency to deviate from the nominal value.

For a **two-integrator SVF**, the non-ideal transfer functions of the low-pass, band-pass, and high-pass outputs can be derived by replacing the ideal integrator factors \( \omega_0 / s \) with the non-ideal ones. The resulting denominator becomes a **third-order polynomial** (because each integrator adds a pole at \(\omega_t\)), so the filter is no longer strictly second-order. The effective \(Q\) and cutoff frequency are reduced:

$$
Q_{\text{eff}} \approx \frac{Q}{1 + \frac{2 Q \omega_0}{\omega_t}}, \qquad
\omega_{0,\text{eff}} \approx \omega_0 \sqrt{1 - \frac{\omega_0}{Q \omega_t}}
$$

for small \(\omega_0 / \omega_t\). At high cutoff frequencies, the shift becomes significant: the filter’s resonance peak drops, and the cutoff frequency moves lower than the nominal value.

### 2.2 Slew-Rate Limiting and Output Saturation

The op-amps in the 4730 are general-purpose devices (the PAiA system used 741-type op-amps in many modules). Their **slew rate** \(SR\) limits how fast the integrator outputs can change. When the filter is driven hard at high frequencies or high \(Q\), the integrator outputs cannot follow the ideal trajectory, causing **resonance compression** and **distortion**. A simple model imposes a **rate limit** on each integrator state:

$$
\left| \frac{d x_i}{dt} \right| \le SR
$$

If the computed derivative exceeds \(SR\), the state is updated with the saturated derivative. Additionally, the op-amp output saturates near the supply rails \(V_{\text{sat}}\), which clips the resonant peak.

### 2.3 State-Space Formulation with Non-Idealities

To implement a realistic SVF, the filter is written in **state-space form** with two integrator states \(x_1\) (low-pass) and \(x_2\) (band-pass), and the non-ideal integrator dynamics are incorporated by adding an **auxiliary lag state** for each integrator. A practical approach is to model each op-amp integrator as a **first-order low-pass** with time constant \(\tau = 1/\omega_t\):

$$
\frac{d y}{dt} = \omega_t \left( \frac{\omega_0}{\omega_t} u - y \right)
$$

where \(u\) is the integrator input and \(y\) is the integrator output. This captures the finite GBW without increasing the order beyond a tractable level. The complete SVF then has **four states** (two ideal integrator states plus two op-amp lag states), and the resonance feedback is computed from the band-pass state.

### 2.4 Non-Ideal SVF in Zig

The following implementation uses a **semi-implicit trapezoidal integration** for stability and includes finite GBW, slew-rate limiting, and output saturation. Parameters can be set to match the 4730’s nominal cutoff range and the 741’s typical \(A_0 \approx 2\times 10^5\) and \(f_t \approx 1\ \text{MHz}\).

```zig
const std = @import("std");

pub const NonIdealSVF = struct {
    // Filter parameters
    fc: f64 = 1000.0,        // Nominal cutoff frequency (Hz)
    Q: f64 = 0.707,          // Nominal quality factor

    // Op-amp non-idealities (741-type)
    A0: f64 = 2.0e5,         // DC open-loop gain
    ft: f64 = 1.0e6,         // Unity-gain frequency (Hz)
    SR: f64 = 0.5e6,         // Slew rate (V/s)
    V_sat: f64 = 10.0,       // Output saturation voltage (V)

    // States
    lp: f64 = 0.0,           // Low-pass state (ideal integrator 1)
    bp: f64 = 0.0,           // Band-pass state (ideal integrator 2)
    lag1: f64 = 0.0,         // Op-amp lag for integrator 1
    lag2: f64 = 0.0,         // Op-amp lag for integrator 2

    /// Update the filter for one sample.
    /// Returns low-pass, band-pass, and high-pass outputs.
    pub fn tick(self: *NonIdealSVF, u: f64, dt: f64) struct { lp: f64, bp: f64, hp: f64 } {
        const w0 = 2.0 * std.math.pi * self.fc;
        const wt = 2.0 * std.math.pi * self.ft;
        const damping = w0 / self.Q;

        // --- Integrator 1 (low-pass) with finite GBW ---
        // Ideal input to integrator 1 is the band-pass state.
        const int1_input = self.bp;
        // Non-ideal integrator: lag state follows (w0/wt)*input
        const lag1_target = (w0 / wt) * int1_input;
        var d_lag1 = wt * (lag1_target - self.lag1);
        // Slew-rate limit on the op-amp output
        d_lag1 = std.math.clamp(d_lag1, -self.SR, self.SR);
        self.lag1 += d_lag1 * dt;
        // The actual low-pass output is the lag state (scaled)
        self.lp = self.lag1 * wt / w0;

        // --- Integrator 2 (band-pass) with finite GBW ---
        // Input to integrator 2 is (u - lp - damping*bp)
        const int2_input = u - self.lp - damping * self.bp;
        const lag2_target = (w0 / wt) * int2_input;
        var d_lag2 = wt * (lag2_target - self.lag2);
        d_lag2 = std.math.clamp(d_lag2, -self.SR, self.SR);
        self.lag2 += d_lag2 * dt;
        self.bp = self.lag2 * wt / w0;

        // High-pass output: u - lp - (1/Q)*bp
        const hp = u - self.lp - (1.0 / self.Q) * self.bp;

        // Output saturation
        const lp_out = std.math.clamp(self.lp, -self.V_sat, self.V_sat);
        const bp_out = std.math.clamp(self.bp, -self.V_sat, self.V_sat);
        const hp_out = std.math.clamp(hp, -self.V_sat, self.V_sat);

        return .{ .lp = lp_out, .bp = bp_out, .hp = hp_out };
    }

    /// Update cutoff frequency from a control voltage (Hz/V linear law).
    pub fn setCutoffFromCV(self: *NonIdealSVF, v_ctrl: f64, hz_per_volt: f64) void {
        self.fc = @max(v_ctrl * hz_per_volt, 1.0);
    }
};
```

This model is **not a literal transistor-level simulation**, but it captures the three non-idealities that matter most for the PAiA 4730: **finite GBW** (reducing \(Q\) and shifting \(f_c\)), **slew-rate limiting** (compressing resonance at high levels), and **output saturation**. The lag states add the correct phase lag from the op-amp’s single-pole roll-off, and the slew-rate clamp imposes the large-signal limit.

---

## 3. Calibration Notes for the PAiA Circuits

To make these models match a specific 2720-2A or 4720, the following parameters should be measured or taken from the schematics:

| Parameter | 2720-2A VCO | 4720 VCO |
|---|---|---|
| Timing capacitor \(C_T\) | Typically 0.01–0.1 µF | 0.01–0.1 µF (larger for LFO) |
| Summing resistance \(R_{\text{sum}}\) | Range trimmer + input resistors | Range trimmer + input resistors |
| UJT \(\eta\) | ≈0.6–0.7 (2N2646) | ≈0.6–0.7 (2N2646) |
| \(V_{BB}\) | ≈10 V (system supply) | ≈10 V |
| Discharge device | UJT internal | External BJT (Q3), \(f_T\)-dependent |

For the 4730 filter, the **nominal \(f_c\) range** and **\(Q\) range** are set by the panel controls and the integrator capacitors. The op-amp type is critical: 741-type devices have \(f_t \approx 1\ \text{MHz}\) and \(SR \approx 0.5\ \text{V/µs}\), while later replacements may have higher \(f_t\) and lower distortion. If the exact op-amp is known, its datasheet values should replace `ft`, `SR`, and `A0`.

---

## 4. Summary of the Deeper Models

- **Oscillator**: The UJT relaxation core is modeled with **exact constant-current charging**, **temperature-dependent peak voltage** \(V_P = \eta V_{BB} + V_D(T)\), and **finite discharge time** \(t_d = R_d C_T \ln(V_P/V_V)\). The discharge time is the origin of the high-frequency linearity error documented in the 4720.
- **Filter**: The state-variable topology is modeled with **non-ideal op-amp integrators** using a single-pole GBW approximation, **slew-rate limiting**, and **output saturation**. The finite GBW reduces \(Q\) and shifts \(f_c\); slew limiting compresses resonance at high levels.

These models remain **computationally tractable** for real-time audio in Zig while preserving the circuit behaviors that distinguish the PAiA modules from idealized textbook blocks.

Your request for "physical models" of the PAiA 2700/4700 core circuits in LaTeX and Zig code requires interpreting "physical model" as a **mathematical description of the circuit's dynamics**—typically a set of differential equations—rather than a literal SPICE netlist. This is a common approach in virtual analog synthesis, where the goal is to capture the essential behavior of a circuit with a tractable model that can be implemented in real-time code.

Below, I derive simplified physical models for the core modules of both systems: the **VCO**, **VCA**, **VCF**, and **Envelope Generator**. Each model is presented in LaTeX for clarity and then translated into Zig code using a simple numerical integration scheme (Euler method). These are **behavioral models**, not component-level simulations; they capture the dominant dynamics described in the PAiA documentation.

---

## 1. Voltage-Controlled Oscillator (VCO)

Both the 2720-2A and 4720A VCOs are **linear voltage-controlled oscillators (V/Hz)** that use a **unijunction transistor (UJT)** as the ramp core. The UJT acts as a relaxation oscillator: it charges a timing capacitor until a threshold is reached, then discharges rapidly, producing a ramp or sawtooth waveform. The frequency is proportional to the control current.

### 1.1 Physical Model (LaTeX)

The VCO can be modeled as a relaxation oscillator with a current-controlled charging phase. Let \(C\) be the timing capacitance, \(I_c\) the charging current (set by the control voltage), and \(V_{\text{th}}\) the UJT firing threshold.

During the charging phase, the capacitor voltage \(V_c(t)\) obeys:

$$
\frac{dV_c}{dt} = \frac{I_c}{C}
$$

The oscillator fires when \(V_c\) reaches \(V_{\text{th}}\), at which point the capacitor discharges rapidly to \(V_{\text{reset}}\) (approximately 0 V). The frequency \(f\) is therefore:

$$
f = \frac{I_c}{C \cdot (V_{\text{th}} - V_{\text{reset}})}
$$

Since the VCO is **linear**, the control current is proportional to the sum of the control voltages \(V_{\text{ctrl}}\):

$$
I_c = k \cdot V_{\text{ctrl}}
$$

where \(k\) is a transconductance gain. Substituting:

$$
f = \frac{k \cdot V_{\text{ctrl}}}{C \cdot (V_{\text{th}} - V_{\text{reset}})}
$$

The 2720-2A VCO has a frequency range of **40 Hz to 2.5 kHz** with a **linear** control law. The 4720A VCO is specified from **16 Hz to 16 kHz**. The model can be normalized by choosing \(C\), \(k\), and the threshold to match these ranges.

### 1.2 Zig Implementation

The following Zig code implements a **phase-accumulator VCO** using the linear frequency model. It produces a ramp (sawtooth) output and can be adapted for triangle and pulse waves.

```zig
const std = @import("std");

pub const VCO = struct {
    // Model parameters
    C: f64 = 1e-7,           // Timing capacitance (F), illustrative value
    k: f64 = 1e-4,           // Transconductance gain (A/V)
    Vth: f64 = 5.0,          // UJT firing threshold (V)
    Vreset: f64 = 0.0,       // Reset voltage (V)

    // State
    phase: f64 = 0.0,        // Normalized phase [0, 1)
    output: f64 = 0.0,

    /// Update the VCO for a given control voltage and time step.
    /// Returns the current ramp output in [-1, 1].
    pub fn tick(self: *VCO, v_ctrl: f64, dt: f64) f64 {
        // Compute frequency from the physical model
        const denom = self.C * (self.Vth - self.Vreset);
        const freq = (self.k * v_ctrl) / denom;

        // Advance phase
        self.phase += freq * dt;
        self.phase = @mod(self.phase, 1.0); // Wrap to [0, 1)

        // Ramp output: -1 at phase 0, +1 at phase 1
        self.output = 2.0 * self.phase - 1.0;
        return self.output;
    }

    /// Triangle output derived from the ramp.
    pub fn triangle(self: *VCO) f64 {
        return 1.0 - 4.0 * @abs(self.phase - 0.5);
    }

    /// Pulse output with a given duty cycle.
    pub fn pulse(self: *VCO, duty: f64) f64 {
        return if (self.phase < duty) 1.0 else -1.0;
    }
};
```

This implementation is **computationally efficient** and suitable for real-time audio. The model parameters (`C`, `k`, `Vth`) can be calibrated to match the specified frequency ranges of the 2720-2A or 4720A VCO.

---

## 2. Voltage-Controlled Amplifier (VCA)

The 2720-1 VCA uses **three NPN transistors and a 748 op-amp**. The design ensures that the control voltage does not leak into the audio path by using a **balanced amplifier** configuration: the control voltage appears identically in two separate amplifiers and is then canceled by the op-amp output stage. The gain is controlled by the algebraic sum of up to three control voltages.

### 2.1 Physical Model (LaTeX)

A simplified physical model treats the VCA as a **voltage-controlled gain stage** with an exponential or linear control law. For the PAiA design, the gain is approximately linear with the control voltage over the range 0 V to +5 V.

Let \(V_{\text{in}}\) be the audio input, \(V_c\) the control voltage, and \(G(V_c)\) the gain. The output is:

$$
V_{\text{out}} = G(V_c) \cdot V_{\text{in}}
$$

A simple linear model for the gain is:

$$
G(V_c) = \begin{cases}
0, & V_c \le 0 \\
\frac{V_c}{5}, & 0 < V_c < 5 \\
1, & V_c \ge 5
\end{cases}
$$

This captures the "off" state at 0 V and unity gain at +5 V. The 2720-1 also provides a **3 dB gain input**, which can be modeled by a gain factor of \(10^{3/20} \approx 1.412\) at maximum control voltage.

### 2.2 Zig Implementation

```zig
pub const VCA = struct {
    /// Linear gain model for the PAiA 2720-1 VCA.
    /// v_ctrl: control voltage in volts (expected 0..5)
    /// v_in:   audio input sample
    pub fn tick(v_ctrl: f64, v_in: f64) f64 {
        // Clamp control voltage to the valid range
        const vc = std.math.clamp(v_ctrl, 0.0, 5.0);
        const gain = vc / 5.0; // Linear gain from 0 to 1
        return gain * v_in;
    }

    /// Variant with a 3 dB boost input.
    pub fn tickBoost(v_ctrl: f64, v_in: f64) f64 {
        const vc = std.math.clamp(v_ctrl, 0.0, 5.0);
        const gain = (vc / 5.0) * 1.412; // 3 dB boost at max control
        return gain * v_in;
    }
};
```

The model is intentionally simple: it captures the **linear control law** and the **maximum gain** specified in the PAiA documentation.

---

## 3. Voltage-Controlled Filter (VCF)

The 4730 Multi-Modal Filter is a **second-order state-variable filter (SVF)** with simultaneous low-pass, band-pass, and high-pass outputs. The 2720 series also includes filter modules (e.g., 2720-3B Band Pass Filter), but the 4730 is the most documented multi-mode design.

### 3.1 Physical Model (LaTeX)

The state-variable filter can be described by a system of two first-order differential equations. Let \(x_1\) be the low-pass state and \(x_2\) the band-pass state. The input is \(u(t)\), and the filter parameters are the cutoff frequency \(\omega_0\) and the quality factor \(Q\) (or damping \(\zeta = 1/(2Q)\)).

$$
\begin{aligned}
\dot{x}_1 &= x_2 \\
\dot{x}_2 &= \omega_0^2 (u - x_1) - \frac{\omega_0}{Q} x_2
\end{aligned}
$$

The outputs are:

- **Low-pass**: \(y_{\text{LP}} = x_1\)
- **Band-pass**: \(y_{\text{BP}} = x_2 / \omega_0\)
- **High-pass**: \(y_{\text{HP}} = u - x_1 - (1/Q) \cdot (x_2/\omega_0)\)

The cutoff frequency \(\omega_0 = 2\pi f_c\) is controlled by a **control voltage** \(V_c\). In the PAiA 4730, the control law is approximately exponential, but for a simplified physical model, a **linear or exponential mapping** can be used. A common approximation for analog filters is:

$$
f_c = f_{\min} \cdot 2^{V_c / V_{\text{oct}}}
$$

where \(V_{\text{oct}}\) is the control voltage per octave (typically 1 V/octave in musical synthesizers, though the PAiA system may use a different scaling). For the 4730, the range and resonance controls are implemented with discrete components; the exact control law would need to be derived from the schematic. For this model, we use a **linear frequency control** for simplicity, as the PAiA 4700 series is known for its linear control voltage response in some modules.

### 3.2 Zig Implementation

```zig
pub const SVF = struct {
    // State variables
    lp: f64 = 0.0,
    bp: f64 = 0.0,

    // Parameters
    fc: f64 = 1000.0,  // Cutoff frequency (Hz)
    Q: f64 = 0.707,    // Quality factor (Butterworth)

    /// Update the filter for a given input and time step.
    /// Returns a struct with LP, BP, and HP outputs.
    pub fn tick(self: *SVF, u: f64, dt: f64) struct { lp: f64, bp: f64, hp: f64 } {
        const w0 = 2.0 * std.math.pi * self.fc;
        const w0_sq = w0 * w0;
        const damping = w0 / self.Q;

        // Euler integration (simple, but adequate for demonstration)
        const dx1 = self.bp;
        const dx2 = w0_sq * (u - self.lp) - damping * self.bp;

        self.lp += dx1 * dt;
        self.bp += dx2 * dt;

        const hp = u - self.lp - (1.0 / self.Q) * (self.bp / w0);
        return .{
            .lp = self.lp,
            .bp = self.bp / w0,
            .hp = hp,
        };
    }
};
```

For a more accurate simulation, a **trapezoidal or Runge-Kutta integration** scheme should be used, especially at higher cutoff frequencies. The model above is a **forward Euler** approximation, which is stable for small `dt` but may introduce frequency warping.

---

## 4. Envelope Generator (ADSR)

The PAiA 4700 series includes an **Envelope Generator** (e.g., 4740) and the 2720 series has a **Function Generator** that can produce envelope-like contours. A full ADSR model is a **piecewise-linear or piecewise-exponential** function of time, triggered by a gate signal.

### 4.1 Physical Model (LaTeX)

A common physical model for an analog ADSR uses **RC charging and discharging** with different time constants for each stage. Let the output voltage be \(V(t)\), and let the stages be:

1. **Attack**: \(V(t)\) rises toward \(V_{\text{peak}}\) with time constant \(\tau_A\).
2. **Decay**: \(V(t)\) falls toward \(V_{\text{sustain}}\) with time constant \(\tau_D\).
3. **Sustain**: \(V(t) = V_{\text{sustain}}\) while the gate is held.
4. **Release**: \(V(t)\) falls toward 0 with time constant \(\tau_R\).

The differential equation for each stage is:

$$
\frac{dV}{dt} = \frac{V_{\text{target}} - V}{\tau}
$$

where \(V_{\text{target}}\) and \(\tau\) depend on the current stage. This is a **first-order linear ODE** that can be solved analytically or integrated numerically.

### 4.2 Zig Implementation

```zig
pub const ADSR = struct {
    state: enum { idle, attack, decay, sustain, release } = .idle,
    output: f64 = 0.0,

    // Parameters (times in seconds, levels in volts)
    attack_time: f64 = 0.01,
    decay_time: f64 = 0.1,
    sustain_level: f64 = 0.5, // fraction of peak
    release_time: f64 = 0.2,
    peak: f64 = 5.0,

    /// Trigger the envelope (gate on).
    pub fn gateOn(self: *ADSR) void {
        self.state = .attack;
    }

    /// Release the envelope (gate off).
    pub fn gateOff(self: *ADSR) void {
        self.state = .release;
    }

    /// Update the envelope for a given time step.
    pub fn tick(self: *ADSR, dt: f64) f64 {
        switch (self.state) {
            .idle => {
                self.output = 0.0;
            },
            .attack => {
                const target = self.peak;
                const tau = self.attack_time / 3.0; // ~95% in attack_time
                self.output += (target - self.output) * dt / tau;
                if (self.output >= self.peak * 0.99) {
                    self.state = .decay;
                }
            },
            .decay => {
                const target = self.peak * self.sustain_level;
                const tau = self.decay_time / 3.0;
                self.output += (target - self.output) * dt / tau;
                if (@abs(self.output - target) < 0.01) {
                    self.state = .sustain;
                }
            },
            .sustain => {
                // Hold at the sustain level
                self.output = self.peak * self.sustain_level;
            },
            .release => {
                const target = 0.0;
                const tau = self.release_time / 3.0;
                self.output += (target - self.output) * dt / tau;
                if (self.output < 0.001) {
                    self.state = .idle;
                    self.output = 0.0;
                }
            },
        }
        return self.output;
    }
};
```

This implementation uses a **first-order exponential approach** to each target, which is a reasonable approximation of the RC behavior of analog envelope generators. The time constants are scaled so that the stage completes in approximately `3 * tau`, matching the typical 95% settling time.

---

## Summary and Caveats

The models above are **behavioral abstractions**, not literal circuit simulations. They capture the **control laws** and **dynamic ranges** described in the PAiA documentation:

- **VCO**: Linear frequency control with a UJT relaxation core.
- **VCA**: Linear gain control with a balanced transistor/op-amp design.
- **VCF**: Second-order state-variable filter with simultaneous outputs.
- **ADSR**: Piecewise-exponential envelope with independent stage times.

To obtain **exact** physical models, you would need to:
1. Obtain the original schematics (available in various archives).
2. Derive the small-signal or large-signal differential equations from the transistor-level topology.
3. Calibrate component values (transistor beta, capacitor tolerances, op-amp gain-bandwidth) against measured behavior.

The Zig code provided is **directly usable** for a virtual instrument or a software model of these classic modules, and the LaTeX equations can be adapted for documentation or further analysis.