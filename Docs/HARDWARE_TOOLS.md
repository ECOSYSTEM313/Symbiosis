# Symbiosis hardware tools

For combined inputs, clock drift correction, saved studio layouts and automatic alignment, see [Recording across audio interfaces](INTERFACES.md).

For multitrack interface setup and remote mixing, see [WING Rack and TASCAM Model 24](CONSOLES.md).

Start with the ZIP for the device you want to work on. Each package runs locally. You can try the FM-1 panel, build a patch and prepare Tracker samples without connecting hardware. None of these packages flashes a device.

| I want to | Package in `zig-out/` | First step |
| --- | --- | --- |
| Make a device from a Protein | `Symbiosis-Modular.zip` | Extract the kit, open `Docs/Modular-Lab.html` and choose **Glass Reed**. The [guide](MODULAR.md) covers editing and building. |
| Play an FM-1 instrument in the DAW or a plug-in | `Symbiosis-Hardware-macOS.zip` | On an Apple silicon Mac, open the enclosed song in Symbiosis and press **⌥⌘9**. |
| Develop a patch, preview it and keep versions | `Symbiosis-FM1-Community.zip` | Extract the entire kit. Open **Manager.command** on Mac or run `python3 manager.py` with Tk. |
| Prepare sample instruments or inspect patterns for Tracker+ | `Symbiosis-Tracker-macOS.zip` | In Terminal, open the extracted folder and run `./sym-pti --help` or `./symbiosis-pattern --help`. |
| Play a project on an ARM64 Linux handheld | `Symbiosis-PortMaster-ARM64.zip` | Extract into Ports. Keep **Symbiosis.sh** next to the **symbiosis** directory. |

## Modular instruments and effects

Use `zig build modular -- kit --out zig-out/Symbiosis-Modular.zip` to make the standalone source kit. You can also [open the gallery](Modular-Lab.html) directly and save a Protein. Use `zig build modular -- list --target esp32` for host instruments or choose another [target](MODULAR.md#choose-a-target).

## Play a patch, then build it

![FM-1 Studio showing the four active encoders, eight editable parameters and playable keys](../src/app/assets/fm1-studio.png)

1. Open [FM-1 Studio.symbiosis](FM-1%20Studio.symbiosis) and choose **Save As**. Click **PANEL** on a device in Rack or Devices, or choose **Window → FM-1 Studio**. In a song with no FM-1 instruments, **+ PULSAR 8** adds a track with an empty clip.
2. Click a key or play the bottom letter row starting on **Z**. Try **TAB** to switch the four encoders from cutoff, resonance, envelope and decay to accent, wave, drive and slide. Drag the eight knobs above the hardware directly. Hold Shift for fine changes.
3. Select memory **1** and press **STORE**. Change some knobs, select **2** and store again. Select a number and press **RECALL** to compare. **SAVE** on the hardware stores to the selected memory. These eight memories are temporary and clear when you change instrument or close the panel. Save the project or use **EXPORT SOURCE** to keep the current sound.
4. Click **EXPORT SOURCE**, select a parent folder and open that exported folder in the community manager with **Add source folder**. It contains the synth, its eight settings and the voice count. Project effects, clip automation and mappings stay in Symbiosis.
5. In the manager, adjust the two banks and press **Save version**. Choose **Preview** and click **Switch on** in the browser. **Test host** runs the simulator, **Build web** creates a browser preview and **Build RemoteFM1** creates a module for a compatible host. Use trusted source folders because the simulator compiles and runs native code. Original files stay in place. Versions and builds go to `~/Music/Symbiosis/FM-1/`.

The manager can play the bundled browser previews without a compiler. See the [kit instructions](../hardware/fm1/community/Read%20me.txt) for Python, Zig and build dependencies, [backup exchange](FM1.md) for FM1 Open files, and the [board guide](../hardware/fm1/README.md) for hardware builds.

### Panel controls

The layout follows the [M-VAVE FM-1 front panel](https://www.m-vave.com/product?id=fm-1). The display and button assignments below belong to the seven Symbiosis instruments. The separate FM1-EMU plug-in retains its own editor.

| Control | Function in Symbiosis |
| --- | --- |
| **1** or **HOME** | Return to the first four voice knobs. **ENV** and **LFO** jump to the first and second halves of the voice controls. |
| **2–5** | Use project Controls banks A–D. Click **+ LEARN** and then click a movable parameter in the main window. Use **GLO** to edit the bank. The song stores these assignments. |
| **6** or **FX** | Adjust four channel EQ gains and sends A–D. **EQ ON/OFF** switches the channel EQ. The plug-in editor uses the second half for band frequencies. |
| **TAB**, **SEL** or **SELECT** | Switch the four right encoders between knobs 1–4 and 5–8. The LCD rows are draggable too. |
| **MASTER**, **PRESETS**, **ALGORITHM** | Change this track's level, select a comparison memory, or set one to eight voices. |
| **[** and **]**, **OCT−** and **OCT+** | Shift by up to two octaves either way. The default 27-key range is F3 through G5. Escape or changing window focus releases held keys. |
| **ARP** | Add the track arpeggiator on first use, then toggle its bypass. |
| **EDIT**, **SEQ** | Show the instrument or its tracker in the main window. |
| **Space**, **PLAY**, **REC** | Toggle playback or record on the selected track. |
| **SLOT**, **OPEN**, **SAVE TONE** or **SAVE NOTES** | Choose an FM1 Open project slot and exchange files. This slot is independent of the temporary comparison memories. The device strip also offers **MERGE COPY**. |

The native AU, VST3 and CLAP editors share the keyboard, voice controls, comparison memories and FX. Use the host for playback, recording and sequencing. Keyboard shortcuts and cross-track control banks belong to the standalone window.

## Take a sample to Tracker+

From the extracted Mac tools folder, use a WAV exported from Symbiosis. These commands create a new instrument with 16 beat slices and inspect its settings.

```sh
./sym-pti pack Break.wav "1 Break.pti" --beats 16
./sym-pti inspect "1 Break.pti"
```

The [instrument guide](../hardware/tracker-instrument/README.md) covers loops, WAV markers, extracting audio and banks of up to 48 files. The [pattern guide](../hardware/tracker/PATTERNS.md) covers read-only checks and tab-separated exports of stored steps. The format reference is the [Polyend Tracker Community Edition source](https://github.com/polyend/tracker-ce/tree/24e7d401c815c6336936ddaae8dbd4f7a5e30388). Test on a copy of your SD card. These tools work on individual files and leave project assembly to the Tracker.

## Play on a handheld

The [handheld guide](../hardware/handheld/README.md) covers the four pages, audio settings and saving takes. The player requires ARM64 Linux, glibc 2.31 or later, SDL2 and ALSA. It starts paused with the seven-track starter and empty clips. Press **L** to reach Steps, **A** to enable a step, **R** to return to Perform, then **Y** to launch the clip. Press **Start** if stopped. **Select + Start** exits and saves a new take by default.

The desktop builds are signed ad hoc for local use. The handheld ZIP is a local PortMaster package. Hardware playback, audio latency, gamepad layouts and firmware compatibility still need checks on the target devices.
