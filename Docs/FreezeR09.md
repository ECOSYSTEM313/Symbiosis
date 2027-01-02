# Freeze R09 · Tuned spectral resonator

Put **Freeze R09** after a short, bright sound such as a rimshot or a plucked string. Choose **MIX 100**, **FREEZE Off**, **BLUR 0**, **ECHO 0** and **RESONATE 100** to hear the ringing alone. Start at **MIDI NOTE 57**, **RING MS 1200** and **DAMPING 35**. Lower **MIX** to 35 to bring the original attack back.

| Control | What you hear |
|---|---|
| **RESONATE** | Crossfades from the existing spectral effect to its tuned harmonics. Zero is the default. Returning to zero clears the resonator's stored tail. |
| **MIDI NOTE** | Sets the fundamental in semitones from 36 to 96. Try 57 for 220 Hz, 60 for middle C, or 69 for 440 Hz. Automate this knob to retune a ringing note. It does not receive MIDI note events. |
| **RING MS** | Time for the fundamental to fall by 60 dB after excitation stops, from 60 ms to 8 seconds. Long times build up gradually. |
| **DAMPING** | Higher values make upper harmonics quieter and shorter while preserving the fundamental's decay. |
| **MIX** | Blends the whole effect with the latency-aligned input. The original MIX automation stays at its existing address. |

For a sustained texture, raise **BLUR** or switch **FREEZE** on during a sound. The freeze and echo stages feed the resonator, so a held spectrum can keep exciting it indefinitely. Turn off **FREEZE** and lower **ECHO** and **BLUR** to hear the decay in isolation. The CV gate still controls freeze.

The stereo processor follows up to 32 harmonics below Nyquist. Each harmonic draws energy from nearby FFT bins, so a sound with little energy around the chosen notes may ring quietly. The pitch is independent of the bin spacing. The existing 2,048-frame latency stays the same (about 43 ms at 48 kHz).
