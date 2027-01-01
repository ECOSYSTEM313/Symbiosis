# Korg opsix with Symbiosis

Open **Mappings → Korg → opsix** or **Settings → SYNTHS → opsix**. The
[opsix widget](Widgets/opsix.symbiosis-widget) puts four pages of controls on
a track. Use **SOUNDS** to compare two sets of settings and **MOTION** to
animate a control.

![The opsix editor with six operator sliders, six ratio dials and fine adjustment](Widgets/opsix-editor.png)

## Connect and check the panel

1. Connect USB MIDI. To hear or record the synth, connect **L/MONO** and **R**
   to a pair of line inputs on your audio interface and monitor that pair.
2. On the opsix, hold **SHIFT** and press **EFFECT**. Use **PAGE** to reach
   **GLOBAL → MIDI**. Turn **Tx CC** and **Rx CC** on. Check **Global Ch**
   with **OP SELECT** and change it with **DATA ENTRY C** or **F**.
3. In **SETUP**, check the detected USB pair and match the channel. Connect
   one opsix at a time. The module may appear as `opsix module` in both
   directions. Split ports use **KBD/KNOB** for input and **SOUND** for output.
4. Choose **ADD TRACK** or **OPEN TRACK**, then **EDITOR → LEVEL**. With
   sending disarmed, move the first operator slider on the synth through the
   displayed value. Check **Op 1 level**. Try its ratio knob on **RATIO**.
5. Choose **ON MOVE** to send edits one control at a time. **ARM PAGE** on the track
   sends all values on the page immediately. The starting values can change
   the sound considerably, especially on **LEVEL**.

If a keyboard model plays doubled notes when you monitor through the DAW,
turn **Local Control** off on the synth while the DAW returns those notes.

In **FINE EDIT**, choose operator **1** through **6**. Each tap of **−** or
**+** changes its level or ratio by one MIDI step. The display shows the
outgoing controller number and value. **DISARM ALL** stops control output
on every armed row of this track. The **NOTES** switch works independently.

![The opsix track with clip steps, notes, return routing and operator levels](Widgets/opsix-widget.png)

## Read a sound before editing

With system software **3.1.0 or later**, use **SOUNDS**, select **A**, then
**READ EDIT**. Symbiosis asks the synth for its current edited values over
MIDI-CI Property Exchange. Use a connection that passes SysEx in both
directions. Only a complete, valid reply replaces the selected side.

Select **B** and use **TRACK** to take the settings from your track, or change
the program on the synth and read it into B. **SAVE** and **LOAD** manage
named snapshots in Symbiosis. To copy settings to the track, disarm it first,
then choose **APPLY**. Applying sends no MIDI. Use **ON MOVE** for further
edits or **ARM PAGE** to transmit a whole page deliberately.

A hardware read covers 22 of the 26 controls below, excluding mod wheel,
volume, pan and expression. It omits the program name, individual operator
envelopes, waveforms and detailed effect settings. Keep the original program
on the synth. The reader never requests a program write.

To save a preview, choose **NAME NEW SOUND**, type its name, press Return,
then choose **SAVE**. A blend switches algorithm and glide at 50 percent.
Only controls present on both sides participate between the endpoints.
Save previews before switching instruments or channels.

## Editor pages

| Page | Controls | MIDI CC |
| --- | --- | --- |
| LEVEL | Operator levels 1–6, cutoff, resonance | 102–107, 74, 71 |
| RATIO | Operator ratios 1–6 | 108–113 |
| MACRO | Algorithm, attack, decay/release, FX 1–3 | 70, 73, 79, 81–83 |
| PLAY | Mod wheel, glide time, glide switch | 1, 5, 65 |
| PLAY | Volume, pan, expression, send only | 7, 10, 11 |

The first 23 controls follow matching panel messages. Values use MIDI's
0–127 range. Korg's example shows CC 70 value 29 as algorithm 10. Read the
synth display for the actual algorithm, ratio or frequency. **Attack** and
**Decay/Rel** affect all operators. FX behavior depends on the loaded effect.

For legato glide, select **Legato** on the hardware. The synth sends 0 for
Off, 64 for Legato and 127 for On. The switch treats 64 and 127 as active.
The hardware determines which active mode it uses when a CC arrives.

For a first motion lane, choose a blue-lit operator on the synth and vary its
**LEVEL** over a small range while holding a note. A blue operator modulates
the timbre. A red carrier changes the output level.

Under **MOTION**, choose a scene and an empty automation lane. Review the
pattern before writing. Arm **LEVEL** and launch the clip to hear it on the
synth. Undo removes the new automation.

![Clip Motion with operator level, rate, depth and a step preview](Widgets/opsix-motion.png)

## Verification and references

On a connected opsix module, the first operator's slider and ratio knob sent
CC 102 and 108 on channel 1. Hardware sends from Symbiosis and a live
**READ EDIT** exchange still need a bench check. Offline checks cover
Korg's example, split replies, port isolation and incomplete or invalid data.

- [Korg owner's manual](https://cdn.korg.com/us/support/download/files/dc109944c32fd473b555fee28318cf8d.pdf#page=116), pages 24, 42, 78, 95–98 and the MIDI chart on page 116.
- [Property Exchange MIDI implementation](https://www.korg.com/us/support/download/manual/0/874/5488/), sections 4-1 to 4-6.
- [Property Exchange resource list](https://www.korg.com/us/support/download/manual/0/874/5489/), `X-ParameterList` and `X-ProgramEdit`.
