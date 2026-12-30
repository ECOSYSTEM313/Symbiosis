# Drum modules

How the drum modules of 2026-12-30 work: eleven voices, a step sequencer, a drum machine made of them, and one more model for Wolf 16. For everyone who wants to build on them. How to play them stands in the [README](../README.md#drum-circuits), and every knob in the [device reference](DEVICE_REFERENCE.md). The older drums and the 48 pads are in [DRUM_CANYON.md](DRUM_CANYON.md).

Everything here was written new in Zig. Published circuits, chip descriptions and ideas were used, but no code, panels or product names. **Nobody has compared any of it with the original hardware, or tuned it by ear.** The tests check that a voice sounds, stays within bounds, ends, and has its pitch.

![Eight of the new voices in their housings, and the drum machine Barnyard](../src/app/assets/drums.png)

## What there is

| Module | Circuit | File in [src/drums](../src/drums) |
| --- | --- | --- |
| Hammerhead K24 | Three bass drums: a struck network, a bent triangle, a tight sweep | [hammerhead.zig](../src/drums/hammerhead.zig) |
| Cowbird K25 | Bell of two pulses, rim shot, two-tone snare | [hammerhead.zig](../src/drums/hammerhead.zig) |
| Razorbill K26 | Two sines through zero, then a folder | [razorbill.zig](../src/drums/razorbill.zig) |
| Hailstone K27 | Triangle, noise and click in front of a swept four-pole filter | [pads.zig](../src/drums/pads.zig) |
| Starfall K28 | Disco tom with a slow oscillator that reaches 2 kHz | [pads.zig](../src/drums/pads.zig) |
| Taiga K29 | Saw through two amplifiers that are too slow | [pads.zig](../src/drums/pads.zig) |
| Gale K30 | Tone with noise in its pitch | [pads.zig](../src/drums/pads.zig) |
| Cinder K31 | Tube with too little voltage | [pads.zig](../src/drums/pads.zig) |
| Boar K35 | Six oscillators added up and folded | [boar.zig](../src/drums/boar.zig) |
| Mantis K32 | Four operators of an FM chip, in whole numbers | [mantis.zig](../src/drums/mantis.zig) |
| Locust K33 | Cymbals made from the phase bits of such a chip | [mantis.zig](../src/drums/mantis.zig) |
| Coyote K34 | Skin as a loop with all-pass filters | [coyote.zig](../src/drums/coyote.zig) |
| Millipede | Drum sequencer, 8 rows of 16 steps, 4 patterns | [works.zig](../src/rack/works.zig) |
| Barnyard | Premade drum machine | [premade.zig](../src/app/premade.zig) |
| Snap 8 | Model of Wolf 16 | [wolf16.zig](../src/drums/wolf16.zig) |

## One way of working

A drum module should be clear to anyone who has patched one before. New ones keep to this order.

**Jacks,** from left to right: `Notes`, `Gate`, `Velo`, `Pitch`, and `Out` at the right.

- `Notes` is the cable of a track or a sequencer. `KEY` picks one key of it.
- `Gate` strikes when it rises. If nothing is in `Velo`, the height of the gate is the force. This way one cable from Millipede carries hit and accent.
- `Pitch` is one unit per octave and is added to the knob. `KEYS` on `Follow` also lets the notes play melodies.
- On a pad of Drum Canyon, both are off. There the key chooses the pad.

**Knobs,** in reading order: kind of sound, `PITCH`, `SWEEP`, `FALL MS`, `DECAY MS`, what is special about this drum, `LEVEL`, `KEYS`, `KEY`. The shared ones are made in [strike.zig](../src/drums/strike.zig), so that they have the same names, units and curves.

- `SWEEP` is in octaves and `FALL MS` is how long the pitch falls.
- `DECAY MS` is the time to -60 dB.

**Housings.** Each new module begins in a [skin](VINTAGE_GUI_SYSTEM.md#housings) that suits its age, with knobs of that time. **SKIN** replaces it.

## The circuits

Here `f` is the pitch, `s` SWEEP, `e(t)` an envelope from 1 to 0, and `v` the velocity from 0 to 1. The pitch falls in octaves:

```text
f(t) = f · 2^(s · e(t) · (0.55 + 0.45 v))
```

So hard hits begin higher. Hammerhead and the five pads do this. Razorbill and Mantis fall by the same amount at any velocity.

### Hammerhead

- **Struck.** A bridged-T network does not oscillate. A pulse of 1 ms makes it ring, and the ringing is a pointer that turns and shrinks: `z ← z · e^(iω)`, times a decay. For `HOLD MS` the network is tuned higher, and then it falls, which gives the drop at the start. The published model of the best-known circuit of this kind also covers the leakage that lets the pitch sigh later on ([Werner, Abel and Smith](https://dafx14.fau.de/papers/dafx14_kurt_james_werner_a_physically_informed,_ci.pdf)). Ours leaves that out: `SWEEP` and `FALL MS` do it by hand.
- **Bent.** A triangle that stays at its highest pitch for `HOLD MS` and only then falls. Diodes round its tips, `1.2 · sat(1.35 x + 0.08)`, so it is nearly a sine with a little of the even overtones.
- **Tight.** The pitch falls along a squared straight line, `(1 - t / 1.6 T)²`. It arrives and stays, where an exponential fall never quite does. `CLICK` starts the sine up to a quarter of a turn later.

### Cowbird

- **Bell.** Two pulses at 540 and 800 Hz go through one band-pass between their overtones. The envelope has a loud part of 30 ms and a tail. The two pitches are those usually given for the classic circuit ([Werner, Abel and Smith](https://ccrma.stanford.edu/papers/more-cowbell-physically-informed-circuit-bendable-digital-model-of-tr-808-cowbell)).
- **Rim.** Two networks at 460 and 1660 Hz that ring for 55 and 35 ms, with the pulse beside them.
- **Snare.** Two tones of the shell at 185 and 330 Hz, and high-passed noise for the wires.

`SPREAD` moves the second tone away from the first.

### Razorbill

```text
through zero:  φ' = f + I · fm · sin(φm)
phase:         y  = sin(φ + I · sin(φm))
folder:        y  = sin(π/2 · (x · (1 + F) + lean))
```

Frequency is moved in hertz and may become negative, and then the wave runs backward. So the middle of the pitch stays where it is. Moved in octaves, it would rise. The index is limited so that the outer tones stay below the end of the rate. Everything runs at twice the rate.

### Boar

Six oscillators added up and then folded. `SPREAD` moves them from the overtones of a string to places with no common pitch, `SHAPE` turns all six from sine over triangle and saw to square, a short burst of noise is the stick, and `FOLD` turns what is loud back on itself. `SWEEP` and `FALL` bend the pitch at the start. It runs at twice the rate, as folding makes high tones.

### Hailstone, Starfall, Taiga, Gale and Cinder

They share a tone that falls, a noise and an envelope. Each has one thing of its own:

- **Hailstone:** one filter of four poles after everything, whose corner falls with the hit. `F SWEEP` can also open it.
- **Starfall:** the slow oscillator goes from 0.1 Hz to 2 kHz. It moves the pitch by up to two octaves either way and, with `RING`, the loudness.
- **Taiga:** the filter is two uncompensated operational amplifiers that are used as integrators. They cannot follow fast changes, so loud sounds and a high `HOWL` tear. It is the filter Zorya F51, at twice the rate.
- **Gale:** noise moves the frequency, again through zero. `WIND HZ` is how fast the wind changes. Slow wind rattles, fast wind hisses.
- **Cinder:** a tube whose voltage sinks while it is loud and comes back over `BACK MS`. That voltage sets the room for the sound, the place on the curve and part of the pitch. `CHAOS` makes every hit a little different.

### Mantis and Locust

The chips had no multiplier. They added logarithms:

```text
level = logsin[phase] + envelope        y = exp[level]
```

- The phase has 10 bits, the result 13 with its sign, and the clock runs at 53,267 Hz. The tables are computed at build time from their formulas.
- `WAVE` offers eight waves, all cut out of the sine.
- `OUTPUT` has three: **9 bit** with the step around zero that is known from one console, 12 bit, and clean. That the converter has nine bits is a finding of the community and not a figure of the maker ([notes](https://consolemods.org/wiki/Genesis:Audio_Chip_Notes), [overview](https://en.wikipedia.org/wiki/Yamaha_YM2612)).
- The eight sounds of Mantis are our own settings of four operators.

Locust takes three bits each from the phases of two tones, joins them with gates and makes a third phase of the result. A shift register of 23 bits with the taps 23 and 14 adds noise. The combination is described in the [discussion of the rhythm part](https://www.vogons.org/viewtopic.php?p=597310). How the original shares its time between hat and cymbal is not certain, so Locust does not claim to be exact.

### Coyote

```text
x → + → delay → 4 × all-pass → loss → gain → back to +
```

In a string, all overtones go round equally fast. The four all-pass filters `(a + z⁻¹) / (1 + a z⁻¹)` hold low tones back longer, so the overtones spread as on a stiff bar. The corner follows the pitch. In hertz, it would hardly reach the tones that one hears. The delay is shortened by what the filters take, so the lowest tone stays in tune. While the skin moves far, the delay is shorter, and a hard hit begins higher.

This is one line and not a membrane: a real skin has its overtones at 1, 1.59, 2.14 and 2.30 times the lowest. Bullfrog K14 and Drumskin K23 compute those.

### Snap 8

The model for short, hard drum sounds of early eight-bit machines. **DRIVE** comes first, then a clock of 26 kHz, then eight bits after the µ-law, then a held output, and last a filter of four poles:

```text
code = sign(x) · ln(1 + 255 |x|) / ln 256
```

Quiet sounds keep fine steps, and loud ones get coarse ones. **BITS** makes the code coarser down to four bits, and **CRUSH** slows the clock. [Such machines are said](https://wikipedia.com/wiki/LinnDrum) to have run between 28 and 35 kHz, with [a companding converter](https://synth-diy.org/pipermail/synth-diy/2018-May/159990.html). 26 kHz and the filter are our choice. Early 8 has the same kind of code already, but no clock of its own, no drive and a milder filter.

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
| Through-zero FM with a folder | Razorbill |
| Triangle kick with a hold, digital kick with a squared fall | Hammerhead |
| Percussion of phase modulation | Razorbill on **Phase**, Mantis |
| Cowbell, rim shot, two-tone snare | Cowbird |
| Six-oscillator hat | Dust Hat K20 had it |
| Clap of several bursts | Clap K04 had it |
| Electronic tom with one swept filter | Hailstone |
| Disco drum with a fast LFO | Starfall |
| Soviet drum and its filter | Taiga |
| Noise-modulated tone | Gale |
| Starved tube | Cinder |
| Four-operator chip drums and rhythm part | Mantis, Locust |
| Skin with dispersion | Coyote |
| Skin of sixteen modes | Bullfrog K14 and Drumskin K23 had it |
| Low-pass gate | Lumen E19 and Moonflower had it. Moonflower is a module of its own |
| Companding sampler | Snap 8 in Wolf 16, beside Early 8 |
| Step sequencer | Millipede, `steps` |

## What we did differently from the pasted code

The code in the notes was not used. These points would come back if someone tried again:

- **Clicks when a drum is struck again.** Setting phase and envelope back cuts the old sound off. Every voice here except Coyote keeps a short tail of the last hit. Coyote goes on ringing, as a skin does.
- **Bare squares and saws** fold back into the audible range. Ours have rounded jumps, and folders and FM run at twice the rate.
- **Falls that were counted in frames** change with the sample rate. Ours are in seconds.
- **Constant offsets.** Lopsided saturation leaves a steady voltage behind. A slow high-pass takes it away.
- **The rhythm formula** in the notes was cut off in the middle.
- Some of it does not compile: Zig 0.17 has no `**` for repeating.

## What it costs

Each voice takes 0.11 to 0.79 % of one core of an M-series Mac at 48 kHz. At a velocity of 0.8, most peak between 0.48 and 0.64.

## What is left

1. **Listen.** The starting values of all knobs, and the eight sounds of Mantis, need ears.
2. The later sigh in pitch of the struck network, as in the paper above.
3. Hits that repeat within a step, and a chance for each step, in Millipede. The older pattern editor of the drum track has both.
4. Rows of different lengths.
5. Housings for the vintage filters F41 to F54.
