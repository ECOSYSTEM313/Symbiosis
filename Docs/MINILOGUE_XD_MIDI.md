# Korg minilogue xd in Symbiosis

With playback stopped, choose **View → Mappings → Korg → minilogue xd → ADD XD TRACK**. Check **CHANNEL** before adding the track. If a route already exists on that channel, **OPEN TRACK** takes you back to it. You can also open the panel from **Settings → MINILOGUE XD**.

![The Korg folder in the Mappings browser and the four view shortcuts](Widgets/Mappings.png)

The track gives you a pad sequencer, 40 mapped panel controls, six USER parameters and an optional audio return. Adding the track leaves the synth's oscillator library intact.

Browse the 14 oscillator entries under **View → Mappings → Korg**, from **USR 02 Tide Pool** through **USR 15 Z1 Chip**. Clicking an entry opens setup with its suggested slot displayed. Browsing sends no MIDI. See the [oscillator bank and slot guide](../hardware/minilogue-xd/units/README.md) for controls and playing tips.

[Listen to all 14 voices](Widgets/Minilogue%20xd.html) in a browser. Open the file locally and click a name to hear a single dry C3. Each example comes from the packaged ARM code, with a short fade and matched peak level. The guide works offline with the synth unplugged.

![The minilogue xd setup panel with its USER selector, file and MIDI controls](Widgets/Minilogue-setup.png)

