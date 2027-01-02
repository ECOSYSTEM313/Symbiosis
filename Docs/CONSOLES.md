# Recording with Behringer WING and TASCAM Model 24

To record both desks together or add a Scarlett, use [Interfaces in Studio Consoles](INTERFACES.md) to combine devices, save input presets and measure relative delay.

**Start with one live instrument and a quiet playback clip.** Stop recording, turn down your monitors and choose the mixer by name under both **PLAYS THROUGH** and **LISTENS TO** in **Settings → Audio**. If macOS asks for microphone access, allow it to record the mixer inputs.

| Desk | Record into Symbiosis | Return the DAW mix to the desk |
| --- | --- | --- |
| WING, WING Rack or Compact | Choose the sources for USB outputs on the WING. Each becomes a numbered DAW input. | In 48×48 mode, try **47/48 → USE MAIN** and assign USB Audio 47/48 to a spare stereo channel. |
| Model 24 | Use **MULTI INPUT** for the individual feeds, or **STEREO MIX** for a single mix on inputs 1/2. | Try **USE OUT 21 / 22** and set strip 21/22 to **PC**. This leaves strips 1–20 free for live monitoring. |

These are suggested starting points. Check existing routes before changing them. If you listen through the desk, set **MONITOR** to **Off** on the DAW recording tracks. **Auto** can give you a second, delayed copy as soon as you arm a track. Keep monitoring off on any track recording the desk mix, since returning that signal to the same mix creates a feedback loop. A main mix recording can still include the DAW backing track and click. Check **CLICK AND BROWSER ON** before recording.

## Start in Symbiosis

Open **Window → Studio Consoles** (**⌥⌘I**) or **Settings → Audio → Studio Consoles**. The shortcut **View → Mappings → Behringer → WING Rack** opens this window for the WING family. You can leave it on a second display. Audio interface selection, master output and the last successful WING address stay on this Mac. Opening the window or loading a project never initiates a WING control connection.

1. Pick the desk at the top. Use **USE INPUT** for recording. If you also want to listen through this desk, lower the playback level first, then click **USE OUTPUT**. If more than one matching interface is attached, select the intended one by name in **AUDIO SETTINGS**. The shortcuts match the device name, so custom names and aggregate devices may require manual routing.
2. For WING, open **AUDIO** and select **1–24**, **1–48**, **BANK OF 8** or **RANGE**. **ALL AVAILABLE INPUTS** matches the current input width. Choose **MONO** for individual feeds or **STEREO** for consecutive odd/even pairs. Check the preview before adding tracks. On the Model 24, match the mode on the hardware to **MULTI INPUT** (17 tracks), **MULTI + MAIN** (18) or **STEREO MIX** (one stereo track).
3. Press **CHECK SIGNAL**. If macOS prompts you, allow microphone access. Play a single input and confirm that the expected USB meter moves. **STOP CHECK** stops this test. Other tracks using the input can keep it open.
4. Click **ADD … AUDIO TRACKS** once. This appends a new set to the project. The tracks start unarmed with monitoring off. Use **Undo** in the main window to remove the set. The master, existing tracks and console patch stay as they were.

### Start from an empty recording layout

Instead of adding tracks to a song, open a starter below and use **Save As**. The input numbers are already set. Check your USB device and desk routing before arming anything. The two WING layouts use mono tracks throughout. The Model 24 layouts pair its stereo channels.

| WING Rack | TASCAM Model 24 |
| --- | --- |
| [24 USB inputs](Consoles/WING%20-%2024%20USB%20inputs.symbiosis) | [Multi Input](Consoles/Model%2024%20-%20Multi%20Input.symbiosis) |
| [48 USB inputs](Consoles/WING%20-%2048%20USB%20inputs.symbiosis) | [Multi Input and Main](Consoles/Model%2024%20-%20Multi%20Input%20and%20Main.symbiosis) |
| | [Stereo Mix](Consoles/Model%2024%20-%20Stereo%20Mix.symbiosis) |

## WING Rack

Select **WING RACK** for any WING model. Choose the tab that matches the job.

| Tab | Connection | What it controls |
| --- | --- | --- |
| **AUDIO** | Rear USB-B | Recording inputs, signal check, DAW main and cue playback |
| **USB DAW** | Rear USB-B, MIDI | WING controls the Symbiosis mixer and transport through MCU |
| **PATCH** | Ethernet, OSC | Inspect the desk’s USB sends and review direct Local assignments |
| **OSC MIX** | Ethernet, OSC | Read and optionally edit the WING’s own channel levels, pans and mutes |

**Hardware check pending.** The new USB workflows have simulated endpoint tests. Verify the port names, channel count, control layout and feedback on your console before a live session. A dash in the USB port list means Symbiosis lacks a unique input/output match. Connect one WING by its rear computer port, check **View → MIDI Devices** and **AUDIO SETTINGS**, then reopen **USB DAW**. A missing OSC connection leaves USB audio and MIDI available.

