# Working with Akai APC64 and Symbiosis

Use **Session** to launch clips, **Fixed** to edit a Symbiosis clip, and **Note** or **Chord** to play the selected instrument. The built-in **APC64** profile handles the DAW connection directly on macOS. It needs no Live script, Windows editor or custom project.

**Hardware status.** This is a first implementation based on the [community protocol measurements](https://github.com/esazhin/apc64-control/blob/main/PROTOCOL-SPEC.md) for firmware 1.2.1.6 and the [Bitwig controller reference](https://github.com/bitwig/bitwig-extensions/tree/main/src/main/java/com/bitwig/extensions/controllers/akai/apc64). Symbiosis has been tested with simulated messages. The orientation, Shift combinations, colors, display and reconnect behavior still need a real APC64 check.

[Print the one-page APC64 quick reference](APC64%20Quick%20Reference.pdf) for the grid, transport, step editor and touch strips.

## Connect and make a first loop

1. Quit other software controlling the APC64. Connect it by USB. From this checkout, double-click [Open Controllers.command](Open%20Controllers.command) to open the controller build with the [eight-track practice session](Push%201%20Session.symbiosis). The project is shared with Push 1. Its clips start silent. Use **Save As** to keep your changes.
2. Open **Settings → MIDI**. On the **APC64 DAW** input enable **MAP** and check that the surface is **APC64**. Enable **LIGHTS** on its matching output. This is the switch that gives Symbiosis control. The MIDI settings are remembered between launches.
3. Leave **NOTES** enabled on **APC64 Notes**. Keep the Notes, Custom and MIDI inputs free of surface assignments. Leave **LIGHTS** off on those outputs.
4. In **Session**, hold **Shift** and press the second pad from the left in the top row. The first clip on **Slide M3** should open silently. If Shift suppresses that pad on your firmware, hold the encoder down and tap the pad, or select the clip on screen.
5. Press **Fixed**. Each column is one step. Tap a pad, then tap one farther right on a different row. Press **Fixed** again, launch the clip and press **Play** if the transport is stopped. The two notes you entered should play. Repeat on the first track for **Canyon 48** drums.

To build locally from the project directory, run `CL1/Tools/zig build install -Doptimize=ReleaseSafe -p zig-out/controllers`. Close a previous copy of Symbiosis before changing builds.

## Session controls

| On the APC64 | In Symbiosis |
| --- | --- |
| 8×8 pads | Launch a clip. An empty slot can stop that track. The first column is the first visible track and the top row is the first visible scene. |
| Scene buttons | Launch all clips in that row. Hold the encoder down and tap a scene to select it silently. |
| Arrows | Move one track or scene. Hold **Shift** to move eight at a time, including page up and page down. The on-screen frame follows. |
| Encoder | Scroll across tracks. Hold **Shift** to bank eight. In Device and Sends it has the special functions below. |
| Shift or encoder held + pad | Select the clip without firing it. |
| Duplicate + pad | Copy to the next available scene on the same track. |
| Clear + pad | Delete the clip, unless it is recording. **Undo** reverses an edit and **Shift + Undo** redoes it. |
| Track buttons | Select a track. Press a selected group again to fold it. |
| Rec Arm, Mute, Solo, Stop | Choose what the eight track-control buttons do. Rec Arm arms an audio track or selects a MIDI track to play. |
| Play, Record, Stop | Toggle playback, record, or stop transport. **Shift + Stop** stops all clips. |
| Tempo, Shift + Tempo | Tap tempo or toggle the metronome. |
| Quantize | Cycle the clip launch timing. This leaves recorded note positions alone. |
| Fixed | Switch between Session and the Symbiosis step editor. The APC64's own Step Seq button stays available for its internal sequencer. |

The display shows the track and scene range and current strip assignment. Occupied clips use the nearest palette color. A waiting launch blinks green, playback pulses green and recording pulses red. Empty slots are dark or dim red on armed tracks. Color matching is approximate.

## Touch strips

| Mode | What to do |
| --- | --- |
| Volume or Pan | Mix eight visible tracks. Pan has a center indication. |
| Sends | Adjust one send across eight tracks. Turn the encoder to choose A through P. Repeated presses of Sends advance, and Shift + Sends goes back while in Sends. A send needs its return track. |
| Channel | Mix the selected track. Strips 1 and 2 set level and pan. The remaining six adjust sends A through F. |
| Device | Control eight parameters. Turn the encoder for parameter banks or hold Shift while turning to move between devices. Press Device to return to bank 1. |
| Off | Disable strip control and turn off strip feedback. |

Touch a mapped strip to see the track, parameter and value on the OLED in Session. Its position feedback pauses during touch. If **PICK UP** is enabled, slide through the existing value to take control.

## Steps and expressive playing

In **Fixed**, tap a step again to remove it. Hold the beginning and tap a later column in the same row to lengthen a note. Use Left and Right to change pages, or hold Shift to move four pages. Up and Down move by octaves on melodic tracks and by four drum rows on kits. The scene buttons select the first eight pages. Hold **Shift** and use a scene button to set the grid. From top to bottom the divisions are 1/32 triplet, 1/32, 1/16 triplet, 1/16, 1/8 triplet, 1/8, 1/4 triplet and 1/4.

The [reference controller](https://github.com/esazhin/apc64-control/blob/main/PROTOCOL-SPEC.md) sent fixed velocity 127 with no aftertouch in Session. Use its **Note** or **Chord** view on **APC64 Notes** for dynamics and polyphonic pressure. Use **APC64 Custom** for your own pad and strip assignments through [MIDI Learn](GUIDE.md#midi-devices). Symbiosis gives the grid back in native views and leaves the strips alone in Custom. Press **Session** for a fresh redraw.

## Before a show

- **No lights or response** — Check the DAW pair and MAP. Turn LIGHTS off and back on. Symbiosis makes up to three identity inquiries. A wrong product or absent reply keeps the host inactive. A different firmware version produces a warning.
- **A control behaves differently** — Check the song's MIDI map first. An explicit learned assignment takes precedence. Use the built-in APC64 profile for the handshake and display.
- **Changing programs** — Turn off LIGHTS before another host takes over. Normal quit, MAP or LIGHTS off and releasing the surface request DAW mode off. A cable pull, crash or force kill can interrupt delivery. Reconnect, allow a fresh handshake and switch LIGHTS off before handing over.
- **First physical check** — On a copy of a project, verify the top-left and bottom-left pads, scene order, Shift paging, strip endpoints and display. Change to Note and back while playing. Check that quitting releases the controller. Record the firmware, port labels and unexpected messages without sharing the serial number.

## Implementation notes

The DAW port gets a universal identity inquiry. After the matching Akai reply, the host sends `F0 47 00 53 1C 00 01 01 F7` and requests Session. The release ends in `01 00 F7`. Every message is bound to the chosen output endpoint. No editor configuration, firmware or stored project is written. The two OLED rows use 14 printable ASCII characters each.

The [Linux discussion](https://github.com/soyersoyer/sysex-controls/issues/21) points toward the community measurements. The [iapc64](https://github.com/iasai1/iapc64) and [apc64-plugin](https://github.com/iasai1/apc64-plugin) projects illustrate Live-specific workflows. The [Symbiosis driver](../src/app/ui/apc64.zig), [message decoder](../src/app/surface/apc64_report.zig) and [simulated MIDI checks](../src/app/ui/apc64_tests.zig) are written in Zig.

See also [all controller profiles](CONTROLLER_PROFILES.md), [Push 1](PUSH_1.md) and [monome Grid and Arc](MONOME.md).
