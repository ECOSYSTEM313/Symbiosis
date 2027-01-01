# King Fly

[Full panel · King Fly](../../Docs/RackPanels.md#king-fly)

[Open King Fly](Open%20King%20Fly.command) · [Assembled project](King%20Fly.symbiosis) · [Rack preview](Preview/King%20Fly.png) · [All cabinets](../README.md)

In **Instruments → Modular**, double-click **King Fly**. Switch to **Rack → 3U** and look one row below the track. The four black and orange panels share a mono keyboard and a modulation wheel. Click the printed keys on a panel to play the track it belongs to. Hold a low note, lift the wheel and listen for House Fly pulsing an octave up. Turn the four Level knobs down one at a time to isolate each layer. The through bus stays open when a layer is silent.

![Four connected King Fly monosynths](Preview/King%20Fly.png)

## Four separate starters

Each file has a Voices module, a complete monosynth and a blank MIDI clip. For a bare module search for its name under **Modules**.

| Project | Initial circuit | First move |
| --- | --- | --- |
| [Hornet](King%20Fly%20Hornet.symbiosis) | Twin divider saw and pulse, low-pass | Sweep Shape to vary the second pulse width. Turn up Reso for a nasal edge. |
| [House Fly](King%20Fly%20House%20Fly.symbiosis) | Stepped logic, band-pass, eighth-note gate | Switch Loop from 8th to Cycle. Shorten Release until the pulses separate. |
| [Bee](King%20Fly%20Bee.symbiosis) | Continuous waveform morph, notch | Hold a note and move Shape slowly from triangle through saw, double saw and square to narrow pulse. |
| [Ant](King%20Fly%20Ant.symbiosis) | Sub octave and pulse, low-pass | Play alternating octaves. Increase Glide to hear the pitch settle. |

## Wiring

**Pitch** takes octave CV referenced to middle C. **Gate** opens the envelope, **Velo** scales its gain and **Touch** brightens and lifts the note. **Mod** sweeps shape and cutoff together. **Shape** accepts a separate bipolar offset. The starter connects the wheel to Mod and leaves Shape free.

**DCO** sends the raw oscillator before the filter and amplifier. **Env** sends the attack/release contour. **Out** adds the local voice to the incoming stereo **Bus**. The assembled order is Hornet → House Fly → Bee → Ant. Connect the final Out to the channel.

- Patch Hornet Env to Bee Shape and change Hornet Loop to Cycle for a moving waveform. Attack and Release set the free-running period. 8th and 16th follow tempo and restart on the gate edge.
- Patch Bee DCO to Ant In. Select Input on Ant to hear Bee through Ant's filter alone. In sums stereo to mono before the filter. Bus bypasses that filter.
- Every panel also offers Fold and Ring. Fold bends a triangle through a sine transfer. Ring multiplies the pulse by a second triangle whose frequency follows Shape.

## The panel

The upper rail holds Glide, the oscillator and Level. The lower one holds the filter and the envelope. Orange caps are for playing. Black caps choose a setting or set a time. Click the left or right half of DCO, Mode or Loop to step through its choices. The insect tells the four panels apart.

The printed keyboard covers the two octaves from C2 to C4. It plays everything on its track, so the assembled cabinet sounds with all four layers.

## Design notes

The supplied EDP research informed the integer-divider tuning, frequency slew, looping attack/release generator and biased inverter driving a two-pole state-variable filter. Nonlinear band feedback models diode loading. The Bee morph draws on the supplied RSF waveshaper notes. These are digital approximations. The keyboard wiring uses the rack's existing Voices module. There is no dedicated Spider recorder or Caterpillar allocation unit.

[Signal path](../../src/rack/devices/king_fly/dsp.zig) · [Panel](../../src/rack/devices/king_fly/panel.zig) · [Factory wiring](../../src/rack/devices/king_fly/patches.zig)
