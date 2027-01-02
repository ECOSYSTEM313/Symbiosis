# Variable-Q channel strip with stereo dynamics in native Zig

**Two filter profiles · Variable-Q equalization · Stereo dynamics · Console routing**

Zig 0.14.1 · Stereo f32 host buffers · f64 processing · 4× internal rate · 32 frames fixed latency

A console channel is easiest to understand by moving one EQ band through the signal path. In this reference a 1 kHz, +12 dB bell produced **+2.26 dB** with the EQ before compression, **+11.26 dB** after compression and **−9.74 dB** with the same bell in the detector alone. The EQ coefficients never changed. The compressor responded to a different signal each time.

This reference combines four bands of EQ with linked stereo dynamics and configurable routing. Brown and Black are the two profile names used by the code. The results below describe the included software. No physical channel was measured.

| Sections | Work product |
|---|---|
| 1–2 | Revision selection, controls and Brown versus Black comparison |
| 3–6 | Derivation of bell, shelf, pass-filter and phase response |
| 7–10 | Routing, linked detector, compressor, gate, expansion and fader |
| 11–13 | Nonlinear processing, oversampling, data model and callback costs |
| 14–16 | Reproducible results, calibration, listening tests and build instructions |
| Appendix | Complete self-contained native Zig processor and tests |

## 1. Two variable-Q profiles

