# KOBOL Expander, K-2, Model D and CAT

Open [Analog Desktops](Analog%20Desktops.symbiosis) and choose **Save As** to start with all four instruments on channel 1. Each has a blank 16-step clip. The project works offline. Notes, control output and audio monitoring start off.

To use another channel or add instruments to an existing song, open **View → Mappings → Behringer** and select a synth. The same panel is under **Settings → SYNTHS → ANALOG**.

To prepare just one track offline, drag a widget from Finder onto an empty MIDI track. The editable files are [KOBOL Expander](Widgets/KOBOL%20Expander.symbiosis-widget), [K-2](Widgets/K-2.symbiosis-widget), [Model D](Widgets/Model%20D.symbiosis-widget) and [CAT](Widgets/CAT.symbiosis-widget). For your own layout, copy a file and follow the [widget guide](Widgets/README.md).

![Setup with four independent USB MIDI outputs and the mono input selector](Widgets/Analog-setup.png)

## Connect and play

1. Connect the USB MIDI port of each synth. In **SETUP**, choose a model and match **MIDI CHANNEL** to the hardware. Each synth has its own USB destination, so all four can use channel 1. If you change the channel on this screen you select a different route. To change an existing track, match both **ROUTE** and the **PLAY** page's MIDI output and channel under **EDIT**.
2. Stop playback and recording. Choose **ADD TRACK** for one instrument or **ADD ALL FOUR** for the group. The group skips existing model/channel pairs and checks the remaining outputs before adding anything. With a saved project, select the matching channel and choose **OPEN TRACK**.
3. For sound in Symbiosis, connect a mono audio output from the synth to a line input on your audio interface. Select that interface under **Settings → Audio**. Back in the synth's **SETUP**, choose the input number and press **SET RETURN**. Check **Current**. If you're listening at the mixer, leave the return off to avoid hearing two copies.
4. On the track, choose **Controls → Widget**. Check the track name and return. Tap **NOTES OFF** to enable the instrument and return. Tap a pitch to audition it, tap steps to place that pitch, then choose **LAUNCH**. Change pitch to edit another note on the same step. **PAGE** moves through the clip in groups of 16 steps.
5. Choose **ON MOVE** before using pitch bend or the Model D mod wheel. Only changes are sent, including automation. **ARM PAGE** also sends the current values immediately. The two controls are independent of **NOTES**. Use **DISARM** to stop control output.

![Model D sequencer with a pitch ribbon, sustained bend knob and modulation fader](Widgets/Analog-widget.png)

Drag across the **pitch ribbon** for a momentary bend. It returns to center on release or focus loss. The **Pitch bend** knob holds its position. Double-click the knob or press **CENTER BEND** while the page is armed to restore normal pitch. The ribbon and knob address the same 14-bit parameter.

If you see **NO USB**, check the USB connection and the name in **Settings → MIDI**. A second matching unit can make the output ambiguous. Use unique port names and check **ROUTE** for notes and **EDIT** for the control page. Recheck both destinations before rearming. **MIDI LEARN** opens the existing profile for external controllers or an interface.

## Remember a sound

Open **PATCH SHEET** from the track or the setup panel. The colored values are a local record of physical knob and switch positions. Enter them by hand. The sheet starts with suggested positions and cannot read the analog panel or move its knobs.

| Synth | What you can play over USB | What the sheet remembers |
| --- | --- | --- |
| [KOBOL Expander](Widgets/Analog-kobol.png) | Notes and pitch bend | 29 controls including oscillator shape, sync, PWM source, ADS and gain |
| [K-2](Widgets/Analog-k2.png) | Notes and pitch bend | 37 controls including both filters, envelopes and the external signal processor |
| [Model D](Widgets/Analog-model-d.png) | Notes, pitch bend and modulation wheel (CC 1) | 47 controls including three oscillators, mixer, contours and modulation sources |
| [CAT](Widgets/Analog-cat.png) | Notes and pitch bend | 46 controls including oscillator tracking, sub levels, modulation and VCA source |

