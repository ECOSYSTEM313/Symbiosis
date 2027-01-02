# Research features: what from the paper list we can build

Written for: the owner and the developers who choose what to build next.

State on 31 December 2026. The list was pasted in as titles only, from someone's own knowledge, not a measured ranking. Nothing below has been read from the papers or run. Each verdict is a judgement from the title and what the paper is known for, and must be checked against the paper before code is written.

## 1. How the list is sorted

The project's rule is to **build native and ask before adding a dependency**. A neural model needs a runtime, weights, and a licence check, so every neural item is an owner decision. The verdicts are:

| Verdict | Meaning |
| --- | --- |
| **Covered** | We already have a feature for it. See the existing document. |
| **Prototype now** | Signal processing with no trained weights. Can be built in Zig with tests. |
| **Ask first** | Needs a trained model or a neural runtime. Needs the owner's approval for weights, licence and dependency. |
| **Out of scope** | Large generation or speech systems that do not fit the instrument. Kept for reference. |
| **Idea only** | Worth noting, no prototype yet. |

## 2. Review of the 100 titles

### Neural synthesis and vocoders (1–18)

| Papers | Verdict | Note |
| --- | --- | --- |
| WaveNet, SampleRNN, Parallel WaveNet, WaveGlow, MelGAN, HiFi-GAN, BigVGAN, Vocos, DiffWave, WaveGrad, LPCNet | Ask first | Neural vocoders. Needed only for neural synthesis from features |
| NSynth, GANSynth, Jukebox, Music Transformer | Ask first, or out of scope | Generative models with large weights |
| **DDSP**, **MIDI-DDSP** | **Prototype now** (harmonic-plus-noise part) | The idea is a harmonic and noise model with fixed analysis. The trained decoder is not needed for a first step. See P1 |
| RAVE | Ask first | Real-time neural timbre transfer |

### Codecs and audio tokens (19–25)

| Papers | Verdict | Note |
| --- | --- | --- |
| SoundStream, EnCodec, DAC, WavTokenizer, AudioLM, SoundStorm, Moshi | Out of scope for now | Neural codecs and token language models. Relevant only if a file format is designed around them |

### Text-to-audio and music (26–38)

| Papers | Verdict | Note |
| --- | --- | --- |
| MusicLM, MusicGen, AudioGen, AudioLDM, AudioLDM 2, Make-An-Audio, Stable Audio, Stable Audio Open, Noise2Music, Moûsai, ACE-Step, YuE, Auto-regressive vs flow-matching for text-to-music | Out of scope | Generation of whole songs. Conflicts with the instrument being a tool for the user's own sound |

### Speech recognition (39–52)

| Papers | Verdict | Note |
| --- | --- | --- |
| Whisper, Distil-Whisper, Turning Whisper into a Real-Time Transcription System, Moonshine | **Ask first** | Transcription would help [lyrics.md](research/lyrics.md). Model is MIT-licensed, but it is large and needs a runtime |
| Deep Speech, Deep Speech 2, LAS, RNN-T, wav2letter, Conformer, wav2vec 2.0, HuBERT, WavLM, data2vec | Ask first, low priority | Research on recognition models; use Whisper if transcription is wanted |

### Text-to-speech and voice (53–66)

| Papers | Verdict | Note |
| --- | --- | --- |
| Tacotron, Tacotron 2, FastSpeech 2, Glow-TTS, VITS, StyleTTS 2, VALL-E, NaturalSpeech 3, Voicebox, F5-TTS, XTTS, SeamlessM4T, SpeechT5, AudioPaLM | Out of scope | Speech synthesis. Voice effects already exist: see [voices.md](voices.md). Voice cloning raises consent issues that the owner should decide on first |

### Separation and enhancement (67–80)

| Papers | Verdict | Note |
| --- | --- | --- |
| Demucs, Hybrid Transformer Demucs, Open-Unmix, BS-RoFormer, Wave-U-Net, Conv-TasNet, Dual-Path RNN, SepFormer, SEGAN | **Covered** | [STEM_SEPARATION.md](STEM_SEPARATION.md) ships SubRoFormer, which was the best of nine checkpoints measured there |
| **RNNoise**, **DeepFilterNet**, PercepNet, DCCRN, Real Time Speech Enhancement in the Waveform Domain | **Prototype now** (classic part) | A spectral denoiser needs no model. Neural versions are "ask first". See P3 |

### Audio understanding and music information retrieval (81–92)

