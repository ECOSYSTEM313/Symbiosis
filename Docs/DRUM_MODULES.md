# Drum modules

This chapter covers twelve circuit voices, Millipede, Barnyard and a converter model for Wolf 16. [The complete collection](../Instruments/Drums/README.md) includes the analog kit, the optical rhythm voice and four percussion engines from the macro oscillator. See the [implementation notes](../src/drums/README.md), [playing guide](GUIDE.md#drum-circuits) and [settings](DEVICE_REFERENCE.md#drum-synths).

These native Zig models draw on published circuit diagrams and component descriptions. Tests check pitch, signal level and note endings. **Listening tests and hardware comparisons remain open.**

![Eight of the new voices in their housings, and the drum machine Barnyard](../src/app/assets/drums.png)

## What there is

| Module | Circuit | File in [src/drums](../src/drums) |
| --- | --- | --- |
| Kick Trio X1 | Three bass drums: a struck network, a bent triangle, a tight sweep | [hammerhead.zig](../src/drums/hammerhead.zig) |
| Bell Rim X1 | Bell of two pulses, rim shot, two-tone snare | [hammerhead.zig](../src/drums/hammerhead.zig) |
| Fold FM E1 | Two sines through zero, then a folder | [razorbill.zig](../src/drums/razorbill.zig) |
| Sweep Tom X1 | Triangle, noise and click in front of a swept four-pole filter | [pads.zig](../src/drums/pads.zig) |
| Disco Tom X2 | Disco tom with a slow oscillator that reaches 2 kHz | [pads.zig](../src/drums/pads.zig) |
| Resonant X1 | Saw through two amplifiers that are too slow | [pads.zig](../src/drums/pads.zig) |
| Noise Drum X1 | Tone with noise in its pitch | [pads.zig](../src/drums/pads.zig) |
| Tube Drum X1 | Tube with too little voltage | [pads.zig](../src/drums/pads.zig) |
| Metal Fold X2 | Six oscillators added up and folded | [boar.zig](../src/drums/boar.zig) |
| Chip FM E3 | Four operators of an FM chip, in whole numbers | [mantis.zig](../src/drums/mantis.zig) |
| Chip Metal E1 | Cymbals made from the phase bits of such a chip | [mantis.zig](../src/drums/mantis.zig) |
| String Drum P3 | Skin as a loop with all-pass filters | [coyote.zig](../src/drums/coyote.zig) |
| Millipede | Drum sequencer, 8 rows of 16 steps, 4 patterns | [works.zig](../src/rack/works.zig) |
| Barnyard | Premade drum machine | [premade.zig](../src/app/premade.zig) |
| Snap 8 | Model of Wolf 16 | [wolf16.zig](../src/drums/wolf16.zig) |

## One way of working

A drum module should be clear to anyone who has patched one before. New ones keep to this order.

**Jacks,** from left to right: `Notes`, `Gate`, `Velo`, `Pitch`, and `Out` at the right.

- `Notes` is the cable of a track or a sequencer. `KEY` picks one key of it.
- `Gate` strikes when it rises. If nothing is in `Velo`, the height of the gate is the force. This way one cable from Millipede carries hit and accent.
- `Pitch` is one unit per octave and is added to the knob. `KEYS` on `Follow` also lets the notes play melodies.
- On a pad of Drum Station, both are off. There the key chooses the pad.

**Knobs,** in reading order: kind of sound, `PITCH`, `SWEEP`, `FALL MS`, `DECAY MS`, what is special about this drum, `LEVEL`, `KEYS`, `KEY`. The shared ones are made in [strike.zig](../src/drums/strike.zig), so that they have the same names, units and curves.

- `SWEEP` is in octaves and `FALL MS` is how long the pitch falls.
- `DECAY MS` is the time to -60 dB.

**Housings.** Each new module begins in a [skin](VINTAGE_GUI_SYSTEM.md#housings) that suits its age, with knobs of that time. **SKIN** replaces it.

## The circuits

Here `f` is the pitch, `s` SWEEP, `e(t)` an envelope from 1 to 0, and `v` the velocity from 0 to 1. The pitch falls in octaves:

```text
f(t) = f · 2^(s · e(t) · (0.55 + 0.45 v))
```

So hard hits begin higher. Kick Trio X1 and the five pads do this. Fold FM E1 and Chip FM E3 fall by the same amount at any velocity.

### Kick Trio X1

- **Struck.** A bridged-T network does not oscillate. A pulse of 1 ms makes it ring, and the ringing is a pointer that turns and shrinks: `z ← z · e^(iω)`, times a decay. For `HOLD MS` the network is tuned higher, and then it falls, which gives the drop at the start. A published model also accounts for leakage that lowers the pitch later in the decay ([Werner, Abel and Smith](https://dafx14.fau.de/papers/dafx14_kurt_james_werner_a_physically_informed,_ci.pdf)). For manual control of the pitch drop, use `SWEEP` and `FALL MS` together.
- **Bent.** A triangle that stays at its highest pitch for `HOLD MS` and only then falls. Diodes round its tips, `1.2 · sat(1.35 x + 0.08)`, so it is nearly a sine with a little of the even overtones.
- **Tight.** The pitch falls along a squared straight line, `(1 - t / 1.6 T)²`. It arrives and stays, where an exponential fall never quite does. `CLICK` starts the sine up to a quarter of a turn later.

### Bell Rim X1

- **Bell.** Two pulses at 540 and 800 Hz go through one band-pass between their overtones. The envelope has a loud part of 30 ms and a tail. The two frequencies follow a published circuit analysis ([Werner, Abel and Smith](https://ccrma.stanford.edu/papers/more-cowbell-physically-informed-circuit-bendable-digital-model-of-tr-808-cowbell)).
- **Rim.** Two networks at 460 and 1660 Hz that ring for 55 and 35 ms, with the pulse beside them.
- **Snare.** Two tones of the shell at 185 and 330 Hz, and high-passed noise for the wires.

`SPREAD` moves the second tone away from the first.

### Fold FM E1

```text
through zero:  φ' = f + I · fm · sin(φm)
phase:         y  = sin(φ + I · sin(φm))
folder:        y  = sin(π/2 · (x · (1 + F) + lean))
```

Frequency is moved in hertz and may become negative, and then the wave runs backward. So the middle of the pitch stays where it is. Moved in octaves, it would rise. The index is limited so that the outer tones stay below the end of the rate. Everything runs at twice the rate.

### Metal Fold X2

Six oscillators added up and then folded. `SPREAD` moves them from the overtones of a string to places with no common pitch, `SHAPE` turns all six from sine over triangle and saw to square, a short burst of noise is the stick, and `FOLD` turns what is loud back on itself. `SWEEP` and `FALL` bend the pitch at the start. It runs at twice the rate, as folding makes high tones.

### Sweep Tom X1, Disco Tom X2, Resonant X1, Noise Drum X1 and Tube Drum X1

They share a tone that falls, a noise and an envelope. Each has one thing of its own:

- **Sweep Tom X1:** one filter of four poles after everything, whose corner falls with the hit. `F SWEEP` can also open it.
- **Disco Tom X2:** the slow oscillator goes from 0.1 Hz to 2 kHz. It moves the pitch by up to two octaves either way and, with `RING`, the loudness.
- **Resonant X1:** the filter is two uncompensated operational amplifiers that are used as integrators. They cannot follow fast changes, so loud sounds and a high `HOWL` tear. It is the filter Zorya F51, at twice the rate.
- **Noise Drum X1:** noise moves the frequency, again through zero. `WIND HZ` is how fast the wind changes. Slow wind rattles, fast wind hisses.
- **Tube Drum X1:** a tube whose voltage sinks while it is loud and comes back over `BACK MS`. That voltage sets the room for the sound, the place on the curve and part of the pitch. `CHAOS` makes every hit a little different.

### Chip FM E3 and Chip Metal E1

The FM engine controls level by adding the logarithm of the envelope to the log-sine lookup.

```text
level = logsin[phase] + envelope        y = exp[level]
```

- The phase has 10 bits, the result 13 with its sign, and the clock runs at 53,267 Hz. The tables are computed at build time from their formulas.
- `WAVE` offers eight waves, all cut out of the sine.
- `OUTPUT` has three: **9 bit** with a step near zero, 12 bit, and clean. The nine-bit setting follows community measurements ([notes](https://consolemods.org/wiki/Genesis:Audio_Chip_Notes), [overview](https://en.wikipedia.org/wiki/Yamaha_YM2612)).
- The eight sounds of Chip FM E3 are our own settings of four operators.

Chip Metal E1 takes three bits each from the phases of two tones, joins them with gates and makes a third phase of the result. A shift register of 23 bits with the taps 23 and 14 adds noise. The combination is described in the [discussion of the rhythm part](https://www.vogons.org/viewtopic.php?p=597310). The timing shared by the hat and cymbal remains an approximation.

### String Drum P3

```text
x → + → delay → 4 × all-pass → loss → gain → back to +
```

In a string, all overtones go round equally fast. The four all-pass filters `(a + z⁻¹) / (1 + a z⁻¹)` hold low tones back longer, so the overtones spread as on a stiff bar. The corner follows the pitch. In hertz, it would hardly reach the tones that one hears. The delay is shortened by what the filters take, so the lowest tone stays in tune. While the skin moves far, the delay is shorter, and a hard hit begins higher.

This is one line and not a membrane: a real skin has its overtones at 1, 1.59, 2.14 and 2.30 times the lowest. Membrane P2 and Skin Drum P1 compute those.

### Snap 8

The model for short, hard drum sounds of early eight-bit machines. **DRIVE** comes first, then a clock of 26 kHz, then eight bits after the µ-law, then a held output, and last a filter of four poles:

```text
code = sign(x) · ln(1 + 255 |x|) / ln 256
```

Quiet sounds keep fine steps, and loud ones get coarse ones. **BITS** makes the code coarser down to four bits, and **CRUSH** slows the clock. [Published clock estimates](https://wikipedia.com/wiki/LinnDrum) range from 28 to 35 kHz for this type of [companding converter](https://synth-diy.org/pipermail/synth-diy/2018-May/159990.html). Snap 8 uses a 26 kHz clock and a separate output filter. Early 8 has the same kind of code already, but no clock of its own, no drive and a milder filter.

## Millipede

Eight rows of sixteen steps, and four patterns. A step is empty, a hit or a loud hit.

- **SYNC** follows the song in the usual note values, or runs free at **RATE HZ**. A cable in `Clock` takes over, one step for each rise. `Reset` goes back to the first step.
- **CHAIN** plays the chosen pattern only, a pair, or A to D in turn.
- Row 1 to 8 have a gate each, whose height is the force. `Notes` carries all rows, on the usual drum keys or on 36 to 43 for the pads. `Accent` is a gate for loud hits.
- **SWING**, **LENGTH**, **ACCENT** and **CHANCE** apply to all rows.

The patterns are ordinary settings of the module. They are saved with the song, and undo works.

For Proteins there is `steps(gate, one, two, three, four)`: a row of sixteen steps as four numbers with a digit for each step, where 0 rests, 1 plays and 2 is loud. **Footprints** in the lab begins with it.

## Where each idea went

| Idea in the notes | Result |
| --- | --- |
| Through-zero FM with a folder | Fold FM E1 |
| Triangle kick with a hold, digital kick with a squared fall | Kick Trio X1 |
| Percussion of phase modulation | Fold FM E1 on **Phase**, Chip FM E3 |
| Cowbell, rim shot, two-tone snare | Bell Rim X1 |
| Six-oscillator hat | Analog Hat X1 had it |
| Clap of several bursts | Analog Clap X1 had it |
| Electronic tom with one swept filter | Sweep Tom X1 |
| Disco drum with a fast LFO | Disco Tom X2 |
| Saw drum with a slew-limited filter | Resonant X1 |
| Noise-modulated tone | Noise Drum X1 |
| Starved tube | Tube Drum X1 |
| Four-operator chip drums and rhythm part | Chip FM E3, Chip Metal E1 |
| Skin with dispersion | String Drum P3 |
| Skin of sixteen modes | Membrane P2 and Skin Drum P1 had it |
| Low-pass gate | Lumen E19 and Moonflower had it. Moonflower is a module of its own |
| Companding sampler | Snap 8 in Wolf 16, beside Early 8 |
| Step sequencer | Millipede, `steps` |

## What we did differently from the pasted code

The code in the notes was not used. These points would come back if someone tried again:

- **Clicks when a drum is struck again.** Setting phase and envelope back cuts the old sound off. Every voice here except String Drum P3 keeps a short tail of the last hit. String Drum P3 goes on ringing, as a skin does.
- **Bare squares and saws** fold back into the audible range. Ours have rounded jumps, and folders and FM run at twice the rate.
- **Falls that were counted in frames** change with the sample rate. Ours are in seconds.
- **Constant offsets.** Lopsided saturation leaves a steady voltage behind. A slow high-pass takes it away.
- **The rhythm formula** in the notes was cut off in the middle.
- Some of it does not compile: Zig 0.17 has no `**` for repeating.

## What it costs

Each voice takes 0.11 to 0.79 % of one core of an M-series Mac at 48 kHz. At a velocity of 0.8, most peak between 0.48 and 0.64.

## What is left

1. **Listen.** The starting values of all knobs, and the eight sounds of Chip FM E3, need ears.
2. The later sigh in pitch of the struck network, as in the paper above.
3. Hits that repeat within a step, and a chance for each step, in Millipede. The older pattern editor of the drum track has both.
4. Rows of different lengths.
5. Housings for the vintage filters F41 to F54.
