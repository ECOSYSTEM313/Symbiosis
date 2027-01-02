# Drum keys

Open a MIDI clip on a [Drum Station](DrumStation.md) track. Choose **DRUMS → MODULES** to edit each drum’s 4×4 keys in place. Count across from the top left. Playing a step selects its pad. In the device strip, **4x4 PADS** shows one row of sixteen keys beside the mixer. **32 STEPS** shows two consecutive rows. Standalone drum synths and Wolf 16 keep their own sixteen keys.

![Drum Station showing five lit steps on pad eight, with the color swatches below the keys](DrumStationStrip.png)

1. Tap a key to add a sixteenth note. Tap it again to remove the hit. Drag from an empty key to paint several hits, or start on a lit key to erase them. Dragging stays on that row and page.
2. Use the arrows to turn pages. Each arrow moves 16 steps in the single row or 32 steps in the paired rows. Switching to a single row keeps the last edited half visible. The last page disables keys beyond the clip length. **FOLLOW** tracks playback. A white bar below a Retro key or a teal bar across a Chrono tile marks the playhead.
3. Choose a swatch below the keys. The first three palettes are classic groups of orange, red, yellow and white, neon groups, and a rainbow. The other nine use one color each. The palette applies across the window and leaves the clip unchanged.
4. Open **STEPS** for velocity, timing and repeats. A dim key with a dot represents a generated hit. Use **DRUMS TO NOTES** to convert the current drum pass before editing those hits.

![The same two-row pattern lit in classic, neon and rainbow colors, with the current swatch outlined](DrumKeys.png)

Choose **RETRO** for lit switches or **CHRONO** for flat tiles with velocity bars. The appearance follows the keys, modules and **STEPS** grid in the same window. In Chrono, the top-left mark shows a written hit and the top-right dot shows a generated one. Both looks edit the same notes. You can switch halfway through editing a clip.

![Chrono keys with a velocity bar on each hit](DrumKeysChrono.png)

The keys edit the open clip. Switching scenes changes the pattern. All Drum Station views use the drum lane and the kit’s MIDI map. For manual patching, connect the track’s drum lane or **ALL** to the kit. On a standalone drum, **KEY** selects a MIDI note. At zero the voice listens to every note, and the keys edit MIDI 36. Assign distinct **KEY** values to separate standalone drums that share a note cable. A direct connection to a single track lane uses that lane. With **ALL**, the keys use the drum lane.

Select the owning track before editing. Recording and frozen tracks block changes. When several notes share a step, pitch and lane, one press removes just one onset.
