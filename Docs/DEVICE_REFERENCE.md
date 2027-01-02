# Symbiosis Device Reference

[Effects gallery](EffectPanels.md) · [Poly gallery](PolyPanels.md) · [Modular gallery](RackPanels.md)

Every built-in device with its jacks and settings, grouped as in the browser. A `*` marks the value a choice starts at. For ranges, the last number is the starting value. See the [user manual](USER_MANUAL.md) for how to use them.

This file is written by `tools/device_reference.py`. Do not edit it by hand.

## Contents

- [Poly](#poly)
- [Mono](#mono)
- [Drums](#drums)
- [Drum synths](#drum-synths)
- [MIDI effects](#midi-effects)
- [Dynamics](#dynamics)
- [EQ and filters](#eq-and-filters)
- [Drive](#drive)
- [Modulation](#modulation)
- [Delay and reverb](#delay-and-reverb)
- [Pitch and resonance](#pitch-and-resonance)
- [80s FX](#80s-fx)
- [Pedalboard](#pedalboard)
- [Pedalboard · 70s](#pedalboard--70s)
- [Pedalboard · Modern](#pedalboard--modern)
- [Voice](#voice)
- [Whole chains](#whole-chains)
- [Oscillators](#oscillators)
- [Filters](#filters)
- [Vintage circuits](#vintage-circuits)
- [Envelopes and LFOs](#envelopes-and-lfos)
- [Motion generators](#motion-generators)
- [Nature](#nature)
- [Chaos](#chaos)
- [Life](#life)
- [Motion processors](#motion-processors)
- [Utilities](#utilities)
- [Proteins](#proteins)

<a id="instruments"></a>

## Poly

### Coral Reef 12, Divide-down synth

[View full panel](PolyPanels.md#coral-reef-12)

**In:** Notes (notes), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| WAVE | Saw*, Square, Pulse, Triangle |
| WIDTH | 5 to 95, 30 |
| PWM | 0 to 100, 25 |
| OCTAVE | -2 to 2, 0 |
| TEMPER | Equal*, Just, Pythag., Meantone, Werck. |
| DRIFT | 0 to 100, 25 |
| CUTOFF | 20 to 20000, 1100 |
| RESO | 0 to 100, 25 |
| ENV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 60 |
| ATTACK | 1 to 20000, 8 |
| DECAY | 1 to 20000, 1500 |
| SUSTAIN | 0 to 100, 60 |
| RELEASE | 1 to 20000, 600 |
| VELO | 0 to 100, 40 |
| LFO HZ | 0.05 to 20, 5.2 |
| VIBRATO | 0 to 100, 4 |
| BEND | 0 to 24, 2 |
| PEAKS | 0 to 100, 0 |
| PEAK HZ | 50 to 5000, 450 |
| SWEEP | 0 to 100, 30 |
| SPREAD | 0 to 100, 60 |
| LEVEL | 0 to 200, 100 |
| VOICES | All*, Mono, 2, 3, 4, 5, 6, 7, 8 |

### Grain 24, Granular synth

**In:** Notes (notes), Position (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOURCE | Classic*, Glass, Choir, Tape strings, Sub drone, Bowed metal, Sample |
| POSITION | 0 to 100, 35 |
| SPRAY | 0 to 100, 15 |
| SIZE | 0 to 100, 60 |
| DENSITY | 0 to 100, 55 |
| SCAN | -100 to 100, 15 |
| Freeze | Off*, On |
| REVERSE | 0 to 100, 15 |
| WIDTH | 0 to 100, 60 |
| Fade in | 2 to 98, 45 |
| Fade out | 2 to 98, 45 |
| CLOUD | 0 to 200, 100 |
| Stretch | Off*, On |
| Speed | -200 to 200, 100 |
| Fit to | Speed*, 1 bar, 2 bars, 4 bars, 8 bars |
| Rhythm loop | Off*, On |
| Grid | 1/4, 1/8, 1/16*, 1/32, 1/2, 1/1, 2/1, 4/1, 8/1 |
| Length | 1 bar, 2 bars, 4 bars, 8 bars* |
| Loop seed | 1 to 9999, 1 |
| Swing | 0 to 60, 12 |
| DRUMS | 0 to 200, 200 |
| TUNE | -24 to 24, 0 |
| Gate VCA | Off*, On |
| Gate length | 10 to 100, 50 |
| Trigger | Gate lane*, 1/16, 1/8, 1/4, 1/1, 1/2, 2/1, 4/1, 8/1 |
| Ratchet | 0 to 100, 0 |
| Ratchet max | 2 to 4, 3 |
| LOWPASS | 0 to 100, 80 |
| DRIVE | 0 to 100, 15 |
| REVERB | 0 to 100, 30 |
| ROOT | 0 to 127, 60 |
| Fine cents | -100 to 100, 0 |
| Window | Smooth*, Linear, Cosine |
| TOUCH | 0 to 100, 25 |
| VOICES | All*, Mono, 2, 3, 4, 5, 6, 7, 8 |

### Wolf 16, Sampler

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Init wolf*, Snare, Closed hat, Open hat, Clap, Tom, Bell, Howl, Own sample, G Kick, G Snare, G Clap, G Rim, G Closed hat, G Open hat, G Maracas, G Cymbal, G Low tom, G Mid tom, G Hi tom, G Cowbell, G Low conga, G Hi conga, G Claves |
| TUNE | -24 to 24, 0 |
| START | 0 to 98, 0 |
| END | 2 to 100, 100 |
| REVERSE | Off*, On |
| ONE SHOT | Off, On* |
| ATTACK | 0 to 500, 0 |
| DECAY | 8 to 5000, 580 |
| SUSTAIN | 0 to 100, 0 |
| RELEASE | 3 to 3000, 80 |
| DROP | 0 to 100, 32 |
| CUTOFF | 0 to 100, 86 |
| RESO | 0 to 100, 12 |
| DRIVE | 0 to 100, 18 |
| FOLD | 0 to 100, 0 |
| BITS | 4 to 16, 16 |
| CRUSH | 0 to 100, 0 |
| PAN | -100 to 100, 0 |
| OUTPUT | 0 to 100, 82 |
| MODEL | Console 4*, Clean 16, Home 8, Beat 12, Rack 12, Early 8, Studio 16, Punch 12, Pocket 8, Variable, Snap 8 |
| LOOP | Off*, Forward, To and fro |
| L FROM | 0 to 99, 0 |
| L TO | 1 to 100, 100 |
| L FADE | 0 to 100, 10 |
| TOUCH | 0 to 100, 25 |
| FILTER | Low*, Band, High, Notch, Peak, Off |
| FILTER ENV | -100 to 100, 0 |
| PITCH | By key*, Fixed |
| VOICES | 1 to 8, 8 |
| KEY | 0 to 127, 0 |

### Hardware Synth, Synth outside

[View full panel](../src/app/assets/hardware-synth.png)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CHANNEL | 1*, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, MPE |
| RETURN | None*, 1/2, 1, 2, 3/4, 3, 4, 5/6, 5, 6, 7/8, 7, 8, 9/10, 9, 10, 11/12, 11, 12, 13/14, 13, 14, 15/16, 15, 16, 17/18, 17, 18, 19/20, 19, 20, 21/22, 21, 22, 23/24, 23, 24, 25/26, 25, 26, 27/28, 27, 28, 29/30, 29, 30, 31/32, 31, 32, 33/34, 33, 34, 35/36, 35, 36, 37/38, 37, 38, 39/40, 39, 40, 41/42, 41, 42, 43/44, 43, 44, 45/46, 45, 46, 47/48, 47, 48, 49/50, 49, 50, 51/52, 51, 52, 53/54, 53, 54, 55/56, 55, 56, 57/58, 57, 58, 59/60, 59, 60, 61/62, 61, 62, 63/64, 63, 64, 65/66, 65, 66, 67/68, 67, 68, 69/70, 69, 70, 71/72, 71, 72, 73/74, 73, 74, 75/76, 75, 76, 77/78, 77, 78, 79/80, 79, 80, 81/82, 81, 82, 83/84, 83, 84, 85/86, 85, 86, 87/88, 87, 88, 89/90, 89, 90, 91/92, 91, 92, 93/94, 93, 94, 95/96, 95, 96, 97/98, 97, 98, 99/100, 99, 100, 101/102, 101, 102, 103/104, 103, 104, 105/106, 105, 106, 107/108, 107, 108, 109/110, 109, 110, 111/112, 111, 112, 113/114, 113, 114, 115/116, 115, 116, 117/118, 117, 118, 119/120, 119, 120, 121/122, 121, 122, 123/124, 123, 124, 125/126, 125, 126, 127/128, 127, 128, 129/130, 129, 130, 131/132, 131, 132, 133/134, 133, 134, 135/136, 135, 136, 137/138, 137, 138, 139/140, 139, 140, 141/142, 141, 142, 143/144, 143, 144, 145/146, 145, 146, 147/148, 147, 148, 149/150, 149, 150, 151/152, 151, 152, 153/154, 153, 154, 155/156, 155, 156, 157/158, 157, 158, 159/160, 159, 160, 161/162, 161, 162, 163/164, 163, 164, 165/166, 165, 166, 167/168, 167, 168, 169/170, 169, 170, 171/172, 171, 172, 173/174, 173, 174, 175/176, 175, 176, 177/178, 177, 178, 179/180, 179, 180, 181/182, 181, 182, 183/184, 183, 184, 185/186, 185, 186, 187/188, 187, 188, 189/190, 189, 190, 191/192, 191, 192, 193/194, 193, 194, 195/196, 195, 196, 197/198, 197, 198, 199/200, 199, 200, 201/202, 201, 202, 203/204, 203, 204, 205/206, 205, 206, 207/208, 207, 208, 209/210, 209, 210, 211/212, 211, 212, 213/214, 213, 214, 215/216, 215, 216, 217/218, 217, 218, 219/220, 219, 220, 221/222, 221, 222, 223/224, 223, 224, 225/226, 225, 226, 227/228, 227, 228, 229/230, 229, 230, 231/232, 231, 232, 233/234, 233, 234, 235/236, 235, 236, 237/238, 237, 238, 239/240, 239, 240, 241/242, 241, 242, 243/244, 243, 244, 245/246, 245, 246, 247/248, 247, 248, 249/250, 249, 250, 251/252, 251, 252, 253/254, 253, 254, 255/256, 255, 256 |
| GAIN DB | -36 to 36, 0 |
| DELAY MS | 0 to 100, 0 |
| BANK | 0 to 128, 0 |
| PROGRAM | 0 to 128, 0 |
| PAN | -100 to 100, 0 |
| MUTE | Off*, On |

### Pulsar 8, FM-1 acid bass

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 0 to 127, 64 |
| Reso | 0 to 127, 64 |
| Env Mod | 0 to 127, 64 |
| Decay | 0 to 127, 64 |
| Accent | 0 to 127, 64 |
| Wave | 0 to 127, 0 |
| Drive | 0 to 127, 0 |
| Slide | 0 to 127, 21 |
| VOICES | 1 to 8, 1 |

### Felucca Analog, FM-1 synth

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Wave | 0 to 127, 0 |
| Detune | 0 to 127, 10 |
| Mix | 0 to 127, 64 |
| Noise | 0 to 127, 0 |
| Cutoff | 0 to 127, 90 |
| Resonance | 0 to 127, 30 |
| Drive | 0 to 127, 0 |
| Key Track | 0 to 127, 64 |
| VOICES | 1 to 8, 8 |

### Felucca Lofi, FM-1 synth

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Chip | 0 to 127, 0 |
| Wave | 0 to 127, 0 |
| Duty | 0 to 127, 64 |
| Crush | 0 to 127, 0 |
| Sweep | 0 to 127, 0 |
| Vibrato | 0 to 127, 0 |
| Arp | 0 to 127, 0 |
| Tone | 0 to 127, 127 |
| VOICES | 1 to 8, 8 |

### Felucca Noise, FM-1 synth

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Mode | 0 to 127, 0 |
| Color | 0 to 127, 64 |
| Frequency | 0 to 127, 80 |
| Resonance | 0 to 127, 30 |
| Key Track | 0 to 127, 64 |
| Density | 0 to 127, 0 |
| Drift | 0 to 127, 0 |
| Crush | 0 to 127, 0 |
| VOICES | 1 to 8, 8 |

### Felucca Phase, FM-1 synth

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Wave | 0 to 127, 0 |
| Wave 2 | 0 to 127, 0 |
| DCW | 0 to 127, 60 |
| Envelope | 0 to 127, 64 |
| Detune | 0 to 127, 0 |
| Line | 0 to 127, 0 |
| Sub | 0 to 127, 0 |
| Fold | 0 to 127, 0 |
| VOICES | 1 to 8, 8 |

### Felucca Trio, FM-1 synth

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Wave | 0 to 127, 0 |
| Interval 2 | 0 to 127, 64 |
| Interval 3 | 0 to 127, 32 |
| Detune | 0 to 127, 15 |
| Mode | 0 to 127, 0 |
| Cutoff | 0 to 127, 80 |
| Resonance | 0 to 127, 40 |
| Width | 0 to 127, 64 |
| VOICES | 1 to 8, 8 |

### Felucca Wheel, FM-1 synth

[View full panel](PolyPanels.md#felucca)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Register | 0 to 127, 34 |
| Sub | 0 to 127, 64 |
| Body | 0 to 127, 64 |
| Top | 0 to 127, 64 |
| Percussion | 0 to 127, 0 |
| Click | 0 to 127, 40 |
| Drive | 0 to 127, 0 |
| Rotor | 0 to 127, 64 |
| VOICES | 1 to 8, 8 |

### MegaParsec, Eight-slot hybrid synth

[View full panel](PolyPanels.md#megaparsec)

**In:** Notes (notes), Pitch (cv), Cutoff (cv), X (cv), Y (cv), Excite (audio)<br>
**Out:** Out (audio), Env (cv), LFO 1 (cv), Step 1 (cv)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 6 |
| VOLUME | 0 to 100, 68 |
| A/B MIX | 0 to 100, 50 |
| VELOCITY | 0 to 100, 55 |
| WIDTH | 0 to 100, 75 |
| BEND | 0 to 24, 2 |
| PRESS | -100 to 100, 28 |
| WHEEL | -100 to 100, 50 |
| AUDIO IN | 0 to 100, 0 |
| DRONE | Off*, On |
| TRANSPOSE | -36 to 36, 0 |
| FEED | 0 to 100, 0 |
| RETURN | Filter, Fold*, FM, Exciter |
| ARP | Off*, On |
| ATTACK | 1 to 20000, 18 |
| DECAY | 1 to 20000, 800 |
| SUSTAIN | 0 to 100, 78 |
| RELEASE | 1 to 30000, 1700 |
| B ATTACK | 1 to 20000, 870 |
| B DECAY | 1 to 20000, 2600 |
| B SUST | 0 to 100, 55 |
| B REL | 1 to 30000, 4100 |
| ENV MIX | 0 to 100, 0 |
| VEL MIX | -100 to 100, 0 |
| KEY MIX | -100 to 100, 0 |
| A1 ENGINE | Off, 3D, VA, Wavetable, String, Granular, Terrain, Modal, FM* |
| A1 LEVEL | 0 to 100, 32 |
| A1 PAN | -100 to 100, -20 |
| A1 TUNE | -36 to 36, 0 |
| A1 FINE | -100 to 100, 0 |
| A1 TONE | 0 to 100, 24 |
| A1 MORPH | 0 to 100, 34 |
| A1 DETAIL | 0 to 100, 25 |
| A1 AUX | 0 to 100, 35 |
| A1 FEEDBACK | 0 to 100, 91 |
| A1 DAMPING | 0 to 100, 29 |
| A1 CUTOFF | 20 to 20000, 9200 |
| A2 ENGINE | Off, 3D*, VA, Wavetable, String, Granular, Terrain, Modal, FM |
| A2 LEVEL | 0 to 100, 0 |
| A2 PAN | -100 to 100, 0 |
| A2 TUNE | -36 to 36, 0 |
| A2 FINE | -100 to 100, 0 |
| A2 TONE | 0 to 100, 61 |
| A2 MORPH | 0 to 100, 34 |
| A2 DETAIL | 0 to 100, 25 |
| A2 AUX | 0 to 100, 35 |
| A2 FEEDBACK | 0 to 100, 91 |
| A2 DAMPING | 0 to 100, 29 |
| A2 CUTOFF | 20 to 20000, 9200 |
| A3 ENGINE | Off, 3D, VA*, Wavetable, String, Granular, Terrain, Modal, FM |
| A3 LEVEL | 0 to 100, 0 |
| A3 PAN | -100 to 100, 0 |
| A3 TUNE | -36 to 36, 0 |
| A3 FINE | -100 to 100, 0 |
| A3 TONE | 0 to 100, 61 |
| A3 MORPH | 0 to 100, 34 |
| A3 DETAIL | 0 to 100, 25 |
| A3 AUX | 0 to 100, 35 |
| A3 FEEDBACK | 0 to 100, 91 |
| A3 DAMPING | 0 to 100, 29 |
| A3 CUTOFF | 20 to 20000, 9200 |
| A4 ENGINE | Off, 3D, VA, Wavetable*, String, Granular, Terrain, Modal, FM |
| A4 LEVEL | 0 to 100, 27 |
| A4 PAN | -100 to 100, 23 |
| A4 TUNE | -36 to 36, -12 |
| A4 FINE | -100 to 100, 6 |
| A4 TONE | 0 to 100, 61 |
| A4 MORPH | 0 to 100, 34 |
| A4 DETAIL | 0 to 100, 25 |
| A4 AUX | 0 to 100, 35 |
| A4 FEEDBACK | 0 to 100, 91 |
| A4 DAMPING | 0 to 100, 29 |
| A4 CUTOFF | 20 to 20000, 9200 |
| B1 ENGINE | Off, 3D, VA, Wavetable, String*, Granular, Terrain, Modal, FM |
| B1 LEVEL | 0 to 100, 0 |
| B1 PAN | -100 to 100, 0 |
| B1 TUNE | -36 to 36, 0 |
| B1 FINE | -100 to 100, 0 |
| B1 TONE | 0 to 100, 61 |
| B1 MORPH | 0 to 100, 34 |
| B1 DETAIL | 0 to 100, 25 |
| B1 AUX | 0 to 100, 35 |
| B1 FEEDBACK | 0 to 100, 91 |
| B1 DAMPING | 0 to 100, 29 |
| B1 CUTOFF | 20 to 20000, 9200 |
| B2 ENGINE | Off, 3D, VA, Wavetable, String, Granular, Terrain, Modal*, FM |
| B2 LEVEL | 0 to 100, 77 |
| B2 PAN | -100 to 100, 0 |
| B2 TUNE | -36 to 36, 0 |
| B2 FINE | -100 to 100, 0 |
| B2 TONE | 0 to 100, 61 |
| B2 MORPH | 0 to 100, 34 |
| B2 DETAIL | 0 to 100, 25 |
| B2 AUX | 0 to 100, 35 |
| B2 FEEDBACK | 0 to 100, 91 |
| B2 DAMPING | 0 to 100, 29 |
| B2 CUTOFF | 20 to 20000, 9200 |
| B3 ENGINE | Off, 3D, VA, Wavetable, String, Granular*, Terrain, Modal, FM |
| B3 LEVEL | 0 to 100, 0 |
| B3 PAN | -100 to 100, 0 |
| B3 TUNE | -36 to 36, 0 |
| B3 FINE | -100 to 100, 0 |
| B3 TONE | 0 to 100, 61 |
| B3 MORPH | 0 to 100, 34 |
| B3 DETAIL | 0 to 100, 25 |
| B3 AUX | 0 to 100, 35 |
| B3 FEEDBACK | 0 to 100, 91 |
| B3 DAMPING | 0 to 100, 29 |
| B3 CUTOFF | 20 to 20000, 9200 |
| B4 ENGINE | Off, 3D, VA, Wavetable, String, Granular, Terrain*, Modal, FM |
| B4 LEVEL | 0 to 100, 0 |
| B4 PAN | -100 to 100, 0 |
| B4 TUNE | -36 to 36, 0 |
| B4 FINE | -100 to 100, 0 |
| B4 TONE | 0 to 100, 61 |
| B4 MORPH | 0 to 100, 34 |
| B4 DETAIL | 0 to 100, 25 |
| B4 AUX | 0 to 100, 35 |
| B4 FEEDBACK | 0 to 100, 91 |
| B4 DAMPING | 0 to 100, 29 |
| B4 CUTOFF | 20 to 20000, 9200 |
| A1 VARIANT | 0 to 39, 0 |
| A1 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| A1 POLARITY | Positive*, Negative |
| A1 WET | 0 to 100, 94 |
| A1 SUSTAINER | 0 to 100, 58 |
| A1 DRIFT | 0 to 100, 12 |
| A1 DRIVE | 0 to 100, 20 |
| A1 NOISE | 0 to 100, 4 |
| A1 CLOCK | 0 to 100, 1 |
| A1 SPREAD | 0 to 100, 43 |
| A1 INPUT | 0 to 100, 50 |
| A1 FILTER | Bypass*, LP, HP, Band, Notch |
| A1 RESO | 0 to 100, 13 |
| A1 SWEEP | -100 to 100, 0 |
| A1 ATTACK | 1 to 20000, 18 |
| A1 DECAY | 1 to 20000, 800 |
| A1 SUSTAIN | 0 to 100, 78 |
| A1 RELEASE | 1 to 30000, 1700 |
| A1 B ATTACK | 1 to 20000, 870 |
| A1 B DECAY | 1 to 20000, 2600 |
| A1 B SUST | 0 to 100, 55 |
| A1 B REL | 1 to 30000, 4100 |
| A1 ENV MIX | 0 to 100, 0 |
| A1 VEL MIX | -100 to 100, 0 |
| A1 KEY MIX | -100 to 100, 0 |
| A2 VARIANT | 0 to 39, 0 |
| A2 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| A2 POLARITY | Positive*, Negative |
| A2 WET | 0 to 100, 94 |
| A2 SUSTAINER | 0 to 100, 58 |
| A2 DRIFT | 0 to 100, 12 |
| A2 DRIVE | 0 to 100, 20 |
| A2 NOISE | 0 to 100, 4 |
| A2 CLOCK | 0 to 100, 1 |
| A2 SPREAD | 0 to 100, 43 |
| A2 INPUT | 0 to 100, 50 |
| A2 FILTER | Bypass*, LP, HP, Band, Notch |
| A2 RESO | 0 to 100, 13 |
| A2 SWEEP | -100 to 100, 0 |
| A2 ATTACK | 1 to 20000, 18 |
| A2 DECAY | 1 to 20000, 800 |
| A2 SUSTAIN | 0 to 100, 78 |
| A2 RELEASE | 1 to 30000, 1700 |
| A2 B ATTACK | 1 to 20000, 870 |
| A2 B DECAY | 1 to 20000, 2600 |
| A2 B SUST | 0 to 100, 55 |
| A2 B REL | 1 to 30000, 4100 |
| A2 ENV MIX | 0 to 100, 0 |
| A2 VEL MIX | -100 to 100, 0 |
| A2 KEY MIX | -100 to 100, 0 |
| A3 VARIANT | 0 to 39, 0 |
| A3 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| A3 POLARITY | Positive*, Negative |
| A3 WET | 0 to 100, 94 |
| A3 SUSTAINER | 0 to 100, 58 |
| A3 DRIFT | 0 to 100, 12 |
| A3 DRIVE | 0 to 100, 20 |
| A3 NOISE | 0 to 100, 4 |
| A3 CLOCK | 0 to 100, 1 |
| A3 SPREAD | 0 to 100, 43 |
| A3 INPUT | 0 to 100, 50 |
| A3 FILTER | Bypass*, LP, HP, Band, Notch |
| A3 RESO | 0 to 100, 13 |
| A3 SWEEP | -100 to 100, 0 |
| A3 ATTACK | 1 to 20000, 18 |
| A3 DECAY | 1 to 20000, 800 |
| A3 SUSTAIN | 0 to 100, 78 |
| A3 RELEASE | 1 to 30000, 1700 |
| A3 B ATTACK | 1 to 20000, 870 |
| A3 B DECAY | 1 to 20000, 2600 |
| A3 B SUST | 0 to 100, 55 |
| A3 B REL | 1 to 30000, 4100 |
| A3 ENV MIX | 0 to 100, 0 |
| A3 VEL MIX | -100 to 100, 0 |
| A3 KEY MIX | -100 to 100, 0 |
| A4 VARIANT | 0 to 39, 0 |
| A4 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| A4 POLARITY | Positive*, Negative |
| A4 WET | 0 to 100, 94 |
| A4 SUSTAINER | 0 to 100, 58 |
| A4 DRIFT | 0 to 100, 12 |
| A4 DRIVE | 0 to 100, 20 |
| A4 NOISE | 0 to 100, 4 |
| A4 CLOCK | 0 to 100, 1 |
| A4 SPREAD | 0 to 100, 43 |
| A4 INPUT | 0 to 100, 50 |
| A4 FILTER | Bypass, LP*, HP, Band, Notch |
| A4 RESO | 0 to 100, 13 |
| A4 SWEEP | -100 to 100, 0 |
| A4 ATTACK | 1 to 20000, 18 |
| A4 DECAY | 1 to 20000, 800 |
| A4 SUSTAIN | 0 to 100, 78 |
| A4 RELEASE | 1 to 30000, 1700 |
| A4 B ATTACK | 1 to 20000, 870 |
| A4 B DECAY | 1 to 20000, 2600 |
| A4 B SUST | 0 to 100, 55 |
| A4 B REL | 1 to 30000, 4100 |
| A4 ENV MIX | 0 to 100, 0 |
| A4 VEL MIX | -100 to 100, 0 |
| A4 KEY MIX | -100 to 100, 0 |
| B1 VARIANT | 0 to 39, 0 |
| B1 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| B1 POLARITY | Positive*, Negative |
| B1 WET | 0 to 100, 94 |
| B1 SUSTAINER | 0 to 100, 58 |
| B1 DRIFT | 0 to 100, 12 |
| B1 DRIVE | 0 to 100, 20 |
| B1 NOISE | 0 to 100, 4 |
| B1 CLOCK | 0 to 100, 1 |
| B1 SPREAD | 0 to 100, 43 |
| B1 INPUT | 0 to 100, 50 |
| B1 FILTER | Bypass*, LP, HP, Band, Notch |
| B1 RESO | 0 to 100, 13 |
| B1 SWEEP | -100 to 100, 0 |
| B1 ATTACK | 1 to 20000, 18 |
| B1 DECAY | 1 to 20000, 800 |
| B1 SUSTAIN | 0 to 100, 78 |
| B1 RELEASE | 1 to 30000, 1700 |
| B1 B ATTACK | 1 to 20000, 870 |
| B1 B DECAY | 1 to 20000, 2600 |
| B1 B SUST | 0 to 100, 55 |
| B1 B REL | 1 to 30000, 4100 |
| B1 ENV MIX | 0 to 100, 0 |
| B1 VEL MIX | -100 to 100, 0 |
| B1 KEY MIX | -100 to 100, 0 |
| B2 VARIANT | 0 to 39, 0 |
| B2 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| B2 POLARITY | Positive*, Negative |
| B2 WET | 0 to 100, 94 |
| B2 SUSTAINER | 0 to 100, 58 |
| B2 DRIFT | 0 to 100, 12 |
| B2 DRIVE | 0 to 100, 20 |
| B2 NOISE | 0 to 100, 4 |
| B2 CLOCK | 0 to 100, 1 |
| B2 SPREAD | 0 to 100, 43 |
| B2 INPUT | 0 to 100, 50 |
| B2 FILTER | Bypass*, LP, HP, Band, Notch |
| B2 RESO | 0 to 100, 13 |
| B2 SWEEP | -100 to 100, 0 |
| B2 ATTACK | 1 to 20000, 18 |
| B2 DECAY | 1 to 20000, 800 |
| B2 SUSTAIN | 0 to 100, 78 |
| B2 RELEASE | 1 to 30000, 1700 |
| B2 B ATTACK | 1 to 20000, 870 |
| B2 B DECAY | 1 to 20000, 2600 |
| B2 B SUST | 0 to 100, 55 |
| B2 B REL | 1 to 30000, 4100 |
| B2 ENV MIX | 0 to 100, 0 |
| B2 VEL MIX | -100 to 100, 0 |
| B2 KEY MIX | -100 to 100, 0 |
| B3 VARIANT | 0 to 39, 0 |
| B3 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| B3 POLARITY | Positive*, Negative |
| B3 WET | 0 to 100, 94 |
| B3 SUSTAINER | 0 to 100, 58 |
| B3 DRIFT | 0 to 100, 12 |
| B3 DRIVE | 0 to 100, 20 |
| B3 NOISE | 0 to 100, 4 |
| B3 CLOCK | 0 to 100, 1 |
| B3 SPREAD | 0 to 100, 43 |
| B3 INPUT | 0 to 100, 50 |
| B3 FILTER | Bypass*, LP, HP, Band, Notch |
| B3 RESO | 0 to 100, 13 |
| B3 SWEEP | -100 to 100, 0 |
| B3 ATTACK | 1 to 20000, 18 |
| B3 DECAY | 1 to 20000, 800 |
| B3 SUSTAIN | 0 to 100, 78 |
| B3 RELEASE | 1 to 30000, 1700 |
| B3 B ATTACK | 1 to 20000, 870 |
| B3 B DECAY | 1 to 20000, 2600 |
| B3 B SUST | 0 to 100, 55 |
| B3 B REL | 1 to 30000, 4100 |
| B3 ENV MIX | 0 to 100, 0 |
| B3 VEL MIX | -100 to 100, 0 |
| B3 KEY MIX | -100 to 100, 0 |
| B4 VARIANT | 0 to 39, 0 |
| B4 EXCITER | Impulse, Noise, S&H, Sine, Triangle, Saw, Square, Bowed* |
| B4 POLARITY | Positive*, Negative |
| B4 WET | 0 to 100, 94 |
| B4 SUSTAINER | 0 to 100, 58 |
| B4 DRIFT | 0 to 100, 12 |
| B4 DRIVE | 0 to 100, 20 |
| B4 NOISE | 0 to 100, 4 |
| B4 CLOCK | 0 to 100, 1 |
| B4 SPREAD | 0 to 100, 43 |
| B4 INPUT | 0 to 100, 50 |
| B4 FILTER | Bypass*, LP, HP, Band, Notch |
| B4 RESO | 0 to 100, 13 |
| B4 SWEEP | -100 to 100, 0 |
| B4 ATTACK | 1 to 20000, 18 |
| B4 DECAY | 1 to 20000, 800 |
| B4 SUSTAIN | 0 to 100, 78 |
| B4 RELEASE | 1 to 30000, 1700 |
| B4 B ATTACK | 1 to 20000, 870 |
| B4 B DECAY | 1 to 20000, 2600 |
| B4 B SUST | 0 to 100, 55 |
| B4 B REL | 1 to 30000, 4100 |
| B4 ENV MIX | 0 to 100, 0 |
| B4 VEL MIX | -100 to 100, 0 |
| B4 KEY MIX | -100 to 100, 0 |
| FILTER PATH | Series*, Parallel, A only, B only |
| FILTER MIX | 0 to 100, 50 |
| DELAY PATH | Off*, Series, Parallel, A only, B only, Ping pong |
| LOOP SEND | 0 to 100, 0 |
| ENERGY | 0 to 100, 0 |
| BUS TONE | 0 to 100, 61 |
| BUS DRIVE | 0 to 100, 23 |
| ORBIT | 0 to 100, 0 |
| BLOOM | 0 to 100, 0 |
| GLIMMER | 0 to 100, 0 |
| SMEAR | 0 to 100, 0 |
| COMB | 0 to 100, 0 |
| DRIFT | 0 to 100, 0 |
| SPRAY | 0 to 100, 0 |
| TRAIL | 0 to 100, 0 |
| A MODEL | Off, LP 12*, LP 24, HP 12, HP 24, Band, Notch, Peak, Low shelf, High shelf, Morph |
| A FREQ | 20 to 20000, 9200 |
| A RESO | 0 to 100, 16 |
| A DRIVE | 0 to 100, 8 |
| A MIX | 0 to 100, 100 |
| A MORPH | 0 to 100, 50 |
| A ENV | -100 to 100, 0 |
| B MODEL | Off*, LP 12, LP 24, HP 12, HP 24, Band, Notch, Peak, Low shelf, High shelf, Morph |
| B FREQ | 20 to 20000, 2200 |
| B RESO | 0 to 100, 16 |
| B DRIVE | 0 to 100, 8 |
| B MIX | 0 to 100, 100 |
| B MORPH | 0 to 100, 50 |
| B ENV | -100 to 100, 0 |
| A TIME MS | 1 to 4000, 372 |
| A SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| A REPEAT | 0 to 100, 39 |
| A COLOR | 0 to 100, 65 |
| A ECHO | 0 to 100, 22 |
| A GATE | 0 to 100, 0 |
| A PAN | -100 to 100, -52 |
| B TIME MS | 1 to 4000, 570 |
| B SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| B REPEAT | 0 to 100, 39 |
| B COLOR | 0 to 100, 65 |
| B ECHO | 0 to 100, 22 |
| B GATE | 0 to 100, 0 |
| B PAN | -100 to 100, 52 |
| NET L > L | -100 to 100, 0 |
| NET L > R | -100 to 100, 0 |
| NET L > BBD | -100 to 100, 0 |
| NET L > FM | -100 to 100, 0 |
| NET L > MOD | -100 to 100, 0 |
| NET L > FX | -100 to 100, 0 |
| NET R > L | -100 to 100, 0 |
| NET R > R | -100 to 100, 0 |
| NET R > BBD | -100 to 100, 0 |
| NET R > FM | -100 to 100, 0 |
| NET R > MOD | -100 to 100, 0 |
| NET R > FX | -100 to 100, 0 |
| NET BBD > L | -100 to 100, 0 |
| NET BBD > R | -100 to 100, 0 |
| NET BBD > BBD | -100 to 100, 0 |
| NET BBD > FM | -100 to 100, 0 |
| NET BBD > MOD | -100 to 100, 0 |
| NET BBD > FX | -100 to 100, 0 |
| NET FM > L | -100 to 100, 0 |
| NET FM > R | -100 to 100, 0 |
| NET FM > BBD | -100 to 100, 0 |
| NET FM > FM | -100 to 100, 0 |
| NET FM > MOD | -100 to 100, 0 |
| NET FM > FX | -100 to 100, 0 |
| NET MOD > L | -100 to 100, 0 |
| NET MOD > R | -100 to 100, 0 |
| NET MOD > BBD | -100 to 100, 0 |
| NET MOD > FM | -100 to 100, 0 |
| NET MOD > MOD | -100 to 100, 0 |
| NET MOD > FX | -100 to 100, 0 |
| NET FX > L | -100 to 100, 0 |
| NET FX > R | -100 to 100, 0 |
| NET FX > BBD | -100 to 100, 0 |
| NET FX > FM | -100 to 100, 0 |
| NET FX > MOD | -100 to 100, 0 |
| NET FX > FX | -100 to 100, 0 |
| LFO 1 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 1 HZ | 0.01 to 40, 0.16 |
| LFO 1 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 1 AMOUNT | 0 to 100, 100 |
| LFO 2 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 2 HZ | 0.01 to 40, 0.47 |
| LFO 2 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 2 AMOUNT | 0 to 100, 100 |
| LFO 3 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 3 HZ | 0.01 to 40, 0.64 |
| LFO 3 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 3 AMOUNT | 0 to 100, 100 |
| LFO 4 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 4 HZ | 0.01 to 40, 0.81 |
| LFO 4 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 4 AMOUNT | 0 to 100, 100 |
| LFO 5 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 5 HZ | 0.01 to 40, 0.98 |
| LFO 5 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 5 AMOUNT | 0 to 100, 100 |
| LFO 6 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 6 HZ | 0.01 to 40, 1.15 |
| LFO 6 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 6 AMOUNT | 0 to 100, 100 |
| LFO 7 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 7 HZ | 0.01 to 40, 1.32 |
| LFO 7 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 7 AMOUNT | 0 to 100, 100 |
| LFO 8 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 8 HZ | 0.01 to 40, 1.49 |
| LFO 8 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 8 AMOUNT | 0 to 100, 100 |
| LFO 9 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 9 HZ | 0.01 to 40, 1.66 |
| LFO 9 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 9 AMOUNT | 0 to 100, 100 |
| LFO 10 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 10 HZ | 0.01 to 40, 1.83 |
| LFO 10 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 10 AMOUNT | 0 to 100, 100 |
| LFO 11 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 11 HZ | 0.01 to 40, 2 |
| LFO 11 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 11 AMOUNT | 0 to 100, 100 |
| LFO 12 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 12 HZ | 0.01 to 40, 2.17 |
| LFO 12 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 12 AMOUNT | 0 to 100, 100 |
| LFO 13 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 13 HZ | 0.01 to 40, 2.34 |
| LFO 13 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 13 AMOUNT | 0 to 100, 100 |
| LFO 14 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 14 HZ | 0.01 to 40, 2.51 |
| LFO 14 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 14 AMOUNT | 0 to 100, 100 |
| LFO 15 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 15 HZ | 0.01 to 40, 2.68 |
| LFO 15 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 15 AMOUNT | 0 to 100, 100 |
| LFO 16 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 16 HZ | 0.01 to 40, 2.85 |
| LFO 16 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 16 AMOUNT | 0 to 100, 100 |
| LFO 17 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 17 HZ | 0.01 to 40, 3.02 |
| LFO 17 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 17 AMOUNT | 0 to 100, 100 |
| LFO 18 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 18 HZ | 0.01 to 40, 3.19 |
| LFO 18 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 18 AMOUNT | 0 to 100, 100 |
| LFO 19 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 19 HZ | 0.01 to 40, 3.36 |
| LFO 19 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 19 AMOUNT | 0 to 100, 100 |
| LFO 20 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 20 HZ | 0.01 to 40, 3.53 |
| LFO 20 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 20 AMOUNT | 0 to 100, 100 |
| LFO 21 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 21 HZ | 0.01 to 40, 3.7 |
| LFO 21 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 21 AMOUNT | 0 to 100, 100 |
| LFO 22 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 22 HZ | 0.01 to 40, 3.87 |
| LFO 22 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 22 AMOUNT | 0 to 100, 100 |
| LFO 23 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 23 HZ | 0.01 to 40, 4.04 |
| LFO 23 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 23 AMOUNT | 0 to 100, 100 |
| LFO 24 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 24 HZ | 0.01 to 40, 4.21 |
| LFO 24 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 24 AMOUNT | 0 to 100, 100 |
| LFO 25 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 25 HZ | 0.01 to 40, 4.38 |
| LFO 25 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 25 AMOUNT | 0 to 100, 100 |
| LFO 26 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 26 HZ | 0.01 to 40, 4.55 |
| LFO 26 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 26 AMOUNT | 0 to 100, 100 |
| LFO 27 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 27 HZ | 0.01 to 40, 4.72 |
| LFO 27 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 27 AMOUNT | 0 to 100, 100 |
| LFO 28 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 28 HZ | 0.01 to 40, 4.89 |
| LFO 28 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 28 AMOUNT | 0 to 100, 100 |
| LFO 29 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 29 HZ | 0.01 to 40, 5.06 |
| LFO 29 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 29 AMOUNT | 0 to 100, 100 |
| LFO 30 WAVE | Sine*, Triangle, Ramp, Down, Square, Hold, Glide |
| LFO 30 HZ | 0.01 to 40, 5.23 |
| LFO 30 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| LFO 30 AMOUNT | 0 to 100, 100 |
| MOD 1 SOURCE | None, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1*, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 1 SLOT | All, A1, A2, A3, A4*, B1, B2, B3, B4 |
| MOD 1 DEST | Level, Pitch, Pan, Tone*, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 1 AMOUNT | -100 to 100, 19 |
| MOD 2 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 2 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 2 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 2 AMOUNT | -100 to 100, 0 |
| MOD 3 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 3 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 3 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 3 AMOUNT | -100 to 100, 0 |
| MOD 4 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 4 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 4 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 4 AMOUNT | -100 to 100, 0 |
| MOD 5 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 5 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 5 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 5 AMOUNT | -100 to 100, 0 |
| MOD 6 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 6 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 6 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 6 AMOUNT | -100 to 100, 0 |
| MOD 7 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 7 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 7 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 7 AMOUNT | -100 to 100, 0 |
| MOD 8 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 8 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 8 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 8 AMOUNT | -100 to 100, 0 |
| MOD 9 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 9 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 9 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 9 AMOUNT | -100 to 100, 0 |
| MOD 10 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 10 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 10 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 10 AMOUNT | -100 to 100, 0 |
| MOD 11 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 11 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 11 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 11 AMOUNT | -100 to 100, 0 |
| MOD 12 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 12 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 12 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 12 AMOUNT | -100 to 100, 0 |
| MOD 13 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 13 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 13 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 13 AMOUNT | -100 to 100, 0 |
| MOD 14 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 14 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 14 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 14 AMOUNT | -100 to 100, 0 |
| MOD 15 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 15 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 15 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 15 AMOUNT | -100 to 100, 0 |
| MOD 16 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 16 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 16 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 16 AMOUNT | -100 to 100, 0 |
| MOD 17 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 17 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 17 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 17 AMOUNT | -100 to 100, 0 |
| MOD 18 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 18 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 18 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 18 AMOUNT | -100 to 100, 0 |
| MOD 19 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 19 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 19 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 19 AMOUNT | -100 to 100, 0 |
| MOD 20 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 20 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 20 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 20 AMOUNT | -100 to 100, 0 |
| MOD 21 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 21 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 21 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 21 AMOUNT | -100 to 100, 0 |
| MOD 22 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 22 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 22 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 22 AMOUNT | -100 to 100, 0 |
| MOD 23 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 23 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 23 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 23 AMOUNT | -100 to 100, 0 |
| MOD 24 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 24 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 24 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 24 AMOUNT | -100 to 100, 0 |
| MOD 25 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 25 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 25 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 25 AMOUNT | -100 to 100, 0 |
| MOD 26 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 26 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 26 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 26 AMOUNT | -100 to 100, 0 |
| MOD 27 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 27 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 27 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 27 AMOUNT | -100 to 100, 0 |
| MOD 28 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 28 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 28 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 28 AMOUNT | -100 to 100, 0 |
| MOD 29 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 29 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 29 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 29 AMOUNT | -100 to 100, 0 |
| MOD 30 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 30 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 30 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 30 AMOUNT | -100 to 100, 0 |
| MOD 31 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 31 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 31 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 31 AMOUNT | -100 to 100, 0 |
| MOD 32 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 32 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 32 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 32 AMOUNT | -100 to 100, 0 |
| MOD 33 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 33 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 33 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 33 AMOUNT | -100 to 100, 0 |
| MOD 34 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 34 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 34 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 34 AMOUNT | -100 to 100, 0 |
| MOD 35 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 35 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 35 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 35 AMOUNT | -100 to 100, 0 |
| MOD 36 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 36 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 36 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 36 AMOUNT | -100 to 100, 0 |
| MOD 37 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 37 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 37 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 37 AMOUNT | -100 to 100, 0 |
| MOD 38 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 38 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 38 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 38 AMOUNT | -100 to 100, 0 |
| MOD 39 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 39 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 39 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 39 AMOUNT | -100 to 100, 0 |
| MOD 40 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 40 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 40 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 40 AMOUNT | -100 to 100, 0 |
| MOD 41 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 41 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 41 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 41 AMOUNT | -100 to 100, 0 |
| MOD 42 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 42 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 42 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 42 AMOUNT | -100 to 100, 0 |
| MOD 43 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 43 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 43 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 43 AMOUNT | -100 to 100, 0 |
| MOD 44 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 44 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 44 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 44 AMOUNT | -100 to 100, 0 |
| MOD 45 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 45 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 45 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 45 AMOUNT | -100 to 100, 0 |
| MOD 46 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 46 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 46 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 46 AMOUNT | -100 to 100, 0 |
| MOD 47 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 47 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 47 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 47 AMOUNT | -100 to 100, 0 |
| MOD 48 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 48 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 48 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 48 AMOUNT | -100 to 100, 0 |
| MOD 49 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 49 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 49 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 49 AMOUNT | -100 to 100, 0 |
| MOD 50 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 50 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 50 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 50 AMOUNT | -100 to 100, 0 |
| MOD 51 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 51 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 51 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 51 AMOUNT | -100 to 100, 0 |
| MOD 52 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 52 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 52 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 52 AMOUNT | -100 to 100, 0 |
| MOD 53 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 53 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 53 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 53 AMOUNT | -100 to 100, 0 |
| MOD 54 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 54 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 54 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 54 AMOUNT | -100 to 100, 0 |
| MOD 55 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 55 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 55 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 55 AMOUNT | -100 to 100, 0 |
| MOD 56 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 56 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 56 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 56 AMOUNT | -100 to 100, 0 |
| MOD 57 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 57 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 57 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 57 AMOUNT | -100 to 100, 0 |
| MOD 58 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 58 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 58 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 58 AMOUNT | -100 to 100, 0 |
| MOD 59 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 59 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 59 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 59 AMOUNT | -100 to 100, 0 |
| MOD 60 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 60 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 60 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 60 AMOUNT | -100 to 100, 0 |
| MOD 61 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 61 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 61 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 61 AMOUNT | -100 to 100, 0 |
| MOD 62 SOURCE | None*, Velocity, Key, Mod wheel, Pressure, Timbre, Envelope, Random, CV X, CV Y, Gate, LFO 1, LFO 2, LFO 3, LFO 4, LFO 5, LFO 6, LFO 7, LFO 8, LFO 9, LFO 10, LFO 11, LFO 12, LFO 13, LFO 14, LFO 15, LFO 16, LFO 17, LFO 18, LFO 19, LFO 20, LFO 21, LFO 22, LFO 23, LFO 24, LFO 25, LFO 26, LFO 27, LFO 28, LFO 29, LFO 30, Step 1, Step 2, Step 3, Step 4 |
| MOD 62 SLOT | All*, A1, A2, A3, A4, B1, B2, B3, B4 |
| MOD 62 DEST | Level*, Pitch, Pan, Tone, Morph, Detail, Aux, Feedback, Damping, Excite, Drift, Wet mix, Cutoff, Reso, Env mix, Drive, FM |
| MOD 62 AMOUNT | -100 to 100, 0 |
| STEP 1 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| STEP 1 LENGTH | 1 to 16, 16 |
| STEP 1 VALUE 1 | -100 to 100, 0 |
| STEP 1 VALUE 2 | -100 to 100, 0 |
| STEP 1 VALUE 3 | -100 to 100, 0 |
| STEP 1 VALUE 4 | -100 to 100, 0 |
| STEP 1 VALUE 5 | -100 to 100, 0 |
| STEP 1 VALUE 6 | -100 to 100, 0 |
| STEP 1 VALUE 7 | -100 to 100, 0 |
| STEP 1 VALUE 8 | -100 to 100, 0 |
| STEP 1 VALUE 9 | -100 to 100, 0 |
| STEP 1 VALUE 10 | -100 to 100, 0 |
| STEP 1 VALUE 11 | -100 to 100, 0 |
| STEP 1 VALUE 12 | -100 to 100, 0 |
| STEP 1 VALUE 13 | -100 to 100, 0 |
| STEP 1 VALUE 14 | -100 to 100, 0 |
| STEP 1 VALUE 15 | -100 to 100, 0 |
| STEP 1 VALUE 16 | -100 to 100, 0 |
| STEP 2 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| STEP 2 LENGTH | 1 to 16, 16 |
| STEP 2 VALUE 1 | -100 to 100, 0 |
| STEP 2 VALUE 2 | -100 to 100, 0 |
| STEP 2 VALUE 3 | -100 to 100, 0 |
| STEP 2 VALUE 4 | -100 to 100, 0 |
| STEP 2 VALUE 5 | -100 to 100, 0 |
| STEP 2 VALUE 6 | -100 to 100, 0 |
| STEP 2 VALUE 7 | -100 to 100, 0 |
| STEP 2 VALUE 8 | -100 to 100, 0 |
| STEP 2 VALUE 9 | -100 to 100, 0 |
| STEP 2 VALUE 10 | -100 to 100, 0 |
| STEP 2 VALUE 11 | -100 to 100, 0 |
| STEP 2 VALUE 12 | -100 to 100, 0 |
| STEP 2 VALUE 13 | -100 to 100, 0 |
| STEP 2 VALUE 14 | -100 to 100, 0 |
| STEP 2 VALUE 15 | -100 to 100, 0 |
| STEP 2 VALUE 16 | -100 to 100, 0 |
| STEP 3 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| STEP 3 LENGTH | 1 to 16, 16 |
| STEP 3 VALUE 1 | -100 to 100, 0 |
| STEP 3 VALUE 2 | -100 to 100, 0 |
| STEP 3 VALUE 3 | -100 to 100, 0 |
| STEP 3 VALUE 4 | -100 to 100, 0 |
| STEP 3 VALUE 5 | -100 to 100, 0 |
| STEP 3 VALUE 6 | -100 to 100, 0 |
| STEP 3 VALUE 7 | -100 to 100, 0 |
| STEP 3 VALUE 8 | -100 to 100, 0 |
| STEP 3 VALUE 9 | -100 to 100, 0 |
| STEP 3 VALUE 10 | -100 to 100, 0 |
| STEP 3 VALUE 11 | -100 to 100, 0 |
| STEP 3 VALUE 12 | -100 to 100, 0 |
| STEP 3 VALUE 13 | -100 to 100, 0 |
| STEP 3 VALUE 14 | -100 to 100, 0 |
| STEP 3 VALUE 15 | -100 to 100, 0 |
| STEP 3 VALUE 16 | -100 to 100, 0 |
| STEP 4 SYNC | Free*, 1/64, 1/32, 1/16, 1/8T, 1/8, 1/8D, 1/4T, 1/4, 1/4D, 1/2, 1/2D, 1 bar, 2 bars |
| STEP 4 LENGTH | 1 to 16, 16 |
| STEP 4 VALUE 1 | -100 to 100, 0 |
| STEP 4 VALUE 2 | -100 to 100, 0 |
| STEP 4 VALUE 3 | -100 to 100, 0 |
| STEP 4 VALUE 4 | -100 to 100, 0 |
| STEP 4 VALUE 5 | -100 to 100, 0 |
| STEP 4 VALUE 6 | -100 to 100, 0 |
| STEP 4 VALUE 7 | -100 to 100, 0 |
| STEP 4 VALUE 8 | -100 to 100, 0 |
| STEP 4 VALUE 9 | -100 to 100, 0 |
| STEP 4 VALUE 10 | -100 to 100, 0 |
| STEP 4 VALUE 11 | -100 to 100, 0 |
| STEP 4 VALUE 12 | -100 to 100, 0 |
| STEP 4 VALUE 13 | -100 to 100, 0 |
| STEP 4 VALUE 14 | -100 to 100, 0 |
| STEP 4 VALUE 15 | -100 to 100, 0 |
| STEP 4 VALUE 16 | -100 to 100, 0 |
| ARP STYLE | Up*, Down, Up+Down, Down+Up, Converge, Diverge, As played, Random, Chord |
| ARP RATE | 1/1, 1/2, 1/4., 1/2T, 1/4, 1/8., 1/4T, 1/8, 1/16., 1/8T, 1/16*, 1/16T, 1/32, 1/32T, 1/64, 2/1, 4/1, 8/1 |
| ARP GATE | 1 to 200, 70 |
| ARP OCTAVES | 1 to 4, 2 |
| ARP SWING | 0 to 75, 0 |
| ARP HOLD | Off*, On |
| ARP RESTART | Chord*, Key, Bar |
| ARP CHANCE | 0 to 100, 100 |

### Nimbus, Giant vector pad synth

[View full panel](PolyPanels.md#nimbus)

**In:** Notes (notes), Pitch (cv), Cutoff (cv), X (cv), Y (cv), Vowel (cv)<br>
**Out:** Out (audio), Env (cv)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 8 |
| CORNER A | Warm Saw*, Glass Bell, Choir, Shimmer 5th, Hollow Pulse, String Ens, Drawbar, Sub Drone |
| CORNER B | Warm Saw, Glass Bell*, Choir, Shimmer 5th, Hollow Pulse, String Ens, Drawbar, Sub Drone |
| CORNER C | Warm Saw, Glass Bell, Choir*, Shimmer 5th, Hollow Pulse, String Ens, Drawbar, Sub Drone |
| CORNER D | Warm Saw, Glass Bell, Choir, Shimmer 5th*, Hollow Pulse, String Ens, Drawbar, Sub Drone |
| VECTOR X | 0 to 100, 50 |
| VECTOR Y | 0 to 100, 50 |
| ORBIT | 0 to 100, 42 |
| ORBIT HZ | 0.02 to 2, 0.14 |
| WARP | 0 to 100, 18 |
| CROSS FM | 0 to 100, 10 |
| DETUNE | 0 to 50, 14 |
| DRIFT | 0 to 100, 30 |
| CUTOFF | 40 to 18000, 2200 |
| RESO | 0 to 100, 24 |
| KEY TRK | 0 to 100, 45 |
| F ENV | -100 to 100, 42 |
| VOWEL | 0 to 100, 25 |
| VOWEL MIX | 0 to 100, 22 |
| ATTACK | 5 to 15000, 850 |
| DECAY | 20 to 15000, 1800 |
| SUSTAIN | 0 to 100, 82 |
| RELEASE | 20 to 20000, 2600 |
| F ATTACK | 5 to 15000, 1100 |
| F DECAY | 20 to 15000, 2400 |
| F SUST | 0 to 100, 55 |
| F REL | 20 to 20000, 3200 |
| LFO HZ | 0.03 to 8, 0.28 |
| LFO CUT | 0 to 100, 15 |
| LFO VOWEL | 0 to 100, 18 |
| CHORUS | 0 to 100, 55 |
| SHIMMER | 0 to 100, 32 |
| COLOR | Clean, Triode*, 3-Stage A, Tube Bias, Germanium |
| SPREAD | 0 to 100, 75 |
| BEND | 0 to 24, 2 |
| PRESS | 0 to 100, 45 |
| VOLUME | 0 to 100, 72 |

### CL1 Morph, S5 neural morph instrument

[View full panel](PolyPanels.md#cl1-morph)

**In:** Notes (notes)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SCENE A | Amber*, Cedar, Alloy |
| SCENE B | Amber, Cedar*, Alloy |
| MORPH | 0 to 100, 0 |
| OPEN | 0 to 100, 0 |
| DRIVE | 0 to 100, 0 |
| BODY | 0 to 100, 0 |
| STRING | 0 to 100, 0 |
| LEVEL | 0 to 100, 75 |
| WAVE | 0 to 100, 0 |
| FM DEPTH | 0 to 100, 0 |
| WIDTH | 0 to 100, 50 |
| ROOM SEND | 0 to 100, 0 |
| BLEND MODE | Full*, Spectrum |
| ANALOG | -100 to 100, 0 |
| TABLE | -100 to 100, 0 |
| FM | -100 to 100, 0 |
| A COLOR | -100 to 100, 0 |
| BRIGHT | -100 to 100, 0 |
| B MIX | -100 to 100, 0 |
| B COLOR | -100 to 100, 0 |
| B TUNE | -24 to 24, 0 |
| B CENTS | -100 to 100, 0 |
| B ORBIT | 0 to 100, 0 |
| SYNC | Off*, On |
| PULSE | 0 to 100, 0 |
| PULSE WIDTH | 5 to 95, 50 |
| PWM | 0 to 100, 0 |
| FM RATIO | 1 to 8, 2 |
| FOLD | -100 to 100, 0 |
| METAL | -100 to 100, 0 |
| SUB | 0 to 100, 0 |
| NOISE | 0 to 100, 0 |
| NOISE TONE | 0 to 100, 50 |
| CUTOFF | -100 to 100, 0 |
| RESO | -100 to 100, 0 |
| ENV AMT | -100 to 100, 0 |
| ENV TIME | -100 to 100, 0 |
| KEY TRACK | -100 to 100, 0 |
| ATTACK | -100 to 100, 0 |
| DECAY | -100 to 100, 0 |
| SUSTAIN | -100 to 100, 0 |
| RELEASE | -100 to 100, 0 |
| UNISON | -100 to 100, 0 |
| DETUNE | -100 to 100, 0 |
| DRIFT | -100 to 100, 0 |
| DAMPING | -100 to 100, 0 |
| GRAIN | -100 to 100, 0 |
| LFO RATE | -100 to 100, 0 |
| LFO FILTER | -100 to 100, 0 |
| LFO2 RATE | -100 to 100, 0 |
| LFO2 TUNE | -100 to 100, 0 |
| CHORUS | -100 to 100, 0 |
| ECHO | -100 to 100, 0 |
| PRESS CUT | -100 to 100, 0 |
| H1 to 4 | -18 to 18, 0 |
| H5-6 | -18 to 18, 0 |
| H7-10 | -18 to 18, 0 |
| H11-16 | -18 to 18, 0 |
| H17-32 | -18 to 18, 0 |
| ODD EVEN | -100 to 100, 0 |
| TILT | -100 to 100, 0 |
| A H1 to 32 | -60 to 18, 0 |
| B H1 to 32 | -60 to 18, 0 |
| M1 SOURCE | Sine*, Triangle, Pluck, Swell, Velocity, Pressure, Open, Drive, Body, String |
| M1 TARGET | Cutoff*, Reso, Drive, Drift, Unison, Detune, Body, String, Damping, Grain |
| M1 DEPTH | -100 to 100, 0 |
| M2 SOURCE | Sine, Triangle*, Pluck, Swell, Velocity, Pressure, Open, Drive, Body, String |
| M2 TARGET | Cutoff, Reso, Drive, Drift, Unison, Detune*, Body, String, Damping, Grain |
| M2 DEPTH | -100 to 100, 0 |
| M3 SOURCE | Sine, Triangle, Pluck*, Swell, Velocity, Pressure, Open, Drive, Body, String |
| M3 TARGET | Cutoff, Reso, Drive*, Drift, Unison, Detune, Body, String, Damping, Grain |
| M3 DEPTH | -100 to 100, 0 |
| M4 SOURCE | Sine, Triangle, Pluck, Swell*, Velocity, Pressure, Open, Drive, Body, String |
| M4 TARGET | Cutoff, Reso, Drive, Drift, Unison, Detune, Body*, String, Damping, Grain |
| M4 DEPTH | -100 to 100, 0 |
| BLOOM | 0 to 100, 0 |
| FOCUS | 0 to 100, 22 |
| BANDWIDTH | 0 to 100, 46 |
| EVEN | -100 to 100, 0 |
| SWEEP | -100 to 100, 0 |
| SPEED | 0 to 100, 18 |
| STRIKE | -100 to 100, 0 |
| FALL | 0 to 100, 32 |
| FINE | -100 to 100, 0 |
| TOUCH | -100 to 100, 0 |
| VEL TONE | -100 to 100, 0 |
| CIRCUIT | 0 to 100, 0 |
| HEAT | 0 to 100, 28 |
| BIAS | -100 to 100, 0 |
| FEEDBACK | 0 to 100, 0 |
| RESPONSE | 0 to 100, 0 |
| PAD MIX | 0 to 100, 0 |
| VECTOR X | 0 to 100, 50 |
| VECTOR Y | 0 to 100, 50 |
| VECTOR AMT | 0 to 100, 100 |
| DIVIDER | 0 to 100, 75 |
| SCAN WAVE | 0 to 100, 64 |
| CHOIR | 0 to 100, 68 |
| PHYSICAL | 0 to 100, 65 |
| TERRAIN | 0 to 100, 0 |
| PCM 16 | 0 to 100, 25 |
| PAD TONE | 0 to 100, 72 |
| PAD WIDTH | 0 to 100, 64 |
| DIV WAVE | Saw*, Square, Pulse, Triangle |
| DIV DRIFT | 0 to 100, 28 |
| DIV PEAKS | 0 to 100, 35 |
| DIV PWM | 0 to 100, 18 |
| TABLE ID | Sine, Triangle, Saw, Square, Pulse, Half sine, Abs sine, Sine cube, Hollow odd*, Even glass, Vocal A, Metallic, Sync saw, Reso fold, Noisy |
| SCAN | 0 to 100, 30 |
| WARP TYPE | Off, Bend +, Bend -, Bend both, Mirror, Sync, Window, Quantize, Fold, Formant, PD saw*, PD square, PD pulse, PD reso, PD voice |
| WARP | 0 to 100, 25 |
| WT DETUNE | 0 to 100, 20 |
| WT SPREAD | 0 to 100, 80 |
| LAND PATH | Circle, Ellipse, Lissajous*, Spiral, Line, Drift |
| LAND MORPH | 0 to 100, 35 |
| VOWEL | 0 to 100, 30 |
| REGISTER | 0 to 100, 65 |
| BREATH | 0 to 100, 17 |
| HALO | 0 to 100, 36 |
| VIBRATO | 0 to 100, 27 |
| VOWEL PATH | Still*, Round, Return, Once |
| VOWEL HOLD | 0 to 100, 35 |
| VOWEL GLIDE | 0 to 100, 46 |
| MATERIAL | Wood bar, Metal bar, Tine, Reed, Tube, Plate, Bowl*, String |
| EXCITER | Mallet, Bow* |
| HARDNESS | 0 to 100, 46 |
| WEIGHT | 0 to 100, 45 |
| STRIKE POS | 0 to 100, 34 |
| RING | 0 to 100, 60 |
| DAMP | 0 to 100, 35 |
| SPLIT | 0 to 100, 14 |
| PIPE MIX | 0 to 100, 25 |
| WIND TYPE | Reed*, Lips, Air jet |
| AIR | 0 to 100, 17 |
| MOUTH | 0 to 100, 42 |
| BELL | 0 to 100, 58 |
| BLARE | 0 to 100, 9 |
| WIND SWAY | 0 to 100, 34 |
| WIND POWER | 0 to 100, 50 |
| X SHAPE | Sine*, Triangle, Saw up, Saw down, Square, Pulse 10, Pulse 25, Pulse 75, Ramp expo, Ramp log, Sine fold, Sine abs, Sine half, Sine x2, Sine x3, Cosine, Step 2, Step 3, Step 4, Step 5, Step 8, Stair up, Stair down, Rnd hold, Rnd glide, Chaos, Drift, Bounce, Ping pong, Spike up, Spike down, Gate, Trapezoid, S&H soft, Wobble, Complex |
| X CYCLE | 1/64, 1/32, 1/16, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars, 8 bars* |
| X DEPTH | -100 to 100, 28 |
| Y SHAPE | Sine, Triangle*, Saw up, Saw down, Square, Pulse 10, Pulse 25, Pulse 75, Ramp expo, Ramp log, Sine fold, Sine abs, Sine half, Sine x2, Sine x3, Cosine, Step 2, Step 3, Step 4, Step 5, Step 8, Stair up, Stair down, Rnd hold, Rnd glide, Chaos, Drift, Bounce, Ping pong, Spike up, Spike down, Gate, Trapezoid, S&H soft, Wobble, Complex |
| Y CYCLE | 1/64, 1/32, 1/16, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars*, 8 bars |
| Y DEPTH | -100 to 100, 25 |
| STEP TIME | 1/64, 1/32, 1/16, 1/8, 1/4, 1/2*, 1 bar, 2 bars, 4 bars, 8 bars |
| CHANCE | 0 to 100, 72 |
| STEP 1 | -100 to 100, -36 |
| STEP 2 | -100 to 100, 18 |
| STEP 3 | -100 to 100, 62 |
| STEP 4 | -100 to 100, 27 |
| STEP 5 | -100 to 100, -52 |
| STEP 6 | -100 to 100, 35 |
| STEP 7 | -100 to 100, -21 |
| STEP 8 | -100 to 100, 6 |
| PAD DELAY | 0 to 100, 0 |
| PAD ATTACK | 0 to 100, 30 |
| PAD HOLD | 0 to 100, 12 |
| PAD DECAY | 0 to 100, 39 |
| PAD SUSTAIN | 0 to 100, 66 |
| SECOND RISE | 0 to 100, 51 |
| LATE LEVEL | 0 to 100, 82 |
| PAD RELEASE | 0 to 100, 44 |
| PAD CURVE | -100 to 100, 20 |
| STEP GLIDE | 0 to 100, 40 |
| STEP TO X | -100 to 100, 18 |
| STEP TO Y | -100 to 100, -22 |
| LFO SCAN | -100 to 100, 32 |
| LFO VOWEL | -100 to 100, 28 |
| SLIDE SCAN | -100 to 100, 26 |
| PATTERN SEED | 0 to 100, 42 |
| PLAY MODE | Poly*, Mono, Legato |
| STACK | 1 to 6, 3 |
| STACK CENTS | 0 to 50, 12 |
| STACK PAN | 0 to 100, 68 |
| DUAL MIX | 0 to 100, 0 |
| OSC 1 TYPE | Analog, Table*, FM pair, Phase mod, Triple, White, Pink, Grains |
| WAVE 1 | 1 to 32, 5 |
| PHASE OFFSET | -100 to 100, 0 |
| OSC 2 TYPE | Analog, Table, FM pair, Phase mod, Triple, White, Pink, Grains* |
| WAVE 2 | 1 to 32, 11 |
| OSC 2 TUNE | -24 to 24, 0 |
| CROSS MOD | 0 to 100, 12 |
| GRAIN RATE | -100 to 100, 28 |
| OSC BALANCE | 0 to 100, 45 |
| DUAL FILTER | Off, Low pass*, Band pass, High pass, Notch, Ladder, Comb, Vowel |
| DUAL CUTOFF | 0 to 100, 73 |
| FINE A | -50 to 50, 0 |
| FINE B | -50 to 50, 0 |
| FINE DIV | -50 to 50, 0 |
| FINE TABLE | -50 to 50, 0 |
| FINE LAND | -50 to 50, 0 |
| FINE CHOIR | -50 to 50, 0 |
| FINE BODY | -50 to 50, 0 |
| FINE PIPE | -50 to 50, 0 |
| FINE OSC 1 to 2 | -50 to 50, 0 |
| FAN CENTS | 0 to 25, 0 |
| SLOW DRIFT | 0 to 100, 0 |
| WARMTH | 0 to 100, 0 |
| ASYMMETRY | -100 to 100, 0 |
| HF SOFTEN | 0 to 100, 0 |
| TRIM DB | -18 to 6, 0 |
| VOICES | 1 to 6, 6 |

### Wave 16, Spectral wavetable synth

[View full panel](PolyPanels.md#wave-16)

**In:** Notes (notes), Pitch (cv), Cutoff (cv), X (cv), Y (cv)<br>
**Out:** Out (audio), Env (cv), LFO (cv)

| Setting | Values |
| --- | --- |
| A TABLE | Analog Arc, Solar Wind*, Glass Bell, Vox Drift, Fold Engine, Pulse Loom, User |
| A FRAME | 0 to 1000, 370 |
| A TUNE | -36 to 36, 0 |
| A FINE | -100 to 100, 0 |
| A LEVEL | 0 to 100, 77 |
| A WARP | Off, Stretch*, Shift, Comb, Disperse |
| A AMOUNT | -100 to 100, 18 |
| B TABLE | Analog Arc, Solar Wind, Glass Bell, Vox Drift*, Fold Engine, Pulse Loom, User |
| B FRAME | 0 to 1000, 610 |
| B TUNE | -36 to 36, 12 |
| B FINE | -100 to 100, -6 |
| B LEVEL | 0 to 100, 36 |
| B WARP | Off*, Stretch, Shift, Comb, Disperse |
| B AMOUNT | -100 to 100, 0 |
| B TO A | Off, TZFM, Phase*, Ring |
| CROSS DEPTH | 0 to 100, 7 |
| SUB | 0 to 100, 15 |
| NOISE | 0 to 100, 0 |
| UNISON | 1 to 4, 3 |
| DETUNE | 0 to 70, 11 |
| SPREAD | 0 to 100, 78 |
| VOICES | 1 to 16, 16 |
| FILTER | Low pass*, Band pass, High pass, Notch, Bypass |
| CUTOFF | 20 to 20000, 4100 |
| RESONANCE | 0 to 100, 22 |
| DRIVE | 0 to 100, 18 |
| FILTER ENV | -100 to 100, 24 |
| VOLUME | 0 to 100, 68 |
| ATTACK | 1 to 8000, 14 |
| DECAY | 1 to 8000, 620 |
| SUSTAIN | 0 to 100, 68 |
| RELEASE | 1 to 12000, 450 |
| MOD ATTACK | 1 to 8000, 90 |
| MOD DECAY | 1 to 8000, 910 |
| MOD SUSTAIN | 0 to 100, 24 |
| MOD RELEASE | 1 to 12000, 640 |
| LFO 1 SHAPE | Sine*, Triangle, Saw, Square |
| LFO 1 HZ | 0.01 to 40, 0.34 |
| LFO 2 SHAPE | Sine, Triangle*, Saw, Square |
| LFO 2 HZ | 0.01 to 40, 1.37 |
| BEND | 0 to 24, 2 |
| VELOCITY | 0 to 100, 76 |
| MACRO 1 to 2 | 0 to 100, 0 |
| MOD 1 FROM | Off, LFO 1*, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 1 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 1 DEPTH | -100 to 100, 21 |
| MOD 2 FROM | Off, LFO 1, LFO 2, Amp env, Mod env*, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 2 TO | A frame, B frame*, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 2 DEPTH | -100 to 100, 27 |
| MOD 3 FROM | Off, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel*, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 3 TO | A frame, B frame, A warp, B warp, Cutoff*, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 3 DEPTH | -100 to 100, 35 |
| MOD 4 FROM | Off, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1*, Macro 2, Random, Timbre |
| MOD 4 TO | A frame, B frame, A warp*, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 4 DEPTH | -100 to 100, 50 |
| MOD 5 FROM | Off, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2*, Random, Timbre |
| MOD 5 TO | A frame, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A*, A level, B level, Pan, Drive, Volume |
| MOD 5 DEPTH | -100 to 100, 40 |
| MOD 6 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 6 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 6 DEPTH | -100 to 100, 0 |
| MOD 7 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 7 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 7 DEPTH | -100 to 100, 0 |
| MOD 8 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 8 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 8 DEPTH | -100 to 100, 0 |
| MOD 9 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 9 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 9 DEPTH | -100 to 100, 0 |
| MOD 10 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 10 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 10 DEPTH | -100 to 100, 0 |
| MOD 11 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 11 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 11 DEPTH | -100 to 100, 0 |
| MOD 12 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 12 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 12 DEPTH | -100 to 100, 0 |
| MOD 13 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 13 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 13 DEPTH | -100 to 100, 0 |
| MOD 14 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 14 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 14 DEPTH | -100 to 100, 0 |
| MOD 15 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 15 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 15 DEPTH | -100 to 100, 0 |
| MOD 16 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 16 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 16 DEPTH | -100 to 100, 0 |
| MOD 17 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 17 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 17 DEPTH | -100 to 100, 0 |
| MOD 18 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 18 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 18 DEPTH | -100 to 100, 0 |
| MOD 19 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 19 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 19 DEPTH | -100 to 100, 0 |
| MOD 20 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 20 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 20 DEPTH | -100 to 100, 0 |
| MOD 21 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 21 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 21 DEPTH | -100 to 100, 0 |
| MOD 22 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 22 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 22 DEPTH | -100 to 100, 0 |
| MOD 23 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 23 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 23 DEPTH | -100 to 100, 0 |
| MOD 24 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 24 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 24 DEPTH | -100 to 100, 0 |
| MOD 25 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 25 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 25 DEPTH | -100 to 100, 0 |
| MOD 26 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 26 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 26 DEPTH | -100 to 100, 0 |
| MOD 27 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 27 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 27 DEPTH | -100 to 100, 0 |
| MOD 28 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 28 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 28 DEPTH | -100 to 100, 0 |
| MOD 29 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 29 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 29 DEPTH | -100 to 100, 0 |
| MOD 30 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 30 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 30 DEPTH | -100 to 100, 0 |
| MOD 31 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 31 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 31 DEPTH | -100 to 100, 0 |
| MOD 32 FROM | Off*, LFO 1, LFO 2, Amp env, Mod env, Velocity, Key track, Wheel, Pressure, Slide, CV X, CV Y, Macro 1, Macro 2, Random, Timbre |
| MOD 32 TO | A frame*, B frame, A warp, B warp, Cutoff, Resonance, Pitch, B to A, A level, B level, Pan, Drive, Volume |
| MOD 32 DEPTH | -100 to 100, 0 |

### Ion P8, Four dual-oscillator cards

[View full panel](PolyPanels.md#ion-p8)

**In:** Notes (notes), Pitch (cv), Cutoff (cv), X (cv), Y (cv)<br>
**Out:** Out (audio), Env (cv), LFO (cv), Motion (cv)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 8 |
| ASSIGN | Poly*, Mono, Legato, Unison, Rotate |
| SPREAD | 0 to 100, 51 |
| GLIDE | 0 to 2000, 0 |
| BEND | 0 to 24, 2 |
| VELOCITY | 0 to 100, 58 |
| VOLUME | 0 to 100, 76 |
| VARIATION | 0 to 100, 39 |
| DRIFT | 0 to 100, 26 |
| DRIVE | 0 to 100, 22 |
| SYNC | Off*, Single, Pairs |
| X-MOD | 0 to 100, 0 |
| NOISE | 0 to 100, 1 |
| COLOR | 0 to 100, 44 |
| RING | 0 to 100, 0 |
| NOISE TO B | 0 to 100, 54 |
| RING TO B | 0 to 100, 42 |
| ROUTING | Parallel*, Series |
| BALANCE | 0 to 100, 32 |
| MACRO 1 to 2 | 0 to 100, 0 |
| CHORUS | 0 to 100, 12 |
| DELAY | 0 to 100, 0 |
| TIME | 1/8D*, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| FEEDBACK | 0 to 100, 36 |
| REVERB | 0 to 100, 12 |
| SIZE | 0 to 100, 51 |
| BASS | -12 to 12, 0 |
| TREBLE | -12 to 12, 0 |
| VCO 1 WAVE | Saw*, Pulse, Triangle, Sine, Saw+Pulse, Tri+Saw, Twin saw, Digital, Fold, Shape, Organ, Phase |
| VCO 1 TUNE | -36 to 36, 0 |
| VCO 1 FINE | -100 to 100, -4 |
| VCO 1 SHAPE | 0 to 100, 48 |
| VCO 1 LEVEL | 0 to 100, 73 |
| VCO 1 TO B | 0 to 100, 24 |
| VCO 2 WAVE | Saw, Pulse*, Triangle, Sine, Saw+Pulse, Tri+Saw, Twin saw, Digital, Fold, Shape, Organ, Phase |
| VCO 2 TUNE | -36 to 36, 0 |
| VCO 2 FINE | -100 to 100, 5 |
| VCO 2 SHAPE | 0 to 100, 37 |
| VCO 2 LEVEL | 0 to 100, 58 |
| VCO 2 TO B | 0 to 100, 42 |
| VCO 3 WAVE | Saw, Pulse, Triangle*, Sine, Saw+Pulse, Tri+Saw, Twin saw, Digital, Fold, Shape, Organ, Phase |
| VCO 3 TUNE | -36 to 36, -12 |
| VCO 3 FINE | -100 to 100, 0 |
| VCO 3 SHAPE | 0 to 100, 48 |
| VCO 3 LEVEL | 0 to 100, 54 |
| VCO 3 TO B | 0 to 100, 33 |
| VCO 4 WAVE | Saw, Pulse, Triangle, Sine, Saw+Pulse*, Tri+Saw, Twin saw, Digital, Fold, Shape, Organ, Phase |
| VCO 4 TUNE | -36 to 36, 12 |
| VCO 4 FINE | -100 to 100, 2 |
| VCO 4 SHAPE | 0 to 100, 60 |
| VCO 4 LEVEL | 0 to 100, 28 |
| VCO 4 TO B | 0 to 100, 76 |
| A MODEL | OTA 24*, Ladder, LP 12, HP 12, BP 12, Morph, Bypass |
| A CUTOFF | 20 to 20000, 1280 |
| A RES | 0 to 100, 23 |
| A DRIVE | 0 to 100, 24 |
| A MORPH | 0 to 100, 40 |
| A ENV | -100 to 100, 38 |
| A KEY | -100 to 100, 38 |
| B MODEL | OTA 24, Ladder, LP 12*, HP 12, BP 12, Morph, Bypass |
| B CUTOFF | 20 to 20000, 3120 |
| B RES | 0 to 100, 14 |
| B DRIVE | 0 to 100, 24 |
| B MORPH | 0 to 100, 40 |
| B ENV | -100 to 100, 20 |
| B KEY | -100 to 100, 38 |
| AMP DELAY | 0 to 5000, 0 |
| AMP ATTACK | 1 to 10000, 7 |
| AMP HOLD | 0 to 5000, 0 |
| AMP DECAY | 1 to 10000, 630 |
| AMP SUSTAIN | 0 to 100, 72 |
| AMP RELEASE | 1 to 15000, 370 |
| AMP CURVE | -100 to 100, 45 |
| AMP LOOP | Off*, On |
| VCF DELAY | 0 to 5000, 0 |
| VCF ATTACK | 1 to 10000, 14 |
| VCF HOLD | 0 to 5000, 0 |
| VCF DECAY | 1 to 10000, 470 |
| VCF SUSTAIN | 0 to 100, 26 |
| VCF RELEASE | 1 to 15000, 540 |
| VCF CURVE | -100 to 100, 45 |
| VCF LOOP | Off*, On |
| AUX 1 DELAY | 0 to 5000, 0 |
| AUX 1 ATTACK | 1 to 10000, 220 |
| AUX 1 HOLD | 0 to 5000, 0 |
| AUX 1 DECAY | 1 to 10000, 470 |
| AUX 1 SUSTAIN | 0 to 100, 26 |
| AUX 1 RELEASE | 1 to 15000, 540 |
| AUX 1 CURVE | -100 to 100, 45 |
| AUX 1 LOOP | Off*, On |
| AUX 2 DELAY | 0 to 5000, 0 |
| AUX 2 ATTACK | 1 to 10000, 820 |
| AUX 2 HOLD | 0 to 5000, 0 |
| AUX 2 DECAY | 1 to 10000, 470 |
| AUX 2 SUSTAIN | 0 to 100, 26 |
| AUX 2 RELEASE | 1 to 15000, 540 |
| AUX 2 CURVE | -100 to 100, 45 |
| AUX 2 LOOP | Off*, On |
| LFO 1 WAVE | Sine*, Triangle, Saw, Square, S & H |
| LFO 1 HZ | 0.01 to 40, 5.22 |
| LFO 1 SYNC | Free*, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LFO 2 WAVE | Sine, Triangle*, Saw, Square, S & H |
| LFO 2 HZ | 0.01 to 40, 0.38 |
| LFO 2 SYNC | Free*, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LFO 3 WAVE | Sine, Triangle, Saw*, Square, S & H |
| LFO 3 HZ | 0.01 to 40, 1.7 |
| LFO 3 SYNC | Free*, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LFO 4 WAVE | Sine, Triangle, Saw, Square*, S & H |
| LFO 4 HZ | 0.01 to 40, 0.85 |
| LFO 4 SYNC | Free*, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LFO 5 WAVE | Sine, Triangle, Saw, Square, S & H* |
| LFO 5 HZ | 0.01 to 40, 3.37 |
| LFO 5 SYNC | Free*, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LANE A LENGTH | 1 to 16, 16 |
| LANE A RATE | Off, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LANE A CHANCE | 0 to 100, 100 |
| LANE B LENGTH | 1 to 16, 16 |
| LANE B RATE | Off, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LANE B CHANCE | 0 to 100, 100 |
| LANE C LENGTH | 1 to 16, 16 |
| LANE C RATE | Off, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LANE C CHANCE | 0 to 100, 100 |
| LANE D LENGTH | 1 to 16, 16 |
| LANE D RATE | Off, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars |
| LANE D CHANCE | 0 to 100, 100 |
| CARD 1 WAVE | Saw, Pulse*, Blend, Triangle |
| CARD 1 TUNE | -36 to 36, 0 |
| CARD 1 FINE | -100 to 100, 10 |
| CARD 1 SHAPE | 0 to 100, 57 |
| CARD 1 LEVEL | 0 to 100, 42 |
| CARD 1 SYNC | Off*, Sync |
| CARD 1 MODE | Bypass, Morph*, Band |
| CARD 1 CUTOFF | 20 to 20000, 4400 |
| CARD 1 RES | 0 to 100, 18 |
| CARD 1 SWEEP | 0 to 100, 0 |
| CARD 1 ENV | -100 to 100, 24 |
| CARD 1 ATTACK | 1 to 10000, 3 |
| CARD 1 DECAY | 1 to 10000, 340 |
| CARD 1 SUSTAIN | 0 to 100, 72 |
| CARD 1 RELEASE | 1 to 15000, 540 |
| CARD 1 VCA | 0 to 100, 37 |
| CARD 2 WAVE | Saw*, Pulse, Blend, Triangle |
| CARD 2 TUNE | -36 to 36, 0 |
| CARD 2 FINE | -100 to 100, -11 |
| CARD 2 SHAPE | 0 to 100, 39 |
| CARD 2 LEVEL | 0 to 100, 34 |
| CARD 2 SYNC | Off*, Sync |
| CARD 2 MODE | Bypass, Morph*, Band |
| CARD 2 CUTOFF | 20 to 20000, 2750 |
| CARD 2 RES | 0 to 100, 18 |
| CARD 2 SWEEP | 0 to 100, 17 |
| CARD 2 ENV | -100 to 100, 24 |
| CARD 2 ATTACK | 1 to 10000, 19 |
| CARD 2 DECAY | 1 to 10000, 580 |
| CARD 2 SUSTAIN | 0 to 100, 72 |
| CARD 2 RELEASE | 1 to 15000, 540 |
| CARD 2 VCA | 0 to 100, 37 |
| CARD 3 WAVE | Saw, Pulse, Blend*, Triangle |
| CARD 3 TUNE | -36 to 36, 0 |
| CARD 3 FINE | -100 to 100, 6 |
| CARD 3 SHAPE | 0 to 100, 66 |
| CARD 3 LEVEL | 0 to 100, 31 |
| CARD 3 SYNC | Off*, Sync |
| CARD 3 MODE | Bypass, Morph*, Band |
| CARD 3 CUTOFF | 20 to 20000, 3200 |
| CARD 3 RES | 0 to 100, 18 |
| CARD 3 SWEEP | 0 to 100, 0 |
| CARD 3 ENV | -100 to 100, 24 |
| CARD 3 ATTACK | 1 to 10000, 6 |
| CARD 3 DECAY | 1 to 10000, 450 |
| CARD 3 SUSTAIN | 0 to 100, 72 |
| CARD 3 RELEASE | 1 to 15000, 540 |
| CARD 3 VCA | 0 to 100, 37 |
| CARD 4 WAVE | Saw, Pulse, Blend, Triangle* |
| CARD 4 TUNE | -36 to 36, 0 |
| CARD 4 FINE | -100 to 100, -8 |
| CARD 4 SHAPE | 0 to 100, 28 |
| CARD 4 LEVEL | 0 to 100, 25 |
| CARD 4 SYNC | Off*, Sync |
| CARD 4 MODE | Bypass, Morph*, Band |
| CARD 4 CUTOFF | 20 to 20000, 6800 |
| CARD 4 RES | 0 to 100, 18 |
| CARD 4 SWEEP | 0 to 100, 41 |
| CARD 4 ENV | -100 to 100, 24 |
| CARD 4 ATTACK | 1 to 10000, 54 |
| CARD 4 DECAY | 1 to 10000, 220 |
| CARD 4 SUSTAIN | 0 to 100, 72 |
| CARD 4 RELEASE | 1 to 15000, 540 |
| CARD 4 VCA | 0 to 100, 37 |

### Sample Keys E1, Plays your own sounds

**In:** Notes (notes), Pitch (cv), Cutoff (cv), Sample in (audio)<br>
**Out:** Out (audio), Env (cv)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 16, 16 |
| PLAY | Poly*, Mono, Legato |
| GLIDE | 0 to 2000, 0 |
| TUNE | -24 to 24, 0 |
| STRETCH | As tape*, Same length, Same voice |
| SPEED | 0 to 400, 100 |
| FORMANT | -12 to 12, 0 |
| START | 0 to 95, 0 |
| REVERSE | Off*, On |
| LOOP | Off, Until key up, Always*, To and fro |
| LOOP FADE | 0 to 100, 12 |
| CHARACTER | Clean*, Studio 16, Clocked 16, Rack 12, Punch 12, Beat 12, Early 8, Pocket 8, Home 8 |
| CLOCK | 0 to 100, 100 |
| FILTER | Low 24*, Low 12, Band, High 12, Off |
| CUTOFF | 30 to 20000, 20000 |
| RESO | 0 to 100, 8 |
| DRIVE | 0 to 100, 0 |
| F ENV | -100 to 100, 0 |
| F KEYS | 0 to 100, 0 |
| F TOUCH | 0 to 100, 0 |
| F ATTACK | 1 to 8000, 2 |
| F DECAY | 2 to 12000, 900 |
| F SUSTAIN | 0 to 100, 30 |
| F RELEASE | 2 to 12000, 400 |
| ATTACK | 1 to 8000, 1 |
| DECAY | 2 to 12000, 1500 |
| SUSTAIN | 0 to 100, 100 |
| RELEASE | 2 to 12000, 180 |
| KEY UP | Ends it*, Plays on |
| BEND IN | -24 to 24, 0 |
| BEND MS | 5 to 4000, 80 |
| LFO HZ | 0.05 to 20, 5.2 |
| VIBRATO | 0 to 100, 0 |
| WAH | 0 to 100, 0 |
| TREMOLO | 0 to 100, 0 |
| TOUCH | 0 to 100, 70 |
| LAYER FADE | 0 to 40, 0 |
| SPREAD | 0 to 100, 15 |
| PRESS | 0 to 100, 30 |
| BEND | 0 to 24, 2 |
| VOLUME | 0 to 100, 70 |

### LETO X Poly, Touch polysynth

[View full panel](PolyPanels.md#leto-x-poly)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 8 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | Ladder, OTA*, Chip |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 18 |
| SPREAD | 0 to 100, 48 |
| DRIFT | 0 to 100, 21 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 72 |
| SAW1 | 0 to 100, 76 |
| PULSE1 | 0 to 100, 30 |
| WIDTH1 | 8 to 92, 42 |
| SUB | 0 to 100, 22 |
| SAW2 | 0 to 100, 62 |
| PULSE2 | 0 to 100, 25 |
| WIDTH2 | 8 to 92, 56 |
| SEMI | -24 to 24, 0 |
| FINE | -100 to 100, 8 |
| TRI | 0 to 100, 19 |
| RING | 0 to 100, 3 |
| NOISE | 0 to 100, 2 |
| CUTOFF | 20 to 18000, 900 |
| RES | 0 to 100, 32 |
| DRIVE | 0 to 100, 38 |
| TRACK | 0 to 100, 54 |
| SWEEP | -100 to 100, 47 |
| FATT | 1 to 7000, 28 |
| FDEC | 2 to 9000, 660 |
| FSUS | 0 to 100, 31 |
| FREL | 3 to 9000, 640 |
| TOUCH | -100 to 100, 61 |
| VELOCITY | 0 to 100, 35 |
| PWM | 0 to 100, 33 |
| ATTACK | 1 to 7000, 24 |
| DECAY | 2 to 9000, 590 |
| SUSTAIN | 0 to 100, 71 |
| RELEASE | 3 to 10000, 580 |
| RATE | 1 to 250, 46 |
| VIB | 0 to 100, 5 |
| MOTION | 0 to 100, 18 |
| ENSEMBLE | Off, Slow, Dual* |
| DEPTH | 0 to 100, 61 |
| WET | 0 to 100, 27 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |

### CERES 01, Hybrid polysynth

[View full panel](PolyPanels.md#ceres-01)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 8 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | DCO, VCO, Layer* |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 18 |
| SPREAD | 0 to 100, 48 |
| DRIFT | 0 to 100, 21 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 72 |
| SAW1 | 0 to 100, 76 |
| PULSE1 | 0 to 100, 30 |
| WIDTH1 | 8 to 92, 42 |
| SUB | 0 to 100, 22 |
| SAW2 | 0 to 100, 62 |
| PULSE2 | 0 to 100, 25 |
| WIDTH2 | 8 to 92, 56 |
| SEMI | -24 to 24, 0 |
| FINE | -100 to 100, 8 |
| TRI | 0 to 100, 19 |
| BLEND | 0 to 100, 43 |
| VCF FM | 0 to 100, 17 |
| CUTOFF | 20 to 18000, 1150 |
| RES | 0 to 100, 32 |
| DRIVE | 0 to 100, 38 |
| TRACK | 0 to 100, 54 |
| SWEEP | -100 to 100, 47 |
| FATT | 1 to 7000, 28 |
| FDEC | 2 to 9000, 660 |
| FSUS | 0 to 100, 31 |
| FREL | 3 to 9000, 640 |
| TOUCH | -100 to 100, 61 |
| VELOCITY | 0 to 100, 35 |
| PWM | 0 to 100, 33 |
| ATTACK | 1 to 7000, 6 |
| DECAY | 2 to 9000, 590 |
| SUSTAIN | 0 to 100, 71 |
| RELEASE | 3 to 10000, 580 |
| RATE | 1 to 250, 46 |
| VIB | 0 to 100, 5 |
| DAC | Smooth, 600, 1200*, 2400 |
| ENSEMBLE | Off, Slow, Dual* |
| DEPTH | 0 to 100, 61 |
| WET | 0 to 100, 27 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |

### Traveler 01, Orchestral polysynth

[View full panel](PolyPanels.md#traveler-01)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 8 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | Bit*, Steps, Analog |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 18 |
| SPREAD | 0 to 100, 48 |
| DRIFT | 0 to 100, 21 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 72 |
| SAW1 | 0 to 100, 48 |
| PULSE1 | 0 to 100, 30 |
| WIDTH1 | 8 to 92, 42 |
| SUB | 0 to 100, 22 |
| SAW2 | 0 to 100, 39 |
| PULSE2 | 0 to 100, 25 |
| WIDTH2 | 8 to 92, 56 |
| SEMI | -24 to 24, 0 |
| FINE | -100 to 100, 8 |
| TRI | 0 to 100, 19 |
| RING | 0 to 100, 3 |
| CHIP | Warm*, Clear |
| CUTOFF | 20 to 18000, 900 |
| RES | 0 to 100, 32 |
| DRIVE | 0 to 100, 38 |
| TRACK | 0 to 100, 54 |
| SWEEP | -100 to 100, 47 |
| FATT | 1 to 7000, 28 |
| FDEC | 2 to 9000, 660 |
| FSUS | 0 to 100, 31 |
| FREL | 3 to 9000, 640 |
| TOUCH | -100 to 100, 61 |
| VELOCITY | 0 to 100, 35 |
| PWM | 0 to 100, 33 |
| ATTACK | 1 to 7000, 24 |
| DECAY | 2 to 9000, 590 |
| SUSTAIN | 0 to 100, 71 |
| RELEASE | 3 to 10000, 580 |
| RATE | 1 to 250, 46 |
| VIB | 0 to 100, 5 |
| MOTION | 0 to 100, 18 |
| ENSEMBLE | Off, Slow, Dual* |
| DEPTH | 0 to 100, 61 |
| WET | 0 to 100, 38 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |
| TIMER | Free, Count* |
| ROUTE | Bit*, LP > X, X > LP, Split |
| LOWER | 20 to 13000, 360 |
| MODE | HP*, BP, Hot BP |
| Q | 0 to 100, 36 |
| SLOPE | 12 dB, 24 dB* |
| VIOLIN | 0 to 100, 34 |
| CELLO | 0 to 100, 23 |
| PIANO | 0 to 100, 20 |
| BRASS | 0 to 100, 12 |
| STRIKE | 50 to 8000, 970 |
| SHADE | 0 to 100, 56 |

### Octavia 12, Dual VCO polysynth

[View full panel](PolyPanels.md#octavia-12)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 16, 16 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | 4-Pole, State*, Ladder |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 18 |
| SPREAD | 0 to 100, 48 |
| DRIFT | 0 to 100, 21 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 72 |
| SAW1 | 0 to 100, 76 |
| PULSE1 | 0 to 100, 30 |
| WIDTH1 | 8 to 92, 42 |
| SUB | 0 to 100, 22 |
| SAW2 | 0 to 100, 62 |
| PULSE2 | 0 to 100, 25 |
| WIDTH2 | 8 to 92, 56 |
| SEMI | -24 to 24, 0 |
| FINE | -100 to 100, 8 |
| TRI | 0 to 100, 19 |
| RING | 0 to 100, 3 |
| NOISE | 0 to 100, 2 |
| CUTOFF | 20 to 18000, 900 |
| RES | 0 to 100, 32 |
| DRIVE | 0 to 100, 38 |
| TRACK | 0 to 100, 54 |
| SWEEP | -100 to 100, 47 |
| FATT | 1 to 7000, 28 |
| FDEC | 2 to 9000, 660 |
| FSUS | 0 to 100, 31 |
| FREL | 3 to 9000, 640 |
| TOUCH | -100 to 100, 61 |
| VELOCITY | 0 to 100, 35 |
| PWM | 0 to 100, 33 |
| ATTACK | 1 to 7000, 24 |
| DECAY | 2 to 9000, 590 |
| SUSTAIN | 0 to 100, 71 |
| RELEASE | 3 to 10000, 580 |
| RATE | 1 to 250, 46 |
| VIB | 0 to 100, 5 |
| MOTION | 0 to 100, 18 |
| ENSEMBLE | Off, Slow, Dual, Trio* |
| DEPTH | 0 to 100, 61 |
| WET | 0 to 100, 27 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |
| SYNC | Free*, Hard |
| VCF FM | 0 to 100, 0 |
| FAST | Off, On* |
| SLEW | 0 to 40, 8 |
| SVF A | LP*, HP, BP, Notch |
| ROUTE | Single, Series*, Split |
| OFFSET | -36 to 36, 7 |
| Q B | 0 to 100, 23 |
| SVF B | LP*, HP, BP, Notch |
| Q STEP | Free, Eight* |
| TAIL | Stock*, Wide |
| CROSS | 0 to 100, 0 |

### Artemis 16, Phase distortion poly

[View full panel](PolyPanels.md#artemis-16)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 16, 16 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | Classic*, Hybrid, Matrix |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 18 |
| SPREAD | 0 to 100, 48 |
| DRIFT | 0 to 100, 21 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 72 |
| WAVE A | Saw*, Square, Pulse, Double, Half, Res saw, Res tri, Res trap |
| WAVE B | Saw, Square*, Pulse, Double, Half, Res saw, Res tri, Res trap |
| DCW | 0 to 100, 39 |
| DCW ENV | -100 to 100, 34 |
| ALT | Off*, Cycle |
| JUMP | 0 to 100, 0 |
| CHIP | Host, 40 kHz* |
| FINE | -100 to 100, 5 |
| STAGES | 0 to 100, 21 |
| CASCADE | 0 to 100, 16 |
| DAC | Clean, 12 bit* |
| ANALOG | 0 to 100, 42 |
| CUTOFF | 20 to 18000, 900 |
| RES | 0 to 100, 32 |
| DRIVE | 0 to 100, 38 |
| TRACK | 0 to 100, 54 |
| SWEEP | -100 to 100, 47 |
| FATT | 1 to 7000, 28 |
| FDEC | 2 to 9000, 660 |
| FSUS | 0 to 100, 31 |
| FREL | 3 to 9000, 640 |
| TOUCH | -100 to 100, 61 |
| VELOCITY | 0 to 100, 35 |
| DCW LFO | 0 to 100, 14 |
| ATTACK | 1 to 7000, 24 |
| DECAY | 2 to 9000, 590 |
| SUSTAIN | 0 to 100, 71 |
| RELEASE | 3 to 10000, 580 |
| RATE | 1 to 250, 46 |
| VIB | 0 to 100, 5 |
| MOTION | 0 to 100, 18 |
| ENSEMBLE | Off, Slow, Dual, Trio* |
| DEPTH | 0 to 100, 61 |
| WET | 0 to 100, 27 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |
| PAIR A | Mix*, Phase, Ring |
| RATIO A | 25 to 1600, 100 |
| GAIN A | 0 to 100, 82 |
| PAIR B | Mix, Phase*, Ring |
| RATIO B | 25 to 1600, 200 |
| GAIN B | 0 to 100, 34 |
| PAIR C | Mix*, Phase, Ring |
| RATIO C | 25 to 1600, 301 |
| GAIN C | 0 to 100, 18 |
| PAIR D | Mix, Phase, Ring* |
| RATIO D | 25 to 1600, 500 |
| GAIN D | 0 to 100, 0 |

### Keys, Acoustic and electric pianos

[View full panel](PolyPanels.md#keys)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 16, 16 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | Grand*, Upright, Tine, Reed, Stage CP, FM DX, Analog |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 12 |
| SPREAD | 0 to 100, 25 |
| DRIFT | 0 to 100, 0 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 74 |
| HARDNESS | 0 to 100, 50 |
| STRIKE | 0 to 100, 40 |
| UNISON | 0 to 100, 38 |
| STIFF | 0 to 100, 46 |
| LIFE | 0 to 100, 55 |
| DAMP | 0 to 100, 46 |
| BODY | 0 to 100, 56 |
| PICKUP | 0 to 100, 48 |
| BARK | 0 to 100, 42 |
| NOISE | 0 to 100, 24 |
| KEY OFF | 0 to 100, 24 |
| DYNAMICS | 0 to 100, 72 |
| CUTOFF | 20 to 18000, 4800 |
| RES | 0 to 100, 15 |
| DRIVE | 0 to 100, 14 |
| TRACK | 0 to 100, 40 |
| SWEEP | -100 to 100, 12 |
| FATT | 1 to 7000, 2 |
| FDEC | 2 to 9000, 430 |
| FSUS | 0 to 100, 0 |
| FREL | 3 to 9000, 290 |
| TOUCH | -100 to 100, 41 |
| VELOCITY | 0 to 100, 62 |
| LFO TONE | 0 to 100, 0 |
| ATTACK | 1 to 7000, 1 |
| DECAY | 2 to 9000, 840 |
| SUSTAIN | 0 to 100, 100 |
| RELEASE | 3 to 10000, 380 |
| RATE | 1 to 250, 48 |
| VIB | 0 to 100, 0 |
| TREM | 0 to 100, 0 |
| ENSEMBLE | Off*, Slow, Dual, Trio |
| DEPTH | 0 to 100, 51 |
| WET | 0 to 100, 24 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |
| FILTER | Off*, Low, Band, High, Notch, Ladder, OTA, Diode |
| BODY R | 1 to 16, 1 |
| BELL R | 1 to 24, 14 |
| BODY FM | 0 to 100, 34 |
| BELL FM | 0 to 100, 52 |
| BELL MIX | 0 to 100, 42 |
| BELL DEC | 0 to 100, 36 |
| FINE | -50 to 50, 3 |
| FEEDBACK | 0 to 100, 16 |
| SAW | 0 to 100, 62 |
| PULSE | 0 to 100, 43 |
| WIDTH | 5 to 95, 22 |

### Mallet, Two modal resonators

[View full panel](PolyPanels.md#mallet)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 16, 16 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| BODY A | Beam, Marimba*, String, Skin, Plate, Tube, Bell, Tine |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 12 |
| SPREAD | 0 to 100, 25 |
| DRIFT | 0 to 100, 0 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 74 |
| STRIKE | 0 to 100, 92 |
| HARDNESS | 0 to 100, 63 |
| GRAIN | 0 to 100, 18 |
| COLOR | 100 to 18000, 4800 |
| BRUSH | 0 to 100, 0 |
| CENTER | 60 to 16000, 1600 |
| FOCUS | 0 to 100, 33 |
| RISE | 1 to 4000, 35 |
| FALL | 2 to 5000, 120 |
| A LIFE | 40 to 15000, 1700 |
| A MAT | -100 to 100, -33 |
| A HIT | 2 to 98, 38 |
| CUTOFF | 20 to 18000, 4800 |
| RES | 0 to 100, 15 |
| DRIVE | 0 to 100, 14 |
| TRACK | 0 to 100, 40 |
| SWEEP | -100 to 100, 12 |
| FATT | 1 to 7000, 2 |
| FDEC | 2 to 9000, 430 |
| FSUS | 0 to 100, 0 |
| FREL | 3 to 9000, 290 |
| TOUCH | -100 to 100, 41 |
| VELOCITY | 0 to 100, 62 |
| HIT LFO | 0 to 100, 0 |
| ATTACK | 1 to 7000, 1 |
| DECAY | 2 to 9000, 840 |
| SUSTAIN | 0 to 100, 100 |
| RELEASE | 3 to 10000, 1150 |
| RATE | 1 to 250, 48 |
| VIB | 0 to 100, 0 |
| TREM | 0 to 100, 0 |
| ENSEMBLE | Off*, Slow, Dual, Trio |
| DEPTH | 0 to 100, 51 |
| WET | 0 to 100, 24 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |
| FILTER | Off*, Low, Band, High, Notch, Ladder, OTA, Diode |
| A WARP | -100 to 100, 0 |
| BODY B | Beam, Marimba, String, Skin, Plate, Tube*, Bell, Tine |
| B TUNE | -24 to 24, 0 |
| B LIFE | 40 to 15000, 850 |
| B MAT | -100 to 100, 15 |
| B HIT | 2 to 98, 31 |
| B WARP | -100 to 100, 0 |
| ROUTE | Parallel*, Series |
| MIX | 0 to 100, 28 |
| OPEN | 0 to 100, 80 |
| BRIGHT | 0 to 100, 68 |

### Helix F8, 8-operator FM poly

[View full panel](PolyPanels.md#helix-f8)

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 16, 16 |
| ASSIGN | Poly*, Quad, Dual, Chord, Solo, Unison |
| ENGINE | Phase*, Chip 6, Linear, Ring, Fold, Vowel, Warp, AM |
| GLIDE | 0 to 2000, 0 |
| STEPS | Smooth*, Gliss |
| DETUNE | 0 to 100, 12 |
| SPREAD | 0 to 100, 44 |
| DRIFT | 0 to 100, 0 |
| CHORD1 | -24 to 24, 4 |
| CHORD2 | -24 to 24, 7 |
| CHORD3 | -24 to 24, 11 |
| VOLUME | 0 to 100, 78 |
| ALGO A | Pairs*, Chain, Twin, Fan, Split, Triad, Stack, Cloud, Bell, Brass, Keys, Reed, Tower, Stars, Comb, Chord, Orbit, Loop, Cross, Knot, Quad, Helix, Wheel, Mirror, Climb, Spoke, Chime, Cascade, Wire, Halo, Ladder, Sum |
| ALGO B | Pairs, Chain, Twin, Fan*, Split, Triad, Stack, Cloud, Bell, Brass, Keys, Reed, Tower, Stars, Comb, Chord, Orbit, Loop, Cross, Knot, Quad, Helix, Wheel, Mirror, Climb, Spoke, Chime, Cascade, Wire, Halo, Ladder, Sum |
| MORPH | 0 to 100, 8 |
| INDEX | 0 to 100, 35 |
| FEEDBACK | 0 to 100, 17 |
| PROFILE | Pure, Chime*, Reed, Wire, Hollow, Cloud, Glass, Brass |
| RATIO A | -3200 to 3200, 100 |
| LEVEL A | 0 to 100, 92 |
| RATIO B | -3200 to 3200, 100 |
| LEVEL B | 0 to 100, 43 |
| RATIO C | -3200 to 3200, 100 |
| LEVEL C | 0 to 100, 36 |
| CUTOFF | 20 to 18000, 8100 |
| RES | 0 to 100, 10 |
| DRIVE | 0 to 100, 14 |
| TRACK | 0 to 100, 35 |
| SWEEP | -100 to 100, 8 |
| FATT | 1 to 7000, 2 |
| FDEC | 2 to 9000, 1080 |
| FSUS | 0 to 100, 9 |
| FREL | 3 to 9000, 440 |
| TOUCH | -100 to 100, 46 |
| VELOCITY | 0 to 100, 65 |
| INDEX ENV | -100 to 100, 45 |
| ATTACK | 1 to 7000, 3 |
| DECAY | 2 to 9000, 1940 |
| SUSTAIN | 0 to 100, 40 |
| RELEASE | 3 to 10000, 510 |
| RATE | 1 to 250, 35 |
| VIB | 0 to 100, 0 |
| MOTION | 0 to 100, 0 |
| ENSEMBLE | Off, Slow*, Dual, Trio |
| DEPTH | 0 to 100, 36 |
| WET | 0 to 100, 13 |
| ARP | Off*, Up, Down, Bounce |
| CLOCK | Quarter, Eighth, 16th*, 32nd |
| RATIO D | -3200 to 3200, 300 |
| LEVEL D | 0 to 100, 31 |
| RATIO E | -3200 to 3200, 200 |
| LEVEL E | 0 to 100, 28 |
| RATIO F | -3200 to 3200, 700 |
| LEVEL F | 0 to 100, 18 |
| RATIO G | -3200 to 3200, 300 |
| LEVEL G | 0 to 100, 17 |
| RATIO H | -3200 to 3200, 500 |
| LEVEL H | 0 to 100, 24 |
| PATCH IN | Off*, A, B, C, D, E, F, G, H |
| PATCH TO | A*, B, C, D, E, F, G, H, Out |

## Mono

### Vela 08, Analog synth

**In:** Notes (notes), Pitch (cv), Cutoff (cv)<br>
**Out:** Out (audio), Env (cv)

| Setting | Values |
| --- | --- |
| LFO HZ | 0.1 to 30, 5 |
| SYNC | Off*, 1/64, 1/32, 1/16, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars, 8 bars |
| LFO | Triangle*, Square, Random, Noise |
| VCO MOD | 0 to 100, 0 |
| RANGE | 16', 8'*, 4', 2' |
| TUNE | -50 to 50, 0 |
| WIDTH | 0 to 100, 0 |
| PWM | LFO, Manual*, Env |
| PULSE | 0 to 100, 0 |
| SAW | 0 to 100, 80 |
| SUB | 0 to 100, 50 |
| SUB TYPE | 1 oct*, 2 oct, 2 oct 25% |
| NOISE | 0 to 100, 0 |
| CUTOFF | 10 to 20000, 220 |
| RESO | 0 to 100, 35 |
| VCF ENV | 0 to 100, 38 |
| VCF MOD | 0 to 100, 0 |
| KEY | 0 to 100, 40 |
| CV AMT | -100 to 100, 50 |
| VCA | Env*, Gate |
| TRIGGER | Gate+Trig*, Gate, LFO |
| ATTACK | 1.5 to 4000, 1.5 |
| DECAY | 2 to 10000, 400 |
| SUSTAIN | 0 to 100, 30 |
| RELEASE | 2 to 10000, 150 |
| GLIDE MS | 0 to 5000, 60 |
| GLIDE | Off*, Auto, On |
| VOLUME | 0 to 100, 80 |
| VELO | 0 to 100, 0 |
| AGE | 0 to 100, 25 |
| BEND VCO | 0 to 12, 2 |
| BEND VCF | 0 to 100, 0 |
| MOD LFO | 0 to 100, 30 |
| PRESS | 0 to 100, 25 |
| VOICES | 1 to 8, 1 |

## Drums

### Drum Station, 128 drum pads

[View full panel](DrumStation.md)

**In:** Notes (notes)<br>
**Out:** Out (audio), A (audio), B (audio), C (audio), D (audio). [Pad outputs 1–128](KitRack.md#add-a-rack-processor-to-one-pad) are managed by each pad’s rack chain.

| Setting | Values |
| --- | --- |
| LEVEL 1 to 128 | 0 to 125, 100 |
| PAN 1 to 128 | -100 to 100, 0 |
| CHOKE 1 to 128 | Off*, 1, 2, 3, 4 |
| MUTE 1 to 128 | Off*, On |
| SOLO 1 to 128 | Off*, On |
| ATTACK 1 to 128 | -100 to 100, 0 |
| SUSTAIN 1 to 128 | -100 to 100, 0 |
| INSERT 1 to 128 · slot 1 | Off*, Drive, Fold, Crush, Low pass, High pass, Band pass, Punch, Squash, Ring |
| AMOUNT 1 to 128 · slot 1 | 0 to 100, 50 |
| INSERT 1 to 128 · slot 2 | Off*, Drive, Fold, Crush, Low pass, High pass, Band pass, Punch, Squash, Ring |
| AMOUNT 1 to 128 · slot 2 | 0 to 100, 50 |
| INSERT 1 to 128 · slot 3 | Off*, Drive, Fold, Crush, Low pass, High pass, Band pass, Punch, Squash, Ring |
| AMOUNT 1 to 128 · slot 3 | 0 to 100, 50 |
| BUS 1 to 128 | Main*, A, B, C, D |

### Millipede, Drum sequencer

**In:** Clock (cv), Reset (cv)<br>
**Out:** Notes (notes), 1 (cv), 2 (cv), 3 (cv), 4 (cv), 5 (cv), 6 (cv), 7 (cv), 8 (cv), Accent (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| RUN | With song*, Always |
| PATTERN | A*, B, C, D |
| CHAIN | Off*, Pair, A to D |
| STEPS | 1 to 16, 16 |
| SWING | 0 to 100, 0 |
| LENGTH | 1 to 100, 50 |
| ACCENT | 0 to 100, 60 |
| CHANCE | 0 to 100, 100 |
| KEYS | Drum map*, 36 to 43 |

## Drum synths

[Find a sound by pad](../Instruments/Drums/README.md#studio-94) · [Kit Rack](KitRack.md) · [Step keys](DrumKeys.md)

### LPG Kick X1, Kick

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Gate 01*, Bong 02, Fold 03, Pulse Ring |
| TUNE | 24 to 128, 62 |
| DROP | 0 to 280, 115 |
| CURVE | 0 to 100, 72 |
| SIZE | 0 to 100, 58 |
| HARD | 0 to 100, 70 |
| WOOD | 0 to 100, 56 |
| TICK | 0 to 100, 32 |
| RING | 0 to 100, 62 |
| SUB | 0 to 100, 22 |
| SUB DEC | 35 to 3500, 700 |
| DUST | 0 to 100, 16 |
| GRAIN | 0 to 100, 10 |
| LAG | 15 to 2000, 240 |
| STRIKE | 0 to 100, 36 |
| DRIVE | 0 to 100, 34 |
| FOLD | 0 to 100, 28 |
| OPEN | 0 to 100, 46 |
| RESO | 0 to 100, 66 |
| SQUASH | 0 to 100, 24 |
| FEEDBACK | 0 to 100, 16 |
| ATTACK | 0.5 to 50, 1.2 |
| DECAY | 50 to 2500, 720 |
| MEMORY | 10 to 1500, 280 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Skin Snare P1

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Dry 01, Bloom 02*, Snap 03, Future |
| TUNE | 120 to 320, 185 |
| TENSION | 0 to 100, 68 |
| SHELL | 0 to 100, 55 |
| MATERIAL | 0 to 100, 45 |
| HEAD | 0 to 100, 35 |
| STRAINER | 0 to 100, 64 |
| SENSE | 0 to 100, 72 |
| WIRE TN | 0 to 100, 58 |
| STICK | 0 to 100, 56 |
| IMPACT | 0 to 100, 36 |
| BODY | 0 to 100, 66 |
| WIRES | 0 to 100, 60 |
| OVERTONE | 0 to 100, 28 |
| PREAMP | 0 to 100, 36 |
| LOW | 0 to 100, 42 |
| MID | 0 to 100, 52 |
| HIGH | 0 to 100, 58 |
| SATURATE | 0 to 100, 34 |
| COMP | 0 to 100, 24 |
| CUTOFF | 0 to 100, 58 |
| RESO | 0 to 100, 30 |
| ATTACK | 0.5 to 50, 1.5 |
| DECAY | 50 to 2500, 340 |
| NOISE DC | 12 to 1800, 240 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Analog Snare X3, Snare

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Dry 01, Bloom 02*, Snap 03, Dust 04 |
| TUNE | 110 to 320, 188 |
| DROP | 0 to 170, 42 |
| BODY | 0 to 100, 54 |
| SHELL | 0 to 100, 36 |
| TENSION | 0 to 100, 66 |
| DAMP | 0 to 100, 42 |
| IMPACT | 0 to 100, 46 |
| CLICK | 0 to 100, 38 |
| SNAP | 0 to 100, 70 |
| BODY DEC | 20 to 1400, 340 |
| WIRE | 0 to 100, 78 |
| WIRE DEC | 12 to 1200, 230 |
| WIRE TN | 0 to 100, 64 |
| RATTLE | 0 to 100, 42 |
| NOISE | 0 to 100, 62 |
| NOISE DC | 6 to 1000, 190 |
| COLOR | 0 to 100, 58 |
| CHOKE | 0 to 100, 16 |
| TONE | 0 to 100, 68 |
| RESO | 0 to 100, 22 |
| DRIVE | 0 to 100, 48 |
| DIODE | 0 to 100, 28 |
| COMPAND | 0 to 100, 38 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Analog Clap X1

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Modern*, Bloom 02, Dry 01, Studio |
| SIZE | 0 to 100, 56 |
| MOISTURE | 0 to 100, 38 |
| CUPPING | 0 to 100, 58 |
| FORCE | 0 to 100, 72 |
| LAYERS | 1 to 12, 8 |
| SPREAD | 0 to 140, 26 |
| WIDTH | 0 to 100, 78 |
| BODY | 0 to 100, 38 |
| BRIGHT | 0 to 100, 68 |
| NOISE | 0 to 100, 76 |
| SNAP | 0 to 100, 44 |
| AIR | 0 to 100, 34 |
| ATTACK | 0.5 to 50, 1.2 |
| DECAY | 35 to 1800, 160 |
| RELEASE | 10 to 1000, 80 |
| NOISE DC | 12 to 1200, 140 |
| DRIVE | 0 to 100, 40 |
| COMP | 0 to 100, 34 |
| SATURATE | 0 to 100, 52 |
| REVERB | 0 to 100, 16 |
| DELAY | 0 to 100, 8 |
| OUTPUT | 0 to 100, 85 |
| KEY | 0 to 127, 0 |

### Analog Hat X2

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Bloom 02*, Snap 03, Dust 04, Hex 05, Studio 06, Glass 07, Acid 08 |
| OPEN DEC | 80 to 3000, 820 |
| CLOSED D | 15 to 1200, 130 |
| TONE | 0 to 100, 68 |
| PUNCH | 0 to 100, 52 |
| NOISE | 0 to 100, 70 |
| METALLIC | 0 to 100, 66 |
| CHOKE | 0 to 100, 82 |
| DRIVE | 0 to 100, 28 |
| OUTPUT | 0 to 100, 82 |
| PLAY | By key*, Closed, Open |
| KEY | 0 to 127, 0 |

### Chip Drum E1, Chip drums

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | PAL*, NTSC, Bit I, Bit II |
| VOICE | Kick, Snare*, Tom, Hat, Clap, Zap |
| TUNE | -24 to 24, 0 |
| SWEEP | 0 to 100, 64 |
| DECAY | 0 to 100, 48 |
| TONE | 0 to 100, 56 |
| PULSE | 0 to 100, 58 |
| NOISE | 0 to 100, 46 |
| RING | 0 to 100, 28 |
| CRUNCH | 0 to 100, 38 |
| BITS | 0 to 100, 42 |
| RATE | 0 to 100, 34 |
| DRIVE | 0 to 100, 36 |
| WIDTH | 0 to 100, 22 |
| OUTPUT | 0 to 100, 82 |
| PLAY | By key*, Voice |
| KEY | 0 to 127, 0 |

### FM Drum E2, FM drums

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Arc 02*, Arc 01, Arc 07, Arc 04 |
| VOICE | Kick*, Snare, Tom, Hat, Clap, FX |
| TUNE | -24 to 24, 0 |
| SWEEP | 0 to 100, 55 |
| DECAY | 0 to 100, 48 |
| TONE | 0 to 100, 58 |
| FM | 0 to 100, 60 |
| NOISE | 0 to 100, 35 |
| CLICK | 0 to 100, 38 |
| METAL | 0 to 100, 44 |
| BODY | 0 to 100, 58 |
| FEEDBACK | 0 to 100, 24 |
| BITS | 0 to 100, 30 |
| RATE | 0 to 100, 22 |
| DRIVE | 0 to 100, 38 |
| WIDTH | 0 to 100, 18 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Arcade FX E1, Arcade effects

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Laser 01*, Blast 01, Coin 02, Shard 02 |
| TUNE | 24 to 180, 86 |
| SWEEP | 0 to 100, 64 |
| MOTION | 0 to 100, 34 |
| SIZE | 0 to 100, 48 |
| TENSION | 0 to 100, 62 |
| MATERIAL | 0 to 100, 52 |
| HARDNESS | 0 to 100, 66 |
| CLICK | 0 to 100, 36 |
| SNAP | 0 to 100, 30 |
| NOISE | 0 to 100, 46 |
| NOISE DC | 8 to 2000, 240 |
| NOISE TN | 0 to 100, 58 |
| SUB | 0 to 100, 32 |
| SUB DEC | 25 to 3000, 580 |
| OPEN | 0 to 100, 62 |
| RESO | 0 to 100, 42 |
| FEEDBACK | 0 to 100, 18 |
| DRIVE | 0 to 100, 44 |
| FOLD | 0 to 100, 28 |
| LIMITER | 0 to 100, 34 |
| DECAY | 0 to 100, 42 |
| MEMORY | 0 to 100, 16 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Impact E1, Impacts

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ENERGY | 0 to 100, 68 |
| BEAM | 0 to 100, 44 |
| GLOW | 0 to 100, 42 |
| REDSHIFT | 0 to 100, 72 |
| SPIN | 0 to 100, 22 |
| JET | 0 to 100, 72 |
| JET DEC | 1 to 30, 8 |
| JET TONE | 500 to 12000, 5200 |
| JET HARD | 0 to 100, 72 |
| PROMPT | 0 to 100, 58 |
| PROMPT D | 5 to 2000, 180 |
| COLOR | 0 to 100, 62 |
| RESO | 0 to 100, 55 |
| BODY | 0 to 100, 86 |
| START HZ | 80 to 12000, 2400 |
| END HZ | 20 to 400, 42 |
| BODY DEC | 50 to 10000, 1200 |
| CURVE | 0 to 100, 72 |
| FM | 0 to 100, 28 |
| RATIO | 0.25 to 16, 2.01 |
| DRIVE | 0 to 100, 55 |
| FOLD | 0 to 100, 35 |
| CLIP | 0 to 100, 22 |
| CRUSH | 0 to 100, 12 |
| COLLAPSE | 0 to 100, 8 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Animal FX E1, Animal voices

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| FAMILY | Bird Syrinx*, Insect Bioacoustic, Mammal Larynx, Reptile Hiss |
| SPECIES | 1*, 2, 3, 4, 5, 6, 7, 8 |
| SIZE | 0 to 100, 44 |
| PRESSURE | 0 to 100, 68 |
| GESTURE | 0 to 100, 54 |
| BODY | 0 to 100, 62 |
| TEXTURE | 0 to 100, 42 |
| CHAOS | 0 to 100, 24 |
| DECAY | 0 to 100, 42 |
| DRIVE | 0 to 100, 34 |
| SPACE | 0 to 100, 18 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Water P1, Water

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| VOICE | MIDI Map*, Kick, Snare, Hat, Rock, Wave, Hand Slap |
| SIZE | 0.1 to 45, 22 |
| SHAPE | 0 to 100, 45 |
| CAVITATE | 0 to 100, 72 |
| WOBBLE | 0 to 100, 48 |
| DEPTH | 0 to 100, 58 |
| DISTURB | 0 to 100, 58 |
| DECAY | 0 to 100, 54 |
| WAVE HZ | 0.03 to 3, 0.25 |
| WAVE | 0 to 100, 34 |
| WAKE | 0 to 100, 62 |
| WATER IR | 0 to 100, 42 |
| LFO HZ | 0.01 to 12, 0.18 |
| LFO MIX | 0 to 100, 34 |
| ATTACK | 0.5 to 2000, 10 |
| ENV DEC | 5 to 4000, 220 |
| SUSTAIN | 0 to 100, 72 |
| RELEASE | 10 to 6000, 480 |
| DRIVE | 0 to 100, 42 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Stone P1, Struck stone

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| STONE | MIDI Map*, Granite, Slate, Quartz, Obsidian, Morph |
| MORPH | 0 to 100, 0 |
| SIZE | 0 to 100, 52 |
| POSITION | 0 to 100, 36 |
| HARDNESS | 0 to 100, 62 |
| DECAY | 0 to 100, 58 |
| BRIGHT | 0 to 100, 56 |
| SHIMMER | 0 to 100, 32 |
| STRIKE | 0 to 100, 72 |
| BODY | 0 to 100, 86 |
| COUPLING | 0 to 100, 22 |
| GLIDE | 0 to 100, 32 |
| SPACE | 0 to 100, 34 |
| DRIVE | 0 to 100, 24 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Impact E2, Impacts

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Stable Core, Degenerate*, Horizon Flip, Singularity |
| X | 0 to 100, 48 |
| Y | 0 to 100, 44 |
| Z | 0 to 100, 36 |
| PX HZ | 28 to 360, 92 |
| PY | 0 to 100, 46 |
| PZ | 0 to 100, 38 |
| MASS | 0.4 to 5.2, 2.8 |
| HEISENBG | 0.01 to 2, 0.58 |
| HORIZON | 0 to 100, 50 |
| COLLAPSE | 0 to 100, 42 |
| SPIN | 0 to 100, 26 |
| IMPACT | 0 to 100, 72 |
| CLICK | 0 to 100, 48 |
| DECAY | 20 to 1000, 620 |
| NOISE DC | 4 to 1000, 280 |
| SINGULAR | 0 to 100, 38 |
| NOISE | 0 to 100, 32 |
| TONE | 0 to 100, 66 |
| RESO | 0 to 100, 22 |
| DRIVE | 0 to 100, 42 |
| FOLD | 0 to 100, 22 |
| COMP | 0 to 100, 34 |
| OUTPUT | 0 to 100, 82 |
| KEY | 0 to 127, 0 |

### Drum Bank E1, 28 drums

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Physical, Kick*, String, Snare, Clap, Hat, Cymbal, Dry Bass, Dry Snare, Dry Hat, Dry Cymb, LA Bass, LA Snare, LA Hat, LA Cymb, Q Kick, Q Snare, Q Hat, Q Tom, Q Clap, Q Cymb, Det Kick, Det Snare, Det Hat, Det Clap, Det Tom, Det Ride, Bongo |
| OBJECT | Head*, Bar, Plate, Hybrid |
| MATERIAL | Wood, Metal, Skin*, Glass, Plastic, Stone, Ceramic |
| STRIKER | Stick*, Mallet, Finger, Brush, Noise |
| TUNE | 20 to 2600, 60 |
| DROP | 0 to 48, 12 |
| DROP DEC | 5 to 1200, 80 |
| DECAY | 0.05 to 8, 1 |
| BODY | 0 to 100, 72 |
| NOISE | 0 to 100, 18 |
| HARD | 0 to 100, 68 |
| TONE | 0 to 100, 58 |
| DRIVE | 0 to 100, 32 |
| CHAOS | 0 to 100, 0 |
| RESO | 0 to 100, 10 |
| FILT ENV | -100 to 100, 0 |
| KEY | 0 to 127, 0 |

### Membrane P2, Drum skin

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 30 to 1000, 120 |
| HARD | 0 to 100, 50 |
| WEIGHT | 0 to 100, 50 |
| PLACE | 0 to 100, 30 |
| RING MS | 30 to 8000, 600 |
| DAMP | 0 to 100, 45 |
| BEND | 0 to 100, 30 |
| KETTLE | 0 to 100, 0 |
| SHELL | 0 to 100, 20 |
| WIRES | 0 to 100, 0 |
| TIGHT | 0 to 100, 50 |
| SPREAD | 0 to 100, 40 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Cymbal Gong P1, Cymbals, gongs

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| METAL | Cymbal*, Gong, Tam-tam, Plate |
| PITCH HZ | 30 to 2000, 320 |
| HARD | 0 to 100, 70 |
| PLACE | 0 to 100, 70 |
| RING MS | 50 to 40000, 6000 |
| DAMP | 0 to 100, 45 |
| WASH | 0 to 100, 50 |
| GLIDE | -100 to 100, 0 |
| SIZZLE | 0 to 100, 0 |
| SPREAD | 0 to 100, 50 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Shaker P1, Shakers, bells

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| THING | Maraca, Shaker*, Cabasa, Tambour, Sleigh, Guiro, Rain, Chimes |
| BEADS | 2 to 2000, 100 |
| SIZE | 25 to 400, 100 |
| MOVE MS | 2 to 4000, 60 |
| BACK | 0 to 100, 30 |
| SETTLE | 5 to 4000, 120 |
| RING | 0 to 100, 50 |
| HARD | 0 to 100, 50 |
| SPREAD | 0 to 100, 40 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Additive E1, Added tones

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 20 to 4000, 55 |
| TONES OF | String*, Skin, Metal, Glass, Cluster |
| WAVE | Sine*, Triangle, Saw, Square |
| TONES | 1 to 8, 4 |
| REACH | 0 to 100, 40 |
| DECAY MS | 10 to 6000, 350 |
| HIGH | 0 to 100, 40 |
| SWEEP | 0 to 100, 45 |
| FALL MS | 2 to 1000, 30 |
| FOLD | 0 to 100, 25 |
| NOISE | 0 to 100, 10 |
| CLICK | 0 to 100, 30 |
| SPREAD | 0 to 100, 20 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Analog Kick X1, Analog kick

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 28 to 155, 53 |
| DECAY MS | 20 to 3400, 730 |
| BEND | 0 to 100, 58 |
| BEATER | 0 to 100, 32 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Analog Snare X1, Analog snare

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 95 to 430, 184 |
| DECAY MS | 20 to 1400, 260 |
| SNAP | 0 to 100, 59 |
| TONE | 0 to 100, 50 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Analog Hat X1, Metallic hat

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 220 to 820, 385 |
| DECAY MS | 20 to 1900, 105 |
| METAL | 0 to 100, 50 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### FM Kick E1, Tuned FM kick

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ROOT | C, C#, D, D#, E, F, F#, G, G#, A*, A#, B |
| OCTAVE | 0 to 5, 1 |
| CENTS | -100 to 100, 0 |
| DECAY MS | 20 to 5000, 980 |
| RATIO | 0.25 to 12, 2 |
| FM | 0 to 100, 44 |
| FM MS | 4 to 1800, 77 |
| BEND | 0 to 100, 58 |
| BEATER | 0 to 100, 32 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### FM Snare E1, Tuned FM snare

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ROOT | C, C#, D, D#, E, F, F#*, G, G#, A, A#, B |
| OCTAVE | 0 to 5, 3 |
| CENTS | -100 to 100, 0 |
| DECAY MS | 20 to 5000, 370 |
| RATIO | 0.25 to 12, 3.17 |
| FM | 0 to 100, 65 |
| FM MS | 4 to 1800, 145 |
| BEND | 0 to 100, 28 |
| WIRES | 0 to 100, 59 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Skin Drum P1, Acoustic drum

**In:** Notes (notes), Gate (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SHELL | Tom*, Snare, Bass drum |
| PITCH HZ | 36 to 390, 145 |
| DECAY MS | 20 to 3800, 490 |
| STICK | 0 to 100, 60 |
| POSITION | 0 to 100, 35 |
| LEVEL | 0 to 100, 80 |
| KEY | 0 to 127, 0 |

### Kick Trio X1, Three kicks

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Struck*, Bent, Tight |
| PITCH HZ | 25 to 200, 50 |
| SWEEP | 0 to 5, 1.6 |
| FALL MS | 5 to 600, 60 |
| HOLD MS | 0 to 20, 2.5 |
| DECAY MS | 30 to 4000, 700 |
| CLICK | 0 to 100, 35 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Bell Rim X1, Bell, rim, snare

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Bell*, Rim, Snare |
| PITCH | -24 to 24, 0 |
| SPREAD | 50 to 200, 100 |
| DECAY | 10 to 400, 100 |
| COLOR | 0 to 100, 50 |
| SNAP | 0 to 100, 50 |
| DRIVE | 0 to 100, 20 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Fold FM E1, Folded FM drum

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| WAY | Through 0*, Phase |
| PITCH HZ | 25 to 2000, 180 |
| SWEEP | -3 to 5, 0.8 |
| FALL MS | 3 to 1500, 50 |
| DECAY MS | 20 to 5000, 450 |
| RATIO | 0.1 to 16, 1.62 |
| INDEX | 0 to 100, 55 |
| INDEX MS | 3 to 3000, 160 |
| FEEDBACK | 0 to 100, 10 |
| FOLD | 0 to 100, 30 |
| LEAN | 0 to 100, 15 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Sweep Tom X1, Swept tom

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 25 to 1200, 110 |
| SWEEP | -3 to 4, 1.1 |
| FALL MS | 5 to 3000, 240 |
| DECAY MS | 20 to 5000, 450 |
| NOISE | 0 to 100, 25 |
| CLICK | 0 to 100, 40 |
| CUTOFF | 40 to 14000, 1400 |
| RESO | 0 to 100, 25 |
| F SWEEP | -4 to 6, 2 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Disco Tom X2, Disco tom

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| WAVE | Triangle*, Sine, Saw, Square |
| PITCH HZ | 25 to 1200, 220 |
| SWEEP | -3 to 4, 2 |
| FALL MS | 5 to 3000, 500 |
| DECAY MS | 20 to 5000, 700 |
| NOISE | 0 to 100, 0 |
| LFO HZ | 0.1 to 2000, 6 |
| LFO AMT | 0 to 100, 0 |
| RING | 0 to 100, 0 |
| CUTOFF | 40 to 14000, 3500 |
| RESO | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Resonant X1, Howling drum

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 25 to 1200, 72 |
| SWEEP | 0 to 4, 1.5 |
| FALL MS | 5 to 3000, 90 |
| DECAY MS | 20 to 5000, 500 |
| NOISE | 0 to 100, 12 |
| CUTOFF | 40 to 14000, 700 |
| HOWL | 0 to 100, 75 |
| F SWEEP | -4 to 6, 1.5 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Noise Drum X1, Windy tone

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 25 to 1200, 130 |
| SWEEP | -3 to 4, 1 |
| FALL MS | 5 to 3000, 200 |
| DECAY MS | 20 to 5000, 600 |
| WIND | 0 to 100, 45 |
| WIND HZ | 5 to 12000, 900 |
| NOISE | 0 to 100, 30 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Tube Drum X1, Starved tube drum

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 25 to 1200, 58 |
| SWEEP | 0 to 4, 1.4 |
| FALL MS | 5 to 3000, 70 |
| DECAY MS | 20 to 5000, 550 |
| STARVE | 0 to 100, 45 |
| SAG | 0 to 100, 50 |
| BACK MS | 10 to 2000, 220 |
| CHAOS | 0 to 100, 15 |
| NOISE | 0 to 100, 8 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Chip FM E3, Chip FM drums

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Kick*, Snare, Tom, Hat, Bell, Block, Zap, Clang |
| PITCH | -24 to 24, 0 |
| SWEEP | 0 to 200, 100 |
| DECAY | 10 to 400, 100 |
| WAVE | Sine*, Half, Humps, Quarters, Double, Two humps, Square, Drop |
| BRIGHT | 0 to 100, 50 |
| FEEDBACK | 0 to 100, 0 |
| OUTPUT | 9 bit*, 12 bit, Clean |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Chip Metal E1, Chip cymbals

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Hat*, Open hat, Cymbal, Snare |
| PITCH HZ | 40 to 6000, 262 |
| SPREAD | 0.25 to 16, 1.5 |
| DECAY | 10 to 400, 100 |
| NOISE | 0 to 100, 100 |
| WAVE | Sine*, Half, Humps, Quarters, Double, Two humps, Square, Drop |
| LOW CUT | 20 to 12000, 3000 |
| OUTPUT | 9 bit*, 12 bit, Clean |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### String Drum P3, Stiff looped skin

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 30 to 1200, 120 |
| TENSION | 0 to 100, 35 |
| DECAY MS | 30 to 6000, 600 |
| STRETCH | 0 to 100, 55 |
| DAMP | 0 to 100, 40 |
| HARD | 0 to 100, 50 |
| PLACE | 5 to 50, 30 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Metal Fold X2, Six-tone drum

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 20 to 1000, 70 |
| SPREAD | 0 to 100, 35 |
| SHAPE | 0 to 100, 20 |
| SWEEP | 0 to 5, 1.2 |
| FALL MS | 5 to 600, 50 |
| DECAY MS | 20 to 4000, 500 |
| ATTACK | 0 to 100, 30 |
| FOLD | 0 to 100, 30 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Optical Perc E1, Optical polyrhythms

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| RINGS | 3+5+7*, All, Odds, Evens, Octaves, Custom |
| PITCH HZ | 24 to 440, 65 |
| CYCLE HZ | 0.25 to 30, 1 |
| TURNS | 1 to 4, 1 |
| SYNC | Straight*, Half step |
| OPEN | 10 to 95, 34 |
| BLUR | 0 to 100, 45 |
| TILT | 0 to 100, 60 |
| WOW | 0 to 100, 12 |
| DRIVE | 0 to 100, 35 |
| RING 1-4 | Off, 1, 2, 1+2, 3*, 1+3, 2+3, 1+2+3, 4, 1+4, 2+4, 1+2+4, 3+4, 1+3+4, 2+3+4, 1+2+3+4 |
| RING 5-8 | Off, 5, 6, 5+6, 7, 5+7*, 6+7, 5+6+7, 8, 5+8, 6+8, 5+6+8, 7+8, 5+7+8, 6+7+8, 5+6+7+8 |
| RING 9-12 | Off*, 9, 10, 9+10, 11, 9+11, 10+11, 9+10+11, 12, 9+12, 10+12, 9+10+12, 11+12, 9+11+12, 10+11+12, 9+10+11+12 |
| RING 13-16 | Off*, 13, 14, 13+14, 15, 13+15, 14+15, 13+14+15, 16, 13+16, 14+16, 13+14+16, 15+16, 13+15+16, 14+15+16, 13+14+15+16 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Analog Kick X2, Switched bridge kick

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 22 to 175, 50 |
| DECAY MS | 80 to 4000, 1020 |
| SWEEP | 0 to 100, 85 |
| SWITCH MS | 1 to 35, 4 |
| KNOCK | 0 to 100, 32 |
| TONE HZ | 220 to 9800, 3500 |
| LOSS | 0 to 100, 24 |
| ACCENT | 0 to 100, 50 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Analog Snare X2, Two bridges and wire

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 80 to 440, 180 |
| UPPER HZ | 130 to 920, 330 |
| DECAY MS | 25 to 850, 180 |
| UPPER | 0 to 100, 38 |
| SNAP | 0 to 100, 57 |
| WIRE MS | 25 to 1200, 250 |
| COLOR | 0 to 100, 60 |
| ACCENT | 0 to 100, 50 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Analog Clap X2, Handclap, maraca

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Clap*, Maraca |
| BURSTS | 2 to 8, 4 |
| SPACE MS | 3 to 28, 11 |
| BURST MS | 6 to 65, 21 |
| TAIL MS | 45 to 900, 180 |
| ROOM | 0 to 100, 47 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Analog Metal X1, Hats, cymbal, bell

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Closed*, Open, Crash, Bell |
| TUNE | -2 to 2, 0 |
| DECAY MS | 60 to 1900, 450 |
| SPREAD | 0 to 100, 50 |
| BODY | 0 to 100, 40 |
| SHINE | 0 to 100, 55 |
| GRIT | 0 to 100, 30 |
| ACCENT | 0 to 100, 50 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Analog Toms X1, Tom, conga, rim, clave

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Low tom*, Mid tom, High tom, Low conga, Mid conga, High conga, Rim, Clave |
| TUNE | -2 to 2, 0 |
| LIFE % | 10 to 350, 100 |
| BEND | 0 to 100, 50 |
| STICK | 0 to 100, 50 |
| SHELL | 0 to 100, 36 |
| LOSS | 0 to 100, 35 |
| ACCENT | 0 to 100, 50 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Macro Kick E1, Pitched body

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 200, 54 |
| DECAY MS | 20 to 2400, 460 |
| DROP | 0 to 100, 30 |
| SWEEP | 0 to 100, 50 |
| DRIVE | 0 to 100, 50 |
| ACCENT | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Macro Snare E1, Skin + wire

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2000, 190 |
| DECAY MS | 20 to 2400, 210 |
| RATIO | 0 to 100, 30 |
| WIRES | 0 to 100, 50 |
| RATTLE | 0 to 100, 50 |
| ACCENT | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Macro Hat E1, Metal + noise

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2000, 390 |
| DECAY MS | 20 to 2400, 170 |
| METALS | 0 to 100, 30 |
| BRIGHT | 0 to 100, 50 |
| NOISE | 0 to 100, 50 |
| ACCENT | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Modal Bell P1, Struck modes

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2000, 510 |
| DECAY MS | 20 to 2400, 680 |
| PLACE | 0 to 100, 30 |
| BRIGHT | 0 to 100, 50 |
| SHAPE | 0 to 100, 50 |
| ACCENT | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Kick X1, Pitch sweep

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 22 to 190, 52 |
| DECAY MS | 32 to 2400, 670 |
| SWEEP | 0 to 4.2, 2.4 |
| FALL MS | 5 to 420, 86 |
| SHAPE | 0 to 100, 54 |
| ATTACK | 0 to 100, 34 |
| COLOR | 0 to 100, 58 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Snare X1, Twin skin

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 80 to 420, 180 |
| DECAY MS | 32 to 2400, 190 |
| SWEEP | 0 to 4.2, 0.27 |
| FALL MS | 5 to 420, 44 |
| UPPER | 0 to 100, 54 |
| WIRES | 0 to 100, 64 |
| COLOR | 0 to 100, 58 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Tom X1, Tuned shell

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Low*, Mid, High |
| TUNE | -1.5 to 1.5, 0 |
| DECAY MS | 32 to 2400, 480 |
| SWEEP | 0 to 4.2, 0.6 |
| FALL MS | 5 to 420, 136 |
| SHAPE | 0 to 100, 54 |
| ATTACK | 0 to 100, 28 |
| COLOR | 0 to 100, 58 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Clap X1, Burst train

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Clap*, Rim |
| TUNE | -1.5 to 1.5, 0 |
| SPACE MS | 3 to 24, 9 |
| TAIL MS | 48 to 980, 280 |
| BODY | 0 to 100, 56 |
| COLOR | 0 to 100, 57 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Hat X1, Metal clock

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Closed*, Open, Pedal |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| BITS | 4 to 8, 6 |
| STICK | 0 to 100, 64 |
| WASH | 0 to 100, 55 |
| COLOR | 0 to 100, 55 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Ride X1, Metal wash

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Ride*, Crash, Bell |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| BITS | 4 to 8, 6 |
| STICK | 0 to 100, 64 |
| WASH | 0 to 100, 55 |
| COLOR | 0 to 100, 55 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Kick X1, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Snare X1, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Lo Tom X1, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Hi Tom X1, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Hat X1, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Open Hat, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pocket Cymbal X1, RC pulse

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SNAP | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Kick X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Snare X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Rim X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Lo Conga X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Hi Conga X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Hat X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Open Hat, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Cymbal X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Tamb X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Maraca X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Box Metal X1, Tone pairs

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| SHIMMER | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Kick X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Tom X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Temple X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Wood X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Clave X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Tri X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Maraca X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Brush X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Valve Cymbal X1, Rotary contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNE | -1.5 to 1.5, 0 |
| LIFE % | 15 to 230, 100 |
| COLOR | 0 to 100, 50 |
| ACCENT | 0 to 100, 50 |
| CONTACT | 0 to 100, 42 |
| WIPER | Single*, Flam, Roll |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Mod Perc X1, Filter drum

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOUND | Ladder*, Ring |
| PITCH HZ | 30 to 1400, 62 |
| RATIO | 0.2 to 8, 1.47 |
| SWEEP | 0 to 4.6, 2.4 |
| FALL MS | 12 to 800, 140 |
| DECAY MS | 25 to 2600, 720 |
| RESO | 0 to 100, 90 |
| NOISE | 0 to 100, 42 |
| PINK | 0 to 100, 50 |
| TOUCH | 0 to 100, 45 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Partial Drum E2, Eight modes

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Skin*, Drop, Metal |
| PITCH HZ | 24 to 2400, 97 |
| DECAY MS | 40 to 3600, 620 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| SPREAD | 0 to 100, 33 |
| MORPH | 0 to 100, 47 |
| FOLD | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Stack FM E1, Coupled FM

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2400, 138 |
| DECAY MS | 40 to 3600, 470 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| RATIO | 0 to 100, 33 |
| INDEX | 0 to 100, 47 |
| CROSS | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Binary Hat E1, Logic noise

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2400, 740 |
| DECAY MS | 40 to 3600, 135 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| CLOCK | 0 to 100, 33 |
| BITS | 0 to 100, 47 |
| GRAIN | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Morph Drum E1, Wave morph

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2400, 170 |
| DECAY MS | 40 to 3600, 390 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| SHAPE | 0 to 100, 33 |
| DRIFT | 0 to 100, 47 |
| FOLD | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Shell Lab P1, Modal body

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2400, 124 |
| DECAY MS | 40 to 3600, 780 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| SHELL | 0 to 100, 33 |
| PLACE | 0 to 100, 47 |
| LOSS | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Wire Snare P2, Wire contact

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2400, 177 |
| DECAY MS | 40 to 3600, 320 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| TENSION | 0 to 100, 33 |
| WIRES | 0 to 100, 47 |
| SNAP | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Strike Kick X1, Driven body

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 24 to 2400, 48 |
| DECAY MS | 40 to 3600, 855 |
| SWEEP | 0 to 100, 85 |
| FALL MS | 4 to 850, 62 |
| BEATER | 0 to 100, 33 |
| BEND | 0 to 100, 47 |
| RAILS | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Hybrid Drum E1, 13 engines

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ENGINE | Fold*, Stack FM, Morph, Pulse, Impact, Wire, Space, Slap, String, Plate, Binary, Loop, Click |
| ADVANCE | Fixed*, Rotate, Random |
| PITCH HZ | 24 to 2400, 118 |
| DECAY MS | 40 to 3600, 420 |
| SWEEP | 0 to 100, 15 |
| FALL MS | 4 to 850, 62 |
| COLOR | 0 to 100, 33 |
| SHAPE | 0 to 100, 47 |
| EDGE | 0 to 100, 21 |
| ATTACK | 0 to 100, 50 |
| FILTER | Low*, Band, High |
| CUTOFF | 80 to 20000, 11200 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Fons Kick, Ladder kick

[View full panel](Foundry.md)

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 26 to 180, 49 |
| DECAY MS | 90 to 2400, 760 |
| SWEEP | 0 to 100, 64 |
| FALL | 0 to 100, 33 |
| BODY | 0 to 100, 63 |
| BEATER | 0 to 100, 42 |
| LADDER | 0 to 100, 57 |
| LEAN | 0 to 100, 33 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Resin Snare, Coil and wires

[View full panel](Foundry.md)

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 85 to 490, 183 |
| DECAY MS | 55 to 1300, 305 |
| TENSION | 0 to 100, 56 |
| COIL | 0 to 100, 48 |
| WIRES | 0 to 100, 65 |
| SNAP | 0 to 100, 56 |
| COLOR | 0 to 100, 63 |
| DAMP | 0 to 100, 39 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Shale Clap, Diode bursts

[View full panel](Foundry.md)

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 360 to 3000, 1040 |
| DECAY MS | 90 to 1500, 330 |
| FLAM | 0 to 100, 42 |
| SCATTER | 0 to 100, 31 |
| PALM | 0 to 100, 58 |
| AIR | 0 to 100, 42 |
| COLOR | 0 to 100, 65 |
| ROOM | 0 to 100, 45 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Pales Hat, LPG metal

[View full panel](Foundry.md)

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 320 to 3600, 1440 |
| DECAY MS | 30 to 1300, 105 |
| OPEN | 0 to 100, 26 |
| RATIO | 0 to 100, 53 |
| METAL | 0 to 100, 68 |
| DUST | 0 to 100, 41 |
| COLOR | 0 to 100, 61 |
| GATE | 0 to 100, 42 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Driftwood Cymbal, Plate wash

[View full panel](Foundry.md)

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 180 to 1700, 523 |
| DECAY MS | 200 to 3900, 1670 |
| STICK | 0 to 100, 69 |
| PLACE | 0 to 100, 43 |
| SPLIT | 0 to 100, 57 |
| WASH | 0 to 100, 62 |
| COLOR | 0 to 100, 64 |
| TEETH | 0 to 100, 39 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

### Lyrebird Tom, Folded FM

[View full panel](Foundry.md)

**In:** Notes (notes), Gate (cv), Velo (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PITCH HZ | 45 to 420, 122 |
| DECAY MS | 75 to 1900, 555 |
| SWEEP | 0 to 100, 39 |
| RATIO | 0 to 100, 32 |
| INDEX | 0 to 100, 41 |
| FOLD | 0 to 100, 29 |
| WOOD | 0 to 100, 48 |
| GATE | 0 to 100, 54 |
| DRIVE | 0 to 100, 25 |
| LEVEL | 0 to 100, 80 |
| KEYS | Fixed*, Follow |
| KEY | 0 to 127, 0 |

## MIDI effects

### Ibex N01, Arpeggiator

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| STYLE | Up*, Down, Up+Down, Down+Up, Converge, Diverge, As played, Random, Chord |
| RATE | 1/1, 1/2, 1/4., 1/2T, 1/4, 1/8., 1/4T, 1/8, 1/16., 1/8T, 1/16*, 1/16T, 1/32, 1/32T, 1/64, 2/1, 4/1, 8/1 |
| GATE | 1 to 200, 70 |
| OCTAVES | 1 to 4, 2 |
| SWING | 0 to 75, 0 |
| HOLD | Off*, On |
| RESTART | Chord*, Key, Bar |
| CHANCE | 0 to 100, 100 |

### Orion N02, Chords

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| TYPE | Knobs, Octave, Fifth, Power, Major, Minor*, Sus 2, Sus 4, Maj 7, Min 7, Dom 7, Min 9, Maj 9, Dim, Aug |
| SHIFT 1 to 5 | -36 to 36, 0 |
| LEVEL | 1 to 100, 85 |
| STRUM MS | 0 to 250, 0 |
| INVERT | 0 to 4, 0 |

### Sheepdog N03, Scale

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| KEY | C, C#, D, D#, E, F, F#, G, G#, A*, A#, B |
| SCALE | Major, Minor*, Dorian, Phrygian, Lydian, Mixolydian, Locrian, Harm minor, Mel minor, Maj penta, Min penta, Blues, Whole tone, Diminished, Phryg dom, Byzantine, Hirajoshi, In sen |
| OTHERS | Nearest*, Down, Up, Silent |
| TRANSPOSE | -36 to 36, 0 |
| FROM | Knobs*, Song |

### Updraft N04, Transpose

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| SHIFT | -48 to 48, 0 |
| LOWEST | 0 to 127, 0 |
| HIGHEST | 0 to 127, 127 |
| OUTSIDE | Silent*, Octave |

### Bear Paw N05, Velocity

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| DRIVE | -100 to 100, 0 |
| LOWEST | 1 to 127, 1 |
| HIGHEST | 1 to 127, 127 |
| RANDOM | 0 to 100, 0 |
| MODE | Follow*, Fixed |

### Tumble N06, Random pitch

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CHANCE | 0 to 100, 35 |
| CHOICES | 1 to 24, 1 |
| INTERVAL | 1 to 24, 12 |
| SIGN | Up*, Down, Both |

### Wishbone N07, Chance

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CHANCE | 0 to 100, 75 |
| EVERY | 1 to 16, 1 |
| OFFSET | 0 to 15, 0 |
| CHORDS | Together*, Each |

### Hourglass N08, Note length

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| SYNC | Time, 1/1, 1/2, 1/4., 1/2T, 1/4, 1/8., 1/4T, 1/8, 1/16., 1/8T, 1/16*, 1/16T, 1/32, 1/32T, 1/64, 2/1, 4/1, 8/1 |
| LENGTH MS | 5 to 10000, 120 |
| GATE | 1 to 200, 100 |

### Cuckoo N09, Note echo

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| SYNC | Time, 1/1, 1/2, 1/4., 1/2T, 1/4, 1/8.*, 1/4T, 1/8, 1/16., 1/8T, 1/16, 1/16T, 1/32, 1/32T, 1/64, 2/1, 4/1, 8/1 |
| TIME MS | 5 to 4000, 250 |
| REPEATS | 1 to 16, 4 |
| FEEDBACK | 0 to 100, 65 |
| PITCH | -24 to 24, 0 |
| ORIGINAL | Plays*, Silent |

### Hailstorm N10, Ratchet

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| HITS | 1 to 12, 3 |
| SPAN | 1/1, 1/2, 1/4., 1/2T, 1/4, 1/8., 1/4T, 1/8*, 1/16., 1/8T, 1/16, 1/16T, 1/32, 1/32T, 1/64, 2/1, 4/1, 8/1 |
| CHANCE | 0 to 100, 40 |
| RAMP | -100 to 100, -40 |
| GATE | 5 to 100, 60 |

### Halo N11, Euclidean beat

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| PULSES | 0 to 32, 5 |
| STEPS | 1 to 32, 16 |
| ROTATE | 0 to 31, 0 |
| RATE | 1/1, 1/2, 1/4., 1/2T, 1/4, 1/8., 1/4T, 1/8, 1/16., 1/8T, 1/16*, 1/16T, 1/32, 1/32T, 1/64, 2/1, 4/1, 8/1 |
| GATE | 1 to 200, 60 |
| ACCENT | 0 to 100, 40 |
| SWING | 0 to 75, 0 |
| HOLD | Off*, On |

### Flyway N12, Follows the chords

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| PLAYS | Chord note*, Scale note, Bass, Whole chord, Moved along |
| CHANGE | Hold, Move*, Again |
| WAY | Nearest*, Down, Up |
| VOICES | 1 to 7, 4 |
| DEEP BASS | 0 to 1, 0 |
| EARLY | Off, 1/64*, 1/32, 1/16, 1/8 |
| SHIFT | -36 to 36, 0 |

### Zones, Splits and layers

**In:** Notes (notes)<br>
**Out:** A (notes), B (notes), C (notes), D (notes)

| Setting | Values |
| --- | --- |
| A LOW | 0 to 127, 0 |
| A HIGH | 0 to 127, 127 |
| A SOFT | 1 to 127, 1 |
| A LOUD | 1 to 127, 127 |
| A SHIFT | -48 to 48, 0 |
| A ON | Off, On* |
| B LOW | 0 to 127, 0 |
| B HIGH | 0 to 127, 127 |
| B SOFT | 1 to 127, 1 |
| B LOUD | 1 to 127, 127 |
| B SHIFT | -48 to 48, 0 |
| B ON | Off, On* |
| C LOW | 0 to 127, 0 |
| C HIGH | 0 to 127, 127 |
| C SOFT | 1 to 127, 1 |
| C LOUD | 1 to 127, 127 |
| C SHIFT | -48 to 48, 0 |
| C ON | Off, On* |
| D LOW | 0 to 127, 0 |
| D HIGH | 0 to 127, 127 |
| D SOFT | 1 to 127, 1 |
| D LOUD | 1 to 127, 127 |
| D SHIFT | -48 to 48, 0 |
| D ON | Off, On* |
| WHO PLAYS | All*, In turn, Random, First |

### Gravity Seq, Bouncing notes

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| BALLS | 1 to 16, 5 |
| GRAVITY | 0 to 100, 60 |
| BOUNCE | 0 to 100, 80 |
| DRAG | 0 to 100, 15 |
| GRID | Off*, On |

### Markov Seq, Weighted transitions

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| STAY | 0 to 100, 15 |
| UP | 0 to 100, 55 |
| LEAP | 0 to 100, 20 |

### Memory Seq, Lockable mutations

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| LENGTH | 1 to 32, 16 |
| MUTATE | 0 to 100, 20 |
| LOCK | Off*, On |

### Euclid Seq, Polymetric rhythms

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| LENGTH | 1 to 32, 16 |
| HITS | 0 to 32, 5 |
| SECOND | 1 to 32, 7 |
| HITS B | 0 to 32, 3 |

### Orbit Seq, Orbit crossings

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| RATIO A | 1 to 32, 3 |
| RATIO B | 1 to 32, 5 |
| PHASE | 0 to 100, 20 |

### Phase Seq, Phase coincidences

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| RATIO A | 1 to 32, 3 |
| RATIO B | 1 to 32, 5 |
| PHASE | 0 to 100, 20 |

### Cell Seq, Cellular notes

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| RULE | 0 to 255, 90 |
| LENGTH | 1 to 32, 16 |

### Phrase Seq, Harmonic phrases

**In:** Notes (notes), Trigger (cv), Pitch (cv), Chance (cv)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| CLOCK | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SEED | 1 to 65535, 17 |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| LOW KEY | 0 to 115, 48 |
| SPAN | 1 to 72, 24 |
| CHANCE | 0 to 100, 100 |
| GATE | 1 to 200, 70 |
| VELOCITY | 1 to 127, 100 |
| LANE | Melody*, Bass, Chords, Drums |
| LENGTH | 1 to 32, 16 |
| REST | 0 to 100, 20 |
| CHORD | 0 to 100, 35 |

### MIDI Control, Hardware knobs

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| KNOB 1 to 8 | 0 to 16383, 0 |

### Note Glass, Event monitor

[View full panel](EffectPanels.md#midi_scope)

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| DISPLAY | Live*, Hold |
| EVENTS | All*, Notes, Control |

### Touch Map, MPE curves

[View full panel](EffectPanels.md#mpe_bend)

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| PRESS | 0 to 200, 100 |
| P CURVE | -100 to 100, 0 |
| SLIDE | 0 to 200, 100 |
| S CURVE | -100 to 100, 0 |
| BEND | -200 to 200, 100 |
| B CURVE | -100 to 100, 0 |
| TIMBRE | 0 to 200, 100 |
| T CURVE | -100 to 100, 0 |

### CC Line, Inline MIDI controllers

[View full panel](DeviceCoverage.md#midi-and-performance)

**In:** Notes (notes)<br>
**Out:** All (notes), Melody (notes), Bass (notes), Chords (notes), Drums (notes)

| Setting | Values |
| --- | --- |
| LANE | Melody*, Bass, Chords, Drums |
| CC 1 | -1 to 119, -1 |
| VALUE 1 | 0 to 127, 0 |
| CC 2 | -1 to 119, -1 |
| VALUE 2 | 0 to 127, 0 |
| CC 3 | -1 to 119, -1 |
| VALUE 3 | 0 to 127, 0 |
| CC 4 | -1 to 119, -1 |
| VALUE 4 | 0 to 127, 0 |
| CC 5 | -1 to 119, -1 |
| VALUE 5 | 0 to 127, 0 |
| CC 6 | -1 to 119, -1 |
| VALUE 6 | 0 to 127, 0 |
| CC 7 | -1 to 119, -1 |
| VALUE 7 | 0 to 127, 0 |
| CC 8 | -1 to 119, -1 |
| VALUE 8 | 0 to 127, 0 |

## Dynamics

### Transient D15

[View full panel](EffectPanels.md#transient)

**In:** In (audio), Amount (cv)<br>
**Out:** Out (audio), Hit (cv)

| Setting | Values |
| --- | --- |
| AMOUNT | -100 to 100, 50 |
| CV AMT | -100 to 100, 50 |
| BANDS | Wide*, Three |
| LOW HZ | 40 to 900, 180 |
| HIGH HZ | 1000 to 14000, 3500 |
| LOW | -100 to 100, 50 |
| MID | -100 to 100, 50 |
| HIGH | -100 to 100, 50 |

### Compass D16, Level and width

[View full panel](EffectPanels.md#utility)

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| GAIN DB | -60 to 35, 0 |
| WIDTH | 0 to 400, 100 |
| PAN | -100 to 100, 0 |
| BASS MONO | Off*, On |
| BASS HZ | 50 to 500, 120 |
| SOURCE | Stereo*, Left, Right, Swap |
| NO DC | Off*, On |
| INVERT | Off*, Left, Right, Both |
| CV AMT | -100 to 100, 50 |

### Boa D01, Compressor

[View full panel](EffectPanels.md#compressor)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -18 |
| RATIO | 1 to 100, 4 |
| ATTACK | 0.1 to 500, 10 |
| RELEASE | 5 to 3000, 120 |
| KNEE | 0 to 24, 6 |
| GAIN DB | -24 to 36, 0 |
| MAKEUP | Off, On* |
| DETECT | Peak*, RMS |
| KEY CUT | 20 to 2000, 20 |
| DOES | Presses*, Lifts quiet, Drops quiet, Lifts loud |
| RANGE DB | 0 to 60, 60 |
| HOLD MS | 0 to 500, 0 |
| AUTO | Off*, On |
| LISTENS | Ahead*, Back |
| LINK | 0 to 100, 100 |
| KEY TOP | 200 to 20000, 20000 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Vintage D02, Vintage comp

[View full panel](EffectPanels.md#vintage_comp)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| CELL | Transistor*, Optical, Tube, VCA, Diodes |
| THRESH | -60 to 0, -20 |
| RATIO | 1.5 to 20, 4 |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 40 |
| AUTO | Off*, On |
| ALL IN | Off*, On |
| COLOR | 0 to 100, 30 |
| KEY CUT | 20 to 500, 20 |
| KEY TILT | 0 to 100, 0 |
| LINK | 0 to 100, 100 |
| SIDES | L and R*, M and S |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Dual Comp D03, Two compressors

[View full panel](EffectPanels.md#dual_compressor)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| ROUTE | A into B*, Side by side, Both on A, Deeper on A |
| CELL A | Transistor*, Optical, Tube, VCA, Diodes |
| HEARS A | Peaks*, RMS, Average |
| THRESH A | -60 to 0, -16 |
| RATIO A | 1 to 20, 4 |
| QUICK A | 0 to 100, 30 |
| BACK A | 0 to 100, 20 |
| DB A | -60 to 24, 0 |
| CELL B | Transistor, Optical*, Tube, VCA, Diodes |
| HEARS B | Peaks, RMS, Average* |
| THRESH B | -60 to 0, -24 |
| RATIO B | 1 to 20, 3 |
| QUICK B | 0 to 100, 40 |
| BACK B | 0 to 100, 40 |
| DB B | -60 to 24, 0 |
| DRY | 0 to 100, 0 |
| COLOR | 0 to 100, 30 |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| SIDE TO | Both*, Only A, Only B |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |

### 5-Band D04, 5-band comp

[View full panel](EffectPanels.md#five_band_comp)

**In:** In (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| EDGE 1 | 30 to 300, 90 |
| EDGE 2 | 100 to 1000, 280 |
| EDGE 3 | 400 to 4000, 1200 |
| EDGE 4 | 2000 to 14000, 5000 |
| CELL 1 | Transistor, Optical, Tube, VCA*, Diodes |
| THRESH 1 | -60 to 0, -24 |
| RATIO 1 | 1 to 20, 3 |
| DB 1 | -24 to 24, 0 |
| CELL 2 | Transistor, Optical, Tube, VCA*, Diodes |
| THRESH 2 | -60 to 0, -24 |
| RATIO 2 | 1 to 20, 2.5 |
| DB 2 | -24 to 24, 0 |
| CELL 3 | Transistor, Optical*, Tube, VCA, Diodes |
| THRESH 3 | -60 to 0, -26 |
| RATIO 3 | 1 to 20, 2.5 |
| DB 3 | -24 to 24, 0 |
| CELL 4 | Transistor*, Optical, Tube, VCA, Diodes |
| THRESH 4 | -60 to 0, -28 |
| RATIO 4 | 1 to 20, 3 |
| DB 4 | -24 to 24, 0 |
| CELL 5 | Transistor, Optical, Tube*, VCA, Diodes |
| THRESH 5 | -60 to 0, -32 |
| RATIO 5 | 1 to 20, 2.5 |
| DB 5 | -24 to 24, 0 |
| QUICK | 0 to 100, 60 |
| BACK | 0 to 100, 35 |
| COLOR | 0 to 100, 20 |
| LINK | 0 to 100, 100 |
| HEAR | All*, Band 1, Band 2, Band 3, Band 4, Band 5 |
| AMOUNT | 0 to 100, 100 |
| GAIN DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |

### Spectral D05, Spectral comp

[View full panel](EffectPanels.md#spectral_comp)

**In:** In (audio), Side (audio)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| MODE | Line*, Own balance, Side's sound |
| AMOUNT | 0 to 100, 100 |
| LINE DB | -90 to 0, -36 |
| TILT | -12 to 3, -4.5 |
| RATIO | 1 to 20, 3 |
| LIFT | 0 to 100, 0 |
| ROOM DB | 0 to 24, 2 |
| MOST DB | 1 to 36, 12 |
| SHARP | 0 to 100, 40 |
| ATTACK | 5 to 500, 20 |
| RELEASE | 20 to 4000, 200 |
| LEARN S | 0.5 to 60, 6 |
| FROM HZ | 20 to 5000, 30 |
| TO HZ | 500 to 20000, 18000 |
| GAIN DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Pebble D06, Peak smoother

[View full panel](EffectPanels.md#river_stone)

**In:** In (audio), Side (audio)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| MODE | Resonances*, Side ducks |
| DEPTH | 0 to 100, 60 |
| SPARE DB | 0 to 24, 4 |
| MOST DB | 1 to 36, 12 |
| SHARP | 0 to 100, 50 |
| ATTACK | 5 to 200, 15 |
| RELEASE | 20 to 2000, 120 |
| FROM HZ | 20 to 5000, 150 |
| TO HZ | 500 to 20000, 16000 |
| HEAR | Result*, What goes |
| MIX | 0 to 100, 100 |

### Ducker D07, Drawn ducking

[View full panel](EffectPanels.md#drawn_ducker)

**In:** In (audio), Side (audio), Gate (cv)<br>
**Out:** Out (audio), Curve (cv)

| Setting | Values |
| --- | --- |
| START | Beat*, Side hits, Gate |
| EVERY | 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4*, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| LASTS | In ms, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4*, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 20 to 4000, 350 |
| DEPTH DB | 0 to 60, 24 |
| ON | All*, Below HZ, Above HZ |
| HZ | 40 to 8000, 180 |
| SIDES | Both*, Middle, Edges |
| SOFT MS | 0.1 to 50, 2 |
| SENSE DB | -60 to 0, -24 |
| AHEAD | Off*, 2 ms, 5 ms, 10 ms |
| MIX | 0 to 100, 100 |

### X_01 Procyon, Many-curve VCA

[View full panel](EffectPanels.md#procyon)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| CURVE | 1:1, 2:1, 3:1, 4:1, 6:1*, 10 light, 20:1, Flat |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| HARM | Clean, Second*, Third, Both |
| KEY BAND | Off*, On |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 60 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_02 Sirius, Feedback FET

[View full panel](EffectPanels.md#sirius)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| INPUT DB | -20 to 40, 6 |
| BUTTONS | 4*, 8, 12, 20, All in |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_03 Polaris, Bus glue VCA

[View full panel](EffectPanels.md#polaris)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 2:1, 4:1*, 10:1 |
| ATTACK | 0.1 ms, 0.3 ms, 1 ms, 3 ms, 10 ms*, 30 ms |
| RELEASE | 0.1 s, 0.3 s, 0.6 s, 1.2 s, Auto* |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 90 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_04 Regulus, Tilted-key VCA

[View full panel](EffectPanels.md#regulus)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1.5 to 20, 4 |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| LISTENS | Before*, After |
| KEY TILT | Flat, Half*, Full |
| KNEE | Hard, Middle*, Soft |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 60 |
| LINK | 0 to 100, 75 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_05 Scorpius, Optical tube

[View full panel](EffectPanels.md#scorpius)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| REDUCE | 0 to 100, 40 |
| MODE | Compress*, Limit |
| ATTACK | 0 to 100, 20 |
| RELEASE | 0 to 100, 25 |
| KEY TOP | 0 to 100, 0 |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_06 Altair, RMS VCA

[View full panel](EffectPanels.md#altair)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1 to 100, 4 |
| ATTACK | 0 to 100, 49 |
| RELEASE | 0 to 100, 43 |
| KNEE | Hard*, Wide |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_07 Spica, Lookahead clean

[View full panel](EffectPanels.md#spica)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1 to 100, 4 |
| ATTACK | 0 to 100, 50 |
| RELEASE | 0 to 100, 45 |
| KNEE DB | 0 to 36, 6 |
| RANGE DB | 0 to 60, 60 |
| HOLD MS | 0 to 500, 5 |
| LOOK MS | 0 to 20, 3 |
| KEY TOP | 500 to 20000, 20000 |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_08 Algol, Variable tube

[View full panel](EffectPanels.md#algol)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1.5 to 20, 6 |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| TIMES | Free*, 1, 2, 3, 4, 5, 6 |
| TUBE | Remote*, Between, Sharp, Pentode |
| UNEVEN | 0 to 100, 5 |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_09 Capella, Diode bridge

[View full panel](EffectPanels.md#capella)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1.5 to 20, 4 |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| AUTO | Off*, On |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_10 Canopus, Power tube sag

[View full panel](EffectPanels.md#canopus)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1.5 to 20, 4 |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| SAG | 0 to 100, 60 |
| AUTO | Off*, On |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_11 Deneb, Germanium

[View full panel](EffectPanels.md#deneb)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| THRESH | -60 to 0, -20 |
| RATIO | 1.5 to 20, 4 |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_12 Arcturus, Zener limiter

[View full panel](EffectPanels.md#arcturus)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| INPUT DB | -20 to 40, 6 |
| MODE | Compress, Limit* |
| ATTACK | 0 to 100, 40 |
| RELEASE | 0 to 100, 30 |
| COLOR | 0 to 100, 30 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | 20 to 500, 20 |
| LINK | 0 to 100, 100 |
| MAKEUP | Off, On* |
| GAIN DB | -24 to 36, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_13 Perseids, Drum compressor

[View full panel](EffectPanels.md#perseids)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| HARNESS | Kick*, Long kick, Snare, Clap and rim, Toms, Hats, Overheads, Room, Hand drums, Loop, Drum bus, Crush bus |
| MODEL | Its own*, X_01 Procyon, X_02 Sirius, X_03 Polaris, X_04 Regulus, X_05 Scorpius, X_06 Altair, X_07 Spica, X_08 Algol, X_09 Capella, X_10 Canopus, X_11 Deneb, X_12 Arcturus |
| SQUEEZE | 0 to 200, 100 |
| SPEED | -100 to 100, 0 |
| PUNCH | -100 to 100, 0 |
| BODY | -100 to 100, 0 |
| TIGHT | -100 to 100, 0 |
| COLOR | -100 to 100, 0 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | -100 to 100, 0 |
| LEVEL | Follows*, Fixed |
| THRESH | -60 to 0, -20 |
| SIDE IS | The key*, Both keys, Ducks it |
| DUCK DB | 0 to 40, 8 |
| DUCK MS | 20 to 1000, 150 |
| HEAR | Sound*, Key |
| CLIP | 0 to 100, 0 |
| DRY | -100 to 100, 0 |
| LINK | 0 to 100, 100 |
| LOOK MS | 0 to 10, 0 |
| GAIN DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### X_14 Almanac, Instrument comp

[View full panel](EffectPanels.md#almanac)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| HARNESS | Voice*, Voice up front, Speech, Electric bass, Slap bass, Synth bass, Upright bass, Clean guitar, Funk guitar, Driven guitar, Lead guitar, Steel strings, Piano, Pop piano, Electric piano, Organ, Trumpet, Low horns, Saxophone, Horn section, Strings, Pad, Synth lead, Whole mix |
| MODEL | Its own*, X_01 Procyon, X_02 Sirius, X_03 Polaris, X_04 Regulus, X_05 Scorpius, X_06 Altair, X_07 Spica, X_08 Algol, X_09 Capella, X_10 Canopus, X_11 Deneb, X_12 Arcturus |
| SQUEEZE | 0 to 200, 100 |
| SPEED | -100 to 100, 0 |
| PUNCH | -100 to 100, 0 |
| BODY | -100 to 100, 0 |
| TIGHT | -100 to 100, 0 |
| COLOR | -100 to 100, 0 |
| CIRCUIT | Own*, Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| IRON | Own*, Off, Nickel, Steel |
| KEY CUT | -100 to 100, 0 |
| LEVEL | Follows*, Fixed |
| THRESH | -60 to 0, -20 |
| SIDE IS | The key*, Both keys, Ducks it |
| DUCK DB | 0 to 40, 8 |
| DUCK MS | 20 to 1000, 150 |
| HEAR | Sound*, Key |
| CLIP | 0 to 100, 0 |
| DRY | -100 to 100, 0 |
| LINK | 0 to 100, 100 |
| LOOK MS | 0 to 10, 0 |
| GAIN DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Airlock D08, Gate

[View full panel](EffectPanels.md#gate)

**In:** In (audio), Side (audio), Thresh (cv)<br>
**Out:** Out (audio), Open (cv)

| Setting | Values |
| --- | --- |
| THRESH | -80 to 0, -30 |
| RETURN | 0 to 24, 3 |
| ATTACK | 0.1 to 100, 0.5 |
| HOLD | 1 to 1000, 20 |
| RELEASE | 1 to 3000, 80 |
| FLOOR | -80 to 0, -80 |
| FLIP | Off*, On |
| KEY CUT | 20 to 2000, 20 |
| CV AMT | -100 to 100, 50 |

### Firmament D09, Limiter

[View full panel](EffectPanels.md#limiter)

**In:** In (audio)<br>
**Out:** Out (audio), Reduce (cv)

| Setting | Values |
| --- | --- |
| GAIN DB | 0 to 36, 0 |
| CEILING | -24 to 0, -0.3 |
| RELEASE | 1 to 3000, 100 |
| LOOK | 1.5 ms*, 3 ms, 6 ms |
| PEAKS | Frames*, Between |
| AUTO | Off*, On |
| SPLIT | 0 to 100, 0 |

### Finch D10, Microdynamics

[View full panel](EffectPanels.md#microdynamics)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ATTACK | -12 to 12, 3 |
| SUSTAIN | -12 to 12, 0 |
| BASS | 0 to 200, 100 |
| MID | 0 to 200, 100 |
| HIGH | 0 to 200, 100 |
| TIME | 25 to 400, 100 |
| DELTA | Off*, On |
| OUT DB | -24 to 12, 0 |
| MIX | 0 to 100, 100 |

### Timber D11, Clipper

[View full panel](EffectPanels.md#clipper)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| DRIVE DB | 0 to 24, 0 |
| CEILING | -24 to 0, -0.3 |
| SOFT | 0 to 100, 30 |
| KEEP | 0 to 100, 60 |
| FROM HZ | 40 to 2000, 200 |
| DELTA | Off*, On |
| MIX | 0 to 100, 100 |

### Chimera D12, 3-band compressor

[View full panel](EffectPanels.md#multiband)

**In:** In (audio), Amount (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| AMOUNT | 0 to 100, 50 |
| LOW HZ | 40 to 1000, 120 |
| HIGH HZ | 1000 to 12000, 2500 |
| PRESS | 0 to 100, 75 |
| LIFT | 0 to 100, 60 |
| TIME | 10 to 1000, 100 |
| IN DB | -24 to 24, 0 |
| OUT DB | -24 to 24, 0 |
| LOW DOWN | -60 to 0, -26 |
| LOW UP | -80 to 0, -38 |
| LOW DB | -24 to 24, 0 |
| MID DOWN | -60 to 0, -26 |
| MID UP | -80 to 0, -38 |
| MID DB | -24 to 24, 0 |
| HIGH DOWN | -60 to 0, -30 |
| HIGH UP | -80 to 0, -40 |
| HIGH DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |

### Stampede D13, Drum punch

[View full panel](EffectPanels.md#drum_bus)

**In:** In (audio), Boom (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| DRIVE | 0 to 100, 20 |
| TYPE | Soft*, Medium, Hard |
| CRUNCH | 0 to 100, 10 |
| DAMP HZ | 500 to 20000, 20000 |
| TRANSIENT | -100 to 100, 20 |
| BOOM | 0 to 100, 0 |
| BOOM HZ | 30 to 120, 50 |
| BOOM MS | 50 to 3000, 400 |
| SQUEEZE | Off*, On |
| OUT DB | -24 to 12, 0 |
| CV AMT | -100 to 100, 50 |

### Tidemark D14, Loudness meter

[View full panel](EffectPanels.md#loudness)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TARGET | -36 to -6, -14 |
| MEASURE | Since Play*, On and on |

### Hush D18, Noise reduction

[View full panel](EffectPanels.md#denoiser)

**In:** In (audio), Amount (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CUT DB | 0 to 40, 15 |
| SENSE DB | -12 to 12, 0 |
| WHAT | Hiss*, Hum too |
| CALM | 0 to 100, 60 |
| MEMORY S | 0.5 to 10, 3 |
| HOLD | Off*, On |
| HEAR | Cleaned*, Taken away |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Macros, Eight knobs for many

[View full panel](EffectPanels.md#macros)

**In:** In (audio), CV 1 (cv), CV 2 (cv), CV 3 (cv), CV 4 (cv), CV 5 (cv), CV 6 (cv), CV 7 (cv), CV 8 (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MACRO 1 to 8 | 0 to 100, 0 |
| CV 1 to 8 AMT | -100 to 100, 100 |

### D1 Pressure, Curve compressor

[View full panel](EffectPanels.md#d1_pressure)

**In:** In (audio), Key (audio)<br>
**Out:** Out (audio), GR (cv)

| Setting | Values |
| --- | --- |
| INPUT DB | -24 to 36, 0 |
| RATIO | 1:1, 2:1, 3:1, 4:1*, 6:1, 10:1 Slow, 20:1, 100:1 |
| ATTACK MS | 0.05 to 30, 10 |
| RELEASE MS | 50 to 3500, 200 |
| DETECTOR | Forward, Feedback* |
| KEY HP | Off*, On |
| KEY BAND | Off*, On |
| LINK | Off, On* |
| HARMONICS | Clean*, Second, Third |
| COLOR | 0 to 100, 50 |
| AUDIO HP | Off*, On |
| MATCH | Off*, On |
| OUT DB | -36 to 18, 0 |
| MIX | 0 to 100, 100 |

## EQ and filters

### Lumen E19, Low-pass gate

**In:** In (audio), CV (cv), Strike (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Both*, Filter, Amp |
| CELL | Optical*, Diode |
| OPEN | 0 to 100, 70 |
| CV AMT | -100 to 100, 100 |
| STRIKE | 0 to 100, 70 |
| DECAY MS | 20 to 5000, 400 |
| RESO | 0 to 100, 10 |
| VELO | 0 to 100, 50 |

### Icicle F55, Experimental filter

**In:** In (audio), CV (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Lattice*, Orbit, Growl |
| CUTOFF HZ | 20 to 16000, 900 |
| RESO | 0 to 100, 50 |
| DEPTH | 0 to 100, 50 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Resin F56, Coil and bells

**In:** In (audio), CV (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Coil*, Bells |
| CUTOFF HZ | 20 to 16000, 900 |
| RESO | 0 to 100, 60 |
| DIODES | 0 to 100, 30 |
| TAP | Capacitor*, Coil, Resistor |
| SPREAD | 0 to 100, 50 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Mangrove F57, Variable-Q filter

**In:** In (audio), CV (cv)<br>
**Out:** Low (audio), Band (audio), High (audio), Notch (audio)

| Setting | Values |
| --- | --- |
| CUTOFF HZ | 20 to 16000, 900 |
| RESO | 0 to 100, 40 |
| HOLD GAIN | 0 to 100, 50 |
| DRIVE | 0 to 100, 20 |
| CV AMT | -100 to 100, 50 |

### Toad F58, Resonant gate

**In:** In (audio), CV (cv), Strike (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| BASE HZ | 20 to 2000, 60 |
| OPEN | 0 to 100, 0 |
| RESO | 0 to 100, 55 |
| STRIKE | 0 to 100, 80 |
| CV AMT | -100 to 100, 50 |

### Walrus F59, Studio filter

**In:** In (audio), CV (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | One*, Pair in a row, Pair side by side |
| MODE | Low*, Band, High, Notch |
| CUTOFF HZ | 20 to 16000, 900 |
| APART | 0 to 60, 24 |
| RESO | 0 to 100, 40 |
| DRIVE | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Shale F60, Early filters

**In:** In (audio), CV (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Early ladder*, Diode and band |
| CUTOFF HZ | 20 to 16000, 900 |
| RESO | 0 to 100, 45 |
| MODE | Low*, Band, High |
| BAND HZ | 100 to 8000, 1450 |
| BAND Q | 1 to 12, 3 |
| BAND MIX | 0 to 100, 45 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Lamprey F61, Diode ladder

**In:** In (audio), CV (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CUTOFF HZ | 20 to 16000, 900 |
| RESO | 0 to 100, 60 |
| DRIVE | 0 to 100, 30 |
| LEAN | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Peaks E08, 8-band EQ

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TYPE 1 | Off, Low cut, Low cut 48, Low shelf*, Bell, Notch, High shelf, High cut, High cut 48 |
| FREQ 1 | 20 to 20000, 100 |
| GAIN 1 | -15 to 15, 0 |
| Q 1 | 0.1 to 18, 0.71 |
| TYPE 2 | Off, Low cut, Low cut 48, Low shelf, Bell*, Notch, High shelf, High cut, High cut 48 |
| FREQ 2 | 20 to 20000, 400 |
| GAIN 2 | -15 to 15, 0 |
| Q 2 | 0.1 to 18, 0.71 |
| TYPE 3 | Off, Low cut, Low cut 48, Low shelf, Bell*, Notch, High shelf, High cut, High cut 48 |
| FREQ 3 | 20 to 20000, 1500 |
| GAIN 3 | -15 to 15, 0 |
| Q 3 | 0.1 to 18, 0.71 |
| TYPE 4 | Off, Low cut, Low cut 48, Low shelf, Bell, Notch, High shelf*, High cut, High cut 48 |
| FREQ 4 | 20 to 20000, 6000 |
| GAIN 4 | -15 to 15, 0 |
| Q 4 | 0.1 to 18, 0.71 |
| TYPE 5 | Off*, Low cut, Low cut 48, Low shelf, Bell, Notch, High shelf, High cut, High cut 48 |
| FREQ 5 | 20 to 20000, 40 |
| GAIN 5 | -15 to 15, 0 |
| Q 5 | 0.1 to 18, 0.71 |
| TYPE 6 | Off*, Low cut, Low cut 48, Low shelf, Bell, Notch, High shelf, High cut, High cut 48 |
| FREQ 6 | 20 to 20000, 250 |
| GAIN 6 | -15 to 15, 0 |
| Q 6 | 0.1 to 18, 0.71 |
| TYPE 7 | Off*, Low cut, Low cut 48, Low shelf, Bell, Notch, High shelf, High cut, High cut 48 |
| FREQ 7 | 20 to 20000, 3000 |
| GAIN 7 | -15 to 15, 0 |
| Q 7 | 0.1 to 18, 0.71 |
| TYPE 8 | Off*, Low cut, Low cut 48, Low shelf, Bell, Notch, High shelf, High cut, High cut 48 |
| FREQ 8 | 20 to 20000, 12000 |
| GAIN 8 | -15 to 15, 0 |
| Q 8 | 0.1 to 18, 0.71 |
| OUT DB | -24 to 24, 0 |
| MODEL | Clean*, Oak 73, Oak 81, Flint 55, Brown E, Black E, Fern A, Basalt MP, Clay M5 |
| AMP | Off, On* |
| DRIVE DB | 0 to 24, 0 |

### Rivers E03, 3-band EQ

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LOW | 0 to 200, 100 |
| MID | 0 to 200, 100 |
| HIGH | 0 to 200, 100 |
| CUT LOW | Off*, On |
| CUT MID | Off*, On |
| CUT HIGH | Off*, On |
| LOW HZ | 50 to 1000, 250 |
| HIGH HZ | 1000 to 18000, 2500 |
| MODEL | Clean*, Oak 73, Oak 81, Flint 55, Brown E, Black E, Fern A, Basalt MP, Clay M5 |
| AMP | Off, On* |
| DRIVE DB | 0 to 24, 0 |

### Passive E12, Passive EQ

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LOW HZ | 20, 30, 60*, 100, 200 |
| LOW LIFT | 0 to 100, 0 |
| LOW CUT | 0 to 100, 0 |
| MID HZ | 150 to 7000, 700 |
| MID DB | -12 to 12, 0 |
| HIGH HZ | 3 k, 4 k, 5 k, 8 k, 10 k*, 12 k, 16 k |
| HI LIFT | 0 to 100, 0 |
| WIDTH | 0 to 100, 50 |
| TOP HZ | 5 k, 10 k*, 20 k |
| TOP CUT | 0 to 100, 0 |
| OUT DB | -24 to 24, 0 |

### Moon Tide E14, Moving filter

**In:** In (audio), Side (audio), Cutoff (cv)<br>
**Out:** Out (audio), Env (cv)

| Setting | Values |
| --- | --- |
| MODE | Low*, Band, High, Notch |
| SLOPE | 12 dB, 24 dB* |
| CUTOFF | 20 to 20000, 800 |
| RESO | 0 to 100, 30 |
| DRIVE | 0 to 100, 0 |
| ENV AMT | -100 to 100, 30 |
| ATTACK | 0.1 to 500, 6 |
| RELEASE | 1 to 3000, 200 |
| LFO AMT | -100 to 100, 0 |
| LFO HZ | 0.01 to 30, 0.5 |
| LFO SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SHAPE | Sine*, Triangle, Saw up, Saw down, Square, Random, Drift |
| PHASE | 0 to 360, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Causeway E15, Fixed filters

**In:** In (audio), Shift (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LOW | 0 to 100, 70 |
| 125 | 0 to 100, 70 |
| 175 | 0 to 100, 70 |
| 250 | 0 to 100, 70 |
| 350 | 0 to 100, 70 |
| 500 | 0 to 100, 70 |
| 700 | 0 to 100, 70 |
| 1K | 0 to 100, 70 |
| 1.4K | 0 to 100, 70 |
| 2K | 0 to 100, 70 |
| 2.8K | 0 to 100, 70 |
| 4K | 0 to 100, 70 |
| 5.6K | 0 to 100, 70 |
| HIGH | 0 to 100, 70 |
| COILS | 5 to 80, 20 |
| SHIFT | -24 to 24, 0 |
| PATTERN | Off*, Up, Down, Up, down, Outward, Inward, In turns, Stairs, Gears, Rain, Swarm |
| STEP | Off, 1/32, 1/16T, 1/16*, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| STEP HZ | 0.1 to 50, 8 |
| DEPTH | 0 to 100, 100 |
| ATTACK | 0.5 to 1000, 2 |
| DECAY | 5 to 5000, 180 |
| OUT DB | -24 to 24, 3 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Cube E16, Filter cube

**In:** In (audio), Morph (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CUBE | Vowels*, Passes, Stones, Overtones, Combs, Hollows |
| X | 0 to 100, 20 |
| Y | 0 to 100, 30 |
| Z | 0 to 100, 0 |
| FREQ | -48 to 48, 0 |
| RESO | 0 to 100, 50 |
| MOVE | Off*, Circle, Spiral, Corners, Drift |
| AMOUNT | 0 to 100, 50 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| RATE HZ | 0.01 to 20, 0.25 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Bands E17, Tuned bands

**In:** In (audio), Side (audio), Shift (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TUNED | Ear, Even, Overtones, Odd ones, Major*, Minor, Seventh, Pentatonic, Fifths, Bells |
| ROOT | 24 to 72, 36 |
| RING MS | 5 to 10000, 300 |
| TRADE | Off*, Neighbors, Mirror, Upward, Downward, Halves |
| BY | 0 to 100, 100 |
| SPEED MS | 2 to 500, 25 |
| SHIFT | -16 to 16, 0 |
| MOVE | Sine*, Triangle, Saw up, Saw down, Square, Random, Drift |
| DEPTH | 0 to 100, 0 |
| RATE HZ | 0.01 to 20, 0.25 |
| SPREAD | 0 to 100, 40 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Bedrock E18, Bass management

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CUT HZ | 0 to 60, 0 |
| MONO HZ | 0 to 400, 120 |
| HARMONIC | 0 to 100, 0 |
| SUB | 0 to 100, 0 |
| FROM HZ | 40 to 200, 100 |
| ROTATE | Off*, 2, 4, 6 |
| OUT DB | -24 to 12, 0 |

## Drive

### Fold X15, Wave folder

**In:** In (audio), Fold (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Parallel*, Cascade, Triangle, Sine |
| FOLD | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |
| SYMMETRY | -100 to 100, 0 |
| TONE HZ | 200 to 20000, 20000 |
| MIX | 0 to 100, 100 |

### Color X13, Tubes and iron

[View full panel](EffectPanels.md#color)

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Tube warm*, Tube clean, Tube hot, British A, American, Germanium, Hybrid, Clean iron |
| DRIVE DB | 0 to 30, 6 |
| CV AMT | -100 to 100, 50 |
| TONE | -100 to 100, 0 |
| CHAR | 0 to 100, 50 |
| MIX | 0 to 100, 100 |

### Conflux X01, Console

[View full panel](EffectPanels.md#console)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CONSOLE | Precise, Class A*, Op-amp, Tube, Passive |
| DRIVE DB | -12 to 24, 6 |
| SPREAD | 0 to 100, 40 |
| BLEED | 0 to 100, 20 |
| SAG | 0 to 100, 25 |
| IRON | Off, Nickel*, Steel |
| OUT DB | -24 to 12, 0 |
| MIX | 0 to 100, 100 |

### Glowworm X02, Preamp

[View full panel](EffectPanels.md#preamp)

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CIRCUIT | Triode, Pentode, Class A*, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| DRIVE DB | -12 to 48, 6 |
| BIAS | -100 to 100, 0 |
| IRON IN | Off, Nickel*, Steel |
| IRON OUT | Off, Nickel, Steel* |
| HISS DB | -100 to -30, -100 |
| OUT DB | -36 to 12, 0 |
| STAGES | 1 to 3, 1 |
| FEEDBACK | 0 to 100, 0 |
| LOAD | 0 to 100, 50 |
| LOW CUT | Off*, 45, 80, 160, 300 |
| LEVEL | Kept*, Driven |
| PHASE | Normal*, Turned |
| SOURCE | 0 to 100, 0 |
| HEAT C | 0 to 60, 25 |
| HUM DB | -100 to -30, -100 |
| MAINS | 50 Hz*, 60 Hz |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Lodestone X03, Tape machine

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SPEED | 1 7/8, 3 3/4, 7 1/2, 15*, 30 |
| TAPE | Brown*, Black, Chrome |
| DRIVE DB | -12 to 30, 6 |
| BIAS | -100 to 100, 20 |
| BUMP | 0 to 100, 50 |
| WOW | 0 to 100, 12 |
| FLUTTER | 0 to 100, 12 |
| AGE | 0 to 100, 0 |
| HISS DB | -100 to -30, -100 |
| OUT DB | -36 to 12, 0 |
| MIX | 0 to 100, 100 |

### Hearth X04, Saturation

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CURVE | Warm*, Tube, Medium, Hard, Sine fold, Fold, Rectify, Clip |
| DRIVE DB | 0 to 36, 6 |
| BIAS | -100 to 100, 0 |
| COLOR DB | -12 to 12, 0 |
| COLOR HZ | 100 to 8000, 1500 |
| SOFT CLIP | Off, On* |
| OUT DB | -36 to 12, -3 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Kiln X22, Clean saturator

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| DRIVE DB | 0 to 36, 6 |
| BIAS | -100 to 100, 0 |
| PROTECT | 0 to 100, 30 |
| BASS HZ | 40 to 400, 120 |
| EDGE | 0 to 100, 20 |
| FOCUS DB | -12 to 12, 0 |
| FOCUS HZ | 500 to 10000, 3000 |
| PUNCH | -100 to 100, 0 |
| SIDES | Left right*, Mid side, Mid only, Sides only |
| LISTEN | Output*, Change, Clean |
| MATCH | Off*, On |
| QUALITY | 2x, 4x*, 8x |
| OUT DB | -24 to 12, 0 |
| MIX | 0 to 100, 100 |
| CV AMT | -100 to 100, 50 |

### Dragon X05, Drive and fuzz

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TYPE | Overdrive*, Distortion, Fuzz |
| GAIN | 0 to 100, 40 |
| BASS | -15 to 15, 0 |
| MID | -15 to 15, 0 |
| MID HZ | 200 to 4000, 800 |
| TREBLE | -15 to 15, 0 |
| SUB | Off*, On |
| OUT DB | -36 to 12, -6 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Pedals X06, Circuit pedals

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CIRCUIT | Mid drive*, Uneven, Clear blend, Hard, Wall, Germanium |
| GAIN | 0 to 100, 50 |
| TONE | 0 to 100, 50 |
| PICKUP | 0 to 100, 30 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |

### Tube Amp X07, Amplifier

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Clean, Tweed, British*, High gain, Bass, Solid state |
| GAIN | 0 to 100, 40 |
| BASS | 0 to 100, 50 |
| MID | 0 to 100, 50 |
| TREBLE | 0 to 100, 50 |
| PRESENCE | 0 to 100, 40 |
| DEPTH | 0 to 100, 40 |
| MASTER | 0 to 100, 45 |
| SAG | 0 to 100, 40 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |

### Cabinet X08, Speaker cabinet

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CAB | 1x12 open, 2x12 open, 4x12 closed*, 1x15 bass, 8x10 bass, Radio |
| MIC | Dynamic*, Ribbon, Condenser |
| EDGE | 0 to 100, 30 |
| DIST CM | 1 to 100, 8 |
| ROOM | 0 to 100, 10 |
| PUSH | 0 to 100, 20 |
| SPREAD | 0 to 100, 0 |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Buttes X18, Two guitar amps

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Mono, Stereo*, Left/right |
| BLEND | 0 to 100, 50 |
| WIDTH | 0 to 100, 100 |
| SPLIT HZ | 40 to 2000, 40 |
| PHASE B | Normal*, Turned |
| DIST CM | 1 to 100, 5 |
| ROOM | 0 to 100, 8 |
| DIRECT | 0 to 100, 0 |
| IN DB | -24 to 24, 0 |
| OUT DB | -24 to 24, 0 |
| AMP A | Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate*, Granite, Lighthouse, Lava Field, Ice Shelf |
| GAIN A | 0 to 100, 45 |
| BASS A | 0 to 100, 50 |
| MID A | 0 to 100, 50 |
| TREBLE A | 0 to 100, 50 |
| PRES A | 0 to 100, 40 |
| MASTER A | 0 to 100, 50 |
| LEVEL A | -24 to 12, 0 |
| PREAMP A | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TONE A | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| POWER A | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TUBES A | Own*, 6V6, 6L6, EL84, EL34, 6550, KT88 |
| SUPPLY A | Own*, Stiff, Silicon, GZ34, 5U4, 5Y3 |
| SAG A | 0 to 200, 100 |
| BIAS A | -100 to 100, 0 |
| FEEDBK A | 0 to 200, 100 |
| VOLTS A | 50 to 120, 100 |
| CAB A | Own*, 1x12 open, 4x10 open, 2x12 open, 2x12 bell, 4x12 warm, 4x12 bold, 1x15 closed, 8x10 sealed, 1x18 folded, 4x10 horn, No cabinet |
| MIC A | Dynamic*, Ribbon, Condenser |
| EDGE A | 0 to 100, 30 |
| AMP B | Prairie, Wheatfield, Salt Flat, Chalk Cliff*, Slate, Granite, Lighthouse, Lava Field, Ice Shelf |
| GAIN B | 0 to 100, 45 |
| BASS B | 0 to 100, 50 |
| MID B | 0 to 100, 50 |
| TREBLE B | 0 to 100, 50 |
| PRES B | 0 to 100, 40 |
| MASTER B | 0 to 100, 50 |
| LEVEL B | -24 to 12, 0 |
| PREAMP B | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TONE B | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| POWER B | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TUBES B | Own*, 6V6, 6L6, EL84, EL34, 6550, KT88 |
| SUPPLY B | Own*, Stiff, Silicon, GZ34, 5U4, 5Y3 |
| SAG B | 0 to 200, 100 |
| BIAS B | -100 to 100, 0 |
| FEEDBK B | 0 to 200, 100 |
| VOLTS B | 50 to 120, 100 |
| CAB B | Own*, 1x12 open, 4x10 open, 2x12 open, 2x12 bell, 4x12 warm, 4x12 bold, 1x15 closed, 8x10 sealed, 1x18 folded, 4x10 horn, No cabinet |
| MIC B | Dynamic*, Ribbon, Condenser |
| EDGE B | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |

### Whales X19, Two bass amps

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Mono, Stereo*, Left/right |
| BLEND | 0 to 100, 50 |
| WIDTH | 0 to 100, 100 |
| SPLIT HZ | 40 to 2000, 40 |
| PHASE B | Normal*, Turned |
| DIST CM | 1 to 100, 5 |
| ROOM | 0 to 100, 8 |
| DIRECT | 0 to 100, 0 |
| IN DB | -24 to 24, 0 |
| OUT DB | -24 to 24, 0 |
| AMP A | Old Harbor, Deep Trench*, Peat Bog, Sequoia, Long Canyon, Steel Pier, Wheatfield |
| GAIN A | 0 to 100, 45 |
| BASS A | 0 to 100, 50 |
| MID A | 0 to 100, 50 |
| TREBLE A | 0 to 100, 50 |
| PRES A | 0 to 100, 40 |
| MASTER A | 0 to 100, 50 |
| LEVEL A | -24 to 12, 0 |
| PREAMP A | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TONE A | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| POWER A | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TUBES A | Own*, 6V6, 6L6, EL84, EL34, 6550, KT88 |
| SUPPLY A | Own*, Stiff, Silicon, GZ34, 5U4, 5Y3 |
| SAG A | 0 to 200, 100 |
| BIAS A | -100 to 100, 0 |
| FEEDBK A | 0 to 200, 100 |
| VOLTS A | 50 to 120, 100 |
| CAB A | Own*, 1x12 open, 4x10 open, 2x12 open, 2x12 bell, 4x12 warm, 4x12 bold, 1x15 closed, 8x10 sealed, 1x18 folded, 4x10 horn, No cabinet |
| MIC A | Dynamic*, Ribbon, Condenser |
| EDGE A | 0 to 100, 30 |
| AMP B | Old Harbor*, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier, Wheatfield |
| GAIN B | 0 to 100, 45 |
| BASS B | 0 to 100, 50 |
| MID B | 0 to 100, 50 |
| TREBLE B | 0 to 100, 50 |
| PRES B | 0 to 100, 40 |
| MASTER B | 0 to 100, 50 |
| LEVEL B | -24 to 12, 0 |
| PREAMP B | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TONE B | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| POWER B | Own*, Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf, Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier |
| TUBES B | Own*, 6V6, 6L6, EL84, EL34, 6550, KT88 |
| SUPPLY B | Own*, Stiff, Silicon, GZ34, 5U4, 5Y3 |
| SAG B | 0 to 200, 100 |
| BIAS B | -100 to 100, 0 |
| FEEDBK B | 0 to 200, 100 |
| VOLTS B | 50 to 120, 100 |
| CAB B | Own*, 1x12 open, 4x10 open, 2x12 open, 2x12 bell, 4x12 warm, 4x12 bold, 1x15 closed, 8x10 sealed, 1x18 folded, 4x10 horn, No cabinet |
| MIC B | Dynamic*, Ribbon, Condenser |
| EDGE B | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |

### Wildfire X09, 3-band drive

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SHAPE | Warm*, Hard, Lopsided, Fold, 2nd, 3rd, Fuzz |
| LOW DB | 0 to 36, 0 |
| MID DB | 0 to 36, 12 |
| HIGH DB | 0 to 36, 8 |
| LOW HZ | 60 to 1000, 180 |
| HIGH HZ | 1000 to 10000, 3000 |
| FOLLOW | -100 to 100, 0 |
| ATTACK | 0.1 to 100, 5 |
| RELEASE | 5 to 2000, 120 |
| SIDES | Both*, Mid, Side |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Crusher X10, Fewer bits

**In:** In (audio), Rate (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| RATE HZ | 100 to 48000, 11000 |
| BITS | 1 to 16, 8 |
| JITTER | 0 to 100, 0 |
| U-LAW | Off*, On |
| PRE CUT | Off*, On |
| POST CUT | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Bit Logic X11, Bit logic

**In:** In (audio), Side (audio), Amount (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CODE | Straight, By size*, Gray, Back |
| TURN | 0 to 7, 0 |
| ORDER | Normal*, Reversed |
| LOGIC | Off, Xor*, And, Or, Not and, Same |
| WITH | Side, Itself*, Counter, Noise |
| AMOUNT | 0 to 100, 100 |
| RATE HZ | 200 to 48000, 48000 |
| FOLLOW | 0 to 100, 100 |
| TONE HZ | 200 to 20000, 12000 |
| BIT 1 to 8 | Off, On*, Over |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 60 |

### Garnet X20, Wave grinder

**In:** In (audio), Chance (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Hold*, Leave out, Turn, Scramble, Sine, Square, Overtones, Even |
| GROUP | 1 to 32, 4 |
| CHANCE | 0 to 100, 100 |
| TOP HZ | 100 to 12000, 2000 |
| STRENGTH | 0 to 100, 100 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Regolith X12, Noise and grit

**In:** In (audio), Amount (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TYPE | Noise*, Wide noise, Sine |
| FREQ | 200 to 18000, 5000 |
| WIDTH | 0 to 100, 40 |
| AMOUNT | 0 to 100, 35 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Compand C8, Compander

**In:** In (audio), Curve (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CURVE | -100 to 100, 75 |
| LAW | Mu-law*, A-law |
| BITS | 2 to 16, 8 |
| DECODE | Off, On* |
| MIX | 0 to 100, 100 |

### C2 Saturation, Junction drive

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CIRCUIT | Transistor*, Diode |
| DRIVE DB | -12 to 24, 6 |
| CHARACTER | 0 to 100, 100 |
| POS START | -1000 to 1000, 0 |
| POS KNEE | -1000 to 1000, 0 |
| NEG START | -1000 to 1000, 0 |
| NEG KNEE | -1000 to 1000, 0 |
| OUT DB | -24 to 6, -6 |
| MIX | 0 to 100, 100 |

### C3 Dynamics, Dynamic drive

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CIRCUIT | Transistor*, Diode |
| DRIVE DB | -12 to 24, 6 |
| CHARACTER | 0 to 100, 100 |
| POS START | -1000 to 1000, 0 |
| POS KNEE | -1000 to 1000, 0 |
| NEG START | -1000 to 1000, 0 |
| NEG KNEE | -1000 to 1000, 0 |
| OUT DB | -24 to 6, -6 |
| MEMORY | 0 to 100, 50 |
| SAG | 0 to 100, 60 |
| HEAT | 0 to 100, 50 |
| MIX | 0 to 100, 100 |

### C4 Forge, 3-band drive

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CIRCUIT | Tape*, Valve, Diode, Fold |
| DRIVE DB | -12 to 30, 8 |
| LOW DB | -18 to 18, 0 |
| MID DB | -18 to 18, 0 |
| HIGH DB | -18 to 18, 0 |
| LOW HZ | 50 to 700, 180 |
| HIGH HZ | 1000 to 12000, 3800 |
| BIAS | -100 to 100, 0 |
| MEMORY | 0 to 100, 30 |
| PROTECT | 0 to 100, 50 |
| CLEAN BASS | 0 to 100, 25 |
| STEREO | L/R*, M/S |
| SIDE DB | -12 to 12, 0 |
| MATCH | Off*, On |
| OUT DB | -36 to 12, -3 |
| MIX | 0 to 100, 100 |

### Groove Dust, Record wear

[View full panel](EffectPanels.md#lathe)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SPEED | 33 1/3*, 45, 78 |
| WEAR | 0 to 100, 32 |
| DRIVE | 0 to 100, 18 |
| WOW | 0 to 100, 16 |
| DUST | 0 to 100, 0 |
| HISS | 0 to 100, 0 |
| WIDTH | 0 to 100, 85 |
| INNER | 0 to 100, 20 |
| MIX | 0 to 100, 100 |

### Out & Back, Hardware loop

[View full panel](EffectPanels.md#send_return)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Off*, Auto, Manual |
| SEND | 1/2, 3/4*, 5/6, 7/8, 9/10, 11/12, 13/14, 15/16, 17/18, 19/20, 21/22, 23/24, 25/26, 27/28, 29/30, 31/32, 33/34, 35/36, 37/38, 39/40, 41/42, 43/44, 45/46, 47/48, 49/50, 51/52, 53/54, 55/56, 57/58, 59/60, 61/62, 63/64, 65/66, 67/68, 69/70, 71/72, 73/74, 75/76, 77/78, 79/80, 81/82, 83/84, 85/86, 87/88, 89/90, 91/92, 93/94, 95/96, 97/98, 99/100, 101/102, 103/104, 105/106, 107/108, 109/110, 111/112, 113/114, 115/116, 117/118, 119/120, 121/122, 123/124, 125/126, 127/128, 129/130, 131/132, 133/134, 135/136, 137/138, 139/140, 141/142, 143/144, 145/146, 147/148, 149/150, 151/152, 153/154, 155/156, 157/158, 159/160, 161/162, 163/164, 165/166, 167/168, 169/170, 171/172, 173/174, 175/176, 177/178, 179/180, 181/182, 183/184, 185/186, 187/188, 189/190, 191/192, 193/194, 195/196, 197/198, 199/200, 201/202, 203/204, 205/206, 207/208, 209/210, 211/212, 213/214, 215/216, 217/218, 219/220, 221/222, 223/224, 225/226, 227/228, 229/230, 231/232, 233/234, 235/236, 237/238, 239/240, 241/242, 243/244, 245/246, 247/248, 249/250, 251/252, 253/254, 255/256 |
| RETURN | 1/2, 3/4*, 5/6, 7/8, 9/10, 11/12, 13/14, 15/16, 17/18, 19/20, 21/22, 23/24, 25/26, 27/28, 29/30, 31/32, 33/34, 35/36, 37/38, 39/40, 41/42, 43/44, 45/46, 47/48, 49/50, 51/52, 53/54, 55/56, 57/58, 59/60, 61/62, 63/64, 65/66, 67/68, 69/70, 71/72, 73/74, 75/76, 77/78, 79/80, 81/82, 83/84, 85/86, 87/88, 89/90, 91/92, 93/94, 95/96, 97/98, 99/100, 101/102, 103/104, 105/106, 107/108, 109/110, 111/112, 113/114, 115/116, 117/118, 119/120, 121/122, 123/124, 125/126, 127/128, 129/130, 131/132, 133/134, 135/136, 137/138, 139/140, 141/142, 143/144, 145/146, 147/148, 149/150, 151/152, 153/154, 155/156, 157/158, 159/160, 161/162, 163/164, 165/166, 167/168, 169/170, 171/172, 173/174, 175/176, 177/178, 179/180, 181/182, 183/184, 185/186, 187/188, 189/190, 191/192, 193/194, 195/196, 197/198, 199/200, 201/202, 203/204, 205/206, 207/208, 209/210, 211/212, 213/214, 215/216, 217/218, 219/220, 221/222, 223/224, 225/226, 227/228, 229/230, 231/232, 233/234, 235/236, 237/238, 239/240, 241/242, 243/244, 245/246, 247/248, 249/250, 251/252, 253/254, 255/256 |
| SEND DB | -60 to 12, -12 |
| BACK DB | -60 to 12, 0 |
| TRIM SMP | -48000 to 192000, 0 |
| MIX | 0 to 100, 100 |

## Modulation

### Flock M01, Chorus

**In:** In (audio), Depth (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Chorus*, Ensemble, Vibrato, Dimension, Choir |
| RATE HZ | 0.01 to 40, 0.8 |
| DEPTH | 0 to 100, 45 |
| FEEDBACK | 0 to 100, 0 |
| WIDTH | 0 to 200, 100 |
| LOW CUT | 20 to 2000, 20 |
| WARMTH | 0 to 100, 0 |
| VOICES | 1 to 8, 5 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Binary M02, BBD chorus

**In:** In (audio), Clock (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | I*, II, I + II, Ensemble, By hand |
| RATE HZ | 0.01 to 20, 0.8 |
| DEPTH | 0 to 100, 50 |
| DELAY MS | 0.6 to 13, 3.5 |
| DRIVE DB | -12 to 24, 0 |
| NOISE | 0 to 100, 0 |
| WIDTH | 0 to 200, 100 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Grass M08, Modular chorus

**In:** In (audio), Sway (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL A | Big pedal, Small pedal, Poly synth*, Wide rack, Strings, Three rack, Scanner, Tape twin |
| LINE A | Own*, 256 stages, 512 stages, 1024 stages, 4096 stages, Tape, Coils, Clean |
| MOTION A | Own*, Triangle, Sine, Twin, Drift, Touch |
| WIRING A | Own*, Single, Pair, Crossed, Three |
| SPEED A | 0.1 to 10, 1 |
| SYNC A | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| DEPTH A | 0 to 100, 50 |
| TIME A | 0.25 to 4, 1 |
| MODEL B | Big pedal, Small pedal, Poly synth, Wide rack*, Strings, Three rack, Scanner, Tape twin |
| LINE B | Own*, 256 stages, 512 stages, 1024 stages, 4096 stages, Tape, Coils, Clean |
| MOTION B | Own*, Triangle, Sine, Twin, Drift, Touch |
| WIRING B | Own*, Single, Pair, Crossed, Three |
| SPEED B | 0.1 to 10, 1 |
| SYNC B | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| DEPTH B | 0 to 100, 50 |
| TIME B | 0.25 to 4, 1 |
| ROUTING | Parallel*, A into B, Left / right, Low / high |
| BLEND | 0 to 100, 50 |
| SPLIT HZ | 80 to 8000, 400 |
| PHASE B | 0 to 360, 90 |
| FEEDBACK | -90 to 90, 0 |
| DRIVE DB | -12 to 24, 0 |
| NOISE | 0 to 100, 0 |
| COLOR | Clean*, JFET, Class A, Triode, Germanium |
| LOW CUT | 20 to 2000, 40 |
| TONE HZ | 1000 to 20000, 20000 |
| WIDTH | 0 to 200, 100 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Jetstream M03, Flanger

**In:** In (audio), Sweep (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Classic*, Thru zero, Barber up, Barber dn |
| RATE HZ | 0.01 to 40, 0.15 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SHAPE | Sine*, Triangle, Saw up, Saw down, Square, Random, Drift |
| MANUAL MS | 0.1 to 20, 2.5 |
| DEPTH | 0 to 100, 80 |
| FEEDBACK | -99 to 99, 55 |
| PHASE | 0 to 360, 60 |
| INVERT | Off*, On |
| LOW CUT | 20 to 2000, 40 |
| DAMP HZ | 500 to 20000, 9000 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Twin Jets M09, Dual vintage flanger

**In:** In (audio), Manual (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL A | Tape TZ*, Long BBD, Dark BBD, Mid BBD, Wide Rack |
| MODEL B | Tape TZ, Long BBD*, Dark BBD, Mid BBD, Wide Rack |
| ROUTING | Series*, Parallel, Split L/R, Cross FB |
| LFO SHAPE | Triangle*, Sine, Log, Random |
| RATE A | 0.05 to 12, 0.32 |
| DEPTH A | 0 to 100, 65 |
| MANUAL A | 0 to 100, 35 |
| REGEN A | -98 to 98, 55 |
| RATE B | 0.05 to 12, 0.48 |
| DEPTH B | 0 to 100, 55 |
| MANUAL B | 0 to 100, 45 |
| REGEN B | -98 to 98, -45 |
| PHASE B | 0 to 360, 180 |
| CROSS FB | -90 to 90, 20 |
| ENV MOD | -100 to 100, 15 |
| COLOR | Clean, JFET*, 3-Stage A, Triode, Germanium |
| SYNC A | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SYNC B | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| BALANCE | 0 to 100, 50 |
| STEREO | 0 to 180, 45 |
| LOW CUT | 20 to 2000, 80 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Warble M10, Tape transport

**In:** In (audio), Speed (cv)<br>
**Out:** Out (audio), Pitch (cv)

| Setting | Values |
| --- | --- |
| WOW | 0 to 200, 12 |
| WOW HZ | 0.05 to 10, 0.55 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SHAPE | Reel*, Sine, Triangle, Square, Warped disc, Chance |
| CHANCE | 0 to 100, 35 |
| FLUTTER | 0 to 100, 3 |
| FLUT HZ | 4 to 100, 9.6 |
| SCRAPE | 0 to 100, 10 |
| SPREAD | 0 to 100, 0 |
| TILT | 0 to 100, 0 |
| SNAGS | 0 to 100, 0 |
| DROPS | 0 to 100, 0 |
| REEL | 1 to 16, 1 |
| LOOP | Off*, 1 bar, 2 bars, 4 bars, 8 bars |
| TOP HZ | 1000 to 20000, 20000 |
| ROOM | Tight, Usual*, Deep |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Mercury M04, Phaser

**In:** In (audio), Sweep (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Phaser*, Flanger |
| NOTCHES | 1 to 12, 3 |
| CENTER | 50 to 10000, 900 |
| SPREAD | 0 to 100, 30 |
| TIME MS | 0.1 to 50, 2.5 |
| FEEDBACK | -100 to 100, 30 |
| DEPTH | 0 to 100, 60 |
| RATE HZ | 0.01 to 40, 0.3 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SHAPE | Sine, Triangle*, Saw up, Saw down, Square, Random, Drift |
| PHASE | 0 to 360, 90 |
| ENV AMT | -100 to 100, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Vane M05, Pan and tremolo

**In:** In (audio), Amount (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| AMOUNT | 0 to 100, 60 |
| RATE HZ | 0.01 to 40, 1 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SHAPE | Sine*, Triangle, Saw up, Saw down, Square, Random, Drift |
| PHASE | 0 to 360, 180 |
| OFFSET | 0 to 360, 0 |
| CV AMT | -100 to 100, 50 |

### Maple M06, Turning speaker

**In:** In (audio), Fast (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SPEED | Slow*, Stopped, Fast |
| SLOW HZ | 0.1 to 3, 0.8 |
| FAST HZ | 3 to 12, 6.7 |
| INERTIA | 0 to 100, 50 |
| BALANCE | -100 to 100, 0 |
| DOPPLER | 0 to 100, 60 |
| NEAR | 0 to 100, 50 |
| ANGLE | 0 to 180, 110 |
| DRIVE | 0 to 100, 20 |
| BOX | 0 to 100, 30 |
| MIX | 0 to 100, 100 |

### Steps M07, Drawn steps

**In:** In (audio), Amount (cv)<br>
**Out:** Out (audio), Steps (cv)

| Setting | Values |
| --- | --- |
| MOVES | Level*, Low pass, High pass, Pan, Drive, Only CV |
| STEP | 1/32, 1/16T, 1/16*, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| STEPS | 1 to 16, 16 |
| AMOUNT | 0 to 100, 100 |
| GLIDE | 0 to 100, 40 |
| SWING | 0 to 75, 0 |
| RESO | 0 to 100, 20 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

## Delay and reverb

### Rainfall T12, 16-band delay

[View full panel](EffectPanels.md#rainfall)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ORDER | Together, Rising*, Falling, Scattered |
| TIME MS | 5 to 1200, 240 |
| SMEAR | 0 to 100, 60 |
| FEEDBACK | 0 to 98, 55 |
| TILT | -100 to 100, 0 |
| SHARP | 1 to 30, 6 |
| CROSS | 0 to 100, 20 |
| MIX | 0 to 100, 45 |

### Valley T01, Echo

[View full panel](EffectPanels.md#echo)

**In:** In (audio), Time (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Stereo*, Ping pong |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8.*, 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 1 to 4000, 375 |
| SPREAD | -50 to 50, 0 |
| FEEDBACK | 0 to 120, 45 |
| LOW CUT | 20 to 5000, 120 |
| HIGH CUT | 200 to 20000, 6000 |
| DRIVE | 0 to 100, 15 |
| MOD HZ | 0.01 to 20, 0.5 |
| MOD | 0 to 100, 8 |
| WOBBLE | 0 to 100, 0 |
| DUCK | 0 to 100, 0 |
| WIDTH | 0 to 200, 100 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 30 |

### Binary T02, Twin delay

[View full panel](EffectPanels.md#twin_delay)

**In:** In (audio), Time (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MACHINE | Clean, Tape*, Bucket, Sampler |
| SYNC L | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8.*, 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| MS L | 1 to 4000, 375 |
| RIGHT | Same as L, Own time* |
| SYNC R | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8*, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| MS R | 1 to 4000, 250 |
| FEEDBACK | 0 to 110, 45 |
| CROSS | 0 to 100, 20 |
| DIFFUSE | 0 to 100, 0 |
| REVERSE | Off*, On |
| HOLD | Off*, On |
| LOW CUT | 20 to 5000, 100 |
| HIGH CUT | 200 to 20000, 9000 |
| DRIVE | 0 to 100, 20 |
| MOD HZ | 0.01 to 20, 0.4 |
| MOD | 0 to 100, 6 |
| WEAR | 0 to 100, 20 |
| DUCK | 0 to 100, 0 |
| WIDTH | 0 to 200, 100 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Pollen T03, Grain echo

[View full panel](EffectPanels.md#pollen)

**In:** In (audio), Time (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 1 to 4000, 450 |
| SPRAY | 0 to 100, 30 |
| SIZE MS | 10 to 1000, 160 |
| DENSITY | 1 to 200, 18 |
| TIMING | Random*, Even |
| FLOCK | 0 to 100, 40 |
| PITCH | -24 to 24, 0 |
| CHORD | Free, Octaves*, Fifths, Major, Minor, Sus, Seventh, Whole |
| SCATTER | 0 to 100, 0 |
| GLIDE | -12 to 12, 0 |
| REVERSE | 0 to 100, 0 |
| WINDOW | Hann*, Gauss, Tukey, Pluck, Swell |
| FEEDBACK | 0 to 100, 30 |
| TONE HZ | 200 to 20000, 7000 |
| WIDTH | 0 to 100, 80 |
| FREEZE | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 40 |

### Canyon T04, Tape head echo

[View full panel](EffectPanels.md#echo_canyon)

**In:** In (audio), Speed (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Tape*, Drum |
| HEADS | 1, 2, 3, 4, 1+2*, 2+3, 3+4, 1+3, 2+4, 1+2+3, All |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 50 to 800, 160 |
| FEEDBACK | 0 to 120, 45 |
| INERTIA | 0 to 100, 40 |
| WOW | 0 to 100, 20 |
| AGE | 0 to 100, 20 |
| DRIVE | 0 to 100, 30 |
| LOW CUT | 20 to 2000, 90 |
| HIGH CUT | 500 to 20000, 6000 |
| SPREAD | 0 to 100, 50 |
| STOP | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Oil Can T13, Oil-can drum delay

[View full panel](EffectPanels.md#oil_can)

**In:** In (audio), Speed (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Echo, Swell*, Vibrato, Dual |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 40 to 600, 185 |
| FEEDBACK | 0 to 115, 52 |
| VISCOSITY | 0 to 100, 45 |
| WOBBLE | 0 to 100, 35 |
| DRIVE | 0 to 100, 30 |
| TONE | 0 to 100, 55 |
| SPREAD | 0 to 100, 60 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 40 |

### Cricket T05, Multitap echo

[View full panel](EffectPanels.md#cricket)

**In:** In (audio), Stretch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TAPS | 1 to 32, 8 |
| PATTERN | Even*, Rushing, Dragging, Golden, Primes, Euclid, Swing, Scatter |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar*, 2 bars, 4 bars, 8 bars |
| TIME MS | 20 to 4000, 1000 |
| SHAPE | -100 to 100, -40 |
| PAN | Middle, In turn*, Across, Scattered |
| TILT | -100 to 100, -30 |
| FEEDBACK | 0 to 95, 0 |
| DROP | 0 to 100, 0 |
| SEED | 0 to 999, 1 |
| WIDTH | 0 to 200, 100 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Mimic T06, Pitch echo

[View full panel](EffectPanels.md#mockingbird)

**In:** In (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Climb*, Chord, Reverse |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8*, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 50 to 1000, 375 |
| INTERVAL | -24 to 24, 12 |
| CHORD | Major, Minor*, Major 7, Minor 7, Seventh, Sus 4, Fifths, Octaves |
| FEEDBACK | 0 to 95, 45 |
| DETUNE | 0 to 50, 8 |
| GRAIN MS | 20 to 200, 70 |
| LOW CUT | 20 to 2000, 100 |
| HIGH CUT | 500 to 20000, 8000 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Temple R01, Reverb

[View full panel](EffectPanels.md#reverb)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| DECAY MS | 100 to 60000, 2200 |
| SIZE | 0 to 100, 60 |
| PRE MS | 0 to 250, 12 |
| LOW CUT | 20 to 2000, 150 |
| HIGH CUT | 500 to 20000, 9000 |
| DAMP HZ | 500 to 20000, 5500 |
| DIFFUSE | 0 to 100, 80 |
| EARLY | 0 to 100, 40 |
| MOD | 0 to 100, 25 |
| WIDTH | 0 to 200, 100 |
| FREEZE | Off*, On |
| MIX | 0 to 100, 30 |

### Caves R02, Reverb

[View full panel](EffectPanels.md#crystal_caves)

**In:** In (audio), Decay (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Cave*, Plate, Hall, Bloom, Chamber, Steel plate, Gold foil, Aurora, Nonlin, Concert, Random, Spring, Sanctuary, Neural |
| SIZE | 0 to 100, 62 |
| DECAY | 0 to 100, 66 |
| DAMP | 0 to 100, 45 |
| PRE SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| PRE MS | 0 to 1000, 34 |
| DISTANCE | 0 to 100, 35 |
| DIFFUSE | 0 to 100, 65 |
| TAIL | 0 to 100, 55 |
| WIDTH | 0 to 150, 105 |
| MOD HZ | 0.02 to 2, 0.18 |
| MOD | 0 to 100, 18 |
| SHIMMER | 0 to 100, 0 |
| FREEZE | Off*, On |
| DUCK | 0 to 100, 20 |
| DYNAMICS | 0 to 100, 0 |
| GATE | Off*, Gated, Reverse |
| GATE MS | 10 to 1000, 250 |
| COLOR | Off*, Tube, Tape, Transistor, Vintage |
| DRIVE | 0 to 100, 0 |
| CONVERT | Clean*, 16-bit, 12-bit, Crunch |
| NOISE | 0 to 100, 0 |
| LOW CUT | 20 to 1000, 80 |
| HIGH CUT | 1000 to 20000, 12000 |
| EQ HZ | 100 to 16000, 1000 |
| EQ DB | -18 to 18, 0 |
| EQ Q | 0.2 to 8, 1 |
| EQ ON | Reverb*, All |
| OUT DB | -24 to 12, 0 |
| LEVEL | 0 to 100, 36 |
| CV AMT | -100 to 100, 50 |

### Basin R03, Decay EQ hall

[View full panel](EffectPanels.md#great_basin)

**In:** In (audio), Decay (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LOW S | 0.1 to 60, 2.8 |
| MID S | 0.1 to 60, 2.2 |
| HIGH S | 0.1 to 60, 1.1 |
| LOW HZ | 50 to 1000, 250 |
| HIGH HZ | 1000 to 16000, 4000 |
| SIZE | 0 to 100, 50 |
| MATRIX | Hadamard*, Holder |
| DIFFUSE | 0 to 100, 75 |
| PRE MS | 0 to 250, 10 |
| ROOM W | 2 to 60, 8 |
| ROOM D | 2 to 100, 12 |
| ROOM H | 2 to 30, 4 |
| WALLS | Concrete, Brick, Glass, Wood*, Carpet, Curtain, Foam |
| EARLY | 0 to 100, 40 |
| MOD | 0 to 100, 25 |
| DUCK | 0 to 100, 0 |
| LOW CUT | 20 to 1000, 40 |
| WIDTH | 0 to 200, 100 |
| FREEZE | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 30 |

### Cistern R04, Vintage tank

[View full panel](EffectPanels.md#cistern)

**In:** In (audio), Decay (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| DECAY S | 0.2 to 30, 2.2 |
| SIZE | 40 to 160, 100 |
| PRE MS | 0 to 200, 10 |
| BANDW HZ | 1000 to 20000, 10000 |
| DAMP HZ | 500 to 20000, 6000 |
| DIFF IN | 0 to 100, 75 |
| DIFFUSE | 0 to 100, 70 |
| MOD | 0 to 100, 30 |
| RATE HZ | 0.05 to 5, 1 |
| ERA | Modern, 1980s*, 1970s |
| LOW CUT | 20 to 1000, 30 |
| WIDTH | 0 to 200, 100 |
| FREEZE | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 30 |

### Glacier R05, Metal plate

[View full panel](EffectPanels.md#frozen_lake)

**In:** In (audio), Damper (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| METAL | Steel*, Aluminum, Brass, Gold |
| WIDE M | 0.4 to 3, 1 |
| LONG M | 0.5 to 4, 2 |
| THICK MM | 0.2 to 2, 0.5 |
| DECAY S | 0.3 to 15, 2.6 |
| DAMP HZ | 500 to 16000, 5000 |
| DRIVE X | 0 to 100, 37 |
| DRIVE Y | 0 to 100, 43 |
| PICK X | 0 to 100, 73 |
| PICK Y | 0 to 100, 68 |
| MODES | 512, 1024*, 2048 |
| PRE MS | 0 to 200, 0 |
| LOW CUT | 20 to 1000, 80 |
| WIDTH | 0 to 200, 100 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 30 |

### Spring R06, Spring tank

[View full panel](EffectPanels.md#hot_spring)

**In:** In (audio), Kick (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TANK | Guitar, Studio*, Dub, Broken |
| DECAY S | 0.3 to 12, 2.5 |
| TENSION | 0 to 100, 50 |
| DRIVE | 0 to 100, 20 |
| TONE HZ | 800 to 8000, 4200 |
| LOW CUT | 20 to 600, 120 |
| WOBBLE | 0 to 100, 20 |
| PRE MS | 0 to 150, 0 |
| KICK | 0 to 100, 50 |
| WIDTH | 0 to 200, 100 |
| MIX | 0 to 100, 30 |

### Chamber R11, Acoustic tile chamber

[View full panel](EffectPanels.md#chamber)

**In:** In (audio), Decay (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ROOM | Large Tile*, Mid Tile, Small Tile, Stairwell |
| DECAY MS | 300 to 6000, 1800 |
| DISTANCE | 0 to 100, 55 |
| DAMP | 0 to 100, 40 |
| SPEAKER | 0 to 100, 50 |
| DRIVE | 0 to 100, 25 |
| PRE DELAY | 0 to 120, 14 |
| LOW CUT | 20 to 600, 110 |
| WIDTH | 0 to 100, 80 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 30 |

### Fossil R07, Convolution

[View full panel](EffectPanels.md#fossil)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SPACE | Small room, Wood studio, Stone hall*, Cathedral, Tunnel, Tin plate, Forest, Backwards, Own file |
| LENGTH | 1 to 100, 100 |
| FADE | 0 to 100, 0 |
| STRETCH | 50 to 200, 100 |
| REVERSE | Off*, On |
| PRE MS | 0 to 250, 0 |
| LOW CUT | 20 to 1000, 40 |
| HIGH CUT | 1000 to 20000, 20000 |
| WIDTH | 0 to 200, 100 |
| MIX | 0 to 100, 30 |

### Sapphire R10, Around the head

[View full panel](EffectPanels.md#sapphire)

**In:** In (audio), Turn (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ANGLE | -180 to 180, 35 |
| HEIGHT | -40 to 90, 0 |
| AWAY M | 0.3 to 30, 1.5 |
| WIDTH | 0 to 180, 40 |
| MOVE | Still*, Circle, Swing, Fly past, Wander |
| REACH | 0 to 180, 60 |
| SPEED | 0.01 to 4, 0.15 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| DOPPLER | 0 to 100, 30 |
| ROOM | 0 to 100, 25 |
| SIZE M | 2 to 30, 6 |
| HEAD CM | 14 to 20, 17.5 |
| EARS | 0 to 100, 60 |
| OUT DB | -12 to 12, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Freeze R09, Spectral freeze

[View full panel](EffectPanels.md#spectral_freeze)

**In:** In (audio), Freeze (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| FREEZE | Off*, On |
| BLUR | 0 to 100, 45 |
| SMEAR | 0 to 100, 0 |
| DRIFT | 0 to 100, 15 |
| ECHO | 0 to 100, 0 |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 20 to 1500, 400 |
| CURVE | Level, Rising*, Falling, Wave, Scatter |
| SPREAD | 0 to 100, 50 |
| FEEDBACK | 0 to 95, 50 |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 60 |
| RESONATE | 0 to 100, 0 |
| MIDI NOTE | 36 to 96, 57 |
| RING MS | 60 to 8000, 1200 |
| DAMPING | 0 to 100, 35 |

### Rattle T07, Stutter

[View full panel](EffectPanels.md#beat_repeat)

**In:** In (audio), Hold (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| INTERVAL | 1/4, 1/2, 1 bar*, 2 bars, 4 bars |
| OFFSET | 0 to 15, 12 |
| GATE | 1 to 16, 4 |
| GRID | 1/64, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4 |
| VARY | 0 to 100, 0 |
| CHANCE | 0 to 100, 100 |
| PITCH | -12 to 0, 0 |
| SINK | 0 to 100, 0 |
| DECAY | 0 to 100, 0 |
| OUT | Insert*, Mix, Gate |
| HIGH CUT | 200 to 20000, 20000 |
| LEVEL | 0 to 100, 100 |

### DICE T11, Modular stutter

[View full panel](EffectPanels.md#dice)

**In:** In (audio), Throw (cv), Hold (cv), Grid (cv), Pitch (cv), Place (cv), Luck (cv)<br>
**Out:** Out (audio), Repeats (audio), Gate (cv), Hit (cv), Step (cv), Dice (cv)

| Setting | Values |
| --- | --- |
| THROW | By cable, 1/16, 1/8, 1/4, 1/2, 1 bar*, 2 bars, 4 bars |
| OFFSET | 0 to 63, 12 |
| CHANCE | 0 to 100, 100 |
| GRID | 1/64, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4, 1/2 |
| LASTS | 1 to 64, 4 |
| CATCH | Next*, Last |
| HURRY | -100 to 100, 0 |
| CLIMB | -12 to 12, 0 |
| TAPE | -100 to 100, 0 |
| FADE | -100 to 100, 0 |
| TONE | -100 to 100, 0 |
| SPREAD | 0 to 100, 0 |
| SMOOTH | 0.2 to 30, 3 |
| STEPS | 1 to 16, 16 |
| GRIDS | 0 to 100, 0 |
| SKIPS | 0 to 100, 0 |
| BACKS | 0 to 100, 0 |
| JUMPS | 0 to 100, 0 |
| PLACES | 0 to 100, 0 |
| KEEP | Never*, 1 bar, 2 bars, 4 bars, 8 bars |
| SEED | 0 to 999, 1 |
| OUT | Insert*, Mix, Only |
| LEVEL | 0 to 100, 100 |

### Scramble T08, Memory scrambler

[View full panel](EffectPanels.md#memory_scramble)

**In:** In (audio), Chance (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4*, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| LENGTH | 20 to 4000, 500 |
| DOES | Anything*, Repeat, Backward, Shuffle, Scramble, Skip, Stepped, Speed, Gap |
| CHANCE | 0 to 100, 60 |
| PARTS | 1 to 32, 8 |
| BITS | 0 to 100, 0 |
| LOSS | 0 to 100, 0 |
| AGAIN | 0 to 95, 0 |
| SMOOTH | 0.1 to 30, 2 |
| SEED | 0 to 999, 1 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Bender T09, Time bender

[View full panel](EffectPanels.md#time_bender)

**In:** In (audio), Hold (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Speed*, Backwards, Stop, Scratch |
| SPEED | 1/4, 1/3, 1/2*, 2/3, 3/4, 1x, 3/2, 2x, 3x, 4x |
| LENGTH | 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar*, 2 bars, 4 bars, 8 bars |
| RUN | Off, On*, Jack |
| FADE MS | 1 to 100, 8 |
| BRAKE | -100 to 100, 0 |
| NEEDLE | 0 to 100, 0 |
| KEEP HZ | 20 to 500, 20 |
| MIX | 0 to 100, 100 |

### Wolf Echo R08, Echo and reverb

[View full panel](EffectPanels.md#wolf_space)

**In:** In (audio), Space (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ECHO | 0 to 100, 35 |
| FEEDBACK | -94 to 94, 45 |
| SPACE | 0 to 100, 60 |
| REVERB | 0 to 100, 30 |
| TONE | 0 to 100, 86 |
| MEMORY | 16 KB, 32 KB, 64 KB, 128 KB*, 256 KB |
| FILTER | Off, Flat, Low*, High, Band |
| DRY | 0 to 100, 100 |
| CV AMT | -100 to 100, 50 |

### Ricochet T15, Bouncing echo

[View full panel](EffectPanels.md#ricochet)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4*, 1/4., 1/2, 1/2., 1 bar |
| TIME MS | 20 to 4000, 500 |
| BOUNCES | 1 to 12, 7 |
| REBOUND | 30 to 100, 68 |
| ORDER | Falling*, Rising |
| DECAY | 0 to 100, 74 |
| WIDTH | 0 to 100, 80 |
| MIX | 0 to 100, 40 |

### Flecks T16, Micro splicer

[View full panel](EffectPanels.md#flecks)

**In:** In (audio), Strike (cv)<br>
**Out:** Out (audio), Position (cv)

| Setting | Values |
| --- | --- |
| MODE | Splice, Ping, Both* |
| TRIGGER | Grid*, Input, Jack |
| GRID | 1/64, 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4T, 1/4 |
| CHANCE | 0 to 100, 100 |
| THRESH DB | -60 to 0, -18 |
| SIZE MS | 2 to 120, 32 |
| BACK MS | 0 to 500, 70 |
| SCATTER | 0 to 100, 50 |
| REVERSE | 0 to 100, 35 |
| PITCH | -24 to 24, 0 |
| PING HZ | 60 to 8000, 1400 |
| WIDTH | 0 to 100, 60 |
| SEED | 0 to 999, 1 |
| MIX | 0 to 100, 75 |

### CL1 Repeat, Spectral repeat

[View full panel](EffectPanels.md#cl1_repeat)

**In:** In (audio), Hold (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Stop, Listen*, Hold, Auto |
| GRID | 1/4, 1/8, 1/8T, 1/16*, 1/32, 1/64 |
| BAND | Smart*, All, Low, Mid, High, Cycle |
| PLAY | Forward, Reverse, Bounce*, Half, Double |
| REPEATS | 1 to 8, 3 |
| SENSE | 0 to 100, 50 |
| DECAY | 0 to 100, 18 |
| SWAP | 0 to 100, 0 |
| MIX | 0 to 100, 80 |

### CL1 Memory, R2 spectral loops

[View full panel](EffectPanels.md#cl1_memory)

**In:** In (audio), Hold (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Stop, Listen*, Hold, Auto, Weave |
| LOW GRID | Live, 1/4*, 1/8., 1/8, 1/8T, 1/16, 1/32, 1/64 |
| MID GRID | Live, 1/4, 1/8., 1/8, 1/8T*, 1/16, 1/32, 1/64 |
| HIGH GRID | Live, 1/4, 1/8., 1/8, 1/8T, 1/16*, 1/32, 1/64 |
| LOW PLAY | Forward*, Reverse, Bounce, Half |
| MID PLAY | Forward, Reverse, Bounce*, Half |
| HIGH PLAY | Forward, Reverse*, Bounce, Half |
| LOW MIX | 0 to 100, 65 |
| MID MIX | 0 to 100, 80 |
| HIGH MIX | 0 to 100, 90 |
| REPEATS | 1 to 8, 3 |
| SENSE | 0 to 100, 50 |
| DECAY | 0 to 100, 15 |
| SWAP | 0 to 100, 30 |
| MIX | 0 to 100, 85 |

### Rev, Neural room

[View full panel](EffectPanels.md#rev)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ROOM W | 2 to 60, 8 |
| ROOM D | 2 to 100, 12 |
| ROOM H | 2 to 30, 4 |
| WALLS | Concrete, Brick, Glass, Wood*, Carpet, Curtain, Foam, Steel, Ceramic |
| FLOOR | Concrete*, Brick, Glass, Wood, Carpet, Curtain, Foam, Steel, Ceramic |
| CEILING | Concrete, Brick, Glass*, Wood, Carpet, Curtain, Foam, Steel, Ceramic |
| RESONANCE | 0 to 100, 45 |
| DECAY | 25 to 200, 100 |
| EARLY | 0 to 100, 45 |
| PRE MS | 0 to 250, 8 |
| DIFFUSE | 0 to 100, 75 |
| WIDTH | 0 to 200, 100 |
| MIX | 0 to 100, 30 |

### Slice X4, Four-lane clip reslicer

[View full panel](EffectPanels.md#slice_x4)

**In:** In (audio), Hold (cv)<br>
**Out:** Out (audio), Hit (cv), Step (cv), Slice (cv)

| Setting | Values |
| --- | --- |
| SOURCE | Live*, Clip |
| HOLD | Off*, On |
| SLICER | Grid*, Transient |
| SENS | 0 to 100, 92 |
| CUTS | 1 to 64, 16 |
| RATE | 1/32, 1/16T, 1/16*, 1/8T, 1/8, 1/4 |
| SWING | 50 to 75, 50 |
| MIX | 0 to 100, 100 |
| VOLUME | 0 to 100, 100 |
| PITCH | -24 to 24, 0 |
| LEVEL | 0 to 100, 100 |
| ROLL | Off*, x2, x3, x4, x6, x8 |
| REVERSE | Off*, On |
| GATE | 1 to 100, 100 |
| PLAY | Mono*, Poly, Legato |
| FINE | -100 to 100, 0 |
| ATTACK | 1 to 500, 1 |
| DECAY | 1 to 2000, 96 |
| AMP ENV | Gate*, AD, ADSR |
| SUSTAIN | 0 to 100, 70 |
| RELEASE | 1 to 2000, 55 |
| STICK | Straight*, Paradiddle, Para x2 |
| FILTER | LP, HP*, BP |
| CUTOFF | 20 to 20000, 194 |
| RES | 0 to 100, 21 |
| DRIVE | 0 to 100, 0 |
| ENV OCT | -6 to 6, 4 |
| FALL MS | 1 to 4000, 383 |
| WAVE | Sine*, Triangle, Saw, Square |
| LFO CLOCK | Free*, 1/16, 1/8, 1/4, 1/2, 1 bar, 2 bars |
| LFO HZ | 0.01 to 30, 0.64 |
| LFO OCT | -6 to 6, 1.1 |
| SPECTRUM | Freeze, Smear*, Octave |
| SPECTRAL | 0 to 100, 55 |
| REVERB | 0 to 100, 45 |
| SIZE | 0 to 100, 49 |
| ECHO | Digital*, Tape, Ping pong |
| DELAY | 0 to 100, 56 |
| TIME | 1/32, 1/16*, 1/16D, 1/8, 1/8D, 1/4, 1/2 |
| FEEDBACK | 0 to 100, 69 |
| GLITCH | 12b 26k*, Crush, Gate |
| CRUNCH | 0 to 100, 75 |
| COMPRESS | 0 to 100, 0 |
| RND PITCH | 0 to 100, 0 |
| RND SPAN | 1 to 24, 10 |
| RND MODE | Up, Bipolar* |
| SEED | 1 to 999, 7 |
| A LENGTH | 1 to 16, 16 |
| A MUTE | Off*, On |
| B LENGTH | 1 to 16, 16 |
| B MUTE | Off*, On |
| C LENGTH | 1 to 16, 16 |
| C MUTE | Off*, On |
| D LENGTH | 1 to 16, 16 |
| D MUTE | Off*, On |
| CHAOS | 0 to 100, 0 |
| JUMP | 0 to 100, 0 |
| STUTTER | 0 to 100, 0 |
| FLIP | 0 to 100, 0 |
| WARP | 0 to 100, 0 |
| BITS | 0 to 100, 0 |
| PAD X4 | Off*, On |
| PAD X8 | Off*, On |
| PAD X16 | Off*, On |
| PAD LOOP | Off*, On |
| PAD REVERSE | Off*, On |
| PAD HALF | Off*, On |
| PAD OCTAVE | Off*, On |
| PAD STOP | Off*, On |
| PAD SCATTER | Off*, On |
| PAD CRUSH | Off*, On |
| PAD FREEZE | Off*, On |
| PAD THROW | Off*, On |

### Loop Loom, Live looper

[View full panel](EffectPanels.md#loop_loom)

**In:** In (audio), Punch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| QUANT | Free*, Beat, Bar |
| SYNC | Off, Tempo* |
| REVERSE | Off*, On |
| MONITOR | 0 to 100, 100 |
| LOOP DB | -60 to 6, 0 |
| FEEDBACK | 0 to 100, 100 |
| SEAM MS | 0 to 30, 3 |

## Pitch and resonance

### Doppler P01, Frequency shift

**In:** In (audio), Freq (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Shift*, Ring |
| FREQ | -5000 to 5000, 0 |
| FINE HZ | -50 to 50, 2 |
| WIDE | Off*, On |
| FEEDBACK | 0 to 95, 0 |
| TIME MS | 1 to 1000, 60 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Wind Harp P02, Tuned strings

**In:** In (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| NOTE | 12 to 96, 48 |
| FINE | -100 to 100, 0 |
| DECAY MS | 20 to 20000, 1500 |
| COLOR | 0 to 100, 60 |
| TUBE | Open*, Closed |
| WIDTH | 0 to 100, 70 |
| PITCH 2 | -24 to 24, 7 |
| PITCH 3 | -24 to 24, 12 |
| PITCH 4 | -24 to 24, 16 |
| PITCH 5 | -24 to 24, 19 |
| LEVEL 1 | 0 to 100, 100 |
| LEVEL 2 | 0 to 100, 70 |
| LEVEL 3 | 0 to 100, 60 |
| LEVEL 4 | 0 to 100, 50 |
| LEVEL 5 | 0 to 100, 40 |
| MIX | 0 to 100, 60 |

### Cobweb P03, Singing strings

**In:** In (audio), Damper (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| NOTE | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| OCTAVE | 1 to 5, 3 |
| TUNING | Major, Minor*, Dorian, Bhairav, Pentatonic, Minor five, Major chord, Minor chord, Fifths, Octaves, Chromatic |
| STRINGS | 1 to 16, 12 |
| CENTS | -100 to 100, 0 |
| RING MS | 100 to 30000, 5000 |
| DAMP | 0 to 100, 35 |
| BRIDGE | 0 to 100, 40 |
| BUZZ | 0 to 100, 0 |
| LOOSE | 0 to 100, 20 |
| LOW CUT | 20 to 1000, 60 |
| WIDTH | 0 to 100, 70 |
| DRIVE DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Shell P04, Resonant body

**In:** In (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TYPE | String, Beam*, Marimba, Membrane, Plate, Pipe |
| NOTE | 12 to 96, 48 |
| FINE | -100 to 100, 0 |
| DECAY MS | 20 to 20000, 900 |
| DAMP | 0 to 100, 40 |
| BRIGHT | -100 to 100, 0 |
| INHARM | -100 to 100, 0 |
| HIT | 2 to 98, 30 |
| SPREAD | 0 to 100, 25 |
| MIX | 0 to 100, 60 |

### Concord P16, Pitch mapping

**In:** In (audio), Notes (audio), Shift (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| FOLLOW | Own scale*, Song key, Song chords, Notes jack |
| KEY | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| SCALE | Chromatic, Major*, Minor, Harm. minor, Mel. minor, Dorian, Phrygian, Lydian, Mixolydian, Major pent., Minor pent., Blues, Whole tone |
| OTHERS | Move*, Silence |
| AMOUNT | 0 to 100, 100 |
| GLIDE MS | 0 to 1000, 30 |
| HUMAN | 0 to 100, 20 |
| PARTIALS | 0 to 100, 0 |
| SHIFT | -24 to 24, 0 |
| NOISE | 0 to 200, 100 |
| FROM HZ | 20 to 2000, 60 |
| TO HZ | 500 to 20000, 5000 |
| WINDOW | Quick, Fine* |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Starling P06, Sound to notes

**In:** In (audio)<br>
**Out:** Out (audio), Notes (notes), Pitch (cv), Gate (cv), Level (cv), Bright (cv)

| Setting | Values |
| --- | --- |
| HEARS | Anything*, Voice, Guitar, Bass, Whistle, Beats |
| FLOOR DB | -80 to -6, -45 |
| STEADY | 0 to 120, 18 |
| BENDS | Off*, On |
| VELO | 0 to 100, 100 |
| OCTAVE | -4 to 4, 0 |
| SOUND | Through*, Silent |

### North P07, Chromatic tuner

**In:** In (audio)<br>
**Out:** Out (audio), Pitch (cv), Gate (cv), Error (cv)

| Setting | Values |
| --- | --- |
| TUNING | Chromatic*, Guitar, Drop D, DADGAD, Open G, Open D, 7 string, Bass, Bass 5, Bass 6, Ukulele, Violin, Cello |
| TARGET | Auto*, A-1, A#-1, B-1, C0, C#0, D0, D#0, E0, F0, F#0, G0, G#0, A0, A#0, B0, C1, C#1, D1, D#1, E1, F1, F#1, G1, G#1, A1, A#1, B1, C2, C#2, D2, D#2, E2, F2, F#2, G2, G#2, A2, A#2, B2, C3, C#3, D3, D#3, E3, F3, F#3, G3, G#3, A3, A#3, B3, C4, C#4, D4, D#4, E4, F4, F#4, G4, G#4, A4, A#4, B4, C5, C#5, D5, D#5, E5, F5, F#5, G5, G#5, A5, A#5, B5, C6, C#6, D6, D#6, E6, F6, F#6, G6, G#6, A6, A#6, B6, C7, C#7, D7, D#7, E7, F7, F#7, G7, G#7, A7, A#7, B7, C8, C#8, D8, D#8 |
| A4 HZ | 400 to 480, 440 |
| GATE DB | -90 to -20, -60 |
| INPUT | Auto*, Left, Right, Mid |
| OUTPUT | Through*, Mute |

## 80s FX

### Horizon T14, 80s & modern delay

[View full panel](EffectPanels.md#horizon80)

**In:** In (audio), Time (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Bucket, Clock Sweep*, Emphasis, Duck Echo, Detune |
| ERA | 1981, 1983*, 1985, Modern |
| BITS | Float, 24-bit, 16-bit*, 14-bit, 12-bit, 10-bit, 8-bit |
| COLOR | Clean, 3-Stage A*, Bipolar OA, Triode, Tube Bias, Germanium, Fast IC |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 10 to 2000, 340 |
| FEEDBACK | 0 to 115, 52 |
| MOD HZ | 0.05 to 6, 0.45 |
| MOD DEPTH | 0 to 100, 25 |
| TONE | 0 to 100, 65 |
| DUCK | 0 to 100, 35 |
| INVERT | Off*, On |
| HOLD | Off*, On |
| DRIVE | 0 to 100, 25 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Vesper R12, 80s & modern reverb

[View full panel](EffectPanels.md#vesper80)

**In:** In (audio), Decay (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Grand Hall*, Foil Plate, Cut Room, Bloom, Sanctuary |
| ERA | 1978, 1984*, 1988, Modern |
| BITS | Float, 24-bit, 16-bit*, 14-bit, 12-bit, 10-bit, 8-bit |
| COLOR | Clean, 3-Stage A*, Bipolar OA, Triode, Tube Bias, Germanium, Fast IC |
| DECAY MS | 150 to 12000, 2600 |
| PRE DELAY | 0 to 200, 24 |
| SIZE | 0 to 100, 65 |
| DIFFUSE | 0 to 100, 72 |
| MOD | 0 to 100, 48 |
| DAMP | 0 to 100, 42 |
| BASS MULT | 50 to 200, 120 |
| DRIVE | 0 to 100, 25 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### ECOFX 4, Four-block FX

[View full panel](EffectPanels.md#ecofx4)

**In:** In (audio), Aux (audio), Motion (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| PATCH | Glass Works*, Return Path, Folded Room, Moving Walls, Sixteen Bands, Quad Desk, Reverse Field, Paired Sends, Infinite Glass, Twin Mono, Computer Voice, Split Drums, Bench Hall, Stereo Control |
| MOTION | 0 to 100, 50 |
| FEEDBACK | 0 to 100, 50 |
| BALANCE | 0 to 100, 50 |
| A MIX | 0 to 100, 50 |
| B MIX | 0 to 100, 50 |
| C MIX | 0 to 100, 50 |
| D MIX | 0 to 100, 50 |
| TIME | 0 to 100, 50 |
| RATE | 0 to 100, 50 |
| DEPTH | 0 to 100, 50 |
| DECAY | 0 to 100, 50 |
| TONE | 0 to 100, 50 |
| DRIVE | 0 to 100, 50 |
| AUX | 0 to 100, 50 |
| OUTPUT | 0 to 100, 50 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Harmonize 80, Dual pitch shift

[View full panel](EffectPanels.md#harmonize80)

**In:** In (audio), Shift (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Micro*, Parallel, Reverse, Cascade |
| SHIFT L | -24 to 24, 7 |
| SHIFT R | -24 to 24, 12 |
| FINE L | -100 to 100, -8 |
| FINE R | -100 to 100, 8 |
| DELAY L | 0 to 750, 7 |
| DELAY R | 0 to 750, 12 |
| WINDOW | 12 to 160, 40 |
| FEEDBACK | 0 to 95, 12 |
| CROSS | 0 to 100, 25 |
| TONE | 300 to 20000, 11500 |
| WIDTH | 0 to 150, 100 |
| RATE | 0.01 to 8, 0.23 |
| DEPTH | 0 to 100, 2 |
| COLOR | Clean, Digital*, Analog |
| DRIVE | 0 to 100, 20 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 32 |

### Copper Air 80, Stereo BBD

[View full panel](EffectPanels.md#copper_air80)

**In:** In (audio), Clock (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Silk, Float*, Wide, Rush |
| SPEED | 25 to 300, 100 |
| DEPTH | 0 to 100, 55 |
| WIDTH | 0 to 180, 110 |
| CROSS | 0 to 100, 40 |
| BASS HZ | 30 to 900, 140 |
| DRIVE DB | -12 to 18, 0 |
| COMPAND | 0 to 100, 45 |
| NOISE | 0 to 100, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 40 |

### Cut Bloom 80, Gated ambience

[View full panel](EffectPanels.md#cut_bloom80)

**In:** In (audio), Shape (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SHAPE | Gate*, Reverse, Bloom, Decay, Ambience, Reverse 2 |
| LENGTH MS | 60 to 1200, 385 |
| PRE MS | 0 to 140, 12 |
| DENSITY | 0 to 100, 85 |
| CONTOUR | 0 to 100, 68 |
| TONE | 600 to 18000, 9200 |
| WIDTH | 0 to 180, 108 |
| DRIVE | 0 to 100, 18 |
| ATTACK MS | 0 to 80, 4 |
| PLATEAU | 0 to 100, 90 |
| RELEASE MS | 0 to 300, 32 |
| DIFFUSION | 0 to 100, 74 |
| IMAGE | 0 to 100, 78 |
| SKEW | -100 to 100, 30 |
| SYNC | Free*, 1/16, 1/8T, 1/8, 1/8D, 1/4, 1/2 |
| WORD | Float*, Range 12, Fixed 28 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Dusk Choir 80, Digital ensemble

[View full panel](EffectPanels.md#dusk_choir80)

**In:** In (audio), Depth (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Glass, Strings*, Cloud, Rotor |
| RATE HZ | 0.03 to 6, 0.43 |
| DEPTH | 0 to 100, 54 |
| DELAY MS | 4 to 65, 17 |
| WANDER | 0 to 100, 32 |
| ROOM | 0 to 100, 36 |
| TONE | 1000 to 20000, 12400 |
| WIDTH | 0 to 180, 115 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 45 |

### Reel Mist 80, Time sampler

[View full panel](EffectPanels.md#reel_mist80)

**In:** In (audio), Speed (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| STATE | Roll*, Hold |
| PLAY | Reverse*, Half, Double, Tape |
| LENGTH MS | 60 to 2000, 360 |
| PITCH | -12 to 12, 0 |
| OFFSET | 0 to 100, 0 |
| TAPS | 0 to 100, 45 |
| FEEDBACK | 0 to 100, 22 |
| TONE | 400 to 18000, 9600 |
| WIDTH | 0 to 160, 110 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 52 |

### Glass Nave 80, Moving reverb

[View full panel](EffectPanels.md#glass_nave80)

**In:** In (audio), Decay (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Random Hall*, Concert, Ambience, Plate, Chords |
| PRE MS | 0 to 200, 18 |
| DECAY MS | 150 to 18000, 3200 |
| SIZE | 0 to 100, 60 |
| DIFFUSE | 0 to 100, 72 |
| BUILD | 0 to 100, 32 |
| EARLY | 0 to 100, 34 |
| LATE | 0 to 100, 78 |
| BASS MULT | 50 to 200, 125 |
| DAMP | 0 to 100, 42 |
| MOTION | 0 to 100, 56 |
| WANDER | 0 to 100, 45 |
| WIDTH | 0 to 180, 115 |
| COLOR | 0 to 100, 20 |
| ROOT | 24 to 84, 48 |
| CHORD | Minor 9*, Major 7, Suspended, Fifths, Open 6 |
| RESONATE | 0 to 100, 65 |
| HOLD | Off*, On |
| CONVERTER | Studio*, Float 12, SAR 16 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 35 |

### Canal Loop 80, Delay sampler

[View full panel](EffectPanels.md#canal_loop80)

**In:** In (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Delay*, Loop, One Shot, Stretch |
| TIME MS | 20 to 2000, 375 |
| OFFSET MS | -100 to 100, 0 |
| FEEDBACK | 0 to 98, 42 |
| CROSS | 0 to 100, 55 |
| TONE | 300 to 20000, 9500 |
| DRIVE | 0 to 100, 15 |
| RATE HZ | 0.05 to 6, 0.35 |
| DEPTH | 0 to 100, 12 |
| PITCH | -12 to 12, 0 |
| DURATION | 50 to 200, 100 |
| REVERSE | Off*, On |
| START | 0 to 95, 0 |
| END | 5 to 100, 100 |
| FADE MS | 0 to 60, 6 |
| GRAB | Off*, On |
| RETRIG | Off*, On |
| TRIGGER DB | -60 to 0, 0 |
| OVERDUB | 0 to 100, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 40 |

### Tide Relay 80, Dynamic delay

[View full panel](EffectPanels.md#tide_relay80)

**In:** In (audio), Key (audio), Time (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Dynamic*, Drive Line, Clock |
| SYNC | Off*, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| TIME MS | 5 to 4500, 375 |
| FEEDBACK | -97 to 97, 48 |
| CROSS | 0 to 100, 70 |
| HP HZ | 15 to 1800, 95 |
| LP HZ | 450 to 20000, 9800 |
| DRIVE | 0 to 100, 24 |
| ROUTE | Output*, Loop, Input, Orbit |
| DUCK | 0 to 100, 65 |
| THRESH DB | -60 to 0, -24 |
| RELEASE MS | 15 to 2400, 215 |
| WAVE | Sine*, Triangle, Drift, Envelope |
| RATE HZ | 0.05 to 8, 0.38 |
| CENTS | 0 to 60, 4 |
| INVERT | Off*, On |
| HOLD | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 36 |

### Arc Flange 80, BBD flanger

[View full panel](EffectPanels.md#arc_flange80)

**In:** In (audio), Clock (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Mono, Stereo, Cross*, Chorus |
| CENTER MS | 0.5 to 15, 2.85 |
| RATE HZ | 0.025 to 5, 0.185 |
| DEPTH | 0 to 100, 48 |
| FEEDBACK | -95 to 95, 58 |
| WAVE | Triangle*, Sine, Drift, Envelope |
| PHASE R | 0 to 360, 180 |
| INVERT L | Off*, On |
| INVERT R | Off*, On |
| TONE HZ | 500 to 14000, 9400 |
| DRIVE DB | -12 to 18, 1 |
| BIAS | -100 to 100, 0 |
| LOSS | 0 to 100, 12 |
| LEAK | 0 to 100, 8 |
| COMPAND | Off, Tracked*, Loose |
| WIDTH | 0 to 200, 100 |
| ZERO | Off*, On |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 50 |

### Velvet Sky 80, Stereo ensemble

[View full panel](EffectPanels.md#velvet_sky80)

**In:** In (audio), Depth (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Silk, Wide, Rush, Bloom, Twin, Trio, Strings, Drift, Halo, Air, Chamber, Still, Orbit, Focus, Swell, Hybrid* |
| RATE HZ | 0.03 to 3, 0.25 |
| DEPTH | 0 to 100, 65 |
| DELAY MS | 6 to 22, 12 |
| WANDER | 0 to 100, 22 |
| ANALOG | 0 to 100, 60 |
| DIGITAL | 0 to 100, 25 |
| PITCH | 0 to 100, 15 |
| CENTS | 0 to 24, 6 |
| DIFFUSE | 0 to 100, 25 |
| CROSS | 0 to 100, 24 |
| DRIVE DB | -12 to 18, 3 |
| BASS HZ | 40 to 400, 120 |
| AIR | 0 to 100, 50 |
| WIDTH | 0 to 200, 130 |
| PROTECT | 0 to 100, 60 |
| CENTER | Lock*, Blend, Wet |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 72 |

## Pedalboard

### Pedalboard, Dual amp sends

[View full panel](EffectPanels.md#board_split)

**In:** In (audio)<br>
**Out:** A (audio), B (audio)

| Setting | Values |
| --- | --- |
| MODE | Stereo*, Mono, L/R, Low/High, Mid/Side |
| NEXT | Auto*, Front, A In, B In, Loop A, Loop B, Out |
| SPLIT HZ | 40 to 4000, 240 |
| SEND A | 0 to 100, 100 |
| SEND B | 0 to 100, 100 |
| MIX | 0 to 100, 100 |

### Board Return, Amp mixer

[View full panel](EffectPanels.md#board_return)

**In:** A (audio), B (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Blend*, L/R, Low+High, Mid/Side, Mono |
| PHASE B | Normal*, Invert |
| WIDTH | 0 to 200, 100 |
| LEVEL DB | -30 to 6, 0 |
| MIX | 0 to 100, 50 |

## Pedalboard · 70s

### Fuzz701, Battery fuzz

[View full panel](EffectPanels.md#fuzz701)

**In:** In (audio), Fuzz (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Pair*, Triple, Diodes |
| FUZZ | 0 to 100, 38 |
| BIAS | -100 to 100, 35 |
| TONE | 0 to 100, 50 |
| SAG | 0 to 100, 38 |
| LEVEL DB | -30 to 6, -6 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Wah701, Envelope wah

[View full panel](EffectPanels.md#wah701)

**In:** In (audio), Sweep (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Opto BP*, Opto LP, Opto HP, Coil, OTA BP, OTA LP, OTA HP |
| BASE HZ | 70 to 2400, 240 |
| SENS | 0 to 100, 45 |
| SWEEP | -5 to 5, 3.8 |
| PEAK | 0 to 100, 82 |
| LFO | 0 to 10, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Boost701, Treble booster

[View full panel](EffectPanels.md#boost701)

**In:** In (audio), Boost (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Treble*, Mid, Full |
| BOOST | 0 to 100, 78 |
| PICKUP K | 1 to 25, 10 |
| HFE | 40 to 140, 80 |
| TEMP C | 5 to 50, 24 |
| LEVEL DB | -30 to 6, -2 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Fuzz702, Feedback fuzz

[View full panel](EffectPanels.md#fuzz702)

**In:** In (audio), Fuzz (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Soft*, Hot, Bright |
| FUZZ | 0 to 100, 86 |
| GUITAR | 0 to 100, 100 |
| BATTERY V | 4 to 9.6, 9 |
| TEMP C | 5 to 50, 24 |
| LEVEL DB | -30 to 6, -4 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Fuzz703, Sustain fuzz

[View full panel](EffectPanels.md#fuzz703)

**In:** In (audio), Sustain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Warm*, Hollow, IC, Deep |
| SUSTAIN | 0 to 100, 72 |
| TONE | 0 to 100, 50 |
| FLAT | 0 to 100, 0 |
| MILLER | 0 to 100, 50 |
| LEVEL DB | -30 to 6, -6.5 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Drive701, Slew distortion

[View full panel](EffectPanels.md#drive701)

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Silicon*, LED, Asym |
| DRIVE | 0 to 100, 54 |
| FILTER | 0 to 100, 35 |
| SLEW | 0.05 to 3, 0.3 |
| BASS | 0 to 100, 50 |
| LEVEL DB | -30 to 6, -5.5 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Vibe701, Lamp phaser

[View full panel](EffectPanels.md#vibe701)

**In:** In (audio), Rate (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Chorus*, Vibrato, Inverse |
| RATE HZ | 0.05 to 12, 1.85 |
| DEPTH | 0 to 100, 82 |
| BIAS | 0 to 100, 66 |
| WIDTH | 0 to 100, 42 |
| DRIVE | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Chorus701, Analog chorus

[View full panel](EffectPanels.md#chorus701)

**In:** In (audio), Rate (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Chorus*, Vibrato, Split |
| RATE HZ | 0.05 to 12, 0.76 |
| DEPTH | 0 to 100, 66 |
| DELAY MS | 3 to 12, 6.5 |
| WIDTH | 0 to 100, 56 |
| DRIVE | 0 to 100, 35 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

## Pedalboard · Modern

### Cinder X, Drive workstation

[View full panel](EffectPanels.md#cinder_x)

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Germanium, Feedback, Shunt, LED, Dual Tube*, Hybrid |
| PRE | Direct*, Treble, Mid FET |
| EQ | Reverse, Scoop, Tilt* |
| GUITAR | 5 to 100, 100 |
| PUSH | 0 to 100, 50 |
| DRIVE | 0 to 100, 60 |
| BIAS | 0 to 100, 35 |
| RAIL | 45 to 115, 100 |
| SAG | 0 to 100, 30 |
| TEMP C | 10 to 48, 25 |
| TONE | 0 to 100, 55 |
| BODY | 0 to 100, 50 |
| LEVEL DB | -30 to 12, -4.5 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Spiral D2, Dual delay

[View full panel](EffectPanels.md#spiral_d2)

**In:** In (audio), Key (audio), Balance (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| ROUTE | Parallel*, Series, Split, Ping Pong |
| A CORE | Clean, Tape*, Bucket, Prism, Reverse, Disc, Crush, Pattern |
| A SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8.*, 1/4, 1/4., 1/2 |
| A MS | 10 to 2000, 375 |
| A FEED | 0 to 100, 46 |
| A TONE | 0 to 100, 66 |
| A MOTION | 0 to 100, 32 |
| B CORE | Clean, Tape, Bucket, Prism*, Reverse, Disc, Crush, Pattern |
| B SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8, 1/4T, 1/8., 1/4*, 1/4., 1/2 |
| B MS | 10 to 2000, 500 |
| B FEED | 0 to 100, 38 |
| B TONE | 0 to 100, 72 |
| B MOTION | 0 to 100, 20 |
| BALANCE | 0 to 100, 46 |
| SHIFT | -12 to 12, 12 |
| SMEAR | 0 to 100, 18 |
| DUCK | 0 to 100, 22 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 38 |

### Fang X, Metal drive

[View full panel](EffectPanels.md#fang_x)

**In:** In (audio), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORE | Saw, Scoop*, Lead, Tight |
| GATE | Off, Soft, Fast* |
| VOICE | Open, Cab*, Dark |
| GAIN | 0 to 100, 74 |
| TIGHT | 0 to 100, 60 |
| THRESH DB | -90 to -12, -38 |
| RELEASE MS | 10 to 350, 45 |
| LOW DB | -15 to 15, 2 |
| MID HZ | 200 to 5000, 850 |
| MID DB | -15 to 15, -4 |
| HIGH DB | -15 to 15, 3 |
| PRESENCE | 0 to 100, 50 |
| LEVEL DB | -30 to 6, -5.5 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

## Voice

### Larynx P05, Vocoder

**In:** In (audio), Voice (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CARRIER | Input*, Noise, Saws |
| BANDS | 4 to 40, 20 |
| LOW HZ | 40 to 1000, 90 |
| HIGH HZ | 1000 to 16000, 9000 |
| FORMANT | -24 to 24, 0 |
| BANDWIDTH | 20 to 300, 100 |
| ATTACK | 0.1 to 100, 4 |
| RELEASE | 1 to 2000, 60 |
| DEPTH | 0 to 100, 100 |
| HISS | 0 to 100, 25 |
| NOTE | 12 to 84, 45 |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Magpie P09, Vintage vocoder

**In:** In (audio), Carrier (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Strings 10*, Pocket 20, Matrix 16, Studio 20 |
| CARRIER | External, Strings*, Saw chord, Pulse buzz, Whisper |
| FORMANT | -24 to 24, 0 |
| NOTE | 24 to 84, 48 |
| ATTACK | 0.1 to 50, 1.8 |
| RELEASE | 5 to 1500, 55 |
| SIBILANCE | 0 to 100, 40 |
| SPREAD | 0 to 100, 65 |
| ENSEMBLE | 0 to 100, 45 |
| HOLD | Off*, On |
| COLOR | Clean, Class A*, Triode, Tube Bias, Germanium |
| OUT DB | -24 to 24, 3 |
| CHORD | Carrier*, One note, Octave, Fifth, Major, Minor, Fourth, Major 7, Minor 7, Minor 9, Song |
| PATCH | Straight*, Two up, Two down, Mirror, Pairs, Halves |
| BRIGHT | 0 to 100, 50 |
| GLIDE MS | 1 to 2000, 10 |
| MIX | 0 to 100, 100 |

### Howler P10, Modular talk box

**In:** In (audio), Voice (audio), Mouth (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Stage rig*, Practice box, Harp box, Drain pipe, Bare mouth |
| DRIVER | Model*, Straight, Small horn, Big horn, Tube amp, Fuzz horn |
| TUBE | Model*, None, Vinyl hose, Rubber hose, Wide pipe, Steel pipe |
| MIC | Model*, Straight, Stage, Ribbon, Carbon, Harp |
| DRIVE DB | -12 to 36, 6 |
| TUBE CM | 10 to 400, 120 |
| MOTION | Auto*, Voice, Hand, Wave, Touch, Words |
| VOWEL A | OO*, U, OH, AW, AH, UH, AE, EH, IH, EE, ER, MM |
| VOWEL B | OO, U, OH, AW, AH*, UH, AE, EH, IH, EE, ER, MM |
| MORPH | 0 to 100, 0 |
| DEPTH | 0 to 100, 100 |
| SPEED HZ | 0.05 to 12, 2 |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8*, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| SHAPE | Sine*, Triangle, Saw up, Saw down, Square, Random, Drift |
| PHRASE | Wah*, Wah oo, Yeah, Oh yeah, Hey, My oh my, Why oh why, La, A E I O U, Mama ee ee |
| SIZE | -12 to 12, 0 |
| FOCUS | 0 to 100, 50 |
| LIPS | 0 to 100, 85 |
| CRISP | 0 to 100, 40 |
| BREATH | 0 to 100, 0 |
| NEAR | 0 to 100, 25 |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Philomel P11, Voice tuning

**In:** In (audio), Note (cv)<br>
**Out:** Out (audio), Pitch (cv)

| Setting | Values |
| --- | --- |
| FOLLOW | Own scale*, Song key, Song chords, Note jack |
| KEY | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| SCALE | Chromatic*, Major, Minor, Harm. minor, Mel. minor, Dorian, Phrygian, Lydian, Mixolydian, Major pent., Minor pent., Blues, Whole tone |
| AMOUNT | 0 to 100, 100 |
| GLIDE MS | 0 to 400, 25 |
| HUMAN | 0 to 100, 30 |
| SHIFT | -24 to 24, 0 |
| CENTS | -100 to 100, 0 |
| THROAT | -12 to 12, 0 |
| VIBRATO | 0 to 100, 0 |
| VIB HZ | 2 to 9, 5.5 |
| BREATH | 0 to 100, 100 |
| RANGE | Low, Middle*, High |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Chorale P12, Harmony singers

**In:** In (audio), Transpose (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| FOLLOW | Own scale*, Song key, Song chords |
| KEY | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| SCALE | Chromatic, Major*, Minor, Harm. minor, Mel. minor, Dorian, Phrygian, Lydian, Mixolydian, Major pent., Minor pent., Blues, Whole tone |
| LEAD | 0 to 100, 100 |
| SINGERS | 0 to 100, 80 |
| STEP 1 | -14 to 14, 2 |
| LEVEL 1 | 0 to 100, 80 |
| PAN 1 | -100 to 100, -45 |
| STEP 2 | -14 to 14, 4 |
| LEVEL 2 | 0 to 100, 70 |
| PAN 2 | -100 to 100, 45 |
| STEP 3 | -14 to 14, -3 |
| LEVEL 3 | 0 to 100, 60 |
| PAN 3 | -100 to 100, -80 |
| STEP 4 | -14 to 14, 7 |
| LEVEL 4 | 0 to 100, 0 |
| PAN 4 | -100 to 100, 80 |
| TIGHT | 0 to 100, 60 |
| HUMAN | 0 to 100, 35 |
| GLIDE MS | 0 to 400, 30 |
| THROAT | -12 to 12, 0 |
| VARIETY | 0 to 100, 40 |
| BREATH | 0 to 100, 40 |
| LOW CUT | 20 to 1000, 100 |
| RANGE | Low, Middle*, High |
| OUT DB | -24 to 24, 0 |

### Kelpie P13, Voice disguise

**In:** In (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CORDS | Clean*, Buzz, Growl, Whisper, Chip |
| TUNE | As sung, In scale, One note* |
| NOTE | 24 to 84, 45 |
| SHIFT | -36 to 36, 0 |
| KEY | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| SCALE | Chromatic, Major*, Minor, Harm. minor, Mel. minor, Dorian, Phrygian, Lydian, Mixolydian, Major pent., Minor pent., Blues, Whole tone |
| SIZE | -12 to 12, 0 |
| ROUGH | 0 to 100, 0 |
| HISS | 0 to 100, 50 |
| CRISP | 0 to 100, 40 |
| RING | 0 to 100, 0 |
| RING HZ | 10 to 2000, 60 |
| LAZY | 0 to 100, 0 |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Still D17, Voice care

**In:** In (audio)<br>
**Out:** Out (audio), Gain (cv)

| Setting | Values |
| --- | --- |
| RIDE | 0 to 100, 60 |
| GOAL DB | -36 to -6, -18 |
| ESSES | 0 to 100, 50 |
| ESS HZ | 2500 to 12000, 5500 |
| BREATHS | 0 to 100, 40 |
| POPS | 0 to 100, 50 |
| LOW CUT | 20 to 300, 70 |
| MUD DB | -12 to 0, -2 |
| NEAR DB | 0 to 12, 1.5 |
| AIR DB | 0 to 12, 2 |
| HEAR | Voice*, Taken away |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Foghorn X21, Voice from afar

**In:** In (audio), Tone (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Telephone*, Old phone, Walkie-talkie, Megaphone, AM radio, Station, Answer tape, Toy robot |
| DRIVE DB | 0 to 36, 6 |
| TONE | -100 to 100, 0 |
| CODEC | 0 to 100, 100 |
| SQUEEZE | 0 to 100, 60 |
| NOISE | 0 to 100, 30 |
| GATE | 0 to 100, 25 |
| WOBBLE | 0 to 100, 30 |
| SPACE | 0 to 100, 0 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

### Utterance P14, Talking toy

**In:** In (audio), Buzz (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SOURCE | Voice*, Alphabet, Numbers, Random, Words, Spell |
| STEP | 1/8, 1/4*, 1/2, 1/1 |
| PITCH | Voice*, Flat |
| NOTE | 28 to 76, 48 |
| SHIFT | -24 to 24, 0 |
| SPEED % | 50 to 200, 100 |
| CLOCK % | 60 to 160, 100 |
| LILT | 0 to 100, 50 |
| BEND | 0 to 100, 0 |
| SPEAKER | 0 to 100, 60 |
| OUT DB | -24 to 24, 0 |
| MIX | 0 to 100, 100 |

### Narrator P15, Spoken voice

**In:** In (audio), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| SAY | Words, Lines* |
| STEP | 1/4, 1/2, 1/1*, 2/1, 4/1 |
| SHIFT | -12 to 12, 0 |
| OUT DB | -24 to 24, 0 |

### Amethyst P08, Spectral cross

**In:** In (audio), Other (audio), Blend (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Voice*, Morph, Common, Keep, Carve, Phases |
| BLEND | 0 to 100, 100 |
| SHIFT | -24 to 24, 0 |
| WIDE HZ | 50 to 2000, 300 |
| SLOW MS | 1 to 4000, 10 |
| FLAT | 0 to 100, 100 |
| OVER DB | -60 to 0, -30 |
| OUT DB | -24 to 24, 0 |
| CV AMT | -100 to 100, 50 |
| MIX | 0 to 100, 100 |

## Whole chains

### Box Elder X16, Delay, reverb

**In:** In (audio), Cutoff (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| AGE | 0 to 100, 12 |
| FEEDBACK | 0 to 95, 10 |
| CROSSMOD | 0 to 100, 0 |
| SHIFT | 0 to 100, 0 |
| CUTOFF | 20 to 20000, 9000 |
| RESO | 0 to 100, 3 |
| SYNC | Off, 1/32, 1/16T, 1/16, 1/8T, 1/16., 1/8*, 1/4T, 1/8., 1/4, 1/4., 1/2, 1/2., 1 bar, 2 bars, 4 bars, 8 bars |
| DLY MS | 10 to 1500, 250 |
| DLY FB | 0 to 95, 30 |
| DELAY | 0 to 100, 20 |
| SIZE | 0 to 100, 50 |
| DAMP | 0 to 100, 35 |
| REVERB | 0 to 100, 8 |
| CV AMT | -100 to 100, 50 |

### Flux X14, Chorus to reverb

**In:** In (audio), Send (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CHORUS | 0 to 100, 40 |
| CH RATE | 0.05 to 4, 0.6 |
| CH DEPTH | 0 to 100, 50 |
| ECHO | 0 to 100, 30 |
| FEEDBACK | 0 to 88, 40 |
| SPREAD | 0 to 100, 0 |
| TIME | 0 to 100, 45 |
| SYNC | Off, On* |
| REVERB | 0 to 100, 35 |
| ROOM | 0 to 100, 42 |
| DAMP | 0 to 100, 58 |
| DISTORT | 0 to 100, 0 |
| DRIVE | 1 to 12, 4 |
| TONE | 0 to 100, 50 |
| CHAIN | A*, B |
| DRY | 0 to 100, 100 |
| CV AMT | -100 to 100, 50 |

## Oscillators

### Sol 01 osc, Analog

**In:** Pitch (cv), Gate (cv), FM (cv), Shape (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| MODEL | Native*, Hydra 41, Lyra 46, Mira 45, Castor 43 |
| SHAPE | 0 to 500, 100 |
| WIDTH | 5 to 95, 50 |
| DETUNE | 0 to 100, 12 |
| UNISON | 1 to 8, 2 |
| SPREAD | 0 to 100, 50 |
| RING | 0 to 100, 0 |
| FOLD | 0 to 100, 0 |

### Ion 02 osc, FM

**In:** Pitch (cv), Gate (cv), FM (cv), Index (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| ALGO | 1 to 40, 4 |
| WAVE | Sine*, Triangle, Saw, Square, Pulse, Noise, All wide, All narrow, Odd wide, Odd narrow, Res wide, Res narrow |
| MORPH | 0 to 100, 0 |
| INDEX | 0 to 200, 60 |
| FEEDBACK | 0 to 100, 0 |
| DECAY MS | 1 to 10000, 600 |
| SUSTAIN | 0 to 100, 40 |
| SKIRT | 0 to 100, 35 |
| PEAK | 0 to 100, 25 |
| RATIO 1 | 1 to 32, 2 |
| RATIO 2 | 1 to 32, 4 |
| RATIO 3 | 1 to 32, 2 |
| RATIO 4 | 1 to 32, 4 |
| RATIO 5 | 1 to 32, 2 |
| RATIO 6 | 1 to 32, 4 |
| RATIO 7 | 1 to 32, 2 |
| RATIO 8 | 1 to 32, 4 |
| RATIO 9 | 1 to 32, 2 |
| RATIO 10 | 1 to 32, 4 |
| LEVEL 1 to 4 | 0 to 100, 80 |
| LEVEL 5 to 10 | 0 to 100, 0 |

### Axis 03 osc, 3D field

**In:** Pitch (cv), Gate (cv), FM (cv), Morph (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| FIELD | Sines*, Product, Ripple, Torus, Vortex, Turbulence, Lorenz, Dipole, Folded, Chebyshev, Lattice, Chord, Shells, Gravity, Vowel, Metallic, Tension, Body edge |
| PATH | Circle*, Spiral, Lissajous, Walk, Orbit |
| RADIUS | 0 to 400, 100 |
| DEPTH | 0 to 400, 100 |
| WARP | 0 to 100, 25 |
| ROTATE | 0 to 100, 0 |
| CHAOS | 0 to 100, 0 |
| MORPH | 0 to 100, 0 |
| DENSITY | 25 to 1600, 100 |
| Z RATIO | 25 to 400, 100 |
| FOLD | 0 to 100, 0 |
| DRIVE | 25 to 400, 100 |

### Prism 04 osc, Wavetable

**In:** Pitch (cv), Gate (cv), FM (cv), Scan (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| TABLE | Sine, Triangle, Saw*, Square, Pulse, Half sine, Abs sine, Sine cube, Hollow odd, Even glass, Vocal A, Metallic, Sync saw, Reso fold, Noisy, Own |
| WARP | Off*, Bend +, Bend -, Bend +/-, Mirror, Sync, Win sync, Quantize, Fold, Formant, PD saw, PD square, PD pulse, PD reso, PD formant |
| POSITION | 0 to 100, 0 |
| AMOUNT | 0 to 100, 0 |
| UNISON | 1 to 8, 1 |
| DETUNE | 0 to 100, 12 |
| SPREAD | 0 to 100, 50 |
| SCATTER | 0 to 100, 0 |
| PHASE | 0 to 100, 0 |
| RANDOM | 0 to 100, 0 |
| BREAK | 0 to 100, 75 |

### Atlas 05 osc, Terrain

**In:** Pitch (cv), Gate (cv), FM (cv), Morph (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| PATH | Circle*, Ellipse, Lissajous, Spiral, Line, Drift |
| QUALITY | Raw, Auto*, Soft |
| X | 0 to 100, 50 |
| Y | 0 to 100, 50 |
| RADIUS X | 0 to 50, 35 |
| RADIUS Y | 0 to 50, 35 |
| ZOOM | 100 to 1600, 100 |
| ROTATE | 0 to 100, 0 |
| SIZE | 0 to 200, 100 |
| RATIO X | 1 to 32, 4 |
| RATIO Y | 1 to 32, 6 |
| SPIRAL | 0 to 100, 0 |
| DRIVE | 10 to 800, 150 |
| OFFSET | -100 to 100, 0 |
| SMOOTH | 0 to 100, 0 |
| MORPH | 0 to 100, 0 |

### Dust 06 osc, Granular

**In:** Pitch (cv), Gate (cv), FM (cv), Position (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| TRIGGER | Cloud*, Burst, Audio rate |
| WINDOW | Hann*, Triangle, Gauss, Tukey, Square, Swell, Decay |
| BODY | Off*, Glass, Metal, Wood, Plate, String, Drum, Pipe, Alien |
| POSITION | 0 to 100, 50 |
| SIZE MS | 5 to 1000, 120 |
| DENSITY | 1 to 1200, 35 |
| CLOUD | 0 to 24, 0 |
| SPRAY | 0 to 100, 18 |
| JITTER | 0 to 100, 4 |
| WIDTH | 0 to 100, 70 |
| REVERSE | 0 to 100, 0 |
| SCAN | -100 to 100, 0 |
| FREEZE | 0 to 100, 0 |
| BODY MIX | 0 to 100, 50 |
| BODY SZ | 0 to 100, 50 |
| RING | 0 to 100, 50 |
| DAMP | 0 to 100, 35 |
| BRIGHT | 0 to 100, 60 |
| SOURCE | Built in*, Own |

### Lyra 07 osc, String

**In:** Pitch (cv), Gate (cv), FM (cv), Bright (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| DECAY | 0 to 100, 60 |
| BRIGHT | 0 to 100, 50 |
| STIFF | 0 to 100, 0 |
| BURST | 0 to 100, 0 |
| PLUCK AT | 5 to 95, 30 |

### Bit 09 osc, Chip synth

**In:** Pitch (cv), Gate (cv), FM (cv), Color (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| MODEL | Bit 01*, Bit 02, Bit 03, Bit 04, Bit 05, Bit 06, Bit 07, Bit 08, Bit 09 |
| WAVE | Native*, Pulse, Triangle, Saw, Noise, Saw+Tri, Saw+Pulse, Tri+Pulse |
| DUTY | 12.5 %, 25 %, 50 %*, 75 % |
| CHORD | Off*, Major, Minor, Octave, Fifth, Major 7, Minor 7, Sus 4, Dim, Oct + 5th, Major oct, Wide |
| VOLUME | Off*, Pluck, Fade, Swell, Tremolo, Stab, Echo, Ramp |
| DUTY SEQ | Off*, PWM, Wide, Buzz, Click, Sweep |
| BEND | Off*, Drop, Rise, Dive, Bloop, Vibrato, Fall |
| SEQ HZ | 1 to 60, 15 |
| CLOCK | 1000 to 96000, 22000 |
| COLOR | 0 to 100, 35 |
| FOLD | 0 to 100, 0 |
| HEAT | -100 to 100, 0 |
| AGE | 0 to 100, 0 |
| MORPH | 0 to 100, 0 |
| SCULPT | -100 to 100, 0 |
| BITS | 4 to 12, 7 |

### Arc 10 osc, Arcade FM

**In:** Pitch (cv), Gate (cv), FM (cv), Index (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| MODEL | Arc 01*, Arc 02, Arc 03, Arc 04, Arc 05, Arc 06, Ion 07, Ion 08, Ion 09 |
| ALGO | Chain, Twin*, Stack, Slots, Branch, Root, Hybrid, Wide |
| INDEX | 0 to 14, 4 |
| FEEDBACK | 0 to 100, 0 |
| COLOR | 0 to 100, 35 |
| SPREAD | -100 to 100, 0 |
| ATTACK | 4 to 10000, 4 |
| RELEASE | 4 to 10000, 300 |
| RATIO 1 | 0 to 31, 1 |
| LEVEL 1 | 0 to 100, 85 |
| DEC MS 1 | 4 to 10000, 400 |
| SUS 1 | 0 to 100, 30 |
| RATIO 2 | 0 to 31, 1 |
| LEVEL 2 | 0 to 100, 85 |
| DEC MS 2 | 4 to 10000, 1500 |
| SUS 2 | 0 to 100, 70 |
| RATIO 3 | 0 to 31, 3 |
| LEVEL 3 | 0 to 100, 85 |
| DEC MS 3 | 4 to 10000, 400 |
| SUS 3 | 0 to 100, 30 |
| RATIO 4 | 0 to 31, 1 |
| LEVEL 4 | 0 to 100, 85 |
| DEC MS 4 | 4 to 10000, 1500 |
| SUS 4 | 0 to 100, 70 |
| RATIO 5 | 0 to 31, 1 |
| LEVEL 5 | 0 to 100, 85 |
| DEC MS 5 | 4 to 10000, 400 |
| SUS 5 | 0 to 100, 30 |
| RATIO 6 | 0 to 31, 1 |
| LEVEL 6 | 0 to 100, 85 |
| DEC MS 6 | 4 to 10000, 1500 |
| SUS 6 | 0 to 100, 70 |

### Katydid 11, Pulsar osc

**In:** Pitch (cv), Gate (cv), FM (cv), Formant (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| WAVE | Sine*, Rich, Hollow |
| WINDOW | Hann*, Gauss, Strike, Tukey |
| FORMANT | 40 to 8000, 900 |
| TRACK | 0 to 100, 0 |
| CYCLES | 1 to 8, 2 |
| GLIDE | -36 to 36, 0 |
| SECOND | 40 to 8000, 2400 |
| LEVEL 2 | 0 to 100, 0 |
| SCATTER | 0 to 100, 0 |
| SKIP | 0 to 100, 0 |
| BURSTS | 1 to 16, 1 |
| RESTS | 0 to 16, 0 |
| SPREAD | 0 to 100, 0 |

### Aspen Grove 13, Additive osc

**In:** Pitch (cv), Gate (cv), FM (cv), Morph (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| FROM | Saw*, Square, Triangle, Organ, Bright, Hollow, Vowel A, Vowel O, Glass, Metal |
| INTO | Saw, Square, Triangle, Organ*, Bright, Hollow, Vowel A, Vowel O, Glass, Metal |
| MORPH | 0 to 100, 0 |
| PARTIALS | 1 to 64, 48 |
| TILT | -100 to 100, 0 |
| EVEN | 0 to 100, 100 |
| STRETCH | -100 to 100, 0 |
| SHIFT HZ | -500 to 500, 0 |
| COMB | 0 to 100, 0 |
| TEETH | 2 to 16, 4 |
| FORMANT | 100 to 8000, 1200 |
| PEAK | 0 to 100, 0 |
| BLOOM | -100 to 100, 0 |
| SHIMMER | 0 to 100, 0 |
| SPREAD | 0 to 100, 40 |

### Opal 22, Scanned osc

**In:** Pitch (cv), Gate (cv), FM (cv), Push (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| BODY | String, Ring*, Sheet |
| PATH | Along*, And back, Leaps |
| BEGIN | Pluck*, Hammer, Wave, Rough |
| PLACE | 0 to 100, 30 |
| WIDE | 0 to 100, 25 |
| PACE HZ | 0.05 to 10, 0.6 |
| HOLD | 0 to 100, 0 |
| RING MS | 50 to 30000, 6000 |
| DULL | 0 to 100, 15 |
| WIND | 0 to 100, 10 |
| KEYS | Begin anew*, Add |
| SPREAD | 0 to 100, 15 |

### Ruby 23, Stochastic osc

**In:** Pitch (cv), Gate (cv), FM (cv), Height (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| POINTS | 2 to 24, 12 |
| LINES | Straight*, Round, Steps |
| CHANCE | Even, Cauchy*, Logistic, Cosine, Arcsine |
| WILD | 0 to 100, 60 |
| HEIGHT | 0 to 100, 8 |
| WIDTH | 0 to 100, 6 |
| ROOM | 0 to 100, 50 |
| LOOSE | 0 to 100, 0 |
| EVERY | 1 to 64, 1 |
| WALK | Once*, Twice |
| SEED | 1 to 99, 1 |
| KEYS | Begin anew*, Go on |
| SPREAD | 0 to 100, 40 |

### Tumbleweed 27, Chaos osc

**In:** Pitch (cv), Gate (cv), FM (cv), Chaos (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| BODY | Ribbon*, Spring |
| CHAOS | 0 to 100, 5 |
| LOCK | 0 to 100, 15 |
| EDGE | 0 to 100, 20 |
| SPREAD | 0 to 100, 50 |

### Lark 25, Choir voice

**In:** Pitch (cv), Gate (cv), FM (cv), Vowel (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| VOWEL | 0 to 100, 0 |
| VOICE | 0 to 100, 75 |
| HEAD | -50 to 50, 0 |
| SHARP | 0 to 100, 50 |
| BREATH | 0 to 100, 20 |
| HALO | 0 to 100, 20 |
| PRESSED | 0 to 100, 35 |
| VIBRATO | 0 to 100, 30 |
| PATH | Still*, Round, To and fro, Once |
| ONE | Ooh*, Oh, Ah, Eh, Ee |
| TWO | Ooh, Oh, Ah*, Eh, Ee |
| THREE | Ooh, Oh, Ah, Eh, Ee* |
| FOUR | Ooh, Oh*, Ah, Eh, Ee |
| HOLD MS | 20 to 8000, 600 |
| GLIDE MS | 20 to 8000, 400 |
| SPREAD | 0 to 100, 60 |

### Ammonite 26, Early osc

**In:** Pitch (cv), Gate (cv), FM (cv), Shape (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| MODEL | Diode sine*, Ramp to pulse, Sweep, Overtone, Eight-bit table |
| SHAPE | 0 to 100, 50 |

### Lyrebird 14, Complex osc

**In:** Pitch (cv), Gate (cv), FM (cv), Fold (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| MOD | Tracks*, Free |
| RATIO | -36 to 48, 12 |
| RATE HZ | 0.1 to 5000, 4 |
| WAVE | Sine*, Triangle, Saw, Square |
| FM | 0 to 100, 0 |
| AM | 0 to 100, 0 |
| STIR | 0 to 100, 0 |
| SHAPE | 0 to 100, 0 |
| FOLDER | Parallel*, Cascade, Triangle, Sine |
| FOLD | 0 to 100, 20 |
| SYMMETRY | -100 to 100, 0 |
| SYNC | Off*, Hard, Soft |
| BLEND | 0 to 100, 0 |

### Taproot 15, Subharmonic osc

**In:** Pitch (cv), Gate (cv), FM (cv), Formant (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| WAVE | Saw*, Pulse, Narrow, Triangle |
| DIV 1 | 1 to 24, 2 |
| DIV 2 | 1 to 24, 3 |
| DIV 3 | 1 to 24, 4 |
| DIV 4 | 1 to 24, 5 |
| NOTE | 0 to 100, 80 |
| LEVEL 1 | 0 to 100, 60 |
| LEVEL 2 | 0 to 100, 40 |
| LEVEL 3 to 4 | 0 to 100, 0 |
| FORMANT | 100 to 8000, 1200 |
| PEAK | 0 to 100, 30 |
| SPREAD | 0 to 100, 40 |

### Driftwood 17, Struck and bowed

**In:** Pitch (cv), Gate (cv), FM (cv), Hard (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| BODY | Wood bar*, Metal bar, Tine, Reed, Tube, Plate, Bowl, String |
| WITH | Mallet*, Bow |
| HARD | 0 to 100, 50 |
| WEIGHT | 0 to 100, 50 |
| PLACE | 0 to 100, 30 |
| RING MS | 50 to 20000, 1500 |
| DAMP | 0 to 100, 50 |
| SPLIT | 0 to 100, 0 |
| RELEASE | 4 to 10000, 200 |
| PICKUP | Air*, Magnet, Plate |
| NEAR | 0 to 100, 50 |
| ASIDE | 0 to 100, 30 |
| VELO | 0 to 100, 70 |
| SPREAD | 0 to 100, 30 |

### Gossamer 18, Modelled string

**In:** Pitch (cv), Gate (cv), FM (cv), Hard (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| WITH | Finger*, Hammer, Bow |
| HARD | 0 to 100, 50 |
| WEIGHT | 0 to 100, 50 |
| PLACE | 0 to 100, 30 |
| STRINGS | 1 to 3, 1 |
| SPLIT | 0 to 100, 20 |
| BRIDGE | 0 to 100, 30 |
| RING MS | 50 to 30000, 4000 |
| DAMP | 0 to 100, 40 |
| STIFF | 0 to 100, 20 |
| RELEASE | 4 to 10000, 150 |
| PICKUP | Bridge*, Magnet |
| NEAR | 0 to 100, 30 |
| BODY | None*, Guitar, Violin, Cello, Soundboard, Banjo |
| WOOD | 0 to 100, 50 |
| VELO | 0 to 100, 70 |
| SPREAD | 0 to 100, 30 |
| LEVEL | 0 to 200, 100 |

### Bulrush 19, Blown pipe

**In:** Pitch (cv), Gate (cv), FM (cv), Breath (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| BLOWN | Reed*, Lips, Air jet |
| BORE | Straight*, Cone |
| BREATH | 0 to 100, 50 |
| MOUTH | 0 to 100, 50 |
| AIR | 0 to 100, 20 |
| BELL | 0 to 100, 50 |
| BLARE | 0 to 100, 0 |
| ATTACK | 2 to 2000, 30 |
| RELEASE | 4 to 4000, 80 |
| SWAY | 0 to 100, 15 |
| SWAY HZ | 1 to 12, 5 |
| VELO | 0 to 100, 70 |
| LEVEL | 0 to 200, 100 |

### Chameleon 20, 18 sound engines

**In:** Pitch (cv), Gate (cv), FM (cv), Timbre (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MOD AMT | -100 to 100, 50 |
| ENGINE | Two waves*, Folded, FM, Formants, Overtones, Bent phase, Chord, Vowels, Swarm, Noise, Dust, Chaos, Bits, String, Bell, Kick, Snare, Hat |
| HARMON | 0 to 100, 30 |
| TIMBRE | 0 to 100, 50 |
| MORPH | 0 to 100, 50 |
| DECAY MS | 10 to 10000, 600 |
| SPREAD | 0 to 100, 40 |
| VELO | 0 to 100, 70 |
| LEVEL | 0 to 200, 100 |

## Filters

### Flux F01, Multimode filter

**In:** In (audio), Cutoff (cv), Pitch (cv), Side (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | LP 12, LP 24, HP 12, HP 24, Band, Notch, Peak, Low shelf, High shelf, Comb, AM, Ring, Ladder 12, Ladder 18, Ladder 24*, Mira F45, Rhea F48, Formant, Lyra I, Lyra II, Orbit I, Orbit II, Ion F47, Pollux F44, Castor F43, Pulse I, Pulse II, Castor II, Prism, Alt ladder, Warm ladder |
| QUALITY | 1x, 2x*, 4x |
| CUTOFF | 20 to 20000, 700 |
| RESO | 0 to 100, 25 |
| CV AMT | -100 to 100, 50 |
| KEY | 0 to 100, 30 |
| DRIVE | 0 to 100, 0 |
| MORPH | 0 to 100, 50 |
| SATURATE | 0 to 100, 0 |
| BASS | 0 to 100, 50 |
| MIX | 0 to 100, 100 |

### Flux F02, Hybrid filter

**In:** In (audio), Cutoff (cv), Pitch (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODEL | Bit I*, Bit II, Ladder, Mira F45, Rhea F48, Formant, Comb, Acid, Prism, Lyra I, Lyra II, Orbit I, Orbit II, Pollux F44, Castor F43, Pulse I, Pulse II, Castor II, Alt ladder, Phys ladder |
| MODE | Low*, Band, High, Low+Band, Low+High, Band+High, All |
| CUTOFF | 20 to 18000, 1200 |
| RESO | 0 to 100, 28 |
| CV AMT | -100 to 100, 50 |
| KEY | 0 to 100, 0 |
| DRIVE | 0 to 100, 20 |
| MIX | 0 to 100, 100 |

### Dragonfly F04, Six-way filter

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv), Blend (cv)<br>
**Out:** Out (audio), Low (audio), Soft (audio), Band (audio), High (audio), Notch (audio)

| Setting | Values |
| --- | --- |
| CUTOFF | 20 to 18000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 50 |
| KEY | 0 to 100, 0 |
| DRIVE | 0 to 100, 10 |
| BLEND | 0 to 100, 0 |
| SPREAD | -100 to 100, 0 |

### Tied VCF F05, Two tied filters

**In:** In (audio), Cutoff (cv), Pitch (cv), Apart (cv)<br>
**Out:** Out (audio), A (audio), B (audio)

| Setting | Values |
| --- | --- |
| CUTOFF | 20 to 18000, 700 |
| APART | -60 to 60, 24 |
| SHAPE A | 0 to 100, 67 |
| SHAPE B | 0 to 100, 0 |
| RESO A | 0 to 100, 30 |
| RESO B | 0 to 100, 30 |
| TIED | In a row*, Beside, Difference |
| CROSS | -100 to 100, 0 |
| BALANCE | -100 to 100, 0 |
| CV AMT | -100 to 100, 50 |
| KEY | 0 to 100, 0 |
| DRIVE | 0 to 100, 10 |

## Vintage circuits

### Vesta1 Drift, Fat transistor core

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv), Lin FM (audio)<br>
**Out:** Out (audio), Saw (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -11 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WAVE | Triangle, Shark, Saw*, Falling, Square, Wide, Narrow |
| LEVEL | 0 to 100, 100 |
| ROUND | 0 to 100, 0 |
| PWM AMT | -100 to 100, 50 |
| AGE | 0 to 100, 40 |
| LIN AMT | 0 to 100, 0 |
| SYNC | Off, Hard*, Soft |

### Vesta1 VCO, Pure discrete core

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv), Lin FM (audio), Start (cv)<br>
**Out:** Out (audio), Sine (audio), Triangle (audio), Saw (audio), Pulse (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -11 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SINE | 0 to 100, 100 |
| TRIANGLE | 0 to 100, 0 |
| SAW | 0 to 100, 0 |
| PULSE | 0 to 100, 0 |
| START AT | 0 to 99, 0 |
| AGE | 0 to 100, 25 |
| LIN AMT | 0 to 100, 0 |
| SYNC | Off, Hard*, Soft |

### Castor 43 VCO, Bright ramp core

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv), Lin FM (audio)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Triangle (audio), Sub (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SAW | 0 to 100, 100 |
| PULSE | 0 to 100, 0 |
| TRIANGLE | 0 to 100, 0 |
| SUB | 0 to 100, 0 |
| SUB TYPE | 1 oct*, 2 oct, 2 oct 25% |
| AGE | 0 to 100, 25 |
| LIN AMT | 0 to 100, 0 |
| SYNC | Off, Hard*, Soft, Turn |

### Pollux 44 VCO, Raw saw core

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv), Lin FM (audio)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Triangle (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SAW | 0 to 100, 100 |
| PULSE | 0 to 100, 0 |
| TRIANGLE | 0 to 100, 0 |
| AGE | 0 to 100, 40 |
| LIN AMT | 0 to 100, 0 |
| SYNC | Off, Hard*, Soft |

### Mira 45 VCO, Gliding transistors

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv), Lin FM (audio), Shape (cv)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Triangle (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SHAPE | 0 to 200, 100 |
| SHAPE AMT | -100 to 100, 50 |
| LEVEL | 0 to 100, 100 |
| SUB | 0 to 100, 0 |
| AGE | 0 to 100, 25 |
| LIN AMT | 0 to 100, 0 |
| SYNC | Off, Hard*, Soft, Turn |

### Pluto1 DCO, Steady clocked DCO

[View full panel](RackPanels.md#pluto1)

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Sub (audio)

| Setting | Values |
| --- | --- |
| RANGE | 16', 8'*, 4' |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SAW | 0 to 100, 80 |
| PULSE | 0 to 100, 0 |
| SUB | 0 to 100, 40 |
| NOISE | 0 to 100, 0 |

### Pluto1 Acid, Rubbery transistors

[View full panel](RackPanels.md#pluto1)

**In:** Pitch (cv), FM (cv)<br>
**Out:** Out (audio), Saw (audio), Square (audio)

| Setting | Values |
| --- | --- |
| WAVE | Saw*, Square |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| AGE | 0 to 100, 25 |

### Rhea 48 VCO, Gritty transistors

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Triangle (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SAW | 0 to 100, 100 |
| PULSE | 0 to 100, 0 |
| TRIANGLE | 0 to 100, 0 |
| CURVE | 0 to 100, 15 |
| AGE | 0 to 100, 40 |

### Nix 49, Glassy voice IC

**In:** Pitch (cv), FM (cv), PWM (cv), Cutoff (cv), Volume (cv), In (audio)<br>
**Out:** Out (audio), Osc (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| WAVE | Triangle, Both, Saw*, Off |
| PULSE | 0 to 100, 0 |
| BALANCE | -100 to 100, -100 |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| OSC FM | 0 to 200, 0 |
| LEVEL | 0 to 400, 100 |
| AGE | 0 to 100, 25 |

### Vesta1 Ladder, Fat transistor ladder

[View full panel](RackPanels.md#vesta1-orbit)

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| MODE | LP 24*, LP 18, LP 12, LP 6 |
| BASS | 0 to 100, 0 |
| AGE | 0 to 100, 0 |

### Vesta1 VCF, Deep dual ladder

[View full panel](RackPanels.md#vesta1-orbit)

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv), Width (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Low pass*, High pass, Band pass, Band reject |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| WIDTH | 0 to 8, 2 |
| WIDTH CV | -100 to 100, 50 |
| AGE | 0 to 100, 25 |

### Pollux F44, Open four-pole

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | LP 24*, LP 18, LP 12, LP 6, BP 12, HP 24 |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| BASS | 0 to 100, 0 |
| AGE | 0 to 100, 25 |

### Castor F43, Smooth four-pole

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | LP 24*, LP 18, LP 12, LP 6, BP 12, HP 24 |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| BASS | 0 to 100, 0 |
| AGE | 0 to 100, 25 |

### Mira F45, Airy OTA filter

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv), Morph (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio)

| Setting | Values |
| --- | --- |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| MORPH | 0 to 100, 0 |
| BAND | 0 to 100, 0 |
| AGE | 0 to 100, 25 |

### Mira F49, Shifting pole mix

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | LP 6, LP 12, LP 18, LP 24*, HP 6, HP 12, HP 18, BP 12, BP 24, HP12+LP6, HP18+LP6, Notch, Phase, Notch+LP6, Phase+LP6 |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| BASS | 0 to 100, 0 |
| AGE | 0 to 100, 25 |

### Pluto1 OTA, Silky OTA

[View full panel](RackPanels.md#pluto1)

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | LP 24*, LP 12, BP 12, HP 24 |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| CHARACTER | 0 to 100, 0 |
| SPREAD | 0 to 100, 0 |
| CAP BP | -2000 to 2000, 1250 |
| DIV BP | -2500 to 2500, -937 |
| SEED | 0 to 65535, 7 |

### Pluto1 Diode, Squelchy diodes

[View full panel](RackPanels.md#pluto1)

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |

### Rhea F48, Sharp two-pole

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Low pass*, High pass |
| CIRCUIT | Diode*, OTA |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |

### Pluto1 ADSR

[View full panel](RackPanels.md#pluto1)

**In:** Gate (cv), Velo (cv)<br>
**Out:** Env (cv), Inverse (cv)

| Setting | Values |
| --- | --- |
| ATTACK | 1 to 10000, 3 |
| DECAY | 1 to 10000, 400 |
| SUSTAIN | 0 to 100, 50 |
| RELEASE | 1 to 10000, 250 |
| VELO | 0 to 100, 0 |

### Castor A43, Snappy ADSR

**In:** Gate (cv), Trigger (cv), Velo (cv), Time (cv), Pitch (cv)<br>
**Out:** Env (cv), Inverse (cv)

| Setting | Values |
| --- | --- |
| ATTACK | 1 to 20000, 3 |
| DECAY | 1 to 20000, 500 |
| SUSTAIN | 0 to 100, 50 |
| RELEASE | 1 to 20000, 300 |
| VELO | 0 to 100, 0 |
| KEY | 0 to 100, 0 |
| TIME AMT | -100 to 100, 50 |
| AGE | 0 to 100, 25 |

### Vesta1 Env, Soft looping EG

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Gate (cv), Trigger (cv), Velo (cv), Time (cv), Pitch (cv)<br>
**Out:** Env (cv), Inverse (cv)

| Setting | Values |
| --- | --- |
| DELAY | 1 to 10000, 1 |
| ATTACK | 1 to 20000, 4 |
| HOLD | 1 to 10000, 1 |
| DECAY | 1 to 20000, 600 |
| SUSTAIN | 0 to 100, 50 |
| RELEASE | 1 to 20000, 300 |
| LOOP | Off*, While held, Always |
| VELO | 0 to 100, 0 |
| KEY | 0 to 100, 0 |
| TIME AMT | -100 to 100, 50 |
| AGE | 0 to 100, 25 |

### Swoop A50, Dip envelope

**In:** Gate (cv), Velo (cv)<br>
**Out:** Env (cv)

| Setting | Values |
| --- | --- |
| ATTACK | 1 to 20000, 40 |
| DECAY | 1 to 20000, 900 |
| RELEASE | 1 to 20000, 700 |
| DIP | 0 to 100, 30 |
| PEAK | 0 to 100, 60 |
| VELO | 0 to 100, 30 |

### Pluto1 Amp, Punchy amplifier

[View full panel](RackPanels.md#pluto1)

**In:** In (audio), CV (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LEVEL | 0 to 400, 100 |
| CV AMT | 0 to 100, 100 |
| VELO | 0 to 100, 60 |
| DRIVE DB | -24 to 24, 0 |

### Castor A44, Clean stereo VCA

**In:** In (audio), CV (cv), Velo (cv), Pan (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LEVEL | 0 to 400, 100 |
| CV AMT | 0 to 100, 100 |
| VELO | 0 to 100, 60 |
| DRIVE DB | -24 to 24, 0 |
| LAW | Linear*, Decibels |
| PAN | -100 to 100, 0 |
| PAN AMT | -100 to 100, 50 |

### Phase A45, Voice modulation

**In:** Env (cv), Osc B (audio), Aux (cv), Depth (cv)<br>
**Out:** Freq (cv), Width (cv), Filter (cv)

| Setting | Values |
| --- | --- |
| ENV | -100 to 100, 50 |
| OSC B | -100 to 100, 25 |
| AUX | -100 to 100, 100 |
| FREQ | -60 to 60, 24 |
| WIDTH | -100 to 100, 0 |
| FILTER | -100 to 100, 0 |

### Vector mixer, Four sounds and a stick

**In:** A (audio), B (audio), C (audio), D (audio), X (cv), Y (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| X | -100 to 100, 0 |
| Y | -100 to 100, 0 |
| X AMT | -100 to 100, 100 |
| Y AMT | -100 to 100, 100 |
| VECTOR | 0 to 100, 100 |
| A | 0 to 100, 100 |
| B | 0 to 100, 100 |
| C | 0 to 100, 100 |
| D | 0 to 100, 100 |
| LAW | Linear, Even power* |

### Vector path, Moves the stick

**In:** Gate (cv), Time (cv)<br>
**Out:** X (cv), Y (cv)

| Setting | Values |
| --- | --- |
| X 0 | -100 to 100, -100 |
| Y 0 | -100 to 100, 0 |
| TIME 0 | 1 to 30000, 1 |
| X 1 | -100 to 100, 0 |
| Y 1 | -100 to 100, 100 |
| TIME 1 | 1 to 30000, 600 |
| X 2 | -100 to 100, 100 |
| Y 2 | -100 to 100, 0 |
| TIME 2 | 1 to 30000, 900 |
| X 3 | -100 to 100, 0 |
| Y 3 | -100 to 100, -100 |
| TIME 3 | 1 to 30000, 1400 |
| X 4 | -100 to 100, 0 |
| Y 4 | -100 to 100, 0 |
| TIME 4 | 1 to 30000, 800 |
| LOOP | Off*, 3 → 0, 3 → 1, 3 → 2, 0 ←→ 3, 1 ←→ 3, 2 ←→ 3 |
| SPEED % | 10 to 1000, 100 |
| TIME AMT | -100 to 100, 50 |

### Noise + S&H

**In:** In (audio), Clock (cv)<br>
**Out:** White (audio), Pink (audio), Held (cv)

| Setting | Values |
| --- | --- |
| RATE HZ | 0.05 to 50, 5 |
| SLEW | 0 to 100, 0 |

### Ring mod

**In:** X (audio), Y (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| DRIVE DB | -24 to 24, 0 |
| LEAK | 0 to 100, 5 |

### Vesta1 Triad, Three pitches + PWM

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Pitch (cv), Bend (cv), Spread (cv), PWM (cv)<br>
**Out:** A (cv), B (cv), C (cv), Width (cv)

| Setting | Values |
| --- | --- |
| B TUNE | -24 to 24, 0 |
| C TUNE | -24 to 24, 0 |
| DETUNE | 0 to 50, 6 |
| BEND | -24 to 24, 2 |
| PWM AMT | -100 to 100, 100 |
| WIDTH | -100 to 100, 0 |

### Vesta1 Mix, Four into saturation

[View full panel](RackPanels.md#vesta1-orbit)

**In:** A (audio), B (audio), C (audio), D (audio), Drive (cv)<br>
**Out:** Out (audio), Inverse (audio), Clean (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 50 |
| B | 0 to 100, 50 |
| C | 0 to 100, 50 |
| D | 0 to 100, 50 |
| DRIVE DB | 0 to 24, 3 |
| BIAS | -100 to 100, 0 |
| LEVEL | 0 to 100, 70 |

### Vesta1 VCA, Linear + exponential VCA

[View full panel](RackPanels.md#vesta1-orbit)

**In:** A (audio), B (audio), Lin (cv), Exp (cv), Velo (cv), Pan (cv)<br>
**Out:** Out (audio), Linear (audio), Curve (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 65 |
| B | 0 to 100, 0 |
| VELO | 0 to 100, 0 |
| PAN | -100 to 100, 0 |
| PAN AMT | 0 to 100, 100 |

### Zorya F51, Howling op-amp

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Low pass*, Band pass, High pass, Low + high |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| AGE | 0 to 100, 25 |

### Mimosa F52, Dirty logic gates

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Low pass*, Band pass, High pass, Low + high |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| AGE | 0 to 100, 25 |

### Nunki F53, Vocal diode bridge

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| MODE | Low pass*, Band pass, High pass, Low + high |
| CUTOFF | 20 to 20000, 900 |
| RESO | 0 to 100, 30 |
| CV AMT | -100 to 100, 40 |
| KEY | 0 to 100, 30 |
| DRIVE DB | -24 to 24, 0 |
| AGE | 0 to 100, 25 |

### Kraz 54 osc, Buzzing gas tubes

**In:** Pitch (cv), Sync (audio), FM (cv), Lock (cv)<br>
**Out:** Out (audio), Master (audio), Tube 1 (audio), Tube 2 (audio)

| Setting | Values |
| --- | --- |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| MASTER | 0 to 100, 50 |
| DIVIDE 1 | 1 to 24, 2 |
| LEVEL 1 | 0 to 100, 60 |
| DIVIDE 2 | 1 to 24, 3 |
| LEVEL 2 | 0 to 100, 40 |
| LOCK | 0 to 100, 50 |
| CURVE | 0 to 100, 30 |
| HAZE | 0 to 100, 10 |

### Pluto1 VCO, Six oscillator cores

[View full panel](RackPanels.md#pluto1)

**In:** Pitch (cv), Sync (audio), FM (cv), PWM (cv), Cross (audio)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Triangle (audio), Sub (audio)

| Setting | Values |
| --- | --- |
| MODEL | Glass, Wire*, Reed, Weight, Ember, Flick |
| OCTAVE | -4 to 4, 0 |
| TUNE | -12 to 12, 0 |
| FINE | -100 to 100, 0 |
| FM AMT | 0 to 100, 0 |
| WIDTH | 5 to 95, 50 |
| PWM AMT | -100 to 100, 50 |
| SAW | 0 to 100, 65 |
| PULSE | 0 to 100, 35 |
| TRIANGLE | 0 to 100, 0 |
| SUB | 0 to 100, 25 |
| SUB TYPE | -1 oct*, -2 oct, -2 narrow |
| COLOR | 0 to 100, 45 |
| AGE | 0 to 100, 20 |
| CROSS | 0 to 100, 0 |
| SYNC | Off*, Hard, Soft |
| LEVEL | 0 to 100, 72 |

### Pluto1 VCF, Diode and OTA

[View full panel](RackPanels.md#pluto1)

**In:** In (audio), Cutoff (cv), Pitch (cv), Reso (cv), Band (cv)<br>
**Out:** Out (audio), Low (audio), High (audio), Band (audio)

| Setting | Values |
| --- | --- |
| MODEL | Glass, Wire*, Reed, Weight, Ember, Flick |
| CUTOFF | 20 to 20000, 780 |
| RESO | 0 to 100, 32 |
| CV AMT | -100 to 100, 42 |
| KEY | 0 to 100, 45 |
| DRIVE DB | -18 to 24, 3 |
| HP HZ | 10 to 9000, 28 |
| BAND HZ | 60 to 12000, 1200 |
| BAND Q | 0 to 100, 54 |
| BAND MIX | 0 to 100, 0 |
| MODE | Low*, High, Band, Series |
| SLOPE | 24 dB*, 12 dB |
| TOLERANCE | 0 to 100, 25 |
| OUT DB | -24 to 12, 0 |

### Pales3 Tide, Dual oscillator

[View full panel](RackPanels.md#pales3)

**In:** Pitch (cv), A FM (cv), B FM (cv), A Shape (cv), B Shape (cv)<br>
**Out:** Out (audio), A (audio), B (audio)

| Setting | Values |
| --- | --- |
| A Tune | -36 to 36, 0 |
| A Fine | -100 to 100, 0 |
| A Shape | 0 to 100, 45 |
| A FM | -100 to 100, 20 |
| A Level | 0 to 100, 55 |
| B Tune | -36 to 36, 0 |
| B Fine | -100 to 100, 0 |
| B Shape | 0 to 100, 45 |
| B FM | -100 to 100, 20 |
| B Level | 0 to 100, 55 |

### Pales3 Rise, Quad functions

[View full panel](RackPanels.md#pales3)

**In:** A (cv), B (cv), C (cv), D (cv), Time (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv), End A (cv), End B (cv), End C (cv), End D (cv), Max AB (cv), Max CD (cv)

| Setting | Values |
| --- | --- |
| A Rise | 1 to 12000, 5 |
| A Fall | 2 to 20000, 500 |
| A Mode | Pulse*, Cycle, Hold |
| B Rise | 1 to 12000, 5 |
| B Fall | 2 to 20000, 500 |
| B Mode | Pulse*, Cycle, Hold |
| C Rise | 1 to 12000, 5 |
| C Fall | 2 to 20000, 500 |
| C Mode | Pulse*, Cycle, Hold |
| D Rise | 1 to 12000, 5 |
| D Fall | 2 to 20000, 500 |
| D Mode | Pulse*, Cycle, Hold |
| Pairs | Free*, AB, CD, Both |
| Curve | -100 to 100, 36 |

### Pales3 Glow, Quad low-pass gate

[View full panel](RackPanels.md#pales3)

**In:** A (audio), B (audio), C (audio), D (audio), CV A (cv), CV B (cv), CV C (cv), CV D (cv)<br>
**Out:** Out (audio), A (audio), B (audio), C (audio), D (audio)

| Setting | Values |
| --- | --- |
| A Open | 0 to 100, 0 |
| A Depth | 0 to 100, 90 |
| A Mode | Both*, Filter, Amp |
| B Open | 0 to 100, 0 |
| B Depth | 0 to 100, 90 |
| B Mode | Both*, Filter, Amp |
| C Open | 0 to 100, 0 |
| C Depth | 0 to 100, 90 |
| C Mode | Both*, Filter, Amp |
| D Open | 0 to 100, 0 |
| D Depth | 0 to 100, 90 |
| D Mode | Both*, Filter, Amp |
| Decay | 20 to 4000, 290 |
| Reso | 0 to 100, 12 |
| Cell | Light*, Diode |

### Pales3 Kite, Dual CV processor

[View full panel](RackPanels.md#pales3)

**In:** A X (cv), A Y (cv), A Z (cv), A Fade (cv), B X (cv), B Y (cv), B Z (cv), B Fade (cv)<br>
**Out:** A (cv), B (cv), Sum (cv)

| Setting | Values |
| --- | --- |
| A Gain | -100 to 100, 50 |
| A Fade | 0 to 100, 50 |
| A Bias | -100 to 100, 0 |
| B Gain | -100 to 100, 50 |
| B Fade | 0 to 100, 50 |
| B Bias | -100 to 100, 0 |

### Pales3 Dune, Five-stage sequencer

[View full panel](RackPanels.md#pales3)

**In:** Run (cv), Clock (cv), Reset (cv)<br>
**Out:** A (cv), B (cv), C (cv), Gate (cv), End (cv), 1 (cv), 2 (cv), 3 (cv), 4 (cv), 5 (cv)

| Setting | Values |
| --- | --- |
| A1 to 5 | -100 to 100, 0 |
| B1 to 5 | -100 to 100, 0 |
| C1 to 5 | -100 to 100, 0 |
| Rate | 1/2, 1/4, 1/8*, 1/16, 1/32 |
| Steps | 1 to 5, 5 |
| Width | 0 to 100, 45 |
| Mode | Loop*, Once |

### Pales3 Orbit, Spatial mixer

[View full panel](RackPanels.md#pales3)

**In:** A (audio), B (audio), C (audio), D (audio), Pan (cv), Depth (cv)<br>
**Out:** Out (audio), Front (audio), Rear (audio), Send (audio)

| Setting | Values |
| --- | --- |
| A Level | 0 to 100, 48 |
| A Pan | -100 to 100, 0 |
| A Rear | 0 to 100, 0 |
| A Send | 0 to 100, 0 |
| B Level | 0 to 100, 48 |
| B Pan | -100 to 100, 0 |
| B Rear | 0 to 100, 0 |
| B Send | 0 to 100, 0 |
| C Level | 0 to 100, 48 |
| C Pan | -100 to 100, 0 |
| C Rear | 0 to 100, 0 |
| C Send | 0 to 100, 0 |
| D Level | 0 to 100, 48 |
| D Pan | -100 to 100, 0 |
| D Rear | 0 to 100, 0 |
| D Send | 0 to 100, 0 |
| Spin | -100 to 100, 50 |
| Master | 0 to 100, 75 |

### Pales3 Trace, Triple follower

[View full panel](RackPanels.md#pales3)

**In:** A (audio), B (audio), C (audio)<br>
**Out:** A (cv), B (cv), C (cv), Gate A (cv), Gate B (cv), Gate C (cv)

| Setting | Values |
| --- | --- |
| A Rise | 1 to 500, 3 |
| A Fall | 5 to 4000, 180 |
| A Gain | -24 to 36, 6 |
| A Trip | 0 to 100, 28 |
| B Rise | 1 to 500, 3 |
| B Fall | 5 to 4000, 180 |
| B Gain | -24 to 36, 6 |
| B Trip | 0 to 100, 28 |
| C Rise | 1 to 500, 3 |
| C Fall | 5 to 4000, 180 |
| C Gain | -24 to 36, 6 |
| C Trip | 0 to 100, 28 |

### Pales3 Mirage, Balanced modulator

[View full panel](RackPanels.md#pales3)

**In:** In (audio), Carrier (audio), Shift (cv), Balance (cv)<br>
**Out:** Out (audio), Ring (audio), Upper (audio), Lower (audio)

| Setting | Values |
| --- | --- |
| Shift Hz | -2000 to 2000, 83 |
| CV Amt | -100 to 100, 25 |
| Mode | Ring*, Upper, Lower |
| Mix | 0 to 100, 70 |
| Level | 0 to 100, 80 |

### Pales3 Prism, Spectral processor

[View full panel](RackPanels.md#pales3)

**In:** In (audio), Key (audio), Scan (cv), Width (cv)<br>
**Out:** Out (audio), Odd (audio), Even (audio), Low (cv), High (cv)

| Setting | Values |
| --- | --- |
| 50 | 0 to 100, 65 |
| 80 | 0 to 100, 65 |
| 125 | 0 to 100, 65 |
| 185 | 0 to 100, 65 |
| 275 | 0 to 100, 65 |
| 400 | 0 to 100, 65 |
| 575 | 0 to 100, 65 |
| 800 | 0 to 100, 65 |
| 1.1K | 0 to 100, 65 |
| 1.5K | 0 to 100, 65 |
| 2.1K | 0 to 100, 65 |
| 3K | 0 to 100, 65 |
| 4.3K | 0 to 100, 65 |
| 6.3K | 0 to 100, 65 |
| 9K | 0 to 100, 65 |
| 13K | 0 to 100, 65 |
| Scan | 0 to 100, 45 |
| Width | 0 to 100, 65 |
| Focus | 0 to 100, 0 |
| Transfer | 0 to 100, 0 |
| Decay | 5 to 2000, 130 |
| Mix | 0 to 100, 65 |

### Cardea6, Twin analog systems

[View full panel](RackPanels.md#cardea6)

**In:** Pitch (cv), Gate (cv), Velo (cv), Wheel (cv), Press (cv), Ext (audio), B FM (cv), PWM (cv), Sweep (cv), Q (cv), Clock (cv), Trigger (cv)<br>
**Out:** Out (audio), A (audio), B (audio), C (audio), Ring (audio), Filter (audio), Env (cv), LFO (cv), Hold (cv), Amp (cv)

| Setting | Values |
| --- | --- |
| SYSTEM | Matrix*, Wire |
| A TUNE | -36 to 36, 0 |
| A FINE | -100 to 100, 0 |
| A WAVE | Saw*, Pulse, Tri, Sine, Stack |
| A WIDTH | 5 to 95, 43 |
| A LEVEL | 0 to 100, 65 |
| B TUNE | -36 to 36, 0 |
| B FINE | -100 to 100, 7 |
| B WAVE | Saw, Pulse*, Tri, Sine, Stack |
| B WIDTH | 5 to 95, 43 |
| B LEVEL | 0 to 100, 46 |
| C TUNE | -36 to 36, -12 |
| C FINE | -100 to 100, -5 |
| C WAVE | Saw, Pulse, Tri*, Sine, Stack |
| C WIDTH | 5 to 95, 43 |
| C LEVEL | 0 to 100, 48 |
| RING | 0 to 100, 13 |
| NOISE | 0 to 100, 3 |
| EXT | 0 to 100, 52 |
| DRIVE | 0 to 100, 31 |
| FM | 0 to 100, 5 |
| CUTOFF | 20 to 20000, 530 |
| RESO | 0 to 100, 43 |
| TRACK | -100 to 100, 55 |
| ENV AMT | -100 to 100, 46 |
| 1047 | Low*, Band, High, Notch |
| 2600 VCF | Amber*, Silver |
| PING | 0 to 100, 18 |
| END Q | 0 to 100, 17 |
| DRIFT | 0 to 100, 24 |
| TOLERANCE | 0 to 100, 34 |
| F ATK | 1 to 15000, 12 |
| F DEC | 1 to 15000, 770 |
| F SUS | 0 to 100, 35 |
| F REL | 1 to 15000, 530 |
| V ATK | 1 to 15000, 6 |
| V DEC | 1 to 15000, 560 |
| V SUS | 0 to 100, 78 |
| V REL | 1 to 15000, 475 |
| LFO mHz | 30 to 20000, 540 |
| S/H mHz | 50 to 40000, 3250 |
| S/H LAG | 1 to 2000, 104 |
| WHEEL | 0 to 100, 47 |
| PRESS | 0 to 100, 45 |
| B FM SRC | Off, LFO*, S/H, Env, Wheel, Press, VCO C |
| PWM SRC | Off, LFO*, S/H, Env, Wheel, Press, VCO C |
| SWEEP SRC | Off, LFO, S/H*, Env, Wheel, Press, VCO C |
| Q MOD SRC | Off, LFO, S/H, Env*, Wheel, Press, VCO C |
| B FM AMT | -100 to 100, 2 |
| PWM AMT | -100 to 100, 41 |
| SWEEP AMT | -100 to 100, 19 |
| Q MOD AMT | -100 to 100, 15 |
| VELOCITY | 0 to 100, 65 |
| OUTPUT | 0 to 100, 66 |
| SYNC | Free*, B to A |
| BLEED | 0 to 100, 12 |

### Fons4, Pin matrix synth

[View full panel](RackPanels.md#fons4)

**In:** Pitch (cv), Gate (cv), Velo (cv), In 1 (audio), In 2 (audio), Strike (cv), Press (cv)<br>
**Out:** Out (audio), Ch 1 (audio), Ch 2 (audio), Filter (audio), Ring (audio), Trap (cv)

| Setting | Values |
| --- | --- |
| 1 TUNE | -108 to 60, 0 |
| 1 SHAPE | 0 to 100, 48 |
| 1 SINE | 0 to 100, 65 |
| 1 SAW | 0 to 100, 39 |
| 2 TUNE | -108 to 60, 0 |
| 2 SHAPE | 0 to 100, 50 |
| 2 PULSE | 0 to 100, 24 |
| 2 TRI | 0 to 100, 48 |
| 3 TUNE | -108 to 60, -72 |
| 3 SHAPE | 0 to 100, 40 |
| 3 PULSE | 0 to 100, 40 |
| 3 TRI | 0 to 100, 60 |
| RING | 0 to 100, 64 |
| FREQ | 15 to 19000, 740 |
| RESPONSE | 0 to 100, 51 |
| FILTER | 0 to 100, 76 |
| ATTACK | 3 to 15000, 22 |
| ON | 3 to 15000, 290 |
| DECAY | 3 to 15000, 412 |
| OFF | 3 to 15000, 450 |
| MIX | 0 to 100, 87 |
| REVERB | 0 to 100, 22 |
| TRAPEZOID | 0 to 100, 83 |
| SIGNAL | 0 to 100, 85 |
| COLOUR | -100 to 100, 0 |
| NOISE | 0 to 100, 23 |
| INPUT1 | 0 to 100, 100 |
| INPUT2 | 0 to 100, 62 |
| TONE1 to 2 | -100 to 100, 0 |
| LEVEL1 | 0 to 100, 65 |
| PAN1 | -100 to 100, -72 |
| PAN2 | -100 to 100, 72 |
| LEVEL2 | 0 to 100, 65 |
| X | -100 to 100, 0 |
| Y | -100 to 100, 0 |
| X RANGE | 0 to 100, 61 |
| Y RANGE | 0 to 100, 52 |
| FINE1 | -100 to 100, 0 |
| FINE2 | -100 to 100, 6 |
| FINE3 | -100 to 100, 0 |
| DRIFT | 0 to 100, 26 |
| BLEED | 0 to 100, 0 |
| DRIVE | 0 to 100, 18 |
| CYCLE | Gate*, Once, Loop |
| PIN | White*, Green, Red, Erase |
| METER | Signal*, Control |
| MANUAL | Up*, Down |

### Consus7 Random, Random signal generator

[View full panel](RackPanels.md#consus7)

**Out:** White (audio), Pink (audio), Infra (cv)

| Setting | Values |
| --- | --- |
| White | 0 to 100, 60 |
| Pink | 0 to 100, 64 |
| Infra | 0 to 100, 35 |

### Consus7 VCO, Voltage controlled oscillator

[View full panel](RackPanels.md#consus7)

**In:** Pitch (cv), Volt (cv), PWM (cv), Lock (audio)<br>
**Out:** Sine (audio), Tri (audio), Saw (audio), Pulse (audio)

| Setting | Values |
| --- | --- |
| Range | Low, 125, 250*, 500, 1K, 2K |
| Freq | -100 to 100, 0 |
| Span | 2oct*, 10oct |
| Width | 3 to 97, 45 |
| Core | A-B*, D |
| Fine | -100 to 100, 79 |

### Consus7 VCA, Dual amplifier

[View full panel](RackPanels.md#consus7)

**In:** A (audio), CV1 (cv), B (audio), CV2 (cv)<br>
**Out:** Out (audio), A (audio), B (audio)

| Setting | Values |
| --- | --- |
| Level A | 0 to 100, 76 |
| Level B | 0 to 100, 62 |

### Consus7 Ring, Dual ring modulator

[View full panel](RackPanels.md#consus7)

**In:** X1 (audio), Y1 (audio), X2 (audio), Y2 (audio)<br>
**Out:** A (audio), B (audio)

| Setting | Values |
| --- | --- |
| Level A | 0 to 100, 75 |
| Level B | 0 to 100, 75 |
| Leak | 0 to 100, 4 |

### Consus7 LPF, Voltage controlled low pass

[View full panel](RackPanels.md#consus7)

**In:** In (audio), Volt (cv), Res (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Freq | 40 to 20000, 610 |
| Reso | 0 to 100, 45 |

### Consus7 Formant, Variable formant filter

[View full panel](RackPanels.md#consus7)

**In:** In (audio), Sweep (cv)<br>
**Out:** Out (audio), I (audio), II (audio), III (audio)

| Setting | Values |
| --- | --- |
| Freq 1 | 50 to 16000, 640 |
| Q 1 | 0 to 100, 47 |
| Gain 1 | 0 to 100, 66 |
| Freq 2 | 50 to 16000, 1260 |
| Q 2 | 0 to 100, 47 |
| Gain 2 | 0 to 100, 66 |
| Freq 3 | 50 to 16000, 2920 |
| Q 3 | 0 to 100, 47 |
| Gain 3 | 0 to 100, 66 |

### Consus7 Stage, Analog sequencer

[View full panel](RackPanels.md#consus7)

**In:** Run (cv), Clock (cv), Reset (cv), Rate (cv)<br>
**Out:** Value (cv), Gate (cv), Step (cv)

| Setting | Values |
| --- | --- |
| Rate | 50 to 30000, 2400 |
| Depth | -100 to 100, 42 |
| V1 | -100 to 100, 0 |
| S1 | Skip, Run*, Stop |
| V2 | -100 to 100, 0 |
| S2 | Skip, Run*, Stop |
| V3 | -100 to 100, 0 |
| S3 | Skip, Run*, Stop |
| V4 | -100 to 100, 0 |
| S4 | Skip, Run*, Stop |
| V5 | -100 to 100, 0 |
| S5 | Skip, Run*, Stop |
| V6 | -100 to 100, 0 |
| S6 | Skip, Run*, Stop |
| V7 | -100 to 100, 0 |
| S7 | Skip, Run*, Stop |
| V8 | -100 to 100, 0 |
| S8 | Skip, Run*, Stop |
| V9 | -100 to 100, 0 |
| S9 | Skip, Run*, Stop |
| V10 | -100 to 100, 0 |
| S10 | Skip, Run*, Stop |
| V11 | -100 to 100, 0 |
| S11 | Skip, Run*, Stop |
| V12 | -100 to 100, 0 |
| S12 | Skip, Run*, Stop |
| V13 | -100 to 100, 0 |
| S13 | Skip, Run*, Stop |
| V14 | -100 to 100, 0 |
| S14 | Skip, Run*, Stop |
| V15 | -100 to 100, 0 |
| S15 | Skip, Run*, Stop |
| V16 | -100 to 100, 0 |
| S16 | Skip, Run*, Stop |

### Consus7 Contour, Dual delayed envelope

[View full panel](RackPanels.md#consus7)

**In:** Gate1 (cv), Gate2 (cv)<br>
**Out:** A (cv), B (cv)

| Setting | Values |
| --- | --- |
| Delay A | 0 to 4000, 0 |
| Atk A | 1 to 16000, 9 |
| Dcy A | 1 to 16000, 510 |
| Sus A | 0 to 100, 78 |
| Rel A | 1 to 16000, 385 |
| Gate A | Auto*, Hold |
| Delay B | 0 to 4000, 0 |
| Atk B | 1 to 16000, 38 |
| Dcy B | 1 to 16000, 510 |
| Sus B | 0 to 100, 24 |
| Rel B | 1 to 16000, 560 |
| Gate B | Auto*, Hold |

### Consus7 Hold, Dual sample and hold

[View full panel](RackPanels.md#consus7)

**In:** In1 (cv), Trig1 (cv), In2 (cv), Trig2 (cv)<br>
**Out:** A (cv), B (cv)

| Setting | Values |
| --- | --- |
| Scale A | -100 to 100, 36 |
| Scale B | -100 to 100, 36 |

### Consus7 Mixer, Four input mixer

[View full panel](RackPanels.md#consus7)

**In:** A (audio), B (audio), C (audio), D (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 60 |
| B | 0 to 100, 42 |
| C | 0 to 100, 13 |
| D | 0 to 100, 4 |

### Vulcan1 Core, Twin analog

[View full panel](RackPanels.md#vulcan1)

**In:** Pitch (cv), PWM (cv), FM (cv)<br>
**Out:** Out (audio), Sub (audio), Pulse (audio)

| Setting | Values |
| --- | --- |
| Tune | -24 to 24, 0 |
| Fine | -100 to 100, -4 |
| Spread | 0 to 100, 11 |
| Pulse | 0 to 100, 40 |
| Width | 0 to 100, 48 |
| Sub | 0 to 100, 24 |
| Drift | 0 to 100, 18 |
| Level | 0 to 100, 69 |

### Vulcan1 Phase, Four operators

[View full panel](RackPanels.md#vulcan1)

**In:** Pitch (cv), Index (cv), Mod (audio)<br>
**Out:** Out (audio), Branch (audio)

| Setting | Values |
| --- | --- |
| Ratio | 1 to 12, 2 |
| Ratio B | 1 to 12, 3 |
| Index | 0 to 100, 26 |
| Index B | 0 to 100, 17 |
| Feedback | 0 to 100, 7 |
| Route | Pair*, Stack, Ring |
| Fine | -100 to 100, 6 |
| Level | 0 to 100, 61 |

### Vulcan1 Wave, Wave sequence

[View full panel](RackPanels.md#vulcan1)

**In:** Pitch (cv), Step (cv), Scan (cv)<br>
**Out:** Out (audio), Position (cv)

| Setting | Values |
| --- | --- |
| Wave A | 0 to 100, 12 |
| Wave B | 0 to 100, 76 |
| Wave C | 0 to 100, 39 |
| Wave D | 0 to 100, 94 |
| Glide | 0 to 100, 62 |
| Bright | 0 to 100, 67 |
| Tune | -24 to 24, 12 |
| Level | 0 to 100, 59 |

### Vulcan1 Motion, Probability lanes

[View full panel](RackPanels.md#vulcan1)

**In:** Gate (cv), Clock (cv), Reset (cv)<br>
**Out:** Step (cv), Orbit (cv), Chance (cv), Trig (cv)

| Setting | Values |
| --- | --- |
| Speed | Half, Beat, 8th*, 16th, 32nd |
| Length | 1 to 8, 4 |
| Cycle | 1 to 16, 7 |
| Chance | 0 to 100, 87 |
| Slew | 0 to 100, 50 |
| Swing | 0 to 100, 18 |
| Depth | 0 to 100, 65 |
| Order | Up*, Down, Scatter |

### Vulcan1 Vector, Four corners

[View full panel](RackPanels.md#vulcan1)

**In:** A (audio), B (audio), C (audio), D (audio), X (cv), Y (cv)<br>
**Out:** Out (audio), Ring (audio)

| Setting | Values |
| --- | --- |
| X | 0 to 100, 35 |
| Y | 0 to 100, 42 |
| X CV | -100 to 100, 51 |
| Y CV | -100 to 100, 35 |
| A | 0 to 100, 78 |
| B | 0 to 100, 72 |
| C | 0 to 100, 82 |
| D | 0 to 100, 57 |

### Vulcan1 Fold, Fold and follow

[View full panel](RackPanels.md#vulcan1)

**In:** In (audio), Ring (audio), Drive (cv)<br>
**Out:** Out (audio), Follow (cv), Gate (cv)

| Setting | Values |
| --- | --- |
| Drive | 0 to 100, 17 |
| Bias | -100 to 100, 0 |
| Ring | 0 to 100, 12 |
| Mix | 0 to 100, 27 |
| Tone | 0 to 100, 79 |
| Release | 0 to 100, 38 |
| Thresh | 0 to 100, 20 |
| Level | 0 to 100, 77 |

### Vulcan1 Twin, Dual resonance

[View full panel](RackPanels.md#vulcan1)

**In:** In (audio), Sweep (cv), Edge (cv), Pitch (cv)<br>
**Out:** Out (audio), High (audio), Low (audio)

| Setting | Values |
| --- | --- |
| HP Hz | 20 to 6000, 85 |
| HP Q | 0 to 100, 21 |
| LP Hz | 60 to 18000, 2600 |
| LP Q | 0 to 100, 39 |
| Sweep | -100 to 100, 41 |
| Drive | 0 to 100, 22 |
| Track | 0 to 100, 26 |
| Path | Series*, Parallel, Band |

### Vulcan1 Bloom, Optical gate

[View full panel](RackPanels.md#vulcan1)

**In:** In (audio), Gate (cv), Velo (cv), Open (cv)<br>
**Out:** Out (audio), Env (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 5000, 180 |
| Decay | 1 to 5000, 760 |
| Sustain | 0 to 100, 76 |
| Release | 1 to 8000, 1050 |
| Color | 0 to 100, 76 |
| Memory | 0 to 100, 36 |
| Velo | 0 to 100, 65 |
| Level | 0 to 100, 74 |

### Vulcan1 Halo, Stereo ensemble

[View full panel](RackPanels.md#vulcan1)

**In:** In (audio), Rate (cv), Width (cv)<br>
**Out:** Out (audio), Wet (audio)

| Setting | Values |
| --- | --- |
| Time ms | 1 to 26, 14 |
| Rate | 0 to 100, 23 |
| Depth | 0 to 100, 42 |
| Width | 0 to 100, 80 |
| Return | 0 to 100, 23 |
| Damp | 0 to 100, 30 |
| Mix | 0 to 100, 31 |
| Level | 0 to 100, 85 |

### Minerva1 Arc, Triangle core

[View full panel](RackPanels.md#minerva1)

**In:** Pitch (cv), Color (cv), FM (cv)<br>
**Out:** Out (audio), Tri (audio), Saw (audio), Pulse (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Color | -100 to 100, -70 |
| Skew | -40 to 40, 0 |
| Color CV | 0 to 100, 50 |
| FM depth | 0 to 100, 5 |
| Age | 0 to 100, 15 |
| Level | 0 to 100, 78 |

### Minerva1 Relay, Switch and ring

[View full panel](RackPanels.md#minerva1)

**In:** A (audio), B (audio), Balance (cv), Ring (cv)<br>
**Out:** Out (audio), Product (audio), Switch (audio)

| Setting | Values |
| --- | --- |
| Balance | 0 to 100, 45 |
| Ring | 0 to 100, 10 |
| Switch | 0 to 100, 12 |
| A ms | 1 to 4000, 380 |
| B ms | 1 to 4000, 620 |
| Bleed | 0 to 100, 4 |
| Slew ms | 1 to 100, 8 |
| Level | 0 to 100, 78 |

### Minerva1 Memory, Stepped voltage

[View full panel](RackPanels.md#minerva1)

**In:** Gate (cv), Clock (cv), Source (cv)<br>
**Out:** Held (cv), Step (cv), LFO (cv)

| Setting | Values |
| --- | --- |
| Rate x10 | 1 to 300, 24 |
| Mode | Sample*, Track |
| Leak | 0 to 100, 9 |
| Division | 12 to 60, 12 |
| I | -12 to 12, 0 |
| II | -12 to 12, 4 |
| III | -12 to 12, 7 |
| IV | -12 to 12, 2 |

### Minerva1 Prism, Multimode VCF

[View full panel](RackPanels.md#minerva1)

**In:** In (audio), Cutoff (cv), Pitch (cv), Mode (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio)

| Setting | Values |
| --- | --- |
| Hz | 24 to 18000, 880 |
| Reso | 0 to 100, 27 |
| Mode | -100 to 100, -92 |
| Drive | 0 to 100, 32 |
| Sweep | -100 to 100, 43 |
| Track | 0 to 100, 55 |
| Morph | 0 to 100, 15 |
| Level | 0 to 100, 72 |

### Romulus1 Hammer, Contact exciter

[View full panel](RackPanels.md#romulus1)

**In:** Gate (cv), Velo (cv), Press (cv)<br>
**Out:** Out (audio), Bow (audio), Impact (cv)

| Setting | Values |
| --- | --- |
| Time ms | 1 to 80, 12 |
| Hardness | 0 to 100, 50 |
| Strike | 0 to 100, 75 |
| Bow | 0 to 100, 6 |
| Pressure | 0 to 100, 36 |
| Grain | 0 to 100, 58 |
| Velocity | 0 to 100, 72 |
| Level | 0 to 100, 72 |

### Romulus1 String, Waveguide

[View full panel](RackPanels.md#romulus1)

**In:** Pitch (cv), Gate (cv), Bend (cv), Force (audio)<br>
**Out:** Out (audio), Bridge (audio)

| Setting | Values |
| --- | --- |
| Tune | -24 to 24, 0 |
| Fine | -100 to 100, 0 |
| T60 ms | 100 to 15000, 3400 |
| Loss | 0 to 100, 31 |
| Pickup | 0 to 100, 32 |
| Driver | 0 to 100, 15 |
| Damp | 0 to 100, 65 |
| Level | 0 to 100, 76 |

### Romulus1 Bridge, Stereo coupling

[View full panel](RackPanels.md#romulus1)

**In:** A (audio), B (audio), Mix (cv)<br>
**Out:** Out (audio), Side (audio)

| Setting | Values |
| --- | --- |
| Blend | 0 to 100, 38 |
| Width | 0 to 100, 74 |
| Saturate | 0 to 100, 27 |
| Contact | 0 to 100, 16 |
| Focus | 0 to 100, 77 |
| Balance | 0 to 100, 50 |
| Mix CV | 0 to 100, 25 |
| Level | 0 to 100, 75 |

### Romulus1 Body, Six modes

[View full panel](RackPanels.md#romulus1)

**In:** In (audio), Size (cv), Mix (cv)<br>
**Out:** Out (audio), Wet (audio)

| Setting | Values |
| --- | --- |
| Material | Wood*, Brass, Clay |
| Base Hz | 55 to 900, 196 |
| Ring | 0 to 100, 48 |
| Air | 0 to 100, 46 |
| Spread | 0 to 100, 33 |
| Size CV | 0 to 100, 18 |
| Mix | 0 to 100, 34 |
| Level | 0 to 100, 77 |

### Romulus1 Ramp, Gated VCO

[View full panel](RackPanels.md#romulus1)

**In:** Pitch (cv), Gate (cv), FM (cv), PWM (cv)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Sine (audio), Tri (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Saw | 0 to 100, 82 |
| Pulse | 0 to 100, 22 |
| Triangle | 0 to 100, 0 |
| Sine | 0 to 100, 0 |
| Width | 2 to 98, 50 |
| Gate | Free*, Cycle |

### Romulus1 Contour, Delayed ADSR

[View full panel](RackPanels.md#romulus1)

**In:** Gate (cv), Velo (cv), Time (cv)<br>
**Out:** Env (cv), Inverse (cv)

| Setting | Values |
| --- | --- |
| Delay | 0 to 5000, 0 |
| Attack | 1 to 12000, 10 |
| Decay | 1 to 12000, 570 |
| Sustain | 0 to 100, 69 |
| Release | 1 to 15000, 520 |
| Velocity | 0 to 100, 10 |
| Time CV | -100 to 100, 0 |
| Level | 0 to 100, 100 |

### Romulus1 Cross, 4 x 2 CV matrix

[View full panel](RackPanels.md#romulus1)

**In:** A (cv), B (cv), C (cv), D (cv)<br>
**Out:** X (cv), Y (cv)

| Setting | Values |
| --- | --- |
| AX | -100 to 100, 50 |
| BX | -100 to 100, 0 |
| CX | -100 to 100, 0 |
| DX | -100 to 100, 0 |
| AY | -100 to 100, 0 |
| BY | -100 to 100, 50 |
| CY | -100 to 100, 0 |
| DY | -100 to 100, 0 |

### Romulus1 Sum, Voice mixer

[View full panel](RackPanels.md#romulus1)

**In:** A (audio), B (audio), C (audio), Ring (cv)<br>
**Out:** Out (audio), Product (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 60 |
| B | 0 to 100, 48 |
| C | 0 to 100, 0 |
| Noise | 0 to 100, 1 |
| Ring | 0 to 100, 3 |
| Drive | 0 to 100, 17 |
| Spread | 0 to 100, 32 |
| Level | 0 to 100, 74 |

### Romulus1 Pole, 4-pole lowpass

[View full panel](RackPanels.md#romulus1)

**In:** In (audio), Pitch (cv), Sweep (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Hz | 18 to 20000, 610 |
| Reso | 0 to 105, 37 |
| Drive | 0 to 100, 36 |
| Track | 0 to 100, 60 |
| Sweep | -100 to 100, 65 |
| Reso CV | 0 to 100, 21 |
| Dry | 0 to 100, 0 |
| Level | 0 to 100, 84 |

### Romulus1 Mode, State variable

[View full panel](RackPanels.md#romulus1)

**In:** In (audio), Pitch (cv), Sweep (cv), Reso (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Hz | 18 to 20000, 1250 |
| Reso | 0 to 100, 15 |
| Low | 0 to 100, 65 |
| Band | 0 to 100, 36 |
| High | 0 to 100, 0 |
| Track | 0 to 100, 51 |
| Sweep | -100 to 100, 30 |
| Level | 0 to 100, 70 |

### Romulus1 Cell, OTA amplifier

[View full panel](RackPanels.md#romulus1)

**In:** A (audio), B (audio), Env (cv), Blend (cv), Gain (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Blend | 0 to 100, 30 |
| Mix CV | 0 to 100, 65 |
| Curve | Linear*, Exp |
| Drive | 0 to 100, 37 |
| Bias | 0 to 100, 0 |
| Gain CV | 0 to 100, 22 |
| Width | 0 to 100, 85 |
| Level | 0 to 100, 62 |

### Primo1 Flint, UJT oscillator

[View full panel](RackPanels.md#primo1)

**In:** Pitch (cv), PWM (cv), FM (cv)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Tri (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Shape | -100 to 100, 0 |
| Width | 10 to 90, 47 |
| Temp C | -10 to 65, 25 |
| Reset | 10 to 200, 68 |
| Scale | Trim*, Raw |
| Level | 0 to 100, 78 |

### Primo1 Forge, Stereo mixer

[View full panel](RackPanels.md#primo1)

**In:** A (audio), B (audio), Ring (cv)<br>
**Out:** Out (audio), Product (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 80 |
| B | 0 to 100, 68 |
| Spread | 0 to 100, 34 |
| Ring | 0 to 100, 6 |
| Noise | 0 to 100, 3 |
| Color | 0 to 100, 56 |
| Drive | 0 to 100, 25 |
| Level | 0 to 100, 72 |

### Primo1 Flux, State variable

[View full panel](RackPanels.md#primo1)

**In:** In (audio), Sweep (cv), Pitch (cv), Touch (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio)

| Setting | Values |
| --- | --- |
| Hz | 24 to 18000, 740 |
| Reso | 0 to 100, 32 |
| Mode | -100 to 100, -100 |
| Drive | 0 to 100, 35 |
| Sweep | -100 to 100, 58 |
| Track | 0 to 100, 60 |
| Wear | 0 to 100, 28 |
| Level | 0 to 100, 75 |

### Primo1 Charge, RC contour

[View full panel](RackPanels.md#primo1)

**In:** Gate (cv), Velo (cv), Touch (cv)<br>
**Out:** Env (cv), Inv (cv), Gate (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 6000, 9 |
| Decay | 2 to 8000, 390 |
| Sustain | 0 to 100, 60 |
| Release | 4 to 9000, 290 |
| Velocity | 0 to 100, 35 |
| Pressure | 0 to 100, 26 |
| Curve | 0 to 100, 40 |
| Depth | 0 to 100, 100 |

### Primo1 Lift, Five volt VCA

[View full panel](RackPanels.md#primo1)

**In:** In (audio), CV (cv), Trim (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Law | Unity*, +3dB |
| CV | 0 to 100, 100 |
| Bias | 0 to 100, 0 |
| Slew | 0 to 100, 4 |
| Drive | 0 to 100, 17 |
| Pan | -100 to 100, 0 |
| Width | 0 to 160, 107 |
| Level | 0 to 100, 59 |

### Apollo1 Solar, Charge converter

[View full panel](RackPanels.md#apollo1)

**In:** Pitch (cv), PWM (cv), FM (cv)<br>
**Out:** Out (audio), Sine (audio), Saw (audio), Pulse (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Pulse | 0 to 100, 34 |
| Width | 10 to 90, 46 |
| PWM | 0 to 100, 36 |
| Noise | 0 to 100, 3 |
| Drift | 0 to 100, 25 |
| Level | 0 to 100, 78 |

### Apollo1 Corona, Touch contour

[View full panel](RackPanels.md#apollo1)

**In:** Gate (cv), Velo (cv), Press (cv)<br>
**Out:** Amp (cv), Sweep (cv), Touch (cv)

| Setting | Values |
| --- | --- |
| Initial | -100 to 100, -45 |
| Peak | -100 to 100, 76 |
| Attack | 1 to 7000, 84 |
| Decay | 3 to 9000, 770 |
| Sustain | 0 to 100, 76 |
| Release | 5 to 12000, 820 |
| Impact | 0 to 100, 35 |
| Pressure | 0 to 100, 65 |

### Apollo1 Eclipse, Dual resonator

[View full panel](RackPanels.md#apollo1)

**In:** In (audio), Pitch (cv), Sweep (cv), Touch (cv), Open (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| HP | 20 to 9000, 112 |
| LP | 40 to 16000, 1400 |
| HP Q | 0 to 100, 22 |
| LP Q | 0 to 100, 39 |
| Track | 0 to 100, 58 |
| Width | -100 to 100, 54 |
| Parallel | 0 to 100, 0 |
| Drive | 0 to 100, 39 |

### Apollo1 Meridian, Sine return

[View full panel](RackPanels.md#apollo1)

**In:** A (audio), SineA (audio), B (audio), SineB (audio), EnvA (cv), EnvB (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Blend | 0 to 100, 45 |
| Sine A | 0 to 100, 18 |
| Sine B | 0 to 100, 37 |
| Pan A | -100 to 100, -41 |
| Pan B | -100 to 100, 41 |
| Drive | 0 to 100, 33 |
| Offset | -100 to 100, 4 |
| Level | 0 to 100, 74 |

### Apollo1 Orbit, Voltage steps

[View full panel](RackPanels.md#apollo1)

**In:** Gate (cv), Clock (cv), Rate (cv)<br>
**Out:** Step (cv), LFO (cv)

| Setting | Values |
| --- | --- |
| I | -100 to 100, -41 |
| II | -100 to 100, 12 |
| III | -100 to 100, 36 |
| IV | -100 to 100, 67 |
| V | -100 to 100, 29 |
| VI | -100 to 100, -12 |
| VII | -100 to 100, 46 |
| VIII | -100 to 100, -55 |

### Apollo1 Halo, Ring and bucket

[View full panel](RackPanels.md#apollo1)

**In:** In (audio), Gate (cv), Mix (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Carrier | 2 to 2400, 36 |
| Sweep | -60 to 60, 23 |
| Ring | 0 to 100, 4 |
| Rate x10 | 1 to 100, 6 |
| Depth | 0 to 100, 65 |
| Spread | 0 to 100, 52 |
| Wet | 0 to 100, 27 |
| Level | 0 to 100, 77 |

### King Fly Hornet, Twin divider

[View full panel](RackPanels.md#king-fly)

**In:** Pitch (cv), Gate (cv), Shape (cv), Mod (cv), Touch (cv), Bus (audio), In (audio), Velo (cv)<br>
**Out:** Out (audio), DCO (audio), Env (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| DCO | Twin*, Logic, Morph, Sub, Fold, Ring, Input |
| Shape | 0 to 100, 40 |
| Glide | 0 to 1500, 12 |
| Mode | LP*, BP, HP, Notch |
| Cutoff | 25 to 18000, 860 |
| Reso | 0 to 100, 58 |
| Attack | 1 to 3000, 4 |
| Release | 2 to 5000, 180 |
| Loop | Hold*, Cycle, 8th, 16th |
| Level | 0 to 100, 65 |

### King Fly House Fly, Stepped logic

[View full panel](RackPanels.md#king-fly)

**In:** Pitch (cv), Gate (cv), Shape (cv), Mod (cv), Touch (cv), Bus (audio), In (audio), Velo (cv)<br>
**Out:** Out (audio), DCO (audio), Env (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 12 |
| Fine | -100 to 100, 0 |
| DCO | Twin, Logic*, Morph, Sub, Fold, Ring, Input |
| Shape | 0 to 100, 25 |
| Glide | 0 to 1500, 12 |
| Mode | LP, BP*, HP, Notch |
| Cutoff | 25 to 18000, 1600 |
| Reso | 0 to 100, 43 |
| Attack | 1 to 3000, 13 |
| Release | 2 to 5000, 96 |
| Loop | Hold, Cycle, 8th*, 16th |
| Level | 0 to 100, 38 |

### King Fly Bee, Fold and morph

[View full panel](RackPanels.md#king-fly)

**In:** Pitch (cv), Gate (cv), Shape (cv), Mod (cv), Touch (cv), Bus (audio), In (audio), Velo (cv)<br>
**Out:** Out (audio), DCO (audio), Env (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 6 |
| DCO | Twin, Logic, Morph*, Sub, Fold, Ring, Input |
| Shape | 0 to 100, 31 |
| Glide | 0 to 1500, 12 |
| Mode | LP, BP, HP, Notch* |
| Cutoff | 25 to 18000, 1140 |
| Reso | 0 to 100, 31 |
| Attack | 1 to 3000, 65 |
| Release | 2 to 5000, 420 |
| Loop | Hold*, Cycle, 8th, 16th |
| Level | 0 to 100, 65 |

### King Fly Ant, Sub and pulse

[View full panel](RackPanels.md#king-fly)

**In:** Pitch (cv), Gate (cv), Shape (cv), Mod (cv), Touch (cv), Bus (audio), In (audio), Velo (cv)<br>
**Out:** Out (audio), DCO (audio), Env (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, -12 |
| Fine | -100 to 100, 0 |
| DCO | Twin, Logic, Morph, Sub*, Fold, Ring, Input |
| Shape | 0 to 100, 55 |
| Glide | 0 to 1500, 72 |
| Mode | LP*, BP, HP, Notch |
| Cutoff | 25 to 18000, 440 |
| Reso | 0 to 100, 25 |
| Attack | 1 to 3000, 2 |
| Release | 2 to 5000, 125 |
| Loop | Hold*, Cycle, 8th, 16th |
| Level | 0 to 100, 65 |

### Faraday 1X Core, Heated ramp

[View full panel](RackPanels.md#faraday-1x)

**In:** Pitch (cv), FM (cv), PWM (cv)<br>
**Out:** Mix (audio), Saw (audio), Pulse (audio), Tri (audio), Sine (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 3 |
| Width | 0 to 100, 49 |
| FM | 0 to 100, 12 |
| Saw | 0 to 100, 64 |
| Pulse | 0 to 100, 28 |
| Tri | 0 to 100, 21 |
| Sine | 0 to 100, 12 |

### Faraday 1X Air, Triple LFO + noise

[View full panel](RackPanels.md#faraday-1x)

**In:** Reset (cv)<br>
**Out:** Slow (cv), Mid (cv), Fast (cv), White (audio), Pink (audio)

| Setting | Values |
| --- | --- |
| Slow | 1 to 100, 7 |
| Mid | 1 to 200, 36 |
| Fast | 1 to 500, 84 |
| Shape | Sine*, Tri, Pulse |

### Faraday 1X Bridge, Balanced mixer

[View full panel](RackPanels.md#faraday-1x)

**In:** A (audio), B (audio), C (audio), Depth (cv)<br>
**Out:** Sum (audio), Ring (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 78 |
| B | 0 to 100, 18 |
| C | 0 to 100, 5 |
| Ring | 0 to 100, 16 |

### Faraday 1X Poles, OTA cascade

[View full panel](RackPanels.md#faraday-1x)

**In:** In (audio), Sweep (cv), Key (cv), Mod (cv)<br>
**Out:** Out (audio), Six (audio), Twelve (audio), Eighteen (audio), Full (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 25 to 18000, 740 |
| Reso | 0 to 100, 51 |
| Drive | 0 to 100, 42 |
| Slope | 6dB, 12dB, 18dB, 24dB* |
| Depth | -100 to 100, 64 |
| Track | 0 to 100, 45 |

### Faraday 1X Vowels, Resonator bank

[View full panel](RackPanels.md#faraday-1x)

**In:** In (audio), Shift (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio), Notch (audio)

| Setting | Values |
| --- | --- |
| Low | 80 to 1500, 310 |
| Mid | 200 to 4000, 1120 |
| High | 700 to 9600, 2960 |
| Reso | 0 to 100, 49 |
| Bass | 0 to 100, 49 |
| Body | 0 to 100, 58 |
| Air | 0 to 100, 32 |
| Wet | 0 to 100, 43 |

### Faraday 1X Contour, RC envelope

[View full panel](RackPanels.md#faraday-1x)

**In:** Gate (cv), Retrig (cv)<br>
**Out:** Env (cv), Invert (cv), End (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 5000, 12 |
| Decay | 2 to 5000, 360 |
| Sustain | 0 to 100, 63 |
| Release | 2 to 6000, 290 |

### Faraday 1X Cell, OTA amplifier

[View full panel](RackPanels.md#faraday-1x)

**In:** In (audio), Env (cv), Touch (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Bias | 0 to 100, 0 |
| Drive | 0 to 100, 29 |
| Curve | Lin*, Log |
| Level | 0 to 100, 72 |

### VIDAR E1 Prism, Variable oscillator

[View full panel](RackPanels.md#vidar-e1)

**In:** Pitch (cv), FM (cv), Shape (cv)<br>
**Out:** Out (audio), Sine (audio), Tri (audio), Pulse (audio), Saw (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Index | 0 to 100, 18 |
| Shape | 0 to 100, 30 |

### VIDAR E1 Slope, Dual function

[View full panel](RackPanels.md#vidar-e1)

**In:** Gate (cv), A (cv), B (cv), Trig (cv), Rate (cv)<br>
**Out:** A (cv), B (cv), EndA (cv), EndB (cv)

| Setting | Values |
| --- | --- |
| RiseA | 1 to 6000, 10 |
| FallA | 1 to 6000, 350 |
| ModeA | Gate*, Cycle, Slew, Trig |
| BendA | -100 to 100, 26 |
| RiseB | 1 to 6000, 413 |
| FallB | 1 to 6000, 652 |
| ModeB | Gate, Cycle*, Slew, Trig |
| BendB | -100 to 100, -32 |

### VIDAR E1 Steps, Smooth and held

[View full panel](RackPanels.md#vidar-e1)

**In:** In (cv), Clock (cv), Hold (cv)<br>
**Out:** Smooth (cv), Step (cv), Diff (cv), Noise (audio)

| Setting | Values |
| --- | --- |
| Slew | 1 to 4000, 250 |
| Rate | 1 to 600, 41 |
| Steps | 0 to 24, 7 |
| Span | 0 to 100, 52 |

### VIDAR E1 Vector, Dual processor

[View full panel](RackPanels.md#vidar-e1)

**In:** A (cv), B (cv), C (cv), D (cv)<br>
**Out:** X (cv), Y (cv), Sum (cv), Diff (cv)

| Setting | Values |
| --- | --- |
| A | -100 to 100, 48 |
| B | -100 to 100, 26 |
| C | -100 to 100, 68 |
| D | -100 to 100, 64 |
| BiasX | -100 to 100, 0 |
| BiasY | -100 to 100, 0 |

### VIDAR E1 Mirrors, Triple folder

[View full panel](RackPanels.md#vidar-e1)

**In:** In (audio), Carrier (audio), Fold (cv), Sym (cv)<br>
**Out:** Out (audio), First (audio), Second (audio), Ring (audio)

| Setting | Values |
| --- | --- |
| Drive | 0 to 100, 38 |
| Bias | -100 to 100, 3 |
| Stage | One, Two, Three* |
| Ring | 0 to 100, 12 |

### VIDAR E1 Orbit, Variable Q

[View full panel](RackPanels.md#vidar-e1)

**In:** In (audio), Freq (cv), Q (cv), Ping (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio), Notch (audio)

| Setting | Values |
| --- | --- |
| Freq | 25 to 18000, 1150 |
| Q | 0 to 100, 52 |
| Mode | Low*, Band, High, Notch |
| Depth | -100 to 100, 56 |

### VIDAR E1 Halo, All-pass chain

[View full panel](RackPanels.md#vidar-e1)

**In:** In (audio), Sweep (cv)<br>
**Out:** Out (audio), Shift (audio)

| Setting | Values |
| --- | --- |
| Center | 50 to 8000, 710 |
| Depth | 0 to 100, 65 |
| Return | -90 to 90, 29 |
| Wet | 0 to 100, 42 |

### VIDAR E1 Gate, Dynamic gate

[View full panel](RackPanels.md#vidar-e1)

**In:** In (audio), Env (cv), Touch (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Bias | 0 to 100, 0 |
| Color | 0 to 100, 68 |
| Curve | Lin*, Log |
| Level | 0 to 100, 67 |

### Digitalis X Apex, Triangle core

[View full panel](RackPanels.md#digitalis-x)

**In:** Pitch (cv), Sync (cv), PWM (cv), FM (audio)<br>
**Out:** Tri (audio), Saw (audio), Pulse (audio), Sine (audio), Cycle (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Width | 0 to 100, 48 |
| PWM | 0 to 100, 32 |
| FM | 0 to 100, 7 |
| Sync | Free*, Soft, Hard |

### Digitalis X Rotor, Quadrature

[View full panel](RackPanels.md#digitalis-x)

**In:** Reset (cv), Rate (cv)<br>
**Out:** Sin (cv), Cos (cv), Tri (cv), Pulse (cv)

| Setting | Values |
| --- | --- |
| Rate | 1 to 300, 17 |
| Depth | 0 to 100, 68 |
| Phase | 0 to 359, 0 |
| Width | 0 to 100, 50 |

### Digitalis X Arc, RC contour

[View full panel](RackPanels.md#digitalis-x)

**In:** Gate (cv), Trig (cv)<br>
**Out:** Env (cv), Inv (cv), End (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 5000, 14 |
| Decay | 1 to 6000, 380 |
| Sustain | 0 to 100, 61 |
| Release | 1 to 6000, 290 |

### Digitalis X Alloy, Oscillator bus

[View full panel](RackPanels.md#digitalis-x)

**In:** A (audio), B (audio), C (audio), Balance (cv)<br>
**Out:** Out (audio), Ring (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 52 |
| B | 0 to 100, 37 |
| C | 0 to 100, 15 |
| Ring | 0 to 100, 12 |

### Digitalis X Iris, Four cells

[View full panel](RackPanels.md#digitalis-x)

**In:** In (audio), Env (cv), Key (cv), Mod (cv)<br>
**Out:** Out (audio), First (audio), Two (audio), Three (audio), Four (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 25 to 18000, 740 |
| Reso | 0 to 100, 55 |
| Drive | 0 to 100, 38 |
| Tap | 6dB, 12dB, 18dB, 24dB* |
| Depth | -100 to 100, 68 |
| Track | 0 to 100, 37 |

### Digitalis X Product, Dual control

[View full panel](RackPanels.md#digitalis-x)

**In:** In (audio), Lin (cv), Touch (cv), Velo (cv), Exp (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Bias | 0 to 100, 0 |
| Depth | -100 to 100, 25 |
| Drive | 0 to 100, 36 |
| Level | 0 to 100, 68 |

### Substation 01 Ramp, Exponential

[View full panel](RackPanels.md#substation-01)

**In:** Pitch (cv), PWM (cv), FM (cv)<br>
**Out:** Saw (audio), Pulse (audio), Sub (audio), Tri (audio), Cycle (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, -3 |
| Width | 0 to 100, 46 |
| Glide | 0 to 2000, 48 |
| PWM | 0 to 100, 42 |
| FM | 0 to 100, 7 |

### Substation 01 Motor, LFO and hiss

[View full panel](RackPanels.md#substation-01)

**In:** Reset (cv), Rate (cv)<br>
**Out:** Tri (cv), Square (cv), White (audio), Pink (audio)

| Setting | Values |
| --- | --- |
| Rate | 1 to 300, 28 |
| Depth | 0 to 100, 57 |
| Width | 0 to 100, 46 |
| Color | 0 to 100, 54 |

### Substation 01 Strike, RC contour

[View full panel](RackPanels.md#substation-01)

**In:** Gate (cv), Trig (cv)<br>
**Out:** Env (cv), Inv (cv), End (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 5000, 3 |
| Decay | 1 to 6000, 224 |
| Sustain | 0 to 100, 44 |
| Release | 1 to 6000, 180 |

### Substation 01 Rail, Sub mixer

[View full panel](RackPanels.md#substation-01)

**In:** Saw (audio), Pulse (audio), Sub (audio), Noise (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Saw | 0 to 100, 57 |
| Pulse | 0 to 100, 31 |
| Sub | 0 to 100, 56 |
| Noise | 0 to 100, 4 |

### Substation 01 Weight, Two-pole OTA

[View full panel](RackPanels.md#substation-01)

**In:** In (audio), Env (cv), Key (cv), Mod (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 25 to 18000, 350 |
| Reso | 0 to 100, 59 |
| Drive | 0 to 100, 39 |
| Bass | 0 to 100, 68 |
| Depth | -100 to 100, 85 |
| Track | 0 to 100, 26 |
| Mode | LP*, BP, HP |
| Boost | 0 to 100, 27 |

### Substation 01 Valve, Gain cell

[View full panel](RackPanels.md#substation-01)

**In:** In (audio), Env (cv), Touch (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| Bias | 0 to 100, 0 |
| Drive | 0 to 100, 52 |
| Skew | -100 to 100, 9 |
| Level | 0 to 100, 68 |

### Scorpio 900 Helix, Triangle shaper

[View full panel](RackPanels.md#scorpio-900)

**In:** Pitch (cv), PWM (cv), FM (cv)<br>
**Out:** Sine (audio), Tri (audio), Saw (audio), Pulse (audio), Cycle (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Width | 0 to 100, 50 |
| PWM | 0 to 100, 32 |
| Purity | 0 to 100, 57 |
| Sym | -100 to 100, 0 |
| FM | 0 to 100, 13 |
| Drift | 0 to 100, 17 |

### Scorpio 900 Tides, Split cores

[View full panel](RackPanels.md#scorpio-900)

**In:** Reset (cv), Rate (cv)<br>
**Out:** Tri (cv), Pulse (cv), Saw (cv), Clock (cv)

| Setting | Values |
| --- | --- |
| RateA | 1 to 400, 12 |
| RateB | 1 to 400, 53 |
| Width | 0 to 100, 49 |
| Depth | 0 to 100, 74 |

### Scorpio 900 Amber, Sample and hold

[View full panel](RackPanels.md#scorpio-900)

**In:** In (cv), Clock (cv)<br>
**Out:** Hold (cv), Random (cv), White (audio), Pink (audio)

| Setting | Values |
| --- | --- |
| Leak | 50 to 60000, 4200 |
| Slew | 1 to 500, 6 |
| Span | 0 to 100, 36 |
| Source | White, Pink*, Rect |

### Scorpio 900 Bow, RC contour

[View full panel](RackPanels.md#scorpio-900)

**In:** Gate (cv), Trig (cv)<br>
**Out:** Env (cv), Inv (cv), End (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 5000, 25 |
| Decay | 1 to 6000, 450 |
| Sustain | 0 to 100, 69 |
| Release | 1 to 6000, 550 |

### Scorpio 900 Cross, Four quadrants

[View full panel](RackPanels.md#scorpio-900)

**In:** X (audio), Y (audio), Noise (audio), Mix (cv)<br>
**Out:** Out (audio), XY (audio)

| Setting | Values |
| --- | --- |
| X | 0 to 100, 46 |
| Y | 0 to 100, 17 |
| Product | 0 to 100, 54 |
| Noise | 0 to 100, 3 |

### Scorpio 900 Ember, Buffered OTA

[View full panel](RackPanels.md#scorpio-900)

**In:** In (audio), Env (cv), Key (cv), Mod (cv)<br>
**Out:** Out (audio), Band (audio), High (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 25 to 18000, 920 |
| Reso | 0 to 100, 47 |
| Drive | 0 to 100, 39 |
| Buffer | 0 to 100, 72 |
| Depth | -100 to 100, 47 |
| Track | 0 to 100, 40 |

### Scorpio 900 Compass, State variable

[View full panel](RackPanels.md#scorpio-900)

**In:** In (audio), Sweep (cv), Q (cv), Key (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio), Notch (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 25 to 18000, 1460 |
| Reso | 0 to 100, 54 |
| Mode | LP, BP, HP, Notch* |
| Wet | 0 to 100, 46 |
| Depth | -100 to 100, 64 |
| Track | 0 to 100, 0 |

### Scorpio 900 Twin, Parallel OTAs

[View full panel](RackPanels.md#scorpio-900)

**In:** In (audio), Lin (cv), Touch (cv), Velo (cv), Exp (cv)<br>
**Out:** Out (audio), Lin (audio), Exp (audio)

| Setting | Values |
| --- | --- |
| Bias | 0 to 100, 0 |
| Linear | 0 to 100, 62 |
| Expo | 0 to 100, 48 |
| Level | 0 to 100, 74 |

### Daphne EX Capstan, Film transport

[View full panel](RackPanels.md#daphne-ex)

**In:** Reset (cv), Speed (cv), Hold (cv)<br>
**Out:** Phase (cv), Clock (cv), Sine (cv), Cycle (cv)

| Setting | Values |
| --- | --- |
| Rate | 1 to 800, 31 |
| Glide | 1 to 1000, 125 |
| Wow | 0 to 100, 16 |
| Div | 1 to 16, 8 |
| Offset | 0 to 359, 0 |
| Play | Fwd*, Back, Swing |

### Daphne EX Ink, Optical score

[View full panel](RackPanels.md#daphne-ex)

**In:** Phase (cv), Light (cv), Lag (cv)<br>
**Out:** Light (cv), Pitch (cv), Shape (cv), Gate (cv), Edge (cv)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 46 |
| B | 0 to 100, 78 |
| C | 0 to 100, 32 |
| D | 0 to 100, 93 |
| E | 0 to 100, 47 |
| F | 0 to 100, 56 |
| G | 0 to 100, 18 |
| H | 0 to 100, 69 |

### Daphne EX Relay, Decision chain

[View full panel](RackPanels.md#daphne-ex)

**In:** Clock (cv), Reset (cv), Chance (cv)<br>
**Out:** Step (cv), Gate (cv), Hit (cv)

| Setting | Values |
| --- | --- |
| Odds | 0 to 100, 72 |
| Range | 0 to 24, 7 |
| Delay | 1 to 50, 8 |
| Bounce | 0 to 100, 36 |

### Daphne EX Contact, Struck circuit

[View full panel](RackPanels.md#daphne-ex)

**In:** Gate (cv), Hit (cv), Force (cv)<br>
**Out:** Out (audio), Env (cv), Click (cv)

| Setting | Values |
| --- | --- |
| Tune | 35 to 1800, 135 |
| Fall | 10 to 2000, 180 |
| Bend | 0 to 100, 49 |
| Noise | 0 to 100, 39 |

### Daphne EX Beacon, Keyed test bank

[View full panel](RackPanels.md#daphne-ex)

**In:** Pitch (cv), Gate (cv), Shape (cv), Step (cv), Mod (cv)<br>
**Out:** Out (audio), One (audio), Two (audio), Three (audio), Four (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Spread | 0 to 100, 17 |
| Warp | 0 to 100, 29 |
| Bounce | 0 to 100, 22 |
| Root | 0 to 100, 95 |
| Pair | 0 to 100, 38 |
| Third | 0 to 100, 24 |
| Air | 0 to 100, 17 |

### Daphne EX Colony, Four tubes

[View full panel](RackPanels.md#daphne-ex)

**In:** Pitch (cv), Gate (cv), Heat (cv), Seed (audio)<br>
**Out:** Out (audio), A (audio), B (audio), C (audio), D (audio)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, -12 |
| Link | 0 to 100, 42 |
| Drive | 0 to 100, 45 |
| Stress | 0 to 100, 29 |
| Cool | 50 to 5000, 950 |
| Scatter | 0 to 100, 32 |

### Daphne EX Exchange, Switch matrix

[View full panel](RackPanels.md#daphne-ex)

**In:** A (audio), B (audio), C (audio), Select (cv), Fade (cv)<br>
**Out:** Out (audio), Left (audio), Right (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 81 |
| B | 0 to 100, 33 |
| C | 0 to 100, 18 |
| Route | Sum*, Swap, Chop |

### Daphne EX Shutter, Optical keyer

[View full panel](RackPanels.md#daphne-ex)

**In:** In (audio), Gate (cv), Touch (cv), Velo (cv), Light (cv)<br>
**Out:** Out (audio), Env (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 3000, 29 |
| Release | 1 to 5000, 365 |
| Bias | 0 to 100, 0 |
| Depth | 0 to 100, 53 |
| Tone | 0 to 100, 65 |
| Drive | 0 to 100, 43 |
| Mode | Tube, Cell, Both* |
| Sag | 0 to 100, 21 |

### Daphne EX Coil, Spring tank

[View full panel](RackPanels.md#daphne-ex)

**In:** In (audio), Kick (cv), Decay (cv)<br>
**Out:** Out (audio), Tank (audio)

| Setting | Values |
| --- | --- |
| Decay | 0 to 100, 52 |
| Spread | 0 to 100, 54 |
| Damp | 0 to 100, 46 |
| Wet | 0 to 100, 21 |

### Daphne EX Splice, Four heads

[View full panel](RackPanels.md#daphne-ex)

**In:** In (audio), Brake (cv), Speed (cv), Return (cv)<br>
**Out:** Out (audio), HeadA (audio), HeadB (audio), HeadC (audio), HeadD (audio)

| Setting | Values |
| --- | --- |
| Time | 25 to 600, 234 |
| Speed | 25 to 175, 100 |
| Motor | Run*, Stop |
| Coast | 10 to 3000, 415 |
| Heads | Fwd, Split*, Back |
| Splice | 0 to 100, 35 |
| Return | 0 to 100, 24 |
| Wet | 0 to 100, 28 |

### BODE 21 Prism, 16 fixed bands

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Tilt (cv)<br>
**Out:** Out (audio), Bass (audio), Body (audio), Edge (audio), Air (audio)

| Setting | Values |
| --- | --- |
| Q | 1 to 16, 4 |
| Tilt | -100 to 100, 0 |
| Bass | 0 to 100, 72 |
| Body | 0 to 100, 81 |
| Edge | 0 to 100, 74 |
| Air | 0 to 100, 58 |
| Wet | 0 to 100, 65 |
| Level | 0 to 100, 70 |
| 80 | 0 to 100, 65 |
| 115 | 0 to 100, 42 |
| 165 | 0 to 100, 72 |
| 235 | 0 to 100, 60 |
| 335 | 0 to 100, 36 |
| 475 | 0 to 100, 96 |
| 675 | 0 to 100, 51 |
| 960 | 0 to 100, 44 |
| 1360 | 0 to 100, 79 |
| 1930 | 0 to 100, 38 |
| 2740 | 0 to 100, 92 |
| 3890 | 0 to 100, 43 |
| 5520 | 0 to 100, 75 |
| 7400 | 0 to 100, 51 |
| 9100 | 0 to 100, 63 |
| 10500 | 0 to 100, 37 |

### BODE 21 Voiceprint, 16-band vocoder

[View full panel](RackPanels.md#bode-21)

**In:** Mod (audio), Carrier (audio), Shift (cv), Hold (cv)<br>
**Out:** Out (audio), Wet (audio), Peak (cv)

| Setting | Values |
| --- | --- |
| Q | 1 to 16, 4 |
| Attack | 1 to 300, 4 |
| Release | 2 to 1500, 96 |
| Shift | -15 to 15, 0 |
| Drive | 0 to 100, 70 |
| Gate | 0 to 100, 0 |
| Wet | 0 to 100, 82 |
| Freeze | Off*, On |
| From1 | 0 to 16, 1 |
| From2 | 0 to 16, 2 |
| From3 | 0 to 16, 3 |
| From4 | 0 to 16, 4 |
| From5 | 0 to 16, 5 |
| From6 | 0 to 16, 6 |
| From7 | 0 to 16, 7 |
| From8 | 0 to 16, 8 |
| From9 | 0 to 16, 9 |
| From10 | 0 to 16, 10 |
| From11 | 0 to 16, 11 |
| From12 | 0 to 16, 12 |
| From13 | 0 to 16, 13 |
| From14 | 0 to 16, 14 |
| From15 | 0 to 16, 15 |
| From16 | 0 to 16, 16 |

### BODE 21 Carousel, Bi-N-Tic

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Sync (cv), Pitch (cv), Sweep (cv)<br>
**Out:** Out (audio), Raw (audio), Cycle (cv), Div (cv)

| Setting | Values |
| --- | --- |
| Clock | 30 to 16000, 1440 |
| Charge | 0 to 100, 56 |
| Return | -90 to 90, 39 |
| Excite | 0 to 100, 12 |
| Depth | -100 to 100, 31 |
| Track | 0 to 100, 78 |
| Wet | 0 to 100, 58 |
| Drive | 0 to 100, 39 |

### BODE 21 Canon, Analog register

[View full panel](RackPanels.md#bode-21)

**In:** In (cv), Clock (cv), Reset (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv)

| Setting | Values |
| --- | --- |
| LeakA | 50 to 60000, 22000 |
| LeakB | 50 to 60000, 15400 |
| LeakC | 50 to 60000, 11000 |
| LeakD | 50 to 60000, 7200 |

### BODE 21 Spiral, Barberpole

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Rate (cv)<br>
**Out:** Out (audio), Sweep (audio)

| Setting | Values |
| --- | --- |
| Rate | 1 to 400, 17 |
| Direction | Up*, Down |
| Return | -85 to 85, 31 |
| Wet | 0 to 100, 54 |

### BODE 21 Dome, Sideband shift

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), FM (cv)<br>
**Out:** Out (audio), Up (audio), Down (audio), I (audio), Q (audio)

| Setting | Values |
| --- | --- |
| Hz | -1200 to 1200, 7 |
| Fine | -99 to 99, 32 |
| FM | 0 to 100, 17 |
| Wet | 0 to 100, 41 |

### BODE 21 Vector, Dual VCO

[View full panel](RackPanels.md#bode-21)

**In:** Pitch (cv), Offset (cv), PWM (cv), Sync (cv), FM (audio)<br>
**Out:** Out (audio), Saw (audio), Pulse (audio), Tri (audio), Cycle (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Fine | -100 to 100, 0 |
| Semi | -24 to 36, 12 |
| Detune | -100 to 100, 5 |
| Width | 0 to 100, 47 |
| Index | 0 to 100, 19 |
| Sync | Free, Soft*, Hard |
| Balance | 0 to 100, 35 |

### BODE 21 Knee, Breakpoint

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Shape (cv)<br>
**Out:** Out (audio), Fold (audio)

| Setting | Values |
| --- | --- |
| Knee | 1 to 99, 38 |
| Height | -100 to 100, 85 |
| Folds | 0 to 100, 33 |
| Wet | 0 to 100, 60 |

### BODE 21 Glass, Diode pair

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Drive (cv)<br>
**Out:** Out (audio), Diode (audio)

| Setting | Values |
| --- | --- |
| Drive | 0 to 100, 48 |
| Bias | -100 to 100, 8 |
| Pair | Soft*, Hard, Odd |
| Wet | 0 to 100, 38 |

### BODE 21 Flux, Four-pole

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Env (cv), Key (cv), Mod (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 30 to 18000, 850 |
| Reso | 0 to 100, 47 |
| Drive | 0 to 100, 33 |
| Mode | LP4*, LP2, BP, HP |
| Depth | -100 to 100, 51 |
| Track | 0 to 100, 44 |
| Loop | Clean, Fold*, Diode |
| Morph | 0 to 100, 15 |

### BODE 21 Bridge, Ring and VCA

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Env (cv), Touch (cv), Velo (cv), Y (audio)<br>
**Out:** Out (audio), Ring (audio)

| Setting | Values |
| --- | --- |
| Bias | 0 to 100, 0 |
| Drive | 0 to 100, 42 |
| Ring | 0 to 100, 17 |
| Level | 0 to 100, 70 |

### BODE 21 Orbit, Resonant ADSR

[View full panel](RackPanels.md#bode-21)

**In:** Gate (cv), Trig (cv)<br>
**Out:** Env (cv), Ring (cv), Inv (cv), End (cv)

| Setting | Values |
| --- | --- |
| Attack | 1 to 5000, 9 |
| Decay | 2 to 5000, 347 |
| Sustain | 0 to 100, 61 |
| Release | 2 to 6000, 280 |
| Rate | 1 to 160, 21 |
| Damping | 0 to 100, 33 |
| Depth | 0 to 100, 45 |
| Cycle | Off*, On |

### BODE 21 Axis, State variable

[View full panel](RackPanels.md#bode-21)

**In:** In (audio), Env (cv), Key (cv), Mod (cv)<br>
**Out:** Out (audio), Low (audio), Band (audio), High (audio), Notch (audio)

| Setting | Values |
| --- | --- |
| Cutoff | 30 to 18000, 730 |
| Q | 0 to 100, 60 |
| Mode | LP*, BP, HP, Notch |
| Drive | 0 to 100, 42 |
| Depth | -100 to 100, 57 |
| Track | 0 to 100, 49 |

### BODE 21 Grain, PRBS

[View full panel](RackPanels.md#bode-21)

**In:** Clock (cv), Reset (cv)<br>
**Out:** Noise (audio), Bit (cv), Clock (cv), Stepped (cv)

| Setting | Values |
| --- | --- |
| Rate | 1 to 20000, 7700 |
| Length | 7bit, 15bit, 23bit* |
| Color | 0 to 100, 58 |
| Level | 0 to 100, 80 |

### BODE 21 Latch, FET storage

[View full panel](RackPanels.md#bode-21)

**In:** In (cv), Clock (cv), Track (cv)<br>
**Out:** Out (cv), Raw (cv), Delta (cv)

| Setting | Values |
| --- | --- |
| Leak | 50 to 60000, 12300 |
| Slew | 1 to 4000, 59 |
| Lag | Pre, Post* |
| Span | 0 to 100, 48 |

### BODE 21 Lock, Sample PLL

[View full panel](RackPanels.md#bode-21)

**In:** Ref (cv), Pitch (cv)<br>
**Out:** Tone (audio), Phase (cv), Clock (cv), Error (cv)

| Setting | Values |
| --- | --- |
| Tune | -36 to 36, 0 |
| Range | 0 to 100, 70 |
| Pull | 0 to 100, 41 |
| Lag | 1 to 1200, 48 |

### BODE 21 Murmur, Slow chaos

[View full panel](RackPanels.md#bode-21)

**In:** Rate (cv), Reset (cv)<br>
**Out:** X (cv), Y (cv), Z (cv), Plus (cv), Minus (cv)

| Setting | Values |
| --- | --- |
| Rate | 1 to 300, 45 |
| Span | 0 to 100, 66 |
| Bend | 30 to 150, 86 |
| Bias | -100 to 100, 0 |

### BODE 21 Divide, Difference CV

[View full panel](RackPanels.md#bode-21)

**In:** A (cv), B (cv), C (cv), D (cv)<br>
**Out:** Plus (cv), Minus (cv), Diff (cv), Gate (cv)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 80 |
| B | 0 to 100, 40 |
| C | 0 to 100, 73 |
| D | 0 to 100, 57 |

### BODE 21 Pulse, Clock tree

[View full panel](RackPanels.md#bode-21)

**In:** Reset (cv), Rate (cv)<br>
**Out:** Beat (cv), Half (cv), Third (cv), Quad (cv)

| Setting | Values |
| --- | --- |
| Rate | 1 to 400, 42 |
| Width | 0 to 100, 44 |
| Swing | 0 to 100, 18 |
| Run | Stop, Run* |

### BODE 21 Steps, Eight voltages

[View full panel](RackPanels.md#bode-21)

**In:** Clock (cv), Reset (cv)<br>
**Out:** Out (cv), Gate (cv), End (cv)

| Setting | Values |
| --- | --- |
| A | -24 to 24, 0 |
| B | -24 to 24, 0 |
| C | -24 to 24, 0 |
| D | -24 to 24, 0 |
| E | -24 to 24, 0 |
| F | -24 to 24, 0 |
| G | -24 to 24, 0 |
| H | -24 to 24, 0 |

### BODE 21 Grid, Scale CV

[View full panel](RackPanels.md#bode-21)

**In:** In (cv), Trans (cv)<br>
**Out:** Out (cv), Change (cv)

| Setting | Values |
| --- | --- |
| Scale | Chrom, Major, Minor*, Fifth |
| Root | 0 to 11, 0 |
| Span | 0 to 100, 75 |
| Glide | 0 to 500, 32 |

### BODE 21 Colony, 16 cells

[View full panel](RackPanels.md#bode-21)

**In:** Clock (cv), Reset (cv), Inject (cv), Hold (cv)<br>
**Out:** A (cv), B (cv), CV (cv), Density (cv), Change (cv)

| Setting | Values |
| --- | --- |
| Rule | 90, 150, Split* |
| Seed | 1 to 65535, 93 |
| Edge | Open*, Wrap |
| Tap A | 1 to 16, 1 |
| Tap B | 1 to 16, 6 |
| Span | 0 to 36, 12 |
| Slew | 0 to 500, 0 |
| Loop | 0 to 64, 0 |

### BODE 21 Crossbar, 4 x 4 switch

[View full panel](RackPanels.md#bode-21)

**In:** A (audio), B (audio), C (audio), D (audio)<br>
**Out:** 1 (audio), 2 (audio), 3 (audio), 4 (audio)

| Setting | Values |
| --- | --- |
| Row 1 | Off, A*, B, AB, C, AC, BC, ABC, D, AD, BD, ABD, CD, ACD, BCD, ABCD |
| Row 2 | Off, A, B*, AB, C, AC, BC, ABC, D, AD, BD, ABD, CD, ACD, BCD, ABCD |
| Row 3 | Off, A, B, AB, C*, AC, BC, ABC, D, AD, BD, ABD, CD, ACD, BCD, ABCD |
| Row 4 | Off, A, B, AB, C, AC, BC, ABC, D*, AD, BD, ABD, CD, ACD, BCD, ABCD |
| Gain 1 to 4 | 0 to 100, 100 |

### Witch King Source, Dual core

[View full panel](RackPanels.md#witch-king)

**In:** Pitch (cv), PWM (cv)<br>
**Out:** Mix (audio), Saw (audio), Pulse (audio), Sub (audio), Tri (audio)

| Setting | Values |
| --- | --- |
| Core | Acid*, 3340 |
| Tune | -24 to 24, -12 |
| Width | 0 to 100, 48 |
| PWM | 0 to 100, 35 |
| Saw | 0 to 100, 83 |
| Pulse | 0 to 100, 20 |
| Tri | 0 to 100, 0 |
| Sub | 0 to 100, 22 |

### Witch King Strike, Accent + ADSR

[View full panel](RackPanels.md#witch-king)

**In:** Gate (cv), Velo (cv), Touch (cv), Hit (cv)<br>
**Out:** Sweep (cv), Amp (cv), Accent (cv), ADSR (cv)

| Setting | Values |
| --- | --- |
| Sweep | Acid*, ADSR |
| Thresh | 1 to 127, 100 |
| Accent | 0 to 100, 71 |
| Touch | 0 to 100, 54 |
| Attack | 1 to 1500, 3 |
| Decay | 20 to 3000, 260 |
| Sustain | 0 to 100, 86 |
| Release | 4 to 3000, 76 |

### Witch King Forge, VCF + VCA

[View full panel](RackPanels.md#witch-king)

**In:** In (audio), Env (cv), Amp (cv), Accent (cv), Mod (cv)<br>
**Out:** Out (audio), VCF (audio), Charge (cv)

| Setting | Values |
| --- | --- |
| Filter | Diode*, Ladder, OTA, 3320 |
| Cutoff | 22 to 15000, 186 |
| Res | 0 to 100, 73 |
| Env | -60 to 70, 35 |
| Drive | 0 to 100, 35 |
| C18 nF | 10 to 68, 18 |
| C36 nF | 100 to 3300, 1000 |
| Level | 0 to 100, 72 |

## Envelopes and LFOs

### ADSR

**In:** Gate (cv)<br>
**Out:** Env (cv)

| Setting | Values |
| --- | --- |
| ATTACK | 1 to 10000, 5 |
| DECAY | 1 to 10000, 300 |
| SUSTAIN | 0 to 100, 50 |
| RELEASE | 1 to 10000, 250 |

### Foothills, Slope generator

**In:** In (cv), Trig (cv), Time (cv)<br>
**Out:** Out (cv), Rise end (cv), End (cv)

| Setting | Values |
| --- | --- |
| MODE | Trigger*, Cycle, Hold, Slew |
| RISE MS | 1 to 60000, 10 |
| FALL MS | 1 to 60000, 400 |
| CURVE | -100 to 100, 40 |
| LEVEL | -100 to 100, 100 |
| TIME CV | -100 to 100, 50 |
| RANGE | 0 to 1*, -1 to 1 |

### Dandelion, Random voltages

**In:** Clock (cv), Reset (cv), Spread (cv)<br>
**Out:** Stepped (cv), Smooth (cv), Walk (cv), Gate (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16, 1/8*, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SPREAD | 0 to 100, 100 |
| BIAS | -100 to 100, 0 |
| SCALE | Off*, Chromatic, Major, Minor, Pentatonic, Fifths, Octaves |
| OCTAVES | 1 to 5, 1 |
| LOOP | 0 to 16, 0 |
| CHANGE | 0 to 100, 0 |
| SMOOTH | 0 to 100, 100 |
| CHANCE | 0 to 100, 50 |
| SEED | 0 to 999, 1 |

### Butte, Contour

**In:** Trig (cv), Time (cv)<br>
**Out:** Out (cv), End (cv)

| Setting | Values |
| --- | --- |
| MODE | Once*, Round |
| ATTACK MS | 1 to 20000, 200 |
| ON MS | 1 to 20000, 300 |
| DECAY MS | 1 to 20000, 600 |
| OFF MS | 1 to 20000, 300 |
| RANGE | 0 to 1*, -1 to 1 |
| LEVEL | -100 to 100, 100 |

### Scope C04, Scope

**In:** A (audio), B (audio), Trig (cv)<br>
**Out:** A (audio), B (audio)

| Setting | Values |
| --- | --- |
| TIME MS | 1 to 4000, 20 |
| LEVEL | -100 to 100, 0 |
| RANGE | 1*, 5, 0.2 |
| TRIGGER | Rising*, Free |

### Coin Gate C05, Coin toss

**In:** Gate (cv), Chance (cv)<br>
**Out:** Heads (cv), Tails (cv)

| Setting | Values |
| --- | --- |
| CHANCE | 0 to 100, 50 |
| MODE | Toss*, Take turns |
| OUT | As long as the gate*, Stays |

### Recorder C06, Voltage recorder

**In:** In (cv), Rec (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| BEATS | 1, 2, 4*, 8, 16, 32 |
| SPEED % | -400 to 400, 100 |
| RECORD | Off*, On |

### Multiply C07, Clock follower

**In:** Clock (cv)<br>
**Out:** Times (cv), Later (cv)

| Setting | Values |
| --- | --- |
| TIMES | x1, x2*, x3, x4, x6, x8 |
| LATER % | 0 to 99, 50 |
| WIDTH % | 5 to 95, 40 |

### Orb Weaver, Step sequencer

**In:** Clock (cv), Reset (cv), Down (cv), Add (cv)<br>
**Out:** Pitch (cv), Gate (cv), Round (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| WALK | Forward*, Backward, To and fro, Random, Grid |
| STEPS | 1 to 16, 16 |
| DOWN | 1 to 16, 4 |
| LENGTH | 0 to 100, 50 |
| GLIDE MS | 0 to 1000, 0 |
| SCALE | Chromatic*, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |

### Cicada, Clock and rhythms

**In:** Clock (cv), Reset (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv), Ramp (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| SWING | 0 to 100, 0 |
| WIDTH | 1 to 100, 50 |
| DIVIDE A | 1 to 64, 1 |
| HITS A | 0 to 32, 1 |
| OF A | 1 to 32, 1 |
| TURN A | 0 to 31, 0 |
| DIVIDE B | 1 to 64, 1 |
| HITS B | 0 to 32, 5 |
| OF B | 1 to 32, 16 |
| TURN B | 0 to 31, 0 |
| DIVIDE C | 1 to 64, 4 |
| HITS C | 0 to 32, 1 |
| OF C | 1 to 32, 1 |
| TURN C | 0 to 31, 0 |
| DIVIDE D | 1 to 64, 16 |
| HITS D | 0 to 32, 1 |
| OF D | 1 to 32, 1 |
| TURN D | 0 to 31, 0 |

### Stepping Stones, Quantizer

**In:** In (cv), Trig (cv), Add (cv)<br>
**Out:** Out (cv), New (cv)

| Setting | Values |
| --- | --- |
| SCALE | Chromatic, Major*, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| REACH | -200 to 200, 100 |
| MOVE | -36 to 36, 0 |
| STEADY | 0 to 100, 20 |
| GLIDE MS | 0 to 1000, 0 |

### Beaver, Compare and decide

**In:** A (cv), B (cv)<br>
**Out:** A over (cv), B over (cv), Logic (cv), Flip (cv), Higher (cv), Lower (cv)

| Setting | Values |
| --- | --- |
| OVER A | -100 to 100, 50 |
| OVER B | -100 to 100, 50 |
| MARGIN | 0 to 100, 5 |
| LOGIC | And*, Or, One of, Not and, Neither, Same |

### Whirlpool, Chaos

**In:** Rate (cv), Reset (cv)<br>
**Out:** X (cv), Y (cv), Z (cv), Gate (cv)

| Setting | Values |
| --- | --- |
| SHAPE | Circle, Lorenz*, Rossler, Two scrolls |
| RATE HZ | 0.01 to 100, 0.5 |
| CV AMT | -100 to 100, 50 |
| CHAOS | 0 to 100, 50 |
| AMOUNT | 0 to 100, 100 |
| RANGE | -1 to 1*, 0 to 1 |

### Beehive, 3D sequencer

**In:** X (cv), Y (cv), Z (cv), Reset (cv), Add (cv)<br>
**Out:** Pitch (cv), Gate (cv), Value (cv), Round (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| WAY X | Forward*, Backward, To and fro, Random |
| WAY Y | Forward*, Backward, To and fro, Random |
| WAY Z | Forward*, Backward, To and fro, Random |
| SIZE X | 1 to 4, 4 |
| SIZE Y | 1 to 4, 4 |
| SIZE Z | 1 to 4, 4 |
| LENGTH | 0 to 100, 50 |
| GLIDE MS | 0 to 1000, 0 |
| SCALE | Chromatic*, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| STRAY | 0 to 100, 0 |

### Centipede, Shift register

**In:** In (cv), Clock (cv), Reset (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv), Bits (cv), Gate (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| RULE | Loop*, With In, Dice, Feedback |
| LONG | 2 to 16, 8 |
| CHANGE | 0 to 100, 8 |
| SEED | 0 to 999, 1 |
| REACH | 0 to 48, 24 |
| SCALE | Off, Chromatic, Major, Minor*, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| APART | 1 to 8, 2 |
| GLIDE MS | 0 to 1000, 0 |

### Switchback, Six-stage slope

**In:** Gate (cv), Time (cv), Size (cv)<br>
**Out:** Out (cv), Stage (cv), Busy (cv), End (cv)

| Setting | Values |
| --- | --- |
| STAGES | 1 to 6, 5 |
| HOLD AT | 0 to 6, 3 |
| LOOP | Off*, While held, Always |
| LOOP TO | 1 to 6, 1 |
| CV AMT | -100 to 100, 50 |
| LEVEL 1 | -100 to 100, 100 |
| MS 1 | 1 to 20000, 6 |
| CURVE 1 | -100 to 100, 40 |
| LEVEL 2 | -100 to 100, 45 |
| MS 2 | 1 to 20000, 90 |
| CURVE 2 | -100 to 100, 40 |
| LEVEL 3 | -100 to 100, 70 |
| MS 3 | 1 to 20000, 400 |
| CURVE 3 | -100 to 100, 40 |
| LEVEL 4 | -100 to 100, 25 |
| MS 4 | 1 to 20000, 120 |
| CURVE 4 | -100 to 100, 40 |
| LEVEL 5 | -100 to 100, 0 |
| MS 5 | 1 to 20000, 700 |
| CURVE 5 | -100 to 100, 40 |
| LEVEL 6 | -100 to 100, 0 |
| MS 6 | 1 to 20000, 300 |
| CURVE 6 | -100 to 100, 40 |

### Burst C01, Burst of hits

**In:** Trig (cv), Hits (cv), Time (cv)<br>
**Out:** Pulse (cv), Level (cv), Busy (cv), End (cv)

| Setting | Values |
| --- | --- |
| HITS | 1 to 32, 5 |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| GAP MS | 2 to 2000, 90 |
| HURRY | -100 to 100, 0 |
| FADE | -100 to 100, 40 |
| CHANCE | 0 to 100, 100 |
| SCATTER | 0 to 100, 0 |
| WIDTH | 1 to 95, 40 |
| TIME CV | -100 to 100, 50 |
| MODE | Start anew*, Let finish, While held |

### Walker C02, Wandering melody

**In:** Clock (cv), Reset (cv), Add (cv), Leap (cv)<br>
**Out:** Pitch (cv), Gate (cv), Value (cv), Phrase (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| RULE | Chain*, Growth |
| CHOICES | 2 to 16, 8 |
| STAY | 0 to 100, 10 |
| LEAP | 0 to 100, 25 |
| HOME | 0 to 100, 15 |
| GROWTH | 0 to 100, 85 |
| PHRASE | 0 to 64, 16 |
| REPEAT | 0 to 100, 50 |
| REST | 0 to 100, 15 |
| LENGTH | 0 to 100, 50 |
| SCALE | Chromatic*, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| SEED | 0 to 999, 1 |

### Quad LFO C03, Four phases

**In:** Rate (cv), Reset (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv), Round (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 1000, 0.5 |
| CV AMT | -100 to 100, 50 |
| LEGS | Apart*, Slower, Faster |
| APART | 0 to 100, 25 |
| WAVE | Sine*, Triangle, Rise, Fall, Square |
| LEAN | -100 to 100, 0 |
| AMOUNT | 0 to 100, 100 |
| RANGE | -1 to 1*, 0 to 1 |

### LFO

**In:** Reset (cv), Rate (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| SHAPE | Sine*, Triangle, Saw up, Saw down, Square, Pulse 10, Pulse 25, Pulse 75, Ramp expo, Ramp log, Sine fold, Sine abs, Sine half, Sine x2, Sine x3, Cosine, Step 2, Step 3, Step 4, Step 5, Step 8, Stair up, Stair down, Rnd hold, Rnd glide, Chaos, Drift, Bounce, Ping pong, Spike up, Spike down, Gate, Trapezoid, S&H soft, Wobble, Complex |
| SYNC | Off*, 1/64, 1/32, 1/16, 1/8, 1/4, 1/2, 1 bar, 2 bars, 4 bars, 8 bars |
| RATE HZ | 0.01 to 50, 1 |
| CV AMT | -100 to 100, 50 |
| AMOUNT | -100 to 100, 100 |
| PHASE | 0 to 100, 0 |
| RANGE | -1 to 1*, 0 to 1 |

### Vesta1 Cycle, Cycling AR envelope

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Gate (cv), Trig (cv), Velo (cv), Time (cv)<br>
**Out:** Env (cv), Inverse (cv), End (cv)

| Setting | Values |
| --- | --- |
| ATTACK | 1 to 10000, 12 |
| RELEASE | 1 to 10000, 380 |
| MODE | Gate*, One shot, Cycle |
| CURVE | -100 to 100, 35 |
| VELO | 0 to 100, 0 |

### Shift R8, CV tape loop

**In:** In (cv), Clock (cv), Reset (cv), Hold (cv), Loop (cv), Reverse (cv)<br>
**Out:** 1 (cv), 2 (cv), 3 (cv), 4 (cv), 5 (cv), 6 (cv), 7 (cv), 8 (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 4 |
| STEPS | 1 to 8, 8 |
| MODE | Record*, Loop, Hold |
| REVERSE | Off*, On |
| FEEDBACK | 0 to 100, 0 |
| GLIDE MS | 0 to 2000, 0 |

### Fan Q7, CV spreader

**In:** In (cv), Spread (cv), Rotate (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv)

| Setting | Values |
| --- | --- |
| SHIFT | -100 to 100, 0 |
| SPREAD | -100 to 100, 50 |
| ROTATE | 0 to 3, 0 |
| LIMIT | Off*, -1 to 1, 0 to 1, Wrap, Fold |
| OFFSET A | -100 to 100, -75 |
| OFFSET B | -100 to 100, -25 |
| OFFSET C | -100 to 100, 25 |
| OFFSET D | -100 to 100, 75 |

### Gate Echo D4, Tapped gate delay

**In:** Gate (cv), Time (cv), Reset (cv)<br>
**Out:** 1 (cv), 2 (cv), 3 (cv), 4 (cv), Repeat (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16*, 1/8, 1/4 |
| TIME MS | 1 to 2000, 125 |
| CV AMT | -100 to 100, 50 |
| DRY | Off, On* |

### Shuffle S6, Phase swing

**In:** Phase (cv), Swing (cv), Offset (cv)<br>
**Out:** Phase (cv), Gate (cv), Even (cv), Odd (cv), Step (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1*, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 0.5 |
| PAIRS | 1 to 16, 8 |
| SWING | -100 to 100, 40 |
| WIDTH | 1 to 100, 50 |
| OFFSET | -100 to 100, 0 |

### Stutter P4, Phase ratchet

**In:** Phase (cv), Repeats (cv), Offset (cv)<br>
**Out:** Ramp (cv), Gate (cv), Phase (cv), Accent (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1*, 2/1, 4/1, 8/1 |
| RATE HZ | 0.05 to 50, 0.5 |
| STEPS | 1 to 32, 4 |
| REPEATS | 1 to 16, 2 |
| REVERSE | Off*, On |
| WIDTH | 1 to 100, 50 |
| OFFSET | -100 to 100, 0 |

### Polar J2, XY rotation

**In:** X (cv), Y (cv), Turn (cv)<br>
**Out:** X (cv), Y (cv), Radius (cv), Angle (cv)

| Setting | Values |
| --- | --- |
| TURN | -100 to 100, 0 |
| CV AMT | -100 to 100, 100 |
| X GAIN | -200 to 200, 100 |
| Y GAIN | -200 to 200, 100 |

### Vesta1 Lag, Dual gate delay

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Gate (cv), Time (cv), Reset (cv)<br>
**Out:** A (cv), B (cv)

| Setting | Values |
| --- | --- |
| A MS | 0 to 4000, 95 |
| B MS | 0 to 4000, 480 |
| MODE | Parallel*, Series |
| TIME CV | -100 to 100, 50 |

### Vesta1 Prism, Filter CV mixer

[View full panel](RackPanels.md#vesta1-orbit)

**In:** A (cv), B (cv), C (cv), D (cv)<br>
**Out:** Sum (cv), Inverse (cv)

| Setting | Values |
| --- | --- |
| A | -100 to 100, 100 |
| B | -100 to 100, 50 |
| C | -100 to 100, 25 |
| D | -100 to 100, 25 |
| BIAS | -100 to 100, 0 |

### Vesta1 Steps, Three rows × eight

[View full panel](RackPanels.md#vesta1-orbit)

**In:** Run (cv), Clock (cv), Reset (cv)<br>
**Out:** A (cv), B (cv), C (cv), Gate (cv), Cycle (cv)

| Setting | Values |
| --- | --- |
| STEP | 1/1, 1/2, 1/4, 1/8*, 1/8T, 1/16, 1/32 |
| LENGTH | 1 to 8, 8 |
| GATE % | 1 to 99, 50 |
| A1 to 8 | -100 to 100, 0 |
| B1 to 8 | -100 to 100, 0 |
| C1 to 8 | -100 to 100, 0 |
| STAGE 1 to 8 | Play*, Skip, Stop |

### Vesta1 Relay, Sequential CV switch

[View full panel](RackPanels.md#vesta1-orbit)

**In:** A (cv), B (cv), C (cv), Step (cv), Reset (cv), Send (cv)<br>
**Out:** Out (cv), A (cv), B (cv), C (cv)

| Setting | Values |
| --- | --- |
| WAYS | 2 to 3, 3 |
| ORDER | Forward*, Reverse |
| START | 1 to 3, 1 |
| GLIDE MS | 0 to 500, 15 |
| DEPTH | -100 to 100, 100 |

## Motion generators

### Universal LFO, Clocked and free waves

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| WAVE | Sine*, Triangle, Saw, Ramp, Pulse, Sample hold, Smooth noise, Sine fold, Stairs, Exponential, Bounce, Trapezoid |
| SKEW | 1 to 99, 50 |
| PROB | 0 to 100, 100 |

### Curve Lab, Drawable envelope

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| LOOP | Off, On* |
| BEND | -100 to 100, 0 |

### Wave Morph, Wavetable crossfade

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| WAVE | Sine*, Triangle, Saw, Ramp, Pulse, Sample hold, Smooth noise, Sine fold, Stairs, Exponential, Bounce, Trapezoid |
| INTO | Sine, Triangle, Saw*, Ramp, Pulse, Sample hold, Smooth noise, Sine fold, Stairs, Exponential, Bounce, Trapezoid |
| MORPH | 0 to 100, 50 |

### Phase Bank, Four phase offsets

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| WAVE | Sine*, Triangle, Saw, Ramp, Pulse, Sample hold, Smooth noise, Sine fold, Stairs, Exponential, Bounce, Trapezoid |
| SHIFT | 0 to 100, 25 |

### Random Walk, Bounded drift

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| STRIDE | 0 to 100, 25 |
| BIAS | -100 to 100, 0 |
| PROB | 0 to 100, 85 |

### Function Generator, Attack and decay

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| LOOP | Off, On* |
| ATTACK | 1 to 99, 25 |
| BEND | -100 to 100, -30 |

### Rhythm Shaper, Polymeter

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| BEATS | 1 to 32, 5 |
| OVER | 1 to 32, 4 |

### Harmonic LFO, Additive modulation

**In:** Reset (cv), Rate (cv), Shape (cv), Phase (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| DEPTH | -100 to 100, 100 |
| OFFSET | -100 to 100, 0 |
| PHASE | 0 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| STEPS | 0 to 64, 0 |
| UNIPOLAR | Off*, On |
| SECOND | 0 to 100, 50 |
| THIRD | 0 to 100, 30 |
| FOURTH | 0 to 100, 10 |

## Nature

### Motion Field, Particle flow field

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |
| FIELD | Vortex*, Crosswind, Figure 8, Drawn |

### Gravity, Attraction and repulsion

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |
| REPEL | Off*, On |

### Orbit, Orbital motion

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |

### Pendulum, Coupled pendulums

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |
| DOUBLE | Off, On* |

### Swarm, Flocking

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |
| SEPARATE | 0 to 100, 65 |
| ALIGN | 0 to 100, 40 |
| COHERE | 0 to 100, 60 |

### Springs, Mass and spring chain

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |

### Wind, Wind currents

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |

### Ripple, Interacting waves

**In:** Reset (cv), Rate (cv), Focus X (cv), Focus Y (cv), Impulse (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), Speed (cv), Accel (cv), Direction (cv), Distance (cv), Phase (cv), Age (cv), Collision (cv), Density (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| PARTICLES | 1 to 256, 5 |
| FORCE | 0 to 100, 75 |
| STIR | 0 to 100, 25 |
| SPREAD | 0 to 100, 65 |
| DRAG | 0 to 100, 12 |
| BOUNCE | 0 to 100, 88 |
| EDGE | Reflect*, Wrap, Absorb |
| SPACE | 2D*, 3D |
| FOLLOW | 1 to 256, 1 |
| FOCUS X | -100 to 100, 0 |
| FOCUS Y | -100 to 100, 0 |

## Chaos

### Attractor, Lorenz, Rössler, Aizawa, Thomas

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| SYSTEM | Lorenz*, Rossler, Aizawa, Thomas |
| DRIVE | 0 to 100, 50 |

### Logistic, Logistic map

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Fractal, Julia and Mandelbrot

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| SET | Julia*, Mandelbrot |
| ZOOM | 0 to 100, 20 |

### Cellular, Cellular automaton

**In:** Reset (cv), Rate (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| RULE | 0 to 255, 90 |

### Reaction, Reaction diffusion

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Hénon, Quadratic map

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Topology, Torus coordinates

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Chaos Network, Coupled logistic maps

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

## Life

### Evolution, Selection and mutation

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| MUTATE | 0 to 100, 12 |
| TARGET | 0 to 100, 60 |

### Forest, Recursive branches

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Colony, Resource competition

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Mycelium, Branching network

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Predator, Predator and prey

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Migration, Seasonal flock

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Growth, L-system

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

### Emergence, Phase synchronization

**In:** Reset (cv), Rate (cv), Shape (cv), Notes (notes)<br>
**Out:** X (cv), Y (cv), Z (cv), W (cv)

| Setting | Values |
| --- | --- |
| SYNC | Off*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| RATE HZ | 0.01 to 500, 1 |
| SEED | 1 to 65535, 17 |
| AMOUNT | 0 to 100, 50 |

## Motion processors

### Motion Vector Mixer, Four-way crossfade

**In:** A (cv), B (cv), C (cv), D (cv), X (cv), Y (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| X | -100 to 100, 0 |
| Y | -100 to 100, 0 |

### Quantizer, Scale and value steps

**In:** In (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| SCALE | Chromatic, Major, Minor, Harmonic, Dorian, Phrygian, Lydian, Mixolydian, Pent major, Pent minor*, Blues, Whole tone, Fifths, Octaves |
| ROOT | C*, C#, D, D#, E, F, F#, G, G#, A, A#, B |
| STEPS | 0 to 64, 0 |
| CHORD | None*, Major, Minor |

### Slew, Rise and fall

**In:** In (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| RISE MS | 0 to 5000, 100 |
| FALL MS | 0 to 5000, 300 |

### Comparator, Threshold gates

**In:** X (cv), Y (cv)<br>
**Out:** Above (cv), Below (cv), Rise (cv), Fall (cv)

| Setting | Values |
| --- | --- |
| LEVEL | -100 to 100, 0 |
| HYST | 0 to 100, 5 |

### Math Lab, Voltage operations

**In:** X (cv), Y (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| OP | Add*, Subtract, Multiply, Divide, Min, Max, Fold, Absolute, Sine |
| BIAS | -100 to 100, 0 |

### Audio Analysis, Bands and transients

**In:** Audio (audio)<br>
**Out:** Level (cv), Transient (cv), Low (cv), High (cv)

| Setting | Values |
| --- | --- |
| ATTACK MS | 1 to 500, 5 |
| FALL MS | 1 to 2000, 120 |
| THRESH | 0 to 100, 20 |

### State Grid, Four corner morph

**In:** X (cv), Y (cv)<br>
**Out:** X (cv), Y (cv)

| Setting | Values |
| --- | --- |
| X | -100 to 100, 0 |
| Y | -100 to 100, 0 |
| A X | -100 to 100, -100 |
| A Y | -100 to 100, -100 |
| B X | -100 to 100, 100 |
| B Y | -100 to 100, -100 |
| C X | -100 to 100, -100 |
| C Y | -100 to 100, 100 |
| D X | -100 to 100, 100 |
| D Y | -100 to 100, 100 |

### Mod Matrix, Four CV routes

**In:** X (cv), Y (cv), Z (cv), W (cv), Control (cv)<br>
**Out:** A (cv), B (cv), C (cv), D (cv)

| Setting | Values |
| --- | --- |
| A FROM | X*, Y, Z, W |
| A DEPTH | -100 to 100, 100 |
| A OFFSET | -100 to 100, 0 |
| A MIN | -100 to 100, -100 |
| A MAX | -100 to 100, 100 |
| A CURVE | -100 to 100, 0 |
| A DEAD | 0 to 100, 0 |
| A HYST | 0 to 100, 0 |
| A STEPS | 0 to 64, 0 |
| A MS | 0 to 2000, 0 |
| A MODE | Bipolar*, Unipolar, Multiply, Hold |
| B FROM | X, Y*, Z, W |
| B DEPTH | -100 to 100, 100 |
| B OFFSET | -100 to 100, 0 |
| B MIN | -100 to 100, -100 |
| B MAX | -100 to 100, 100 |
| B CURVE | -100 to 100, 0 |
| B DEAD | 0 to 100, 0 |
| B HYST | 0 to 100, 0 |
| B STEPS | 0 to 64, 0 |
| B MS | 0 to 2000, 0 |
| B MODE | Bipolar*, Unipolar, Multiply, Hold |
| C FROM | X, Y, Z*, W |
| C DEPTH | -100 to 100, 100 |
| C OFFSET | -100 to 100, 0 |
| C MIN | -100 to 100, -100 |
| C MAX | -100 to 100, 100 |
| C CURVE | -100 to 100, 0 |
| C DEAD | 0 to 100, 0 |
| C HYST | 0 to 100, 0 |
| C STEPS | 0 to 64, 0 |
| C MS | 0 to 2000, 0 |
| C MODE | Bipolar*, Unipolar, Multiply, Hold |
| D FROM | X, Y, Z, W* |
| D DEPTH | -100 to 100, 100 |
| D OFFSET | -100 to 100, 0 |
| D MIN | -100 to 100, -100 |
| D MAX | -100 to 100, 100 |
| D CURVE | -100 to 100, 0 |
| D DEAD | 0 to 100, 0 |
| D HYST | 0 to 100, 0 |
| D STEPS | 0 to 64, 0 |
| D MS | 0 to 2000, 0 |
| D MODE | Bipolar*, Unipolar, Multiply, Hold |

## Utilities

### Voices

**In:** Notes (notes)<br>
**Out:** Pitch (cv), Gate (cv), Velo (cv), Mod (cv), Press (cv), Spread (cv), Timbre (cv), Slide (cv), Release (cv)

| Setting | Values |
| --- | --- |
| VOICES | 1 to 8, 8 |
| GLIDE MS | 0 to 1000, 0 |
| LEGATO | Off*, On |
| BEND | 0 to 24, 2 |
| UNISON | 1 to 8, 1 |
| DETUNE | 0 to 100, 15 |
| GLIDE BY | Time*, Rate |
| CARDS | Rested*, In turn, Lowest, Random, Same key |
| KEEP | Last*, Low, High, First |
| TOUCH | -100 to 100, 0 |
| VIBRATO | 0 to 100, 0 |
| VIB HZ | 0.5 to 12, 5.5 |

### Amp

**In:** In (audio), CV (cv), Velo (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LEVEL | 0 to 100, 100 |
| CV AMT | 0 to 100, 100 |
| VELO | 0 to 100, 60 |

### Estuary, Voltage mixer

**In:** 1 (cv), 2 (cv), 3 (cv), 4 (cv)<br>
**Out:** 1 (cv), 2 (cv), 3 (cv), 4 (cv), Sum (cv), Minus (cv)

| Setting | Values |
| --- | --- |
| AMT 1 to 4 | -200 to 200, 100 |
| PLUS 1 to 4 | -100 to 100, 0 |
| SLEW MS | 0 to 2000, 0 |
| LIMIT | Off*, -1 to 1, 0 to 1 |

### Braided River, Matrix mixer

**In:** 1 (audio), 2 (audio), 3 (audio), 4 (audio)<br>
**Out:** A (audio), B (audio), C (audio), D (audio)

| Setting | Values |
| --- | --- |
| 1 TO A | -100 to 100, 100 |
| 2 to 4 TO A | -100 to 100, 0 |
| 1 TO B | -100 to 100, 0 |
| 2 TO B | -100 to 100, 100 |
| 3 to 4 TO B | -100 to 100, 0 |
| 1 to 2 TO C | -100 to 100, 0 |
| 3 TO C | -100 to 100, 100 |
| 4 TO C | -100 to 100, 0 |
| 1 to 3 TO D | -100 to 100, 0 |
| 4 TO D | -100 to 100, 100 |

### Crossroads, Switch and fade

**In:** 1 (audio), 2 (audio), 3 (audio), 4 (audio), Step (cv), Place (cv)<br>
**Out:** Out (audio), A (audio), B (audio), C (audio), D (audio)

| Setting | Values |
| --- | --- |
| STEP BY | Cable*, 1/32, 1/16, 1/8, 1/4, 1/2, 1/1, 2/1, 4/1, 8/1 |
| WALK | Forward*, Backward, To and fro, Random |
| WAYS | 2 to 4, 4 |
| PLACE | 0 to 100, 0 |
| CV AMT | -100 to 100, 100 |
| BLEND | 0 to 100, 0 |
| SENDS | Input 1*, Out |

### Mix

**In:** A (audio), B (audio), C (audio), Return (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 100, 100 |
| B | 0 to 100, 100 |
| C | 0 to 100, 100 |
| RETURN | 0 to 95, 35 |

### Delay T10

[View full panel](EffectPanels.md#delay)

**In:** In (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| TIME MS | 1 to 1000, 330 |
| UNIT | ms*, Samples, cm |
| SAMPLES | 0 to 384000, 0 |
| CM | 0 to 34300, 0 |

### Audio in

**Out:** 1/2 (audio), 1 (audio), 2 (audio), 3/4 (audio), 3 (audio), 4 (audio)

| Setting | Values |
| --- | --- |
| GAIN DB | -36 to 36, 0 |
| CHANNELS | 1 – 4*, 5 – 8, 9 – 12, 13 – 16, 17 – 20, 21 – 24, 25 – 28, 29 – 32, 33 – 36, 37 – 40, 41 – 44, 45 – 48, 49 – 52, 53 – 56, 57 – 60, 61 – 64, 65 – 68, 69 – 72, 73 – 76, 77 – 80, 81 – 84, 85 – 88, 89 – 92, 93 – 96, 97 – 100, 101 – 104, 105 – 108, 109 – 112, 113 – 116, 117 – 120, 121 – 124, 125 – 128, 129 – 132, 133 – 136, 137 – 140, 141 – 144, 145 – 148, 149 – 152, 153 – 156, 157 – 160, 161 – 164, 165 – 168, 169 – 172, 173 – 176, 177 – 180, 181 – 184, 185 – 188, 189 – 192, 193 – 196, 197 – 200, 201 – 204, 205 – 208, 209 – 212, 213 – 216, 217 – 220, 221 – 224, 225 – 228, 229 – 232, 233 – 236, 237 – 240, 241 – 244, 245 – 248, 249 – 252, 253 – 256 |

### Audio out, Audio only

**In:** In (audio), CV1 off (cv), CV2 off (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| OUTPUT | 1/2*, 3/4, 5/6, 7/8, 9/10, 11/12, 13/14, 15/16, 17/18, 19/20, 21/22, 23/24, 25/26, 27/28, 29/30, 31/32, 33/34, 35/36, 37/38, 39/40, 41/42, 43/44, 45/46, 47/48, 49/50, 51/52, 53/54, 55/56, 57/58, 59/60, 61/62, 63/64, 65/66, 67/68, 69/70, 71/72, 73/74, 75/76, 77/78, 79/80, 81/82, 83/84, 85/86, 87/88, 89/90, 91/92, 93/94, 95/96, 97/98, 99/100, 101/102, 103/104, 105/106, 107/108, 109/110, 111/112, 113/114, 115/116, 117/118, 119/120, 121/122, 123/124, 125/126, 127/128, 129/130, 131/132, 133/134, 135/136, 137/138, 139/140, 141/142, 143/144, 145/146, 147/148, 149/150, 151/152, 153/154, 155/156, 157/158, 159/160, 161/162, 163/164, 165/166, 167/168, 169/170, 171/172, 173/174, 175/176, 177/178, 179/180, 181/182, 183/184, 185/186, 187/188, 189/190, 191/192, 193/194, 195/196, 197/198, 199/200, 201/202, 203/204, 205/206, 207/208, 209/210, 211/212, 213/214, 215/216, 217/218, 219/220, 221/222, 223/224, 225/226, 227/228, 229/230, 231/232, 233/234, 235/236, 237/238, 239/240, 241/242, 243/244, 245/246, 247/248, 249/250, 251/252, 253/254, 255/256 |
| GAIN DB | -60 to 12, 0 |

### Blend, Levels of four layers

**In:** A (audio), B (audio), C (audio), D (audio)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| A | 0 to 200, 100 |
| B | 0 to 200, 100 |
| C | 0 to 200, 100 |
| D | 0 to 200, 100 |
| A PAN | -100 to 100, 0 |
| B PAN | -100 to 100, 0 |
| C PAN | -100 to 100, 0 |
| D PAN | -100 to 100, 0 |

### CV Out, Arm in AUDIO

**In:** Pitch (cv), Gate (cv), Mod (cv)<br>

| Setting | Values |
| --- | --- |
| BUS | A*, B, C, D, E, F, G, H |
| MODE | Pitch*, Gate, Mod, Clock, Run, Reset |
| VOICE | 1 to 8, 1 |
| ROOT | 0 to 127, 60 |
| LEVEL V | 0 to 10, 5 |
| PPQN | 1 to 48, 4 |

### CV In, Enable in AUDIO

**Out:** Pitch (cv), Gate (cv), Mod (cv), Env (cv), Volts (cv)

| Setting | Values |
| --- | --- |
| INPUT | 1 to 256, 1 |
| FULL V | 0.25 to 12, 10 |
| ZERO mV | -500 to 500, 0 |
| ROOT | 0 to 127, 60 |
| GATE V | 0.1 to 10, 1.5 |
| RANGE V | 0.1 to 12, 5 |
| ATK MS | 1 to 1000, 5 |
| REL MS | 1 to 5000, 100 |

### Tributary, Mixer with CV

**In:** 1 (audio), 2 (audio), 3 (audio), 4 (audio), CV 1 (cv), CV 2 (cv), CV 3 (cv), CV 4 (cv), Master (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| LEVEL 1 to 4 | 0 to 100, 80 |
| PAN 1 to 4 | -100 to 100, 0 |
| MASTER | 0 to 200, 100 |

### River Delta, Voices apart

**In:** In (audio)<br>
**Out:** 1 (audio), 2 (audio), 3 (audio), 4 (audio), 5 (audio), 6 (audio), 7 (audio), 8 (audio)

### Confluence, Voices together

**In:** 1 (audio), 2 (audio), 3 (audio), 4 (audio), 5 (audio), 6 (audio), 7 (audio), 8 (audio)<br>
**Out:** Out (audio)

### Pulse Pilot, Follow CV

[View full panel](EffectPanels.md#pulse_follow)

**In:** Pulse (cv)<br>
**Out:** Edge (cv), BPM/300 (cv)

| Setting | Values |
| --- | --- |
| FOLLOW | Off*, Tempo |
| PPQN | 1, 2, 4*, 8, 12, 24, 48 |
| THRESH | 1 to 100, 50 |
| SMOOTH | 0 to 100, 50 |

### Surround 5.1, Surround panner

[View full panel](Surround51.md)

**In:** In (audio), Rotate (cv)<br>
**Out:** Front (audio), Rear (audio), C + LFE (audio)

| Setting | Values |
| --- | --- |
| AZIMUTH | -180 to 180, 0 |
| INPUT | Mono*, Stereo |
| WIDTH | 0 to 180, 60 |
| CENTER | 0 to 100, 100 |
| SPREAD | 0 to 100, 0 |
| LFE | 0 to 100, 0 |
| LFE HZ | 40 to 120, 100 |
| LEVEL | 0 to 100, 100 |
| CV DEG | -180 to 180, 180 |

## Proteins

### Protein osc 21, Build it yourself

**In:** Pitch (cv), Gate (cv), FM (cv), Mod (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| KNOB 1 to 8 | 0 to 1000, 500 |

### Protein F03, Build it yourself

**In:** In (audio), Cutoff (cv), Pitch (cv), Mod (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| KNOB 1 to 8 | 0 to 1000, 500 |

### Protein X17, Build it yourself

**In:** In (audio), Side (audio), Mod (cv)<br>
**Out:** Out (audio)

| Setting | Values |
| --- | --- |
| KNOB 1 to 8 | 0 to 1000, 500 |

### Protein modulator, Build it yourself

**In:** Gate (cv), Pitch (cv), In (audio), Mod (cv)<br>
**Out:** Out (cv)

| Setting | Values |
| --- | --- |
| KNOB 1 to 8 | 0 to 1000, 500 |
