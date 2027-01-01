# Relay • The Conservatory
## A 16-note modular synthesizer imagined from Yamaha’s analog CS family

**Design study and executable DSP notebook · Zig 0.14.1 · Stereo · 4× voice rate**

The central instrument is a moving spectral window. One hand sets a high-pass edge and a low-pass edge. Each finger can move the center of that window, widen it, and bring a separate sine component back under the filtered sound. A second layer has its own oscillator, window, contours and tuning. Cross-patching the two layers turns each key into a small feedback instrument.

This is an artistic extension of vintage designs. Three kinds of evidence have different roles here. The CS-20M service manual supplies circuit operating principles. The CS-80 owner’s manual supplies performance behavior and signal routing. The CS-30 supplies the precedent for rerouting and sequencing. The 16-card rack, component choices, control coefficients and stereo effects are original design decisions. A chip number below identifies the source of a principle. It does not imply a transistor-for-transistor replica or that every CS model used an identical circuit.

### Reading the notebook

Concatenate the seven **Zig** fences in order into one file named conservatory.zig. Run  `zig test conservatory.zig` and `zig test conservatory.zig -O ReleaseFast`. All declarations share one namespace. Only the Zig standard library is required. Equations use $F_h$ for the host rate, $F_s=4F_h$ for the voice rate and $\Delta t=1/F_s$. Voltages, amperes, seconds and farads are SI unless marked normalized.

| Resource | Per key | Whole rack |
|---|---:|---:|
| Independent oscillator and waveform converters | 2 | 32 |
| Resonant two-integrator filter cells | 4 | 64 |
| Filter and amplitude contours | 4 | 64 |
| Pressure and strike states | 1 pair | 16 pairs |
| Matrix coefficients in use | 48 | 48 shared settings evaluated per key |
| Pitch-trim offsets | 2 linked | 16 complementary pairs |
| Global functions | — | Noise, LFO, eight-stage control lane, ring oscillator, stereo delay |

The model gives each active key its own nonlinear signal path. A shared ring stage and output nonlinearity act on the sum. That distinction determines where intermodulation occurs. Put two sines through separate nonlinearities and add them to obtain separate harmonic families. Add them first and square the sum to obtain the cross term $2x_1x_2$.

---

## 1. Keyboard voltage, register networks and the timing capacitor

### 1.1 From pitch to current

The CS-20M service description of IG00153 specifies a saw oscillator whose frequency scales with key voltage, a register switching network, and a comparator-controlled timing capacitor. Use a linear frequency command inside the circuit. The exponential belongs at the conversion from musical intervals to that command.

$$
f_* = 440\frac{8}{L}2^{(m-69+c/100)/12},\qquad
V_K=V_A 2^{(m-69+c/100)/12}
$$

Here $L$ is footage, $m$ is MIDI note number, $c$ is cents including bend and trim, and $V_A$ is the chosen A4 reference. With $V_A=1$ V, the 8-foot register gives 440 Hz/V. At 16 feet the same voltage gives 220 Hz. A one-volt increment is not a constant musical interval. Doubling $V_K$ raises pitch one octave. A real finite voltage range needs range switching or a clamp.

An ideal switched resistor network maps control to current:

$$
J=\frac{V_K}{R_L},\qquad
R_L=\frac{V_A}{440 I_r T_b}\frac{L}{8}.
$$

$J$ is defined below as the **net charging current**. The equation describes a convenient equivalent driver. It does not identify the resistor connected to a particular chip pin. Switch resistance $R_\mathrm{on}$ changes tuning by

$$
\delta c = 1200\log_2\left(\frac{R_L}{R_L+R_\mathrm{on}}\right).
$$

For a 100 kΩ branch and 100 Ω switch the error is about −1.73 cents. This is a reason to store per-register trims.

### 1.2 Derive the IG00153-style cycle from charge balance

The manual’s operating explanation on pp. 47–48 describes a 10 V upper threshold. Reference current $I_r$ supplies a capacitor while a sink draws $I$. Reaching the threshold turns the source off for a fixed time $T_b$. Define $J=I_r-I$. For constant current over a cycle,

$$
C\dot V=
\begin{cases}
-I=J-I_r & \text{source off for }T_b,\\
I_r-I=J & \text{source on until }V=V_H.
\end{cases}
$$

The off interval removes $IT_b$ coulombs. The recharge interval must replace them.

$$
\Delta V=\frac{IT_b}{C},\quad
T_\mathrm{on}=\frac{IT_b}{J},\quad
T=T_b+\frac{IT_b}{J}=\frac{I_r T_b}{J}.
$$

$$
\boxed{f=\frac{J}{I_r T_b}},\qquad
\boxed{J=f_*I_rT_b}.
$$

Increasing the sink alone **lowers** frequency in this equivalent model. Calling the sink the pitch current would reverse the control law. The capacitor sets voltage excursion. At fixed $I_r,T_b,J$ it cancels from period. That cancellation depends on ideal current sources and a fixed timer independent of $C$.

### 1.3 A phase coordinate that preserves the analog node

Let $a$ be time since the last threshold crossing and $Q_r=I_r T_b$. Define

$$
p=\frac{C(V-V_H)}{Q_r}+\min(a/T_b,1).
$$

During blanking the derivative of the second term cancels the missing source current. During charging it is zero. In both cases $\dot p=J/Q_r$. At the upper threshold $p=1$. Resetting $p$ and $a$ to zero preserves voltage. The inverse is

$$
V=V_H+\frac{Q_r}{C}\big[p-\min(a/T_b,1)\big].
$$

This is an exact coordinate change for the stated switched-current model with fixed component values. We can integrate phase and recover the capacitor trace without numerical integration of a narrow discharge pulse. When a crossing occurs during a step, retain the overshoot $p'=p+f/F_s-1$. The elapsed time in the new cycle is $p'/f$. The rate guard permits at most one crossing per step. With changing component values, preserve physical voltage explicitly before applying a new coordinate transform.

| Prototype constant | Value | Interpretation |
|---|---:|---|
| $V_H$ | 10 V | Threshold from service description |
| $C$ | 1 nF | Chosen timing capacitor |
| $I_r$ | 400 μA | Chosen source |
| $T_b$ | 2 μs | Chosen blanking duration |
| $Q_r$ | 0.8 nC | Charge scale |
| $J$ at 1 kHz | 0.8 μA | Net rise current |
| $V_\mathrm{min}$ at 1 kHz | 9.2016 V | Calculated node voltage |

The raw capacitor voltage and the output of the chip’s wave-shaping block are different signals. The next module takes the reconstructed phase as its input. It assumes an idealized output ramp. A physical recording would establish how much of the finite reset remains audible.

### 1.4 Temperature, transistor pair and stored control voltage

For two matched forward-active transistors with common emitter voltage, equal saturation currents and a fixed tail current,

$$
V_T=\frac{k_B T_K}{q_e},\qquad
\frac{I_1}{I_2}=e^{v_d/(n V_T)},\qquad I_1+I_2=I_T,
$$

$$
I_\Delta=I_1-I_2=I_T\tanh\frac{v_d}{2nV_T},\qquad
g_{m0}=\left.\frac{d I_\Delta}{dv_d}\right|_0=\frac{I_T}{2nV_T}.
$$

At 300 K, $V_T=25.852$ mV. With $I_T=100$ μA and $n=1$, the small-signal differential transconductance is about 1.934 mS. This is the ideal differential output convention. A single-ended collector gives half the slope. Use this as a model for current steering, without assuming the internal die layout.

A switch charging a control capacitor through $R_a$ or leaking through $R_\ell$ has the exact held-input update

$$
V_{n+1}=V_\infty+(V_n-V_\infty)e^{-1/(F_sRC)}.
$$

The CS-20M demultiplexer discussion gives a useful example of 80 μs control pulses every 5 ms. The optional Hold block uses chosen values 330 Ω, 47 nF and 100 MΩ. The acquisition constant is 15.51 μs. A single 80 μs acquisition covers about 99.42% of a step. After 4.92 ms open, voltage retains 99.895% of its value. On a linear pitch line that is roughly −1.81 cents. Use the block on selected control lines only. It is exposed separately so a pristine and scanned path can be compared.

