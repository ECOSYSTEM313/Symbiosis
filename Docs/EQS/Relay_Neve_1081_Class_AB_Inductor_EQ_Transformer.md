# Relay 81 | A Neve 1081-inspired four-band channel in native Zig

**Class AB conduction, switched inductor EQ and transformer saturation**  
Zig 0.14.1 · Two independent channels · f64 simulation · f32 or f64 host · 4× internal rate · 96 host frames of fixed delay

Try a 1 kHz sine first. Hold the signal and transformer load fixed, then change the output stage's idle current. The third harmonic changes even though the output is well below clipping. Next, keep the bias fixed and change the tone to 60 Hz. The transformer's magnetic excursion increases dramatically. This guide gives you the equations, a coupled circuit solver and separate tests to tell those effects apart.

The reference is an **original reduced-order software model**. Its switches follow the 1081 Classic layout. Its damping, component values, magnetic knees, voltage scaling, transistor bias and feedback factor are experimental calibration values. No physical 1081 was measured. The code models the output pair and transformer together, uses separate input magnetics and represents the equalizer with discrete-time reactive states. It does not reproduce the entire original amplifier circuit.

## Reading map

| Sections | What to build or verify |
|---|---|
| 1–2 | Identify the hardware controls and construct the signal graph |
| 3–5 | Derive Class AB crossover behavior, current sharing and output loading |
| 6–9 | Synthesize four switched EQ bands, two Q modes and both cut filters |
| 10–12 | Model input and output flux, solve the coupled circuit and check energy |
| 13–14 | Integrate f64 processing into Relay and reproduce the measurements |
| 15–17 | Calibrate, optimize, audition and build the source |
| Appendix | One self-contained Zig source file including tests |

## 1. Decide what the reference actually specifies

