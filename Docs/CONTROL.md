# Control in and out: SysEx, MIDI CC and CV

A study for Symbiosis, 2026-12-26. It says how devices speak, what Symbiosis does today, and what to build next for a full control input and output system.

Facts come from makers' papers and the MIDI specification where a link stands beside them. **Measured** means tried on a Mac with virtual ports and silent audio. **Estimate** marks my own judgement. No grid, mixer, synthesizer or CV interface was connected during the December study. A [January check on an original Push](PUSH_1_MAPPING.md) confirmed eight input addresses on hardware.

## In short

1. **MIDI in** supports seven-bit controls, [minilogue xd ten-bit controls](MINILOGUE_XD_MIDI.md#ten-bit-knobs-and-custom-mappings), 14-bit pairs, NRPN, RPN, endless knobs, SysEx and built-in or custom surfaces.
2. **[MIDI Control](GUIDE.md#midi-control) sends to hardware.** Eight automatable knobs send seven-bit CC, 14-bit CC pairs, NRPN, SysEx and the xd's ten-bit and USER messages. Open **View → Mappings** to browse [hardware profiles](MIDI_PROFILES.md) by manufacturer.
3. **[CV Out](CV.md) uses dedicated channels on the named multichannel interface.** Choose and verify the DC lines, measure both test levels and arm each bus by hand. Enable [CV In](CV.md#play-the-rack-from-an-external-sequencer) separately. The oscillator sweep uses a mono audio return. Physical testing remains open.
4. **Physical audio outputs** have a 5 Hz DC blocker and a hard sample ceiling. CV enters the output buffer after this stage. Check the routing inside the interface separately.

## What is built

| Part | State |
| --- | --- |
| 14-bit CC, NRPN, RPN | Complete. The two halves are joined before anything moves, so a knob no longer jumps when a device sends the coarse half first |
| MIDI Control | Compiles the assignments before arming. A pair or NRPN travels in a single packet. Devices sharing one output take turns. Symbiosis samples the latest knob values and spaces packets by at least 4 ms or the time needed on a five-pin cable, whichever is longer |
| SysEx in | Put together over many packets, with clock ticks in between, up to 32 KB |
| SysEx out | At most 255 bytes in a packet and 3125 bytes a second, the speed of a five-pin cable. Other messages to the same device wait until it is through |
| Templates | Text with blanks, such as `F0 41 10 42 12 [ 40 00 04 {v} {sum} F7`. They know halves, half bytes, channels, colors, letters and two kinds of checksum |
| Surfaces | Model, lamps, pages, workshop, monitor. [Working with Push 1 and Symbiosis](PUSH_1.md) covers the Session grid, MIDI sequencers and Repeat. |
| [minilogue xd](MINILOGUE_XD_MIDI.md) | **View → Mappings → Korg → minilogue xd → ADD XD TRACK** opens 40 linked controls and six USER parameters. [Editable widget](Widgets/minilogue%20xd.symbiosis-widget). |
| [SH-4d](SH-4D.md) | **View → Mappings → Roland → SH-4d → MAP 5 PARTS** creates five MIDI tracks. The setup panel also routes six stereo USB pairs. **Help** includes [the SH-4d quick reference](SH-4d%20Quick%20Reference.pdf). |
| Controller setup | [Launch Control XL layers and isolation](LAUNCH_CONTROL_XL.md), [Launchpad protocol checks](LAUNCHPAD.md), [Port choices and DIY template](CONTROLLER_PROFILES.md), [APC64 session control](APC64.md), [monome Grid and Arc](MONOME.md) |
| Identity | Asked by hand with **WHO IS IT** in the monitor. The built-in APC64 profile checks identity on its DAW port after LIGHTS is enabled. |
| Echo | A control that is being turned gets nothing back until it has rested for 0.4 seconds |

## SysEx

A message is `F0`, the maker, data bytes up to `7F`, and `F7`. Only clock and other realtime bytes may stand in between ([MIDI 1.0](https://archive.org/details/MIDI_1.0_Detailed_Specification_V4.2)).

- **The Mac does not wait for slow cables.** 50,000 bytes were through `MIDISend` after 1.7 ms (measured). An old synthesizer would lose most of them, so the program has to spread them out.
- **The maker matters.** One byte (`41` Roland, `42` Korg, `43` Yamaha, `47` Akai) or three (`00 20 29` Novation). `F0 7E 7F 06 01 F7` asks any device who it is.
- **Checksums differ.** Roland adds up address and data, Yamaha only the data of a dump, and both send what is missing to 128. Others use exclusive or.

These are good first templates, because their makers publish them:

| Device | Example | Message |
| --- | --- | --- |
| [Roland INTEGRA-7](https://cdn.roland.com/assets/media/pdf/INTEGRA-7_MI.pdf) | Cutoff | `F0 41 10 00 00 64 12 [ 19 01 20 0C {v} {sum} F7` |
| [Korg MS2000](https://www.korg.com/us/support/download/manual/1/157/2706/) | Cutoff | `F0 42 3{ch} 58 41 55 00 {v} 00 F7` |
| [Prophet-5](https://sequential.com/wp-content/uploads/2021/03/Prophet-5-MIDI-Implementation-1.4.pdf) | Cutoff, NRPN 17 | `B{ch} 63 00 B{ch} 62 11 B{ch} 06 {msb} B{ch} 26 {lsb}` |
| [Moog Subsequent 25](https://www.adorama.com/col/productManuals/MGLPSSB00701.pdf) | Cutoff, 14 bits | `B{ch} 13 {msb} B{ch} 33 {lsb}` |

## MIDI CC

- **7 bits are coarse.** Over ten octaves of a filter, one step is almost a half tone. 14 bits are 128 times finer.
- **Pairs cannot be guessed.** Controller 43 can be the fine half of 11, or a knob of its own. The [minilogue xd](https://www.korg.com/us/support/download/manual/0/811/4440/) uses it as cutoff. So a pair has to be a property of the mapping, as it is here.
- **The xd sends the low bits first.** On **minilogue xd KBD/KNOB**, MIDI Map combines CC 63 (0–7) with the next CC 43, 44, 54 or 104 on the same input and channel when the messages arrive less than 10 ms apart. A missing or stale prefix contributes zero. Existing seven-bit links still receive the upper seven bits. Other controllers can use CC 63 independently.
- **An NRPN is one message in four parts.** Nothing may come between them on the same channel. Whatever sends them has to do it from one thread.
- **Endless knobs speak in several ways.** `41` is a step forward for one kind and a step back for another. One turn in a known direction settles it, so the workshop asks for a turn to the right.
- **MIDI 2.0 can wait.** macOS translates for older programs by itself. Values are kept finer than MIDI inside, so only the ports would have to change later.

## CV

CV leaves the computer through an audio interface whose outputs pass a steady voltage.

| Interface | Range | Source |
| --- | --- | --- |
| Expert Sleepers ES-8 | About ±10 V, 8 outputs and 4 inputs | [Maker](https://expert-sleepers.co.uk/es8.html) |
| Expert Sleepers ES-9 | ±10 V at full level, on its 8 jacks | [Manual](https://www.expert-sleepers.co.uk/downloads/manuals/es9_user_manual_1.3.pdf) |
| RME UFX III | Up to 9.5 V on a mono plug | [Manual](https://rme-audio.de/downloads/fface_ufx3_e.pdf) |
| MOTU, many models | ±2 to ±9 V | [Maker](https://motu.com/techsupport/technotes/testing-analog-outputs-for-control-voltage-compatibility/) |

Check input coupling separately from output coupling. A [DC-blocking filter](https://expert-sleepers.co.uk/downloads/manuals/es9_user_manual_1.3.pdf#page=9) can remove sustained pitch or gate voltages.

| Signal | Usual value |
| --- | --- |
| Pitch | 1 V for each octave. Older Korg and Yamaha double the voltage instead, and Buchla uses 1.2 V |
| Gate | 5 V or more, on above 1 to 2 V |
| Modulation | ±5 V, or 0 to 10 V |
| Clock | 24 a quarter for DIN sync, 2 for a volca, mostly 4 in Eurorack |

One volt an octave means that 1 cent is 0.83 mV, and no two interfaces have the same full level. Measure two voltage levels on every output with a meter. For pitch, a separate [oscillator sweep](CV.md#tune-an-oscillator) estimates and verifies the scale and offset for the connected instrument.

### Rules for a safe output

A steady voltage heats the coil of a loudspeaker. macOS does not help here: it accepted eight channels for the built-in stereo speakers without an error, and sent a single channel to both sides (measured).

1. CV has a way out of its own. It never goes through the master, the headphones or an export.
2. It goes to one chosen device, and never to the default output. If that is unplugged, CV is off.
3. Each channel is armed by hand. Built-in speakers, Bluetooth and displays are refused.
4. It starts at 0 V and glides there when it stops. Each output has a lowest and a highest voltage.
5. The number of channels is checked before every start.

## What to build, in this order

Effort is an estimate for this code: small, medium or large.

| | Step | Effort | What it gives |
| --- | --- | --- | --- |
| 1 | DC blocker and hard sample ceiling after monitoring | Implemented | Reduces steady offsets and bounds physical audio samples |
| 2 | [MIDI Control](GUIDE.md#midi-control) | Implemented | Clip automation for hardware parameters. Verify timing and templates with a physical instrument |
| 3 | [Hardware Synth](GUIDE.md#instruments-outside-the-computer) | Implemented | A chosen MIDI device, channel and audio return |
| 4 | Multichannel outputs on a chosen audio device | Implemented | Individual track outputs and dedicated CV channels |
| 5 | [CV Out](CV.md) with pitch, gate, modulation and manual calibration | Implemented | Verify the measured range on hardware |
| 6 | Clock, run and reset as voltages, 1 to 48 a quarter | Implemented | The same DC line checks apply to all modes |
| 7 | [CV In](CV.md#play-the-rack-from-an-external-sequencer) with pitch, gate, modulation, envelope and volts | Implemented | Modular systems play Symbiosis |
| 8 | [Oscillator tuning](CV.md#tune-an-oscillator) by listening | Implemented | Pitch correction verified against a separate note |
| 9 | A librarian that asks for the sounds of a synthesizer and keeps them in the project | Medium | A song opens with its hardware as it was |
| 10 | Identity request on plugging in | Small | Devices are known even under another name |
| 11 | Machine control. [MIDI time code](GUIDE.md#midi-time-code) is built | Medium | Old recorders and video |
| 12 | [MPE input and output](GUIDE.md#mpe-and-per-note-expression) | Implemented with manual zones | Verify member channels and bend ranges on physical devices |

The [practice rack](CV%20Practice.symbiosis) demonstrates steps 5 and 6 without storing permission to use an output.

## What is not certain

- First-generation Push still needs a full performance pass. The other surface profiles need a first check on their respective controllers.
- The pace of 3125 bytes a second is right for five-pin cables. Some old devices also need a pause between messages, which is not built.
- The [xd input check](MINILOGUE_XD_MIDI.md#what-was-checked) observed CC 63 before Cutoff, Resonance and Shape. Shift Shape and outgoing parameter changes still need a hardware check.
- The papers for machine control are for members only. What is known here comes from second sources.
- The voltages of several common interfaces were not found in their makers' papers.
