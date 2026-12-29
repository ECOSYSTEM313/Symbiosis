# Relay AR4 | Modeling the Trident A-Range in native Zig

**Four-band EQ with coupled inductor mids, shelving networks, discrete transistor stages and six filter switches**  
Zig 0.14.1 · Stereo f32 or f64 buffers · f64 internal processing · 4× oversampling · 96 frames of fixed delay

Set the upper mid to **3 kHz, +12 dB**. Center the lower-mid fader. Now move only the lower-mid frequency selector from 250 Hz to 2 kHz. In the prototype the response at 2 kHz falls from **+5.682 to +3.777 dB**. Nothing about that fader's gain changed.

That is the defining engineering problem for this chapter. A compiler that discards a zero-gain branch can change the sound of its neighbor. Relay needs to distinguish a flat fader from an electrically disconnected network.

The values in this guide come from the included implementation. This is an original reduced circuit model. No physical A-Range was measured. The model is intended to make the interaction, distortion and numerical behavior inspectable before tuning it against hardware.

## Reading map

| Sections | Engineering task |
|---|---|
| 1–2 | Choose a reference, map controls and establish the signal path |
| 3–5 | Derive the shared feedback equation, RLC bells and shelves |
| 6–7 | Discretize the circuit and implement the six filter buttons |
| 8–9 | Solve a degenerated transistor stage and predict distortion |
| 10–11 | Measure interactions, verify frequency response and interpret harmonics |
| 12–14 | Integrate with Relay, manage real-time state and calibrate the model |
| 15 and appendix | Extract, build and test one native Zig module |

## 1. Establish which A-Range behavior to reproduce

