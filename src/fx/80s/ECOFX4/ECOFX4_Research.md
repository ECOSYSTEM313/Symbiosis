# ECOFX 4 · Four paths and two return points

[Program guide](README.md) · [Zig DSP](ecofx.zig) · [JSON programs](presets/)

A short delay feeds a flanger, and some of the flanger returns to the delay. Put the dry signal around both processors and listen to the initial attack. Then feed some dry sound into the flanger as well. The flanged attack arrives earlier and goes on to seed later echoes. Only one junction changed.

To hear this, render a short transient through two copies of [Return Path](presets/02_Return_Path.json). Set `ab` to `feedback1` in one and `feedback2` in the other. Keep `balance` at 0.58. Set `colour` and `feedback` to 0 to isolate the direct paths. Raise `feedback` to 0.46, listen again and restore `colour` to 1 to hear the input and output stages. Editing JSON affects the file renderer. The native device and four stereo CLAP examples use the compiled bank.

### Processing profiles

| JSON profile | Slots | `sources` | Input / output resistance | High-pass / low-pass targets | Example |
|---|---:|---|---|---|---|
| `four` | 4 | 1–5 | 1 MΩ / 2.6 kΩ | 2 Hz / 18 kHz | Glass Works |
| `plus` | 4 | 1–5 | 18.6 kΩ / 300 Ω | 2 Hz / 18 kHz | Return Path |
| `two` | 2 | 1 or 5 | No loading | 10 Hz / 15.5 kHz | Folded Room |
| `pro` | 2 | 1 | No loading | Bypass | Moving Walls |

All profiles run at the host rate and share 63 slot modes including bypass. The profiles constrain the number of slots, source layouts and optional input and output processing.

## 1. Four programmable paths

### 1.1 The 32 combinations

For a single stereo source, let $A,B,C,D$ operate on stereo vectors. Consider the subset where each pair runs in serial, parallel, feedback 1 or feedback 2, and the two resulting branches run in serial or parallel. This gives

$$4\cdot4\cdot2=32.$$

With `balance` at 1, the two feedback cases coincide, leaving $3\cdot3\cdot2=18$ routing diagrams in this subset. The full graph also allows split and mono routes or a feedback link around both pairs.

For a regular unit, define $U_i(x)=L_i[(1-m_i)x+m_i E_i(x)]$. Scalar $L_i$ is level and $m_i$ is wet fraction. The bypass kernel returns $x$. Its level remains active. With blend $w$, serial gives $U_B(U_A(x))$ and parallel gives $(1-w)U_A(x)+wU_B(x)$. The linear blend preserves gain for identical signals. With uncorrelated branches, center loses 3.01 dB of power relative to either branch alone.

### 1.2 The feedback paths

For a pair of slots, take the processed return from B before the final dry mix. Limit the return with $\tanh$ and delay it by one sample. Set $r[-1]=0$.

$$
u[n]=x[n]+\beta r[n-1],\qquad a[n]=L_A E_A(u[n]).
$$

$$
v[n]=\begin{cases}
a[n] & \text{feedback 1},\\
(1-w)x[n]+w a[n] & \text{feedback 2}.
\end{cases}
$$

$$
b[n]=L_B E_B(v[n]),\quad r[n]=\tanh(b[n]),\qquad
y[n]=(1-w)x[n]+w b[n].
$$

The individual wet trims are ignored at this junction. A and B receive depth trims in the Return Path plug-in. The final dry contribution is outside the loop, but the dry feed inserted upstream of B in mode 2 can influence later repeats. A direct test puts a fully delayed A before identity B and sets $w=0.5$. On the first sample of a unit impulse the two outputs are 0.5 and 0.75 respectively.

In a small-signal feedback 1 analysis with transfer $G(z)=A(z)B(z)$, the wet path is $G/(1-\beta z^{-1}G)$. A sufficient contraction condition for this linear loop is $|\beta|\|G\|_\infty<1$. Resonance or makeup gain can violate it even when $|\beta|<1$. Return saturation bounds the reinjected amplitude. It does not guarantee decay, protect hearing or prevent a sustained tone. Start at low feedback. Never map an uncontrolled host return back into a live input.

