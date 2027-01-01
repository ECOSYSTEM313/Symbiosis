# Pacific 200

[Open the cabinet](../Open%20Pacific%20200.command) · [Listen to one sustained A3](../Preview/Pacific-200-A3.wav) · [Open the project file](../Pacific%20200.symbiosis)

![Pacific 200 in the Symbiosis rack](../Preview/Pacific-200.png)

Search **Instruments** for **Pacific 200** on a MIDI track. Choose **Rack → 3U** to see the silver panels. Select the track, press **M** or connect a MIDI controller, and hold one key through several cycles. The clip is empty. Dune sequences timbre and articulation while the keyboard controls pitch. The starting patch has eight voices. Set VOICES to 1 for mono, or set UNISON to 2 for four stacked notes.

- Move the **wheel** to increase folding. **Pressure** also moves Kite from the programmed row toward random steps. **Velocity** controls the final amplifier.
- Drag a blue control or a spectral slider vertically. Click the left or right half of a blue switch to change its setting. Orange and red sockets carry control signals in and out. Dark and teal sockets carry audio in and out. The Voices note socket accepts MIDI.
- Search **Modules → Vintage circuits** for a model number or **Pacific** to patch individual devices. The compact view keeps the standard Symbiosis controls.

## Three playable variations

Open each project below in Symbiosis or use the controls to explore the same sounds in the main cabinet. Each project has an empty clip.

### [Wood and Skin](Pacific%20Wood%20and%20Skin.symbiosis)

In Orbit, lower A and D Level to zero. Set Glow Decay to 120 ms and Rise B Fall to 140 ms. Alternate C Mode between Amp and Both on Glow to hear how brightness follows the strike. Reduce Dune to three steps to skip the fifth-stage accent.

### [Slow Glass](Pacific%20Slow%20Glass.symbiosis)

Set Dune Rate to 1/2. Raise Orbit D Level gradually and select Upper on Mirage. Move Shift Hz close to zero for slow beating. For a clearer pitch, return Prism Transfer to zero and bring down the 6.3K and 9K bands.

### [Moving Vowels](Pacific%20Moving%20Vowels.symbiosis)

Set Prism Mix to 100, Focus to 85 and Width to 18. Raise 400, 800 and 1.5K. Row B of Dune moves the center and Trace A widens it with the folded signal. Unplug Scan for manual sweeps. Raise Transfer to impose the spectrum of Tide on the moving bands.

## The nine new modules

![The nine native panels grouped for reference with cables removed](../Preview/Pacific-Panels.png)

Each device has a matching **Pacific** preset under its own **CL1** folder. To restore the bundled presets on another Mac, run `CL1/Tools/install_presets.sh` from the Symbiosis root. It preserves edited copies. A device preset restores settings. Open the full project to get the cables as well.

| Module | Function | Patch idea |
|---|---|---|
| Tide 258 | Dual oscillators with separate tuning, fine offsets, FM, shape and level | Move A toward a ramp and B toward a pulse. Take A and B out separately for independent envelopes. |
| Rise 281 | Four pulse, cycle or hold functions with paired triggering, end pulses and maximum outputs | Use AB pairing to trigger B as A starts to fall. Feed Max AB into one gate. |
| Glow 292 | Four low-pass gates with optical or diode response, individual outs and a sum | Select Both to couple brightness and amplitude. Filter can pass sound with no gate. |
| Kite 257 | Two CV processors with gain, bias and voltage-controlled Y/Z crossfade | Set Gain negative to invert X. Use Fade to blend sequenced with random modulation. |
| Dune 245 | Five stages, three bipolar CV rows, five pulse outs, Run, Clock, Reset and End | Use Once for a single gesture. Run starts at stage one. An external clock replaces the internal pulse width. |
| Orbit 227 | Four stereo inputs with level, pan, front/rear, send and a stereo fold-down | Patch Front and Rear separately for four outputs. Out includes 70% of Rear. |
| Trace 230 | Three stereo envelope followers with threshold gates | Send Gate A to a function trigger to turn dynamics into events. |
| Mirage 285 | Ring modulation and approximate single-sideband shifting | Patch a carrier for ring modulation. At positive shifts, Upper adds and Lower subtracts the offset in Hz. |
| Prism 296 | 16 resonant bands from 50 Hz to 13 kHz, key input, scan, width and odd/even buses | Patch Odd and Even to two channels of Orbit. At full Mix their sum reconstructs the processed signal. |

The other eight modules are Voices, Dandelion, Lyrebird, Fiddlehead, RC Envelope, BA662, Hot Spring and Mix. Their rack labels include Lyrebird 14, Fold X15, Lyra A46 and Spring R06. The four paths into Glow are folded Lyrebird, Tide A, Tide B and shifted Tide B. Rise A follows the keyboard, B follows the pulse train and C and D accent stages three and five. After Orbit and Prism, the envelope and BA662 close the voice before Hot Spring. Mix A is dry and B is the spring return.

## Implementation and scope

The panel references come from [Buchla’s module catalog](https://buchla.com/store/). Pacific uses native Symbiosis drawing, jacks, cables and parameter actions. These are functional interpretations with original layouts, shared control rows and stereo audio. The models have no measured hardware calibration. Mirage uses approximate quadrature filters and some opposite-sideband bleed is possible. Prism transfers per-band envelopes and splits alternating bands between buses.

Build from the Symbiosis root with `CL1/Tools/zig build install`. The launcher opens the local build under `zig-out`. DSP is in `src/rack/pacific.zig`, the panel renderer in `src/app/ui/pacific.zig` and the saved instrument recipe in `src/app/pacific_patch.zig`. The audio preview is peak-adjusted for listening. The project retains the original levels.
