# Vesta1 Orbit

[Full panel · Vesta1 Orbit](../../Docs/RackPanels.md#vesta1-orbit)

![Vesta1 Orbit in the native 3U rack](Preview/Vesta1-Orbit.png)

[Open the assembled cabinet](Open%20Vesta1%20Orbit.command) or double-click **Instruments → Cabinets → Vesta1 Orbit** in Symbiosis. Select the MIDI track, press **M** for keyboard input or connect a controller. The clip is empty. Hold a note for at least six seconds and listen to the changes in brightness. The wheel speeds up the LFO and shortens the envelope delays on the next note. Pressure opens the ladder.

Select **Rack → 3U** for the [custom panels and control layout](../Panels.md).

## Play the cabinet

- **For a wide string pad**, raise the second Vesta1 Mix’s Level. Its three oscillators play nine cents above the root and eleven cents either side of the octave. Keep the first bank up for the low octave.
- **For a steady sound**, set Vesta1 Relay Depth to zero. This leaves the original three delayed envelopes and LFO in place.
- **For sharper pulses**, reduce Relay Glide MS from 65 to 8. Turn up Depth gradually. The switch drives both the upper bank’s pulse widths and the shared ladder cutoff.
- **For a darker space**, lower Hot Spring Tone Hz. The final Mix module blends the filtered dry signal on A and a fully wet spring return on B. Set B to zero for a dry comparison.
- **For a hollow timbre**, raise Causeway Mix from 42% and lower the 350 Hz and 700 Hz bands. Causeway sits before the spring send.

## Follow the cables

Two Vesta1 Triad pitch controllers feed six Vesta1 oscillators. Each bank has its own Vesta1 Mix. Both mixers feed one Vesta1 VCF ladder per voice. Vesta1 Lag, three Vesta1 Env envelopes and Vesta1 Prism shape the filter. Vesta1 VCA applies velocity, amplitude and stereo spread. Causeway filters the summed voices. Hot Spring adds a parallel return.

Open **Rack → 3U → Cables** to follow the routing. Search **Modules → Envelopes and LFOs** for the two new controllers.

### Vesta1 Steps

Each note starts its own three rows of eight bipolar control voltages. The default eighth-note interval gives two seconds per row at 120 BPM. No pitch jack is connected to the sequencer in this patch. Change A1 through C8 to draw new motion. The three-line graph shows the programmed levels.

- Run starts on stage one and holds the last voltage on release. An unpatched Run plays continuously.
- Step follows tempo. A cable into Clock takes over, advancing on rising edges. Gate follows the external clock pulse or the internal Gate % setting.
- Length selects one to eight stages. Skip jumps over a stage, Stop holds its voltages and closes Gate. Reset or a fresh Run restarts playback. Cycle pulses for one sample at wraparound.

### Vesta1 Relay

Steps’s Cycle output advances the switch through A, B and C. The keyboard gate resets the selection at each note. Ways selects two or three inputs. Order changes direction. Start chooses the initial input. Depth scales or inverts the selected CV and Glide MS smooths its transitions.

For a different patch, connect a CV to Send. The selected A, B or C output passes that signal and the others output zero. This routing is independent of the smoothed Out jack.

## Build and verify

From the Symbiosis root run `zig build install`, then `zig build test-app -- cabinet`. Regenerate the starter with `SYMBIOSIS_WRITE_VESTA1_ORBIT=1 zig build test-app -- 'Vesta1 Orbit starter'`. The instrument is a native, polyphonic interpretation of a modular cabinet. It runs locally and has no training or recording requirement.
