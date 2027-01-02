# Tide Relay 80

Open **Audio effects → 80s FX → Tide Relay 80**. Choose **Detroit Dynamic**, play a phrase with pauses, then let the repeats fade. Turn **ROUTE** from Output to Loop. The first repeat now stays audible while the next ones recede. Patch a kick or vocal into **Key** to have another track control that movement. Disconnect it to follow the main input.

The display shows **PG** for the selected mode, the base time in milliseconds or the synced division, **HLD** when the loop is frozen and **MIX** as a percentage. Modulation moves the tap while the base time stays readable. [Try the complete bass and pedal chain](../../Pedals/README.md#play-both-pedals).

## Three delay paths

| MODE | What happens on each pass | Try |
|---|---|---|
| Dynamic | A predictor encodes the difference from the last reconstructed sample. Its quantization step grows on large changes and shrinks in quieter passages. | **Warehouse Echo** for moving stereo returns. |
| Drive Line | An asymmetric preamp rounds peaks before a DC filter and 13-bit rounding. Increasing **DRIVE** changes how each repeat saturates. | **Motor City Dub** for dark repeats, **Chrome Repeater** for a short inverted echo, **Electric Transmission** for envelope bends. |
| Clock | The memory advances on a variable clock. A logarithmic compressor precedes 12-bit rounding and a complementary expander. Input and output filters follow the clock range. | **Tokyo Clock** for a steady sweep, **Broken Clock** for uneven motion, **Submerged Circuit** for a long, narrow-band echo. |

## Shape the repeats

- With **SYNC** off, **TIME MS** sets 5–4,500 ms. A note division follows the project tempo within the same limits. The time control crossfades between taps. **Time CV** moves the read position continuously and can bend pitch. At **CV AMT** +100, −1 halves the delay and +1 doubles it, up to the available memory. Negative amounts reverse that response.
- **FEEDBACK** ranges from −97 to +97 percent. Negative settings invert each successive return. **INVERT** reverses the wet output independently. **CROSS** at 0 keeps the sides separate, 50 averages them inside the loop, and 100 swaps them each pass.
- **HP HZ** removes lows and **LP HZ** removes highs from the regeneration path. Listen to the second repeat to hear them. **MIX** blends the result with the dry signal. Use 100 on a send.
- **THRESH DB** sets the level where the linked stereo detector begins to respond. Attack is 1.5 ms. **RELEASE MS** controls recovery. **DUCK** sets how much the detector changes the selected route.

| ROUTE | Above threshold |
|---|---|
| Output | Lowers the wet return while the loop continues to build. |
| Loop | Reduces regeneration. The first echo still passes. |
| Input | Reduces new material entering memory. Older echoes continue. |
| Orbit | Uses the detector to increase stereo movement. **DUCK** sets pan depth here. |

**WAVE** selects Sine, Triangle, Drift or Envelope. **RATE HZ** controls the cycle rate. In Dynamic and Drive Line, **CENTS** sets a pitch excursion target. Faster cycles use shorter head travel. The Envelope setting bends opposite sides in response to the detector, with RATE HZ scaling the available travel. In Clock, CENTS varies the memory clock itself. The actual pitch change depends on the difference between record and playback speeds. Orbit uses a sine for panning when Envelope is selected.

**HOLD** captures one delay period from memory. Engage it after audio has entered the line. It repeats the stored samples without new recording, filtering in the feedback loop or repeated quantization. Duck and Orbit pause. Clock modulation can still move playback speed. Mode and time edits take effect when released. The capture lives in memory for this session. All eight [presets](Presets/) load with HOLD off.

## Implementation limits

The [Zig processor](tide_relay.zig) uses one stereo ring allocated at initialization, about 2 MiB at 48 kHz. It accepts 8–384 kHz. Clock advances at most once per host frame and slows beyond 1,500 ms, trading bandwidth for duration. Switching between clock rates can change the pitch of material already in memory. The converters and preamp are behavioral models. The cents target is approximate, particularly with short delays, slow sweeps or irregular modulation. Read-head travel is limited to 40 ms and 60% of the delay.

[80s FX](../README.md) · [Effect panels](../../../../Docs/EffectPanels.md#tide_relay80)

[Listening study · Key placement in a delay loop](Research/key-placement/README.md)
