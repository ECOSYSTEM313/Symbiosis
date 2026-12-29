# Relay MP4 | Modeling the Manley Massive Passive in native Zig

**Engineering notebook and executable reference for the standard stereo EQ**  
Zig 0.14.1 · f32 or f64 host buffers · f64 circuit state · 4× internal rate · 96 frames fixed latency

Try two experiments before deciding how to represent this EQ in a DAW.

1. Select 1 kHz on bands 1 and 3. Put both in bell mode, fully clockwise on both knobs, and boost. The model below gives **20.75 dB** at the center. Two isolated curves added in dB would give 40 dB.
2. Flip the second boost to cut. The linear model now cancels at every frequency. Feed a 0.5-peak sine into the model with the tube stages enabled and the transformer disabled. The fundamental drops **4.10 dB** and the third harmonic actually exceeds the fundamental. There is a large internal signal between those complementary filters.

These results are from the included model. The second is an intentional overload demonstration. Neither value is a measurement of a Manley unit. Together they explain the two design decisions that matter most for Relay. **Solve each bank as a loaded passive network. Keep a nonlinear stage between the banks.**

## Guide map

| Sections | What you can build |
|---|---|
| 1–2 | Signal routing, selectors, gain and bandwidth controls |
| 3–6 | Passive equivalents, component synthesis, bilinear mapping and common-node solver |
| 7–8 | Interaction analyzer and four-band regression fixture |
| 9–11 | Tube makeup, driver, output transformer and implicit winding feedback |
| 12–14 | Harmonic tests, rate conversion and DAW integration |
| 15–16 | Hardware calibration and repeatable build |
| Appendix | One complete Zig module with embedded tests |

## 1. Establish the reference circuit