### 1.3 Seven routing choices

Set `ab` or `cd` to connect two slots. Set `join` to connect the two complete pairs. In the table, A and B stand for the first and second processor or pair.

| JSON link | Input to A | Input to B | Output |
|---|---|---|---|
| `serial` | Stereo | Output of A | B stereo |
| `feedback1` | Stereo plus returned B | Output of A | Blend of input and B |
| `feedback2` | Stereo plus returned B | Blend of input and A | Blend of input and B |
| `parallel` | Stereo | Stereo | Weighted stereo mix |
| `mono_parallel` | Stereo | Stereo | A mono left, B mono right |
| `split` | Duplicated L | Duplicated R | A mono left, B mono right |
| `mono_mix` | Duplicated L | Duplicated R | Weighted stereo mix |

With `mono_parallel`, a hard-left impulse can reach both outputs. With `split`, the right branch stays silent unless it generates sound. Each mono fold averages the two channels. Feedback between pairs leaves the routing within each pair intact.

### 1.4 Input and patch contract

A JSON file has four `patches` entries. Use `{}` for inactive C and D in a two-slot profile. With `sources` set to 1, stereo runs through the graph and channels 3–4 can supply a key. Layout 2 uses two stereo pairs, layout 3 one stereo pair plus two independent mono slots, and layout 4 four mono slots. Layout 5 reserves the rack for vocoding with voice on the left and carrier on the right. For dual mono on a two-slot profile, use `split`. The stereo CLAP examples have no external key input.

In layout 2 each pair receives the other pair as its key. Keyed expansion and ducking use this key even if it is silent. A normal compressor and gate use their own input. The renderer maps two signed modulation inputs through the slot depths `time_cv` and `wet_cv`.

$$
T'= \operatorname{clip}(T 2^{d_T c_T},0.0001,3.6),\qquad
m'=\operatorname{clip}(m+d_m c_m,0,1).
$$

The renderer holds each control constant for a render. Native trims and CLAP automation use smoothing with $\tau=15$ ms. Each sample uses $p\gets p+(1-e^{-1/(F_s\tau)})(p_*-p)$. The tank updates its decay gains as parameters change. See the [control guide](README.md) for native Motion CV and program-specific assignments.

## 2. Electrical and digital boundaries

### 2.1 Where circuit modeling helps

The `four` and `plus` profiles model resistive loading when `colour` is 1. The default `source_ohms` of 0 sets zero source resistance. A `load_ohms` value of 0 stands for an open load. Both defaults give unity loading gain.

$$
A_\mathrm{in}=\frac{R_\mathrm{in}}{R_s+R_\mathrm{in}},\qquad
A_\mathrm{out}=\frac{R_L}{R_\mathrm{out}+R_L}.
$$

With $R_s=150\ \Omega$ and $R_L=10$ kΩ the combined ideal losses are about −2.01 dB on the four profile and −0.33 dB on plus. These estimates assume the listed impedances are the relevant Thévenin equivalents and use a purely resistive termination.

A passive instrument pickup needs frequency-dependent loading. A series source $R_s+sL_s$ driving $R_\mathrm{in}$ and cable capacitance $C_c$ in parallel gives

$$
H(s)=\frac{R_\mathrm{in}}
{R_\mathrm{in}+R_s+s(L_s+R_sR_\mathrm{in}C_c)+s^2L_sR_\mathrm{in}C_c}.
$$

The denominator shows why changing the input can alter both resonance and damping. This extension is an equation for further identification. No pickup model is silently applied to line recordings.

### 2.2 Edge filters and conversion

All four profiles accept 8–384 kHz. With `colour` set to 1, `four`, `plus` and `two` apply the edge filters listed above and a 16-bit quantizer. The `pro` path remains transparent. Set `colour` to 0 to bypass both conversion and loading.

At each modeled boundary a coupling high-pass subtracts a tracked low-frequency voltage, a two-pole section limits high frequencies, and the top 10% of normalized range bends into a soft knee.

