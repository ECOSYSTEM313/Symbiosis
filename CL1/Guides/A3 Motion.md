# A3 Motion

Double-click **Open A3 Motion.command** in the CL1 folder. Compare **Plain**, **Late lift**, **Gradual lift** and **Short return**. The four rows use the same held A3 note as the A2 demo. Here the last three rows also change the timbre, width and room around the note. Leave room on the meter when stacking effects.

## Try your own phrase

1. Select **Plain** or a MIDI clip on a CL1 Morph track. Stop recording, choose **READ** and start with the **1/16** grid.
2. Choose **Automate → CL1 Morph → OPEN → A3**. You can start from **MORPH** instead. Your selected control leads the other five.
3. Compare **Original** with **Hear** and cycle **A3 1/3** for alternatives. Try changing shape, depth, timing and return. The editor displays the lead curve. Hear includes all six. Cycling replaces the current draft, including tweaks.
4. Choose **Keep** to write six editable lanes together. Open each lane to adjust individual points. A single **Undo** removes the group. **Cancel** discards the draft.

| Control | What to listen for |
|---|---|
| OPEN | Filter movement through the current scene's modulation routing |
| MORPH | Movement between the two selected instrument scenes |
| WAVE | A shift in the wavetable layer's color and balance |
| FM DEPTH | A change in FM index and blend that eases before the return |
| WIDTH | Stereo side level, from mono at 0 through original width at 50 to twice the sides at 100 |
| ROOM SEND | A slightly delayed bloom into Morph's internal stereo room |

Room Send is local to Morph. It leaves mixer sends, Rev and Great Basin untouched. At zero, existing reflections can finish ringing. The other new controls default to zero except Width, which defaults to 50.

## When A3 is unavailable

All six destinations must be free on the same Morph. Existing clip points, Song automation and macro assignments are protected. Use A2 for one free lane if you want to keep automation on the others. Keep requires space for 30 points and six lanes. Reopen A3 if the project or any resting value changes.

A3 reads the explicitly selected clip in memory. Use 1–256 simple notes without conditional triggers, repeats or probability changes. Original and Hear play isolated Morph from clip zero for clips up to 12 seconds. Stop transport for comparison. Play the kept clip through the entire rack to include downstream effects. No training, feedback logging, uploads or background listening occur.

## Build the preview

From the Symbiosis checkout run the following commands.

```sh
CL1/Tools/zig build install -p zig-out/cl1-a3
zig-out/cl1-a3/Symbiosis.app/Contents/MacOS/Symbiosis render \
  "zig-out/cl1-a3/A3 Motion.wav" 4 "$PWD/CL1/A3 Motion.symbiosis" saved
```
