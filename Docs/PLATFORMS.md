# Windows and Linux

For the Windows touchscreen app, iPad, iPhone and Android, see [Tablets and phones](TABLETS.md). Windows has two separate executables. **SymbiosisTablet** plays a local instrument and controls a computer. **symbiosis-player** plays saved projects from the command line.

The full editor runs on macOS. The Windows and Linux players open a Symbiosis project and run the rack. Linux also supports live audio input, WAV recording, MIDI in and out, footswitches, encoders and an optional performance screen.

## Try it

Zig builds it for every system on any of them. On a Mac:

```sh
zig build player -Doptimize=ReleaseFast -Dtarget=x86_64-windows    # zig-out/bin/symbiosis-player.exe
zig build player -Doptimize=ReleaseFast -Dtarget=x86_64-linux-gnu  # zig-out/bin/symbiosis-player
```

For ARM processors, write `aarch64` in place of `x86_64`. Without `-Dtarget`, it is built for the computer that you are at. Cross-compiling requires no ALSA development headers. The Linux target needs glibc and the runtime library for the chosen sound driver. ALSA MIDI uses libasound even with JACK audio.

```sh
symbiosis-player devices                         # what can play
symbiosis-player                                 # the song that greets you
symbiosis-player "My Song.symbiosis"             # one of yours
symbiosis-player --frames 128 --seconds 30       # smaller steps, and an end
symbiosis-player --system alsa --device hw:CARD=Generic,DEV=0
symbiosis-player --help
```

At the end it says how often it was asked for sound, how often the sound dropped out, and how much of its time the longest call used. For the smallest steady `--frames` of a computer, go down until dropouts appear, then back up one step.

## Linux performance setup

The player starts with audio output alone. These commands list devices without loading a song.

```sh
symbiosis-player devices
symbiosis-player inputs
symbiosis-player midi
```

### Try a staged project without installing a service

The [staging tool](../hardware/linux/stage.zig) prepares a filesystem overlay for an existing Linux installation. Build in a fresh directory. Replace `aarch64` with `x86_64` for a mini PC.

```sh
zig run hardware/linux/stage.zig -- aarch64 zig-out/live-aarch64 Docs/Cabinets.symbiosis
tar -czf zig-out/symbiosis-live-aarch64.tar.gz -C zig-out/live-aarch64 etc usr
```

On the matching Linux host, extract the archive into an empty working directory and run the player there. This leaves the system's boot configuration untouched.

```sh
tar -xzf /path/to/symbiosis-live-aarch64.tar.gz
./usr/bin/symbiosis-player ./usr/share/symbiosis/Performance.symbiosis \
  --frames 512 --paused --midi-in virtual
```

### Play from a keyboard

```sh
symbiosis-player Docs/Cabinets.symbiosis --paused --midi-in virtual --midi-out virtual
```

Connect a keyboard to **Symbiosis In** and an instrument to **Symbiosis Out** in an ALSA patch bay. The player prints both addresses. To make the connection at startup, replace either `virtual` with the corresponding address from `midi`, such as `24:0` or `"Stage Keys:0"`. Use the full unique client name and port number. Numeric IDs can change after unplugging. Avoid feeding the output back to the input.

