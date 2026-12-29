# Relay 73 | A Neve 1073-inspired Class A channel in native Zig

**Circuit modeling, numerical methods, DAW integration and a runnable stereo reference**  
Zig 0.14.1 · 4× internal sample rate · f64 simulation · f32 host buffers · 32 frames of fixed latency

A useful 1073 experiment starts with a sustained bass tone. Turn up the input while compensating at the output. Then repeat with the input unchanged and lift the low shelf. Both approaches can deliver similar fundamental levels, but the shelf comes after the input stage. Only the first experiment directly increases input transformer flux and preamp current swing. Both can increase output transformer flux. The prototype separates these stages so you can measure the difference.

**Scope.** This is an original, deliberately colorful reduced-order model for Relay DAW. The panel follows the AMS Neve Classic specification. The numerical circuit parameters below are illustrative. No physical unit was measured. The source implements an emitter-degenerated transistor transfer, a current-and-voltage RLC bell, a separate magnetic input stage and a coupled transistor/output-core solver. The original amplifier cards, winding specifications and complete feedback networks are outside this model.

| Read | To answer |
|---|---|
| 1–2 | Which controls belong to the reference and how does level travel through Relay? |
| 3–5 | How do bias, degeneration, cutoff and coupling produce Class A behavior? |
| 6–8 | How do we build a fixed-width bell from an inductor and capacitor, plus shelves and low cut? |
| 9–12 | How do transformer flux, bias and the transistor load line interact? |
| 13–15 | How does the processor fit the DAW and what did the tests measure? |
| 16–17 | How can we calibrate it, reproduce the results and improve performance? |
| Appendix | Complete Zig file with the processor and tests |

## 1. Establish the hardware reference

