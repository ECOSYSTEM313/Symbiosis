# Passive program EQ with simultaneous bass lift and cut in native Zig

**Circuit analysis, DSP implementation and measurement notebook**

Target toolchain · Zig 0.14.1 · Stereo f32 host buffers · f64 simulation · Fixed 4× internal rate

The most revealing test of this equalizer is to send the same low-frequency signal through three settings. Turn up boost alone, turn up attenuation alone, then engage both. In the prototype the combined setting raises 60 Hz by 2.58 dB and lowers 240 Hz by 1.12 dB. At 60 Hz the isolated controls would predict 2.38 dB if their dB values simply added. That difference is the effect of loading in the network we will build.

This is an **original reduced-order passive program equalizer**. The numerical results describe the embedded program. There are no measurements of a physical unit in this guide. The network, pot laws, tube constants and magnetic knees are engineering choices. Use the model to learn, audition and establish a repeatable baseline before fitting a particular hardware revision.

## Road map

| Sections | What you can build or verify |
|---|---|
| 1–2 | Controls, signal path and circuit assumptions |
| 3–5 | Loaded passive network, RLC synthesis, discrete-time solve |
| 6–7 | Triode operating points, push-pull symmetry and overload |
| 8–9 | Magnetic flux, nonlinear magnetizing current and a path to hysteresis |
| 10–11 | Oversampling, latency, DAW integration and CPU cost |
| 12–14 | Measured results, hardware calibration plan and reproduction |
| Appendix | Complete single-file Zig processor and tests |

## 1. Hardware evidence and modeling boundaries

