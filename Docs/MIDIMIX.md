# Akai MIDImix

Connect the USB cable and open **Settings → MIDI**. With **MAP** enabled on the input, the factory preset on channel 1 is recognized as **Akai MIDImix**. If the port has a custom name, click **SURFACE** beside it and choose the profile. Enable **LIGHTS** on its output for button feedback.

| Control | Symbiosis action |
| --- | --- |
| Top and middle knobs | Sends A and B when the corresponding return tracks exist |
| Bottom knobs | Pan |
| Eight faders and Master | Track levels and master level |
| Mute | Toggle the track mute |
| Hold Solo and press Mute | Toggle the track solo |
| Rec Arm | Arm an audio track or select a MIDI track for playing |
| Bank Left and Right | Shift by eight visible tracks, stopping at the last full bank |

**PICK UP** waits for a physical knob or fader to cross its onscreen value after a bank change. **SEND ALL** on the controller reports every knob and fader position together. With **JUMP** selected, this can change the entire mix at once.

To take over a single control, turn on **MAP** in the header, click a macro knob in Symbiosis, move the hardware control and turn **MAP** off. Removing the project mapping restores the mixer function. For a custom hardware preset, open **SURFACES**, copy the profile and learn the new messages. The editor shows Solo as a separate row because the hardware sends a second set of notes while Solo is held.

The [Akai user guide](https://cdn.inmusicbrands.com/akai/attachments/MIDIMIX/MIDImix-UserGuide-v1.0.pdf#page=5) covers the panel and Send All. [Akai’s editor guide](https://support.akaipro.com/en/support/solutions/articles/69000856691-akai-pro-midimix-using-the-editor-for-customisation) explains how presets change the messages. The factory addresses and lamp behavior follow the [measured MIDI protocol](https://multeemedia.ca/voicemeeter/2022/%28Unofficial%29%20Communications%20Protocol%20for%20Akai%20MidiMix%20Controller.pdf) and [Ardour’s channel map](https://sources.debian.org/src/ardour/1%3A9.8.0%2Bds-1/share/midi_maps/AKAI_MIDIMix_Normal_Mode.map). Tests use simulated MIDI. Physical lamp feedback still needs a hardware check.

## Other controllers in the same setup

- **Launch Control XL 3** uses its USB **DAW** port for the mixer. The [main USB MIDI port](https://userguides.novationmusic.com/hc/en-gb/articles/27840433609362-MIDI-on-Launch-Control-XL-3) stays available for custom modes and learning. The [DAW mode reference](https://userguides.novationmusic.com/hc/en-gb/articles/27840466544402-Launch-Control-XL-3-programmer-s-DAW-mode) distinguishes the channel 16 knobs and faders from mode and touch reports. The earlier **Launch Control XL** uses factory template 1.
- **Original Push** uses its [User port and User mode](https://help.ableton.com/hc/en-us/articles/209071249-Push-User-Mode-for-custom-MIDI-mappings). Its encoders send relative movement. In Symbiosis, CC 90 opens the Steps page and CC 51 returns to the Session grid.
- **Original APC40** uses the **APC40** profile. Enable output **LIGHTS** for mode initialization, lamps and encoder rings. The [Akai protocol](https://cdn.inmusicbrands.com/akai/apc40/APC40_Communications_Protocol_rev_1.pdf_1db97c1fdba23bacf47df0f9bf64e913.pdf) assigns a separate channel to each track column.
