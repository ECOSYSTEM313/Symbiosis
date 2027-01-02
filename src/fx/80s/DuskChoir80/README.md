# Dusk Choir 80

[80s FX](../README.md) · [Rack panel](../../../../Docs/EffectPanels.md#dusk_choir80) · [Ensemble math and bench protocol](Study.md) · [Zig source](dusk_choir.zig)

Four stereo delay pairs give a sustained note several slightly different pitch movements. Short reflections add a sense of space.

## Try it on a string pad

Set **MODE** to Strings, **RATE HZ** to 0.36, **DEPTH** to 48%, **DELAY MS** to 19 and **MIX** to 40%. Hold a chord for 20 seconds. Raise **WANDER** from 0 to 65% and listen as the voices drift in and out of step.

## Controls

- **Glass** gives a shallow sweep. **Strings** increases the spread. **Cloud** puts the left and right sweeps half a cycle apart. **Rotor** runs all four pairs at 3.7 times the base rate before wander.
- **DELAY MS** sets the shortest base delay, from 4 to 65 ms. **DEPTH** sets travel around each base delay.
- **ROOM** blends in reflections 21–58 ms after the base delay. **TONE** rolls off wet treble. **WIDTH** adjusts the stereo image.
- **Depth CV** scales the panel depth. At 100% **CV AMT**, −1 stops the sweep excursion and +0.7 reaches the maximum multiplier of 1.7.

The reflections have no feedback tail. High rate and depth settings can produce pronounced vibrato.