### Connect sound and control separately

1. On the WING, save the current setup with **LIBRARY → SNAP → SAVE**. Give the snapshot a new name. Check the recall scope before loading a snapshot later. **RESTORE** can override safes. See the [WING manual, pp. 54–55](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=54).
2. Connect the rear **USB-B** port to the computer for audio and MIDI. In **SETUP → AUDIO**, check the clock rate and sync source. Match the device rate in Symbiosis. For the full channel count, set **USB AUDIO** to **48×48** and check the channel count again in Audio. The front USB player and WING-LIVE card have different routes. See [WING connections](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=11) and [Audio setup, pp. 44–47](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=44).
3. For **PATCH** or **OSC MIX**, connect a rear **ETHERNET** port to your studio router or switch. Keep the Mac on the same network. The nearby **AES50** jacks are for digital audio. If an optional AoIP-WSG module uses **Separated** mode, use the left Ethernet port for control.
4. Open **SETUP → REMOTE → NETWORK**. With a DHCP router, read the assigned **IP ADDRESS** after it settles. Keep a working static address if you already have one. Under **REMOTE LOCK**, make sure OSC control is unlocked. The TCP lock can stay as it is. Enter the desk's IPv4 address in Symbiosis and check the returned desk identity before changing anything. If prompted, allow Symbiosis local network access on the Mac.

The WING accepts OSC control over UDP port **2223**. You can use the audio interface without this connection. If OSC replies are missing, check the displayed IP again after a reboot, the OSC lock and whether Wi-Fi client isolation separates the Mac from the console. The console's **DAW** tab handles control in the opposite direction. These menu names follow [WING firmware 3.1, pp. 50–51](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=50) and [WING Remote Protocols 3.1, pp. 16–22](https://cdn-media.empowertribe.com/2106004e217b8eb2639d93672823eef5/WING_Remote-Protocols-3.1-03.pdf#page=16). Check the [WING Rack downloads](https://www.behringer.com/en/products/0604-AAE?tab=downloads) if your firmware looks different.

### Choose USB recording channels

![WING USB recording setup with no device connected](Widgets/WING-setup.png)

The desk’s [USB AUDIO setting](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=47) sets the stream count from 2×2 up to 48×48. On **AUDIO**, check the number of USB inputs Symbiosis sees. For four stereo instruments on USB 9–16, select **BANK OF 8 → 9–16 → STEREO** and check that the preview offers four tracks. For just the last one, use **RANGE**, then set the endpoints to 15 and 16. Stereo ranges align to odd/even boundaries. If **ADD** is unavailable, check the selected device, transport and highest requested input.

### Control Symbiosis from the WING

![USB DAW panel showing a simulated WING Rack on port 1 and general MIDI on port 2](Widgets/WING-daw.png)

1. On the desk open **SETUP → DAW**, turn on **DAW ENABLE**, choose **USB** and select **MCU** emulation. On Rack and Compact, assign the DAW function to a custom control. Enter DAW mode before trying a gesture. See [WING setup, p. 51](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=51).
2. Open **USB DAW** in Symbiosis. **READY** means a matching input and output were found. In **View → MIDI Devices**, clear any existing surface on those DAW inputs and leave **NOTES**, **LIGHTS**, **CLOCK** and **MTC** off for the corresponding outputs. **LIGHTS** can send feedback from independent MIDI mappings. The USB DAW panel handles its own feedback. Match the MCU configuration using the table below.
3. Choose **ENABLE INPUT**. Start with track selection, then try level, pan, mute, solo or transport with the available controls. **BANK** moves the linked group eight visible tracks at a time and **CHANNEL** moves it one track. Click an active **DAW 1**, **DAW 2** or **DAW 3** button to inspect its eight tracks. The Rack’s physical controls differ from the fader models.
4. To have the desk follow Symbiosis, choose **ENABLE FEEDBACK**. Clear the faders before pressing **CONFIRM MOTORS**. Faders can move immediately on equipped models. **CANCEL** keeps input-only operation. **FEEDBACK OFF** stops updates to motors, lamps and displays.
5. Press **STOP DAW CONTROL** before changing the number of strips or handing the ports to another application. This leaves audio routing in place. Losing any active USB pair ends the group. Enable it again after reconnecting.

| WING model | Symbiosis MCU width | Separate general MIDI port |
| --- | --- | --- |
| Rack or Compact | **8 MCU** on port 1 | Port 2 |
| Full-size | **8 MCU**, **16 MCU + 1** or **24 MCU + 2** on consecutive ports starting at 1 | Port 4 |

