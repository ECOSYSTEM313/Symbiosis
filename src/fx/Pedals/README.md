# Pedalboard

[70s pedals](70s/README.md) · [Modern pedals](Modern/README.md) · [Build your own board](#build-your-own-board)

Choose from eleven pedals with 32 factory presets. Try [Neon Current](Modern/README.md) for a single stereo path through Cinder X, Spiral D2 and Velvet Sky 80, or use Signal Garden for two parallel amps.

## Signal Garden

[Play the Witch King project](Signal%20Garden.symbiosis) · [Audio track chain](Signal%20Garden.symbiosis-chain) · [Pedal gallery](../../../Docs/EffectPanels.md#70s-pedals)

For a keyboard, open the project, select the Signal Garden track and play a bass note. The clip is empty. For guitar or a recording, open the triangle on a pedal, **Pedalboard**, **Board Return**, **Tube Amp**, **Cabinet** or **Arc Flange 80** and select **CHAIN → Signal Garden → ADD**. This creates an audio track. Choose its input and enable monitoring, or drag audio onto it.

[![Signal Garden in the Symbiosis rack](../../../Docs/PanelPreviews/signal-garden.png)](../../../Docs/PanelPreviews/signal-garden.png)

Start with **MIX** on Board Return. Hard left isolates the driven amp, hard right isolates the clean amp. At the saved setting the clean amp carries a little more weight. Turn on one of the four bypassed stomps at a time to hear its contribution. A glowing lamp means the effect is active.

| Where | Signal path | Try |
| --- | --- | --- |
| Front | Wah701 → Boost701 → Pedalboard | Turn on the boost and vary the picking level. |
| A | Fuzz703 → Drive701 → British amp → Vibe701 → closed cabinet | Switch the fuzz from IC to Deep. Compare the attack with Drive701 engaged. |
| B | Fuzz701 → Fuzz702 → clean amp → Chorus701 → open cabinet | Turn on one fuzz, then the other. Listen for the difference in cleanup as you lower the guitar volume. |
| Out | Board Return → Arc Flange 80 → channel | Bypass the flanger to hear the two paths without the final sweep. |

## Build your own board

1. Select a track and double-click **Pedalboard** in **Audio effects → Pedalboard**. Symbiosis opens the rack and wires two independently editable amps, speakers and a return. A compatible amp and cabinet already on the serial path can carry A. Double-clicking the splitter again selects the existing board.
2. On Pedalboard choose **NEXT**, then double-click a pedal. Leave NEXT at **Auto** for the usual positions. A manual setting remains selected until changed. Moving NEXT leaves earlier cables alone.
3. Use **Rack → Wide** to follow both paths. **3U** gives you the taller stompboxes. The lower device strip follows path A. Select the B devices in the rack. Dragging a device to empty rack space makes a loose module for hand patching.
4. Use **CHAIN → KEEP** to save the board with the track's devices and internal cables. External keys and cables to other tracks belong to the project.

| NEXT | Where a new effect goes |
| --- | --- |
| Auto | Gain, fuzz, wah, Fang X and Cinder X before the split. Vibe701, Chorus701 and Arc Flange 80 in loop A. Spiral D2, Tide Relay 80 and Velvet Sky 80 after the amps. |
| Front | Before the splitter, so both amps hear it. |
| A In / B In | Before the selected amp. |
| Loop A / Loop B | After that amp and before its speaker. |
| Out | At the end of the combined chain. |

The sends are audio jacks in the track's rack. The desk's numbered sends remain available. An explicit insertion point on the serial strip takes priority. A hand-patched loop needs a single continuous route from each send back to its own return for automatic insertion. To dismantle it, disconnect the B cable at each utility before removing that utility.

## Match the sends and return

Use **MIX** at 100 on the splitter for the full routing mode. At 0 it sends the original stereo pair to both paths. **SEND A** and **SEND B** trim each feed. On the return **MIX** is the A/B balance. Start at 50 with normal polarity and WIDTH 100. **PHASE B** reverses B and **LEVEL DB** trims the result.

| Split | Return | What the pair does |
| --- | --- | --- |
| Stereo | Blend | Keeps each stereo feed intact, then averages A and B at center. |
| Mono | Blend | Sends the average of left and right into each amp. Stereo modulation later in the chain can spread it again. |
| L/R | L/R | Sends left to A and right to B, restoring each to its own side. |
| Low/High | Low+High | A gets the low-pass at SPLIT HZ. B gets the input minus that low-pass. A useful way to keep bass clean under a distorted top. |
| Mid/Side | Mid/Side | Sends the half-sum and half-difference to separate processors and decodes them back to stereo. |

Matching modes reconstruct the input at center through unity paths, except for intentional mono summing. Amps, nonlinear processors and unequal gain change that result. The return also has a Mono option for checking cancellations. Both paths enter the rack's delay compensation graph.

## Stompboxes

Open **Audio effects → Pedalboard → 70s** or search by name. Each pedal has a silver footswitch and a triangle for its own factory presets. The eight stompboxes run at 4× and report 23 frames of latency each. The four drive models run independent left and right circuits. Fuzz701 links the battery load and Wah701 links the detector. Modulation can create stereo movement from a mono signal.

[Gain and fuzz circuits](70s/Drive.md) · [Optical phase and chorus](70s/Modulation.md) · [Wah and asymmetric fuzz](70s/README.md)

| [Wah701](70s/README.md#wah701) | [Fuzz701](70s/README.md#fuzz701) |
| --- | --- |
| [![Wah701](../../../Docs/EffectPanels/wah701.png)](../../../Docs/EffectPanels.md#wah701) | [![Fuzz701](../../../Docs/EffectPanels/fuzz701.png)](../../../Docs/EffectPanels.md#fuzz701) |
| Choose optical, coil or OTA sweeps. Use touch, an LFO or a cable to move the peak. | Choose a pair of stages, a third gain stage or diode clipping. Raise SAG to hear supply recovery between notes. |

## Play both pedals

Open [Witch King Tide](70s/Witch%20King%20Tide.symbiosis) with Symbiosis. Select the bass track and play a low note on your MIDI keyboard. The clip starts empty. Leave a gap to hear the echo, then play softly and hard to change how far the filter opens.

[![The complete Witch King Tide patch and its three inserts](../../../Docs/PanelPreviews/witch-king-tide.png)](../../../Docs/PanelPreviews/witch-king-tide.png)

1. Bypass the fuzz and listen to **Wah701** with *Amber Bloom*. Adjust **SENS** to your playing.
2. Turn **Fuzz701** back on with *Velvet Pair*. Raise **FUZZ** and lower **LEVEL DB** to keep the comparison even.
3. On [Tide Relay 80](../80s/TideRelay80/README.md), switch *Detroit Dynamic* from **Output** to **Loop**. The key now reduces feedback while you play. Leave the **Key** jack empty to use the bass itself.

Both pedals are stereo and report 23 frames each for delay compensation. The [70s guide](70s/README.md) covers control ranges, the signal paths and how to test them. The existing multi-pedal devices remain in **Audio effects → Drive**.
