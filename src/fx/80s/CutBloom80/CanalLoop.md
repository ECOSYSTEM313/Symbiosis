# Canal Loop 80

[Canal Loop 80](canal_loop.zig) combines a stereo echo with a retrospective sampler. Open **Audio effects → 80s FX → Canal Loop 80**. Use the triangle beside the power button to browse the five presets.

## Start with a sampler preset

Load **Endless Memory**, then play a short sound. The preset waits for audio and records a 1,500 ms window. Set `OVERDUB` to 0 to keep this first take intact. **Locked Transmission** captures 575 ms for a pitched one-shot. **Time Collapse** captures 960 ms for reverse playback in Stretch. These times describe the full recording before `START` and `END` trim it.

When a new instance starts in Loop, One Shot or Stretch, silence before the first note does not fill the take. Capture starts when either channel exceeds −100 dBFS, keeping one preceding frame if available. A noisy input can start capture immediately. `TRIGGER DB` controls **replay** independently. An explicit `GRAB` uses the rolling history even during silence. At `OVERDUB` 100 the first window can also fill with silence.

## Catch a sound from Delay

**Digital Dub** and **Split Echo** open in Delay. To capture a passage you just heard, use the following steps.

1. Start in **Delay** with `TIME MS` at 500. Play the sound to capture. Recording runs even with `FEEDBACK` at zero. Use `MIX` 100 for a wet-only return.
2. Switch to **Loop** immediately after the sound. Canal Loop keeps the most recent half-second of stereo input. If recording has just started, it waits for the window to fill while the echo remains audible.
3. Adjust `START` and `END` as percentages of the capture. `REVERSE` changes traversal direction. Raise `FADE MS` to soften a seam. Use `PITCH` for tape-style transposition.
4. Turn `GRAB` on to take a new window. Turn it off before the next grab. A fresh recording bank starts at each successful capture. If that bank has too little history, the previous loop plays until the requested window fills. `TIME MS` sets the next capture length.
5. Return to **Delay** to release the sample. Switching between the three playback modes keeps the recording and restarts playback. The recorded audio lives only in RAM. Save a render to keep a performance after closing the device.

## Four ways to play

| MODE | Controls and behavior |
| --- | --- |
| Delay | `TIME MS` sets the left delay. `OFFSET MS` shifts the right side with a 5 ms minimum. `RATE HZ` and `DEPTH` sweep the two taps in opposite directions by up to 3 ms. `FEEDBACK` sets regeneration and `CROSS` moves the return between same-channel and opposite-channel routing. `TONE` and `DRIVE` shape each repeat. |
| Loop | The clip rolls continuously. `PITCH` changes pitch and duration together. Positive pitch transposes up and shortens the loop. |
| One Shot | The clip plays once, then its wet output goes silent. An off-to-on transition of `RETRIG` restarts playback. `TRIGGER DB` sets the audio threshold for restarting. Set it to 0 to disable detection. |
| Stretch | The clip loops with independent pitch and period. `DURATION` 200 doubles the period, 50 halves it. Start with 150 and `PITCH` −5 for a slower, lower texture. |

The trigger watches the larger absolute input sample across both channels. A threshold crossing restarts the current take in any playback mode. The detector rearms after 12 continuous milliseconds below half the threshold, preventing a sustained loud sound from firing every sample. Playback restarts and edits use a 2 ms transition from the last output. Switching `GRAB` or `RETRIG` on and holding it requests one action.

## Pitch, seams and overdub

The pitch ratio is $r=2^{p/12+c}$ where $p$ is the semitone control and $c$ is pitch CV after host scaling, limited to ±1 octave. The delay uses two overlapping read heads with a 36 ms window for pitch change. At neutral pitch the echo reads the requested delay directly.

In Stretch the position advances by $v=100/\text{DURATION}$ source frames per output frame. The two grains are half a window apart. Each reads the current position plus $(r-v)a$, with $a$ its age in frames. Complementary smooth windows blend the pair. Each grain lasts up to 48 ms, capped at half the clip. This approach keeps processing cost fixed. Extreme ratios can smear transients and upward shifts can alias. There is no waveform-correlation search.

Loop and Stretch blend both edges toward the average of the first and last samples with a smooth cubic weight. This retains the selected loop period. One Shot fades to silence instead. Fades are limited to a quarter of the trimmed span. A crossed trim leaves at least eight frames available.

`OVERDUB` 0 preserves the take. At 100 the new input progressively replaces it. At intermediate values, a separate write head visits one stereo frame per tick in the chosen direction, independently of pitch and duration. For normalized overdub amount $g$, each write uses

$$y=\sqrt{1-g^2}\,y_{old}+g\,x.$$

Correlated input can increase peaks. The write path limits each channel to ±2. The current pass reads before writing. The next GRAB captures fresh input history, excluding the overdub return.

## Verification

The three stereo rings are allocated once per instance. A capture swaps bank indices in constant time. Delay and sampling continue on the host clock with no allocation or file I/O in processing.

The native tests check that all three sampler modes wait through idle blocks and retain the first sound, even on the right channel alone. They also exercise a left impulse at 20 ms and a crossed repeat at 50 ms from 8 to 384 kHz, a ring wrap followed by a trimmed reverse capture, one-shot rearming, a second capture, overdub limits and nonfinite controls. The pitch test captures 120 ms of 500 Hz at 48 kHz. At `PITCH` +12 and `DURATION` 200 it checks a 1 kHz projection and a 240 ms loop. This tone aligns with the grain hop. It checks pitch and transport arithmetic, leaving broadband listening tests for further work.
