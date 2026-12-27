# DRUM CANYON

[Open the editor guide](../README.md#drum-canyon) · [Mixer measurements](Optimization.md#measured-changes-in-symbiosis)

The first design test was whether a player could bring in a recording, try it against the groove, isolate two pads, change a few hits and go back to the performance without rebuilding the part. The result uses the existing drum lane. The grid, piano roll and tracker edit a single set of notes.

## Workflow review

This review compares the manufacturers’ documented workflows with the Symbiosis code and tests. It covers editing and performance features. Sound quality and latency still need side-by-side listening tests.

| Reference workflow | Starting point in Symbiosis | What changed | Remaining difference |
| --- | --- | --- | --- |
| [Ableton Live Drum Rack](https://www.ableton.com/en/live-manual/12/instrument-drum-and-effect-racks/) brings the pad, its chain, choke group and mixer controls together. [Live slicing](https://www.ableton.com/en/live-manual/12/converting-audio-to-midi/) maps regions to individual notes. | 16 pads with a drum synth or Wolf 16, level, pan and four choke groups. | Mute and solo are available on the rack and every grid row. Multiple pads can solo together. Users can copy, move or exchange sounds with their mixer settings. | A pad still has one sound source. Independent effects chains and return sends per pad would allow parallel processing inside the kit. |
| [Native Instruments MASCHINE sampling](https://docs.native-instruments.com/ni-tech-manuals/maschine-software-manual/en/sampling-and-sample-mapping) offers multiple ways to set slice boundaries. [Controller performance](https://docs.native-instruments.com/online-guides/maschine-mk3-manual/en/playing-on-the-controller) includes held note repeat. | Dropping several files filled consecutive pads. Wolf 16 could trim an individual recording. | One recording can fill 2, 4, 8 or 16 pads. The preview and the committed cuts use the same frame positions. Repeats can be set per hit. | Manual slice handles, pressure-controlled live rolls and per-pad velocity layers remain open. |
| [Akai MPC Software sample editing](https://cdn.inmusicbrands.com/Software/37/MPC%20Software%20v3.7%20-%20Beta%20User%20Guide%20-%20RevA.pdf#page=159) and [chops to drum programs](https://support.akaipro.com/en/support/solutions/articles/69000859300-mpc-series-convert-your-chopped-samples-into-a-drum-program) make a recording playable across pads. | The user had to prepare a separate file per pad. | Slice a trimmed region in playback order. Each pad has independent audio, pitch, envelope and other sampler controls. Replacement of occupied destinations requires confirmation. | The cuts become separate sounds. Linked regions with shared, adjustable boundaries remain open. |
| [Elektron Octatrack MKII patterns](https://www.elektron.se/media/2026/08/Octatrack-MKII-User-Manual_ENG_OS1.40C_260827.pdf#page=66) let individual triggers change parameters, including events without a note. | The tracker already stored delay, chance, repeats, offset and direction per hit. | The pad grid exposes those fields alongside velocity and duration. Moving a hit across another note preserves both. | Arbitrary device parameter locks and standalone lock triggers require additional playback semantics. Clip automation remains available. |
| [Logic Pro Step Sequencer](https://support.apple.com/en-ke/guide/logicpro/lgcpf8b9a06c/mac) provides separate edit modes across a pattern. | A keyboard-oriented tracker and a general piano roll. | Paint or erase hits in one drag. Pick a property to compare and change it across all occupied cells. Pages follow playback or stay on the chosen section. | This view uses sixteenths. The tracker offers other divisions. Independent loop lengths and rates per row remain open. |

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

A separate, temporary ReleaseFast benchmark used a rack of 16 Butterfly FM pads with 64-frame buffers on the M3 Pro. Median idle time fell from 156 to 27 ns per block. A burst of 127 triggers in reverse frame order fell from 116.6 to 66.4 µs. The 128-trigger ordered case measured 70.6 and 68.1 µs respectively. The single-hit case measured 51.8 and 53.2 µs. The clearest wins were idle racks and out-of-order events. The [reusable mixer benchmark](../tools/bench_rack.sh) measures a different workload.

Run `zig build test-app -- CANYON` for the [engine](../src/rack/drum_tests.zig), [kit edits](../src/app/canyon_tests.zig), [editor](../src/app/ui/canyon_tests.zig) and [old preset](../src/app/presets.zig) checks. Use `zig build test-synth test-plug` to cover the component instruments and plug-in builds.

The next live check is to play a dense roll on two controllers, mute a sustained pad while a second pad in its choke group plays, and compare the monitored output with a recorded pass at the smallest stable buffer size. Hardware latency and pad pressure response still need that listening test.