| Papers | Verdict | Note |
| --- | --- | --- |
| **Onsets and Frames**, **Basic Pitch**, CREPE | **Covered in part** | [pitch2midi.md](research/pitch2midi.md) and the onset detector exist. The missing piece is a labelled test set and a measured comparison. See P2 |
| MT3 | Out of scope | Transcription into many instruments. Large model |
| CNN audio classification, PANNs, AST, BEATs, AudioMAE, CLAP, SALMONN, Qwen-Audio | Ask first or out of scope | Tagging and understanding models. Could sort the library by sound; needs a model |

### Tooling and DSP engineering (93–100)

| Papers | Verdict | Note |
| --- | --- | --- |
| torchaudio, SpeechBrain, ESPnet, pyannote.audio | Out of scope | Training frameworks. Not used by the instrument |
| RTNeural | Ask first | Small neural inference. Useful only once a trained model is approved |
| **Differentiable Artificial Reverberation** | **Prototype now** (fitting part) | Fitting a reverb network's parameters to a recorded impulse response is a least-squares task. See P4. Our reverbs are in [reverb.md](reverb.md) |
| Automatic Multitrack Mixing with a Differentiable Mixing Console | **Prototype now** (rule part) | Level and loudness matching per track with no learning. See P5 |
| AudioSeal | **Ask first** | Learned watermark. A plain spread-spectrum watermark is possible natively but weak against resampling; the owner should decide if a watermark is wanted at all. See also the idea below |

### The "recent" items, pasted below the list

These are **not verified**. The links point to arXiv listing pages, not to the papers, and I could not check the dates or the claims.

| Item | Verdict |
| --- | --- |
| Bi-level neuro-symbolic synthesis of audio DSP programs | Idea only. Possible future device that writes DSP code from a sound. Needs a code-generating model |
| FDTD stability at the free-space limit | Idea only. Relevant to [physical_modeling.md](research/physical_modeling.md) for room and string simulation. Check the paper first |
| Finite-corpus bias in Fréchet Audio Distance | Idea only. Would be a measurement for the corpus tests in P2 and any generative feature |
| ACE Music v1 Flash | Out of scope. Text-to-song generation |

## 3. Prototypes to start now

Each prototype is native Zig, has no new dependency, and ends with a measurement, not a demo. Each lives first in a test file and a small device only if the result is good.

### P1. Harmonic-plus-noise analysis and resynthesis (from DDSP)

- **Idea:** split a sample into a pitch track, harmonic amplitudes and a noise residual, then rebuild it. Edit the pitch or the noise separately.
- **Build:** pitch from the existing pitch code; harmonic amplitudes by least squares on the partials; residual as the difference, shaped by a short envelope.
- **Measure:** reconstruction error in dB on the corpus of sounds from the sample library. Target: resynthesis within 1 dB of the original spectrum on sustained tones.
- **Not in it:** the trained decoder of DDSP. That needs the owner's approval.

### P2. Measured onset and note detection (from Onsets and Frames, Basic Pitch, CREPE)

- **Idea:** we already detect onsets and pitch. We do not yet know how good they are.
- **Build:** a labelled set of short clips (made with our own synth, where the notes are known exactly, and a few real recordings), and a scoring test: onset precision and recall within 50 ms, pitch accuracy within 50 cents.
- **Measure:** scores for the current detector. Only then tune it.
- **Use:** the same harness can test a neural detector later, once approved.

### P3. Spectral noise reduction (from RNNoise, DeepFilterNet, PercepNet)

- **Idea:** a classic denoiser: estimate the noise floor from a quiet part, then a Wiener or spectral-subtraction gain per band, with smoothing to avoid artefacts.
- **Build:** a device for the audio track, and a test that adds known noise to clean sounds.
- **Measure:** signal-to-noise gain at fixed levels, and the artefacts (musical noise) judged by a spectral test. Target: at least 6 dB of noise reduction with less than 1 dB of change in the clean part.
- **Later, ask first:** a neural denoiser. Compare it against this one with the same harness.

### P4. Reverb fitting from an impulse response (from Differentiable Artificial Reverberation)

- **Idea:** record or import an impulse response and fit the parameters of our feedback-delay reverb (delay lengths, feedback, damping) to match its decay and spectrum.
- **Build:** a least-squares or grid search over the parameters of the existing reverb, with a loss on the energy decay curve and the spectrum.
- **Measure:** decay time error below 5% and spectrum error below 2 dB on three real rooms.

### P5. Level and balance matching for a set of tracks (from the differentiable mixing console)

