# EuroPi control Protein

Use this export with a [programmable EuroPi installation](https://github.com/Allen-Synthesis/EuroPi/blob/main/software/programming_instructions.md).
Keep a backup of any existing startup program. Place `sym_control.py` next to
`main.py` on the Pico and run `main.py` in Thonny. A locked menu firmware
can prevent a custom startup script from running.

- **K1 / K2** follow the control names on the display. **B2** switches to the
  second pair when present. Sweep a knob across its saved position to pick it
  up. Turn it back to the setting you want. The starting positions are listed
  as fractions in `START` in `sym_control.py`.
- **B1** or **DIN** gates or resets programs that read gate. For Tide Table
  this starts a rise and fall. Moth resets the random clock.
- **AIN** provides the mono input and modulation signal. A 5 V reading maps
  to 1. A program reading pitch uses one octave per volt and 55 Hz at 0 V.
  Bloodhound follows the level of an incoming control voltage.
- **Tempo** comes from the local clock. Change `BPM` in `sym_control.py`
  from its default of 120 to set a different tempo. DIN only affects blocks
  wired to the Protein's gate. Gate delay lines hold up to two seconds each.
- **CV1** gives the positive half of the output and **CV2** the magnitude
  of its negative half, each up to 5 V. **CV3** carries the whole signal with
  zero at 2.5 V. **CV4** opens at a result of 0.5 or above. CV5 and CV6 stay off.

This is a mono control-rate translation. It uses elapsed time with a nominal
2 ms tick, a 10 ms knob scan and a latched digital rising edge. Display updates,
garbage collection and hardware speed affect timing. Very short pulses may
merge. Use effects and audio-rate processing on an audio target.

The exporter was checked with [EuroPi SDK and test mocks](https://github.com/Allen-Synthesis/EuroPi/tree/8a2f5ac00d8af576bf271ed0c9f0ffc25289b18c/software).
Actual output voltages, calibration and timing still need a hardware check.

All 14 stock control Proteins were compiled with MicroPython mpy-cross
1.29.0 for ARMv6-M. Tests exercised knob pickup, gate capture, output
ranges and shutdown using the SDK mocks. The firmware is a separate
dependency. Its [software license](https://github.com/Allen-Synthesis/EuroPi/blob/8a2f5ac00d8af576bf271ed0c9f0ffc25289b18c/software/LICENSE)
lists Apache 2.0.
