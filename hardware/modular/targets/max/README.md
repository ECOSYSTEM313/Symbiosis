# Symbiosis Lab for desktop Max

Use a Lab oscillator, stereo effect, filter or control module as a native MSP object. Each export includes the original Protein, an editable C++ external, DSP in `sym_device.h`, the control map in `panel.json`, and a wired Max help patch. A compiled package contains the external, help patch, manifest and notices.

## Try a compiled package

Copy the folder containing `package-info.json` into your [Max Packages directory](https://docs.cycling74.com/userguide/packages/). Give it a unique name such as `sym-glass-reed`. Restart Max and open the file in that package's `help` folder. You can also instantiate the object by the name printed across the top of its help window.

1. Lower your monitor volume. Switch on DSP using the speaker icon. The example audio outputs have a gain of 0.08. The object itself runs at its regular output level.
2. For **sym.glass-reed~**, click Gate to start a note. Turn Bite up. Click Gate off and on again to hear the new attack. The initial pitch in the patch is MIDI note 69. Send a signal containing MIDI note numbers, including fractional values for bends. Use one instance per voice.
3. For **sym.eel~**, replace the two test signals with the left and right channels of a loop. Move Depth and Place. Any orange knob can also take a signal directly from another external.
4. A control patch displays its outputs on two meters and leaves the speaker inputs disconnected. Try connecting `sym.moth~` to the Modulation input on Glass Reed in your own patch.

## Build from a Protein

Start in the Symbiosis checkout or the standalone Modular kit. These steps use a C++17 compiler, CMake 3.25 or newer and the [Cycling ’74 SDK base](https://github.com/Cycling74/max-sdk-base). They were tested on Apple Silicon macOS. Keep a local SDK checkout outside the export. If you already have a recent SDK base, set `SDK` to that path and skip the two Git commands.

```sh
SDK="$HOME/Developer/max-sdk-base"
git clone https://github.com/Cycling74/max-sdk-base.git "$SDK"
git -C "$SDK" checkout --detach c03a2922a2a8ff149165a1e2ea134e9321d6e202
zig build modular -- list --target max
zig build modular -- check "Glass Reed" --target max
zig build modular -- export "Glass Reed" --target max --out zig-out/reed-max
cd zig-out/reed-max
```

If you already have an exported source folder, start here inside that folder with `SDK` set as above.

```sh
cmake -S . -B build -DMAX_SDK_BASE="$SDK" -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
```

The package is in `build/package`. The build accesses the local SDK and leaves your Max installation untouched. Use a different output folder per export. The object name comes from the first 31 normalized letters, digits and separators of the device title. Titles that normalize to the same name must be changed before installing both.

## Patch signals

Each jack is an MSP signal inlet. Use `sig~` for a constant or `line~` for a ramp. Read the table from left to right. Panel controls follow the listed inputs.

| Kind | First inputs in order | Outputs |
| --- | --- | --- |
| Oscillator | MIDI note, gate, FM in octaves, modulation | Audio L/R |
| Filter | Input L/R, cutoff CV, MIDI note, modulation | Audio L/R |
| Effect | Input L/R, sidechain L/R, modulation | Audio L/R |
| Control | Gate, MIDI note, input L/R, modulation | Control L/R |

- The gate is high above 0.5. An unpatched gate starts low. The default pitch is middle C. A disconnected right input follows its corresponding left input. Other unused signal jacks read zero.
- The final zero to four inlets map normalized signals from 0 to 1 onto the selected controls. Unpatched controls keep their saved defaults. Use `--knobs bite ratio` on export to put Bite first and Ratio second while fixing other knobs at their saved values.
- The DSP runs once per sample with separate state for each object. Rebuilding the DSP graph resets that state. The portable profile uses a free-running 120 BPM clock, a 4 ms attack and 30 ms release on oscillator voices, and limits outputs to ±1. Run `list --target max --all` to see unsupported blocks such as long delays.
- Keep the Symbiosis and [SDK notices](https://github.com/Cycling74/max-sdk-base/blob/c03a2922a2a8ff149165a1e2ea134e9321d6e202/LICENSE.md) with compiled packages. The example builds use local ad hoc signing. Assess distribution signing and licensing before release.

This target is for desktop Max. Push 3 standalone and Move have separate authoring and testing requirements. Their experimental source workflow uses the `genexpr` target.
