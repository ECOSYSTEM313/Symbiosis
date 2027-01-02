# Drum Station starter kit

[Open the full 128-pad guide](DrumStation.md) · [Pad effects](DrumStation.md#shape-one-pad-with-effects)

[Open the editor guide](GUIDE.md#drum-station) · [Mixer measurements](Optimization.md#graph-and-playback-benchmarks)

## Play the 48-pad kit

Open [Canyon48.symbiosis](Canyon48.symbiosis), select **DRUMS** and press **PAD GRID**. The bottom left is the lowest note of each bank. The starter uses banks A–C of eight. All banks sound together. Switching banks changes which pads you see. The clip starts empty so you can record or enter your own performance.

![The first sixteen pads, with pitch and shell labels](../src/app/assets/canyon48.png)

| Bank | Pads | MIDI keys | Starter sounds |
| --- | --- | --- | --- |
| A | 1–16 | 36–51 | Analog and FM drums, six Skin Drum P1 settings, clap and cymbal. Pads 15 and 16 are free |
| B | 17–32 | 52–67 | Fifteen Grain drums played by independent Wolf 16 samplers. Pad 32 is free |
| C | 33–48 | 68–83 | A mixed percussion bank with Cymbal Gong P1 on pad 48. Pads 43–47 are free |

- Drag a recording onto an empty pad or any step in its row. This creates a Wolf 16 on that pad and leaves your notes alone. Several files fill consecutive pads across bank boundaries, stopping at pad 128. Dropping onto an occupied pad replaces its sound. Undo restores the earlier kit.
- **SYNTHS** puts the drum instruments at the top of the browser. Drag one onto a pad. **SAMPLES** switches to the drum sample collection. **FOLDERS** manages the locations that appear there.
- Tap a pad to hear it. **PAD SOUND** opens the rack controls. The mixer’s **ATTACK** changes the strike and **SUSTAIN** changes the body and tail. Both work on every instrument. Start at zero, try a small attack boost and cut sustain to shorten a roomy sound. Adjust **LEVEL** to leave headroom. The two controls share a stereo detector and bypass at zero. The extreme settings reach about ±12 dB.
- **STEPS** opens the sequencer. **EQUAL** divides a trimmed sample evenly. **ATTACKS** looks for nearby transients. Choose 2, 4, 8, 16, 32, 48, 64 or 128 pieces and press **SLICE**. Start on pad 1 to use all 128. You can review the cut lines and cancel before replacing occupied neighbors.

## Choose an instrument

| Instrument | Starting point |
| --- | --- |
| Analog Kick X1 | Set **PITCH HZ** and **DECAY MS**, then use **BEND** for the initial pitch fall and **BEATER** for the click |
| Analog Snare X1 | Adjust **SNAP** and **TONE** to balance the resonant body and noise |
| Analog Hat X1 | Shorten the decay for a closed hat. Duplicate it with a long decay and put both in the same choke group |
| FM Kick E1 and FM Snare E1 | Tune the sustained note with **ROOT**, **OCTAVE** and **CENTS**. The FM envelope has its own duration. Shorten **FM MS** to leave a clean, pitched tail |
| Skin Drum P1 | **SHELL** selects tom, snare or bass drum. Set **STICK** and **POSITION** for the strike. The bass setting sounds an octave below **PITCH HZ**. Pad labels show the resulting tuning |

The twelve [drum circuits](GUIDE.md#drum-circuits), Kick Trio X1 to String Drum P3, can be put on pads too. There, the key only chooses the pad, so **KEYS** and the jack **Pitch** do nothing.

All of these can also be used as instruments outside the drum rack. The analog trio keeps the controls compact. The tuned voices use oversampled FM, and Skin Drum P1 uses the coupled drum model in Membrane P2.

In Wolf 16, **SOUND** adds fifteen Grain one-shots after **Own sample**. Each gets Wolf’s tuning, filter, envelope and [converter models](GUIDE.md#drums). For a direct comparison, try the same sound with **Studio 16**, **Punch 12**, **Pocket 8** and **Snap 8**. **Variable** lets you sweep **BITS** from 4 to 16. **CRUSH** reduces the sampling clock, while **DRIVE** pushes the input before conversion. The four designs model converter and filter behavior. They have not been matched to measurements from individual vintage units.

## Probability and repeats

![Step editor with Cycle and Group above the drum lanes](../src/app/assets/canyon48-steps.png)

Select a field above the steps and drag vertically on an existing hit. Double-click to reset. For a fill, set the hits to **CYCLE 4/4**, **GROUP 1** and **CHANCE 60**. They play together on about 60% of fourth passes. A second accent in the same group at 30% will only play on passes where the fill also plays. Lowering chance on one hit in a group keeps the same roll and changes its threshold.

| Tracker CYC | Display | Eligible passes |
| --- | --- | --- |
| 0 | All | Every pass |
| 1, 2 | 1st, >1 | Only the first, or every pass after the first |
| 3, 4 | 1/2, 2/2 | Odd or even passes |
| 5–7 | 1/3 through 3/3 | One chosen pass in three |
| 8–11 | 1/4 through 4/4 | One chosen pass in four |
| 12, 13 | 1/8, 8/8 | First or last of each eight |

The condition is checked before chance. Group 0 keeps the independent rolls used by older clips. Groups 1–7 share a roll per pass. The calculation is deterministic, so restarting from the same point repeats the decisions. **REPEATS** divides an accepted hit into up to 16 strikes. Chance gates the entire roll. Offset, reverse, delay, velocity and length stay with that hit. The tracker, piano roll, performance steps and Drum Station edit the same underlying clip.

## Perform with macros

Use **CONTROLS → MY BANKS**. **Shape** links eight macros to 69 parameters across the kit. Try **Weight**, **Snap**, **Hat Tail**, **FM**, **Stick**, **Grit**, **Punch** and **Body**. The remaining banks are **Mix**, **Wolf** and **Timbre**. Press **PIN TO GRID** to use them over Session. You can also assign the pad mixer, including the upper-bank shapers, to a [custom bank](Controls.md).

![The eight performance macros](../src/app/assets/canyon48-controls.png)

Kits start at MIDI key 36, wrap after 127 and finish at 35. Projects from the 16-pad era keep their original General MIDI percussion aliases while an upper pad is empty. Assigning a sound takes over just that key, including notes already recorded on it. Clearing the pad restores its alias. Load a sound first to write steps on one of those keys. On compatible pad controllers, use Up and Down in Keys to switch banks.

## Workflow review

These references cover pad editing, sampling and sequencing. The table tracks what the current rack supports and where further work remains. Sound quality and latency still need separate comparisons.

| Reference workflow | Starting point in Symbiosis | What changed | Remaining difference |
| --- | --- | --- | --- |
| [Pad chains and mixer controls](https://www.ableton.com/en/live-manual/12/instrument-drum-and-effect-racks/) bring the pad, effect routing and choke groups together. [Audio slicing](https://www.ableton.com/en/live-manual/12/converting-audio-to-midi/) maps regions to individual notes. | 16 pads with a drum synth or Wolf 16, level, pan and four choke groups. | Mute and solo are available on the rack and every grid row. Multiple pads can solo together. Users can copy, move or exchange sounds with their mixer settings. | A pad still has one sound source. Each pad accepts three independent inserts from nine processors. Use the track rack for plug-ins or parallel returns. |
| [Sample mapping](https://docs.native-instruments.com/ni-tech-manuals/maschine-software-manual/en/sampling-and-sample-mapping) offers multiple ways to set slice boundaries. [Controller performance](https://docs.native-instruments.com/online-guides/maschine-mk3-manual/en/playing-on-the-controller) includes held note repeat. | Dropping several files filled consecutive pads. Wolf 16 could trim an individual recording. | One recording can fill 2, 4, 8, 16, 32, 48, 64 or 128 pads. The preview and the committed cuts use the same frame positions. Repeats can be set per hit. | Manual slice handles, pressure-controlled live rolls and per-pad velocity layers remain open. |
| [Sample editing](https://cdn.inmusicbrands.com/Software/37/MPC%20Software%20v3.7%20-%20Beta%20User%20Guide%20-%20RevA.pdf#page=159) and [mapping cuts across a kit](https://support.akaipro.com/en/support/solutions/articles/69000859300-mpc-series-convert-your-chopped-samples-into-a-drum-program) make a recording playable across pads. | The user had to prepare a separate file per pad. | Slice a trimmed region in playback order. Each pad has independent audio, pitch, envelope and other sampler controls. Replacement of occupied destinations requires confirmation. | The cuts become separate sounds. Linked regions with shared, adjustable boundaries remain open. |
| [Per-step pattern controls](https://www.elektron.se/media/2026/08/Octatrack-MKII-User-Manual_ENG_OS1.40C_260827.pdf#page=66) let individual triggers change parameters, including events without a note. | The tracker already stored delay, chance, repeats, offset and direction per hit. | The pad grid exposes those fields alongside velocity and duration. Moving a hit across another note preserves both. | Arbitrary device parameter locks and standalone lock triggers require additional playback semantics. Clip automation remains available. |
| [Step sequencing](https://support.apple.com/en-ke/guide/logicpro/lgcpf8b9a06c/mac) provides separate edit modes across a pattern. | A keyboard-oriented tracker and a general piano roll. | Paint or erase hits in one drag. Pick a property to compare and change it across all occupied cells. Pages follow playback or stay on the chosen section. | This view uses sixteenths. The tracker offers other divisions. Independent loop lengths and rates per row remain open. |

The pad grid follows the sample and instrument drop workflow in [this pad editor reference](https://www.ableton.com/en/manual/instrument-drum-and-effect-racks/). [Probability groups](https://www.ableton.com/en/live-manual/12/editing-midi/) and [conditional triggers](https://www.elektron.se/media/2026/10/Digitakt-2-User-Manual_ENG_OS1.17_260930.pdf#page=48) informed the separate **GROUP** and **CYCLE** controls. The [step and substep controls](https://static.roland.com/assets/media/pdf/TR-8S_Reference_eng05_W.pdf#page=20) suggest a further option for varying individual repeats.

The two shaper knobs separate attack and sustain, as in [this transient shaping reference](https://docs.native-instruments.com/ni-tech-manuals/transient-master-manual/en/overview). The [playback clock](https://tal-software.com/products/tal-sampler) and [12-bit sampling](https://www.inphonik.com/products/rx1200-12bit-sampler-instrument/) references informed the choice to combine a sampling clock, a converter and an output filter in Wolf. The DSP is native Zig.

## What survives an edit

- The identifiers for the device, its existing controls and its MIDI keys stay the same. Preset files from the previous folder appear with a **Legacy /** prefix. Saving a new preset leaves the old file untouched.
- Input from a mouse, MIDI or a clip goes through the same mute and solo controls. A muted or empty pad cannot choke another sound. Muting a ringing pad fades it to silence. A new strike is required to sound again.
- A **+** denotes overlapping hits. The grid edits the earliest played note on that pad in that sixteenth. Reversing an erase drag over a stack leaves the other notes intact. The piano roll can reach the individual events.
- **DRUMS TO NOTES** copies the current sequencer pass for the drum lane, then silences that sequencer lane. Recorded notes, other sequencer lanes and their timing stay in place. The edit is refused if the pass cannot fit.
- Equal cuts partition the active trim. The attack detector compares the short-term energy near each cut with the preceding signal. A weak attack leaves the cut on the grid. This keeps the requested pad count predictable. A free-time performance with very uneven accents may need a different trim or count.
- A new kit is staged before publication. A failed cut or a failed audio plan leaves the previous kit available. An imported 16-bit sample retains its PCM values in the new pieces. **Console 4** encodes new four-bit blocks at each cut, so its coloration can change near the boundaries.
- A swap carries a voice's links with it. Replacing a voice with one of the same kind keeps its parameter addresses. Replacing a different synth can remove its old links. Notes stay on their original keys.

## Performance checks

The [drum engine](../src/rack/drum.zig) groups incoming events by pad or choke group and frame. It retains cable order for simultaneous events, skips idle pads and uses fixed storage in the audio callback. The old temporary list had room for 128 events across all inputs. Dense input now uses the full capacity of each incoming cable.

A separate, temporary ReleaseFast benchmark used a rack of 16 FM Drum E2 pads with 64-frame buffers on the M3 Pro. Median idle time fell from 156 to 27 ns per block. A burst of 127 triggers in reverse frame order fell from 116.6 to 66.4 µs. The 128-trigger ordered case measured 70.6 and 68.1 µs respectively. The single-hit case measured 51.8 and 53.2 µs. The clearest wins were idle racks and out-of-order events. The [reusable mixer benchmark](../tools/bench_rack.sh) measures a different workload.

Run `zig build test-app -- CANYON` for the [engine](../src/rack/drum_tests.zig), [kit edits](../src/app/canyon_tests.zig), [editor](../src/app/ui/canyon_tests.zig) and [old preset](../src/app/presets.zig) checks. Use `zig build test-synth test-plug` to cover the component instruments and plug-in builds.

The next live check is to play a dense roll on two controllers, mute a sustained pad while a second pad in its choke group plays, and compare the monitored output with a recorded pass at the smallest stable buffer size. Hardware latency and pad pressure response still need that listening test.

### 48-pad playback check

An isolated ReleaseFast benchmark on an Apple M3 Pro measured the kit mixer at 48 kHz with 64 stereo frames per call. Each case warmed up for 256 blocks and measured 4,096 blocks per run. Active pads retriggered simultaneously every 16 blocks. These are median times across three run medians.

| 48 sounding pads | Shaper bypassed | Attack +65, Sustain −40 |
| --- | ---: | ---: |
| Analog Kick X1 | 64 µs | 84 µs |
| Wolf 16, same imported mono test tone on each pad | 149 µs | 167 µs |

Wolf caches playback coefficients and skips unused keyboard voices. Before that change the equivalent Wolf medians were 315 and 332 µs. A 96,000-frame comparison including all ten models and live parameter changes matched the prior output bit for bit. The 1,333 µs audio period also has to cover the rest of the DAW, operating system scheduling and device I/O. The benchmark excludes those costs and does not establish a live polyphony guarantee.