**MIDI CONTROL** is shown as **SEPARATE**. Symbiosis excludes it from the fader banks. The port table follows [WING Remote Protocols 3.1, p. 137](https://cdn-media.empowertribe.com/2106004e217b8eb2639d93672823eef5/WING_Remote-Protocols-3.1-03.pdf#page=137) and [WING DAW Control, pp. 3–7](https://mediadl.musictribe.com/download/software/behringer/WING/WING_DAW_Documentation.pdf#page=3).

**Quick check before a session.** Open a stopped test project, keep feedback off and select a track from the console. Check that its fader, pan, mute and solo affect the same track on screen. Try Play, then Stop. If two ports have the same name, even when Symbiosis adds a number to distinguish them, DAW control pauses. Disconnect the extra desk, check the port list and choose **ENABLE INPUT** again.

**Offline verification.** On a development Mac, run `CL1/Tools/zig build test-app -- WING`. The USB DAW tests simulate MIDI endpoints and replay packets through the console panel, MIDI parser and built-in MCU mapping. They inspect the queued feedback without sending it to a USB device. A combined test pairs a tablet over loopback, changes the strip and starts playback through the WING mapping, stops from the tablet, disconnects the simulated USB desk and restarts from the tablet. The separate general-port protocol tests check packet encoding and decoding. Physical fader travel, display layout and actual USB endpoint names still need a check on the desk.

### Mix from the Mac

Click **WING IP**, type the address shown on the console, and press Return. Check the returned name and firmware version. **OSC MIX** displays input channels 1–40 in five banks. A dash means no current value has arrived. The window stays read-only until you click **ENABLE CONTROL**.

![Remote Mix with replies from a simulated WING Rack on loopback](../src/app/assets/console-wing.png)

Drag a fader or pan from its current value. Hold Shift for finer moves. **MUTE** changes the real input channel. The display follows values returned by the desk. Escape, window focus loss, disconnection or an expired connection disables edits. **DISCONNECT** closes the control link while USB audio continues. Leaving this window stops new writes. Settings already applied remain on the console.

This control surface covers input channel levels, pan and mute. It leaves preamp gain, phantom power, clock configuration, monitor buses and scene recall to the desk. The macOS window is separate from the Symbiosis project mixer. The screenshot shows a simulated session with example names.

### Patch the WING from Studio Consoles

Open **PATCH** to read the source feeding each of the 48 USB outputs. If a row already says **MATCHED**, leave it alone. To send a physical preamp directly to the same-numbered USB output, stop playback and recording, enable control, then click **REVIEW** on that row or **REVIEW BANK OF 8**. Check the highlighted current and proposed sources. **CANCEL** leaves the desk alone.

![Two changes awaiting confirmation in a simulated WING routing review](../src/app/assets/console-patch.png)

**APPLY … TO WING** writes the selected Local-to-USB routes in order. It waits for each acknowledgement and matching source readback before proceeding. **STOP** cancels the remaining requests. If a route changes during review or confirmation fails, recheck the displayed patch. A request already sent may have reached the desk. This operation has no project Undo or automatic rollback. Save a desk snapshot first.

Remote patching covers same-numbered Local inputs to USB outputs 1–24 on Rack and Compact and 1–8 on full-size WING. For stageboxes, processed channels or playback returns, use the desk's Routing pages. The **PATCH** page displays the named Local input alongside the patch when available. Those names and channel strip names may differ.

### Record the rear inputs from the desk

On WING, **Local In 1**, **channel 1** and **USB output 1** are three independent choices. For example, a synth in the first two rear inputs can feed one stereo channel for the musicians and two separate USB signals for recording.

1. Open **ROUTING → OUTPUTS**. Choose **USB AUDIO** under **OUTPUT GROUP** on the left. Take a photo of any routes you may want to put back.
2. Select destination **1** on the left, unlock editing and choose **LOCAL IN** source **1** on the right. Repeat for **2**. For consecutive assignments, **+1 AUTO** advances the destination after each selection. Check the displayed source numbers and lock routing again.
3. In Symbiosis, record USB inputs **1/2** as a stereo pair for that synth. For two independent microphones use two mono tracks. In **AUDIO → IN**, click an input and then its neighbor to make a pair. If you already have a second mono track assigned, leave it unarmed.
4. On Rack or Compact, extend the direct patch to **Local In 1–24 → USB 1–24** only if you want all rear inputs. USB slots 25–48 can carry other sources such as stagebox inputs, buses or processed channels. Selecting 48×48 only makes the streams available.

**Why the DAW level can stay put when you move a WING fader.** Direct Local In routes pick up the preamp signal before channel processing, mute and fader. Set recording level at the source and remember that preamp changes affect everyone using it. If you want to print a channel's processing, use **ROUTING → SOURCES → USER SIGNAL**, select an unused slot and press **+ASSIGN**. Choose the channel and either **TAP** or **POST**, then assign that user signal to a free USB output. For stereo, reserve two signals and select left and right separately. See [WING signal paths and taps](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=8) and the [USB patch example](https://cdn-media.empowertribe.com/2106004e217b8eb2639d93672823eef5/WING_Remote-Protocols-3.1-03.pdf#page=225).

### Hear playback without replacing your synth inputs

Lower the desk return first and stop playback and recording. On **AUDIO**, select the WING output. The left side of each row shows the current destination. The **−4 / − / + / +4** controls preview another stereo pair. In 48×48 mode, try **47/48 → USE MAIN**. For a separate cue feed, choose an unused pair such as **45/46 → USE CUE**. **CUE Main** means cue audio shares the master. **PAIR BUSY** marks the other bus’s pair. Check CV reservations in Audio Settings if **CHECK CV** appears.

These choices set the DAW outputs. Configure the matching return separately. On the desk, go to **ROUTING → SOURCES → USB AUDIO** and configure USB 47/48 as a stereo source. If you chose another pair, substitute those numbers here. Under **ROUTING → CHANNELS**, choose an unused input or Aux channel. Assign that USB pair to its active **MAIN** input. Label the channel **DAW Return**. Start with its fader down, check the send to the main or monitor bus you actually hear, then raise it slowly. If a meter moves without sound, check whether the channel is listening to **ALT**.

The same pair number in each direction can operate at once. Keep the DAW return out of any bus being sent back for live software monitoring. On the Rack, the four rear headphone outputs mirror XLR output pairs 1/2 through 7/8. Check where those outputs go before changing any **LOCAL OUT** assignments. See [WING routing, pp. 38–41](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=38) and [Rack analog outputs](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=11).

## TASCAM Model 24

With the recorder stopped, open **MENU → SYSTEM → USB AUDIO** and choose a mode with **MULTI JOG**. Match the USB sample rate to the current recorder song at 44.1 or 48 kHz if you see **USB Fs mismatch**. See the [Model 24 manual, pp. 56–58](https://cf.tascam.com/wp-content/uploads/downloads/products/tascam/model_24/model24_om_efs_vf_.pdf#page=56).

| USB mode | Symbiosis inputs | What to record |
| --- | --- | --- |
| MULTI INPUT | 1–12 | Twelve mono tracks |
| MULTI INPUT | 13/14, 15/16, 17/18, 19/20, 21/22 | Five stereo pairs. Use a single input if only one side carries a signal. |
| MULTI INPUT | 23/24 | Optional stereo main mix alongside the individual tracks |
| STEREO MIX | 1/2 | Main mix for a quick stereo capture |

Use the strip's **MODE** switch to choose what you hear. **LIVE** selects the physical input, **PC** selects the corresponding USB return and **MTR** uses the SD recorder. For the suggested 21/22 return, choose **PC**, engage **MAIN**, release **MUTE** and raise the strip gently. If using output 1/2 instead, switch both mono strips to **PC** and pan 1 left and 2 right. The console accepts 22 playback channels. USB 23/24 only travels toward the computer. See [MODE and input selection](https://cf.tascam.com/wp-content/uploads/downloads/products/tascam/model_24/model24_om_efs_vf_.pdf#page=36) and the [Model 24 signal diagram](https://cf.tascam.com/wp-content/uploads/downloads/products/tascam/model_24/model-24_ins_settingspanel-v2_block-diagram.pdf).

**Troubleshoot at the desk.** On the meter screen, use **F1** to compare **LIVE INPUT** with **PC RETURN**. If playback reaches **PC RETURN**, check the physical strip's source, pan and bus assignment. The individual USB recording feeds branch off before the strip EQ, mute and fader. Those mix moves belong in the stereo print. TASCAM lists no DAW control mode for the Model 24. The separate ModelMixer Settings Panel v2.20 adds a USB meter bridge on compatible firmware. See the [meter screen](https://cf.tascam.com/wp-content/uploads/downloads/products/tascam/model_24/model24_om_efs_vf_.pdf#page=26), [Model series comparison](https://cf.tascam.com/wp-content/uploads/downloads/products/tascam/model_2400/model_series_comparison_chart_202407.pdf) and [meter bridge addendum](https://cf.tascam.com/wp-content/uploads/downloads/products/tascam/model_12/model-series_add_settingspanel_v2_e_va.pdf).

## Before the full take

The current in-memory recorder has a **12-minute buffer per take**. Longer live sets need another capture plan. A 48-track layout describes routing capacity. Sustained recording depends on your machine, interface and available memory.

Arm just one track in Symbiosis and record a short test. Stop the live source and play back the recording at low level. Check that left and right arrive where expected. Then arm the remaining tracks, disarm any duplicate inputs and save the project. Recheck the interface and master pair after switching desks. [Audio device choices](GUIDE.md#audio-interfaces) stay on this Mac.
