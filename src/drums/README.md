# Drum voices

[Play the kits and find any of the 94 synths by pad](../../Instruments/Drums/README.md) · [Station](../../Docs/DrumStation.md) · [Control ranges](../../Docs/DEVICE_REFERENCE.md#drum-synths)

## Where a new voice belongs

1. Keep fixed-size DSP state in this directory. [strike.zig](strike.zig) provides tuning, level, envelopes and gates. Prepare coefficients at the current rate and reset state on reuse. End a hit with a finite tail.
2. Register the engine in [root.zig](root.zig) and its display name and eight-character pad label in [names.zig](names.zig). The voice list drives browser order. Old engine labels are search aliases. The project stores a stable kind.
3. Add the module kind in [module.zig](../rack/module.zig) and assign it to Drum synths in [browser.zig](../app/ui/browser.zig). Record the order of its cable destinations in [parameter_cv_tests.zig](../rack/parameter_cv_tests.zig). Keep the pad name distinct even at eight characters.
4. Add the voice to [Studio 94](Kits/Studio%2094.symbiosis-preset) and its [blank project](../../Instruments/Drums/Studio%2094.symbiosis). [Preset tests](../app/presets.zig) open the kits without a user sound folder.

## Signal path

[drum.zig](../rack/drum.zig) groups note events by pad and choke group. Each pad has an independent strike state. The mixer sums a synth’s left and right outputs at half gain each before transient shaping, three ordered effects and pan. Wolf 16 keeps its stereo sample. A standalone rack voice retains its own output format. A silent interval within an optical cycle or sample can exceed the usual idle timeout, so those engines signal their own end.

| Source | Implementation |
| --- | --- |
| [foundry.zig](foundry.zig) | [Six original voices](../../Docs/Foundry.md) reuse rack ladders, resonators, filters, gates and plate models for kick, snare, clap, hats, cymbals and toms. |
| [pulse.zig](pulse.zig) | Hybrid kick, snare, tom and clap. [Metal](pulse_metal.zig) combines six locally generated 4–8 bit transients with filtered noise and resonances. [Mod Perc](pulse_lab.zig) offers a struck ladder and a ring modulator. |
| [pulse_vintage.zig](pulse_vintage.zig) | Compile-time specialization turns three tables into 27 separately selectable mono modules. Each valve voice schedules its own single, flam or four-contact wiper. |
| [array.zig](array.zig) | Eight electronic and physical voices. The modal bank interpolates partial ratios, uses per-mode loss and fades modes near the internal Nyquist limit. The hybrid alone holds a delay line for its string. |
| [relay.zig](relay.zig) | Five trigger circuits. A switched resonator shapes the kick. Two resonances and wire noise make the snare. The clap schedules multiple impulses. The metal bank retains oscillator phases. The shell circuit covers tom, conga, rim and clave. |
| [prism_16.zig](prism_16.zig) | Sixteen optical rings in four SIMD groups. Ring k gates k times per turn and sounds at k times the base frequency. Filament heating, optical blur, motor drift and a saturating output stage color the sound. The rate in Hz is independent of transport. |
| [macro.zig](macro.zig) | The kick, snare, hat and modal bell reuse the shared [Chameleon oscillator](../synth/macro.zig). The adapters supply a velocity response, a finite strike and a mono output. |
| [canyon.zig](canyon.zig) | Compact analog drums, tuned FM voices and skin presets. |
| [Drum circuits](../../Docs/DRUM_MODULES.md) | Struck networks, wavefolding, swept filters, chip percussion and the modular gate sequencer. |
| [wolf16.zig](wolf16.zig) | Sample playback, envelope, conversion and filtering. Dropping a file assigns this sampler. |

[Kit Rack](../../Docs/KitRack.md) works on the session’s existing children. Station renders each active pad once into Main, A–D or its own stereo tap. The [pad chain](../app/pad_chain.zig) routes the tap through a sequence of rack processors to the bus destinations. The main thread changes the cables. Only active taps need clearing in the render loop. The compiled plan passes its active output mask at block time. Each unconnected destination resolves to Main, including in a stereo-only host. The standalone [Hybrid Patch](../../Instruments/Drums/Hybrid%20Patch.symbiosis) uses note filters and real patch cables for the same sixteen instruments.

These are synthesis models. Electrical measurements and level-matched listening against physical instruments remain open.

## Verification

Run from the repository root.

```sh
CL1/Tools/zig build test-synth test-app test-plug
```

The engine tests cover the number and phase of optical pulses, switched tuning, clap timing, metal phase continuity and macro tails. [Rack tests](../rack/drum_tests.zig) strike every synth with a centered pan and compare the two channels before effects. [Editor tests](../app/ui/canyon_tests.zig) cover pad drops, map navigation and the touch page. [Chrono tests](../app/ui/chrono_tests.zig) cover rhythm editing, mixed tracks and project recall.


## Pad level check

The [default strike test](tests.zig) exercises all 94 pad engines at 44.1, 48 and 96 kHz. Each run starts from reset with the factory controls. Trigger key 36 at full velocity and strike it again at 66% after 250 ms. Measure the absolute peak over one second after mono summing and voice trim, before the mixer. These are single-voice sample peaks. Simultaneous pads, inserts and custom settings can still exceed full scale.

| Sound | 44.1 kHz | 48 kHz | 96 kHz |
| --- | --- | --- | --- |
| Cymbal Gong P1 | 0.768 | 0.779 | 0.829 |
| Macro Snare E1 | 0.812 | 0.813 | 0.862 |
| Macro Hat E1 | 0.638 | 0.802 | 0.900 |
| Optical Perc E1 | 0.785 | 0.785 | 0.787 |
| Hybrid Kick X1 | 0.631 | 0.630 | 0.629 |
| Hybrid Snare X1 | 0.653 | 0.652 | 0.643 |
| Hybrid Tom X1 | 0.635 | 0.634 | 0.636 |
| Hybrid Hat X1 | 0.660 | 0.659 | 0.660 |
| Valve Kick X1 | 0.593 | 0.593 | 0.593 |
| Partial Drum E2 | 0.671 | 0.674 | 0.631 |
| Wire Snare P2 | 0.641 | 0.643 | 0.664 |
| Hybrid Drum E1 | 0.647 | 0.648 | 0.648 |

The highest peak across all 282 cases was 0.915 (Membrane P2 at 48 kHz, −0.77 dBFS). Reducing the plate gain brought its 96 kHz peak down from 1.659 to 0.829. The macro snare and hat now attenuate transients before the retrigger fade.
