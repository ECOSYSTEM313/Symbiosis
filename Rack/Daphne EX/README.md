# Daphne EX

[Full panel · Daphne EX](../../Docs/RackPanels.md#daphne-ex)

[Open on macOS](Open%20Daphne%20EX.command) · [Project](Daphne%20EX.symbiosis) · [Track chain](Daphne%20EX.symbiosis-chain) · [Ink Reader](Ink%20Reader.premade) · [Reel Room](Reel%20Room.premade)

![Daphne EX in the 3U rack](Preview/Daphne%20EX.png)

Choose **Instruments → Modular → Daphne EX**, then **Rack → 3U**. The project starts with an empty MIDI clip. Play and sustain one note, then raise the wheel. The scanner adds light, the oscillators change shape, and the relay can retune the upper tones. Press harder for a stronger attack or more level during a sustained note.

## First experiments

1. **Reshape the film.** Drag Ink points A–H vertically. Make A through D low, E through H high. Turn up Shutter Depth. Set Capstan Play to Swing and listen through a full scan. Rate 31 means 0.31 cycles per second. Offset is in degrees. Capstan restarts at a new gate edge.
2. **Hear the tubes.** On Exchange, turn down A and C, raise B and hold a note. Increase Colony Link and Stress. The four simulated tubes heat up, vary in pitch and lose gain. Release the key to let them cool. A high Stress value can nearly silence them.
3. **Isolate the tape.** Raise Splice Wet to 100. Change Heads from Fwd to Split to hear B and D reverse, or Back for all four. Stop the Motor and restart it. Coast controls both transitions. At lower Wet settings the direct input continues through the stop.
4. **Make a new device.** Load Ink Reader under Premade modules and cable its Shape output to the PWM input of a different oscillator. Use **Open → Panel** to choose exposed controls. [Save a new panel](../Workshop.md) with a different name to keep the original.

## Patch map

The first row below the channel holds the keyboard, optical controls, percussion and oscillator bank. The second row holds Colony, Exchange, Shutter, Coil and Splice. Search for Daphne under **Modules → Vintage circuits** for loose parts. Brass sockets have sage collars for audio and orange collars for control signals. Square surrounds indicate outputs. Pitch uses octaves relative to middle C.

| Panel | Mechanism | Independent use |
| --- | --- | --- |
| Capstan | Film transport with speed smoothing, periodic wow, direction, reset and hold | Phase drives Ink. Clock marks divisions. Cycle marks a wrap of the transport. |
| Ink | Eight cyclic density values, interpolation, ten staggered light sensors and asymmetric recovery | With Phase disconnected it scans at 0.25 Hz. Light biases exposure, Lag adjusts response time. Patch Pitch as an octave offset, or use Gate and Edge as triggers. |
| Relay | Clocked probability, actuation delay and contact bounce | A successful decision updates Step by a random semitone interval within Range and emits Hit. A miss keeps the last step and closes Gate. Clocks during actuation are ignored. |
| Contact | Pitch-decaying oscillator with a short noise transient | Gate and Hit strike it. Force controls energy. Click and Env can trigger and shape another device. |
| Beacon | Four keyed test oscillators with contact bounce, detuning and waveshaping | Step transposes the upper three. Use the direct taps for separate routing. Leaving Gate unpatched makes it run continuously. |
| Colony | Four cross-coupled oscillators with individual heat and recovery | Seed accepts audio. Heat adjusts stress. Take A–D individually for separate processing. |
| Exchange | Three audio inputs and two independently accessible mix legs | Select reverses the Fade direction in Swap or switches between A and B in Chop. C adds percussion. Left and Right are separate mono taps. |
| Shutter | Optical low-pass gate and nonlinear tube gain with sag | Gate controls the attack and release. Light sets the optical influence. Set Depth to zero when there is no Light source. Bias opens the keyer continuously. |
| Coil | Three delay lengths with dispersive all-pass stages and a damped common return | Strike Kick with a rising gate for a tank crash or feed external audio to In. |
| Splice | Four read heads, motor inertia, feedback and a seam with adjustable signal loss | Head distances are 0.5, 1, 1.25 and 1.65 times Time at normal speed. Brake accepts a gate. Speed CV adds to the motor target. Return CV changes feedback. |

## Reusable patches

**Ink Reader** combines Capstan and Ink behind a control panel. Its six outputs include the transport clock and all five sensor signals. **Reel Room** sends Coil into Splice. Patch a sound into In and route Out to the channel. Open either panel to reach every control. Install both with [Install Workshop.command](../Install%20Workshop.command). The script preserves existing files.

## Design and limits

The supplied research on Daphne Oram, Delia Derbyshire, Raymond Scott, Silver Apples, the Barrons, the Live Electronic Orchestra, electronic contact percussion and the San Francisco Tape Music Center informed this design. These are behavioral interpretations. The optical panel shares one editable curve across ten offset sensors. It does not import film or provide ten independent drawings. The tubes use reversible thermal attenuation. The tank and tape operate in mono per lane. No hardware measurements were used.

Splice records only into volatile memory. Its loop holds about 1.25 seconds of tape at normal speed. Reverse heads use overlapping windows of 85 ms at normal speed. Splice controls a short dip at the loop seam. The project and chain save controls and wiring. They exclude the contents of the tape and spring buffers. Rewiring resets the affected module. Neither module writes recorded audio to disk.

[Signal path](../../src/rack/devices/daphne_ex/dsp.zig) · [Controls](../../src/rack/devices/daphne_ex/modules.zig) · [Cabinet wiring](../../src/rack/devices/daphne_ex/patch.zig)
