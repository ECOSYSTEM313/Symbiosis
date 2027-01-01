# S5.2 Spectral Workstation

[S5.3 Color](S5%20Color.md) adds a sixth page and 16 controls. The original 140 settings keep their addresses.

Double-click [Open S5 Workstation.command](../Open%20S5%20Workstation.command). Select the CL1 Morph track. Connect a MIDI keyboard or press **M** to enable the computer keyboard before expanding. Open the rack and click **S5 / EXPAND**. The starter has no clips. **Play** runs the transport. Use **Save As** to keep the original starter.

![Prismatic oscillator layers and performance controls](../Preview/S5-Workstation.png)

## Play Prismatic

1. Hold a low note. On **Perform**, move **MORPH** between the scene colors. A and B above the tabs are oscillator layers. Each scene supplies settings for both layers.
2. Drag through the mint A grid from the top left toward the lower right. The left edge controls the fundamental. The right edge controls harmonic 32. A fast stroke fills the gaps. The center line gives the original gain, the top gives +18 dB and the bottom mutes that partial. Double-click one bar to reset it or press **Flat** to reset this layer. Undo restores a stroke.
3. Turn **WAVE** up to hear more B. Draw a few peaks on the orange grid. Look at the waveform above it while you edit. Tame both layers together with **Tilt** on **Tone + FX**.
4. Open **Mod Matrix**. In Prismatic, Sine moves cutoff, Triangle moves detune, Pluck pushes body and Pressure adds drive. Click either half of a selector to step through the choices. Drag depth through zero to reverse a route. A depth of zero disables it. Try Velocity in place of Pressure on a keyboard without aftertouch.
5. Press **Escape** to return to the rack. The arrows page through the settings, including individual harmonic values. Save the project or save a CL1 Morph preset to recall the sound.

The grids show gain offsets. The waveforms show a normalized cycle for each source at a fixed 110 Hz, before mixing, sync, filter, envelopes and effects. A gain boost cannot create a missing harmonic. Higher notes have fewer available harmonics. Sub, pulse and noise can still sound with all 32 gains down. These displays follow the patch settings and do not monitor audio.

![Four assignable modulation routes](../Preview/S5-Matrix.png)

## Local install

From the Symbiosis checkout, run the following commands to rebuild the preview and install missing presets.

```sh
CL1/Tools/zig build install -p zig-out/cl1-s5-studio
CL1/Tools/install_presets.sh
```

The starter carries its own settings. The preset browser copy is **CL1 Morph → CL1 → S5 Prismatic**. Older projects open with neutral harmonic trims and zero extra depth. Keep a copy before opening a new project in an older build that lacks these controls. See [S5 Studio](S5%20Studio.md) for the shared bands, envelope, expression and optional offline WAV analysis. All synthesis runs on the CPU with existing weights. The instrument collects no session data and does no training.
