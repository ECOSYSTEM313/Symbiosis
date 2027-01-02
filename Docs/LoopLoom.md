# Loop Loom

[![Loop Loom controls](EffectPanels/loop_loom.png)](EffectPanels.md#loop_loom)

Loop Loom records a stereo performance into a repeating loop. Add it after the live input, instrument or pedal chain you want to capture. Look under **Audio effects → Delay and reverb**. Use the device view or the wide rack panel for the transport.

**The take lives in RAM.** Saving a project preserves the controls. Record the looper output onto an audio track before removing the device or closing or reopening the project. CLEAR also discards the take.

## First loop

1. Leave MONITOR at 100 to hear the incoming performance. Use 0 if you already hear the source on another path.
2. Set QUANT to Free, or start the song and choose Beat or Bar.
3. Press **REC** at the start of the phrase. The red display counts the recorded time against available capacity.
4. Press **PLAY** where the loop should wrap. The green display shows the read position and loop length. The scope shows the most recent 1.2 seconds of loop activity.
5. Press **DUB** and play another part. Press **DUB** again or **PLAY** to leave overdub. The existing loop keeps playing throughout.
6. Use **UNDO** to remove the most recent overdub, including a partial pass or multiple turns made before leaving overdub. Starting another overdub replaces that undo point.

## Transport

| Button | Result |
| --- | --- |
| REC | Starts an empty take. A second press closes the loop. With an existing loop, REC toggles overdub. |
| PLAY | Closes a recording, ends overdub or starts a stopped loop from its beginning. During ordinary playback, PLAY restarts the loop. |
| DUB | Opens or closes a layer without changing loop length. From stopped, it starts at the beginning. |
| STOP | Stops playback and returns to the start. During the first recording it finishes the take and stops. |
| UNDO | Immediately restores the audio from before the last overdub, including while that overdub is active. |
| CLEAR | Immediately clears the loop and its undo point. Input monitoring remains available. |

The **Punch** CV jack accepts a rising gate above 0.5, rearming below 0.2. Successive pulses record, play, overdub, then return to play. One pulse from stopped resumes playback. Holding a gate high sends only one command.

## Timing and sound

- **QUANT** places record, play, dub and stop on the next host beat or four-beat bar. An amber cue shows the queued action. Press the same action again to cancel it or choose another to replace it. Free timing is immediate. With the song stopped there is no moving grid, so the looper responds immediately.
- **SYNC** at Tempo follows changes in tempo by varying playback speed. Pitch changes too. The range is one-quarter to four times the original speed. Off keeps the recorded rate. The loop transport can run independently while the main song is stopped.
- **REVERSE** changes playback and overdub direction. Starting a reversed loop begins with the last captured frame.
- **MONITOR** controls live input level independently of what is captured. **LOOP DB** sets the level of the recorded return. Reduce either if the two paths overload the next device.
- **FEEDBACK** applies while overdubbing. At 100 each pass adds new audio. At 50 each touched portion of the older layer loses half its amplitude. At 0 the new input replaces the previous sound.
- **SEAM MS** fades the playback edges to suppress clicks without shortening the phrase. Set it to 0 for an exact sample loop. The maximum fade on a short take is one quarter of its length.

## Limits and implementation

Each instance reserves two stereo buffers for up to 60 seconds or 2,880,000 frames, whichever comes first. That allows 60 seconds at 44.1 and 48 kHz, 30 seconds at 96 kHz and 15 seconds at 192 kHz. The first recording closes automatically at capacity.

The [audio engine](../src/fx/loop_loom.zig) uses 256-frame copy-on-write pages. The first write to a page in a layer preserves the preceding audio in the other buffer. One small bank map captures the undo point, even across multiple revolutions. The [panel](../src/app/ui/loop_loom.zig) sends button presses through a bounded command queue and reads an atomic meter. Recording and playback perform no heap allocations.

Run `CL1/Tools/zig build test-fx -- "Loop Loom"` and `CL1/Tools/zig build test-app -- "Loop Loom"` from the repository root for the DSP and panel checks.
