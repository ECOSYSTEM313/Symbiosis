# Ion P8

Ion P8 gives each note four independent cards. Each card has two oscillators, a local multimode filter, an ADSR envelope and a voltage-controlled amplifier. An eight-note chord can play **32 cards and 64 oscillators**. The two larger filters process the combined sound separately for each note.

![The Ion P8 main panel with eight active voices](Panel.png)

## First play

1. Open [Ion P8.symbiosis](Ion%20P8.symbiosis), press **Space** and listen to **Blue Current**. The short clip holds one eight-note chord. Stop playback to try your own notes. In a new project, select a MIDI track and load **Instruments → Ion P8**.
2. Click **ION P8 / EXPAND** in the rack. Click a key at the bottom, turn on **KEYS** for computer-keyboard input, or play a MIDI keyboard. The eight lamps track held notes. The voice count includes releases.
3. Tap the program name at the top to open the 16 factory programs. The arrows step through them. Select **Relay Four** and tap the same key four times to hear each pair in turn.
4. Open **CARDS**, raise **1B LEVEL**, set **TUNE** to +7 and turn **FOLLOW** on. Listen as you move **TUNE**. Turn **FOLLOW** off again to hear the fifth independently. The **RACK** button or **Esc** closes the panel.

## Hear the two layers

Open these three projects in order and press **Space** in each. They play the same A3 through the same filters with chorus, delay, reverb, noise and ring modulation off.

1. [Main only](Compare/01%20Main%20only.symbiosis) plays the four A oscillators.
2. [Expanders only](Compare/02%20Expanders%20only.symbiosis) plays the four B oscillators with their own tuning.
3. [Stacked](Compare/03%20Stacked.symbiosis) plays all eight. Open **CARDS** and adjust **1B FINE** to hear the beating change.

## Build a card from scratch

Start with **Bare Circuit**. Only the first primary saw is audible. Its two shared filter controls are still present, with the signal routed through the bypassed A slot.

- On **SYNTH**, use the waveform selectors for **1A** and **1B**. Drag the waveform displays to change shape. The upper controls tune and mix the main oscillator. Choose **Digital** to sweep an original 64-frame table, **Fold** for extra harmonics, or **Pulse** for pulse width.
- Open **CARDS**. Set **1B LEVEL** to 55 and **FINE** to +7 cents. Both oscillators now beat against each other. B tuning is relative to its A oscillator. B has its own phase, width, fine trim and drift. **FOLLOW** hard-syncs B to its partner.
- Set **LOCAL VCF** to **Morph**, lower **CUTOFF** to 900 Hz, raise **RES** to 45 and sweep **MORPH**. The two ends give low-pass and high-pass responses. Halfway between them is a notch. Select **Band** for band-pass.
- Set **VCA ENV** to 100 and shorten **DECAY** and **SUSTAIN**. Both oscillators on card 1 now fade together. Leave another card sustained for a separate body beneath the attack. **ENV** sets the signed depth of this same envelope on the card's cutoff. The main amp envelope sets the maximum duration of the note.
- Raise **VARIATION** to spread the component values between voices. Raise **DRIFT** for slow pitch movement over time. To hear the difference, set drift to zero and repeat one note, then hold a note and bring drift up.

![Four expander oscillators, local filters and card envelopes](Cards.png)

## Signal path and playing modes

Each pair flows through its local filter and VCA. The slider under the main oscillator strip routes that card to shared filter A, shared filter B, or both. The letters on **1A** and **1B** identify oscillator partners. The letters on **VCF A** and **VCF B** identify filter destinations.

| Setting | What happens |
| --- | --- |
| Poly | Each new key gets a complete four-card voice, up to the **VOICES** setting. The oldest held note gives way when all voices are busy. Releasing the newer note can recall a key still held. |
| Mono | One four-card voice retriggers for each key. |
| Legato | Overlapping keys change pitch while the current envelopes and motion continue. Use **GLIDE** for a continuous slide. |
| Unison | One key plays the chosen number of complete voices. **SPREAD** adds detuning and stereo width. |
| Rotate | Each new note selects the next pair, cycling through 1, 2, 3 and 4. Muted pairs can create rests. |
| Single sync | Primary oscillator 1 resets primaries 2, 3 and 4. |
| Pairs sync | Primary 1 resets 2, and 3 resets 4. **X-MOD** uses these same groups. With sync off, primary 1 can still cross-modulate the other three. |
| Parallel | The two filters receive their own mixes. The center **A/B** slider blends their outputs. |
| Series | Filter A also feeds B. Route the card fully to A and the output fully to B for a two-filter cascade. |

Choose OTA 24, Ladder, LP 12, HP 12, BP 12, Morph or Bypass in either shared filter. The plots show approximate responses at the panel settings. **CIRCUIT+FX** includes ring modulation, colored noise, drive, chorus, stereo cross-delay, reverb and bass/treble shelves. Delay time follows the song, up to a 16-second buffer.

## Motion and expression

**ENVELOPES** has four loopable delay, attack, hold, decay, sustain and release envelopes, in addition to the four local card ADSRs. Use the first two for amplitude and shared filter cutoff. Assign the auxiliary envelopes and five free or synced LFOs in **MATRIX**. The sample-and-hold LFO keeps a value for its entire cycle.

Try **Four Corners** and hold a note. The four **MOTION** lanes run at independent lengths and rates for each voice. Drag the bars to draw values. Switch to probabilities to set the chance of each step. A step makes its decision when it starts. Rotating a lane keeps values and probabilities together. Tap a lane heading to jump to its first route.

![Four Corners uses lanes of 8, 5, 7 and 11 steps to change filter cutoff, pan, oscillator shape and ring modulation](Motion.png)

The **MATRIX** has 64 routes, eight per page. Set a source, destination and signed depth. Try **Card 2 EG → C3 cut** for one card's envelope to move another's filter, or **Pressure → X1 level** to bring in the first expander as you press harder. **C** labels a local card filter and **X** labels an expander oscillator. The matrix also reads velocity, pitch tracking, wheel, MPE pressure, slide, timbre, two macros and external CV.

Patch into **Pitch** and **Cutoff** for octave offsets, or **X** and **Y** to drive the matrix. **Env** outputs the strongest amp envelope. **LFO** and **Motion** follow the first LFO and first motion lane of the latest sounding voice. Projects, undo and device presets preserve all 510 settings, including the last matrix slot and per-step probabilities.

## Design references

The oscillator grouping and key assignment draw on the [Korg Mono/Poly](https://www.korg.com/us/products/software/korg_imonopoly/index.php). The per-voice variation, paired filters and motion design draw on the [Korg multi/poly](https://www.korg.com/us/products/synthesizers/multipoly/). The expander uses the twin-oscillator and variable-filter approach described in [Oberheim's SEM lineage](https://oberheim.com/news/tom-oberheim-and-dave-smith-unveil-ob-6-analog-synthesizer/).

The DSP is an original Zig circuit approximation. It models independent oscillator timing, nonlinear stages, capacitor tolerances and charge curves. The audio circuit runs at twice the project sample rate. Modulators advance every 16 output frames. The models have not been calibrated against a physical reference unit.
