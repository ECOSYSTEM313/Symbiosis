# Relay M5 | Modeling the Pultec MEQ-5 in native Zig

**Passive midrange equalization, coupled boost and dip networks, tube makeup gain and transformer saturation**  
Zig 0.14.1 · Stereo f32 or f64 host · f64 internal signal path · 4× processing · 96 frames fixed latency

Start with a useful puzzle. Set a low-mid peak and the dip to 500 Hz. Give each a magnitude of 6 dB when measured alone. Should their combined response be flat? In the circuit developed here, the answer is no. At 500 Hz it produces **+0.4928 dB**. At 700 Hz it produces **+1.3990 dB**. The two controls change different impedances around the same output node. Summing two independent response curves misses that interaction.

This guide develops an original model that you can compile, measure and modify. Its front-panel selections come from published MEQ-5 documentation. Its passive equivalent, tube laws, feedback coefficient and magnetic constants are explicit design choices. There are no measurements of an actual MEQ-5 in this document. The measurements are of the included program.

## Reading map

| Sections | Engineering task |
|---|---|
| 1–2 | Establish the historical signal path and Relay interface |
| 3–5 | Design the passive network and derive component values from target gains |
| 6–7 | Solve the loaded network each sample and verify the interactions independently |
| 8–10 | Model two triode sections, a cathode follower and negative feedback |
| 11–12 | Integrate magnetic flux, winding current and the output coupling capacitor |
| 13–15 | Evaluate the processor, integrate it into Relay and audition it |
| 16–17 | Fit a particular hardware revision and reproduce the tests |
| Appendix | Complete Zig processor and test suite |

## 1. Read the hardware evidence first

