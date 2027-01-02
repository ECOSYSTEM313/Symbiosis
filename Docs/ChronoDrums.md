# Chrono for drum clips

Select a MIDI clip and open **CHRONO → STEPS**. A track routed only to drums opens the rhythm editor automatically. A **DRUMS** assignment also opens rhythm controls on a plug-in or mixed rack. On a mixed track, playing a drum pad or selecting the drum input lane leaves the four generators available.

[![Circuit 16 in Chrono with one generator and three drum rows](ChronoDrums.png)](ChronoDrums.png)

The [Circuit 16 project](../Instruments/Drums/Circuit%2016.symbiosis) opens with an empty clip. Chrono previews the style before you enable **SEQUENCER**. Switch to **DRUMS → STEPS** to [write hits directly on any pad](DrumStation.md#build-a-kit).

## Choose the part for one clip

In the Clip sequencer, click the part name beside **SEQUENCER** to cycle through the parts the instrument can play. The same choice appears at the left of **CHRONO → STEPS**. Changing it sets the part for this track in this scene. Other scenes keep their own settings.

| Connected instrument | Default | Available parts |
| --- | --- | --- |
| Drum Station | Drums | Drums |
| Mono synth | Bass | Bass, Lead |
| Poly synth | Melody | Melody, Bass, Chords |
| Instrument plug-in | Melody | Melody, Bass, Chords, Drums |

Lead uses the Melody generator. To clear a clip choice, use **TRACKS → ROW → USE SONG**. An existing compatible assignment takes priority over the default. Mixed racks retain the four-lane editor so that separate instruments can play together. Recorded MIDI remains in the clip when you switch generators.

## Make a beat

1. Click the generator name next to **DRUMS** and choose a rhythm. Choose **Groove** below the grid to change its timing. The arrows step through the library. **USE DEFAULT** returns to the style.
2. The top row controls the whole step. The three rows below it start on MIDI keys **36**, **38** and **42**. Tap a square to add or remove just that key. The height of each bar shows velocity. The **−** and **+** buttons beside a row change which key it shows without moving existing hits.
3. Turn on **SELECT**, then click a hit to adjust **VEL** for that voice. **GATE**, **PROB** and **HITS** affect the entire step. Up to three hits fit on a step. Adding a fourth leaves the existing hits alone.
4. Use **LOCK** to protect a step. **STEP AUTO** restores the generated step. **LANE AUTO** restores all unlocked steps on the drum lane. Turning off **SEQUENCER** leaves played MIDI and edits in place.

The drum rows are views of one pattern. Your hits, locks and generator choices travel with the project. The three displayed keys reset when you switch clips.

## Work across tracks

**TRACKS** opens the scene overview, where key, chord following and **PLAYERS** apply across instruments. To return a mixed track to its own lanes, select **AUTO** for the assigned part. **ROW → USE SONG** clears a row override. Double-click the track name to return to its clip.
