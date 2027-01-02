# Drum synths

Start with [Hybrid 16](Hybrid%2016.symbiosis) for a ready-wired Drum Station. Choose **DRUMS → MODULES** for a 4×4 rack and **STEPS** to edit all the lanes. Open [Hybrid Patch](Hybrid%20Patch.symbiosis) to start with sixteen independent drum modules and four submixers in the main rack.

**Drums → Drum Station** offers nine presets. Loading one replaces the current kit. Save any changes first. The linked projects start with a blank clip.

| Preset | What's on the pads |
| --- | --- |
| [Studio 94](Studio%2094.symbiosis) | [One of every synth](#studio-94) in browser-sized groups of 16 |
| [Circuit 16](Circuit%2016.symbiosis) | Triggered resonators, handclaps, metal and analog shell percussion |
| [Hybrid 16](Hybrid%2016.symbiosis) | Pitched analog-style bodies, quantized metal attacks and three mutually choking hats |
| [Foundry 16](Foundry%2016.symbiosis) | [Six percussion voices](../../Docs/Foundry.md) tuned from rack filters, oscillators, plates and low-pass gates |
| [Array 16](Array%2016.symbiosis) | Folded partials, four-operator FM, string, membrane, plate and logic sounds. Pads 15 and 16 rotate or randomize engines on each strike |
| [Pocket 16](Pocket%2016.symbiosis) | Two small transistor rhythm sets with independent hat choke groups |
| [Valve 16](Valve%2016.symbiosis) | Nine valve and contact voices, five transistor percussion sounds, a flam and a roll |
| [Sample 8](Sample%208.symbiosis) | Eight independent Wolf 16 samplers with built-in sounds, ready to replace |
| [Empty 128](../../src/drums/Kits/Empty%20128.symbiosis-preset) | A blank pad map |

[![Compact pad grid with a map on the left and the selected sound on the right](../../Docs/DrumStationStrip.png)](../../Docs/DrumStation.md)

Select **SYNTHS** and drag a sound from **Drums → Drum synths** onto any pad or step row. Tap its name to play it and choose **PAD SOUND** to edit it. Drag a recording instead to load a Wolf 16 sampler. Synth pads start mono, then run through the pad effects and pan. Stereo samples keep both channels.

## Play the kit

- [**MODULES**](../../Docs/KitRack.md) shows the sequencer, synthesis controls, mixer and output for every loaded pad. Press [POP OUT](../../Docs/RackWindow.md) to put the modular panels or the step editor on a second screen.
- [**Drum keys**](../../Docs/DrumKeys.md) edit hits directly on standalone modules and kit rows. Tap the swatches under the keys to recolor them.
- **STEPS** opens the Drum Canyon lanes. Choose A–H to reach all 128 pads. For two banks at once, switch to **PAD GRID** in a tall editor.
- **TOUCH** gives you a pad bank on the left and 16 big step buttons on the right. The [controller](../../Docs/PUSH_1.md) and [clip editor](../../Docs/DrumStation.md) edit the same MIDI.
- **[CHRONO → STEPS](../../Docs/ChronoDrums.md)** offers rhythm and groove tools on drum clips. Use the regular step lanes for more than three simultaneous hits.

[![Touch sequencer and pad bank](../../Docs/DrumStationTouch.png)](../../Docs/DrumStation.md#sequence-by-touch)

## Hybrid 16

| Left | | | Right |
| --- | --- | --- | --- |
| 13 Strike kick | 14 Crash | 15 Ring | 16 Ride |
| 9 Pedal hat | 10 High tom | 11 Open hat | 12 Bell |
| 5 Wire snare | 6 Low tom | 7 Closed hat | 8 Mid tom |
| 1 Hybrid kick | 2 Rim | 3 Hybrid snare | 4 Clap |

Start with **SWEEP** and **FALL MS** on the kick. Raise **WIRES** on the snare. Choose one of the three hats, lower **BITS** on its attack and change **WASH** on its tail. On the tom, **SOUND** selects Low, Mid or High. Each instance has its own tuning and decay.

## Circuit 16

Pads are shown as you play them, with pad 1 in the lower left. The pad names follow **SOUND**, so switching a tom to a conga updates its label in the grid, touch view and on the controller. The open and closed hats share choke group 1. Every other sound rings independently.

| Left | | | Right |
| --- | --- | --- | --- |
| 13 Mid conga | 14 Crash | 15 High conga | 16 Bell |
| 9 Clave | 10 High tom | 11 Open hat | 12 Low conga |
| 5 Maraca | 6 Low tom | 7 Closed hat | 8 Mid tom |
| 1 Kick | 2 Rim | 3 Snare | 4 Clap |

[![All sixteen named Circuit 16 sounds in the step editor](../../Docs/Circuit16Steps.png)](../../Docs/Circuit16Steps.png)

Try **Analog Metal X1** on two pads. Set **SOUND** to Closed on one and Open on the other. Match their **CHOKE** numbers to make one cut off the other. The models approximate circuit behavior. They have yet to be compared with measured hardware.

## Studio 94

Try pad **13** for the optical rhythm instrument. Strike it once with **RINGS** at **3+5+7**. Each ring couples the number of pulses per revolution to its harmonic. **PITCH** tunes the tone and **CYCLE HZ** sets the wheel speed independently. Use **Custom** and the four ring selectors to pick a combination. **TURNS** limits the phrase to one through four revolutions. **WOW** adds motor variation.

**X** marks circuit and analog-style voices, **E** electronic voices and **P** physical models. Click a name for the implementation. See the [device reference](../../Docs/DEVICE_REFERENCE.md#drum-synths) for controls and the [source guide](../../src/drums/README.md) for tests.

| Pad | Key | Synth | Sound |
| --- | --- | --- | --- |
| A1 | 36 | [Analog Kick X2](../../src/drums/relay.zig) | Resonant bass voice with a fast pitch transient |
| A2 | 37 | [Bell Rim X1](../../src/drums/hammerhead.zig) | Bell, rimshot or compact snare |
| A3 | 38 | [Analog Snare X2](../../src/drums/relay.zig) | Two resonances with filtered wire noise |
| A4 | 39 | [Analog Clap X2](../../src/drums/relay.zig) | Staggered noise bursts and a maraca option |
| A5 | 40 | [FM Snare E1](../../src/drums/canyon.zig) | FM body with independently shaped noise |
| A6 | 41 | [Analog Toms X1](../../src/drums/relay.zig) | Select tom, conga, rim or clave |
| A7 | 42 | [Analog Metal X1](../../src/drums/relay.zig) | Open and closed hats, crash and bell |
| A8 | 43 | [Analog Kick X1](../../src/drums/canyon.zig) | Compact pitch envelope, drive and beater |
| A9 | 44 | [Analog Hat X2](../../src/drums/monster_hat.zig) | Seven open and closed hat models |
| A10 | 45 | [Skin Drum P1](../../src/drums/canyon.zig) | Choose tom, snare or bass shell |
| A11 | 46 | [Analog Hat X1](../../src/drums/canyon.zig) | Metallic ticks with adjustable length |
| A12 | 47 | [Cymbal Gong P1](../../src/drums/comet.zig) | Plates, rides, crashes and gongs |
| A13 | 48 | [Optical Perc E1](../../src/drums/prism_16.zig) | Sixteen clocked harmonic rings |
| A14 | 49 | [Modal Bell P1](../../src/drums/macro.zig) | Twelve struck modes morph from bar to plate |
| A15 | 50 | [Shaker P1](../../src/drums/pine_cone.zig) | Particle collisions, bells and scrapes |
| A16 | 51 | [Macro Snare E1](../../src/drums/macro.zig) | Two skins mixed with filtered wire noise |
| B1 | 52 | [LPG Kick X1](../../src/drums/vampyre.zig) | Low-pass gate shapes the tail |
| B2 | 53 | [Kick Trio X1](../../src/drums/hammerhead.zig) | Struck, bent and tight bass circuits |
| B3 | 54 | [FM Kick E1](../../src/drums/canyon.zig) | Tuned FM transient over a pitched body |
| B4 | 55 | [Analog Snare X1](../../src/drums/canyon.zig) | Bright noise and a short body |
| B5 | 56 | [Analog Snare X3](../../src/drums/dark_wizard.zig) | Early drum machine pitch sweep |
| B6 | 57 | [Skin Snare P1](../../src/drums/mutant_snare.zig) | Head, shell and wire interactions |
| B7 | 58 | [Analog Clap X1](../../src/drums/monster_clap.zig) | Layer up to twelve hands |
| B8 | 59 | [Sweep Tom X1](../../src/drums/pads.zig) | Sweep a filtered tone against a click |
| B9 | 60 | [Disco Tom X2](../../src/drums/pads.zig) | Ring modulation and laser sweeps |
| B10 | 61 | [Membrane P2](../../src/drums/bullfrog.zig) | Coupled drum heads and resonant shell |
| B11 | 62 | [String Drum P3](../../src/drums/coyote.zig) | Dispersive string or stiff bar |
| B12 | 63 | [Stone P1](../../src/drums/stone_temple.zig) | Struck stone resonances |
| B13 | 64 | [Water P1](../../src/drums/water_temple.zig) | Water drops and splashes |
| B14 | 65 | [Animal FX E1](../../src/drums/tree_of_life.zig) | Animal calls and percussive chirps |
| B15 | 66 | [Additive E1](../../src/drums/scorpion.zig) | Fold and detune individual partials |
| B16 | 67 | [Fold FM E1](../../src/drums/razorbill.zig) | Folded through-zero modulation |
| C1 | 68 | [Chip Drum E1](../../src/drums/butterfly_snare.zig) | Digital drum chip voices |
| C2 | 69 | [FM Drum E2](../../src/drums/butterfly_fm.zig) | Electronic FM percussion |
| C3 | 70 | [Chip FM E3](../../src/drums/mantis.zig) | Four-operator FM and stepped conversion |
| C4 | 71 | [Chip Metal E1](../../src/drums/mantis.zig) | Phase-bit hats, cymbal and snare |
| C5 | 72 | [Arcade FX E1](../../src/drums/butterfly_fx.zig) | Arcade sound effects |
| C6 | 73 | [Drum Bank E1](../../src/drums/butterfly_nest.zig) | Choose one of 28 percussion models |
| C7 | 74 | [Resonant X1](../../src/drums/pads.zig) | Amplifier slew and resonance |
| C8 | 75 | [Noise Drum X1](../../src/drums/pads.zig) | Noise modulation and wind |
| C9 | 76 | [Tube Drum X1](../../src/drums/pads.zig) | Starved gain with recovery |
| C10 | 77 | [Metal Fold X2](../../src/drums/boar.zig) | Six oscillators and a wavefolder |
| C11 | 78 | [Impact E1](../../src/drums/ton618.zig) | Heavy impact source |
| C12 | 79 | [Impact E2](../../src/drums/neutron_death.zig) | Layered synthetic impacts |
| C13 | 80 | [Macro Kick E1](../../src/drums/macro.zig) | Three macro controls for pitch drop, sweep and drive |
| C14 | 81 | [Macro Hat E1](../../src/drums/macro.zig) | Six pulse ratios with an adjustable noise blend |
| C15 | 82 | [Hybrid Kick X1](../../src/drums/pulse.zig) | Swept triangle, click and nonlinear rounding |
| C16 | 83 | [Hybrid Snare X1](../../src/drums/pulse.zig) | Two pitched skins, wire noise and a separate top tone |
| D1 | 84 | [Hybrid Tom X1](../../src/drums/pulse.zig) | Three shell registers with independent pitch and decay |
| D2 | 85 | [Hybrid Clap X1](../../src/drums/pulse.zig) | Staggered hand bursts or a short rim impact |
| D3 | 86 | [Hybrid Hat X1](../../src/drums/pulse_metal.zig) | Closed, pedal and open hats with variable attack bit depth |
| D4 | 87 | [Hybrid Ride X1](../../src/drums/pulse_metal.zig) | Ride, crash or bell with a generated transient and resonant wash |
| D5 | 88 | [Pocket Kick X1](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D6 | 89 | [Pocket Snare X1](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D7 | 90 | [Pocket Lo Tom X1](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D8 | 91 | [Pocket Hi Tom X1](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D9 | 92 | [Pocket Hat X1](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D10 | 93 | [Pocket Open Hat](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D11 | 94 | [Pocket Cymbal X1](../../src/drums/pulse_vintage.zig) | Pulse shaping and asymmetric recovery |
| D12 | 95 | [Box Kick X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| D13 | 96 | [Box Snare X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| D14 | 97 | [Box Rim X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| D15 | 98 | [Box Lo Conga X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| D16 | 99 | [Box Hi Conga X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E1 | 100 | [Box Hat X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E2 | 101 | [Box Open Hat](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E3 | 102 | [Box Cymbal X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E4 | 103 | [Box Tamb X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E5 | 104 | [Box Maraca X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E6 | 105 | [Box Metal X1](../../src/drums/pulse_vintage.zig) | Transistor rhythm voice with adjustable shimmer |
| E7 | 106 | [Valve Kick X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E8 | 107 | [Valve Tom X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E9 | 108 | [Valve Temple X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E10 | 109 | [Valve Wood X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E11 | 110 | [Valve Clave X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E12 | 111 | [Valve Tri X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E13 | 112 | [Valve Maraca X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E14 | 113 | [Valve Brush X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E15 | 114 | [Valve Cymbal X1](../../src/drums/pulse_vintage.zig) | Switched valve voice with flam, roll and contact controls |
| E16 | 115 | [Mod Perc X1](../../src/drums/pulse_lab.zig) | Ping a four-pole ladder or ring-modulate a swept pair |
| F1 | 116 | [Partial Drum E2](../../src/drums/array.zig) | Eight partials, harmonic-to-prime spacing, drop and metal modes |
| F2 | 117 | [Stack FM E1](../../src/drums/array.zig) | Four coupled FM operators with ratio, index and cross modulation |
| F3 | 118 | [Binary Hat E1](../../src/drums/array.zig) | Clocked shift-register noise with bit depth and grain |
| F4 | 119 | [Morph Drum E1](../../src/drums/array.zig) | Swept sine, triangle, saw and pulse shapes with folding |
| F5 | 120 | [Shell Lab P1](../../src/drums/array.zig) | Eight ringing modes between a skin and a plate |
| F6 | 121 | [Wire Snare P2](../../src/drums/array.zig) | Thresholded wire response driven by a vibrating membrane |
| F7 | 122 | [Strike Kick X1](../../src/drums/array.zig) | Swept triangle, noisy beater and driven gain stage |
| F8 | 123 | [Hybrid Drum E1](../../src/drums/array.zig) | Thirteen engines with fixed, round-robin and random choice |
| F9 | 124 | [Fons Kick](../../src/drums/foundry.zig) | Ladder-filtered drum with a swept fundamental |
| F10 | 125 | [Resin Snare](../../src/drums/foundry.zig) | Tuned coil and wire split |
| F11 | 126 | [Shale Clap](../../src/drums/foundry.zig) | Staggered diode-filtered bursts with an optical tail |
| F12 | 127 | [Pales Hat](../../src/drums/foundry.zig) | Through-zero metal under a low-pass gate |
| F13 | 0 | [Driftwood Cymbal](../../src/drums/foundry.zig) | Struck plate with a moving wash |
| F14 | 1 | [Lyrebird Tom](../../src/drums/foundry.zig) | Folded FM and a low-pass gate |
