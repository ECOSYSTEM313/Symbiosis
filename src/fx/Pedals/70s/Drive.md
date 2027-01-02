# Four drive pedals

**Boost701 → Fuzz702** emphasizes picking dynamics. Start with **Violet Spark** feeding **Clara Glass**. Turn up GUITAR before adding FUZZ to hear how the pickup load changes the onset of clipping.

**Fuzz703 → Drive701** gives sustained notes a second, sharper edge. Try **Iris Bloom** feeding **Jasper Edge**. Reduce DRIVE on the second pedal until the attack returns. Turning FILTER clockwise softens the top end.

All four pedals have independent left and right circuits. They share the panel and the CV cable. A hot left channel cannot change the right channel's bias, capacitor charge or gain. For a single-channel chain, use the rack's mono routing.

## Boost701

| Preset | Starting sound |
| --- | --- |
| [Violet Spark](Presets/Violet%20Spark.symbiosis-preset) | Treble emphasis and a lightly loaded input |
| [Hazel Chime](Presets/Hazel%20Chime.symbiosis-preset) | Wider bandwidth and warmer transistor bias |

CORE selects the coupling capacitor. Treble uses 5 nF, Mid uses 10 nF and Full uses 22 nF. PICKUP K represents source resistance in kΩ. HFE is transistor current gain. TEMP C controls junction temperature, with a leakage estimate that doubles per 10 °C. BOOST controls the collector output taper.

A 470 kΩ and 68 kΩ divider feeds the base from a 9 V supply. The emitter and collector resistors are 3.9 kΩ and 10 kΩ. The quiescent current determines both signal headroom and pickup loading. For current gain β and quiescent collector current I, the input resistance is approximated by the divider in parallel with β × 25.852 mV / I. That resistance in series with the pickup sets the input corner. The collector has different limits for cutoff and saturation. The output restores polarity for dry blending and passes through 9.5 kHz roll-off and 10 nF coupling into 1 MΩ.

## Fuzz702

| Preset | Starting sound |
| --- | --- |
| [Ruby Gate](Presets/Ruby%20Gate.symbiosis-preset) | A hungry, high-gain pair on a 5.5 V supply |
| [Clara Glass](Presets/Clara%20Glass.symbiosis-preset) | Bright pair with the guitar volume rolled back |

| CORE | First / second transistor gain | Top roll-off |
| --- | --- | --- |
| Soft | 80 / 115 | 6.5 kHz |
| Hot | 92 / 153 | 5.1 kHz |
| Bright | 65 / 105 | 9.5 kHz |

GUITAR models an 8 kΩ pickup and 250 kΩ volume control before a 2.2 µF coupling capacitor. The source resistance rises in the middle of the control's travel, which increases the influence of the 100 kΩ feedback path. FUZZ controls the taper and the effective emitter bypass around a 1 kΩ, 20 µF network. Three Newton updates solve for the first collector with the bypass history held fixed. Charge advances once after the solve.

TEMP C shifts the idle collector bias. BATTERY V sets nominal supply voltage. Each side has a current-dependent drop with 18 ms attack and 150 ms recovery. Below 6.8 V an additional smooth dead zone models the onset of starvation. A 470 Ω tap on the 8.2 kΩ output network feeds the final coupling capacitor.

## Fuzz703

| Preset | Starting sound |
| --- | --- |
| [Iris Bloom](Presets/Iris%20Bloom.symbiosis-preset) | A pronounced mid dip with a slower feedback capacitor |
| [Indigo Wall](Presets/Indigo%20Wall.symbiosis-preset) | IC rails, strong sustain and a partially bypassed tone stack |

| CORE | Input resistor | Feedback capacitor at MILLER 50 | Interstage high-pass | Low / high tone corners |
| --- | --- | --- | --- | --- |
| Warm | 10 kΩ | 500 pF | 55 Hz | 480 / 1350 Hz |
| Hollow | 10 kΩ | 470 pF | 75 Hz | 410 / 1750 Hz |
| IC | 4.7 kΩ | 330 pF | 95 Hz | 440 / 1580 Hz |
| Deep | 10 kΩ | 560 pF | 38 Hz | 440 / 1480 Hz |

SUSTAIN feeds two cascaded diode feedback stages. MILLER scales both capacitors from half to twice the selected values. TONE crossfades a low-pass branch and a high-pass branch. FLAT progressively routes around that network while leaving the clipping stages active. IC adds hard supply limits before the feedback stages and at recovery.

Each feedback stage solves one simultaneous current balance at the node shared by the 470 kΩ resistor, two opposed diodes and capacitor. For oversampled rate Fs, set Gc = 2 C Fs. With the previous voltage and current denoted by v₀ and i₀, the solver finds v from

```text
Ihistory = Gc v₀ + i₀
0 = vin/Rin + (1/Rfb + Gc) v - Ihistory
    + Is [exp(v / nVt) - exp(-v / nVt)]
iC = Gc v - Ihistory
```

The diode model uses Is = 2.52 nA, n = 1.752 and Vt = 25.852 mV. Voltage and capacitor current persist separately so that changes to MILLER or CORE can use the new conductance without clearing the old state. The tests check current balance during input reversals and component changes.

## Drive701

| Preset | Starting sound |
| --- | --- |
| [Jasper Edge](Presets/Jasper%20Edge.symbiosis-preset) | Silicon clipping and a bright filter setting |
| [Pearl Clip](Presets/Pearl%20Clip.symbiosis-preset) | Higher LED threshold and more low-end gain |

DRIVE shapes two parallel gain legs. A 560 Ω and 4.7 µF leg emphasizes frequencies above about 60 Hz. A 47 Ω and 2.2 µF leg adds upper-mid gain above about 1.54 kHz. BASS adjusts the first leg. The amplifier's target approaches ±4 V and SLEW limits the actual change in volts per microsecond before the diode pair.

CORE selects symmetric silicon, a higher-threshold LED pair or unequal positive and negative knees. A 1 kΩ series resistor feeds the shunt node. The same nonlinear solver used by Fuzz703 applies here with no capacitor in the diode branch. FILTER increases series resistance from 1.5 kΩ to 101.5 kΩ against 3.3 nF. Its top corner is limited to 44% of the host rate.

## Shared implementation and limits

LEVEL DB sets wet output level. CV AMT applies signed modulation to BOOST, FUZZ, SUSTAIN or DRIVE. MIX blends with the matched dry tap. [Fourfold filtering](four.zig) gives each pedal a fixed latency of 23 host frames. Per-sample state has fixed capacity.

The [diode solver](drive701.zig) uses the previous node voltage and a monotone upper bound for abrupt reversals. It limits exponents to ±35 and voltage corrections to 0.20 V. It stops at a small correction or after eight Newton updates. This is a bounded numerical solution to the stated circuit equations. The pickup, gain, thermal, starvation and rail parameters are behavioral approximations. No hardware measurements were used to fit them.

Run the inline checks from the repository root with `CL1/Tools/zig build test-fx -- 70s.`.
