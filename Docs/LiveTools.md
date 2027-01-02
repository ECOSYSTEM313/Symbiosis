# Live tools

[Full panels](EffectPanels.md#live-tools) · [Loop Loom](LoopLoom.md) · [Drum Station](DrumStation.md) · [Fold a track](TrackBoxes.md)

Search for a device by name in the browser. Open **Rack → Wide** to see the jacks. For a first performance, add [Pedalboard](../src/fx/Pedals/README.md), choose an amp path and put Loop Loom after Board Return. This records the combined amp sound. Place Loop Loom before the amps if you want to keep changing the tone of the captured part.

[CC Line and MIDI routing](DeviceCoverage.md#midi-and-performance) · [Surround 5.1](Surround51.md) · [Freeze R09](FreezeR09.md) · [Kit Rack](KitRack.md)

## Out & Back

[Open the panel](EffectPanels.md#send_return) · **Audio effects → Drive**

1. Leave **MODE** off. Choose a dedicated interface output pair for **SEND** and the input pair that receives the hardware output for **RETURN**. For example, use pair 3/4 for both while the master uses 1/2. Keep the return out of other monitor paths.
2. Start with **SEND DB** low and **MIX** at 100. Choose **Auto**. Increase the send, then use **BACK DB** for level matching.
3. Auto uses the audio engine’s input delay and converter timing. To measure another device’s contribution, record a short click and the return and compare the leading edges. Add any remaining lag to **TRIM SMP** in samples. For a known total round trip, choose **Manual** and enter the full offset.
4. Try **MIX** at 50 with a clean hardware bypass. A hollow or doubled attack suggests a timing error. The dry side uses the same compensation that the rack reports to parallel paths.

Compensation is limited to two seconds and cannot advance a live input. Auto has no test ping. The insert refuses to send into the master output and falls back to the dry path when the required I/O is absent. Off cancels compensation. Print the return to audio in real time before moving the song to a machine without the hardware.

## Note Glass and Touch Map

[Monitor](EffectPanels.md#midi_scope) · [Curves](EffectPanels.md#mpe_bend) · **MIDI effects**

Connect a note source to Note Glass and route **All** to the instrument. The other outputs split Melody, Bass, Chords and Drums. **EVENTS** filters the displayed history. **Hold** freezes the readout while the performance keeps flowing. The six most recent events appear newest first. **FRAME** is the event’s offset in the current audio block. **CH** shows the member channel for per-note events or the lane prefixed with L. The monitor sees events that reach its note input, so it can also inspect the output of another MIDI device.

Put Touch Map between the source and the monitor to inspect the edited values. The four pairs of amount and curve controls reshape per-note pressure, slide (CC73), bend and timbre (CC74). Depth 100 with curve 0 preserves the input. A negative bend depth reverses direction. Note membership, release timing and global controls pass through. A receiving instrument must respond to the selected expression.

## Pulse Pilot

[Open the panel](EffectPanels.md#pulse_follow) · **Modules → Utilities**

Patch the clock from CV In to **Pulse**. Match **PPQN** to the source, for example 4 for sixteenth notes. Adjust **THRESH** until each pulse produces one **Edge**. Raise **SMOOTH** to reduce jitter. The second jack outputs tempo divided by 300, so 120 BPM gives 0.4.

Leave **FOLLOW** off to use only the two jacks. Select **Tempo** to follow the measured rate in a running song. The follower uses the preceding block and drops its estimate after missing pulses. A host, SynQ, incoming MIDI clock, an active tempo map or a staged tempo change takes priority. This follows speed only. It does not start, stop or phase-align the transport.

## Groove Dust

[Open the panel](EffectPanels.md#lathe) · **Audio effects → Drive**

Start at **33 1/3** and turn up **WOW** to hear the pitch movement. Raise **WEAR** and **INNER** to soften the top, then adjust **DRIVE** and **WIDTH**. **DUST** adds short bursts and **HISS** adds continuous noise. Both start at zero.

## Delay T10 and Transient D15

[Delay](EffectPanels.md#delay) · **Modules → Utilities**. Select **UNIT** and change the corresponding knob. **Samples** delays by a frame count. **cm** uses a nominal speed of 343 metres per second. At 48 kHz, 343 cm and 480 samples both give 10 ms. The delay is capped at one second. It remains in the sound when host delay compensation is enabled.

[Transient](EffectPanels.md#transient) · **Audio effects → Dynamics**. Start in **Wide**, then switch **BANDS** to **Three**. Set the crossovers with **LOW HZ** and **HIGH HZ**. Try LOW 35, MID 0 and HIGH −25 for firmer low attacks and softer cymbals. **AMOUNT** and its CV input scale all three bands together. The **Hit** jack reports the strongest band response.

## What has been checked

The [rack tests](../src/rack/live_tools.zig) simulate a hardware round trip and clock edges, exercise event forwarding and expression curves, and check fixed delay and three-band processing. Interface timing, external gear and clock jitter still need a physical setup for measurement.