[Pulse Techniques' MEQ-5 specification](https://pulsetechniques.com/products/tube-equalizers/meq-5/) documents three independently adjustable controls and lists the gain ranges below. The [original MEQ-5 manual, drawing E-301, page 5](https://www.benmook.com/tech/documents/Schematics%202/Schematics%201/Pultec%20MEQ5man.pdf#page=5) shows a Triad HS-56 input transformer, a passive equalizer block, two sections of an ECC83/12AX7, a 6AQ5 and a Triad HS-50 output transformer. The 6AQ5 plate and screen are tied in that drawing. Its cathode drives the output network. There is a DC-blocking capacitor in the transformer primary circuit and feedback toward the first triode cathode.

| Control | Selectable frequencies in Hz | Published amount |
|---|---|---:|
| Lower peak | 200, 300, 500, 700, 1,000 | 0 to +10 dB |
| Dip | 200, 300, 500, 700, 1,000, 1,500, 2,000, 3,000, 4,000, 5,000, 7,000 | 0 to −10 dB |
| Upper peak | 1,500, 2,000, 3,000, 4,000, 5,000 | 0 to +8 dB |

That is 21 switch positions across three controls and 11 distinct frequencies. Every boost center is also available to the dip. Only the dip reaches 7 kHz. A software editor can therefore offer 275 different frequency triples before considering amounts.

Two distinctions protect the model from false precision.

- The historical drawing labels the passive network as a block. It does not disclose a complete internal component list for that block. The bridge and shunt circuit below is a synthesized equivalent.
- The current product listing includes a 6X4 rectifier. The historical drawing linked above shows semiconductor rectification. The reference assumes a fixed supply and omits rectifier dynamics, hum and sag. The signal tubes are modeled separately from the power supply.

The [UA Pultec collection manual](https://help.uaudio.com/hc/en-us/articles/7183176266260-Pultec-Passive-EQ-Collection-Manual) is useful for comparing the family of controls and bypass behavior. A related EQP-1A implementation should not determine the MEQ-5 amplifier design. This reference uses two successive inverting stages followed by a noninverting follower instead of a symmetric differential tube approximation.

## 2. Place the subsystems in the DAW

```mermaid
flowchart TD
    A["Host stereo frames"] --> B["4× interpolation and drive"]
    B --> C["Input transformer"]
    C --> D["Passive bridge and shunt"]
    D --> E["Restore insertion loss"]
    E --> F["Two triode sections and follower"]
    F --> G["Output capacitor and transformer"]
    G --> H["Trim and decimation"]
```

The two host channels have independent histories and share one immutable configuration. Set $F_s$ to the host sample rate, $F=4F_s$ and $h=1/F$. Let $d$ and $t$ be input drive and final trim in dB. The program applies

$$
D=4\cdot10^{d/20},\qquad x_v=Dx,\qquad T=10^{t/20}/D.
$$

A normalized peak of 0.5 maps to 2 model volts at zero drive and 5.637 V at +9 dB. The inverse output compensation keeps the nominal small-signal level comparable when drive changes. It does not undo saturation. The voltage scale is illustrative. The separate factor of four inside the interpolator compensates zero insertion and should never be confused with this voltage calibration.

The settings arrays are always ordered **lower peak, dip, upper peak**. Store integer Hz values and positive normalized amounts $a_j\in[0,1]$. The dip's sign comes from its circuit placement. For knob calibration use magnitude $g_j=a_jg_{j,\max}$. A 0.6 setting requests 6 dB in a low or dip branch and 4.8 dB in the upper branch. To request 6 dB of upper lift use 0.75. This is a linear-in-dB software taper. A physical knob marking need not match this fraction.

## 3. A passive bridge with three resonant paths

### 3.1 Electrical model

Represent the input as an ideal voltage source $x$ following the input transformer approximation. Put a fixed series resistor $R_s=9,000$ Ω between the source and output node $y$. Put a load $R_L=1,000$ Ω between $y$ and ground. Wire two series RLC paths across $R_s$ and one series RLC path across $R_L$.

| Branch | Terminals | Positive voltage | Effect at resonance |
|---|---|---|---|
| Lower peak | Source to output | $x-y$ | Bypasses part of the series loss |
| Upper peak | Source to output | $x-y$ | Bypasses part of the series loss |
| Dip | Output to ground | $y$ | Draws additional current from the node |

These internal resistances are synthesized design values. They are separate from the equipment's external impedance ratings. The example assumes a fixed source and load across all settings. Modeling the transformer and equalizer as one shared electrical network is a further refinement discussed in section 16.

For a branch $j$,

$$
Z_j(s)=R_j+sL_j+\frac1{sC_j},\qquad
Y_j(s)=\frac1{Z_j(s)}=\frac{sC_j}{1+sR_jC_j+s^2L_jC_j}.
$$

The branch admittance goes to zero at DC and in the high-frequency limit. At $\Omega_j=1/\sqrt{L_jC_j}$ the reactive voltage drops cancel, and the branch conducts $1/R_j$. The resistors dissipate power. The capacitors and inductors store energy. There is no independent source of gain inside a resonator.

### 3.2 Solve the node

Define the bridge and load admittances

$$
B=1/R_s+Y_0+Y_2,\qquad P=1/R_L+Y_1.
$$

Kirchhoff's current law requires $B(x-y)=Py$. Consequently,

$$
H_{\rm raw}(s)=\frac{y}{x}=\frac{B}{B+P}.
$$

At zero amounts the branch admittances vanish. The divider gives $H_0=R_L/(R_s+R_L)=0.1$ or −20 dB. The recovered EQ response is $H_{\rm EQ}=10H_{\rm raw}$. The factor ten is a normalized representation of loss recovery. The nonlinear amplifier in the program has been scaled for unity slope near idle, so the insertion loss is recovered exactly once.

A boost of 10 dB from this reference means a raw voltage ratio of $0.1\cdot10^{10/20}=0.31623$. The output still lies below the input in this isolated example. The boost comes from losing less voltage at the selected frequency.

### 3.3 Why the controls interact

For a small complex change in bridge or shunt admittance,

$$
\frac{\partial H_{\rm raw}}{\partial B}=\frac{P}{(B+P)^2},\qquad
\frac{\partial H_{\rm raw}}{\partial P}=-\frac{B}{(B+P)^2}.
$$

The effect of moving the lower peak therefore depends on the existing dip and upper peak. The mixed derivative $(B-P)/(B+P)^3$ is generally nonzero. The controls can be turned independently while their resulting curves depend on one another.

Avoid the approximation $H_{\rm total}=H_{\rm lo}H_{\rm dip}H_{\rm hi}$ when the intended circuit shares a node. That product describes three buffered cascaded filters. Its dB values add by construction. We use it later as a comparison to quantify the difference.

## 4. Synthesize each branch from an isolated response target

The parallel resistance of the neutral divider is

$$
R_p=R_s\parallel R_L=\frac{R_sR_L}{R_s+R_L}=900\ \Omega.
$$

For a single bridge branch of impedance $Z$, substitution into the previous expression yields

$$
H_{\rm boost}=\frac{Z+R_s}{Z+R_p}.
$$

For a single shunt branch,

$$
H_{\rm dip}=\frac{Z}{Z+R_p}.
$$

These are normalized transfers after recovery. At resonance $Z=R$. Let $M=10^{g/20}$ with $g$ a positive magnitude in dB, regardless of direction. The peak should reach $M$ and the dip $1/M$. Solving the two equations gives

$$
R_{\rm boost}=\frac{R_s-MR_p}{M-1},\qquad
R_{\rm dip}=\frac{R_p}{M-1}.
$$

A bridge requires $M<R_s/R_p=10$ to retain positive resistance. The chosen maximum of +10 dB corresponds to $M\approx3.162$, well within that limit. At exactly zero amount the formula would divide by zero. An open branch is the correct limit. The source treats normalized amounts below $10^{-8}$ as open to avoid a numerically pointless enormous impedance. A continuously automated extension could use $\operatorname{expm1}(g\ln10/20)$ for $M-1$.

For equal 6 dB magnitudes, $M=1.995262$. The bridge needs 7,238.56 Ω and the shunt needs 904.28 Ω. The two values differ because the paths have different electrical roles.

## 5. Loaded Q, physical values and same-frequency cancellation

### 5.1 Design the width that the listener hears

Write $Z=R+jX$ with $X=\Omega L-1/(\Omega C)$. For either recovered solo response define $R_n$ and $R_d$ as the real parts of the numerator and denominator.

| Branch | $R_n$ | $R_d$ |
|---|---:|---:|
| Boost | $R+R_s$ | $R+R_p$ |
| Dip | $R$ | $R+R_p$ |

Then $|H|^2=(R_n^2+X^2)/(R_d^2+X^2)$. At the center the voltage ratio is $R_n/R_d$. At half the signed gain in dB the squared magnitude is also $R_n/R_d$. Cross-multiplication reduces to $X^2=R_nR_d$ for nonzero gain.

The characteristic impedance $Z_c=\Omega_0L=\sqrt{L/C}$ should therefore be

$$
Z_c=Q\sqrt{R_nR_d},\qquad L=\frac{Z_c}{\Omega_0},\qquad C=\frac{1}{Z_c\Omega_0}.
$$

This is the loaded half-gain Q. Using $Q=\Omega_0L/R$ would describe the isolated series tank current and would miss the surrounding divider. Relay chooses $Q_0=0.85$, $Q_1=1.40$ and $Q_2=1.10$ for the lower peak, dip and upper peak. The dip is narrower than either boost. These are chosen values for testing, not published MEQ-5 bandwidth measurements.

For $u=\sqrt{1+1/(4Q^2)}+1/(2Q)$ the continuous edges are $\Omega_0/u$ and $\Omega_0u$. The width in octaves is $2\log_2 u$. At the digital internal rate use $k=\tan(\pi f_0/F)$ and

$$
f_-=\frac F\pi\arctan(k/u),\qquad f_+=\frac F\pi\arctan(ku).
$$

The tests drive the actual recursive implementation at both predicted edges. A fixed 3 dB bandwidth definition would fail on a 1 dB correction. The half-excursion definition remains usable.

### 5.2 Worked design at 6 dB per control

| Path | Center | Q | Series R | $Z_c$ | L | C |
|---|---:|---:|---:|---:|---:|---:|
| Lower boost | 500 Hz | 0.85 | 7,238.56 Ω | 9,771.62 Ω | 3.1104 H | 32.575 nF |
| Dip | 1 kHz | 1.40 | 904.28 Ω | 1,788.27 Ω | 284.61 mH | 88.999 nF |
| Upper boost | 3 kHz | 1.10 | 7,238.56 Ω | 12,645.62 Ω | 670.87 mH | 4.195 nF |

The table uses $\Omega_0=2\pi f_0$ before digital prewarping. The implementation changes effective R, L and C with amount to maintain the specified solo bandwidth. This is an equivalent network synthesizer. A real potentiometer does not physically change an inductor's winding. A future measured revision can hold L and C fixed while modeling the actual potentiometer connections and resulting width drift.

### 5.3 Why equal settings fail to cancel

At a shared center both branches are purely resistive. For the low peak and dip at 6 dB each,

$$
B=\frac1{9000}+\frac1{7238.56},\qquad P=\frac1{1000}+\frac1{904.28}.
$$

The recovered amplitude is $10B/(B+P)$, or about +0.493 dB. Exact center cancellation requires $P=9B$. Removing the original divider contributions yields $1/R_{\rm dip}=9/R_{\rm boost}$, so the dip would need approximately 804.28 Ω. This corresponds to about 6.52 dB of isolated attenuation. Off-center cancellation would additionally require the full complex relationship $Y_{\rm dip}=9Y_{\rm boost}$ at every frequency. Different bandwidths prevent it.

The practical outcome is a shape with energy on both sides of a shallow center. The center need not fall below unity. Audition the neighboring frequencies rather than relying on knob symmetry.

## 6. Solve three reactive branches at the same sample

### 6.1 Trapezoidal companion model

For branch voltage $v$, current $i$ and capacitor voltage $v_c$,

$$
L\dot i=v-Ri-v_c,\qquad C\dot v_c=i.
$$

Use $K=2F$ and prewarp each center $\Omega_0=K\tan(\pi f_0/F)$. Let $s_c=1/(KC)$, which has units of ohms. Trapezoidal integration gives

$$
v_{c,n}=v_{c,n-1}+s_c(i_n+i_{n-1}),
$$

$$
KL(i_n-i_{n-1})=v_n+v_{n-1}-R(i_n+i_{n-1})-v_{c,n}-v_{c,n-1}.
$$

Eliminate the new capacitor voltage and rearrange:

$$
i_n=Gv_n+J_n,\quad G=\frac1{KL+R+s_c},
$$

$$
J_n=G[v_{n-1}+(KL-R-s_c)i_{n-1}-2v_{c,n-1}].
$$

The state-independent multiplier $G$ is the direct conductance. The history current $J_n$ is known before solving the common node. In Zig, `Branch.g`, `Branch.mem` and `Branch.step` correspond to $G$, $KL-R-s_c$ and $s_c$. `Tank` stores the three preceding quantities. At zero amount all three coefficients are zero.

### 6.2 Eliminate the shared node

Define $B_0=1/R_s+G_0+G_2$ and $P_0=1/R_L+G_1$. The current equation is

$$
B_0(x-y)+J_0+J_2=P_0y+J_1.
$$

The exact update for this discretized network is

$$
y=\frac{B_0x+J_0+J_2-J_1}{B_0+P_0}.
$$

The denominator is positive. Its reciprocal is a preparation-time constant. The render order is important.

1. Read all three old states and evaluate the history currents.
2. Solve for $y$ once.
3. Commit branches zero and two using $x-y$ and branch one using $y$.
4. Apply the scalar makeup and then the nonlinear amplification.

This avoids a one-sample feedback delay and an iterative solver in the passive section. The opposite sign on the dip history follows directly from its current direction. Adding all three histories with the same sign can produce plausible-looking but incorrect spectra.

### 6.3 Continuous energy check

Define $E=\sum_j(L_ji_j^2+C_jv_{c,j}^2)/2$. If $i_s$ is total bridge current, then

$$
xi_s=\dot E+\frac{(x-y)^2}{R_s}+\frac{y^2}{R_L}+\sum_jR_ji_j^2.
$$

All dissipative terms are nonnegative. A passive-core test should exclude the ×10 recovery when checking energy. For a trapezoidal step, use midpoint voltage and current products in the discrete energy balance. Gain automation changes effective component values, which can alter stored energy. Fixed-parameter passivity is not a proof of safe arbitrary switching.

## 7. Verify interaction with an independent frequency-domain calculation

The test oracle recomputes complex admittances without using the running tank coefficients. For a probe frequency $f$ define $r=\tan(\pi f/F)/\tan(\pi f_j/F)$ and $X=Z_c(r-1/r)$. Compute

$$
Y_j=\frac{R_j-jX}{R_j^2+X^2}.
$$

Sum the bridge and shunt terms, then evaluate $20\log_{10}|10B/(B+P)|$. A second measurement excites the actual time-domain circuit with an impulse and projects 48,000 internal samples at 192 kHz onto the same probe frequencies. The two methods agree within the programmed $10^{-7}$ dB tolerance for the combined test. This checks implementation consistency. It does not establish the original hardware circuit.

### Three bands together versus three independent curves

Settings are 500 Hz lower boost at 0.60, 1 kHz dip at 0.60 and 3 kHz upper boost at 0.75. Each has an isolated magnitude of 6 dB. All columns are in dB. The last column is a separate experiment using only the 500 Hz low peak and 500 Hz dip, both at 0.60.

| Probe Hz | Coupled network | Sum of isolated dB | Coupled minus sum | Shared 500 Hz pair |
|---:|---:|---:|---:|---:|
| 200 | 1.4288 | 1.3614 | +0.0674 | 0.7682 |
| 300 | 3.0629 | 2.9993 | +0.0635 | 1.3544 |
| 500 | 5.0244 | 4.9994 | +0.0250 | 0.4928 |
| 700 | 1.6121 | 1.7996 | −0.1876 | 1.3990 |
| 1,000 | −3.7170 | −3.0306 | −0.6864 | 1.0977 |
| 1,500 | −0.7478 | +0.1145 | −0.8623 | 0.5532 |
| 2,000 | 2.0217 | 2.6637 | −0.6421 | 0.3202 |
| 3,000 | 5.6952 | 5.8239 | −0.1288 | 0.1445 |
| 4,000 | 4.1852 | 4.1209 | +0.0643 | 0.0816 |
| 5,000 | 2.6099 | 2.4840 | +0.1259 | 0.0523 |
| 7,000 | 1.2321 | 1.1248 | +0.1073 | 0.0266 |

The 1.5 kHz row is particularly revealing. The independently summed curves predict a slight lift, but the common node produces attenuation. For Relay's EQ display, draw the composite response from the circuit oracle. Draw isolated curves as optional guides. The main curve should track what the program actually renders.


## 8. Convert a tube load line to a normalized transfer law

The passive section has already consumed a factor of ten in voltage at neutral. Fold the nominal makeup gain into the voltage presented to `amplifier`. This keeps the linearized gain of each simulated valve at unity. A calibrated version would distribute the gain between stages using measured grid and plate swings. Applying the full makeup voltage directly to a physical first grid would give an erroneous overload threshold.

Start from an idealized space-charge law $I=K[U]_+^{3/2}$, where $[a]_+=\max(a,0)$. Let $U$ represent effective grid drive including plate feedback. For a grounded-cathode approximation with amplification factor $\mu$, plate load $R_a$ and unbypassed cathode resistance $R_k$, a change in current reduces effective drive by approximately

$$
\Delta U=\Delta V_g-\left[R_k+(R_a+R_k)/\mu\right]\Delta I.
$$

This follows from $U=V_{gk}+V_{ak}/\mu+\text{offset}$ with the same incremental current crossing both resistances. Divide by quiescent $U_q$, define $t=U/U_q$, and absorb the voltage scaling into $k$. The dimensionless loading $p=I_q[R_k+(R_a+R_k)/\mu]/U_q$ gives

$$
I/I_q=t^{3/2},\qquad t+p t^{3/2}=1+p+kx=b.
$$

For $b\le0$ set current to zero. Otherwise solve the monotone equation with $t_0=b/(1+p)$ and

$$
t_{j+1}=t_j-\frac{t_j(1+p\sqrt{t_j})-b}{1+1.5p\sqrt{t_j}}.
$$

The positive root is unique. Convexity puts the tangent intercept at or above that root after the first step. The implementation allows nine iterations and exits early at absolute residual below $10^{-13}$.

Normalize the incremental current around $t=1$ and impose a finite upper current excursion $c$.

$$
N=\frac{1+1.5p}{1.5k},\qquad V(x)=N\min(t^{3/2}-1,c).
$$

Implicit differentiation gives the slope in the conducting region below the ceiling,

$$
V'(x)=\frac{(1+1.5p)\sqrt t}{1+1.5p\sqrt t}.
$$

Both limited regions return zero slope. Check $V(0)=0$ and $V'(0)=1$. The voltage ceiling is deliberately simple. Its corner generates high harmonics under large overload, which makes it a priority for alias testing.

## 9. Two inverting stages and a cathode follower

| Stage | $k$ per model volt | $p$ | $c$ | Output sign |
|---|---:|---:|---:|---|
| First 12AX7 section | 0.16 | 0.55 | 1.4 | Inverting |
| Second 12AX7 section | 0.24 | 0.80 | 1.3 | Inverting |
| Triode-connected 6AQ5 follower | 0.35 | 1.80 | 1.1 | Positive |

The first two sections convert more current to a lower plate voltage. The follower takes its signal from a cathode whose voltage increases with current. The larger effective $p$ represents stronger local degeneration. The parameters describe a family of curves. They do not identify the tubes from datasheet characteristics.

$$
F(x)=V_3(-V_2(-V_1(x))),\qquad F'=V'_3 V'_2 V'_1
$$

Evaluate each slope at its own input. The two sign changes cancel in the derivative, yet their placement changes even-order distortion. Expand $V_i(x)=x+a_i x^2+O(x^3)$ by differentiating the slope at zero.

$$
a_i=\frac{k_i}{4(1+1.5p_i)^2},\qquad
F(x)=x+(a_1-a_2+a_3)x^2+O(x^3).
$$

The coefficients are approximately 0.01201, 0.01240 and 0.00639 per volt. The first two nearly cancel. A single symmetric clipper would miss both this effect and the follower's residual second harmonic.

### What the static approximation loses

Drawing E-301 shows an interstage 0.047 µF capacitor and a 330 kΩ resistance. Taken alone their time constant is 15.51 ms and their corner is 10.26 Hz. The actual pole depends on driving impedance and the rest of the circuit. To add a first approximation, store capacitor voltage $q$ between stages, use input $u=-V_1(e)$ and solve

$$
q_n=\frac{q_{n-1}+\alpha u_n}{1+\alpha},\quad
v_{g2}=u_n-q_n,\quad\alpha=h/(RC).
$$

Use $1/(1+\alpha)$ in the chain derivative. Hold $q_{n-1}$ fixed throughout feedback iterations and commit $q_n$ once. Updating it on every Newton step makes the tone depend on iteration count. The appendix omits this extension, grid conduction, bias shift, supply ripple and supply sag. With output iron disabled, the asymmetric tube law can pass a DC offset to the host.

## 10. Solve global negative feedback without a sample delay

Use the effective feedback parameter $\beta=0.6$. The 20 kΩ feedback path in E-301 suggests where to close a loop. Its resistor value alone cannot establish the loop gain. Here the normalization preserves unity small-signal gain.

$$
e=(1+\beta)x-\beta y,\qquad r(y)=y-F(e),\qquad
y_{j+1}=y_j-\frac{r(y_j)}{1+\beta F'(e_j)}.
$$

The derivative of the residual is at least one, so there is only one solution. Start with $x$ limited to ±7 model volts, stop below $10^{-11}$ residual or after eight updates. The cap bounds work. A production build should count cap hits and measure final residuals under adversarial input. Monotonicity alone does not prove convergence within eight steps.

Substituting $y=x+a_{\rm cl}x^2+\cdots$ gives $a_{\rm cl}=(a_1-a_2+a_3)/(1+\beta)\approx0.003753$ per volt. Since $\sin^2\theta=(1-\cos 2\theta)/2$, a sine of peak $A$ produces

$$
20\log_{10}(H_2/H_1)\approx20\log_{10}(|a_{\rm cl}|A/2).
$$

At $A=2$ V the prediction is −48.51 dBc. The isolated amplifier renders −48.54 dBc. This checks the signs, gain staging and feedback scaling independently of the numerical derivative test.

## 11. Transformer saturation as a function of volt-seconds

Use primary-referred flux linkage $z=N_p\Phi$ in volt-seconds. Faraday's law gives $v=\dot z$. A sinusoidal winding voltage of peak $V_p$ gives peak linkage $V_p/(2\pi f)$. At 2 V peak this is 5.31 mV·s at 60 Hz and 0.318 mV·s at 1 kHz. The same peak meter reading can imply very different magnetic loading.

For an illustrative reversible core use the odd magnetizing current law

$$
M(z)=\frac{z}{L_m}\left[1+(z/z_k)^4\right],\qquad
L_{\rm inc}=\left(\frac{dM}{dz}\right)^{-1}
=\frac{L_m}{1+5(z/z_k)^4}.
$$

At the knee, current is twice the linear prediction and incremental inductance is one sixth its low-level value. The extra current causes voltage drops across series impedance. With an ideal voltage source directly across the core, nonlinear current alone would leave the imposed voltage unchanged.

| Referred quantity | Input | Output |
|---|---:|---:|
| Series $R$ | 60 Ω | 350 Ω |
| Load $R_L$ | 600 Ω | 10 kΩ |
| $L_m$ | 5 H | 320 H |
| Leakage $L_\ell$ | 0.3 mH | 6 mH |
| $z_k$ | 0.009 V·s | 0.050 V·s |
| Series $C$ | Omitted | 2 µF |
| Internal drive scale $d$ | 1 | 6 |

Only the output capacitor value here follows the drawing directly. The other constants are tuning seeds. In particular $d$ scales the voltage excursion and is divided out on return. It is separate from the impedance reflection $R_L=(N_p/N_s)^2R_{\rm secondary}$ that would be used with known winding data.

The state equations use total series current $i$ and capacitor voltage $v_c$. Set $C^{-1}=0$ for the input and initialize $v_c=0$.

$$
dx=v+Ri+L_\ell\dot i+v_c,\quad i=v/R_L+M(z),\quad
\dot v_c=i/C,\quad \dot z=v.
$$

Here $dx$ means the product $d\,x$. The returned voltage is $v(1+R/R_L)/d$, compensating the resistive midband loss. In the small-signal limit, before compensation,

$$
Z_p=\frac{sL_m R_L}{sL_m+R_L},\qquad
\frac{v}{d\,x}=\frac{Z_p}{R+sL_\ell+1/(sC)+Z_p}.
$$

The output LC scale $1/(2\pi\sqrt{L_m C})$ is 6.29 Hz. Losses and load determine the actual response. This capacitor also keeps a rectified tube offset from continuously driving the primary.

## 12. One implicit scalar solve per transformer

With internal period $h$, backward Euler gives $v=(z-z_o)/h$, $v_c=v_{c,o}+hi/C$. Eliminate $i$ and $v_c$ using

$$
a=L_\ell/h,\quad r=R+a+h/C,\quad k=1+r/R_L,\quad
w=d\,x+a i_o-v_{c,o}.
$$

The remaining scalar residual and derivative are

$$
E(z)=k(z-z_o)+h[rM(z)-w],\qquad
E'(z)=k+\frac{hr}{L_m}[1+5(z/z_k)^4].
$$

Start at the linear solution $z_0=(kz_o+hw)/(k+hr/L_m)$, then subtract $E/E'$ at most eight times. Reconstruct $v$, $i$ and $v_c$ in that order. Setting the knee to infinity removes the nonlinear term while preserving all winding and capacitor states. This is the most informative control for testing the magnetic contribution.

An energy check follows by integrating current with respect to linkage.

$$
W=\frac{z^2}{2L_m}+\frac{z^6}{6L_m z_k^4}
+\frac12 L_\ell i^2+\frac12 C v_c^2,\qquad
\dot W=d\,x i-Ri^2-v^2/R_L.
$$

Omit the capacitor term on input. With zero input the exact system dissipates energy. Backward Euler adds numerical damping, so compare a high-rate render before fitting physical losses. This single-valued magnetization law has no remanence or hysteresis loop. It also omits winding capacitance and frequency-dependent core losses. A memory-dependent extension needs measurements of the path taken on rising and falling excitation.


## 13. Measure the assembled processor

The `probe` function renders 60,000 samples at 48 kHz, discards the first second and retains $N=12000$ samples. Both test tones complete an integer number of cycles in this interval. With reference peak $A=0.5$, compute

$$
B_k=\frac{2}{N}\left|\sum_{n=0}^{N-1} y[n]e^{-j2\pi kfn/F_s}\right|,\quad
G=20\log_{10}(B_1/A),\quad H_k=20\log_{10}(B_k/B_1).
$$

All amounts are zero. The row IDs match the second column printed by the Zig test. The values below came from the prototype. Very small spectral components are sensitive to roundoff.

| Hz | ID | Active path | Drive dB | Gain dB | H2 dBc | H3 dBc |
|---:|---:|---|---:|---:|---:|---:|
| 60 | 0 | Tubes | 0 | −0.0276 | −48.54 | −59.39 |
| 60 | 1 | Both transformers | 0 | +0.0195 | −164.97 | −60.69 |
| 60 | 2 | Complete | 0 | −0.0081 | −48.56 | −56.66 |
| 60 | 3 | Complete | +9 | +0.2604 | −40.78 | −25.04 |
| 60 | 4 | Linear magnetization, tubes on | +9 | −0.2536 | −40.55 | −38.80 |
| 1,000 | 0 | Tubes | 0 | −0.0276 | −48.54 | −59.39 |
| 1,000 | 1 | Both transformers | 0 | −0.0027 | < −150 | < −150 |
| 1,000 | 2 | Complete | 0 | −0.0303 | −48.54 | −59.40 |
| 1,000 | 3 | Complete | +9 | −0.2685 | −40.54 | −38.78 |
| 1,000 | 4 | Linear magnetization, tubes on | +9 | −0.2685 | −40.54 | −38.78 |

Compare rows 3 and 4 at 60 Hz. Nonlinear magnetization raises the third harmonic by 13.76 dB. At 1 kHz the change disappears to the displayed precision. This explains why a midrange EQ can sound different on a full mix and on a high-passed stem with identical midrange content. Low-frequency energy reaches both transformers even with every EQ knob down. To investigate intermodulation, add a 1 kHz probe to the 60 Hz tone and inspect 940, 1,060, 880 and 1,120 Hz while toggling `linear_iron`. Those sidebands are a proposed follow-up experiment.

## 14. Rate conversion, latency and callback cost

The reference places the entire circuit in one 4× domain. With $m=i-192$, form 385 coefficients using

$$
w_m=0.42+0.5\cos(\pi m/192)+0.08\cos(2\pi m/192),\quad
b_m=w_m\frac{\sin(\pi m/4)}{\pi m},\qquad b_0=1/4.
$$

Normalize by the sum to get $h_i$. Each interpolation phase $p$ computes $4\sum_j h_{4j+p}x[n-j]$ over existing taps. Decimation emits phase zero after evaluating a symmetric convolution of the processed internal stream. Both filters contribute 192 internal samples of delay, for **96 host frames** total, or 2 ms at 48 kHz. The analog model adds frequency-dependent phase. Compensate the fixed FIR delay in the graph and retain the modeled phase.

The cutoff falls at host Nyquist. Response rolls off near that boundary and the finite transition band permits some folding. Fourfold oversampling cannot remove every alias produced by a clipped stage. For release testing, sweep high-frequency sines at maximum drive, compare with a higher-rate reference filtered to the same passband, time-align the renders and measure the in-band residual. Repeat at 44.1 kHz where the transition is especially important.

The implementation uses 385 interpolation products and 193 decimation products per channel per host frame, roughly 55.5 million coefficient products per stereo second at 48 kHz. The bounded nonlinear loops add variable work. On the tested build `@sizeOf(Plan)` was 3,360 bytes and `@sizeOf(Stereo)` was 7,984 bytes. Each lane owns its two rings, three reactive branches and two winding states.

For optimization, first share the FIR table across plans, then arrange the four phases contiguously and use mirrored ring storage to remove inner-loop modulo operations. Benchmark before converting any state to f32. In particular, $(z-z_o)/h$ can amplify cancellation errors. Record maximum and percentile callback times with many instances, silence tails, hot bass and simultaneous parameter changes. At 48 kHz a 64-frame callback has 1.333 ms for the entire graph. No real-time capacity benchmark has been established here.

## 15. Wire the node into Relay

Use this sketch in a separate host module. The appendix is self-contained. The host supplies two nonoverlapping planar buffers of equal length.

```zig host-example
const m5 = @import("relay_m5.zig");

const Node = struct {
    plan: m5.Plan,
    history: m5.Stereo = .{},

    pub fn init(rate: f64) !Node {
        return .{ .plan = try m5.Plan.prepare(rate, .{
            .hz = .{ 500, 1000, 3000 },
            .amount = .{ 0.60, 0.60, 0.75 },
            .trim_db = -6,
        }) };
    }

    pub fn render(self: *Node, left: []f32, right: []f32) bool {
        return self.history.process(&self.plan, f32, left, right);
    }
};
```

Prepare outside the callback. Validate project state before publication. Each instance has a single owner while rendering. Preserve history between blocks, including short final blocks. Reject or sanitize nonfinite audio at the graph boundary. The settings validator protects controls only. A NaN in a recursive state can otherwise poison all later samples.

| Listening objective | Configuration |
|---|---|
| Clean EQ | Disable `input`, `tubes` and `output`, leave `eq` enabled |
| Amplifier and iron alone | Disable `eq`, keep both transformers and tubes |
| Isolate saturation of iron | Compare `linear_iron` true and false at equal drive |
| Hard bypass | Delay original audio by 96 frames in the host and switch there |
| Matched comparison | Measure level on the same passage and adjust final trim |

Disabling a stage freezes its state. Reusing it later can reintroduce stale energy. For discrete selector changes prepare a second plan and lane pair, warm it with recent input history and crossfade aligned outputs over, for example, 20 ms. With $u$ ramping from zero to one, use $\lambda=(1-\cos\pi u)/2$ and $y=(1-\lambda)y_A+\lambda y_B$. The weights sum to unity for strongly correlated versions. Preallocate both paths and budget their overlapping work. Coalesce incoming switches during the fade. Retire the previous plan away from the audio thread. This transition manager is a host responsibility in the prototype.

For continuous automation, split blocks at event offsets. Smooth drive in dB and recompute its reciprocal compensation together. For EQ amounts, interpolate conductance toward zero as a branch opens. Recompute every dependent companion coefficient from the same intermediate parameters. A coefficient change can alter stored energy, so compare this approach against two independent paths before enabling fast modulation.

### Three listening experiments

| Source | Selectors in Hz | Normalized amounts | What to listen for |
|---|---|---|---|
| Synth bass | 200 / 500 / 1500 | 0.25 / 0.30 / 0.15 | Compare low-mid body and note definition, then raise drive with EQ bypassed |
| Vocal | 300 / 1000 / 3000 | 0.10 / 0.25 / 0.25 | Compare the center of the dip with the upper shoulder on consonants |
| Electric piano | 700 / 700 / 4000 | 0.40 / 0.40 / 0.20 | Toggle the shared-frequency pair together and inspect both shoulders |

Start with conservative output trim. Compare at matched loudness and keep track of peak headroom separately. These are experiments with the synthesized network.

## 16. Fit one physical unit

1. **Establish a voltage reference.** Record the hardware revision, generator impedance, load, converter loopback, sample rate and RMS voltage at a known digital sine amplitude. Convert by $V_{\rm rms}=0.775\,10^{L_{\rm dBu}/20}$. Multiply by $\sqrt2$ for sine peak. Keep peak and RMS references separate when replacing the factor four.
2. **Extract the passive response.** At low level record a neutral sweep and each selector at several amounts. Divide complex responses by the neutral sweep after removing differential transport delay. Avoid near-zero reference bins. Fit center, gain taper and loaded Q before adjusting interaction.
3. **Challenge the topology.** Hold out coincident peak/dip settings, adjacent settings and all-three combinations. Compare residuals on both sides of each center. A systematic interaction error can signal an incorrect common impedance. If it persists, revise the network topology before adding more curve parameters.
4. **Fit color.** Use midband level sweeps for the amplifier, then bass sweeps at constant voltage and constant volt-seconds for magnetic behavior. Record harmonic phases as well as levels. Use internal stage measurements only if available from an appropriate test setup. A two-port recording alone generally cannot uniquely identify the input and output cores.
5. **Validate recovery.** Compare bursts followed by silence, unequal positive and negative excursions, two-tone intermodulation and low-frequency decay. If recovery depends on previous overload, investigate coupling and bias states before increasing static curvature.

For measured complex ratios $D_{sf}$ and modeled ratios $H_{sf}(\theta)$ at setting $s$ and frequency $f$, a practical objective is

$$
J=\sum_{s,f}w_{sf}\left[
(20\log_{10}|H_{sf}/D_{sf}|)^2+
\lambda_\phi\arg(H_{sf}D_{sf}^*)^2\right]
+\lambda_p\|\theta-\theta_0\|_2^2.
$$

Use log parameters for positive resistances and inductances, radians for phase, and set the weights from measurement repeatability. Exclude bins below the noise floor. Keep a hardware profile separate from user knob settings so existing sessions can retain the original model.

## 17. Reproduce the tests

Save the file under its supplied name. In a shell with Zig 0.14.1 on the path, extract only the plain Zig fence. The host sketch has a separate tag.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' Relay_Pultec_MEQ5_Passive_Midrange_Tubes_Transformers.md > relay_m5.zig
zig fmt --check relay_m5.zig
zig test relay_m5.zig
zig test relay_m5.zig -O ReleaseSafe
```

The 12 tests passed in Debug and ReleaseSafe. The passive-only full render measured −3.7169940 dB at 1 kHz for the three-band example. The tests cover isolated selectors, loaded bandwidth, interactions, feedback, winding equations, stereo partitioning, latency and stress inputs. The color probe prints spectral diagnostics and checks finite fundamental gain. It does not assert exact harmonic levels. Use the printed table as a baseline when revising the model.

## Appendix | Complete native Zig module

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
    hz: [3]u16 = .{ 500, 1000, 3000 },
    amount: [3]f64 = @splat(0),
    eq: bool = true,
    tubes: bool = true,
    input: bool = true,
    output: bool = true,
    linear_iron: bool = false,
    drive_db: f64 = 0,
    trim_db: f64 = 0,
};
const table = [3][]const u16{ &.{ 200, 300, 500, 700, 1000 }, &.{ 200, 300, 500, 700, 1000, 1500, 2000, 3000, 4000, 5000, 7000 }, &.{ 1500, 2000, 3000, 4000, 5000 } };
const series = 9000.0;
const load = 1000.0;
const rp = 900.0;
const widths = [3]f64{ 0.85, 1.4, 1.1 };
const maxima = [3]f64{ 10, 10, 8 };
const Branch = struct {
    g: f64 = 0,
    mem: f64 = 0,
    step: f64 = 0,
    fn make(fs: f64, f: f64, amount: f64, j: usize) Branch {
        if (amount < 1e-8) return .{};
        const m = lin(maxima[j] * amount);
        const r = if (j == 1) rp / (m - 1) else rp * (10 - m) / (m - 1);
        const z = @sqrt((r + rp) * (if (j == 1) r else r + series)) * widths[j];
        const k = 2 * fs;
        const w = k * @tan(pi * f / fs);
        const l = z / w;
        const step = z * w / k;
        return .{ .g = 1 / (k * l + r + step), .mem = k * l - r - step, .step = step };
    }
};
const Tank = struct {
    i: f64 = 0,
    vc: f64 = 0,
    prev: f64 = 0,
    fn history(s: Tank, b: Branch) f64 {
        return b.g * (s.prev + b.mem * s.i - 2 * s.vc);
    }
    fn commit(s: *Tank, b: Branch, v: f64, h: f64) void {
        const i = b.g * v + h;
        s.vc += b.step * (s.i + i);
        s.prev = v;
        s.i = i;
    }
};
const Net = struct {
    branches: [3]Branch,
    bridge: f64,
    inv: f64,
    fn make(fs: f64, c: Settings) Net {
        var b: [3]Branch = undefined;
        for (&b, 0..) |*v, j| v.* = Branch.make(fs, real(c.hz[j]), c.amount[j], j);
        const bridge = 1.0 / series + b[0].g + b[2].g;
        return .{ .branches = b, .bridge = bridge, .inv = 1 / (bridge + 1.0 / load + b[1].g) };
    }
};
const Passive = struct {
    tanks: [3]Tank = @splat(.{}),
    fn tick(s: *Passive, p: *const Net, x: f64) f64 {
        var h: [3]f64 = undefined;
        for (&h, 0..) |*v, j| v.* = s.tanks[j].history(p.branches[j]);
        const y = (p.bridge * x + h[0] + h[2] - h[1]) * p.inv;
        for (&s.tanks, 0..) |*v, j| v.commit(p.branches[j], if (j == 1) y else x - y, h[j]);
        return y;
    }
};
const Value = struct { y: f64, slope: f64 };
// Dimensionless effective grid drive, normalized output current.
fn valve(x: f64, scale: f64, p: f64, cap: f64) Value {
    const rhs = 1 + p + scale * x;
    const norm = (1 + 1.5 * p) / (1.5 * scale);
    if (rhs <= 0) return .{ .y = -norm, .slope = 0 };
    var t = rhs / (1 + p);
    for (0..9) |_| {
        const root = @sqrt(t);
        const residual = t * (1 + p * root) - rhs;
        if (@abs(residual) < 1e-13) break;
        t -= residual / (1 + 1.5 * p * root);
    }
    const root = @sqrt(t);
    const v = t * root - 1;
    if (v >= cap) return .{ .y = cap * norm, .slope = 0 };
    return .{ .y = norm * v, .slope = (1 + 1.5 * p) * root / (1 + 1.5 * p * root) };
}
fn forward(x: f64) Value {
    const a = valve(x, 0.16, 0.55, 1.4);
    const b = valve(-a.y, 0.24, 0.8, 1.3);
    const c = valve(-b.y, 0.35, 1.8, 1.1);
    return .{ .y = c.y, .slope = a.slope * b.slope * c.slope };
}
const beta = 0.6;
fn amplifier(x: f64) f64 {
    var y = std.math.clamp(x, -7.0, 7.0);
    for (0..8) |_| {
        const f = forward((1 + beta) * x - beta * y);
        const e = y - f.y;
        if (@abs(e) < 1e-11) break;
        y -= e / (1 + beta * f.slope);
    }
    return y;
}
const Iron = struct {
    r: f64,
    load_r: f64,
    l: f64,
    knee: f64,
    leak: f64,
    inv_cap: f64,
    ratio: f64,
    fn magnet(c: Iron, z: f64) f64 {
        const t = z / c.knee;
        return z * (1 + t * t * t * t) / c.l;
    }
};
const Winding = struct {
    z: f64 = 0,
    i: f64 = 0,
    vc: f64 = 0,
    fn tick(s: *Winding, c: Iron, dt: f64, x: f64) f64 {
        const a = c.leak / dt;
        const r = c.r + a + dt * c.inv_cap;
        const k = 1 + r / c.load_r;
        const w = c.ratio * x + a * s.i - s.vc;
        var z = (k * s.z + dt * w) / (k + dt * r / c.l);
        for (0..8) |_| {
            const t = z / c.knee;
            const e = k * (z - s.z) + dt * (r * c.magnet(z) - w);
            if (@abs(e) < 1e-13 * dt) break;
            z -= e / (k + dt * r * (1 + 5 * t * t * t * t) / c.l);
        }
        const v = (z - s.z) / dt;
        s.z = z;
        s.i = c.magnet(z) + v / c.load_r;
        s.vc += dt * c.inv_cap * s.i;
        return v * (1 + c.r / c.load_r) / c.ratio;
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
    net: Net,
    tx: [2]Iron,
    h: [taps]f64,
    dt: f64,
    drive: f64,
    trim: f64,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!valid(rate, 44100, 192000)) return error.Rate;
        if (!valid(c.drive_db, -24, 24) or !valid(c.trim_db, -60, 24)) return error.Level;
        for (table, 0..) |row, j| {
            if (std.mem.indexOfScalar(u16, row, c.hz[j]) == null) return error.Selector;
            if (!valid(c.amount[j], 0, 1)) return error.Amount;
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

        const inf = std.math.inf(f64);
        const tx = [2]Iron{
            .{ .r = 60, .load_r = 600, .l = 5, .knee = if (c.linear_iron) inf else 0.009, .leak = 0.0003, .inv_cap = 0, .ratio = 1 },
            .{ .r = 350, .load_r = 10000, .l = 320, .knee = if (c.linear_iron) inf else 0.05, .leak = 0.006, .inv_cap = 500000, .ratio = 6 },
        };
        const drive = 4 * lin(c.drive_db);
        return .{ .c = c, .net = Net.make(rate * up, c), .tx = tx, .h = h, .dt = 1 / (rate * up), .drive = drive, .trim = lin(c.trim_db) / drive };
    }
};
const Lane = struct {
    src: Ring(latency + 1) = .{},
    down: Ring(taps) = .{},
    tx: [2]Winding = @splat(.{}),
    passive: Passive = .{},
    fn core(s: *Lane, p: *const Plan, x: f64) f64 {
        var y = x * p.drive;
        if (p.c.input) y = s.tx[0].tick(p.tx[0], p.dt, y);
        if (p.c.eq) y = 10 * s.passive.tick(&p.net, y);
        if (p.c.tubes) y = amplifier(y);
        if (p.c.output) y = s.tx[1].tick(p.tx[1], p.dt, y);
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
// Independent frequency-domain check. No runtime tank coefficients.
fn oracle(c: Settings, fs: f64, f: f64) f64 {
    var br: f64 = 1.0 / series;
    var bi: f64 = 0;
    var yr: f64 = 1.0 / load;
    var yi: f64 = 0;
    for (c.amount, 0..) |v, j| {
        if (v < 1e-8) continue;
        const g = lin(v * maxima[j]);
        const r = if (j == 1) rp / (g - 1) else (series - rp * g) / (g - 1);
        const k = @tan(pi * f / fs) / @tan(pi * real(c.hz[j]) / fs);
        const x = widths[j] * (k - 1 / k) * @sqrt((r + rp) * (if (j == 1) r else r + series));
        const d = r * r + x * x;
        if (j == 1) {
            yr += r / d;
            yi -= x / d;
        } else {
            br += r / d;
            bi -= x / d;
        }
    }
    return db(10 * @sqrt((br * br + bi * bi) / ((br + yr) * (br + yr) + (bi + yi) * (bi + yi))));
}
fn response(c: Settings, f: f64) f64 {
    const p = Net.make(192000, c);
    var s = Passive{};
    var a: f64 = 0;
    var b: f64 = 0;
    for (0..48000) |i| {
        const v = 10 * s.tick(&p, if (i == 0) 1 else 0);
        const w = 2 * pi * f * real(i) / 192000;
        a += v * @cos(w);
        b -= v * @sin(w);
    }
    return db(@sqrt(a * a + b * b));
}
test "neutral insertion loss" {
    var s = Passive{};
    const p = Net.make(192000, .{});
    for (0..1024) |i| {
        const x = @sin(real(i));
        try near(0.1 * x, s.tick(&p, x), 1e-14);
    }
}
test "all 21 selector positions" {
    for (table, 0..) |row, j| for (row) |f| {
        var c = Settings{};
        c.hz[j] = f;
        c.amount[j] = 1;
        try near(if (j == 1) -maxima[j] else maxima[j], response(c, real(f)), 1e-7);
    };
}
test "equal boost and dip and combined response" {
    const overlap = Settings{ .hz = .{ 500, 500, 3000 }, .amount = .{ 0.6, 0.6, 0 } };
    try near(oracle(overlap, 192000, 500), response(overlap, 500), 1e-8);
    const c = Settings{ .hz = .{ 500, 1000, 3000 }, .amount = .{ 0.6, 0.6, 0.75 } };
    for ([_]f64{ 200, 300, 500, 700, 1000, 1500, 2000, 3000, 4000, 5000, 7000 }) |f| {
        const y = response(c, f);
        try near(oracle(c, 192000, f), y, 1e-7);
        var sum: f64 = 0;
        for (0..3) |i| {
            var solo = Settings{ .hz = c.hz };
            solo.amount[i] = c.amount[i];
            sum += oracle(solo, 192000, f);
        }
        std.debug.print("{d:.0} {d:.4} {d:.4} {d:.4} {d:.4}\n", .{ f, y, sum, y - sum, response(overlap, f) });
    }
}
test "loaded bandwidth" {
    for (0..3) |j| {
        var c = Settings{};
        c.amount[j] = 0.8;
        const a = 0.5 / widths[j];
        const u = a + @sqrt(1 + a * a);
        const k = @tan(pi * real(c.hz[j]) / 192000);
        for ([_]f64{ k / u, k * u }) |v| {
            const f = 192000.0 / pi * std.math.atan(v);
            const sign: f64 = if (j == 1) -1 else 1;
            try near(sign * 0.4 * maxima[j], response(c, f), 1e-7);
        }
    }
}
test "stage derivative and feedback residual" {
    try near(0, amplifier(0), 1e-12);
    try near(1, (amplifier(0.0001) - amplifier(-0.0001)) / 0.0002, 1e-6);
    for (0..2001) |j| {
        const x = (real(j) - 1000) / 25;
        const y = amplifier(x);
        try near(y, forward((1 + beta) * x - beta * y).y, 1e-8);
    }
    try T.expect(@abs(amplifier(2) + amplifier(-2)) > 0.001);
}
test "both windings KVL, symmetry and DC blocking" {
    const p = try Plan.prepare(48000, .{});
    for (p.tx) |c| {
        var s = Winding{};
        var t = Winding{};
        var y: f64 = 0;
        for (0..384000) |j| {
            const x = if (j < 96000) 2 * @sin(2 * pi * 60 * real(j) * p.dt) else @as(f64, 1);
            const old = s.i;
            y = s.tick(c, p.dt, x);
            try near(y, -t.tick(c, p.dt, -x), 1e-11);
            const v = y * c.ratio / (1 + c.r / c.load_r);
            try near(c.ratio * x, v + c.r * s.i + c.leak * (s.i - old) / p.dt + s.vc, 1e-8);
        }
        try T.expect(@abs(y) < 1e-5);
        if (c.inv_cap > 0) try near(c.ratio, s.vc, 1e-5);
    }
}
test "invalid controls" {
    try T.expectError(error.Selector, Plan.prepare(48000, .{ .hz = .{ 250, 1000, 3000 } }));
    try T.expectError(error.Amount, Plan.prepare(48000, .{ .amount = .{ 0, 1.1, 0 } }));
    try T.expectError(error.Rate, Plan.prepare(std.math.nan(f64), .{}));
}
const clean = Settings{ .input = false, .tubes = false, .output = false };
test "f32 stereo partition, isolation and length errors" {
    const p = try Plan.prepare(48000, .{ .amount = .{ 0.6, 0.6, 0.75 } });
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
        if (i >= 48000) for ([_]f64{ 1, 2, 3 }, 0..) |k, j| {
            re[j] += y * @cos(k * w);
            im[j] += y * @sin(k * w);
        };
    }
    var m: [3]f64 = undefined;
    for (&m, 0..) |*v, j| v.* = @sqrt(re[j] * re[j] + im[j] * im[j]) / 6000;
    return .{ db(m[0] / amp), db(m[1] / m[0]), db(m[2] / m[0]) };
}
test "color probes" {
    for ([_]f64{ 60, 1000 }) |f| for ([_]Settings{ .{ .input = false, .output = false }, .{ .tubes = false }, .{}, .{ .drive_db = 9 }, .{ .drive_db = 9, .linear_iron = true } }, 0..) |c, j| {
        const m = try probe(c, f, 0.5);
        try T.expect(std.math.isFinite(m[0]));
        std.debug.print("{d:.0} {} {d:.4} {d:.2} {d:.2}\n", .{ f, j, m[0], m[1], m[2] });
    };
}
test "full clean response" {
    var c = clean;
    c.amount = .{ 0.6, 0.6, 0.75 };
    const m = try probe(c, 1000, 0.1);
    try near(response(c, 1000), m[0], 1e-4);
    std.debug.print("{d:.7} dB\n", .{m[0]});
}
test "extreme settings and bypass" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .amount = .{ 1, 1, 1 }, .drive_db = 24 });
        const b = try Plan.prepare(rate, .{ .amount = .{ 1, 1, 1 }, .eq = false });
        const flat = try Plan.prepare(rate, .{});
        var s = Lane{};
        var t = Lane{};
        var u = Lane{};
        for (0..8192) |j| {
            const x = @sin(2 * pi * 200 * real(j) / rate);
            try T.expect(std.math.isFinite(s.tick(&p, x)));
            try near(t.tick(&b, x), u.tick(&flat, x), 1e-10);
        }
    }
}
```
