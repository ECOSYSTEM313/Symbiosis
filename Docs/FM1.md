# FM-1 Studio

Use **Window → FM-1 Studio** (**⌥⌘9**) or click **PANEL** on an instrument. The [hardware tools guide](HARDWARE_TOOLS.md) walks through the keyboard, mapping banks, comparison memories and desktop manager.

[Open the seven-track starter song](FM-1%20Studio.symbiosis) and choose **Save As**. Each track has a playable instrument and an empty first clip. Select **Pulsar 8**, play a note and turn **Cutoff**. In **Devices**, select **CONTROLS** to recall its eight knobs. The first four tracks already have banks A through D. To map another instrument, free a bank first. On a blank song, search the browser for `fm1`.

![Symbiosis FM-1 Studio with the seven instrument tracks, control pages and file tools](../src/app/assets/fm1.png)

## Pick a workflow

| Goal | Where to start | Result |
| --- | --- | --- |
| Play and automate an instrument | Rack or Devices | Seven native instruments, also in the Symbiosis AU, VST3 and CLAP bundles |
| Edit an FM1 Open backup | File → Open, or drag in a project | An editable Symbiosis song with eight MIDI clips |
| Move a clip back to a backup | Set **SLOT** and choose **MERGE COPY** | A new project preserving the other tracks and settings |
| Build a custom FM-1 instrument | **SOURCE** or **EXPORT SOURCE** | One editable board application with the current patch |
| Run a compatible full firmware image on the Mac | **+ FM1-EMU** in Devices | A separate instrument track using the optional emulator plug-in |
| Try the panel without hardware | Extract the community kit, then open **Preview.command** or run `python3 preview.py` | Seven local browser previews, plus RemoteFM1 modules for compatible hosts |

### Design a sound

Pulsar 8 is a fixed-point acid bass. Page A controls cutoff, resonance, envelope depth and decay. Page B controls accent, waveform, drive and slide. Try **MONO** with overlapping notes for a glide. Use **2** through **8** for chords. The six [Felucca instruments](../tools/fm1-community/README.md) cover detuned oscillators, chip sounds, noise, phase distortion, stacked pitches and tonewheels. Each has its own two pages.

The eight knobs on each native instrument work with automation, MIDI Learn, macro links and modulation jacks. For example, patch an LFO into Cutoff, map a macro to Drive and perform the patch from a Controls bank. **SOURCE** exports the instrument, voice count and eight stored knob values. The modulator, cables, effects, clip and host automation stay in the song.

### Edit FM1 Open files

