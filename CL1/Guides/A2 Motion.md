# A2 Motion

Double-click **Open A2 Motion.command** in the CL1 folder. The starter opens with the same held note as Motion and Circuit. Play the four rows to compare Plain, Late lift, Gradual lift and Short return. The last three are the ranked suggestions for this single held note. Pick **Plain** to try the controls. Use a clip with changing pitch or dynamics to hear how the suggestions follow a phrase.

1. Stop recording and select an existing MIDI clip on the CL1 Morph track. Choose **READ** and a **1/16** grid. Try four bars or fewer for the first audition.
2. Choose **Automate → CL1 Morph → OPEN → A2**. You can also use **MORPH**. Choose an empty lane. A1 remains available for manual gestures.
3. Compare **Original** and **Hear**. Click **A2 1/3** to cycle through the available suggestions. Changing the suggestion discards any manual tweaks to the previous draft.
4. Adjust shape, depth, timing and return length. **Keep** writes five ordinary points in one undo step. **Cancel** leaves the lane empty. You can move the points normally after keeping them.

For a quick comparison, try a phrase that climbs and gets louder, then one that falls away. A2 tends to open the control on a rise and close it on a fall. Strong late accents can prompt a short Answer. A knob at its minimum cannot dip. Set it around halfway to allow either direction.

## What A2 sees

Clicking A2 uses the selected clip's note starts, durations, pitches and velocities in memory. The model is frozen. There is no recording, background analysis, upload, collection of Keep choices or training in the DAW. The examples used to train this version were synthetic.

A2 accepts 1–256 simple notes. Repeats, conditional triggers and chance settings below 100% are unsupported. If the grid collapses two corners, choose a finer grid. Song overrides, existing automation and macro ownership protect the lane from replacement.

**Hear** renders up to 12 seconds from clip zero on an isolated Morph. Stop transport to hear it alone. Downstream effects and the mixer are omitted. Play the kept lane through your rack to check the full sound.

## Build locally

From the Symbiosis checkout run the following command. The launcher looks for this specific build.

```sh
CL1/Tools/zig build install -p zig-out/cl1-a2
```
