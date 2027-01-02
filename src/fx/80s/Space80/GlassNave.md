# Glass Nave 80

[Glass Nave 80](glass_nave.zig) is a stereo reverb with a moving eight-line feedback network and a playable bank of eight resonances. The [converter study](Conversion.md) explains how the wet output is sampled and filtered. The calibration figures below describe the native DSP.

## Playing the space

Start at the factory `MIX` of 35 on an insert. On an effects return, set `MIX` to 100 and raise the send gradually. The dry path stays in the host.

| MODE | Starting point | What to listen for |
| --- | --- | --- |
| Random Hall | `DECAY MS` 4200, `MOTION` 65, `WANDER` 38 | Independent smooth random trajectories move the tail between the channels. |
| Concert | `SIZE` 75, `BUILD` 48, `MOTION` 27 | Periodic motion and longer paths give the space a steadier pulse. |
| Ambience | `PRE MS` 5, `EARLY` 75, `LATE` 35 | Strong early reflections and shorter paths keep attacks distinct. The tank uses 31% of the decay setting. |
| Plate | `DIFFUSE` 86, `BUILD` 12, `RESONATE` 65 | Inharmonic resonances color a dense return. The tank uses 90% of the decay setting. |
| Chords | `ROOT` 48, `CHORD` Minor 9, `RESONATE` 85 | A short percussive input excites the selected pitches. Raise `LATE` to bring them forward. |

`ROOT` uses MIDI notes 24–84. Chords offers Minor 9, Major 7, Suspended, Fifths and Open 6. Chord voices above 43% of the sample rate move down by octaves. Plate uses its own inharmonic tuning. Switching modes retires the old resonator state while the delay tank keeps running.

`HOLD` rejects new excitation immediately. The early return fades down in 8 ms while the existing tank and active resonators continue. `LATE`, `WIDTH`, `CONVERTER` and the host mix remain live. Changes to `COLOR`, space, tuning, motion and decay take effect on release. Hold an empty space and it stays empty. Saving a project stores controls, including the switch. Delay memory and resonator phases live only in the running instance.

## Signal path

1. `PRE MS` delays the wet input by 0–200 ms. Ten signed taps with selected channel swaps create the `EARLY` field. `BUILD` redistributes the injection across four later arrivals. A fresh attack adds to the tail without restarting an envelope.
2. `DIFFUSE` controls four stereo two-port scatterers. Each combines the current input and a delayed return with coefficients $a$ and $b=\sqrt{1-a^2}$. The paired outputs $ax+by$ and $bx-ay$ preserve their combined squared amplitude as motion changes $a$.
3. Plate and Chords add a parallel modal bank. A mode at frequency $f$ advances by $z_{n+1}=r e^{j2\pi f/F_s}z_n+q x_n$. In Plate, $f=64(m^2+1.71n^2)$ Hz for eight chosen integer pairs. In Chords, $f=440\,2^{(p-69)/12}$ Hz for MIDI pitch $p$. `RESONATE` sets the modal contribution to both the return and the tank input.
4. `SIZE` scales eight unequal, odd integer delay lengths. A 32 ms crossfade changes geometry and queues the most recent size during a transition. A normalized Walsh transform mixes the lines. Four rotating pairs then use $c=(1-k^2)/(1+k^2)$ and $s=2k/(1+k^2)$ so $c^2+s^2=1$. `MOTION` controls excursion and `WANDER` controls speed. The fractional stereo pickup is outside the feedback loop. Interpolation loss cannot accumulate in the feedback path.
5. `LATE` sets the combined tank and resonator level. `COLOR` blends the wet signal with the selected converter output. `WIDTH` scales the resulting stereo difference. The feedback lines and resonators stay at host rate.

### Compare converter profiles

Load **Blue Glass**, set `COLOR` to 100 and play a short, bright sound. Switch `CONVERTER` between **Studio** (host rate), **Float 12** (five gain ranges, up to 25.6 kHz) and **SAR 16** (fixed 16-bit steps, up to 33.85 kHz). Compare the attack and the quiet end of the tail. Set `COLOR` to 0 to hear the uncolored wet signal. See [Conversion](Conversion.md) for the filters, clock limits and tests.

### Decay and freeze

For a line of $N_i$ frames, sample rate $F_s$ and midrange decay $T$ seconds, the feedback gain is

$$g_i=10^{-3N_i/(F_sT)}.$$

A one-pole split near 275 Hz applies a second gain using $T$ times `BASS MULT` divided by 100. `DAMP` progressively blends a low-pass response into the loop. Effective CV after the host depth control is clamped to $[-1,1]$ and smoothed. It multiplies decay by $2^{CV}$, with final limits of 0.065–36 seconds. Coefficients update every 16 samples.

Hold bypasses these losses, stops motion, locks the current integer geometry and sets each modal radius to one. If hold interrupts a size change, it chooses the nearer geometry. Stable stored energy allows the observed stereo level to fluctuate as the contents circulate. Extreme inputs encounter safety clamps, so conservation assumes normal operating levels.

## Native calibration

The isolated Zig ReleaseSafe tests in [glass_nave.zig](glass_nave.zig) use synthetic impulses and deterministic control sequences. They exercise the effect before the host dry/wet blend. No external recordings or hardware measurements are involved.

For Random Hall, set `DECAY MS` 1600, `BASS MULT` 100, `DAMP`, `MOTION`, `EARLY`, `BUILD` and `COLOR` to zero and `WIDTH` to 100. Settle CV for 250 ms, inject a left-channel unit impulse and sum stereo squared amplitudes from each observation time through 3 s. Estimate the decay from $T_{60}=30/(10\log_{10}(E_{0.25}/E_{0.75}))$ seconds. The regression permits 8% relative error to accommodate finite windows and modal structure.

| Sample rate | CV sent to DSP | Target | Estimated decay |
| --- | --- | --- | --- |
| 44.1 kHz | 0 | 1.600 s | 1.594 s |
| 96 kHz | 0 | 1.600 s | 1.593 s |
| 48 kHz | −8, limited to −1 | 0.800 s | 0.799 s |
| 48 kHz | +8, limited to +1 | 3.200 s | 3.182 s |

At 48 kHz, the ratio of active tank energy after a two-second hold to energy at engagement was 1.00000137. Two identical instances gave matching samples during hold despite different inputs and opposing CV. Other tests check first arrivals across 8–384 kHz, repeatable random motion, stereo separation, root pitch during hold, modal retirement, extreme automation and malformed input.

The ten fixed-capacity stereo rings allocate at initialization. Their combined sample storage is 400 KiB at 48 kHz and 1,600 KiB at 192 kHz. Neither processing nor program changes resize or clear the rings. The effect introduces no dry-path latency. Predelay and the spacing of wet arrivals are musical controls.