The Zig reader checks the header, version, payload length, checksums and project structure against the [FM1 Open Workbench format](https://github.com/m-vave/fm1_open/blob/b108106635303cba1303393f4bb7e387c41e5ded/sdk/WebUpdate.js#L543-L589). These files are specific to FM1 Open. Keep the original backup and the associated sample banks. All export commands require a new file or directory.

1. **File → Open** accepts a version 3 or 4 `.fm1` project, including the optional tuning block. It brings in the project tempo, notes, mute and solo. A bass `.fm1t` opens as a single Pulsar 8 track. The new song has no save path until you save it.
2. To stay in an existing session, choose **SLOT 1–8** on the instrument and click **OPEN**. A melodic track goes into a free scene without changing the song tempo. A bass timbre updates the current Pulsar 8. Drum and sampler tracks need a whole-project import.
3. Edit the notes. **SAVE TONE** creates a bass timbre. **SAVE CLIP** writes a fresh project with one populated slot. **SAVE NOTES** carries the notes of a Felucca track into a fresh project with a default bass sound.
4. To preserve a project's other material, select the destination slot and **MERGE COPY**, choose the original project, then save under a new name. The template retains its tempo, mix, tuning, swing, effects, locks and steps beyond the edited clip. Pulsar 8 updates a bass slot's settings and mono/poly mode. The six other native instruments write notes into an existing compatible slot. Check the copy in Workbench before transferring it.

**Sounds are approximate.** The bass mapping transfers eight controls. FM1 Open uses a two-position waveform and mono or four-voice polyphony. The FM, pluck and PSG previews use Phase, Trio and Lofi respectively. Drum and sampler previews use Drum Station. Sample audio, tuning, swing, effects, parameter locks and detailed mix settings are outside the preview. The CLI can extract and replace all six kinds of timbre as data.

**Pattern limits.** Use a piano-roll clip with 16, 32, 48 or 64 sixteenth-note steps and on-grid starts. A fresh project takes the scene tempo if present, otherwise the current tempo, rounded to 30–300 BPM. Chords can store up to eight pitches with shared velocity, probability and duration. The project has 16 shared chord shapes. Probabilities round to eighths and gates to supported lengths. Multi-step ties need 100% probability. Print sequencer patterns to notes and remove unsupported conditions, repeats, offsets and note expression first. Unsupported edits fail before writing a file.

### Run an entire firmware in a plug-in

Obtain [fm1-emu](https://github.com/joakimeriksson/fm1-emu#readme) separately and rescan in **Settings → Plug-ins**. Click **+ FM1-EMU** in the full Devices panel. Symbiosis looks for the emulator by class ID in CLAP, VST3, then AU order. In its editor, use **Load firmware / save** with a compatible, trusted `.fwsc` or `.fm1save` file. The emulator runs the image. Its own panel and MIDI implementation determine which controls work. In v0.6.1 the CLAP and VST3 host parameters observed here were Master and MIDI channel. A MIDI CC mapping depends on the loaded firmware.

The native instruments compile specific, reviewed source code. The [source importer](../tools/fm1-community/README.md) verifies the selected [Felucca-Engines revision](https://github.com/hugelton/Felucca-Engines/tree/9a304aac5b2c29b14f38b8c7777f2dea5531bb92) and generates the C adapter and Zig descriptions for those six engines. Other engines need their own adapter, control metadata, tests and license review.

### Which community projects work here?

| Project | Integration |
| --- | --- |
| [FM1 Open](https://github.com/m-vave/fm1_open) | Workbench file exchange. The [SMK-37 SDK](https://github.com/m-vave/smk37_open) targets a different keyboard. |
| [Felucca](https://github.com/hugelton/Felucca) | Six adapted synthesis engines. The panel, sequencer, patches and effects of the full OS remain separate. |
| [fm1-emu](https://github.com/joakimeriksson/fm1-emu/tree/master/crates/fm1-plugin) | Optional plug-in for compatible firmware and portable saves. Check the author's compatibility list for the exact build. |
| [Virtual FM-1](https://github.com/jbschooley/Virtual-FM-1) | A separate instrument. Use Symbiosis's normal plug-in browser for a compatible build. |
| [Melodee](https://github.com/keremimo/melodee), [x0x](https://github.com/charlesvestal/fm1-x0x), [ZP12](https://github.com/zvenson/zp12), [SHRUB](https://shrub.audio/editor/notes) | No native port or project conversion in this release. Check each project's firmware version and data format before trying a copy in the emulator. |

The [developer wiki](https://github.com/fm1-dev/wiki), [firmware directory](https://github.com/aroum/fm1-custom-fw) and [source collection](https://github.com/2bbb/fm1-firmware-collection) are starting points for new adapters. A listing alone does not establish permission to redistribute an engine, a sample bank or an entire OS.

## Build for the board

![Pulsar 8 control page A in the FM-1 host simulator](../src/app/assets/fm1-panel.png)

The [board guide](../hardware/fm1/README.md) covers dependencies, target builds, testing and sharing. To try a change, export a patch and edit `sym_patch.h` for startup values or `app.c` for the screen, buttons or MIDI. The **SEL** button switches between the two four-knob pages. **HOME** restores the patch. **PLAY** silences it. For the seven Symbiosis builds, [MIDI Learn profiles](MIDI_PROFILES.md#fm-1-builds-exported-from-symbiosis) use CC 20–27. Firmware by other authors may use different assignments.

From the repository root with Zig 0.17.1 and the [pinned fm1-base checkout](https://github.com/tidelands/fm1-base/tree/7bc43d485ee4bc3e2735f05beab88d5e897e4940) configured as described in the board guide, try the simulator first.

```sh
zig build fm1-kit -- zig-out/fm1-kit
export APP="$PWD/zig-out/fm1-kit/pocket"
python3 hardware/fm1/build.py host --app "$APP"
python3 hardware/fm1/build.py web --app "$APP"
python3 hardware/fm1/build.py rfm1 --app "$APP"
```

`zig build fm1-core` stages just the portable Pulsar 8 engine, header, startup patch and license. The DAW and file exchange are Zig. The shared audio interface uses freestanding C99 so the PI32v2 toolchain can compile it. Each instrument owns 8 KiB of state. The board supplies note, control and stereo render calls. A future KICK port will need a separate adapter for the processor, controls, audio buffers and timing. This build targets the FM-1 only.

**Hardware status.** Seven development images compiled. Each booted in fm1-emu v0.6.1, produced audio from MIDI and retained the original firmware bytes in saved state. CLAP and VST3 ran in a Symbiosis test host at 48 kHz. An independent AU test at 44.1 kHz played the instruments before and after restoring state. Oscillator and rotor phases may differ after recall. A physical unit is still needed to verify timing under load, stack headroom, audio, display, MIDI and recovery. The tools do not flash devices. Back up the currently installed firmware's data before changing OS. The community kit omits the hardware SDK and device images.

### Preview your own export in one command

In the extracted **Symbiosis-FM1** community folder, use Python 3 with Pillow and Zig 0.17.1 on PATH. Run this command with the path you exported from the DAW.

```sh
python3 preview.py --app "/path/to/Pulsar 8 FM-1"
```

The launcher builds a temporary copy using the bundled platform sources. Only the browser assets are served on the local computer. Click **Switch on**. Turn K1–K4 or use **SEL** for the next four controls. Try **HOME** to hear the patch you exported. Press Control-C in the terminal to stop. Use your own or another trusted source folder.

### Make the community archive

Start with the seven source folders from `fm1-kit`. Build the Pulsar simulator for the panel images, then the web and RemoteFM1 targets for each instrument using the pinned platform checkout. The packager collects the sources, licenses, browser panel and RemoteFM1 modules. It writes `zig-out/Symbiosis-FM1-Community.zip` by default.

```sh
python3 hardware/fm1/build.py host --app "$PWD/zig-out/fm1-kit/pocket" || exit 1
for id in pocket analog lofi noise phase trio wheel
do
    APP="$PWD/zig-out/fm1-kit/$id"
    python3 hardware/fm1/build.py web --app "$APP" || exit 1
    python3 hardware/fm1/build.py rfm1 --app "$APP" || exit 1
done
python3 hardware/fm1/community/package.py zig-out/fm1-kit --base "$FM1_BASE"
```

Extract the ZIP into a clean directory and run `python3 preview.py`. Select an instrument and click **Switch on**. Check the keys, both knob pages and **HOME**. Use **All instruments** to go back. Stop the local server with Control-C.

## Batch commands

Run these from the repository root after building the app. Track, scene and slot numbers start at 1. Omit the slot on import to get all eight tracks. The last export example merges the first clip into slot 3 of an existing backup. Use a bass slot for the Pulsar track.

```sh
B=zig-out/Symbiosis.app/Contents/MacOS/Symbiosis
"$B" fm1 starter Studio.symbiosis
"$B" fm1 source Studio.symbiosis PhaseBoard 5
"$B" fm1 import Backup.fm1 Session.symbiosis
"$B" fm1 import Backup.fm1 JustThree.symbiosis 3
"$B" fm1 export Studio.symbiosis Bass.fm1t 1
"$B" fm1 export Studio.symbiosis Edited.fm1 1 1 3 Backup.fm1
"$B" fm1 extract Backup.fm1 Original.fm1t 3
"$B" fm1 replace Backup.fm1 Patched.fm1 3 Bass.fm1t
```
