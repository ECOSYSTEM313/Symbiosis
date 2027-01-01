# Atlas Six

![Atlas Six in the native 3U rack](../Preview/Atlas-Six.png)

[Open the assembled cabinet](../Open%20Atlas%20Six.command) or double-click **Instruments → Cabinets → Atlas Six** in Symbiosis. Select the MIDI track, press **M** for keyboard input or connect a controller. The clip is empty. Hold a note for at least six seconds and listen to the changes in brightness. The wheel speeds up the LFO and shortens the envelope delays on the next note. Pressure opens the ladder.

Select **Rack → 3U** for the [hardware-style panels and control layout](Classic%20Panels.md).

## Play the cabinet

- **For a wide string pad**, raise the second Spillway’s Level. Its three oscillators play nine cents above the root and eleven cents either side of the octave. Keep the first bank up for the low octave.
- **For a steady sound**, set Relay 962 Depth to zero. This leaves the original three delayed envelopes and LFO in place.
- **For sharper pulses**, reduce Relay Glide MS from 65 to 8. Turn up Depth gradually. The switch drives both the upper bank’s pulse widths and the shared ladder cutoff.
- **For a darker space**, lower Hot Spring Tone Hz. The final Mix module blends the filtered dry signal on A and a fully wet spring return on B. Set B to zero for a dry comparison.
- **For a hollow timbre**, raise Causeway Mix from 42% and lower the 350 Hz and 700 Hz bands. Causeway sits before the spring send.

## Follow the cables

Two Trident pitch controllers feed six Hydra 42 oscillators. Each bank has its own Spillway mixer. Both mixers feed one Hydra F42 ladder per voice. Twin Lag, three Hydra A42 envelopes and Prism CV shape the filter. Headwaters applies velocity, amplitude and stereo spread. Causeway filters the summed voices. Hot Spring adds a parallel return.

Open **Rack → 3U → Cables** to follow the routing. Search **Modules → Envelopes and LFOs** for the two new controllers.

### Mesa 960

Each note starts its own three rows of eight bipolar control voltages. The default eighth-note interval gives two seconds per row at 120 BPM. No pitch jack is connected to the sequencer in this patch. Change A1 through C8 to draw new motion. The three-line graph shows the programmed levels.

- Run starts on stage one and holds the last voltage on release. An unpatched Run plays continuously.
- Step follows tempo. A cable into Clock takes over, advancing on rising edges. Gate follows the external clock pulse or the internal Gate % setting.
- Length selects one to eight stages. Skip jumps over a stage, Stop holds its voltages and closes Gate. Reset or a fresh Run restarts playback. Cycle pulses for one sample at wraparound.

### Relay 962

Mesa’s Cycle output advances the switch through A, B and C. The keyboard gate resets the selection at each note. Ways selects two or three inputs. Order changes direction. Start chooses the initial input. Depth scales or inverts the selected CV and Glide MS smooths its transitions.

For a different patch, connect a CV to Send. The selected A, B or C output passes that signal and the others output zero. This routing is independent of the smoothed Out jack.

## Build and verify

From the Symbiosis root run `CL1/Tools/zig build install`, then `CL1/Tools/zig build test-app -- cabinet`. Regenerate the starter with `SYMBIOSIS_WRITE_ATLAS_SIX=1 CL1/Tools/zig build test-app -- 'Atlas Six starter'`. The instrument is a native, polyphonic interpretation of a modular cabinet. It runs locally and has no training or recording requirement.
