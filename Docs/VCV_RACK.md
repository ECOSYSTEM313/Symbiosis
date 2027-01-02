# VCV Rack and Cardinal in Symbiosis

**Reopened 2026-12-31:** see [VCV_RACK_REVISIT.md](VCV_RACK_REVISIT.md) for the question after the MIT switch.

**Rejected on 2026-12-30.** Symbiosis will not load VCV modules or use their code. It builds its own, and only the ideas come from outside: see [MODULE_IDEAS.md](MODULE_IDEAS.md). The rest of this page is kept as the study it was.

VCV Rack is a free, open-source modular synthesizer that runs on a computer. Cardinal is a build of the same modules as a plug-in, for use inside a host. This page asks how Symbiosis could run them as first-class citizens, meaning as devices that behave like our own: they live in the song, take clips and automation, move and follow knobs, and send and receive cables like any other module. It reads the code as it is today and proposes an order. Nothing here is built yet.

"The rack" in this document means Symbiosis's own module rack (`src/rack/`). "VCV Rack" means the Eurorack emulator by VCV.

## 1. What the two programs are

- **VCV Rack** is a standalone program with a patch editor. Its modules are Eurorack-style: a panel of knobs, jacks and cables, with audio and control (CV) signals on the same cables. Its modules come from the core package and from a library of third-party modules, each in a `.vcvplugin` folder with its own licence. Its own patch format is `.vcv`, a JSON file.
- **Cardinal** takes the same engine and modules and packages them as a plug-in (CLAP, VST3, LV2, and others), using the DISTRHO plug-in framework. It runs a Rack patch inside a host, with the patch saved in the host's project.

Both draw their panels with OpenGL and NanoVG. Symbiosis draws with Metal on macOS (see [GPU.md](GPU.md)), so they do not share a renderer.

Before any code is written, the source of both must be read again for the exact licence of each, the exact entry points of the engine, and the number of ports each module has. This page gives the picture from the outside.

## 2. Where it would fit

Symbiosis already hosts other programs' code in three forms, and a Rack device would be a fourth or a variant of one of them. The code is in [src/rack/plugin.zig](../src/rack/plugin.zig):

| Today | Format | What it gives |
|---|---|---|
| Audio Units | `unit` | Macs, the system list |
| CLAP | `clap` | Bundles in user folders, scanned in a process of their own |
| VST3 | `vst3` | Bundles in user folders, same rule |
| Pure Data | `pd` | Patches as devices, built in from unmodified upstream C |

The plug-in host already does most of what a Rack device needs: knobs that point at settings (`Parameter` in [src/rack/plugin/common.zig](../src/rack/plugin/common.zig)), jacks for audio and CV, notes in and out, snapshots, morphing, a patch bay, saving state with the song, a MISSING state for a plug-in that is not installed, and worker processes so a crash does not take the app down. The Pd device is the closest match. It is an open-source engine, built into the app without a fork, that plays a file the song keeps. [PURE_DATA.md](PURE_DATA.md) and [src/rack/plugin/pd.zig](../src/rack/plugin/pd.zig) are the models to copy.

Two routes follow from that.

### Route A: Cardinal as a plug-in

Build Cardinal as a CLAP or VST3 bundle and let the existing host load it. Nothing new is needed in the engine.

- **Cost:** low. Only the build and a test.
- **Gains at once:** every Cardinal module works, one patch per instance, in the existing plug-in folder, with the existing isolation and snapshots.
- **Limits:** the knobs are only what Cardinal exposes as host parameters, which may be few. The panel is Cardinal's own window, not ours. Each patch is a single plug-in instance with its own state, and cables to other Symbiosis devices go through a limited number of jacks. A patch cannot be opened in our patch editor.

### Route B: a native Rack device

Link Rack's engine into the app, as the app already links the Pd engine and MTS-ESP: a pinned commit, compiled by `build.zig` from unmodified sources, with a thin Zig layer. Each Rack patch becomes a device in the rack. The device holds the engine graph, and its knobs, jacks and cables are the module's own.

