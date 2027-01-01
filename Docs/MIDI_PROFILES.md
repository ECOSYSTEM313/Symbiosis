# MIDI Learn hardware profiles

Choose **View → Mappings** to open the browser's manufacturer folders, even when the devices are unplugged. **View → MIDI Devices** (⌘3) shows connected ports and their routing. **View → MIDI Map** (⌘M) lets you assign individual controls.

For a complete instrument, stop playback and choose the appropriate setup.

- **View → Mappings → Behringer** includes [KOBOL Expander, K-2, Model D and CAT](BEHRINGER_ANALOG.md). Add one USB MIDI track or all four. **MIDI LEARN** remains available in each setup panel.
- **View → Mappings → Behringer → DeepMind 12** opens the [12 and 12D editor](DEEPMIND_12.md). Match the synth's USB-CTRL setting. The dedicated NRPN layout limits each continuous control to 0–255. Choose **DeepMind 6 / 12** for the original MIDI Learn bank.
- **View → Mappings → Korg → opsix** opens the [six-operator editor](OPSIX.md). Use **MIDI LEARN** inside **SETUP** for the original eight controls.
- **View → Mappings → Behringer** offers [PRO-800 and PRO-8000](PRO-800.md). Both can use the same USB port name. Match the firmware and channel, choose **ADD TRACK**, then use **ROUTE** for a mono audio return.
- **View → Mappings → Korg → minilogue xd → ADD XD TRACK** opens the [xd widget](MINILOGUE_XD_MIDI.md) with 40 panel links and six USER parameters. Match the channel first. Use the [editable panel file](Widgets/minilogue%20xd.symbiosis-widget) for a custom layout.
- **View → Mappings → Roland → SH-4d → MAP 5 PARTS** adds the [four Tone tracks and Rhythm sequencer](SH-4D.md). For one bank, use **FACTORY** and the arrows to choose Tone, Filter, Amp, LFO or Oscillator.

For a blank panel, open **View → Mappings → My mappings → Track widget** on an empty MIDI track, then choose **+ MIDI WIDGET**. See [Build a track hardware widget](Widgets/README.md).

## How profiles work

A profile puts names on messages. Six studio instruments and seven [FM-1 builds](FM1.md) also offer eight ready-to-map controls. **Check the port, profile and MIDI channel before applying a bank.** A port name can belong to an interface, and the synthesizer on a DIN cable can change without the port changing.

The universal inquiry asks a device to identify itself. A reply can identify a manufacturer, family, model and version. It cannot enumerate a synth's front panel or read the current position of every knob. Symbiosis recognizes the [minilogue xd](MINILOGUE_XD_MIDI.md) and the family and member shared by the [DeepMind 6](https://cdn.mediavalet.com/aunsw/musictribe/OqK5eaYV7EyHwXoLFJ9hfw/H3cFJrYNYUqpbOW9cDn3lA/Original/DeepMind%206_M_EN.pdf#page=139) and [DeepMind 12](https://cdn.mediavalet.com/aunsw/musictribe/KJUP-BHQGkielBBZ8fHd4g/79MOXF5SeU60FWtIsrIh8A/Original/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=140). Other profiles use the port name or your selection. If you get no reply, you can still learn from incoming MIDI.

## Try the studio project

Open [MIDI Studio](MIDI%20Studio.symbiosis) and use **Save As** for your session. In **Controls → My Banks**, A through D hold the DeepMind, PRO-800, opsix and minilogue xd. In MIDI Learn these are banks 1 through 4. The SH-4d Tone and TR-8S have their own MIDI Control devices in **Devices**.

![The DeepMind touchscreen bank in MIDI Studio](../src/app/assets/midi-studio.png)

