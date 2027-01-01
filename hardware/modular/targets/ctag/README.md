# CTAG TBD stereo processor

The Symbiosis export includes a source tree under `build/<id>/overlay/`. The eight-character ID comes from the device slug. The artist's full device name appears in the CTAG browser. To regenerate the tree after editing the exported panel or DSP, run `python3 ctag.py export`.

## Play

The web controls follow the panel order. Each uses the CTAG 0–4095 range with the initial value from the Protein. Assign a CV to replace the corresponding slider with the absolute normalized input. Clear the assignment to return to the slider.

Voices start on MIDI note 33 (55 Hz), with pitch on the first CV and gate on the first trigger. A full-scale pitch CV adds 60 semitones. Clear the trigger assignment to control Gate manually. Effects and filters process both channels of the interleaved stereo input. Each processor occupies both CTAG slots. The adapter uses the 44.1 kHz, 32-frame callback. It reads controls once per block and uses the host arena for DSP state.

## Check on a computer

Use Python 3.9+, CMake 3.16+ and a C++17 compiler. A separate checkout of [CTAG TBD](https://github.com/ctag-fh-kiel/ctag-tbd/tree/a2633ed18fe876712e279e3ff47d831c07390748) supplies the SDK. The check needs only the main repository.

```sh
git clone https://github.com/ctag-fh-kiel/ctag-tbd.git "$HOME/ctag-tbd"
git -C "$HOME/ctag-tbd" checkout --detach a2633ed18fe876712e279e3ff47d831c07390748
python3 ctag.py build --sdk "$HOME/ctag-tbd"
```

This runs the [upstream discovery and factory generator](https://github.com/ctag-fh-kiel/ctag-tbd/blob/a2633ed18fe876712e279e3ff47d831c07390748/components/ctagSoundProcessor/CMakeLists.txt) for the exported processor. A host test uses CTAG's allocator, model, preset files and simulator hardware stubs. It checks 3,072 stereo frames against the generated DSP, including CV assignment and preset recall. It leaves the SDK and exported presets unchanged.

## Check on the ESP32 toolchain

In an exported ESP-IDF 5.2.3 shell, with the original ESP32 target installed, run

```sh
python3 ctag.py build --sdk "$HOME/ctag-tbd" --xtensa
```

This adds an ESP32 component compile with four CVs and two triggers. `build/<id>/<id>.a` is a linkable object archive for the check. It requires CTAG's application and cannot be flashed on its own.

## Integrate into CTAG

In a fresh CTAG development checkout, merge the two directories inside the overlay while keeping their relative paths. Check for conflicting filenames first. The `components/ctagSoundProcessor` directory supplies the processor and DSP header. The `spiffs_image/data/sp` directory supplies the web controls and initial preset. Run CTAG's CMake configuration again to discover the new source. A previously used simulator may have cached `availableProcessors` in `spiffs_image/data/spm-config.jsn`. Use a fresh copy of the simulator data for this test to preserve existing settings.

Use the upstream [simulator](https://github.com/ctag-fh-kiel/ctag-tbd/tree/a2633ed18fe876712e279e3ff47d831c07390748/simulator) or [firmware instructions](https://github.com/ctag-fh-kiel/ctag-tbd/blob/a2633ed18fe876712e279e3ff47d831c07390748/readme.md) for the full build and its additional dependencies. Verify timing and levels on hardware before use. Review the [upstream license](https://github.com/ctag-fh-kiel/ctag-tbd/blob/a2633ed18fe876712e279e3ff47d831c07390748/LICENSE) before distributing combined firmware.

Platform credit goes to Robert Manzke and the CTAG team at Kiel University of Applied Sciences. See [CTAG-TBD, ESP32-Based Open-Source Audio Platform](https://www.youtube.com/watch?v=lNZ0LEXkqIE).
