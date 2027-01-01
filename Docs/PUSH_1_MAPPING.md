# Push 1 · Session mapping review

[Playing guide](PUSH_1.md) · [Hardware check](Check%20Push%201.command) · [Silent eight-track project](Push%201%20Session.symbiosis)

## What we measured on January 1, 2027

macOS identified the original Akai Ableton Push. CoreMIDI exposed both directions on **Ableton Push User Port** and **Ableton Push Live Port**. The built-in profile matches the User name. We sent temporary lights and four-line display prompts to that port. A guided pass received the following eight controls in sequence, each with a release. An independent monitor saw those events on the User input.

| Physical control | Measured message | Current action |
|---|---|---|
| Session | CC 51 | Show clips and level encoders. Shift + Session opens a bank overview. |
| Top-left pad | Note 92 | First visible slot. Select + pad opens it silently. |
| Sixth scene from the top | CC 38 | Scene six in the bank, or 1/8 in Note. |
| Repeat | CC 56 | Retrigger held playable pads at the selected division. |
| Scales | CC 58 | Hold for the root and scale picker on a melodic clip. |
| Clip | CC 113 | Reveal a clip. Shift + Clip starts Starling Melody on audio. |
| Double | CC 117 | Double a MIDI loop. Duplicate + pad still uses CC 88. |
| Master button | CC 28 | Toggle master focus. The separate level encoder is CC 79. |

This pass established the addresses and releases. The new actions were tested in software. They still need an end-to-end performance check, including display contrast, lamp colors and latency. We also saw repeated small relative changes on encoder eight, CC 78, including values 1 and 127. Check again hands-off before a show, since these can move a level. The cause is undetermined.

## Complete the physical check

On macOS with the command line developer tools installed, close other apps that respond to Push. Put the controller in **User** mode. Double-click **Check Push 1.command**. It uses the original Push User Port only. The monitor sends temporary LED and LCD messages. It does not open a song, send transport commands or change the controller mode.

- Tap and release the illuminated controls in any order. A completed control goes dark. Try rolling two fingers across each row and check for any lights left on. The default pass tests **88** controls, including both rows below the LCD, the eight scene buttons and all 64 pads.
- Hold **Select + Shift** for one second to finish early. The check also ends after five minutes or on Ctrl-C. Terminal lists the addresses that did not complete a press and release. An unchecked control may simply have been skipped.
- Run the following from the repository root for all **127** pad and button addresses, covering the 64 pads and 63 mapped buttons. The User button switches modes and is intentionally excluded. Encoders, contacts, pressure, pedals and strip travel need a separate check in MIDI Monitor.

```sh
"Docs/Check Push 1.command" --all
```

For a software check without a controller, run these commands from the same folder.

```sh
"Docs/Check Push 1.command" --self-test
TIMES=1 CL1/Tools/zig build test-app -Doptimize=Debug -- Push
```

## How this differs from Live

The [Push 1 manual](https://www.ableton.com/en/manual/using-push-1/) informed Session navigation, the pitch-by-time sequencer and the split playing layout. The Symbiosis profile covers every non-User button in the [first-generation CC chart](https://chor.ist/push/button-ccs.txt). The chart is hexadecimal. All addresses below are decimal. The [MIDI reference](https://chor.ist/push/midi.html) covers notes, touch and display messages.

| Function | Symbiosis behavior |
|---|---|
| Navigation | CC 44–47 move left, right, up and down. Shift pages by eight. Octave Down 54 and Up 55 page scenes in Session and Track, change drum banks or transpose melodic Note. In / Out 62–63 page tracks or device parameters. |
| Clip launching | Session 51 selects the grid. Notes 36–99 run from bottom left to top right. Scenes run from CC 43 down to 36. Select 48 and Shift 49 support silent selection. Hold Shift while pressing Session for the bank overview. |
| Track commands | CC 20–27 select tracks. CC 102–109 mute, or solo with Shift. Stop 29, Mute 60 and Solo 61 temporarily change both rows. Master 28 changes focus. |
| Note layouts | Note 50 follows the instrument. A second press on melodic MIDI opens eight pitches by eight steps. Shift + Note splits 32 steps above 32 playable pads. Fixed Length 90 keeps the original multi-row steps page. There is no fixed-duration recording chooser on this key. |
| Performance | Repeat 56 retriggers individual notes, Accent 57 sets full velocity and Scales 58 changes a MIDI clip’s key. The scale selector edits the clip immediately. Swing 15 delays new offbeat steps. |
| Capture and conversion | [Live’s Capture gesture](https://www.ableton.com/en/manual/recording-new-clips/) uses Record and New. Symbiosis starts recording immediately on Record, so Shift + New opens MIDI Recall. Shift + Clip converts selected audio with Starling Melody. CC 38 remains a scene button. |
| Editing | New 87, Duplicate 88, Clip 113, Double 117, Delete 118 and Undo 119 use the selected clip or a held pad gesture. Shift + Undo is redo. Quantize 116 changes launch timing. |
| Mix and devices | Track 112 opens the pad mixer. Volume 114, Pan & Send 115, Browse 111 and Shift + Pan & Send select level, pan, send A and send B. Device 110 targets parameters. Shift + Device opens a supported Protein starter. Add Effect 52 and Add Track 53 navigate existing devices. For adding devices, browsing sounds and editing send routing use the app. |
| Transport | Play 85, Record 86, Automation 89, Tap Tempo 3 and Metronome 9 control the transport, recording the performance to the timeline, tempo and click. |
| Expression | Encoders use CC 71–78, master 79 and tempo 14. Touch contacts use notes 0–10 and 12. The strip bends melodic notes or selects a drum bank. User 59 is reserved for the hardware. |

## Before a show

- **Bank changes** — Start at scenes 1–8. Press Octave −, then +. Try Shift with each arrow at the edge of the set and jump via Shift + Session. Check that the screen frame and LCD agree and that the current clip keeps playing.
- **Live transitions** — Press Session immediately before a pad, then Note immediately before a pad. The first should launch just a clip. The second should play just a note. Release a held note after switching pages. Try with manual mappings disabled first.
- **Rolls and editing** — Try Repeat before and after a pad, change divisions and release. Test the same gestures while stopped. Choose a pitch silently with Select in Split. Enter a tie, erase it, then check Double and Undo on a copy.
- **Lights** — Check queued and playing clips across a quantization boundary. Check Stop, Mute and Solo on both track rows, change banks, and return to User mode to check all four display rows.

## Software coverage

The automated tests in [push_mapping_tests.zig](../src/app/ui/push_mapping_tests.zig), [push_session_nav_tests.zig](../src/app/ui/push_session_nav_tests.zig) and [push_actions_tests.zig](../src/app/ui/push_actions_tests.zig) exercise the MIDI parser with simulated ports. The [repeat scheduler](../src/rack/pad_repeat.zig) has frame timing, capacity and port isolation tests. They cover a page press, a pad, pressure and bend arriving in the same packet, releasing a silent pad over a held note of the same number, a track change followed by Split, and a Repeat release while the UI queue is full. These checks do not measure physical controls.

When checking audio offline, the practice set intentionally starts silent. Use a temporary copy with a launched clip on the track under test. Put a single hit on the drum lane (3) for Canyon or a note on lane 0 for a melodic track. The empty set alone returns `Silent` from the command-line renderer.
