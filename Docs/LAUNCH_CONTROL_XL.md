# Two layers on Launch Control XL

The original Novation Launch Control XL and Mk2 share one MIDI connection. Symbiosis gives the same knobs and faders two sets of assignments. Use **A MIX** to balance eight tracks and **B DEV** to shape a sound. You can remap controls on both layers. The XL 3 keeps its separate DAW-port mapping.

Open **Help → Launch Control XL Quick Reference** for a floating card with zoom and print controls. You can also click **HELP CARD** in the XL workshop.

[Print the XL quick reference](Launch%20Control%20XL%20Quick%20Reference.pdf) to keep both layouts beside the controller.

## Start with sound

1. Connect the XL by USB. Close any earlier Symbiosis build, then open [Open Launch Control XL.command](Open%20Launch%20Control%20XL.command) on this Mac. It opens the [eight-instrument starter](Launch%20Control%20XL%20Session.symbiosis) with two effect returns. Use **Save As** for your song.
2. In **Settings → MIDI**, check **MAP** on the **Launch Control XL** input and **LIGHTS** on its matching output. Leave the HUI port alone. The input row has **XL**, **A MIX** and **B DEV**. **XL** opens the surface diagram. Use **PICK UP** if you want a physical knob to pass through the current value before it takes control.
3. Choose **A MIX**. Hold **Factory** on the controller and tap the first button in the bottom Track Control row, or click **A MIX** on screen. Use the third Track Focus button to select **Vela 08**. Play the instrument with a keyboard, Push or the on-screen keys. The starter clips are empty.
4. Turn the third knob in the top row to send Vela to **A Echo**. Turn the third knob directly below it for **B Space**. The third fader sets Vela's level. Start low.
5. Hold **User** and tap the first Track Control button, or click **B DEV**. Turn the first knob for the first parameter of the selected device. The first two faders now set Vela's level and pan. Switch to **A MIX** to return to all eight tracks.

Switching from the screen requires LIGHTS. Physical template changes still work with LIGHTS off. Attaching the XL does not change its preset. If the template has not been announced yet, A is initially shown. Moving a control on channel 1 or 16 indicates User 1, and channel 9 indicates Factory 1. Explicit template reports take precedence. Choose the layer once on the controller if you have programmed different channels.

## What each control does

| Control | A MIX · Factory 1 | B DEV · User 1 |
| --- | --- | --- |
| Upper knobs | Send A for tracks 1–8 | Device parameters 1–8 |
| Middle knobs | Send B for tracks 1–8 | Device parameters 9–16 |
| Lower knobs | Pan for tracks 1–8 | Device parameters 17–24 |
| Eight faders | Track levels | Selected track's level, pan, sends A–F |
| Track Focus | Select a track | Select a track |
| Track Control | Mute | Solo |
| Up / Down | Move the session selection | Previous / next page of 24 parameters |
| Left / Right | Move the track window one strip | Previous / next device |
| Device / Mute / Solo / Record Arm buttons at right | Play, click, loop, record | Play, click, loop, record |

A device with fewer parameters leaves the extra knobs available for mapping. Sends work when the corresponding return exists. The starter includes A and B. Add returns C–F to use the remaining B-layer send faders. The default feedback uses green for mixer knobs, amber for device knobs and yellow for mapped controls. Missing destinations stay dark.

## Give one knob two jobs

1. Choose **A MIX**, press **⌘M**, click a blue target and move the knob. The map lists **F1** and the incoming channel. Press **⌘M** to finish.
2. Choose **B DEV**, press **⌘M**, choose a different target and move the same knob. Its entry shows **U1**. Leave Map mode and test both layers.
3. Save the project. To restore the built-in action for a control, remove its assignment from the map. Selecting an already mapped destination and learning it again replaces the previous source for that destination.

For whole banks use **MIDI LEARN → LISTEN**. Move controls in order, review the current layer's list, pick a destination and apply the bank. A and B keep separate captures. **SAVE** and **RECALL** refer to the selected layer. An old capture made before layer support has no template identity. Relearn it on the desired layer. Keep the XL's hardware presets as they are. Symbiosis only sends temporary template selection and LED messages.

## Device isolation

An assignment stores the CoreMIDI input ID when available, plus the channel, message type and number. An XL assignment also stores the template. Another controller sending the same CC cannot take over an absent named input. If a controller has no stable ID, Symbiosis matches its exact displayed port name. Give identical ID-less ports distinct names. If a driver changes the ID, relearn the assignment on the intended input.

Legacy named maps stay tied to their exact device name. Older maps with no XL layer apply on matching channels across layers. Relearn those once for independent A and B assignments. A pre-existing map with no device name or ID still accepts any enabled input. Check these before playing live.

## What was verified

On the connected original XL port, switching twice between Factory 1 and User 1 produced the two template reports below. Both turns used CC 13. User templates are editable, so other units can send different channels.

| Hardware action | Observed MIDI, hex |
| --- | --- |
| Factory 1 | `F0 00 20 29 02 11 77 08 F7` |
| Upper-left knob in Factory 1 | `B8 0D vv` · channel 9 |
| User 1 | `F0 00 20 29 02 11 77 00 F7` |
| Upper-left knob in User 1 | `BF 0D vv` · channel 16 |

The [Novation reference, pp. 3 and 7–8](https://fael-downloads-prod.focusrite.com/customer/prod/downloads/launch_control_xl_programmer_s_reference_guide.pdf) documents template selection and template-addressed LED updates. The [Components guide](https://support.novationmusic.com/hc/en-gb/articles/4411807214226-Launch-Control-XL-MK-1-and-2-Components-guide) describes editing User templates. Symbiosis follows the stock control numbers for its built-in layout. If your User 1 sends a different CC or note for a control, learn it on B.

The [replay tests](../src/app/ui/xl_tests.zig) cover the measured gestures, identical CCs on identical channels, two XL inputs, screen switching, assignment recall, and feedback bytes. The LED colors, screen-to-hardware switching and remaining physical controls still need a hands-on check.

Build the macOS version from the checkout with `CL1/Tools/zig build install -Doptimize=ReleaseSafe -p zig-out/controllers`.

[Controller profiles](CONTROLLER_PROFILES.md) · [Launchpad checks](LAUNCHPAD.md) · [Push 1](PUSH_1.md)