The [AMS Neve 1073 Classic specification](https://www.ams-neve.com/outboard/1073-range/1073-mic-preamp-equaliser/) identifies the 10468 microphone and 31267 line input transformers, the gapped LO1166 output transformer, discrete Class A amplification and custom inductors. The [1073 service information](https://www.barryrudolph.com/recall/pdfs/originalneve.pdf) provides context for the transistor cards and transformer-coupled output. The [UA 1073 manual](https://help.uaudio.com/hc/en-us/articles/4419497223188-Neve-1073-Preamp-EQ-Manual) is a useful secondary account of preamp, active EQ, low cut and output behavior. Its emulation has its own calibration.

| Control | Classic specification used here | Relay realization |
|---|---|---|
| Low shelf | 35, 60, 110, 220 Hz, ±16 dB | First-order reciprocal shelf plus off |
| Mid | 360, 700, 1,600, 3,200, 4,800, 7,200 Hz, ±18 dB, fixed Q | Active summation around a series RLC branch plus off |
| High shelf | 12 kHz, ±16 dB | First-order reciprocal shelf |
| High-pass | Off, 50, 80, 160, 300 Hz, 18 dB/octave | Third-order Butterworth approximation |
| EQ bypass | Remove EQ shaping | Bypass all four filter functions, keep color |
| Polarity | Invert | Multiply final signal by −1 |

This guide uses the manufacturer's ±16 dB shelf specification. Other documentation sometimes describes a different travel or gain calibration. Q = 1.1, the exact shelf midpoints and the Butterworth alignment are engineering assumptions. The manufacturer's use of inductors does not establish the topology or values of every branch.

The software accepts a DAW signal. It does not simulate the physical microphone gain switch, phantom supply, microphone source impedance or routing changes at specific gain detents. Drive and trim are continuous software controls. The input core is a shared approximation rather than a selection between two measured transformer models.

## 2. Signal path and voltage calibration

```mermaid
flowchart TD
    A["Host input"] --> B["4× interpolation and drive"]
    B --> C["Input core"]
    C --> D["Class A preamp and AC coupling"]
    D --> E["Low cut and low shelf"]
    E --> F["RLC presence band"]
    F --> G["12 kHz shelf"]
    G --> H["Class A driver and biased transformer"]
    H --> I["Trim, polarity and decimation"]
```

Let $F_s$ be host frames per second, $F=4F_s$, $h=1/F$ and $x$ a normalized sample. Input drive $d$ and output trim $t$ are dB values. Use $D=10^{d/20}$ and $T=10^{t/20}$. The model receives $4Dx$ volts and the final voltage is multiplied by $\pm T/(4D)$. The sign represents polarity. The inverse drive keeps the nominal small-signal level stable while allowing an intentional increase in internal excitation. It cannot undo nonlinear compression.

A sine with a peak of 0.5 and zero drive has 2 V peak in this model. At +12 dB drive the same sine requests 7.962 V peak. A full-scale sine at zero drive represents $20\log_{10}[(4/\sqrt2)/0.775]\approx11.25$ dBu at the input reference. This scaling makes overload easy to study. It does not calibrate the plug-in to a hardware output-level specification.

For a converter whose $d_{\rm ref}$ dBFS sine corresponds to $u_{\rm ref}$ dBu, the physical peak scale per normalized unit is

$$
V_{\rm scale}=\sqrt2\cdot0.775\cdot10^{(u_{\rm ref}-d_{\rm ref})/20}.
$$

For −18 dBFS corresponding to +4 dBu, this gives about 13.8 V. Changing the digital-to-voltage factor without refitting internal attenuation changes the amount of distortion. Store the calibration with the model revision.

## 3. Class A operating point

Class A describes conduction throughout the intended signal cycle. A single-ended device has a quiescent current $I_Q$ even at silence. The signal increases and decreases that current. The usable range ends when the device runs out of collector voltage, approaches cutoff or reaches another circuit limit. The absence of a push-pull handoff removes one potential distortion mechanism. It does not guarantee low distortion or a particular harmonic ratio.

For a simple resistor-loaded common-emitter stage, assuming large current gain,

$$
V_{CE,Q}\approx V_{CC}-I_Q(R_C+R_E),\qquad
P_{Q}\approx V_{CE,Q}I_Q.
$$

A first estimate of peak collector voltage swing is the smaller of the cutoff-side headroom $I_QR_C$ and the saturation-side headroom $V_{CE,Q}-V_{CE,\min}$ when emitter movement is small. Collector voltage inverts as current rises. The program uses current-derived signal polarity normalized to a positive local slope, with separate final polarity control.

For the transformer-loaded output the DC winding resistance and reflected AC load play different roles. DC establishes magnetization without transforming a static voltage into the secondary. It would be incorrect to use the reflected AC load as the collector's DC resistance. Section 11 solves changes around the biased equilibrium.

### 3.1 Transconductance and emitter feedback

For a forward-active bipolar transistor at constant temperature,

$$
I_C\approx I_S e^{V_{BE}/V_T},\quad V_T=k_BT/q_e,\quad
g_m=I_Q/V_T,\quad r_e=1/g_m.
$$

Use $V_T=25.85$ mV, near room temperature. If $I_Q=1$ mA then $g_m\approx38.68$ mS and $r_e=25.85$ Ω. An unbypassed external emitter resistance $R_E$ gives an approximate small-signal gain

$$
A_v\approx-\frac{g_m(R_C\parallel R_L)}{1+g_mR_E}.
$$

More emitter feedback reduces curvature at the cost of stage gain. With emitter bypass capacitance $C_E$, the small-signal emitter impedance becomes $Z_E(s)=R_E/(1+sR_EC_E)$. The gain can then depend on frequency and loading. The reference holds the preamp degeneration constant and models one separate coupling state.

## 4. Solve the preamp in log current

Subtract the idle base voltage from the instantaneous one. Under the large-beta approximation the incremental drive is

$$
u=V_T\ln(I/I_Q)+R_E(I-I_Q).
$$

Set $r=I/I_Q-1$, $P=I_QR_E$ and $u=kx$. The program uses $P=0.22$ V and $k=0.045$. One possible realization is 1 mA and 220 Ω. Only their product is identified by this transfer.

$$
u=V_T\ln(1+r)+Pr,\quad r>-1.
$$

Direct Newton iteration in $r$ can cross the logarithm's domain boundary. Instead let $s=\ln(I/I_Q)$. Then $r=e^s-1$ and

$$
F(s)=V_Ts+P(e^s-1)-u,\qquad F'(s)=V_T+Pe^s>0.
$$

The derivative guarantees one root. Start at $\ln(1+u/P)$ for positive excitation and $u/(V_T+P)$ for negative excitation. Iterate $s\leftarrow s-F(s)/F'(s)$ for at most twelve steps with a $10^{-13}$ V residual threshold. Positivity of the reconstructed current is automatic in exact arithmetic. At extreme negative voltage, underflow can produce an effective zero.

To normalize small-signal voltage gain and supply a positive headroom limit, return

$$
y=\frac{V_T+P}{k}\min(e^s-1,1.25).
$$

The negative asymptote is −5.463 V and the positive ceiling is +6.829 V. The upper clip is a deliberately simple compliance approximation. The resulting corner can generate substantial high-order energy. A measured supply-limited transistor model should replace that hard boundary for closer emulation.

### 4.1 Predict the second harmonic before running code

Expand the logarithm at the origin, with $B=V_T+P$.

$$
u=Br-\tfrac12V_Tr^2+\tfrac13V_Tr^3+O(r^4).
$$

Reverse the series and normalize the output:

$$
y=x+\frac{V_Tk}{2B^2}x^2+
\left(\frac{V_T^2}{2B^4}-\frac{V_T}{3B^3}\right)k^2x^3+O(x^4).
$$

For $x=A\sin\theta$, $x^2=A^2(1-\cos2\theta)/2$. With $a_2=V_Tk/(2B^2)\approx0.00962$ V$^{-1}$, the low-order prediction is $H_2/H_1\approx a_2A/2$. At 2 V peak this is roughly −40.33 dBc. The rendered preamp-only result is −39.90 dBc. Higher terms account for much of the difference. This is a useful analytic check on bias, normalization and harmonic measurement.

Both DC shift and an even harmonic arise from the same quadratic term. A symmetric odd waveshaper cannot reproduce this response at zero offset. Nor is an even harmonic guaranteed by every Class A design. Feedback and cancellation between stages can reduce it considerably.

## 5. Coupling and bias recovery

After the preamp, a low-pass state $m$ tracks slow offsets. For $\dot m=\gamma(y-m)$ with $\gamma=10$ s$^{-1}$, backward Euler yields

$$
m_n=m_{n-1}+\frac{\gamma h}{1+\gamma h}(y_n-m_{n-1}),\qquad y_{\rm ac}=y_n-m_n.
$$

Its continuous corner is 1.59 Hz. The DC component of the quadratic response decays while most audible H2 remains. The state takes about $-\ln(0.001)/10=0.691$ s to decay by 60 dB. This matters when seeking, switching presets or comparing very short test bursts. Keep the state across processing blocks.

A dynamic emitter extension would instead solve $C_E(v_n-v_{n-1})/h+v_n/R_E=I_E(v_n,x_n)$ for emitter voltage. This changes the nonlinear operating point over time. A linear DC blocker after a static transfer cannot reproduce that interaction. Use tone bursts of several amplitudes to determine whether an added bias state is warranted.

## 6. Build the presence band from an inductor and capacitor

### 6.1 Series resonator

Let $i$ be branch current, $v_C$ capacitor voltage, $L$ inductance, $C$ capacitance and $R_p$ effective series resistance. The source voltage $x$ drives

$$
L\frac{di}{dt}=x-R_pi-v_C,\qquad C\frac{dv_C}{dt}=i.
$$

The branch impedance and stored energy are

$$
Z(s)=R_p+sL+\frac1{sC},\quad E=\tfrac12Li^2+\tfrac12Cv_C^2,\quad
\dot E=xi-R_pi^2.
$$

The branch itself dissipates power through $R_p$. A separate active summing stage contributes or subtracts a current-proportional voltage. Use $y=x+(R_z-R_p)i$. This is a transimpedance sum. It avoids pretending a passive inductor supplies gain.

$$
H(s)=\frac{s^2L+sR_z+1/C}{s^2L+sR_p+1/C}.
$$

At $s=j\Omega_0$ with $\Omega_0=1/\sqrt{LC}$, the reactive terms cancel and $H=R_z/R_p$. At DC and infinite frequency the response approaches unity.

### 6.2 Fixed Q and reciprocal gain

Let $g$ be the selected gain in dB, $A=10^{g/40}$ and $Q_0=1.1$. Choose

$$
R_0=\frac{\Omega_0 L}{Q_0},\qquad R_p=R_0/A,\quad R_z=R_0A.
$$

The center voltage ratio is $A^2$. Reversing gain exchanges $R_z$ and $R_p$, so the two linear transfer functions cancel. The denominator pole Q is $AQ_0$. What stays fixed is the **half-gain bandwidth parameter**, not the pole Q.

Writing $X=\Omega L-1/(\Omega C)$ gives $|H|^2=(R_z^2+X^2)/(R_p^2+X^2)$. At half the gain in dB, $|H|=A$. For nonzero gain this requires $X^2=R_0^2$, independent of the selected boost or cut. With $u=\sqrt{1+1/(4Q_0^2)}+1/(2Q_0)$, the two analog edges are $\Omega_0/u$ and $\Omega_0u$. Zero gain has no measurable edges. Unlike Relay 550, this design never evaluates a gain-dependent Q law.

### 6.3 Component synthesis

Choose a characteristic impedance $\Omega_0 L=100$ Ω. Then $L=100/\Omega_0$, $C=1/(100\Omega_0)$ and $R_0=90.909$ Ω. The table shows continuous values before prewarping.

| Center | L in mH | C in µF |
|---:|---:|---:|
| 360 Hz | 44.210 | 4.4210 |
| 700 Hz | 22.736 | 2.2736 |
| 1,600 Hz | 9.947 | 0.9947 |
| 3,200 Hz | 4.974 | 0.4974 |
| 4,800 Hz | 3.316 | 0.3316 |
| 7,200 Hz | 2.210 | 0.2210 |

At +12 dB, $A=1.99526$, $R_p\approx45.56$ Ω and $R_z\approx181.39$ Ω. At +18 dB $R_p$ falls to about 32.26 Ω. If adding a winding resistance, subtract it from the target series resistance before assigning the external damping. A negative remainder means the assumed passive parts cannot achieve that pole Q without active compensation.

Changing $L$ and $C$ inversely can keep the same center while changing current, impedance and loss. A magnitude curve alone does not identify the original parts. For small component deviations $\Delta f/f\approx-\tfrac12(\Delta L/L+\Delta C/C)$. Use fixed per-instance component perturbations for tolerance studies. Randomizing parts each sample produces modulation.

## 7. Discretize the RLC branch while retaining physical state

Use $K=2F$, prewarp $\Omega_0=K\tan(\pi f_0/F)$ and let $\tau=1/K=h/2$. The implementation stores this half step in `Mid.dt`. `Plan.dt` holds the full step. Trapezoidal integration gives

$$
L(i_n-i_{n-1})/\tau=x_n+x_{n-1}-R_p(i_n+i_{n-1})-v_n-v_{n-1},
$$

$$
v_n=v_{n-1}+\tau(i_n+i_{n-1})/C.
$$

Eliminate the new capacitor voltage and solve

$$
i_n=\frac{x_n+x_{n-1}+(L/\tau-R_p-\tau/C)i_{n-1}-2v_{n-1}}
{L/\tau+R_p+\tau/C}.
$$

Now update $v_n$, save the new source voltage and form $y_n=x_n+(R_z-R_p)i_n$. All denominator terms are positive. Prepare the reciprocal once. Never update the old current before using it to integrate the capacitor. The branch stores only current, capacitor voltage and previous input. The linear test applies opposite gains to a two-tone signal and verifies sample-by-sample cancellation from zero state.

The exact digital edges are $f_-=(F/\pi)\arctan(k/u)$ and $f_+=(F/\pi)\arctan(ku)$ where $k=\tan(\pi f_0/F)$. Comparing edges with the unwarped analog formula near Nyquist biases a Q estimate. Prewarping is done at the internal rate.

### Nonlinear inductor extension

A saturating EQ inductor can be explored with current $i(\lambda)=\lambda[1+(\lambda/\lambda_k)^2]/L_0$ and flux linkage $\lambda$. Using the same trapezoidal convention gives the residual

$$
F(\lambda_n)=\lambda_n-\lambda_{n-1}-\tau[x_n+x_{n-1}-2v_{n-1}-(R_p+\tau/C)(i_n+i_{n-1})].
$$

Its derivative is $1+\tau(R_p+\tau/C)i'(\lambda_n)>0$. Solve the scalar equation before committing the capacitor and flux states. A nonlinear branch loses exact boost/cut reciprocity and produces level-dependent bandwidth. The runnable reference keeps the EQ inductor linear so transformer distortion and amplifier distortion can be isolated.

## 8. Shelf and high-pass sections

For a low or high shelf with $p=s/\Omega_0$ and $A=10^{g/40}$, choose

$$
H_L(p)=\frac{p+A}{p+1/A},\qquad H_H(p)=\frac{Ap+1}{p/A+1}.
$$

Each reaches half its selected gain in dB at $p=j$. The high shelf therefore reads +8 dB at 12 kHz for a +16 dB control setting. Its asymptotic plateau need not be reached within the audible range. Let $(U,V)=(1,A)$ for low and $(A,1)$ for high, $k=\tan(\pi f_0/F)$ and $d=1/U+k/V$. Then $b_0=(U+kV)/d$, $b_1=(kV-U)/d$ and $a_1=(k/V-1/U)/d$.

For the high-pass choose the third-order Butterworth factorization

$$
H_{\rm HP}(p)=\frac{p}{1+p}\frac{p^2}{1+p+p^2}.
$$

The second section has Q = 1. Cascading three identical one-pole filters would produce roughly −9 dB at the selector, while this response gives −3.0103 dB. With $u=1/(1+k)$ and $v=1/(1+k+k^2)$, use first-order numerator $(u,-u)$ and $a_1=(k-1)u$. The second-order numerator is $(v,-2v,v)$ with $a_1=2(k^2-1)v$ and $a_2=(1-k+k^2)v$.

Each section uses $y=b_0x+s_1$, $s'_1=b_1x-a_1y+s_2$, $s'_2=b_2x-a_2y$. The negative feedback signs follow the denominator $1+a_1z^{-1}+a_2z^{-2}$. These transfer functions approximate the documented controls. Full band loading, parasitics and interstage clipping need separate identification.


## 9. Input magnetics and flux linkage

For winding turns $N$, area $A_e$, flux $\Phi$ and linkage $z=N\Phi$, Faraday's law gives $v=dz/dt$ with a consistent polarity. A sinusoidal induced voltage produces

$$
z_{\rm pk}=\frac{V_{\rm pk}}{2\pi f},\qquad
B_{\rm pk}=\frac{V_{\rm rms}}{4.443fNA_e}.
$$

At 2 V peak the ideal excursion is 5.305 mV·s at 60 Hz versus 0.318 mV·s at 1 kHz. The ratio is 16.67. This explains why a frequency-independent saturator alone misses much of the useful behavior. For background see the [AES engineering brief on transformer flux](https://aes.org/publications/elibrary/elibrary-page/?id=18166).

A primary-referred reduced input circuit consists of a series source resistance feeding a nonlinear magnetizing branch. With $i_m=(z+bz^3)/L_0$ and $R/L_0=\gamma$,

$$
x=\dot z+\gamma(z+bz^3).
$$

Use $\gamma=12$ s$^{-1}$ and $b=2500$ (V·s)$^{-2}$. The cubic current equals the linear term at $|z|=0.020$ V·s. Near rest the voltage transfer is $s/(s+\gamma)$ with a 1.91 Hz corner. The effective $L_0$ and $R$ cannot be identified separately from that corner.

For backward Euler, set $a=h\gamma$, $r=z_{n-1}+hx_n$ and solve

$$
F(z)=z(1+a+abz^2)-r=0,\qquad F'(z)=1+a+3abz^2.
$$

Initialize with $z=r/(1+a)$, apply six Newton steps and return $(z-z_{n-1})/h$ before storing the new flux. The derivative stays positive. The linear-core switch sets $b=0$ while preserving the small-signal corner. This core is unbiased and symmetric, so a settled symmetric sine should generate predominantly odd harmonics. At 60 Hz and +12 dB drive the ideal linkage estimate reaches 0.0211 V·s, close to the model knee.

## 10. The gapped output transformer under Class A bias

A DC component of winding current consumes part of the available magnetic excursion. A magnetic circuit estimate for a core with path length $\ell_c$, relative permeability $\mu_r$ and gap $g_a$ is

$$
\mathcal R\approx\frac{\ell_c}{\mu_0\mu_r A_e}+\frac{g_a}{\mu_0 A_e},\qquad
L\approx\frac{N^2}{\mathcal R},\qquad
B_{\rm DC}\approx\frac{NI_Q}{\mathcal R A_e}.
$$

Increasing the gap reduces DC flux for a given current and also reduces inductance. The approximation ignores fringing, leakage and the dependence of permeability on excitation. The software uses an effective biased constitutive law. It does not infer the actual LO1166 gap geometry.

### 10.1 Anchor the curve at the idle current

Let $M(\lambda)=(\lambda+\lambda^3/k^2)/L_m$ describe magnetizing current against total linkage. Let $b$ now denote the DC bias linkage, unrelated to the input cubic coefficient. Use $z=\lambda-b$ as the stored incremental state. Choose $L_m$ so $M(b)=I_Q$ exactly.

| Parameter | Value | Meaning |
|---|---:|---|
| $I_Q$ | 0.050 A | Quiescent output current |
| $b$ | 0.050 V·s | Quiescent linkage |
| $k$ | 0.085 V·s | Cubic scale |
| $L_m=(b+b^3/k^2)/I_Q$ | 1.346 H | Zero-field inductance parameter |
| $R_L$ | 240 Ω | Effective primary-referred load |
| $R_E$ | 5 Ω | Effective current feedback resistance |
| $\beta$ | 0.25 | Output voltage feedback factor |

A resistive secondary termination $R_s$ reflects to $R_L=(N_p/N_s)^2 R_s$. The illustrative 240 Ω could correspond to a turns ratio $\sqrt{240/600}$ into a 600 Ω load. The actual winding ratio is not assumed. Reported software voltage is primary-referred.

The incremental current is

$$
m(z)=M(b+z)-M(b)=\frac{z}{L_m}\left[1+\frac{3b^2+3bz+z^2}{k^2}\right].
$$

The factored expression avoids subtracting two close DC currents. The term $3bz^2/(L_mk^2)$ creates even-order curvature. The derivative is

$$
m'(z)=\frac{1+3(b+z)^2/k^2}{L_m}>0,\qquad L_{\rm inc}=\frac1{m'(0)}\approx0.661\ \mathrm H.
$$

The linear comparison uses $m_{\rm lin}(z)=m'(0)z$. Simply removing the cubic from the total current law would change the slope at the biased operating point. Matching slope isolates curvature more cleanly.

### 10.2 Energy check

The total magnetic energy is $W(\lambda)=[\lambda^2/2+\lambda^4/(4k^2)]/L_m$. Define incremental energy $E(z)=W(b+z)-W(b)-I_Qz$. Then $E(0)=0$, $E'(z)=m(z)$ and $E''(z)=m'(z)>0$. The incremental energy is nonnegative and its time derivative is $m(z)v$. This is a reversible storage model. It does not dissipate energy through a hysteresis loop.

## 11. Solve the output transistor and core together

This is the main architectural difference from a static clipper followed by a transformer effect. The current requested by the core enters the transistor equation during the same sample.

Let $v$ denote primary voltage in the chosen positive current direction. With $j$ the incremental collector current, the simplified circuit obeys

$$
\dot z=v,\quad j=m(z)+v/R_L,\quad I=I_Q+j,
$$

$$
nx=V_T\ln(I/I_Q)+R_Ej+\beta v.
$$

The first term describes incremental base-emitter voltage. The second represents emitter degeneration. The third introduces local voltage feedback. We lump winding and amplifier effects into an idealized topology. Leakage inductance, winding resistance, high-frequency capacitance, finite transistor beta and full driver-card bias networks are omitted.

### 11.1 Set the local gain

Let $r=R_E+V_T/I_Q=5.517$ Ω. Choose $n=\beta+r/R_L=0.2729875$. In the small-signal limit,

$$
nx=(\beta+r/R_L)v+r z/L_{\rm inc}.
$$

With $\dot z=v$, the normalized transfer is

$$
\frac{V(s)}{X(s)}=\frac{s}{s+r/(nL_{\rm inc})}.
$$

The predicted corner is about 4.87 Hz. At 60 Hz this alone predicts roughly −0.029 dB. The linearized-core driver probe measures −0.0301 dB. The BJT equation remains nonlinear even in that probe. This is a local check on the normalization and magnetic slope.

### 11.2 One implicit unknown

Backward Euler gives $z_n=z_{n-1}+hv$. Substitute it into $j(v)$ and solve

$$
F(v)=V_T\ln\left(1+\frac{m(z_{n-1}+hv)+v/R_L}{I_Q}\right)
+R_E[m(z_{n-1}+hv)+v/R_L]+\beta v-nx.
$$

For positive $I$,

$$
F'(v)=\left(\frac{V_T}{I}+R_E\right)
\left[h m'(z_{n-1}+hv)+\frac1{R_L}\right]+\beta>0.
$$

There is at most one admissible interior root. The algorithm uses the following sequence.

1. Hold the previous flux fixed. Start at zero volts with illustrative limits of −22 and +18 V.
2. Evaluate trial current. If it is nonpositive, move the lower bound upward and bisect. Never take the logarithm of a nonpositive number.
3. For a conducting trial, tighten the interval using the residual sign. Accept a Newton proposal only inside it. Otherwise bisect. A separate upper-limit check handles positive overload.
4. Stop at $10^{-11}$ V residual or after 32 iterations. Near floating-point cutoff use the upper bracket when the candidate current would be nonpositive. Commit flux exactly once.
5. Return the primary voltage. The drive compensation comes after this operation.

The voltage bounds are software compliance limits. An overloaded solution may sit at a boundary and need not satisfy the unconstrained equality. The finite cap bounds work, without guaranteeing arbitrary-input convergence. The moderate-drive regression checks current and the actual residual. The overload regression checks voltage, current domain and recovery separately. A production build should count rail hits, invalid brackets and exhausted iterations.

### 11.3 Why the low shelf changes distortion

At 60 Hz a +6 dB **shelf setting** gives roughly +3 dB at the modeled 60 Hz midpoint. That increases voltage excursion by about 1.413 there. Far below the transition the ratio approaches 1.995 before the other filters intervene. The input core sees neither of these increases. The output core sees the changed spectrum and its DC-offset cubic term converts part of the change into even harmonics. Moving drive across the EQ is therefore not a transparent graph optimization.

## 12. Missing magnetic behaviors and how to add them

For a leakage extension distinguish winding terminal voltage from induced voltage. Add $R_w i+L_\sigma(i_n-i_{n-1})/h$ to the series voltage budget before evaluating the sensed terminal voltage. Subtract the idle winding drop when using incremental coordinates. Retain previous current until convergence. A parallel loss resistance adds $v/R_{\rm loss}$ to the load current. A winding capacitance adds $C_w(v-v_{n-1})/h$ and needs another history value. Measure whether feedback senses terminal or induced voltage before fitting.

For hysteresis, a single-valued $m(z)$ is insufficient. Measure winding voltage and current with sensor phase correction. Estimate linkage by integrating the induced voltage after removing winding drops and sensor offsets. Subtract reflected load current to isolate magnetizing current. Compare increasing and decreasing excursions and decreasing-amplitude minor loops. Under passive sign convention the dissipated energy per cycle is $\oint i_m\,d\lambda$. A repeatable nonzero loop warrants a stateful model.

For a candidate hysteresis law compute every trial from the same previously accepted history. Commit its state only when the electrical solve is complete. Advancing the magnetic model on each Newton trial makes sound depend on the iteration count. Keep the unbiased input and biased output measurements separate.

## 13. Oversampling and Relay DAW integration

### 13.1 Fixed latency

The module uses the Relay 550 resampling convention. Zero-stuff each frame to four internal frames and multiply the nonzero sample by four. Interpolate before the nonlinear stages. Filter again before decimating on phase zero. The 129-tap Blackman-windowed sinc uses $m=i-64$,

$$
w_m=0.42+0.5\cos(\pi m/64)+0.08\cos(\pi m/32),\qquad
h_m=w_m\frac{\sin(\pi m/4)}{\pi m}.
$$

Use 0.25 at $m=0$ and divide by the complete tap sum. Each symmetric FIR contributes 64 internal frames. Fixed delay is $(64+64)/4=32$ host frames, or 0.667 ms at 48 kHz. The host should compensate this transport delay even when EQ is off. The frequency-dependent phase of the RLC and coupling sections is part of the effect.

Oversampling reduces in-band aliases. It cannot remove all of them. For example, at 48 kHz the third harmonic of 10 kHz would fold to 18 kHz without oversampling. Here it can be attenuated before decimation. Hard rail corners also produce harmonics above the internal Nyquist. Use a much higher-rate offline path for alias-reference testing.

### 13.2 Ownership and memory

| Zig type | Responsibility | Lifetime |
|---|---|---|
| Settings | Frequency enums, gain, drive, trim and diagnostic switches | Document snapshot |
| Plan | Four coefficient sets, RLC constants, FIR taps and scalar parameters | Prepared off-thread and published read-only |
| Stereo | Two independent channels | One instance per insert |
| Channel | Two FIR histories, four section states, RLC current and voltage, two magnetic states and coupling memory | Persistent across blocks |
| Host channels | Equal-length, disjoint, writable f32 slices | One callback |

The x86-64 test build reported 1,320 bytes per Plan and 4,384 bytes per Stereo. At 128 separate settings and instances the combined footprint is 730,112 bytes, excluding allocator overhead, scratch routing buffers and overlapping revisions. Share identical FIR taps in a production implementation.

Initialize `var state = Stereo{};` once. On the control thread create `const plan = try Plan.prepare(48000, .{ .low = .h60, .bass = 3, .mid = .h700, .presence = -2, .air = 2 });`. In a callback invoke `state.process(&plan, left, right)`. A false return indicates unequal lengths and leaves the buffers unchanged. Never pass overlapping stereo planes. Require finite, sensibly bounded audio from upstream. The prototype has no nonfinite audio recovery or output safety limiter.

The graph compiler may execute this insert in place only after all other readers have consumed the old input. Avoid concurrent calls on the same state. `eq = false` bypasses the high-pass and three EQ bands while leaving the magnetic and Class A path active. A full hard bypass needs a separate 32-frame dry delay. `linear_core = true` linearizes both magnetic curves while preserving their local slopes and leaves both transistor models active.

### 13.3 Changes during playback

The code assumes fixed settings during a run. Treat filter switches as changes of state representation. In a physical circuit a switch can preserve capacitor charge or inductor flux depending on its wiring. Blindly copying an old current into a different inductance can introduce an energy step. For ideal continuity of linkage and charge use $i_{\rm new}=L_{\rm old}i_{\rm old}/L_{\rm new}$ and $v_{\rm new}=C_{\rm old}v_{\rm old}/C_{\rm new}$ only if those are actually the same storage elements. Relay's synthesized branches need a documented transition policy.

For a robust first implementation prepare a second plan and state, prime with retained input and crossfade aligned outputs. At 48 kHz a 10 ms fade spans 480 frames, while the coupling state alone may require about 33,200 pre-roll frames for 60 dB decay. A short crossfade does not recreate history. For trim-only edits keep the same state and apply a smoothed output ramp. Bypassed stages freeze their current histories in this example. Reset or prime before enabling them again.

## 14. What the measurements establish

### 14.1 Low cut, shelves and resonator

The 80 Hz high-pass test disables all nonlinear stages. It drives the internal core at 192 kHz and compares the response with $-10\log_{10}[1+(\tan(\pi f_c/F)/\tan(\pi f/F))^6]$.

| Frequency | Gain dB |
|---:|---:|
| 20 Hz | −36.1247 |
| 40 Hz | −18.1291 |
| 80 Hz | −3.0103 |
| 160 Hz | −0.0673 |

The 20 to 40 Hz difference is about 18 dB. The corner octave differs because it includes the transition. The six rendered mid positions reach +12 dB within the test tolerance. The shelf tests check +8 dB at 12 kHz for +16 dB travel and −6 dB at 110 Hz for −12 dB travel. Analytic edge checks span four host rates, all six centers and three gain magnitudes. Opposite-gain time-domain tests verify cancellation separately.

### 14.2 Separate-stage harmonic probes

Each full-path measurement uses a 48 kHz host, a fresh state, a 0.5-peak sine and neutral EQ. Discard one second and measure the last 0.2 seconds, containing 12 periods at 60 Hz or 200 at 1 kHz. The same two FIRs remain active for all comparisons. H2 and H3 are relative to the measured fundamental in dBc.

| Hz | Drive dB | Enabled stages | Fundamental dB | H2 dBc | H3 dBc |
|---:|---:|---|---:|---:|---:|
| 60 | 0 | Input core | −0.0052 | Below −150 | −65.05 |
| 60 | 0 | Preamp and coupling | −0.0302 | −39.90 | −59.51 |
| 60 | 0 | Driver with linearized core | −0.0301 | −63.77 | −86.05 |
| 60 | 0 | Driver with biased nonlinear core | −0.0302 | −52.76 | −92.22 |
| 60 | 0 | Complete | −0.0657 | −38.12 | −58.81 |
| 60 | +12 | Input core | −0.0159 | Below −150 | −41.07 |
| 60 | +12 | Preamp and coupling | −1.3215 | −24.65 | −21.40 |
| 60 | +12 | Driver with linearized core | −0.0533 | −47.15 | −55.18 |
| 60 | +12 | Driver with biased nonlinear core | −0.0572 | −39.86 | −57.76 |
| 60 | +12 | Complete | −1.3748 | −23.49 | −21.55 |
| 1,000 | 0 | Driver with linearized core | −0.0015 | −69.51 | −94.64 |
| 1,000 | 0 | Driver with biased nonlinear core | −0.0015 | −69.31 | −94.62 |
| 1,000 | 0 | Complete | −0.0289 | −39.62 | −59.42 |
| 1,000 | +12 | Complete | −1.3236 | −24.50 | −21.40 |

At zero drive the output-stage H2 increases by 11.01 dB at 60 Hz and 0.20 dB at 1 kHz when magnetic curvature is enabled. The third harmonic actually decreases in the first case. The transistor and core form one nonlinear system. Adding their isolated harmonic levels in dB would be wrong.

For $N$ coherent samples the implementation estimates

$$
A_k=\frac2N\left|\sum_{n=0}^{N-1}y_n e^{-j2\pi kfn/F_s}\right|,\quad
G=20\log_{10}(A_1/A_{\rm in}),\quad H_k=20\log_{10}(A_k/A_1).
$$

H2 of −38.12 dBc corresponds to about 1.24% of the fundamental. **This is an intentionally conspicuous color setting.** The manufacturer's distortion specification is much lower under its stated hardware test conditions. Neither the voltage calibration nor the bandwidth and termination are matched here. Do not present these results as measurements of a 1073. The reported H2 and H3 do not constitute a full THD+N result. Extremely low numbers can be dominated by numerical precision.

## 15. Listening experiments for electronic production

| Source | Starting controls | What to isolate |
|---|---|---|
| Drum-machine kick | HP off, 60 Hz +3, 700 Hz −2, air +1 | Listen for low-frequency tail growth and compare linear-core mode |
| Mono synth bass | HP off, 110 Hz +2, 1.6 kHz +2 | Compare increasing preamp drive with raising the low shelf |
| Acid lead | HP 80, 3.2 kHz +2, air +1 | Check resonance peaks before increasing drive |
| Polyphonic pad | HP 160, 360 Hz −3, air +2 | Evaluate space against bass with the complete mix playing |
| Drum bus | HP off, 110 Hz +1, 4.8 kHz +1 | Compare matched output levels with the preamp enabled and disabled |

All gains are dB. Begin at low drive, particularly on stacked instruments. A useful control experiment is to set the clean path with `.input=false`, `.pre=false` and `.output=false`, leaving EQ on. Match fundamental or perceived level after each change. Check stereo bass and transient peaks separately. The 50 Hz high-pass can materially reduce the fundamental of an 808-style bass sound.

## 16. Production roadmap and calibration

**Profile first.** The direct implementation performs $5\times129=645$ FIR tap products per host frame per channel. Stereo at 48 kHz requires 61.92 million tap products per second. Per channel per host frame the maximum iteration counts are 24 input-core, 48 preamp and 128 output-driver steps. Logarithms and exponentials make some iterations substantially more expensive than others. No callback utilization or hardware throughput is inferred from these counts.

Split interpolation into phases $u[4n+r]=4\sum_k h[4k+r]x[n-k]$. Fold the symmetric decimation kernel and use contiguous histories. Share plan constants and precompute the RLC history multiplier. The preamp is memoryless before AC coupling, making it a good candidate for an interpolated table over a declared voltage range. Compare maximum value and slope errors at the overload knee. The output driver is stateful, so a one-dimensional input table would discard flux history. Benchmark a warm-started solver against the bounded reference. Keep a safeguarded fallback and expose counters.

**Identify a hardware target.** Record the revision, mic or line path, gain setting, external load and converter loopback. Start with low-level flat sweeps. Fit the HP slope and corner, shelf midpoints, mid half-gain edges, then combinations. Divide complex measurements by the flat response where the signal-to-noise ratio is adequate. Optimize magnitude and phase with a loss such as $\sum_i w_i[(M_i-\hat M_i)^2+\eta(1-\cos(\phi_i-\hat\phi_i))]$. Hold out switch combinations and a second gain level.

**Fit nonlinear behavior.** Measure amplitude sweeps at 40, 60, 100, 1,000 and 5,000 Hz. Capture harmonic magnitude and phase, fundamental compression, positive and negative clip points and transient recovery. Use a low-frequency tone plus a higher probe to expose modulation sidebands. Change loading within the equipment's specifications and compare model sensitivity. With no internal test points, transistor bias and magnetic parameters may be weakly identifiable. Report the uncertainty rather than assigning guessed component values to a particular card.

**Before live use.** Add finite-input containment, state resets, a cap-exhaustion counter, latency-matched transitions, long silence tests, DC recovery and high-rate alias comparisons. Test insert counts in a real Relay session at 32, 64 and 128 frames. Keep a separate higher-rate offline oracle. Test x86-64 and ARM separately. The included code has no plugin wrapper, metering UI, device backend or real-time deadline qualification.

## 17. Extract and test

The appendix is the only Zig fence. Run the following in the directory containing this Markdown file with Zig 0.14.1 available on PATH.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' Relay_1073_Class_A_Inductor_EQ_Transformer.md > relay_73.zig
zig version
zig fmt --check relay_73.zig
zig test relay_73.zig
zig test relay_73.zig -O ReleaseSafe
```

All 13 tests passed in Debug and ReleaseSafe on the x86-64 Linux test host. The suite checks the RLC equations, rendered mid selectors, shelves and low cut, Class A bias and slope, feedback residuals, magnetic curvature, rejected settings, stereo isolation and partition invariance, impulse alignment, harmonic diagnostics, maximum-gain stress, overload recovery, polarity and EQ bypass. The harmonic test prints measurements and checks for finite fundamental gain. It is not a hardware-match assertion.

## Appendix · Complete native Zig processor and tests

```zig
const std = @import("std");
const T = std.testing;
const pi = std.math.pi;
const over = 4;
const taps = 129;
pub const latency = (taps - 1) / over;
fn lin(g: f64) f64 {
    return std.math.pow(f64, 10, g / 20);
}
fn db(a: f64) f64 {
    return 20 * @log10(a);
}
fn real(i: usize) f64 {
    return @floatFromInt(i);
}
pub const Settings = struct {
    low: enum { off, h35, h60, h110, h220 } = .h110,
    mid: enum { off, h360, h700, h1600, h3200, h4800, h7200 } = .h1600,
    hp: enum { off, h50, h80, h160, h300 } = .off,
    bass: f64 = 0,
    presence: f64 = 0,
    air: f64 = 0,
    drive_db: f64 = 0,
    trim_db: f64 = 0,
    eq: bool = true,
    pre: bool = true,
    input: bool = true,
    output: bool = true,
    linear_core: bool = false,
    invert: bool = false,
};
const Coef = struct {
    b0: f64 = 1,
    b1: f64 = 0,
    b2: f64 = 0,
    a1: f64 = 0,
    a2: f64 = 0,
    fn shelf(f: f64, fs: f64, g: f64, low: bool) Coef {
        if (f == 0 or g == 0) return .{};
        const k = @tan(pi * f / fs);
        const a = lin(g / 2);
        const u: f64 = if (low) 1 else a;
        const v: f64 = if (low) a else 1;
        const d = 1 / u + k / v;
        return .{ .b0 = (u + k * v) / d, .b1 = (k * v - u) / d, .a1 = (k / v - 1 / u) / d };
    }
};
const State = struct {
    a: f64 = 0,
    b: f64 = 0,
    fn tick(s: *State, c: Coef, x: f64) f64 {
        const y = c.b0 * x + s.a;
        s.a = c.b1 * x - c.a1 * y + s.b;
        s.b = c.b2 * x - c.a2 * y;
        return y;
    }
};
const q = 1.1;
const Mid = struct {
    r: f64 = 1,
    l: f64 = 1,
    inv_c: f64 = 1,
    delta: f64 = 0,
    inv: f64 = 0,
    dt: f64 = 0,
    fn make(f: f64, fs: f64, g: f64) Mid {
        if (f == 0 or g == 0) return .{};
        const k = 2 * fs;
        const w = k * @tan(pi * f / fs);
        const l = 100 / w;
        const r0 = w * l / q;
        const a = lin(g / 2);
        const r = r0 / a;
        const ic = l * w * w;
        return .{ .r = r, .l = l, .inv_c = ic, .delta = r0 * a - r, .inv = 1 / (k * l + r + ic / k), .dt = 1 / k };
    }
};
const Tank = struct {
    i: f64 = 0,
    vc: f64 = 0,
    last: f64 = 0,
    fn tick(s: *Tank, p: Mid, x: f64) f64 {
        if (p.delta == 0) return x;
        const j = p.inv * (x + s.last + (p.l / p.dt - p.r - p.inv_c * p.dt) * s.i - 2 * s.vc);
        s.vc += p.inv_c * p.dt * (j + s.i);
        s.i = j;
        s.last = x;
        return x + p.delta * j;
    }
};
const vt = 0.02585;
// Invert the emitter-degenerated BJT relation in log current.
fn preamp(x: f64) f64 {
    const ri = 0.22;
    const u = 0.045 * x;
    var t = if (u >= 0) @log(1 + u / ri) else u / (vt + ri);
    for (0..12) |_| {
        const a = ri * @exp(t);
        const e = vt * t + a - ri - u;
        if (@abs(e) < 1e-13) break;
        t -= e / (vt + a);
    }
    return @min(@exp(t) - 1, 1.25) * (vt + ri) / 0.045;
}
const Input = struct {
    z: f64 = 0,
    fn tick(s: *Input, x: f64, h: f64, linear: bool) f64 {
        const a = h * 12;
        const b: f64 = if (linear) 0 else 2500;
        const rhs = s.z + h * x;
        var z = rhs / (1 + a);
        for (0..6) |_| {
            const m = a * b * z * z;
            z -= (z * (1 + a + m) - rhs) / (1 + a + 3 * m);
        }
        const y = (z - s.z) / h;
        s.z = z;
        return y;
    }
};
const iq = 0.05;
const bias = 0.05;
const knee = 0.085;
const lm = (bias + bias * bias * bias / (knee * knee)) / iq;
const load = 240.0;
const re = 5.0;
const feedback = 0.25;
const norm = feedback + (re + vt / iq) / load;
fn mag(z: f64, linear: bool) f64 {
    const d = if (linear) @as(f64, 0) else z * (3 * bias + z);
    return z * (1 + (3 * bias * bias + d) / (knee * knee)) / lm;
}
fn grad(z: f64, linear: bool) f64 {
    const u = if (linear) bias else bias + z;
    return (1 + 3 * u * u / (knee * knee)) / lm;
}
const Driver = struct {
    z: f64 = 0,
    fn tick(s: *Driver, x: f64, h: f64, linear: bool) f64 {
        var lo: f64 = -22;
        var hi: f64 = 18;
        var v: f64 = 0;
        for (0..32) |_| {
            const z = s.z + h * v;
            const j = mag(z, linear) + v / load;
            const i = iq + j;
            if (i <= 0) {
                lo = v;
                v = (lo + hi) * 0.5;
                continue;
            }
            const e = vt * @log(i / iq) + re * j + feedback * v - norm * x;
            if (@abs(e) < 1e-11) break;
            if (e > 0) hi = v else lo = v;
            const de = (vt / i + re) * (h * grad(z, linear) + 1.0 / load) + feedback;
            const next = v - e / de;
            if (next >= hi and hi == 18 and e < 0) {
                const jj = mag(s.z + h * hi, linear) + hi / load;
                if (vt * @log((iq + jj) / iq) + re * jj + feedback * hi <= norm * x) {
                    v = hi;
                    break;
                }
            }
            v = if (next > lo and next < hi) next else (lo + hi) * 0.5;
        }
        // Near cutoff the log-domain root can be closer to zero
        // current than floating point permits. Keep the conducting side.
        if (iq + (mag(s.z + h * v, linear) + v / load) <= 0) v = hi;
        s.z += h * v;
        return v;
    }
};
const Fir = struct {
    buf: [taps]f64 = @splat(0),
    pos: usize = 0,
    fn push(s: *Fir, x: f64) void {
        s.buf[s.pos] = x;
        s.pos = (s.pos + 1) % taps;
    }
    fn read(s: *const Fir, h: *const [taps]f64) f64 {
        var y: f64 = 0;
        for (h, 0..) |b, i| y += b * s.buf[(s.pos + taps - 1 - i) % taps];
        return y;
    }
};
pub const Plan = struct {
    filters: [4]Coef,
    tank: Mid,
    dt: f64,
    drive: f64,
    trim: f64,
    h: [taps]f64,
    flags: Settings,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!(rate >= 44100 and rate <= 192000)) return error.Rate;
        if (!(@abs(c.drive_db) <= 24 and @abs(c.trim_db) <= 24 and @abs(c.bass) <= 16 and @abs(c.air) <= 16 and @abs(c.presence) <= 18)) return error.Range;
        const fs = rate * over;
        var h: [taps]f64 = undefined;
        var sum: f64 = 0;
        for (&h, 0..) |*v, i| {
            const m = @as(f64, @floatFromInt(i)) - 64;
            const w = 0.42 + 0.5 * @cos(pi * m / 64) + 0.08 * @cos(pi * m / 32);
            v.* = if (m == 0) 0.25 else w * @sin(pi * m / 4) / (pi * m);
            sum += v.*;
        }
        for (&h) |*v| v.* /= sum;
        const drive = std.math.pow(f64, 10, c.drive_db / 20);
        const lf = ([_]f64{ 0, 35, 60, 110, 220 })[@intFromEnum(c.low)];
        const mf = ([_]f64{ 0, 360, 700, 1600, 3200, 4800, 7200 })[@intFromEnum(c.mid)];
        const hp = ([_]f64{ 0, 50, 80, 160, 300 })[@intFromEnum(c.hp)];
        var co = [_]Coef{.{}} ** 4;
        if (hp > 0) {
            const k = @tan(pi * hp / fs);
            const u = 1 / (1 + k);
            const v = 1 / (1 + k + k * k);
            co[0] = .{ .b0 = u, .b1 = -u, .a1 = (k - 1) * u };
            co[1] = .{ .b0 = v, .b1 = -2 * v, .b2 = v, .a1 = 2 * (k * k - 1) * v, .a2 = (1 - k + k * k) * v };
        }
        co[2] = Coef.shelf(lf, fs, c.bass, true);
        co[3] = Coef.shelf(12000, fs, c.air, false);
        const sign: f64 = if (c.invert) -1 else 1;
        return .{ .filters = co, .tank = Mid.make(mf, fs, c.presence), .dt = 1 / fs, .drive = 4 * drive, .trim = sign * lin(c.trim_db) / (4 * drive), .h = h, .flags = c };
    }
};
pub const Channel = struct {
    up: Fir = .{},
    down: Fir = .{},
    input: Input = .{},
    driver: Driver = .{},
    tank: Tank = .{},
    states: [4]State = @splat(.{}),
    dc: f64 = 0,
    fn core(s: *Channel, p: *const Plan, x: f64) f64 {
        const c = p.flags;
        var y = x * p.drive;
        if (c.input) y = s.input.tick(y, p.dt, c.linear_core);
        if (c.pre) {
            y = preamp(y);
            s.dc += (y - s.dc) * (10 * p.dt) / (1 + 10 * p.dt);
            y -= s.dc;
        }
        if (c.eq) {
            for (0..3) |j| y = s.states[j].tick(p.filters[j], y);
            y = s.tank.tick(p.tank, y);
            y = s.states[3].tick(p.filters[3], y);
        }
        if (c.output) y = s.driver.tick(y, p.dt, c.linear_core);
        return y * p.trim;
    }
    pub fn tick(s: *Channel, p: *const Plan, x: f64) f64 {
        var y: f64 = 0;
        for (0..over) |i| {
            s.up.push(if (i == 0) x * over else 0);
            s.down.push(s.core(p, s.up.read(&p.h)));
            if (i == 0) y = s.down.read(&p.h);
        }
        return y;
    }
};
pub const Stereo = struct {
    l: Channel = .{},
    r: Channel = .{},
    pub fn process(s: *Stereo, p: *const Plan, left: []f32, right: []f32) bool {
        if (left.len != right.len) return false;
        for (left, right) |*x, *y| {
            x.* = @floatCast(s.l.tick(p, x.*));
            y.* = @floatCast(s.r.tick(p, y.*));
        }
        return true;
    }
};
fn measure(c: Settings, rate: f64, f: f64, amp: f64, full: bool) ![3]f64 {
    const p = try Plan.prepare(rate, c);
    var ch = Channel{};
    var a = [_]f64{0} ** 3;
    var b = a;
    const fs = if (full) rate else rate * over;
    const n: usize = @intFromFloat(fs * 0.2);
    const start = if (full) 5 * n else n;
    for (0..start + n) |j| {
        const w = 2 * pi * f * real(j) / fs;
        const x = amp * @sin(w);
        const y = if (full) ch.tick(&p, x) else ch.core(&p, x);
        if (j >= start) for (0..3) |k| {
            a[k] += y * @cos(w * real(k + 1));
            b[k] += y * @sin(w * real(k + 1));
        };
    }
    var out: [3]f64 = undefined;
    for (0..3) |i| out[i] = 2 * @sqrt(a[i] * a[i] + b[i] * b[i]) / real(n);
    return .{ db(out[0] / amp), db(out[1] / out[0]), db(out[2] / out[0]) };
}
const clean = Settings{ .input = false, .pre = false, .output = false };
test "tank centers, reciprocity and fixed width" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const fs = rate * over;
        for ([_]f64{ 360, 700, 1600, 3200, 4800, 7200 }) |f| {
            for ([_]f64{ 2, 9, 18 }) |g| {
                const a = Mid.make(f, fs, g);
                const b = Mid.make(f, fs, -g);
                const k = @tan(pi * f / fs);
                const t = 0.5 / q;
                const u = @sqrt(1 + t * t) + t;
                for ([_]f64{ k / u, k, k * u }, 0..) |freq, j| {
                    const w = 2 * std.math.atan(freq);
                    const z = 2 * fs * @tan(w / 2);
                    const x = z * a.l - a.inv_c / z;
                    const ga = db(@sqrt(((a.r + a.delta) * (a.r + a.delta) + x * x) / (a.r * a.r + x * x)));
                    try T.expectApproxEqAbs(if (j == 1) g else g / 2, ga, 1e-8);
                }
                var s = Tank{};
                var r = Tank{};
                for (0..4096) |i| {
                    const x = @sin(2 * pi * f * real(i) / fs) + 0.2 * @cos(0.27 * real(i));
                    try T.expectApproxEqAbs(x, r.tick(b, s.tick(a, x)), 1e-8);
                }
            }
        }
    }
}
test "render all six mid selectors" {
    var c = clean;
    c.presence = 12;
    for ([_]f64{ 360, 700, 1600, 3200, 4800, 7200 }, 1..) |f, i| {
        c.mid = @enumFromInt(i);
        const m = try measure(c, 48000, f, 0.1, false);
        try T.expectApproxEqAbs(@as(f64, 12), m[0], 1e-7);
    }
}
test "shelves and HP response" {
    var c = clean;
    c.air = 16;
    try T.expectApproxEqAbs(@as(f64, 8), (try measure(c, 48000, 12000, 0.1, false))[0], 1e-6);
    c = clean;
    c.bass = -12;
    try T.expectApproxEqAbs(@as(f64, -6), (try measure(c, 48000, 110, 0.1, false))[0], 1e-5);
    c = clean;
    c.hp = .h80;
    for ([_]f64{ 20, 40, 80, 160 }) |f| {
        const m = try measure(c, 48000, f, 0.1, false);
        const r = @tan(pi * 80.0 / 192000.0) / @tan(pi * f / 192000);
        try T.expectApproxEqAbs(-10 * @log10(1 + r * r * r * r * r * r), m[0], 1e-5);
        std.debug.print("HP {d:.0} {d:.4}\n", .{ f, m[0] });
    }
}
test "preamp slope, bias and asymmetry" {
    try T.expect(@abs(preamp(0)) < 1e-11);
    try T.expectApproxEqAbs(@as(f64, 1), (preamp(0.0001) - preamp(-0.0001)) / 0.0002, 1e-7);
    try T.expect(preamp(2) + preamp(-2) > 0);
    for ([_]f64{ -5, -1, 0, 1, 5 }) |x| {
        const r = preamp(x) * 0.045 / 0.24585;
        try T.expect(@abs(vt * @log(1 + r) + 0.22 * r - 0.045 * x) < 1e-9);
    }
}
test "driver equilibrium and feedback residual" {
    var s = Driver{};
    const h = 1.0 / 192000.0;
    try T.expect(s.tick(0, h, false) == 0);
    for (0..192000) |i| {
        const x = 3 * @sin(2 * pi * 60 * real(i) * h);
        const v = s.tick(x, h, false);
        const j = mag(s.z, false) + v / load;
        try T.expect(iq + j > 0);
        try T.expect(@abs(vt * @log(1 + j / iq) + re * j + feedback * v - norm * x) < 1e-9);
    }
}
test "linearization and magnetic asymmetry" {
    const eps = 1e-7;
    try T.expectApproxEqAbs(grad(0, false), (mag(eps, false) - mag(-eps, false)) / (2 * eps), 1e-8);
    try T.expect(mag(0.01, false) + mag(-0.01, false) > 0);
    try T.expectApproxEqAbs(@as(f64, 0), mag(0.01, true) + mag(-0.01, true), 1e-12);
}
test "range" {
    try T.expectError(error.Range, Plan.prepare(48000, .{ .air = 17 }));
    try T.expectError(error.Range, Plan.prepare(48000, .{ .bass = std.math.nan(f64) }));
    try T.expectError(error.Rate, Plan.prepare(32000, .{}));
}
test "stereo isolation and partition invariance" {
    const p = try Plan.prepare(48000, .{ .bass = 6, .presence = -4, .air = 9 });
    var a = Stereo{};
    var b = Stereo{};
    var x = [_]f32{0} ** 257;
    x[0] = 0.1;
    var y = x;
    var z = [_]f32{0} ** 257;
    try T.expect(a.process(&p, &x, &z));
    try T.expect(b.process(&p, y[0..37], z[0..37]));
    try T.expect(b.process(&p, y[37..], z[37..]));
    try T.expectEqualSlices(f32, &x, &y);
    for (z) |v| try T.expect(v == 0);
}
test "impulse peak and sizes" {
    const p = try Plan.prepare(48000, .{});
    var s = Channel{};
    var peak: f64 = 0;
    var at: usize = 0;
    for (0..256) |i| {
        const y = @abs(s.tick(&p, if (i == 0) 0.0001 else 0));
        if (y > peak) {
            peak = y;
            at = i;
        }
    }
    try T.expectEqual(@as(usize, latency), at);
    std.debug.print("plan {} stereo {}\n", .{ @sizeOf(Plan), @sizeOf(Stereo) });
}
test "full path level and harmonic measurements" {
    for ([_]f64{ 60, 1000 }) |f| {
        for ([_]f64{ 0, 12 }) |drive| {
            for ([_]Settings{ .{ .pre = false, .output = false }, .{ .input = false, .output = false }, .{ .pre = false, .input = false, .linear_core = true }, .{ .pre = false, .input = false }, .{} }, 0..) |base, j| {
                var c = base;
                c.drive_db = drive;
                const m = try measure(c, 48000, f, 0.5, true);
                try T.expect(std.math.isFinite(m[0]));
                std.debug.print("{d:.0} {d:.0} {} {d:.4} {d:.2} {d:.2}\n", .{ f, drive, j, m[0], m[1], m[2] });
            }
        }
    }
}
test "maximum drive and gain stress" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .bass = 16, .presence = 18, .air = 16, .drive_db = 24, .mid = .h360, .low = .h220 });
        var s = Channel{};
        for (0..12000) |i| {
            const x = @sin(2 * pi * 360 * real(i) / rate);
            const y = s.tick(&p, x);
            try T.expect(std.math.isFinite(y) and @abs(y) < 2);
        }
    }
}
test "driver cutoff and overload recovery" {
    var s = Driver{};
    const h = 1.0 / 192000.0;
    for (0..192000) |i| {
        const x: f64 = if (i < 4800) -100 else if (i < 9600) 100 else 0;
        const v = s.tick(x, h, false);
        try T.expect(v >= -22 and v <= 18);
        try T.expect(iq + (mag(s.z, false) + v / load) >= 0);
    }
    try T.expect(@abs(s.z) < 1e-8);
}
test "polarity and eq bypass preserve color" {
    const p = try Plan.prepare(48000, .{ .eq = false, .air = 16, .bass = 14, .hp = .h300 });
    const b = try Plan.prepare(48000, .{ .invert = true });
    var s = Channel{};
    var t = Channel{};
    for (0..4096) |i| {
        const x = @sin(0.13 * real(i));
        try T.expectApproxEqAbs(s.tick(&p, x), -t.tick(&b, x), 1e-11);
    }
}
```
