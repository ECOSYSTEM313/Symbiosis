# BODE 21

[Full panel · BODE 21 Drift](../../Docs/RackPanels.md#bode-21-drift)

[Full panel · BODE 21 Choir](../../Docs/RackPanels.md#bode-21-choir)

[Full panel · BODE 21](../../Docs/RackPanels.md#bode-21)

[Open on macOS](Open%20BODE%2021.command) · [Install the panels and chains](../Install%20Workshop.command) · [Build your own device](../Workshop.md) · [Circuit notes and tests](Research.md)

Choose **Instruments → Modular** and search for `BODE`. Open one of the three starters, select **Rack → 3U** and play a note. The projects have empty clips. Each starts with one keyboard voice. Search for BODE under **Modules → Vintage circuits** to patch the 21 individual devices. Cyan sockets carry audio and amber sockets carry control voltages. Square surrounds mark outputs.

## Companion modules

[Witch King Hive](../Witch%20King/README.md) demonstrates two additions to the original 21. **Colony** clocks a 16-cell pattern, with two gate taps, a pitch voltage, active-cell density and a change trigger. **Crossbar** routes four audio sources to four independent outputs. Set each row to the inputs you want to average, then adjust its gain. Both are in **Modules → Vintage circuits**.

## BODE 21

[Project](BODE%2021.symbiosis) · [Chain](BODE%2021.symbiosis-chain)

![BODE 21 switched capacitor cabinet](Preview/BODE%2021.png)

Hold a low note. Raise **Carousel → Wet** and turn Clock slowly. Each step selects a pair of capacitors. The oscillator’s Cycle output resets the switch position. Disconnect Sync to let the clocks drift apart. Raise Excite for a pitched component derived from the switch divider. In Flux compare the three feedback settings at medium resonance. The wheel opens the filter and pressure raises the final gain.

## BODE 21 Choir

[Project](BODE%2021%20Choir.symbiosis) · [Chain](BODE%2021%20Choir.symbiosis-chain)

![Choir with both spectral panels](Preview/BODE%2021%20Choir.png)

The upper Vector supplies a saw carrier. The lower Vector goes through Prism into Voiceprint's Mod input. For a talking instrument, replace that connection with a vocal signal and hold a MIDI note. The carrier provides pitch. The modulator shapes its spectrum. Try **Freeze** on a vowel and play a different key. The Hold socket also freezes analysis.

Both spectral panels have eight controls across the top and sixteen draggable columns below. Drag numeric values vertically. Click the left or right half of the Freeze selector to change it.

| Band | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Hz | 80 | 115 | 165 | 235 | 335 | 475 | 675 | 960 |
| Band | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 |
| Hz | 1360 | 1930 | 2740 | 3890 | 5520 | 7400 | 9100 | 10500 |

**Prism** sets the level of each band. Bass, Body, Edge and Air group four bands each. Wet blends the bank with the input.

**Voiceprint** shows the destination above each column and the analysis source below it. Set Shift to zero and lower the wheel. Drag column 11 to 2 to make the 115 Hz envelope control the 2740 Hz carrier band. Set a source to 0 to mute its destination. Any number of destinations can follow the same source. Shift rotates the active source numbers with wraparound. The Shift jack adds eight bands per CV unit. Wet at 100 isolates the vocoded result. Set Gate low for quiet modulators.

## BODE 21 Drift

[Project](BODE%2021%20Drift.symbiosis) · [Chain](BODE%2021%20Drift.symbiosis-chain)

![Drift with clock, register and quantizer](Preview/BODE%2021%20Drift.png)

Pulse clocks Steps at half speed and Canon at full speed. Hold a note for several clocks. Change the eight semitone offsets on Steps. Shorten LeakC on Canon to hear its stored voltage drift toward zero. Grid quantizes that voltage before it reaches Vector's second oscillator. Stage B moves pulse width and D drives Glass. Lock follows the main oscillator and feeds Bridge's multiplier. Raise Ring to bring it forward.

## Four editable panels

Install the workshop examples and reopen Symbiosis. Under **Premade modules** drag a panel to the rack. Choose **Open → Panel** to expose controls, give it a unique name and press **Keep**.

| Panel | Connections to try |
| --- | --- |
| [Formant Loom](Formant%20Loom.premade) | Feed speech to Prism In and a bright oscillator to Voiceprint Carrier. Open the panel to remap individual bands. |
| [Charge Wheel](Charge%20Wheel.premade) | Send a saw to In and its cycle pulse to Sync. Carousel runs into Knee and Flux. |
| [Moving Glass](Moving%20Glass.premade) | Run a pad through Dome and Spiral. Try a shift of 2 Hz and downward motion. |
| [Fourfold](Fourfold.premade) | Feed Voices Pitch or a changing CV to Canon In. Use the mixer's Out through an envelope-controlled amplifier. Pulse clocks four Vector oscillators through Canon. They run continuously. |

Fourfold borrows the four-input Rail mixer from Substation 01. Its Saw, Pulse, Sub and Noise knobs set the four oscillator levels in stage order. The initial tuning offsets are −12, 0, 7 and 12 semitones. Set all four Tune knobs to zero for a delayed unison canon. Pulse Reset restarts the clock. Open the panel to patch Canon Reset separately.

## Module reference

| Device | Controls and behavior |
| --- | --- |
| Vector | Dual oscillator with master cycle pulse, separate saw, pulse and triangle taps, linear audio FM, PWM and free, soft or hard slave sync. Offset changes the slave pitch in octaves. |
| Knee | Bipolar breakpoint waveshaper and periodic folding. Shape CV moves the breakpoint. |
| Glass | Soft diode curve with first-order antiderivative antialiasing, plus hard and asymmetric modes. |
| Flux | Four saturating stages. Morph interpolates toward the next response. Loop selects clean, folded or diode feedback. |
| Bridge | VCA and four-quadrant multiplier. Send audio to Y, then raise Ring. Set Ring to zero with no Y signal. |
| Orbit | RC ADSR with a damped sinusoidal component. Cycle renews the ringing during a held gate. Ring is available independently. |
| Axis | State-variable filter with low, band, high and notch taps. |
| Grain | Clocked 7-, 15- or 23-bit pseudorandom sequence with filtered noise and stepped CV. An external clock replaces Rate. |
| Latch | Edge sampling or continuous tracking with exponential leakage and slew before or after sampling. |
| Canon | Four storage stages. A samples In, then the old A, B and C appear at B, C and D. Leak times are milliseconds per exponential time constant. Reset clears all stages. |
| Carousel | Two eight-cell banks. Clock sets switches per second before tracking and Sweep. Div runs at one eighth of the switch rate. |
| Prism | Sixteen fixed bandpasses and four group outputs. Tilt changes the spectral balance. |
| Voiceprint | Matched 16-band analysis and synthesis, envelope routing, gate and freeze. |
| Dome | Frequency translation with upper and lower outputs plus I and Q. Fine uses hundredths of a hertz. Negative shifts exchange the directions. |
| Spiral | Four staggered all-pass sweeps. Rate is in hundredths of a cycle per second. Wet near halfway gives pronounced notches. |
| Lock | Sampled phase-error feedback oscillator. Ref accepts a rising pulse. Pitch sets the free-running center. |
| Murmur | Slow Lorenz modulation with three coordinates and two rectified differences. Bias and Bend affect the trajectory or output. |
| Divide | Adds A and B, subtracts C and D, and splits the signed result into positive and negative magnitudes. |
| Pulse | Free-running clock in tenths of a hertz, swing and divisions by two, three and four. |
| Steps | Eight clocked semitone offsets with gate and wrap pulse. |
| Grid | Chromatic, major, minor or root-and-fifth quantization with root, span and output glide. |

The audio paths are mono per lane. Control clocks are free-running. Audio-rate switching, folding and hard sync can alias. The circuits are behavioral models without hardware calibration.
