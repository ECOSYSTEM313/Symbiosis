# Roland SH-4d with Symbiosis

For the complete instrument, plug in the synth, stop playback and choose **View → Mappings → Roland → SH-4d → MAP 5 PARTS**. The **Mappings** folder in the left browser groups devices by manufacturer. You can also open the SH-4d panel from **Settings → SH-4d** or the **SH-4d** button on the main MIDI input row.

Opening the page leaves your existing routes alone. For audio alone, skip **MAP 5 PARTS** and go straight to [recording](#record-the-synth) or [stereo playback](#play-the-daw-through-the-sh-4d).

Keep **Help → SH-4d Quick Reference** open next to the mixer. The window has zoom, fit and print controls. The same [one-page card](SH-4d%20Quick%20Reference.pdf) works away from the DAW.

## Play a rhythm from Symbiosis

1. Stop playback, click **MAP 5 PARTS** and click **OPEN** beside Rhythm. Each part gets its own track. The five tabs switch tracks while keeping the same scene. Return at any time with **Controls → Widget**.
2. Click **NOTES OFF** to enable the output. Select a pad in the 4 × 4 grid. The lower-left pad sends note 36. The pad arrows switch between instruments 1–16 and 17–26. A pad with a line beneath it already has hits in the clip. Your kit determines the sound assigned to each pitch.
3. Set **Velocity** and **Gate** for the next hit. Gate is a percentage of a sixteenth note. Tap one or more step buttons on the right. Tap again to erase just that pitch at that step. Choose another pad to layer hits. Each page holds 16 steps. Editing a later page extends the clip.
4. Press **LAUNCH**. The DAW plays the notes over MIDI, so you can leave the SH-4d pattern stopped. A second press stops this clip. If the internal pattern starts too, check the output **CLOCK** setting in MIDI.
5. Switch to **Part 1** through **Part 4**. The same grid becomes a chromatic keyboard. Pick pitches with the pads, change octave and write steps just as for drums. Multiple pitches can occupy one step. The clip arrows select other scenes. Everything stays editable in the regular clip editor.

![Symbiosis hardware widget with SH-4d rhythm pads and steps](Widgets/Rhythm.png)

For the drum track alone, drop [SH-4d Rhythm](Widgets/SH-4d%20Rhythm.symbiosis-widget) onto an empty MIDI track. The [widget guide](Widgets/README.md) shows how to build your own control pages and pad labels. The [Push mapping](PUSH_1.md) also recognizes the external drum lane.

## Use an audio return with FX

Choose **USE INPUT** in SH-4d settings. In the widget, enable **NOTES** and then **+ IN** to hear this part through its MIDI track. **ROUTE** opens the instrument's full port and return controls. Keep the synth's USB loopback off. Leave monitoring off on any separate recording tracks using the same signal.

Select **FX** to add Echo or Reverb and adjust parameters on the return. Click an effect's name to cycle through the chain. **EDIT** opens all its parameters. Use **⌘M** to map controls. These effects run inside Symbiosis. Roland's MIDI charts do not list dedicated MFX parameter CCs. You can record the SH-4d's own processed sound using the stereo mix.

## Record the synth

1. Stop playback. Choose **USE INPUT**. This sets the audio input for the whole session and keeps the current playback device. Check other tracks using numbered inputs before recording.
2. Choose **+ MIX** for one stereo recording with the synth's mix, or **+ PARTS** for five tracks you can mix and process independently. Use **+ TRACK** for a single pair. The meters show signal once the input opens. If macOS asks, allow Symbiosis microphone access for the interface.
3. Click **DONE**, arm the audio tracks you want and start recording. For a single take in Session, click an empty slot on an armed audio track. Monitoring starts off so you can listen directly on the synth. To hear effects in Symbiosis, monitor the appropriate track through a separate output.
4. Save the project. Repeating a group button fills in missing tracks and reuses tracks with the original names and matching inputs. Renamed tracks are left alone. Undo removes a group added together.

| Source | Input pair in Symbiosis | Starting MIDI channel |
| --- | --- | --- |
| Stereo mix | 1/2 | — |
| Part 1 | 3/4 | 1 |
| Part 2 | 5/6 | 2 |
| Part 3 | 7/8 | 3 |
| Part 4 | 9/10 | 4 |
| Rhythm | 11/12 | 5 |

The [USB channel order](https://cdm.link/roland-sh-4d-polysynth/) is fixed independently of MIDI channels. You can record the mix and parts together. Mute the reference mix when playing back the parts to avoid doubling. The analog **MIX IN** jack feeds the SH-4d outputs and headphones only. [Roland rear panel guide](https://static.roland.com/manuals/sh-4d_v200/en-US/8641972386184715.html)

If you only see stereo, install the appropriate [Roland driver](https://www.roland.com/us/products/sh-4d/downloads/) and set **USB Driver** to **VENDOR** on the synth. Restart the SH-4d after a driver mode change. Check **USB Out Lev** if its signal is low. When combining interfaces, use [Studio Consoles → Interfaces](INTERFACES.md) to manage the merged channel order.

## Play the DAW through the SH-4d

Start with the volume low. On the synth set **USB In to MFX** to **OFF**. When enabled, the USB return feeds back into the USB recording signal, even with the pattern effect off. [Roland system settings](https://static.roland.com/manuals/sh-4d_v200/en-US/8674445986221579.html)

Click **USE OUTPUT**. The DAW master goes to the stereo USB pair, left on 1 and right on 2. Adjust **USB In Lev** on the synth. Pan tracks hard left or right to use the two sides separately. Check tracks assigned to other hardware outputs in **Settings → Audio → OUT**. Choosing the output leaves your input selection alone.

This Mac remembers the selected audio interface by its Core Audio identifier. Reconnect on the same port and check the selected buttons. A missing selected input stays silent. If the selected output disappears, Symbiosis can play through the Mac default until it returns. Re-select a device if a different USB port gives it a new identifier.

## Map the knobs and keyboard

1. In the SH-4d system settings turn **Tx CC** on and **USB-MIDI Thru** off. Match the five **CHANNEL** selectors to **Part 1 Ch** through **Part R Ch**. Set distinct channels before mapping. Check **NOTES** on the main **SH-4d** input in **Settings → MIDI** to record keys.
2. Click **MAP 5 PARTS**. This creates five MIDI tracks and enables **MAP** for the main input. The four Tone tracks each have 28 links to MIDI Control devices. Rhythm has a note track. The separate **SH-4d CTRL** port is left available. Each note route uses Hardware Synth and begins muted. The main MIDI output becomes reserved for routed notes.
3. Click **OPEN** for Part 1 and turn Cutoff. Its first MIDI Control knob should move. Select Part 2 on the synth and repeat. Only Part 2's knob should change. You can record automation or link other controls as usual. If pickup is active, move the knob through the current value.
4. **ARM PAGE sends all assigned values in that MIDI Control device.** Values start at 64, with no request for a patch dump. Move the corresponding knobs or set values in the DAW before arming a bank. To play clips on the synth, turn on **NOTES** in the widget. This unmutes the part’s **Hardware Synth** device. Avoid monitoring MIDI back to the same locally sounding part while performing.
5. Save your project. The generated tracks keep their own configuration. The setup channel selectors apply to new mappings. Use MIDI Learn for an existing track or to change an assignment.

| MIDI Control device | CCs in knob order |
| --- | --- |
| Filter | Cutoff 74, resonance 71, high pass 79, tracking 78, attack 82, decay 83, sustain 28, release 29 |
| Amp and drive | Attack 73, decay 75, sustain 31, release 72, level 7, pan 10, filter envelope 81, drive 90 |
| LFO and pitch | Rate 16, fade 20, pitch depth 18, filter depth 19, amp depth 80, mod wheel 1, pitch 21, timbre 77 |
| Oscillator | Sliders 1–4 on 85, 86, 87 and 88 |

For a single, performance-oriented bank, select an unfrozen MIDI track and choose **BANKS** for a part. In **FACTORY**, use the page arrows for **Tone**, **Filter**, **Amp**, **LFO** or **Oscillator**. Check the channel and click **ADD MIDI CONTROL**. These eight-knob pages share some controls. Avoid arming two devices that send the same CC on the same channel. **NOTES** for Rhythm opens **NOTES OUT**. See [MIDI Learn](MIDI_PROFILES.md).

The [Tone chart](https://static.roland.com/manuals/sh-4d_v200/en-US/8752653986330635.html) describes these controls and the effect of Matrix settings. The [Rhythm chart](https://static.roland.com/manuals/sh-4d_v200/en-US/8753165986331403.html) lists notes and no CC assignments.

## What was checked

On the connected Mac the SH-4d exposed 12 audio inputs and two outputs at 44.1 kHz. The main MIDI input delivered CC 74 and 71 on channels 1 and 2 and drum notes 36–48 on channel 5. Channels 3 and 4 are editable starting values. Pitches 49–61 continue the observed range chromatically to cover [Roland’s 26 instruments](https://static.roland.com/manuals/sh-4d_v200/en-US/8646119586188555.html). Those upper pitches still need a physical check. The driver supplied no channel names. Tests cover simulated channel separation, reconnect, MIDI replay and project recall. Check each physical audio pair, output level and outgoing synth automation on the unit before playing live.
