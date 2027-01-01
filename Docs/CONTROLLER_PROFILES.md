# Controller profiles for live sessions

Open **Settings → MIDI**. Turn on **MAP** for the control input. Click **SURFACE** or the name beside it to check the automatic choice or pick a profile. Enable **LIGHTS** on the matching output for feedback and mode changes. Leave **NOTES** enabled on the input you play.

Start with a clip in the first track and first scene. Check that the upper-left pad launches it in Session and that a keyboard note only plays the instrument. An empty Session pad can stop a playing track. These are software mappings. The new profiles and port assignments have simulated MIDI checks and still need testing on physical controllers.

Open **Help** for printable **Quick Reference** windows for Launch Control XL, SH-4d, Push 1 and APC64. Each supports zoom, fit and printing offline.

## Which port to use

| Controller | Surface and setup |
| --- | --- |
| Push 1 | Pick **Push** on the User Port. See [Working with Push 1](PUSH_1.md) for paging, sequencing and the LCD. |
| Push 2 and 3 | Use **Push 2** on User or **Push 3** on Live in controller mode. Symbiosis drives the MIDI controls and lamps. Both displays stay dark. |
| Akai APC64 | Use **APC64 DAW** for MAP and LIGHTS. Keep **APC64 Notes** for playing. See [APC64 setup](APC64.md) and the [printable card](APC64%20Quick%20Reference.pdf). |
| APC40 and APC40 mkII | Choose the matching generation for the 8×5 launcher, mixer and encoder rings. |
| APC mini and APC Key 25 | Pick the original or mk2 profile. The [mk2 port order](#apc-mini-mk2-and-apc-key-25-mk2) differs between the two. |
| [Launchpad X, Mini MK3, Pro MK3](LAUNCHPAD.md) | Use the MIDI port. LIGHTS lets Symbiosis switch into programmer mode. |
| Earlier Launchpads | Use **Launchpad Pro** on Standalone with Programmer set to channel 1, **Launchpad MK2** for MK2, or **Launchpad** for the original, S and first Mini. |
| Launchkey MK3, Mini MK3, MK4 | Use the DAW port for pads and knobs. Keep the other port for playing. Mini MK4 shares the **Launchkey MK4** profile. |
| [Roland SH-4d](SH-4D.md) | Choose **Settings → SH-4d** for five MIDI tracks, the mix and individual USB parts. Use **SH-4d** for notes and knobs. [Print the card](SH-4d%20Quick%20Reference.pdf). |
| [Launch Control XL and Mk2](LAUNCH_CONTROL_XL.md) | **A MIX** on Factory 1, **B DEV** on User 1. Each layer has its own learned controls. [Open the starter](Open%20Launch%20Control%20XL.command) or [print the card](Launch%20Control%20XL%20Quick%20Reference.pdf). |
| Launch Control XL 3 | Use the [DAW port on XL 3](https://userguides.novationmusic.com/hc/en-gb/articles/27840433609362-MIDI-on-Launch-Control-XL-3), leaving MIDI for custom modes. |
| Korg nano series | Choose the matching [nanoKONTROL](#korg-nanokontrol) or manually select a [nanoPAD](#korg-nanopad-launchers) for clips. |
| Midi Fighter Twister | Turn the upper eight encoders for device parameters and press for scenes. Turn the lower eight for levels and press for mutes. This assumes CC 0–15 on channel 1 for turns and channel 2 for presses. |
| monome Grid and Arc | Use the [serialosc bridge](MONOME.md) for Grid 64, 128, one half of a 256, or Arc. |
| Arduino, Teensy and other USB MIDI builds | Choose [DIY 8x8](#diy-8x8) or [teach Symbiosis your own layout](GUIDE.md#build-your-own). |

## APC mini mk2 and APC Key 25 mk2

Akai numbers the ports from zero in the [mini mk2 protocol](https://cdn.inmusicbrands.com/akai/attachments/APC%20mini%20mk2%20-%20Communication%20Protocol%20-%20v1.0.pdf#page=16) and [Key 25 mk2 protocol](https://cdn.inmusicbrands.com/akai/attachments/APC%20Key%2025%20mk2%20-%20Communication%20Protocol%20-%20v1.1.pdf#page=15). If your computer numbers ports from one, use the MIDI labels below.

| Profile | MAP and LIGHTS | NOTES | Upper-left pad in Session |
| --- | --- | --- | --- |
| APC mini mk2 | Control / MIDI 1 | MIDI 2 in hardware Note mode | Note 56 on the 8×8 grid |
| APC Key 25 mk2 | Control / MIDI 2 | Keys / MIDI 1, including sustain | Note 32 on the 8×5 grid |

Use Session mode for clip launching. Both profiles expect pad presses on channel 1 and send RGB feedback on channel 7. If the keyboard launches clips, choose **NO SURFACE** on the Keys input and check the Control input. The original APC Key 25 shares one port between its keys and controls.

## Korg nanoKONTROL

For the original nine-strip **nanoKONTROL**, use factory Scene 1 on channel 1. The CC numbers follow the [KONTROL Editor factory screenshots](https://discourse.zynthian.org/t/new-control-device-manager-controller-device-drivers/8593?page=2#post_37). The profile receives controls without sending lamp or configuration messages.

| Control | CC numbers in order | Symbiosis action |
| --- | --- | --- |
| Faders 1–8 | 2, 3, 4, 5, 6, 8, 9, 12 | Track levels |
| Knobs 1–8 | 14–21 | Pan |
| Upper / lower buttons 1–8 | 23–30 / 33–40 | Mute / solo |
| Fader / knob 9 | 13 / 22 | Master level / first device parameter on the current page |
| Upper / lower buttons 9 | 31 / 41 | Previous / next bank of eight tracks |
| Transport | 47, 45, 48, 49, 46, 44 | Previous marker, play, next marker, loop, stop, record |

The eight-strip **nanoKONTROL2** has its own profile. Set global channel 1 and enable LIGHTS for native mode, solo, mute and arm feedback. The Studio model has a different layout.

## Korg nanoPAD launchers

Both models start as instruments. To launch clips, select the profile manually and use channel 1. Each hardware **SCENE** selects two rows of the Session grid. Pressing SCENE alone changes the pad assignments. A pad press launches the clip. Choose **NO SURFACE** to return to drumming. Neither profile sends lamp data or writes hardware presets.

| Hardware scene | Session rows | nanoPAD2 factory notes | Original nanoPAD custom notes |
| --- | --- | --- | --- |
| 1 | 1–2 | 36–51 | 36–47 |
| 2 | 3–4 | 52–67 | 48–59 |
| 3 | 5–6 | 68–83 | 60–71 |
| 4 | 7–8 | 84–99 | 72–83 |

**nanoPAD2** covers eight tracks. The [factory scenes](https://discourse.zynthian.org/t/new-control-device-manager-controller-device-drivers/8593?page=2#post_37) count up each column from the bottom. In Scene 1 the upper row is 37, 39, …, 51 and the lower row is 36, 38, …, 50. Turn off Gate Arp and Touch Scale to avoid repeated triggers or note messages from the XY pad. See [Korg’s parameter guide](https://cdn.korg.com/us/support/download/files/777365a633e9a081137334135d762e78.pdf?response-content-disposition=inline%3Bfilename%3DnanoPAD2_PG_E1.pdf&response-content-type=application%2Fpdf%3B#page=7).

**Original nanoPAD** covers six tracks and requires a custom template. Save your existing scenes in KORG KONTROL Editor first. Assign one momentary note per pad, left to right across the top row, then the bottom row. Scene 1 starts with 36–41 above 42–47. Continue through Scene 4 using the table. Leave Roll and Flam off. See the [nanoPAD manual](https://cdn.korg.com/us/support/download/files/9e439603c3ac7c42af108f8c87608083.pdf?filename=&response-content-disposition=inline).

## DIY 8x8

Name the USB MIDI input and output **Symbiosis DIY 8x8** for automatic selection. Generic Arduino and Teensy ports stay available to instruments. The profile uses channel 1. Implement only the controls you need.

| Message | Assignment |
| --- | --- |
| Notes 36–99 | Bottom row 36–43, next row 44–51, top row 92–99. Send Note On with velocity, then Note Off on release. |
| CC 16–23 / 24–31 | Select track / launch scene |
| CC 40–43 | Session, Keys, Steps, Mixer |
| CC 44–47 | Left, right, up, down |
| CC 48–51 | Hold Select to open a clip silently, Shift, page up, page down |
| CC 52–55 | Play, stop transport, record, stop all clips |
| CC 70–77 / 78 / 80–87 | Track levels / master level / pan |

Send button CCs as 127 on press and 0 on release. Faders and pan use absolute values from 0 to 127. With LIGHTS enabled, listen for Note On at each pad’s note number. Velocity 0 turns it off, 1 means playing or queued, 3 means recording and 5 means a populated idle slot or an active control. Button LEDs use their CC numbers with values 0 and 127. Keep LED updates separate from physical presses to avoid a MIDI feedback loop.

For a first check, send `90 5C 7F` then `80 5C 00` in hex to tap the top-left pad. Send `B0 33 7F` then `B0 33 00` to page down eight scenes in Session. Open **SURFACE → MONITOR** to compare the incoming bytes. Project mappings take priority over surface controls.