$$
d_n=d_{n-1}+(1-e^{-2\pi f_h/F_s})(x_n-d_{n-1}),\qquad h_n=x_n-d_n.
$$

$$
S(x)=\mathrm{sgn}(x)\begin{cases}|x|& |x|\le0.9\\0.9+0.1\tanh((|x|-0.9)/0.1)&|x|>0.9.\end{cases}
$$

$$Q_B(v)=\frac{\mathrm{round}\big(2^{B-1}\mathrm{clip}(v,-1,1-2^{1-B})\big)}{2^{B-1}}.$$

The input and output filters cascade. Each low-pass corner is limited to $0.44 F_s$, or 14.08 kHz at 32 kHz. The quantizer rounds without dither. Its 16-bit precision applies only at the boundaries. The core uses `f64` arithmetic with `f32` delay storage.

### 2.3 Digital filter kernel

A topology-preserving state-variable filter supplies low, band and high taps for the converters, EQ, distortion filters and vocoder. Set $g=\tan(\pi f_c/F_s)$ and $k=1/Q$. Trapezoidal capacitor integration gives

$$
h=\frac{x-(k+g)z_1-z_2}{1+g(k+g)},\quad b=z_1+gh,\quad \ell=z_2+gb,
$$

$$
z'_1=2b-z_1,\qquad z'_2=2\ell-z_2.
$$

The normalized band output is $kb$. A bell boost or cut uses $y=x+(10^{G/20}-1)kb$. At the design frequency the band is unity, so this construction has the requested center gain in the linear case. The stored EQ mode exposes one bell. Full parametric and octave EQ programs require multiple stages.

## 3. Reverberation as a changing acoustic system

### 3.1 What to preserve

Use input bandwidth, diffusion and early echoes to shape the attack independently of the late field. An eight-line feedback delay network combines return filtering, stereo cross-routing and detuning. The plate modes change the delay and reflection pattern within this network.

A lossless diffuser of length $M$ uses the recurrence

$$
v[n]=w[n-M],\quad y[n]=v[n]-a x[n],\quad w[n]=x[n]+a y[n].
$$

This yields $H(z)=(z^{-M}-a)/(1-a z^{-M})$. Magnitude is unity for $|a|<1$, while phase and transient shape change. Two such sections precede injection. A third independent all-pass sits in each late line. The definition control changes the all-pass coefficient, so echo density and decay time are coupled slightly. The model’s length and coefficient decisions are audible and replaceable.

### 3.2 Feedback geometry

Use $\mathbf H=\mathbf I-\frac{2}{8}\mathbf1\mathbf1^T$. For the eight filtered returns $v_i$ the implementation only needs a sum:

$$
u_i=v_i-\tfrac14\sum_{j=1}^8v_j,\qquad
\mathbf H^T\mathbf H=\mathbf I.
$$

The matrix alone preserves Euclidean energy. Each delay then receives stereo excitation with alternating signs plus attenuated return. Low-frequency decay uses a 310 Hz split:

$$
g_i=10^{-3N_i/(F_s T)},\quad
g_{i,L}=10^{-3N_i/(F_s T r_L)},\quad
f_i=g_i(u_i-\ell_i)+g_{i,L}\ell_i .
$$

The prototype sets $r_L=1.1$ by default. For $N=2400$, $F_s=48000$ and $T=2.4$ s, the nominal loop gain is approximately 0.866. This is the scalar gain for one isolated line. Interpolation, all-pass group delay, damping, split decay and coupling alter the observable slope. Tail length must be measured on the complete graph.

Detuning uses an independently phased read offset $d_i=0.00065 F_s\,D(1+\sin\phi_i)$. Increasing the offset shortens the effective delay, with the maximum excursion bounded far below the shortest line under the accepted parameter ranges. Fractional reads use linear interpolation. Its response at fraction $\alpha$ obeys

$$|H(e^{j\omega})|^2=1-4\alpha(1-\alpha)\sin^2(\omega/2).$$

This adds high-frequency loss, especially near a half-sample offset. The independent tone control remains important. Set detune to zero when measuring fixed modes. The two signed sends primary and secondary inject the predelayed source and the early pattern respectively. Negative values change cancellation in the recirculating field.