The primary reference is the [Manley owner's manual, MSMPX revision](https://www.allfordj.ru/upload/iblock/d05/rukovodstvo_polzovatelya_manley_massive_passive.pdf). Read the sections on the four bands, parallel operation and circuit description together. A [second manual viewer](https://www.manualshelf.com/manual/manley-labs/massive-passive-stereo-tube-equalizer/user-s-manual-english.html) and a [period panel photograph in Studio Sound](https://www.worldradiohistory.com/Archive-All-Audio/Archive-Studio-Sound/00s/Studio-Sound-2000-02.pdf#page=69) help resolve the selector labels. This guide targets the regular version. The mastering controls need their own gain and switching profile.

The manual describes an active balanced input buffer, parallel boost paths, filtering, roughly 25 dB of first-stage recovery, parallel cuts, channel gain and a second amplifier driving a transformer through capacitors. Each amplifier uses a 5751 section for voltage gain and a 6414 totem-pole driver. A tertiary winding returns feedback to the second amplifier. The hardware has additional high-pass and low-pass selectors. This prototype leaves those out and takes the input buffer as ideal. It models the transformer-balanced output.

```mermaid
flowchart TD
    X["Buffered input"] --> B["Parallel boost bank"]
    P["Four band switches"] --> R["Route bell or shelf"]
    R --> B
    R --> C["Parallel cut bank"]
    B --> A["First tube amplifier"]
    A --> C
    C --> G["Channel gain"]
    G --> U["Second tube amplifier"]
    U --> T["Coupling capacitor and transformer"]
    T --> F["Feedback winding model"]
    F --> U
    T --> Y["Output trim"]
```

A bell contributes to one bank. A shelf can contribute a first-order branch to one bank and a resonant branch to the opposite bank. Each bank therefore has four fixed slots. There can be eight active branches. The four panel controls are shared across those two arrays.

**Evidence boundary.** The routing follows the manual. The exact divider, impedances, taper interpolation, core constants, tube equations and feedback factors below are original engineering choices. The manual does not provide the complete measured multiport response needed to recover them. Keep this profile separately versioned from any future hardware fit.

## 2. Model the controls before designing coefficients

| Band | Shelf direction | Eleven selector values in Hz, slot 0 through 10 |
|---|---|---|
| 1 | Low | 22, 33, 47, 68, 100, 150, 220, 330, 470, 680, 1,000 |
| 2 | Low | 82, 120, 180, 270, 390, 560, 820, 1,200, 1,800, 2,700, 3,900 |
| 3 | High | 220, 330, 470, 680, 1,000, 1,500, 2,200, 3,300, 4,700, 6,800, 10,000 |
| 4 | High | 560, 820, 1,200, 1,800, 2,700, 3,900, 5,600, 8,200, 12,000, 16,000, 27,000 |

Store the index alongside the band ID and profile version. A host should display the frequency in Hz. A 27 kHz center remains meaningful at a 44.1 kHz host rate because its lower skirt can reach the audible range. The internal 176.4 kHz domain can represent the center. The playback stream cannot reproduce a 27 kHz sine at that host rate.

Let $b$ be the normalized gain knob and $w$ the clockwise bandwidth position. Both run from zero to one. Larger $w$ means narrower bells. The switch supplies direction. Out disconnects the band while retaining the stored knobs. The manual describes approximate maximum amounts of 6 to 20 dB for bells and 20 to 12 dB for shelves as the bandwidth control turns clockwise. The following interpolants also hit approximately 8 dB at noon on a narrow bell.

$$
p=b(0.6+0.4b),\qquad
G_B=p(6+14w),\qquad G_S=p(20-8w),\qquad G_O=12p w^2.
$$

$G_O$ is the opposing bell on a shelf. All three quantities are positive dB magnitudes. For band 1 take $Q_0=1$, otherwise $Q_0=1.5$.

$$
Q=[Q_0+(3-Q_0)w](0.7+0.3b).
$$

This Q is defined using the **half-gain-in-dB bandwidth** of an isolated bell in the warped analog domain. At zero depth there is no measurable bandwidth. The nominal Q then serves only to prepare coefficients. The chosen taper omits special voicing of the extreme shelf positions and makes the wide first band reach the same 6 dB as the others. These are calibration targets.

| Full knob gain | Wide $w=0$ | Middle $w=0.5$ | Narrow $w=1$ |
|---|---:|---:|---:|
| Isolated bell magnitude | 6 dB | 13 dB | 20 dB |
| Shelf plateau magnitude | 20 dB | 16 dB | 12 dB |
| Opposite bell magnitude | 0 dB | 3 dB | 12 dB |
| Shelf boost at selected frequency | +10 dB | +5 dB | −6 dB |

The last row follows from $G_S/2-G_O$. It is the most useful shelf acceptance test. A shelf boost whose selected frequency measures below unity can be operating exactly as designed.

## 3. A passive realization of the two common nodes

Choose a neutral loss ratio $M=12$, or 21.584 dB in each illustrative divider. Choose $R_L=1$ kΩ and $R_s=(M-1)R_L=11$ kΩ. Let $R_p=R_s\parallel R_L=916.667$ Ω. Define dimensionless total admittance $U=R_p\sum_j Y_j$. The synthesis uses separate sums $U_B$ and $U_C$.

### 3.1 Boost by bypassing part of the series loss

Bridge the series resistor with parallel frequency-selective paths. Kirchhoff's law at the output $v$ gives

$$
(x-v)(1/R_s+\sum_jY_j)=v/R_L.
$$

The neutral output is $x/M$. Fold recovery into the normalized transfer.

$$
H_B=\frac{Mv}{x}=\frac{1+MU_B}{1+U_B}=1+(M-1)\frac{U_B}{1+U_B}.
$$

When a path becomes highly conductive the raw output approaches the input. The normalized lift approaches $M$. The divider never generates energy. For a passive admittance $\Re U\ge0$, the squared difference $M^2|1+U|^2-|1+MU|^2=M^2-1+2M(M-1)\Re U$ is positive. The ceiling holds for complex admittances too.

### 3.2 Cut through a shared series resistance

Keep the neutral divider and add a shunt load $Y_e$ to ground. The recovered response is $1/(1+R_pY_e)$. Choose

$$
Y_e=\frac{(M-1)\sum_jY_j}{1+R_p\sum_jY_j}.
$$

A series resistor $R_p/(M-1)$ feeding parallel branches with admittances $(M-1)Y_j$ realizes that expression. To scale an impedance down by 11, divide its resistances and inductances by 11 and multiply capacitances by 11. The resulting transfer is

$$
H_C=\frac{1+U_C}{1+MU_C}=1-(M-1)\frac{U_C}{1+MU_C}.
$$

The two bank gains are reciprocal for equal sums. These are equivalent reference impedances. In the program the two recovery factors are already folded into the bank equations. Adding another 25 dB after the first bank would radically change the drive calibration.

### 3.3 Quantify diminishing returns

At the center of a real resonant branch let $a=U(f_0)$ and $m=10^{G/20}$. Solve $m=(1+Ma)/(1+a)$.

$$
a=\frac{m-1}{M-m},\qquad
H_B(N)=\frac{1+MNa}{1+Na},\qquad
\frac{\partial H_B}{\partial a_j}=\frac{M-1}{(1+\sum_i a_i)^2}.
$$

For $G=20$ dB, $m=10$, $a=4.5$. A second identical branch takes the voltage gain to 10.9, or 20.7485 dB. The $N$-branch formula is a thought experiment for arbitrary coincident tunings. The panel permits only certain overlaps. At general frequencies derivatives are complex. A branch can rotate phase and partially undo another branch's reactive component.

## 4. Synthesize a bell from a series RLC path

For a series branch $Z=R+sL+1/(sC)$, use $\Omega_0=1/\sqrt{LC}$, $Q_b=\Omega_0L/R$ and $r=s/\Omega_0$. Then

$$
U=\frac{R_p}{Z}=\frac{a}{1+Q_b(r+1/r)}
=\frac{a r/Q_b}{r^2+r/Q_b+1},\qquad a=R_p/R.
$$

At $r=j\rho$ define $X=Q_b(\rho-1/\rho)$. The squared normalized boost becomes

$$
|H_B|^2=\frac{(1+Ma)^2+X^2}{(1+a)^2+X^2}.
$$

Half of $G$ in dB means squared voltage gain $m$. Substitution gives $|X|=D=\sqrt{(1+a)(1+Ma)}$. The positive half-gain frequencies satisfy $\rho_H\rho_L=1$ and $\rho_H-\rho_L=D/Q_b$. Therefore

$$
Q_b=QD,\quad R=R_p/a,\quad L=Q_b R/\Omega_0,\quad C=1/(\Omega_0 Q_b R).
$$

The raw branch can have a much higher Q than the loaded response. At 1 kHz, 20 dB, $Q=3$ and ignoring prewarp for this component example, $R=203.70$ Ω, $D=17.393$, $Q_b=52.18$, $L\approx1.692$ H and $C\approx14.97$ nF. At zero gain the program opens the branch. Recomputing equivalent L and C with knob position is a synthesis convenience. A hardware fit can instead fix L and C per selector and vary loading.

## 5. Shelves and their opposing bells

A series RL path has $U_L=a/(1+Dr)$. A series RC path has $U_H=a r/(D+r)$. Choose $R=R_p/a$ and respectively $L=RD/\Omega_0$ or $C=1/(RD\Omega_0)$. The factor $D$ places the recovered half-gain point at $r=j$ in both cases. For example,

$$
H_{B,L}=\frac{1+Ma+Dr}{1+a+Dr},\qquad
|H_{B,L}(j)|^2=\frac{(1+Ma)^2+D^2}{(1+a)^2+D^2}=m.
$$

For a low shelf boost route $U_L(G_S)$ into boost and $U_{\rm bell}(G_O,Q)$ into cut. Swap destinations for a low shelf cut. Use $U_H$ for bands 3 and 4. The opposing bell disappears at DC and at infinite analog frequency, preserving the plateau in isolation. Another active band in either bank can move the apparent turnover and depth. A display based only on a conventional shelf would hide that movement.


## 6. Discretize the branches and solve their shared voltage

For host rate $F_s$ let $F=4F_s$, $h=1/F$, $q=z^{-1}$ and $\Omega_0=2F\tan(\pi f_0/F)$. The prewarped bilinear substitution is

$$
r=k\frac{1-q}{1+q},\qquad k=\cot(\pi f_0/F).
$$

Use the transfer convention $U(q)=(b_0+b_1q+b_2q^2)/(1+a_1q+a_2q^2)$. For a bell define $t=k/(QD)$ and $A=k^2+t+1$. Expanding the rational polynomial gives

$$
(b_0,b_1,b_2)=\frac{at}{A}(1,0,-1),\quad
(a_1,a_2)=\frac{1}{A}(2(1-k^2),k^2-t+1).
$$

For low shelves take $t=kD$ and $b_0=b_1=a/(1+t)$. For high shelves use $t=k/D$ and $b_0=-b_1=at/(1+t)$. Both have $a_1=(1-t)/(1+t)$ and $a_2=b_2=0$. Zero all coefficients for an open path. This is a transposed second-order section representing a **branch admittance**. Its input depends on all four branches.

Let every branch see the same normalized voltage $v$. Its instantaneous current is $y_j=b_{0j}v+s_{1j}$. Set $G=\sum b_{0j}$, $J=\sum s_{1j}$ and $y=\sum y_j$. Choose $\kappa=1$ for boost and $M$ for cut. Then

$$
v=x-\kappa y,\quad y=Gv+J,\quad
y=\frac{Gx+J}{1+\kappa G}.
$$

The returned sample is $x+11y$ for boost or $x-11y$ for cut. Because $G\ge0$ this solve never needs a small-denominator bailout for valid settings. After computing $v$, commit exactly once per branch using the old states on the right.

$$
s'_{1j}=b_{1j}v-a_{1j}y_j+s_{2j},\qquad
s'_{2j}=b_{2j}v-a_{2j}y_j.
$$

If you instead update the four states as you visit them and feed each output into the next slot, the answer becomes slot-order dependent. Delaying the shared current by a sample likewise changes the circuit. The direct solve costs one division per bank. A compiled plan can cache the reciprocal and $G$.

### A subtle case at 22 Hz

The loaded boost denominator in the continuous prototype has effective pole Q $Q_b/(1+a)=Q\sqrt m$. For the narrowest +20 dB bell that is 9.487. The amplitude envelope time constant is approximately $Q\sqrt m/(\pi f_0)=137$ ms at 22 Hz. A 0.5 s impulse window leaves a few percent of the envelope. The initial test measured 19.7928 dB. Extending the low-frequency window to four seconds brought the measurement within 0.002 dB of 20. This distinction matters when a UI shows an FFT of a short preview buffer.

## 7. Derive the analyzer independently of the audio kernel

For every probe frequency $f$ evaluate each branch with

$$
r_j=j_{\rm imag}\frac{\tan(\pi f/F)}{\tan(\pi f_j/F)},\qquad j_{\rm imag}^2=-1.
$$

Insert that ratio into the continuous formulas of sections 4–5. For a DC probe use the explicit limits of each branch. Sum the complex admittances separately, then evaluate

$$
H(f)=\frac{(1+MU_B)(1+U_C)}{(1+U_B)(1+MU_C)},\quad
g(f)=20\log_{10}|H(f)|,\qquad \phi(f)=\arg H(f).
$$

For the linear model the change in level from a small admittance perturbation is

$$
\delta g=\frac{20(M-1)}{\ln 10}\Re\left[
\frac{\delta U_B}{(1+MU_B)(1+U_B)}
-\frac{\delta U_C}{(1+MU_C)(1+U_C)}\right].
$$

This provides a useful sensitivity indicator beside a dragged knob. A weak change can be expected when a neighboring boost already dominates a common node. For a shelf include both differentials. Near a narrow resonant feature a finite difference between two complete settings is safer than extrapolating a derivative over the entire control range.

Plot the composite small-signal response prominently. For each band offer an optional contribution trace $g_{\rm all}-g_{\rm without\ band}$. Contributions calculated this way generally do not sum to the total. Label the graph as a linear preview. With the amps active there is no level-independent frequency response that describes distortion products.

## 8. Four-band regression fixture

The appendix's `demo()` bypasses both nonlinear subsystems to expose only the banks. The slot numbers below are zero-based.

| Band | Slot | Hz | Routing | Gain knob | Clockwise bandwidth |
|---|---:|---:|---|---:|---:|
| 1 | 6 | 220 | Low shelf boost | 0.55 | 0.70 |
| 2 | 5 | 560 | Bell cut | 0.50 | 0.65 |
| 3 | 2 | 470 | Bell boost | 0.60 | 0.40 |
| 4 | 2 | 1,200 | High shelf boost | 0.45 | 0.80 |

The boost bank contains the two shelves and the 470 Hz bell. The cut bank contains both opposing bells and the 560 Hz cut. Six paths are active. The table compares a DFT of the common-node impulse response against four isolated renders summed in dB. The direct complex calculation of section 7 independently reproduced the coupled column to the precision shown.

| Hz | Coupled dB | Sum of isolated dB | Difference dB |
|---:|---:|---:|---:|
| 80 | 5.4158 | 5.6278 | −0.2119 |
| 220 | 0.1059 | 1.0251 | −0.9191 |
| 330 | 1.6091 | 2.8272 | −1.2180 |
| 470 | 2.4319 | 3.5395 | −1.1076 |
| 560 | −1.3528 | −0.4814 | −0.8714 |
| 820 | 0.2000 | 0.6879 | −0.4878 |
| 1,200 | −0.7609 | −0.2136 | −0.5474 |
| 2,000 | 2.6700 | 3.1437 | −0.4737 |
| 5,000 | 4.3961 | 4.4793 | −0.0833 |
| 12,000 | 4.7073 | 4.7216 | −0.0144 |

Two details are worth auditioning. With band 2 muted, listen to the shoulders of the 470 Hz peak. Restore band 2 and toggle only band 1's bandwidth. The low shelf can change the midrange through both banks. Then return band 1 to its original position and widen band 4. The 1.2 kHz depression should change even though the gain control stays fixed.

## 9. Approximate two tube amplifiers separately

The physical voltage stage establishes most of the gain and the totem-pole stage supplies current. For a small-signal triode model with transconductance $g_m$, plate resistance $r_p$, gain factor $\mu=g_mr_p$, anode load $R_a$ and unbypassed cathode resistance $R_k$, write

$$
i=g_m(v_g-iR_k)+[-i(R_a+R_k)]/r_p,\qquad
A_v=-\frac{\mu R_a}{r_p+R_a+(\mu+1)R_k}.
$$

This explains why loading and degeneration matter. Actual bias points and plate curves would be needed to recover each stage quantitatively. The prototype works in normalized output-referred volts, absorbs fixed inversion into the reference polarity, and models curvature and headroom separately from nominal gain. It uses one biased voltage nonlinearity followed by a symmetric driver representing the combined action of the upper and lower devices.

### 9.1 A differentiable load-line approximation

Let $S(t)=t/\sqrt{1+t^2}$ so $S'(t)=(1+t^2)^{-3/2}$. With scale $A$ in model volts and dimensionless bias $b$, define

$$
V(x;A,b)=A\frac{S(b+x/A)-S(b)}{S'(b)},\qquad
V'(x)=\frac{S'(b+x/A)}{S'(b)}.
$$

Subtracting the idle point enforces $V(0)=0$. Dividing by the local slope gives unit small-signal gain. Unlike a hard ceiling the slope falls continuously. The Taylor expansion through cubic order is

$$
V(x)=x-\frac{3b}{2A(1+b^2)}x^2+
\frac{4b^2-1}{2A^2(1+b^2)^2}x^3+O(x^4).
$$

Bias controls even-order terms. A symmetric driver has $b=0$ and leading compression $-x^3/(2A^2)$. Use $F_i(x)=V(V(x;A_i,b_i);24,0)$ and compute the derivative by multiplying the two local slopes.

| Block | Voltage scale | Bias | Feedback $\beta$ |
|---|---:|---:|---:|
| First recovery | 15 V | +0.085 | 0.30 |
| Second recovery | 18 V | −0.055 | 0.45 |

The opposing bias signs are a tuning choice. Common-mode current, separate conduction of the two driver halves, interelectrode capacitances, grid current, bias recovery, power supply modulation and noise are omitted. The series resistance in section 10 represents a fixed source and winding resistance. A more detailed driver would make its current depend on the load voltage too.

### 9.2 Solve local feedback

For the first stage, and the second when the transformer is disabled, solve

$$
e=(1+\beta)x-\beta y,\quad R=y-F_i(e),\qquad
y\leftarrow y-\frac{R}{1+\beta F_i'(e)}.
$$

The feedforward factor keeps the closed-loop tangent at unity. The residual is strictly increasing. Start at $x$, use at most ten iterations and stop below $10^{-12}$ model volts. The first stage's linearized feedback factor corresponds to $20\log_{10}(1.3)=2.28$ dB of gain reduction before normalization. The manual's qualitative feedback description constrains the choice but does not identify this number.

For $F=x+a_2x^2+a_3x^3+\cdots$ substitution gives closed-loop coefficients $c_2=a_2/(1+\beta)$ and $c_3=(a_3-2\beta a_2 c_2)/(1+\beta)$. For a small sine of peak $P$ the leading harmonic ratios are $|c_2|P/2$ and $|c_3|P^2/4$. Amplitudes from separate stages must be combined with phase and intervening filter response.

### 9.3 Why reciprocal filters can produce severe distortion

In the 1 kHz boost/cut experiment the first amplifier sees $4\times0.5\times10=20$ model volts peak. The following cut reduces the fundamental by 20 dB but barely reduces the new 3 kHz energy. Even before the second amplifier, the relative third harmonic is multiplied by $|H_C(3f)/H_C(f)|$. With both amplifiers enabled the measured H3 is +2.11 dBc. This intentionally extreme patch is useful for catching an optimizer that combines reciprocal filters across a nonlinear stage. In normal use turn down input drive before attempting to compensate with final trim.

## 10. Couple the driver to a nonlinear output transformer

Use flux linkage $z=N\Phi$ in V·s, core voltage $v=\dot z$, magnetizing current $m(z)$ and total current $i$. The transformer and load are referred to one side. For a measured turns ratio $n=N_p/N_s$, a secondary resistor reflects as $n^2 R_{\rm secondary}$. The dimensionless tertiary sensing gain is absorbed into the feedback parameter. No input transformer is inserted.

$$
m(z)=\frac{z}{L_m}\left[1+(z/z_k)^4\right],\qquad
m'(z)=\frac{1+5(z/z_k)^4}{L_m},\qquad
i=v/R_L+m(z).
$$

The differential inductance $1/m'$ falls to $L_m/6$ at the knee. For winding voltage $V_p\sin(2\pi ft)$ the peak linkage is $V_p/(2\pi f)$. At 4 V peak this is 19.89 mV·s at 32 Hz and 0.637 mV·s at 1 kHz. A frequency-independent waveshaper cannot preserve that relationship.

| Effective parameter | Model value | Role |
|---|---:|---|
| $R$ | 220 Ω | Driver plus winding series loss |
| $R_L$ | 10 kΩ | Reflected load |
| $L_m$ | 150 H | Low-level magnetizing inductance |
| $L_\ell$ | 3 mH | Leakage inductance |
| $C$ | 10 µF | Series DC isolation |
| $z_k$ | 0.014 V·s | Nonlinear current scale |

Let $v_c$ be capacitor voltage and $u$ the driver output. The circuit equations are

$$
u=v+Ri+L_\ell\dot i+v_c,\qquad \dot v_c=i/C.
$$

With $K=1+R/R_L$ return $y=Kv$ and sense that same voltage inside the feedback loop. The small-signal plant before feedback is

$$
Z_p=(sL_m)\parallel R_L,\quad
P(s)=\frac{K Z_p}{R+sL_\ell+1/(sC)+Z_p},\quad
H_{\rm closed}=\frac{(1+\beta)P}{1+\beta P}.
$$

The passive plant has stored energy

$$
W=\frac{z^2}{2L_m}+\frac{z^6}{6L_m z_k^4}
+\frac{L_\ell i^2}{2}+\frac{Cv_c^2}{2},\qquad
\dot W=ui-Ri^2-v^2/R_L.
$$

This energy balance applies before output normalization. It explains how series impedance lets higher magnetizing current influence core voltage. The static current law is reversible. Flux retains history, but the model has no magnetic hysteresis, remanence, eddy-current dispersion or winding capacitance. Setting `linear_core` suppresses only the fourth-power term.

## 11. Solve winding feedback and the tube in the same sample

With backward Euler use the old state $z_o,i_o,v_{c,o}$. Define

$$
a=L_\ell/h,\quad p=R+a+h/C,\quad d=v_{c,o}-ai_o,\quad
z=z_o+hv,\quad e=(1+\beta)x-\beta Kv.
$$

Substitution eliminates current and capacitor voltage from the nonlinear solve.

$$
E(v)=v+p[v/R_L+m(z)]+d-F_2(e),
$$

$$
E'(v)=1+p[1/R_L+h m'(z)]+\beta K F'_2(e).
$$

Every derivative term is nonnegative and the first term is one. The scalar root is unique. Set $F_2(e)=x$ and $\beta=0$ when isolating the transformer. Start with the open-loop linear prediction

$$
v_0=\frac{x-d-pz_o/L_m}{1+p/R_L+ph/L_m}.
$$

Subtract $E/E'$ at most 12 times or until $|E|<10^{-11}$. Commit $z=z_o+hv$, $i=v/R_L+m(z)$ and $v_c=v_{c,o}+hi/C$ once. Reusing trial states during Newton iterations would make the time constants depend on the convergence rate.

The test reconstructs the winding voltage from the committed currents and compares the result to the feedback-driven source within $10^{-9}$ V. It then checks rejection of a constant input after a long settling period. Backward Euler introduces damping. Compare two internal rates before fitting measured losses. The iteration bounds constrain cost but give no universal convergence guarantee. An instrumented version should report residual maxima, nonfinite inputs and exhausted iterations through a lock-free diagnostic counter.


## 12. Read the measurements correctly

At 48 kHz the probe renders 60,000 samples, discards the first second and analyzes 12,000 samples. Each selected frequency completes a whole number of periods in 0.25 s. For an input of peak $P=0.5$ and output $y[n]$, compute

$$
A_k=\frac{2}{N}\left|\sum_{n=0}^{N-1}y[n]e^{-j2\pi kfn/F_s}\right|,\quad
G=20\log_{10}(A_1/P),\qquad H_k=20\log_{10}(A_k/A_1).
$$

Here dBc refers to the output fundamental. The table comes from the included program with all bands out, zero panel gain and zero final trim. IDs correspond to the second field printed by the harmonics test.

| Hz | ID | Active model | Drive dB | Gain dB | H2 dBc | H3 dBc |
|---:|---:|---|---:|---:|---:|---:|
| 60 | 0 | Both amplifiers | 0 | −0.1038 | −49.82 | −48.02 |
| 60 | 1 | Transformer alone | 0 | +0.0361 | −117.68 | −92.38 |
| 60 | 2 | Full path | 0 | −0.0780 | −49.85 | −48.04 |
| 60 | 3 | Full path | +12 | −1.3560 | −42.27 | −25.50 |
| 60 | 4 | Linear core, amplifiers on | +12 | −1.4041 | −42.31 | −25.56 |
| 1,000 | 0 | Both amplifiers | 0 | −0.1038 | −49.82 | −48.02 |
| 1,000 | 1 | Transformer alone | 0 | −0.0005 | < −150 | < −150 |
| 1,000 | 2 | Full path | 0 | −0.1043 | −49.86 | −48.02 |
| 1,000 | 3 | Full path | +12 | −1.4317 | −42.33 | −25.53 |
| 1,000 | 4 | Linear core, amplifiers on | +12 | −1.4317 | −42.33 | −25.53 |

At 60 Hz and +12 dB drive the difference in H3 between rows 3 and 4 is just 0.06 dB. The tube stages already produce substantial third harmonic. A full-chain THD reading would tell us little about the core by itself.

The final test changes frequency to 32 Hz, disables both amplifiers and sets drive to +6 dB. The nonlinear core produces **+0.5471 dB gain and −37.40 dBc H3**. The linear core produces **+0.1269 dB gain and −120.14 dBc H3**. The residual in the linear measurement reflects finite settling and numerical error. A linear time-invariant circuit in exact sinusoidal steady state cannot generate H3. The difference in gain also illustrates why the magnetic effect need not be a simple reduction in bass amplitude. The reactive load and coupling capacitor matter.

For a follow-up intermodulation test, combine 32 Hz and 1 kHz. Compare 968, 1,032, 936 and 1,064 Hz products with the core linearized and with the first amplifier isolated. Preserve the same gain staging across comparisons. For odd symmetric transfer the $f_H\pm2f_L$ products are especially informative. Keep these proposed tests separate from the measurements above.

## 13. Oversampling, phase and timing

A single 4× island surrounds both passive banks and the nonlinear feedback stages. This preserves the 27 kHz option and reduces aliasing from the voltage and magnetic nonlinearities. For the FIR let $m=i-192$, $0\le i\le384$.

$$
w_m=0.42+0.5\cos(\pi m/192)+0.08\cos(2\pi m/192),
$$

$$
b_m=w_m\frac{\sin(\pi m/4)}{\pi m},\qquad b_0=1/4,\qquad h_i=b_{i-192}/\sum_{m=-192}^{192}b_m.
$$

Interpolation phase $p$ receives $4\sum_j h_{4j+p}x[n-j]$. The four compensates the zero-insertion loss. Decimation uses phase zero with paired coefficients about the center tap. Each FIR contributes 192 internal samples. Relay should publish **96 host frames** of delay, equivalent to 2 ms at 48 kHz or 1 ms at 96 kHz. Keep the frequency-dependent phase of the circuit intact.

The transition band straddles host Nyquist. Even with the analog blocks disabled the two FIRs affect the top octave near that boundary. For a hard bypass route the original signal through a separate host delay of 96 frames. When changing sample rate, rebuild the plan and clear the histories. For offline bounce flush the FIR and reactive tail with zeros until a measured silence threshold and hold time are satisfied. A 96-frame flush alone truncates low-frequency ringing.

### Cost and precision

The tested build reported 3,560 bytes for `Plan` and 8,048 bytes for `Stereo`. The interpolation phases use 385 coefficient products in total and the symmetric decimator uses 193 per channel per host frame. At 48 kHz stereo that is approximately 55.5 million FIR coefficient products per second, in addition to the bank updates and variable iteration counts. The reference prioritizes auditable equations. Real-time capacity has not been benchmarked.

Start optimization by moving the immutable FIR table into shared storage, arranging phase taps contiguously and avoiding integer remainder operations in the convolution loops. Next cache the two bank denominators and profile iteration counts. Keep the low-frequency recursive states and flux in f64. A short impulse test at 1 kHz is inadequate to approve a precision change at 22 Hz.

For an alias test render swept sines at multiple drives through both 4× and a higher-rate reference, low-pass to the same bandwidth, align delays and compare the residual spectrogram. Inspect images from the first stage before the cut bank. A subsequent dip can hide a large fundamental while leaving the folded products audible. Fourfold oversampling provides no fixed alias-rejection guarantee.

## 14. Wire the node into Relay

The host owns a validated immutable plan and one writable stereo history per node. Prepare the plan on the control thread. The example uses a conservative starting trim for the four-band fixture. The host wrapper belongs in a separate file alongside the extracted module.

```zig host-example
const mp = @import("relay_mp.zig");

pub const Node = struct {
    plan: mp.Plan,
    state: mp.Stereo = .{},

    pub fn init(rate: f64) !Node {
        return .{ .plan = try mp.Plan.prepare(rate, .{
            .bands = .{
                .{ .slot = 6, .mode = .boost, .shelf = true, .gain = 0.55, .width_cw = 0.70 },
                .{ .slot = 5, .mode = .cut, .gain = 0.50, .width_cw = 0.65 },
                .{ .slot = 2, .mode = .boost, .gain = 0.60, .width_cw = 0.40 },
                .{ .slot = 2, .mode = .boost, .shelf = true, .gain = 0.45, .width_cw = 0.80 },
            },
            .trim_db = -6,
        }) };
    }

    pub fn render(self: *Node, left: []f32, right: []f32) bool {
        return self.state.process(&self.plan, f32, left, right);
    }
};
```

The input conversion is $D=4\cdot10^{d/20}$ model volts per normalized peak. The channel gain after cuts is $P=10^{p/20}$. The final multiplier is $10^{t/20}/D$. For an input of 0.5 and zero drive, the neutral first amplifier sees 2 V peak. The inverse compensation removes nominal drive gain and leaves the resulting compression and harmonics. The normalized voltage reference is arbitrary until calibrated.

| Host control | Meaning | Prototype range |
|---|---|---|
| `drive_db` | Changes both amplifiers' operating levels | −24 to +18 dB |
| `panel_db` | Changes second amplifier drive and final level | −6 to +6 dB |
| `trim_db` | Changes return level only | −60 to +24 dB |
| `tubes` | Enables both active curves | Boolean |
| `iron` | Includes coupled output plant and winding feedback when tubes are on | Boolean |
| `linear_core` | Retains winding load, removes nonlinear magnetization | Boolean |

Use nonoverlapping, equal-length planar buffers. The processor returns false before touching mismatched lengths. Keep each state on one rendering worker. Validate finite audio at the graph boundary. With iron disabled, the asymmetric tube model can leave DC. Deliberately mute or reset poisoned state outside the callback. A zero gain setting with all four bands out leaves the amplifier and output path active by default.

### Automation and stereo

The reference has linked controls with independent left and right histories. Store a profile version, each band's mode, slot, shape, gain, width and all global controls in the session. Serialize fields individually. Compiler struct padding and enum layout are unsuitable for a stable preset format.

Do not switch an existing transposed state abruptly between shelf and bell or between banks. The meaning of the state has changed. In Relay, prepare a second plan and history, warm the new path using retained input, then crossfade aligned outputs with $\lambda=(1-\cos\pi u)/2$ for $0\le u\le1$. Use $(1-\lambda)y_A+\lambda y_B$ to preserve amplitude for identical paths. A 20 ms fade is a useful starting point. The 22 Hz example shows why 20 ms of history may be insufficient. Budget both paths, coalesce bursts of edits and retire plans only once the rendering worker has released them.

For drive automation interpolate dB and recompute the reciprocal trim together. For bandwidth automation generate coefficients at bounded control intervals, checking intermediate stability and output continuity. The appendix implements static prepared plans. Crossfading, smoothing, CLAP event dispatch and graph latency compensation belong to the host and are not implemented here.

## 15. Fit a hardware profile

1. **Identify the unit.** Record standard or mastering version, revision, tube substitutions, output wiring, converter loopback and termination. Calibrate the voltage reference with $V_{\rm rms}=0.775\,10^{L_{\rm dBu}/20}$ and $V_p=\sqrt2 V_{\rm rms}$ for a sine.
2. **Measure neutral and out.** Capture gain and phase at small signal with all bands out, then hardware bypass. The reference FIR delay and converter latency must be removed before fitting analog phase.
3. **Fit isolated branches.** Sweep all 44 positions at multiple amounts and widths. Estimate the bell center, opposite shelf feature, plateau and width. Use sufficient capture bandwidth for 27 kHz and enough time for 22 Hz. Add separate models for the high-pass and low-pass selectors if matching the complete panel.
4. **Fit interaction from overlaps.** Hold the isolated gains fixed. Vary $M$ and re-synthesize $a$ for every candidate. Two identical boosts of isolated gain $m$ predict combined gain $m_2=[M(2m-1)-m]/[M+m-2]$. Solving gives $M=[m+m_2(m-2)]/[2m-1-m_2]$. For $m=10,m_2=10.9$ this recovers 12. Use linear voltage ratios throughout. Near unity the estimate is ill-conditioned, so fit several high-depth pairs. Reject a ceiling below the largest isolated gain.
5. **Separate the active stages.** Compare low-level reciprocal pairs and hot reciprocal pairs with matched output levels. Change the channel gain after the cut bank to probe the second stage. Fit amplitude and harmonic phase together. Whole-unit recordings alone will rarely identify every physical tube parameter uniquely.
6. **Fit the magnetic path.** Sweep bass tones at constant voltage, then at constant volt-seconds. Match low-level phase and recovery before adjusting the nonlinear knee. Validate held-out bass bursts and two-tone sidebands. If the response depends on the direction of previous magnetization beyond the existing states, investigate hysteresis.

A useful loss for measured complex ratios $D_{sf}$ and simulated ratios $H_{sf}$ across setting $s$ and frequency $f$ is

$$
J=\sum_{s,f}w_{sf}\left[
(20\log_{10}|H_{sf}/D_{sf}|)^2+
\lambda_\phi\arg(H_{sf}D_{sf}^*)^2\right]
+\lambda_H\sum_{s,k}(\widehat L_{sk}-L_{sk})^2.
$$

Use harmonic levels $L$ in dBc, phase in radians and weights from repeatability. Exclude bins below the measurement floor. Fit positive component values in log space. Reserve the four-band combinations for validation and report the largest errors as well as RMS. A model that matches every isolated control yet misses the overlap experiment still needs work on its shared impedances.

## 16. Build and reproduce

Save this Markdown file under its supplied name. The following shell command extracts only the plain Zig fence and skips the host sketch.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' Relay_Manley_Massive_Passive_Parallel_EQ_Tubes_Transformers.md > relay_mp.zig
zig fmt --check relay_mp.zig
zig test relay_mp.zig
zig test relay_mp.zig -O ReleaseSafe
```

All 12 tests passed in Debug and ReleaseSafe on Zig 0.14.1. The suite checks stereo partitioning, latency, all 44 bell centers, shelf counterbell behavior, overlap, the four-band example, tube derivatives, winding feedback and DC rejection, harmonic probes, invalid settings, four sample rates and isolated magnetic nonlinearity. Some spectral rows are diagnostics with finite-value checks. They do not enforce exact last-digit agreement across CPUs. The numerical assertions establish consistency of the prototype. Hardware equivalence and real-time performance require separate measurements.

## Appendix | Complete Zig processor and tests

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

pub const hz = [4][11]u16{
    .{ 22, 33, 47, 68, 100, 150, 220, 330, 470, 680, 1000 },
    .{ 82, 120, 180, 270, 390, 560, 820, 1200, 1800, 2700, 3900 },
    .{ 220, 330, 470, 680, 1000, 1500, 2200, 3300, 4700, 6800, 10000 },
    .{ 560, 820, 1200, 1800, 2700, 3900, 5600, 8200, 12000, 16000, 27000 },
};
pub const Band = struct {
    slot: u8 = 4,
    mode: enum { out, boost, cut } = .out,
    shelf: bool = false,
    gain: f64 = 0,
    width_cw: f64 = 0.5,
};
pub const Settings = struct {
    bands: [4]Band = @splat(.{}),
    drive_db: f64 = 0,
    panel_db: f64 = 0,
    trim_db: f64 = 0,
    tubes: bool = true,
    iron: bool = true,
    linear_core: bool = false,
};
const Coeff = struct {
    b0: f64 = 0,
    b1: f64 = 0,
    b2: f64 = 0,
    a1: f64 = 0,
    a2: f64 = 0,
    fn make(f: f64, rate: f64, g: f64, q: f64, shape: enum { bell, low, high }) Coeff {
        if (g < 1e-7) return .{};
        const m = lin(g);
        const a = (m - 1) / (12 - m);
        const k = 1 / @tan(pi * f / rate);
        const d = @sqrt((1 + a) * (1 + 12 * a));
        if (shape == .bell) {
            const t = k / (q * d);
            const den = k * k + t + 1;
            return .{ .b0 = a * t / den, .b2 = -a * t / den, .a1 = 2 * (1 - k * k) / den, .a2 = (k * k - t + 1) / den };
        }
        const low = shape == .low;
        const t = if (low) k * d else k / d;
        const u = if (low) a / (1 + t) else a * t / (1 + t);
        return .{ .b0 = u, .b1 = if (low) u else -u, .a1 = (1 - t) / (1 + t) };
    }
};
const State = struct {
    s1: f64 = 0,
    s2: f64 = 0,
    fn commit(s: *State, c: Coeff, v: f64) void {
        const y = c.b0 * v + s.s1;
        s.s1 = c.b1 * v - c.a1 * y + s.s2;
        s.s2 = c.b2 * v - c.a2 * y;
    }
};
const Bank = struct {
    states: [4]State = @splat(.{}),
    fn tick(s: *Bank, cs: *const [4]Coeff, x: f64, comptime cut: bool) f64 {
        var g: f64 = 0;
        var j: f64 = 0;
        for (cs, s.states) |c, t| {
            g += c.b0;
            j += t.s1;
        }
        const k = if (cut) 12.0 else 1.0;
        const y = (g * x + j) / (1 + k * g);
        const v = x - k * y;
        for (cs, &s.states) |c, *t| t.commit(c, v);
        return if (cut) x - 11 * y else x + 11 * y;
    }
};
const Value = struct { y: f64, d: f64 };
fn soft(x: f64) Value {
    const a = 1 / @sqrt(1 + x * x);
    return .{ .y = x * a, .d = a * a * a };
}
fn stage(x: f64, scale: f64, bias: f64) Value {
    const b = soft(bias);
    const a = soft(bias + x / scale);
    return .{ .y = scale * (a.y - b.y) / b.d, .d = a.d / b.d };
}
fn amp(x: f64, second: bool) Value {
    const a = if (second) stage(x, 18, -0.055) else stage(x, 15, 0.085);
    const b = stage(a.y, 24, 0);
    return .{ .y = b.y, .d = a.d * b.d };
}
fn local(x: f64, second: bool) f64 {
    const beta: f64 = if (second) 0.45 else 0.3;
    var y = x;
    for (0..10) |_| {
        const u = amp((1 + beta) * x - beta * y, second);
        const e = y - u.y;
        if (@abs(e) < 1e-12) break;
        y -= e / (1 + beta * u.d);
    }
    return y;
}
const Core = struct {
    z: f64 = 0,
    i: f64 = 0,
    vc: f64 = 0,
    const r = 220.0;
    const load = 10000.0;
    const lm = 150.0;
    const leak = 0.003;
    const inv_c = 100000.0;
    const norm = 1 + r / load;
    fn tick(s: *Core, x: f64, h: f64, tubes: bool, linear: bool) f64 {
        const beta: f64 = if (tubes) 0.45 else 0;
        const a = leak / h;
        const p = r + a + h * inv_c;
        const hist = s.vc - a * s.i;
        var v = (x - hist - p * s.z / lm) / (1 + p / load + p * h / lm);
        for (0..12) |_| {
            const z = s.z + h * v;
            const t = if (linear) 0 else z / 0.014;
            const w = t * t * t * t;
            const i = v / load + z * (1 + w) / lm;
            const u = if (tubes) amp((1 + beta) * x - beta * norm * v, true) else Value{ .y = x, .d = 1 };
            const e = v + p * i + hist - u.y;
            if (@abs(e) < 1e-11) break;
            v -= e / (1 + p * (1.0 / load + h * (1 + 5 * w) / lm) + beta * norm * u.d);
        }
        s.z += h * v;
        const t = if (linear) 0 else s.z / 0.014;
        s.i = v / load + s.z * (1 + t * t * t * t) / lm;
        s.vc += h * inv_c * s.i;
        return norm * v;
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

pub const Plan = struct {
    c: Settings,
    banks: [2][4]Coeff,
    h: [taps]f64,
    dt: f64,
    drive: f64,
    panel: f64,
    trim: f64,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!valid(rate, 44100, 192000)) return error.Rate;
        if (!valid(c.drive_db, -24, 18) or !valid(c.trim_db, -60, 24) or !valid(c.panel_db, -6, 6)) return error.Level;
        var banks: [2][4]Coeff = @splat(@splat(.{}));
        for (c.bands, 0..) |b, j| {
            if (b.slot >= 11 or !valid(b.gain, 0, 1) or !valid(b.width_cw, 0, 1)) return error.Control;
            if (b.mode == .out) continue;
            const f = real(hz[j][b.slot]);
            const n: usize = @intFromBool(b.mode == .cut);
            const w = b.width_cw;
            const g = b.gain * (0.6 + 0.4 * b.gain);
            const q0: f64 = if (j == 0) 1 else 1.5;
            const q = (q0 + (3 - q0) * w) * (0.7 + 0.3 * b.gain);
            if (b.shelf) {
                banks[n][j] = Coeff.make(f, rate * up, g * (20 - 8 * w), q, if (j < 2) .low else .high);
                banks[1 - n][j] = Coeff.make(f, rate * up, 12 * g * w * w, q, .bell);
            } else banks[n][j] = Coeff.make(f, rate * up, g * (6 + 14 * w), q, .bell);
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

        const drive = 4 * lin(c.drive_db);
        return .{ .c = c, .banks = banks, .h = h, .dt = 1 / (rate * up), .drive = drive, .panel = lin(c.panel_db), .trim = lin(c.trim_db) / drive };
    }
};
const Lane = struct {
    src: Ring(latency + 1) = .{},
    down: Ring(taps) = .{},
    boost: Bank = .{},
    cut: Bank = .{},
    tx: Core = .{},
    fn core(s: *Lane, p: *const Plan, x: f64) f64 {
        var y = s.boost.tick(&p.banks[0], x * p.drive, false);
        if (p.c.tubes) y = local(y, false);
        y = s.cut.tick(&p.banks[1], y, true) * p.panel;
        if (p.c.iron) y = s.tx.tick(y, p.dt, p.c.tubes, p.c.linear_core) else if (p.c.tubes) y = local(y, true);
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
const clean = Settings{ .iron = false, .tubes = false };
test "f32 stereo partition, isolation and length errors" {
    const p = try Plan.prepare(48000, demo());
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
fn probe(c: Settings, f: f64, peak: f64) ![3]f64 {
    const p = try Plan.prepare(48000, c);
    var s = Lane{};
    var re = [_]f64{0} ** 3;
    var im = re;
    for (0..60000) |i| {
        const w = 2 * pi * f * real(i) / 48000;
        const y = s.tick(&p, peak * @sin(w));
        if (i >= 48000) for ([_]f64{ 1, 2, 3 }, 0..) |k, j| {
            re[j] += y * @cos(k * w);
            im[j] += y * @sin(k * w);
        };
    }
    var m: [3]f64 = undefined;
    for (&m, 0..) |*v, j| v.* = @sqrt(re[j] * re[j] + im[j] * im[j]) / 6000;
    return .{ db(m[0] / peak), db(m[1] / m[0]), db(m[2] / m[0]) };
}
fn demo() Settings {
    var c = clean;
    c.bands = .{
        .{ .slot = 6, .mode = .boost, .gain = 0.55, .width_cw = 0.7, .shelf = true },
        .{ .slot = 5, .mode = .cut, .gain = 0.5, .width_cw = 0.65 },
        .{ .slot = 2, .mode = .boost, .gain = 0.6, .width_cw = 0.4 },
        .{ .slot = 2, .mode = .boost, .gain = 0.45, .width_cw = 0.8, .shelf = true },
    };
    return c;
}
fn response(c: Settings, f: f64) !f64 {
    const p = try Plan.prepare(48000, c);
    var s = Lane{};
    var a: f64 = 0;
    var b: f64 = 0;
    const count: usize = if (f < 120) 768000 else if (f < 400) 240000 else 96000;
    for (0..count) |i| {
        const x = s.core(&p, if (i == 0) 1 else 0);
        const w = 2 * pi * f * real(i) / 192000;
        a += x * @cos(w);
        b += x * @sin(w);
    }
    return db(@sqrt(a * a + b * b));
}
test "44 bell centers" {
    for (hz, 0..) |row, j| for (row, 0..) |f, k| {
        var c = clean;
        c.bands[j] = .{ .slot = @intCast(k), .mode = .boost, .gain = 1, .width_cw = 1 };
        try near(20, try response(c, real(f)), 0.002);
    };
}
test "shelf counterbell" {
    for (0..4) |j| for ([_]f64{ 0, 0.5, 1 }) |w| {
        var c = clean;
        c.bands[j] = .{ .mode = .boost, .gain = 1, .width_cw = w, .shelf = true };
        const f = real(hz[j][4]);
        try near(10 - 4 * w - 12 * w * w, try response(c, f), 1e-6);
        c.bands[j].mode = .cut;
        try near(-10 + 4 * w + 12 * w * w, try response(c, f), 1e-6);
    };
}
test "coincident boosts and reciprocal cut" {
    var c = clean;
    c.bands[0] = .{ .slot = 10, .mode = .boost, .gain = 1, .width_cw = 1 };
    c.bands[2] = .{ .slot = 4, .mode = .boost, .gain = 1, .width_cw = 1 };
    try near(db(10.9), try response(c, 1000), 1e-7);
    c.bands[2].mode = .cut;
    for ([_]f64{ 200, 750, 1000, 1600, 10000 }) |f| try near(0, try response(c, f), 1e-7);
    const y = try probe(c, 1000, 0.5);
    c.tubes = true;
    const z = try probe(c, 1000, 0.5);
    try near(0, y[0], 1e-5);
    try T.expect(z[0] < -3 and z[2] > 0);
    std.debug.print("pair {d:.4} {d:.4} {d:.4}\n", .{ y[0], z[0], z[2] });
}
test "four band render" {
    const c = demo();
    for ([_]f64{ 80, 220, 330, 470, 560, 820, 1200, 2000, 5000, 12000 }) |f| {
        var sum: f64 = 0;
        for (c.bands, 0..) |b, j| {
            var solo = clean;
            solo.bands[j] = b;
            sum += try response(solo, f);
        }
        const y = try response(c, f);
        std.debug.print("{d:.0} {d:.4} {d:.4} {d:.4}\n", .{ f, y, sum, y - sum });
        if (f == 560) try near(y, (try probe(c, f, 0.1))[0], 0.0001);
    }
}
test "tube derivative" {
    for ([_]bool{ true, false }) |second| for ([_]f64{ -15, -2, 0, 5, 22 }) |x| {
        const d = 1e-5;
        try near(amp(x, second).d, (amp(x + d, second).y - amp(x - d, second).y) / (2 * d), 1e-8);
    };
}
test "feedback KVL and dc rejection" {
    var s = Core{};
    const h = 1.0 / 192000.0;
    for (0..1536000) |j| {
        const x = if (j < 96000) 9 * @sin(2 * pi * real(j) * h * 60) else @as(f64, 1);
        const old = s.i;
        const y = s.tick(x, h, true, false);
        const volts = y / Core.norm + Core.r * s.i + Core.leak * (s.i - old) / h + s.vc;
        try near(volts, amp(1.45 * x - 0.45 * y, true).y, 1e-9);
        if (j == 1535999) try T.expect(@abs(y) < 1e-6);
    }
}
test "harmonics" {
    for ([_]f64{ 60, 1000 }) |f| for ([_]Settings{ .{ .iron = false }, .{ .tubes = false }, .{}, .{ .drive_db = 12 }, .{ .drive_db = 12, .linear_core = true } }, 0..) |c, j| {
        const m = try probe(c, f, 0.5);
        try T.expect(std.math.isFinite(m[0]));
        std.debug.print("{d:.0} {} {d:.4} {d:.2} {d:.2}\n", .{ f, j, m[0], m[1], m[2] });
    };
}
test "bad settings" {
    var c = clean;
    c.bands[1].slot = 11;
    try T.expectError(error.Control, Plan.prepare(48000, c));
    try T.expectError(error.Rate, Plan.prepare(32000, clean));
    try T.expectError(error.Level, Plan.prepare(48000, .{ .drive_db = std.math.nan(f64) }));
}
test "rate stress" {
    var c = Settings{ .drive_db = 18, .panel_db = 6 };
    for (&c.bands) |*b| b.* = .{ .slot = 10, .mode = .boost, .gain = 1, .width_cw = 1, .shelf = true };
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, c);
        var s = Lane{};
        for (0..8192) |j| try T.expect(std.math.isFinite(s.tick(&p, @sin(0.017 * real(j)))));
    }
}
test "isolated core at 32 Hz" {
    var c = Settings{ .tubes = false, .drive_db = 6 };
    const a = try probe(c, 32, 0.5);
    c.linear_core = true;
    const b = try probe(c, 32, 0.5);
    try T.expect(a[2] > b[2] + 20);
    std.debug.print("core {d:.4} {d:.2} linear {d:.4} {d:.2}\n", .{ a[0], a[2], b[0], b[2] });
}
```
