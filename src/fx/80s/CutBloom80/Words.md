# Gain ranging and reflection arithmetic

[Cut Bloom 80](README.md) · [Word model](words.zig) · [Signal path](cut_bloom.zig)

Use a steady drum hit and keep DRIVE and MIX fixed. **Float** is the reference. **Range 12** changes acquisition. **Fixed 28** also changes delay writes and each multiplication and addition in the reflection sum. The final tone and width stages remain floating point. This isolates the source of each change.

## Acquisition

Each stereo channel owns a held voltage and an amplifier state. For a step toward target $x$ with time constant $\tau$ and available time $T$, the next value is $x+(v-x)e^{-T/\tau}$. The model uses six time constants on the hold capacitor and five on the gain stage. These ratios, the switching threshold and the trims are hypotheses for experiments.

After acquisition, double the held voltage while its magnitude is below 0.49, up to three times. The selected gain is $2^e$. Apply that range’s trim and settle the amplifier once. The signed mantissa is the rounded amplifier output times 2048, saturated to the 12-bit limits. The linear 16-bit code is $m\,2^{4-e}$. Decode by dividing by 32768.

| Gain | Nominal input step |
| --- | --- |
| 1 | 1/2048 |
| 2 | 1/4096 |
| 4 | 1/8192 |
| 8 | 1/16384 |

## Fixed reflection path

The delay write and the two inputs of each multiplier use signed Q1.15. Products have 30 fractional bits. Round symmetrically by three bits and saturate **each** addition to the signed 28-bit range $[-2^{27},2^{27}-1]$. This makes the order of arrivals consequential near overload. Integer additions use a wider intermediate. Storage remains preallocated in the normal delay line.

The unit tests cover all gain ranges in both polarities, channel memory, clipping, malformed inputs and recovery from accumulation at both rails. The kernel tests cover the three word modes through 384 kHz, stereo asymmetry, overlapping hits and tempo subdivisions. A physical comparison would require synchronized input/output captures, known levels and a separate error budget for analog bandwidth, gain transitions and arithmetic.
