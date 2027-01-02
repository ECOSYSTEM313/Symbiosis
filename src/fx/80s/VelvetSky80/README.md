# Velvet Sky 80

Open **Audio effects → 80s FX → Velvet Sky 80** and play a sustained mono chord through **Detroit Silk**. Raise **MIX** and listen in stereo, then sum the output to mono. With **CENTER** on **Lock**, the added movement disappears in mono and the original chord remains. Switch to **Blend** to hear a little of the ensemble in the mono signal.

## Six starting sounds

| Preset | Try this |
|---|---|
| Detroit Silk | Play a soft electric piano. Raise **DRIVE DB** for more saturation in the charge lines. |
| Electric Velvet | Use a clean guitar or keys. Lower **DEPTH** to take some bend out of the attack. |
| Motor City Strings | Sustain a high chord. Turn down **WANDER** to separate the rapid shimmer from the slower sweep. |
| Static Cathedral | Try a short snare or pluck. **Still** holds the delay positions steady. **DIFFUSE** changes how the reflections spread. |
| Sub Safe | Insert on bass. Start at **BASS HZ** 260 and lower it until the upper harmonics spread without disturbing the fundamental. |
| Dream Machine | Try a long pad. Solo **PITCH** by turning **ANALOG** and **DIGITAL** down to zero, then bring them back gradually. |

## Place the center

- **Lock** adds the same signal with opposite signs to the original left and right channels. Their sum stays unchanged at every **MIX** setting. Existing stereo information stays in the signal.
- **Blend** replaces 23% of each channel with the wet mono sum before adding the new side signal. **MIX** scales that share along with the widening.
- **Wet** uses the processed center. For a parallel return select Wet and **MIX** 100 to avoid doubling the direct input.

**WIDTH** controls the new side level. **BASS HZ** sets its high-pass corner. The processor then reduces the low mids below 500 Hz and uses **AIR** to shape the region above 4 kHz. **PROTECT** watches center and side energy and pulls back extra width when the center is weak. It leaves any pre-existing phase cancellation in the original recording alone. Use Lock for an unchanged fold-down.

## Shape the voices

**ANALOG**, **DIGITAL** and **PITCH** are relative weights. Setting all three to zero silences the source of new reflections. Eight independently clocked charge lines give **ANALOG** its rounded top end. Eight interpolated taps give **DIGITAL** a second set of sweeps. **PITCH** uses four overlapping pairs of read heads. At **CENTS** 6 in Hybrid, the inner voices shift by ±6 cents and the outer pair by ±11 cents.

**DELAY MS** moves the analog and digital groups together. **RATE HZ** sets their reference speed. **DEPTH** changes the sweep distance. The **Depth** CV adds to that setting, with **CV AMT** +100 allowing a full-range change. Pitch shifts have their own **CENTS** control. **WANDER** adds slow irregular motion. **CROSS** sends a damped, limited portion of the wet mix back to the opposite input, up to a quarter. **DIFFUSE** blends in eight short all-pass stages per channel.

| MODE | Character |
|---|---|
| Silk, Wide, Rush, Bloom | Gentle complementary movement, a wider offset, faster sweeps or deeper bends |
| Twin, Trio, Strings, Drift | Offset triangle sweeps, three interleaved phases, a quick shimmer or irregular dark movement |
| Halo, Air, Chamber, Still | Stronger detuning, lifted treble, dense reflections or fixed positions with pitch motion stopped |
| Orbit, Focus, Swell, Hybrid | Alternating emphasis, restrained attacks, width rising behind transients or a balance of all three engines |

The [processor](velvet_sky.zig) allocates delay storage at startup and accepts 8–384 kHz. The direct path has no added latency. The [charge-line model](../../bucket.zig) and digital paths are design choices for this instrument. The tests check mono summing, separate input paths, depth modulation, bass protection and control extremes.

[Presets](Presets/) · [80s FX](../README.md) · [Rack panels](../../../../Docs/EffectPanels.md#80s-fx)

[Listening study · Stereo width and the mono sum](Research/center-and-width/README.md)
