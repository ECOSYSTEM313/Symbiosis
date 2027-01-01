# S5 Studio

See [S5.2 Spectral Workstation](S5%20Workstation.md) for the expanded native editor and four additional modulation routes.

Open **CL1 → Open S5 Studio.command**. Select CL1 Morph in **Devices** and click **S5 / Expand**. The first four tabs cover all 64 Studio settings. The rack shows twelve controls per full page. The starter opens on Afterglow with no clips, ready for your keyboard. The original twelve parameter slots still work with A1, A2 and A3. Start at a comfortable monitoring level.

## First minute

1. Hold a chord. Move **MORPH** slowly. Afterglow starts in **Spectrum** mode, which blends the oscillator colors, weights, balance, fold and metal while keeping scene A's envelope, filter character, tuning, modulation and effects. Switch **BLEND MODE** to **Full** to move all continuous scene fields. Different B tuning at the endpoints can create a pitch glide in Full.
2. For a wider sound try **B CENTS** near −8 and **UNISON** around +20. Try **B ORBIT** to sweep the second layer through analog, table and FM. **WAVE** brings up layer B's color and balance. With **SYNC** on, adjust **B TUNE** to hear the harmonics change.
3. For bass, load **S5 Rubber Bass**. Slowly open **CUTOFF**, add **SUB** and increase **BRIGHT**. For a hollow lead, turn up **ODD EVEN**. **H2** and **H3** change the second and third harmonics by up to 18 dB either way.
4. Try **PULSE** before moving **PULSE WIDTH** or **PWM**. Try **FM DEPTH** before **FM RATIO**. Use **NOISE TONE** with **NOISE** for a breathier attack. Turn down **LEVEL** if several notes together push the meter too high.
5. To play expressively, enable MPE on the input and send pressure, pitch bend and CC74 or CC73. **PRESS CUT** adds pressure control of cutoff. The standalone Motion audition renders plain clip notes. Use normal playback to check expression.

## Reading the controls

Signed trims start at zero relative to the blended scene. A positive trim moves a normalized value toward its maximum and a negative trim toward its minimum. **B TUNE** adds semitones and **B CENTS** adds fine tuning. The combined tuning is limited to two octaves either way. **ATTACK**, **DECAY** and **RELEASE** are time trims. About +17 doubles the time and −17 halves it within the engine's range. **ENV AMT** and **ENV TIME** control the cutoff transient. **LFO RATE** also sets the orbit and PWM speed. **DAMPING** and **GRAIN** shape the string and body resonances.

The harmonic controls affect the two learned layers before normalization. **TILT** rotates their balance around the fourth harmonic. Positive **ODD EVEN** attenuates even harmonics and negative values attenuate odd harmonics. Positive **BRIGHT** adds upper harmonics on the analog part when pitch and sample rate allow. FM sidebands, sub, pulse and noise have their own signal paths.

## Patches and comparison

Use the CL1 folder under the **CL1 Morph** preset browser. The comparison WAV in `zig-out/cl1-s5-studio` uses the same held note in four-second segments with level adjustment for listening.

| Start | Patch | Listen for |
|---|---|---|
| 0 s | Earlier Morph starter | Reference |
| 4 s | S5 Afterglow | Slow stereo movement and sub |
| 8 s | S5 Carbon Sync | Hard sync and moving cutoff |
| 12 s | S5 Copper String | Plucked resonant body |
| 16 s | S5 Frost Wires | Metallic FM decay |
| 20 s | S5 Hollow Keys | Suppressed even harmonics |
| 24 s | S5 Neon Reed | Moving pulse width |
| 28 s | S5 Rubber Bass | Short envelope and octave below |
| 32 s | S5 Velvet Static | Filtered air and slow attack |

## Start from a note

Double-click **Analyze S5 Note.command**. Select one dry sustained mono or stereo WAV you have permission to use. Supply the fundamental in Hz and a start time in seconds. A3 is 220 Hz, A4 is 440 Hz. Choose a steady quarter-second away from the attack. The tool needs at least eight cycles and a clear fundamental. It saves a new Morph preset without embedding samples or the source path. It refuses to replace an existing file.

Open **S5 Spectrum.html** locally. Load the preset from `~/Music/Symbiosis/Presets/CL1 Morph/CL1`, draw the harmonic gains and save a copy to that folder. Reopen the Morph preset browser and audition it. This offline editor changes eight groups across harmonics 1–32. A single measurement cannot recreate a full recording, its phase, noise or changing envelope. No session scanning, uploads or training occur.

## Rebuild

From the Symbiosis checkout with CL1 beside it, run the following commands.

```sh
CL1/Tools/zig build install -p zig-out/cl1-s5-studio
CL1/Tools/zig build-exe -OReleaseSafe --dep cl1 \
  -Mroot=../CL1/docs/symbiosis/S5Source.zig -OReleaseSafe -Mcl1=../CL1/src/root.zig \
  -femit-bin=zig-out/cl1-s5-studio/s5-source
CL1/Tools/install_presets.sh
```
