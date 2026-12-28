# Windows and Linux

Symbiosis is a Mac app. On Windows and Linux there is no window yet, but the whole rack runs there, and since 28 December 2026 it can be heard: `symbiosis-player` plays a song through the sound system of the computer.

## Try it

Zig builds it for every system on any of them. On a Mac:

```sh
zig build player -Doptimize=ReleaseFast -Dtarget=x86_64-windows    # zig-out/bin/symbiosis-player.exe
zig build player -Doptimize=ReleaseFast -Dtarget=x86_64-linux-gnu  # zig-out/bin/symbiosis-player
```

For ARM processors, write `aarch64` in place of `x86_64`. Without `-Dtarget`, it is built for the computer that you are at. Nothing has to be installed for it, neither ASIO nor the ALSA headers.

```sh
symbiosis-player devices                         # what can play
symbiosis-player                                 # the song that greets you
symbiosis-player "My Song.symbiosis"             # one of yours
symbiosis-player --frames 128 --seconds 30       # smaller steps, and an end
symbiosis-player --system alsa --device hw:CARD=Generic,DEV=0
symbiosis-player --help
```

At the end it says how often it was asked for sound, how often the sound dropped out, and how much of its time the longest call used. For the smallest steady `--frames` of a computer, go down until dropouts appear, then back up one step.

## The drivers

They are written in Zig, in [src/drivers](../src/drivers), without a C file or a foreign library. The functions of the system are looked up while the program runs, so one program starts with or without JACK.

| System | Driver | How it plays |
| --- | --- | --- |
| Windows 10 and later | WASAPI, shared | At the rate that Windows mixes at. Where the driver allows it, in steps of less than ten milliseconds |
| Windows | WASAPI, `--alone` | Only for Symbiosis, at the rate and in the format of the device |
| Linux | ALSA | A card directly, or what the system has chosen, which is mostly PipeWire or PulseAudio |
| Linux | JACK | Into a JACK server or PipeWire, at its rate and size. It comes first if one is running |

All of them take 32-bit floats, and whole numbers with 32, 24 or 16 bits. The thread for the sound asks to go ahead of everything else, and the player says so if the system refuses. On Linux, your user then needs the right to real-time priority. Many systems give it to the group `audio`.

ASIO is missing. Its kit can be used under the GPL since October 2025, so nothing stands in its way.

## What was tried

| | Where | What came out |
| --- | --- | --- |
| ALSA | Linux 7.3 in a virtual machine, with a loopback card and a virtual sound card | What the loopback card recorded is the song as the Mac renders it. A saved song with a recording matches in every bit. The song that greets you matches to within 0.0000005 for floats and about one step for 16 bits, and with the two kinds of 24 bits and 32 bits as well. Busy, missing and removed devices and a missing library were tried |
| JACK | JACK 2 in the same machine | It plays, at 256 frames and others, and notices when the server ends. What it played was not compared |
| WASAPI, shared | Wine 11.21 in the same machine | It plays without a gap, also a saved song with a recording, and also while six other programs keep the processors busy. The greeting song matches the Mac as closely as with ALSA |
| WASAPI, `--alone` | Only with a device made up for the tests | Wine cannot do this |

**No real Windows computer and no real sound card on Linux have been tried yet.** The virtual sound card had no dropouts from 120 frames on. The loopback card had some at up to 256. The song takes 10 percent of a core there, as it does on the Mac. While the Mac had little else to do, the calls took up to four times as long, probably because macOS then gives the machine its slow cores.

`zig build test-drivers` runs all three drivers on any system against a card, a server and a Windows that are made up. These lose devices, run dry, refuse formats and ask for other sizes. All function tables were also compared with the original headers of Windows, ALSA and JACK.

## What does not work there

- There is no window. A song has to be made on a Mac.
- Nothing comes in: no audio input, no MIDI and no controllers.
- Plug-ins of a song are left out. The player names them.
- Recordings and samples have to be WAV files. AIFF, FLAC, MP3 and M4A are read by macOS there and by nothing here. The player names what it does not find.
- Plug-ins cannot run in a process of their own on Windows.
- Watershed needs Core ML, and Ableton Link is only built for the Mac.

## Known differences

The engine works in blocks of 64 frames, counted from the beginning of each call. If a device asks for a number that is no multiple of 64, such as the 480 that are usual on Windows, the last block of a call is shorter, and some sounds then come out a little different, by about 0.0002 on average. Notes stay exactly in time. The same happens on a Mac with such a size.

## What comes next

1. **Audio input**, with the same three drivers. The rack already resamples an input to the clock of the output.
2. **MIDI**, through the ALSA sequencer on Linux and WinMM on Windows.
3. **ASIO**, for interfaces with small buffers and many channels on Windows.
4. **FLAC and AIFF**, with readers of our own.
5. **The window.** The interface already paints itself, so a system only has to show a picture and hand over the mouse and the keys. The shader has to be written again for Vulkan or Direct3D, or the processor paints.
6. **Plug-ins**: CLAP and VST3 on both, and our own devices as plug-ins there.