1. Put a Launch Control XL 3 in Custom Mode. Open **Settings → MIDI → MIDI LEARN** and select its MIDI input. Leave its DAW port for the mixer.
2. Click **LISTEN**, turn eight knobs in order, then click **STOP**. Choose **CONTROLS → BANK 1**. Check that the first knob points to Cutoff, then click **APPLY MAP**.
3. Open **Controls → My Banks → A**. Turn the first knob and watch Cutoff. You can test the entire bank without connecting the DeepMind. With **PICK UP**, turn through the displayed value first.
4. To send the controls to the synth, set its receive mode to CC. On the DeepMind track, open **Devices → MIDI Control** and choose the output and channel. **ARM immediately sends all eight values**. The project starts each knob at 64. Match the patch you want to keep before arming.
5. To send notes, use the arrow beside the track name in Session to configure the existing muted [hardware layer](GUIDE.md#instruments-outside-the-computer). Select the note output, channel and optional audio return, then unmute the layer. These settings are separate from MIDI Control.

Each of the 12 tracks has an empty 16-step clip with its sequencer off. Try mapping the DrumBrute pads to **16 STEPS** with the drum pattern stopped. The **Mono 1** track is a placeholder for an unidentified monosynth. For an original MS-20, choose your MIDI-to-CV converter's output.

## Start with one instrument

1. Open **MIDI → MIDI LEARN** and select the input. **SCAN ID** sends one inquiry to the chosen output. **LISTEN** starts a passive capture. For a drum machine, stop pattern playback first so its notes stay out of the capture.
2. Move knobs one at a time in the order you want them mapped. Sweep the full range. Tap pads in the order you want to use them as steps. Click **STOP** and review the numbers and channels. For instance, cutoff is CC 29 on a DeepMind and CC 43 on a minilogue xd. Choose **GENERIC** if labels disagree with your custom layout.
3. For control **into** Symbiosis, choose **MACROS → ADD MACROS**, then **OPEN DEVICE → + LINK** to choose destinations. For a sequencer, try **16 STEPS → APPLY MAP**. Use **PICK UP** for physical faders that should wait until they cross the value on screen.
4. For control **out** to hardware, select the output and channel on a MIDI track. **FACTORY** provides a bank from the table below even when nothing was captured. **MIDI OUT** uses observed messages. Verify that the destination accepts them. A control can transmit a message without accepting the same message in return.
5. Click **ADD MIDI CONTROL → OPEN DEVICE** and check the [MIDI Control](GUIDE.md#midi-control) values. Factory controls start at a matching captured value or 64. The bank has no copy of the current patch. **ARM sends all assigned values immediately** and can change the sound. Set levels and cutoff before arming. Avoid returning the synth's MIDI Thru to its own input.
6. For a synth with a MIDI input or a MIDI-to-CV converter, **NOTES OUT → ADD MUTED LAYER** adds the route to the current MIDI track. Stop playback first. Click **OPEN STACK** to choose the audio return and unmute. The output is reserved for routed notes as soon as you add the layer.

To drive a synth from another controller, try **FACTORY** on the synth first, then select the controller, capture its knobs and assign **CONTROLS** to the same touchscreen bank. After checking and arming the synth's MIDI Control device, you can move the controls from that controller, an automation lane or a macro. Adjust individual ranges in [Map mode](GUIDE.md#map-mode).

## Starter banks

The numbers are seven-bit CCs in knob order. Use the instrument's receive channel. You can link the resulting knobs to macros, use clip automation or drive them from the Controls view.

For the xd, **CUSTOM MIDI LEARN → FACTORY** offers Tone, Multi, VCO, Modulation and FX as separate seven-bit banks. The xd profile excludes the CC 63 prefix from proposed assignments. For 10-bit Cutoff, Resonance, Shape and Shift Shape, use the [full widget or MIDI Map](MINILOGUE_XD_MIDI.md#ten-bit-knobs-and-custom-mappings) on **minilogue xd KBD/KNOB**. Set **xd 10-bit** in MIDI Control to send those values to **minilogue xd SOUND**.

For example, turning cutoff on a DeepMind in NRPN mode can report parameter 39 with values from 0 to 255. Symbiosis uses that range when mapping the knob to a macro. A full-range NRPN output would send values up to 16,383, so the DeepMind profile leaves those messages out of **MIDI OUT**. Use CC 29 in the factory bank or **TONE → Cutoff** in the dedicated **DeepMind 12 NRPN** editor for outbound automation.

| Profile and MIDI chart | Knobs 1–4 | Knobs 5–8 | Setup |
| --- | --- | --- | --- |
| Behringer [DeepMind 6](https://cdn.mediavalet.com/aunsw/musictribe/OqK5eaYV7EyHwXoLFJ9hfw/H3cFJrYNYUqpbOW9cDn3lA/Original/DeepMind%206_M_EN.pdf#page=132) and [DeepMind 12](https://cdn.mediavalet.com/aunsw/musictribe/KJUP-BHQGkielBBZ8fHd4g/79MOXF5SeU60FWtIsrIh8A/Original/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=133) | Cutoff 29, resonance 30, envelope depth 31, filter LFO depth 33 | Amp attack 37, release 41, LFO 1 rate 16, detune 28 | Choose CC mode on the port for this bank. Several NRPNs also have labels. Their ranges vary, so check section 17 before sending. |
| Behringer [PRO-800](https://cdn-media.empowertribe.com/d070b1451258414fa134b8f71b75b18c/QSG_BE_0718-ABF_PRO-800_WW.pdf#page=54) | Cutoff 15, resonance 16, filter envelope 17, filter decay 20 | Amp attack 25, release 22, LFO rate 28, depth 29 | Factory firmware only. The starter bank uses coarse CCs. The [full track panel](PRO-800.md#factory-pro-800) sends matching fine CCs too. |
| Korg [opsix](https://cdn.korg.com/us/support/download/files/80ddefbfe42133eb54b7ea75a50c99ac.pdf#page=104) | Operator levels 1–4 on 102–105 | Operator levels 5–6 on 106–107, cutoff 74, resonance 71 | Enable Tx CC to learn and Rx CC for playback. Moving a level can change timbre or silence a carrier. |
| Korg [minilogue xd / module](https://cdn.korg.com/us/support/download/files/d1e7893de0126802ab4e239e2ce14fb9.pdf#page=68) | Cutoff 43, resonance 44, EG intensity 22, EG decay 21 | Amp attack 16, release 19, LFO rate 24, depth 26 | Enable MIDI Tx CC and MIDI Rx CC in Global Edit. Use the synth port for its controls. |
| Roland [SH-4d Tone](https://static.roland.com/manuals/sh-4d_v200/en-US/8752653986330635.html) | Cutoff 74, resonance 71, filter envelope 81, drive 90 | Amp attack 73, release 72, LFO rate 16, filter modulation 19 | Select the target Tone part's channel. Check the patch's matrix assignments. The [Rhythm part](https://static.roland.com/manuals/sh-4d_v200/en-US/8753165986331403.html) has a separate notes profile and no CC bank. |
| Roland [TR-8S](https://static.roland.com/assets/media/pdf/TR-8S_MIDIImpleChart_eng03_W.pdf) | Kick tune 20, decay 23, snare tune 25, decay 28 | Closed hat decay 62, open hat decay 81, accent 71, reverb 91 | The default channel is 10. Pad names assume the original primary and alternate notes. Check Utility → MIDI → Inst Note if you changed them. |

### FM-1 builds exported from Symbiosis

Select **Symbiosis FM-1** for Pulsar 8 or **Felucca Analog / Lofi / Noise / Phase / Trio / Wheel FM-1** to match the exported instrument. On the device, **SEL** switches the four knobs between page A (CC 20–23) and page B (CC 24–27). The keyboard and knobs transmit on USB MIDI channel 1. The board receives notes and controls on all channels. Use the same eight controls for incoming MIDI Learn or an outgoing bank.

These assignments belong to the [Symbiosis board application](../hardware/fm1/README.md). A generic FM-1 port does not identify the firmware. For a different OS, verify its MIDI chart or learn the controls from incoming messages.

## Drum pads and mixer controls

- **Original Arturia DrumBrute** has [17 factory pad assignments](https://downloads.arturia.com/products/drumbrute/manual/DrumBrute_Manual_1_2_DE.pdf#page=81) from note 36 through 52. Note 37 is the second kick. On a TR-8S that same note is the rim. Arturia's [MIDI notes and transport guide](https://support.arturia.com/hc/en-us/articles/4405748005650-DrumBrute-General-Questions) explains the limits on automating the analog voices. Use the pads for sequencer control. DrumBrute Impact has a different layout.
- **[Launch Control XL and Mk2](LAUNCH_CONTROL_XL.md)** keep separate control lists for Factory 1 and User 1. Choose the layer on the hardware, then use LISTEN, SAVE or RECALL. New assignments follow the physical input and layer. Captures saved before this change lack a layer and should be relearned.
- **Novation Launch Control XL 3** has a DAW port for its [built-in surface](GUIDE.md#grids-and-mixers). Learn your own [Custom Mode](https://userguides.novationmusic.com/hc/en-gb/articles/26190535820562-Using-Custom-Modes-on-the-Launch-Control-XL-3) on the MIDI port. Select each controller separately when using several. On an earlier XL use a user template for learning.
- **Akai MIDImix** can use its factory surface. If you changed the template with [Akai's editor](https://support.akaipro.com/en/support/solutions/articles/69000856691-akai-pro-midimix-using-the-editor-for-customisation), capture the actual faders and buttons again.
- **Original Push** supports [User mode](https://help.ableton.com/hc/en-us/articles/209071249-Push-User-Mode-for-custom-MIDI-mappings). On its User port choose **Push**. See the [Push 1 setup and controls](PUSH_1.md) for clip launching, drum steps and the display.
- **Original APC40** has a built-in grid surface. Its [device inquiry](https://cdn.inmusicbrands.com/akai/apc40/APC40_Communications_Protocol_rev_1.pdf_1db97c1fdba23bacf47df0f9bf64e913.pdf#page=4) has an extended format, so use its port name for profile selection.

## Analog instruments and MIDI interfaces

Open the [Analog Desktops starter](Analog%20Desktops.symbiosis) for four independent MIDI routes. Each has a 16-step clip and starts with output off. Enter physical panel positions and cables in the [local patch sheets](BEHRINGER_ANALOG.md#remember-a-sound). The Model D has a separate page to review and send one addressed global setting.

The [PRO-1](https://behringer.com/en/products/0718-AAK) and [MS-1](https://behringer.com/en/products/0722-AAN) have setup hints. Start with a MIDI note route. Symbiosis learns controls that transmit mappable messages. Check the chassis label for ambiguous names such as “MO 1”.

Use the interface's port for a vintage MS-20 connected through a MIDI-to-CV converter. Korg's [MS-20 mini](https://www.korg.com/us/products/synthesizers/ms_20mini/) has MIDI note control. A converter's MIDI profile describes what the converter receives and can differ from the controls on the synth.

The banks and names come from published charts. They have automated checks for matching, message types and bank contents. Physical devices and custom firmware still need verification.
