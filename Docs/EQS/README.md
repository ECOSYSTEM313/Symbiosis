# Equalizer circuit studies

In Symbiosis, open **TONE → Desk EQ** on a channel. The [channel guide](../GUIDE.md#old-equalizers) describes the knobs. Each notebook below explores one circuit family behind the [native EQ models](../../src/fx/heirloom.zig).

| Circuit study | Related Desk EQ | First experiment |
|---|---|---|
| [Class A inductor channel](class-a-inductor.md) | Oak 73 | Compare raising input drive with raising the low shelf. Match the output level. |
| [Class AB inductor channel](class-ab-inductor.md) | Oak 81 | Vary the output pair’s idle current in the prototype and measure the third harmonic. |
| [Proportional Q](proportional-q.md) | Flint 55 | Sweep the gain in steps and measure the bandwidth at half the gain in dB. |
| [Variable-Q channel strip](variable-q-channel.md) | Brown E, Black E | Compare the high-pass slopes. In the prototype, move the EQ before and after compression. |
| [Coupled inductor bands](coupled-inductor.md) | Fern A | Move an idle band’s frequency selector while its neighbor is boosted. |
| [Parallel passive banks](parallel-passive.md) | Basalt MP | Boost two bells at the same frequency and compare the result with the sum of their isolated gains. |
| [Passive midrange](passive-midrange.md) | Clay M5 | Set a peak and the dip to 500 Hz and check the combined curve. |
| [Passive program EQ](passive-program.md) | Clay P1 | Try bass lift alone, cut alone and both together at the same frequency. |

The notebooks include separate **Zig 0.14.1** prototypes. Copy the chosen notebook into a scratch directory and run its extraction and test commands there. Each command extracts the processor and tests from the appendix, skipping any host example. Keep the generated filename if you use a host example that imports it.

Measurements, 4× oversampling and reported latency refer to those prototypes. For current application behavior see the [native circuit tests](../../src/fx/heirloom_tests.zig). The circuit values are design estimates. Calibration against physical units remains open.