- **Idea:** suggest a gain for each track so that all tracks sit at the same loudness, with a target you choose. No learning: the paper's model is replaced by a rule.
- **Build:** short-term loudness per track (the measure in [mastering.md](research/mastering.md) can be reused), gains to reach a target, limited to a set range.
- **Measure:** all tracks within 1 LU of the target after the change. Always show the change; never apply it silently.

## 3b. Review of the 50 classics

Pasted in as titles from memory, dated approximately, from journals, proceedings and CCRMA texts. Same method as section 2: the verdict comes from the title and from what the repository already has. "Covered" is judged from the docs and a grep of the code; it is not a listening test. Where the code has only a stub, the verdict says so.

| Papers | Verdict | What the repository has |
| --- | --- | --- |
| Chowning FM; Le Brun and Arfib waveshaping; Mathews; Dudley | **Covered** | FM and waveshaping devices in [fm.md](fm.md) and the synths; the vocoder in [vocoder.md](research/vocoder.md) |
| Risset trumpet tones; Moorer discrete summation | **Covered in part** | Additive synthesis exists in the oscillators; the Risset analysis of brass is not a device |
| Serra and Smith SMS; McAulay and Quatieri sinusoidal model | **Prototype now** | No sinusoidal analysis in `src`. This is the same family as P1, so P1 is widened to cover it |
| Roads, Truax and Xenakis granular | **Covered** | [granular.md](research/granular.md) and the grain devices |
| Karplus-Strong, Jaffe and Smith extensions, Smith waveguides, Smith PASP book, Cook SPASM, McIntyre, Cadoz CORDIS-ANIMA, Bilbao, Van Duyne mesh, Välimäki et al. 2006 | **Covered in part** | Plucked and physical devices in [physical_modeling.md](research/physical_modeling.md) and the instrument docs. The 2-D mesh and the vocal tract are not built. Mesh is "ask first" (CPU cost) |
| Stilson and Smith; Välimäki and Huovilainen; Välimäki et al. 2007 and 2010; Brandt hard sync; Esqueda antiderivative; Parker continuous-time convolution | **Covered** | Antialiased oscillators and hard sync are in the code (grep finds antialiasing in 29 source files and hard sync in 128). The antiderivative and continuous-time methods for nonlinear shaping are **idea only**; compare them with the current shaper before building |
| Huovilainen Moog ladder; Stilson and Smith VCF; Zavalishin VA filter book | **Covered** | A Moog ladder model in `src/rack/devices/vesta1/circuits.zig`, with its tests; more filters in [filters.zig](filters.zig) and [new_devices.md](research/new_devices.md) |
| Yeh and Smith guitar distortion; Pakarinen and Yeh tube amps; Werner diode clipper; Holters wah pedal | **Covered in part** | Distortion in [distortion.md](research/distortion.md) and the amp suites in [DEVICE_REFERENCE.md](DEVICE_REFERENCE.md). Wave digital filters have one file only; a full WDF engine is **ask first**, since it is a large numerical design |
| Fettweis wave digital filters | **Covered in part** | See the line above |
| Roads Computer Music Tutorial; Dolson phase vocoder; Puckette phase-locked vocoder; Laroche and Dolson | **Covered in part** | The phase vocoder appears in one file, and time stretching is in [auto-warp](../Docs/DEVICE_REFERENCE.md) and the spectral docs. Phase-locking (Puckette, Laroche and Dolson) is **idea only** |
| Verhelst and Roelands WSOLA | **Covered** | Time stretching for the warp and the tape, in the code |
| Smith and Abel Bark and ERB transforms | **Covered** | Bark and ERB scales are used in the EQ and analysis code |
| Dattorro effect design; Schroeder reverberation; Gardner convolution without delay | **Covered** | The reverbs in [reverb.md](reverb.md), with allpass and feedback delay networks. Gardner's partitioned convolution is **idea only**; it would be needed for long impulse responses in P4 |
| Zölzer, *DAFX* and the DAFx proceedings; Smith, "Viewpoints on the history of digital synthesis"; Roads, Smith and Dudley histories | **Reference** | Textbooks and history. No feature. Read the DAFx proceedings for P1 and P4 |

### What the classics add to the prototypes

- **P1 widens** to sinusoidal analysis (McAulay and Quatieri, Serra and Smith). A harmonic-plus-noise split is the same idea as SMS, so one prototype covers both.
- **P4 needs** partitioned convolution (Gardner) for long impulse responses. Without it a real room takes too long to fit.
- **New idea-only items** to measure before building: Puckette phase-locking; the antiderivative shaper (Esqueda) against our current one; the full wave digital engine.

