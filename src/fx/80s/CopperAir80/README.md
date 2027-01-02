# Copper Air 80

[80s FX](../README.md) · [Rack panel](../../../../Docs/EffectPanels.md#copper_air80) · [Zig source](copper_air.zig)

Two bucket-brigade delays sweep in opposite directions. Use this chorus to spread a keyboard or guitar while keeping the low end near the center.

## Try it on electric piano

Hold a chord in **Float** with **SPEED** at 100%, **DEPTH** at 45%, **WIDTH** at 120%, **CROSS** at 30% and **MIX** at 35%. Raise **BASS HZ** from 140 to 320 Hz and listen for the lower notes to move toward the center.

## Controls

- **MODE** sets the base sweep. At 100% speed, Silk runs at 0.21 Hz, Float at 0.37 Hz, Wide at 0.54 Hz and Rush at 0.91 Hz. **DEPTH** sets the delay excursion.
- **WIDTH** spreads the upper band. **CROSS** subtracts some of the opposite channel in that band. Below **BASS HZ**, the wet signal retains 15% of its side level.
- **DRIVE DB** pushes the bucket stages harder. **COMPAND** applies linked input compression and output expansion. **NOISE** adds hiss.
- **Clock CV** changes the delay time. With **CV AMT** at 100%, +1 halves the time and −1 doubles it, bounded to 3–24 ms.

High cross settings can thin the sound in mono. Check the summed signal before committing a wide patch.
