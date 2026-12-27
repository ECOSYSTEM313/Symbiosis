# Relay DJ inside the modular DAW

**Research, feature specification, DSP mathematics and runnable native Zig source**  
Engineering prototype • 26 December 2026 • Zig 0.14.1 • Mac, Linux or Windows on little-endian 64-bit targets

## 1. The workflow to optimize

A producer hears a good eight-beat transition between two records. They press **Keep last 8**, move the result to the arrangement, and change the drum layer on the second half. The two original sources, tempo decisions, levels and cue locations remain available. They can reopen the performance, move one entry point and print another take.

Build around that edit. Give a deck the same asset IDs, transport, routing, automation and undo system as the sampler and timeline. A saved cue answers “where in the source?” A launch answers “when in the project?” A printed take answers “what was actually heard?” Keeping these three answers separate makes a remix editable even after the project tempo changes.

### What is in this document

- Sections 2–3 link observed workflows to manufacturer documentation and turn them into a prioritized feature list.
- Sections 4–7 define the host contract, math, signal flow and operational edge cases.
- Sections 8–10 provide the build recipe, a worked example, tests and release criteria.
- Appendix A contains all nine Zig files. Copy the labeled blocks into a clean directory. No previous package is required.

**Delivered scope.** Two command-line programs analyze local audio, export beat locations, stretch audio and render an overlapping two-track transition. The new remix module contains tested building blocks for the host. There is no dependency on a browser, JavaScript, WebAssembly or a third-party DSP engine. The code runs offline. The actual DAW project, audio callback, visual editor, persistent library, device drivers and stem separator are separate integration work.

**Method.** Product manuals describe user-visible behavior. All equations, thresholds, signal paths and code below describe our own design. They do not claim to reproduce proprietary implementations. Features can depend on version, hardware, track source and plan. No vendor session format or controller certification is implied.

## 2. Research notes and design decisions

### Serato DJ Pro — reliable gestures under time pressure