## 3c. Prototype assumptions (code and maths, from memory)

Written from memory, not checked against the papers or any source, and nothing here has been run. Each assumption must be verified when the prototype is built. Shared conventions: standalone Zig files under `Docs/research/`, `std` only, `f32` buffers, 48 kHz unless a prototype says otherwise, no allocation inside the per-sample loop.

### P1. Harmonic-plus-noise and sinusoidal analysis

- **Framing:** Hann window, 2048 samples, hop 512, at 48 kHz.
- **Pitch:** f0 by autocorrelation or YIN-style difference function over the frame, with a range of 50 Hz to 1 kHz. Partials at k·f0 for k = 1 … floor((fs/2)/f0).
- **Harmonic amplitudes:** least squares. For each partial, the STFT magnitude at the bin nearest k·f0, refined by a parabolic fit over three bins. Phases follow the phase advance, φ_k(n+1) = φ_k(n) + 2π·f_k·hop/fs.
- **Synthesis:** x̂(n) = Σ_k A_k(n)·cos(φ_k(n)) + r(n). Amplitudes are interpolated linearly between frames.
- **Residual:** r = x − x̂ in the time domain, or its STFT magnitude with the harmonic bins removed. Model it as noise with a spectral envelope from a 16-band average.
- **Error measure:** 10·log10(Σ|X|² / Σ|X − X̂|²) on the STFT, per frame, then the median over the file.
- **Assumption to check:** a sustained tone reaches within 1 dB spectral error. Vibrato and noisy onsets are expected to fail.

### P2. Onset and note scoring

- **Onset match:** an estimated onset counts as correct if it lies within ±50 ms of a reference onset, and each reference onset matches at most one estimate. Precision = matches / estimates, recall = matches / references, F = 2PR / (P + R).
- **Pitch error in cents:** 1200·log2(f_est / f_ref). A note is correct if |cents| < 50 and its onset matches.
- **Ground truth:** from our own synth, where notes and onsets are known exactly, so no annotation is needed for the first set.
- **Assumption to check:** the existing detector's behaviour on the synth set, before tuning. Recordings are added after that.

### P3. Spectral noise reduction (Wiener and spectral subtraction)

- **Gain per bin:** G(k) = max(1 − α·N(k)/|X(k)|², β), with over-subtraction α ≈ 2 and floor β ≈ 0.05 (about −26 dB). Apply as Y(k) = G(k)·X(k).
- **Noise estimate:** minimum statistics over the last 1–2 s of frames, or a quiet part chosen by the user. N(k) is the smoothed power spectrum of the noise.
- **Smoothing:** the gain is smoothed over time, G_t = a·G_{t−1} + (1 − a)·G, with a ≈ 0.7, to reduce musical noise.
- **Window and overlap:** sqrt-Hann analysis and synthesis, 1024 samples, 75% overlap.
- **Measure:** SNR gain = 10·log10(P_noisy_error / P_residual_error). Target: at least 6 dB, with under 1 dB of change to the clean part.

### P4. Reverb fitting from an impulse response

- **Structure:** feedback delay network with N = 4 or 8 delay lines of prime-ish lengths m_i, a Hadamard feedback matrix scaled by 1/√N, and a per-line gain g_i = 10^(−3·m_i / (T60·fs)) for decay time T60.
- **Decay measure:** energy decay curve by Schroeder's backward integral, EDC(t) = ∫_t^∞ h²(τ) dτ, in dB. T60 from a linear fit between −5 dB and −25 dB.
- **Loss:** L = w1·(T60_model − T60_ir)² + w2·(mean dB spectrum difference over octave bands)². Start with w1 = w2 = 1.
- **Search:** coordinate descent or Nelder–Mead over the delays and T60 per band. Delays are fixed first, then T60.
- **Long impulse responses:** uniform partitioned convolution (Gardner) with block size B = 512, FFT size 2B, overlap-add. Assumed needed for responses over 1 s.
- **Measure:** T60 error below 5%, spectrum error below 2 dB, on three rooms.

### P5. Level matching across tracks

- **Loudness:** K-weighting (the two-stage filter of ITU-R BS.1770) applied per track, then mean square over a 3 s sliding window, expressed in LU = −0.691 + 10·log10(mean square). The coefficients are from memory and must be copied from the standard.
- **Gain:** g_i = target − L_i, clamped to ±6 dB by default. The target is the median of the tracks unless the user sets it.
- **Output:** the proposed gains and the before and after values in a table. Nothing is applied without a click.
- **Measure:** all tracks within 1 LU of the target after the change.