- **Cost:** high. The engine is C++, with its own build system. Its threads and its sample-by-sample processing must be fitted into our block-based audio thread. Its GUI is not used.
- **Gains:** every Rack module's knob can be a Symbiosis knob, with clips, macros, morphing and automation as for any device. Every port that matters can be a jack, so a Symbiosis LFO can move a Rack filter and a Rack envelope can move a Symbiosis reverb. The `.vcv` patch goes into the song, as the Pd patch does. Changes are made between blocks, as Pd patches are swapped.

**Recommendation:** start with Route A as a measured spike, then decide on Route B. The spike answers the questions Route B depends on: how much of Rack's state a plug-in exposes, what a Rack graph costs per block, whether Cardinal runs stable in the worker process, and whether a licence check passes. Route B is the answer to "first-class". Route A is the answer to "usable this month".

## 3. What "first class" should mean

These are the tests. A device passes when each item works without a workaround.

| Area | Test | Already there from |
|---|---|---|
| Install | The browser lists the Rack modules and the Rack patches in the plug-in folders, as for Pd | Plug-in folders, Pd browser entry |
| Song | The song keeps the patch and its data; a song sounds the same on a computer without the library | Pd package, `Freeze` and luggage |
| Missing module | A module that is not installed keeps its place, its state and its cables, shows MISSING, and saves the data back | Plug-in MISSING state |
| Knobs | Each Rack setting can be a knob, and the knob follows when the setting moves in the panel | `Parameter`, knob choice |
| Jacks | Each audio or CV port can be a jack, up to the rack's free inputs and outputs; the rest stay in the module | Patch bay, `JACK` |
| Clips | Clip automation of any Rack setting works, with lanes that go round with the clip | Song and clip automation |
| Macros and morph | Macros and morphing move Rack settings, with snapshots of four corners | Macros, morph, snapshots |
| Tempo and notes | Notes, the clock and the transport reach the patch, as in Pd (`notein`, `receive playhead`) | Pd transport and MIDI table |
| Sound | Audio in and out per port, the side chain where the module has one | Stereo pairs, `Side` |
| Freeze and export | A frozen track and a DAWproject export keep the sound, with the device's plug-in mapping | Freezing, DAWproject plug-in mapping |
| Isolation | On macOS and Linux the library runs in a worker process, as AU, CLAP and VST3 do | Worker sockets |
| Panel | The module's panel is shown in our own skin, or in its own window with WINDOW | Skins, plug-in WINDOW |

The last row is the hard one, and it is a decision. Rack's panels are SVG and its GUI is OpenGL. Options are to draw our own panel from the module's parameters and port list, to render the SVG with our own renderer, or to open Rack's window and keep our knobs as the handles. A first version can use the window, and our panel can follow.

## 4. Benefits, and what they cost

**Benefits**

- **Breadth.** The rack has about 300 module kinds and room for 2,048 modules ([Optimization.md](Optimization.md)). Rack's library is a large set of modules that already exist, tested by many users. [adv_modules.md](research/adv_modules.md) and [new_devices.md](research/new_devices.md) list many of the same ideas, to be built from scratch.
- **Patch sharing.** A `.vcv` patch from the community opens in a song, so people with a Eurorack background can use the program without learning our devices.
- **Cross-platform.** Rack runs on macOS, Windows and Linux. A Rack device would be a way to get modular sound on Windows and Linux, where [PLATFORMS.md](PLATFORMS.md) still lists CLAP and VST3 hosting as unfinished.
- **Control.** Symbiosis's clips, macros, morph and jacks are richer than Rack's own, so a Rack patch gains automation it never had.

**Costs and risks**

