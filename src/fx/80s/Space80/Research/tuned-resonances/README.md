# Tuned resonances

[Research index](../../../Research.md) · [Glass Nave 80](../../GlassNave.md) · [Vesper R12](../../vesper80.zig)

## Tuned resonances and spaced arrivals

Compare a single pulse with three pulses spaced 37 ms apart. Use fresh instances and record at least six seconds of wet output per take.

**Glass Nave 80.** Load **Minor Ninth Space** and set `MIX` to 100. Check `MODE` Chords, `CHORD` Minor 9, `ROOT` 48 and `RESONATE` 82. Repeat at `ROOT` 60. These root notes give about 130.8 and 261.6 Hz. The eight resonators feed both the stereo output and the tank. Repeat at `RESONATE` 0 to identify peaks that survive without that bank.

**Vesper R12.** Set `MODE` Sanctuary, `DECAY MS` 5000, `DIFFUSE` 22, `MIX` 100 and `MOD` 0. Repeat at `MOD` 40.

Look for peaks that last at least 500 ms after the last pulse. Which peaks transpose with the root? Which change when the pulse spacing or modulation changes?

## Compare the output stage

In the first Glass Nave setup, set `COLOR` to 100 and compare `CONVERTER` Studio and SAR 16 using the same input. At a 48 kHz host rate, [SAR 16](../../converter.zig) uses an ideal 16-bit quantizer, a 33.85 kHz sampling clock and 12 kHz filters on the wet output. Check the attack spectrum and quiet tail separately. The resonators continue to run at 48 kHz.
