# Proportional-Q EQ with a discrete amplifier and transformer in native Zig

**Engineering notebook and runnable DSP reference**

Zig 0.14.1 · Stereo f32 buffers · f64 states · 4× internal clock · 32 frames of fixed latency

The most useful way to understand this EQ is to separate two experiments. First, hold input level constant and change a gain detent. The width of the affected band changes. Then freeze the controls and raise input level. The linear response stays fixed while the amplifier and magnetic output stage change the waveform. The prototype lets you disable each nonlinear stage independently so you can hear and measure the difference.

This guide models the **five-frequency-per-band vintage control layout**. It is an original behavioral model. The Q law, shelf slopes, effective amplifier parameters, circuit order and magnetic parameters are design choices. The amplifier model describes selected circuit stages. Its parameters come from the design equations below. No physical unit was measured.

## How to use this document

| Goal | Sections |
|---|---|
| Map controls and choose a hardware revision | 1–2 |
| Derive proportional Q, reciprocal filters and exact digital bandwidth | 3–6 |
| Understand differential pairs, compensation, feedback and overload | 7–9 |
| Solve the loaded transformer with leakage inductance and saturation | 10–12 |
| Integrate the processor into a host graph | 13–14 |
| Reproduce the measurements and plan calibration | 15–17 |
| Compile the complete processor | Appendix |

## 1. Pin down the reference before writing coefficients