### 3.3 Early reflections and physical room model

Classic room and plate modes use six sparse taps. Their spans are 23, 36 and 47 ms for room, large room and hall, and 9 or 16 ms for the two plates. The 17 ms default predelay is additional. These times are original voicing choices. The Expert mode instead computes first-order reflections from six rectangular walls. Let $S$ be the source, $M_c$ the receiver, and $w$ a wall perpendicular to coordinate $k$ at $a$. Mirror the source along that axis:

$$
S'_{w,k}=2a-S_k,\qquad d_{w,c}=\|S'_w-M_c\|_2,\qquad
t_{w,c}=t_\mathrm{pre}+d_{w,c}/343.
$$

The implemented wall amplitude is $0.25L/d_{w,c}$ for base size $L=2+12\,\mathrm{depth}$ meters. The stereo receivers are separated by 0.18 m. The model uses a distinct input channel for each receiver and feeds its result into a cross-coupled late field. It omits wall-specific impedances, head shadow, air absorption and higher geometric orders. In this implementation 7.31% of integrated energy for the measured left-only Expert impulse reaches the right output. This is a signal-energy ratio and is distinct from analog I/O leakage.

### 3.4 Reverse, gated and nonlinear tails

A real-time reverse-shaped reverb can be causal. Place the largest tap weights late in the pattern while keeping every delay positive:

$$
y[n]=\sum_i a_i x[n-d_i],\qquad a_i=\frac{s_i w((i+1/2)/N)}{\sqrt N}.
$$

For 32 signed taps, $w(r)=r^2$ or $r^4$ gives the two rising shapes. Gated uses a flat plateau followed by a short fall. The three nonlinear shapes use a half sine, a triangle, or accented clusters. A small diffuse contribution remains unless depth is zero. These effects do not reverse an audio file. For a completely abrupt cutoff, turn depth to zero and use the dry/wet blend deliberately.

### 3.5 Impulse measurements

The [measurement script](measure.py) emits a single left-channel impulse at 0.25 peak, disables converter coloration, sets 48 kHz, wet 1, predelay 17 ms, decay 2.4 s and tone 6.8 kHz, then records five seconds of tail. It integrates both channels backward and fits straight lines to energy in dB. The table is a [saved measurement snapshot](response.csv).

$$
E[n]=\sum_{k=n}^{N-1}(L_k^2+R_k^2),\qquad
D[n]=10\log_{10}\frac{E[n]}{E[0]},\qquad
\widehat T_{60}=-60/\widehat m .
$$

For EDT, T20 and T30, the slope $\widehat m$ is fitted over 0 to −10, −5 to −25 and −5 to −35 dB respectively. Entries are extrapolated seconds. First arrival is the first nonzero PCM frame.

| Mode | First ms | EDT s | T20 s | T30 s | Right energy % |
|---|---:|---:|---:|---:|---:|
| room | 18.917 | 1.691 | 2.378 | 2.488 | 19.78 |
| large_room | 20.000 | 1.710 | 2.281 | 2.389 | 15.75 |
| hall | 20.917 | 1.680 | 2.249 | 2.331 | 14.77 |
| plate | 17.750 | 1.703 | 2.269 | 2.384 | 16.66 |
| large_plate | 18.333 | 1.659 | 2.238 | 2.314 | 14.70 |
| expert | 34.250 | 1.497 | 2.148 | 2.281 | 7.31 |
| ambience | 18.000 | 1.630 | 2.363 | 2.528 | 10.23 |

The gap between an early extrapolation and T30 describes a changing decay slope. The measured Hall T30 falls about 2.9% short of the command. Repeat across a range of levels, rates and detune phases before applying any per-mode time correction.


## 4. Modulated delay, chorus and pitch

The eight-voice chorus has four reads per side. ECOFX uses eight phase states. Their frequencies are slightly different and each obtains a new deterministic pseudorandom correction at its own wrap. Delay is continuous across a wrap even as the phase velocity changes.

