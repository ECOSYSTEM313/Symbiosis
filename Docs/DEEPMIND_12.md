# Behringer DeepMind 12 and 12D

Open **View → Mappings → Behringer → DeepMind 12** or **Settings → SYNTHS**. Start with **NRPN** for sound design and reading the current edit. Choose **CC** for the arpeggiator and effects. Each editor has eight pages of eight controls.

![DeepMind 12 NRPN editor with all eight control rows](Widgets/DeepMind-editor.png)

The editor switches from compact value bars to [larger knobs and faders](Widgets/DeepMind-wide.png) when the window is tall enough. Drag up or down in either layout.

## Connect and check the first control

1. Connect the synth by USB for MIDI. For audio, connect **OUTPUT L / R** to a pair of inputs on your audio interface. Choose that interface in **Settings → Audio**. See the [rear panel guide](https://cdn-media.empowertribe.com/6957166d970349898f7b7699d5407a5e/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=10).
2. On the synth, go to **GLOBAL → CONNECTIVITY → USB SETTINGS**. Set **USB-CTRL** to **NRPN** or **Cc** to match the editor. Set **RX-CHANNEL** to one channel and **TX CHANNEL** to **RxCh**. USB-CTRL determines what the panel sends. The synth receives both formats. See [USB settings, pp. 26–27](https://cdn-media.empowertribe.com/6957166d970349898f7b7699d5407a5e/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=26).
3. In Symbiosis **SETUP**, check both port names and match the MIDI channel. For NRPN reads, also match **DEVICE ID** to the number under **GLOBAL → CONNECTIVITY** (1–16). Stop the transport and choose **ADD TRACK** or **OPEN TRACK**.
4. In **EDITOR**, leave **TONE** disarmed. Move the synth’s cutoff fader and watch **Cutoff**. With **PICK UP** enabled, move through the displayed value. If nothing moves, check the input, channel and USB-CTRL first.
5. In **Controls → Widget**, set **ROUTE → RETURN** to the stereo input pair. Enable **NOTES** to play the synth from the track. Avoid monitoring the same return through both the interface and Symbiosis.

For the first outgoing edit, choose **ON MOVE**. Move one control at a time. **ARM PAGE immediately sends every assigned value on the page**, including any starting values you have left in place. Use **DISARM** before changing programs.

**DISARM ALL** appears at the top while any row on this track is armed. It stops controller output on those rows. **NOTES** stays independent.

![Track step sequencer, audio return and DeepMind TONE controls](Widgets/DeepMind-widget.png)

## Choose a panel

| Editor | Cutoff / resonance | Other useful pages |
| --- | --- | --- |
| [DeepMind 12 NRPN](Widgets/DeepMind%2012%20NRPN.symbiosis-widget), default | NRPN 39 / 41, values 0–255 | **AMP ENV**, **VCF ENV** and **MOD ENV** offer independent ADSR controls. **VOICE** covers drift, spread and glide. **MATRIX** adjusts the depth of the eight existing modulation routes. 128 is neutral. |
| [DeepMind 12 CC](Widgets/DeepMind%2012.symbiosis-widget) | CC 29 / 30, values 0–127 | **VCF/ARP** includes rate and gate. **FX 1+2** and **FX MIX** cover the first four parameters in slots 1–3 and gain in all four slots. Parameter functions follow the effects loaded on the synth. |

The [CC chart](https://cdn-media.empowertribe.com/6957166d970349898f7b7699d5407a5e/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=133) repeats the amp sustain and curve labels at 40/44 and 52/56. The CC panel leaves 44 and 56 unassigned. For filter sustain and its curve, use **VCF ENV** in the [NRPN panel](https://cdn-media.empowertribe.com/6957166d970349898f7b7699d5407a5e/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=137) (64 and 69).

Choose the panel you want to use before adding the track. Each layout uses different control addresses. Adding both creates separate tracks with the same MIDI destination. Enable notes and automation only on the one you intend to play.

## Compare two sounds

1. Stop playback and disarm all pages. In **SOUNDS**, select **A** and choose **READ EDIT** in NRPN mode to request the current sound, including unsaved edits. Choose **TRACK** in either mode to capture the values already on the track.
2. Select **B** and capture a variation. Select an endpoint or blend the two, then use **APPLY** to copy the result into the disarmed track. Review the values before arming. **MOTION** is for automating the controls.
3. Keep the original program on the synth. A Symbiosis sound stores the mapped controls only. Effect choices, matrix routing and other unmapped settings stay on the instrument. Reading and applying leave the synth’s patch memory untouched.

Use **NAME NEW SOUND**, type a name, press Return, then choose **SAVE**. The local library keeps separate folders for the two layouts. Select **A** or **B**, then **LOAD** beside a saved sound. Save any previews you want to keep before changing instruments, layouts or channels.

![Two local sounds with the blend set to 50 percent](Widgets/Synth-sounds.png)

### Record a control pattern

Open **MOTION** and choose **TONE → Cutoff**. Start with **GLIDE** and low depth, choose a scene with an empty lane, then review the curve before writing. The write edits a clip locally. Launch the clip with **TONE** armed to send the curve. Use Undo to remove the edit.

## Verification and read compatibility

A USB input check on `DeepMind12D(4)` saw cutoff and resonance as NRPN 39 and 41 on channel 1, using CC 99, 98, 6 and 38 in order. Outgoing controls and edit reads still need a hardware check.

**READ EDIT** requests only the current edit buffer with command `03`. It expects reply `04` from the selected device. The [12 manual, p. 141](https://cdn-media.empowertribe.com/6957166d970349898f7b7699d5407a5e/M_BE_0722-AAA_DeepMind-12_WW.pdf#page=141) and [12D manual, p. 137](https://www.bhphotovideo.com/lit_files/1184248.pdf#page=137) give a 287-byte frame for protocol 6. The printed length is unusual, so this reader accepts that length with zero padding. Protocol 7 uses a 289-byte frame, following the [independent packing notes](https://github.com/MysteriousWolf/deepmind-midi/blob/main/docs/midi-spec.md#packed-ms-bit-encoding). Other versions or lengths are ignored. If a read times out, check the ports and device ID. You can keep working from **TRACK**.
