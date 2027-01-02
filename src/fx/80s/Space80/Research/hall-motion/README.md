# Hall motion and converter color

[Research index](../../../Research.md) · [Glass Nave 80](../../GlassNave.md) · [Vesper R12](../../vesper80.zig)

## Separate moving reflections from converter color

How much motion keeps a sustained note from settling into a few audible pitches? Use a one-second 440 Hz burst at −18 dBFS followed by six seconds of silence. Keep `MIX` at 100 on both devices.

| Device | Setup | Change between takes |
| --- | --- | --- |
| Glass Nave 80 | `MODE` Random Hall, `DECAY MS` 4200, `SIZE` 70, `DIFFUSE` 75, `WANDER` 38, `COLOR` 0 | `MOTION` 0, then 55 |
| Vesper R12 | `MODE` Grand Hall, `DECAY MS` 4200, `SIZE` 70, `DIFFUSE` 75 | `MOD` 0, then 55 |

Track dominant frequencies and left/right correlation in overlapping 100 ms windows after cutoff. Repeat with three different burst start times. Compare changes within each device, since the two modulation scales differ.

## Hear the wet converter

Load **Blue Glass** in Glass Nave 80. Set `MIX` and `COLOR` to 100. Feed a saved 100 ms broadband noise burst to a fresh instance for each take. Keep the start time fixed so the seeded motion repeats. Compare `CONVERTER` Studio and Float 12, then repeat at a quieter input level.

At 48 kHz, [Float 12](../../converter.zig) samples the wet return at 25.6 kHz with 8.8 kHz filters and a signed 12-bit word. Five gain ranges switch with hysteresis. Compare high-frequency loss during the attack and the quiet end of the tail. Set `COLOR` to 0 as a control. Both profiles should then give the same return. The feedback lines run at the host rate throughout.
