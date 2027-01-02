# Surround 5.1

Find **Surround 5.1** in the rack’s **Utilities** group. Patch an audio source to **In**. Put **AZIMUTH** at 0°, leave **INPUT** on Mono and turn **LFE** down. A centered sound should come from the center speaker alone.

## Wire six outputs

Use three **Audio out** modules with distinct **OUTPUT** pairs. Check your monitor controller’s channel order first. This example assumes L, R, C, LFE, Ls, Rs.

| Panner output | Audio out pair | First channel | Second channel |
| --- | --- | --- | --- |
| Front | 1/2 | Front left | Front right |
| C + LFE | 3/4 | Center | Low-frequency effects |
| Rear | 5/6 | Left surround | Right surround |

**Audio out** goes directly to the interface, bypassing the stereo master. Start with low monitor levels. Keep the main mix and headphone cues off these pairs while testing. The panner exposes six discrete channels in the rack. A normal stereo bounce captures only the stereo master.

## Move a sound

- **AZIMUTH** turns clockwise from the front. Front left and right sit at −30° and +30°, surrounds at −110° and +110°. Both ends of the knob meet directly behind you. Adjacent speakers crossfade with equal power.
- **INPUT** on Mono averages left and right into a single source. Stereo pans each side independently. **WIDTH** sets their angular separation. At 60° width and 0° azimuth, stereo passes straight to the front pair.
- **CENTER** at zero creates a phantom center across the front pair. At 100 it uses the physical center. **SPREAD** broadens each source toward an even distribution over the speakers. Leave headroom with **LEVEL** when correlated stereo sides converge.
- Patch a bipolar LFO to **Rotate** and set **CV DEG** to 110 for a sweep from left surround through the front to right surround. A negative amount reverses the direction. The jack reads the first CV voice every sample and limits it to ±1.
- **LFE** sends an independent copy of the mono sum through a 24 dB/octave low-pass. **LFE HZ** sets the −6 dB point from 40 to 120 Hz. The five main feeds stay full range. Leave the send at zero when the monitoring system handles bass management.