| Button | What happens |
| --- | --- |
| **SHOW UNIT** | Reveals the oscillator file in Finder. Use **SOUND LIBRARIAN** to place it in a specific empty slot. |
| **LOAD TO FREE SLOT** | Starts the optional transfer through Korg's logue-cli. A confirmed transfer writes to the **first free slot**, which may differ from the number displayed. Back up first and follow the [installation guide](../hardware/minilogue-xd/README.md). |
| **SELECT ON XD** | Sends a live MIDI selection for the displayed slot. Use this for an [installed oscillator](#play-an-installed-oscillator). |

## Connect and play

1. In **GLOBAL EDIT** on the xd, check **MIDI Ch**. This Mac received the connected synth on **channel 2**. Match that channel in the panel, or use the actual channel of your instrument. Set **MIDI Tx CC** to **On** for panel movements and **MIDI Rx CC** to **On** for automation. Both USB and USB+MIDI routing support the USB connection. See [Korg's owner's manual](https://www.korg.com/us/support/download/manual/0/811/4277/) on pages 45–46.
2. Use **minilogue xd KBD/KNOB** for input and **minilogue xd SOUND** for output. Leave **MIDI IN** and **MIDI OUT** free for DIN equipment. A plain minilogue uses a different map. For audio, connect the L/R outputs to your interface, then choose its return in **ROUTE**.
3. With the control pages disarmed, open **TONE** and turn Cutoff and Resonance on the xd. The matching controls should move. If pickup is enabled, sweep through each current value. To audition notes from Symbiosis, click **NOTES OFF** to switch notes on, choose a pitch on the pads, tap a step and press **LAUNCH**. If notes sound twice, check local control and track monitoring.
4. Before arming a page, set its values to suit the current sound. **ARM PAGE sends all assigned values on that page immediately.** The controls start from panel defaults or observed movements. Symbiosis does not read the whole patch. To return to the panel later, select the track and open **Controls → Widget**.

If you see **CHECK PORTS**, connect one xd and check the two USB port names in **View → MIDI Devices**. Automatic setup needs one unambiguous input and output. You can still browse the mapping offline.

## Factory controls

For a single seven-bit output bank, choose **CUSTOM MIDI LEARN** on the xd setup page. Check **KBD/KNOB**, **SOUND** and the channel, then use the arrows in **FACTORY**. Click **ADD MIDI CONTROL** and inspect the result before arming. The five [MIDI Learn](MIDI_PROFILES.md) banks use the following decimal CC numbers in knob order.

| Page | Controls 1–4 | Controls 5–8 |
| --- | --- | --- |
| Tone | Cutoff 43, resonance 44, EG amount 22, EG decay 21 | Amp attack 16, amp release 19, LFO rate 24, LFO amount 26 |
| Multi | Shape 54, Shift Shape 104, Multi level 33, VCO 1 level 39 | VCO 2 level 40, cross modulation 41, voice depth 27, glide time 5 |
| VCO | VCO 1 wave 50, octave 48, pitch 34, shape 36 | VCO 2 wave 51, octave 49, pitch 35, shape 37 |
| Modulation | Amp decay 17, amp sustain 18, EG attack 20, EG target 23 | Key tracking 83, drive 84, LFO target 56, LFO wave 57 |
| FX | Mod time 28, mod depth 29, delay time 105, delay depth 106 | Delay mix 107, reverb time 108, reverb depth 109, reverb mix 110 |

The full widget uses **TONE**, **MULTI**, **VCO**, **MOD** and **XD FX** for these controls. The sixth page controls a USER oscillator. Enable effects on the synth before adjusting **XD FX**. The delay and reverb on/off switches stay off this page because [Korg's detailed MIDI implementation](https://www.korg.com/us/support/download/manual/0/811/4440/) and the [owner's MIDI chart](https://www.korg.com/us/support/download/manual/0/811/4277/) disagree about their CC numbers.

## Ten-bit knobs and custom mappings

Use the full widget or **MIDI Map** (⌘M) for 10-bit Cutoff, Resonance, Shape and Shift Shape. On **KBD/KNOB**, CC 63 supplies the low three bits of the next matching knob on the same input and channel. Map the knob itself. For example, the mapping list shows **CC43 10b** for Cutoff. An older seven-bit assignment keeps its resolution until you relearn it. The xd profile skips CC 63 as a separate control in MIDI Learn.

To change one page, open **EDIT** in the widget. To build your own panel, copy the [editable minilogue xd widget](Widgets/minilogue%20xd.symbiosis-widget), check its channel and USB port names, then drop the file on an empty MIDI track with playback stopped. The file starts on channel 2 with Tide Pool controls. Use one mapping per channel to avoid duplicate output. The [widget guide](Widgets/README.md) covers layouts and custom labels.

![The minilogue xd track with its oscillator shortcut, step sequencer and six pages](Widgets/Minilogue-track.png)

## Play an installed oscillator

1. Check the installed slot on the xd under **USR → TYPE**. The suggested layout keeps Waves in slot 1 and leaves slot 16 free. Symbiosis uses the library order for the labels, so a different installation order can change what a control does.
2. In the setup panel, choose the matching **USER** slot and click **SELECT ON XD**. This changes the live sound without writing a slot or saving a program. Confirm the name on the xd and raise **Multi level**.
3. Use **ADD XD TRACK** or **OPEN TRACK**. The stock sixth page follows the library voice chosen when adding the track. On an existing track, **SELECT ON XD** disarms the stock USER page and updates its labels. Customized assignments stay in place. Slots 1 and 16 have blank USER pages. Check the names, values and ranges before arming, especially if you use your own oscillators.

Use **minilogue xd / OSCILLATORS** at the top left of the track to open setup again. On a stock page, settings still at their original defaults follow the next voice. Edited values keep their positions. Check them before sending the page.

For Tide Pool, **Shape** blends saw and pulse and **Shift Shape** changes pulse width. Its **TIDE** page has six percentage controls in order, **Detune, Solo, Sub, Ring, Dark, Swell**. In MIDI Control, choose **xd USER** for parameter 1–6. The oscillator slot 1–16 is a separate choice. Choose **xd 10-bit** for Cutoff, Resonance or either Shape knob.

| Message | Meaning |
| --- | --- |
| CC 53 then CC 103 | A value of 127 on CC 53 selects USER. In USER mode, CC 103 selects an installed slot. For slot N use 8 × (N − 1). Selecting a slot leaves its oscillator file intact. |
| `xd_cc` | Values 0–1023. CC 63 carries the low three bits, followed by CC 43, 44, 54 or 104 with the upper seven bits. Use the actual knob number for input. |
| `xd_user` | Output only, 0–100%. Symbiosis sends CC 99 with 0, CC 98 with 72–77, CC 63 with the low three bits, then CC 6 with the remaining bits. |

For example, Detune at 23% on channel 2 previews as `B1 63 00 B1 62 48 B1 3F 07 B1 06 02` in hexadecimal. The USER encoder follows sections 1-1 and 2-1 of [Korg's MIDI implementation, revision 1.01](https://www.korg.com/us/support/download/manual/0/811/4440/). Korg marks the NRPN high selector as unspecified. Symbiosis explicitly sends zero so a previous selection cannot carry over.

## What was checked

The connected xd sent CC 63 values from 0 to 7 before CCs 43, 44 and 54 on channel 2. The same port also sent CCs 53 and 103. The Shift Shape assignment comes from Korg's implementation table. The controller tests check outgoing byte order and range without touching a synth. Confirm outgoing changes, Shift Shape and USER controls on your unit before a show.

The CLI installation on a firmware 2.01 xd returned all 14 Symbiosis names and program IDs in USER 2–15. The original Waves remained in USER 1 and USER 16 stayed free. This checks the directory entries. Audition each voice through the synth to check its sound.
