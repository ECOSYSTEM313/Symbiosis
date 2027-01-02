# Witch King (Bass Synth)

[Full panel · Witch King Hive](../../Docs/RackPanels.md#witch-king-hive)

[Full panel · Witch King](../../Docs/RackPanels.md#witch-king)

[Open on macOS](Open%20Witch%20King.command) · [Install track chains](../Install%20Workshop.command) · [Circuit Bench](../../Docs/CircuitBench.md) · [Source](../../src/rack/devices/witch_king)

Select **Instruments → Mono**, search for `Witch King` and play a low note. Switch to **Rack → 3U** to see the individual modules. The projects start with an empty clip. All five voices work straight from a keyboard.

![Witch King rack](Preview/Witch%20King.png)

| Starting sound | What to play | What to change |
| --- | --- | --- |
| [Witch King](Witch%20King.symbiosis) | Leave a gap before the first note, then overlap the next two. | The first note opens the sweep. Overlap slides pitch without restarting it. Change **Glide ms** on Voices. |
| [Velvet](Witch%20King%20Velvet.symbiosis) | Hold a note and push the wheel. | Turn up Drive into the transistor ladder. Lower Tri for a sharper edge. |
| [Relay](Witch%20King%20Relay.symbiosis) | Alternate short and sustained notes. | Turn Sub down to hear the 3340 pulse, then raise the OTA resonance. |
| [Claw](Witch%20King%20Claw.symbiosis) | Play repeated notes with varying velocity. | Try a narrow Width and increase Drive into the 3320 cells. |
| [Hive](Witch%20King%20Hive.symbiosis) | Hold one key for the moving pattern. | Change the rule on Colony and select a different waveform combination in Crossbar row 1. |

## Three patchable panels

- **Source** mixes a curved reset ramp or a triangle-core oscillator with pulse, triangle and a divided sub. The Acid pulse goes through the RC high-pass modeled in the bench example. Tri always taps the triangle core. PWM needs a cable. Tune is in semitones. The factory patches transpose the core down one octave.
- **Strike** switches between a falling acid sweep and a full ADSR filter envelope. The amp follows the ADSR in both settings. The initial velocity threshold is 100 out of 127. A rising gate at or above that velocity or a rising Hit pulse fires one accent. Key pressure opens the filter and raises the amp. A legato transition keeps the gate high.
- **Forge** switches between diode, transistor ladder, four OTA stages and 3320 cells. The wheel opens the filter. Env is in tenths of an octave. Out is gated and VCF is the continuous signal before the amplifier. Connect Amp when patching by hand. Charge is a control output for sharing the accent motion with other modules.

Find individual devices under **Modules → Vintage circuits**. The presets start with a single last-note-priority voice. Overlapping notes glide with an exponential time constant of 20 ms at the default 60 ms setting. A gap resets slide. The front panels use the same rack parameters as automation, cable modulation and preset recall.

## Hear a part substitution

Use the diode filter and try **C18 nF** at 18, then 33. The three other capacitors stay at 33 nF. This changes the first integration rate. The other filter families ignore C18. **C36 nF** changes the accent decay across all four models. Play two strong separated notes close together and a third after a pause. Raise resonance for a longer sweep. The 1 µF effective accent capacitor and 90–250 kΩ resistance are design choices for the modeled time constants.

## Hive

![Witch King Hive](Preview/Witch%20King%20Hive.png)

Pulse clocks the 16 cells. Colony emits a repeatable seed and evolves with Rule 90, Rule 150 or a split rule. The low eight bits become pitch CV, Grid quantizes it and the keyboard transposes it. Tap B excites Strike. The keyboard still owns the amp gate. Density moves pulse width. Set Loop to zero to let the sequence run freely. Extinction restarts the seed.

Crossbar combines Saw, Pulse, Sub and Tri as A, B, C and D. Each output averages the selected sources and has its own gain. Hive uses output 1. The other three are available for parallel processing. It is a digital routing utility and hard routing changes can click. In Hive the waveform jacks bypass Source's four mix levels.

## Model scope

These are behavioral prototypes using the shared analog solvers with 2× filter oversampling and a 5 ms transition between filter families. The modeled part values and musical gain choices have not been calibrated against physical units. The nominal values in [the shared catalog](../../src/analog/parts.zig) also seed the bench. Changing a bench drawing does not rewrite the running synth.

Build the app with `CL1/Tools/zig build install` at the repository root. To regenerate all five projects and chains run `WRITE_WITCH_KING=1 CL1/Tools/zig build test-app -- "Witch King five"` and `WRITE_WITCH_KING=1 CL1/Tools/zig build test-app -- "user chains restore"`.