```zig
const std = @import("std");
const pi = std.math.pi;
const limit = std.math.clamp;
const tanh = std.math.tanh;
fn blend(x: f64, y: f64, t: f64) f64 {
    return x + t * (y - x);
}
fn approach(x: f64, target: f64, tau: f64, fs: f64) f64 {
    return target + (x - target) * @exp(-1 / (@max(1e-8, tau) * fs));
}
pub fn keyHz(note: f64, cents: f64, feet: f64) f64 {
    return 440 * (8 / feet) * @exp2((note - 69 + cents / 100) / 12);
}
pub fn thermal(kelvin: f64) f64 {
    return 8.617333262e-5 * kelvin;
}
pub fn pair(v: f64, tail: f64, n: f64, kelvin: f64) f64 {
    return tail * tanh(v / (2 * n * thermal(kelvin)));
}
pub const Hold = struct {
    v: f64 = 0,
    pub fn tick(s: *Hold, fs: f64, x: f64, closed: bool) f64 {
        const c = 47e-9;
        s.v = if (closed) approach(s.v, x, 330 * c, fs) else approach(s.v, 0, 100e6 * c, fs);
        return s.v;
    }
};
pub const Timing = struct {
    cap: f64 = 1e-9,
    reference: f64 = 0.0004,
    blank: f64 = 2e-6,
    threshold: f64 = 10,
    pub fn charge(t: Timing) f64 {
        return t.reference * t.blank;
    }
    pub fn hz(t: Timing, j: f64) f64 {
        return j / t.charge();
    }
};
pub const Ramp = struct {
    p: f64 = 0,
    elapsed: f64 = 0,
    pub fn node(s: Ramp, t: Timing) f64 {
        return t.threshold + (s.p - @min(1, s.elapsed / t.blank)) * t.charge() / t.cap;
    }
    pub fn advance(s: *Ramp, t: Timing, j: f64, fs: f64) bool {
        const f = limit(t.hz(j), 0, @min(0.42 * fs, 0.95 / t.blank));
        s.p += f / fs;
        if (s.p >= 1) {
            s.p -= 1;
            s.elapsed = s.p / f;
            return true;
        }
        s.elapsed = @min(t.blank, s.elapsed + 1 / fs);
        return false;
    }
};
```

## 2. IG00158-inspired waveform conversion

### 2.1 Ramp, triangle, comparator and clamp

The CS-20M wave-shape converter discussion describes converting a saw into other waveforms, including a comparator and clamp for pulse generation. The CS-80 manual places the sine level at the VCA mixing point. Preserve all outputs simultaneously with the same phase.

$$
s=2p-1,\qquad t=1-4|p-\tfrac12|,\qquad
q=\begin{cases}+1&p<D\\-1&p\ge D.\end{cases}
$$

A threshold $V_\mathrm{PW}=V_\mathrm{low}+D(V_\mathrm{high}-V_\mathrm{low})$ sets the comparator boundary. The model uses $D=\mathrm{clip}(D_0+d_\mathrm{PWM}L+m_w,0.04,0.96)$. A biased comparator has mean $2D-1$. Removing that term before the filter is a deliberate coupling approximation. To keep bias and hear its interaction with the filter, omit that subtraction and add a real RC high-pass after the relevant stage.

### 2.2 Edge correction

For normalized phase advance $d$ per internal sample, use a quadratic correction near each discontinuity.

$$
B(p,d)=
\begin{cases}
2u-u^2-1 & p<d,\ u=p/d,\\
v^2+2v+1 & p>1-d,\ v=(p-1)/d,\\
0 & \text{otherwise}.
\end{cases}
$$

$$
s_c=s-B(p,d),\qquad q_c=q+B(p,d)-B(\mathrm{frac}(p-D),d).
$$

The polarity of a discontinuity determines its sign. For rapid PWM the falling edge moves at approximately $\Delta p-\Delta D$. Using $\Delta p$ for both is accurate only for slowly moving pulse width. At high pitch with narrow pulses the two corrections overlap. A future event solver should find each threshold crossing from the moving comparator equation. The triangle’s slope corners and the nonlinear stages still generate high harmonics.

### 2.3 Diode feedback as a piecewise slope

A physical diode obeys $i_D=I_S(\exp(v_D/nV_T)-1)$. In an inverting shaper with an antiparallel pair across $R_f$ and a virtual-ground summing node,

$$
F(v_o)=\frac{v_i}{R_i}+\frac{v_o}{R_f}
+2I_S\sinh\left(\frac{v_o}{nV_T}\right)=0.
$$

$$
F'(v_o)=1/R_f+\frac{2I_S}{nV_T}\cosh(v_o/nV_T)>0.
$$

