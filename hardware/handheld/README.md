# Symbiosis for ARM64 Linux handhelds

The performance player opens one Symbiosis project. The four pages share the desktop project's controls, channel IDs and clip data. The included FM-1 Studio project has seven native instruments and empty clips. The hardware synth is optional.

![Controls page drawn by the player with sample values](screenshot.png)

## Install locally

1. Start with a handheld running 64-bit ARM Linux with glibc 2.31 or newer, SDL2, ALSA and a configured controller. Back up any existing `symbiosis/settings.ini` before updating.
2. Extract `Symbiosis-PortMaster-ARM64.zip` into the device's Ports folder. Keep `Symbiosis.sh` beside the `symbiosis` folder. Refresh the frontend and launch Symbiosis. If your frontend requires it, make the launcher executable.
3. Press **L** once to reach Steps. Use **A** to turn on a step, then press **R** to return to Perform. Press **Y** to launch the clip and use **Start** if transport is stopped. Hold **Select** and press **Start** to save a separate take and exit.

This is a local install archive. It has no PortMaster catalog entry or device certification. An RG40XX H is the first 640×480 test target. Wide screens use an 800×450 logical surface. [SDL2 logical scaling](https://wiki.libsdl.org/SDL2/SDL_RenderSetLogicalSize) preserves the aspect ratio and maps pointer positions. The launcher follows the [PortMaster packaging guide](https://portmaster.games/contribute/porting/packaging/) and uses its SDL controller mapping when available. On generic Linux, launch the script directly from a graphical session. A device with x86-64 Linux needs a separate native build.

## Playing

Use **L/R** to cycle pages, **Left/Right** to move the white outline and **Start** for transport. Holding a direction repeats after a short delay. Face buttons use SDL's logical positions, which can differ from printed labels.

| Page | Up / Down | A | B | X / Y |
| --- | --- | --- | --- | --- |
| Perform | Previous / next track | Launch scene | Stop | Mute / launch selected clip |
| Controls | Increase / decrease value | Toggle switch | Stop | Select control bank |
| Mixer | Raise / lower level | Select track | Mute | Select mixer bank |
| Steps | Change pitch or pad | Toggle step | Toggle sequencer | Change 16-step page |

Hold **Select** for **L/R** track selection, **Left/Right** channel level, **Up/Down** master level, **B** panic and **Start** exit. The screen also accepts a pointer or SDL's primary touch. On a keyboard use arrows, **Z/X/A/S** for the four face buttons in A/B/X/Y order, **Q/W** for shoulders, **Tab** for Select, **Enter** for Start and **Esc** to exit.

## Projects and audio

Edit `symbiosis/settings.ini` one entry per line with no quotes. Put your project and collected sounds in `symbiosis/projects/`. Set `SONG=projects/Your Project.symbiosis` or `SONG=takes/Take-….symbiosis`. Missing samples and unsupported plug-ins can leave tracks silent. Start with small native projects. The player has no desktop rack editor or project browser.

With `SAVE=1`, a normal exit writes a new project into `symbiosis/takes/`. The original stays intact. Takes contain project data and sample references. Keep the original sound files in place. An abrupt power cut or forced termination can lose unsaved edits. Use `SAVE=0` for a read-only show and `PAUSED=0` to start immediately.

The defaults request ALSA `default` at 48000 Hz with a period of 512 frames. The requested period is 10.7 ms. Total hardware latency also depends on the device and buffering. Increase `FRAMES` to 1024 if the device drops out or try 256 with a lighter project. Use `symbiosis-player.aarch64 devices` from a shell to look up an alternate `ALSA_DEVICE`. Check `symbiosis/log.txt` after each run for the negotiated settings, missing files or startup failures. The player looks for `libSDL2-2.0.so.0` and `libasound.so.2` on the device.

## Rebuild and verify

Run these from the source root with Zig 0.17.1, Python 3.9+ and Bash. An installed archive contains its matching source in `symbiosis/source.zip`.

```sh
zig build test-drivers
bash hardware/handheld/test-launch.sh
SDL_VIDEODRIVER=dummy zig test -lc --dep handheld -Mroot=hardware/handheld/smoke.zig -Mhandheld=src/drivers/handheld.zig
python3 hardware/handheld/package.py
```

The SDL test requires the host's SDL2 library on its dynamic loader path. Packaging builds a ReleaseSafe player into `zig-out/handheld`, then writes `zig-out/Symbiosis-PortMaster-ARM64.zip`. For a native Linux build, use `zig build player -Doptimize=ReleaseSafe` and run `zig-out/bin/symbiosis-player --handheld --paused "Docs/FM-1 Studio.symbiosis"`.

Before a performance, test controller removal while holding a direction, a clean save and reopen, and a full song at the device's normal clock settings. The cross build and simulated display tests do not measure on-device audio reliability.
