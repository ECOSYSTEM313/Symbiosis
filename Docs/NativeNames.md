# Native device names

[Device reference](DEVICE_REFERENCE.md) · [Effects](EffectPanels.md) · [Poly instruments](PolyPanels.md) · [Modular rack](RackPanels.md) · [80s research](../src/fx/80s/Research.md) · [Desk EQ studies](EQS/README.md)

Use a device’s own name and describe what a musician can do with it. Choose a short title that fits the mixer. A model code groups our own instruments or a family of effects. Numbers from a reference machine do not belong in the title.

## What changed

| Surface | Convention | Examples |
| --- | --- | --- |
| Device title | A distinct instrument or effect name. Mixer effects have 13 characters available. | Glass Nave 80, Canal Loop 80, Dusk Choir 80 |
| Browser, hover text and search | Sound, signal path and playing technique | stereo chorus, saw core, sub oscillator, magnetic drum |
| Analog stages | Describe the circuit or its operating behavior | 3-Stage A, Bipolar OA, Tube Bias |
| Dynamics | Give the ratio or harmonic behavior directly | 10:1 Slow, 100:1, Second, Third |
| Delay and reverb modes | Describe the audible difference | Clock Sweep, Emphasis, Grand Hall, Cut Room |
| Presets | Name a use or sound. Keep each device’s preset bank separate. | Motor City Snare, Blue Glass, Parallel Limit |
| Documentation and previews | Use the exact label that appears on screen. Link the panel and show the settings needed to reproduce the example. | [Cut Bloom 80](EffectPanels.md#cut_bloom80) |

## Keeping research useful

A listening study records a hypothesis, a repeatable signal, control settings, a measurement and any unresolved differences. Keep the original research separately, including source titles, drawings, assumptions, licenses and measurement conditions. A product manual can say how to reproduce a test without implying that the model is calibrated to the reference unit. For example, [wet conversion](../src/fx/80s/Space80/Conversion.md) explains where the clock lives, and the [word study](../src/fx/80s/CutBloom80/Words.md) explains where integer arithmetic changes the result.

**Compatibility and attribution.** A user needs the real names of connected controllers, ports, import formats and external plug-ins. Keep them in setup instructions and compatibility tables. Preserve exact citations, author credits, third-party notices and source licenses. Keep technical part numbers in component records and bench fixtures. Internal identifiers used by files, hosts and tests are separate from the public label. A rename must leave project recall, automation indices and preset lookup working.

## Before shipping a name

1. Check the full name, its short form, spelling variations and similar-sounding names in the native catalog. Test browser search, the narrowest title bar and the plug-in menu. Review presets, program displays, example projects, embedded art, screenshots and file names.
2. Search for related products and prior uses in the markets where the product will ship. The [USPTO clearance search guide](https://www.uspto.gov/trademarks/search/comprehensive-clearance-search-similar-trademarks) describes the broader investigation for the US. A local text scan alone cannot establish availability.
3. Run the [local name check](../tools/check_native_names.py), app tests and host tests. Regenerate the [device reference](../tools/device_reference.py) from a current executable. Recapture any changed panel with the [picture tools](../tools/pictures/README.md). Run `python3 tools/check_panels.py --update` and review the resulting links.

This is an engineering review of the surfaces listed above. Product-name clearance, artwork review and the right to distribute source material require separate review.

## Repeat the local check

From the repository root on macOS, build the current app and run the checks below.

```sh
CL1/Tools/zig build install
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis modules > /tmp/symbiosis-modules.txt
python3 tools/check_native_names.py --modules /tmp/symbiosis-modules.txt
python3 tools/device_reference.py < /tmp/symbiosis-modules.txt
python3 tools/check_panels.py --update
python3 tools/check_panels.py
CL1/Tools/test_install_presets.sh
```

The name check also runs without an argument against the installed build. It scans the compiled titles, jack labels and choices, selected browser fields in Zig, preset filenames, native manuals, linked studies and the native sections of mixed hardware/software manuals. It ignores link targets and the final machine identifier in a module heading. Its term list is finite. Check art, translated strings, computed names, standalone plug-in menus and outbound links by eye. The installer test uses an isolated home directory and checks that edited presets survive a second install.