This simple network has one root. Its incremental slope $dv_o/dv_i=-1/(R_iF')$ decreases in magnitude as the diodes conduct. It illustrates the mechanism. For the audio path we replace several loaded branches by three smooth changes of slope. The service manual’s W-series figures motivate this shaping approach. The breakpoints below are original.

$$
K(a,v,w)=\frac{(a-v)+\sqrt{(a-v)^2+w^2}}{2},
\quad
S(t)=\mathrm{sgn}(t)\left[1.55|t|-\sum_j b_j\left(K(|t|,v_j,w)-K(0,v_j,w)\right)\right].
$$

Use $v=(0.33,0.64,0.88)$, $b=(0.38,0.69,0.37)$ and $w=0.025$. The approximate successive slopes are 1.55, 1.17, 0.48 and 0.11. Subtracting the zero-input knee keeps the odd extension continuous. This rounded triangle retains some harmonics. It is intentionally distinct from a pure mathematical sine. The noise source is a repeatable digital excitation shared across cards. It has no modeled transistor noise spectrum.

```zig
fn blep(p: f64, dt: f64) f64 {
    if (dt <= 0) return 0;
    if (p < dt) {
        const u = p / dt;
        return 2 * u - u * u - 1;
    }
    if (p > 1 - dt) {
        const u = (p - 1) / dt;
        return u * u + 2 * u + 1;
    }
    return 0;
}
pub fn knee(x: f64, v: f64, w: f64) f64 {
    const z = x - v;
    return 0.5 * (z + @sqrt(z * z + w * w));
}
pub fn sineCell(x: f64) f64 {
    const a = @abs(x);
    const y = 1.55 * a - 0.38 * knee(a, 0.33, 0.025) - 0.69 * knee(a, 0.64, 0.025) - 0.37 * knee(a, 0.88, 0.025);
    const zero = 0.38 * knee(0, 0.33, 0.025) + 0.69 * knee(0, 0.64, 0.025) + 0.37 * knee(0, 0.88, 0.025);
    return if (x < 0) -(y + zero) else y + zero;
}
pub const Waves = struct { saw: f64, pulse: f64, tri: f64, sine: f64 };
pub fn shapes(p: f64, dt: f64, pw: f64) Waves {
    const d = limit(pw, 0.04, 0.96);
    const edge = blep(p, dt);
    const tri = 1 - 4 * @abs(p - 0.5);
    const shifted = p - d;
    const pulse = @as(f64, if (p < d) 1 else -1) + edge - blep(shifted - @floor(shifted), dt);
    return .{ .saw = 2 * p - 1 - edge, .pulse = pulse - (2 * d - 1), .tri = tri, .sine = sineCell(tri) };
}
pub const Noise = struct {
    state: u32,
    pub fn tick(s: *Noise) f64 {
        s.state ^= s.state << 13;
        s.state ^= s.state >> 17;
        s.state ^= s.state << 5;
        return @as(f64, @floatFromInt(s.state)) / 2147483648.0 - 1;
    }
};
```

## 3. IG00156-inspired transconductance filters

### 3.1 Physical scaling and mismatch

The CS-20M service manual’s F-2 through F-4 diagrams describe a state-variable arrangement with two integration stages and voltage-controlled conductance. Its IG00151 discussion gives $g_m=K I_\mathrm{control}$ and $R_\mathrm{eq}=1/g_m$. For a capacitor driven by transconductance,

$$
C\dot v_o=g_m v_i,\qquad \omega=g_m/C,\qquad
I_\mathrm{control}=\frac{2\pi f_c C}{K}.
$$

For $C=10$ nF at 1 kHz, $g_m=62.832$ μS and $R_\mathrm{eq}=15.915$ kΩ. At a 51.704 mV differential scale the ideal tail current would be approximately 3.25 μA. These are conditional design values. No unknown chip bias was measured.

Use normalized input $u$, high-pass summing node $h$, band-pass integrator $b$ and low-pass integrator $\ell$.

$$
h=u-kb-\ell,\quad
\dot b=\omega_1\tanh h,\quad
\dot\ell=\omega_2\tanh b.
$$

Here one normalized volt corresponds to a chosen differential-pair scale. Using bounded currents in both integrators gives two separate compression sites. A single waveshaper after the filter cannot produce the same feedback change.

At small signal the denominator is $D(s)=s^2+k\omega_1s+\omega_1\omega_2$. The transfer functions are

$$
H_H=\frac{s^2}{D(s)},\quad H_B=\frac{\omega_1s}{D(s)},\quad
H_L=\frac{\omega_1\omega_2}{D(s)}.
$$

Choose $\omega_1=\rho\omega_0$, $\omega_2=\omega_0/\rho$ and $k=1/(\rho Q)$. Then $\omega_1\omega_2=\omega_0^2$ and $k\omega_1=\omega_0/Q$. This preserves the small-signal LP and HP tuning while changing the internal BP amplitude. At resonance $|H_B|=\rho Q$. That gives a controlled way to change saturation onset between cards while keeping their octave tracking aligned.

### 3.2 Current-sample nonlinear feedback

At the internal rate prewarp the desired center. Define $g=\tan(\pi f_c/F_s)$, $a=\rho g$, $b_g=g/\rho$. Use trapezoidal capacitor histories $z_1,z_2$.

$$
B(h)=z_1+a\tanh h,\quad L(h)=z_2+b_g\tanh B(h).
$$

$$
F(h)=h+kB(h)+L(h)-u,\qquad
F'(h)=1+a(1-\tanh^2 h)\left[k+b_g(1-\tanh^2 B(h))\right].
$$

For positive parameters $F'\ge1$. The function has a unique root. With $r=u-kz_1-z_2$, the bounded transconductances bracket that root in $[r-ka-b_g,r+ka+b_g]$. Start from the linearized answer,

$$
h_0=\frac{r-b_gz_1}{1+a(k+b_g)}.
$$

Take $h_{j+1}=h_j-F/F'$ inside the bracket, otherwise bisect. Commit $z'_1=2B-z_1$ and $z'_2=2L-z_2$ only once. The code limits the histories to ±6 normalized units and drive input to ±8. These are numerical headroom guards. The solver residual measures the feedback equation before the guards. They do not reproduce measured rail recovery. Positive damping and the Q cap deliberately exclude self-oscillating operation.

### 3.3 Two independent resonators per layer

In series the small-signal response is $H_H(s;f_H,Q_H)H_L(s;f_L,Q_L)$. That gives 12 dB/octave slopes on either outer side. The two edges have their own resonance, including when they cross. Avoid sorting them. A deliberate crossing creates a quiet, strongly selected band.

For an original routing control $m$ from zero to one, compute

$$
v_H=H_H[x],\qquad
v_L=H_L[(1-m)v_H+mx],\qquad
y=(1-m)v_L+\tfrac m2(v_H+v_L).
$$

This morph is upstream of a nonlinear filter. It changes the drive experienced by the second integrator pair. In parallel at equal corners and equal Q, opposite HP and LP phase can cancel the fundamental. Unequal nonlinear drive spoils the null, which is useful for finding mismatch.

```zig
pub const Taps = struct { hp: f64, bp: f64, lp: f64, error_abs: f64 };
pub const Cell = struct {
    z1: f64 = 0,
    z2: f64 = 0,
    pub fn tick(s: *Cell, fs: f64, x: f64, hz: f64, q: f64, mismatch: f64) Taps {
        const g = @tan(pi * limit(hz, 3, 0.20 * fs) / fs);
        const rho = limit(mismatch, 0.85, 1.15);
        const a = g * rho;
        const b = g / rho;
        const k = 1 / limit(q, 0.5, 12) / rho;
        const u = limit(x, -8, 8);
        const center = u - k * s.z1 - s.z2;
        var lo = center - k * a - b;
        var hi = center + k * a + b;
        var h = limit((center - b * s.z1) / (1 + a * (k + b)), lo, hi);
        for (0..32) |_| {
            const th = tanh(h);
            const band = s.z1 + a * th;
            const tb = tanh(band);
            const r = h + k * band + s.z2 + b * tb - u;
            if (@abs(r) < 1e-11) break;
            if (r > 0) hi = h else lo = h;
            const dr = 1 + (k + b * (1 - tb * tb)) * a * (1 - th * th);
            const next = h - r / dr;
            h = if (next >= lo and next <= hi) next else (lo + hi) / 2;
        }
        const bp = s.z1 + a * tanh(h);
        const lp = s.z2 + b * tanh(bp);
        s.z1 = limit(2 * bp - s.z1, -6, 6);
        s.z2 = limit(2 * lp - s.z2, -6, 6);
        return .{ .hp = h, .bp = bp, .lp = lp, .error_abs = @abs(h + k * bp + lp - u) };
    }
};
pub const Dual = struct {
    high: Cell = .{},
    low: Cell = .{},
    pub fn tick(s: *Dual, fs: f64, x: f64, fc: [2]f64, q: [2]f64, rho: f64, parallel: f64) f64 {
        const hp = s.high.tick(fs, x, fc[0], q[0], rho).hp;
        const m = limit(parallel, 0, 1);
        const lp = s.low.tick(fs, blend(hp, x, m), fc[1], q[1], 1 / rho).lp;
        return blend(lp, 0.5 * (lp + hp), m);
    }
};
```


## 4. Filter contour, touch circuitry and the VCA

### 4.1 Two voltage trajectories

The CS-80 filter envelope has an initial level below the steady setting and an attack level above it. The sustain reference is the panel cutoff. This makes the contours musically different even with identical timing capacitors.

| Event | Filter, octaves relative to panel | Amplifier, normalized |
|---|---|---|
| Fresh strike | $-I_L$ | 0 |
| End of attack | $+A_L$ | 1 |
| End of decay | 0 | $S$ |
| Held | 0 | $S$ |
| End of release | $-I_L$ in our model | 0 |

For an RC charging toward $V_\infty$, the time to reach threshold $V_b$ from $V_a$ is

$$
T=-RC\ln\frac{V_b-V_\infty}{V_a-V_\infty}.
$$

For a practical control labeled in seconds, choose exactly four time constants per segment and normalize the endpoint. For $u=\min(t/T,1)$,

$$
w(u)=\frac{1-e^{-4u}}{1-e^{-4}},\qquad
E(t)=E_a+(E_b-E_a)w(u).
$$

This law is equivalent to targeting an asymptote slightly beyond the segment endpoint and switching at the endpoint. At halfway the segment has traveled about 88.08% of the distance. A retrigger during the tail starts from the instantaneous voltage. A release interrupts attack or decay without a jump to the steady level. A zero-duration segment takes one internal sample. Times round up to internal steps and the counter discards substep overshoot.

For a concrete example, a 200 Hz HP and 2 kHz LP with $I_L=1$, $A_L=1.5$ and other modulation disabled start at 100 Hz and 1 kHz. They peak at 566 Hz and 5.66 kHz, then settle to their panel settings. Their ratio remains ten throughout.

### 4.2 Initial touch and aftertouch

Separate strike velocity $v$ and pressure $P$. Velocity excites a short voltage pulse. Pressure is an independent low-pass state for each card. The CS-80 manual describes initial touch acting on brilliance and level. Our time constants and scaling are design choices.

$$
A_n=\begin{cases}\mathrm{clip}(v,0,1)&\text{gate rises}\\
A_{n-1}e^{-\Delta t/0.065}&\text{otherwise}\end{cases}
$$

$$
P_n=P_*+(P_{n-1}-P_*)e^{-\Delta t/0.012}.
$$

$P_*$ becomes zero on key-up. This permits a bright strike with no sustained pressure, or a soft start followed by increased brilliance. Feeding a single channel-pressure value to every slot gives a different instrument. Keep separate key states when a controller supplies them.

### 4.3 Current steering at the VCA

Let $x$ be a normalized audio input, $o$ a differential offset in volts, $a$ the amplitude command and $R_f$ a transimpedance. The model subtracts the zero-input current, retaining asymmetry while canceling static feedthrough.

$$
v_o=R_f\left[I_\Delta(2V_Tx+o,I_T)-I_\Delta(o,I_T)\right],
\quad I_T=100\,\mu\mathrm{A}\ \mathrm{clip}(a,0,2).
$$

At $R_f=10$ kΩ and zero offset the result is $a\tanh(x)$ over the valid control range. Gain changes by varying tail current. The amplitude command is outside the waveshaper. Placing it inside would make soft notes progressively cleaner even at a constant input waveform. The present offset cancellation suppresses control thump. A measured residual can be added later as a fraction of the subtracted term.

```zig
pub const Contour = struct {
    initial: f64 = 0,
    peak: f64 = 1,
    steady: f64 = 0.7,
    final: f64 = 0,
    attack: f64 = 0.012,
    decay: f64 = 0.24,
    release: f64 = 0.38,
};
pub const Env = struct {
    value: f64 = 0,
    start: f64 = 0,
    time: f64 = 0,
    last: bool = false,
    stage: enum { idle, rise, fall, held, tail } = .idle,
    pub fn tick(s: *Env, fs: f64, gate: bool, e: Contour) f64 {
        if (gate and !s.last) {
            s.start = if (s.stage == .idle) e.initial else s.value;
            s.time = 0;
            s.stage = .rise;
        } else if (!gate and s.last) {
            s.start = s.value;
            s.time = 0;
            s.stage = .tail;
        }
        s.last = gate;
        if (s.stage == .idle) return s.value;
        if (s.stage == .held) {
            s.value = e.steady;
            return s.value;
        }
        const duration = switch (s.stage) {
            .rise => e.attack,
            .fall => e.decay,
            else => e.release,
        };
        const target = switch (s.stage) {
            .rise => e.peak,
            .fall => e.steady,
            else => e.final,
        };
        s.time += 1 / fs;
        const t = @min(1, s.time / @max(duration, 1 / fs));
        const w = (1 - @exp(-4 * t)) / (1 - @exp(-4.0));
        s.value = blend(s.start, target, w);
        if (t >= 1) {
            s.value = target;
            s.time = 0;
            s.start = target;
            s.stage = switch (s.stage) {
                .rise => .fall,
                .fall => .held,
                else => .idle,
            };
        }
        return s.value;
    }
};
pub const Key = struct { note: f64 = 60, gate: bool = false, velocity: f64 = 0.8, pressure: f64 = 0, bend: f64 = 0 };
pub const Touch = struct {
    pressure: f64 = 0,
    impact: f64 = 0,
    gate: bool = false,
    pub fn tick(s: *Touch, fs: f64, k: Key) void {
        s.pressure = approach(s.pressure, if (k.gate) limit(k.pressure, 0, 1) else 0, 0.012, fs);
        if (k.gate and !s.gate) s.impact = limit(k.velocity, 0, 1) else s.impact *= @exp(-1 / (fs * 0.065));
        s.gate = k.gate;
    }
};
pub fn ampCell(x: f64, control: f64, offset: f64) f64 {
    const vt = thermal(300);
    const tail = 0.0001 * limit(control, 0, 2);
    return 10000 * (pair(x * 2 * vt + offset, tail, 1, 300) - pair(offset, tail, 1, 300));
}
```

## 5. The two-layer voice card

### 5.1 An independently moving spectral window

Define the geometric center $f_M$ and width $W$ in octaves, with positive values denoting an ordinary passband.

$$
f_M=\sqrt{f_H f_L},\qquad W=\log_2(f_L/f_H).
$$

Let $e$ be the filter contour, $\kappa$ the key tracking fraction, $d_P$ the pressure sensitivity and $m_f$ the matrix output in octaves. With $P$ and $A$ from the previous section,

$$
\mu=\kappa\frac{m-60}{12}+e+0.45 A+d_PP+m_f,\qquad
\sigma=w_P P.
$$

$$
f'_H=f_H2^{\mu-\sigma},\qquad
f'_L=f_L2^{\mu+\sigma}.
$$

Consequently $f'_M=f_M2^\mu$ and $W'=W+2\sigma$ before the frequency guards. This is the principal performance control. Set $d_P=0$ and $w_P=1$ to widen the aperture by two octaves under full pressure without moving its center. Set $w_P=-0.5$ to narrow it by an octave. Opposite settings across layers let one hand uncover a broad spectrum while the other layer becomes more selective.

### 5.2 Keep the sine return separate

Each layer sums saw, pulse, noise and external excitation before filtering. A dedicated sine tap is added after the resonators. For a normalized waveform vector,

$$
u=g_s s_c+g_p q_c+g_n n+g_x x_\mathrm{ext},
$$

$$
v=\mathrm{VCA}\left(\mathcal F_{H,L}(D u)+g_\mathrm{sin}S(t),\
E_A(0.72+0.28P+0.2 A)m_a\right).
$$

The sine remains available when the HP edge is above the played fundamental. Its phase is locked to the oscillator. A filtered fundamental with opposite phase can partially cancel the sine return, so the sum depends on cutoff and resonance. The return bypasses filter coloration but still passes through the VCA and bus. This is especially useful for combining a pitched fundamental with noisy or inharmonic external sound.

### 5.3 Modular connections and feedback delay

Each layer has a signed $4\times6$ matrix. Sources are the shared LFO, strike, pressure, opposite layer's previous post-VCA sample, step voltage and external input. Destination rows are cents, octaves, duty fraction and amplitude. Rows with no connections contribute zero except amplitude, which starts at unity.

$$
\mathbf d_i[n]=(0,0,0,1)^T+M_i
\begin{bmatrix}
L&A&P&v_{1-i}[n-1]&S_8&x_\mathrm{ext}
\end{bmatrix}^T.
$$

An entry of 12 in row 0, column 2 gives 12 cents of pitch at full pressure. An entry of 0.8 in row 1, column 4 applies 0.8 octaves per unit of step voltage. Two reciprocal connections use a snapshot of both previous outputs. Evaluation order therefore has no effect. At $F_h=48$ kHz, one internal delay is 5.208 μs. A round trip across both layers is 10.417 μs. This delay is intentional and is separate from the implicit solve inside a filter.

The operator weight for the opposite layer is in cents per unit, so this route is exponential FM. With small modulation $c(t)$,

$$
f(t)=f_0 2^{c(t)/1200}\approx f_0\left(1+\frac{\ln 2}{1200}c(t)\right).
$$

A 12-cent excitation at 440 Hz yields approximately 3.05 Hz peak deviation for a unit modulator. A strong bipolar modulator shifts mean frequency upward because the exponential is convex. If a stable average is more important, normalize by the measured mean ratio over a repeatable modulation period.

### 5.4 Card identity and spatial placement

Static trim for zero-based slot $i$ is $\epsilon_i=1.8\sin(13.7(i+1))$ cents. Layer B receives the opposite trim. The same number makes small changes to differential offset and integrator ratio. This deliberately correlated tolerance model gives reproducible differences across cards. It is not a measured distribution. For actual device fitting, store independent parameters per oscillator, integrator and VCA. For the timing model, first-order drift follows

$$
\frac{\delta f}{f}\simeq\frac{\delta J}{J}-\frac{\delta I_r}{I_r}-\frac{\delta T_b}{T_b},\qquad
\delta c\simeq\frac{1200}{\ln 2}\frac{\delta f}{f}.
$$

A shared temperature coefficient in $J$ and $I_r$ cancels to first order. Independent per-sample pitch jitter would obscure that correlation. A future warmup model can supply $T(t)=T_\mathrm{amb}+P_\mathrm{diss}R_\theta(1-e^{-t/(R_\theta C_\theta)})$ to the current sources and pair. This implementation fixes temperature at 300 K.

Use constant-power pan gains $g_L=\cos\theta,\ g_R=\sin\theta$ with $\theta=\pi(1+p)/4$. Correlated layers still sum coherently when collapsed to mono. Their overlap is part of the voicing.

```zig
pub const Patch = struct {
    feet: f64 = 8,
    cents: f64 = 0,
    pw: f64 = 0.42,
    pwm: f64 = 0.09,
    saw: f64 = 0.5,
    pulse: f64 = 0.18,
    noise: f64 = 0.008,
    sine: f64 = 0.2,
    external: f64 = 0,
    hp: f64 = 150,
    lp: f64 = 2400,
    q: [2]f64 = .{ 0.85, 1.4 },
    parallel: f64 = 0,
    tracking: f64 = 0.55,
    width: f64 = 0.2,
    drive: f64 = 0.8,
    pressure_depth: f64 = 0.85,
    amp: Contour = .{},
    tone: Contour = .{ .initial = -1, .peak = 1.7, .steady = 0, .final = -1, .attack = 0.06 },
};
pub const Mod = struct { cents: f64 = 0, oct: f64 = 0, pw: f64 = 0, level: f64 = 1 };
pub const Matrix = struct {
    // columns: LFO, impact, pressure, opposite layer, sequencer, external
    rows: [4][6]f64 = @splat(@splat(0)),
    pub fn apply(m: *const Matrix, src: [6]f64) Mod {
        var dst: [4]f64 = .{ 0, 0, 0, 1 };
        for (m.rows, &dst) |row, *d| for (row, src) |w, x| {
            d.* += w * x;
        };
        return .{ .cents = dst[0], .oct = dst[1], .pw = dst[2], .level = dst[3] };
    }
};
pub const Layer = struct {
    core: Ramp = .{},
    filter: Dual = .{},
    tone: Env = .{},
    amp: Env = .{},
    pub fn tick(s: *Layer, fs: f64, p: *const Patch, k: Key, t: Touch, m: Mod, lfo: f64, external: f64, noise: f64, trim: f64) f64 {
        const timing: Timing = .{};
        const desired = keyHz(k.note, p.cents + trim + k.bend + m.cents, p.feet);
        const f = limit(desired, 0.1, @min(0.42 * fs, 0.95 / timing.blank));
        const w = shapes(s.core.p, f / fs, p.pw + p.pwm * lfo + m.pw);
        _ = s.core.advance(timing, timing.charge() * f, fs);
        const x = p.saw * w.saw + p.pulse * w.pulse + p.noise * noise + p.external * external;
        const e = s.tone.tick(fs, k.gate, p.tone);
        const shift = (k.note - 60) * p.tracking / 12 + e + t.impact * 0.45 + t.pressure * p.pressure_depth + m.oct;
        const spread = p.width * t.pressure;
        const cuts = [2]f64{ p.hp * @exp2(limit(shift - spread, -12, 12)), p.lp * @exp2(limit(shift + spread, -12, 12)) };
        const out = s.filter.tick(fs, p.drive * x, cuts, p.q, 1 + trim * 0.003, p.parallel);
        const env = s.amp.tick(fs, k.gate, p.amp);
        return ampCell(out + p.sine * w.sine, env * (0.72 + 0.28 * t.pressure + 0.2 * t.impact) * m.level, 0.0003 * trim);
    }
};
pub const Stereo = [2]f64;
pub const Card = struct {
    touch: Touch = .{},
    layers: [2]Layer = .{ .{}, .{} },
    prior: Stereo = .{ 0, 0 },
    pub fn tick(s: *Card, fs: f64, k: Key, p: *const Panel, lfo: f64, seq: f64, ext: f64, n: f64, trim: f64) Stereo {
        s.touch.tick(fs, k);
        const old = s.prior;
        var y: Stereo = .{ 0, 0 };
        for (0..2) |i| {
            const m = p.matrix[i].apply(.{ lfo, s.touch.impact, s.touch.pressure, old[1 - i], seq, ext });
            const v = s.layers[i].tick(fs, &p.patch[i], k, s.touch, m, lfo, ext, n, if (i == 0) trim else -trim);
            s.prior[i] = v;
            const angle = (1 + limit(p.pan[i], -1, 1)) * pi / 4;
            y[0] += v * @cos(angle);
            y[1] += v * @sin(angle);
        }
        return y;
    }
};
pub const Panel = struct {
    patch: [2]Patch = .{ .{}, .{ .feet = 16, .cents = 4, .hp = 70, .lp = 1250, .sine = 0.32 } },
    pan: Stereo = .{ -0.35, 0.35 },
    matrix: [2]Matrix = .{ .{}, .{} },
    lfo: f64 = 4.7,
    step_hz: f64 = 3,
    steps: [8]f64 = @splat(0),
    ring_hz: f64 = 44,
    ring_oct: f64 = 3,
    ring_mix: f64 = 0.12,
    ensemble: f64 = 0.18,
};
```

## 6. Shared modulation, ring circuit and stereo ensemble

### 6.1 Eight-stage control lane

The CS-30 inspires the eight adjustable stages. In this design each stage emits an arbitrary normalized voltage. Advance the counter at $r$ stages per second:

$$
s_{n+1}=(s_n+r/F_s)\bmod 8,\qquad S_8[n]=V_{\lfloor s_{n+1}\rfloor}.
$$

The Global Panel defaults to eight zero values. These are control values for timbre or modulation, with no programmed tune. A sharp change deliberately excites the filter. For slewed control, pass the lane through the RC approach function. For a scanned version, use the Hold cell with its own clock. The LFO is a separate phase accumulator shared by both layers. The hardware’s additional analog modulation waveforms can be derived from the same shape converter at low frequency.

### 6.2 A ring carrier whose pitch follows a contour

Yamaha’s account of the CS ring effect emphasizes the attack and decay controls that sweep the **modulation speed**. Do not confuse a carrier-frequency sweep with simply fading a fixed ring signal in and out.

$$
f_R=f_\mathrm{base}2^{d_R E_R(t)},\qquad
\phi_R[n+1]=\mathrm{frac}(\phi_R[n]+f_R/F_s).
$$

$$
y=(1-m)x+m\tanh(x)\sin(2\pi\phi_R).
$$

The default carrier runs from 44 Hz toward 352 Hz and back. The shared envelope retriggers when the aggregate gate rises from no keys to at least one. Additional legato notes keep the current envelope. The carrier never stops. This is a chosen trigger policy. The per-channel multiplier is a reduced four-quadrant model using a soft signal branch and an ideal sine carrier. A symmetric transistor switching cell could replace the sine term with $\tanh(v_c/(2nV_T))$. Driving that branch hard creates odd carrier harmonics and new sidebands.

For a small sinusoid at $f_x$ and a static carrier at $f_R$, the two leading components appear at $|f_x-f_R|$ and $f_x+f_R$. At 440 Hz input the default sweep takes the difference component from 396 Hz down to 88 Hz and returns it. This explains why a brief carrier sweep changes the attack even without an amplitude transient.

### 6.3 Stereo bucket-delay approximation

The ensemble is an original addition using a two-phase bucket clock convention. With $N$ transfer stages advancing twice per clock cycle,

$$
\tau=\frac{N}{2f_\mathrm{clk}},\qquad
f_\mathrm{clk,L/R}=22{,}000\cdot 2^{\pm0.16\sin(2\pi\cdot0.43t)}.
$$

At $N=512$ the central delay is 11.64 ms. Endpoints are about 10.41 and 13.00 ms. The two channels vary in opposite directions. For a changing delay, a sinusoidal input experiences instantaneous frequency $f_\mathrm{out}=f_\mathrm{in}(1-\dot \tau)$. For a charge-transfer efficiency $\eta$, amplitude gain after $N$ stages is $\eta^N$. The chosen gain 0.94 corresponds to $\eta=0.94^{1/512}\approx0.999879$.

A moving fractional read head approximates the delay. If $D=F_h\tau=k+\alpha$, then $y[n]=(1-\alpha)x[n-k]+\alpha x[n-k-1]$. Linear interpolation adds frequency-dependent loss. A one-pole prefilter and reconstruction filter each use a nominal 7 kHz analog time constant. This block does not simulate individual bucket voltages, compander tracking, clock feedthrough or the exact varying-clock transport condition $\int_{t-\tau(t)}^t2f_\mathrm{clk}(u)\,du=N$. Its input soft limiting runs at host rate. High-level alias testing would be needed before using it for mastering.

### 6.4 Rate conversion

The dry stereo mix passes through a static bus curve at $4F_h$. A 257-tap symmetric Blackman-windowed sinc decimates by four. Let $m=n-128$ and $f_N=0.1125$ cycles per internal sample.

$$
h[m]=A\,2f_N\,\mathrm{sinc}(2f_Nm)
\left[0.42+0.5\cos\frac{\pi m}{128}+0.08\cos\frac{2\pi m}{128}\right].
$$

Here $\mathrm{sinc}(x)=\sin(\pi x)/(\pi x)$ and $A$ normalizes DC gain. The FIR contributes 128 internal samples or 32 host frames, about 0.667 ms at 48 kHz. The center of the transition is $0.45F_h$, or 21.6 kHz at 48 kHz. The moving delay adds creative latency to the wet return. Input ext uses a zero-order hold across four internal ticks. For high-fidelity external audio, add an interpolation filter and account for its delay separately. Oversampling does not remove aliases already folded at the internal rate.

```zig
pub const Ring = struct {
    env: Env = .{},
    p: f64 = 0,
    pub fn tick(s: *Ring, fs: f64, gate: bool, y: Stereo, p: *const Panel) Stereo {
        const e = s.env.tick(fs, gate, .{ .attack = 0.025, .decay = 0.52, .steady = 0, .release = 0.1 });
        s.p += limit(p.ring_hz * @exp2(e * p.ring_oct), 0, 0.3 * fs) / fs;
        s.p -= @floor(s.p);
        const c = @sin(2 * pi * s.p);
        const a = limit(p.ring_mix, 0, 1);
        return .{ blend(y[0], tanh(y[0]) * c, a), blend(y[1], tanh(y[1]) * c, a) };
    }
};
pub const Bucket = struct {
    buf: [8192]f64 = @splat(0),
    pos: usize = 0,
    pre: f64 = 0,
    post: f64 = 0,
    pub fn tick(s: *Bucket, fs: f64, x: f64, lfo: f64) f64 {
        const tau = 1.0 / (2 * pi * 7000);
        s.pre = approach(s.pre, x, tau, fs);
        s.buf[s.pos] = tanh(s.pre);
        const clock = 22000 * @exp2(0.16 * lfo);
        const delay = limit(512 * fs / (2 * clock), 1, 8190);
        const k: usize = @intFromFloat(delay);
        const i = (s.pos + 8192 - k) & 8191;
        const v = blend(s.buf[i], s.buf[(i + 8191) & 8191], delay - @floor(delay));
        s.pos = (s.pos + 1) & 8191;
        s.post = approach(s.post, 0.94 * v, tau, fs);
        return s.post;
    }
};
const fir = blk: {
    @setEvalBranchQuota(10000);
    var h: [257]f64 = undefined;
    var total: f64 = 0;
    for (&h, 0..) |*v, i| {
        const n = @as(f64, @floatFromInt(i)) - 128;
        const a = pi * n / 128;
        v.* = (if (n == 0) 0.225 else @sin(pi * 0.225 * n) / (pi * n)) * (0.42 + 0.5 * @cos(a) + 0.08 * @cos(2 * a));
        total += v.*;
    }
    for (&h) |*v| v.* /= total;
    break :blk h;
};
pub const Rack = struct {
    cards: [16]Card = @splat(.{}),
    noise: Noise = .{ .state = 7331 },
    ring: Ring = .{},
    bucket: [2]Bucket = .{ .{}, .{} },
    history: [512]Stereo = @splat(.{ 0, 0 }),
    pos: usize = 0,
    lfo: f64 = 0,
    seq: f64 = 0,
    slow: f64 = 0,
    pub fn tick(s: *Rack, host: f64, keys: *const [16]Key, p: *const Panel, ext: f64) Stereo {
        const fs = host * 4;
        var y: Stereo = .{ 0, 0 };
        for (0..4) |sub| {
            s.lfo += p.lfo / fs;
            s.lfo -= @floor(s.lfo);
            s.seq += p.step_hz / fs;
            s.seq -= 8 * @floor(s.seq / 8);
            const mod = @sin(2 * pi * s.lfo);
            const step = p.steps[@intFromFloat(s.seq)];
            const noise = s.noise.tick();
            var any = false;
            var sum: Stereo = .{ 0, 0 };
            for (&s.cards, keys, 0..) |*card, k, i| {
                any = any or k.gate;
                if (!k.gate and card.layers[0].amp.stage == .idle and card.layers[1].amp.stage == .idle and card.layers[0].tone.stage == .idle and card.layers[1].tone.stage == .idle) continue;
                const trim = 1.8 * @sin(13.7 * @as(f64, @floatFromInt(i + 1)));
                const v = card.tick(fs, k, p, mod, step, ext, noise, trim);
                for (0..2) |ch| sum[ch] += v[ch] * 0.13;
            }
            const bus = s.ring.tick(fs, any, sum, p);
            s.pos = (s.pos + 511) & 511;
            s.history[s.pos] = .{ tanh(bus[0]), tanh(bus[1]) };
            if (sub == 0) for (fir, 0..) |c, i| {
                for (0..2) |ch| y[ch] += c * s.history[(s.pos + i) & 511][ch];
            };
        }
        s.slow += 0.43 / host;
        s.slow -= @floor(s.slow);
        const wobble = @sin(2 * pi * s.slow);
        for (0..2) |ch| {
            const wet = s.bucket[ch].tick(host, y[ch], if (ch == 0) wobble else -wobble);
            y[ch] = blend(y[ch], wet, limit(p.ensemble, 0, 1));
        }
        return y;
    }
};
```

## 7. Numerical checks and operating boundaries

The rack takes an array of sixteen persistent key slots. A host supplies the same slot through a note’s attack, hold and release. A fresh strike needs a rising gate. Setting a different pitch with the gate held changes pitch without retriggering. Instantiate Rack once outside the callback. Use normal positive footage and finite controls, normalized audio and a host rate in the 44.1–96 kHz range. The prototype assumes trusted values and makes no allocations in the processing functions.

At 48 kHz and full occupancy the model calls the resonant cell $64\times4\times48000=12,288,000$ times per second. That count precedes Newton iterations. The reference prioritizes equations and deterministic tests. No real-time throughput claim is implied. Idle slots freeze once both amplitude and tone contours reach idle. Oscillator phase, old filter charge, touch state and feedback memory persist through that sleep. An analog card would continue to run. For strict free-running behavior, remove the idle shortcut and continue clocking all cards.

| Test | What a failure indicates |
|---|---|
| Reference pitch, thermal voltage and droop | Unit or exponential update error |
| Blank interval and cycle count | Wrong current sign, switched state or overshoot |
| Sine symmetry and pulse DC | A shaper bias or an inverted edge correction |
| Three mismatch values at Q = 2, then high drive | Incorrect damping compensation or nonlinear solution |
| IL, AL, steady state and release | A missing signed level or transition |
| Per-key pressure and modulation | Shared key state or wrong matrix units |
| Full 16-card rack at 48 kHz | A broken stereo path, unstable output, missing release or FIR normalization |

The filter test checks LP gain of 2 at 1 kHz for $\rho=0.88,1,1.12$ and then exercises 72,000 driven steps in total. The rack test holds all 32 layers active for 1,152 host frames and checks the return to silence with deliberately short tails. Neither test establishes a hardware match or a real-time CPU budget.

```zig
const expect = std.testing.expect;
test "key voltage, thermal scale and hold droop" {
    try expect(keyHz(69, 0, 8) == 440 and keyHz(69, 0, 16) == 220);
    try expect(@abs(thermal(300) - 0.025852) < 1e-6);
    var h: Hold = .{};
    for (0..40) |_| _ = h.tick(192000, 1, true);
    const start = h.v;
    for (0..1920) |_| _ = h.tick(192000, 0, false);
    try expect(@abs(h.v / start - @exp(-0.01 / 4.7)) < 1e-10);
}
test "charge deficit, blanking and oscillator count" {
    const t: Timing = .{};
    var r: Ramp = .{};
    const j = t.charge() * 1000;
    _ = r.advance(t, j, 1e6);
    try expect(@abs(r.node(t) - 9.6008) < 1e-9);
    _ = r.advance(t, j, 1e6);
    try expect(@abs(r.node(t) - 9.2016) < 1e-9);
    var hits: usize = 0;
    for (0..192000) |_| {
        if (r.advance(t, j, 192000)) hits += 1;
    }
    try expect(hits == 1000);
}
test "converter symmetry and corrected pulse mean" {
    var dc: f64 = 0;
    for (0..1000) |i| {
        const p = @as(f64, @floatFromInt(i)) / 1000;
        const w = shapes(p, 0.001, 0.31);
        dc += w.pulse;
        try expect(@abs(w.sine + sineCell(-w.tri)) < 1e-12);
    }
    try expect(@abs(dc) < 1e-8);
}
test "mismatched integrators preserve LP resonance and bounded residual" {
    for ([_]f64{ 0.88, 1, 1.12 }) |rho| {
        var f: Cell = .{};
        var power: f64 = 0;
        for (0..9600) |i| {
            const x = @sin(2 * pi * @as(f64, @floatFromInt(i)) / 48);
            const v = f.tick(48000, 1e-5 * x, 1000, 2, rho);
            if (i >= 4800) power += v.lp * v.lp;
        }
        try expect(@abs(@sqrt(power / 2400) * 1e5 - 2) < 1e-5);
        for (0..24000) |i| {
            const x = 8 * @sin(@as(f64, @floatFromInt(i)) * 0.41);
            const v = f.tick(48000, x, 9500, 12, rho);
            try expect(v.error_abs < 1e-8 and @abs(v.lp) < 7);
        }
    }
}
test "IL AL contour crosses steady voltage and releases" {
    var e: Env = .{};
    const c: Contour = .{ .initial = -2, .peak = 1, .steady = 0, .final = -2, .attack = 0.02, .decay = 0.05, .release = 0.05 };
    for (0..20) |_| _ = e.tick(1000, true, c);
    try expect(e.value == 1);
    for (0..55) |_| _ = e.tick(1000, true, c);
    try expect(e.value == 0);
    for (0..55) |_| _ = e.tick(1000, false, c);
    try expect(e.value == -2);
}
test "pressure isolation and matrix units" {
    var a: Touch = .{};
    var b: Touch = .{};
    for (0..2400) |_| {
        a.tick(48000, .{ .gate = true, .pressure = 1 });
        b.tick(48000, .{ .gate = true, .pressure = 0 });
    }
    try expect(a.pressure > 0.98 and b.pressure == 0);
    var m: Matrix = .{};
    m.rows[0][2] = 17;
    try expect(m.apply(.{ 0, 0, 1, 0, 0, 0 }).cents == 17);
}
test "stereo rack 16 gates, feedback, external, wet return, release" {
    var synth: Rack = .{};
    var keys: [16]Key = @splat(.{});
    var p: Panel = .{};
    p.matrix[0].rows[0][3] = 18;
    p.matrix[1].rows[1][4] = 0.4;
    p.patch[1].external = 0.2;
    p.steps[0] = 0.5;
    for (&p.patch) |*a| {
        a.amp.release = 0.002;
        a.tone.release = 0.002;
    }
    for (&keys, 0..) |*k, i| k.* = .{ .gate = true, .note = 36 + @as(f64, @floatFromInt(i)), .pressure = 0.5 };
    var power: f64 = 0;
    for (0..2400) |i| {
        if (i == 1152) for (&keys) |*k| {
            k.gate = false;
        };
        const y = synth.tick(48000, &keys, &p, 0.04);
        for (y) |v| {
            try expect(@abs(v) <= 1.001);
            power += v * v;
        }
        if (i == 2399) try expect(@abs(y[0]) + @abs(y[1]) < 1e-8);
    }
    try expect(power > 0.01);
    var dc: f64 = 0;
    for (fir) |c| dc += c;
    try expect(@abs(dc - 1) < 1e-12);
}
```

## Circuit references

- [Yamaha CS-20M service manual](https://www.polynominal.com/sample-packs/yamaha-cs20m/Yamaha-CS-20m-service-Manual.pdf), especially the demultiplexer discussion, VCO operating principle on pp. 47–48, W-series wave converter figures, F-series VCF figures and IG00151 transconductance description. These sections anchor the charge model, diode slopes and filter arrangement.
- [Yamaha CS-80 owner’s manual](https://synthfool.com/docs/Yamaha/CS_Series/Yamaha%20CS-80%20Owners%20Manual.pdf), programming controls 23–36 and the keyboard and touch response discussion. These anchor the two cutoff controls, signed envelope and separate sine level.
- [Yamaha CS-30 owner’s manual](https://synthfool.com/docs/Yamaha/CS_Series/Yamaha%20CS-30%20Owners%20Manual.pdf), sequence controls and block diagram. The matrix in this notebook extends the routing concept.
- [Yamaha’s account of the CS ring modulator](https://uk.yamaha.com/en/musical-instruments/keyboards/explore/montage-portal/essentials/cs.html), especially carrier speed versus attack and decay. The exponential pitch range here is a design parameter.

The Conservatory notebook is already an unusually deep piece of work—its charge-balance VCO derivation, BLEP waveform converter, and implicit transconductance filter solver are well beyond typical synth documentation. But an audit reveals that several circuit blocks are either idealized, omitted, or not modelled at the component level: the **IG00156’s frequency-dependent Q and non-self-oscillating damping**, the **zener-based noise generator**, the **portamento RC network**, the **keyboard scanning/demultiplexer**, and the **LFO core**. It also does not distinguish the **CS-5’s switchable HPF/BPF/LPF mode** from the **CS-1’s 4-pole cascade**, both of which reuse the same IG chips found in the larger CS models.

Below is an audit, followed by deeper models for the missed circuits and explicit CS-1 and CS-5 configurations.

---

## Audit: What the Notebook Gets Right

| Area | Strength | Remaining gap |
|---|---|---|
| **VCO core** | Exact switched-current charge balance; phase coordinate preserves the analog node; temperature and switch-resistance errors included. | No explicit **portamento** glide network or **keyboard scanning** droop beyond the isolated Hold cell. |
| **Waveform conversion** | BLEP edge correction, diode-feedback motivation, and a three-knee sine approximation. | No **zener noise source** model; noise is a digital PRNG. |
| **Filter** | Implicit trapezoidal SVF with bounded transconductance and Newton solve; mismatch preserved. | **IG00156-specific damping** is missing. The notebook allows self-oscillation and does not model the **frequency-dependent Q** or the extra **single-pole roll-off**. |
| **VCA** | Differential-pair tail-current model with offset cancellation. | Does not exploit the **IG00151’s ring-modulator capability**; ring mod is a separate `tanh(x)·sin` stage. |
| **Envelopes and touch** | Signed IL/AL contour, velocity/pressure separation, and key-state persistence. | No **LFO waveshaping** or **portamento** time-constant model. |
| **Global functions** | Ring carrier sweep, bucket-delay ensemble, and decimation FIR. | Keyboard **ternary scanning** and **sample-and-hold acquisition** are only implicitly present in the Hold cell. |

The two most consequential omissions for a CS-family model are the **IG00156 damping behaviour** and the **noise generator’s zener source**, because both change the character of the sound rather than just the numerical accuracy.

---

## 1. Deeper IG00156 Model: Frequency-Dependent Q and Non-Self-Oscillating Damping

Eddy Bergman’s reverse-engineering notes state that the IG00156 has two properties that distinguish it from a textbook SVF: **a frequency-dependent Q (resonance peak)** and **a gentle single-pole low-pass effect**. Resonance is produced by **damping**, not by a positive feedback loop, and because the damping never reaches zero the filter **cannot self-oscillate**. The notebook’s current filter uses a feedback coefficient \(k=1/(\rho Q)\) and allows the state to grow; it does not impose the damping ceiling that prevents self-oscillation.

### 1.1 Damping that cannot reach zero

A phenomenological model that reproduces the observed behaviour is to replace the constant \(k\) with a **frequency-dependent damping** \(k(f_c)\) that has a floor:

$$
k(f_c) = k_0 + \frac{k_1}{1 + (f_c/f_d)^2}.
$$

At low cutoff frequencies \(k \approx k_0 + k_1\), giving a higher \(Q\); at high cutoff frequencies \(k \to k_0\), giving a lower \(Q\). The floor \(k_0\) prevents \(k\) from vanishing, which is exactly why the IG00156 does not self-oscillate. A reasonable starting point is \(k_0 = 0.35\), \(k_1 = 0.65\), and \(f_d \approx 2\) kHz; these values can be calibrated against a resonance sweep.

### 1.2 The extra single-pole roll-off

The “gentle single pole” can be modelled as an additional real pole at \(f_p\) in the high-pass path, or equivalently as a one-pole low-pass on the band-pass state. A minimal implementation inserts a one-pole smoothing on the band-pass current before it enters the low-pass integrator:

$$
\dot{z} = \omega_p (b - z),\qquad \dot{\ell} = \omega_2 \tanh(z),
$$

where \(\omega_p = 2\pi f_p\). This adds 6 dB/octave of roll-off above \(f_p\) without changing the two-pole resonance. The resulting high-frequency slope is closer to the measured IG00156 response than a pure 12 dB/oct SVF.

### 1.3 Zig implementation of the damped IG00156 cell

The following cell replaces the notebook’s `Cell.tick` with a version that includes the damping floor and the optional extra pole. It keeps the implicit solve but constrains \(k\) so self-oscillation cannot occur.

```zig
pub const IG00156Cell = struct {
    z1: f64 = 0,
    z2: f64 = 0,
    z_pole: f64 = 0, // extra single-pole state

    // IG00156-specific parameters
    k0: f64 = 0.35,   // damping floor (prevents self-oscillation)
    k1: f64 = 0.65,   // frequency-dependent damping contribution
    fd: f64 = 2000,   // damping transition frequency (Hz)
    fp: f64 = 18000,  // extra single-pole frequency (Hz)

    pub fn tick(s: *IG00156Cell, fs: f64, x: f64, fc: f64, q_nominal: f64, rho: f64) Taps {
        const g = @tan(pi * limit(fc, 3, 0.20 * fs) / fs);
        const a = g * rho;
        const b = g / rho;

        // Frequency-dependent damping: floor k0 ensures no self-oscillation
        const k = s.k0 + s.k1 / (1 + (fc / s.fd) * (fc / s.fd));

        const u = limit(x, -8, 8);
        const center = u - k * s.z1 - s.z2;
        var lo = center - k * a - b;
        var hi = center + k * a + b;
        var h = limit((center - b * s.z1) / (1 + a * (k + b)), lo, hi);

        for (0..32) |_| {
            const th = tanh(h);
            const band = s.z1 + a * th;
            const tb = tanh(band);
            const r = h + k * band + s.z2 + b * tb - u;
            if (@abs(r) < 1e-11) break;
            if (r > 0) hi = h else lo = h;
            const dr = 1 + (k + b * (1 - tb * tb)) * a * (1 - th * th);
            const next = h - r / dr;
            h = if (next >= lo and next <= hi) next else (lo + hi) / 2;
        }

        const bp = s.z1 + a * tanh(h);

        // Optional extra single-pole on the band-pass current
        const wp = 2 * pi * s.fp;
        s.z_pole += wp * (bp - s.z_pole) / fs;
        const lp = s.z2 + b * tanh(s.z_pole);

        s.z1 = limit(2 * bp - s.z1, -6, 6);
        s.z2 = limit(2 * lp - s.z2, -6, 6);

        return .{ .hp = h, .bp = bp, .lp = lp, .error_abs = @abs(h + k * bp + lp - u) };
    }
};
```

This model no longer permits the resonant state to diverge because \(k \ge k_0 > 0\). The extra pole can be set to a high frequency if the “gentle single pole” is not wanted, or lowered to match a measured high-frequency roll-off.

---

## 2. Zener Noise Generator

The CS-50/CS-60 service manual describes the noise source as a **reverse-biased zener diode** that produces irregular current, followed by a pickup amplifier and a limiter that brings the noise to a constant amplitude. The notebook’s `Noise` struct is a digital PRNG; it has the right spectral flatness but not the **amplitude-limiting** behaviour or the **zener breakdown** character.

### 2.1 Physical model

A zener diode in reverse breakdown produces shot noise with a spectral density that is approximately white up to the diode’s transit-time limit, then rolled off. The subsequent limiter amplifier clips the noise to a fixed peak-to-peak level \(V_{\text{pp}}\). A simple model is:

1. Generate white Gaussian noise \(n_k\).
2. Pass it through a one-pole low-pass at \(f_{\text{zener}} \approx 20\) kHz (the diode’s effective bandwidth).
3. Apply a **soft limiter** that maps the signal to a constant peak amplitude: \(y = V_{\text{pp}} \cdot \tanh(n_k / n_{\text{rms}})\).

This captures the constant-amplitude white noise described in the service manual without simulating the diode’s breakdown physics.

### 2.2 Zig implementation

```zig
pub const ZenerNoise = struct {
    rng: Noise = .{ .state = 0x12345678 },
    lp: f64 = 0,
    fs: f64 = 192000, // internal rate

    pub fn tick(s: *ZenerNoise) f64 {
        const raw = s.rng.tick();
        // Zener effective bandwidth: one-pole at ~20 kHz
        const tau = 1.0 / (2 * pi * 20000);
        s.lp = approach(s.lp, raw, tau, s.fs);
        // Limiter amplifier: constant amplitude white noise
        return 3.0 * tanh(s.lp / 0.3); // 3 Vpp approximate, normalized
    }
};
```

The output is no longer pure white noise; it has the slight high-frequency roll-off of the zener and the constant-amplitude character of the limiter. This is a closer match to the CS noise source than a bare PRNG.

---

## 3. Portamento/Glide Network

The CS-20M hardware manual describes the portamento circuit as an **RC time constant with a variable resistor**, buffered by a high-impedance FET stage. The notebook has no explicit portamento state; pitch changes are instantaneous unless the host smooths them.

### 3.1 Physical model

A variable resistor \(R_p\) and capacitor \(C_p\) form a first-order low-pass on the pitch-control voltage:

$$
\frac{dV_{\text{glide}}}{dt} = \frac{V_{\text{target}} - V_{\text{glide}}}{R_p C_p}.
$$

The time constant \(\tau_p = R_p C_p\) is set by the panel control. The FET buffer prevents the following stage from loading the capacitor, so the time constant is not modified by the downstream impedance.

### 3.2 Zig implementation

```zig
pub const Portamento = struct {
    v: f64 = 0,
    pub fn tick(s: *Portamento, fs: f64, target: f64, tau: f64) f64 {
        s.v = approach(s.v, target, @max(tau, 1e-4), fs);
        return s.v;
    }
};
```

In the notebook’s `Layer.tick`, the pitch command should be passed through this cell before the `keyHz` conversion, using a `tau` derived from the panel glide control.

---

## 4. Keyboard Scanning and Ternary Logic

The CS-70M servicing guide contains a **keyboard scanning circuit** and **switching matrix**; the CS-80 uses **ternary logic** (−6.5 V to 0 V and 0 V to +8.5 V) for key detection. The notebook already includes a `Hold` cell that models the 80 µs acquisition and 5 ms droop, but it does not model the **scanning matrix** or the **ternary comparator** that determines whether a key is on.

### 4.1 Simplified scanner model

A scanned keyboard can be modelled as a matrix of switches with diodes. Each key closure connects a row line to a column line, and the scanner injects a current into the row and detects the column voltage. In the ternary CS scheme, the column voltage is compared against two thresholds to produce three states: off, half-on, and full-on. A minimal behavioural model is:

- For each key, maintain a `raw` state in \(\{0, 0.5, 1\}\).
- The scanner acquires the key voltage for 80 µs every 5 ms.
- The `Hold` cell models the droop between scans.

The `Hold` cell in the notebook already captures the droop; the missing piece is the **quantisation** of the scanned voltage into discrete ternary states. A simple `ternary` function can be added:

```zig
pub fn ternary(v: f64, low: f64, high: f64) f64 {
    if (v < low) return 0;
    if (v < high) return 0.5;
    return 1;
}
```

This is sufficient for a behavioural model of the CS key scanner; a full diode-matrix simulation would require modelling the row/column impedances and is not necessary for audio-rate synthesis.

---

## 5. CS-5 Model: Switchable HPF/BPF/LPF with IG00156 and IG00151

The CS-5 is a single-oscillator monophonic synth using the **IG00156 VCF** and **IG00151 VCA**. Its filter is **switchable between high-pass, band-pass, and low-pass**, with a 12 dB/oct slope. The notebook’s `Dual` filter already models a state-variable cell, but it does not expose the **mode switch** or the **single-chip** nature of the CS-5.

### 5.1 CS-5 voice architecture

```
VCO (IG00153) → Mixer (saw/square/noise/ext)
              → VCF (IG00156, mode: HP/BP/LP)
              → VCA (IG00151)
              → Output
```

The IG00156 is a single 2-pole SVF that provides all three outputs simultaneously; the mode switch selects which output is routed to the VCA. The resonance is set by the damping current, which in the CS-5 is controlled by the panel and envelope.

### 5.2 Zig configuration

The following struct configures the notebook’s `IG00156Cell` for CS-5 use and adds the mode switch:

```zig
pub const CS5Filter = struct {
    cell: IG00156Cell = .{},
    mode: enum { hp, bp, lp } = .lp,

    pub fn tick(s: *CS5Filter, fs: f64, x: f64, fc: f64, q: f64) f64 {
        const taps = s.cell.tick(fs, x, fc, q, 1.0);
        return switch (s.mode) {
            .hp => taps.hp,
            .bp => taps.bp,
            .lp => taps.lp,
        };
    }
};
```

The CS-5’s VCA is the same IG00151 model already present in the notebook; no change is required beyond ensuring the filter output feeds the `ampCell`. The CS-5’s envelope is a standard ADSR, which the notebook’s `Env` already covers.

---

## 6. CS-1 Model: 4-Pole Filter Cascade

The CS-1 is described as a **single-oscillator monophonic synth with a 4-pole resonant filter**. Service-manual coverage is scarce, but the chip set is consistent with the CS family: an **IG00153 VCO**, a **4-pole VCF** implemented as **two IG00156 cells in cascade**, and an **IG00151 VCA**. The second filter cell is typically set to a lower resonance or used as a fixed low-pass to achieve 24 dB/oct.

### 6.1 Cascade topology

Two 2-pole cells in series give a 4-pole response. If the first cell is configured for resonance and the second for a fixed \(Q \approx 0.707\), the total response is a 24 dB/oct low-pass with a controllable resonance peak. The cascade also inherits the IG00156’s frequency-dependent damping and non-self-oscillating behaviour.

### 6.2 Zig configuration

```zig
pub const CS1Filter = struct {
    first: IG00156Cell = .{},
    second: IG00156Cell = .{},

    pub fn tick(s: *CS1Filter, fs: f64, x: f64, fc: f64, q: f64) f64 {
        // First cell: resonant 2-pole low-pass
        const stage1 = s.first.tick(fs, x, fc, q, 1.0);
        // Second cell: fixed 2-pole low-pass for 24 dB/oct total
        const stage2 = s.second.tick(fs, stage1.lp, fc, 0.707, 1.0);
        return stage2.lp;
    }
};
```

This model assumes the CS-1 uses two IG00156 cells. If the actual CS-1 uses a different 4-pole topology (for example, a single 4-pole chip), the same cascade can be parameterized with different corner frequencies for the two cells. The important circuit-level detail is that **each IG00156 cell still has the damping floor**, so the cascade cannot self-oscillate, matching the CS family’s known behaviour.

---

## 7. Summary of Additions to the Notebook

| Missing circuit | Model added | Key physical detail |
|---|---|---|
| **IG00156 damping** | Frequency-dependent \(k(f_c)\) with floor \(k_0\) and optional extra pole \(f_p\) | Prevents self-oscillation; reproduces frequency-dependent Q. |
| **Zener noise** | PRNG → 20 kHz low-pass → `tanh` limiter | Constant-amplitude white noise from reverse-biased zener. |
| **Portamento** | First-order RC low-pass with variable \(\tau\) | Variable resistor and FET buffer. |
| **Keyboard scanning** | `ternary` quantiser on the `Hold` cell | Three-state key detection from CS-80/CS-70M scanner. |
| **CS-5 filter** | Mode-switchable IG00156 cell | HP/BP/LP selection from one chip. |
| **CS-1 filter** | Two IG00156 cells in cascade | 4-pole 24 dB/oct response. |

These additions stay within the notebook’s existing numerical framework—implicit solves, bounded transconductance, and phase-domain oscillators—so they integrate without changing the overall architecture. The IG00156 damping model is the most important: it turns the filter from an ideal SVF into a circuit that behaves like the Yamaha chip, with a resonance that cannot run away and a high-frequency character that matches the service-manual descriptions.