$$
D_j(t)=10+2.1(j\bmod4)+7d\sin\phi_j\quad\text{ms}.
$$

Per-side returns average four reads. At spread zero each side writes the mono input, yet independent modulation still creates stereo variation. At spread one the input paths stay separate. With feedback crossfeed $c$, use

$$
R=\begin{bmatrix}1-c&c\\c&1-c\end{bmatrix}.
$$

Its mid and side eigenvalues are 1 and $1-2c$. At $c=0.5$ the side component is removed from regeneration. At $c=1$ side polarity alternates on each return. Two additional reads use regen_s in seconds and gain regen. ECOFX shares the delay memory for these reads. The validator checks $|\mathrm{fb}|+|\mathrm{regen}|\le1$. Equality can sustain energy.

For a moving read head $y(t)=x(t-D(t))$, the local pitch ratio is $1-\dot D(t)$. At rate 0.5 Hz and excursion 2 ms, the peak fractional shift is $2\pi(0.5)(0.002)=0.00628$, approximately 10.9 cents. This links the audible motion to two measurable parameters. A flanger mixes the moving path with dry signal. For fixed delay $D$ the positive-sum notches are at $(2k+1)/(2D)$. The phaser instead cascades six first-order all-pass sections and mixes their phase-rotated output with the original.

For pitch shifting target $r=2^{s/12}$ and span $W$, advance phase by $(1-r)/(F_sW)$. Use heads separated by half a cycle with complementary raised-cosine gains. Full pitch uses 68 ms, fast pitch 24 ms. Multi-pitch adds two slightly detuned copies. This time-domain method trades transient doubling against pitch ripple. It includes no formant preservation. For a pitch shift of zero, the second head still contributes delay. Use bypass for a null test.

The multitap block reads 32 positions over a common span, alternating the output weighting by channel. Spatial mode squares normalized positions. Tempo uses seconds $60T/\mathrm{BPM}$ with $T$ in beats. Each delay line holds 360,000 `f32` samples, reserving two for interpolation. Delay addresses saturate at the available length. A 3.6 s request fits at 96 kHz but reaches only about 1.87 s at 192 kHz.

## 5. Nonlinearity and electroacoustic models

### 5.1 Damped nonlinear resonator

The `van_der_pol` mode feeds a band-limited signal to a forced oscillator with positive amplitude-dependent damping.

$$
x'=v,\qquad v'=G u-x-(0.3+(0.2+2d)x^2)v.
$$

Without input the energy derivative is $-(0.3+(0.2+2d)x^2)v^2\le0$. A semi-implicit discretization handles the loss term in the denominator. For substep $h=2\pi f_0/(4F_s)$,

$$
v_{k+1}=\frac{v_k+h(G u-x_k)}{1+h(0.3+(0.2+2d)x_k^2)},\quad
x_{k+1}=x_k+h v_{k+1}.
$$

The center frequency is $\min(0.28\,\mathrm{tone},0.11 F_s)$. The input passes through a 150 Hz high-pass and a low-pass at `tone`. Four integration steps per sample produce a velocity signal. The output is $0.6\tanh(v)+0.4u$. The continuous energy argument alone cannot establish stability for every numerical step size.

### 5.2 Valve and cabinet gestures

A 55 Hz high-pass precedes the drive stage. A reduced asymmetric stage $y=\tanh(Gx+b)-\tanh b$ has small-signal slope $G(1-\tanh^2 b)$, curvature proportional to $-\tanh b$ and a level-dependent DC shift. A 12 Hz high-pass removes the shift. Dynamic Tube uses an envelope-dependent input scale $1/(1+2e)$. The four amp modes vary bias and stage count. Amp 3 adds up to threefold gain below threshold by inverse expansion. VCF1 drives after the low-pass. VCF2 drives before a band-pass. Filter position changes both harmonic order and response to the detector.

A first-principles loudspeaker extension would couple a coil to the mechanical system:

$$
L_e\dot i=v-R_e i-B\ell u,\quad M\dot u=B\ell i-R_m u-Kx,\quad \dot x=u .
$$

