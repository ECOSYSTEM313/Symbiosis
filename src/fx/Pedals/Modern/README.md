# Modern pedals

[Full panel gallery](../../../../Docs/EffectPanels.md#modern-pedals) · [Fang X controls](FangX/README.md) · [Cinder X controls](CinderX/README.md) · [Spiral D2 controls](SpiralD2/README.md) · [Velvet Sky 80 controls](../../80s/VelvetSky80/README.md)

Open **Audio effects → Pedalboard → Modern** for the three pedals. The arrow buttons step through circuits, clocks and routes. The ring around the footswitch goes dark in bypass. The bottom row of segments in the display follows output level.

## Fang X

For a tight high-gain sound, choose [Fang X](../../../../Docs/EffectPanels.md#fang_x), load Quartz Teeth and adjust TIGHT while muting the low strings. Use LOW DB to bring back body after the clipping stages. In Auto, Fang X goes before the amp split. Choose B In first to compare it with a clean amp on A.

## Neon Current

[![Neon Current in the rack](../../../../Docs/PanelPreviews/neon-current.png)](../../../../Docs/PanelPreviews/neon-current.png)

[Play the keyboard project](Neon%20Current.symbiosis) · [Audio track chain](Neon%20Current.symbiosis-chain)

For keys, open the project, select Neon Current and play a short bass note. The instrument is Witch King. The empty clip leaves the playing to you.

For guitar, open the triangle on Cinder X, Spiral D2 or Velvet Sky 80. Select **CHAIN → Neon Current → ADD**. On the new audio track, choose your input and enable monitoring, or drop a recording onto it.

| Stage | Listen for | Try |
| --- | --- | --- |
| [Cinder X](../../../../Docs/EffectPanels.md#cinder_x) | A treble boost pushes two tube stages. The dry blend holds onto the pick attack. | Raise DRIVE and lower RAIL. Compare with a lighter touch. The display shows both settings as percentages. |
| [Spiral D2](../../../../Docs/EffectPanels.md#spiral_d2) | A cluster of taps on the left answers on the right. | Play one short note and watch the two clock readouts. Choose a division or turn SYNC off to use milliseconds. The thin lines show feedback. |
| [Velvet Sky 80](../../../../Docs/EffectPanels.md#velvet_sky80) | The ensemble spreads the higher harmonics. | Switch CENTER to Lock, then check the result in mono. Lower BASS HZ to let more of the note spread in stereo. |

The starter uses variations on **Copper Crown**, **Echo Lace** and **Sub Safe**. Loading a preset replaces the starter’s settings for that device. The project and chain contain settings and cables only.

## Two amps

On a [dual amp board](../README.md#build-your-own-board), leave **NEXT** at Auto to put Cinder X before the splitter and the two stereo effects after Board Return. For a dry left side and a delayed right side, set both Pedalboard and Board Return to **L/R**, then choose **Loop B** before adding Spiral D2. Keep an ear on the return in mono when changing polarity.

## Offline factory check

From the Symbiosis repository root, run [the preset matrix](../../../../tools/pedal_matrix.zig) in a separate process. It reads the four factory folders and checks control names and ranges against the processors. Each of four Cinder X and four Fang X presets feeds six Spiral D2 presets and six Velvet Sky 80 presets for 288 combinations. It needs no audio interface or user recordings.

```sh
CL1/Tools/zig run -O ReleaseSafe --dep fx -Mroot=tools/pedal_matrix.zig \
    --dep words --dep analog -Mfx=src/fx/root.zig -Manalog=src/analog/root.zig \
    --dep theory -Mwords=src/words/root.zig --dep chrono -Mtheory=src/theory/root.zig \
    -Mchrono=src/chrono/composition.zig
```

Each combination starts with fresh state at 48 kHz and 126 BPM. The probe feeds four short stereo noise bursts and silence through the normal dry/wet paths in 64-frame blocks. It checks the reported 23-frame latency, finite output, peak level and remaining signal after 400 ms. Each pass lasts 1.6 seconds. A reference run gave these results. Louder inputs and other settings can exceed unity.

| Drive | Combinations | Output peak range | Smallest late peak | Over unity |
| --- | ---: | ---: | ---: | ---: |
| Cinder X | 144 | 0.1775–0.6303 | 0.0321 | 0 |
| Fang X | 144 | 0.2522–0.5470 | 0.0448 | 0 |

The reported times are percentiles of the average cost per block across preset combinations. They include signal generation and level checks. A live session also has interface, routing and host costs.
