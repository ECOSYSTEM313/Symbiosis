# Hosting VCV Rack and Cardinal after the MIT switch

**Status: open question, 2026-12-31. Nothing is built and no code has been copied.**

The owner asked whether, now that Symbiosis is MIT ([LICENSE](../LICENSE)), we could build our own Rack host for VCV's plug-in format, and whether we could export to Rack and test in our DAW. The earlier study is [VCV_RACK.md](VCV_RACK.md), rejected on 2026-12-30. This page reopens the question against the new licence and proposes the cheapest way to answer it.

## 1. What changes with MIT, and what does not

The MIT switch changes what **we** may license. It does not change the licence of Rack or Cardinal. Checked on 2026-12-31:

- **VCV Rack core** is GPL-3.0-or-later. VCV's [plugin licensing guide](https://vcvrack.com/manual/PluginLicensing) recommends GPLv3+ for free plug-ins as well.
- **Cardinal** (the plug-in build of Rack by DISTRHO) is built on the same code. Its [licence table](https://git.kx.studio/DISTRHO/Cardinal/src/tag/26.01/docs/LICENSES.md) lists Rack as GPL-3.0-or-later and DPF, its framework, as ISC and GPL-2.0-or-later. Some bundled modules are GPL-3.0-only, and some artwork is CC-BY-NC-ND-4.0. Those entries come from several commits, so they must be read again before any release.
- **Third-party Rack modules** each carry their own licence, and some allow only non-commercial use of their art.

So:

| Route | Does our MIT app contain GPL code? | Effect |
|---|---|---|
| Link Rack's engine into the app (Route B in [VCV_RACK.md](VCV_RACK.md)) | Yes | The distributed app must be GPL-3.0-or-later. MIT no longer applies to the whole app. |
| Copy or port Rack's code, panels or names | Yes | Same as above, and a name or panel can be claimed as theirs. Not allowed under our rules. |
| Load a Rack plug-in that a user installed, at run time, in a separate worker (as for any CLAP or VST3) | No, if we ship no Rack code | The user's copy keeps its licence. We must not ship or bundle it. |
| Write a `.vcv` patch file from our own data | No | Only the file format is needed. The slugs and parameter ids must come from the public manual or from facts, not from copied source. |

**Answer:** being MIT does not let us link Rack. It lets us host separately installed plug-ins, the same as we host any CLAP or VST3 plug-in, and it lets us write files that Rack can open.

## 2. Testing in our DAW without any new code

The existing plug-in host already loads CLAP and VST3 bundles from user folders, in a worker process, with knobs, jacks, snapshots and saved state ([PLATFORMS.md](PLATFORMS.md), [plugin.zig](../src/rack/plugin.zig)). Cardinal is distributed as a CLAP bundle. So the first test needs no line of our code:

1. Install Cardinal yourself from its own release, into the CLAP folder the app scans.
2. Open the browser and add a Cardinal device. Load a patch inside it.
3. Check: parameters visible as knobs, state saved and reopened, a crash does not close the app, CPU at 64 frames.

This is the "Route A" spike from [VCV_RACK.md](VCV_RACK.md) section 5, step 3, and it answers most of the question. The limit is that Cardinal shows its own window and each patch is one instance.

## 3. Export to Rack

A `.vcv` file is JSON: modules with a plug-in slug, a model slug, parameter values and cables. Writing one from a Symbiosis patch is possible without Rack's code, but only for modules whose slugs and parameter order we know as facts. A first export would cover a few core modules (oscillator, filter, envelope, mixer) and report every device it cannot map. Testing it needs Rack itself, run by the owner.

This is a file writer, not a host. It is the smallest useful step toward "export to their rack".

## 4. What this does not do

- It does not link Rack or Cardinal into the app, and it does not copy their code, panels or module names. That would turn the app GPL and go against the owner's 2026-12-30 decision and the rule in [VCV_RACK.md](VCV_RACK.md) of using ideas only.
- It does not ship any Rack module or artwork.
- It does not decide for the owner whether Rack modules may be shown by name in the browser. Each module's licence must be read first.

## 5. Decisions for the owner

1. **Hosting a user-installed Cardinal** (section 2): yes or no. Recommended: yes, as a test with no code.
2. **Linking Rack's engine**: no under current plans, because it makes the app GPL. Confirm or reverse the 2026-12-30 rejection knowing this.
3. **`.vcv` export** (section 3): yes or no. Recommended: yes, for core modules only, with a report of what was left out.
4. **Naming Rack modules** in the browser: yes with their licence shown, or no.

## 6. Order of work, if the owner agrees

1. Cardinal spike (section 2), numbers written here.
2. `.vcv` writer for four core modules with a test that the file reads back and lists every device it skipped.
3. Check the written file in Rack on a real machine.
4. Decide on a panel or window only after steps 1 to 3 pass.