There is one [ALSA sequencer](https://www.alsa-project.org/alsa-doc/alsa-lib/seq.html) port in each direction. The selected MIDI track plays live with the transport stopped. Saved track routing still applies, using the supplied input string as the device name. Notes, bend, pressure, sustain and ordinary CCs go through the rack. MIDI Start and Continue play, Stop stops. Out carries the rack's track notes and expression, or the dedicated Hardware Synth route if the project claims that exact destination. Each outgoing event goes at its own estimated audible time, so **WAIT** on a Hardware Synth track advances or delays its notes relative to the other tracks. Incoming events use the time of the control poll. Other programs may connect to both ports as well. When one of them stops playing into the input, its held notes are released and a source that you named stays connected. A program that listens to the output without reading it misses events. The player says so once, and the other listeners still get each event one time. External clock following, program selection, SysEx and MIDI 2.0 are outside this player.

### Record an input or use the rack as an effect

```sh
symbiosis-player --system alsa --device hw:CARD=Generic,DEV=0 \
  --input hw:CARD=Generic,DEV=0 --input-channels 2 --paused \
  --record-input take-01.wav --seconds 30
symbiosis-player "My Effects.symbiosis" --system jack --input manual --paused
```

- Replace the example card with one from your lists. Use one clock for ALSA input and output. The player requires equal sample rates and has no drift correction for separate clocks. JACK uses the server clock. With JACK, `--input default` attempts to connect physical sources. Use `--input manual` to patch the input ports yourself.
- `--input` feeds existing **Audio in** modules, including their saved monitoring paths. Choose 1–256 channels, with two by default. `--monitor` adds a temporary audio track for the first pair, or duplicates mono. Start at a low output level and avoid a feedback path. `--silent` mutes the device output while input and recording continue.
- `--record-input` writes raw channels before rack effects to a **new** 32-bit float WAV. Recording begins with audio, even when paused. Stop with Ctrl+C, SIGTERM or `--seconds`. The player leaves the project untouched. It never writes over a file. If the name is taken, the take gets the next free number, such as `take-01-2.wav`, and the player prints the name it uses. A full recording queue, a write error such as a full disk, or the RIFF size limit (about 4 GiB) ends the take and not the song. The file keeps what was written before, the player says what happened, and it ends with status 1 when it stops. Missing input frames are padded with silence and reported.
- USB audio loss ends the run. The service restarts the project, and a recording goes on in the next numbered file.

### Perform by touch or with a hardware panel

![Symbiosis performance panel showing two faders, the scene grid and the keyboard](../src/app/assets/linux-panel.png)

```sh
symbiosis-player Docs/Controls.symbiosis --paused \
  --touch /dev/input/event2 --framebuffer /dev/fb0 \
  --panel /dev/input/event3 --midi-in virtual --control-channel 16
```

Each device is optional. Use distinct event devices for the touchscreen and panel. Prefer stable paths under `/dev/input/by-id`. Add `--grab` on a dedicated box, so that the keys of the panel reach only the player. Without it, a keypad on a machine with a text console also types into the login prompt. Leave it out while you try the player with the only keyboard of a computer, because Ctrl+C would no longer reach the terminal. On a dedicated console, the [framebuffer](https://docs.kernel.org/fb/api.html) must offer unrotated truecolor packed pixels at 16, 24 or 32 bits on a little-endian host. Both dimensions must be at least 240 pixels. The player draws directly to the display. Use a screen free of other writers. The panel handles one finger at a time on single-touch and [protocol B](https://docs.kernel.org/input/multi-touch-protocol.html) devices. Drag a level, play C4–C5, or tap a lit scene to launch the row. **PANIC** stops transport and releases held performance notes.

The performance screen has four pages. **Play**, **Stop** and **Panic** stay at the top. Use [Controls.symbiosis](Controls.symbiosis) for an example with all 32 slots assigned.

| Page | What you can do |
| --- | --- |
| **Perform** | Select a track, play the keyboard, launch scenes and adjust track and master levels. |
| [**Controls**](../src/app/assets/linux-controls.png) | Play the [custom banks](Controls.md) saved on the desktop. Buttons toggle, knobs drag vertically and faders slide horizontally. |
| [**Mixer**](../src/app/assets/linux-mixer.png) | Page through groups of eight tracks. Tap a name to select, drag vertically to mix or tap Mute. |
| [**Steps**](../src/app/assets/linux-steps.png) | Edit 16 steps at a time on the selected MIDI clip. Change pitch or drum pad, change pages or toggle the clip sequencer independently. Choose a scene on Perform. |

Changes on the player last for the current run. Keep a dedicated controller channel separate from expressive MIDI input, especially CC74. Use `--control-channel 16` to reserve the following CCs on channel 16, or pick another channel from 1 to 16. The mapping is off by default. Track levels span 0–125, with a bright tick at 100 (unity). Master levels span 0–100. A button fires on a transition to 64 or above. Release it below 64 before pressing again. Hardware key repeats are ignored.

| Gesture | Linux input event or key | MIDI CC |
| --- | --- | --- |
| Play or pause | Space, Play/Pause, BTN_0 | 20 |
| Stop | Escape, Stop, BTN_1 | 21 |
| Previous or next track | Left or Right, BTN_2 or BTN_3 | 22 or 23 |
| Launch selected clip | Enter, BTN_4 | |
| Mute track | M, Mute, BTN_5 | 24 |
| Panic | P, BTN_6 | 25 |
| Track level | Up or Down, volume keys, REL_DIAL or REL_WHEEL | 26 |
| Master level | REL_HWHEEL | 27 |
| Launch scene | F1–F12 for the first twelve | 32–47 for all sixteen |
| Play slots 1–8 of the active bank | | 48–55 |
| Select bank 1–4 (A–D) | | 56–59 |
| Previous or next mixer bank | | 60 or 61 |
| Track faders 1–8 of the current mixer bank | | 70–77 |

A MIDI controller or physical panel works with no screen attached. Missing controls are retried every two seconds. A control that fails for another reason, such as a screen that is too small, is reported when the reason changes and not on every attempt. Disconnecting one input releases its held keys without cancelling the other input. The MIDI ports share one ALSA client and reconnect together. The control loop handles display and disk I/O, so slow devices can delay MIDI. Check the setup under the intended workload before a show.

For a bootable appliance, see [the staging guide](Realtime_Scheduling.md#a-uefi-mini-pc-image) and [player.conf](../hardware/linux/player.conf). Set `HARDWARE="--midi-in virtual --control-channel 16 --paused"` for a MIDI-only surface. The service starts with the audio group. Add narrowly scoped permissions for the chosen input and framebuffer devices. The general input group may also have access to other keyboards. The configuration file includes optional systemd settings for a dedicated device and a writable recording directory.

The service starts the player again ten seconds after a failure. The player ends with status 1 for what a new start may mend: a device that is missing, busy, lost, or standing in with the wrong format. It ends with status 2 for what stays wrong until somebody changes it, and the service then leaves it stopped: an unknown option, a song that cannot be read, a path that it may not open, a MIDI address that names nothing, or a missing folder for the recording. `journalctl -u symbiosis-player` shows the reason.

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

The ARM64 Linux VM exercised the player with ALSA loopback, a stereo calibration signal, the sequencer, a 1024×600 virtual framebuffer and virtual Linux input devices. Tests checked recorded sample bytes, WAV finalization on SIGTERM, MIDI traffic and gestures. `zig build test-app -- performance` exercises the panel, command queue, actual session and rack. The JACK2 dummy server also passed manual and automatic connection checks. A probe verified the live monitor and exact stereo pulse samples in a recorded WAV. These checks do not establish physical latency or deadline reliability.

To repeat the ALSA test on a little-endian Linux test machine with `snd-aloop` (card ID `Loopback`), the sequencer and `alsa-utils` available, run the following from the repository root.

```sh
hardware/linux/check-live.sh zig-out/bin/symbiosis-player
```

The [script](../hardware/linux/check-live.sh) uses virtual MIDI ports and loopback subdevices 0 and 1. It checks capture, channel order, file lengths and a received controller message. It removes its temporary recording on exit. Check timing counters separately. At 48 kHz, start with **512 frames** on a VM. With that setting the ARM guest completed three successive recordings without reported gaps. Heavy host load caused dropouts in other runs. The guest loopback timer struggled at 64 and 128 frames.

| | Where | What came out |
| --- | --- | --- |
| ALSA | Linux 7.3 in a virtual machine, with a loopback card and a virtual sound card | What the loopback card recorded is the song as the Mac renders it. A saved song with a recording matches in every bit. The song that greets you matches to within 0.0000005 for floats and about one step for 16 bits, and with the two kinds of 24 bits and 32 bits as well. Busy, missing and removed devices and a missing library were tried |
| JACK | JACK 2 in the same machine | It plays, at 256 frames and others, and notices when the server ends. What it played was not compared |
| WASAPI, shared | Wine 11.21 in the same machine | It plays without a gap, also a saved song with a recording, and also while six other programs keep the processors busy. The greeting song matches the Mac as closely as with ALSA |
| WASAPI, `--alone` | Only with a device made up for the tests | Wine cannot do this |

**No real Windows computer and no real sound card on Linux have been tried yet.** The virtual sound card had no dropouts from 120 frames on. The loopback card had some at up to 256. The song takes 10 percent of a core there, as it does on the Mac. While the Mac had little else to do, the calls took up to four times as long, probably because macOS then gives the machine its slow cores.

`zig build test-drivers` runs all three drivers on any system against a card, a server and a Windows that are made up. These lose devices, run dry, refuse formats and ask for other sizes. All function tables were also compared with the original headers of Windows, ALSA and JACK.

## What does not work there

- The desktop arrangement, rack and project editors still require macOS.
- The Windows player currently provides audio playback only.
- Plug-ins of a song are left out. The player names them.
- Recordings and samples have to be WAV, Wave64, AIFF, AU, CAF, FLAC, Apple Lossless (also in M4A) and MP3 files. Readers of our own open these, with every bit depth that the formats have, and with µ-law and A-law. MP3 is read with the decoder of [zig-mp3](MP3.md#in-the-players). AAC, Ogg Vorbis and Opus stay silent here. The player goes by what is in a file, not by its name, and says which format a silent file has.
- Plug-ins cannot run in a process of their own on Windows.
- Watershed needs Core ML, and SynQ is only built into the Mac app.

## Player load and channel count

The player accepts up to 256 project tracks and up to 256 output channels with `--channels`. Linux input shares the same ceiling. A device can offer fewer. The Linux and Windows control loops check rendering time against the actual buffer duration and sample system CPU use. Sustained 95% pressure prints a warning. Four low readings below 85% clear it. On smaller systems increase `--frames` or simplify the project if needed. The player keeps playback running and leaves hardware settings alone. The Metal meter belongs to the macOS editor.

## Known differences

The engine works in blocks of 64 frames, counted from the beginning of each call. If a device asks for a number that is no multiple of 64, such as the 480 that are usual on Windows, the last block of a call is shorter, and some sounds then come out a little different, by about 0.0002 on average. Notes stay exactly in time. The same happens on a Mac with such a size.

## What comes next

1. Measure physical Linux loopback latency and drift, then add rate tracking for independent clocks.
2. Add WASAPI capture and WinMM MIDI for Windows.
3. **ASIO**, for interfaces with small buffers and many channels on Windows.
4. **The window.** The interface already paints itself, so a system only has to show a picture and hand over the mouse and the keys. The shader has to be written again for Vulkan or Direct3D, or the processor paints.
5. **Plug-ins**: CLAP and VST3 on both, and our own devices as plug-ins there.
