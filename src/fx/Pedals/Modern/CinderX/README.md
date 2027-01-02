# Cinder X

A stereo drive workstation with separate input, clipping and tone stages. Choose a preamp, one of six drive circuits and a tone network. The 54 combinations share the same controls for CV, automation and output level.

## Four starting sounds

| Preset | Signal path | Try this |
| --- | --- | --- |
| [Copper Crown](Presets/Copper%20Crown.symbiosis-preset) | Treble → Dual Tube → Tilt | Set PUSH near 50, play a sustained chord, then raise SAG to hear the supply dip and recover. |
| [Soft Collapse](Presets/Soft%20Collapse.symbiosis-preset) | Direct → Germanium → Tilt | Roll GUITAR from 100 back toward 35 to clean up the attack. Raise RAIL to regain headroom. |
| [Violet Arc](Presets/Violet%20Arc.symbiosis-preset) | Mid FET → LED → Reverse | Increase TONE to take the edge off a bright lead. Lower MIX to keep the clean transient. |
| [Glass Kiln](Presets/Glass%20Kiln.symbiosis-preset) | Direct → Feedback → Scoop | For bass, blend in the dry signal and add BODY. Sweep TONE through the center for a pronounced mid dip. |

## Input

GUITAR models an 8 kΩ pickup and a 250 kΩ passive volume pot. At fractional volume g the added source resistance is 250 kΩ × g × (1 − g). The load varies with PRE and is lowest for Direct feeding Germanium. PUSH sets the preamp input trim from −12 to +12 dB with unity at 50.

| PRE | Behavior |
| --- | --- |
| Direct | Passes the loaded signal into the drive stage. |
| Treble | A 5 nF coupling capacitor into 51 kΩ rolls off bass around 624 Hz before asymmetric saturation. |
| Mid FET | Combines a broadband path and a 720 Hz high-pass into a soft knee. |

## Drive circuits

DRIVE sets gain inside the selected circuit. The Drive CV jack adds modulation at the depth and polarity set by CV AMT. BIAS adjusts the asymmetry of the transistor, diode or plate transfer.

| CORE | Mechanism |
| --- | --- |
| Germanium | Two-stage feedback fuzz with a 12 ms emitter response, temperature-dependent leakage and 6.2 kHz roll-off. |
| Feedback | Silicon diodes in parallel with 10 kΩ and 3.8 nF. A trapezoidal capacitor model and the diode equation share one implicit current solve. |
| Shunt | A rail-limited amplifier with a 0.30 V/µs slew ceiling feeds a 1 kΩ resistor and opposed silicon diodes. |
| LED | The shunt circuit with a higher conduction threshold and reduced output gain. |
| Dual Tube | Two inverting triodes with 120 Hz interstage coupling. Positive grid peaks above 0.35 V shift the bias, with 4 ms charge and 65 ms recovery. |
| Hybrid | A temperature-sensitive transistor stage drives one triode. Both stages invert so that the wet path preserves overall polarity. |

RAIL sets available supply from 45% to 115% of nominal. SAG sets how strongly sustained playing reduces it. Each channel follows its own output demand, with 18 ms response for Germanium, 35 ms for the other circuits and 140 ms recovery. TEMP C changes leakage in the germanium paths, diode thermal voltage in the silicon and LED paths, and gain in the triode stages.

## Tone and output

| EQ | TONE behavior |
| --- | --- |
| Reverse | Clockwise adds resistance to a 3.3 nF low-pass. Higher values are darker. |
| Scoop | Crossfades a 450 Hz low-pass with a 1.55 kHz high-pass. The center cuts mids. |
| Tilt | Pivots around 1 kHz. The midpoint is neutral and clockwise emphasizes treble. |

BODY adjusts lows around 180 Hz from −9 to +9 dB. LEVEL DB drives the final soft limiter. A wet-path 18 Hz DC blocker removes offset before the aligned dry blend. MIX at zero preserves the delayed input exactly.

## Implementation and checks

[Cinder X](cinder_x.zig) uses the rack's [fourfold half-band FIR path](../../70s/four.zig) and [bounded diode solver](../../70s/drive701.zig). All nonlinear stages, including the output limiter, run at four times the host sample rate. The rack receives a fixed latency of 23 host frames, about 0.48 ms at 48 kHz. The signal history is independent for each side and all storage has fixed capacity.

CORE transitions crossfade two circuit states over 3 ms. A further change during the fade waits for its completion, with the most recent request taking priority. All three tone filters remain active, so switching EQ preserves their charge. The component values and supply responses are behavioral choices without measured hardware calibration.

Run `CL1/Tools/zig build test-fx -- "Cinder X"` from the repository root. The inline tests exercise all routes, dry alignment, channel isolation, tube recovery and rapid switching at 8, 48 and 384 kHz.