| Documented behavior | What to borrow for the DAW | Failure to prevent |
|---|---|---|
| [Smart Sync](https://support.serato.com/hc/en-us/articles/227627088-Smart-Sync-Using-Beatgrids) depends on prepared timing grids. | Expose rate follow and phase follow separately. Show the grid used by each. | A follower chases a bad analysis while the performer is nudging it. |
| [Quantize](https://support.serato.com/hc/en-us/articles/225122628-Quantize) aligns stored cue and manual loop boundaries to the beat grid. | Let users choose nearest source beat for placement and next project boundary for launch. | Snapping a trigger backwards in time or permanently moving a hand-set cue. |
| [Slip Mode](https://support.serato.com/hc/en-us/articles/235191207-Slip-Mode) allows a gesture while an underlying play position advances. | Keep an audible head and an uninterrupted head. Record the gesture boundaries. | Losing the next phrase when releasing a roll. |
| [Stems](https://support.serato.com/hc/en-us/articles/5700968326927-Stems-Overview) offers independent access to vocals, melody, bass and drums. | Expose synchronized audio ports and a common stem mask. Give each part a native effects send. | Processing the full mix and summing the same components again. |
| [Sampler](https://support.serato.com/hc/en-us/articles/227564787-Loading-Music-to-the-Sampler) can load tracks, loops and short sounds into eight slots. | Use the DAW sampler for captured slices. Store playback behavior with the slot. | Every capture creates another large audio copy. |
| [Smart Crates](https://support.serato.com/hc/en-us/articles/203021384-How-to-use-Smart-Crates) evaluate library metadata rules. | Save filter expressions, pinned exceptions and manual ordering separately. | A reanalysis unexpectedly changes the order of a live set. |
| [MIDI mapping](https://support.serato.com/hc/en-us/articles/209377487-MIDI-mapping-with-Serato-DJ-Pro) exposes performer-selected controls. | Route device messages to named DAW commands with explicit press and release edges. | A lost release leaves a temporary effect engaged. |

**Design choice.** A cue press must have predictable consequences. In the supplied Deck primitive a blank pad stores a beat. A filled pad jumps and preserves play/pause. Clear is explicit. A future momentary preview command needs a paired release. Never infer a delete from an unusually long press.

### Traktor Pro 4 — use the deck as a source of playable material

The [Traktor Pro 4 manual](https://docs.native-instruments.com/pdf-guides/traktor/Traktor-Pro-4-Manual-English-170724.pdf) covers beat grids, cue points, synchronization and deck controls. The [advanced tutorials](https://docs.native-instruments.com/ni-tech-manuals/traktor-pro-manual/en/advanced-usage-tutorials) describe capturing samples into Remix Decks. The [overview](https://docs.native-instruments.com/ni-tech-manuals/traktor-pro-manual/en/traktor-overview) describes Pattern Player controls, including its relationship to sidechain depth. See also the [product overview](https://www.native-instruments.com/products/traktor-pro).

| Workflow | Relay adaptation |
|---|---|
| Flexible beat markers | Store strictly increasing (beat, source second) pairs. Editing one marker changes adjacent intervals. Keep the old map revision for captured clips. |
| Remix Deck sample capture | Drag a deck region to a sampler row. Let that row use one-shot, loop or gated playback. Add a switch for capturing dry source versus the processed bus. |
| Flux and temporary jumps | Treat an interruption as a temporary transport state. Release returns to the underlying beat, with a short output transition in the production reader. |
| Pattern Player | Use the DAW sequencer as a synchronized percussion source. Route its trigger envelope into a sidechain gain stage independently of its audio fader. |
| Stem control | Treat pre-separated parts as a group of aligned source readers. Seek and change speed once for the group. |
| FX units | Save a routing subgraph with macros. Keep time-based effects alive after removing input so delay tails survive a deck swap. |

**Design choice.** A captured region becomes a normal DAW clip. If the user wants an independently editable slice, duplicate the region description. Only allocate a new asset for destructive edits, resampling or a printed effect.

### rekordbox — preparation that survives performance

- [rekordbox 7 overview](https://rekordbox.com/en/feature/overview/) describes automatic cue preparation. Treat suggested locations as candidates. Preview before confirming and distinguish manual, imported and generated markers.
- [rekordbox manual, Related Tracks, p. 32](https://cdn.rekordbox.com/files/20241213141602/rekordbox7.0.7_manual_EN.pdf#page=32) documents relationship criteria including BPM, key, tags and rating. Display the reason for a recommendation and allow a human pairing to override it.
- [Active loop behavior, p. 98](https://cdn.rekordbox.com/files/20241213141602/rekordbox7.0.7_manual_EN.pdf#page=98) describes automatic engagement on supported players. Model this as a saved loop plus an armed flag. A loop must be disarmed explicitly when the performer exits it.
- [Export mode, p. 103](https://cdn.rekordbox.com/files/20260409151936/rekordbox7.214_manual_EN.pdf#page=103) covers playlist and track transfers to USB devices. Start with a portable DAW manifest, media copies and integrity checks. Vendor-specific hardware databases need separate compatibility work.
- [Groove Circuit, p. 210](https://cdn.rekordbox.com/files/20260409151936/rekordbox7.214_manual_EN.pdf#page=210) describes drum replacement, extraction and processing. Make drum replacement a routing preset for the stem bus, sampler and effects return. Keep the dry drums on an inactive lane for instant recall.

**Design choice.** Maintain two cue types. A preparation marker is a label on the source timeline. A performance pad refers to a marker by ID and adds trigger behavior. Changing banks must leave the original marker intact.

### Additional engineering references

[Mixxx beat analyzer](https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerbeats.h) and [key analyzer](https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerkey.h) illustrate separate analysis responsibilities. Our original implementation uses independent Zig functions with immutable audio views. [Fundamentals of Music Processing, chapter 6](https://audiolabs-erlangen.de/resources/MIR/FMP/C6/C6.html) provides background on onset functions, periodicity and beat inference. [Driedger and Müller, A Review of Time-Scale Modification of Music Signals](https://www.cs.bu.edu/fac/snyder/cs583/Literature%20and%20Resources/AReviewOfTimeScaleModification.pdf) discusses overlap-add methods and transient artifacts. [SoundTouch overview](https://surina.net/soundtouch/) distinguishes rate, pitch and tempo changes. These are reading references, with no linked runtime dependencies.

## 3. Feature inventory and implementation boundary

**CLI** means executable from this document. **Core** means a callable function or state model with no device UI. **P1** means required for the first integrated DAW workflow. **P2** means a subsequent extension. A row describes the exact scope of that item.

| Area | Feature | State | User acceptance check |
|---|---|---|---|
| Library | PCM16 WAV input | CLI | Mono and stereo retain the original sample rate. |
| Library | Smart crates and tag filters | P1 | Updating a rating changes membership without moving files. |
| Library | Stable IDs, moved-file relinking | P1 | A relocated file retains its cues and grid. |
| Library | Batch conversion and verification | P2 | Original stays intact until the new file has been decoded and checked. |
| Library | Portable set manifest | P2 | Reopen from another volume without absolute-path assumptions. |
| Analyze | Steady BPM and phase | CLI | Emit a numeric estimate or null. |
| Analyze | Manual BPM and start | CLI | Export an explicit first beat even after a silent lead-in. |
| Analyze | Multiple tempo regions | Core | Hand-edited beat positions interpolate in both directions. |
| Analyze | Bar, meter and phrase labels | P1 | User can move beat one without changing tempo. |
| Analyze | Major/minor and Camelot | CLI | Ambiguous material may remain unclassified. |
| Analyze | Compatible key score | Core | Wheel adjacency wraps across 12 and 1. |
| Analyze | Section-level key and energy | P2 | Breakdown can differ from main section. |
| Visuals | Signed waveform overview bins | Core | Preserve a transient at the very end. |
| Visuals | Stacked zoomable waveforms | P1 | Tempo edits update the overlay without rewriting PCM. |
| Visuals | Frequency-colored energy bands | P2 | Hue shows band proportions and height shows amplitude. |
| Deck | Play state and beat jump | Core | Paused head is stationary. |
| Deck | Eight clearable cue positions | Core | An empty pad saves, a filled one retrieves. |
| Deck | Quantized launch and block offset | Core | A block-end event fires once at offset zero next block. |
| Deck | Loop, roll and slip | Core | A held roll wraps while the shadow head continues. |
| Deck | Continuous audio reader and de-click | P1 | Seek across a discontinuity without a large impulse. |
| Deck | Jog bend, reverse and vinyl braking | P2 | Releasing touch restores the intended transport. |
| Sync | Bounded phase correction | Core | A late follower speeds up with limited correction. |
| Sync | Host clock and master handover | P1 | No double trigger at leader change. |
| Stretch | Offline stereo WSOLA | CLI | Both channels use exactly one common alignment lag. |
| Stretch | Streaming pitch-preserving reader | P1 | No heap growth or blocking in render callback. |
| Remix | Capture region by source and grid version | Core | Source audio remains immutable. |
| Remix | Two-source overlap and JSON receipt | CLI | Output lasts exactly the selected project beats after rounding. |
| Remix | Last-N-frame stereo history | Core | Wraparound keeps chronological order. |
| Remix | Drag history to a new clip | P1 | Undo removes the clip without deleting the source. |
| Remix | Four pre-separated component gains | Core | Selecting two components adds only those components. |
| Remix | Native separation worker | P2 | Missing stems leave the original available. |
| Remix | Quantized drum replacement | P1 | Remove the old drum layer only when replacement is ready. |
| Remix | Pattern lane and ducking | P2 | Sidechain behavior stays adjustable independently of audio level. |
| Mixing | Equal-power overlap with headroom | CLI | Identical full-scale signals avoid numeric clipping. |
| Mixing | Stereo delay with feedback | Core | An impulse reappears at the requested sample. |
| Mixing | Per-deck filter, sends and kill EQ | P1 | PFL can audition a channel with its main fader closed. |
| Mixing | Separate cue and master hardware outputs | P1 | Cue output never enters a printed master by default. |
| Control | MIDI note/CC decode, pickup, relative encoder | Core | Note releases do not toggle play. Pickup prevents sudden jumps. |
| Control | Native port access, learn and LEDs | P1 | Reconnect and restore controller state. |
| Control | Model-specific HID jog reports | P2 | Calibrated position and touch pass device tests. |
| Arrangement | Editable gesture take | P1 | Retain trigger, offsets, gain, FX and source references. |
| Arrangement | Print stems and archive dependencies | P2 | Reopen when original plugins are unavailable. |

## 4. DAW integration contract

### 4.1 Signal and event routing

    Project tempo map ──► launch scheduler ──► deck A and B command lanes
    Library assets ──► read-ahead / analysis ──► source readers
    Reader A ──► stem gains ──► inserts ─┬─► PFL bus
                                        ├─► history A
                                        └─► crossfade A ─┐
    Reader B ──► matching chain ───────────► crossfade B ─┼─► music bus
    Sampler rows + pattern clips ─────────────────────────┘       │
    FX returns ──────────────────────────────────────────────────┤
                                                                 ├─► post-FX history
                                                                 └─► master / print
    Capture request ──► immutable clip or retained PCM ──► undoable timeline edit

A deck should advertise stereo main output, an optional pre-fader audition output, a phase signal, a trigger event lane, optional component outputs and one transport command input. Make the common stereo case cheap. Instantiate the component readers only when stems exist. Publish beat phase to Motion Field and the LFO system so a filter sweep can follow a deck even while another deck drives the DAW tempo.

### 4.2 Ownership and timing

| Domain | Owns | Must avoid |
|---|---|---|
| UI | Selection, visual layout, pending edits, undo commands | Writing a grid or cue array while it is in use by the audio reader |
| Analysis worker | File I/O, decoding, onset detection, key analysis, waveform pyramid | Replacing a newer grid with an old analysis result |
| Render worker | WSOLA, printing, file writes and verification | Publishing incomplete audio as ready |
| Audio callback | Bounded commands, current heads, interpolation and bus processing | Locks, disk access, allocation, database calls or unbounded work |
| MIDI adapter | Ports, timestamp conversion, mapping and feedback | Coupling controller-specific values directly to DSP |

Use monotonically increasing project frame numbers within one transport epoch. A seek or project restart increments the epoch. Discard queued launches from older epochs and explicitly end held notes and temporary rolls. A host can loop its musical position while the device sample counter still increases. Include the loop iteration when a command must fire only once.

**Storage model.** A Track owns a stable asset ID and one or more file locations. A GridRevision identifies an immutable marker array. A Cue stores source frame, optional beat, label, color and authority. A Clip references an asset and revision plus a half-open source interval [first, end), beat length and launch beat. A Take adds ordered commands and source versions. A Render references a take, settings, audio hash and dependent assets. A controller bank references command IDs. These are proposed persistent records. The two-file command uses local IDs 1 and 2 and writes both paths into the receipt. Replace these temporary IDs on import.

### 4.3 Keep last 8

1. Continuously write the requested stereo tap into a preallocated history ring. The dry deck tap and the summed return are distinct choices.
2. At the button timestamp, choose the previous complete boundary for retrospective capture. If the user wants a future launch, choose the next boundary instead.
3. Convert the start and end beats through the host tempo map. Subtract the tap latency once. Check the complete interval still exists.
4. For a straight, untreated region, create a Clip referencing the original asset. For a scratched, layered or effected region, retain rendered samples and optionally the gesture list.
5. Reserve the capture storage before acknowledging success. Use pinned pages or a bounded copy protocol. The example History.last is single-owner and must not run concurrently with push.
6. Place the new clip on a muted scratch lane, preselected for audition. Commit one undo operation. Never enable both the original and a matching print automatically.

At 48 kHz a 32-second stereo f32 history costs 12,288,000 bytes per tap, about 11.72 MiB. At 60 BPM this holds 32 beats with no extra latency allowance. Budget additional history for manual reaction time, PDC and page boundaries. If memory runs short, disable extra taps before giving up the primary capture.

## 5. Timing and analysis mathematics

### 5.1 Four units and one conversion boundary

Use source frames for file references, seconds for user-entered locations, beats for musical edits and project frames for scheduling. A stereo frame contains two samples. Never multiply the beat count by the channel count. Multiply a frame index by channels only when indexing an interleaved buffer. With source sample rate $F_s$ and project rate $F_p$,

$$n_s=\operatorname{round}(t_s F_s),\qquad n_p=\operatorname{round}(t_p F_p).$$

Source frame 44,100 in a 44.1 kHz file is at one second. At unity speed and 48 kHz output, its corresponding project offset is 48,000 frames. The transition program refuses different sample rates. A production reader needs a resampler with a suitable anti-alias filter. Metadata relabeling would change duration and pitch.

### 5.2 From attack energy to steady BPM

For hop $H$ frames and $C$ channels, compute normalized block RMS and positive difference.

$$E_k=\sqrt{\frac{1}{HC}\sum_{n=0}^{H-1}\sum_c(x_c[kH+n]/32768)^2},\quad D_k=\max(0,E_k-E_{k-1}).$$

The code uses about 5 ms hops, a running threshold, a fixed floor and 60 ms separation. Summing channel energies avoids losing opposite-polarity kicks. Each hit has time $t_i$ and weight $w_i=\sqrt{D_i}$. For candidate tempo $B$, fold each attack into one period using $p_i=\operatorname{frac}(t_iB/60)$. Vote in 64 phase bins. A circular neighborhood of five bins tolerates modest jitter. Divide the peak neighborhood weight by total weight and multiply by the square root of observed-to-expected hit count. This is a ranking score, not a calibrated probability.

Search 60–180 BPM at 0.05 BPM resolution over up to 30 seconds after the first hit. Refine within ±0.1 BPM at 0.001 BPM on all hits. Fit grid-aligned points to $t_i=a+Tj_i$ using nearest integer beat indices $j_i$.

$$T=\frac{N\sum j_i t_i-\sum j_i\sum t_i}{N\sum j_i^2-(\sum j_i)^2},\qquad a=\bar t-T\bar j,\qquad B=60/T.$$

The code rejects empty or weak evidence, yet a beatless amplitude pattern may still produce a plausible number. Ask users to confirm the grid before a destructive edit or automatic follow. The first returned beat represents the inferred phase near time zero. It does not establish a musical downbeat.

**Next detector.** Compare log-magnitude spectra from successive short-time Fourier transform windows using positive spectral flux $D_k=\sum_f\max(0,\log(1+|X_{k,f}|)-\log(1+|X_{k-1,f}|))$. Keep separate bass and broadband novelty. Evaluate half and double candidates. Add a coverage check across time windows, inspect the margin to the runner-up and allow abstention. Test on beatless pads and sidechained sustained tones as well as drums.

### 5.3 Flexible grids and stretch markers

For neighboring anchors $(b_i,t_i)$ and $(b_{i+1},t_{i+1})$,

$$t(b)=t_i+(b-b_i)\frac{t_{i+1}-t_i}{b_{i+1}-b_i},\qquad B_i=60\frac{b_{i+1}-b_i}{t_{i+1}-t_i}.$$

Swap the axes to find beat from seconds. Markers must increase strictly in both coordinates. Map.find uses a binary search, refuses extrapolation and accepts the exact last endpoint. A reader should cache the current segment for sequential access. The CLI exports a fixed grid. The separate Map core supports multiple regions. The overlap renderer uses one duration ratio for an entire region, so it aligns endpoints without following internal changes. A live reader must integrate each segment and smooth ratio changes.

**Example.** Beat 0 at 0 s, beat 2 at 1 s and beat 4 at 2.2 s imply 120 then 100 BPM. Beat 3 maps to 1.6 s. Capturing beats 1–3 at 8 kHz produces frames [4000, 12800). After a marker edit, offer “keep audio bounds” and “follow revised beats.” Both are useful.

### 5.4 Quantization and block scheduling

For a requested tick $t$ and positive interval $q$, use $Q(t)=t+((q-(t\bmod q))\bmod q)$. An exact boundary stays unchanged. A retrospective stop uses $q\lfloor t/q\rfloor$. At 960 PPQ, tick 961 rounded forward by a quarter note becomes 1920. The function accepts the host's PPQ including high-resolution values. PPQ itself is not an audio frame count.

With constant tempo, project offset in frames is $\operatorname{round}(60F_p\Delta b/B)$. For a changing host tempo integrate $60/B(b)$ over the requested interval. For a linear tempo law in beats $B(b)=B_0+kb$ the elapsed time from beat zero is $60\ln(1+kb/B_0)/k$ while the tempo remains positive. Use the constant case near zero slope. Recompute pending musical launches when tempo automation changes.

Deliver event $e$ to a block only when $s\le e<s+N$. Render through the offset, apply the command, then continue. For equal timestamps use a stable ordering such as release, seek, arm and start, with an explicit insertion order for ties. Late arrivals require a host policy. The offset function rejects them so they cannot silently turn into huge unsigned offsets.

### 5.5 Sync, phase and pitch

Let master BPM be $B_m$, local source BPM be $B_s$ and fractional beat positions be $p_m,p_s$. The core uses

$$e=((p_m-p_s+0.5)\bmod1)-0.5,\qquad v=\frac{B_m}{B_s}(1+\operatorname{clip}(0.08e,-0.02,0.02)).$$

Positive error speeds up the follower. Positions 0.02 and 0.98 mean the follower is 0.04 beats behind across wrap. Using raw subtraction would chase a nearly full beat in the opposite direction. The correction limit is a design default. A half-beat ambiguity resolves negative. Use a beat jump for large structural offsets and a smooth rate ramp for small drift. Disable automatic correction while the performer is scratching. This function requires finite positive tempos. It returns a desired speed, with no audio reader attached.

For varispeed playback the source increment is $vF_s/F_p$. The pitch change in semitones is $12\log_2 v$. For key lock, request a pitch-preserving duration ratio $1/v$. Changing 120 to 128 BPM gives an uncorrected shift of about +1.117 semitones and a duration factor of 0.9375. Confusing speed with duration would slow down the faster deck.

### 5.6 Hot cues, loops and slip

Loop bounds are half-open. Advancing the audible head from beat $b$ by $d$ in a loop of length $L$ starting at $a$ gives $a+((b+d-a)\bmod L)$. A roll also advances a shadow position $s\leftarrow s+d$. On release, the head returns to $s$. A normal loop leaves the audible head where it is. Starting at beat 8, holding a half-beat roll for 3.25 beats produces audible beat 8.25 and return beat 11.25. The difference is audible when a drop follows the roll.

The Deck primitive accepts finite forward beat deltas from its host. It cancels an existing loop on a permanent pad recall or jump. End-of-file behavior belongs to the reader. Short crossfades or two read heads are needed at actual PCM discontinuities. A logical position change alone cannot remove a click.

### 5.7 Key, tuning and track selection

For MIDI index $m$ use $f_m=440\cdot 2^{(m-69)/12}$. Key detection evaluates 60 frequencies across up to 64 Hann-windowed half-second segments. For each target frequency use a Goertzel recurrence

$$s_n=x_n+2\cos(2\pi f/F_s)s_{n-1}-s_{n-2}.$$

The terminal energy is $s_1^2+s_2^2-2\cos(2\pi f/F_s)s_1s_2$ where $s_1,s_2$ denote the last two states. Sum magnitudes into octave-independent indices $m\bmod12$. For tonic $r$, score the root, third and fifth with weights 1, 0.92 and 0.88. The third is three semitones for minor and four for major. Reject low scores and small winner margins. These weights are prototype choices. A prominent chord can differ from the global key. Mono averaging can cancel opposite-polarity tonal content. A future detector should accumulate channel magnitudes separately, estimate tuning and vote over sections.

| Wheel | A — minor | B — major |
|---:|---|---|
| 1 | G♯ | B |
| 2 | D♯ | F♯ |
| 3 | B♭ | D♭ |
| 4 | F | A♭ |
| 5 | C | E♭ |
| 6 | G | B♭ |
| 7 | D | F |
| 8 | A | C |
| 9 | E | G |
| 10 | B | D |
| 11 | F♯ | A |
| 12 | C♯ | E |

The harmonic function ranks the same wheel position and mode at 1.0, a relative major/minor pair at 0.9, and adjacent positions in the same mode at 0.8. Other pairs get zero contribution. Unknown means “insufficient evidence.” Renormalize the other factors if a field is absent. An optional library ranking is $0.40H+0.30T+0.20E+0.10P$ with $T=\exp(-|\log_2(B_2/B_1)|/0.08)$, $E=1-|e_1-e_2|$ for normalized energy and $P$ a manual pairing flag. Display the factors and let the performer ignore them.

## 6. Rendering, effects and controller math

### 6.1 Stereo WSOLA

For $L$ selected beats and target tempo $B$, request $N_o=\operatorname{round}(60LF_s/B)$ frames. The worker uses 20 ms synthesis hops, nominal two-hop windows and a ±10 ms search. A coarse search at eight-frame strides precedes a local single-frame search. Similarity uses every fourth frame in both channels with one shared lag.

$$R(k)=\frac{\sum_{c,n}a_c[n]b_c[n+k]}{\sqrt{1+(\sum a_c[n]^2)(\sum b_c[n+k]^2)}}-0.025\frac{|k-k_0|}{r}.$$

Choose the highest score and combine overlap samples with $w(n)=(1-\cos(\pi n/H))/2$ and $y=(1-w)a+wb$. The position penalty discourages discontinuous alignment changes. The shared lag protects stereo timing. This implementation allocates a full destination and may repeat or smear attacks. Run it on a worker. Ratio limits are 0.5–2 and non-unity input length must be at least four hops. The near-end window can reuse source audio. Inspect tails before committing edits.

For a future streaming implementation, maintain a source ring, a retained overlap and a bounded search scratchpad per deck. Report look-ahead and processing delay to the DAW. An underrun should produce a controlled fade and a visible status, not a blocking read. Validate against offset impulses, sustained stereo tones, speech and percussion.

### 6.2 Crossfade and gain

The transition renderer applies $y=0.7(a\cos(\pi u/2)+b\sin(\pi u/2))$ for $u$ from zero through one. Both endpoints are reduced by roughly 3.10 dB. For identical full-scale inputs at the center the peak is $0.7\sqrt2\approx0.990$. The rail protection costs loudness at the ends. It does not constrain intersample peaks or later effects. The standalone controls.fade returns an untrimmed gain. Apply output trim only once.

For the production mixer choose constant power for unrelated material, linear for highly correlated duplicates, and a sharp cut curve for scratch use. Smooth manual changes in the sample domain. Keep PFL independent of the crossfader. A cue blend knob mixes the monitored deck and the main bus only on the headphone route.

### 6.3 Stem replacement and sidechain

Use four time-aligned components in an explicit order of vocals, drums, bass and remaining music. The example stemMix function sums selected samples using bit 0 through bit 3. All enabled is 15. Clearing the drum bit gives 13. Do not assume that a provider delivering a different number or order of parts follows this convention. Normalize its metadata before wiring.

For substitution, $y=V+B+M+(1-u)D+uR$, where $D$ is original drums and $R$ is a synchronized replacement. This formula assumes compatible levels. Check residual bleed, phase and peak headroom. If the replacement has a delayed plugin, compensate the remaining paths before summing. Prefer simultaneous gain ramps over an immediate switch.

A proposed ducking envelope uses $a=\exp(-1/(F_s\tau))$ with attack time while the detector rises and release time while it falls. Update $e_n=a e_{n-1}+(1-a)|x_n|$ and apply $g=10^{-D\min(1,e_n/E_0)/20}$ for positive reference $E_0$. The drum trigger can remain active while its audible return is muted. The envelope is design math, outside the supplied implementation.

### 6.4 Echo, waveform and controller edges

The delay tap is $D=\operatorname{round}(60F_s q/B)$ frames for a duration of $q$ beats. At 48 kHz and 120 BPM a dotted eighth is 0.75 beats or 18,000 frames. Initialize the delay memory to zero. Echo.tick uses $w[n]=x[n]+g w[n-D]$ and wet/dry interpolation. The feedback clamp keeps $|g|\le0.95$ for finite input controls. A full wet signal can still grow very loud. Limit the return and crossfade between two taps when tempo changes. A single abrupt delay change can click.

For $F$ frames and $W$ pixels, bin $i$ covers $[\lfloor iF/W\rfloor,\lfloor(i+1)F/W\rfloor)$. The overview combines signed extrema across channels so a narrow impulse survives zoom-out. Create a pyramid by merging adjacent minima and maxima for each resolution. Keep a transient line in source coordinates and draw the project grid using the active warp map. Cache by asset and analysis revision.

MIDI CC absolute values map to $v/127$. Pickup waits for the physical knob to cross the software value. Reset its state on bank changes. The relative function implements one convention where 1 is +1, 127 is −1 and 0 and 64 are neutral. Controllers using another encoding need a device profile. MIDI Note On with zero velocity must behave as release for gated actions. The inherited decoder ignores releases for toggle actions. Add a distinct release decoder before exposing momentary rolls to hardware.

| Existing mapping | Meaning |
|---|---|
| MIDI channel 1 / 2 | Select deck A / B in the caller using the status low nibble |
| Notes 36–43 | Pads 1–8, returned actions 3–10 |
| Note 44 / 45 | Play toggle / return home |
| CC 7 / 8 | Deck gain / crossfader, returned actions 11 / 12 |

The inherited controls module stores seconds in global stand-alone slots. The new Deck model stores beat positions per instance. In the DAW use the persistent source-frame cue as authority and derive the deck beat through Map.beat. Keep the old slots only for compatibility tests. Do not update both stores independently.

## 7. Three remix recipes for the DAW editor

### A. Save a transition as two clips and a print

Use two local sources with matching formats. Inspect their analysis, listen to the intended start points and confirm the tempo for each section. Render an eight-beat overlap with the command below. Import the receipt as two clip references at the same project beat. Apply the cosine and sine gain curves from section 6.2 and the same output trim. Keep the printed result muted on a comparison lane. If the user moves a marker, show a stale-render indicator and preserve the prior take. Receipt import and comparison lanes are host tasks. The command already produces audio and the two source ranges.

### B. Replace drums from the last complete bar

At project beat 19.7 in 4/4 with the downbeat at zero, the previous completed bar is [12,16). Capture its drum bus or source region. Set the new sampler clip to launch at beat 20. Verify the new slot is ready before fading out the existing drums. If capture finishes late, defer both actions to beat 24. This avoids an empty drum lane. The existing history and scheduling primitives provide the pieces. A host transaction must coordinate them.

### C. Turn a slip roll into an arrangement edit

Arm rolling capture on the post-deck path. At beat 8 start a half-beat roll and release at beat 11.25. Record the two gestures with project frame offsets, the current grid revision and the original read head. Create six complete half-beat regions, one quarter-beat tail and an uninterrupted region beginning at source beat 11.25. The printed version preserves any scratches or effects. The editable version allows the user to change the roll length later. Add crossfades at every discontinuity.

## 8. Run the code

Use Zig 0.14.1. The standard library APIs are pinned to that release. No previous source tree is needed. Create an empty working directory. Save each fenced Zig block under its heading. Alternatively, the following optional extraction command works in a POSIX shell from an empty subdirectory beneath the document. It only extracts the numbered appendix's Zig blocks. It overwrites matching filenames in that directory.

    awk '/^### File [a-z]+[.]zig$/ {name=$3} /^~~~zig$/ {copy=1;next} /^~~~$/ {if(copy)close(name);copy=0;next} copy {print > name}' ../Relay_DJ_Remix_Lab.md

Build from the extracted directory.

    zig test tests.zig
    zig build-exe main.zig -O ReleaseSafe -femit-bin=relay
    zig build-exe transition.zig -O ReleaseSafe -femit-bin=transition

Use executable names ending in .exe on Windows. Only the Zig compiler is needed to build. The shell is optional. The implementation is entirely native Zig.

### Analyze and correct a source

    ./relay analyze A.wav > A-analysis.json
    ./relay grid A.wav 120 0.250 > A-manual.json
    ./relay stretch A.wav A-faster.wav 0.9375

The second command exports a constant grid starting at exactly 0.250 seconds. It does not modify the original. The third requests a duration 93.75% as long, equivalent to 120 → 128 BPM for a steady source. Analysis returns duration_seconds, key, camelot, bpm and beats_seconds. Unknown estimates are null. The manual grid command still runs the key estimator.

### Render an overlap

    ./transition A.wav 0.25 120 B.wav 0.50 128 8 125 overlap.wav > overlap.json

| Argument | Meaning |
|---|---|
| A.wav, 0.25, 120 | Start A at 250 ms, use its confirmed 120 BPM section |
| B.wav, 0.50, 128 | Start B at 500 ms, use its confirmed 128 BPM section |
| 8, 125 | Overlap eight quarter-note beats at 125 BPM |
| overlap.wav | New PCM16 file containing the overlap only |
| overlap.json | Standard output redirected to a separate receipt |

At 48 kHz this selects frames [12000,204000) for A and [24000,204000) for B. It shortens A by a factor of 0.96 and lengthens B by 1.024. Both results contain 184320 frames. The rendered overlap takes 3.84 seconds. The input starts must be chosen manually. No intro, outro, automatic phrase finder or ongoing transport is implicit.

**File safeguards.** Use ordinary little-endian RIFF PCM16, 8–96 kHz, one or two channels. Input cap is 1 GiB per file. Both transition inputs must have matching channel count and rate. The worker reads whole files into memory. Choose modest file sizes. Output WAV creation is exclusive. Shell redirection can truncate existing JSON, so select new receipt names. Do not redirect output onto a source file. Audio exports omit metadata and dither. The parser expects aligned PCM and is intended for trusted local files. Do not run the file tools on the audio thread.

## 9. Test report and limits

Validation environment was Linux x86-64 and Zig 0.14.1. The 15 passing test entries include one import hook, four earlier control tests and ten functional test groups. The appendix includes all fixtures as Zig logic for the unit tests. No musical recording is included.

| Test | Observed result or enforced condition |
|---|---|
| 18-second steady synthetic clicks with 137 ms lead | 83 → 83.000, 120 → 119.998, 127.5 → 127.498, 155 → 155.004 BPM as printed |
| Beat phase | First estimated positions 134.4–134.7 ms. The detector timestamps the start of a short RMS window. |
| Isolated test triads | Major and relative minor wheel labels 8B and 8A |
| Silence and malformed input | Unknown tempo/key and rejection of a short invalid header |
| Opposite-polarity stereo tone at 440 Hz | 438.75, 439.00 and 440.00 Hz by simple rising-crossing count at duration factors 0.8, 1 and 1.25. These coarse counts are not a tuning benchmark. |
| Grid and transport | Round trip, invalid anchor order, capture bounds, roll release, pause and cue clear |
| Scheduling | Exact boundary, invalid quantum and phase-wrap correction direction |
| Other primitives | Circular history, stem mask, wheel adjacency, correlated crossfade, MIDI pickup, signed extrema and delay impulse |
| Additional CLI smoke test | Two six-second 48 kHz stereo generated test tones at 440 and 733 Hz with the command above produced 184320 frames. A separate WAV inspection measured 3.840000 seconds. |

**Observed false positive.** Running automatic analysis on that beatless two-tone overlap reported 60 BPM. The command's 125 BPM is a target duration supplied by the operator, not a measured rhythm in the tones. Treat detected values as suggestions. Store the render receipt and user-approved timing separately. A useful regression target is to abstain on steady tones, sustained pads and slow fades while retaining accurate click detection. Other outstanding tests include physical controllers, long variable-tempo sets, transients, listening evaluations, heavy plugin chains and recovery after device loss.

## 10. First integrated release

1. **Prove transport correctness.** Route two prepared local tracks through the DAW sample clock. Compare offline and live event times at 64, 128, 256 and 512 frames with a tempo change inside a block. Validate at 44.1 and 48 kHz. Each launch should be dispatched in exactly one callback.
2. **Make capture a single undo step.** Save editable source ranges, automation, rendered audio and stable IDs. Test reload after moving the project folder, relinking a source and changing its grid. Confirm missing media cannot silently select the wrong file.
3. **Add a native controller adapter.** Test a button, fader, shifted pad bank and relative jog encoder. Verify disconnect releases every held action. Route headphones independently. Protect deck load with an explicit override when audible.
4. **Measure streaming performance.** Log worst callback time, underruns and queue occupancy outside the callback. A 128-frame block at 48 kHz gives 2.667 ms for the whole graph. Run a sustained soak across seeks and grid changes before advertising live readiness.
5. **Evaluate by ear and against annotations.** Use authorized recordings with steady electronic drums, live drummers, sparse openings, syncopation, key changes and beatless passages. Report absolute tempo error, half/double errors, onset offsets, phase drift per minute, key confusion and abstention rates separately. Listen for transient doubling, image movement, cuts and ringing. A synthetic pass cannot establish club readiness.

## Appendix A — full native source

The CLI and tests are independent entry points. Source files use Zig 0.14.1. The old cue and MIDI primitives are retained in controls.zig. The application-level additions live in remix.zig and transition.zig.

### File main.zig

~~~zig
const std = @import("std");
const wav = @import("wav.zig");
const beats = @import("beats.zig");
const key = @import("key.zig");
const stretch = @import("stretch.zig");
comptime {
    if (@import("builtin").target.cpu.arch.endian() != .little) @compileError("Requires little-endian target");
}
pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = try std.process.argsAlloc(a);
    const eq = std.mem.eql;
    if (args.len < 3) {
        std.debug.print("relay analyze input.wav | grid input.wav bpm anchor_seconds | stretch input.wav output.wav duration_ratio\n", .{});
        return error.Usage;
    }
    const buf = try std.fs.cwd().readFileAlloc(a, args[2], 1024 * 1024 * 1024);
    const s = try wav.parse(buf);
    const out = std.io.getStdOut().writer();
    if (eq(u8, args[1], "stretch") and args.len == 5) {
        const data = try stretch.render(a, s, try std.fmt.parseFloat(f64, args[4]));
        return wav.write(args[3], .{ .rate = s.rate, .channels = s.channels, .data = data });
    }
    var g: ?beats.Grid = null;
    if (eq(u8, args[1], "grid") and args.len == 5) {
        const bpm = try std.fmt.parseFloat(f64, args[3]);
        const anchor = try std.fmt.parseFloat(f64, args[4]);
        if (!(bpm >= 20 and bpm <= 400 and anchor >= 0 and anchor < @as(f64, @floatFromInt(s.frames())) / @as(f64, @floatFromInt(s.rate)))) return error.BadGrid;
        g = .{ .bpm = bpm, .anchor = anchor, .score = 0 };
    } else if (eq(u8, args[1], "analyze") and args.len == 3) {
        g = try beats.detect(a, s);
    } else return error.Usage;
    const duration = @as(f64, @floatFromInt(s.frames())) / @as(f64, @floatFromInt(s.rate));
    try out.print("{{\"duration_seconds\":{d:.6},\"key\":", .{duration});
    if (key.detect(s)) |k| try out.print("\"{s} {s}\",\"camelot\":\"{d}{s}\"", .{ k.root, k.mode, k.camelot, k.letter }) else try out.writeAll("null,\"camelot\":null");
    if (g) |grid| {
        try out.print(",\"bpm\":{d:.3},\"beats_seconds\":[", .{grid.bpm});
        var i: usize = 0;
        while (grid.time(i) < duration) : (i += 1) {
            if (i != 0) try out.writeByte(',');
            try out.print("{d:.6}", .{grid.time(i)});
        }
        try out.writeAll("]}\n");
    } else try out.writeAll(",\"bpm\":null,\"beats_seconds\":[]}\n");
}
~~~

### File transition.zig

~~~zig
const std = @import("std");
const r = @import("remix.zig");
const wav = @import("wav.zig");
comptime {
    if (@import("builtin").target.cpu.arch.endian() != .little) @compileError("Use little-endian target");
}
fn number(arg: []const u8) !f64 {
    const v = try std.fmt.parseFloat(f64, arg);
    if (!std.math.isFinite(v)) return error.NonFinite;
    return v;
}
fn read(a: std.mem.Allocator, path: []const u8) !wav.Audio {
    return wav.parse(try std.fs.cwd().readFileAlloc(a, path, 1024 * 1024 * 1024));
}
fn region(id: u64, s: wav.Audio, start: f64, bpm: f64, n: f64) !r.Clip {
    if (bpm < 20 or bpm > 400 or n < 1 or n > 256) return error.BadRange;
    const p = [_]r.Marker{ .{ .beat = 0, .seconds = start }, .{ .beat = n, .seconds = start + n * 60 / bpm } };
    return r.Clip.capture(id, 1, s, try r.Map.init(&p), 0, n, 0);
}
pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = try std.process.argsAlloc(a);
    if (args.len != 10) {
        std.debug.print("transition A.wav startSecA bpmA B.wav startSecB bpmB beats targetBpm output.wav\n", .{});
        return error.Usage;
    }
    const left = try read(a, args[1]);
    const right = try read(a, args[4]);
    if (left.rate != right.rate or left.channels != right.channels) return error.FormatMismatch;
    const length = try number(args[7]);
    const bpm = try number(args[8]);
    const ca = try region(1, left, try number(args[2]), try number(args[3]), length);
    const cb = try region(2, right, try number(args[5]), try number(args[6]), length);
    const x = try r.conform(a, left, ca, bpm);
    const y = try r.conform(a, right, cb, bpm);
    if (x.len != y.len) return error.LengthMismatch;
    const ch = left.channels;
    for (x, y, 0..) |*v, w, i| {
        const t = @as(f64, @floatFromInt(i / ch)) / @as(f64, @floatFromInt(x.len / ch - 1));
        v.* = @intFromFloat(@round(r.blend(@floatFromInt(v.*), @floatFromInt(w), t)));
    }
    try wav.write(args[9], .{ .rate = left.rate, .channels = ch, .data = x });
    const out = std.io.getStdOut().writer();
    try std.json.stringify(.{ .source_a = args[1], .source_b = args[4], .clip_a = ca, .clip_b = cb, .sample_rate = left.rate, .target_bpm = bpm, .frames = x.len / ch }, .{}, out);
    try out.writeByte('\n');
}
~~~

### File remix.zig

~~~zig
const std = @import("std");
const wav = @import("wav.zig");
const stretch = @import("stretch.zig");
const A = std.mem.Allocator;
fn f(n: usize) f64 {
    return @floatFromInt(n);
}
fn valid(x: f64) bool {
    return std.math.isFinite(x);
}
pub const Marker = struct { beat: f64, seconds: f64 };
pub const Map = struct {
    points: []const Marker,
    pub fn init(p: []const Marker) !Map {
        if (p.len < 2) return error.ShortGrid;
        for (p, 0..) |v, i| {
            if (!valid(v.beat) or !valid(v.seconds) or v.seconds < 0) return error.BadGrid;
            if (i > 0 and (v.beat <= p[i - 1].beat or v.seconds <= p[i - 1].seconds)) return error.BadGrid;
        }
        return .{ .points = p };
    }
    // No extrapolation outside a hand-edited map.
    fn find(m: Map, x: f64, comptime from: []const u8, comptime to: []const u8) !f64 {
        const p = m.points;
        if (!valid(x) or x < @field(p[0], from) or x > @field(p[p.len - 1], from)) return error.OutOfMap;
        var lo: usize = 0;
        var hi = p.len - 1;
        while (hi - lo > 1) {
            const mid = (lo + hi) / 2;
            if (@field(p[mid], from) <= x) lo = mid else hi = mid;
        }
        const u = (x - @field(p[lo], from)) / (@field(p[hi], from) - @field(p[lo], from));
        return @field(p[lo], to) + u * (@field(p[hi], to) - @field(p[lo], to));
    }
    pub fn seconds(m: Map, b: f64) !f64 {
        return m.find(b, "beat", "seconds");
    }
    pub fn beat(m: Map, s: f64) !f64 {
        return m.find(s, "seconds", "beat");
    }
};
pub const Clip = struct {
    asset: u64,
    revision: u32,
    first: usize,
    end: usize,
    beats: f64,
    launch: f64,
    pub fn capture(asset: u64, rev: u32, s: wav.Audio, map: Map, b: f64, len: f64, launch: f64) !Clip {
        if (!(len > 0) or !valid(launch)) return error.BadClip;
        const first = @round(try map.seconds(b) * f(s.rate));
        const end = @round(try map.seconds(b + len) * f(s.rate));
        if (end > f(s.frames()) or end <= first) return error.BadClip;
        return .{ .asset = asset, .revision = rev, .first = @intFromFloat(first), .end = @intFromFloat(end), .beats = len, .launch = launch };
    }
};
// Commands are routed by the host at their scheduled output frame.
pub const Deck = struct {
    head: f64 = 0,
    shadow: f64 = 0,
    playing: bool = false,
    pads: [8]?f64 = .{null} ** 8,
    loop: ?struct { start: f64, len: f64, slip: bool } = null,
    pub fn pad(d: *Deck, i: u3, clear: bool) void {
        if (clear) {
            d.pads[i] = null;
            return;
        }
        if (d.pads[i]) |b| {
            d.loop = null;
            d.head = b;
            d.shadow = b;
        } else d.pads[i] = d.head;
    }
    pub fn begin(d: *Deck, len: f64, slip: bool) !void {
        if (!(len >= 1.0 / 64.0 and len <= 256) or d.loop != null) return error.BadLoop;
        d.shadow = d.head;
        d.loop = .{ .start = d.head, .len = len, .slip = slip };
    }
    pub fn release(d: *Deck) void {
        if (d.loop) |l| {
            if (l.slip) d.head = d.shadow;
        }
        d.loop = null;
        d.shadow = d.head;
    }
    pub fn jump(d: *Deck, beats: f64) void {
        d.loop = null;
        d.head = @max(0, d.head + beats);
        d.shadow = d.head;
    }
    pub fn advance(d: *Deck, delta: f64) void {
        if (!d.playing) return;
        d.head += delta;
        if (d.loop) |l| {
            d.head = l.start + @mod(d.head - l.start, l.len);
            if (l.slip) {
                d.shadow += delta;
                return;
            }
        }
        d.shadow = d.head;
    }
};
// First boundary on or after the request. Integer host PPQ ticks.
pub fn launchTick(t: u64, q: u64) !u64 {
    if (q == 0) return error.BadQuantum;
    return std.math.add(u64, t, (q - t % q) % q);
}
pub fn offset(frame: u64, start: u64, n: usize) ?usize {
    if (frame < start or frame - start >= n) return null;
    return @intCast(frame - start);
}
// At a half-beat tie choose the negative direction.
pub fn speed(master: f64, local: f64, target: f64, actual: f64) f64 {
    const delta = @mod(target - actual + 0.5, 1.0) - 0.5;
    return master / local * (1 + std.math.clamp(delta * 0.08, -0.02, 0.02));
}
pub fn harmonic(x: u8, y: u8, same_mode: bool) f64 {
    if (x < 1 or x > 12 or y < 1 or y > 12) return 0;
    const gap = @max(x, y) - @min(x, y);
    if (gap == 0) return if (same_mode) 1 else 0.9;
    return if (same_mode and (gap == 1 or gap == 11)) 0.8 else 0;
}
pub fn stemMix(samples: [4]f32, gains: [4]f32, enabled: u4) f32 {
    var sum: f32 = 0;
    for (samples, gains, 0..) |s, g, i| if (enabled & (@as(u4, 1) << @intCast(i)) != 0) {
        sum += s * g;
    };
    return sum;
}
// Retrospective stereo tap. Read on the owning worker or while stopped.
pub const Frame = [2]f32;
pub const History = struct {
    data: []Frame,
    next: usize = 0,
    count: usize = 0,
    pub fn push(h: *History, x: Frame) void {
        if (h.data.len == 0) return;
        h.data[h.next] = x;
        h.next = (h.next + 1) % h.data.len;
        h.count = @min(h.count + 1, h.data.len);
    }
    pub fn last(h: History, out: []Frame) !void {
        if (out.len > h.count) return error.NotEnoughHistory;
        for (out, 0..) |*x, i| x.* = h.data[(h.next + h.data.len - out.len + i) % h.data.len];
    }
};
pub fn blend(a: f64, b: f64, t: f64) f64 {
    const angle = std.math.clamp(t, 0, 1) * std.math.pi / 2;
    return 0.7 * (a * @cos(angle) + b * @sin(angle));
}
// Worker-only extraction and duration conform. Source remains immutable.
pub fn conform(alloc: A, s: wav.Audio, c: Clip, bpm: f64) ![]i16 {
    if (!(bpm >= 20 and bpm <= 400) or c.end > s.frames() or c.first >= c.end) return error.BadClip;
    const sub = wav.Audio{ .rate = s.rate, .channels = s.channels, .data = s.data[c.first * s.channels .. c.end * s.channels] };
    return stretch.render(alloc, sub, c.beats * 60 * f(s.rate) / bpm / f(sub.frames()));
}

// Additional building blocks for the host adapter.
pub const Pickup = struct {
    previous: ?u7 = null,
    latched: bool = false,
    pub fn feed(p: *Pickup, raw: u7, desired: u7) ?f32 {
        const lo = @min(raw, p.previous orelse raw);
        const hi = @max(raw, p.previous orelse raw);
        p.previous = raw;
        if (desired >= lo and desired <= hi) p.latched = true;
        return if (p.latched) @as(f32, @floatFromInt(raw)) / 127 else null;
    }
};
pub fn relative(raw: u7) i8 {
    if (raw == 0 or raw == 64) return 0;
    return if (raw < 64) @intCast(raw) else @as(i8, @intCast(raw - 64)) - 64;
}
pub const Bin = struct { min: i16 = 32767, max: i16 = -32768 };
pub fn overview(s: wav.Audio, bins: []Bin) !void {
    if (bins.len == 0 or bins.len > s.frames()) return error.BadBins;
    for (bins, 0..) |*b, i| {
        b.* = .{};
        const left = i * s.frames() / bins.len;
        const right = (i + 1) * s.frames() / bins.len;
        for (s.data[left * s.channels .. right * s.channels]) |v| {
            b.min = @min(b.min, v);
            b.max = @max(b.max, v);
        }
    }
}
pub const Echo = struct {
    line: []Frame,
    pos: usize = 0,
    pub fn tick(e: *Echo, x: Frame, delay: usize, feedback: f32, mix: f32) Frame {
        if (e.line.len == 0) return x;
        const read = (e.pos + e.line.len - std.math.clamp(delay, 1, e.line.len)) % e.line.len;
        const tap = e.line[read];
        var out: Frame = undefined;
        for (0..2) |c| {
            e.line[e.pos][c] = x[c] + tap[c] * std.math.clamp(feedback, -0.95, 0.95);
            out[c] = x[c] + (tap[c] - x[c]) * std.math.clamp(mix, 0, 1);
        }
        e.pos = (e.pos + 1) % e.line.len;
        return out;
    }
};
~~~

### File beats.zig

~~~zig
const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
pub const Grid = struct {
    bpm: f64,
    anchor: f64,
    score: f64,
    pub fn time(g: Grid, i: usize) f64 {
        return g.anchor + 60 * f(i) / g.bpm;
    }
    pub fn nearest(g: Grid, t: f64) f64 {
        return g.anchor + @max(0, @round((t - g.anchor) * g.bpm / 60)) * 60 / g.bpm;
    }
};
const Hit = struct { time: f64, weight: f64 };
// Fold attacks onto a circular beat. Weight the strongest neighborhood
// against both total attacks and expected beat count to reject double time.
fn evaluate(hits: []const Hit, bpm: f64) Grid {
    var bins = [_]f64{0} ** 64;
    const period = 60 / bpm;
    var total: f64 = 0;
    for (hits) |h| {
        const i: usize = @intFromFloat(@round(h.time / period * 64));
        bins[i % 64] += h.weight;
        total += h.weight;
    }
    var best: f64 = 0;
    var index: usize = 0;
    for (0..64) |i| {
        const v = bins[i] + 0.85 * (bins[(i + 63) % 64] + bins[(i + 1) % 64]) + 0.45 * (bins[(i + 62) % 64] + bins[(i + 2) % 64]);
        if (v > best) {
            best = v;
            index = i;
        }
    }
    var phase = f(index) / 64;
    var delta: f64 = 0;
    var mass: f64 = 0;
    for (hits) |h| {
        const d = h.time / period - phase;
        const r = d - @round(d);
        if (@abs(r) < 0.04) {
            delta += r * h.weight;
            mass += h.weight;
        }
    }
    if (mass > 0) phase += delta / mass;
    phase = @mod(phase, 1);
    if (phase > 0.99) phase = 0;
    const span = hits[hits.len - 1].time - hits[0].time;
    return .{ .bpm = bpm, .anchor = phase * period, .score = best / total * @sqrt(f(hits.len) / (1 + span / period)) };
}
pub fn detect(a: std.mem.Allocator, s: Audio) !?Grid {
    var hits = std.ArrayList(Hit).init(a);
    defer hits.deinit();
    const hop = s.rate / 200;
    var prev: f64 = 0;
    var avg: f64 = 0;
    var i: usize = 0;
    while (i + hop <= s.frames()) : (i += hop) {
        var energy: f64 = 0;
        for (s.data[i * s.channels .. (i + hop) * s.channels]) |v| {
            const x: f64 = @floatFromInt(v);
            energy += x * x;
        }
        const rms = @sqrt(energy / f(hop * s.channels)) / 32768;
        const flux = @max(0, rms - prev);
        if (flux > 0.006 and flux > avg * 3 and (hits.items.len == 0 or f(i) / f(s.rate) - hits.items[hits.items.len - 1].time > 0.06))
            try hits.append(.{ .time = f(i) / f(s.rate), .weight = @sqrt(flux) });
        prev = rms;
        avg = avg * 0.96 + flux * 0.04;
    }
    if (hits.items.len < 5) return null;
    const h = hits.items;
    var k: usize = 0;
    while (k < h.len and h[k].time - h[0].time < 30) : (k += 1) {}
    if (k < 5) return null;
    var best = Grid{ .bpm = 0, .score = 0, .anchor = 0 };
    for (0..2401) |j| {
        const g = evaluate(h[0..k], 60 + f(j) * 0.05);
        if (g.score > best.score) best = g;
    }
    const center = best.bpm;
    best.score = 0;
    for (0..201) |j| {
        const g = evaluate(h, std.math.clamp(center - 0.1 + f(j) * 0.001, 60, 180));
        if (g.score > best.score) best = g;
    }
    if (best.score < 0.25) return null;
    // Fit a line to aligned attacks to reduce accumulated grid drift.
    var count: f64 = 0;
    var sx: f64 = 0;
    var sy: f64 = 0;
    var xx: f64 = 0;
    var xy: f64 = 0;
    for (h) |hit| {
        const x = (hit.time - best.anchor) * best.bpm / 60;
        const j = @round(x);
        if (@abs(x - j) > 0.065) continue;
        count += 1;
        sx += j;
        sy += hit.time;
        xx += j * j;
        xy += j * hit.time;
    }
    if (count >= 5 and count * xx > sx * sx) {
        const period = (count * xy - sx * sy) / (count * xx - sx * sx);
        if (period > 0 and @abs(60 / period - best.bpm) < 0.2) {
            best.bpm = std.math.clamp(60 / period, 60, 180);
            best.anchor = @mod((sy - period * sx) / count, period);
            if (period - best.anchor < 0.005) best.anchor = 0;
        }
    }
    return best;
}
~~~

### File key.zig

~~~zig
const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
const names = [_][]const u8{ "C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B" };
const wheel = [_]usize{ 8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1 };
pub const Key = struct { root: []const u8, mode: []const u8, camelot: u8, letter: []const u8, margin: f64 };
pub fn detect(s: Audio) ?Key {
    const size = s.rate / 2;
    if (s.frames() < size) return null;
    const windows = @min(64, s.frames() / size);
    var chroma = [_]f64{0} ** 12;
    // Goertzel bank over Hann-windowed half-second segments.
    for (0..windows) |w| {
        const start = (s.frames() - size) * w / @max(1, windows - 1);
        var buf: [48000]f64 = undefined;
        for (0..size) |j| buf[j] = s.mono(start + j) * (0.5 - 0.5 * @cos(2 * std.math.pi * f(j) / f(size)));
        for (36..96) |note| {
            const hz = 440 * std.math.pow(f64, 2, (f(note) - 69) / 12);
            const c = 2 * @cos(2 * std.math.pi * hz / f(s.rate));
            var x: f64 = 0;
            var y: f64 = 0;
            for (buf[0..size]) |sample| {
                const z = sample + c * x - y;
                y = x;
                x = z;
            }
            chroma[note % 12] += @sqrt(@max(0, x * x + y * y - c * x * y));
        }
    }
    var sum: f64 = 0;
    for (chroma) |v| sum += v;
    if (sum < 0.001) return null;
    var best: f64 = -1;
    var second: f64 = -1;
    var winner: usize = 0;
    for (0..24) |k| {
        const third: usize = if (k < 12) 4 else 3;
        const score = (chroma[k % 12] + 0.92 * chroma[(k + third) % 12] + 0.88 * chroma[(k + 7) % 12]) / sum;
        if (score > best) {
            second = best;
            best = score;
            winner = k;
        } else second = @max(second, score);
    }
    const minor = winner >= 12;
    if (best < 0.34 or best - second < 0.012) return null;
    return .{ .root = names[winner % 12], .mode = if (minor) "minor" else "major", .camelot = @intCast(wheel[(winner + @as(usize, if (minor) 3 else 0)) % 12]), .letter = if (minor) "A" else "B", .margin = best - second };
}
~~~

### File stretch.zig

~~~zig
const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
// Normalized overlap correlation summed across channels, sharing one lag.
fn match(s: Audio, out: []i16, at: usize, start: usize, n: usize) f64 {
    var xy: f64 = 0;
    var xx: f64 = 0;
    var yy: f64 = 0;
    var j: usize = 0;
    while (j < n) : (j += 4) {
        for (0..s.channels) |c| {
            const x: f64 = @floatFromInt(out[(at + j) * s.channels + c]);
            const y: f64 = @floatFromInt(s.data[(start + j) * s.channels + c]);
            xy += x * y;
            xx += x * x;
            yy += y * y;
        }
    }
    return xy / @sqrt(1 + xx * yy);
}
pub fn render(a: std.mem.Allocator, s: Audio, ratio: f64) ![]i16 {
    if (!std.math.isFinite(ratio) or ratio < 0.5 or ratio > 2) return error.InvalidDurationRatio;
    if (ratio == 1) return a.dupe(i16, s.data);
    const hop = s.rate / 50;
    const radius = s.rate / 100;
    if (s.frames() < 4 * hop) return error.TooShort;
    const frames: usize = @intFromFloat(@round(f(s.frames()) * ratio));
    const out = try a.alloc(i16, frames * s.channels);
    @memcpy(out[0 .. 2 * hop * s.channels], s.data[0 .. 2 * hop * s.channels]);
    var at = hop;
    while (at + hop < frames) : (at += hop) {
        const n = @min(2 * hop, frames - at);
        const nominal: usize = @intFromFloat(@round(f(at) / ratio));
        const center = @min(nominal, s.frames() - n);
        const lo = center -| radius;
        const hi = @min(s.frames() - n, center + radius);
        var best = center;
        var score: f64 = -2;
        for ([_]usize{ 8, 1 }) |step| {
            var k = if (step == 8) lo else @max(lo, best -| 8);
            const end = if (step == 8) hi else @min(hi, best + 8);
            while (k <= end) : (k += step) {
                const v = match(s, out, at, k, hop) - 0.025 * @abs(f(k) - f(center)) / f(radius);
                if (v > score) {
                    score = v;
                    best = k;
                }
            }
        }
        for (0..n) |j| {
            const weight = if (j < hop) 0.5 - 0.5 * @cos(std.math.pi * f(j) / f(hop)) else 1;
            for (0..s.channels) |c| {
                const p = (at + j) * s.channels + c;
                const y: f64 = @floatFromInt(s.data[(best + j) * s.channels + c]);
                if (j >= hop) {
                    out[p] = s.data[(best + j) * s.channels + c];
                    continue;
                }
                const x: f64 = @floatFromInt(out[p]);
                out[p] = @intFromFloat(@round(x + (y - x) * weight));
            }
        }
    }
    return out;
}
~~~

### File controls.zig

~~~zig
const std = @import("std");
const N = 16384;
var pcm: [N]f32 = undefined;
var packed_pcm: [N]i16 = undefined;
var cues = [_][8]f64{[_]f64{-1} ** 8} ** 2;

export fn input() [*]f32 {
    return &pcm;
}
export fn encode(n: usize) [*]i16 {
    for (0..@min(N, n)) |i| {
        const f = std.math.clamp(pcm[i], -1, 1);
        packed_pcm[i] = if (std.math.isFinite(f)) @intFromFloat(@round(f * (if (f < 0) @as(f32, 32768) else @as(f32, 32767)))) else 0;
    }
    return &packed_pcm;
}
export fn peak(n: usize) f32 {
    var p: f32 = 0;
    for (pcm[0..@min(n, N)]) |s| p = @max(p, @abs(s));
    return p;
}
// Seconds survive changes in playback sample rate. Negative means empty.
export fn cue(deck: u32, slot: u32, seconds: f64, mode: u32) f64 {
    if (deck >= 2 or slot >= 8) return -1;
    const value = &cues[deck][slot];
    if (mode == 1) value.* = seconds;
    if (mode == 2) value.* = -1;
    return value.*;
}
export fn fade(x: f64) f64 {
    return @sin(std.math.clamp(x, 0, 1) * std.math.pi / 2.0);
}
// MIDI channels 1/2 target decks A/B. 1=play, 2=home, 3..10=cues,
// 11=volume, 12=crossfader. Ignore releases and unrelated messages.
export fn midi(status: u32, key: u32, value: u32) u32 {
    if ((status & 15) > 1 or value > 127) return 0;
    if (status & 240 == 144 and value > 0) {
        if (key == 44) return 1;
        if (key == 45) return 2;
        if (key >= 36 and key <= 43) return key - 33;
    }
    if (status & 240 == 176) {
        if (key == 7) return 11;
        if (key == 8) return 12;
    }
    return 0;
}
test "hot cues are isolated" {
    _ = cue(1, 0, 2.5, 1);
    try std.testing.expect(cue(0, 0, 0, 0) == -1 and cue(1, 0, 0, 0) == 2.5);
    try std.testing.expect(cue(1, 0, 0, 2) == -1);
}
test "midi release and channel filter" {
    try std.testing.expect(midi(145, 36, 90) == 3 and midi(144, 36, 0) == 0 and midi(146, 44, 1) == 0 and midi(176, 7, 0) == 11);
}
test "peak and clipping" {
    pcm[0] = -1.2;
    pcm[1] = 1;
    const s = encode(2);
    try std.testing.expect(s[0] == -32768 and s[1] == 32767 and peak(2) > 1);
}
test "equal power" {
    try std.testing.expectApproxEqAbs(@as(f64, 1), fade(0.5) * fade(0.5) * 2, 1e-10);
}
~~~

### File wav.zig

~~~zig
const std = @import("std");
pub const Audio = struct {
    rate: usize,
    channels: usize,
    data: []const i16,
    pub fn frames(s: Audio) usize {
        return s.data.len / s.channels;
    }
    pub fn mono(s: Audio, i: usize) f64 {
        const j = i * s.channels;
        return (@as(f64, @floatFromInt(s.data[j])) + @as(f64, @floatFromInt(s.data[j + s.channels - 1]))) / 65536;
    }
};
fn get(comptime T: type, b: []const u8, i: usize) T {
    return std.mem.readInt(T, b[i..][0..@sizeOf(T)], .little);
}
pub fn parse(b: []const u8) !Audio {
    if (b.len < 12 or !std.mem.eql(u8, b[0..4], "RIFF") or !std.mem.eql(u8, b[8..12], "WAVE")) return error.BadWave;
    var i: usize = 12;
    var rate: usize = 0;
    var ch: usize = 0;
    while (i + 8 <= b.len) {
        const tag = b[i..][0..4];
        const n: usize = get(u32, b, i + 4);
        i += 8;
        if (n > b.len - i) return error.Truncated;
        if (std.mem.eql(u8, tag, "fmt ")) {
            if (n < 16 or get(u16, b, i) != 1 or get(u16, b, i + 14) != 16) return error.NeedPCM16;
            rate = get(u32, b, i + 4);
            ch = get(u16, b, i + 2);
            if (ch < 1 or ch > 2 or rate < 8000 or rate > 96000) return error.UnsupportedFormat;
        }
        if (std.mem.eql(u8, tag, "data")) {
            if (@intFromPtr(b.ptr) % 2 != 0) return error.UnalignedBuffer;
            if (ch == 0 or n == 0 or n % (2 * ch) != 0) return error.InvalidFrames;
            return .{ .rate = rate, .channels = ch, .data = std.mem.bytesAsSlice(i16, @as([]align(2) const u8, @alignCast(b[i..][0..n]))) };
        }
        i += n + n % 2;
    }
    return error.MissingData;
}
pub fn write(path: []const u8, s: Audio) !void {
    const bytes = std.mem.sliceAsBytes(s.data);
    if (bytes.len > 4294967259) return error.TooLarge;
    const f = try std.fs.cwd().createFile(path, .{ .exclusive = true });
    defer f.close();
    errdefer std.fs.cwd().deleteFile(path) catch {};
    const w = f.writer();
    try w.writeAll("RIFF");
    try w.writeInt(u32, @intCast(bytes.len + 36), .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, 16, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u16, @intCast(s.channels), .little);
    try w.writeInt(u32, @intCast(s.rate), .little);
    try w.writeInt(u32, @intCast(s.rate * s.channels * 2), .little);
    try w.writeInt(u16, @intCast(s.channels * 2), .little);
    try w.writeInt(u16, 16, .little);
    try w.writeAll("data");
    try w.writeInt(u32, @intCast(bytes.len), .little);
    try w.writeAll(bytes);
}
~~~

### File tests.zig

~~~zig
const std = @import("std");
const wav = @import("wav.zig");
const beats = @import("beats.zig");
const key = @import("key.zig");
const stretch = @import("stretch.zig");
const a = std.testing.allocator;
const expect = std.testing.expect;
fn f(i: usize) f64 {
    return @floatFromInt(i);
}
test {
    _ = @import("controls.zig");
}
test "click grids with phase offset" {
    const rate = 44100;
    const data = try a.alloc(i16, rate * 18);
    defer a.free(data);
    for ([_]f64{ 83, 120, 127.5, 155 }) |tempo| {
        @memset(data, 0);
        var k: usize = 0;
        while (true) : (k += 1) {
            const j: usize = @intFromFloat((0.137 + 60 * f(k) / tempo) * rate);
            if (j + 200 >= data.len) break;
            @memset(data[j .. j + 200], 18000);
        }
        const grid = (try beats.detect(a, .{ .rate = rate, .channels = 1, .data = data })).?;
        std.debug.print(" {d} -> {d:.3}, offset {d:.4}s\n", .{ tempo, grid.bpm, grid.anchor });
        try expect(@abs(grid.bpm - tempo) < 0.12);
        try expect(@abs(grid.time(k - 1) - (0.137 + 60 * f(k - 1) / tempo)) < 0.012);
    }
}
test "isolated major and minor chord spectra" {
    const data = try a.alloc(i16, 48000);
    defer a.free(data);
    for ([_][3]f64{ .{ 261.626, 329.628, 391.995 }, .{ 220, 261.626, 329.628 } }, 0..) |freqs, k| {
        for (data, 0..) |*x, i| {
            var sum: f64 = 0;
            for (freqs) |hz| sum += @sin(2 * std.math.pi * hz * f(i) / 48000);
            x.* = @intFromFloat(sum * 5000);
        }
        const result = key.detect(.{ .data = data, .rate = 48000, .channels = 1 }).?;
        try expect(result.camelot == 8 and result.letter[0] == if (k == 0) @as(u8, 'B') else 'A');
    }
}
test "silence and truncated data" {
    const samples = [_]i16{0} ** 8000;
    const s = wav.Audio{ .rate = 8000, .channels = 1, .data = &samples };
    try expect(key.detect(s) == null and try beats.detect(a, s) == null);
    try std.testing.expectError(error.BadWave, wav.parse("junk"));
}
test "stereo WSOLA length pitch and phase" {
    const rate = 48000;
    const data = try a.alloc(i16, rate * 2);
    defer a.free(data);
    for (0..rate) |i| {
        data[i * 2] = @intFromFloat(15000 * @sin(2 * std.math.pi * 440 * f(i) / rate));
        data[i * 2 + 1] = -data[i * 2];
    }
    const s = wav.Audio{ .data = data, .channels = 2, .rate = rate };
    for ([_]f64{ 0.8, 1, 1.25 }) |ratio| {
        const y = try stretch.render(a, s, ratio);
        defer a.free(y);
        try expect(f(y.len) == f(data.len) * ratio);
        var n: usize = 0;
        for (1..y.len / 2) |j| {
            if (y[j * 2] >= 0 and y[j * 2 - 2] < 0) n += 1;
            try expect(y[j * 2] == -y[j * 2 + 1]);
        }
        std.debug.print(" duration {d}x -> {d:.2} Hz\n", .{ ratio, f(n) / ratio });
        try expect(@abs(f(n) / ratio - 440) < 3);
    }
}
const r = @import("remix.zig");
test "edited grid across tempo boundary and round trip" {
    const m = try r.Map.init(&.{ .{ .beat = 0, .seconds = 0 }, .{ .beat = 2, .seconds = 1 }, .{ .beat = 4, .seconds = 2.2 } });
    try expect(@abs(try m.seconds(3) - 1.6) < 1e-8);
    try expect(@abs(try m.beat(1.6) - 3) < 1e-8);
    try std.testing.expectError(error.OutOfMap, m.beat(-1));
    try std.testing.expectError(error.BadGrid, r.Map.init(&.{ .{ .beat = 0, .seconds = 0 }, .{ .beat = 1, .seconds = 0 } }));
    const samples = [_]i16{0} ** 20000;
    const c = try r.Clip.capture(7, 3, .{ .rate = 8000, .channels = 1, .data = &samples }, m, 1, 2, 4);
    try expect(c.first == 4000 and c.end == 12800 and c.launch == 4);
}
test "roll release, pad return and paused transport" {
    var d = r.Deck{ .head = 8, .playing = true };
    d.pad(0, false);
    try d.begin(0.5, true);
    d.advance(3.25);
    try expect(d.head == 8.25);
    d.release();
    try expect(d.head == 11.25);
    d.pad(0, false);
    try expect(d.head == 8);
    d.pad(0, true);
    try d.begin(2, false);
    d.advance(5);
    d.release();
    try expect(d.head == 9);
    d.jump(-4);
    d.playing = false;
    d.advance(2);
    try expect(d.head == 5);
}
test "block boundary, PPQ and feedback sign" {
    try expect(try r.launchTick(961, 960) == 1920 and try r.launchTick(960, 960) == 960);
    try expect(r.offset(128, 0, 128) == null and r.offset(128, 128, 128).? == 0);
    try expect(r.speed(120, 120, 0.02, 0.98) > 1 and r.speed(120, 120, 0.98, 0.02) < 1);
    try std.testing.expectError(error.BadQuantum, r.launchTick(1, 0));
}
test "retrospective wraparound" {
    var storage: [3]r.Frame = undefined;
    var h = r.History{ .data = &storage };
    var buf: [2]r.Frame = undefined;
    try std.testing.expectError(error.NotEnoughHistory, h.last(&buf));
    for (0..5) |j| h.push(.{ @floatFromInt(j), 0 });
    try h.last(&buf);
    try expect(buf[0][0] == 3 and buf[1][0] == 4);
}
test "stem bus, wheel wrap and correlated sum headroom" {
    try expect(r.stemMix(.{ 1, 2, 4, 8 }, .{ 1, 1, 1, 1 }, 5) == 5);
    try expect(r.harmonic(12, 1, true) == 0.8 and r.harmonic(8, 8, false) == 0.9);
    try expect(r.blend(1, 1, 0.5) < 1 and r.blend(1, 1, 0.5) > 0.98);
}
test "controller pickup, waveform tail and tempo echo" {
    var p = r.Pickup{};
    try expect(p.feed(50, 64) == null and p.feed(75, 64) != null);
    try expect(r.relative(127) == -1 and r.relative(1) == 1);
    var bins: [2]r.Bin = undefined;
    try r.overview(.{ .rate = 48000, .channels = 1, .data = &.{ 1, 2, 3, 4, -32768 } }, &bins);
    try expect(bins[1].min == -32768);
    var storage = [_]r.Frame{.{ 0, 0 }} ** 4;
    var e = r.Echo{ .line = &storage };
    _ = e.tick(.{ 1, 0 }, 2, 0.5, 1);
    _ = e.tick(.{ 0, 0 }, 2, 0.5, 1);
    try expect(e.tick(.{ 0, 0 }, 2, 0.5, 1)[0] == 1);
}
~~~
