# FM-1 community engines

Symbiosis builds six native instruments from [Felucca-Engines at 9a304aa](https://github.com/hugelton/Felucca-Engines/tree/9a304aac5b2c29b14f38b8c7777f2dea5531bb92). This is an independent adaptation of the DSP used by [Felucca for the M‑VAVE FM‑1](https://github.com/hugelton/Felucca). Each instrument exposes both four-knob edit pages as eight controls. The controls follow the upstream E0 through E7 order. Their values range from 0 to 127, with discrete choices and signed intervals scaled to the available positions.

| Instrument | Controls 1–4 | Controls 5–8 |
| --- | --- | --- |
| Analog | Wave, detune, mix, noise | Cutoff, resonance, drive, key tracking |
| Lofi | Chip, wave, duty, crush | Sweep, vibrato, arpeggio, tone |
| Noise | Mode, color, frequency, resonance | Key tracking, density, drift, crush |
| Phase | Wave, second wave, distortion, envelope | Detune, line, sub, fold |
| Trio | Wave, two intervals, detune | Mode, cutoff, resonance, width |
| Wheel | Registration, sub, body, top | Percussion, click, drive, rotor |

A change of oscillator or noise mode can alter how some controls behave. The labels stay fixed to keep automation and MIDI assignments stable. The host provides up to eight voices, same-pitch retriggering, velocity and a fixed amplitude envelope. Lowering the voice limit immediately clears the retired slots and their queued audio. It omits Felucca's sequencer, effects, presets and user interface. No firmware image or patch bank is read.

## Rebuild the adaptation

The checked-in [generated files](../../src/fm1/felucca) are sufficient for an offline build. To verify their origin, run the following from the Symbiosis root with Git and Python 3.

```sh
upstream=$(mktemp -d)
git clone https://github.com/hugelton/Felucca-Engines.git "$upstream"
git -C "$upstream" checkout --detach 9a304aac5b2c29b14f38b8c7777f2dea5531bb92
python3 tools/fm1-community/import.py "$upstream" src/fm1/felucca --check
```

Edit [guest.c](guest.c) to change the voice host, or [import.py](import.py) for the translation. Run the same Python command without `--check` to replace `sym_guest.c`, `engines.zig` and `LICENSE`. The importer checks the bytes of each required file against its pinned digest before running the verified table generator with isolated Python. It reads the edit descriptors for limits and defaults and removes the preset arrays. When updating the source pin, review changes to the table generator, engine data, license and state ownership before updating the digest list. The loader supports this source family only.

The importer moves Wheel's rotor and per-key memory into each instance and allocates Phase's crossfade workspace on the stack. It splits a Q15 multiply into two 32-bit products to prevent signed overflow during abrupt Noise mode changes and avoid the PI32v2 issue with wide multiplies beside memory loads.

A full instance uses 1,688 bytes of its 8 KiB buffer on the tested builds. The engines work in blocks of 32 frames at 44.1 kHz. A parameter change or trigger can take about 0.73 ms to reach the next block. Desktop builds use linear interpolation at other output rates. Defining `SYM_FM1_BOARD` fixes the rate at 44.1 kHz and excludes the resampler.

## Check the audio code

```sh
out=$(mktemp -d)
zig cc -std=c99 -O2 -Wall -Wextra -Werror -I src/fm1 \
  tools/fm1-community/test.c src/fm1/sym_fm1.c -lm -o "$out/check"
"$out/check"
```

Repeat with `-DSYM_FM1_BOARD` to check the fixed-rate path on the host. The test covers pitch, bounded rendering, arbitrary buffer splits, independent instances, live voice limits, note release, and 49,152 modulation and note events across the imported engines. It also exercises Pulsar 8 with all 128 keys held, each combination of minimum and maximum knob values, and rates from 8 to 384 kHz. Check a physical unit separately for timing headroom and audio quality.

Keep the upstream [MIT notice](../../src/fm1/felucca/LICENSE) alongside distributed builds. The original engines are © 2026 Leo Kuroshita (@kurogedelic), Hügelton Instruments. The Symbiosis host and tools use the [project license](../../LICENSE).
