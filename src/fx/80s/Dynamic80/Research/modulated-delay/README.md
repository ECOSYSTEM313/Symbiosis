# Modulated delay

[Research index](../../../Research.md) · [Horizon T14](../../horizon80.zig)

How far can the read head move before a delay starts to sound like a pitch effect?

## Setup

Select `MODE` Emphasis with `SYNC` Off, `TIME MS` 80, `FEEDBACK` 0, `DUCK` 0 and `MOD HZ` 0.50. Compare `MOD DEPTH` 0, 25 and 75.

## Measure

Use a sustained 1 kHz sine and discard the first second. Estimate instantaneous frequency from successive positive-going zero crossings. Compare left and right pitch excursions, then use a pulse to check the average delay. Document clicks separately from intended pitch motion.
