# Arc Flange 80

Find **Arc Flange 80** under **Audio effects → 80s FX**. Play a sustained chord through **Detroit Drainpipe**. Set **MIX** to 50 so that direct and delayed sound meet at equal gain. Lower **DEPTH** to stop the sweep, move **CENTER MS** to tune the comb, then raise **FEEDBACK**. Listen to the space between the peaks as the delay gets shorter.

## Four starting sounds

| Preset | MODE | What to listen for |
|---|---|---|
| Detroit Drainpipe | Cross | Each channel feeds the opposite line. Pan a short hit left to hear the echoes change sides. |
| Chrome Machine | Mono | Both lines take the same summed input and share the return. The short sweep gives a bright, centered resonance. |
| Motor City Stereo | Stereo | Independent returns with inverted right wet polarity. Turn **PHASE R** to 0 and **WIDTH** to 100 on a mono source. The wet signals cancel when summed to mono. |
| Neon Chorus | Chorus | Opposed sweeps with a longer delay. This mode disconnects regeneration and limits delay to 5–15 ms. |

## Play the clock

**CENTER MS** sets the resting transit time, 0.50–15.00 ms in the flanger modes. **WAVE** selects Triangle, Sine, Drift or Envelope. **RATE HZ** sets the cycle rate from 0.025 to 5 Hz. Envelope follows the louder input instead. **DEPTH** sets the sweep in octaves of clock frequency. **PHASE R** offsets the right cycle in degrees. With Envelope, 180° reverses the right response.

A positive **Clock** CV speeds up the line. At **CV AMT** +100, +1 doubles the clock and halves the delay within the mode limits. Negative CV AMT reverses the direction. The stored charge takes time to reach the output after a change.

**FEEDBACK** sets signed regeneration. **TONE HZ** removes high frequencies from successive passes. **INVERT L** and **INVERT R** reverse each wet channel after the feedback tap. **WIDTH** scales the wet side signal from mono to twice its original level. Mono mode always sums the wet pair. The direct input stays stereo.

For a through-zero sweep, turn on **ZERO**, choose Stereo, set **CENTER MS** near 4, **MIX** to 50 and **FEEDBACK** to 0. Invert both wet channels. The direct path waits 4 ms so the moving copy can cross it. The rack reports this fixed delay to the host, including at MIX 0. The analog filters and gain stages keep the crossing from being a perfect null.

## Inside the lines

- **DRIVE DB** sets the input to the saturating charge cells. **BIAS** reduces headroom on one half-cycle. Change its sign to change which half clips first.
- **LOSS** reduces transfer efficiency on each of 1,024 stages. **LEAK** reduces charge with actual time in storage, so slow clocks lose more level. A small residual clock component passes only when the sample rate can represent it.
- **COMPAND** offers Off, Tracked and Loose. Tracked carries the inverse input gain alongside each packet of charge. Loose blends in a slower output detector for audible gain recovery.

The [processor](arc_flange.zig) uses two [clocked bucket lines](../../bucket.zig), each with 512 two-phase cells, and separate input and reconstruction filters. It accepts 8–384 kHz. Component losses, bias and detector times are design estimates. The inline tests cover timing, routing, charge history, leakage, polarity and dry-path compensation.

[Presets](Presets/) · [80s FX](../README.md) · [Rack panels](../../../../Docs/EffectPanels.md#80s-fx)

[Listening study · Timing across the dry reference](Research/dry-crossing/README.md)
