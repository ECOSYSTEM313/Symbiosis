# Slice X4

Slice X4 turns one stereo source into a playable grid. Four rows can change the cut, playback direction and effects on the same hit. Each row loops at its own length against a shared tempo. The [lit step keys](https://www.roland.com/global/products/tr-8s/) show which steps are active. The panel uses the metalwork and dials from [Wave 16](../Wave16/).

![Slice X4 playing a transient map with four independent rows and a roll on step 14](Panel.png)

## Try the first pattern

1. Open [Slice X4.symbiosis](Slice%20X4.symbiosis). Press **Space**, open the rack and click **SLICE X4 / EXPAND**. The example contains 19 short stereo test hits at 81 BPM. Row A plays the first 16, reverses step 8 and rolls step 14 four times.
2. Choose **LOCK** and tap **A08**. Tap **19** in the waveform. The last hit now plays backwards on step 8. White marks playback and lime marks your selected slice.
3. Tap **B08**. In **STEP**, choose **BP** and drag **CUTOFF**. The filter now accents that one backwards hit. Choose **BASE** to adjust all filter hits that have no cutoff lock.
4. Select the pink row and drag **LENGTH** down to 11. Its spectral accents now land on different cuts as the 16-step row repeats. Tap **C** to mute or restore that row.
5. Use the right arrow on row D twice to switch from **REVERB** through **DELAY** to **GLITCH**. Select **D16**. Try **12b 26k**, raise **CRUNCH** and choose a six-hit roll. **RESET ROWS** brings the original pattern back and keeps your audio.

Use **RACK X** or **Esc** to return to the [compact rack](Rack.png). The miniature grid edits the same pattern. The arrows beside **EXPAND** move through banks of controls.

## Four live presets

Open the device's preset arrow and pick a pattern before loading your clip. The [four starting patterns](Presets/Slice%20X4/) use live input and replace the current device settings and sample. You can undo the change. For another Mac, copy the **Slice X4** folder inside **Presets** to `~/Music/Symbiosis/Presets/`.

| Preset | Try it on | Listen for |
| --- | --- | --- |
| Broken Relay | A drum break | Swung repeats, reversed hits and a short ping-pong echo |
| Afterimage | A voice or chord | The ninth spectral step drifts against the 11-step filter while pitched slices overlap |
| Offset Dub | Guitar or percussion | A seven-step filter and 11-step delay send keep landing in new places |
| Carbon Roll | A loop with sharp attacks | Transient cuts, 12-bit reduction, a short AD envelope and six- and eight-hit fills |

![Carbon Roll with a six-hit roll selected, filter changes, glitch steps and delay sends](Carbon%20Roll.png)

## Bring in sound

Find **Audio effects → Delay and reverb → Slice X4**, or search for **reslice**. Place it after the sound you want to cut.

- **USE CLIP** copies one cycle of the selected Session or timeline audio clip at its opening tempo. The copy includes take selection, warp, pitch, direction, fades and clip effects. Track inserts stay separate. Use it again to pick up later edits.
- **LOAD FILE** opens a sound file. You can also drop audio on the device. Clips and files can be up to 32 seconds. The project embeds the stereo copy, so you can reopen it without the original file.
- **LIVE IN** listens to the rack input. Start the transport and let 16 steps pass. The sequencer plays the previous complete cycle while recording the next. **HOLD** or a high Hold CV keeps that cycle. Live capture is temporary. To keep a source in the project, record a clip and use **USE CLIP**. If a cycle exceeds eight seconds, choose a faster **RATE**.
- **GRID** makes 1–64 equal cuts with **CUTS**. **TRANSIENT** follows attacks, up to 64 slices. Raise **SENS** to catch quieter ones. Tap the waveform in **TRIG** to audition without changing the pattern. A slice number past the last cut wraps around.

Playback follows the project tempo. **RATE** ranges from 1/32 to 1/4 with triplet choices. **SWING** delays every second step. Slice playback follows its recorded sample rate and pitch, so a long slice may be cut off by the next step. Choose **AMP → Poly** with full gate to let up to four hits overlap. **MIX** blends back the sound at the rack input.

## Program the rows

**TRIG** toggles a pad and leaves its locks in place. **LOCK** selects a pad without toggling it. Drag a **STEP** dial, tap the left or right half of a choice, or tap a cut for a Slice row. Editing a lock turns the step on. A colored control and the small marks on the pad indicate locks. Double-click a step control to release one lock. **CLEAR LOCKS** removes the locks from the selected step.

Tap a row name to select it. Its arrows assign one of six targets. Reassignment keeps locks for controls shared by both targets and clears the others. Undo restores the earlier assignment.

| Target | What a lit step can change |
| --- | --- |
| Slice | Cut number, pitch up or down two octaves, level, roll, reverse and gate |
| Filter | Low-pass, high-pass or band-pass, cutoff, resonance, drive, envelope depth and decay |
| Spectrum | FFT freeze, smear or octave up, and the effect amount |
| Reverb | Send and room size. The tail continues after the step. |
| Delay | Digital, tape or ping-pong, send, synced time and feedback |
| Glitch | 12-bit reduction at 26,040 Hz, crush or gate, plus amount and individual roll, reverse, pitch and gate overrides |

All four rows address one playback engine. If two lit rows set the same value, the lower row wins. With a Slice row active, unlit steps are rests. Muting every Slice row returns to sequential playback so the effect rows can play on their own. An unlocked Slice step follows its column.

**ROT** moves cuts and locks together within the selected length. **FILL** turns the row on. **SHUFFLE** picks slices or effect hits using the seed. **CLEAR** erases the row and its locks. **RESET ROWS** restores the four factory rows, assignments, lengths and mutes. These edits support undo.

## Perform and glitch

The **PERFORM** strip sits under the steps. Hold a pad and let go to release it. With **LATCH** lit, each click holds or releases a pad, so several can stay down together. Switching **LATCH** off releases them all.

| Pad | While held |
| --- | --- |
| x4, x8, x16 | Rolls every step. The fastest held pad wins |
| LOOP | Repeats the slice that was playing when you pressed |
| REV | Plays backwards |
| -12, +12 | An octave down or up |
| STOP | Slows like a tape over one beat, then runs up again |
| SCAT | A random slice on every step, about half of them backwards |
| CRUSH | Full bit crush |
| FRZ | Freezes the spectrum |
| ECHO | Throws the sound into the delay. The tail stays after release |

The six knobs give each step a chance of being mangled. **JUMP** picks another slice, **STUTTER** rolls, **FLIP** reverses and **WARP** moves the pitch by a fifth or an octave. **CHAOS** raises all four together. **BITS** crushes every step. The dice follow **SEED** and the song position, so an export repeats what you heard.

Pads are saved and automatable settings, but pressing one is not added to undo and is not recorded as automation.

## Shape the sound

- **AMP** offers Mono, Poly and Legato, Gate, AD and ADSR envelopes, fine tuning and stereo sticking for rolls. **STICK** has straight, paradiddle and double patterns.
- **MOD** sets a free or tempo-synced filter LFO, its waveform and depth, the cutoff envelope and drive.
- **RANDOM** changes the chance and range of pitch variation. Choose upward or bipolar intervals. Keep the same seed to repeat the choices at the same transport position.
- **MASTER** controls compression, dry/wet mix and volume.
- **Hit** sends a short CV pulse for each trigger, including rolls. **Step** follows the 16-column clock and **Slice** follows the current cut. Try patching **Hit** to another device's trigger input.

To render the example, choose **What plays** in Export. A Slice X4 with an embedded source in Clip mode can render on an otherwise empty track. Choose the length in bars or leave it automatic for four bars. Existing Session or timeline material follows the normal export rules.
