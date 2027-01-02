# Ambience and plate density

[Research index](../../../Research.md) · [Glass Nave 80](../../GlassNave.md) · [Vesper R12](../../vesper80.zig)

## Short room and plate density

Can a compact room and a plate feel different at the same decay setting? Send the same single pulse to each fresh instance at `MIX` 100.

**Vesper R12.** Start with `MODE` Grand Hall, `SIZE` 20, `DECAY MS` 850, `PRE DELAY` 0 and `MOD` 0. Use the small hall as a room proxy, then switch to Foil Plate. Keep `DIFFUSE` fixed.

**Glass Nave 80.** Set `SIZE` 20, `PRE MS` 0, `MOTION` 0, `COLOR` 0, `BASS MULT` 100 and `DAMP` 0. Compare Ambience and Plate with `DECAY MS` 850. Then repeat at matched tank decay. Ambience scales the setting by 0.31 and Plate by 0.90, so **2790 ms in Ambience and 961 ms in Plate** each give a nominal 865 ms tank decay. In Plate, vary `RESONATE` from 0 to 65 to hear the separate modal contribution.

## Measure the attack

Mark the first arrival and calculate the fraction of total wet energy in the following 80 ms. Use the same capture length for both modes and match total energy on listening copies. The early reflections, path lengths and plate resonances can still differ when tank decay matches.
