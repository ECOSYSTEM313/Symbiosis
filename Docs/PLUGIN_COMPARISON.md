# Popular plug-ins against our own devices

A shop list of well-known effects, compared on 1 January 2027 with what Symbiosis already has. It is for choosing what to build next. The comparison is by what each one is known to do and what our code does. We didn't run any of the plug-ins and didn't compare the sound.

## What was chosen

**Pitch mapping of whole chords**, as in PITCHMAP and PITCHMAP::COLORS. Nothing we had could do it: Philomel P11 tunes one voice and leaves chords alone. It is now [Concord P16](GUIDE.md#pitch-mapping).

## The list

| Plug-in | What it is for | Ours | State |
| --- | --- | --- | --- |
| PITCHMAP, PITCHMAP::COLORS | Moves the notes inside a mix | Concord P16 | **Built now** |
| MAutoAlign | Lines up several microphones in time and phase | None as a device. Interfaces can be aligned on the audio page | **Gap, next** |
| Snapback | Adds a sample at each drum hit | None as one device. Starling P06 hears beats and can play pads | **Gap** |
| RC-20 Retro Color | Noise, wobble, drive, bits, space and dropouts in one | Lodestone X03, Crusher X10, Regolith X12 and a reverb, as a chain | One panel for all is missing |
| ShaperBox 3 | Drawn curves for many effects at once | Steps M07 (level, filter, pan, drive), Drawn Ducker, Time Bender | One curve at a time, no width or reverb |
| MORPH 3 PRO | Blends two sounds into one | Amethyst P08 | Covered in part |
| Little AlterBoy, Monstrum | Pitch and throat of a voice | Philomel P11, Kelpie P13 | Covered |
| MResonanceKiller | Takes resonances down | Pebble D06, Resonances | Covered |
| Trackspacer | Makes room for another track | Pebble D06, Side ducks | Covered |
| Distressor, LA-2A, Royal Compressor | Vintage compressors | Twelve star compressors, Vintage D02 | Covered |
| HalfTime, Relooper, MRhythmizer | Half speed, repeats, gating | Time Bender, DICE T11, Rattle T07, Steps M07 | Covered |
| Tape, Decapitator, Saturate | Tape and saturation | Lodestone X03, Hearth X04, Glowworm X02, Timber D11 | Covered |
| AmpliTube 5 | Guitar and bass rigs | Buttes X18, Whales X19 | Covered with fewer models |
| EchoBoy | Many echo models | Canyon T04, Horizon T14, Oil Can T13, Twin Delay | Covered |
| Portal, Fractal | Grain effects | Pollen T03, Garnet X20 | Covered |
| Dimension, Poly Space | Reverbs | Basin R03, Caves R02 and others | Covered |
| Decimort 2 | Fewer bits | Crusher X10 | Covered |
| Weiss Deess | De-esser | Still D17, Pebble D06 | Covered |
| Limiter 6, Elevate, Xtra Loud | Loudness | Firmament D09, Timber D11, Chimera D12 | Covered in part: no limiter with many bands |
| Voice of God, SubBass Doctor 808 | Low end | Bedrock E18 | Covered |
| VISION 4X, MMultiAnalyzer | Spectra of several tracks | Emerald | Covered |
| Dream FX Rack, Tetrasonic, Softube and Karanyi bundles | Collections | Device chains | Not compared one by one |

## Order for what is left

1. **Aligning microphones**: the measuring part exists for interfaces in `src/rack/input_alignment.zig`. It would need to work on recorded clips.
2. **A sample at each hit**, for drums that lack punch.
3. **One panel of wear**: noise, wobble, drive, bits, space and dropouts, with one knob for all of them.
