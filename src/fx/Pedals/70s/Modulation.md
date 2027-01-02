# Vibe701 and Chorus701

[Pedal guide](README.md) · [Vibe701 DSP](vibe701.zig) · [Chorus701 DSP](chorus701.zig) · [Shared oversampling](four.zig)

For a slow, uneven sweep through a sustained chord, start with **Vibe701**. For two pitches that drift apart and return, start with **Chorus701**. Both work on stereo tracks. A mono source sent equally to left and right gains movement in stereo as WIDTH increases.

## Factory settings

| Preset | Sound | Try this |
| --- | --- | --- |
| [Lantern Drift](Presets/Lantern%20Drift.symbiosis-preset) | Vibe701, Chorus, 0.96 Hz | Hold a chord and lower BIAS. Listen for the change in how long the sweep spends near its low end. |
| [Ember Spin](Presets/Ember%20Spin.symbiosis-preset) | Vibe701, Vibrato, 5.20 Hz | Start at full MIX and lower it to bring the moving notches back. |
| [Harbor Glass](Presets/Harbor%20Glass.symbiosis-preset) | Chorus701, Chorus, 0.68 Hz | Turn WIDTH down to zero to hear both delay lines move together. |
| [Split Current](Presets/Split%20Current.symbiosis-preset) | Chorus701, Split, 1.13 Hz | Send a centered source. The attack stays on the left and the moving delayed signal plays on the right. |

## Playing and automation

- **RATE HZ** sets a free-running oscillator from 0.05 to 12 Hz. At full **CV AMT**, a +1 input multiplies the speed by four and −1 divides it by four. Negative CV AMT reverses that action. The rate stays inside the knob limits.
- **DEPTH** varies the lamp excursion or the delay swing. At zero the active circuit has a fixed response.
- **WIDTH** offsets the right modulation phase by 0–180°. No audio crosses between channels. On an isolated left input, Split has no right-channel signal to delay.
- **DRIVE** pushes the input stage into soft saturation with partial level compensation. The direct branch of each CORE includes this stage.
- **MIX** blends the pedal output with a latency-aligned clean input. A CORE with its own direct branch already includes the direct sound at full MIX.

The first block starts at the stored settings. Subsequent parameter moves and selector changes use a 1.6 ms smoothing time constant. Changing CORE leaves the modulation phase, capacitors and delay histories running.

## Vibe701 · Optical phase network

**Chorus** averages the direct and shifted paths. **Vibrato** carries the shifted path alone. **Inverse** subtracts the shifted signal from the direct path and halves the result. Subtracting Inverse from Chorus recovers Vibrato when the three instances share the same input, settings, initial state and full MIX.

The preamp uses a 35 Hz coupling corner and soft saturation. The lamp starts from a sine mapped to a unipolar value $u$. **BIAS** blends toward its square, extending the dark part of each cycle. With normalized bias $b$ and depth $d$, the lamp target is

$$
L = 0.38 + d\left[(1-b)u + bu^2 - 0.38\right].
$$

The filament heats in 12 ms and cools in 32 ms. Each cell follows rising light with an 8 ms time constant. Its recovery slows from about 45 ms in bright light toward 108 ms in darkness. Small fixed differences in sensitivity separate the cells. The effect starts at the first requested brightness to avoid an unintended fade on recall.

Four phase sections use 220 nF, 15 nF, 4.7 nF and 470 pF capacitors. For normalized light $q$ the cell resistance is $198000/44^q$ ohms in parallel with 100 kΩ. Each section uses the trapezoidal RC update below, with sample rate $F_s$, equivalent resistance $R$, capacitance $C$ and stored state $z$.

$$
g = \frac{1}{2 F_s RC},\qquad
v = \frac{g(x-z)}{1+g},\qquad
y = 2(z+v)-x,\qquad
z' = z+2v.
$$

At fixed brightness, one section has unity magnitude and reaches −90° at $F_s\arctan(g)/\pi$. Mixing the cascade with the direct signal creates the moving cancellations. A 20 Hz output coupling stage removes slow offsets.

## Chorus701 · Two-phase charge transfer

**Chorus** averages the preamp and delayed branches per channel. **Vibrato** selects both delayed branches. **Split** selects direct left and delayed right. A 22 Hz input coupling corner, 11.5 kHz input roll-off, biased soft clipper and 13 Hz coupling stage shape the direct signal. The wet branch passes through separate second-order low-pass filters before and after the clocked memory. Each uses a Butterworth response at the lower of 3.8 kHz and 43% of the sample rate.

**DELAY MS** sets a 3.0–12.0 ms center. A triangle rounded by $1.5x-0.5x^3$ controls the clock. Full DEPTH gives up to ±3.8 ms in Chorus and Split or ±2.2 ms in Vibrato. The excursion shrinks near the lower limit so the requested delay stays at least 2 ms.

Two stages transfer charge per complete clock period. The 512-stage model therefore needs 256 clock periods. For requested delay $T$ in seconds, each host frame advances the clock by $256/(F_s T)$ periods. The clock interpolates the filtered input at each crossing and records that voltage. Four adjacent readings around the output tap support cubic interpolation. A faster clock moves the charge already inside the delay line faster, so the measured transit time during a sweep depends on its entire clock history.

At 8 kHz and 2 ms there are 16 transfers per frame per side. Higher rates or longer delays reduce that count. Each channel retains just 258 sample values for the clocked line, including two interpolation guards.

## Timing and verification

Both effects run the nonlinear preamp at 4× and process the modulation network at the host rate. The shared resampling filters and alignment step report **23 frames** to the rack. The clean MIX branch has the same delay. The audible phase shift and bucket delay remain part of the sound. The effects allocate no memory in the audio callback.

The inline tests check the phase cell’s sign and energy, unequal lamp and cell response, output routing, dry alignment, control continuity, channel isolation, clock changes while a signal is in transit, delay accuracy through repeated wraps from 8 to 384 kHz and wet-path attenuation. Run `CL1/Tools/zig build test-fx -- 70s.` from the repository root.

These are behavioral circuit studies. The component values and timing constants are starting points for calibration. The models omit clock leakage, charge loss per stage, photocell aging and measured pickup impedance. For a hardware comparison, match levels first, capture the static sweep at zero DEPTH, then measure lamp recovery or pulse transit while changing RATE HZ.