The coupling terms cancel in the stored-energy derivative, leaving electrical input power and resistive losses. The measured impedance peak and free-air resonance would constrain $M,K,R_m$. No such measurements are available. Cabinet modes currently use an 85 Hz high-pass and resonant upper filtering. Rotary uses amplitude and path delay modulation. If radius is $r$ and observer distance $D$, physical distance is $\sqrt{D^2+r^2-2Dr\cos\theta}$ and delay equals distance divided by sound speed. A true dual rotor needs separate inertia, crossover and off-axis response. These equations describe a proposed extension.

### 5.3 Dynamics

A peak follower selects an attack or release coefficient by comparing the current magnitude with its previous state. With threshold $T$ and $r=\max(e/T,10^{-7})$, the compressor gain is $\max(1,r)^{-d}$ giving a ratio of $1/(1-d)$ for $d<1$. The inverse expander boosts a fading signal with $\min(3,\max(1,1/\sqrt r))$. This direction matters. A conventional downward expander instead uses $\min(1,r^2)$. Gate and duck add smoothed binary gain. The three-band program splits at nominal 210 Hz and 3.2 kHz. Its middle is obtained by subtracting the low and high contributions from the input, so recombination at unity is exact before numerical rounding. Its detector is independent per band and channel. Stereo image shifts are possible.

### 5.4 Vocoder and formant processor

With `sources` set to 5, the first patch supplies the controls. Sixteen matched band-pass pairs link the voice envelope in each band to the corresponding carrier band. A high-frequency voice path adds sibilance.

$$
f_i=110\cdot 2^{0.395i},\qquad e_i=\mathrm{AR}(|B_i[v]|),\quad
y=\tanh\left(\sum_i\min(1,4G e_i)B_i[c]+0.38d(v-\mathrm{LP}_{5500}v)\right).
$$

Send voice to the left and a harmonically rich sustained carrier to the right. With zero carrier, the sibilance branch can still pass sound. Set `wet` to 1 and `depth` to 0 to test complete carrier suppression. The independent `chatter` slot uses two moving resonances, panning and a delayed return for vowel-like motion from one input.

## 6. Choosing a slot

Each name in the middle column selects one `kind` in JSON, except the dedicated vocoder layout.

| Family | Modes | Behavior and limits |
|---|---|---|
| Rooms and plates | room, large_room, hall, plate, large_plate, ambience, expert, reflection | Shared eight-line network, variant times, first-order images in expert. |
| Time-shaped spaces | gated, reverse, reverse2, nonlin1, nonlin2, nonlin3 | Signed finite patterns plus optional tail. |
| Modulation | chorus8, flange, phaser, tremolo, pan, vibrato, rotary, chatter | Chorus supports independent drift and timed return. No rotary horn crossover. |
| Echo and recording | dual_delay, tempo, pingpong, multitap, spatial, mod_delay, long_delay, loop | Long delay shares ordinary line storage. Loop is a rolling overdub with feedback. No synchronized punch or instant-replay transport. |
| Pitch | pitch, fast_pitch, multi_pitch | Dual-head granular pitch. No pitch-detection alignment. |
| Dynamics | compressor, limiter, expander, inverse, keyed, gate, duck, deess, multiband | Limiter is instantaneous peak control. No lookahead or intersample limiting. |
| EQ and imaging | eq, rumble, stereo, remove_center | One parametric bell, second-order HP and mid/side operations. No complete octave EQ, stereo synthesis or isolation of off-center vocals. |
| Nonlinear and guitar | van_der_pol, vcf1, vcf2, tube, dynamic_tube, fuzz, amp1, amp2, amp3, amp4 | Reduced nonlinear models. High drive can alias. No cabinet impulse captures. |
| Speakers | cabinet, tunable, tunable2 | 85 Hz high-pass followed by a resonant low-pass or band-pass. |
| Utilities | bypass, adsr, generator, tuner | ADSR is a level-triggered contour approximation. Tuner uses positive-going zero crossings and prints a final estimate. Generator blends sine and deterministic noise. |
| Vocoding | sources = 5 | Dedicated route instead of a slot name. Voice and carrier must be separate inputs. |

