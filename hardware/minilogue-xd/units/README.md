# minilogue xd oscillator slot guide

[Open the offline listening guide](../../../Docs/Widgets/Minilogue%20xd.html) in your browser and tap each voice to compare the starting sounds. The samples come from the packaged oscillators in an ARM emulator.

Use this order when starting with Waves in **USER 1** and the other slots empty. Keep **USER 16** available for a new idea. On an existing instrument, check the names in **USR → TYPE** before playing. The [installation guide](../README.md) explains how to back up the synth, place files in specific slots or use the first free slot.

Each oscillator name links to its loadable file. The six **PROGRAM EDIT → MULTI ENGINE** controls appear in order. All starting values are percentages, including controls such as Ratio and Root. A saved program can recall different settings.

| USER | Oscillator | SHAPE | SHIFT + SHAPE | Controls 1–3 | Controls 4–6 |
| --- | --- | --- | --- | --- | --- |
| 1 | Waves | Factory | Factory | Keep existing | Keep existing |
| 2 | [Tide Pool](../Symbiosis.mnlgxdunit) | Saw / pulse | Pulse width | Detune 23%, Solo 0%, Sub 0% | Ring 0%, Dark 0%, Swell 0% |
| 3 | [Glass Reed](Glass%20Reed.mnlgxdunit) | Bite | Edge | Ratio 14%, Fall 41%, Detune 0% | Hold 7%, Octave 0%, Pure 0% |
| 4 | [Starlings](Starlings.mnlgxdunit) | Spread | Air | Floor 35%, Air band 50%, Center 19% | Sub 0%, Motion 8%, Shade 5% |
| 5 | [Firefly](Firefly.mnlgxdunit) | Folds | Bend | Ratio 33%, Glow 34%, Strike 33% | Hold 8%, Pure 5%, Shade 12% |
| 6 | [Spider Silk](Spider%20Silk.mnlgxdunit) | Position | Pick noise | Hold 91%, Bright 58%, Pick 42% | Felt 20%, Low cut 0%, Body 15% |
| 7 | [Basalt](Basalt.mnlgxdunit) | Mallet | Damping | Rings 33%, Metal 30%, Hard 38% | Grain 41%, Overtones 60%, Drive 22% |
| 8 | [Swift](Swift.mnlgxdunit) | Sweep | Fall | Start 7%, Reverse 0%, Body 6% | Sub 0%, Heat 0%, Shade 0% |
| 9 | [Barrow](Barrow.mnlgxdunit) | Below | Round | Second 9%, Third 18%, Fourth 36% | Detune 0%, Tilt 50%, Heat 0% |
| 10 | [Boulder](Boulder.mnlgxdunit) | Knock | Sub | Deep 43%, Bend 52%, Snap 60% | Length 52%, Click 25%, Drive 21% |
| 11 | [Clay Pot](Clay%20Pot.mnlgxdunit) | Rim FM | Rim tune | Root 61%, Bend 25%, Hold 12% | Fall 56%, Tail 54%, Rim 50% |
| 12 | [Aspen Grove](Aspen%20Grove.mnlgxdunit) | Spectrum | Glass | Brightness 40%, Even 75%, Stretch 10% | Comb 15%, Bloom 14%, Shimmer 12% |
| 13 | [Lark](Lark.mnlgxdunit) | Vowel | Voice | Body 30%, Focus 38%, Breath 12% | Halo 20%, Press 30%, Vibrato 19% |
| 14 | [Katydid](Katydid.mnlgxdunit) | Formant | Glide | Key Track 25%, Cycles 38%, Scatter 4% | Second 23%, Rich 15%, Strike 15% |
| 15 | [Z1 Chip](Z1%20Chip.mnlgxdunit) | Wave | Clock | Duty 27%, Bits 42%, Noise 6% | Fold 10%, Heat 32%, Sub 22% |
| 16 | Free | — | — | — | — |

## Playing tips and source files

The first ten voices adapt the [Symbiosis Protein library](../../../src/protein/library.zig). The last four draw on native Symbiosis synth engines. Each voice includes a link to its xd implementation.

### 2 · Tide Pool

Hold a chord with SHAPE around 40% and SHIFT + SHAPE centered. Turn SHAPE toward pulse, then sweep the width slowly for a hollow, moving tone.

[xd source](../osc.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 3 · Glass Reed

Play separated notes. Raise Bite and shorten Fall for a bright strike that settles to a sine. Turn up Hold to keep the edge during long notes.

[xd source](../bank/glass.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 4 · Starlings

Hold two notes an octave apart and bring up Spread. Raise Air for a wind sound that follows the keyboard, then use Center to bring the pitch into focus.

[xd source](../bank/starlings.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 5 · Firefly

Play short notes with little Hold. Increase Folds until the attack gets bright, then turn up Glow to hear it darken more slowly.

[xd source](../bank/firefly.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 6 · Spider Silk

Pick out low notes and move Position while repeating a note. Raise Hold for a longer ring, then add Felt to soften the pick attack.

[xd source](../bank/spider.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 7 · Basalt

Strike middle C and sweep Metal from wood toward a bell. Lower Mallet and Damping to reveal the upper partials. Raise Rings to let them linger.

[xd source](../bank/basalt.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 8 · Swift

Use short bass notes and a wide Sweep. Move Reverse from 0 to 100% to turn a falling sync sweep into a rising one. Adjust Fall to fit the rhythm.

[xd source](../bank/swift.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 9 · Barrow

Start an octave above your usual bass range. Turn up Below to hear the three divided pitches. Turn Round toward the right for a smoother low end.

[xd source](../bank/barrow.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 10 · Boulder

Play around middle C for a low kick. The pitch tracks a quarter of each keyboard interval. Shorten Length, add Knock for definition and bring in Sub gradually.

[xd source](../bank/boulder.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 11 · Clay Pot

Play a few neighboring keys. Raise Hold for a more pronounced bend, then use Rim tune to shift the higher pitch and Rim FM for a harder strike.

[xd source](../bank/clay.zig) · [Desktop Protein](../../../src/protein/library.zig)

### 12 · Aspen Grove

Hold a chord. Start with Glass low and move Spectrum from a harmonic series toward organ drawbars. Add Bloom to hear higher partials fade in after the root.

[xd source](../bank/aspen.zig) · [Desktop additive.zig](../../../src/synth/additive.zig)

### 13 · Lark

Hold a single note and move Vowel slowly through oo, oh, ah, eh and ee. Add Breath and a little Vibrato. Voice moves the resonances together.

[xd source](../bank/lark.zig) · [Desktop choir.zig](../../../src/synth/choir.zig)

### 14 · Katydid

On a sustained low note, move Formant for changing vowel colors. Turn up Glide for a sweep inside each pulse, then introduce Scatter for slight variation.

[xd source](../bank/katydid.zig) · [Desktop pulsar.zig](../../../src/synth/pulsar.zig)

### 15 · Z1 Chip

Sweep Wave from pulse through stepped triangle to staircase saw. Turn Clock up to slow the digital updates and lower Bits to make the steps coarser.

[xd source](../bank/chip.zig) · [Desktop chip.zig](../../../src/synth/chip.zig)
