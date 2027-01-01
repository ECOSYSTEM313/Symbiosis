# S5.5 Stack and Tune

![Amber Current in four-voice legato](../Preview/S5-Stack.png)

Open [S5 Stack](../Open%20S5%20Stack.command), select CL1 Morph and connect a keyboard or press **M**. Choose **S5 / Expand → Stack**. Amber Current starts in four-voice Legato. Hold one key, play another, then release the second. The first pitch returns with its expression. Switch to Poly before playing independent chords. Choose play mode and stack count between notes because changing either active configuration clears the voices.

## Warm a pad without losing the chord

Start with **Old Observatory**. Set **Fan Cents** to zero on Tune, then increase it to 6–9. Leave Fine Div near zero. Spread the choir and the table a few cents to opposite sides, then add Slow Drift near 35. Increase Warmth to 35–45 and HF Soften to 30–50. Compare at matched volume with Trim dB. Positive trim can overload downstream devices.

The first eight tuning knobs control neural A, oscillator B, the divider, the scan wavetable, terrain, choir, modal body and pipe. The next two tune the two extra oscillator slots. All ten span ±50 cents. The B adjustment adds to B Tune and B Cents. Hard sync keeps B locked to A. Turn sync off to hear free beating. The divider moves all octaves together and stays at the center of the Fan spread. Its own Fine knob and Slow Drift still work.

**Fan Cents** adds a fixed spread of up to 25 cents per side. **Slow Drift** moves the ten pitches independently by up to four cents. **Warmth** blends in a saturating stage. **Asymmetry** biases it and changes the overtone balance. **HF Soften** rolls off the top of the combined sound. These controls work with polyphonic chords.

## Make one note wide

| Play mode | Keyboard behavior |
|---|---|
| Poly | Up to six independent notes. The Stack count does not apply. |
| Mono | One pitch with one to six voices. Each new priority note restarts the attack. |
| Legato | One pitch with one to six voices. Overlapping notes preserve oscillator phase and the running envelope. |

Stack Cents gives the outer voices' distance from center. For four voices at 9 cents the offsets are −9, −3, +3 and +9. Stack Pan spreads them across stereo. Try 5–9 cents for a slow shimmer or 13–18 for a stronger ensemble. The existing Unison control adds its lighter pair within each voice. Lower Unison when using a dense stack. Coral Reef retains a single divider bank per pitch.

## Program the extra pair

Raise **Dual Mix**. This blends the extra pair into the original S5 before its character filter. Pad Mix at 100 bypasses that path, so lower Pad Mix when programming these slots.

- Try Table 5 against Triple 2 for a tine and saw combination. Wave 1 and Wave 2 select a waveform or ratio according to the chosen type. Analog cycles through four basic shapes. Table uses 32 original generated shapes, with a vocal cluster at 11.
- Turn Phase Offset to shift oscillator 1. Cross Mod drives its phase from oscillator 2 and changes the depth inside the FM and phase modes. Osc 2 Tune spans two octaves each way. Osc Balance crossfades between slots.
- Grains overlaps two synthetic wave windows. Its shared Grain Rate runs from reverse through stationary to forward. At zero the grain read head stops. For **Reverse Halo** try alternating −47 and +47.
- Dual Filter offers bypass, low-pass, band-pass, high-pass, notch, a four-stage feedback filter, comb and a vowel-like band emphasis. The Color filter and S5 cutoff follow it. High drive, cross modulation and hard waveforms can alias at high pitches.

## Listen

The two comparison WAVs live in `zig-out/cl1-s5-studio`. Each segment uses the same held A3, eight seconds per setting, with levels adjusted for comparison.

| Start | S5.5 Warmth | S5.5 Stack |
|---|---|---|
| 0 s | One voice, new tuning and warmth controls off | Amber Current, four-voice legato |
| 8 s | Add fine offsets, Fan and Slow Drift | Old Observatory, polyphonic strings |
| 16 s | Add saturation, bias and high-frequency roll-off | Velvet Six, six-voice mono |
| 24 s | Enable the four-voice stack | Reverse Halo, reversed grains |
| 32 s | | Rain Dial, FM and phase modulation |

See the [Vector guide](S5%20Vector.md) for the physical and vocal sources. Use the [Workstation rebuild instructions](S5%20Workstation.md) for a fresh local build. The preset installer preserves existing edits. No training, uploads or sample capture are involved.