[The equalizer module description](https://www.solidstatelogic.com/products/e-series-eq-module) identifies two historical EQ families by their LF knob caps. Both have four bands, two fully parametric mids and switchable outer-band shapes. [The channel description](https://store.solidstatelogic.com/plug-ins/ssl-4k-e) also identifies the early microphone transformer and fader VCA as sources of nonlinear character. A console model therefore needs a routing and gain structure in addition to an EQ curve.

An important discrepancy appears in the high-pass filter. The [EQ user guide](https://support.solidstatelogic.com/hc/en-gb/articles/33072631659677-SSL-autoEQ-User-Guide) specifies 12 dB/octave for Brown. The [channel strip manual](https://help.uaudio.com/hc/en-us/articles/30847477384212-SSL-4000-E-Channel-Strip-Manual) specifies 6 dB/octave for Brown. Both describe an 18 dB/octave Black high-pass and a shared 12 dB/octave low-pass. These are descriptions of different products. Neither resolves every historical console revision. The prototype exposes both Brown choices and uses 12 by default.

| Element | Brown profile | Black profile | Basis |
|---|---|---|---|
| Maximum EQ gain magnitude | 15 dB | 18 dB | Channel strip manual |
| LF range | 30–450 Hz | 30–450 Hz | Shared software range from the EQ guide |
| LMF range | 200–2,500 Hz | 200–2,500 Hz | Shared software range |
| HMF range | 600–7,000 Hz | 600–7,000 Hz | Shared software range |
| HF range | 1.5–16 kHz | 1.5–16 kHz | Shared software range |
| LMF and HMF Q | 0.5–4 | 0.5–4 | Prototype working range |
| LF and HF bell Q | 0.70 | 1.00 | Prototype hypotheses for auditioning |
| LF and HF shelf | First order | First order | Shared approximation |
| HP | 12 or 6 dB/octave | 18 dB/octave | Selectable reference profiles |
| LP | 12 dB/octave | 12 dB/octave | Common slope |
| HP and LP frequency | 20–350 Hz and 3–20 kHz | Same | Prototype limits, zero selects out |

The model's mid bells share the same transfer function at equal frequency, dB and numerical Q. The first-order shelves also match at equal physical settings. Differences arise from gain travel, optional knob mappings, outer bell width and high-pass order. This prevents an unmeasured intuition about a darker or brighter card from becoming a hidden gain change. If two mid settings ought to null, a null test becomes a valuable debugging tool.

## 2. Separate knob angle from filter parameters

A preset must state whether it preserves angle or physical units. For example, flipping a Brown channel to Black at fixed +10 dB means something different from keeping the pointer fixed. Store the resolved settings, revision and conversion policy. For an edit from +18 dB Black to Brown, clamp visibly to +15 or reject the edit. The reference rejects out-of-range settings in `Plan.prepare`.

### Gain taper

For signed position $x\in[-1,1]$, choose the illustrative maps

$$
g_B(x)=15x,\qquad g_K(x)=18x(0.8+0.2x^2).
$$

The Black derivative $14.4+10.8x^2$ is positive. The curve is invertible. A UI can recover knob position for a stored gain with bisection over the closed interval. These polynomials are original design choices. They are not measured potentiometer tracks.

| Signed position | Brown dB | Black dB |
|---:|---:|---:|
| 0 | 0 | 0 |
| 0.25 | 3.750 | 3.656 |
| 0.50 | 7.500 | 7.650 |
| 0.75 | 11.250 | 12.319 |
| 1.00 | 15.000 | 18.000 |

### Variable bandwidth and frequency

For clockwise travel $t\in[0,1]$, define $u_B=t$, $u_K=t(0.8+0.2t)$ and $Q=4(0.5/4)^u$. Turning clockwise widens the bell. At halfway Brown gives about 1.414 and Black about 1.569. This is deliberately a control-domain difference. The `knobQ` and `knobGain` functions are optional UI helpers. Settings already contain dB and Q. Calling the maps twice would be a bug.

For a continuously swept frequency use $f(t)=f_{\min}(f_{\max}/f_{\min})^t$. The inverse is $t=\ln(f/f_{\min})/\ln(f_{\max}/f_{\min})$. Equal movement then corresponds to equal frequency ratios. At half travel the 200–2,500 Hz LMF reaches approximately 707 Hz. Keep an out switch separate from logarithmic frequency interpolation. Never evaluate $\ln 0$.

## 3. Define bandwidth before deriving the bell

Three measurements are often confused. A +12 dB bell crosses +3 dB relative to unity, +6 dB at half excursion and +9 dB at three below peak. These widths differ. A 2 dB boost cannot be measured three below its peak against a unity baseline. The channel strip manual discusses symmetric musical intervals. The reference defines Q by **half the signed dB excursion** so the same measurement works at small gain, boosts and cuts. It does not claim exact historical three-dB behavior.

Let $g$ be center gain in dB, $A=10^{g/40}$ and $\Omega_0$ the continuous center in radians per second. Consider

$$
H(s)=\frac{s^2+(A\Omega_0/Q)s+\Omega_0^2}
{s^2+(\Omega_0/(AQ))s+\Omega_0^2}.
$$

At zero frequency and at infinity the transfer is unity. At $s=j\Omega_0$ the real parts vanish and the ratio is $A^2=10^{g/20}$. Reversing $g$ swaps numerator and denominator. Thus $H_gH_{-g}=1$ for equal Q and center. Pole Q is $AQ$ and zero Q is $Q/A$. A fixed bandwidth convention does not imply a fixed pole radius.

Using $r=\Omega/\Omega_0$ and $X=r-r^{-1}$,

$$
|H|^2=\frac{X^2+A^2/Q^2}{X^2+A^{-2}/Q^2}.
$$

At any intermediate target of $m$ dB, let $P=10^{m/10}$. Solving for $X$ gives

$$
|X|=\frac1Q\sqrt{\frac{A^2-P/A^2}{P-1}}.
$$

Use only levels strictly between unity and the signed peak. To fit historical curves at a fixed three-dB excursion, measure that width for gains exceeding 3 dB, then solve this equation for Q. A model holding that width constant may need a gain-dependent internal Q even though the front-panel Q position stays fixed.

### 3.1 Half-gain edges

At $m=g/2$ the squared amplitude is $P=A^2$, and $|X|=1/Q$ for nonzero gain. Define

$$
u=\sqrt{1+1/(4Q^2)}+1/(2Q),\quad
\Omega_-=\Omega_0/u,\quad \Omega_+=\Omega_0u.
$$

Their product is $\Omega_0^2$ and their difference is $\Omega_0/Q$. The octave width and its inverse are

$$
B=2\log_2 u,\qquad Q=\frac{1}{2\sinh(B\ln2/2)}.
$$

| Q | Lower edge at 1 kHz | Upper edge | Octaves |
|---:|---:|---:|---:|
| 0.5 | 414 Hz | 2,414 Hz | 2.543 |
| 1 | 618 Hz | 1,618 Hz | 1.388 |
| 2 | 781 Hz | 1,281 Hz | 0.714 |
| 4 | 883 Hz | 1,133 Hz | 0.360 |

These are continuous prototype values. The digital edges below include frequency warping. At zero dB there is no identifiable width. Preserve the last nonzero Q in the UI so a later gain move restores the intended shape.

## 4. From analog prototype to digital coefficients

Use host rate $F_s$, internal rate $F=4F_s$, $\omega_0=2\pi f_0/F$ and $k=\tan(\omega_0/2)$. Substitute $s=2F(1-z^{-1})/(1+z^{-1})$ after prewarping $\Omega_0=2Fk$. The resulting peaking coefficients agree with the convention in the [W3C Audio EQ Cookbook](https://www.w3.org/TR/audio-eq-cookbook/). Let $\alpha=\sin(\omega_0)/(2Q)$.

$$
\begin{aligned}
B_0&=1+\alpha A,& B_1&=-2\cos\omega_0,& B_2&=1-\alpha A,\\
D_0&=1+\alpha/A,& D_1&=-2\cos\omega_0,& D_2&=1-\alpha/A.
\end{aligned}
$$

Divide every coefficient by $D_0$. Store $b_0,b_1,b_2,a_1,a_2$. The transposed direct form II recurrence is

$$
y=b_0x+s_1,\qquad s'_1=b_1x-a_1y+s_2,\qquad s'_2=b_2x-a_2y.
$$

Always compute the first update using the old second state. The feedback terms are subtracted because the denominator is $1+a_1z^{-1}+a_2z^{-2}$. A zero-gain band returns exact identity coefficients. During a live change, old nonzero states can still emit a transient even with identity coefficients.

The second-order real stability conditions are $1+a_1+a_2>0$, $1-a_1+a_2>0$ and $1-a_2>0$. Check the conditions after rounding to the precision actually used. The reference keeps coefficients and histories in f64. Low frequencies at high oversampling rates can make $1+a_1+a_2$ extremely small.

### 4.1 Exact digital width and time response

The digital half-gain edges are

$$
f_-=\frac F\pi\arctan(k/u),\qquad f_+=\frac F\pi\arctan(ku).
$$

To fit measured edges use $k_\pm=\tan(\pi f_\pm/F)$ and solve $Q=\sqrt{k_-k_+}/(k_+-k_-)$ and $f_0=(F/\pi)\arctan\sqrt{k_-k_+}$. At high frequencies, dividing the labeled center by the digital width directly can bias the estimate. If an edge lies outside the captured spectrum, fit the visible complex curve and report the missing constraint.

For underdamped continuous poles the decay envelope is proportional to $e^{-\Omega_0 t/(2AQ)}$. The approximate 60 dB decay time is $2AQ\ln(1000)/\Omega_0$. At 200 Hz, +12 dB and Q = 4 this is about 88 ms. For the digital implementation use the largest pole magnitude $\rho$ and $T_{60}=\ln(10^{-3})/(F\ln\rho)$. Extreme cuts can have real poles, so the direct pole calculation is preferable.

### 4.2 Magnitude, phase and combination

To evaluate the response without an FFT, multiply numerator and denominator by $e^{j\omega}$. The numerator then has real part $N_r=(b_0+b_2)\cos\omega+b_1$ and imaginary part $N_i=(b_0-b_2)\sin\omega$. Substitute $(1,a_1,a_2)$ for the denominator. The code evaluates

$$
|H|=\sqrt{\frac{N_r^2+N_i^2}{D_r^2+D_i^2}},\qquad
\phi=\mathrm{atan2}(N_i,N_r)-\mathrm{atan2}(D_i,D_r).
$$

The implementation exposes magnitude internally. Phase can be added with the second expression. Unwrap before differentiating. Group delay in seconds is $-\frac1{2\pi}d\phi/df$. In a static linear cascade add dB responses and phases. When dynamics are enabled, a single transfer function cannot describe the whole time-varying channel. Draw the program EQ and detector EQ separately.

## 5. Low and high shelves, outer bells and overlap

For normalized $p=s/\Omega_0$, use reciprocal first-order shelves

$$
H_L(p)=\frac{p+A}{p+1/A},\qquad H_H(p)=\frac{Ap+1}{p/A+1}.
$$

At $p=j$ each has magnitude $A$. A +12 dB shelf therefore gives +6 dB at its labeled transition in this model. The low shelf approaches +12 dB at DC, whereas the high shelf approaches +12 dB at infinite analog frequency. A first-order shelf has finite plateaus. Its local transition does not maintain an unlimited 6 dB/octave slope.

Let $(U,V)=(1,A)$ for LF and $(A,1)$ for HF. With $d=1/U+k/V$ the digital coefficients are $b_0=(U+kV)/d$, $b_1=(kV-U)/d$ and $a_1=(k/V-1/U)/d$. Second-order terms are zero.

Switching to bell selects the earlier peak expression with a fixed Q for each card. These measured software responses use a 100 Hz LF bell at +12 dB and a 48 kHz host rate.

| Probe | Brown Q 0.70 | Black Q 1.00 |
|---:|---:|---:|
| 25 Hz | +1.825 dB | +1.006 dB |
| 50 Hz | +5.747 dB | +3.964 dB |
| 100 Hz | +12.000 dB | +12.000 dB |
| 200 Hz | +5.747 dB | +3.964 dB |
| 400 Hz | +1.825 dB | +1.006 dB |

At the center they agree. At 50 Hz they differ by 1.78 dB. The distinction comes directly from our outer Q choices. To determine whether a real card behaves this way, measure both flanks and compare against a matched center gain.

The band ranges overlap. Two +12 dB mid bells at 1 kHz sum to +24 dB, a voltage ratio of 15.85. The internal floating-point path can carry that value, but a color stage or downstream processor can saturate. Conversely, matched opposite bells can cancel exactly in the ideal cascade. A gain detector inserted between them prevents that cancellation from guaranteeing unchanged dynamics.

## 6. Brown and Black pass filters

A Butterworth high-pass of order $n$ has magnitude squared $1/[1+(\Omega_c/\Omega)^{2n}]$. In digital frequency replace the ratio with $\tan(\pi f_c/F)/\tan(\pi f/F)$. The far-stopband slope is approximately $6.0206n$ dB/octave. All chosen orders are −3.0103 dB at the selected corner.

| Mode | Normalized continuous response |
|---|---|
| Brown 6 | $p/(1+p)$ |
| Brown 12 | $p^2/(p^2+\sqrt2p+1)$ |
| Black 18 | $[p/(1+p)][p^2/(p^2+p+1)]$ |
| Shared LP | $1/(p^2+\sqrt2p+1)$ |

Do not construct Black by simply adding a one-pole section to the Brown 12 coefficients. Both of those are −3 dB at the same frequency and would yield −6 dB together. The Black second-order component uses Q = 1 and has zero dB at its corner before multiplication by the first-order response.

With $d=1+k/Q+k^2$, the second-order denominator coefficients are $a_1=2(k^2-1)/d$ and $a_2=(1-k/Q+k^2)/d$. The high-pass numerator is $(1,-2,1)/d$. The low-pass numerator is $k^2(1,2,1)/d$. A first-order high-pass uses $(1,-1)/(1+k)$ and $a_1=(k-1)/(1+k)$.

### Verified 80 Hz high-pass response

| Probe | Brown 6 | Brown 12 | Black 18 |
|---:|---:|---:|---:|
| 20 Hz | −12.3045 | −24.0993 | −36.1247 |
| 40 Hz | −6.9897 | −12.3045 | −18.1291 |
| 80 Hz | −3.0103 | −3.0103 | −3.0103 |
| 160 Hz | −0.9691 | −0.2633 | −0.0673 |
| 320 Hz | −0.2633 | −0.0169 | −0.0011 |

Numbers are dB computed from the programmed sections at 192 kHz internal rate. Black removes much more energy below 80 Hz but also returns to unity faster above the corner. On a bass-heavy mix a steeper filter can preserve more of the upper bass even as it removes more sub energy. In the detector path these differences change pumping without imposing the same high-pass curve on the program.


## 7. Console routing as a small executable graph

The filter bank and four-band EQ each have one routing selection. Each section executes at most once per channel per internal frame. When they occupy the same location the filters run first. The program includes a stereo-linked detector without an external key input. This is a simplified routing matrix designed to make the consequences of each placement explicit.

```mermaid
flowchart TD
    A["Trim, polarity and input color"] --> B["Before sections"]
    B --> C["Program signal"]
    B --> D["Key-only sections"]
    D --> E["Linked detector"]
    E --> F["Compressor and gate gain"]
    C --> G["Gain cell"]
    F --> G
    G --> H["After sections"]
    H --> I["Fader and output color"]
```

| Route | Audible filter response | Detector response |
|---|---|---|
| `.before` | Direct | Included in the detector source |
| `.after` | Direct after the gain cell | Excluded |
| `.key` | Only through changing gain | Included |
| `.out` | None | None |

Define $B$, $K$ and $P$ as the ordered collections of before, key and after filters. For each channel $j$ with input $x_j$,

$$
b_j=B(x_j),\quad k_j=K(b_j),\quad
y_j=P(g[k_L,k_R]b_j).
$$

The gain $g$ depends on both detector histories. Without active dynamics, a key-only EQ is inaudible. With stationary linear sections and a constant scalar gain, placing a section before or after that gain is equivalent. A time-varying compressor does not generally commute with a filter. The output of a filter remembers previous samples with their previous gains.

Three practical combinations follow.

- **Bass-preserving compression.** Route the filters to `.key`, set HP to 80–120 Hz, and place the EQ after compression. The compressor receives less sub energy while the bass remains in the direct path.
- **Broadband de-essing.** Put the EQ in `.key` and boost the HMF near the offending region. Set the threshold so only sibilants trigger substantial gain reduction. The entire signal is attenuated. A split-band de-esser would require a different graph.
- **Drum cleanup.** Put the filters before the detector, then put the EQ after dynamics to keep subsequent attack boosts from increasing gain reduction.

A single shared filter history cannot serve two independent sources. If a future version sends an EQ to both an external key and the program, give each its own state. If the signals are identical up to a tap, execute once and share the output buffer.

## 8. Linked detector and compressor

### 8.1 Level estimate

Let the instantaneous linked magnitude be $p_n=\max(|k_L[n]|,|k_R[n]|)$. Smooth squared magnitude with $\alpha(\tau)=e^{-1/(F\tau)}$ for $\tau$ in seconds.

$$
E_n=\alpha E_{n-1}+(1-\alpha)p_n^2,\qquad L_n=10\log_{10}\max(E_n,10^{-18}).
$$

The floor is −180 dB relative to a unit constant signal. The 2 ms detector time constant is a design choice. This is the mean square of the instantaneous stereo maximum. It is generally different from taking the maximum of two separately smoothed powers. A hard-panned signal can control both channels. With opposite polarity on the two sides, the detector still registers level.

A settled sine with peak $A$ has reference RMS level $20\log_{10} A-3.0103$ dB. The finite detector retains ripple, particularly on bass. Its instantaneous dB estimate varies around the expected value. A 60 Hz sine produces a 120 Hz power component. The continuous approximation $1/\sqrt{1+(2\pi120\tau)^2}$ gives about 0.553 at 2 ms. Smoothing the gain after detection reduces the audible effect but also changes the attack.

### 8.2 Static curve

Let threshold be $T$, ratio $R\ge1$, signed excess $d=L-T$ and $m=1-1/R$. A hard-knee compressor requests positive gain reduction $C=m\max(d,0)$. Above threshold the nominal output is $T+d/R$. With a knee width $W>0$ use

$$
C(d)=
\begin{cases}
0,&d\le-W/2,\\
m(d+W/2)^2/(2W),&-W/2<d<W/2,\\
md,&d\ge W/2.
\end{cases}
$$

The middle derivative is $m(d+W/2)/W$. It joins the outer derivatives continuously. At threshold $C(0)=mW/8$. For 4:1 and a 6 dB knee this is 0.5625 dB. The zero-width branch is explicit to avoid dividing by zero. With a threshold of −20 dB and input level of −8 dB, the 12 dB excess produces 9 dB reduction.

The requested reduction is smoothed in dB. When target reduction exceeds the stored value, use the attack coefficient. Otherwise use release. For any target $x$,

$$
y_n=x+\alpha(y_{n-1}-x).
$$

After one time constant the state has traveled about 63.2% of the step. The exact sample count to reach fraction $p$ is $\lceil-F\tau\ln(1-p)\rceil$. A 3 ms time constant takes about 6.91 ms to reach 90% after an ideal detector step. That is different from a hardware attack rating defined by a specified dB change.

The [channel strip manual](https://help.uaudio.com/hc/en-us/articles/30847477384212-SSL-4000-E-Channel-Strip-Manual) describes automatic gain compensation and a program-dependent compressor attack with a fast option. The prototype exposes a fixed time constant and manual makeup. To fit an adaptive attack later, measure short and long bursts across several over-threshold levels, subtract detector latency and interpolate fitted coefficients as a function of signal history. Do not substitute a quoted panel time directly for a time constant without matching its measurement convention.

## 9. Downward expansion, gate and hysteresis

The compressor and expander use one detector but maintain independent dB states. For an expansion slope $R_e=2$ below threshold $T_e$ with maximum attenuation $M$,

$$
G_{\rm exp}=\min(M,\max(0,(R_e-1)(T_e-L))).
$$

For $T_e=-40$ and $L=-50$ dB, attenuation is 10 dB if the range allows it. The output becomes −60 dB. The knee is hard and the slope is fixed. Storing the attenuation as a positive number avoids confusing opening and closing.

Gate mode uses two thresholds. Open at $L\ge T_e$. Close at $L<T_e-3$ dB. Between them retain the preceding decision. An open gate with threshold −40 stays open at −42. A previously closed gate at the same level remains closed. This 3 dB hysteresis is an engineering choice. Hysteresis reduces chatter without adding a timed hold.

The target loss is zero when open and $M$ when closed. When loss decreases use gate attack. When it increases use gate release. The gate starts attenuated in `Stereo.init` if expansion or gating is enabled. A newly launched track can therefore soften the first transient. For live use consider pre-roll or a separate lookahead mode with a declared delay. The present detector is causal and has no lookahead.

The applied scalar is

$$
g=10^{(M_c-C_s-G_s)/20}
$$

with $M_c$ compressor makeup, $C_s$ smoothed compressor reduction and $G_s$ smoothed gate or expansion loss. Makeup is ignored when compression is disabled. Gate and compressor both observe the pre-gain detector. Serially detecting an already gated signal would give different recovery behavior.

## 10. Reproduce the routing experiment

The test uses a 1 kHz sine at 0.1 peak on the left and 0.05 peak on the right. The LMF bell is +12 dB at 1 kHz, Q = 1. The hard-knee threshold is −24 dB, ratio 4:1, attack and release 3 ms and makeup zero. Color is off. It runs the internal stereo core at 192 kHz and measures the last 50 ms. The test also checks that right output remains half the left.

The unboosted theoretical detector level is −23.0103 dB. The excess is 0.9897 dB and expected reduction is 0.7423 dB. When the bell feeds the detector its input rises to −11.0103 dB. The gain reduction becomes 9.7423 dB.

| EQ position | Direct EQ dB | Detector lift dB | Ideal gain dB | Rendered gain dB |
|---|---:|---:|---:|---:|
| Before | 12 | 12 | +2.2577 | +2.2607 |
| After | 12 | 0 | +11.2577 | +11.2607 |
| Key | 0 | 12 | −9.7423 | −9.7393 |
| Out | 0 | 0 | −0.7423 | −0.7393 |

The small discrepancy reflects the finite detector, logarithm and gain smoothing. The 9 dB difference between before and after is $12(1-1/4)$. More generally, if both detector levels remain above a hard knee, a pre-compressor EQ change of $g$ dB on a steady isolated tone produces approximately $g/R$ dB at output. Real mixes have other energy in the detector. A 12 dB boost of a quiet overtone will rarely raise broadband RMS by the full 12 dB.

## 11. Fader, VCA behavior and optional input color

For an ideal exponential gain cell, $g(v)=e^{kv}$ implies $20\log_{10}g=20kv/\ln10$. An approximately linear dB control voltage thus produces exponential amplitude control. The reference operates directly in dB and combines the dynamics independently of the fader. A fader setting $f$ multiplies program output by $10^{f/20}$ after post-dynamics EQ. It cannot change the upstream detector level.

To study nonlinear placement without pretending to know the proprietary circuitry, implement two optional memoryless stages

$$
S(x,d)=\frac{\tanh(dx)}{d},\quad D=10^{\mathrm{drive}/20},\quad d_i=0.25D,\quad d_o=0.4D.
$$

Input trim and polarity precede $S_i$. The fader precedes $S_o$. Both stages have unit slope at zero, and output tends to $\pm1/d$. The drive control changes curvature. It does not simply increase small-signal level. When color is disabled both stages are skipped. The input map is a generic saturation approximation. It has no flux, hysteresis, transformer impedance or frequency-dependent memory. The output map likewise omits VCA control feedthrough, noise, offsets and device-specific distortion.

Expanding $\tanh$ gives $S(x,d)=x-d^2x^3/3+O(x^5)$. With unity intervening gain, a sine of peak $A$ has approximate third-harmonic ratio $(d_i^2+d_o^2)A^2/12$ relative to the unperturbed fundamental. At drive zero and $A=0.5$ this predicts about −46.68 dBc. The full rendered result was −46.82 dBc. At high drive the approximation breaks down. With intermediate linear gain $g$, the output contribution scales approximately as $d_o^2g^2$. Reducing the fader relieves output-stage overload, but it cannot remove distortion generated by the input.

### End-to-end measurements

The following probes use the public stereo f32 path at 48 kHz with a 1 kHz sine of 0.5 peak. The first trial enables a +9 dB mid bell. The other trials are flat with dynamics disabled.

| Condition | Fundamental gain dB | Third harmonic dBc |
|---|---:|---:|
| Color off, +9 dB mid | +8.9998 | Below −150 |
| Color on, drive 0, fader 0 | −0.1194 | −46.82 |
| Color on, drive +12, fader 0 | −1.5934 | −24.68 |
| Color on, drive +12, fader −12 | −12.5871 | −33.07 |

For coherent sampling, $A_k=(2/N)|\sum_n y[n]e^{-j2\pi kfn/F_s}|$. Fundamental gain is $20\log_{10}(A_1/A_{\rm in})$ and H3 is $20\log_{10}(A_3/A_1)$. The test discards 960 frames then measures 4,800. The very low clean-path value reflects numerical residue. These results describe the code, including the selected drive law. H3 alone is neither a THD+N reading nor a hardware comparison.

## 12. Oversampling and fixed latency

The processor reuses the [Class A channel’s](class-a-inductor.md) stereo host convention. Each host sample becomes four internal samples by inserting three zeros and scaling the nonzero sample by four. Apply the interpolation FIR, run the whole channel at the internal rate, apply the decimation FIR and retain phase zero. Both FIRs use 129 taps. For $m=i-64$,

$$
h_m=\left[0.42+0.5\cos(\pi m/64)+0.08\cos(\pi m/32)\right]
\frac{\sin(\pi m/4)}{\pi m}.
$$

Use $h_0=0.25$ at the center and divide all taps by their sum. Each symmetric FIR has 64 internal frames of group delay. Combined fixed latency is $128/4=32$ host frames. At 48 kHz this is 0.667 ms. A hard bypass for parallel mixing should retain that delay. Neither detector attack nor IIR phase belongs in the reported fixed latency.

A 10 kHz tone can produce a 30 kHz third harmonic. At a 48 kHz sample rate that component would fold to 18 kHz. The internal rate permits decimation filtering before this fold. It does not eliminate aliases from all orders or guarantee perfect reconstruction. Measure passband droop, stopband rejection and folded energy against a higher-rate reference.

## 13. Data ownership, execution and performance

| Record | Contents | Lifetime |
|---|---|---|
| `Settings` | Card, gain, frequency, Q, filter and EQ routes, dynamics, trim, saturation | Saved document and editor |
| `Plan` | Validated settings, seven coefficient records, FIR taps, gain multipliers and time poles | Prepared off-thread, shared read-only |
| `Lane` | Two FIR histories and seven two-state IIR sections | Persistent per channel |
| `Dynamics` | Power estimate, compression, gate loss and open flag | Shared by stereo pair |
| `Stereo` | Left and right lanes and one linked dynamics state | Exclusive to an active insert |

The measured x86-64 sizes were 1,592 bytes per plan and 4,416 bytes per stereo state. At 128 distinct inserts that is 769,024 bytes before graph buffers and overlapping revisions. Plan taps are identical and may be shared. Channel histories must remain private. Keep the stereo pair in the same graph job because the detector depends on both channels every internal frame.

**Minimal use.** Prepare `const plan = try Plan.prepare(48000, .{ .card = .black, .hp = 80, .filters = .key, .compression = true, .eq = .after, .gain = .{ 0, -2, 2, 1 } });` on the control thread. Initialize `var state = Stereo.init(&plan);` once. Call `state.process(&plan, left, right)` per host block. The planes must have equal length, be disjoint, writable and contain finite normal audio levels. Invalid lengths return false without advancing state. The implementation accepts zero-length blocks. It has no mandatory heap allocations, file access or locks in the callback.

**Automation.** The static plan does not implement live interpolation. For gain trim and fader changes, use a dB ramp between timestamped values. For continuous frequency and Q sweeps, interpolate in log frequency and log Q, update at a measured control interval and test for sidebands. Rapidly changing recursive filters require additional validation. For card, routing or topology changes, prime a second state with retained input and crossfade aligned outputs. When changing a detector route, decide explicitly whether to carry the previous power estimate or pre-roll a fresh detector. A 4-second release retains history far beyond a short audio crossfade.

**Metering.** The dynamics state exposes current reduction and gate loss. Publish compact block summaries through a bounded queue. For a linked stereo RMS display, separately accumulate $\sum (L^2+R^2)/(2N)$ rather than reusing the detector's maximum-based estimate. Distinguish peak at the input, energy at the detector, applied attenuation and post-fader peak. Do not read a concurrently mutating state directly from the UI.

**Work budget.** Direct FIR evaluation costs five 129-tap dot products per channel per host frame. Stereo at 48 kHz performs 61.92 million tap products per second. Seven biquads at 4× give at most 56 section updates per stereo host frame. Active dynamics evaluate a logarithm and a dB-to-linear conversion per internal stereo frame. With color enabled there are 16 tanh evaluations per stereo host frame.

For production, prioritize polyphase interpolation, symmetric decimation, precompiled active-section lists, and profiling the log, power and tanh paths. A specialized clean linear mode could avoid oversampling only after recalculating coefficients, matching high-frequency response and preserving graph latency. Test before changing the rate of the detector. It controls transient response and can generate modulation sidebands.

## 14. A calibration plan for real cards

1. Record the board revision, routing, gain trim, terminations, converter calibration and switch positions. Capture a loopback and flat-channel response before adjusting controls.
2. For each pass filter measure a sweep at several settings. Fit cutoff, slope and transition resonance separately. Do not infer filter order from one point at the corner. The three modeled 80 Hz curves all read −3.0103 dB there.
3. For each mid band capture at least three frequencies, five Q positions and several positive and negative gains. Match peak gain before comparing width. Measure half-gain, fixed 3 dB and peak-relative 3 dB spans wherever defined. Fit actual Q against frequency, gain and angle. Keep the calibration residuals.
4. For LF and HF capture both shelves and bells. Check for overshoot, droop, gain-dependent knee movement and asymmetry. Upgrade to a second-order shelf only if the measurements justify the extra degrees of freedom.
5. Fit complex transfer after removing constant latency. A possible objective is $J=\sum_i w_i[(M_i-\hat M_i)^2+\eta(1-\cos(\phi_i-\hat\phi_i))]$. Use dB magnitudes and radians. Hold out complete frequency and gain combinations. Predict them before fitting extra terms.
6. Characterize dynamics using stepped amplitudes, isolated bursts, repeated hits, release tails and stereo signals that alternate the dominant side. Measure detector timing, ratio, knee, hysteresis and automatic makeup independently. A steady-state gain curve cannot identify the attack law.
7. For nonlinear behavior sweep input level with the fader fixed, then reverse the experiment. Capture H2, H3, compression, two-tone intermodulation and noise. A low-frequency and high-frequency two-tone test can reveal input memory that the static saturation cannot represent.
8. Test silence, nonfinite containment, preset replacement, rapid sweeps and thermal load. Report worst callback time, late starts and actual underruns at 32, 64 and 128 frames. The reference does not contain a hardware benchmark, GUI, CLAP adapter or production fault-containment layer.

## 15. Listening recipes for a DAW session

These are starting points, with frequency in Hz and gain in dB. Match post-fader loudness before judging the different cards.

| Source | Setup | What to listen for |
|---|---|---|
| Punchy electronic kick | Black, LF bell 80 +4, LMF 350 −3 Q 1.5, HMF 3,500 +2 Q 1 | Body against attack. Keep HP out initially |
| Sustained sub-bass | Brown, HP 80 in key only, compressor 2:1, attack 20 ms, release 180 ms | Whether the upper harmonics can control compression without cutting the fundamental |
| Snare | Black, HP 80 before, LMF 220 +2 Q 1, HMF 4,500 +3 Q 1.6 | How pre-compression EQ changes snap |
| Acid lead | Brown, HP 100 before, HMF 2,800 −3 Q 2, HF shelf 10,000 +1 | Resonance peaks and retained upper harmonics |
| Drum bus | Brown, HP 100 key only, EQ after, ratio 2:1, attack 25 ms, release 150 ms | Set threshold for 1–3 dB reduction and listen for pumping |
| Vocal de-essing | EQ in key, HMF 6,500 +9 Q 3, attack 1 ms, release 80 ms | Broadband attenuation triggered by sibilants |

For a controlled A/B, first disable color and dynamics, set equal numerical gains and Q, and compare pass filters and outer bells. Then compare equal knob positions with the optional tapers. Finally engage dynamics and repeat before versus after routing. This procedure separates frequency response, control travel and level-dependent action.

## 16. Extract and run

The appendix is the only Zig fence in this document. With Zig 0.14.1 on PATH, run the following in the guide's directory.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' variable-q-channel.md > variable_q_channel.zig
zig version
zig fmt --check variable_q_channel.zig
zig test variable_q_channel.zig
zig test variable_q_channel.zig -O ReleaseSafe
```

All 11 tests passed in Debug and ReleaseSafe on the x86-64 Linux test host. They cover reciprocal bell response, Q and stability, pass-filter profiles, shelves and outer bells, compressor math, gate and expansion, stereo linking, routing, impulse delay, block partition invariance at four sample rates, input validation and full-path gain and harmonic probes. Some tests print diagnostic values alongside assertions. They establish the behavior of this source under the stated tests, without establishing analog authenticity or real-time performance.

## Appendix · Complete native Zig processor and tests

```zig
const std = @import("std");
const T = std.testing;
const pi = std.math.pi;
const over = 4;
const taps = 129;
pub const latency = (taps - 1) / over;
pub const Card = enum { brown, black };
pub const Route = enum { before, after, key, out };
pub const Gate = enum { off, expand, gate };
pub const Settings = struct {
    card: Card = .brown,
    brown6: bool = false,
    freq: [4]f64 = .{ 100, 500, 3000, 10000 },
    gain: [4]f64 = .{ 0, 0, 0, 0 },
    q: [2]f64 = .{ 1, 1 },
    lf_bell: bool = false,
    hf_bell: bool = false,
    hp: f64 = 0,
    lp: f64 = 0,
    filters: Route = .before,
    eq: Route = .before,
    compression: bool = false,
    threshold: f64 = -18,
    ratio: f64 = 4,
    knee: f64 = 6,
    attack_ms: f64 = 10,
    release_ms: f64 = 150,
    makeup: f64 = 0,
    gate: Gate = .off,
    open_db: f64 = -45,
    range: f64 = 20,
    gate_attack_ms: f64 = 1,
    gate_release_ms: f64 = 150,
    trim: f64 = 0,
    drive: f64 = 0,
    fader: f64 = 0,
    color: bool = false,
    invert: bool = false,
};
fn valid(x: f64, a: f64, b: f64) bool {
    return x >= a and x <= b;
}
fn limit(c: Card) f64 {
    return if (c == .brown) 15 else 18;
}
pub fn knobGain(c: Card, x: f64) f64 {
    const t = std.math.clamp(x, -1, 1);
    return limit(c) * (if (c == .brown) t else t * (0.8 + 0.2 * t * t));
}
pub fn knobQ(c: Card, x: f64) f64 {
    const t = std.math.clamp(x, 0, 1);
    return 4 * std.math.pow(f64, 0.125, if (c == .brown) t else t * (0.8 + 0.2 * t));
}
fn db(x: f64) f64 {
    return 20 * @log10(x);
}
fn lin(x: f64) f64 {
    return std.math.pow(f64, 10, x / 20);
}
const Shape = enum { bell, low, high, hp, lp };
const Coef = struct {
    b0: f64 = 1,
    b1: f64 = 0,
    b2: f64 = 0,
    a1: f64 = 0,
    a2: f64 = 0,
    fn make(fs: f64, f: f64, g: f64, q: f64, shape: Shape) Coef {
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
        const alpha = @sin(w) / (2 * q);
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
fn edge(fs: f64, f: f64, q: f64, highpass: bool) Coef {
    const k = @tan(pi * f / fs);
    const d = 1 + k / q + k * k;
    const b = (if (highpass) @as(f64, 1) else k * k) / d;
    return .{ .b0 = b, .b1 = if (highpass) -2 * b else 2 * b, .b2 = b, .a1 = 2 * (k * k - 1) / d, .a2 = (1 - k / q + k * k) / d };
}
fn timePole(ms: f64, fs: f64) f64 {
    return @exp(-1000 / (ms * fs));
}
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
    c: Settings,
    co: [7]Coef,
    h: [taps]f64,
    in_gain: f64,
    out_gain: f64,
    drive: f64,
    att: f64,
    rel: f64,
    ga: f64,
    gr: f64,
    power: f64,
    pub fn prepare(rate: f64, c: Settings) !Plan {
        if (!valid(rate, 44100, 192000)) return error.Rate;
        for (c.freq, c.gain, [_]f64{ 30, 200, 600, 1500 }, [_]f64{ 450, 2500, 7000, 16000 }) |f, g, a, b| {
            if (!valid(f, a, b) or !valid(g, -limit(c.card), limit(c.card))) return error.Band;
        }
        for (c.q) |q| if (!valid(q, 0.5, 4)) return error.Width;
        if ((c.hp != 0 and !valid(c.hp, 20, 350)) or (c.lp != 0 and !valid(c.lp, 3000, 20000))) return error.Edge;
        for ([_]f64{ c.trim, c.drive, c.fader, c.makeup }) |v| if (!valid(v, -60, 24)) return error.Level;
        for ([_]f64{ c.attack_ms, c.release_ms, c.gate_attack_ms, c.gate_release_ms }) |v| if (!valid(v, 0.05, 4000)) return error.Time;
        if (!valid(c.threshold, -80, 0) or !valid(c.open_db, -100, 0) or !valid(c.ratio, 1, 100) or !valid(c.range, 0, 40) or !valid(c.knee, 0, 24)) return error.Dynamics;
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
        var co = [_]Coef{.{}} ** 7;
        if (c.hp > 0) {
            const black = c.card == .black;
            if (black or c.brown6) co[0] = Coef.make(fs, c.hp, 0, 1, .hp);
            if (black or !c.brown6) co[1] = edge(fs, c.hp, if (black) 1 else @sqrt(0.5), true);
        }
        if (c.lp > 0) co[2] = edge(fs, c.lp, @sqrt(0.5), false);
        const outer: f64 = if (c.card == .brown) 0.7 else 1.0;
        for (c.freq, c.gain, 0..) |f, g, j| {
            const shape: Shape = if (j == 0 and !c.lf_bell) .low else if (j == 3 and !c.hf_bell) .high else .bell;
            co[j + 3] = Coef.make(fs, f, g, if (j == 1 or j == 2) c.q[j - 1] else outer, shape);
        }
        const sign: f64 = if (c.invert) -1 else 1;
        return .{ .co = co, .h = h, .c = c, .in_gain = sign * lin(c.trim), .out_gain = lin(c.fader), .drive = lin(c.drive), .att = timePole(c.attack_ms, fs), .rel = timePole(c.release_ms, fs), .ga = timePole(c.gate_attack_ms, fs), .gr = timePole(c.gate_release_ms, fs), .power = timePole(2, fs) };
    }
};
fn reduction(c: Settings, level: f64) f64 {
    const d = level - c.threshold;
    const m = 1 - 1 / c.ratio;
    if (c.knee == 0) return m * @max(0, d);
    if (d <= -c.knee / 2) return 0;
    if (d >= c.knee / 2) return m * d;
    const z = d + c.knee / 2;
    return m * z * z / (2 * c.knee);
}
fn smooth(y: f64, x: f64, a: f64) f64 {
    return x + a * (y - x);
}
const Dynamics = struct {
    rms2: f64 = 0,
    comp: f64 = 0,
    gate: f64 = 0,
    open: bool = false,
    fn tick(s: *Dynamics, p: *const Plan, l: f64, r: f64) f64 {
        const c = p.c;
        if (!c.compression and c.gate == .off) return 1;
        const peak = @max(@abs(l), @abs(r));
        s.rms2 = smooth(s.rms2, peak * peak, p.power);
        const level = 10 * @log10(@max(s.rms2, 1e-18));
        const target = if (c.compression) reduction(c, level) else 0;
        s.comp = smooth(s.comp, target, if (target > s.comp) p.att else p.rel);
        if (level >= c.open_db) s.open = true else if (level < c.open_db - 3) s.open = false;
        const loss: f64 = switch (c.gate) {
            .off => 0,
            .gate => if (s.open) 0 else c.range,
            .expand => std.math.clamp(c.open_db - level, 0, c.range),
        };
        s.gate = smooth(s.gate, loss, if (loss < s.gate) p.ga else p.gr);
        return lin((if (c.compression) c.makeup else 0) - s.comp - s.gate);
    }
};
const Lane = struct {
    up: Fir = .{},
    down: Fir = .{},
    mem: [7]State = @splat(.{}),
    fn route(s: *Lane, p: *const Plan, stage: Route, x: f64) f64 {
        var y = x;
        if (p.c.filters == stage) for (0..3) |i| {
            y = s.mem[i].tick(p.co[i], y);
        };
        if (p.c.eq == stage) for (3..7) |i| {
            y = s.mem[i].tick(p.co[i], y);
        };
        return y;
    }
};
fn sat(x: f64, d: f64) f64 {
    return std.math.tanh(d * x) / d;
}
pub const Stereo = struct {
    l: Lane = .{},
    r: Lane = .{},
    dyn: Dynamics = .{},
    pub fn init(p: *const Plan) Stereo {
        return .{ .dyn = .{ .gate = if (p.c.gate == .off) 0 else p.c.range } };
    }
    fn core(s: *Stereo, p: *const Plan, l: f64, r: f64) [2]f64 {
        var a = l * p.in_gain;
        var b = r * p.in_gain;
        if (p.c.color) {
            a = sat(a, 0.25 * p.drive);
            b = sat(b, 0.25 * p.drive);
        }
        a = s.l.route(p, .before, a);
        b = s.r.route(p, .before, b);
        const g = s.dyn.tick(p, s.l.route(p, .key, a), s.r.route(p, .key, b));
        a = s.l.route(p, .after, a * g) * p.out_gain;
        b = s.r.route(p, .after, b * g) * p.out_gain;
        if (p.c.color) {
            a = sat(a, 0.4 * p.drive);
            b = sat(b, 0.4 * p.drive);
        }
        return .{ a, b };
    }
    pub fn process(s: *Stereo, p: *const Plan, left: []f32, right: []f32) bool {
        if (left.len != right.len) return false;
        for (left, right) |*l, *r| {
            const x: f64 = l.*;
            const y: f64 = r.*;
            for (0..over) |i| {
                s.l.up.push(if (i == 0) x * over else 0);
                s.r.up.push(if (i == 0) y * over else 0);
                const z = s.core(p, s.l.up.read(&p.h), s.r.up.read(&p.h));
                s.l.down.push(z[0]);
                s.r.down.push(z[1]);
                if (i == 0) {
                    l.* = @floatCast(s.l.down.read(&p.h));
                    r.* = @floatCast(s.r.down.read(&p.h));
                }
            }
        }
        return true;
    }
};
fn real(i: usize) f64 {
    return @floatFromInt(i);
}
fn near(a: f64, b: f64, tol: f64) !void {
    try T.expectApproxEqAbs(a, b, tol);
}
test "bell center, inverse, half-gain edges and stable poles" {
    for ([_]f64{ 176400, 192000, 384000, 768000 }) |fs| {
        for ([_]f64{ 30, 200, 1000, 7000, 16000 }) |f| {
            for ([_]f64{ 0.5, 1, 2, 4 }) |q| {
                for ([_]f64{ 1, 6, 15, 18 }) |g| {
                    const a = Coef.make(fs, f, g, q, .bell);
                    const b = Coef.make(fs, f, -g, q, .bell);
                    try T.expect(1 + a.a1 + a.a2 > 0 and 1 - a.a1 + a.a2 > 0 and a.a2 < 1);
                    const k = @tan(pi * f / fs);
                    const t = 0.5 / q;
                    const u = @sqrt(1 + t * t) + t;
                    for ([_]f64{ k / u, k, k * u }, 0..) |x, i| {
                        const w = 2 * std.math.atan(x);
                        try near(if (i == 1) g else g / 2, db(a.mag(w)), 1e-5);
                        try near(1, a.mag(w) * b.mag(w), 1e-6);
                    }
                }
            }
        }
    }
}
test "card comparison at 80 Hz high pass" {
    for ([_]Settings{ .{ .hp = 80, .brown6 = true }, .{ .hp = 80 }, .{ .hp = 80, .card = .black } }, 1..) |c, n| {
        const p = try Plan.prepare(48000, c);
        for ([_]f64{ 20, 40, 80, 160, 320 }) |f| {
            const w = 2 * pi * f / 192000;
            const r = @tan(pi * 80.0 / 192000.0) / @tan(w / 2);
            const g = db(p.co[0].mag(w) * p.co[1].mag(w));
            try near(-10 * @log10(1 + std.math.pow(f64, r, 2 * real(n))), g, 1e-6);
            std.debug.print("{d:.4} ", .{g});
        }
        std.debug.print("\n", .{});
    }
}
test "outer modes and low pass" {
    for ([_]Card{ .brown, .black }) |card| {
        const p = try Plan.prepare(48000, .{ .card = card, .lp = 10000, .gain = .{ 12, 0, 0, -12 } });
        for ([_]usize{ 3, 6 }) |j| {
            const c = p.co[j];
            try near(p.c.gain[j - 3] / 2, db(c.mag(2 * pi * p.c.freq[j - 3] / 192000)), 1e-8);
            try near(p.c.gain[j - 3], db(c.mag(if (j == 3) 0 else pi)), 1e-8);
        }
        try near(-3.01029995664, db(p.co[2].mag(2 * pi * 10000.0 / 192000.0)), 1e-8);
        const b = try Plan.prepare(48000, .{ .card = card, .lf_bell = true, .gain = .{ 12, 0, 0, 0 } });
        for ([_]f64{ 25, 50, 100, 200, 400 }) |f| std.debug.print("{d:.4} ", .{db(b.co[3].mag(2 * pi * f / 192000))});
        std.debug.print("\n", .{});
    }
}
test "detector and gain law" {
    const p = try Plan.prepare(48000, .{ .compression = true, .threshold = -20 });
    try near(0, reduction(p.c, -23), 1e-10);
    try near(0.5625, reduction(p.c, -20), 1e-10);
    try near(9, reduction(p.c, -8), 1e-10);
    var d = Dynamics{};
    var g: f64 = 0;
    for (0..96000) |_| g = d.tick(&p, lin(-8), 0);
    try near(-9, db(g), 1e-7);
}
test "gate hysteresis, range and expansion" {
    for ([_]Gate{ .gate, .expand }) |mode| {
        const p = try Plan.prepare(48000, .{ .gate = mode, .open_db = -40, .range = 20, .gate_release_ms = 5 });
        var d = Dynamics{};
        for (0..10000) |_| _ = d.tick(&p, 0.1, 0);
        try T.expect(d.open);
        for (0..10000) |_| _ = d.tick(&p, lin(-42), 0);
        try T.expect(d.open);
        var g: f64 = 0;
        for (0..40000) |_| g = d.tick(&p, lin(-50), 0);
        try T.expect(!d.open);
        try near(if (mode == .gate) -20 else -10, db(g), 1e-6);
    }
}
test "routing experiment, linked stereo" {
    for ([_]Route{ .before, .after, .key, .out }) |place| {
        const p = try Plan.prepare(48000, .{ .freq = .{ 100, 1000, 3000, 10000 }, .gain = .{ 0, 12, 0, 0 }, .eq = place, .compression = true, .threshold = -24, .ratio = 4, .knee = 0, .attack_ms = 3, .release_ms = 3 });
        var s = Stereo.init(&p);
        var energy: f64 = 0;
        for (0..48000) |i| {
            const x = 0.1 * @sin(2 * pi * 1000 * real(i) / 192000);
            const y = s.core(&p, x, 0.5 * x);
            if (i >= 38400) {
                energy += y[0] * y[0];
                try near(y[0] * 0.5, y[1], 1e-9);
            }
        }
        const gain = db(@sqrt(energy / 4800) / 0.1);
        std.debug.print("{s} {d:.4}\n", .{ @tagName(place), gain });
        const eq: f64 = if (place == .before or place == .after) 12 else 0;
        const boost: f64 = if (place == .before or place == .key) 12 else 0;
        try near(eq - 0.75 * (0.989700043 + boost), gain, 0.02);
    }
}
test "fixed delay and isolation" {
    const p = try Plan.prepare(48000, .{});
    var s = Stereo.init(&p);
    var l = [_]f32{0} ** 128;
    var r = l;
    l[0] = 1;
    try T.expect(s.process(&p, &l, &r));
    for (l, r, 0..) |x, y, i| {
        try T.expect(y == 0);
        if (i != latency) try T.expect(@abs(x) < l[latency]);
    }
    std.debug.print("Plan {} Stereo {}\n", .{ @sizeOf(Plan), @sizeOf(Stereo) });
}
test "full strip partitions and extreme rates" {
    for ([_]f64{ 44100, 48000, 96000, 192000 }) |rate| {
        const p = try Plan.prepare(rate, .{ .card = .black, .eq = .after, .hp = 350, .lp = 3000, .filters = .key, .q = .{ 4, 0.5 }, .gain = .{ 18, -18, 18, 18 }, .compression = true, .gate = .expand, .color = true, .drive = 12 });
        var a = Stereo.init(&p);
        var b = a;
        var l: [2048]f32 = undefined;
        for (&l, 0..) |*x, i| x.* = @floatCast(@sin(real(i) * 0.1));
        var r = l;
        var x = l;
        var y = r;
        try T.expect(a.process(&p, &l, &r));
        try T.expect(b.process(&p, x[0..37], y[0..37]));
        try T.expect(b.process(&p, x[37..], y[37..]));
        try T.expectEqualSlices(f32, &l, &x);
        try T.expectEqualSlices(f32, &r, &y);
        for (l) |v| try T.expect(std.math.isFinite(v));
    }
}
test "range and knob calibration" {
    try near(7.5, knobGain(.brown, 0.5), 1e-10);
    try near(7.65, knobGain(.black, 0.5), 1e-10);
    try near(4, knobQ(.black, 0), 1e-10);
    try near(0.5, knobQ(.brown, 1), 1e-10);
    try T.expectError(error.Band, Plan.prepare(48000, .{ .gain = .{ 16, 0, 0, 0 } }));
    try T.expectError(error.Width, Plan.prepare(48000, .{ .q = .{ 0, 1 } }));
    try T.expectError(error.Rate, Plan.prepare(std.math.nan(f64), .{}));
}
test "rendered channel gain and third harmonic" {
    for ([_]Settings{
        .{ .freq = .{ 100, 1000, 3000, 10000 }, .gain = .{ 0, 9, 0, 0 } },
        .{ .color = true },
        .{ .color = true, .drive = 12 },
        .{ .color = true, .drive = 12, .fader = -12 },
    }, 0..) |c, j| {
        const p = try Plan.prepare(48000, c);
        var s = Stereo.init(&p);
        var re = [_]f64{0} ** 2;
        var im = re;
        var left: [240]f32 = undefined;
        var right = [_]f32{0} ** 240;
        for (0..24) |block| {
            for (&left, 0..) |*x, i| x.* = @floatCast(0.5 * @sin(2 * pi * real(i) / 48));
            try T.expect(s.process(&p, &left, &right));
            if (block >= 4) for (left, 0..) |y, i| {
                for ([_]f64{ 1, 3 }, 0..) |k, n| {
                    const w = k * 2 * pi * real(i) / 48;
                    re[n] += y * @cos(w);
                    im[n] += y * @sin(w);
                }
            };
        }
        const a = @sqrt(re[0] * re[0] + im[0] * im[0]);
        const b = @sqrt(re[1] * re[1] + im[1] * im[1]);
        const gain = db(a / 1200);
        std.debug.print("{} gain {d:.4} H3 {d:.2}\n", .{ j, gain, db(b / a) });
        if (j == 0) try near(9, gain, 0.01) else try T.expect(gain < c.fader and b > 0);
    }
}
test "sample partition errors leave state intact" {
    const p = try Plan.prepare(48000, .{});
    var s = Stereo.init(&p);
    var l = [_]f32{ 1, 0 };
    var r = [_]f32{0};
    try T.expect(!s.process(&p, &l, &r));
    try T.expect(s.l.up.pos == 0 and l[0] == 1);
    try T.expect(s.process(&p, l[0..0], r[0..0]));
}
```
