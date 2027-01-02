# Build a track hardware widget

A widget combines a live hardware instrument, up to eight control pages, a step sequencer and an audio return. Each page is a MIDI Control device. Hardware Synth handles the note output and audio input. All of them are regular devices that you can move, automate and save in the project. This version uses declarative JSON with native controls. It does not execute code or require a separate runtime.

![SH-4d Tone panel with melodic pads, a 16-step page and filter controls](Tone.png)

## Load one

1. Download or copy [Studio Voice](Studio%20Voice.symbiosis-widget). Set **input** and **output** to the port names in **Settings → MIDI**. The example uses illustrative numbers and a development SysEx message. Check your synth's MIDI chart before arming a page.
2. Stop playback. Drag the file from Finder onto an empty MIDI track. A populated track keeps its devices and clips, and the widget goes on a new track. You can also drop a file on **Controls → Widget**. Save to keep the installed panel in your project.
3. Use **ROUTE** to check the output, channel and audio return. **NOTES** enables the external instrument. Touch a pad, switch steps on or off and press **LAUNCH**. Use the scene arrows for another clip.
4. Select a page. Drag knobs and faders or tap a button. Click **EDIT** to inspect the actual messages. **ARM PAGE** sends the assigned values immediately. Automation and controller mappings address the underlying slots, so a change in visual order does not move recorded automation.
5. Choose your interface under **Settings → Audio**. If you supplied an audio pair, click **+ IN** for that stereo return. Use **FX** to process the sound in Symbiosis. Avoid routing the monitored audio back into the same recording input.

The [DeepMind 12 guide](../DEEPMIND_12.md) covers the [NRPN panel](DeepMind%2012%20NRPN.symbiosis-widget) and [CC panel](DeepMind%2012.symbiosis-widget). The [opsix guide](../OPSIX.md) covers its [four-page panel](opsix.symbiosis-widget). The built-in **Mappings** entries detect the USB port names. For a custom file, set the exact input, output and channel yourself. Save a copy under a new widget name if you change its control addresses. The dedicated sound editors check the original page assignments before applying sounds.

