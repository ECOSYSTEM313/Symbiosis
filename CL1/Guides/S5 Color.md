# S5.3 Color

![Lake Effect in the native Color editor](../Preview/S5-Color.png)

Double-click [Open S5 Color.command](../Open%20S5%20Color.command). Select the CL1 Morph track. Use a MIDI controller or enable the computer keyboard with **M**. Open the rack, click **S5 / Expand** and select **Color**. The starter has no clips. Play a note and use Save As to keep your own version.

## Start with Lake Effect

Hold a low note for eight seconds. Turn **Bloom** down to isolate the original oscillators. Bring it back up and move **Focus** to hear the added harmonics. Slow **Speed** and raise **Sweep** for a wider, slower movement. Press harder on a pressure-sensitive controller to move the band upward. On a velocity-only controller, vary your attack.

Set **Circuit** to 100, **Response** to 0 and move **Cutoff** on Filter + Env. Back on Color, turn up **Heat** and sweep **Bias** through zero. Try **Response** near 50 for a narrow band. Lower **Circuit** to bring the low end back. Compare at similar loudness using **Level** on Perform.

## Color controls

| Controls | What changes |
|---|---|
| Bloom, Focus, Bandwidth | Level, center and width of a separate band spanning harmonics 1–16 |
| Even, Fine | Negative Even favors odd harmonics. Positive favors even. Fine detunes the band up to 18 cents each way. |
| Sweep, Speed | Signed movement around Focus at 0.025–7.025 Hz. A negative sweep reverses the starting direction. |
| Strike, Fall | Signed offset at note onset and its decay time, from 8 ms to about two seconds |
| Touch, Vel Tone | Pressure and note velocity shift the center. Negative amounts reverse their direction. |
| Circuit, Heat, Bias | Blend into the parallel filter, drive its input and change saturation symmetry |
| Feedback, Response | Increase nonlinear feedback. Response moves from low-pass through band-pass at 50 to high-pass at 100. |

The A/B graphs show the original oscillator sources. Bloom adds its own partials before filtering. Flat resets the selected grid only. At high pitches, the extra harmonics fade out near Nyquist. The new filter shares Cutoff and Reso with the original filter. Unison and body can still sound at 100% Circuit. Set Bloom and Circuit to zero to bypass both additions.

## Factory patches

The local comparison WAV at `zig-out/cl1-s5-studio/S5.3 Color.wav` uses the same held note for four seconds per patch, with listening levels adjusted. Try each across the keyboard in **CL1 Morph → CL1**.

| Start | Patch | Playing suggestion |
|---|---|---|
| 0 s | Lake Effect | Hold a chord and increase pressure slowly. |
| 4 s | Rail Current | Play short bass notes and vary velocity. |
| 8 s | Vitreous | Let the bright transient fall into the resonant tail. |
| 12 s | Paper Reed | Play single notes with gradually increasing pressure. |
| 16 s | Slow Dynamo | Hold through a complete sweep and try reversing its direction. |
| 20 s | Ash Choir | Play widely spaced intervals and let them overlap. |

[Workstation setup and rebuild](S5%20Workstation.md) also applies to this build. Older patches keep their original 140 parameter addresses. The new controls occupy slots 140–155 counting from zero. No session data is collected or used for training.
