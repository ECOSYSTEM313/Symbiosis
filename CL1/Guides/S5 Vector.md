# S5.4 Vector pads

![Vector mixer, LFO shapes and step offsets](../Preview/S5-Vector.png)

Double-click [Open S5 Vector.command](../Open%20S5%20Vector.command). Select CL1 Morph, connect a keyboard or press **M**, then choose **S5 / Expand → Vector**. The starter opens on Inland Sea. Play a low chord for 15 seconds. The project contains no clips. Save As keeps the original available.

## Play the four corners

The mint crosshair sets the center of the movement. Drag it while holding notes. Double-click to return to center. The orange square follows the modulated position when audio is running.

| Position | Source | First adjustment |
|---|---|---|
| Upper left | Coral Reef divide-down bank | Select Pulse and increase Div PWM. Raise Div Peaks for moving resonances. |
| Upper right | GLIESE wavetable and wave terrain | Set Table ID to Sine, choose PD saw and raise Warp. Bring up Terrain for a second texture. |
| Lower left | Lark choir | On Voices, try Vowel Path set to Return, a low Register and long Vowel Glide. |
| Lower right | Driftwood and Bulrush | On Acoustic, choose Bowl or String and Bow. Raise Pipe Mix for reed, lips or air jet. |

**Pad Mix** moves from the original S5 to the new sources. Older sounds start at zero. **Vector Amt** at zero lets all four corners play together at their individual levels. At 100 the corners isolate each group when movement is off. To hear one source, set X Depth, Y Depth, Step to X and Step to Y to zero, then move fully into a corner. **Scan Wave** and **Terrain** have separate levels. **Physical** sets the combined level for the fourth corner. **Pipe Mix** at zero gives the resonant body alone and at 100 gives the pipe alone.

**PCM 16** blends in a 16-bit signal sampled at 24 kHz on a 48 kHz project. It adds grain and reduces the top end. Pad Tone darkens the sound before this stage. This is an emulation using local synthesis. It does not load a keyboard ROM. Reduce Level if several notes and wide stereo settings push the meter up.

## Build a slow movement

1. On **Pattern**, choose Drift at 8 bars for X and Sine fold at 4 bars for Y. Set depths to 32 and −21. Each axis has 36 shapes. The two graphs show one cycle each.
2. Set **Step Time** to 1/2 and **Chance** to 65. The eight bipolar steps set offsets. A skipped step holds the previous target and the clock advances. At 100 every step plays. At zero the target stays where it was.
3. On **Pad Env**, set Step Glide near 55, Step to X near 20 and Step to Y near −15. Change Pattern Seed for a new repeatable sequence of decisions. The seed does not change the LFO shapes. Set LFO Scan to move the table with X and the terrain with Y. LFO Vowel moves the mouth with Y. Slide Scan adds per-note slide.
4. Set Pad Attack to 34, Pad Decay to 42, Pad Sustain to 38, Second Rise to 56 and Late Level to 89. The sound falls back before swelling again. Release the chord during the swell to hear the tail.

The extended envelope runs through delay, attack, hold, decay to Pad Sustain, second rise to Late Level, then holds until release. Set Late Level equal to Pad Sustain for a conventional sustain. Pad Curve bends the ramps. The divider uses its own capacitor-style ADSR with the same attack, decay, sustain and release controls. The original S5 still uses its own Filter tab. Mallets sound clearest with short pad attacks. Retrigger after changing Exciter to hear a fresh strike.

## Eight starting sounds

| Start in comparison | Preset | Character |
|---|---|---|
| 0 s | Inland Sea | Slow divider, choir and bowed strings |
| 8 s | Reef Strings | Warm pulse bank with drifting peaks |
| 16 s | Glass Monastery | Bowl attack and glassy table |
| 24 s | Paper Lanterns | Air jet and bright vowels |
| 32 s | Cathedral Air | Returning vowel path and second swell |
| 40 s | Bit Garden | Stepped phase distortion and digital grain |
| 48 s | Bronze Rain | Struck plate with metallic table |
| 56 s | Polar Night | Long, dark terrain movement |

The comparison uses the same held note with listening levels adjusted. Find it in `zig-out/cl1-s5-studio/S5.4 Vector.wav`. Use the preset browser under **CL1 Morph → CL1** to compare in your session. The [Workstation rebuild instructions](S5%20Workstation.md) apply. This build uses the existing neural weights and does no recording, data collection or training.

The pad follows S5's six note slots, including pedal and note stealing. The divider has a shared oscillator clock and follows the first lane's global bend. It does not bend individual notes independently. The other sources follow per-note pitch within their native ranges. The pattern follows tempo and starts from its initial phase on reset. It does not seek to an absolute song bar. The S5 effects precede the pad blend. Room Send and Width follow it.