[AMS Neve's 1081 Classic description and specifications](https://www.ams-neve.com/outboard/1081-range/1081-classic/) identify a discrete Class AB design, transformer-balanced inputs, a non-gapped balanced output transformer, two selectable-Q presence bands and selectable bell or shelf responses for the outer bands. The manufacturer describes the two cut filters separately from the four tone bands. The [1081 Gold Label service manual](https://funkwerkes.com/web/wp-content/techdocs/MixedProAudio/Neve1081-Manual.pdf) documents the switch assemblies, inductors and amplifier modules. The [Universal Audio 1081 control reference](https://media.uaudio.com/support/downloads/UADManual_61.pdf#page=355) provides a cross-check on the frequency labels. It describes a software implementation of the hardware.

| Function | Switch values in Hz | Relay response |
|---|---|---|
| Low cut, HP | 27, 47, 82, 150, 270 | Third-order high-pass |
| LF | 33, 56, 100, 180, 330 | Low shelf or bell |
| Low presence, LMF | 220, 270, 330, 390, 470, 560, 680, 820, 1,000, 1,200 | Normal or high Q bell |
| High presence, HMF | 1,500, 1,800, 2,200, 2,700, 3,300, 3,900, 4,700, 5,600, 6,800, 8,200 | Normal or high Q bell |
| HF | 3,300, 4,700, 6,800, 10,000, 15,000 | High shelf or bell |
| High cut, LP | 3,900, 5,600, 8,200, 12,000, 18,000 | Third-order low-pass |

Each switch also accepts zero for off. The four gain controls are continuous from −18 to +18 dB. There are 30 band positions plus ten cut-filter positions, counting repeated frequencies on separate bands. Both cuts have an 18 dB/octave asymptote. Frequency labels and asymptotic slopes do not uniquely determine a transfer function. The program chooses Butterworth cut sections, reciprocal first-order shelves and an actively summed RLC realization for each enabled bell.

**Differences from Relay 73.** The 1073-inspired design used one presence band, a fixed high shelf and an output core biased by net quiescent current. Here the upper and lower presence bands have separate width switches. The output pair can carry substantial internal idle current while the balanced transformer's modeled net idle current is zero. The distinction is central to both the circuit equations and the harmonic tests.

## 2. Define the path and units

```mermaid
flowchart TD
    A["Stereo host planes"] --> B["Interpolate 4× and scale"]
    B --> C["Input magnetics"]
    C --> D["Low cut and high cut"]
    D --> E["LF, low presence, high presence, HF"]
    E --> F["Rail limit"]
    F --> G["Class AB pair and output transformer"]
    G --> H["Trim and polarity"]
    H --> I["Low-pass and decimate"]
```

This is the reference processing order. The signal sees one nonlinear input block and one coupled nonlinear output block. Filter sections are linear at a fixed setting. Their order commutes mathematically in exact arithmetic, but filters cannot freely move across the nonlinear blocks. The model does not include internal EQ amplifier clipping, a microphone source network, or every gain switch and feedback connection of an original unit.

Host frames arrive at $F_s$, internal samples at $F=4F_s$ and the internal step is $h=1/F$. With input drive $d$ dB and output trim $t$ dB,

$$
D=4\,10^{d/20},\qquad x_v=Dx,\qquad T=\sigma\,10^{t/20}/D,\quad \sigma\in\{-1,+1\}.
$$

The 4 is an illustrative volts-per-normalized-peak scale. A 0.5-peak sine requests 2 V peak at zero drive and 7.962 V at +12 dB. This voltage scale is separate from the factor four in zero-insertion interpolation. Inverse drive compensation preserves nominal linear gain. It does not recover distortion or undo the EQ.

The hardware input gain switch and the software drive knob serve different purposes. The prototype accepts a DAW signal, defaults to zero drive and permits ±24 dB. The electrical example uses primary-referred voltages. To calibrate a converter for which a sine at $d_r$ dBFS corresponds to $u_r$ dBu use $V_{\rm peak,FS}=\sqrt2(0.775)10^{(u_r-d_r)/20}$. Apply the measured input attenuation and turns ratios before comparing these numbers to the modeled nodes.

## 3. Class AB from two transistor currents

### 3.1 Quiescent current and crossover

An idealized complementary push-pull stage has a sourcing device and a sinking device. At silence, bias allows a current $I_Q$ in each device. With matched currents the load sees zero net current. With signal, one current grows while the other decreases. The finite overlap softens the transition through zero. In a physical Class AB stage each device conducts appreciably for more than half a cycle under the appropriate large-signal condition. An exponential approximation approaches negligible current continuously, so it does not impose a literal zero-current switch.

The fastest way to see the difference between idle current and load current is to keep two quantities separate:

$$
i=i_+-i_-,\qquad i_{\Sigma}=i_++i_-.
$$

The first drives the load. The second is relevant to supply draw and dissipation. Injecting $i_\Sigma$ into a balanced transformer would incorrectly magnetize it at rest.

For a matched, idealized complementary emitter pair at constant temperature, neglecting base current, Early effect and emitter resistors during this derivation, write

$$
i_+=I_Qe^{u/V_T},\qquad i_-=I_Qe^{-u/V_T},\qquad V_T=k_BT/q_e.
$$

The model uses $V_T=25.85$ mV. The effective junction drive $u$ is measured relative to the bias point. This is a local model of the output handoff. It is not a differential pair with a fixed current tail, which would lead to a different transfer.

### 3.2 Eliminate the internal voltage

Subtracting and multiplying the currents gives

$$
i=2I_Q\sinh(u/V_T),\qquad i_+i_-=I_Q^2.
$$

Invert the monotonic current equation:

$$
u(i)=V_T\operatorname{asinh}\left(\frac{i}{2I_Q}\right).
$$

The two branch currents can be reconstructed from terminal current alone:

$$
i_\pm=\tfrac12\left(\sqrt{i^2+4I_Q^2}\pm i\right).
$$

At large positive current the expression for the small branch subtracts nearly equal numbers. Compute $I_{\rm big}=(\sqrt{i^2+4I_Q^2}+|i|)/2$, then $I_{\rm small}=I_Q^2/I_{\rm big}$. Assign by sign. The source's `pair` function tests this identity. The inner loop uses the inverse voltage law directly, avoiding the cost of reconstructing both currents.

| Net load current | Sourcing current | Sinking current | Bias |
|---:|---:|---:|---:|
| 0 mA | 4.000 mA | 4.000 mA | 4 mA |
| +4 mA | 6.472 mA | 2.472 mA | 4 mA |
| +12 mA | 13.211 mA | 1.211 mA | 4 mA |
| −12 mA | 1.211 mA | 13.211 mA | 4 mA |

At $i=0$, each device still carries 4 mA. At 12 mA net current the partner still contributes over 1 mA. This is why the software treats crossover as a continuous change of incremental impedance.

## 4. Crossover distortion and negative feedback

Represent the portion of the nonlinear drop left by local feedback as

$$
V_{\rm AB}(i)=\eta V_T\operatorname{asinh}(i/(2I_Q)),\quad
r_{\rm AB}(i)=\frac{\eta V_T}{\sqrt{i^2+4I_Q^2}}.
$$

Here $\eta=0.35$ is a fitted-style parameter chosen for experimentation. It is not the measured loop gain of a BA340 card. Linear resistive losses are folded into the equivalent series resistance. At zero current $r_{\rm AB}(0)=\eta V_T/(2I_Q)$.

| Idle current per branch | Incremental resistance at zero |
|---:|---:|
| 0.05 mA | 90.475 Ω |
| 0.50 mA | 9.0475 Ω |
| 4.00 mA | 1.13094 Ω |
| 12.00 mA | 0.37698 Ω |

The underbiased model has more incremental loss near zero than at larger excursion. Because the drop is in series with the load, this produces gain variation through crossover even when the signal never approaches a supply rail.

### 4.1 Predict third-harmonic behavior

For $|i|\ll2I_Q$, expand the inverse law:

$$
V_{\rm AB}(i)\approx\eta V_T\left[\frac{i}{2I_Q}-\frac{i^3}{48I_Q^3}+\frac{3i^5}{1280I_Q^5}\right].
$$

Around midband, ignore leakage and magnetizing current temporarily. The drive condition becomes $x\approx ai-bi^3$ with

$$
a=R+R_L+\eta V_T/(2I_Q),\qquad b=\eta V_T/(48I_Q^3).
$$

Inverting through third order gives $i\approx x/a+bx^3/a^4$. For $x=X\sin\theta$, use $\sin^3\theta=(3\sin\theta-\sin3\theta)/4$. The weakly nonlinear third-harmonic ratio is approximately $bX^2/(4a^3)$. At 4 mA bias, $R=35$ Ω, $R_L=600$ Ω and $X=2$ V, the estimate is about −98.8 dBc. The rendered result is −99.53 dBc. The approximation becomes poor near cutoff, magnetic saturation or the rails. Do not extrapolate the cubic formula into the 0.05 mA trial.

The matched pair has odd symmetry. A symmetric sine and unbiased core at steady state should therefore contain predominantly odd harmonics. Even harmonics can appear with device mismatch, offsets, asymmetric limiting, residual flux or a measurement window containing a transient. A small H2 alone cannot identify the topology.

### 4.2 Bias, temperature and model boundaries

At constant current, increasing temperature changes $V_T$ and the device saturation currents. For a physical stage the bias circuit also changes the operating point. Raising idle current can reduce crossover error while increasing standing dissipation. With ideal symmetric supplies of magnitude $V_S$, quiescent supply power for the ideal pair is approximately $2V_S I_Q$. The simulation changes $I_Q$ without solving a thermal circuit. Its bias knob is a software diagnostic.

A thermal extension can use $C_\theta\dot T_j=P-(T_j-T_a)/R_\theta$. With constant power over a slow update interval $\Delta$, the exact first-order update is $T'_j=T_a+R_\theta P+(T_j-T_a-R_\theta P)e^{-\Delta/(R_\theta C_\theta)}$. Fit the relationship between junction temperature and quiescent current from data before introducing slow bias drift. The included code assumes constant temperature and bias.

## 5. Distinguish clipping, crossover and magnetic loading

The software applies $\operatorname{clamp}(x,-14,14)$ V to the output drive when both `output` and `ab` are enabled. The supply limit is deliberately simple. Its corners can create strong high-order content. The real output network's load-dependent swing and overload recovery would require transistor, supply and reactive feedback data.

The crossover voltage is evaluated using the current drawn by the transformer and reflected load during the same sample. This distinguishes the model from a static nonlinearity followed by an unrelated filter. At 60 Hz a given primary voltage demands more magnetizing current than at 1 kHz. The Class AB voltage drop therefore depends on the same electrical state that determines the magnetic waveform.

| Diagnostic setting | Active behavior |
|---|---|
| `input=false`, `output=false` | EQ and rate conversion only |
| `input=true`, `output=false` | Input magnetic circuit plus EQ |
| `input=false`, `output=true`, `ab=false` | EQ and output transformer without AB drop or rails |
| `input=false`, `linear_core=true`, `output=true`, `ab=true` | Crossover and rails into a linear magnetic load |
| `eq=false` | Bypass cut filters and four bands, retain enabled color stages |
| `invert=true` | Reverse final polarity |

The `linear_core` option removes the fifth-power magnetic term at both ends. It preserves inductance, load and leakage. It does not remove the Class AB nonlinearity. When comparing magnetic and crossover effects keep drive, trim, source and EQ identical.

## 6. Four-band EQ from active inductor branches

A series RLC branch with input $x$, current $i$ and capacitor voltage $v_C$ satisfies

$$
L\dot i=x-R_pi-v_C,\qquad C\dot v_C=i.
$$

Its impedance is $Z=R_p+sL+1/(sC)$. The stored energy $E=(Li^2+Cv_C^2)/2$ changes at rate $\dot E=xi-R_pi^2$. The branch dissipates power. Boost comes from active summation of a signal proportional to its current.

Take $y=x+(R_z-R_p)i$. Since $i=x/Z$,

$$
H(s)=\frac{Ls^2+R_zs+1/C}{Ls^2+R_ps+1/C}.
$$

At $\Omega_0=1/\sqrt{LC}$ the reactive terms cancel and $H(j\Omega_0)=R_z/R_p$. The ratio tends to one at DC and high frequency. The output transimpedance $R_z-R_p$ can be negative for a cut without introducing a negative damping resistor.

### 6.1 Synthesize center, gain and width

Let $g$ be signed dB, $A=10^{g/40}$ and $Q$ the half-gain bandwidth parameter. Choose

$$
Z_0=\sqrt{L/C}=\Omega_0L=100\ \Omega,\quad L=Z_0/\Omega_0,\quad
C=1/(Z_0\Omega_0),\quad R_0=Z_0/Q,
$$

$$
R_p=R_0/A,\qquad R_z=R_0A.
$$

The center voltage ratio is $A^2$. Reversing gain exchanges the two resistances, so boosts and cuts are reciprocal in the linear model. The 100 Ω impedance is a convenient synthetic scaling. It does not assert the original component values. The code represents each switched inductor setting by a prepared effective resonator, not a winding-by-winding netlist.

| Example selector | Continuous L | Continuous C |
|---:|---:|---:|
| 33 Hz | 482.29 mH | 48.229 µF |
| 330 Hz | 48.229 mH | 4.823 µF |
| 1 kHz | 15.915 mH | 1.592 µF |
| 3.3 kHz | 4.823 mH | 482.29 nF |
| 8.2 kHz | 1.941 mH | 194.09 nF |
| 15 kHz | 1.061 mH | 106.10 nF |

The runtime prewarps frequency before calculating L and C. At 1 kHz and +12 dB, $A\approx1.9953$. Normal Q = 0.9 yields $R_p\approx55.69$ Ω and $R_z\approx221.70$ Ω. High Q = 2.4 yields $R_p\approx20.88$ Ω and $R_z\approx83.14$ Ω. The midpoint gain is unchanged. Reduced damping increases current near resonance.

When including winding loss, allocate its measured resistance inside $R_p$. If the winding alone exceeds the required damping, a passive series resistor cannot realize that target. Revisit impedance scaling or the active topology. For small deviations $\Delta f/f\approx-\tfrac12(\Delta L/L+\Delta C/C)$ and $\Delta Q/Q\approx\tfrac12(\Delta L/L-\Delta C/C)-\Delta R/R$. Model left/right component variation once per instance. Randomizing parts every sample would create modulation.

## 7. What the Hi-Q switches actually change

For $X=\Omega L-1/(\Omega C)$,

$$
|H|^2=\frac{R_z^2+X^2}{R_p^2+X^2}.
$$

At half the signed dB gain, $|H|=A$ and $X^2=R_0^2$ for nonzero gain. Write $u=\sqrt{1+1/(4Q^2)}+1/(2Q)$. The edges are $\Omega_0/u$ and $\Omega_0u$. The analog bandwidth is $\Omega_0/Q$ and the octave span is $2\log_2u$. A zero-dB band has no measurable width even though the selected switch can be preserved.

The code chooses Q = 0.8 for LF/HF bells, 0.9 for normal mids and 2.4 for high-Q mids. The hardware documentation establishes the selection, not these numerical values. The pole Q is $AQ$ and zero Q is $Q/A$. A +12 dB boost rings longer than its reciprocal cut even when their half-gain widths agree.

At 48 kHz host rate, 1 kHz center and +12 dB gain, the software computes the following digital edges and verifies them by the impulse response.

| LMF setting | Lower +6 dB | Upper +6 dB | Width | Gain at 500 Hz |
|---|---:|---:|---:|---:|
| Normal | 588.438 Hz | 1,699.228 Hz | 1,110.790 Hz | +4.4690 dB |
| High Q | 813.162 Hz | 1,229.748 Hz | 416.586 Hz | +1.0798 dB |

Hi-Q changes the amount heard an octave away by approximately 3.39 dB in this trial. A higher-Q move can isolate a snare resonance, while a broader move changes more of the drum's body. For an underdamped continuous bell, $T_{60}\approx2AQ\ln(1000)/\Omega_0$. This gives approximately 3.95 ms and 10.53 ms respectively at the same settings. For precise digital decay use $N_{60}=\ln(10^{-3})/\ln\rho$ with dominant pole magnitude $\rho$.

## 8. Integrate the resonator in Zig

Prewarp with $K=2F$ and $\Omega_0=K\tan(\pi f_0/F)$. Let $\tau=1/K=h/2$. Trapezoidal integration gives

$$
L(i_n-i_{n-1})/\tau=x_n+x_{n-1}-R_p(i_n+i_{n-1})-v_n-v_{n-1},
$$

$$
v_n=v_{n-1}+\tau(i_n+i_{n-1})/C.
$$

Substitute the capacitor voltage and solve directly:

$$
i_n=\frac{x_n+x_{n-1}+(L/\tau-R_p-\tau/C)i_{n-1}-2v_{n-1}}
{L/\tau+R_p+\tau/C}.
$$

Update the capacitor using the new and old currents, store $i_n$ and $x_n$, and return $x_n+(R_z-R_p)i_n$. The code calls the half step `Resonator.dt` and the full step `Plan.dt`. The denominator is positive and its reciprocal is computed during preparation.

Set $k=\tan(\pi f_0/F)$. Exact digital edges are $f_-=(F/\pi)\arctan(k/u)$ and $f_+=(F/\pi)\arctan(ku)$. The mapping preserves center but warps bandwidth at the top end. Four-times processing reduces the discrepancy. It does not make all settings sample-rate invariant.

### Optional nonlinear EQ coil

The executable keeps the EQ inductors linear. To explore a coil with saturation, take $i(\lambda)=\lambda[1+(\lambda/\lambda_k)^2]/L_0$. Use flux linkage as state. The trapezoidal residual becomes

$$
F(\lambda_n)=\lambda_n-\lambda_{n-1}-\tau[x_n+x_{n-1}-2v_{n-1}-(R_p+\tau/C)(i_n+i_{n-1})].
$$

Its derivative is $1+\tau(R_p+\tau/C)i'(\lambda_n)>0$. Solve before committing either reactive state. Measure level-dependent resonance movement and harmonic content before enabling this extension. A nonlinear coil will invalidate exact reciprocal cancellation.

## 9. Shelves, pass filters and overlapping controls

The outer bands select either the same active bell engine or a reciprocal shelf. For $p=s/\Omega_0$ choose $H_L=(p+A)/(p+1/A)$ and $H_H=(Ap+1)/(p/A+1)$. The shelf reaches half the signed dB gain at its labeled frequency. A 100 Hz low shelf at +6 dB therefore gives +3 dB at 100 Hz, whereas a bell at that selector gives +6 dB.

For the low shelf use $(U,V)=(1,A)$ and for high use $(A,1)$. With $d=1/U+k/V$, the coefficients are $b_0=(U+kV)/d$, $b_1=(kV-U)/d$ and $a_1=(k/V-1/U)/d$. The shelf is a low-order transfer approximation. It makes no claim about which individual physical winding is used in shelf mode.

The pass filters use a shared third-order Butterworth denominator:

$$
H_{\rm HP}=\frac{p}{1+p}\frac{p^2}{1+p+p^2},\qquad
H_{\rm LP}=\frac1{1+p}\frac1{1+p+p^2}.
$$

The second-order part has Q = 1. Cascading three identical first-order filters would attenuate the selected corner by roughly 9 dB instead of 3 dB. For either path let $u=1/(1+k)$, $v=1/(1+k+k^2)$. Use denominator coefficients $(k-1)u$ in the first section and $2(k^2-1)v,(1-k+k^2)v$ in the second. HP numerators are $u(1,-1)$ and $v(1,-2,1)$. LP numerators are $ku(1,1)$ and $k^2v(1,2,1)$.

The transposed recurrence is $y=b_0x+s_1$, $s'_1=b_1x-a_1y+s_2$ and $s'_2=b_2x-a_2y$. Old $s_2$ is consumed before replacement. The tests check all ten corners and the following 82 Hz high-pass points.

| Frequency | Gain |
|---:|---:|
| 20.5 Hz | −36.12467 dB |
| 41 Hz | −18.12915 dB |
| 82 Hz | −3.01030 dB |
| 164 Hz | −0.06733 dB |

LF and LMF overlap at 330 Hz. HMF and HF share several positions. Two +12 dB bells at the same center give +24 dB in the isolated cascade. With drive at zero, a 0.25-peak host sine becomes 1 V peak at the input reference. A +24 dB boost asks for 15.85 V before color, beyond the example's 14 V drive limit. Lower output trim cannot restore the clipped waveform.


## 10. Input and output transformer saturation

Let $N$ denote turns, $A_e$ core area, $\Phi$ flux, $z=N\Phi$ flux linkage and $B=\Phi/A_e$. In a consistent voltage orientation $v=\dot z$. For a sinusoid,

$$
z_{\rm pk}=\frac{V_{\rm pk}}{2\pi f},\qquad B_{\rm pk}=\frac{V_{\rm rms}}{4.443fNA_e}.
$$

At 2 V peak, the ideal linkage is 5.305 mV·s at 60 Hz and 0.318 mV·s at 1 kHz. The induced voltage is the voltage remaining after series losses. Using source voltage in this estimate gives a first approximation, not the exact steady-state waveform. The [AES transformer engineering brief](https://aes.org/publications/elibrary/elibrary-page/?id=18166) provides background on the significance of flux.

### 10.1 Why the output core starts at zero

An approximate magnetic reluctance is $\mathcal R=\ell_c/(\mu_0\mu_r A_e)+g_a/(\mu_0 A_e)$ with magnetic path length $\ell_c$ and effective air gap $g_a$. The nominal inductance is $N^2/\mathcal R$. A deliberate gap can accommodate a DC magnetizing component at the expense of inductance. In the balanced reference, equal idle currents cancel at the output. No DC offset is inserted into the core law. The use of a non-gapped transformer does not imply unlimited headroom, zero leakage or immunity to DC offsets.

In contrast to the biased core in Relay 73, the 81 model is centered at the origin. Adding a fixed bias simply because each output device conducts at idle would produce an artificial even-order asymmetry.

### 10.2 Magnetizing current and saturation

For an inductance $L_m$ at zero field and linkage scale $z_k$ choose

$$
i_m(z)=\frac{z}{L_m}\left[1+\left(\frac{z}{z_k}\right)^4\right],\qquad
L_{\rm diff}=\left(\frac{di_m}{dz}\right)^{-1}
=\frac{L_m}{1+5(z/z_k)^4}.
$$

At $|z|=z_k$, differential inductance has dropped to one sixth of its low-field value. The fifth-power term is an illustrative saturating magnetization curve. It is single-valued and odd, so it contains no hysteresis, remanence or coercivity. Linkage memory alone is insufficient to represent those phenomena.

| Parameter | Input | Output |
|---|---:|---:|
| Effective series resistance $R$ | 120 Ω | 35 Ω |
| Primary-referred load $R_L$ | 10 kΩ | 600 Ω |
| Low-field $L_m$ | 8 H | 3 H |
| Leakage $L_\sigma$ | 0.8 mH | 0.35 mH |
| Knee $z_k$ | 0.013 V·s | 0.009 V·s |
| AB factor $\eta$ | 0 | 0.35 when enabled |

The two loads are equivalent model values. They do not identify the real turns ratios or the hardware's specified source impedance. For an ideal winding ratio $n=N_p/N_s$, a secondary load reflects as $R_L=n^2R_s$. Refer voltages and impedances to the same side before adding them. The model uses primary voltage with nominal divider compensation $1+R/R_L$ after each active stage. It deliberately leaves reactive and AB losses audible.

At 60 Hz the output's knee estimate is $2\pi60(0.009)=3.39$ V peak. At 1 kHz it is 56.55 V. The nominal 2 V trial stays below both. At +12 dB drive the 7.96 V request is far beyond the 60 Hz estimate. These deliberately contrasting values make it possible to hear and measure the magnetic effect without clipping the 14 V drive rails.

## 11. Coupled electrical solve

### 11.1 Primary voltage and current

Let $x$ be the instantaneous drive voltage, $i$ the total primary current and $v$ the induced voltage across the load. The same solver serves both endpoints. The input uses zero AB drop.

$$
x=v+Ri+L_\sigma\dot i+V_{\rm AB}(i),\qquad
i=\frac v{R_L}+i_m(z),\qquad \dot z=v.
$$

The crucial connection is the total $i$ in $V_{\rm AB}$. Replacing it with $v/R_L$ would ignore the extra current required when the core saturates. Applying the nonlinear term to the previous sample would insert a delay inside the feedback path.

### 11.2 Scalar backward-Euler reduction

At each internal sample, hold $i_o,z_o$ fixed and let

$$
a=L_\sigma/h,\quad r=R+a,\quad w=x+a i_o,\quad
z(v)=z_o+hv,\quad I(v)=i_m(z(v))+v/R_L.
$$

The residual in volts is

$$
F(v)=v+rI(v)+V_{\rm AB}(I(v))-w.
$$

Its derivative is

$$
F'(v)=1+\left(r+\frac{\eta V_T}{\sqrt{I(v)^2+4I_Q^2}}\right)
\left[\frac{1}{R_L}+\frac h{L_m}\left(1+5(z(v)/z_k)^4\right)\right].
$$

Every factor in the added product is nonnegative. With positive physical parameters $F'$ exceeds one. The residual is strictly increasing, and there is one real root. This avoids an iterative loop between an independent transformer and a separate output waveshaper.

Initialize using the linear magnetic law and zero AB drop:

$$
v_0=\frac{w-rz_o/L_m}{1+r(1/R_L+h/L_m)}.
$$

For at most twelve iterations use $v\leftarrow v-F(v)/F'(v)$ and stop when the voltage residual falls below $10^{-12}$ V. After the final trial set $z_n=z_o+hv$ and $i_n=i_m(z_n)+v/R_L$. Only two persistent numbers per core are required. Committing one of them inside the iteration would advance simulated time several times per sample.

**Convergence boundary.** Uniqueness of the root does not establish a universal twelve-step convergence bound. The test sweeps a 13 V peak, 41 Hz source through each model at four rates with 0.05 mA output bias and checks the reconstructed voltage within $10^{-8}$ V. In production add an iteration-exhaustion counter and bounded fallback. A monotone bracket can be constructed by solving the zero-current condition $I(v_i)=0$. Then $F(v_i)=v_i-w$ while $F(w)$ has the sign of $I(w)$. The interval between these points brackets the root. An alternative uses the derivative bound $F'\ge1$ to bracket between a trial $v$ and $v-F(v)$ by the mean value theorem. Budget the fallback explicitly.

## 12. Independent electrical checks

### 12.1 Energy and passivity

The magnetic energy for the chosen law is

$$
W_m(z)=\int_0^z i_m(u)\,du=\frac{z^2}{2L_m}+\frac{z^6}{6L_mz_k^4}.
$$

Multiply the terminal equation by current:

$$
xi=Ri^2+\frac{v^2}{R_L}+V_{\rm AB}(i)i+
\frac{d}{dt}\left[\tfrac12 L_\sigma i^2+W_m(z)\right].
$$

The AB drop has the sign of current and contributes a nonnegative term. This is a power balance for the reduced terminal circuit. It does not account for the transistor supply power or model the amplifier's total efficiency.

For backward Euler, the storage functions are convex, so $W_n-W_o\le h[x_ni_n-Ri_n^2-v_n^2/R_L-V_{\rm AB}(i_n)i_n]$ for a converged step. The difference includes numerical damping. A practical diagnostic integrates that inequality over silence after a driven burst. Positive unexplained energy growth can reveal a feedback sign error, premature history update or failed solve.

### 12.2 Small-signal response

For small excitation set $R'=R+r_{\rm AB}(0)$ and $Z_p=sL_mR_L/(sL_m+R_L)$. Before divider compensation,

$$
H_T(s)=\frac{Z_p}{R'+sL_\sigma+Z_p}=
\frac{sL_mR_L}{s^2 L_\sigma L_m+s(R'L_m+L_\sigma R_L+L_mR_L)+R'R_L}.
$$

For well-separated corners, $f_L\approx(R'\parallel R_L)/(2\pi L_m)$ and $f_H\approx(R'+R_L)/(2\pi L_\sigma)$. With 4 mA bias the output lower corner is about 1.81 Hz. Its estimated upper corner is around 289 kHz. Such an upper corner exceeds the Nyquist limit of several internal clocks. Validate the actual audio-band response using $s=(1-z^{-1})/h$ for the backward-Euler circuit rather than interpreting the continuous estimate as a measured digital roll-off.

The flat output divider correction at low drive predicts $20\log_{10}[(600+35)/(600+35+1.13094)]\approx-0.0155$ dB. The isolated output result at 1 kHz is −0.01689 dB with the linear magnetic path. Differences include finite current swing, leakage, integration and rate conversion.

## 13. Integrate the processor into Relay

### 13.1 Rate conversion

This implementation reuses the 385-tap polyphase design from the Relay 432 mastering reference. The complete waveform passes through the nonlinear path. There is no delayed-dry correction branch inside the filter. For centered index $m=i-192$ use

$$
h_m=\left[0.42+0.5\cos(\pi m/192)+0.08\cos(2\pi m/192)\right]
\frac{\sin(\pi m/4)}{\pi m}.
$$

Use the limiting value 0.25 at $m=0$ and normalize the sum to one. For interpolation phase $p$ evaluate $u[4n+p]=4\sum_j h[4j+p]x[n-j]$. This avoids computing products with inserted zeros. After the nonlinear path, the decimator retains phase zero and folds symmetric pairs around tap 192.

The latency is $(192+192)/4=96$ host frames. That is 2.177 ms at 44.1 kHz, 2 ms at 48 kHz, 1 ms at 96 kHz and 0.5 ms at 192 kHz. Report 96 to the graph compiler. A hard bypass should have the same delay. Disabling all color and EQ sections still leaves the two FIRs. The clean path therefore has finite passband ripple and is not a guaranteed bit-perfect dry delay.

At 48 kHz a third harmonic generated from 10 kHz would fold to 18 kHz without oversampling. The higher internal rate allows attenuation of the 30 kHz component before decimation. High-order harmonics above the internal Nyquist can still alias. Compare against a higher-rate offline reference, especially with stacked boosts and rail clipping.

### 13.2 Data and thread ownership

| Object | Role | Ownership |
|---|---|---|
| `Settings` | Physical Hz selections, gains, Q switches, drive, bias and diagnostics | Editor and document |
| `Plan` | Six IIR records, four RLC definitions, two circuits, FIR coefficients and scalars | Prepared outside audio, read-only after publication |
| `Tank` | Current, capacitor voltage and last input | One per band per lane |
| `Core` | Flux linkage and previous primary current | One per transformer per lane |
| `Lane` | EQ, magnetics and resampling histories | Persistent single-channel writer |
| `Stereo` | Two independent lanes | One per active insert |

The x86-64 test build reported 3,728 bytes for Plan and 8,192 bytes for Stereo. A lane's raw sample rings alone hold $(97+385)\cdot8=3,856$ bytes. For 128 inserts with distinct plans and states the two objects total 1,525,760 bytes before alignment, transitions and graph scratch. FIR taps can be shared across instances. Never share mutable magnetic or resonator states between channels.

Prepare `const p = try Plan.prepare(48000, .{ .hz = .{ 100, 470, 3300, 10000 }, .gain = .{ 2, -2, 1, 1 }, .hp = 47 });` off-thread. Create `var state = Stereo{};` once. Then call `state.process(&p, f64, left, right)` or use `f32` for single-precision host planes. The planes must be writable, disjoint and equal in length. A length mismatch returns false before mutation. Input audio is assumed finite and within normal operating levels. The inner loop uses no explicit heap allocations or locks.

The four-element arrays are ordered LF, LMF, HMF, HF. The two `peak` flags address LF and HF. The two `high_q` flags address LMF and HMF. Each stored frequency is an integer in Hz. This makes it easier to migrate presets without retuning a session through a changed table index.

### 13.3 Live edits and cost

The reference holds settings fixed. Direct replacement of a configuration can leave stored energy in the wrong units. A physical switch preserving the same inductor's linkage would obey $L_oi_o=L_ni_n$ in a linear approximation. Capacitor charge continuity gives $C_ov_o=C_nv_n$. These relations are conditional on the actual switching topology. For software presets, prepare a separate runtime and prime it with preceding input before crossfading. A matched linear crossfade is appropriate for highly correlated renders. Bypassed sections freeze their history in this example. Give reactivation an explicit reset or pre-roll policy.

The direct work per host frame per lane is 385 interpolation products and 193 decimation products. At 48 kHz stereo this is 55.488 million FIR products per second. Two enabled circuits give up to $4\cdot2\cdot12=96$ Newton iterations per host frame per lane. The output path uses an inverse hyperbolic sine when AB is enabled. Measure actual iteration counts and time under realistic input before tuning.

First hoist fixed terms such as $L_\sigma/h$, $R+L_\sigma/h$ and reciprocal load. Share read-only FIR coefficients. Replace repeated ring modulus with contiguous reads. Batch independent channels for vectorization. Preserve the scalar double-precision implementation as an oracle. Validate any approximation of the AB law around zero current, where a small slope error can dominate crossover behavior.

## 14. Reproduce and interpret the measurements

### 14.1 Bias sweep

The probe uses 48 kHz host rate, 1 kHz sine, 0.5 peak amplitude, zero drive, input transformer off, output active and both core laws linearized. The AB drop and rail limit remain enabled. The sine stays far below the rails. Only the bias parameter changes.

| Bias per device | Fundamental gain dB | H3 dBc | H5 dBc |
|---:|---:|---:|---:|
| 0.05 mA | −0.19452 | −46.33 | −52.93 |
| 0.50 mA | −0.08152 | −60.61 | −72.71 |
| 4.00 mA | −0.01689 | −99.53 | −135.35 |
| 12.00 mA | −0.00686 | −127.49 | −181.77 |

The test checks that the third harmonic decreases across these four operating points. The change from 0.05 to 4 mA is about 53.2 dB. This quantifies a particular equivalent circuit, not the bias adjustment range or performance of a commercial module. Very low harmonic values can reflect numerical limits.

### 14.2 Separate the transformer and amplifier contributions

With the same host and sine amplitude, default 4 mA bias, neutral EQ and output trim zero, the code measures the following complete lane responses. H3 and H5 are relative to the measured fundamental.

| Hz | Drive | Path | Fundamental dB | H3 dBc | H5 dBc |
|---:|---:|---|---:|---:|---:|
| 60 | 0 | Input only | −0.00813 | −69.80 | −83.78 |
| 60 | 0 | Output transformer without AB | −0.00540 | −61.14 | −75.12 |
| 60 | 0 | Complete | −0.02888 | −58.19 | −72.28 |
| 60 | +12 | Complete | −0.90366 | −14.04 | −28.22 |
| 60 | +12 | Complete, linear cores | −0.02527 | −80.07 | −96.14 |
| 1,000 | 0 | Complete | −0.01817 | −99.53 | −135.35 |
| 1,000 | +12 | Complete | −0.01575 | −82.03 | −99.21 |
| 1,000 | +12 | Complete, linear cores | −0.01575 | −82.03 | −99.23 |

**The +12 dB low-frequency case is a deliberate stress test.** At 60 Hz, −14.04 dBc means roughly 19.9% third-harmonic amplitude relative to the fundamental. This is very strong distortion. At 1 kHz the same drive produces much lower distortion. The difference is dominated by the illustrative magnetic knees. The results cannot be used as the hardware's THD specification.

For every spectral probe discard one second, then measure 12,000 frames. At 60 Hz this spans fifteen cycles. At 1 kHz it spans 250. For harmonic index $k$,

$$
A_k=\frac2N\left|\sum_{n=0}^{N-1}y[n]e^{-j2\pi kfn/F_s}\right|,\quad
G=20\log_{10}(A_1/A_{\rm in}),\quad H_k=20\log_{10}(A_k/A_1).
$$

The code measures $k=1,3,5$. It does not compute full THD, THD+N, alias rejection or perceptual quality. Harmonics from different stages have phase. Do not add the isolated dBc figures to predict the complete channel.

### 14.3 Linear and runtime checks

The impulse tests evaluate all 30 bell selector positions, the normal and Hi-Q edges, shelf midpoints, coincident bells and all ten cut corners. A full-path 1 kHz +12 dB high-Q LMF trial with nonlinear stages bypassed measured **+12.00000006 dB**. The extra digits are useful for numerical regression only.

The stereo tests compare an uninterrupted f32 render with a split at frame 37, reject an unequal-length block, check channel isolation and confirm the f64 neutral impulse peaks at frame 96. Further trials check maximum boost with the lowest allowed bias, settling after DC excitation, polarity and EQ bypass. These cover specific cases, not all possible signal histories.

## 15. Listening studies for Relay

Use matched audition levels. Start with zero drive and small gain changes. Disable downstream limiting when evaluating the reason for a difference, then listen again through the delivery chain.

| Material | Initial settings | Question to answer |
|---|---|---|
| Electronic kick | LF bell 56 Hz +2, LMF 330 Hz −2, HMF 3.3 kHz +1.5 | Does Hi-Q remove a resonance while keeping enough body? |
| Mono synth bass | LF shelf 100 Hz +1, LMF 470 Hz −1.5, HP off | Compare LF boost with increased input drive at the same final loudness |
| Acid lead | HP 82, HMF 2.7 kHz −2 Hi-Q, HF shelf 10 kHz +1 | Can the resonant peak be controlled without dulling the top? |
| Polyphonic pad | HP 150, LMF 390 Hz −2 normal Q, HF shelf 15 kHz +2 | Does the bass part become easier to hear? |
| Drum bus | HP 27, LF shelf 100 Hz +1, HMF 4.7 kHz +1 | Compare the complete path with linear cores before increasing drive |

For a controlled crossover audition, use `input=false`, `linear_core=true` and `output=true`. Lower bias in software and compare short percussion tails at equal loudness. For magnetic saturation, restore the nominal bias and switch only `linear_core`. To isolate the inductor simulation, disable both transformers and compare the normal and Hi-Q curves at the same numerical center gain.

## 16. Hardware fitting and release criteria

1. Identify the exact hardware revision, input selection, gain position, termination, source impedance, loopback response and converter calibration. Measure the flat low-level response first.
2. Sweep the cut filters and each isolated EQ selector at several gains. Subtract or divide out the flat complex transfer after timing alignment. Fit measured peak, half-gain edges and shelf transition points. A useful loss is $J=\sum_iw_i[(M_i-\hat M_i)^2+\lambda(1-\cos(\phi_i-\hat\phi_i))]$ using dB magnitude and radians. Reserve combinations for validation.
3. Test both bands at shared centers. A simple cascade adds the individual dB values. Deviations can indicate loading or internal headroom effects. Do not infer a unique schematic from one curve.
4. Capture input-level sweeps at 40, 60, 100, 1,000 and 5,000 Hz. Compare positive and negative half cycles, harmonic phase, compression and recovery. Use a low-frequency tone plus a high probe to quantify intermodulation. Fit output loading under documented operating conditions. The converter and generator must be characterized separately.
5. Look for memory beyond the modeled flux. Estimate induced voltage after subtracting winding and leakage drops. Correct sensor offsets before integrating. Compare rising and falling linkage at equal magnetizing current. A reproducible loop area $\oint i_m\,dz$ can motivate a hysteresis model. Commit hysteresis states only after each electrical solve converges.
6. Compare against an offline higher-rate render for alias residue. Measure worst callback duration, solver exhaustion, denormals, thermal load and underruns across supported platforms. Add nonfinite containment, smoothed control transitions and state migration before live deployment.

## 17. Extract, compile and run

The appendix is the only Zig fence. In the directory containing this document, run the following with Zig 0.14.1 available on PATH.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' Relay_Neve_1081_Class_AB_Inductor_EQ_Transformer.md > relay_81.zig
zig version
zig fmt --check relay_81.zig
zig test relay_81.zig
zig test relay_81.zig -O ReleaseSafe
```

The source depends only on Zig's standard library. All fourteen tests passed in Debug and ReleaseSafe on the x86-64 Linux test host. Several tests print diagnostics alongside assertions. No physical audio interface, GUI, plugin host, CPU deadline benchmark or ARM target was tested.

## Appendix · Native Zig processor and test suite

```zig
const std = @import("std");
const T = std.testing;
const pi = std.math.pi;
const up = 4;
const radius = 192;
const taps = 2 * radius + 1;
pub const latency = 2 * radius / up;
fn real(n: usize) f64 {
    return @floatFromInt(n);
}
fn lin(g: f64) f64 {
    return std.math.pow(f64, 10, g / 20);
}
fn db(x: f64) f64 {
    return 20 * @log10(x);
}
fn valid(x: f64, lo: f64, hi: f64) bool {
    return x >= lo and x <= hi;
}

pub const Settings = struct {
    hz: [4]u16 = .{ 100, 470, 3300, 10000 },
    gain: [4]f64 = @splat(0),
    peak: [2]bool = @splat(false),
    high_q: [2]bool = @splat(false),
    hp: u16 = 0,
    lp: u16 = 0,
    eq: bool = true,
    input: bool = true,
    output: bool = true,
    ab: bool = true,
    linear_core: bool = false,
    bias_ma: f64 = 4,
    drive_db: f64 = 0,
    trim_db: f64 = 0,
    invert: bool = false,
};
const hzList = [4][]const u16{
    &.{ 33, 56, 100, 180, 330 },                                      &.{ 220, 270, 330, 390, 470, 560, 680, 820, 1000, 1200 },
    &.{ 1500, 1800, 2200, 2700, 3300, 3900, 4700, 5600, 6800, 8200 }, &.{ 3300, 4700, 6800, 10000, 15000 },
};
const highpass = [_]u16{ 27, 47, 82, 150, 270 };
const lowpass = [_]u16{ 3900, 5600, 8200, 12000, 18000 };
fn allowed(f: u16, table: []const u16) bool {
    return f == 0 or std.mem.indexOfScalar(u16, table, f) != null;
}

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

const Resonator = struct {
    r: f64 = 1,
    l: f64 = 1,
    inv_c: f64 = 1,
    delta: f64 = 0,
    inv: f64 = 0,
    dt: f64 = 0,
    fn make(f: f64, fs: f64, g: f64, q: f64) Resonator {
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
    fn tick(s: *Tank, p: Resonator, x: f64) f64 {
        if (p.delta == 0) return x;
        const j = p.inv * (x + s.last + (p.l / p.dt - p.r - p.inv_c * p.dt) * s.i - 2 * s.vc);
        s.vc += p.inv_c * p.dt * (j + s.i);
        s.i = j;
        s.last = x;
        return x + p.delta * j;
    }
};

fn Ring(comptime n: usize) type {
    return struct {
        buf: [n]f64 = @splat(0),
        pos: usize = 0,
        fn put(s: *@This(), x: f64) void {
            s.buf[s.pos] = x;
            s.pos = (s.pos + 1) % n;
        }
        fn get(s: *const @This(), lag: usize) f64 {
            return s.buf[(s.pos + n - 1 - lag) % n];
        }
    };
}

fn cuts(fs: f64, f: f64, hp: bool) [2]Coef {
    if (f == 0) return .{ .{}, .{} };
    const k = @tan(pi * f / fs);
    const u = 1 / (1 + k);
    const v = 1 / (1 + k + k * k);
    const s: f64 = if (hp) -1 else 1;
    const b = if (hp) u else k * u;
    const d = if (hp) v else k * k * v;
    return .{ .{ .b0 = b, .b1 = s * b, .a1 = (k - 1) * u }, .{ .b0 = d, .b1 = 2 * s * d, .b2 = d, .a1 = 2 * (k * k - 1) * v, .a2 = (1 - k + k * k) * v } };
}
const vt = 0.02585;
fn pair(i: f64, iq: f64) [2]f64 {
    const big = 0.5 * (@sqrt(i * i + 4 * iq * iq) + @abs(i));
    const small = iq * iq / big;
    return if (i >= 0) .{ big, small } else .{ small, big };
}
const Circuit = struct {
    r: f64,
    load: f64,
    l: f64,
    knee: f64,
    leak: f64,
    eta: f64,
    iq: f64,
    fn comp(c: Circuit) f64 {
        return 1 + c.r / c.load;
    }
    fn mag(c: Circuit, z: f64) f64 {
        const u = z / c.knee;
        return z * (1 + u * u * u * u) / c.l;
    }
    fn drop(c: Circuit, i: f64) f64 {
        return if (c.eta == 0) 0 else c.eta * vt * std.math.asinh(i / (2 * c.iq));
    }
};
const Core = struct {
    z: f64 = 0,
    i: f64 = 0,
    fn tick(s: *Core, c: Circuit, h: f64, x: f64) f64 {
        const a = c.leak / h;
        const r = c.r + a;
        const rhs = x + a * s.i;
        const b = 1 / c.load + h / c.l;
        var v = (rhs - r * s.z / c.l) / (1 + r * b);
        for (0..12) |_| {
            const z = s.z + h * v;
            const u = z / c.knee;
            const i = c.mag(z) + v / c.load;
            const f = v + r * i + c.drop(i) - rhs;
            if (@abs(f) < 1e-12) break;
            const di = 1 / c.load + h * (1 + 5 * u * u * u * u) / c.l;
            const dr = c.eta * vt / @sqrt(i * i + 4 * c.iq * c.iq);
            v -= f / (1 + (r + dr) * di);
        }
        s.z += h * v;
        s.i = c.mag(s.z) + v / c.load;
        return v;
    }
};
pub const Plan = struct {
    c: Settings,
    h: [taps]f64,
    dt: f64,
    drive: f64,
    trim: f64,
    tx: [2]Circuit,
    rc: [6]Coef,
    tanks: [4]Resonator,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!valid(rate, 44100, 192000)) return error.Rate;
        if (!valid(c.bias_ma, 0.05, 25) or !valid(c.drive_db, -24, 24) or !valid(c.trim_db, -60, 24)) return error.Level;
        if (!allowed(c.hp, &highpass) or !allowed(c.lp, &lowpass)) return error.Cut;
        const fs = rate * up;
        const hp = cuts(fs, real(c.hp), true);
        const lp = cuts(fs, real(c.lp), false);
        var rc = [6]Coef{ hp[0], hp[1], lp[0], lp[1], .{}, .{} };
        var tanks = [_]Resonator{.{}} ** 4;
        for (c.hz, c.gain, hzList, 0..) |hz, g, table, j| {
            if (!allowed(hz, table) or !valid(g, -18, 18)) return error.Band;
            const f = real(hz);
            if (j == 0 and !c.peak[0]) rc[4] = Coef.shelf(f, fs, g, true) else if (j == 3 and !c.peak[1]) rc[5] = Coef.shelf(f, fs, g, false) else {
                const q: f64 = if (j == 0 or j == 3) 0.8 else if (c.high_q[j - 1]) 2.4 else 0.9;
                tanks[j] = Resonator.make(f, fs, g, q);
            }
        }

        var h: [taps]f64 = undefined;
        var sum: f64 = 0;
        for (&h, 0..) |*v, i| {
            const m = real(i) - real(radius);
            const w = 0.42 + 0.5 * @cos(pi * m / real(radius)) + 0.08 * @cos(2 * pi * m / real(radius));
            v.* = if (m == 0) 0.25 else w * @sin(pi * m / 4) / (pi * m);
            sum += v.*;
        }
        for (&h) |*v| v.* /= sum;

        const tx = [2]Circuit{
            .{ .r = 120, .load = 10000, .l = 8, .knee = if (c.linear_core) std.math.inf(f64) else 0.013, .leak = 0.0008, .eta = 0, .iq = 0.004 },
            .{ .r = 35, .load = 600, .l = 3, .knee = if (c.linear_core) std.math.inf(f64) else 0.009, .leak = 0.00035, .eta = if (c.ab) 0.35 else 0, .iq = c.bias_ma * 0.001 },
        };
        const drive = 4 * lin(c.drive_db);
        const sign: f64 = if (c.invert) -1 else 1;
        return .{ .c = c, .h = h, .dt = 1 / fs, .drive = drive, .trim = sign * lin(c.trim_db) / drive, .tx = tx, .rc = rc, .tanks = tanks };
    }
};
const Lane = struct {
    tx: [2]Core = @splat(.{}),
    filters: [6]State = @splat(.{}),
    tanks: [4]Tank = @splat(.{}),
    src: Ring(latency + 1) = .{},
    down: Ring(taps) = .{},
    fn core(s: *Lane, p: *const Plan, x: f64) f64 {
        var y = x * p.drive;
        if (p.c.input) y = s.tx[0].tick(p.tx[0], p.dt, y) * p.tx[0].comp();
        if (p.c.eq) {
            for (0..5) |j| y = s.filters[j].tick(p.rc[j], y);
            for (0..4) |j| y = s.tanks[j].tick(p.tanks[j], y);
            y = s.filters[5].tick(p.rc[5], y);
        }
        if (p.c.output) {
            if (p.c.ab) y = std.math.clamp(y, -14.0, 14.0);
            y = s.tx[1].tick(p.tx[1], p.dt, y) * p.tx[1].comp();
        }
        return y * p.trim;
    }

    fn tick(s: *Lane, p: *const Plan, x: f64) f64 {
        s.src.put(x);
        var wet: f64 = 0;
        for (0..up) |phase| {
            var a: f64 = 0;
            var i = phase;
            while (i < taps) : (i += up) a += p.h[i] * s.src.get(i / up);
            a *= up;
            s.down.put(s.core(p, a));
            if (phase == 0) {
                for (0..radius) |j| wet += p.h[j] * (s.down.get(j) + s.down.get(2 * radius - j));
                wet += p.h[radius] * s.down.get(radius);
            }
        }
        return wet;
    }
};

pub const Stereo = struct {
    l: Lane = .{},
    r: Lane = .{},
    pub fn process(s: *Stereo, p: *const Plan, comptime F: type, l: []F, r: []F) bool {
        if (F != f32 and F != f64) @compileError("expected f32 or f64");
        if (l.len != r.len) return false;
        for (l, r) |*x, *y| {
            x.* = @floatCast(s.l.tick(p, x.*));
            y.* = @floatCast(s.r.tick(p, y.*));
        }
        return true;
    }
};
fn near(a: f64, b: f64, t: f64) !void {
    try T.expectApproxEqAbs(a, b, t);
}
const clean = Settings{ .input = false, .output = false };
fn response(c: Settings, f: f64) !f64 {
    const p = try Plan.prepare(48000, c);
    var lane = Lane{};
    var a: f64 = 0;
    var b: f64 = 0;
    const w = 2 * pi * f * p.dt;
    for (0..60000) |i| {
        const y = lane.core(&p, if (i == 0) 1 else 0);
        a += y * @cos(real(i) * w);
        b -= y * @sin(real(i) * w);
    }
    return db(@sqrt(a * a + b * b));
}
test "all bell selectors" {
    for (hzList, 0..) |row, j| for (row) |f| {
        var c = clean;
        c.hz[j] = f;
        c.gain[j] = 6;
        c.peak = .{ true, true };
        try near(6, try response(c, real(f)), 1e-6);
    };
}
test "width and edges" {
    for ([_]bool{ false, true }) |narrow| {
        var c = clean;
        c.high_q[0] = narrow;
        c.hz[1] = 1000;
        c.gain[1] = 12;
        const q: f64 = if (narrow) 2.4 else 0.9;
        const a = 0.5 / q;
        const u = @sqrt(1 + a * a) + a;
        for ([_]f64{ 1 / u, u }) |r| {
            const f = 192000.0 / pi * std.math.atan(r * @tan(pi * 1000.0 / 192000.0));
            try near(6, try response(c, f), 1e-7);
            std.debug.print("{d:.3} ", .{f});
        }
        std.debug.print("500 Hz {d:.4}\n", .{try response(c, 500)});
    }
}
test "shelves and stacked bells" {
    var c = clean;
    c.gain = .{ -12, 0, 0, 0 };
    try near(-6, try response(c, 100), 1e-7);
    c.gain = .{ 0, 0, 0, 12 };
    try near(6, try response(c, 10000), 1e-7);
    c.hz = .{ 330, 330, 3300, 3300 };
    c.peak = .{ true, true };
    c.gain = .{ 12, 12, 0, 0 };
    try near(24, try response(c, 330), 1e-6);
}
test "cut corners and octave response" {
    for (highpass) |f| {
        var c = clean;
        c.hp = f;
        try near(-3.01029995664, try response(c, real(f)), 1e-6);
    }
    for (lowpass) |f| {
        var c = clean;
        c.lp = f;
        try near(-3.01029995664, try response(c, real(f)), 1e-6);
    }
    var c = clean;
    c.hp = 82;
    for ([_]f64{ 20.5, 41, 82, 164 }) |f| std.debug.print("{d:.5} ", .{try response(c, f)});
    std.debug.print("\n", .{});
}
test "complementary currents and inverse" {
    for ([_]f64{ 0.00005, 0.004, 0.025 }) |iq| {
        for (0..201) |i| {
            const x = (real(i) - 100) * 0.001;
            const v = pair(x, iq);
            try near(x, v[0] - v[1], 1e-14);
            try near(iq * iq, v[0] * v[1], 1e-16);
            try near(std.math.asinh(x / (2 * iq)), @log(v[0] / iq), 1e-11);
        }
    }
}
test "winding voltage residual and odd symmetry" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .bias_ma = 0.05 });
        for (p.tx) |c| {
            var a = Core{};
            var b = Core{};
            for (0..40000) |i| {
                const x = 13 * @sin(2 * pi * 41 * real(i) * p.dt);
                const old = a.i;
                const y = a.tick(c, p.dt, x);
                try near(y, -b.tick(c, p.dt, -x), 1e-12);
                try near(x, y + c.r * a.i + c.leak * (a.i - old) / p.dt + c.drop(a.i), 1e-8);
            }
        }
    }
}
test "range validation" {
    try T.expectError(error.Band, Plan.prepare(48000, .{ .hz = .{ 60, 470, 3300, 10000 } }));
    try T.expectError(error.Level, Plan.prepare(48000, .{ .bias_ma = 0 }));
    try T.expectError(error.Cut, Plan.prepare(48000, .{ .hp = 80 }));
    try T.expectError(error.Band, Plan.prepare(48000, .{ .gain = .{ 0, std.math.nan(f64), 0, 0 } }));
}
test "f32 stereo partition, isolation and length errors" {
    const p = try Plan.prepare(48000, .{ .gain = .{ 6, -4, 3, 1 }, .hp = 47, .lp = 18000 });
    var s = Stereo{};
    var t = Stereo{};
    var l: [2048]f32 = undefined;
    for (&l, 0..) |*x, i| x.* = @floatCast(@sin(0.17 * real(i)));
    var r = [_]f32{0} ** 2048;
    var x = l;
    var y = r;
    try T.expect(!s.process(&p, f32, &l, r[0..1]));
    try T.expect(s.process(&p, f32, &l, &r));
    try T.expect(t.process(&p, f32, x[0..37], y[0..37]));
    try T.expect(t.process(&p, f32, x[37..], y[37..]));
    try T.expectEqualSlices(f32, &l, &x);
    for (r) |v| try T.expect(v == 0);
}
test "latency f64" {
    const p = try Plan.prepare(48000, clean);
    var s = Stereo{};
    var a = [_]f64{0} ** 512;
    a[0] = 1;
    var b = a;
    try T.expect(s.process(&p, f64, &a, &b));
    for (a) |x| try T.expect(@abs(x) <= a[latency]);
    try T.expect(a[latency] > 0.9);
    std.debug.print("latency {} plan {} stereo {}\n", .{ latency, @sizeOf(Plan), @sizeOf(Stereo) });
}
fn probe(c: Settings, f: f64, amp: f64) ![3]f64 {
    const p = try Plan.prepare(48000, c);
    var s = Lane{};
    var re = [_]f64{0} ** 3;
    var im = re;
    for (0..60000) |i| {
        const w = 2 * pi * f * real(i) / 48000;
        const y = s.tick(&p, amp * @sin(w));
        if (i >= 48000) for ([_]f64{ 1, 3, 5 }, 0..) |k, j| {
            re[j] += y * @cos(k * w);
            im[j] += y * @sin(k * w);
        };
    }
    var m: [3]f64 = undefined;
    for (&m, 0..) |*v, j| v.* = @sqrt(re[j] * re[j] + im[j] * im[j]) / 6000;
    return .{ db(m[0] / amp), db(m[1] / m[0]), db(m[2] / m[0]) };
}
test "bias sweep, linear magnetic branch" {
    var prev: f64 = 0;
    for ([_]f64{ 0.05, 0.5, 4, 12 }) |bias_ma| {
        const m = try probe(.{ .input = false, .linear_core = true, .bias_ma = bias_ma }, 1000, 0.5);
        try T.expect(m[1] < prev);
        prev = m[1];
        std.debug.print("{d:.2} {d:.5} {d:.2} {d:.2}\n", .{ bias_ma, m[0], m[1], m[2] });
    }
}
test "separate input and output color" {
    for ([_]f64{ 60, 1000 }) |f| for ([_]Settings{ .{ .output = false }, .{ .input = false, .ab = false }, .{}, .{ .drive_db = 12 }, .{ .drive_db = 12, .linear_core = true } }, 0..) |c, j| {
        const m = try probe(c, f, 0.5);
        try T.expect(std.math.isFinite(m[0]));
        std.debug.print("{d:.0} {} {d:.5} {d:.2} {d:.2}\n", .{ f, j, m[0], m[1], m[2] });
    };
}
test "stress and recovery" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .bias_ma = 0.05, .hz = .{ 330, 330, 3300, 3300 }, .gain = .{ 18, 18, 18, 18 }, .peak = .{ true, true }, .high_q = .{ true, true }, .drive_db = 24 });
        var s = Lane{};
        for (0..16000) |i| {
            const y = s.tick(&p, @sin(2 * pi * 330 * real(i) / rate));
            try T.expect(std.math.isFinite(y) and @abs(y) < 2);
        }
    }
    const p = try Plan.prepare(48000, .{});
    var s = Lane{};
    for (0..384000) |i| _ = s.core(&p, if (i < 12000) 1 else 0);
    try T.expect(@abs(s.tx[0].z) < 1e-8 and @abs(s.tx[1].z) < 1e-8);
}
test "polarity and EQ bypass" {
    const p = try Plan.prepare(48000, .{ .invert = true, .eq = false, .gain = .{ 9, 6, 12, -4 }, .hp = 82 });
    const z = try Plan.prepare(48000, .{});
    var a = Lane{};
    var b = Lane{};
    for (0..4000) |i| {
        const x = @sin(real(i) * 0.02);
        try near(a.tick(&p, x), -b.tick(&z, x), 1e-12);
    }
}
test "end to end 12 dB at 1 kHz" {
    var c = clean;
    c.hz[1] = 1000;
    c.gain[1] = 12;
    c.high_q[0] = true;
    const m = try probe(c, 1000, 0.1);
    std.debug.print("rendered {d:.8} dB\n", .{m[0]});
    try near(12, m[0], 0.001);
}
```
