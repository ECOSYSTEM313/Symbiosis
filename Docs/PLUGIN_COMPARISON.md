# Native effect coverage

This development review records which techniques the rack covered on 1 January 2027. It groups devices by the task they solve. We checked the features in code. We did no listening comparisons against other products.

## What was chosen

**Pitch mapping of whole chords** is available in [Concord P16](GUIDE.md#pitch-mapping). For single-voice correction use Philomel P11.

## The list

| Task | Native devices | State |
| --- | --- | --- |
| Moves the notes inside a mix | Concord P16 | **Built now** |
| Lines up several microphones in time and phase | None as a device. Interfaces can be aligned on the audio page | **Gap, next** |
| Adds a sample at each drum hit | None as one device. Starling P06 hears beats and can play pads | **Gap** |
| Noise, wobble, drive, bits, space and dropouts in one | Lodestone X03, Warble M10, Crusher X10, Regolith X12 and a reverb, as a chain | One panel for all is missing |
| Drawn curves for many effects at once | Steps M07 (level, filter, pan, drive), Drawn Ducker, Time Bender | One curve at a time, no width or reverb |
| Blends two sounds into one | Amethyst P08 | Partial |
| Pitch and throat of a voice | Philomel P11, Kelpie P13 | Covered |
| Takes resonances down | Pebble D06, Resonances | Covered |
| Makes room for another track | Pebble D06, Side ducks | Covered |
| Vintage compressors | Twelve star compressors, Vintage D02 | Covered |
| Half speed, repeats, gating | Time Bender, DICE T11, Rattle T07, Steps M07 | Covered |
| Tape and saturation | Lodestone X03, Hearth X04, Kiln X22, Glowworm X02, Timber D11 | Covered |
| Guitar and bass rigs | Buttes X18, Whales X19 | Guitar and bass heads |
| Many echo models | Canyon T04, Horizon T14, Oil Can T13, Twin Delay | Covered |
| Grain effects | Pollen T03, Garnet X20 | Covered |
| Reverbs | Basin R03, Caves R02 and others | Covered |
| Fewer bits | Crusher X10 | Covered |
| De-esser | Still D17, Pebble D06 | Covered |
| Loudness | Firmament D09, Timber D11, Chimera D12 | No multiband limiter |
| Low end | Bedrock E18 | Covered |
| Spectra of several tracks | Emerald | Covered |
| Collections | Device chains | Individual chains need review |

## Order for what is left

1. **Align microphones.** Adapt the interface measurements in [input alignment](../src/rack/input_alignment.zig) to recorded clips.
2. **Reinforce a drum.** Trigger a sample on each hit.
3. **Combine wear controls.** Link noise, wobble, drive, bit depth, space and dropouts to one knob.

## Tape modulation

The [modulation manual](https://goodhertz.com/wow-ctrl/manual/?v=3.7) and [tape controls overview](https://www.wavesfactory.com/audio-plugins/cassette/) informed the review. For speed changes across several tracks, use the same reel number on each Warble M10. Add Lodestone X03 for saturation and hiss.

| Control | Warble M10 |
| --- | --- |
| Rate, free and in time with the song | Yes |
| Shape of the sway | Six, with a reel and a warped record |
| Chance | Yes, and the same each time the song is played |
| Sides against each other | Yes, and a tilted head |
| Tape that sticks | Yes |
| Lost treble and holes | Yes |
| The same wobble on several tracks | Yes, by the number of the reel |
| A loop that repeats its flaws | Yes |
| Color, saturation and hiss of the tape | No, that is Lodestone X03 |