### Gaps in these assumptions

- The K-weighting coefficients for P5 and the exact noise-floor method for P3 are not confirmed here.
- Partitioned convolution block sizes for P4 are a guess; the real choice depends on the impulse response length and the CPU budget.
- None of the thresholds (50 ms, 50 cents, 6 dB, 1 LU, 5%) are from a paper. They are proposed targets.

## 3d. What was built and measured, 31 December 2026

All five are native Zig with no new dependency and no trained model. Nobody has listened to them yet, and all test sounds are made by Symbiosis or by the speech voice of macOS. The sketches in section 3c were a starting point; where the code does something else, the code was measured.

| | Where | Result | Target |
| --- | --- | --- | --- |
| **P1** Tone and air | [partials.zig](../src/starling/partials.zig), `Symbiosis voice` | With noise 20 dB below a tone, the tone comes back 26 to 28 dB clean, and the air 1.4 to 2.1 dB too quiet, because the noise right on the partials stays with the tone. Without a change the sound is what it was. Shifted up 4 semitones, the first 12 partials are within 1 dB of the same tone played there | 1 dB: **met** |
| **P2** Note detection | [score.zig](../src/starling/score.zig), [hearing.zig](../src/app/hearing.zig), `Symbiosis hearing` | See below | Scores first, then tuning |
| **P3** Noise reduction | [hush.zig](../src/fx/hush.zig), the device Hush D18 | See below | 6 dB closer, 1 dB of change: **met for plucks and speech, not for pads and beats** |
| **P4** Fitting a reverb | [basin_fit.zig](../src/fx/basin_fit.zig), `Symbiosis room` | Decay times are off by at most 5 % in four of five rooms, and by up to 12 % in a small room of 0.4 s. The spectrum is off by up to 8 dB at 8 kHz, since Great Basin has no tone control for it. The command says what an equalizer after it would have to do | 5 %: **mostly met**; 2 dB: **not met** |
| **P5** Level matching | [balance.zig](../src/app/balance.zig), `Symbiosis balance` | All tracks of the starter song are within 1 LU after their faders move as asked. It only says so and changes nothing | 1 LU: **met** |

**P2, share of notes that are right (F1, start within 50 ms and the same key), before and after tuning:**

| | Before | After |
| --- | --- | --- |
| Melody | 0.926 | 0.932 |
| Bass | 0.867 | 0.916 |
| Chords | 0.834 | 0.834 |
| Drums, six kits | 0.674 | 0.879 |
| Drums, two kits that were not used for tuning, dry and in a room | 0.57 to 0.69 | 0.70 to 0.83 |

Still weak: a mono synth bass (0.80 to 0.82), chords on plucked strings (wrong octaves), quiet hats beside loud kicks, and where notes end.

**P3, how much closer the cleaned sound is to the clean one, in dB:**

| Noise below the sound | Plucks | Speech | Pad | Beat |
| --- | --- | --- | --- | --- |
| 10 dB | 10.7 | 11.1 | 9.1 | 5.2 |
| 20 dB | 10.0 | 10.6 | 4.4 | 2.8 |

With noise 30 dB down, a pad gets 4.3 dB worse and a beat 1.0 dB. What it does to a sound without noise stays 25 dB or more below that sound.

**What this document had wrong:** Fossil already convolves in parts, in blocks of 128 frames. A loudness meter after BS.1770 was already there in [loudness.zig](../src/fx/loudness.zig), so P5 uses that one. The noise floor of P3 follows Martin's minimum statistics, not a chosen quiet part.

**Still open:** real rooms and real recordings (P4 was tested on the spaces built into Fossil and on bands of noise with decays from 0.6 to 3 s), a place in the window for P1, P4 and P5, and listening.

## 4. Decisions for the owner

1. **Neural features.** Do you want to allow a neural runtime and model weights for "ask first" items (Whisper for lyrics, a neural denoiser, a neural vocoder for DDSP)? Each one needs its own licence check.
2. **Speech and voice cloning.** Is voice cloning out of scope? The list includes several systems that clone voices.
3. **Watermarking.** Do you want an audio watermark at all? A native one is possible but weak.
4. **Order.** Default order: P2, P3, P1, P4, P5. P2 comes first because every other item is measured with its harness.

## 5. What this doc does not do

- It does not verify the papers. Each one needs its abstract and its evaluation read before a feature is claimed. The titles and the known results in this doc come from memory and need checking.
- Prototypes P1 to P5 are written; section 3d says how good they are.
- The "recent" items come from a pasted note, and their dates, links and claims are not checked.
