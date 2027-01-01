# From a Lab Protein to Push 3 or Move

Start with **Glass Reed** for a playable voice or **Eel** for a stereo phaser. Choose an export based on where you want it to run.

| Destination | Export | What you get |
| --- | --- | --- |
| Desktop Max | [`max`](../hardware/modular/targets/max/README.md) | An editable MSP external project and a wired help patch. The portable compiler supports 27 Lab starters. |
| Push 3 standalone pilot | `genexpr` | DSP text to paste into a `gen~` codebox in a self-contained Max for Live device. |
| Move Takeover pilot | `genexpr` | The same DSP text for a `gen~` codebox inside RNBO. |

Symbiosis leaves installation and hardware deployment to the artist. It does not load `.amxd` files or host Max. Pure Data remains available inside the DAW. Wave 16 and Slice X4 are native Zig devices outside the Protein compiler.

## Build a desktop Max external

Run `zig build modular -- export "Glass Reed" --target max --out zig-out/reed-max`. Follow the [local SDK instructions](../hardware/modular/targets/max/README.md) to compile it, install the resulting package and open the help patch. The project uses a separate checkout of [Cycling ’74's Max SDK base](https://github.com/Cycling74/max-sdk-base). There is no RNBO dependency.

An oscillator receives MIDI note number, gate, FM and modulation as signals. Stereo effects receive audio and sidechain pairs plus modulation. The final inlets control up to four normalized parameters at sample rate. In the included help patch, click Gate to play the voice. Try connecting a control object such as `sym.moth~` to `sym.glass-reed~` in the desktop patcher.

All 27 portable starters and four signal test programs compiled as Apple Silicon `.mxo` bundles. The entry point and local signatures were checked. The host-independent processor tests cover stereo sidechains, unconnected controls, cutoff, gate and modulation. Playback inside Max remains unverified.

## Try the two GenExpr examples

Run from the repository or the standalone [Modular kit](MODULAR.md). Each export needs a fresh destination.

```sh
zig build modular -- list --target genexpr
zig build modular -- check "Glass Reed" --target genexpr
zig build modular -- export "Glass Reed" --target genexpr --out zig-out/reed-gen
zig build modular -- export Eel --target genexpr --out zig-out/eel-gen
```

Substitute a saved `.protein` path for the starter name to check your own oscillator or effect. Use `list --target genexpr --all` to see which blocks prevent export. Unsupported programs fail before a project is written. For example, Spider Silk needs delay memory, which this version lacks.

1. Open the exported folder. Keep `source.protein` for editing in the Lab. The folder's README maps the controls, and `panel.json` includes ranges, defaults and curves.
2. In Max, open a `gen~` patcher. Paste the **contents** of `device.genexpr` into a [GenExpr codebox](https://docs.cycling74.com/userguide/gen/gen_genexpr/). Wire numbered Gen inputs to the codebox and its two outputs to Gen outputs 1 and 2. Begin with the monitor gain down.
3. Feed the signals below. Send each parameter a value between 0 and 1. The exported equations handle logarithmic ranges and whole steps. For a first test, leave the parameters at their defaults.
4. To pick a different order, add `--knobs bite ratio fall edge` to the Glass Reed export. Choose up to four distinct controls. Omitted controls stay at their saved values.

| Example | Signal inputs | Parameters in default order | First check |
| --- | --- | --- | --- |
| Glass Reed | 1 MIDI note number, 2 gate, 3 FM in octaves, 4 modulation | Ratio, Bite, Fall, Edge | Set 1 to 69 and 3–4 to zero. Switch the gate from 0 to 1, then back to 0. Listen for an A with a bright attack and a clean release. |
| Eel | 1 left audio, 2 right audio | Speed, Depth, Place, Back | Feed a stereo signal. Turn Depth up slowly and listen for movement on both channels. |

The default four parameters are named `sym1` through `sym4`. Glass Reed has one voice per instance and a 4 ms attack and 30 ms release. Give it a fresh gate edge on retrigger. Use host voice allocation for chords. Both exports limit each output to ±1. Other effect programs can use sidechain signals on 3–4 and modulation on 5. Unused inlets can be absent.

## Choose the wrapper

### Push 3

For **controller mode**, build and audition the instrument or effect in Live on the computer. For **standalone**, keep the first device self-contained. Start with Max for Live objects and the Gen patch, freeze the device with its dependencies, then transfer it and test with the computer disconnected. Ableton gives no compatibility guarantee for third-party devices on standalone Push. See [Ableton's compatibility guidance](https://help.ableton.com/hc/en-us/articles/8506527153308-Max-for-Live-Devices-on-Push-3-standalone) and [device production guidelines](https://github.com/Ableton/maxdevtools/blob/main/m4l-production-guidelines/m4l-production-guidelines.md).

- Put the four named parameters in the first encoder bank with [live.banks](https://docs.cycling74.com/reference/live.banks). Keep the remaining positions available for host controls such as level and dry/wet.
- Keep playback independent of display support. An optional [live.push](https://docs.cycling74.com/reference/live.push) view can use a 960 × 160 four-plane ARGB char matrix. The newer display control and frame notifications depend on Live version. Test the ordinary parameter view first.
- Avoid a required compiled external. Ableton describes a Linux build for Push, but [Cycling '74's SDK response](https://github.com/Cycling74/max-sdk/issues/70) gives no schedule for public third-party Linux external support. [RNBO inside desktop Max for Live](https://rnbo.cycling74.com/learn/rnbo-and-max-for-live) also needs a separate standalone check.

### Move

Use **RNBO Move Takeover** for the first device. Ableton describes this as experimental alpha. It replaces Move's normal workflow while active. It cannot open a Max for Live device directly. Authoring RNBO patches requires full Max and the RNBO add-on. Move owners can use prebuilt content and edit graphs in the RNBO web interface without those authoring licenses. See the [Move FAQ](https://help.ableton.com/hc/en-us/articles/26178813450140-RNBO-Move-Takeover-FAQ).

1. Create a new RNBO patch with [gen~ inside RNBO](https://rnbo.cycling74.com/learn/gen-rnbo). Reuse the Gen patch and set `@exposeparameters 1` to make the controls visible. Keep the GenExpr inside Gen's codebox. RNBO's own codebox uses a different language.
2. Wire RNBO MIDI or audio and map the four parameters. Keep Live-specific objects outside this patch. Check note-on, note-off, encoder direction and levels in the [Move simulator](https://docs.cycling74.com/learn/articles/01-using-the-simulator/).
3. Follow [Takeover setup](https://rnbo.cycling74.com/learn/move-intro-and-setup), test on the device and verify a save and reload before sharing an [RNBO package](https://rnbo.cycling74.com/learn/importing-and-exporting-packages).

## What belongs in the MIT repository

Keep the original Protein compiler, exporters and examples under the [Symbiosis license](../LICENSE). Both targets read the same Lab program as the Zig target. The GenExpr pilot emits text without using the SDK. The desktop adapter links against an artist-supplied SDK and stages its license alongside the compiled external. Neither exporter distributes Max or RNBO-generated code. Rights to artist-supplied materials still matter.

| Component | Distribution consideration |
| --- | --- |
| Max SDK | The [SDK license](https://github.com/Cycling74/max-sdk/blob/main/LICENSE.md) covers the C headers and example source. Preserve the required notices if incorporating those files. |
| Max and its tools | The [Max 9 end-user agreement](https://support.cycling74.com/hc/en-us/article_attachments/34919268208403) separately governs the application. The SDK grant gives no blanket permission to embed Max as a DAW runtime. |
| RNBO output | Cycling ’74 distinguishes MIT engine support code from generated patch source, for which it offers GPLv3 or the Cycling ’74 export license. Cloud-built binaries also have export terms. Review the [licensing FAQ](https://support.cycling74.com/hc/en-us/articles/10730637742483-RNBO-Export-Licensing-FAQ) and the [export license](https://support.cycling74.com/hc/en-us/articles/10730031661587-Cycling-74-License-for-Max-Generated-Code-for-Export) before distributing generated code or products. |

This is an engineering recommendation. Check the terms for the versions, assets and distribution channel you actually use before release.

## When to split out an RNBO service

The existing repository is enough for both source exporters. The current workflows need no server, credentials or uploads. Keep `source.protein`, the parameter map and editable GenExpr as the interchange format. If automated RNBO builds become useful, first confirm an authorized build interface and license for the intended service. A separately deployed worker could then manage the licensed tools, access controls and generated artifacts. A new repository on its own would grant no additional rights.

## Verification and next step

Run `zig build test-genexpr` with a C++17 compiler on PATH. The test translates the scalar equations of these two fixed examples to C++ and compares 4,096 stereo samples at 48 kHz with the portable Lab backend. It checks default and custom control orders, omitted controls, unsupported blocks and gate release. The largest measured RMS difference across those cases was under 0.00051.

In a separate local syntax check, the RNBO GenExpr parser (version 1.4.5) included with Live 12 accepted both examples with default and custom controls. The kit includes no Cycling ’74 parser or runtime. Compilation in Max, Live project recall, the simulator and physical hardware remain unverified.

Start on hardware with **Eel** to check stereo I/O and four controls without any MIDI dependency. Then try **Glass Reed**, including repeated notes, transport stop and reloading the device. If both work, prototype a single wavetable with frame morphing and measure CPU and memory on each device before attempting the rest of Wave 16.
