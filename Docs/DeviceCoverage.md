# Device coverage

Search the browser for the **bold names**. Open **Rack** with ⌘6 to make the connections shown below. Checked items have a native implementation or a recipe labeled **Patch**. This review covers source code, project files and manuals. Sound comparisons and hardware tests are outside its scope.

[Device controls](DEVICE_REFERENCE.md) · [Instrument panels](PolyPanels.md) · [Rack panels](RackPanels.md) · [Effect panels](EffectPanels.md)

## MIDI and performance

- [x] **MIDI Control** sends hardware CC from eight automatable knobs. Choose **MIDI OUTPUT** and **CHANNEL**, then **MESSAGE → CC 7-bit** and a number such as 74. Check the preview before **ARM**, which sends all assigned values. The device also supports 14-bit CC, NRPN and SysEx. [Setup](GUIDE.md#midi-control)
- [x] **Patch** for controller data inside the project. Draw a CC 74 curve under the piano roll on the receiving lane. Put **Note Glass** before a compatible instrument to check incoming events. Use **MIDI Map** for the opposite direction, from a controller to a device knob.
- [x] **CC Line** inserts up to eight controllers into the note cable. Put it before **Note Glass** and the instrument. Choose **LANE**, set **CC 1** to 74 and move **VALUE 1** between 0 and 127. Set the CC number to −1 to disable a slot. The highest numbered slot wins duplicates. [Routing code](../src/rack/live_tools.zig) · [Clip controller choices](../src/app/ui/wheels.zig)
- [x] **Ibex N01** arpeggiates a held chord. **Orion N02** adds intervals and strum. **Flyway N12** follows the song’s chords. Try a low strum time and vary input velocity for expressive chords.
- [x] **Updraft N04** transposes, **Tumble N06** randomizes pitch and **Sheepdog N03** enforces a scale. Put the scale last to constrain the randomized notes.
- [x] **Bear Paw N05** shapes velocity. **Hourglass N08** sets note length. **Cuckoo N09** echoes notes. **Wishbone N07** adds chance and **Hailstorm N10** adds ratchets.
- [x] **Patch** for a MIDI effect rack. Route **Zones** A and B into different note processors, then into their instruments. Restrict each zone by key or velocity and use **Macros** for shared controls. [Layers](GUIDE.md#zones-splits-and-layers)
- [x] **Touch Map** reshapes MPE pressure, slide, bend and timbre. Patch **Voices** outputs to instrument controls for expression mapping. Check the results with **Note Glass**. [Live tools](LiveTools.md#note-glass-and-touch-map)
- [x] **Patch** for note envelopes and drawn modulation. Route the **Gate** output of **Voices** to **ADSR**, or feed **Curve Lab** a reset pulse. Connect the output to a highlighted control in Rack.

## Instruments

- [x] **Octavia 12** has two VCOs. **LETO X Poly** pairs subtractive synthesis with drift and pressure. Raise **DRIFT** slightly and try **TOUCH** on a sustained chord.
- [x] **MegaParsec** provides two banks of four sound slots. Set distinct engines on A1 and B1, adjust **A/B MIX** and try per-note pressure and timbre.
- [x] **Helix F8** covers FM and filter shaping with eight operators. Start with **Pairs** and raise **INDEX**. For direct additive synthesis, patch **Aspen Grove 13** through **Flux F01**.
- [x] **Wave 16** has two wavetable oscillators and modulation routes. Assign an LFO to the frame of one oscillator and use the other as a steady reference.
- [x] **Mallet** combines two modal bodies. Try Marimba and Plate. **Keys** models Tine and Reed pianos. **Gossamer 18** offers Finger, Hammer and Bow string excitation.
- [x] **Grain 24** responds to per-note pressure and bend. On a melodic lane, load a sample, raise **TOUCH**, freeze the scan and modulate **POSITION**.
- [x] **Sample Keys E1** maps samples across keys and velocity layers. For one sample, try **STRETCH → Same length**. For transient slicing, use [Drum Station](DrumStation.md) with **ATTACKS → SLICE**. These are separate time-stretch and slicing workflows.
- [x] **Witch King** provides a [mono bass voice](../Instruments/Mono/README.md). For a branching generative patch, route **Forest** X through **Stepping Stones** to oscillator pitch and **New** to an envelope gate.
- [x] **Patch** for vector FM or granular synthesis. Feed two or more FM or grain voices to **Vector mixer** and drive its X and Y inputs with **Vector path**.
- [x] **Zones** splits or layers instruments. **Blend** controls the levels and pan positions. Link several parameters to a **Macros** knob for live changes.
- [x] **Hardware Synth** sends notes to an external instrument. Select the hardware destination and audio return. Use **Out & Back** for an external audio processor. [Hardware insert](LiveTools.md#out--back)

## Drums

- [x] **Drum Station** holds eight banks of sixteen pads. Use **MODULES** to edit voices and **STEPS** for the shared clip. Each pad holds one sound, three built-in inserts and a [rack chain](KitRack.md#add-a-rack-processor-to-one-pad) of up to 32 audio processors. For layering, trigger two kit paths through overlapping **Zones**.
- [x] **Wolf 16** plays one-shots with envelope and filter controls. [Sample 8](../Instruments/Drums/Sample%208.symbiosis) loads eight independent Wolf voices. Drop a file on each pad to replace its sound.
- [x] **Analog Kick X2**, **Analog Snare X2**, **Analog Clap X2**, **Analog Toms X1**, **Analog Hat X2**, **Cymbal Gong P1**, **Metal Fold X2** and **FM Drum E2** cover kick, snare, clap, tom, hat, cymbal, metallic clang and FM percussion.
- [x] [Studio 94](../Instruments/Drums/Studio%2094.symbiosis) puts 94 distinct voice types on pads. Try [Foundry 16](Foundry.md), **Hybrid 16**, **Array 16**, **Pocket 16** or **Valve 16** for smaller kits. Open [Hybrid Patch](../Instruments/Drums/Hybrid%20Patch.symbiosis) to follow the individual modules and cables. [Drum keys](DrumKeys.md)

## Audio processing

- [x] **Moon Tide E14** sweeps a filter by envelope or LFO. **Rivers E03** covers three-band channel EQ and band cuts. **Peaks E08** gives eight adjustable bands.
- [x] **Boa D01**, **Airlock D08**, **X_03 Polaris** and **Firmament D09** cover compression, gating, bus compression and peak limiting. Use **X_12 Arcturus** for colored limiting.
- [x] **Chimera D12** and **5-Band D04** divide dynamics by frequency. **Stampede D13** adds drum drive and boom. **Transient D15** reshapes attacks in wide or three-band mode.
- [x] **Tube Amp X07 → Cabinet X08** models an amp and speaker. **Cinder X** offers a Dual Tube core with sag. Try **Dragon X05** or **Drive701** for pedal overdrive.
- [x] **Hearth X04** saturates, **Regolith X12** adds noise and grit, **Crusher X10** reduces resolution and **Groove Dust** adds record wear. For staged drive, run **Hearth X04 → Wildfire X09** and trim the output between stages.
- [x] **Valley T01** handles stereo and ping-pong echoes. **Spiral D2** has parallel and series delay lines. **Rainfall T12** delays sixteen bands and **Pollen T03** echoes grains.
- [x] **Patch** for gated delay. Feed a wet delay into **Airlock D08**, send the dry signal to **Side**, and tune **HOLD** and **RELEASE**. For vector delay, send several wet delays to **Vector mixer** and animate X/Y.
- [x] **Mimic T06** shifts repeats by interval. **Flecks T16** scatters and pitches short slices. **Canal Loop 80** captures loops with pitch, duration and reverse controls.
- [x] **Temple R01** provides algorithmic reverb. **Fossil R07** convolves built-in spaces or a loaded stereo response up to six seconds. For a hybrid space, blend a short Fossil response with a longer **Basin R03** return.
- [x] **Vane M05** pans or pulses. **Rattle T07** repeats beats. **Flock M01** switches between chorus and ensemble. Chain **Mercury M04 → Jetstream M03** for phasing and flanging.
- [x] **Doppler P01** shifts by frequency or ring-modulates. **Harmonize 80** shifts by pitch interval. **BODE 21 Voiceprint** takes independent modulator and carrier sources for vocoding.
- [x] **Loop Loom** records and overdubs a stereo loop. Print the result to audio before closing the project. [Looper guide](LoopLoom.md)
- [x] **Shell P04** adds a resonant body. **Wind Harp P02** provides five tuned strings. **Bands E17** tunes sixteen resonant bands to overtones, bells or chords. Start with **TUNED → Overtones** and raise **RING MS**.
- [x] **Freeze R09** holds, blurs and delays spectral content. Raise **BLUR**, then increase **ECHO** for frequency-dependent timing.
- [x] **[Freeze R09](FreezeR09.md)** tunes up to 32 harmonic resonances from the input spectrum. Raise **RESONATE**, set **MIDI NOTE**, and automate the tuning control. Pitch comes from the knob or its automation. The effect has no MIDI note input.

## Routing, measurement and building blocks

- [x] **Patch** for an audio effect rack. Split the same source into two effect paths, combine the returns with **Mix**, then link their amounts to **Macros**.
- [x] **Window → Emerald** displays spectra and a spectrogram. **North P07** tunes by pitch. **Compass D16** adjusts level, width, pan and polarity. **Delay T10** aligns paths by samples, time or distance.
- [x] **Surround 5.1** pans to three stereo pairs. Route **Front**, **Rear** and **C + LFE** to separate destinations. Set **AZIMUTH** or patch CV to **Rotate**. The LFE send starts at zero. [Panner and output order](Surround51.md)
- [x] **Audio Analysis** follows level and transients. **Universal LFO** generates clocked or free modulation and **Curve Lab** draws contours. Use **Math Lab** or **Slew** to scale or smooth control signals.
- [x] **CV In → Pulse Pilot** follows an external pulse rate. Match **PPQN** and check **Edge**. The **Env** output of **CV In** follows signal level. **CV Out** provides pitch, gate, modulation, clock, run and reset. For triggers, feed short pulses to Gate. [Calibration and routing](CV.md) · [Clock limits](LiveTools.md#pulse-pilot)
- [x] **Patch** for hardware modulation. Route **Universal LFO** or **Curve Lab** to **CV Out → Mod**. Use the [practice project](CV%20Modulation.symbiosis) to check internal routing first.
- [x] **Protein osc 21**, **Protein F03**, **Protein X17** and **Protein modulator** are starting points for custom devices. Use **Phrase Seq** for melodic steps, **Gravity Seq** for generated notes and [Chrono](ChronoDrums.md) for probabilities and repeats. Map performance knobs with [Macros](GUIDE.md#macros).