The USB port name **K-2** does not identify the revision. The sheet follows the original K-2 panel. On the CAT, try **POLY** on the hardware and put two different pitches on one step. VCO 1 follows the higher note and VCO 2 the lower one. Use **HIGH** for a line-level return.

![KOBOL patch sheet with oscillator, modulation, filter and amplifier controls](Widgets/Analog-kobol.png)

- Drag a knob up or right to increase its value. Zero and 100 are the ends of travel. Double-click to reset a continuous value. Tap a switch to cycle choices. Use **−** and **+** below the selected control for single steps.
- Choose **SAVE + CABLE NOTES**. Write up to three short notes, such as the source, destination and attenuator setting. Press Return after each entry. Enter a new sheet name and choose **SAVE**. Each take needs its own name.
- Choose **LIBRARY → LOAD** and match the panel and cables by hand. If you have unsaved edits, press **LOAD** again to replace them. Opening or loading a sheet sends no MIDI.

![The local sheet library and three cable-note fields](Widgets/Analog-library.png)

Save the sheet separately from the project. Files live in the preset folder under `Behringer/<model>/<name>.patch.json`. When moving to another computer, bring these files with the song and use **REFRESH** in the library.

## Model D global settings

**MODEL D MIDI** changes the hardware. The proposed values start at the manual defaults. Symbiosis does not query the unit. Note the previous settings before changing them.

![Proposed Model D values and the separate SysEx device ID](Widgets/Analog-settings.png)

1. Stop playback and recording. Check that exactly one Model D output is present. Enter the unit's **SysEx device ID** (Poly Chain ID 0–15). The MIDI note channel is a separate setting.
2. Choose key priority, multi trigger, bend range, MIDI transpose, modulation curve or bend mode. The bend range is effective with **Pitch bend mode** set to **Settable**. In Poly Chain mode the hardware limits key priority to low.
3. Choose **REVIEW** beside one setting. Check the destination, device ID, parameter and proposed value. Use **SEND TO MODEL D** within 15 seconds or **CANCEL**. A changed destination or expired review requires another review.
4. Check the result on the instrument. A queued message does not confirm the hardware accepted it. This panel has no broadcast, reset, tuning calibration or firmware commands.

## Verification and references

The Mac exposed separate CoreMIDI inputs and outputs named `KOBOL EXPANDER`, `K-2`, `MODEL D` and `CAT`. The screenshots use simulated devices. Tests cover routing, duplicate names, project recall, pitch messages, return selection, local sheets and addressed Model D commands. Physical playback, bend range, analog audio and responses to SysEx still need a listening pass.

The panel references are the [KOBOL guide](https://cdn-media.empowertribe.com/3c8cdd6dd5414872b4d0a5e729092ffd/QSG_BE_0718-ABY_KOBOL-EXPANDER_WW.pdf#page=13), [KOBOL MIDI test](https://fr.audiofanzine.com/rack-analogique/behringer/kobol-expander/editorial/dossiers/decouverte-du-kobol-expander-de-behringer.html), [CAT guide](https://cdn-media.empowertribe.com/6c16b8be2ce943c1b752376f0c35479b/QSG_BE_0718-AAH_CAT_WW.pdf#page=47), [K-2 guide](https://mediadl.musictribe.com/media/PLM/data/docs/P0DN7/K-2_QSG_WW.pdf#page=32) and [K-2 MK II guide](https://cdn-media.empowertribe.com/0e1a17c6de3348849cecb22c80cddd70/QSG_BE_0718-ABG_K-2-MK-II_WW.pdf#page=32). For the Model D, see the [controller and oscillator sections](https://www.recordcase.de/media/f5/eb/86/1700636265/behringer-model-d-user-manual-en.pdf?ts=1700636265#page=8) and [SysEx command table](https://cdn.mediavalet.com/aunsw/musictribe/lPTDzK3wdkWWOJ6crS6ouA/TKT5Lt2yskq-A4I9aJbgng/Original/QSG_BE_0718-AAC_MODEL%20D_WW.pdf#page=42).
