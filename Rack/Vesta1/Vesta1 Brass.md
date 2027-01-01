# Vesta1 Brass

[Full panel · Vesta1 Brass](../../Docs/RackPanels.md#vesta1-brass)

![Vesta1 Brass in the native 3U rack](Preview/Vesta1-Brass.png)

[Open the assembled rack](Open%20Vesta1%20Brass.command) or double-click **Instruments → Cabinets → Vesta1 Brass** on a MIDI track. Select the track, then play a MIDI keyboard or press **M**. The project has an empty clip for your own playing. Open **Rack → Cables** to trace or replace any connection.

Play one short note, then hold the same key for four seconds. The first envelope starts the sound immediately. A second opens the filter after 125 ms. A third starts closing it after 905 ms. A short note cancels the pending stages. Turn up the wheel before playing to bring those stages closer together. During the note the wheel moves two pulse widths in opposite directions and speeds the LFO. Pressure opens the ladder.

Select **Rack → 3U** for the [custom panels and control layout](../Panels.md).

## Follow the patch

| Group | Signal path |
|---|---|
| Pitch | Voices feeds Vesta1 Triad. The three Vesta1 oscillators play at concert pitch, eight cents flat and an octave down plus eight cents. |
| Audio | Vesta1 Mix blends the three oscillators and adds drive. Vesta1 VCF filters the mix. Vesta1 VCA follows velocity and stereo spread. |
| Timing | The keyboard gate starts one Vesta1 Env and Vesta1 Lag. The two delayed gates start the remaining Vesta1 envelopes. |
| Cutoff | Vesta1 Prism mixes the immediate, rising and falling contours with pressure. Its Sum output goes to Cutoff. Pitch tracks the keys separately. |
| Motion | The slow LFO and wheel share Vesta1 Triad’s PWM input. The two upper oscillators have opposite PWM depths. |

## Repatch the two new modules

Both live under **Modules → Envelopes and LFOs**. The graphs show panel settings before incoming modulation.

**Vesta1 Lag** delays gate openings independently in Parallel mode. In Series, B waits for A and then its own interval. Time CV scales both intervals at note-on. Reset cancels both outputs until a new gate. Each key has its own timer. For a faster second swell, set B to 250 ms.

**Vesta1 Prism** mixes four signed amounts and a DC bias. Sum is limited to ±1. Inverse is its opposite. Change C from −44 to +25 to turn the last darkening into a second lift. Set B and C to zero to hear only the immediate envelope and pressure.

Vesta1 Brass is a Symbiosis interpretation of a modular cabinet. The modules have modern polyphonic routing and have not been calibrated against an original hardware system. The project runs locally without external plug-ins.

## Build from the Symbiosis root

```sh
zig build install
zig build test-app -- cabinet
```

The native recipe lives in `src/rack/devices/vesta1/patches.zig`. Regenerate the standalone starter with `SYMBIOSIS_WRITE_VESTA1_BRASS=1 zig build test-app -- 'Vesta1 Brass starter'`.
