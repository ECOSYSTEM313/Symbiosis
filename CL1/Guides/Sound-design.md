# S5 Morph · pre-training prototype

Open [S5.html](../Preview/S5.html) locally in Chrome. Pick **S5 · Amber**, hold a note and press **Store A**. Select **S5 · Cedar**, press **Store B** and slide **Explore**. Increase String and reduce Damping for a brighter pick. Try Alloy in B for metallic partials. Space stops playback. MIDI access is optional.

[S5-A3.wav](../Preview/S5-A3.wav) contains six one-second tests at 48 kHz in stereo. They use the same A3 note, velocity, filter and gain. Listen in order for the reference, drift, unison, body, string and combined sound with inverted cutoff modulation. These are diagnostic signals, with no mastering or loudness matching.

## What runs

The frozen S4 controller supplies seven sets of phase-aligned harmonic coefficients. Two oscillators read its cached field. The synth interpolates instrument controls before rendering. No second network was trained for patch search. All the extra behavior comes from Zig DSP and control mappings. The model SHA-256 remains `04051276a99f9f387d153da37fdf16c2579f3bd05498a2ab8408e67f2e5191e4`.

| Stage | Implementation | What to try |
|---|---|---|
| S4.4 | Eight signed routes per patch. Sources are two LFOs, pluck and swell envelopes, velocity, pressure and four macros. Ten destinations cover the analog and physical controls. | Set pressure → cutoff to +45% and pluck → drive to −30%. |
| S4.5 | Saturated state-variable lowpass, slow pitch drift up to six cents and two side oscillators detuned by up to ±30 cents. Each side reuses the first twelve guarded harmonics of A. | Turn off chorus and echo, then compare zero and full Unison on headphones. |
| S4.6 | Three damped resonant modes plus an interpolated feedback string. A deterministic six-millisecond noise burst excites the pick. Grain sets the burst strength and mode spacing. | Use a fast attack, set String high and sweep Body. Use amp release to control the tail. |
| S4.7 | Store two complete browser snapshots and interpolate oscillator, envelope, effects, expression and matrix settings. The three native scenes share a continuous parameter layout. | Hold one key across the sweep. Save the current blend as JSON. |
| S5 | Six voices, stereo output, cached inference and fixed-size per-voice memory. The native rack exposes two scenes, morph, four macros and level. | Automate Morph from Amber to Alloy and lift Body in the last third. |

The two LFO rates follow 0.05 + 15x² Hz. Pluck decay is 10 ms to 2.01 s and swell rise is 10 ms to 3.01 s. Modulation runs every 64 voice samples. Depth sums are clamped and smoothed. Release and slot stealing end the physical voice. The 8,192-sample delay imposes a pitch floor near 23.4 Hz at 192 kHz. The saturation stages have no oversampling. Check high notes and aggressive drive before release.

In the browser, the output monitor level stays independent. Discrete switches and path choice change halfway, integer FM ratios round, and a route that changes source or target fades through zero. Exploring pauses motion. A and B are session memory. Saving writes the current patch and path. Older S4.1–4.3 files load with Character off. The waveform display shows the original A spectrum before filters and effects.

## Symbiosis

Search **CL1 Morph** in the instrument browser. Connect Notes and route stereo Out to a channel. Scene A and Scene B select Amber, Cedar or Alloy. Open, Drive, Body and String are the four macro amounts. The rack uses the host's generic panel. The matrix editor and arbitrary browser JSON import remain in the standalone prototype. The rack handles timed note events by MIDI lane. Per-member expression, repeated unisons on the same lane, alternate tunings and pedal integration still need host work.

The GUI belongs to Symbiosis. Use its device picture harness for the rack and keep the browser as the experimental editor. The two use one Zig scene bank. No web view or training service is embedded in a project.

