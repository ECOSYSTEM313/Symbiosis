# A1 Motion and C1 Circuit · native preview

The two prototypes share one held note so you can hear what changes. The source baselines are CL1 `e183d49` and Symbiosis `143c631`. The updated DAW lives in the sibling Symbiosis checkout. This preview runs locally. No training, audio capture, project indexing, uploads or feedback collection occur in the DAW.

## Five-minute listening test

In Symbiosis double-click **CL1 → Open Motion and Circuit.command**. To build the preview from that repository, run `CL1/Tools/zig build install -p zig-out/cl1-motion`.

1. Launch **Plain**, **Gradual lift** and **Late lift** in turn. All three play the same A3 through Morph and an IR3109 VCF. The filter stays at stock Character. The second and third clips open Morph by 50 percentage points starting at 0.5 and 5 seconds.
2. Stop playback, select **Plain**, then choose **Automate → CL1 Morph → OPEN → A1**. Use READ mode and the 1/16 grid. Click the shape to cycle through Lift, Dip and Answer. Click depth for 25, 50 or 75 points. Choose Early or Late and Return or Short. Short comes home sooner.
3. **Original** and **Hear** each start a fresh, isolated Morph at clip zero. This makes phrase timing comparable. The audition omits the downstream IR3109, other devices, transport changes and mixer. Stop the transport first to hear it alone. Use the four scenes to compare the complete rack.
4. **Keep** writes five ordinary editable corners in one undo step. Drag a point, save a copy and reopen it. **Cancel** leaves the project alone. MORPH works the same way.
5. Compare the unedited Plain scene with **C1 fitted**. The fourth scene sets Character to 100 through automation. To move it freely, use Plain on a copy. Increase Spread on a polyphonic source feeding the filter, then change Seed to choose another stable set of component differences. A stereo mix arriving on a single voice only exercises slot zero.

The IR3109 preset can also be loaded from **CL1/Presets/C1.symbiosis-preset**. The separate **C1.protein** effect explores saturation, capacitor memory and drift. Turn Character up from dry. Its single-pole circuit has its own sound and uses no fitted IR3109 parameters.

## Scope and safeguards

A1 is deterministic. The entire selected clip is the allowed interval. [The generator](../../src/music/gesture.zig) snaps five points to grid ticks, rejects duplicates and returns to the initial value before the loop. Answer concentrates the reply in the last quarter. At the ends of knob travel only gestures with room to move are available. A coarse grid can reject a shape. Pick a finer grid before starting again.

Only explicitly selected, empty, continuous OPEN or MORPH lanes on the current track qualify. Existing points are protected as a group. The host checks clip identity, length, grid, history revision, knob identity, fixed linear range, baseline, capacity, writing state, Song overrides and macro control. Preview uses temporary points. Keep rechecks the target before using the normal editor. The synthetic gesture needs no seed.

Audition is a bounded synchronous render on the control thread, so the interface can pause while preparing it. It accepts up to 12 seconds and 256 straightforward MIDI notes at the current tempo. Use ordinary notes without repeats, conditions, chance, swing or expression for comparison. The preview follows Morph clip lanes, ignores external modulation and applies a short end fade. The comparison is between two isolated renders from the same initial state. It does not predict the complete mix. A future worker can prepare longer previews.

## Where the code lives

The host ships the gesture and circuit math in `src/cl1`. The automation controls and audition live in `src/app/ui/automation.zig` and `motion_preview.zig`. The filter is in `src/rack/vintage.zig` and `src/analog/vcf.zig`. CAP BP and DIV BP are signed changes in hundredths of a percent. The synthetic C1 preset is the same profile used in the fourth scene. The reference experiment and calibration instructions live in CL1 under `docs/symbiosis/Motion_and_Circuit.md`.

For phrase-based suggestions, use the [A2 Motion preview](A2%20Motion.md). Its launcher opens this project in the newer build.
