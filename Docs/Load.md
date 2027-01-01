# Find a heavy track

1. Click **LOAD** beside **SETTINGS** in the bottom bar. Play the part of the song that strains your system.
2. Compare the bars under track names in the clip grid. A full bar represents the entire time available to render one audio block. Amber starts at 5% per track and red at 20%.
3. Select a track and open **DEVICES**. The left card gives its total and names the heaviest device. The percentage in a device title shows that device's share. Room permitting, the same figure appears in **RACK**.
4. On an eligible track, use **FREEZE** in the card to render it. **UNFREEZE** brings back the devices for editing. Click **LOAD** again to stop sampling.

LOAD starts off. It runs locally and makes no project changes. A dash means there is no current measurement, including while the engine rests.

## What the numbers measure

Each percentage estimates the elapsed time of processing a device and its incoming signals divided by the time available at the current sample rate. A value of 10% at 48 kHz means about 133 μs per 64 frames. Device meters can exceed 100%. A rack's drum pads are included in their parent. A device belongs to the track that owns it even if a cable routes its output elsewhere.

The live engine samples one in sixteen internal blocks. A feedback loop runs one frame at a time. Its estimate comes from one rotating frame per sampled block, so small feedback devices are particularly sensitive to timer resolution. The display averages each new reading into the previous estimate with weight 1/8. Graph changes and a fresh enable start new averages.

Use the overall audio meter to check the actual callback budget. Device estimates exclude shared work such as scheduling, the final output mix and recording taps. They can also include time the audio thread spent waiting to run. They are intended for finding expensive tracks, not measuring hardware throughput.
