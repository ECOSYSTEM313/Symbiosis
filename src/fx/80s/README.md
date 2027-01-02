# 80s FX

[All thirteen panels](../../../Docs/EffectPanels.md#80s-fx) · [28 listening and measurement studies](Research.md) · [Naming and evidence](../../../Docs/NativeNames.md)

In Symbiosis open **Audio effects → 80s FX**. Drag an effect onto a track, then use the triangle beside its power button to browse presets. **Rack → Wide** and **3U** share the same parameters, cables and automation. The two digits under the knobs show the first selector’s position, starting at 01. A bar shows the wet mix on most units. Tide Relay 80 uses that space for delay time or the selected sync division, with an HLD lamp and a mix percentage. The short segmented meter in wider headers follows output level.

## Choose a sound

| Device | What it does | First thing to try |
| --- | --- | --- |
| [Cut Bloom 80](CutBloom80/README.md) | Six shaped stereo reflection fields | Load Motor City Snare. Raise RELEASE MS to round the cut. |
| [Canal Loop 80](CutBloom80/CanalLoop.md) | Stereo delay, looping, one-shots and pitch-independent time stretch | Let a sound pass in Delay, then switch to Loop to catch the last TIME MS. |
| [Glass Nave 80](Space80/GlassNave.md) | Moving halls, ambience, plate and resonant chords | Load Detroit Cathedral. Play a chord, let the space fill and turn on HOLD. |
| [Vesper R12](Space80/README.md) | Algorithmic reverb with selectable clock and converter behavior | Compare Grand Hall and Cut Room at a fixed decay. |
| [Velvet Sky 80](VelvetSky80/README.md) | Sixteen stereo ensemble modes with bass protection | Load Sub Safe. Sweep BASS HZ while switching between stereo and mono. |
| [Arc Flange 80](ArcFlange80/README.md) | Two clocked charge lines with through-zero sweep | Try Detroit Drainpipe and pan a short sound to one side. |
| [Tide Relay 80](TideRelay80/README.md) | Dynamic, preamp and variable-clock stereo delay | Load Detroit Dynamic and patch a drum into Key to duck the repeats. |
| [Horizon T14](Dynamic80/README.md) | Five echo paths with modulation and ducking | Put Duck Echo under a vocal, then raise DUCK. |
| [Harmonize 80](Harmonize80/README.md) | Two independently shifted voices | Use Micro to widen a sustained note. |
| [Copper Air 80](CopperAir80/README.md) | Companded stereo bucket-brigade chorus | Choose Float and raise BASS HZ to steady the bass. |
| [Dusk Choir 80](DuskChoir80/README.md) | [Four moving stereo pairs with early reflections](DuskChoir80/Study.md) | Choose Strings and sweep WANDER slowly. |
| [Reel Mist 80](ReelMist80/README.md) | Rolling capture with reverse, tape and alternate speeds | Hold a short slice, then change PLAY. |
| [ECOFX 4](ECOFX4/README.md) | Multi-effects rack with a stereo auxiliary input | Select Glass Works. Start with centered macros and MIX 100. |

The preset banks contain 40 sounds across Velvet Sky (six), Arc Flange (four), Tide Relay (eight), Glass Nave (ten), Cut Bloom (seven) and Canal Loop (five). Their settings are embedded in the app. ECOFX 4 has fourteen programs on its PATCH selector. Presets recall controls. Live capture buffers and the contents of a frozen reverb stay in memory only. Print the return to an audio track to keep the sound.

## Patch ideas

- **Chopped tails.** Put Canal Loop after Cut Bloom. Set the first device to Reverse 2 and the second to a 500 ms loop. Patch a slow CV into Pitch with a small CV AMT.
- **Moving reflections.** Feed Dusk Choir into Glass Nave in Ambience. Set the ensemble’s ROOM low and adjust the reverb’s EARLY control.
- **Tuned percussion.** Load Minor Ninth Space in Glass Nave, excite it with a short hit and adjust ROOT. Place Copper Air after it if the upper voices need width.

## Build and verify

Run from the Symbiosis root using the included Zig toolchain.

```sh
CL1/Tools/zig build test-fx
CL1/Tools/zig build test-app
CL1/Tools/zig build test-plug
CL1/Tools/zig build test-ecofx-c
CL1/Tools/zig build install
```

The first three checks cover DSP, the application and plug-in hosting. The optional fourth check builds the [C interface and converter comparison](c_lab/README.md) separately. The native rack uses Zig. All stimulus generation and comparisons are local. These studies characterize this software under specified conditions. They make no claims of matching a commercial processor or a particular hardware revision.