- **Licence.** Symbiosis is under the [MIT licence](../LICENSE). Rack and Cardinal are GPL-family (check the source before relying on it). Their library modules each have their own licence, and some are not open source. Symbiosis must not ship a library module whose licence forbids it, and must say which modules are free. This is the first question to settle.
- **C++ policy.** The app's Windows and Linux sound is pure Zig, with no C of ours ([NATIVE_FEATURES.md](NATIVE_FEATURES.md)). Pd and MTS-ESP are exceptions, each unmodified upstream and pinned. Rack would be a larger one, in C++. This needs an owner's decision, as the others did.
- **Threading.** Rack assumes its own audio thread and per-sample calls. Route B has to run it inside our block thread without blocking. The Pd approach (new patch swapped between blocks, nothing waits) is the model. The worker for live hosting ([live.zig](../src/rack/plugin/live.zig)) shows the pattern.
- **Jacks.** A Rack module can have more ports than the rack has free jacks (6 inputs and 15 outputs, in stereo pairs, under [guide.md](GUIDE.md#the-patch-bay-of-a-plug-in)). A patch with many ports needs a rule for which ports get jacks, as the patch bay already does.
- **CPU.** A large Rack patch at audio rate is expensive. The meters in [Optimization.md](Optimization.md) measure it. The tail of a patch should be reported as load, as other devices are.
- **Two philosophies.** The owner's direction is own devices built from data sheets and original names (see [CONSOLES.md](CONSOLES.md) and [Models.md](Models.md)). Rack is a way to add modules we did not write. It complements the built ones rather than replacing them, and its modules keep their own names, as third-party plug-ins do.
- **Build.** Rack's build is not `build.zig`. The first step is to compile its engine from a pinned commit within `build.zig`, as the MTS-ESP sources are.

## 5. Order of work

1. **Licence check.** Read the licence of Rack, Cardinal and each library module that might ship, and write the result in this document. Stop here if the answer is that they cannot be used.
2. **Owner's decision on C++.** Yes or no for an unmodified C++ engine, as was done for Pd and MTS-ESP.
3. **Spike with Cardinal (Route A).** Build the plug-in on macOS, load it through the existing host, and measure: parameters exposed, state saved and restored, CPU at 64 frames, behaviour in the worker, and a crash test. Write the numbers here.
4. **Decision on Route B** from the spike.
5. **Engine link (Route B).** Compile the pinned engine into `build.zig` on macOS, with one device that plays one patch and no jacks. Test: the patch makes sound with the rack at 48 kHz and 64 frames, and stays silent when it should.
6. **Knobs and jacks.** Map parameters to `Parameter`, ports to the jack pool, with the patch bay as for plug-ins. Test with a clip that moves a Rack filter and with a Rack LFO that moves a Symbiosis knob.
7. **Song and missing module.** Save and reopen a song with the patch and with the module removed. Test on a computer without the library.
8. **Library scanning.** Find `.vcvplugin` folders in the user's plug-in folders and approve them as for CLAP folders. Test: a crashing module does not take the app down.
9. **Panel.** Decide between our own panel and Rack's window (section 3), and build the chosen one.
10. **Other platforms.** Windows and Linux, once macOS passes steps 5 to 8. The worker is not available on Windows, so the rule there is to run in process and test the crash case separately.

Each step ends with a test in the repository and a line in [READINESS.md](READINESS.md).

## 6. Decisions for the owner

- Is an unmodified C++ engine acceptable, as for Pd and MTS-ESP? (Step 2.)
- Which library modules may Symbiosis name, list or ship, given their licences? (Step 1.)
- Route A first, Route B first, or both? Recommended: A as a spike, then B.
- Panel: our own drawing, or Rack's window for the first version? (Section 3.)
- Should the library be bundled in the app, or only found in folders the user has installed? Recommended: found in folders, as CLAP and VST3 are.

## 7. What this does not do

- It does not replace the built-in modular devices, the Pd patch editor or the plug-in host.
- It does not add an editor for Rack's cables. A later patch editor, as for Pd, could.
- It does not use Rack's GUI in the main window.