The [Trident A-Range Dual Discrete owner's handbook, Equaliser section](https://manualzz.com/doc/9946668/a-range-user-guide-1) identifies discrete transistor circuitry, inductors in the lower and upper midrange peaking sections, and shelving responses at the two extremes. It describes the later rack unit. In this guide, **four bands** means two inductor bells plus two shelves. It does not imply four identical LC resonators.

The [Universal Audio A-Range manual](https://help.uaudio.com/hc/en-us/articles/33542671805972-Trident-A-Range-EQ-Manual) describes interaction within the two pairs, ±15 dB gain, and simultaneous high-pass and low-pass selections. The [Softube A-Range manual](https://www.softube.com/user-manuals/trident-a-range?ChannelSwitch=true) specifically describes the effect of moving an idle mid selector. Those are useful behavioral references for the console-style controls. They document commercial models and cannot establish exact component values for an original channel.

| Feature | Reference behavior | Relay implementation |
|---|---|---|
| Low and high bands | Shelves with discrete selectors | First-order branches sharing a feedback equation |
| Mid bands | Two inductor-based bells | Series RLC admittances with nonzero idle loading |
| Amplification | Discrete transistors | Two inverting emitter-degenerated BJT equivalents |
| Cut filters | Multiple switches can engage together | Individually prewarped sections, all 64 masks |
| Filter slopes | UA gives 18 dB/oct HP and 12 dB/oct LP. Softube describes approximately 12 dB/oct | Selectable 18 or 12 HP profile, 12 LP |
| Signal path | Several hardware and software variants | A chosen ordering for testing how drive and EQ interact |

The exact transistor count, bias, passive loading, shelf reference points, button interactions and interstage ordering are calibration questions. The rack unit's microphone input, insert system and transformer-coupled output are outside this EQ prototype. The code models transistor saturation only. None of the numerical tuning constants below should be treated as a service specification.

## 2. Panel state, audio state and routing

The program uses ascending frequencies within each band. A UI may reverse that visual order while preserving the saved selector identity.

| Array index | Band | Slot 0 | Slot 1 | Slot 2 | Slot 3 | Gain range |
|---:|---|---:|---:|---:|---:|---|
| 0 | Low shelf | 50 | 80 | 100 | 150 | ±15 dB |
| 1 | Low mid | 250 | 500 | 1,000 | 2,000 | ±15 dB |
| 2 | High mid | 3,000 | 5,000 | 7,000 | 9,000 | ±15 dB |
| 3 | High shelf | 8,000 | 10,000 | 12,000 | 15,000 | ±15 dB |

All frequencies are Hz. Use a separate bit mask for each bank of cuts. Bit 0 has value 1, bit 1 has value 2 and bit 2 has value 4.

| Mask | High-pass buttons | Low-pass buttons |
|---:|---|---|
| 0 | Off | Off |
| 1 | 25 Hz | 9 kHz |
| 2 | 50 Hz | 12 kHz |
| 3 | 25 + 50 Hz | 9 + 12 kHz |
| 4 | 100 Hz | 15 kHz |
| 5 | 25 + 100 Hz | 9 + 15 kHz |
| 6 | 50 + 100 Hz | 12 + 15 kHz |
| 7 | All three | All three |

There are $4^4=256$ selector combinations and $8^2=64$ filter masks, or 16,384 discrete combinations before faders and model options. Use separate controls for each pushbutton. A single cutoff menu would discard valid states.

```mermaid
flowchart TD
    X["Interpolate and drive"] --> H["Selected high-pass filters"]
    H --> S["Shared shelf solve"]
    L["Low and high selectors"] --> S
    S --> A["BJT 1 and coupling"]
    A --> M["Shared midrange solve"]
    R["Two RLC selector networks"] --> M
    M --> B["BJT 2 and coupling"]
    B --> P["Selected low-pass filters"]
    P --> Y["Polarity, trim and decimation"]
```

Putting the high-pass bank before the amplifiers makes it possible to remove large subsonic excursions before they consume headroom. The low-pass bank acts on harmonics generated by both stages. The first transistor sees both shelves and the second sees the combined mid response. In the linear limit the order of complete time-invariant blocks can be exchanged. Moving them across a nonlinear stage changes the output.

### Relay data model

- `Settings` stores the panel selections, signed dB values, switch masks, slope profile, load option, color, polarity and levels. Store named fields and a schema version in a session.
- `Plan.prepare` validates those controls and computes an immutable set of coefficients. It is safe to share a read-only plan across channels.
- `Pair` stores two admittances, two feedback weights, two signed injection weights and a precomputed reciprocal.
- `PairState` owns the two reactive histories. `Lane` adds cut filters, interstage coupling and rate conversion.
- `Stereo` owns two lanes. No filter histories, DC estimates or ring cursors are shared.

## 3. Two branches around a shared feedback node

For either pair let $B_i(s)$ be a normalized branch admittance. Let $e$ be a common excitation, $r_i=B_i e$ the branch return and $x$ the pair input. The feedback and readout equations are

$$
e=x-d_1r_1-d_2r_2,\qquad
y=e+n_1r_1+n_2r_2.
$$

Eliminating the internal variables gives

$$
H(s)=\frac{1+n_1B_1+n_2B_2}{1+d_1B_1+d_2B_2},\qquad
y=x+\sum_i(n_i-d_i)r_i.
$$

One physical interpretation is an inverting high-gain stage with input and feedback admittances $Y_{\rm in}=Y_0(1+\sum n_iB_i)$ and $Y_{\rm fb}=Y_0(1+\sum d_iB_i)$. At a virtual ground $xY_{\rm in}+yY_{\rm fb}=0$. Removing the fixed inversion gives the ratio above. For finite open-loop gain $A$ and summing voltage $-y/A$, the inverting transfer becomes

$$
\frac{y}{x}=-\frac{Y_{\rm in}}{Y_{\rm fb}+(Y_{\rm in}+Y_{\rm fb})/A}.
$$

This tells us how finite gain and bandwidth can perturb the approximation. The prototype uses the ideal ratio and places transistor curvature between or after complete pairs. A later circuit fit could put the nonlinear amplifier inside the feedback equation.

### 3.1 Map signed fader position to admittance weights

Let $g_i$ be signed dB. Choose baseline loading $\lambda=0.55$ for the mids and $0.35$ for the shelves. Define

$$
m_i=10^{|g_i|/20},\quad
n_i=(1+\lambda)10^{\max(g_i,0)/20}-1,\quad
d_i=(1+\lambda)10^{\max(-g_i,0)/20}-1.
$$

The code stores $\Delta_i=n_i-d_i$. A boost increases the numerator weight. A cut increases the denominator weight. At neutral $n_i=d_i=\lambda$. With both faders flat the output is exactly $x$ even though the internal states continue to evolve.

For a single branch with $B_i=1$, $(1+n_i)/(1+d_i)=10^{g_i/20}$. When the other selector also loads the node, the panel value is a nominal isolated target. The realized gain can differ.

### 3.2 Why a zero-gain selector still changes sound

With branch 1 idle and branch 2 active,

$$
H=1+\frac{\Delta_2 B_2}{1+\lambda B_1+d_2B_2},\qquad
\frac{\partial H}{\partial B_1}
=-\frac{\lambda\Delta_2 B_2}{(1+\lambda B_1+d_2B_2)^2}.
$$

The derivative vanishes when both faders are flat. It also vanishes when baseline loading is zero. Set `idle_loading=false` for that experiment. This setting removes the idle contribution but two active branches still share a denominator. For a true independent comparison, render one fader at a time and sum their dB responses.

### 3.3 Stability and reciprocal behavior

The series RLC and first-order branches used here are positive real. For $\Re s>0$, their admittances have nonnegative real part. Since all $d_i\ge0$, the real part of $1+\sum d_iB_i$ is at least one. The denominator cannot vanish there. The same argument applies to the numerator. After the bilinear transform this gives stable minimum-phase pair responses for fixed valid controls.

Reversing all faders exchanges $n_i$ and $d_i$. Branch shapes depend only on absolute gain. Consequently $H(-\mathbf g)=1/H(\mathbf g)$ for the linear pair. This property is imposed by the model and is a strong regression test. Physical asymmetry may require relaxing it. Cut filters, coupling and nonlinear processing do not invert when fader signs change.

## 4. Derive the midrange bells from series RLC branches

For effective series resistance $R$ including winding loss, inductance $L$ and capacitance $C$,

$$
Z=R+sL+\frac1{sC},\qquad
\Omega_0=\frac1{\sqrt{LC}},\qquad
Q_b=\frac{\Omega_0 L}{R}.
$$

Normalize current by multiplying admittance by $R$. With $r=s/\Omega_0$,

$$
B=\frac{R}{Z}=\frac1{1+Q_b(r+1/r)}
=\frac{r/Q_b}{r^2+r/Q_b+1}.
$$

At resonance the inductive and capacitive terms cancel and $B=1$. Above and below the center the imaginary current has opposite sign. That phase reversal is why a sum of branch magnitudes cannot predict the neighboring bell.

### 4.1 Separate the raw branch Q from the audible bandwidth

Set $r=j\rho$ and $X=Q_b(\rho-1/\rho)$. With one branch active and the other physically disconnected,

$$
|H|^2=\frac{(1+n)^2+X^2}{(1+d)^2+X^2}.
$$

At half the signed gain in dB, $|H|^2=(1+n)/(1+d)$. Solving gives $|X|=D$ with

$$
D=\sqrt{(1+n)(1+d)}=(1+\lambda)\sqrt m.
$$

The two positive half-gain frequencies satisfy $\rho_H\rho_L=1$ and $\rho_H-\rho_L=D/Q_b$. Set $Q_b=QD$ to obtain the desired isolated half-gain Q. The prototype uses $Q=1.05$ for the lower bell and $1.25$ for the upper bell. These are tuning seeds. The panel has no Q knob.

For an intended $Q$ the normalized edges are

$$
\rho_{H,L}=\sqrt{1+\frac1{4Q^2}}\ \pm\frac1{2Q}.
$$

Those edges describe the isolated analog prototype. The neighboring branch modifies the edges and the digital frequency axis is warped.

### 4.2 Worked example at 2 kHz

Use $g=+9$ dB, $\lambda=0.55$, $Q=1.05$ and illustrative $R=220$ Ω. Then $m=2.81838$, $D\approx2.602$, $Q_b\approx2.732$. Ignoring prewarp for a physical example,

$$
L=\frac{RQ_b}{2\pi f_0}\approx47.8\ {\rm mH},\qquad
C=\frac1{2\pi f_0 RQ_b}\approx132.4\ {\rm nF}.
$$

An alternative fit holds L and C fixed per selector and sets $R_{\rm eff}=\Omega_0L/(QD)$. With winding resistance $R_w$ the external damping must satisfy $R_{\rm ext}=R_{\rm eff}-R_w\ge0$. If that inequality fails, the desired width cannot be obtained using positive series resistance alone. Change the impedance scaling or the circuit model. Recomputing $Q_b$ in code represents effective loading as the fader moves. It does not imply that a physical inductor changes value with the fader.

For component tolerances, first-order perturbation gives

$$
\frac{\delta f_0}{f_0}\approx-\frac12\left(\frac{\delta L}{L}+\frac{\delta C}{C}\right),\quad
\frac{\delta Q_b}{Q_b}\approx\frac12\left(\frac{\delta L}{L}-\frac{\delta C}{C}\right)-\frac{\delta R}{R}.
$$

Fit center, loss and width separately. Randomizing left and right values every render will break recall. Any optional component variation should be deterministic and stored with the session.

## 5. Shelves with a shared load

Use normalized low- and high-frequency branch functions

$$
B_L=\frac1{1+Dr},\qquad B_H=\frac{r}{D+r}.
$$

An RC low-pass voltage tap and an RC high-pass voltage tap can produce those shapes. The time constants are $D/\Omega_0$ and $1/(D\Omega_0)$ respectively. The two branches then enter the same shared equation as the bells, with their own baseline loading.

For a low shelf alone,

$$
H_L=\frac{1+n+Dr}{1+d+Dr},\qquad
|H_L(j)|^2=\frac{(1+n)^2+D^2}{(1+d)^2+D^2}=\frac{1+n}{1+d}.
$$

The selected frequency is therefore the midpoint in dB. The high shelf follows by frequency inversion. This midpoint convention is a modeling choice. If a measured shelf is specified near its plateau, fit a separate frequency scaling factor before changing gain.

The shelf selectors are widely separated. Their common-node interaction in this particular model is much smaller than the interaction of the 2 and 3 kHz bells. Measure it against a hardware sweep before deciding whether to introduce additional coupling. There is no direct linear loading between the two pairs in this design. Cross-pair interaction enters through the amplifier operating levels.


## 6. Discretization without a delayed feedback approximation

Let $F_s$ be the host rate and $F=4F_s$ the internal rate. Prewarp each selector independently. With $q=z^{-1}$,

$$
\Omega_0=2F\tan(\pi f_0/F),\qquad r=k\frac{1-q}{1+q},\qquad k=\cot(\pi f_0/F).
$$

For a transfer $B=(b_0+b_1q+b_2q^2)/(1+a_1q+a_2q^2)$ define $A=1+k/Q_b+k^2$. The denominator for a second-order branch is

$$
a_1=2(1-k^2)/A,\qquad a_2=(1-k/Q_b+k^2)/A.
$$

| Function | Numerator coefficients $(b_0,b_1,b_2)$ |
|---|---|
| Band-pass | $(k/Q_b,0,-k/Q_b)/A$ |
| Low-pass | $(1,2,1)/A$ |
| High-pass | $(k^2,-2k^2,k^2)/A$ |

For a first-order low-pass branch set $t=kD$, $b_0=b_1=1/(1+t)$. For a first-order high-pass branch use $t=k/D$, $b_0=-b_1=t/(1+t)$. Both have $a_1=(1-t)/(1+t)$ and zero second-order terms. Use $D=1$ for ordinary first-order cut filters.

### Solve the same-sample loop

A transposed direct form II section produces branch return $r_i=b_{0i}e+u_i$ from current input and its stored state. The shared excitation must satisfy

$$
e=x-\sum_i d_i(b_{0i}e+u_i)
=\frac{x-\sum_i d_i u_i}{1+\sum_i d_i b_{0i}}.
$$

The second equality gives the solved value. All direct coefficients and feedback weights are nonnegative, so the divisor is at least one. Precompute its reciprocal in `Pair.make`. Evaluate both returns from the same excitation. Then update each pair of state variables with

$$
u_i'=b_{1i}e-a_{1i}r_i+v_i,\qquad
v_i'=b_{2i}e-a_{2i}r_i.
$$

Return $x+\sum_i\Delta_i r_i$. Updating a branch before gathering all old $u_i$ values can make the result order dependent. Replacing the return with its previous sample inserts unwanted delay. This implementation needs no iterative solution for either linear pair.

### Preserve the hidden states

When both faders are at zero, the direct output is exactly $x$. Running the two internal states still matters for automation. Opening one fader after a long held bass tone should reveal the existing resonant state. A graph optimizer that skipped the entire pair will start with silence in both resonators. Preserve their history or explicitly warm the replacement node before it becomes audible.

## 7. High-pass and low-pass switch combinations

The reference treats each selected button as an independent Butterworth section. This is a testable baseline for simultaneous switches. The published controls establish that combinations matter. They do not establish that every measured stack is a cascade of identical prototype families.

Use a local normalized $r=s/\Omega_c$ for each button.

$$
H_{\rm HP2}=\frac{r^2}{r^2+\sqrt2 r+1},\qquad
H_{\rm LP2}=\frac1{r^2+\sqrt2 r+1}.
$$

A third-order Butterworth high-pass factors as

$$
H_{\rm HP3}=\frac r{r+1}\frac{r^2}{r^2+r+1}.
$$

The second factor uses $Q=1$. Cascading a first-order and a second-order section that are each down 3 dB at the same frequency would give a 6 dB loss there. The third-order factorization above yields the intended 3.0103 dB loss. Set `hp18=false` to use HP2 alone.

Let $W(f)=\tan(\pi f/F)$. For selected HP frequencies $h$ and LP frequencies $l$, the total attenuation in dB is

$$
G_{\rm cut}(f)=-10\sum_h\log_{10}\left[1+\left(\frac{W(h)}{W(f)}\right)^{2N}\right]
-10\sum_l\log_{10}\left[1+\left(\frac{W(f)}{W(l)}\right)^4\right],
$$

where $N=3$ or $2$. With the default slope, enabling 25 and 50 Hz at a 50 Hz probe gives approximately $-3.0103-0.0673=-3.0776$ dB. At 25 Hz it gives about $-3.0103-18.1291=-21.1394$ dB. Stacking all three high-pass buttons creates a ninth-order low-frequency asymptote in this profile. Verify that assumption against the target unit before presenting it as physical behavior.

### How to detect interaction between buttons

For a measured complex sweep $H_S$ of a switch set $S$, define the two-button residual

$$
E_{ab}(f)=\frac{H_{\{a,b\}}(f)H_{\varnothing}(f)}
{H_{\{a\}}(f)H_{\{b\}}(f)}.
$$

An independent cascade gives $E_{ab}=1$. A repeatable deviation shows that adding filter dB curves misses something. Measure at low drive, align delays and exclude bins below the noise floor. A practical upgrade is one fitted stable section per switch combination for each end of the spectrum. There are only seven nonempty masks per end. If the low and high banks also load one another, test all 64 joint responses.

## 8. A discrete common-emitter amplifier with emitter degeneration

The goal is to couple operating level, device curvature, local feedback and finite voltage swing. A full transistor model would need bias networks, transistor types, temperature, source impedance, junction capacitances, Early effect and collector load lines. Here a forward-active junction equation provides the current and a separate smooth limit approximates collector headroom.

### 8.1 Derive the normalized current equation

Take $I_C\approx I_S\exp(V_{BE}/V_T)$ with $V_T=k_BT/q_e$, approximately 25.85 mV at 300 K. The incremental transconductance at idle is $g_m=I_Q/V_T$. With large current gain, $I_E\approx I_C$. A base perturbation $\alpha x$ relative to bias must supply both the junction voltage change and the emitter resistor drop.

$$
\alpha x=V_T\ln(I_C/I_Q)+R_E(I_C-I_Q).
$$

Let $t=I_C/I_Q$, $p=R_E I_Q/V_T$, $k=\alpha/V_T$ and $d=kx$. The equation becomes

$$
\ln t+p(t-1)=d,\qquad \frac{dt}{dx}=\frac{kt}{1+pt}.
$$

For a physical example with $I_Q=1$ mA and $p=3$, $R_E\approx77.55$ Ω. The prototype's $k=0.42$ per model volt corresponds to $\alpha\approx0.01086$ at that temperature. This includes attenuation between the model's voltage reference and the effective base drive.

The small-signal loaded voltage gain before normalization is approximately

$$
A_v=-\frac{\alpha g_m(R_C\parallel R_L)}{1+g_mR_E}.
$$

With finite transistor current gain $\beta_F$, the emitter current is approximately $I_C(1+1/\beta_F)$. Use this factor in $p$ and add base current loading when a physical source impedance is known.

### 8.2 Solve for log current

Newton iteration on raw current can propose negative values. Set $u=\ln t$ so $t=\exp u$ stays positive for representable operating points. Solve

$$
R(u)=u+p(e^u-1)-d,\qquad
u_{j+1}=u_j-\frac{R(u_j)}{1+pe^{u_j}}.
$$

For positive $d$ choose $u_0=\ln(1+d/p)$. This makes the resistor drop equal to $d$ and gives $R(u_0)=u_0\ge0$. For negative $d$ use $u_0=d/(1+p)$. Since $e^u\ge1+u$, the residual is again nonnegative. The residual is increasing and convex. Both starting points approach the root from above. The code stops below $10^{-13}$ absolute residual or after ten updates. The selected $p$ values are strictly positive.

This is a static current solve. Iteration caps bound callback work. They do not guarantee accuracy for arbitrary out-of-range samples. For a production build collect residual and iteration statistics under large input, silence and extreme EQ settings.

### 8.3 Approximate collector swing

For positive compression parameter $c$ use the normalized collector law

$$
C(x)=-\frac{1+p}{k}\frac{(t-1)(1+c)}{t+c}.
$$

At idle $C(0)=0$ and $C'(0)=-1$. The minus sign is the common-emitter inversion. At cutoff $t\to0$ the output approaches $(1+p)(1+c)/(kc)$. As current grows indefinitely it approaches $-(1+p)(1+c)/k$. These are unequal asymptotes. This expression is a smooth approximation to limited collector swing. It omits the reverse junction current and charge storage of a BJT in deep saturation.

| Stage | $p$ | $k$ per volt | $c$ | Positive limit | Negative limit |
|---|---:|---:|---:|---:|---:|
| After shelves | 3 | 0.42 | 10 | +10.48 V | −104.76 V |
| After mids | 2 | 0.39 | 9 | +8.55 V | −76.92 V |

These are model coordinates, far from a measured supply rail. The large negative asymptotes leave most practical compression to cutoff and degeneration. For a known available negative headroom $H_-$, choose $c=kH_-/(1+p)-1$ where positive, then check the implied positive headroom. Independent physical limits require a richer load line.

Each stage feeds a 3 Hz first-order high-pass using the same prewarped one-pole equation. That removes rectified DC and introduces low-frequency phase. Disabling `color` bypasses both stages and both coupling sections. Two inversions restore the original polarity. The independent `invert` flag acts at the final trim.

## 9. Predict the second harmonic before running a test

Let $a=1+p$ and $z=t-1$. Expanding the junction equation around idle,

$$
d=az-z^2/2+z^3/3+\cdots,\qquad
z=\frac d a+\frac{d^2}{2a^3}+O(d^3).
$$

Substitute into the collector law and retain the quadratic term.

$$
C_i(x)=-x-b_ix^2+O(x^3),\qquad
b_i=k_i\left[\frac1{2a_i^2}-\frac1{a_i(1+c_i)}\right].
$$

With flat filters and ignoring coupling at midband, $C_2(C_1(x))=x+(b_1-b_2)x^2+O(x^3)$. Here $b_1\approx0.003580$ and $b_2\approx0.008667$ per volt. For a sine of peak $P$, $\sin^2\theta=(1-\cos2\theta)/2$, giving

$$
20\log_{10}(H_2/H_1)\approx20\log_{10}(|b_1-b_2|P/2).
$$

At $P=2$ V, the leading-order estimate is **−45.87 dBc**. The complete 1 kHz render gives **−45.71 dBc**. The difference includes higher-order terms and coupling. Changing the midrange EQ modifies the first amplifier's harmonic at $2f$ and the second amplifier's excitation at $f$ by different amounts.

For a midrange transfer $M$ and ignoring DC blocking, a cosine of peak $P$ at the first amplifier gives a second-harmonic phasor approximately

$$
Y_2\approx\frac{P^2}{2}\left[b_1 M(2f)-b_2 M(f)^2\right].
$$

The square is complex. Both phase and magnitude affect cancellation. Boosting a frequency can reduce a harmonic if it aligns the two contributions. This is a reason to preserve the intermediate gain stage in the render graph.


## 10. Measure the interactions

### 10.1 Idle selector experiment

Set the high mid to 3 kHz and +12 dB. Center the other three faders, leave both cut banks off, disable color and enable baseline loading. Render an impulse at the 192 kHz internal rate. These are the observed magnitudes in dB.

| Lower-mid selector at 0 dB | Probe 2 kHz | Probe 3 kHz | Probe 4 kHz |
|---:|---:|---:|---:|
| 250 Hz | 5.68192 | 11.99254 | 7.61005 |
| 500 Hz | 5.52383 | 11.96928 | 7.61180 |
| 1 kHz | 4.93277 | 11.86161 | 7.57689 |
| 2 kHz | 3.77713 | 11.15665 | 7.27981 |

The largest change in this table occurs on the lower shoulder. Measuring only the active band's center misses more than a decibel of the selector effect at 2 kHz. For hardware fitting capture the whole curve. The sign and size of the change are predictions of the chosen admittance model.

### 10.2 Four-band example

Use the following static configuration. The appendix calls it `demo()`. The first three response columns below have both cut banks disengaged. In the last column enable the 25 and 50 Hz high-pass buttons plus the 9 and 15 kHz low-pass buttons, with the 18 dB/oct HP profile. Color stays off.

| Band | Selector | Fader |
|---|---:|---:|
| Low shelf | 150 Hz | +6 dB |
| Lower mid | 2 kHz | +9 dB |
| Upper mid | 3 kHz | −6 dB |
| High shelf | 8 kHz | +5 dB |

For the isolated sum keep all selectors fixed. Set three faders to zero, measure the fourth, and repeat for all four. This preserves the idle loading in each isolated measurement. The residual compares simultaneous use with the sum of those four responses. A dash means the stacked probe was omitted.

| Probe Hz | Coupled dB | Isolated sum dB | Residual dB | With cuts dB |
|---:|---:|---:|---:|---:|
| 50 | 5.36616 | 5.36809 | −0.00193 | 2.2885 |
| 150 | 3.01443 | 3.02922 | −0.01478 | 3.0084 |
| 500 | 0.98415 | 1.02904 | −0.04488 | — |
| 1,000 | 2.29054 | 2.33676 | −0.04622 | 2.2898 |
| 1,500 | 5.02739 | 5.13003 | −0.10263 | — |
| 2,000 | 7.05058 | 6.86990 | +0.18068 | 7.0390 |
| 2,500 | 2.22485 | 2.30830 | −0.08345 | 2.1967 |
| 3,000 | −1.78529 | −1.46551 | −0.31978 | −1.8436 |
| 4,000 | −0.25177 | −0.28384 | +0.03207 | — |
| 8,000 | 2.46909 | 2.48368 | −0.01459 | 0.0533 |
| 12,000 | 3.46078 | 3.47014 | −0.00935 | −4.2601 |
| 16,000 | 4.00849 | 4.01424 | −0.00575 | −10.2886 |

The shelf boost and stacked low-pass filters nearly cancel at 8 kHz. At 16 kHz the same configuration attenuates by more than 10 dB. This is a useful starting point for shaping the presence of a synth or guitar while reducing very high frequencies. Compare at matched loudness and use final trim to preserve headroom.

### 10.3 Independent response calculation

The appendix contains two evaluation paths. `measure` transforms an impulse from the sample-by-sample circuit. `oracle` computes the response directly without reading the filter coefficients or state. Both use a 48 kHz host reference. The oracle is for the linear core, excluding the rate-conversion filters.

At probe frequency $f$ define $\rho_i=W(f)/W(f_i)$. Use $X_i=D_i\rho_i$ for the low shelf, $-D_i/\rho_i$ for the high shelf and $Q_iD_i(\rho_i-1/\rho_i)$ for a mid. Then

$$
B_i=\frac{1-jX_i}{1+X_i^2},\qquad
N=1+\sum_i n_i B_i,\qquad D_f=1+\sum_i d_i B_i.
$$

For each pair add $10\log_{10}(|N|^2/|D_f|^2)$ to the filter and trim dB. To display phase compute $\arg N-\arg D_f$ and add the cut-filter phases. The magnitude oracle omits polarity because it has unit magnitude. For DC use analytic limits to avoid division by zero.

The impulse method computes

$$
H_N(f)=\sum_{n=0}^{N-1}h[n]e^{-j2\pi fn/F}.
$$

A 125 ms window initially missed the combined-filter check at 2.5 kHz by roughly $1.24\times10^{-6}$ dB. The 25 Hz HP tail had been truncated. The final tests use 500 ms whenever any HP button is active or the probe is below 200 Hz. The combined and idle-selector checks pass at $10^{-6}$ dB tolerance. This is numerical agreement between implementations. It conveys no comparable accuracy against hardware.

## 11. Harmonic measurements and gain staging

Let the input peak be 0.5 and the drive control be $d$ dB. The reference maps normalized samples to model volts by $D=4\cdot10^{d/20}$. Output trim applies $10^{t/20}/D$ with optional polarity reversal. The reciprocal compensates the small-signal gain change. It cannot restore peaks lost to compression.

The probe renders 60,000 frames at 48 kHz, discards one second and analyzes the last 12,000 samples. The 1 kHz stimulus completes exactly 250 cycles in the analysis window. For input peak $P_x$,

$$
A_k=\frac2N\left|\sum_n y[n]e^{-j2\pi kfn/F_s}\right|,\qquad
G=20\log_{10}(A_1/P_x),\qquad H_k=20\log_{10}(A_k/A_1).
$$

| Drive | First-stage input peak | Fundamental gain | H2 dBc | H3 dBc |
|---:|---:|---:|---:|---:|
| 0 dB | 2.00 V | −0.0546 dB | −45.71 | −53.38 |
| +6 dB | 3.99 V | −0.2185 dB | −39.30 | −41.23 |
| +12 dB | 7.96 V | −0.8770 dB | −32.70 | −28.84 |
| +18 dB | 15.89 V | −3.1222 dB | −35.60 | −17.48 |

All faders are flat. At the highest drive H2 falls relative to the preceding row while H3 increases strongly. The quadratic approximation has left its useful region. Do not map a saturation knob directly to a requested H2 reading. The high-drive settings are stress probes and the model's harmonic levels have not been matched to a physical unit.

### Tests worth adding before release

1. **Intermodulation.** Drive 2 and 3 kHz simultaneously. Measure 1 and 5 kHz from second-order mixing and the 1 and 4 kHz third-order difference products. Because 1 kHz is shared, repeat with 1.9 and 3.1 kHz to separate the products.
2. **Shelf and amplifier order.** Match fundamental level while changing the low shelf and input drive. Compare H2 and H3. Repeat with the shelf placed after the first stage in an experimental build. The difference constrains where the nonlinearity belongs.
3. **Alias rejection.** Sweep a high-frequency sine at several drive settings. Compare time-aligned output to a substantially higher-rate reference with a common analysis low-pass. Track aliases folded into the audible band separately from intended harmonics.
4. **Recovery.** Follow a loud bass burst with a quiet midrange probe. Compare DC return and transient gain against the static junction model. Slow level recovery beyond the two coupling poles suggests bias or supply memory.

## 12. Rate conversion and callback budget

Both pairs, transistor stages and switched filters run inside one 4× island. This allows a 15 kHz resonance or cutoff to be evaluated away from the internal Nyquist limit. It also raises the frequency at which nonlinear products fold. Oversampling cannot guarantee an alias-free result at arbitrary drive.

For $m=i-192$, $0\le i\le384$, construct the symmetric Blackman-windowed sinc

$$
w_m=0.42+0.5\cos(\pi m/192)+0.08\cos(2\pi m/192),\qquad
b_m=w_m\frac{\sin(\pi m/4)}{\pi m},\qquad b_0=1/4.
$$

Normalize $h_i=b_{i-192}/\sum_m b_m$. For phase $p$ evaluate $4\sum_j h_{4j+p}x[n-j]$ using existing coefficients. The factor four restores the zero-insertion loss. The decimator uses phase zero and adds symmetric input pairs before multiplying by each coefficient.

Each FIR contributes 192 internal samples of group delay. Together they give **96 host frames** at all supported rates, or 2 ms at 48 kHz. The modeled filters add frequency-dependent phase. Publish the fixed delay to Relay. For a transparent hard bypass delay the dry input separately by 96 frames. The FIR pair has a finite transition band at host Nyquist, so a flat processed path will not null perfectly against that delay near Nyquist.

| Quantity | Reference build |
|---|---:|
| Plan size | 3,800 bytes |
| Stereo history | 8,224 bytes |
| Interpolator coefficient products per channel per host sample | 385 |
| Decimator coefficient products per channel per host sample | 193 |
| FIR products per second at 48 kHz stereo | 55,488,000 |
| BJT current solves per second with color on at 48 kHz stereo | 768,000 |

Those counts exclude state updates and the variable number of exponential evaluations. They are not wall-clock benchmarks. For a 64-frame block at 48 kHz, the entire graph has 1.333 ms. Instrument the maximum and high percentiles with many instances, all cuts enabled, simultaneous control changes and near-silent tails.

### Optimization order

- Share the immutable FIR table across plans using a lifetime controlled by the graph. Store the interpolation phases contiguously and use mirrored history to reduce modulo operations.
- Compile selected HP and LP sections into compact arrays. The reference executes identity sections for disabled buttons. Remove only those that cannot retain relevant state during a transition.
- Keep the two idle-loaded branches in each active pair. Cache denominator reciprocals as the reference already does.
- Profile the log-current solver. A monotone table of the exact normalized stage response plus a bounded analytic fallback is an option. Verify the residual, derivatives, harmonic spectrum and extreme inputs before shipping it.
- Vectorize across independent lanes or instances. Do not vectorize successive samples through recursive filters without transforming the recurrence. Retain f64 where pole cancellation and long tails matter.

## 13. Connect the prototype to Relay

The following separate host sketch initializes the four-band example with both cut stacks. It enables the transistor stages for listening. Set `color=false` and `trim_db=0` to reproduce the linear stacked column of section 10, allowing for rate-conversion response at the host output.

```zig host-example
const ar = @import("relay_ar.zig");

pub const Node = struct {
    plan: ar.Plan,
    state: ar.Stereo = .{},

    pub fn init(rate: f64) !Node {
        return .{ .plan = try ar.Plan.prepare(rate, .{
            .slot = .{ 3, 3, 0, 0 },
            .db_gain = .{ 6, 9, -6, 5 },
            .hp_mask = 3,
            .lp_mask = 5,
            .drive_db = -6,
            .trim_db = -8,
        }) };
    }

    pub fn render(self: *Node, left: []f32, right: []f32) bool {
        return self.state.process(&self.plan, f32, left, right);
    }
};
```

Use equal-length nonoverlapping planar buffers of f32 or f64. A length mismatch returns false before processing. The loop performs no heap allocation or locking. Prepare on a control thread and publish a fully initialized plan. Give each state object one rendering owner. Preserve state across short blocks. Validate nonfinite audio upstream and reset affected histories if a fault reaches recursive state. Sample rates from 44.1 through 192 kHz are accepted. Drive is bounded from −24 to +18 dB, trim from −60 to +12 dB.

### Automation and state changes

The module implements static plans. For sample-offset events split the block at the event and switch to an already prepared transition. A frequency or filter-button change can make the old transposed state inconsistent with its new coefficients. For a robust first implementation, preallocate two complete lanes per channel, warm the incoming plan with recent audio and crossfade time-aligned outputs.

$$
\lambda(u)=\tfrac12(1-\cos\pi u),\qquad y=(1-\lambda)y_A+\lambda y_B,\quad 0\le u\le1.
$$

Start with a 15–30 ms fade. The 3 Hz coupling time constant is approximately 53 ms. Several time constants of history may be needed to initialize a replacement path. Pre-roll on a worker with bounded history, synchronize the handoff and avoid rendering an entire history buffer in one callback. Retire the old plan once the audio thread has released it. For repeated events coalesce pending edits while maintaining final control values.

For continuous fader rides smooth the signed dB target and recalculate all dependent weights, branch Q and reciprocal together. Never interpolate the numerator alone. Reversal through zero must retain the idle load. With drive automation compute the input factor and inverse output compensation from the same interpolated value. Dynamic smoothing, crossfades, event queues and plugin-format bindings are host extensions.

## 14. Calibrate the circuit against a specific channel

1. **Choose the reference.** Record console or rack revision, channel, output load, converter reference, sample rate and all switch states. Establish voltage with $V_{\rm rms}=0.775\,10^{L_{\rm dBu}/20}$ and $V_p=\sqrt2V_{\rm rms}$ for a sine. Replace the 4 V model scale only after calibration.
2. **Remove the fixture.** Capture loopback, flat engaged and bypass sweeps. Align delays and polarity. Divide complex spectra by a reliable neutral reference, excluding low-SNR bins.
3. **Fit the two bells.** Record every selector at ±3, ±6, ±12 and ±15 dB. For each active bell record all four positions of its flat neighbor. Fit center and width from the active region, then fit idle loading from differences between selector positions.
4. **Fit shelves and masks.** Capture low and high shelves separately and together. Check whether the panel frequency corresponds to a midpoint or another reference. Measure all 64 switch combinations. Use the residual of section 7 to decide whether to replace the cascade with fitted combination filters.
5. **Locate the active stages.** Compare harmonic phase and amplitude across drive with the EQ flat, then with selective boost or cut. Use two-tone tests to distinguish distortion created upstream from distortion created downstream. External recordings generally cannot identify individual transistor part numbers or unique internal bias points.
6. **Validate held-out combinations.** Keep adjacent 2 and 3 kHz settings, opposite fader directions, switch stacks and high-drive bursts out of the fitting data. Report worst-case and RMS errors separately.

For measured complex response $D_{sf}$ and simulated response $H_{sf}(\theta)$, one low-level loss is

$$
J(\theta)=\sum_{s,f}w_{sf}\left[(20\log_{10}|H_{sf}/D_{sf}|)^2+
\lambda_\phi \arg(H_{sf}D_{sf}^*)^2\right]
+\lambda_p\lVert\theta-\theta_0\rVert^2.
$$

Use positive parameters for R, L, C and damping, phase in radians and repeatability-based weights. Estimate nonlinear parameters only after the linear curves are stable. A frequency sweep identifies $LC$ and the effective damping well, while absolute impedance scaling remains ambiguous. Scaling $R$ and $L$ by the same factor and dividing $C$ by it preserves both $f_0$ and $Q_b$. Additional impedance data is needed to claim component values.

## 15. Reproduce the build and tests

Save the Markdown under its supplied filename. Extract only the plain Zig fence. The host sketch has a separate tag.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' Relay_Trident_A_Range_Inductor_EQ_Discrete_Transistors_Filter_Interaction.md > relay_ar.zig
zig fmt --check relay_ar.zig
zig test relay_ar.zig
zig test relay_ar.zig -O ReleaseSafe
```

The 12 tests passed in Debug and ReleaseSafe with Zig 0.14.1. The test suite covers stereo isolation and partitioning, fixed latency, all 16 isolated frequency targets in both gain directions, idle loading, sign reversal, all 64 masks in each slope profile, log-current residuals, harmonic probes, invalid settings, rate stress, complex-response verification and all 256 neutral selector combinations with polarity reversal.

The harmonic test prints diagnostic values and checks finiteness. It does not enforce exact last-digit reproduction across CPUs. The static processor is a tested reference for development. Hardware matching, alias rejection targets, automated transitions and worst-case callback capacity remain to be verified before release.

## Appendix | Native Zig processor and executable tests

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

pub const hz = [4][4]u16{
    .{ 50, 80, 100, 150 }, .{ 250, 500, 1000, 2000 }, .{ 3000, 5000, 7000, 9000 }, .{ 8000, 10000, 12000, 15000 },
};
pub const hp = [3]f64{ 25, 50, 100 };
pub const lp = [3]f64{ 9000, 12000, 15000 };
pub const Settings = struct {
    slot: [4]u8 = .{ 2, 2, 1, 1 },
    db_gain: [4]f64 = @splat(0),
    hp_mask: u3 = 0,
    lp_mask: u3 = 0,
    hp18: bool = true,
    idle_loading: bool = true,
    color: bool = true,
    invert: bool = false,
    drive_db: f64 = 0,
    trim_db: f64 = 0,
};
const Coef = struct {
    b0: f64 = 1,
    b1: f64 = 0,
    b2: f64 = 0,
    a1: f64 = 0,
    a2: f64 = 0,
    fn one(k: f64, high: bool) Coef {
        const b = if (high) k / (1 + k) else 1 / (1 + k);
        return .{ .b0 = b, .b1 = if (high) -b else b, .a1 = (1 - k) / (1 + k) };
    }
    fn two(k: f64, q: f64, kind: enum { bp, hp2, lp2 }) Coef {
        const d = 1 + k / q + k * k;
        const b = switch (kind) {
            .bp => k / q / d,
            .hp2 => k * k / d,
            .lp2 => 1 / d,
        };
        return .{ .b0 = b, .b1 = switch (kind) {
            .bp => 0,
            .hp2 => -2 * b,
            .lp2 => 2 * b,
        }, .b2 = if (kind == .bp) -b else b, .a1 = 2 * (1 - k * k) / d, .a2 = (1 - k / q + k * k) / d };
    }
};
const Mem = struct {
    u: f64 = 0,
    v: f64 = 0,
    fn run(s: *Mem, c: Coef, x: f64) f64 {
        const y = c.b0 * x + s.u;
        s.u = c.b1 * x - c.a1 * y + s.v;
        s.v = c.b2 * x - c.a2 * y;
        return y;
    }
};
const Pair = struct {
    b: [2]Coef,
    d: [2]f64,
    delta: [2]f64,
    inv: f64,
    fn make(c: Settings, fs: f64, mid: bool) Pair {
        var s: Pair = undefined;
        const idx = if (mid) [2]usize{ 1, 2 } else [2]usize{ 0, 3 };
        const load: f64 = if (!c.idle_loading) 0 else if (mid) 0.55 else 0.35;
        var den: f64 = 1;
        for (idx, 0..) |i, j| {
            const f = real(hz[i][c.slot[i]]);
            const k = 1 / @tan(pi * f / fs);
            const g = c.db_gain[i];
            const m = lin(@abs(g));
            const t = (1 + load) * (m - 1);
            const q: f64 = if (j == 0) 1.05 else 1.25;
            s.b[j] = if (mid) Coef.two(k, q * (1 + load) * @sqrt(m), .bp) else Coef.one(if (j == 0) k * (1 + load) * @sqrt(m) else k / ((1 + load) * @sqrt(m)), j == 1);
            s.d[j] = load + if (g < 0) t else 0;
            s.delta[j] = if (g < 0) -t else t;
            den += s.d[j] * s.b[j].b0;
        }
        s.inv = 1 / den;
        return s;
    }
};
const PairState = struct {
    m: [2]Mem = @splat(.{}),
    fn run(s: *PairState, p: *const Pair, x: f64) f64 {
        const e = (x - p.d[0] * s.m[0].u - p.d[1] * s.m[1].u) * p.inv;
        var y = x;
        for (&s.m, 0..) |*t, j| y += p.delta[j] * t.run(p.b[j], e);
        return y;
    }
};
fn junction(d: f64, p: f64) f64 {
    var u = if (d > 0) @log(1 + d / p) else d / (1 + p);
    for (0..10) |_| {
        const t = @exp(u);
        const e = u + p * (t - 1) - d;
        if (@abs(e) < 1e-13) break;
        u -= e / (1 + p * t);
    }
    return @exp(u);
}
fn ce(x: f64, p: f64, k: f64, c: f64) f64 {
    const t = junction(k * x, p);
    return -(1 + p) / k * (t - 1) * (1 + c) / (t + c);
}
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
    shelves: Pair,
    mids: Pair,
    highpass: [6]Coef,
    lowpass: [3]Coef,
    dc: Coef,
    h: [taps]f64,
    drive: f64,
    trim: f64,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!valid(rate, 44100, 192000)) return error.Rate;
        if (!valid(c.drive_db, -24, 18) or !valid(c.trim_db, -60, 12)) return error.Level;
        for (c.slot, c.db_gain) |i, g| if (i >= 4 or !valid(g, -15, 15)) return error.Control;
        const fs = rate * up;
        var hi: [6]Coef = @splat(.{});
        var lo: [3]Coef = @splat(.{});
        for (0..3) |j| {
            const bit = @as(u3, 1) << @intCast(j);
            if (c.hp_mask & bit != 0) {
                const k = 1 / @tan(pi * hp[j] / fs);
                if (c.hp18) hi[2 * j] = Coef.one(k, true);
                hi[2 * j + 1] = Coef.two(k, if (c.hp18) 1 else @sqrt(0.5), .hp2);
            }
            if (c.lp_mask & bit != 0) lo[j] = Coef.two(1 / @tan(pi * lp[j] / fs), @sqrt(0.5), .lp2);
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
        return .{ .c = c, .shelves = Pair.make(c, fs, false), .mids = Pair.make(c, fs, true), .highpass = hi, .lowpass = lo, .dc = Coef.one(1 / @tan(3 * pi / fs), true), .h = h, .drive = drive, .trim = (if (c.invert) -lin(c.trim_db) else lin(c.trim_db)) / drive };
    }
};
const Lane = struct {
    src: Ring(latency + 1) = .{},
    down: Ring(taps) = .{},
    shelves: PairState = .{},
    mids: PairState = .{},
    hi: [6]Mem = @splat(.{}),
    lo: [3]Mem = @splat(.{}),
    dc: [2]Mem = @splat(.{}),
    fn core(s: *Lane, p: *const Plan, x: f64) f64 {
        var y = x * p.drive;
        for (&s.hi, p.highpass) |*t, b| y = t.run(b, y);
        y = s.shelves.run(&p.shelves, y);
        if (p.c.color) y = s.dc[0].run(p.dc, ce(y, 3, 0.42, 10));
        y = s.mids.run(&p.mids, y);
        if (p.c.color) y = s.dc[1].run(p.dc, ce(y, 2, 0.39, 9));
        for (&s.lo, p.lowpass) |*t, b| y = t.run(b, y);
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
const clean = Settings{ .color = false };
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
    return .{ .slot = .{ 3, 3, 0, 0 }, .db_gain = .{ 6, 9, -6, 5 }, .color = false };
}
fn measure(c: Settings, f: f64) !f64 {
    const p = try Plan.prepare(48000, c);
    var s = Lane{};
    var a: f64 = 0;
    var b: f64 = 0;
    const n: usize = if (f < 200 or c.hp_mask != 0) 96000 else 24000;
    for (0..n) |i| {
        const y = s.core(&p, if (i == 0) 1 else 0);
        const w = 2 * pi * f * real(i) / 192000;
        a += y * @cos(w);
        b -= y * @sin(w);
    }
    return db(@sqrt(a * a + b * b));
}
test "isolated targets and gain reversal" {
    for (hz, 0..) |row, i| for (row, 0..) |f, j| {
        var c = clean;
        c.idle_loading = false;
        c.slot[i] = @intCast(j);
        c.db_gain[i] = 12;
        const target: f64 = if (i == 0 or i == 3) 6 else 12;
        try near(target, try measure(c, real(f)), 1e-6);
        c.db_gain[i] = -12;
        try near(-target, try measure(c, real(f)), 1e-6);
    };
}
test "idle selector" {
    var c = clean;
    c.db_gain[2] = 12;
    c.slot[2] = 0;
    for (0..4) |i| {
        c.slot[1] = @intCast(i);
        const m = try measure(c, 3000);
        std.debug.print("idle {} {d:.5} {d:.5} {d:.5}\n", .{ hz[1][i], try measure(c, 2000), m, try measure(c, 4000) });
        if (i == 3) try T.expect(m < 11.5);
    }
}
test "four bands and sign reversal" {
    const c = demo();
    var inv = c;
    for (&inv.db_gain) |*g| g.* = -g.*;
    for ([_]f64{ 50, 150, 500, 1000, 1500, 2000, 2500, 3000, 4000, 8000, 12000, 16000 }) |f| {
        const y = try measure(c, f);
        try near(-y, try measure(inv, f), 1e-6);
        var sum: f64 = 0;
        for (c.db_gain, 0..) |g, i| {
            var solo = c;
            solo.db_gain = @splat(0);
            solo.db_gain[i] = g;
            sum += try measure(solo, f);
        }
        std.debug.print("{d:.0} {d:.5} {d:.5} {d:.5}\n", .{ f, y, sum, y - sum });
        if (f == 2500) try near(y, (try probe(c, f, 0.1))[0], 0.0002);
    }
}
fn cuts(c: Settings, f: f64) f64 {
    var y: f64 = 0;
    const w = @tan(pi * f / 192000);
    for (0..3) |j| {
        const bit = @as(u3, 1) << @intCast(j);
        if (c.hp_mask & bit != 0) y -= 10 * @log10(1 + std.math.pow(f64, @tan(pi * hp[j] / 192000) / w, if (c.hp18) 6 else 4));
        if (c.lp_mask & bit != 0) y -= 10 * @log10(1 + std.math.pow(f64, w / @tan(pi * lp[j] / 192000), 4));
    }
    return y;
}
test "64 switch masks in both slope profiles" {
    for ([_]bool{ false, true }) |profile| for (0..64) |mask| {
        var c = clean;
        c.hp18 = profile;
        c.hp_mask = @truncate(mask);
        c.lp_mask = @intCast(mask >> 3);
        for ([_]f64{ 80, 12000 }) |f| try near(cuts(c, f), try measure(c, f), 1e-5);
    };
}
test "BJT solve and small signal" {
    for ([_]f64{ 2, 3 }) |p| for ([_]f64{ -80, -5, -1, 0, 1, 5, 80 }) |d| {
        const t = junction(d, p);
        try near(d, @log(t) + p * (t - 1), 1e-10);
    };
    const h = 1e-4;
    try near(-1, (ce(h, 3, 0.42, 10) - ce(-h, 3, 0.42, 10)) / (2 * h), 1e-8);
}
test "harmonic probes" {
    for ([_]f64{ 0, 6, 12, 18 }) |d| {
        const m = try probe(.{ .drive_db = d }, 1000, 0.5);
        std.debug.print("drive {d:.0} {d:.4} {d:.2} {d:.2}\n", .{ d, m[0], m[1], m[2] });
        try T.expect(std.math.isFinite(m[2]));
    }
}
test "bad settings" {
    try T.expectError(error.Control, Plan.prepare(48000, .{ .slot = .{ 0, 4, 1, 2 } }));
    try T.expectError(error.Rate, Plan.prepare(22050, clean));
    try T.expectError(error.Level, Plan.prepare(48000, .{ .trim_db = std.math.nan(f64) }));
}
test "stress" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .hp_mask = 7, .lp_mask = 7, .db_gain = @splat(15), .drive_db = 18 });
        var s = Lane{};
        for (0..12000) |j| try T.expect(std.math.isFinite(s.tick(&p, @sin(0.17 * real(j)))));
    }
}
// Frequency-domain reference, 48 kHz host, color disabled.
fn oracle(c: Settings, f: f64) f64 {
    var total = cuts(c, f) + c.trim_db;
    for ([2][2]usize{ .{ 0, 3 }, .{ 1, 2 } }, 0..) |indices, group| {
        const l: f64 = if (!c.idle_loading) 0 else if (group == 0) 0.35 else 0.55;
        var nr: f64 = 1;
        var ni: f64 = 0;
        var dr: f64 = 1;
        var di: f64 = 0;
        for (indices) |j| {
            const f0 = real(hz[j][c.slot[j]]);
            const r = @tan(pi * f / 192000) / @tan(pi * f0 / 192000);
            const g = c.db_gain[j];
            const n = (1 + l) * lin(@max(g, 0)) - 1;
            const d = (1 + l) * lin(@max(-g, 0)) - 1;
            const w = @sqrt((1 + n) * (1 + d));
            const x = w * switch (j) {
                0 => r,
                1 => 1.05 * (r - 1 / r),
                2 => 1.25 * (r - 1 / r),
                else => -1 / r,
            };
            nr += n / (1 + x * x);
            ni -= n * x / (1 + x * x);
            dr += d / (1 + x * x);
            di -= d * x / (1 + x * x);
        }
        total += 10 * @log10((nr * nr + ni * ni) / (dr * dr + di * di));
    }
    return total;
}
test "complex admittance cross-check" {
    var c = demo();
    c.hp_mask = 3;
    c.lp_mask = 5;
    for ([_]f64{ 50, 150, 1000, 2000, 2500, 3000, 8000, 12000, 16000 }) |f| {
        try near(oracle(c, f), try measure(c, f), 1e-6);
        std.debug.print("stack {d:.0} {d:.4}\n", .{ f, oracle(c, f) });
    }
    c = clean;
    c.db_gain[2] = 12;
    c.slot[2] = 0;
    for (0..4) |i| {
        c.slot[1] = @intCast(i);
        try near(oracle(c, 2000), try measure(c, 2000), 1e-6);
    }
}
test "neutral selectors and polarity" {
    var c = clean;
    c.invert = true;
    for (0..256) |j| {
        for (&c.slot, 0..) |*v, i| v.* = @intCast((j >> @intCast(2 * i)) & 3);
        const p = try Plan.prepare(48000, c);
        var s = Lane{};
        for (0..32) |i| {
            const x = @sin(real(i));
            try near(-x, s.core(&p, x), 1e-13);
        }
    }
}
```
