# Symbiosis oscillators for the Korg minilogue xd

Choose from [14 playable oscillators](units/README.md) for the MULTI ENGINE. Start with [Tide Pool](Symbiosis.mnlgxdunit) for two gently beating waves, [Spider Silk](units/Spider%20Silk.mnlgxdunit) for a plucked string or [Lark](units/Lark.mnlgxdunit) for a singing vowel. Each file takes one user oscillator slot.

The suggested layout keeps **USER 1 for Waves**, puts Symbiosis in **USER 2–15** and leaves **USER 16 free**. Back up the xd first. Programs can recall oscillators by slot, so moving one can change the sound of an existing program. The [Symbiosis MIDI mapping](../../Docs/MINILOGUE_XD_MIDI.md) controls the synth and leaves the installed files alone.

## Install with Sound Librarian

Use this method to choose exact slots or organize a partially filled instrument.

1. Check that your xd has firmware **2.00 or newer** for [Korg API 1.1-0](https://github.com/korginc/logue-sdk/blob/e78b16c6068b1c30fc072f2aebb8da5eef6c005c/platform/minilogue-xd/README.md). Connect it by USB and open [minilogue xd Sound Librarian](https://www.korg.com/us/products/synthesizers/minilogue_xd/librarian_contents.php).
2. Receive the current contents from the synth and save a backup. Review the **User Oscillators** list. Keep existing entries you want to use.
3. Drag each intact `.mnlgxdunit` file into an empty slot. Use the [slot guide](units/README.md) to match the order. Tide Pool's filename is `Symbiosis.mnlgxdunit`.
4. Check the whole list before clicking **SEND ALL**. Wait for the transfer to finish with the synth powered on and connected.

## Play and save

Turn the VCO 1 and VCO 2 mixer levels down to hear the new voice alone. In **MULTI ENGINE**, set the switch to **USR**, turn **TYPE** to the voice name, then gradually raise the **MULTI** mixer level. Play a note and turn **SHAPE**. Hold **SHIFT** and turn **SHAPE** for the second control. Open **PROGRAM EDIT → MULTI ENGINE** for six more controls. Save the program to an available program slot to recall the settings. See the [Korg owner's manual](https://cdn.korg.com/us/support/download/files/f75090725e8541eddad788a94e8c3cba.pdf#page=20).

To start with the original Tide Pool sound, use **SHAPE 40%**, **SHIFT + SHAPE 50%** and **Detune 23%**. Leave the other five controls at zero. Turn up Ring for a metallic beat or Sub for a triangle an octave below. The [voice guide](units/README.md) lists all six starting values for each oscillator. A saved xd program can supply different values.

## Transfer one oscillator from Terminal on macOS

The controller build includes [xd-transfer](transfer.c). It uses your local [Korg logue-cli](https://github.com/korginc/logue-sdk/tree/main/tools/logue-cli) and selects the **first free slot**. Use the original filenames so the helper can check the resulting names. Close Sound Librarian, stop playback and connect one xd. Use only one transfer tool at a time.

Run these commands from the Symbiosis repository root. The first command that runs the helper **only reads the oscillator list**.

```sh
transfer="$PWD/zig-out/controllers/Symbiosis.app/Contents/MacOS/xd-transfer"
logue="$PWD/zig-out/tools/logue-cli-osx-0.07-2b/logue-cli"
xd="$PWD/hardware/minilogue-xd"
"$transfer" "$logue" --probe
```

Both executable paths refer to this checkout. Change them if you keep the app or Korg tool elsewhere. The tool and unit arguments must be absolute paths. Korg's list starts at index `[0]`, which corresponds to **USER 1**.

**The next command writes to the synth.** Check the first free slot in the probe result. If it is USER 1 or USER 16, stop here to preserve the suggested layout. To install Tide Pool into the first available slot, run the following command in the same shell.

```sh
"$transfer" "$logue" --load "$xd/Symbiosis.mnlgxdunit"
```

For another voice, replace the last argument with its path, such as `"$xd/units/Glass Reed.mnlgxdunit"`. The helper checks the package and reads all 16 slots before the write. It declines duplicate names and full banks. It only forwards an oscillator load addressed to the first free slot it observed. On an xd using another global MIDI channel, it corrects the channel-1 address sent by logue-cli 0.07-2b to the detected address. The synth keeps its global MIDI settings.

Keep USB devices connected and stable during a transfer. Korg’s CLI resolves the MIDI port numbers in separate processes. After the transfer, the helper reads the list again to verify the new name and check that the other entries match. If verification fails, **probe again before retrying**. A timeout can occur after the xd has accepted the file. If the helper cannot identify the synth, check that **minilogue xd KBD/KNOB** and **minilogue xd SOUND** are available and that no other app is transferring data.

## Build and test offline

From the repository root, use Python 3 and the [repository Zig launcher](../../CL1/Tools/zig). Set `ZIG` to an absolute path to Zig 0.17.1 to use your own installation.

```sh
cd hardware/minilogue-xd
./build.sh
python3 build_bank.py
```

`build.sh` builds Tide Pool and compares its waveform with the live desktop [Protein](../../src/protein/library.zig). `build_bank.py` builds the other 13 files under [units](units/README.md) and generates [catalog.json](units/catalog.json) from the [voice catalog](catalog.zig). The bank tests exercise default and extreme controls, pitches, retriggers and buffer sizes. Both builds run offline without opening MIDI ports.

For an optional ARM check, install Python `unicorn` 2.1.4 in a virtual environment. From the same directory, test one file or the whole bank. Omitting the filename selects Tide Pool. The last command rebuilds the [offline listening guide](../../Docs/Widgets/Minilogue%20xd.html) from these packages.

```sh
python3 check_arm.py
python3 check_arm.py Symbiosis.mnlgxdunit units/*.mnlgxdunit
python3 preview.py
```

The emulator runs all seven callbacks from the packaged bytes and checks buffer boundaries for zero through 64 frames. It also checks Tide Pool's A4 tuning. Physical timing, USB transfer and the sound through the analog signal path require an xd.

## Format and credits

Each [Korg oscillator archive](https://github.com/korginc/logue-sdk/tree/e78b16c6068b1c30fc072f2aebb8da5eef6c005c/platform/minilogue-xd/dummy-osc) contains a folder matching the file stem, with `manifest.json` and `payload.bin`. The payload is a fixed-address Cortex-M4F Thumb image loaded at `0x20000000`. Its 64-byte UOSC table points to callbacks that deliver mono Q31 samples at 48 kHz. The [linker script](unit.ld) reserves 4 KiB of the 32 KiB SRAM for the stack and host.

These are hand adaptations of Symbiosis Proteins and native synth engines. The desktop Protein VM runs only in the host tests. The DSP, ABI declarations, linker layout and packaging code use the [Symbiosis MIT license](../../LICENSE). Korg's public SDK specifies the interface. The oscillator files contain no Korg firmware, factory samples or transfer utilities.