For the Behringer, copy the [factory PRO-800 panel](PRO-800.symbiosis-widget) for two-way CC control or the [PRO-8000 panel](PRO-8000.symbiosis-widget) for Klaine 0.10+ layer NRPNs. Both files start on channel 1 with the USB name `PRO 800`. Check the [firmware and audio setup](../PRO-800.md) before arming. Keep the original control assignments for [local sounds and morphs](../PRO-800.md#save-and-compare-sounds). Use **ON MOVE** to send only changes or **ARM PAGE** to send all assigned controls immediately.

For the Roland, use [SH-4d Tone](SH-4d%20Tone.symbiosis-widget) to edit a single synth layout or [SH-4d Rhythm](SH-4d%20Rhythm.symbiosis-widget) for drums only. **Settings → SH-4d → MAP 5 PARTS** builds the [complete linked instrument](../SH-4D.md) with four independent Tone tracks and a Rhythm track. Pick one setup per MIDI channel to avoid sending duplicate notes.

For the Korg, copy the [editable minilogue xd panel](minilogue%20xd.symbiosis-widget) to customize all six pages. It uses channel 2, 40 incoming control links and six output-only **TIDE** knobs. Check [the xd's MIDI channel and oscillator](../MINILOGUE_XD_MIDI.md) before arming. Use either the file or the built-in mapping on a given channel to avoid duplicate output.

## Start on a blank track

With playback stopped, select an empty MIDI track and choose **Controls → Widget → + MIDI WIDGET**. The new panel starts with an empty **CONTROL** page.

1. Click **ROUTE** to choose the hardware output, note channel and optional audio return. Go back to **Controls → Widget**.
2. Select **CONTROL → EDIT**. Set the MIDI Control output and channel for its messages. Pick a slot, give it a name and select a message type and number. For example, try CC 74 if your synth uses it for cutoff.
3. Return to the widget to check the layout. Set the initial values before arming. Save the project to keep the mapping. Use the file format below to share a panel across projects or customize the colors, positions and control styles.

## Write a panel

The [Studio Voice example](Studio%20Voice.symbiosis-widget) places two knobs, two faders and a button in five of the eight available columns. Its second page shows how to send high-resolution controls and a custom SysEx message.

![Studio Voice with a custom control layout](Studio.png)

Use a UTF-8 text editor and the extension `.symbiosis-widget`. Here is a smaller, complete example.

```json
{
  "version": 1,
  "name": "Pocket Synth",
  "input": "My Synth",
  "output": "My Synth",
  "channel": 1,
  "audio_pair": 2,
  "accent": "#63e5cc",
  "pages": [
    {
      "title": "FILTER",
      "accent": "#ffb565",
      "controls": [
        { "name": "Cutoff", "number": 74, "value": 64, "listen": true },
        { "name": "Resonance", "style": "fader", "number": 71, "column": 4 },
        { "name": "Hold", "style": "button", "number": 64, "column": 8 }
      ]
    }
  ]
}
```

| Field | Meaning |
| --- | --- |
| `version`, `name`, `output` | Required. Use version 1, a panel title and the exact output name. |
| `input`, `channel` | Optional keyboard and controller input. The channel is 1–16 and defaults to 1. Online control mappings use the CoreMIDI input identifier. Offline mappings use the exact port name. |
| `accent` | Optional six-digit RGB hex color for the panel or an individual page. |
| `audio_pair` | 0 leaves the return unspecified. 1 means inputs 1/2, 2 means 3/4, through 128 for 255/256. Monitoring starts off. |
| `drums`, `pads` | Use `true` for the hardware drum lane. Supply up to 16 pad labels in ascending pitch order from note 36. Pad 1 is at the lower left. |
| `pages` | Zero to eight pages. Each needs a title and one to eight controls. |
| `name`, `style`, `column` | Give the control a name. Styles are `knob`, `fader` or `button`. Columns run from 1 to 8. Omit the column to fill the next free position. |
| `listen` | Set to `true` to link the same incoming CC, pair or NRPN on the input and channel. Leave it off for outgoing controls only. |
| `mode`, `number`, `value`, `pattern` | Choose one message type below. Omitted values start at zero except for pitch bend, which starts at center. |

| Mode | Address and value |
| --- | --- |
| `cc` | Default. CC 0–119, value 0–127. |
| `pair` | MSB controller 0–31 with its LSB 32 higher. Value 0–16383. |
| `pro800_cc` | [Factory PRO-800](https://cdn-media.empowertribe.com/d070b1451258414fa134b8f71b75b18c/QSG_BE_0718-ABF_PRO-800_WW.pdf#page=54) continuous control. Give the coarse CC (8–37 or 39–42) and value 0–16383. Symbiosis sends coarse and fine CCs together. Cutoff uses CC 15 followed by CC 87. With `listen` enabled, input follows the seven-bit coarse CC only. |
| `pro800_switch` | Factory PRO-800 two-position switches. Use `"style": "button"` and a value of 0 for off or 64 for on. Valid CCs are 48–56, 58, 61–63, 65, 72, 74–77 and 79. The guide gives 48 and 49 the same label. Verify CC 49 on your unit before using it. |
| `bend` | Output only. Use `{"name":"Pitch bend","mode":"bend"}`. A value of 8192 is center, 0 is full down and 16383 is full up. Omit `number` or set it to 0. Leave `listen` off. The [analog desktop instruments](../BEHRINGER_ANALOG.md) use this mode for the ribbon and knob. |
| `dm_nrpn` | DeepMind continuous parameters with a 0–255 range. For example, `{ "name": "Cutoff", "mode": "dm_nrpn", "number": 39, "value": 160, "listen": true }`. See the [schema](widget.schema.json) for the allowed addresses. Symbiosis sends CC 99, 98, 6 and 38 together. |
| `nrpn` | Parameter and value 0–16383. |
| `xd_cc` | High-resolution minilogue xd control. Use 43 (cutoff), 44 (resonance), 54 (Shape) or 104 (Shift Shape) with a value of 0–1023. Set `listen` to `true` for input from the xd. Symbiosis handles the CC 63 prefix. |
| `xd_user` | Output only. For [minilogue xd USER oscillators](../MINILOGUE_XD_MIDI.md) with percentage controls, use parameter 1–6 and value 0–100. For example, `{ "name": "Detune", "mode": "xd_user", "number": 1, "value": 23 }` sets Tide Pool's detune to 23% when armed. |
| `sysex` | Output only. Give a complete `pattern` beginning with F0 and ending with F7. `{v}` inserts the high seven bits of the 14-bit value. See the [MIDI Control guide](../GUIDE.md#midi-control) for templates. |

Files are limited to 128 KiB. Names and patterns must fit 96 UTF-8 bytes. The importer checks every page and message before applying the panel. Change the file and drop it onto another blank track to try a revision. Existing projects keep their own copy.

## Editor assistance

The [widget schema](widget.schema.json) provides field suggestions and checks ranges as you type. If you open the Symbiosis repository in VS Code, merge these entries into your [workspace settings](https://code.visualstudio.com/docs/languages/json#_mapping-to-a-schema-in-the-workspace). Keep the schema association in the editor settings so the widget contains only fields understood by Symbiosis.

```json
{
  "files.associations": { "*.symbiosis-widget": "json" },
  "json.schemas": [
    { "fileMatch": ["*.symbiosis-widget"], "url": "./Docs/Widgets/widget.schema.json" }
  ]
}
```

The native importer also checks the encoded byte length of labels, column conflicts and the full SysEx template. Keep the page disarmed while reviewing the messages for a new instrument.