The [circuit manual and schematic](https://vintagewindings.com/gen%20pop/8299543VW8335/ProAudio1/Pultec%20EQP-1A%20Equalizer%20Manual%203.pdf) show transformer coupling, a passive equalizer block, ECC83/12AX7 and ECC82/12AU7 sections and a transformer output. The [installation manual](https://www.sowter.co.uk/schematics/Pultec%20EQP%201A.pdf) describes the amplifier's role in recovering insertion loss. The [software control reference](https://help.uaudio.com/hc/en-us/articles/7183176266260-Pultec-Passive-EQ-Collection-Manual) is useful for checking switch positions and the simultaneous bass controls. It describes a commercial emulation and should not be treated as raw hardware measurements.

| Feature | Reference behavior | Prototype implementation |
|---|---|---|
| Bass | Shared 20, 30, 60, 100 Hz selection with separate amounts | Complementary changes in shunt admittance and a series impedance |
| Treble boost | 3, 4, 5, 8, 10, 12, 16 kHz and variable bandwidth | Resonant series RLC branch across a series resistor |
| Treble attenuation | 5, 10, 20 kHz selection | Series RC branch to ground |
| Makeup | Tube gain recovers insertion loss | Fixed ×10 recovery and two normalized differential valve stages |
| Magnetics | Several coupled windings in the signal path | Two independent primary-referred flux states |
| Level controls | Depends on hardware and external gain staging | Added drive with inverse compensation and separate output trim |

The historical schematic's passive block is insufficient to infer every internal component. The example uses an ideal voltage source at the passive input, includes its own load and treats the valve input as high impedance. It omits the interstage transformer as an independent state, amplifier feedback around the full circuit, rectifier sag, grid current, component spread and noise. Its resistances are internal synthesis values. Do not interpret them as the hardware's terminal impedances.

## 2. Follow one sample through the engine

```mermaid
flowchart TD
    A["Host stereo block"] --> B["Interpolate 4×"]
    B --> C["Drive and input flux"]
    C --> D["Solve loaded passive network"]
    D --> E["Restore divider loss"]
    E --> F["High-mu differential pair"]
    F --> G["Lower-mu differential pair"]
    G --> H["Output flux and trim"]
    H --> I["Low-pass and decimate"]
```

Controls are immutable during a render. Amounts range from zero to one. Width zero means narrow, one means broad. The default selectors are 60 Hz, 8 kHz and 10 kHz. All amount knobs default to zero. The full processor still filters and colors at those settings. Use a latency-matched hard bypass to compare.

A drive setting $d$ and output trim $t$ in dB produce $D=10^{d/20}$ and $T=10^{t/20}/D$. This preserves nominal small-signal level when drive changes. Compression changes the actual level. Neither stage limits the final peak to unity.

A host sample of one denotes a normalized peak. Tube and transformer blocks rescale into their own illustrative units. For future calibration, if a sine at $-18$ dBFS peak corresponds to $+4$ dBu, its physical RMS voltage is $0.775\,10^{4/20}=1.228$ V. One normalized peak then represents $\sqrt2(1.228)/10^{-18/20}\approx13.8$ V peak at that reference port. Only use this conversion after defining the converter calibration and any turns ratios.

## 3. Synthesize a passive network

### 3.1 Electrical building blocks

With zero initial conditions the Laplace impedances are

$$
Z_R=R,\quad Z_L=sL,\quad Z_C=1/(sC),\quad s=j2\pi f.
$$

Stored energy is $E=\tfrac12Li^2+\tfrac12Cv^2$. A resistor dissipates $i^2R$. A passive network can change the relative voltage across frequencies without creating energy. Here apparent boost comes from reducing loss relative to a neutral divider.

Define three two-terminal sections. The source drives a series bass-cut section, then a bridge section, then the output node. The load connects that last node to ground. The same current $i$ passes through the three equivalents. Inside each equivalent the parallel branch currents split.

| Section | Constituent branches | Terminals |
|---|---|---|
| $Z_c$ | Resistor in parallel with capacitor | Source to intermediate node |
| $Y_b$ | 9 kΩ resistor in parallel with series RLC | Intermediate node to output |
| $Y_o$ | Static conductance plus two series RC paths | Output to ground |

Use $g_0=0.001$ S, $R_s=9000$ Ω. Let $b,c,p,w,a$ be bass boost, bass cut, treble boost, width and treble attenuation. The branch laws are

$$
Z_c(s)=24000c\,\frac{\omega_c}{s+\omega_c},
\quad Y_b(s)=\frac1{R_s}+G_p\frac{s\omega_p/Q}{s^2+s\omega_p/Q+\omega_p^2},
$$

$$
Y_o(s)=g_0(1-0.94b)+0.94b g_0\frac{s}{s+\omega_l}
+2ag_0\frac{s}{s+\omega_a}.
$$

Choose $G_p=0.001p$ S and $Q=3.5-3w$. The internal frequencies before digital prewarping are $f_l=2.4 f_{\rm low}$, $f_c=3.5 f_{\rm low}$, $f_p=f_{\rm high}$ and $f_a=f_{\rm roll}$. These multipliers put the bass rise below a wider reduction. They are tunable model parameters. Selector markings need not equal the complete network's half-power points.

### 3.2 Derive the transfer function

Let $u$ be the bridge drop, $v$ the bass-cut drop and $y$ the output. Then

$$
i=Y_o y=Y_b u,\quad v=Z_c i,\quad x=v+u+y.
$$

Eliminating the internal variables gives

$$
H(s)=\frac{y}{x}=\frac1{1+Y_o(s)[Z_c(s)+1/Y_b(s)]}.
$$

At neutral $H=1/(1+0.001\cdot9000)=0.1$. The linear makeup is $1/H=10$ or 20 dB. At DC the recovered response is

$$
10H(0)=\frac{10}{1+g_0(1-0.94b)(9000+24000c)}.
$$

With $b=0.8,c=0.25$, this is $10/4.72=2.119$, about 6.52 dB. At infinite frequency with treble attenuation off, the bass branch conductance lost at DC has returned, the series cut is shorted and the recovered response returns to one. The mixed term $bc$ in the denominator explains why independently fitting two shelves can miss the joint settings.

### 3.3 Translate the equations to components

For the cut network $R_c=24000c$ and $C_c=1/(R_c\omega_c)$. For a series RC shunt with admittance $G s/(s+\omega)$ use $R=1/G$ and $C=G/\omega$. When an amount is zero, remove its shunt or short the series cut. Never calculate a component by dividing by a zero knob.

For the resonant path,

$$
Y_{\rm RLC}=\frac{s/L}{s^2+(R/L)s+1/(LC)},\qquad
\omega_0=\frac1{\sqrt{LC}},\quad Q=\frac{\omega_0 L}{R}.
$$

Thus $R=1/G_p$, $L=QR/\omega_0$ and $C=1/(\omega_0 QR)$. At 8 kHz, $p=0.5,w=0.5$, the continuous-time design gives $R=2000$ Ω, $Q=2$, $L\approx79.58$ mH and $C\approx4.974$ nF. The unloaded branch bandwidth is $f_0/Q=4$ kHz. The final response is broader or narrower according to loading. At resonance the bridge resistance falls to $1/(1/9000+0.0005)=1636.36$ Ω. The recovered peak is $10/(1+1.63636)=3.793$, about 11.58 dB. This is a useful independent check on the code.

If winding resistance is known, subtract it from the required external series resistance and reject a negative result. For small deviations, $\Delta f_0/f_0\approx-\tfrac12(\Delta L/L+\Delta C/C)$ and $\Delta Q/Q\approx\tfrac12(\Delta L/L-\Delta C/C)-\Delta R/R$. Choose tolerances once per instance and persist their seed. Per-sample component randomization would create noise modulation.

## 4. Discretize the reactive branches

Use $F=4F_s$, $K=2F$, $r=z^{-1}$ and

$$
s=K\frac{1-r}{1+r},\qquad \omega(f)=K\tan(\pi f/F).
$$

This bilinear substitution maps stable continuous poles inside the unit circle. Prewarp each selected branch frequency once during preparation. The synthesized physical example above used $2\pi f$ instead. Prewarping changes the effective component values slightly to preserve the desired digital frequency. A single substitution cannot remove all bandwidth warping simultaneously.

Represent every branch as $(b_0+b_1r+b_2r^2)/(1+a_1r+a_2r^2)$. A first-order RC branch has $a_1=(\omega-K)/(\omega+K)$, $a_2=b_2=0$. For a high-pass admittance $b_0=GK/(K+\omega), b_1=-b_0$. For the low-pass impedance $b_0=R\omega/(K+\omega), b_1=b_0$.

For the resonator use $m=K\omega/Q$ and $d=K^2+m+\omega^2$.

$$
b_0=G_pm/d,\quad b_1=0,\quad b_2=-b_0,\qquad
a_1=2(\omega^2-K^2)/d,\quad a_2=(K^2-m+\omega^2)/d.
$$

The normalized denominator uses positive coefficient notation. The recurrence subtracts the feedback terms. A sign error here can turn a passive resonance into an unstable oscillator.

## 5. Solve the instantaneous circuit without a sample delay

A transposed direct-form II branch with input $x_b$ and output $y_b$ has two stored values $h,z_2$.

$$
y_b=b_0x_b+h,\qquad h'=b_1x_b-a_1y_b+z_2,\qquad z_2'=b_2x_b-a_2y_b.
$$

Read all old histories first. A branch's direct term is a conductance or resistance at this sample and the remaining history acts as an independent source. Using $A$ for the direct load admittance, $B$ for bridge admittance, $C$ for cut resistance and $j,h_b,h_c$ for their histories gives

$$
i=Ay+j,\qquad i=Bu+h_b,\qquad v=Ci+h_c.
$$

Solve the scalar Schur complement

$$
i=\frac{A(x-h_c+h_b/B)+j}{1+A(C+1/B)},\quad
u=(i-h_b)/B,\quad v=Ci+h_c,\quad y=x-u-v.
$$

Only now update each history. The resonator receives voltage $u$ and returns its own current, excluding the parallel resistor. The cut branch receives current and returns voltage. The two shunt branches both receive $y$. Committing a history prematurely breaks Kirchhoff's laws for the current sample.

For the allowed controls $A>0,B>0,C\ge0$. The denominator is at least one. The implementation precomputes its reciprocal. All four branch histories together require eight doubles per channel. A general netlist solver would stamp a conductance $g$ between nodes $i,j$ by adding $g$ to both diagonals and $-g$ to both cross terms. Ground eliminates a row and column. Factor the fixed matrix outside the callback. This circuit's explicit elimination avoids a matrix solve in the inner loop.


## 6. Tube amplification from an implicit load line

A static waveshaper can match one curve but gives no explicit control over plate supply or load. Here we solve for plate voltage at each sample. The [DAFx paper on triode modeling](https://dafx.labri.fr/main/papers/p169.pdf) discusses more elaborate tube equations. Our model deliberately uses the simpler three-halves law. All values below are simulation parameters.

Let $v$ be plate-to-cathode voltage, $x$ incremental grid voltage, $V_g$ negative bias, $\mu$ amplification factor, $R$ effective plate resistance external to the valve, $k$ a current scale in A/V$^{3/2}$ and $V_s=250$ V.

$$
e=\max(0,V_g+x+v/\mu),\quad I_p=k e^{3/2},\qquad
F(v)=v+RI_p-V_s.
$$

The resistor load line is $I_p=(V_s-v)/R$. Its intersection with the valve curve is the operating point. The positive-part operator introduces cutoff. The model omits positive-grid conduction and physically accurate behavior near zero plate voltage.

| Parameter | Stage A | Stage B |
|---|---:|---:|
| $\mu$ | 100 | 17 |
| $k$ | 0.002 | 0.0015 |
| $R$ | 100 kΩ | 15 kΩ |
| $V_g$ | −1 V | −6 V |
| Solved idle plate voltage | 159.10966 V | 148.43318 V |
| Idle current from load line | 0.909 mA | 6.771 mA |
| Local voltage gain | −69.75640 | −13.02902 |

### 6.1 Bounded Newton solve

Since $F'(v)=1+1.5Rk\sqrt e/\mu\ge1$, there is at most one interior root. At the upper rail $F(V_s)\ge0$. If $F(0)\ge0$, clamp to zero. Otherwise bracket the root in $[0,V_s]$ and iterate

$$
v_{n+1}=v_n-\frac{v_n+Rke_n^{3/2}-V_s}{1+1.5Rk\sqrt{e_n}/\mu}.
$$

Start at 150 V. Tighten the bracket using the sign of the residual. Replace a proposal outside the bracket with its midpoint. Exit when the absolute voltage residual is below $10^{-10}$ V or after twelve steps. The hard cap bounds work but does not prove convergence for arbitrary input. The tests evaluate 201 grid voltages per stage and require a residual below $10^{-7}$ V for interior solutions. At the lower rail require the correct residual sign instead. A production implementation should count iteration limits and isolate invalid samples.

### 6.2 Normalize the differential stages

Implicit differentiation at the operating point gives

$$
A_v=\frac{dv}{dx}=-\frac{1.5Rk\sqrt e}{1+1.5Rk\sqrt e/\mu}.
$$

Let $P(x)$ be the plate solution and $A_0=P'(0)$. Then

$$
D(x)=\frac{P(x)-P(-x)}{2A_0},\qquad D'(0)=1.
$$

The implementation uses $D_A(0.65x)/0.65$ followed by $D_B(3x)/3$. This separates nominal gain from excitation. We explicitly restore the passive divider loss before these stages. A full hardware model would derive gain and headroom jointly from coupled tubes, transformers and feedback.

## 7. Why the harmonic signature matters

Expand $P(x)=p_0+p_1x+p_2x^2+p_3x^3+\cdots$. Subtracting $P(-x)$ cancels DC and every even term. This model therefore predicts essentially no second harmonic for a settled sine. That is a consequence of symmetry, not evidence that a real unit has no second harmonic.

For a cubic approximation $y=x+\alpha x^3$, substituting $x=A\sin\theta$ yields

$$
y=(A+3\alpha A^3/4)\sin\theta-(\alpha A^3/4)\sin3\theta.
$$

Where the cubic term dominates distortion, doubling the input increases H3 relative to the fundamental by approximately 12 dB. At stronger drive the rail, cutoff and magnetics change the trend.

To add measured mismatch, prepare separate solutions $P_+,P_-$ and use

$$
D_m(x)=\frac{P_+(x)-P_+(0)-P_-(-x)+P_-(0)}{P_+'(0)+P_-'(0)}.
$$

This preserves zero at rest and unit slope while allowing even harmonics. Make mismatch persistent and channel-specific only when supported by measurements. A subsequent coupling capacitor or DC blocker may still be necessary for a driven asymmetric signal.

For a dynamic cathode extension, $C_k\dot v_k=I_k-v_k/R_k$. Backward Euler gives $(C_k/\Delta t+1/R_k)v_k[n]=I_k[n]+C_kv_k[n-1]/\Delta t$. Since grid-to-cathode and plate-to-cathode voltages both depend on $v_k$, solve the cathode and plate equations together. Update capacitor memory once after convergence. This is the next step if burst measurements show bias recovery missing from the static model.

## 8. Transformer saturation from flux linkage

Faraday's law in winding orientation gives $v=N\,d\Phi/dt=d\lambda/dt$, where $\lambda=N\Phi$ is flux linkage. With core area $A_e$, $B=\lambda/(NA_e)$. A sinusoidal primary voltage with peak $V_p$ implies

$$
\lambda_{\rm pk}=\frac{V_p}{2\pi f},\qquad
B_{\rm pk}=\frac{V_{\rm rms}}{4.443 f N A_e}.
$$

Equal voltage at 50 Hz produces twenty times the ideal flux swing at 1 kHz. This is why bass-heavy material is a useful transformer test. See the [AES engineering brief on transformer flux](https://aes.org/publications/elibrary/elibrary-page/?id=18166) for background.

For an ideal turns ratio $n=N_p/N_s$, $V_s=V_p/n$ and a secondary load reflects as $n^2Z_L$. Refer all quantities to one side before solving. A fuller model includes winding loss, leakage inductance, interwinding capacitance, a magnetizing branch and core loss resistance.

### 8.1 Reduced primary model

Let $R_e$ be an effective source resistance and $L_0$ the small-signal magnetizing inductance. Choose a single-valued magnetizing current

$$
i_m(\lambda)=\frac{\lambda}{L_0}\left[1+\left(\frac{\lambda}{\lambda_k}\right)^4\right],\qquad
L_{\rm diff}=\frac{d\lambda}{di_m}=\frac{L_0}{1+5(\lambda/\lambda_k)^4}.
$$

At the knee the differential inductance is one sixth of its small-signal value. Increased current produces a larger drop through $R_e$. Setting $R_e=0$ would remove the audible compression in this voltage-driven model even though the current law remained nonlinear. The stored energy $\int_0^\lambda i_m(u)\,du=\lambda^2/(2L_0)+\lambda^6/(6L_0\lambda_k^4)$ is nonnegative.

With $x=R_ei_m+\dot\lambda$, the normalized model uses $\gamma=R_e/L_0=25$ s$^{-1}$ and knees 0.004 and 0.003 normalized signal-seconds. Its linear limit $H(s)=s/(s+\gamma)$ has a corner near 3.98 Hz per stage. At 60 Hz the two linear stages predict approximately $-20\log_{10}(1+(25/(2\pi60))^2)=-0.038$ dB. The measured low-level result is close.

### 8.2 Stable implicit integration

Set $a=\gamma\Delta t$, $r=\lambda_{n-1}+\Delta t\,x_n$, $q=z/\lambda_k$. Solve

$$
F(z)=z(1+a+aq^4)-r=0,\qquad F'(z)=1+a+5aq^4.
$$

Initialize $z=r/(1+a)$ and perform five Newton steps. Output $(z-\lambda_{n-1})/\Delta t$ before storing $z$. The positive derivative gives a unique root. Backward Euler adds numerical damping. Validate the finite-step residual at extreme drive and compare against smaller time steps before shipping.

**Order is audible.** A bass boost occurs after the input core and before the output core. A 6 dB bass lift nearly doubles the output core's ideal flux excursion without applying the same increase at the input core. Reducing output trim after that core cannot undo its distortion.

## 9. What a hysteresis upgrade requires

The present core has flux memory and a reversible magnetization curve. It lacks remanence, coercivity and minor-loop behavior. To test a richer model, start with measured current versus integrated winding voltage after winding-loss correction. Remove sensor offset before integrating. A small DC error otherwise creates a fictitious ramp.

One experimental extension uses weighted play operators. For input field $H_n$, threshold $r_j$ and memory $p_j$, set $p_j[n]=\mathrm{clamp}(p_j[n-1],H_n-r_j,H_n+r_j)$. Fit $B(H)=cH+\sum_j w_jp_j$ with suitable monotonic constraints and a saturation envelope. With voltage drive solve for field consistent with flux and source current. Evaluate trial states from the same previous history, then commit exactly once. Validate loop orientation, energy per cycle $\oint H\,dB$, decreasing-amplitude minor loops, DC recovery and sample-rate sensitivity. The play bank is a development direction and is absent from the executable core.

## 10. Oversampling, latency and CPU cost

Nonlinear stages generate harmonics beyond Nyquist. A tone at $f$ with harmonic order $m$ folds to $|mf-F_s\,\mathrm{round}(mf/F_s)|$ at the host rate. A 10 kHz tone's third harmonic folds to 18 kHz at 48 kHz. Running the nonlinear circuit at 192 kHz allows the 30 kHz component to be filtered before decimation. Components above the internal Nyquist can still alias.

Insert three zeros after each sample and scale the nonzero value by four. Both FIRs have 129 taps. For $m=i-64$ use

$$
w_m=0.42+0.5\cos(\pi m/64)+0.08\cos(\pi m/32),
\quad h_m=w_m\frac{\sin(\pi m/4)}{\pi m}.
$$

At zero the limit is 0.25. Divide all taps by their sum. Each symmetric filter contributes 64 internal frames. The decimator retains phase zero, so combined fixed latency is $128/4=32$ host frames, 0.667 ms at 48 kHz. Report this to the graph compiler. The frequency-dependent phase of the network and iron is part of the sound. Keep a dry delay of 32 frames for matched bypass. The impulse-peak test is for neutral controls only.

The direct reference computes four interpolation dot products and one decimation dot product per channel per host frame. That is $5\cdot129=645$ tap products, or 61.92 million per second for stereo at 48 kHz. The worst-case valve iteration budget per channel per host frame is $4\cdot2\cdot2\cdot12=192$, plus 40 magnetic iterations. These are work counts, not CPU benchmarks.

Optimize in this order. Split interpolation into four polyphase kernels $u[4n+r]=4\sum_k h[4k+r]x[n-k]$. Exploit FIR symmetry where valid. Replace the static normalized valve pairs with slope-checked interpolated tables over a declared range. Keep the nonlinear reference for regression. Batch independent channels or processor instances for SIMD. Compare spectra, maximum absolute error and tail callback timing after each change.

## 11. Host graph integration

| Object | Owner | Lifetime |
|---|---|---|
| Controls | Editor or preset loader | Serialized with schema version |
| Plan | Compiler, immutable after publication | One sample rate and control setting |
| Stereo | Audio engine | One independent instance per insert |
| Channel | Contained in Stereo | Separate FIR, branch and flux state for each side |
| Host planes | Graph buffer allocator | Exclusive writable, equal length, disjoint channels |

The test host reported 1,256 bytes for Plan and 4,320 bytes for Stereo. Instantiate `var state = Stereo{};` once. Prepare `const plan = try Plan.prepare(48000, .{ .boost = 0.8, .cut = 0.25 });` off-thread. Call `state.process(&plan, left, right)` on each block and handle false before publishing output. No audio-path allocation or locks are used. Supply finite audio at normal DAW levels. Invalid block lengths leave buffers unchanged. The code rejects invalid control values but has no audio NaN containment or extreme-input limiter.

Keep this insert as a single stateful job. In-place processing requires exclusive last use of each incoming plane. A pre-EQ send or parallel dry route may require a copy. The two channels are independent. There is no linked stereo detector. The internal 4× rate stays local to this job.

**Changing settings.** Direct replacement of recursive coefficients can produce clicks. For selector changes prepare another instance, prime it from retained input and crossfade aligned outputs. At 48 kHz a 10 ms fade uses 480 frames. A 25 s$^{-1}$ small-signal decay needs about $-\ln(0.001)/25=0.276$ s to fall 60 dB for one core. A short fade alone does not reconstruct history. Budget a second state and enough pre-roll for the desired error. For continuous automation develop physical-state migration or a validated smoothed parameter path. The reference uses fixed settings. Never rebuild its FIR inside the callback for each knob event.

## 12. Results from the embedded tests

### 12.1 Passive network only

All entries are dB relative to the neutral divider. Each column is a fresh network. The low selector is 60 Hz, high boost 8 kHz, width 0.5 and high attenuation 10 kHz. The joint column uses both bass amounts. The probe runs at 192 kHz and excludes the transformers, valves and resampling filters.

| Hz | Boost 0.8 | Cut 0.25 | Joint | Peak 0.5 | Air cut 0.5 |
|---:|---:|---:|---:|---:|---:|
| 20 | 9.158 | −4.059 | 5.737 | 0.000 | 0.000 |
| 60 | 6.254 | −3.878 | 2.581 | 0.002 | 0.000 |
| 120 | 3.265 | −3.377 | −0.108 | 0.007 | −0.002 |
| 240 | 1.175 | −2.244 | −1.118 | 0.027 | −0.006 |
| 500 | 0.309 | −0.913 | −0.635 | 0.117 | −0.028 |
| 1,000 | 0.080 | −0.277 | −0.208 | 0.458 | −0.109 |
| 4,000 | 0.005 | −0.019 | −0.014 | 5.448 | −1.320 |
| 8,000 | 0.001 | −0.005 | −0.004 | 11.580 | −3.042 |
| 16,000 | 0.000 | −0.001 | −0.001 | 5.339 | −4.612 |
| 20,000 | 0.000 | −0.001 | −0.001 | 3.658 | −4.929 |

The 20 Hz boost exceeds the 60 Hz boost. If a kick needs punch without extra sub energy, audition with a spectrum meter and reduce boost before adding downstream limiting. The treble amount has a steep effective taper. Half travel gives almost 12 dB at resonance in this model. A production taper should be fitted to measured positions.

### 12.2 Entire processor at 48 kHz

Flat settings with drive and trim at zero dB. Input amplitude is linear peak. Harmonic levels are dBc relative to the measured fundamental.

| Hz | Input peak | Fundamental gain dB | H3 dBc |
|---:|---:|---:|---:|
| 60 | 0.01 | −0.0392 | −135.91 |
| 60 | 0.50 | −0.0510 | −59.71 |
| 1,000 | 0.01 | −0.0015 | −135.89 |
| 1,000 | 0.50 | −0.0121 | −67.78 |
| 16,000 | 0.01 | −0.0023 | Above Nyquist |
| 16,000 | 0.50 | −0.0129 | Above Nyquist |
| 20,000 | 0.01 | −0.0073 | Above Nyquist |
| 20,000 | 0.50 | −0.0179 | Above Nyquist |

H3 is roughly 8 dB stronger at 60 Hz than at 1 kHz for the louder probe. To isolate each core's contribution, run additional ablations with one core bypassed at a time. Harmonic magnitudes cannot be subtracted in dB to isolate stages. The near-zero H2 values reflect ideal symmetry and numerical precision. High-frequency fundamental gain alone cannot establish alias rejection.

For $N$ samples spanning integer periods, estimate $A_k=(2/N)|\sum_n y[n]e^{-j2\pi kfn/F_s}|$. The full probe discards 36,000 frames and measures 12,000. Gain is $20\log_{10}(A_1/A_{\rm in})$. H3 is $20\log_{10}(A_3/A_1)$. A THD measurement would need $\sqrt{\sum_{k=2}^{K}A_k^2}/A_1$ with valid distinct bins. The included tests report individual harmonics only.

## 13. Calibrating to a real unit

1. Record the revision, source and load, loopback transfer, reference level and control positions. Capture the flat path at two low levels to verify linear operation.
2. Measure isolated controls at multiple settings plus crossed bass and treble grids. Divide the complex response by the flat measurement where SNR permits. Time-align before comparing phase.
3. Fit low-level component ratios and control tapers first. A useful objective is $J=\sum_i w_i[(M_i-\hat M_i)^2+\eta(1-\cos(\phi_i-\hat\phi_i))]$ with magnitude in dB and phase in radians. Optimize positive parameters in log space. An impedance scaling can preserve voltage response, so response alone does not uniquely identify physical parts.
4. Freeze the linear fit. Sweep input level at 40, 60, 100, 1,000 and 5,000 Hz. Fit fundamental compression and complex harmonic ratios. Level-dependent bass distortion helps constrain the magnetic model. Include a two-tone intermodulation test and a burst recovery test.
5. Hold out complete switch combinations. Compare against a higher-rate reference with matched delay, then measure alias residual and high-frequency droop at 44.1, 48, 88.2, 96 and 192 kHz. Validate silence, DC, transport jumps, maximum settings, alternating buffer lengths and long runs.
6. Profile the actual target CPUs with realistic graph load. Record worst callback time, tail percentiles and overruns. A passing unit test is insufficient evidence for live deployment.

## 14. Extract and reproduce

The appendix is the only Zig fence. From the directory containing the guide, run the following with Zig 0.14.1 available on PATH.

```sh
awk '/^```zig$/{emit=1;next} /^```$/{emit=0} emit' passive-program.md > passive_program.zig
zig fmt --check passive_program.zig
zig test passive_program.zig
zig test passive_program.zig -O ReleaseSafe
```

The eight tests check the neutral divider, valve operating equations and symmetry, magnetic DC settling and symmetry, control validation, stereo isolation and split blocks, impulse alignment, the network sweep and full-path sine probes. The last two also print diagnostic values. Small floating-point differences between targets are expected. There is no device driver, GUI, CLAP wrapper or third-party DSP dependency.

## Appendix · Complete native Zig source

```zig
const std = @import("std");
const pi = std.math.pi;
const T = std.testing;
const over = 4;
const taps = 129;
pub const latency = (taps - 1) / over;

pub const Controls = struct {
    low: enum { hz20, hz30, hz60, hz100 } = .hz60,
    high: enum { k3, k4, k5, k8, k10, k12, k16 } = .k8,
    roll: enum { k5, k10, k20 } = .k10,
    boost: f64 = 0,
    cut: f64 = 0,
    peak: f64 = 0,
    width: f64 = 0.5,
    air_cut: f64 = 0,
    drive_db: f64 = 0,
    trim_db: f64 = 0,
};
fn warp(fs: f64, f: f64) f64 {
    return 2 * fs * @tan(pi * f / fs);
}
const Coef = struct {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    fn rc(k: f64, w: f64, g: f64, high: bool) Coef {
        const b = g * (if (high) k else w) / (k + w);
        return .{ .b0 = b, .b1 = if (high) -b else b, .b2 = 0, .a1 = (w - k) / (w + k), .a2 = 0 };
    }
    fn bell(k: f64, w: f64, q: f64, g: f64) Coef {
        const m = k * w / q;
        const d = k * k + m + w * w;
        return .{ .b0 = g * m / d, .b1 = 0, .b2 = -g * m / d, .a1 = 2 * (w * w - k * k) / d, .a2 = (k * k - m + w * w) / d };
    }
};
const Hist = struct {
    h: f64 = 0,
    z: f64 = 0,
    fn commit(s: *Hist, c: Coef, x: f64, y: f64) void {
        s.h = c.b1 * x - c.a1 * y + s.z;
        s.z = c.b2 * x - c.a2 * y;
    }
};
const rs = 9000.0;
const gy = 0.001;
const Net = struct {
    lf: Coef,
    hf: Coef,
    lc: Coef,
    cut: Coef,
    load: f64,
    bridge: f64,
    inv: f64,
    fn init(fs: f64, c: Controls) Net {
        const f = ([_]f64{ 20, 30, 60, 100 })[@intFromEnum(c.low)];
        const h = ([_]f64{ 3000, 4000, 5000, 8000, 10000, 12000, 16000 })[@intFromEnum(c.high)];
        const a = ([_]f64{ 5000, 10000, 20000 })[@intFromEnum(c.roll)];
        const k = 2 * fs;
        const lf = Coef.rc(k, warp(fs, 2.4 * f), gy * 0.94 * c.boost, true);
        const hf = Coef.rc(k, warp(fs, a), gy * 2 * c.air_cut, true);
        const lc = Coef.bell(k, warp(fs, h), 3.5 - 3 * c.width, 0.001 * c.peak);
        const cut = Coef.rc(k, warp(fs, 3.5 * f), 24000 * c.cut, false);
        const load = gy * (1 - 0.94 * c.boost) + lf.b0 + hf.b0;
        const bridge = 1.0 / rs + lc.b0;
        return .{ .lf = lf, .hf = hf, .lc = lc, .cut = cut, .load = load, .bridge = bridge, .inv = 1 / (1 + load * (cut.b0 + 1 / bridge)) };
    }
};
const Passive = struct {
    lf: Hist = .{},
    hf: Hist = .{},
    lc: Hist = .{},
    cut: Hist = .{},
    fn tick(s: *Passive, p: Net, x: f64) f64 {
        const j = s.lf.h + s.hf.h;
        const i = (p.load * (x - s.cut.h + s.lc.h / p.bridge) + j) * p.inv;
        const u = (i - s.lc.h) / p.bridge;
        const v = p.cut.b0 * i + s.cut.h;
        const y = x - u - v;
        s.lf.commit(p.lf, y, p.lf.b0 * y + s.lf.h);
        s.hf.commit(p.hf, y, p.hf.b0 * y + s.hf.h);
        s.lc.commit(p.lc, u, p.lc.b0 * u + s.lc.h);
        s.cut.commit(p.cut, i, v);
        return y;
    }
};
const Valve = struct {
    mu: f64,
    kg: f64,
    r: f64,
    bias: f64,
    const Point = struct { plate: f64, slope: f64 };
    fn solve(t: Valve, x: f64) Point {
        const e0 = @max(0, x + t.bias);
        if (t.r * t.kg * e0 * @sqrt(e0) >= 250) return .{ .plate = 0, .slope = 0 };
        var v: f64 = 150;
        var lo: f64 = 0;
        var hi: f64 = 250;
        for (0..12) |_| {
            const e = @max(0, x + t.bias + v / t.mu);
            const g = t.kg * @sqrt(e);
            const f = v + t.r * g * e - 250;
            const m = 1.5 * t.r * g;
            if (@abs(f) < 1e-10) break;
            if (f > 0) hi = v else lo = v;
            const next = v - f / (1 + m / t.mu);
            v = if (next >= lo and next <= hi) next else (lo + hi) * 0.5;
        }
        const m = 1.5 * t.r * t.kg * @sqrt(@max(0, x + t.bias + v / t.mu));
        return .{ .plate = v, .slope = -m / (1 + m / t.mu) };
    }
    fn pair(t: Valve, x: f64, scale: f64) f64 {
        return (t.solve(x).plate - t.solve(-x).plate) * scale;
    }
};
const va = Valve{ .mu = 100, .kg = 0.002, .r = 100000, .bias = -1.0 };
const vb = Valve{ .mu = 17, .kg = 0.0015, .r = 15000, .bias = -6.0 };
const Iron = struct {
    flux: f64 = 0,
    fn tick(s: *Iron, x: f64, dt: f64, knee: f64) f64 {
        const a = dt * 25;
        const rhs = s.flux + dt * x;
        var z = rhs / (1 + a);
        for (0..5) |_| {
            const q = z / knee;
            const p = a * q * q * q * q;
            z -= (z * (1 + a + p) - rhs) / (1 + a + 5 * p);
        }
        const y = (z - s.flux) / dt;
        s.flux = z;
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
    net: Net,
    dt: f64,
    drive: f64,
    trim: f64,
    sa: f64,
    sb: f64,
    h: [taps]f64,
    pub fn prepare(rate: f64, c: Controls) !Plan {
        if (!(rate >= 44100 and rate <= 192000)) return error.Rate;
        for ([_]f64{ c.boost, c.cut, c.peak, c.width, c.air_cut }) |v| {
            if (!(v >= 0 and v <= 1)) return error.Range;
        }
        if (!(@abs(c.drive_db) <= 24 and @abs(c.trim_db) <= 24)) return error.Range;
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
        return .{ .net = Net.init(fs, c), .dt = 1 / fs, .drive = drive, .trim = std.math.pow(f64, 10, c.trim_db / 20) / drive, .sa = 0.5 / va.solve(0).slope, .sb = 0.5 / vb.solve(0).slope, .h = h };
    }
};
pub const Channel = struct {
    up: Fir = .{},
    down: Fir = .{},
    input: Iron = .{},
    output: Iron = .{},
    eq: Passive = .{},
    fn core(s: *Channel, p: *const Plan, x: f64) f64 {
        const a = s.input.tick(x * p.drive, p.dt, 0.004);
        const b = s.eq.tick(p.net, a) * 10;
        const c = va.pair(b * 0.65, p.sa) / 0.65;
        const d = vb.pair(c * 3, p.sb) / 3;
        return s.output.tick(d, p.dt, 0.003) * p.trim;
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
test "flat divider" {
    var s = Passive{};
    const p = Net.init(192000, .{});
    for (0..4096) |_| try T.expectApproxEqAbs(@as(f64, 0.1), s.tick(p, 1), 1e-13);
}
test "load line residual and differential symmetry" {
    for ([_]Valve{ va, vb }) |t| {
        for (0..201) |i| {
            const x = (@as(f64, @floatFromInt(i)) - 100) / 10;
            const v = t.solve(x).plate;
            const e = @max(0, x + t.bias + v / t.mu);
            const residual = v + t.r * t.kg * e * @sqrt(e) - 250;
            try T.expect(if (v == 0) residual >= -1e-7 else @abs(residual) < 1e-7);
            try T.expect(t.pair(x, 1) == -t.pair(-x, 1));
        }
        std.debug.print("bias {d:.5} slope {d:.5}\n", .{ t.solve(0).plate, t.solve(0).slope });
    }
}
test "iron steady DC and symmetry" {
    var a = Iron{};
    var b = Iron{};
    var y: f64 = 0;
    for (0..96000) |_| {
        y = a.tick(1, 1.0 / 192000.0, 0.003);
        try T.expect(y == -b.tick(-1, 1.0 / 192000.0, 0.003));
    }
    try T.expect(@abs(y) < 1e-8);
}
test "limits" {
    try T.expectError(error.Rate, Plan.prepare(22050, .{}));
    try T.expectError(error.Range, Plan.prepare(48000, .{ .boost = std.math.nan(f64) }));
}
test "stereo isolation and partition invariance" {
    const p = try Plan.prepare(48000, .{ .boost = 1, .cut = 0.5, .peak = 0.7 });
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
fn db(x: f64) f64 {
    return 20 * @log10(x);
}
fn response(c: Controls, f: f64) f64 {
    const p = Net.init(192000, c);
    var s = Passive{};
    var re: f64 = 0;
    var im: f64 = 0;
    for (0..96000) |i| {
        const w = 2 * pi * f * @as(f64, @floatFromInt(i)) / 192000;
        const y = 10 * s.tick(p, @sin(w));
        if (i >= 48000) {
            re += y * @sin(w);
            im += y * @cos(w);
        }
    }
    return db(@sqrt(re * re + im * im) / 24000);
}
test "network sweep relative to divider" {
    for ([_]f64{ 20, 60, 120, 240, 500, 1000, 4000, 8000, 16000, 20000 }) |f| {
        std.debug.print("{d:.0} ", .{f});
        for ([_]Controls{ .{ .boost = 0.8 }, .{ .cut = 0.25 }, .{ .boost = 0.8, .cut = 0.25 }, .{ .peak = 0.5 }, .{ .air_cut = 0.5 } }) |c| {
            const v = response(c, f);
            try T.expect(std.math.isFinite(v));
            std.debug.print("{d:.3} ", .{v});
        }
        std.debug.print("\n", .{});
    }
    try T.expect(response(.{ .boost = 0.8, .cut = 0.25 }, 20) > 0);
    try T.expect(response(.{ .boost = 0.8, .cut = 0.25 }, 240) < 0);
}
test "full processor harmonic probes" {
    for ([_]f64{ 60, 1000, 16000, 20000 }) |f| {
        for ([_]f64{ 0.01, 0.5 }) |amp| {
            const p = try Plan.prepare(48000, .{});
            var s = Channel{};
            var re = [_]f64{0} ** 3;
            var im = re;
            for (0..48000) |i| {
                const w = 2 * pi * f * @as(f64, @floatFromInt(i)) / 48000;
                const y = s.tick(&p, amp * @sin(w));
                try T.expect(std.math.isFinite(y));
                if (i >= 36000) for (0..3) |j| {
                    const phase = w * @as(f64, @floatFromInt(j + 1));
                    re[j] += y * @sin(phase);
                    im[j] += y * @cos(phase);
                };
            }
            var mag: [3]f64 = undefined;
            for (&mag, 0..) |*v, j| v.* = @sqrt(re[j] * re[j] + im[j] * im[j]) / 6000;
            try T.expect(mag[0] > 0);
            std.debug.print("{d:.0} {d:.2} gain {d:.4}", .{ f, amp, db(mag[0] / amp) });
            if (f * 3 < 24000) std.debug.print(" H2 {d:.2} H3 {d:.2}", .{ db(mag[1] / mag[0]), db(mag[2] / mag[0]) });
            std.debug.print("\n", .{});
        }
    }
}
```
