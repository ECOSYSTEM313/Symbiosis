# Performance controls

Open [Controls.symbiosis](Controls.symbiosis) in Symbiosis and press **⌥⌘8** or click **CONTROLS** in the master header. The project uses six built-in instruments. You can play them without installing plug-ins or finding samples.

![My Banks with the Enceladus controls and device browser](../src/app/assets/controls.png)

For a drum performance, [Canyon48.symbiosis](Canyon48.symbiosis) comes with four mapped banks. [See the kit guide](DRUM_CANYON.md) for the pad layout and the macro assignments.

## Hardware widgets

Select **WIDGET** for the selected track’s hardware sequencer, MIDI controls and audio return. Try the [SH-4d setup](SH-4D.md), use **+ MIDI WIDGET** or [write a layout](Widgets/README.md).

## Try a performance

1. Open **STEPS** on Enceladus. Tap a few pads in the blank Steps clip. Press **LAUNCH** and start playback.
2. Return to **MY BANKS** and drag **Weight** up. It brings up the low oscillator and the filter's bass compensation together. Try **Cutoff**, **Legato** and the four envelope faders alongside it.
3. Press **SESSION**. The same controls float over the grid. Drag the handle to move them. Switch to **C** to mix, then **D** to play all eight macros.
4. Press **LOCK** before playing. You can switch banks, fold the bubble and play the controls. Unlock to move the bubble, edit assignments or switch views.

![The pinned bank over Session](../src/app/assets/controls-bubble.png)

| Bank | Controls in the example |
| --- | --- |
| A · Enceladus | Weight, filter cutoff, resonance, legato and envelope |
| B · Miranda | Glass, filter, mute, leakage and envelope |
| C · Faders | Six track levels, trim and master |
| D · Macros | Weight, Breath, Glass, Tide, Spread, Strike, Choir and Stage |

**Weight** in A and D is the same knob. The eight macros in D have 20 links between them. Each bank can combine controls from different tracks.

## Build your own bank

Choose **A**, **B**, **C** or **D**. Click **NAME BANK**, type a name, then press Return. Choose an empty tile or tap the numbered header of an occupied tile. Its number appears next to the editing tools.

- For a device parameter, use the track arrows at the top, the **DEVICE** arrows below, and **+** or **–** to page through parameters. Tap one to assign it. **FILL EMPTY** takes unused parameters on the visible page and skips occupied slots.
- To pick something by sight, press **LEARN**. Click a movable knob, choice or fader in the project. The click assigns the control and returns you to the bank. **Esc** cancels. For a plug-in, expose the parameter as a knob in Symbiosis first.
- Pick **KNOB**, **FADER** or **BUTTON**. Drag a knob vertically, touch a fader at the desired level or tap a button to switch between the two ends of the parameter range. Double-click a desktop knob or fader to restore its default.
- **NAME** labels a slot. The arrows beside it swap neighboring slots. **CLEAR** frees the slot and leaves the device in place. These edits support Undo and Redo.
- For a physical controller in the desktop app, press **MAP**, click a blue control and move the hardware. Press **Esc** to finish. The MIDI assignment follows the device parameter, even if you move the tile to a different position.

**PIN TO GRID** places one movable bank over Grid and Session. Use **A–D** on the bubble to switch banks, **–** to fold it, **+** to open it, **EDIT** to return to the full page and **×** to unpin it. The project saves names, control types, assignments, pinned bank and relative position. The active editor tab and folded state belong to the window.

## Play several parameters with one gesture

Choose an empty bank and press **+ MACRO BANK**. Symbiosis adds a Macros device to the selected track and assigns the eight slots. You can also assign an existing macro to a single slot through the device browser.

Select a macro's numbered header and press **+ LINK MACRO**. Click the target knobs on any track or move a parameter in a plug-in window. Click a linked knob again to remove it. Press **Esc** to finish linking. In the link list, set each target's start, end and curve. Reverse one range to create a crossfade. The usual [macro CV inputs, clip automation and MIDI assignments](GUIDE.md#macros) still work.

## Mix and edit steps

[**MIXER**](../src/app/assets/controls-mixer.png) pages through eight tracks at a time. Tap a track name to select it or use **MUTE** under its fader. The desktop master stays visible across banks.

[**STEPS**](../src/app/assets/controls-steps.png) edits the selected MIDI clip in pages of 16 steps. Use the scene arrows to change clips or **+ CLIP** to create one on a MIDI track. The row buttons change pitch or select a pad when the track is playing the Drum Station lane. A tap adds a one-step note or removes one onset in that row. Other pitches and notes sustained from earlier steps stay intact. **CLIP SEQ** toggles the clip's separate sequencer. It can stay off while you enter notes by hand. Recording, frozen tracks and audio clips disable step editing.

## Use a Linux touchscreen

Prepare and save the banks in the desktop editor. Copy the project and its audio files to the player. Use built-in devices for a portable set. The Linux player does not host plug-ins or write edits back to the project.

![Linux Controls showing an example bank of knobs, horizontal faders and buttons](../src/app/assets/linux-controls.png)

**PERFORM** has scenes, the keyboard, track level and master. **CONTROLS** recalls banks 1–4 in the same order as A–D. Drag a knob up or down, slide a custom fader horizontally or tap a button. **MIXER** has vertical track faders. Select a track and launch an existing scene in **PERFORM** to choose the clip for **STEPS**. Play, Stop and Panic stay available on all four pages.

The player handles one touch at a time. Hardware MIDI can work alongside touch. See [Linux setup and the CC table](PLATFORMS.md#perform-by-touch-or-with-a-hardware-panel) for device selection and controller assignments.