Try `eq → chorus8 → dual_delay`, `phaser → dual_delay`, `pitch → dual_delay`, `flange → room` or `compressor → amp3 → flange → plate`. For the last example choose `serial` for `ab`, `cd` and `join`. With two slots, split the longer chains over two renders. Program changes end the old tail. Use separate instances for overlapping tails.

### Parameter dictionary

- Common values are wet 0–1, level 0–3, time 0.0001–3.6, rate 0–40 Hz, depth 0–1, fb −0.99–1, cross 0–1 and tone 10–20,000 Hz. Time means seconds except for tempo mode. Tone is the detector, filter or generator frequency as appropriate. An unused parameter has no effect.
- Space controls are pre 0–0.5 s, decay 0.05–250 s, bass_ratio 0.25–3, bandwidth 100–20,000 Hz, diffusion2, definition and detune 0–1, primary and secondary −1–1. Depth sets the first diffuser and in expert also changes room size. Avoid high feedback with very long decay.
- Chorus accepts spread 0–1, regen_s as two seconds values 0–0.8 and regen −0.95–0.95. Timed injection is disabled for a zero time. Drive 0.1–32 is linear. Shift −24–24 is in semitones. Threshold 0.00001–2 is amplitude, with attack 0.0001–5 s and release 0.0001–10 s.
- Global values are feedback ±0.95, balance 0–1, master 0–4, bpm 30–300, colour 0 or 1, source_ohms and load_ohms. The JSON keys time_cv and wet_cv allow ±4 octaves and ±1 blend unit respectively. The input CV values themselves are −1 to +1.

## 7. Verification

The [DSP tests](ecofx.zig) exercise all 63 kernels, routing, feedback junctions, delay timing, vocoder suppression and reset behavior. They also compare the compiled bank with the 14 JSON programs. The [CLAP test host](smoke.c) checks automation, in-place processing and state streams. The [file checks](verify.py) exercise program rendering, layouts, conversions and error handling. See the [build and measurement commands](README.md#build-from-source) to reproduce the checks.

The [native wrapper](native.zig) allocates about 15 MiB per rack before audio processing. Its tick uses fixed storage. A program change fades to the direct input over 4 ms, discards the previous history and fades the new program in over 4 ms. Reset marks old delay samples invalid without clearing entire buffers.

### Repeatable comparison protocol

1. Record a unity loopback through the interface and each processor’s bypass path with identical analog levels. Log the interface rate, gain, cabling, termination, input mode and build. Keep a separate digital capture if available. Match channels independently before auditioning.
2. Capture left and right impulses separately, then single-channel steps and level sweeps. Estimate the complete stereo matrix rather than a mono response. A regularized spectrum estimate is $\hat H_{ij}=Y_iX_j^*/(|X_j|^2+\epsilon)$. Remove the measured fixture transfer only over its usable band. Check polarity and integer latency before attempting a null.
3. On a flat delay measure the first repeat in both channels. Sweep programmed time, regeneration and crossfeed. Estimate the two feedback eigenvalues from mid and side repeat ratios. Start with a single wet path. Repeat with each dry topology to identify send and return positions.
4. Measure each hall with detune and feedback coloration minimized. Extract direct latency, early-tap positions, signs and relative levels, octave-band decay slopes and late interchannel correlation. Separate the frequency-dependent tail fit from the early pattern. Repeat with detune on. Compare distributions across multiple launches instead of expecting a sample null from randomized modulation.
5. For chorus, use a stable narrowband probe and estimate delay changes from unwrapped phase at several frequencies. For amps, level-match first and fit harmonic magnitude and phase at multiple drive levels plus two-tone intermodulation. For dynamics, step through the threshold and measure rise and recovery independently.
6. Hold back at least one level, one parameter region and one complete patch when fitting. Report time errors in samples, repeat ratios in dB, T20/T30 deviations by frequency band and stereo correlation changes. Keep measured and creative profiles distinct.

## Source notes

The separate research archive retains the source bibliography and comparison notes. See the [current program and test guide](README.md) for the running version.