The [seven-position hardware specification](https://apiaudio.com/product/550a-discrete-3-band-eq/) lists seven centers per band, reciprocal filtering, a 12 dB maximum and selectable outer-band shapes. The [five-position control manual](https://help.uaudio.com/hc/en-us/articles/32524771071636-API-500-Series-EQ-Collection-Manual) and [second software manual](https://assets.wavescdn.com/pdf/plugins/api-550.pdf) document a panel with five positions per band. The [Wolff and Klett revision notes](https://www.technicalaudio.com/pdf/API_Automated_Processes/API_550_EQ/API_550_Equalizer_Versions.pdf) explain why a different circuit revision needs separate treatment when studying proportional Q.

| Band | Positions in Hz, numbered from zero | Mode |
|---|---|---|
| Low | 50, 100, 200, 300, 400 | Bell or low shelf |
| Mid | 400, 800, 1,500, 3,000, 5,000 | Bell |
| High | 5,000, 7,000, 10,000, 12,500, 15,000 | Bell or high shelf |

The gain selector accepts $0,\pm2,\pm4,\pm6,\pm9,\pm12$ dB. There are 15 band positions and 13 unique frequencies. At 400 Hz and 5 kHz two controls can land on exactly the same center. The separate FLTR option engages both a 50 Hz high-pass and a 15 kHz low-pass. The original control labels do not uniquely determine the transfer functions. We choose first-order filters for FLTR and the shelves.

Store a panel revision and explicit frequency in a saved preset. A raw selector index alone can silently retune sessions if the table changes. The example uses compact indexes after validation. Its default centers are 100 Hz, 1.5 kHz and 10 kHz. All bands default to bell, zero gain. FLTR is off. The amplifier and transformer are on.

## 2. Signal path and model boundaries

```mermaid
flowchart TD
    A["Stereo input"] --> B["4× FIR interpolation"]
    B --> C["Drive and voltage scaling"]
    C --> D["Optional 50 Hz and 15 kHz filters"]
    D --> E["Low, mid and high sections"]
    E --> F["Feedback amplifier"]
    F --> G["Loaded output transformer"]
    G --> H["Level compensation and trim"]
    H --> I["FIR decimation"]
```

The [passive program EQ](passive-program.md) solves interacting passive branch currents. Here the linear sections form a cascade. Their gains in dB add at each frequency. They interact through overlap and the level presented to a common nonlinear output path. They do not load one another electrically. There is no separate clipping inside each filter. That distinction matters when matching large boosts and cuts on real hardware.

A host sample $x$ maps to $4D x$ model volts with $D=10^{d/20}$ and drive $d$ in dB. A full-scale sine without drive has a peak of 4 V and RMS of 2.828 V, about +11.25 dBu in these chosen units. At the output the scale is $C_L10^{t/20}/(4D)$ with trim $t$ and transformer compensation $C_L$. This inverse drive keeps small-signal comparisons useful. It does not reverse compression. The model permits floating-point peaks above unity.

**First listening exercise.** Use a short drum loop. Start with both color switches off. At 1.5 kHz alternate +2, +6 and +12 dB while matching monitor loudness. Listen to the surrounding midrange. Next set a 100 Hz bell to +4 dB and raise drive with the amplifier and transformer enabled separately. Keep monitoring levels conservative. The diagnostic +18 dB tests later in the guide deliberately overload the model.

## 3. Define proportional Q precisely

A peak filter can have several valid bandwidth definitions. A fixed 3 dB drop from the peak fails for a 2 dB boost because the target would lie below the unity baseline. Use two frequencies $f_-,f_+$ where the response reaches **half the selected dB gain**. A +12 dB bell is measured at +6 dB. A −2 dB bell is measured at −1 dB. At zero gain the filter is identity and its measured bandwidth is undefined.

For a static analog prototype let

$$
A=10^{g/40},\quad G=A^2=10^{g/20},\quad
H(s)=\frac{s^2+(A\Omega_0/Q)s+\Omega_0^2}
{s^2+(\Omega_0/(AQ))s+\Omega_0^2}.
$$

At DC and infinite frequency $H=1$. At $s=j\Omega_0$ the real terms cancel and $H=A^2$. Since $A(-g)=1/A(g)$, choosing the same $Q$ for either sign gives $H_g(s)H_{-g}(s)=1$. Pole Q in this formulation is $AQ$ and zero Q is $Q/A$. Neither alone is the width parameter in the user-facing law.

Set $r=\Omega/\Omega_0$ and divide numerator and denominator by $jr$ after normalizing $\Omega_0$. The squared magnitude becomes

$$
|H|^2=\frac{(r-r^{-1})^2+(A/Q)^2}{(r-r^{-1})^2+(1/(AQ))^2}.
$$

At half gain in dB, $|H|=A$. For $g\ne0$ the equation reduces to $|r-1/r|=1/Q$. Define $u=\sqrt{1+1/(4Q^2)}+1/(2Q)$. Then

$$
r_+=u,\qquad r_-=1/u,\qquad
\Omega_+\Omega_-=\Omega_0^2,\qquad
Q=\frac{\Omega_0}{\Omega_+-\Omega_-}.
$$

The corresponding octave bandwidth is $B_{\rm oct}=2\log_2 u$. Inverting gives $Q=1/[2\sinh(B_{\rm oct}\ln2/2)]$. A one-octave half-gain width gives $Q=\sqrt2$. These identities apply in analog or prewarped frequency coordinates.

### 3.1 An explicit, replaceable control law

The prototype selects

$$
Q(g)=0.45+2.15\left(\frac{|g|}{12}\right)^2.
$$

It is broad for small corrections and increasingly selective at large moves. Positive and negative gain share the same function. The constants are hypotheses. A measured implementation can replace this function with five positive entries per band and frequency. No interpolator is needed for static detents.

The implementation's 1,500 Hz results at a 48 kHz host rate are below. These are calculated half-dB-gain edges of the linear bell at the internal 192 kHz clock.

| Absolute dB | Q | Lower edge Hz | Upper edge Hz | Width Hz |
|---:|---:|---:|---:|---:|
| 2 | 0.5097 | 629.90 | 3,569.23 | 2,939.33 |
| 4 | 0.6889 | 764.86 | 2,940.48 | 2,175.62 |
| 6 | 0.9875 | 921.94 | 2,440.00 | 1,518.06 |
| 9 | 1.6594 | 1,114.74 | 2,018.26 | 903.52 |
| 12 | 2.6000 | 1,239.10 | 1,815.78 | 576.68 |

The 12 dB move spans about one fifth the absolute bandwidth of the 2 dB move. This is static gain-dependent filtering. A dynamic EQ would require a detector and time-dependent control law.

### 3.2 What about constant area?

An approximate graphical area on a logarithmic frequency axis is $S=\int |20\log_{10}|H(f)||\,d\log_2 f$. Compute it with trapezoidal integration over a log-spaced sweep. It is useful for comparing curve families. The estimated output power of a stationary signal is instead $\int_0^{F_s/2}S_x(f)|H(f)|^2df$ for a one-sided power spectral density $S_x$. Equal plotted areas do not guarantee equal power or equal loudness. This prototype enforces narrowing and reciprocity, without imposing a constant-area constraint.

## 4. Digital implementation and the high-frequency trap

Use internal rate $F=4F_s$, $\omega_0=2\pi f_0/F$, $K=\tan(\omega_0/2)$ and the bilinear substitution $s=2F(1-z^{-1})/(1+z^{-1})$. Prewarp the center to $\Omega_0=2FK$. Following the peaking convention of the [W3C Audio EQ Cookbook](https://www.w3.org/TR/audio-eq-cookbook/), define $\alpha=\sin(\omega_0)/(2Q)$.

$$
\begin{aligned}
B_0&=1+\alpha A,&B_1&=-2\cos\omega_0,&B_2&=1-\alpha A,\\
D_0&=1+\alpha/A,&D_1&=-2\cos\omega_0,&D_2&=1-\alpha/A.
\end{aligned}
$$

Store $b_i=B_i/D_0$ and $a_i=D_i/D_0$ for $i=1,2$ plus $b_0=B_0/D_0$. For zero gain emit identity. The denominator is $1+a_1z^{-1}+a_2z^{-2}$. Use transposed direct form II,

$$
y=b_0x+u,\qquad u'=b_1x-a_1y+v,\qquad v'=b_2x-a_2y.
$$

Use old $v$ when updating $u$. With $A,Q>0$ and $0<\omega_0<\pi$ the analog denominator has left-half-plane poles. The bilinear map places them inside the unit circle. For coefficient regression test $1+a_1+a_2>0$, $1-a_1+a_2>0$ and $1-a_2>0$. Stability of each frozen setting alone does not prove stability under fast coefficient modulation.

### Exact digital edges

$$
f_-=\frac{F}{\pi}\arctan(K/u),\qquad
f_+=\frac{F}{\pi}\arctan(Ku).
$$

Near Nyquist $f_0/(f_+-f_-)$ differs from the prototype Q. Comparing measured curves at 15 kHz using the low-frequency approximation biases the fitted Q. If a target upper edge exceeds host Nyquist, only part of the curve can be verified at that host rate. Raising the internal rate helps preserve the shape but does not create extra audible bandwidth at the output.

To infer Q from measured edges, let $k_\pm=\tan(\pi f_\pm/F)$. Estimate $Q=\sqrt{k_-k_+}/(k_+-k_-)$ and $f_0=(F/\pi)\arctan\sqrt{k_-k_+}$. Compare the inferred center to the selector. If the discrepancy exceeds uncertainty, fit an asymmetric or higher-order response rather than forcing the center.

## 5. Shelves and the FLTR switch

Shelves have no second half-gain crossing. Give them a separate model. With $p=s/\Omega_0$, the reciprocal first-order pair is

$$
H_L=\frac{p+A}{p+1/A},\qquad H_H=\frac{Ap+1}{p/A+1}.
$$

The low shelf approaches $A^2$ at DC and one at infinity. The high shelf reverses those limits. At $p=j$ both magnitudes are $A$. Choose $(U,V)=(1,A)$ for low and $(A,1)$ for high. Substituting the bilinear map gives

$$
d=1/U+K/V,\quad b_0=(U+KV)/d,\quad b_1=(KV-U)/d,\quad a_1=(K/V-1/U)/d.
$$

FLTR uses $H_{\rm HP}=p/(1+p)$ at 50 Hz and $H_{\rm LP}=1/(1+p)$ at 15 kHz. Both have $a_1=(K-1)/(K+1)$. For high-pass $b_0=1/(1+K)$ and $b_1=-b_0$. For low-pass $b_0=b_1=K/(1+K)$. Each independent corner is −3.0103 dB. The combined response includes the other section's small attenuation. The fixed slopes are modeling choices.

## 6. Overlap, level and headroom

With the color stages disabled the five-section response is $H_{\rm EQ}=\prod_i H_i$. At each frequency, total gain in dB is the sum of section gains and phase is the sum of phases modulo $2\pi$. Two +12 dB bells centered on 400 Hz yield +24 dB, a factor of 15.849. A 0.1-peak signal there becomes 1.585 before color. With the 4 V scale that corresponds to about 6.34 V peak at zero drive. A 0.5-peak input requests 31.7 V and hits the modeled rails.

Two equal and opposite bells at a common frequency cancel in the ideal linear transfer. They do not guarantee a null if separated by clipping, rounded intermediate samples, mismatched coefficients or uninitialized histories. Keep these distinctions in mind before fusing gain stages in the graph compiler.

For a single detent change, the center's peak can move abruptly. Avoid interpolating a discrete selector through unrelated switch positions. Precompute a target plan, prime new state and crossfade time-aligned outputs. Use linear weights for highly correlated signals. An equal-power crossfade of identical signals rises about 3 dB in the middle.


## 7. Discrete op-amp modeling from a BJT differential pair

The amplifier block is a unity-feedback macromodel. It represents an input pair, a dominant compensation state, a finite large-signal charging current, bounded internal swing and output headroom. A discrete design may contain many transistors and feedback paths. The [software control reference](https://help.uaudio.com/hc/en-us/articles/32524771071636-API-500-Series-EQ-Collection-Manual) identifies discrete op-amps and transformers as relevant to the emulation. It does not establish the numerical constants below.

### 7.1 Differential current

For a matched pair in forward active operation with equal temperature and ideal tail current $I_T$, the exponential approximation gives $i_1/i_2=\exp(v_d/V_T)$ and $i_1+i_2=I_T$, where $V_T=k_BT/q_e$. At 300 K, $V_T\approx25.85$ mV. Subtracting the two currents yields

$$
i_\Delta=I_T\frac{\exp(v_d/V_T)-1}{\exp(v_d/V_T)+1}
=I_T\tanh\left(\frac{v_d}{2V_T}\right).
$$

See [BJT differential pair lecture notes](https://www.dvdtang.nl/images/lect10_9.pdf) for background. The small-signal transconductance of the difference current is $I_T/(2V_T)$. Equal emitter resistances $R_E$ introduce local feedback. The pair input becomes $v_d=2V_T\,\mathrm{atanh}(i_\Delta/I_T)+R_Ei_\Delta$. At the origin the effective voltage scale becomes $2V_T+R_EI_T$. This motivates the broader 0.1 V scale used in the program. A single tanh with this scale matches the origin slope, not the entire degenerated transfer.

The important choice is the input to the tanh. It receives the **feedback error**. Applying tanh directly to the audio samples would omit the loop's corrective action and the compensation state.

### 7.2 Compensation and bandwidth

Let $v$ be the internal output-referred voltage and $C_c$ an effective compensation capacitance. Let $I_{\max}$ be the available differential charging current and $R_c$ the effective leakage resistance. A reduced equation is

$$
C_c\dot v=I_{\max}\tanh[(x-\beta v)/V_d]-v/R_c.
$$

Define $S=I_{\max}/C_c$ and $\lambda=1/(R_cC_c)$. The prototype chooses $\beta=1$, $S=2\times10^6$ V/s, $\lambda=200$ s$^{-1}$, $V_d=0.1$ V. These numbers are selected for demonstrable behavior. For example, $C_c=100$ pF and $I_{\max}=200$ µA give the stated $S$. Many combinations have the same ratio. Do not infer actual compensation capacitance from an observed slew rate alone.

Linearizing near zero,

$$
A_{\rm OL}(s)=\frac{S/V_d}{s+\lambda},\qquad
H_{\rm CL}(s)=\frac{S/V_d}{s+\lambda+\beta S/V_d}.
$$

This gives 100,000 nominal DC open-loop gain, approximately 100 dB, and a continuous unity-feedback pole near 3.18 MHz. The simulation does **not** resolve that ultrasonic pole accurately at a 192 kHz internal sample rate. The implicit solver intentionally damps fast state changes. Compare the discrete response in the audio band before interpreting these continuous parameters.

For a sine of peak $V_p$ at frequency $f$, maximum slope is $2\pi fV_p$. The approximate full-power bandwidth is $S/(2\pi V_p)$. At 10 V peak it is 31.8 kHz. A 15 kHz, 10 V sine requires 0.942 V/µs. With the selected parameters output headroom often limits audio before slew does. This also explains why the low-drive amplifier-only result is nearly linear.

## 8. Solving stiff feedback inside one sample

An explicit Euler update has a small-signal multiplier $1-\Delta t(\lambda+S/V_d)$. At 192 kHz this is roughly −103.2. A simulation driven that way would be unstable near its operating point. Adding a unit delay in the feedback path changes the system. Instead use the new value in the feedback error.

$$
v_n=\frac{v_{n-1}+\Delta t S\tanh[(x_n-v_n)/V_d]}{1+\Delta t\lambda}.
$$

Let $d=1+\Delta t\lambda$, $e=(x_n-v_n)/V_d$, $k=\Delta t S/(dV_d)$ and $r=(x_n-v_{n-1}/d)/V_d$. Rearranging gives the scalar root

$$
F(e)=e+k\tanh(e)-r=0,\qquad
F'(e)=1+k(1-\tanh^2 e)\ge1.
$$

The solution is unique and odd in $r$. Solve for $a=|r|$ then restore the sign. On the positive half-line $\tanh e\le\min(e,1)$, so $e_0=\max(a-k,a/(1+k))$ is a lower bound. The function is increasing and concave there. Tangent intersections from this lower bound progress toward the solution in exact arithmetic.

$$
e_{j+1}=e_j-\frac{e_j+k\tanh e_j-a}{1+k(1-\tanh^2 e_j)}.
$$

Exit below $10^{-12}$ absolute residual or after twelve steps. Reconstruct $v_n$ from the implicit right-hand side. The code tests 4,001 residual inputs at each of four clocks. A bounded loop bounds work. It is not a proof that all extreme inputs achieve the target tolerance.

The discrete small-signal transfer before clamping is

$$
H(z)=\frac{\Delta t S/V_d}{1+\Delta t(\lambda+S/V_d)-z^{-1}}.
$$

Its state multiplier lies strictly between zero and one. For validation, compare a tiny impulse with this recurrence before adding the output limiter or transformer.

## 9. Overload, output stage and accuracy limits

Clamp the integrated state to ±13 V to bound accumulated overload. Use an independent output map

$$
y(v)=\begin{cases}
v,&|v|\le10,\\
\mathrm{sgn}(v)[10+3\tanh((|v|-10)/3)],&|v|>10.
\end{cases}
$$

The value and first derivative match at 10 V. The actual output limit is $10+3\tanh(1)\approx12.285$ V because the stored voltage is clamped first. The soft map is outside the feedback equation. The simplified loop does not correct this final compression. The op-amp does not sense downstream magnetizing current. An actual load-dependent output stage requires coupled equations.

For a higher-fidelity extension, let a complementary output stage have a commanded voltage $v_b$, a finite resistance $R_o$ and available current $I_{\lim}$. A smooth current law is $i_o=I_{\lim}\tanh[(v_b-v_p)/(R_oI_{\lim})]$. Include $i_o$ in the primary circuit and sense $v_p$ in the feedback error. A Newton solver then needs the partial derivative $\partial i_o/\partial v_p=-(1-\tanh^2 u)/R_o$ with $u=(v_b-v_p)/(R_oI_{\lim})$. Use a consistent definition of winding versus driver resistance to avoid counting the same drop twice.

For a transistor-level reference, stamp individual junction currents $I_S[\exp(V_{BE}/V_T)-1]$, finite current gain, Early effect, junction charges and bypass networks into a modified nodal system. Solve DC bias first. For transient analysis form $F(v_n)=i(v_n)+[q(v_n)-q(v_{n-1})]/\Delta t-b_n$ and solve $J\Delta v=-F$ with $J=\partial i/\partial v+\partial q/\partial v\,/\,\Delta t$. Limit junction-voltage steps, use damping where residuals grow, and commit charges after convergence. Without verified topology, matching the macromodel against measured load sweeps is a better first investment.

## 10. Transformer saturation from winding voltage

Let $N$ denote primary turns, $A_e$ effective core area, $\Phi$ flux and $z=N\Phi$ flux linkage. The primary induced voltage is $v=\dot z$. For a sinusoidal voltage

$$
z_{\rm pk}=\frac{V_{\rm pk}}{2\pi f},\qquad
B_{\rm pk}=\frac{V_{\rm rms}}{4.443fNA_e}.
$$

The same voltage at 60 Hz produces approximately 16.7 times the ideal flux excursion at 1 kHz. This is the basis of the frequency-dependent distortion experiment. The relevant voltage is the induced winding voltage after the series drops. See the [AES brief on transformer flux](https://aes.org/publications/elibrary/elibrary-page/?id=18166).

With turns ratio $n=N_p/N_s$ an ideal secondary load $R_s$ reflects to $R_L=n^2R_s$. The simulation uses primary-referred values with effective unity ratio. Its output is the voltage at the magnetizing and load branches.

| Quantity | Model value | Purpose |
|---|---:|---|
| Series resistance $R$ | 40 Ω | Effective winding and drive loss |
| Leakage inductance $L_\sigma$ | 0.4 mH | Finite high-frequency series impedance |
| Reflected load $R_L$ | 600 Ω | Resistive termination |
| Small-signal inductance $L_m$ | 4 H | Low-frequency magnetizing current |
| Flux knee $z_k$ | 0.009 V·s | Nonlinear excursion scale |

### 10.1 Magnetization and energy

Choose the odd constitutive relation

$$
i_m(z)=\frac{z}{L_m}[1+(z/z_k)^4],\quad
\frac{di_m}{dz}=\frac{1+5(z/z_k)^4}{L_m}.
$$

The differential inductance $dz/di_m$ falls from 4 H at zero to 0.667 H at the knee. The normalized knee has an ideal 60 Hz voltage of $2\pi60(0.009)=3.39$ V peak. At 1 kHz it is 56.55 V peak. Source impedance and waveform shape change how much input actually reaches that excursion.

The stored magnetic energy is

$$
W_m(z)=\int_0^z i_m(u)\,du=
\frac{z^2}{2L_m}+\frac{z^6}{6L_m z_k^4}.
$$

This curve is single-valued. Its state retains flux between samples, but it does not model remanence, minor loops or hysteresis losses. The polynomial grows quickly. Large overload settings are stress tests, not calibrated saturation presets.

## 11. Solve the loaded primary including leakage

Let $x$ be the amplifier output, $i$ the series current and $v$ the load voltage. Kirchhoff's equations are

$$
x=Ri+L_\sigma\dot i+v,\qquad
i=v/R_L+i_m(z),\qquad \dot z=v.
$$

Multiplying by $i$ gives a useful continuous energy balance,

$$
xi=Ri^2+v^2/R_L+\frac{d}{dt}\left(\tfrac12L_\sigma i^2+W_m(z)\right).
$$

The loss terms are nonnegative. Backward Euler adds numerical damping. The test checks the discrete winding voltage residual, not exact continuous energy conservation.

### 11.1 Eliminate the current

With $\Delta t=1/F$, define $a=L_\sigma/\Delta t$, $b=R+a$, $c=1+b/R_L$ and $r=x_n+a i_{n-1}$. The updated load voltage is $(z-z_{n-1})/\Delta t$. Substitution gives

$$
F(z)=c(z-z_{n-1})+\Delta t[b\,i_m(z)-r],\qquad
F'(z)=c+\frac{\Delta t b}{L_m}[1+5(z/z_k)^4].
$$

The derivative is positive, so there is one solution. Initialize with the exact linearized root

$$
z_0=\frac{z_{n-1}+\Delta t\,r/c}{1+\Delta t b/(cL_m)}.
$$

Perform seven Newton updates $z\leftarrow z-F(z)/F'(z)$. Compute voltage from the flux difference and **then** set $i_n=v_n/R_L+i_m(z_n)$. Updating current during trial steps would change the right-hand side of the same sample. The solver retains only two doubles per channel.

### 11.2 Small-signal reference

When $|z|\ll z_k$, the shunt impedance is $Z_p=sL_mR_L/(sL_m+R_L)$ and

$$
H_T(s)=\frac{Z_p}{R+sL_\sigma+Z_p}
=\frac{sL_mR_L}{s^2 L_\sigma L_m+s(RL_m+L_\sigma R_L+L_mR_L)+RR_L}.
$$

Ignoring well-separated secondary terms, $f_L\approx(R\parallel R_L)/(2\pi L_m)=1.49$ Hz and $f_H\approx(R+R_L)/(2\pi L_\sigma)=254.65$ kHz. The upper corner exceeds the internal Nyquist at 48 kHz host rate. Use the discrete model to evaluate it in-band. The nominal midband voltage divider is $600/640=0.9375$, so the output compensator uses $C_L=640/600$. With the transformer disabled set $C_L=1$.

## 12. How to extend the magnetics responsibly

Start by measuring a low-drive sweep under two known loads. Estimate winding resistance and leakage from the load-dependent response. Follow with a low-frequency staircase of increasing sine amplitude. Fit the magnetizing curve before adding history-dependent parameters. With only terminal voltage and no current measurement multiple parameter combinations may agree.

For hysteresis work, estimate $z(t)=\int[x-Ri-L_\sigma\dot i]dt$ after offset removal. Subtract load current $v/R_L$ to recover the magnetizing branch. Plot magnetizing current against flux linkage. A repeatable loop after correcting channel phase and sensor offset is evidence that the static curve is insufficient. Fit major and minor loops separately. The dissipated energy per cycle is $\oint i_m\,dz$ with passive orientation. A negative result warrants checking sign convention and measurement alignment before fitting.

With added hysteresis states, make each Newton trial a pure evaluation from the previous committed state. Otherwise a higher iteration count creates more artificial history within the same sample. Measure sensitivity to sample rate and iteration caps.


## 13. Oversampling and real-time cost

The processor shares the 4× resampling strategy of the [passive program EQ](passive-program.md). A third harmonic of 10 kHz folds to 18 kHz at 48 kHz. Generating it at 192 kHz gives the decimator a chance to remove the 30 kHz component. Harmonics above the internal Nyquist can still fold inside the simulation, and finite FIR rejection leaves residual images.

Insert three zeros after each sample and multiply the retained sample by four. Both FIRs have 129 taps. For $m=i-64$, form

$$
h_m=\left[0.42+0.5\cos(\pi m/64)+0.08\cos(\pi m/32)\right]
\frac{\sin(\pi m/4)}{\pi m}.
$$

Use $h_0=0.25$ at the removable singularity, then normalize by the sum of all taps. Each symmetric filter delays 64 internal frames. The decimator reads phase zero. Fixed latency is $(64+64)/4=32$ host frames or 0.667 ms at 48 kHz. Report 32 to the graph compiler even with both color stages off. Do not report the analog response's frequency-dependent phase as additional fixed transport delay.

The prototype prioritizes inspection over speed. Per channel per host frame it computes five FIR dot products or 645 tap products, twenty biquad steps, at most 48 amplifier Newton iterations and 28 magnetic iterations when fully engaged. Each amplifier iteration includes a tanh. The direct FIR alone requires 61.92 million tap products per second for stereo at 48 kHz. These are operation counts. They do not establish real-time performance.

### Optimize without altering the transfer

1. Split interpolation by phase. $u[4n+r]=4\sum_j h[4j+r]x[n-j]$ eliminates multiplication by inserted zeros. Fold symmetric decimation taps. Avoid per-tap modulo through contiguous mirrored histories.
2. Specialize the five-section cascade at plan construction. Skip true identity sections only with compatible state transitions. Independent stereo channels are suitable SIMD lanes. Consecutive recursive samples are dependent.
3. The amplifier solves a monotone scalar function at fixed $k$ per rate. Tabulate $t(r)=\tanh(e(r))$ over $r\ge0$, exploit odd symmetry and concentrate knots near the knee. Its derivative is $(1-t^2)/(1+k(1-t^2))$. Check interpolation residuals against the reference, especially around $r\approx k$.
4. The transformer residual can be rearranged as $\alpha z+\eta z^5=\rho$ with $\alpha=c+\Delta t b/L_m$, $\eta=\Delta t b/(L_m z_k^4)$ and $\rho=c z_{n-1}+\Delta t r$. Hoist constants. An early-exit threshold should be specified in winding volts by dividing the residual by $\Delta t$.
5. Measure a dense mix at 32, 64 and 128 frames with automation and live input. Record the worst callback, high percentiles and driver overruns. A scalar test binary is not a performance qualification.

## 14. Host data model and integration

| Layer | Data | Ownership |
|---|---|---|
| Session | Panel revision, chosen Hz, signed dB detents, shapes, FLTR and color settings | Editable document |
| Settings | Three validated index candidates, detents and continuous trims | Control thread |
| Plan | Five coefficient records, FIR taps, internal time step, scale and flags | Prepared once, read-only while active |
| Stereo | Independent left and right channels | Exclusive to one active processor instance |
| Channel | Two FIR rings, five section memories, one amplifier voltage, flux and current | Persistent across calls |
| Host buffers | Equal-length disjoint planar f32 slices | Borrowed for the current block |

The x86-64 build reported 1,264 bytes per Plan and 4,368 bytes per Stereo. For 128 independent inserts with distinct plans that is 720,896 bytes before allocator padding and edit transitions. The FIR taps are identical and can be shared in a production layout. The reference allocates no heap memory on the audio path.

**Example drum insert.** Use `const plan = try Plan.prepare(48000, .{ .index = .{ 1, 1, 0 }, .gain = .{ 4, -2, 2 }, .high_shelf = true });`. This selects a 100 Hz boost, an 800 Hz dip and a 5 kHz high shelf. Initialize `var state = Stereo{};` once. Call `state.process(&plan, left, right)` for every block. A false result indicates two different slice lengths. The processor leaves both buffers untouched in that case. Ensure exclusive ownership before modifying host planes in place. Never alias left and right.

**Plan changes and bypass.** New coefficients do not automatically remap old filter histories. Build a fresh plan off-thread, prime a second state from retained audio, switch with a short time-aligned crossfade and retire the old instance after all writers finish. With a small-signal magnetic decay constant of roughly $L_m/(R\parallel R_L)=0.107$ s, a 10 ms fade does not reproduce the existing low-frequency state. Prefer preserving compatible histories for trim-only edits. Keep a 32-frame dry delay for hard bypass. Flat EQ with color enabled differs from dry bypass. Switching a stage off freezes its state in this code. Never resume stale histories without a policy for re-priming or resetting them.

**Input contract.** The supported host range is 44.1–192 kHz, with drive and trim individually within ±24 dB. The program validates controls but expects finite audio at plausible host levels. Contain nonfinite plugin output before this processor. Add per-instance diagnostics and a recovery policy before live use. No limiter, device driver, editor or CLAP wrapper is included.

## 15. Measurements generated by the embedded code

### 15.1 Linear path

The center and edge test evaluates 15 selector positions, five nonzero gain magnitudes and four internal rates. It compares actual transfer-function magnitudes with target centers, calculated half-gain edges and reciprocal cuts. The end-to-end test additionally renders time-domain tones through both FIRs with color disabled.

| Test | Theoretical dB | Measured dB |
|---|---:|---:|
| Mid bell, 1,500 Hz | 9.00000 | 8.99969 |
| Low and mid bells both at 400 Hz | 24.00000 | 23.99995 |

This second check is important because a correct coefficient generator does not prove that the renderer selects the right band, applies every stage or uses the correct resampling gain.

### 15.2 Separate amplifier and transformer tests

Settings are flat with FLTR off. Host rate is 48 kHz. Sine amplitude is 0.5 peak. For each trial the program starts from zero state, discards 48,000 frames and analyzes the next 12,000. At 60 Hz this contains 15 cycles. At 1 kHz it contains 250. Mode bits in the log are 1 for amplifier and 2 for transformer.

| Frequency | Drive | Path | Fundamental gain dB | H3 dBc |
|---:|---:|---|---:|---:|
| 60 Hz | 0 | Amplifier | −0.0001 | Below −150 |
| 60 Hz | 0 | Transformer | −0.0040 | −62.81 |
| 60 Hz | 0 | Both | −0.0041 | −62.81 |
| 60 Hz | +18 | Amplifier | −1.1808 | −20.51 |
| 60 Hz | +18 | Transformer | −3.5973 | −8.90 |
| 60 Hz | +18 | Both | −3.9435 | −11.74 |
| 1 kHz | 0 | Both | −0.0020 | Below −150 |
| 1 kHz | +18 | Amplifier | −1.1810 | −20.51 |
| 1 kHz | +18 | Transformer | −0.0018 | −112.76 |
| 1 kHz | +18 | Both | −1.1826 | −20.52 |

**Interpretation.** At 60 Hz and +18 dB drive the transformer alone produces more relative third harmonic than both stages together. The preceding amplifier limits the drive reaching the core and changes its waveform. At 1 kHz the amplifier dominates. The strong low-frequency effect is a property of the deliberately low illustrative knee. It is not a claim about hardware THD. Values below −150 dBc can be strongly affected by numerical precision and spectral leakage.

For the harmonic estimator use

$$
A_k=\frac2N\left|\sum_{n=0}^{N-1} y[n]\exp(-j2\pi kfn/F_s)\right|,\quad
G_{\rm dB}=20\log_{10}(A_1/0.5),\quad H_3=20\log_{10}(A_3/A_1).
$$

H3 is a single relative harmonic. To obtain THD sum the squares of separate valid harmonics before taking the square root and dividing by $A_1$. Use a separate alias measurement with a higher-rate reference. The ideal balanced nonlinearities are odd and should suppress even harmonics at steady state. Real offsets and asymmetric current limits may change this substantially.

## 16. Calibration and listening plan

**Fit the linear network first.** At low input level record loopback, inserted flat and each isolated control. The 15 selector positions and ten signed nonzero steps require 150 individual bell traces before repeats. The two outer bands add 100 shelf traces. Capture FLTR individually and measure joint settings at 400 Hz and 5 kHz. Divide complex responses by the flat path where the SNR is adequate. Unwrap phase after removing fixed transport delay.

Fit half-dB-gain crossings by interpolation on log frequency. If positive and negative magnitudes differ systematically, measure the residual $E(f)=20\log_{10}|H_{+g}(f)H_{-g}(f)|$ after flat-path normalization. A stable reciprocal model gives zero. Keep a table per revision if the mismatch persists. Fit the center and Q jointly with weighted dB and phase error. Preserve held-out detents to prevent overfitting.

**Fit color separately.** Record input-level sweeps at 40, 60, 100, 1,000, 5,000 and 10,000 Hz with known termination. Use a second load to separate winding and driver contributions. Compare fundamental gain, complex harmonics and intermodulation products. A 60 Hz plus 7 kHz test exposes low-frequency modulation of the treble. Inspect 7 kHz ± 60 Hz and ±120 Hz. Verify operation at the converter before attributing distortion to the device. The color switches are software diagnostics. A hardware unit without stage taps cannot uniquely identify every internal stage.

**Evaluate musically.** For a kick try 100 Hz +2, 400 Hz −2 and 5 kHz +2 in bell mode. On a bass part compare a 50 Hz low shelf against a 100 Hz bell at matched loudness. On a drum bus compare a 10 kHz high shelf to a 10 kHz peak, then engage FLTR to hear its separate high-end loss. Keep the input drive fixed when evaluating filter shapes. For color tests freeze EQ and loudness-match output. These are listening experiments, not measured hardware presets.

## 17. Extract, build and verify

Save this Markdown file and run the following from its directory with Zig 0.14.1. There is one Zig fence. The code is self-contained and uses the Zig standard library.

```sh
awk '/^```zig$/{emit=1;next} /^```$/{emit=0} emit' proportional-q.md > proportional_q.zig
zig version
zig fmt --check proportional_q.zig
zig test proportional_q.zig
zig test proportional_q.zig -O ReleaseSafe
```

All eleven tests passed in both modes on the x86-64 Linux test host. The suite covers bell widths and reciprocity, shelf endpoints, independent passband corners, amplifier root residuals, transformer voltage balance and decay, invalid controls, stereo isolation, partition invariance, impulse latency, stage diagnostics, rendered gains and a four-rate overload stress case. Some tests print diagnostics in addition to checking invariants. These results establish behavior of the software, without validating a specific physical unit or certifying callback deadlines.

## Appendix · Complete Zig processor and test suite

```zig
const std = @import("std");
const T = std.testing;
const pi = std.math.pi;
const over = 4;
const taps = 129;
pub const latency = (taps - 1) / over;
const freqs = [3][5]f64{ .{ 50, 100, 200, 300, 400 }, .{ 400, 800, 1500, 3000, 5000 }, .{ 5000, 7000, 10000, 12500, 15000 } };
const gains = [_]u8{ 0, 2, 4, 6, 9, 12 };
pub const Settings = struct {
    index: [3]u8 = .{ 1, 2, 2 },
    gain: [3]i8 = .{ 0, 0, 0 },
    low_shelf: bool = false,
    high_shelf: bool = false,
    filter: bool = false,
    amp: bool = true,
    iron: bool = true,
    drive_db: f64 = 0,
    trim_db: f64 = 0,
};
fn db(x: f64) f64 {
    return 20 * @log10(x);
}
fn lin(x: f64) f64 {
    return std.math.pow(f64, 10, x / 20);
}
fn qFor(g: f64) f64 {
    const t = @abs(g) / 12;
    return 0.45 + 2.15 * t * t;
}
const Shape = enum { bell, low, high, hp, lp };
const Coef = struct {
    b0: f64 = 1,
    b1: f64 = 0,
    b2: f64 = 0,
    a1: f64 = 0,
    a2: f64 = 0,
    fn make(fs: f64, f: f64, g: f64, shape: Shape) Coef {
        const w = 2 * pi * f / fs;
        const k = @tan(w / 2);
        if (shape == .hp or shape == .lp) {
            const b = (if (shape == .hp) @as(f64, 1) else k) / (1 + k);
            return .{ .b0 = b, .b1 = if (shape == .hp) -b else b, .a1 = (k - 1) / (1 + k) };
        }
        if (g == 0) return .{};
        const a = lin(g / 2);
        if (shape != .bell) {
            const lo = shape == .low;
            const u = if (lo) @as(f64, 1) else a;
            const v = if (lo) a else @as(f64, 1);
            const d = 1 / u + k / v;
            return .{ .b0 = (u + k * v) / d, .b1 = (k * v - u) / d, .a1 = (k / v - 1 / u) / d };
        }
        const alpha = @sin(w) / (2 * qFor(g));
        const d = 1 + alpha / a;
        const m = -2 * @cos(w) / d;
        return .{ .b0 = (1 + alpha * a) / d, .b1 = m, .b2 = (1 - alpha * a) / d, .a1 = m, .a2 = (1 - alpha / a) / d };
    }
    fn mag(c: Coef, w: f64) f64 {
        const x = @cos(w);
        const y = @sin(w);
        const nr = (c.b0 + c.b2) * x + c.b1;
        const ni = (c.b0 - c.b2) * y;
        const dr = (1 + c.a2) * x + c.a1;
        const di = (1 - c.a2) * y;
        return @sqrt((nr * nr + ni * ni) / (dr * dr + di * di));
    }
};
const State = struct {
    u: f64 = 0,
    v: f64 = 0,
    fn tick(s: *State, c: Coef, x: f64) f64 {
        const y = c.b0 * x + s.u;
        s.u = c.b1 * x - c.a1 * y + s.v;
        s.v = c.b2 * x - c.a2 * y;
        return y;
    }
};
// Solve e + k*tanh(e) = r using odd symmetry.
fn errorRoot(r: f64, k: f64) f64 {
    const a = @abs(r);
    var e = @max(a - k, a / (1 + k));
    for (0..12) |_| {
        const t = std.math.tanh(e);
        const residual = e + k * t - a;
        if (@abs(residual) < 1e-12) break;
        e += (-residual) / (1 + k * (1 - t * t));
    }
    return if (r < 0) -e else e;
}
const scale = 4.0;
const vd = 0.1;
const slew = 2000000.0;
const pole = 200.0;
const Amp = struct {
    v: f64 = 0,
    fn tick(s: *Amp, x: f64, dt: f64) f64 {
        const d = 1 + dt * pole;
        const k = dt * slew / (vd * d);
        const r = (x - s.v / d) / vd;
        const e = errorRoot(r, k);
        const raw = (s.v + dt * slew * std.math.tanh(e)) / d;
        s.v = std.math.clamp(raw, -13.0, 13.0);
        const m = @abs(s.v);
        if (m <= 10) return s.v;
        const out = 10 + 3 * std.math.tanh((m - 10) / 3);
        return if (s.v < 0) -out else out;
    }
};
const resistance = 40.0;
const leakage = 0.0004;
const load = 600.0;
const lm = 4.0;
const knee = 0.009;
fn magnet(z: f64) f64 {
    const q = z / knee;
    return z * (1 + q * q * q * q) / lm;
}
const Iron = struct {
    flux: f64 = 0,
    current: f64 = 0,
    fn tick(s: *Iron, x: f64, dt: f64) f64 {
        const a = leakage / dt;
        const b = resistance + a;
        const c = 1 + b / load;
        const rhs = x + a * s.current;
        var z = (s.flux + dt * rhs / c) / (1 + dt * b / (c * lm));
        for (0..7) |_| {
            const q = z / knee;
            const f = c * (z - s.flux) + dt * (b * magnet(z) - rhs);
            const df = c + dt * b * (1 + 5 * q * q * q * q) / lm;
            z -= f / df;
        }
        const y = (z - s.flux) / dt;
        s.flux = z;
        s.current = y / load + magnet(z);
        return y;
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
    bands: [5]Coef,
    h: [taps]f64,
    dt: f64,
    drive: f64,
    trim: f64,
    amp: bool,
    iron: bool,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!(rate >= 44100 and rate <= 192000)) return error.Rate;
        if (!(@abs(c.drive_db) <= 24 and @abs(c.trim_db) <= 24)) return error.Range;
        var bands = [_]Coef{.{}} ** 5;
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
        if (c.filter) {
            bands[0] = Coef.make(fs, 50, 0, .hp);
            bands[1] = Coef.make(fs, 15000, 0, .lp);
        }
        for (c.index, c.gain, 0..) |idx, g, j| {
            if (idx >= 5 or std.mem.indexOfScalar(u8, &gains, @abs(g)) == null) return error.Range;
            const shape: Shape = if (j == 0 and c.low_shelf) .low else if (j == 2 and c.high_shelf) .high else .bell;
            bands[j + 2] = Coef.make(fs, freqs[j][idx], @floatFromInt(g), shape);
        }
        const comp: f64 = if (c.iron) 1.0 + resistance / load else 1.0;
        return .{ .bands = bands, .h = h, .dt = 1 / fs, .drive = scale * drive, .trim = comp * lin(c.trim_db) / (scale * drive), .amp = c.amp, .iron = c.iron };
    }
};
pub const Channel = struct {
    up: Fir = .{},
    down: Fir = .{},
    amp: Amp = .{},
    iron: Iron = .{},
    states: [5]State = @splat(.{}),
    fn core(s: *Channel, p: *const Plan, x: f64) f64 {
        var y = x * p.drive;
        for (&s.states, p.bands) |*state, c| y = state.tick(c, y);
        if (p.amp) y = s.amp.tick(y, p.dt);
        if (p.iron) y = s.iron.tick(y, p.dt);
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
fn edges(fs: f64, f: f64, g: f64) [2]f64 {
    const t = @tan(pi * f / fs);
    const a = 0.5 / qFor(g);
    const u = @sqrt(1 + a * a) + a;
    return .{ fs / pi * std.math.atan(t / u), fs / pi * std.math.atan(t * u) };
}
test "centers, reciprocal bells and bandwidth" {
    for ([_]f64{ 176400, 192000, 384000, 768000 }) |fs| {
        for (freqs) |row| for (row) |f| {
            var prev = fs;
            for (gains[1..]) |step| {
                const g: f64 = @floatFromInt(step);
                const c = Coef.make(fs, f, g, .bell);
                const inv = Coef.make(fs, f, -g, .bell);
                try T.expectApproxEqAbs(g, db(c.mag(2 * pi * f / fs)), 1e-6);
                const pair = edges(fs, f, g);
                try T.expect(pair[1] - pair[0] < prev);
                prev = pair[1] - pair[0];
                for (pair) |v| {
                    const w = 2 * pi * v / fs;
                    try T.expectApproxEqAbs(g / 2, db(c.mag(w)), 1e-6);
                    try T.expectApproxEqAbs(@as(f64, 1), c.mag(w) * inv.mag(w), 1e-7);
                }
                if (fs == 192000 and f == 1500) std.debug.print("{d} Q {d:.4} edges {d:.2} {d:.2}\n", .{ step, qFor(g), pair[0], pair[1] });
            }
        };
    }
}
test "shelf endpoints and corner" {
    for ([_]Shape{ .low, .high }) |shape| {
        const c = Coef.make(192000, 5000, 9, shape);
        try T.expectApproxEqAbs(@as(f64, 4.5), db(c.mag(2 * pi * 5000 / 192000.0)), 1e-9);
        try T.expectApproxEqAbs(@as(f64, 9), db(c.mag(if (shape == .low) 0 else pi)), 1e-9);
        try T.expectApproxEqAbs(@as(f64, 0), db(c.mag(if (shape == .low) pi else 0)), 1e-9);
    }
}
test "independent filter corners" {
    const p = try Plan.prepare(48000, .{ .filter = true });
    for ([_]f64{ 50, 15000 }, 0..) |f, j| try T.expectApproxEqAbs(@as(f64, 0.5), std.math.pow(f64, p.bands[j].mag(2 * pi * f / 192000), 2), 1e-9);
}
test "amp root bounds" {
    for ([_]f64{ 176400, 192000, 384000, 768000 }) |fs| {
        const k = slew / (vd * (fs + pole));
        for (0..4001) |i| {
            const r = (@as(f64, @floatFromInt(i)) - 2000) / 10;
            const e = errorRoot(r, k);
            try T.expect(@abs(e + k * std.math.tanh(e) - r) < 1e-8);
        }
    }
    var s = Amp{};
    _ = s.tick(100, 1.0 / 192000.0);
    try T.expect(s.v <= slew / 192000.0);
}
test "magnetic KVL, decay and odd symmetry" {
    var s = Iron{};
    var b = Iron{};
    const dt = 1.0 / 192000.0;
    var y: f64 = 0;
    for (0..192000) |i| {
        const x: f64 = if (i < 48000) 9 else 0;
        const old = s.current;
        y = s.tick(x, dt);
        try T.expect(y == -b.tick(-x, dt));
        try T.expect(@abs(x - y - resistance * s.current - leakage * (s.current - old) / dt) < 1e-8);
    }
    try T.expect(@abs(y) < 0.001);
}
test "controls reject invalid detents and rate" {
    try T.expectError(error.Range, Plan.prepare(48000, .{ .gain = .{ 8, 0, 0 } }));
    try T.expectError(error.Range, Plan.prepare(48000, .{ .gain = .{ -128, 0, 0 } }));
    try T.expectError(error.Range, Plan.prepare(48000, .{ .index = .{ 5, 0, 0 } }));
    try T.expectError(error.Rate, Plan.prepare(std.math.nan(f64), .{}));
}
test "stereo isolation and partition invariance" {
    const p = try Plan.prepare(48000, .{ .gain = .{ 6, -4, 9 } });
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
test "color ablation" {
    for ([_]f64{ 60, 1000 }) |f| {
        for ([_]f64{ 0, 18 }) |drive| {
            for (0..4) |mode| {
                const p = try Plan.prepare(48000, .{ .drive_db = drive, .amp = mode & 1 != 0, .iron = mode & 2 != 0 });
                var s = Channel{};
                var re = [_]f64{0} ** 2;
                var im = re;
                for (0..60000) |i| {
                    const w = 2 * pi * f * @as(f64, @floatFromInt(i)) / 48000;
                    const y = s.tick(&p, 0.5 * @sin(w));
                    try T.expect(std.math.isFinite(y));
                    if (i >= 48000) for ([_]f64{ 1, 3 }, 0..) |k, j| {
                        re[j] += y * @sin(k * w);
                        im[j] += y * @cos(k * w);
                    };
                }
                const a = @sqrt(re[0] * re[0] + im[0] * im[0]);
                const b = @sqrt(re[1] * re[1] + im[1] * im[1]);
                try T.expect(a > 0);
                std.debug.print("{d:.0} {d:.0} {} gain {d:.4} H3 {d:.2}\n", .{ f, drive, mode, db(a / 3000), db(b / a) });
            }
        }
    }
}
test "end to end linear mid detent and stacked centers" {
    for ([_]Settings{
        .{ .gain = .{ 0, 9, 0 }, .amp = false, .iron = false },
        .{ .gain = .{ 12, 12, 0 }, .index = .{ 4, 0, 0 }, .amp = false, .iron = false },
    }, [_]f64{ 1500, 400 }, [_]f64{ 9, 24 }) |c, f, target| {
        const p = try Plan.prepare(48000, c);
        var s = Channel{};
        var energy: f64 = 0;
        for (0..9600) |i| {
            const y = s.tick(&p, 0.01 * @sin(2 * pi * f * @as(f64, @floatFromInt(i)) / 48000));
            if (i >= 4800) energy += y * y;
        }
        const measured = db(@sqrt(energy / 2400) / 0.01);
        std.debug.print("target {d:.1} measured {d:.5}\n", .{ target, measured });
        try T.expectApproxEqAbs(target, measured, 0.01);
    }
}
test "stress all rates with maximum boost" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .gain = .{ 12, 12, 12 }, .drive_db = 24, .index = .{ 4, 0, 0 }, .high_shelf = true });
        var s = Channel{};
        for (0..8192) |i| {
            const x = @sin(2 * pi * 400 * @as(f64, @floatFromInt(i)) / rate);
            const y = s.tick(&p, x);
            try T.expect(std.math.isFinite(y) and @abs(y) < 2);
        }
    }
}
```
