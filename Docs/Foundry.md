# Foundry percussion

Load [Foundry 16](../src/drums/Kits/Foundry%2016.symbiosis-preset) on **Drum Station** and open **DRUMS → MODULES**. The six independent mono synths can also be loaded one at a time. Each uses an existing Symbiosis circuit in a new percussion patch. All six generate the sound on a hit, with no sample files or model weights.

[![Foundry 16 in the 4×4 rack with Chrono keys](Foundry16.png)](Foundry16.png)

[Open the project](../Instruments/Drums/Foundry%2016.symbiosis) · [Add a rack chain](KitRack.md#add-a-rack-processor-to-one-pad) · [View the circuits](../src/drums/foundry.zig)

## Play the kit

| Pads | MIDI notes | Sounds |
| --- | --- | --- |
| 1–4 | 36–39 | Low kick, short wooden knock, main snare, tight clap |
| 5–8 | 40–43 | High snare, low tom, closed hat, middle tom |
| 9–12 | 44–47 | Pedal hat, high tom, open hat, short plate |
| 13–16 | 48–51 | Driven kick, long crash, loose clap, ride |

Pads 7, 9 and 11 share choke group 1. Play pad 11, then pad 7 to close the ringing hat. Pads 6, 8 and 10 start at 98, 147 and 196 Hz. To move the whole set up an octave, set their **PITCH HZ** controls to 196, 294 and 392.

Each voice has **PITCH HZ**, **DECAY MS**, six circuit controls, **DRIVE** and **LEVEL**. For a melodic tom, load **Lyrebird Tom** on its own, leave **KEY** at 0, choose **KEYS → Follow**, and send pitched notes. Middle C retains the panel pitch. In a kit each pad keeps its own tuning. Velocity changes the excitation and the final level.

## Six starting points

### Fons Kick · 49 Hz · 760 ms
A short pitch snap and a slower bend settle over two head tones. **SWEEP** sets their depth and **FALL** changes the slower bend. **BODY** controls the bass weight and **BEATER** feeds a noisy strike into the filter and a parallel attack path. **LADDER** pushes the asymmetric filter from Fons4. **LEAN** biases its two halves. A transconductance amplifier rounds the peak. For a short, driven kick try 65 Hz, 266 ms and DRIVE 85.

### Resin Snare · 183 Hz · 305 ms
**TENSION** pulls the upper head away from the lower one. **COIL** mixes a diode-limited resonator from Resin. Both heads and the coil modulate a noise signal split by Mangrove’s variable-Q filter. **WIRES** adjusts its level, **SNAP** sharpens the first few milliseconds and **COLOR** moves the split. Turn up **DAMP** to shorten the head sound under the wires.

### Shale Clap · 1,040 Hz · 330 ms
**FLAM** separates four contacts. **SCATTER** varies their spacing on successive hits. **PALM** and **COLOR** set the main and side resonances of Shale’s diode filter, with **AIR** bringing back unfiltered noise. Toad’s optical gate builds up light with each slap. **ROOM** blends that softer tail. The decay clock starts at the last contact. Compare pads 4 and 15.

### Pales Hat · 1,440 Hz · 105 ms
**RATIO** detunes the modulator and a separate metallic oscillator together. **METAL** drives through-zero FM and folding. **DUST** adds noise. **COLOR** cuts low frequencies before the Pales3 optical low-pass gate. **GATE** adjusts its resonance. **OPEN** holds the gate up and lengthens the response. Try OPEN 96 with DECAY MS 740 for an open splash.

### Driftwood Cymbal · 523 Hz · 1,670 ms
A virtual mallet strikes Driftwood’s plate. **STICK** changes its hardness, **PLACE** moves the strike and **SPLIT** detunes paired modes for beating. **WASH** brings in a second layer of high-frequency noise scattered through Icicle’s six all-pass stages. **TEETH** widens their spacing and increases feedback. **COLOR** changes both plate damping and wash brightness. Lower WASH to hear the pitched metal under the noise.

### Lyrebird Tom · 122 Hz · 555 ms
**SWEEP** bends the pitch. **RATIO** sets the second oscillator’s tuning. **INDEX** and **FOLD** make the first few cycles brighter than the tail. **WOOD** excites a short coil resonance under the strike. **GATE** adjusts the response of a Pales3 low-pass gate. Reduce INDEX and FOLD for a round head or turn up WOOD for harder contact.

## Implementation and checks

[Foundry](../src/drums/foundry.zig) calls the same [filters](../src/synth/odd.zig), [complex oscillator](../src/synth/complex.zig), [optical gate](../src/synth/lpg.zig), [modal body](../src/synth/modal.zig) and [amplifier](../src/analog/ba662.zig) used elsewhere in the library. A [shared drum voice](../src/drums/pulse_common.zig) handles retriggers, pitch CV, saturation and level. Each voice owns its signal history and random seed. New strikes keep the random sequence moving. Reset restores the original sequence.

**DECAY MS** specifies the outer envelope’s time to −60 dB. The individual filters can close sooner. OPEN also scales the hat’s decay. Pitch on the clap controls the palm resonance, on the hat the FM carrier, and on the cymbal the first plate mode.

Run `zig build test-synth` from the project root. The Foundry tests cover velocity, reset, tail completion, all 36 circuit controls, repeated strikes with extreme pitch CV at 8–384 kHz, the settled kick and tom pitch, octave tracking and the final clap contact. These checks measure the software patches and make no hardware-match claim.
