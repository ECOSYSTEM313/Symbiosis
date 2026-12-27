# Relay DJ • real-time key lock and time stretching

**Native Zig 0.14.1 · modular DAW engineering guide · 27 December 2026**

## 1. The audible goal

Load a source at 120 BPM, follow a project at 128 BPM and leave the source in its original key. Keep the same deck, waveform, scratch controls and source grid. Press **K** to compare the pitch-preserving path with the ordinary variable-speed reader. Grab the waveform to scratch and release to return to key lock. When the project tempo changes, the beat grid and hot-cue coordinates must still mean the same thing.

This document contains the integrated source. It supersedes the previous Relay DJ Live Decks code for this experiment. Extract into a fresh directory. The deck, streamer, waveform, pitch-preserving processor, benchmark and tests use only Zig and its standard library. The optional desktop demo also links SDL2 for device and window access. No JavaScript, browser, plug-in host, external time-stretch library or prior project checkout is required.

**What was built.** The core is a stereo waveform-similarity overlap-add processor (WSOLA) for a seekable deck. It reads from a bounded, worker-fed sample cache. The audio callback computes successive short hops. A shared stereo match keeps both channels together. Position comes from the project clock and speed controller. Each hop advances internally at the natural pitch. A special rule helps align very sparse impulses. Tests exercise the complete reader, including tempo and phase control.

**Operating envelope.** Key lock handles forward speed factors from 0.5 through 2 at 44.1 or 48 kHz output. Try 0.90–1.10 first for exposed musical material. Wider ratios are useful tests and can introduce audible artifacts. Unsupported speeds or output rates use ordinary varispeed and count fallback frames. Touch scratching deliberately uses the reversible reader. The source loader reads standard PCM16 WAV files, mono or stereo at 8–96 kHz. This is a file-backed prototype, with no live microphone input, polyphonic pitch-shift effect, harmonic key detector or selectable formant adjustment. No existing DAW repository was changed.

| Section | Question |
|---|---|
| 2 | How do I run and audition it? |
| 3 | How are speed, duration, source rate and pitch related? |
| 4 | How does the stereo overlap engine actually work? |
| 5 | Why did a percussion test fail, and what changed? |
| 6 | How do synchronization, scratching and seeking interact? |
| 7 | Where does this sit in the modular DAW? |
| 8 | How much time and memory does the callback consume? |
| 9 | What was measured, and what still needs listening tests? |
| 10 | How would a phase-vocoder option extend this system? |
| Appendix | Eight complete Zig source listings |

## 2. Build, run and compare

### Extract in a clean directory

Copy each fenced Zig block under its file heading. An optional POSIX shell shortcut is below. Put the document one directory above the empty working directory. This writes files with the appendix names and overwrites any same-named files there.

    awk '/^### File [a-z]+[.]zig$/ {name=$3} /^~~~zig$/ {copy=1;next} /^~~~$/ {if(copy)close(name);copy=0;next} copy {print > name}' ../Relay_DJ_Key_Lock.md

Use Zig 0.14.1 on a 64-bit little-endian system. The build has no package downloads. Run the tests and the optional benchmark before attaching the audio device.

    zig test tests.zig
    zig run bench.zig -O ReleaseSafe
    zig run fixture.zig

The fixture program exclusively creates two short decaying pulse files. They make speed, alignment and transients easy to check. Move earlier files first if the names already exist. The pitch tests generate their own 440 Hz signals in memory. The test tones are engineering fixtures. No musical recording is bundled.

### Desktop A/B demo

Install the SDL2 development library for the demo. On Linux with SDL2 in the default linker search path:

    zig build-exe live.zig -O ReleaseSafe -lc -lSDL2
    ./live testA.wav 120 0 testB.wav 125 0 128

On macOS with the Homebrew SDL2 dylib, a possible command is

    zig build-exe live.zig -O ReleaseSafe -lc -L"$(brew --prefix sdl2)/lib" -lSDL2

Only the Linux build was exercised. The desktop adapter declares a small part of the SDL2 ABI directly. Check it against the installed SDK before shipping to another platform. The existing DAW can call the Zig processor without linking SDL. On a headless Linux machine, use the following smoke test.

    SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy ./live testA.wav 120 0 testB.wav 125 0 128 --smoke

The command accepts file A, A BPM, A anchor in seconds, file B, B BPM, B anchor in seconds and project BPM. The source BPM is the confirmed speed of the recording, independent of its sample rate. The anchors are source times of the intended beat zero. The standalone adapter accepts a fixed BPM per source and constant host BPM. The reusable deck also accepts ordered beat markers and a new host clock per block.

### Listening procedure

1. Start at a low monitor level. Use a local recording with a sustained tonal section and a second source with distinct drums. Use A and B separately before summing.
2. Press Q to launch both anchor positions on the next host beat. Move the crossfader fully left with the left arrow. Wait for it to settle.
3. Compare K off and on. With K off, the pitch rises as tempo increases. With K on, the tonal center should remain near the original. Listen for roughness, changes in attack shape and stereo motion. A dry source plus a stretched copy can comb-filter, so judge one lane at a time.
4. Press L to choose whether a scratch returns to the advancing position. Left-drag on a lane to scratch. Release and check the next beat. A right click seeks in the displayed source window. A distant seek may need a cache refill.
5. Test 120 → 124, 120 → 128 and 120 → 100 BPM. Keep the verified source BPM unchanged. Restart the desktop demo with the desired host BPM. The test harness separately exercises a running tempo change.
6. To hear the untreated tempo, turn S off. With no bend the transport then runs at unity and K should make little difference.

| Control | Meaning |
|---|---|
| A / B | Toggle the play request for one lane |
| Q | Schedule both anchor seeks and play commands on a shared project beat |
| S | Toggle tempo and phase following on both decks |
| K | Toggle key-lock request on both decks. Enabled at launch in the demo. |
| L | Toggle slip behavior, enabled initially |
| Z | Toggle whole-track or eight-second view |
| Left drag / right click | Relative scratch motion / absolute seek |
| Left and right arrows | Move crossfader |
| Escape | Close and join workers |

The purple stripe displays the **request**. During touch or fallback it can remain purple while the reversible path is active. Green shows requested sync. A red warning records any source starvation since launch. The white trace is the nominal transport cursor, not the exact start of the currently aligned grain. The smoke run prints cumulative stretch hops and unsupported-mode fallback frames for both decks.

## 3. Four different quantities

### Speed and duration

Let $B_s$ be source BPM, $B_h$ host BPM, $F_s$ source sample rate, $F_o$ output sample rate, and $v$ the dimensionless source-time speed. Ignoring phase correction for a moment,

$$v=\frac{B_h}{B_s},\qquad \alpha=\frac{T_{out}}{T_{in}}=\frac{1}{v},\qquad q=\frac{F_s}{F_o}.$$

The deck cursor advances $qv$ source frames per output frame. A finite source interval of $N_s$ frames has ideal output length $N_o=N_s/(qv)$. A render that emits samples while position is below the endpoint needs approximately the ceiling of this value, with any deliberate fade tail accounted for separately.

| Source → host BPM | Speed | Duration multiplier | Varispeed pitch shift |
|---|---:|---:|---:|
| 120 → 96 | 0.800000 | 1.250000 | −386.31 cents |
| 120 → 120 | 1.000000 | 1.000000 | 0 |
| 120 → 125 | 1.041667 | 0.960000 | +70.67 cents |
| 120 → 128 | 1.066667 | 0.937500 | +111.73 cents |
| 120 → 150 | 1.250000 | 0.800000 | +386.31 cents |

For a sinusoid $x[j]=\sin(2\pi f_0j/F_s)$, ordinary sampling at $j=nqv$ yields $y[n]=\sin(2\pi f_0vn/F_o)$. Thus $f_{out}=vf_0$ and the pitch error is $1200\log_2(v)$ cents. In a locked grain, sampling at $j=P+nq$ gives a phase offset dependent on $P$, but the oscillator frequency remains $f_0$. The difficult part is joining grains with different starting phases.

### One transport, two read trajectories

A tempting implementation sends the time stretcher's chosen alignment back into the beat counter. Every tiny lag then shifts the next anchor. A sequence of locally good matches can gradually move a kick off the grid. Relay keeps one ideal source-frame cursor and a separate temporary lag.

$$P_{n+1}=P_n+qv_n.$$

For a synthesis hop of $H$ output frames starting at $n_m=mH$,

$$P_{m+1}-P_m=q\sum_{i=0}^{H-1}v_{n_m+i}.$$

Here $P_m$ abbreviates the position at hop start. For a constant speed this becomes $qHv$. The grain read increment is still $q$. The alignment offset never changes the cursor. As a result the display, transport and slip can agree even when the selected grain departs locally from the nominal point.

Example for 44.1 kHz source, 48 kHz output and 120 → 128 BPM. The natural step is 0.91875 source frames. The transport step is 0.98. In a 960-frame hop, a natural-rate segment spans 882 source frames while nominal transport consumes 940.8. The next overlap reconciles that 58.8-frame difference, with double precision retaining the fractional remainder.

## 4. Deriving the streaming WSOLA engine

### 4.1 Fixed working set

| Symbol | Frames | Time at 48 kHz | Role |
|---|---:|---:|---|
| $H$ | 960 | 20 ms | New output per hop |
| $2H$ | 1,920 | 40 ms | One grain, including the next overlap |
| $R$ | 480 | 10 ms | Maximum search offset in either direction |
| $2H+2R$ | 2,880 | 60 ms | Temporary search lattice |
| $2H+R$ | 2,400 | 50 ms | Approximate forward extent from nominal cursor |
| Transition | 96 | 2 ms | Short held-sample blend on state changes |

The constants stay in output frames at 44.1 kHz, so a hop lasts 21.77 ms and the forward extent is about 54.42 ms. Source files can use a different sample rate. The cache must cover about $qR$ source frames behind the anchor and $q(2H+R)$ ahead, plus the interpolation support. At 96 kHz source and 48 kHz output, the forward reach is about 4,800 source frames. Crossing a 4,096-frame page is expected.

### 4.2 Natural-rate staging

At hop start, fill the temporary buffer with the original reader's four-point interpolation.

$$X_m[j,c]=\mathcal I_c(P_m+(j-R)q),\qquad 0\le j<2H+2R.$$

The channel index $c$ is left or right. Interpolation at source coordinate $p$ uses $u=p-\lfloor p\rfloor$ and neighboring samples $a,b,c,d$ starting at $\lfloor p\rfloor-1$.

$$\mathcal I(p)=b+\tfrac12u[(c-a)+u(2a-5b+4c-d+u(3(b-c)+d-a))].$$

This interpolator is compact and exact on integer sample locations. Cubic interpolation can overshoot and lacks an anti-alias low-pass. For high-rate sources, use a filtered sample-rate converter before evaluating final audio quality. During key lock the pitch-preserving path uses $q$ in this stage, not $qv$. On scratch the reversible path can travel much faster and needs stronger anti-alias protection.

Out-of-file coordinates produce zeros. A missing in-file page causes an aborted hop, a short output decay and a bounded retry. Those two cases have different meanings. Do not conflate missing disk data with silence in a valid file.

### 4.3 Stereo similarity

Let $T$ be the retained second half of the previous grain. Candidate start $k$ is an integer in $[0,2R]$, with natural center $R$. The shared match is

$$S(k)=\frac{\sum_{i,c}T[i,c]X_m[k+i,c]}{\sqrt{\sum_{i,c}T[i,c]^2\sum_{i,c}X_m[k+i,c]^2}}-0.004\frac{|k-R|}{R}.$$

Both energy sums cover the same sample subset as the numerator. An energy below $10^{-12}$ returns a rejected score. The normalized dot product favors a similar signed waveform, and the distance penalty mildly favors the transport neighborhood. The code keeps a single lag for the two channels. Matching a mono sum could erase a perfectly anti-phase test signal. Matching channels independently could alter the stereo image.

1. On the first hop after reset choose $R$. This avoids selecting a pre-cue start from stale history.
2. For later hops check the isolated-attack rule in section 5.
3. Otherwise evaluate the center with stride six. Accept a nearly exact center match above 0.9999999.
4. Scan offsets at four-frame spacing using every sixth overlap sample. There are 241 coarse starts, each comparing 160 stereo pairs.
5. Re-evaluate the center and up to nine starts around the best coarse position with every sample. Retain the best full-resolution score. If it is below 0.15, use the center.

The worst ordinary search compares up to $(1+241)160+10(960)=48,320$ stereo pairs per hop. The search is bounded. It can miss a better lag on dense, high-frequency material because the initial stage decimates the comparison. The center penalty, stride and threshold are prototype tuning choices.

### 4.4 Complementary overlap

For $0\le i<H$ set $u=i/(H-1)$, $w=3u^2-2u^3$. The weight and its first derivative meet the endpoints smoothly.

$$Y_m[i,c]=(1-w)T[i,c]+wX_m[k+i,c],$$

$$T_{next}[i,c]=X_m[k+H+i,c].$$

The first hop copies its first half directly. On later hops identical aligned samples pass with unity gain because the weights sum to one. Equal-power crossfading is appropriate for many unrelated tracks. Applying it to two identical overlaps would increase the midpoint amplitude. Opposite phases can still cancel, which is why matching precedes blending.

For uncorrelated, equal-power segments with variance $\sigma^2$, output power is approximately $[(1-w)^2+w^2]\sigma^2$, reaching half the input power at the midpoint. This explains possible level flutter when decorrelated noise cannot be aligned. A production engine could vary the normalization with bounded correlation estimates and explicit loudness tests.

### 4.5 Arbitrary block sizes

The audio callback can request fewer or more than 960 frames. Lock.pull consumes a single prepared output frame. When the cursor reaches H it rebuilds the next hop. A 128-frame callback may finish in the middle of a prepared hop. The next callback resumes there without clearing the tail. No heap allocation, lock waiting, file read or thread creation occurs in the processor.

A running tempo change immediately alters nominal transport increments. Already generated samples retain their previous local trajectory. The next build uses the newly integrated position. This gives up to roughly one hop of reaction granularity for smooth rate control. The overlap can retain content from an earlier grain beyond that. A hard seek, play transition, touch change or lock-mode switch invalidates the prepared hop immediately.

## 5. Attack preservation and a measured failure

A 440 Hz test cannot prove that a snare stays intact. An early version passed the pitch checks while an isolated attack at source frame 12,480 produced two pulses at 0.8×. The stronger copy arrived at output frame 15,168 with amplitude 0.800. A second copy arrived at 15,552 with amplitude 0.083. The ideal position was 15,600. At 1.25× the same attack landed at 10,320 instead of 9,984. Both tests used 48 kHz source and output.

### 5.1 Pin a sparse event to its intended local time

For each staged frame compute $E_j=L_j^2+R_j^2$. Let $j^*$ denote the maximum. Treat the event as exceptionally sparse only when $E_{max}\ge10^{-4}$ and $\sum E_j\le24 E_{max}$. For a single impulse this is true. A sustained tone occupies many more than 24 equivalent peak frames. This is a conservative energy concentration test, not a general drum classifier.

In output-rate lattice coordinates the peak sits at $d=j^*-R$ from the nominal point. A candidate shifted by $\ell$ places the event at $d-\ell$ within that grain. At locally constant speed the desired time is $d/v$. Equating the two gives

$$\ell=d(1-1/v),\qquad k=\operatorname{round}(R+\ell).$$

Apply the rule only on primed hops, for $0.75\le v\le1.33$, $d\ge0$ and $|\ell|\le R$. Otherwise use correlation. For a 0.8× expansion the required lag is negative. A positive lag moves a source attack earlier in output time. This local equation assumes nearly constant speed over the grain.

### 5.2 Regression check

| Speed | Ideal output frame | Revised output above amplitude 0.01 | Amplitude |
|---|---:|---:|---:|
| 0.8× | 15,600 | 15,600 only | 0.800 |
| 1.25× | 9,984 | 9,984 only | 0.800 |

The test checks count, time, level and whether the special path actually ran. Those measurements apply to the supplied isolated, equal-channel impulse. Dense hats, reverberant snares, kicks under bass, events near the file edges and attacks during a tempo ramp need independent tests. WSOLA can still smear, omit or double transients. For production percussion, track multiple onsets in absolute source coordinates, assign each a single target position, preserve a short neighborhood at natural speed and spread time correction across intervening low-energy spans.

## 6. Transport, scratch and lock handoff

### 6.1 Apply tempo correction once

The existing deck finds the active segment between ordered grid markers $(t_i,b_i)$, measured in seconds and beats. In the segment,

$$B_s=60\frac{b_{i+1}-b_i}{t_{i+1}-t_i},\qquad b_s(t)=b_i+(t-t_i)B_s/60.$$

With constant source BPM and anchor $a$, use $b_s=(t-a)B_s/60$. For a block with host beat $b_0$, frame $i$ has target beat $b_h=b_0+iB_h/(60F_o)$. Compute the shortest wrapped error and bounded speed correction.

$$e=((b_h-b_s+0.5)\bmod1)-0.5,$$

$$v=\frac{B_h}{B_s}[1+\operatorname{clip}(0.12e,-0.03,0.03)](1+\text{bend}).$$

Sync off means $v=1+\text{bend}$. The controller limits manual bend to ±8%. With lock active, speed changes alter the nominal hop positions and do not multiply the pitch inside each hop. With lock off, the ordinary reader follows the transport directly. Key lock alone never aligns phases, and phase sync alone does not retain pitch.

The nominal error wraps once per beat. This permits a correctly timed but musically wrong downbeat. Q explicitly restarts both deck anchors on a future host beat. A DAW integration should allow bar-level or phrase-level quantization and a verified beat-one marker.

### 6.2 Supported-speed boundary

A regression at 44.1 kHz input exposed numerical drift around 0.5× and 2×. Repeated source-step additions gave tiny fractional phase errors. An exact inequality could switch between readers at individual samples. The integrated branch applies a speed tolerance of $10^{-8}$ to each boundary. The sweep tests assert zero fallback frames for both nominal limits. This tolerance only addresses arithmetic noise. Real correction or bend outside the envelope will bypass the processor. For live performance, implement separate entry and exit thresholds with a short dwell time, or constrain the user speed slider to reserve phase-correction headroom.

### 6.3 State table

| Event | Nominal head | Stretch state | Audible policy |
|---|---|---|---|
| Start | Continues from selected cue | Clear old hop | Prime at center, 96-frame ramp |
| Steady sync / bend | Integrates current speed | Preserve overlap | Match at next hop |
| Toggle K | Continues advancing | Clear when active mode changes | Ramp to newly selected reader |
| Seek | Jumps to clamped source frame | Invalidate ready and tail | Re-prime, or decay during cold miss |
| Scratch contact | Copy nominal to shadow | Invalidate processor | Reversible natural platter behavior |
| Held scratch | Shadow advances if playing | Bypassed | Hand velocity controls direction and pitch |
| Release, slip on | Return to advanced shadow | Re-prime from new location | Ramp to forward reader |
| Release, slip off | Keep hand location | Re-prime locally | Phase correction can slowly pull back |
| Cache miss | Keep time moving | Invalidate and retry later | Decay last sample |
| EOF | Stop at source length | Clear remaining hop | Ramp toward silence |

The drag target moves by $F_s/400$ source frames per horizontal pixel. Requested scratch speed is $(p_{target}-p)/(0.006F_s)$ clamped to ±4. Velocity approaches it using $a=1-e^{-1/(0.003F_o)}$. The hand reader advances by $q$ times this signed velocity. Near rest a gain ramp reduces stationary DC. Retaining pitch in this path would defeat an intentional scratch gesture.

The current transition blends a held last amplitude into the new output for 96 frames, about 2 ms at 48 kHz. This is a bounded de-click treatment. A stronger future handoff could keep both readers running briefly, align their time origins and fade between actual waveforms. A cold slip return still needs a prefetched shadow neighborhood. A 96-frame ramp cannot hide a multi-page disk seek.

### 6.4 End effects and timing promises

The file-backed reader can look ahead without inserting 50 ms of FIFO silence at startup. That forward read requirement is distinct from hardware buffer latency, output scheduling latency and local displacement of transients. Do not report a fixed 50 ms playback delay solely because the search touches future samples. Measure end-to-end timing with a loopback and include host compensation where applicable.

Near EOF, out-of-file positions in the staged lattice become zero. Source position controls when playback stops even if there is a partial ready hop. Local timing near a stretched tail may be shortened or repeated. For exact offline export prepare a tail region, render the planned target length independently of device callback size and apply an explicit final taper. For continuous non-seekable inputs the processor needs real input buffering and a separate latency contract. An indefinitely running live input cannot supply forward speed above unity forever without exhausting its backlog.

## 7. Integrating the node into the modular DAW

    Audio asset + grid revision
         │
         ├──► analysis worker ──► immutable waveform summary
         └──► page worker ──► decoded stereo cache
                                      │
    Project clock ──► transport ──► source position ───┐
    MIDI / pads ────► offset events                    │
                                       ┌───────────────┴──────────────┐
                                       │                              │
                               WSOLA forward reader         variable signed reader
                                       │                              │
                                       └───────────┬──────────────────┘
                                              mode handoff
                                                   │
                                       pre-fader tap / deck strip
                                                   │
                                      sends / cues / performance print

The executable supplies the deck pair and a simple crossfader. The host owns hardware ports, record taps, automation, persistent sessions and the remaining mixer. Real-time key lock belongs inside each source reader before its independent inserts. A generic insert receiving only one current audio block has no authority to fetch the future media required for this algorithm.

### 7.1 Host wiring

1. Instantiate one Deck and one Cache per independently moving source. Keep the large cache on a stable heap allocation or preallocated engine arena. Grid markers must remain immutable while in use. Call Grid.validate before starting.
2. Initialize source_rate and frames from the media handle and set key_lock=true explicitly. The core preserves the legacy default false for compatibility. The demo requests it on both decks. Load the initial page range before starting the callback.
3. Supply Clock.beat at the beginning of each render slice, Clock.bpm and Clock.rate. Split at tempo changes, meter edits or transport discontinuities. Maintain absolute output timing in the DAW. The desktop adapter chunks its audio callback into slices of at most 256 frames.
4. Translate actions into a finite sorted slice of Event values. Each offset must satisfy $0\le i<N$. Carry an exact end-boundary event into the next block. Preserve deterministic ordering, especially seek before play. Validate all floats, positive rates and nonempty source lengths outside render. Invalidate stale events on transport epoch changes.
5. Supply a mutable stereo output slice. The deck writes every frame. Keep one render owner per cache. Fan out the same audio to monitoring, mixer and capture after render. A repeated call to the same deck for a second bus would advance time twice.
6. Publish read-only UI values through atomics or snapshots. In a DAW show requested, active, scratch bypass, range bypass and unavailable media separately. Avoid reading a live mutable Deck from the UI. Stop the callback before joining loaders and closing files.

### 7.2 Cache behavior under stress

The worker stores 16 pages of 4,096 stereo float frames in a direct-mapped cache. Each slot's tag distinguishes page numbers that map to the same physical allocation. A reader claims a slot at most once per slice, checks the full tag, and releases at slice end. The worker claims before writing and releases when publication is complete. There is no waiting in the callback. The single producer owns tag updates.

A failed staged read returns null without publishing an incomplete hop. The deck retries after 127 additional output samples, so repeated cold misses do not attempt a 2,880-frame build every sample. A failed frame decays the last output by 0.96. Upon successful recovery the deck begins a new ramp without clearing the freshly generated hop. The test verifies that the recovered cursor advances by exactly 256 frames.

Important limits of this design:

- The requested worker center follows the audible position at the end of a slice. A distant cue can arrive before its pages. Reserve hot-cue and slip-return windows or schedule early reads.
- The working buffer stages the entire search interval even on initial prime. A missing page outside the ultimately selected grain can still cause a miss.
- The encoder, file loader, and loading-time waveform scan never run on the audio callback. The demo scans both files before opening the device and does not implement background library indexing.
- The peak waveform represents nominal source time. It is not an exact view of the blended waveform. Show a captured print when editing individual rendered transients.

### 7.3 Stems, history and repeatable performances

Independently stretching stems with separate lags can separate a drum transient from the bass or alter cancellation between residual stems. For a synchronized stem group, score one lag over a combined reference or sum normalized evidence from each stem. Apply that lag and the same overlap window to every component. If a stem is muted, decide whether it remains in the alignment reference. Keeping the reference stable usually avoids sudden lag changes. This extension is not implemented by the stereo Lock.

For a reversible remix take, record asset identity, grid revision, host tempo segments, key-lock request events, scratch deltas, mode changes, source frames and any cache misses. Keep a post-reader PCM print for exact recall. A future algorithm update can change lag choices even when input metadata is identical. For diagnostics record one signed lag per hop, its reference position and the attack override flag. Queue that data to a worker rather than writing a log in the callback.

## 8. Memory and callback budget

### 8.1 State per deck

| Storage | Calculation | Bytes |
|---|---:|---:|
| Search work | 2,880 stereo f32 frames | 23,040 |
| Previous tail | 960 stereo f32 frames | 7,680 |
| Ready output | 960 stereo f32 frames | 7,680 |
| Raw DSP arrays | sum | 38,400 |
| Lock including state and padding, measured on Linux x86-64 | @sizeOf(Lock) | 38,432 |
| Source PCM cache excluding tags | 16 × 4,096 × 8 | 524,288 |
| Wave summary | 8,192 × two f32 extrema | 65,536 |

At 48 kHz the processor builds 50 new hops per second per playing deck. Two synchronized decks may both start a new hop in the same callback. Most callbacks just drain prepared samples. Benchmark the heavy callbacks separately from average cost. Triggering many seek or lock changes in one block can force multiple primes. Put a hard upper bound on accepted commands in the DAW adapter. The provided render function trusts its input slice.

| Output block | Deadline for the whole 48 kHz graph |
|---:|---:|
| 64 frames | 1.333 ms |
| 128 frames | 2.667 ms |
| 256 frames | 5.333 ms |
| 512 frames | 10.667 ms |

### 8.2 Reproducible benchmark

bench.zig renders 2,048 pairs of 128-frame blocks against a populated in-memory cache. Both lanes use 120 → 132 BPM with two different channel frequencies and start their hop builds together. Repeated seeks keep the experiment within the cache. It measures the two deck calls and a small output checksum. It excludes storage, display, operating-system audio service, the rest of the DAW, and device latency.

One Linux x86-64 ReleaseSafe run measured **5.738 µs median, 265.209 µs at the reported 99th percentile, and 318.199 µs maximum** for the pair. Both miss counters were zero. These measurements are from a short virtualized run, not a guaranteed latency limit. The maximum varies under scheduling pressure. The timer and sorting live in a benchmark executable. They are not part of the audio callback.

For a product build, measure under actual CPU contention and disk traffic. Check the longest callback, underflows, worker stalls, scheduler preemption and queue lengths over a long set. A practical next optimization is to preprocess candidate energies, SIMD-vectorize the stereo dot products and spread the search across a short prefetch horizon. Establish whether the target platform is CPU-bound or I/O-bound before adding complexity.

## 9. Validation log

All 17 Zig test entries passed. The first nine cover the original deck including variable-grid phase, page boundaries, scratch, slip, recovery, sample-rate conversion, EOF, raster drawing and block independence. The additional eight exercise lock-specific behavior.

### 9.1 Pitch sweep

Each case used a 440 Hz sine, opposite polarities on left and right, 28,800 frames of output at 48 kHz and a 1,920-frame startup exclusion. Rising zero crossings are interpolated between adjacent samples. For $M$ crossings at positions $r_1$ through $r_M$,

$$\hat f=F_o\frac{M-1}{r_M-r_1},\qquad \Delta c=1200\log_2(\hat f/440).$$

| Speed | 48 kHz source, Hz | 44.1 kHz source, Hz | Error in cents, rounded |
|---:|---:|---:|---:|
| 0.50 | 440.119 | 440.119 | +0.469 |
| 0.80 | 440.076 | 440.076 | +0.299 |
| 1.00 | 440.000 | 440.000 | 0.000 |
| 1.06667 | 439.976 | 439.976 | −0.094 |
| 1.25 | 439.909 | 439.909 | −0.358 |
| 1.50 | 439.881 | 439.881 | −0.470 |
| 2.00 | 440.091 | 440.091 | +0.358 |

The unlocked 1.25× control was within 0.05 Hz of 550 Hz. The locked case was 439.909 Hz. The test tolerance is five cents. Each sweep case checks no unsupported fallback, no cache misses, expected transport position and exact opposite channel signs. The largest absolute error printed here is 0.470 cents. These are sustained single-frequency measurements. A zero-crossing frequency estimate cannot establish vocal quality, stable phase on a full mix, low sidebands or absence of flams.

### 9.2 Other regression coverage

| Check | Expected behavior |
|---|---|
| Tempo change | Switch from 96 to 144 BPM at output frame 12,000 on a 120 BPM source. The final nominal head is frame 24,000 after 24,000 output frames. Both steady portions remain near 440 Hz. |
| Callback slicing | Compare 64-frame and 251-frame partitions through the same tempo switch. Left samples agree within 0.000001 on the synthetic signal. |
| Starvation | Hold a cache page unavailable for 256 samples, restore it and verify priming plus recovery. |
| Touch, release, seek, EOF | Enter touch mid-block. Release and ensure a fresh grain. Seek near the end and stop cleanly. |
| Unsupported speed | A 2.5× request counts 512 fallback frames with no WSOLA hops. |
| Duration at 44.1 kHz output | One source second at 120 → 128 BPM ends within the expected 128-frame reporting block around 41,343.75 output frames. |
| Silence after seek | No old prepared samples survive the 96-frame transition. |
| Impulse placement | One isolated attack remains one at both selected test ratios. |

The integrated SDL dummy run with generated inputs and a 128 BPM host delivered 390 callbacks and 99,840 output frames. Both lanes built 104 hops each, with zero source misses and zero unsupported fallback frames. The callback count depends on the scheduler. This verifies the assembled path under a dummy backend. No physical sound card, microphone, controller, club system or human listening panel was used.

### 9.3 Acceptance tests still needed

Use recordings you own or are authorized to test. Compare a synchronized bypass at equivalent loudness with key lock on. Save each impression with the source, tempo ratio, device, sample rate and algorithm version.

- **Dry percussion** — count secondary peaks, inspect transient amplitude and measure deviation from the desired onset time.
- **Sustained bass** — audition at least 40, 55 and 82 Hz. A 20 ms overlap contains less than one cycle at 40 Hz. Evaluate a longer low-frequency window.
- **Vocal and choir** — listen for doubled consonants, metallic beating, wandering formants and unstable vibrato. WSOLA performs no explicit formant analysis.
- **Stereo ambience** — inspect interchannel delay and mono fold-down while changing speed. Opposite-polarity tones cover one special case.
- **Tempo automation** — sweep and step the ratio. Measure correction near the 0.5× and 2× boundaries. Test frequent lock toggles, loops and severe seeks.
- **Hardware stress** — test low buffer settings, physical MIDI/jog control, cue and main outputs, recording taps and cache eviction over an extended set.

## 10. Alternative quality mode for future development

For longer harmonic structures a phase-vocoder implementation could be compared against this time-domain processor. The equations below are a future design. There is no FFT or spectral mode in the appended code.

For FFT length $N$, analysis hop $H_a$, synthesis hop $H_s$ and bin center $\omega_k=2\pi k/N$, compute windowed complex spectra and remove expected phase travel.

$$X_m[k]=\sum_{n=0}^{N-1}x[n+mH_a]w[n]e^{-j2\pi kn/N},$$

$$\delta_m[k]=\operatorname{wrap}_{[-\pi,\pi)}(\angle X_m[k]-\angle X_{m-1}[k]-\omega_kH_a),$$

$$\hat\omega_m[k]=\omega_k+\delta_m[k]/H_a,\qquad \theta_m[k]=\theta_{m-1}[k]+H_s\hat\omega_m[k].$$

Synthesize $|X_m[k]|e^{j\theta_m[k]}$ using an inverse FFT. Overlap-add with normalization by the sum of aligned analysis/synthesis window products. Preserve real-signal conjugate symmetry. For source-rate-converted data at the output sample rate, a constant $v$ implies $H_a=vH_s$. If rounded frame positions are used for a changing speed, measure the actual analysis displacement for each phase update. Avoid division by zero at stops. Freeze or reset on discontinuities.

A next experiment would estimate spectral peaks on shared stereo evidence, propagate the reference peak phase, preserve interchannel phase differences and reset selected bins at detected attacks. Use an identical transport trajectory and latency-aligned crossover for comparisons. Splitting harmonic and percussive material adds latency and can damage reconstruction if gains and alignment change independently. Keep the current implementation as the baseline and measure the audible gain before committing a second backend.

### Reading references

- [Driedger and Müller, A Review of Time-Scale Modification of Music Signals](https://www.cs.bu.edu/fac/snyder/cs583/Literature%20and%20Resources/AReviewOfTimeScaleModification.pdf) covers time-domain and spectral methods and transient failure modes.
- [SoundTouch technical overview](https://surina.net/soundtouch/) distinguishes playback rate, pitch and duration. No SoundTouch code is linked.
- [SDL2 audio device interface](https://wiki.libsdl.org/SDL2/SDL_OpenAudioDevice) and [audio specification](https://wiki.libsdl.org/SDL2/SDL_AudioSpec) describe the host boundary.
- Earlier project notes, *Relay DJ Remix Lab* and *Relay DJ Live Decks*, explain the offline tooling and the original variable-speed transport. This file includes the source needed for this build.

## Appendix • complete source

| File | Responsibility |
|---|---|
| lock.zig | Fixed-memory stereo WSOLA, sparse onset timing and hop cursor |
| deck.zig | Clock, grid, reversible reader, scratch, lock selection and event rendering |
| stream.zig | PCM16 file access, page publication, worker thread and reader leases |
| wave.zig | Peak summaries and native waveform raster |
| live.zig | SDL2 two-deck adapter, keyboard, pointer and smoke mode |
| tests.zig | Seventeen regression tests |
| bench.zig | Timing experiment for two synchronized decks |
| fixture.zig | Optional WAV generator for the demo |

All eight files belong in the same directory. Each listing is complete.

### File lock.zig

~~~zig
const std = @import("std");
const s = @import("stream.zig");
const Frame = s.Frame;
pub const H = 960;
pub const R = 480;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
pub const Lock = struct {
    tail: [H]Frame = undefined,
    ready: [H]Frame = undefined,
    work: [2 * H + 2 * R]Frame = undefined,
    cursor: usize = H,
    primed: bool = false,
    last_lag: i32 = 0,
    hops: u64 = 0,
    anchors: u64 = 0,
    pub fn reset(k: *Lock) void {
        k.cursor = H;
        k.primed = false;
        k.last_lag = 0;
    }
    fn score(k: *const Lock, base: usize, comptime stride: usize) f64 {
        var xx: f64 = 0;
        var yy: f64 = 0;
        var xy: f64 = 0;
        var i: usize = 0;
        while (i < H) : (i += stride) {
            inline for (0..2) |ch| {
                const x: f64 = k.tail[i][ch];
                const y: f64 = k.work[base + i][ch];
                xy += x * y;
                xx += x * x;
                yy += y * y;
            }
        }
        if (xx < 1e-12 or yy < 1e-12) return -2;
        return xy / @sqrt(xx * yy) - 0.004 * @abs(f(base) - R) / R;
    }
    fn choose(k: *const Lock) usize {
        var best: usize = R;
        var value = k.score(R, 6);
        if (value > 0.9999999) return R;
        var j: usize = 0;
        while (j <= 2 * R) : (j += 4) {
            const q = k.score(j, 6);
            if (q > value) {
                best = j;
                value = q;
            }
        }
        var fine: usize = R;
        value = k.score(R, 1);
        for (best -| 4..@min(2 * R, best + 4) + 1) |i| {
            const q = k.score(i, 1);
            if (q > value) {
                fine = i;
                value = q;
            }
        }
        return if (value < 0.15) R else fine;
    }
    // Only pin exceptionally sparse attacks. Dense material stays on WSOLA.
    fn transient(k: *Lock, speed: f64) ?usize {
        if (speed < 0.75 or speed > 1.33) return null;
        var peak: f64 = 0;
        var total: f64 = 0;
        var where: usize = 0;
        for (k.work, 0..) |v, i| {
            const power = @as(f64, v[0]) * v[0] + @as(f64, v[1]) * v[1];
            if (power > peak) {
                peak = power;
                where = i;
            }
            total += power;
        }
        if (peak < 0.0001 or peak * 24 < total) return null;
        const dt = f(where) - R;
        if (dt < 0) return null;
        const lag = dt * (1 - 1 / speed);
        if (@abs(lag) > R) return null;
        k.anchors +|= 1;
        return @intFromFloat(@round(R + lag));
    }
    // Read a natural-rate lattice around the transport position.
    // Padding at file boundaries is valid. A missing interior page is not.
    fn build(k: *Lock, l: *s.Lease, pos: f64, n: usize, ratio: f64, speed: f64, comptime read: anytype) bool {
        for (&k.work, 0..) |*dst, i| {
            const p = pos + (f(i) - R) * ratio;
            if (p < 0 or p >= f(n)) {
                dst.* = s.zero;
                continue;
            }
            dst.* = read(l, p, n) orelse return false;
        }
        const base = if (k.primed) (k.transient(speed) orelse k.choose()) else R;
        k.last_lag = @as(i32, @intCast(base)) - R;
        for (0..H) |i| {
            const t: f32 = @floatCast(f(i) / (H - 1));
            const w = t * t * (3 - 2 * t);
            inline for (0..2) |ch| {
                const x = k.work[base + i][ch];
                k.ready[i][ch] = if (k.primed) k.tail[i][ch] + w * (x - k.tail[i][ch]) else x;
            }
            k.tail[i] = k.work[base + H + i];
        }
        k.cursor = 0;
        k.primed = true;
        k.hops +|= 1;
        return true;
    }
    pub fn pull(k: *Lock, l: *s.Lease, pos: f64, n: usize, ratio: f64, speed: f64, comptime read: anytype) ?Frame {
        if (k.cursor == H and !k.build(l, pos, n, ratio, speed, read)) {
            k.reset();
            return null;
        }
        const v = k.ready[k.cursor];
        k.cursor += 1;
        return v;
    }
};
~~~

### File deck.zig

~~~zig
const std = @import("std");
const stream = @import("stream.zig");
const Frame = stream.Frame;
pub fn f(x: usize) f64 {
    return @floatFromInt(x);
}
pub const Marker = struct { beat: f64, seconds: f64 };
pub const Grid = struct {
    bpm: f64,
    anchor: f64 = 0,
    markers: []const Marker = &.{},
    pub fn validate(g: Grid) !void {
        if (!(g.bpm >= 20 and g.bpm <= 400) or !std.math.isFinite(g.anchor) or g.markers.len == 1) return error.BadGrid;
        for (g.markers, 0..) |m, i| {
            if (!std.math.isFinite(m.seconds) or !std.math.isFinite(m.beat)) return error.BadGrid;
            if (i > 0) {
                const prev = g.markers[i - 1];
                const delta = m.seconds - prev.seconds;
                const bpm = 60 * (m.beat - prev.beat) / delta;
                if (!(delta > 0 and bpm >= 20 and bpm <= 400)) return error.BadGrid;
            }
        }
    }
    pub fn at(g: Grid, t: f64) struct { beat: f64, bpm: f64 } {
        const p = g.markers;
        if (p.len == 0) return .{ .beat = (t - g.anchor) * g.bpm / 60, .bpm = g.bpm };
        var lo: usize = 0;
        var hi = p.len - 1;
        while (hi - lo > 1) {
            const mid = (hi + lo) / 2;
            if (p[mid].seconds <= t) lo = mid else hi = mid;
        }
        const slope = (p[hi].beat - p[lo].beat) / (p[hi].seconds - p[lo].seconds);
        return .{ .beat = p[lo].beat + (t - p[lo].seconds) * slope, .bpm = 60 * slope };
    }
};
pub const Clock = struct { beat: f64, bpm: f64, rate: usize };
pub const Op = union(enum) { lock: bool, play: bool, sync_on: bool, seek: f64, touch: bool, drag: f64, bend: f64, slip: bool };
pub const Event = struct { offset: usize, op: Op };
pub fn phase(target: f64, actual: f64) f64 {
    return @mod(target - actual + 0.5, 1.0) - 0.5;
}
pub fn cubic(a: f32, b: f32, c: f32, d: f32, x: f32) f32 {
    return b + 0.5 * x * ((c - a) + x * ((2 * a - 5 * b + 4 * c - d) + x * (3 * (b - c) + d - a)));
}
fn sample(l: *stream.Lease, pos: f64, n: usize) ?Frame {
    const j: usize = @intFromFloat(pos);
    const a = l.get(j -| 1) orelse return null;
    const b = l.get(j) orelse return null;
    const c = l.get(@min(j + 1, n - 1)) orelse return null;
    const d = l.get(@min(j + 2, n - 1)) orelse return null;
    const frac: f32 = @floatCast(pos - f(j));
    var y: Frame = undefined;
    for (0..2) |i| y[i] = cubic(a[i], b[i], c[i], d[i], frac);
    return y;
}
pub const Deck = struct {
    key_lock: bool = false,
    engine: @import("lock.zig").Lock = .{},
    locked: bool = false,
    fallback_frames: u64 = 0,
    retry: usize = 0,
    grid: Grid,
    source_rate: usize,
    frames: usize,
    pos: f64 = 0,
    shadow: f64 = 0,
    velocity: f64 = 0,
    target: f64 = 0,
    playing: bool = false,
    synced: bool = false,
    touched: bool = false,
    slip: bool = true,
    bend: f64 = 0,
    starving: bool = false,
    misses: u64 = 0,
    last: Frame = stream.zero,
    origin: Frame = stream.zero,
    fade: usize = 0,
    fn transition(d: *Deck) void {
        d.engine.reset();
        d.retry = 0;
        d.origin = d.last;
        d.fade = 96;
    }
    pub fn apply(d: *Deck, op: Op) void {
        switch (op) {
            .lock => |v| d.key_lock = v,
            .play => |v| {
                if (v != d.playing) d.transition();
                d.playing = v;
            },
            .sync_on => |v| d.synced = v,
            .slip => |v| d.slip = v,
            .bend => |v| d.bend = std.math.clamp(v, -0.08, 0.08),
            .seek => |p| {
                d.pos = std.math.clamp(p, 0, f(d.frames - 1));
                d.target = d.pos;
                d.shadow = d.pos;
                d.transition();
            },
            .touch => |on| {
                if (on == d.touched) return;
                if (on) {
                    d.target = d.pos;
                    d.shadow = d.pos;
                    d.velocity = 0;
                } else if (d.slip) {
                    d.pos = d.shadow;
                }
                d.touched = on;
                d.transition();
            },
            .drag => |delta| if (d.touched) {
                d.target = std.math.clamp(d.target + delta, 0, f(d.frames - 1));
            },
        }
    }
    // All public inputs are validated by the host. No I/O in render.
    pub fn render(d: *Deck, c: *stream.Cache, clock: Clock, events: []const Event, out: []Frame) void {
        var l = stream.Lease{ .cache = c };
        defer l.release();
        const ratio = f(d.source_rate) / f(clock.rate);
        const alpha = 1 - @exp(-1 / (0.003 * f(clock.rate)));
        var e: usize = 0;
        for (out, 0..) |*y, i| {
            while (e < events.len and events[e].offset == i) : (e += 1) d.apply(events[e].op);
            const base = if (d.touched) d.shadow else d.pos;
            const grid = d.grid.at(base / f(d.source_rate));
            const master = clock.beat + f(i) * clock.bpm / (60 * f(clock.rate));
            const drift = phase(master, grid.beat);
            const speed = if (d.synced) clock.bpm / grid.bpm * (1 + std.math.clamp(drift * 0.12, -0.03, 0.03)) else 1;
            const step = ratio * speed * (1 + d.bend);
            if (d.touched) {
                const wanted = std.math.clamp((d.target - d.pos) / (0.006 * f(d.source_rate)), -4, 4);
                d.velocity += alpha * (wanted - d.velocity);
            }
            const active = if (d.touched) @abs(d.velocity) > 0.001 else d.playing;
            const requested = d.key_lock and !d.touched and d.playing;
            const use = requested and speed * (1 + d.bend) >= 0.5 - 1e-8 and speed * (1 + d.bend) <= 2.0 + 1e-8 and (clock.rate == 48000 or clock.rate == 44100);
            if (requested and !use) d.fallback_frames +|= 1;
            if (use != d.locked) {
                d.transition();
                d.locked = use;
            }
            var v = stream.zero;
            if (active and d.pos >= 0 and d.pos < f(d.frames)) {
                const current = if (use) blk: {
                    if (d.retry > 0) {
                        d.retry -= 1;
                        break :blk @as(?Frame, null);
                    }
                    const got = d.engine.pull(&l, d.pos, d.frames, ratio, speed * (1 + d.bend), sample);
                    if (got == null) d.retry = 127;
                    break :blk got;
                } else sample(&l, d.pos, d.frames);
                if (current) |x| {
                    if (d.starving) {
                        d.origin = d.last;
                        d.fade = 96;
                        d.starving = false;
                    }
                    const gain: f32 = if (d.touched) @floatCast(@min(1, @abs(d.velocity) * 15)) else 1;
                    for (0..2) |k| v[k] = x[k] * gain;
                } else {
                    d.misses +|= 1;
                    d.starving = true;
                    for (0..2) |k| v[k] = d.last[k] * 0.96;
                    d.fade = 0;
                }
            }
            if (d.fade > 0) {
                const w = @as(f32, @floatFromInt(d.fade)) / 96;
                for (0..2) |k| v[k] = w * d.origin[k] + (1 - w) * v[k];
                d.fade -= 1;
            }
            y.* = v;
            d.last = v;
            if (d.touched) {
                if (d.playing) d.shadow = @min(f(d.frames), d.shadow + step);
                d.pos = std.math.clamp(d.pos + d.velocity * ratio, 0, f(d.frames - 1));
            } else if (d.playing) {
                d.pos = @min(f(d.frames), d.pos + step);
                if (d.pos >= f(d.frames)) {
                    d.playing = false;
                    d.transition();
                }
            }
        }
        c.wanted.store(@as(usize, @intFromFloat(@min(d.pos, f(d.frames - 1)))) / stream.N, .release);
    }
};

// Nearest frame to the next host beat, relative to the transport epoch.
pub fn nextBeat(frame: usize, rate: usize, bpm: f64) usize {
    const span = 60 * f(rate) / bpm;
    const k = @floor(f(frame) / span);
    const here: usize = @intFromFloat(@round(k * span));
    if (here >= frame) return here;
    return @intFromFloat(@round((k + 1) * span));
}
~~~

### File stream.zig

~~~zig
const std = @import("std");
pub const Frame = [2]f32;
pub const zero = Frame{ 0, 0 };
pub const N = 4096;
pub const K = 16;
pub const Atomic = std.atomic.Value;
fn int(comptime T: type, b: []const u8) T {
    return std.mem.readInt(T, b[0..@sizeOf(T)], .little);
}
fn read(file: std.fs.File, b: []u8, at: u64) !void {
    if (try file.preadAll(b, at) != b.len) return error.Truncated;
}
pub const Source = struct {
    file: std.fs.File,
    rate: usize,
    channels: usize,
    frames: usize,
    base: u64,
    pub fn open(path: []const u8) !Source {
        const file = try std.fs.cwd().openFile(path, .{});
        errdefer file.close();
        var b: [16]u8 = undefined;
        try read(file, b[0..12], 0);
        if (!std.mem.eql(u8, b[0..4], "RIFF") or !std.mem.eql(u8, b[8..12], "WAVE")) return error.BadHeader;
        const end = try file.getEndPos();
        var offset: u64 = 12;
        var rate: usize = 0;
        var ch: usize = 0;
        while (offset + 8 <= end) {
            try read(file, b[0..8], offset);
            offset += 8;
            const size: u64 = int(u32, b[4..]);
            if (size > end - offset) return error.Truncated;
            if (std.mem.eql(u8, b[0..4], "fmt ")) {
                if (size < 16) return error.BadFormat;
                try read(file, &b, offset);
                ch = int(u16, b[2..]);
                rate = int(u32, b[4..]);
                if (int(u16, &b) != 1 or int(u16, b[14..]) != 16 or ch < 1 or ch > 2 or rate < 8000 or rate > 96000 or int(u16, b[12..]) != ch * 2) return error.NeedPCM16;
            } else if (std.mem.eql(u8, b[0..4], "data")) {
                if (ch == 0 or size == 0 or size % (2 * ch) != 0) return error.BadData;
                return .{ .file = file, .rate = rate, .channels = ch, .frames = @intCast(size / (2 * ch)), .base = offset };
            }
            offset += size + size % 2;
        }
        return error.NoData;
    }
    pub fn load(s: Source, page: usize, dst: *[N]Frame) !usize {
        const first = page * N;
        if (first >= s.frames) return 0;
        const count = @min(N, s.frames - first);
        var raw: [N * 4]u8 = undefined;
        try read(s.file, raw[0 .. count * s.channels * 2], s.base + first * s.channels * 2);
        for (0..count) |i| {
            for (0..2) |c| {
                const j = (i * s.channels + @min(c, s.channels - 1)) * 2;
                dst[i][c] = @as(f32, @floatFromInt(int(i16, raw[j..]))) / 32768;
            }
        }
        return count;
    }
};
const Slot = struct {
    // 0 free or published, 1 writer, 2 audio reader.
    state: Atomic(u32) = Atomic(u32).init(0),
    tag: usize = std.math.maxInt(usize),
    data: [N]Frame = undefined,
};
pub const Cache = struct {
    slots: [K]Slot = [_]Slot{.{}} ** K,
    wanted: Atomic(usize) = Atomic(usize).init(0),
    quit: Atomic(bool) = Atomic(bool).init(false),
    failed: Atomic(bool) = Atomic(bool).init(false),
    pub fn fill(c: *Cache, s: Source) !void {
        const p = c.wanted.load(.acquire);
        for (0..K) |i| {
            const dist = (i + 1) / 2;
            if (i % 2 == 0 and dist > p) continue;
            const page = if (i % 2 == 0) p - dist else p + dist;
            if (page * N >= s.frames) continue;
            const slot = &c.slots[page % K];
            // Only the single producer writes tag. Concurrent reader access is read-only.
            if (slot.tag == page) continue;
            if (slot.state.cmpxchgStrong(0, 1, .acquire, .monotonic) != null) continue;
            defer slot.state.store(0, .release);
            slot.tag = std.math.maxInt(usize);
            _ = try s.load(page, &slot.data);
            slot.tag = page;
            if (c.wanted.load(.acquire) != p) break;
        }
    }
    pub fn worker(c: *Cache, s: Source) void {
        while (!c.quit.load(.acquire)) {
            c.fill(s) catch {
                c.failed.store(true, .release);
                return;
            };
            std.Thread.sleep(1_000_000);
        }
    }
    pub fn stop(c: *Cache, t: std.Thread) void {
        c.quit.store(true, .release);
        t.join();
    }
};
// One lease per audio block. No retries or waiting for the producer.
pub const Lease = struct {
    cache: *Cache,
    held: [K]bool = .{false} ** K,
    tried: [K]bool = .{false} ** K,
    pub fn get(l: *Lease, index: usize) ?Frame {
        const page = index / N;
        const i = page % K;
        const slot = &l.cache.slots[i];
        if (!l.tried[i]) {
            l.tried[i] = true;
            l.held[i] = slot.state.cmpxchgStrong(0, 2, .acquire, .monotonic) == null;
        }
        if (!l.held[i] or slot.tag != page) return null;
        return slot.data[index % N];
    }
    pub fn release(l: *Lease) void {
        for (l.held, 0..) |h, i| if (h) {
            l.cache.slots[i].state.store(0, .release);
        };
    }
};
~~~

### File wave.zig

~~~zig
const std = @import("std");
const s = @import("stream.zig");
const d = @import("deck.zig");
pub const W = 1024;
pub const H = 400;
pub const Bin = struct { lo: f32 = 0, hi: f32 = 0 };
pub const Wave = struct {
    bins: [8192]Bin = [_]Bin{.{}} ** 8192,
    pub fn scan(w: *Wave, src: s.Source) !void {
        w.* = .{};
        var buf: [s.N]s.Frame = undefined;
        var page: usize = 0;
        while (page * s.N < src.frames) : (page += 1) {
            const n = try src.load(page, &buf);
            for (buf[0..n], 0..) |x, j| {
                const b = &w.bins[(page * s.N + j) * w.bins.len / src.frames];
                b.lo = @min(b.lo, x[0], x[1]);
                b.hi = @max(b.hi, x[0], x[1]);
            }
        }
    }
};
pub const Canvas = struct {
    pixels: [H][W]u32 = undefined,
    fn line(c: *Canvas, x: usize, a: usize, b: usize, color: u32) void {
        for (a..b + 1) |y| c.pixels[y][x] = color;
    }
    pub fn draw(c: *Canvas, row: usize, w: *const Wave, g: d.Grid, total: f64, now: f64, zoom: bool, locked: bool, starved: bool) void {
        const y = row * 200;
        const mid = y + 99;
        const span = if (zoom) @min(8, total) else total;
        const left = std.math.clamp(now - span / 2, 0, total - span);
        const ink: u32 = if (row == 0) 0xff52d7c5 else 0xffedac63;
        var prev = g.at(left).beat - 0.000001;
        for (0..W) |x| {
            const t = left + d.f(x) * span / W;
            const end = left + d.f(x + 1) * span / W;
            const beat = g.at(t).beat;
            const bar = @floor(beat / 4) > @floor(prev / 4);
            const tick = @floor(beat) > @floor(prev);
            c.line(x, y, y + 199, if (bar) 0xff496278 else if (tick) 0xff2b3f51 else 0xff101822);
            prev = beat;
            const lo = @min(8191, @as(usize, @intFromFloat(8192 * t / total)));
            const hi = @min(8192, @as(usize, @intFromFloat(@ceil(8192 * end / total))));
            var b = Bin{};
            for (w.bins[lo..@max(lo + 1, hi)]) |z| {
                b.lo = @min(b.lo, z.lo);
                b.hi = @max(b.hi, z.hi);
            }
            c.line(x, mid - @as(usize, @intFromFloat(b.hi * 82)), mid + @as(usize, @intFromFloat(-b.lo * 82)), if (t < now) 0xff48687a else ink);
            if (x < 48) c.line(x, y + 3, y + 7, if (starved) 0xffff5959 else if (locked) 0xff70df91 else 0xff425168);
        }
        const cursor: usize = @intFromFloat(std.math.clamp((now - left) * W / span, 0, W - 1));
        c.line(cursor, y + 1, y + 198, 0xffffffff);
        c.line(@min(W - 1, cursor + 1), y + 1, y + 198, 0xffffffff);
    }
};
~~~

### File live.zig

~~~zig
const std = @import("std");
const s = @import("stream.zig");
const d = @import("deck.zig");
const w = @import("wave.zig");
const A = s.Atomic;
const Spec = extern struct {
    freq: c_int = 48000,
    format: u16 = 0x8120,
    channels: u8 = 2,
    silence: u8 = 0,
    samples: u16 = 256,
    padding: u16 = 0,
    size: u32 = 0,
    callback: *const fn (*anyopaque, [*]u8, c_int) callconv(.c) void = callbackFn,
    userdata: *anyopaque,
};
extern fn SDL_Init(u32) c_int;
extern fn SDL_Quit() void;
extern fn SDL_OpenAudioDevice(?[*:0]const u8, c_int, *const Spec, ?*Spec, c_int) u32;
extern fn SDL_CloseAudioDevice(u32) void;
extern fn SDL_PauseAudioDevice(u32, c_int) void;
extern fn SDL_CreateWindow([*:0]const u8, c_int, c_int, c_int, c_int, u32) ?*anyopaque;
extern fn SDL_DestroyWindow(*anyopaque) void;
extern fn SDL_CreateRenderer(*anyopaque, c_int, u32) ?*anyopaque;
extern fn SDL_DestroyRenderer(*anyopaque) void;
extern fn SDL_CreateTexture(*anyopaque, u32, c_int, c_int, c_int) ?*anyopaque;
extern fn SDL_DestroyTexture(*anyopaque) void;
extern fn SDL_UpdateTexture(*anyopaque, ?*const anyopaque, *const anyopaque, c_int) c_int;
extern fn SDL_RenderCopy(*anyopaque, *anyopaque, ?*const anyopaque, ?*const anyopaque) c_int;
extern fn SDL_RenderPresent(*anyopaque) void;
extern fn SDL_PollEvent(*anyopaque) c_int;
extern fn SDL_GetKeyboardState(?*c_int) [*]const u8;
extern fn SDL_GetMouseState(*c_int, *c_int) u32;
extern fn SDL_Delay(u32) void;
const Lane = struct {
    cache: s.Cache = .{},
    wave: w.Wave = .{},
    deck: d.Deck,
    src: s.Source,
    key_lock: A(bool) = A(bool).init(true),
    play: A(bool) = A(bool).init(false),
    sync_on: A(bool) = A(bool).init(true),
    slip: A(bool) = A(bool).init(true),
    seek: A(usize) = A(usize).init(0),
    drag: A(i32) = A(i32).init(0),
    touch: A(bool) = A(bool).init(false),
    shown: A(usize) = A(usize).init(0),
    miss: A(usize) = A(usize).init(0),
    fn prepare(l: *Lane, path: []const u8, bpm: f64, anchor: f64) !void {
        const grid = d.Grid{ .bpm = bpm, .anchor = anchor };
        try grid.validate();
        const src = try s.Source.open(path);
        errdefer src.file.close();
        l.* = .{ .src = src, .deck = .{ .source_rate = src.rate, .frames = src.frames, .grid = grid } };
        if (!(anchor >= 0 and anchor * d.f(src.rate) < d.f(src.frames))) return error.BadAnchor;
        try l.wave.scan(src);
        try l.cache.fill(src);
    }
    fn block(l: *Lane, clock: d.Clock, launch: ?usize, out: []s.Frame) void {
        const deck = &l.deck;
        deck.apply(.{ .lock = l.key_lock.load(.acquire) });
        const requested = l.seek.swap(0, .acq_rel);
        if (requested > 0) deck.apply(.{ .seek = d.f(requested - 1) });
        if (deck.pos < d.f(deck.frames)) deck.apply(.{ .play = l.play.load(.acquire) });
        deck.apply(.{ .sync_on = l.sync_on.load(.acquire) });
        deck.apply(.{ .slip = l.slip.load(.acquire) });
        deck.apply(.{ .touch = l.touch.load(.acquire) });
        const motion = l.drag.swap(0, .acq_rel);
        if (motion != 0) deck.apply(.{ .drag = @as(f64, @floatFromInt(motion)) * d.f(deck.source_rate) / 400 });
        if (launch) |off| {
            const events = [_]d.Event{
                .{ .offset = off, .op = .{ .seek = deck.grid.anchor * d.f(deck.source_rate) } },
                .{ .offset = off, .op = .{ .play = true } },
            };
            l.play.store(true, .release);
            deck.render(&l.cache, clock, &events, out);
        } else deck.render(&l.cache, clock, &.{}, out);
        l.shown.store(@intFromFloat(deck.pos), .release);
        l.miss.store(@intCast(deck.misses), .release);
    }
};
const Host = struct {
    lanes: [2]*Lane,
    bpm: f64,
    frame: usize = 0,
    arm: A(bool) = A(bool).init(false),
    pending: ?usize = null,
    cross: A(i32) = A(i32).init(500),
    mix: f64 = 0.5,
    blocks: A(usize) = A(usize).init(0),
};
fn callbackFn(ptr: *anyopaque, bytes: [*]u8, len: c_int) callconv(.c) void {
    const host: *Host = @ptrCast(@alignCast(ptr));
    const output: [*]s.Frame = @ptrCast(@alignCast(bytes));
    const n: usize = @as(usize, @intCast(len)) / 8;
    var first: usize = 0;
    while (first < n) {
        const size = @min(256, n - first);
        var a: [256]s.Frame = undefined;
        var b: [256]s.Frame = undefined;
        const clock = d.Clock{ .rate = 48000, .bpm = host.bpm, .beat = d.f(host.frame) * host.bpm / (48000 * 60) };
        if (host.arm.swap(false, .acq_rel)) host.pending = d.nextBeat(host.frame, 48000, host.bpm);
        var launch: ?usize = null;
        if (host.pending) |at| {
            if (at >= host.frame and at - host.frame < size) {
                launch = at - host.frame;
                host.pending = null;
            }
        }
        host.lanes[0].block(clock, launch, a[0..size]);
        host.lanes[1].block(clock, launch, b[0..size]);
        const goal = @as(f64, @floatFromInt(host.cross.load(.acquire))) / 1000;
        for (0..size) |i| {
            host.mix += 0.005 * (goal - host.mix);
            const t = host.mix * std.math.pi / 2;
            const ga: f32 = @floatCast(0.65 * @cos(t));
            const gb: f32 = @floatCast(0.65 * @sin(t));
            for (0..2) |ch| output[first + i][ch] = std.math.clamp(a[i][ch] * ga + b[i][ch] * gb, -1, 1);
        }
        first += size;
        host.frame += size;
    }
    _ = host.blocks.fetchAdd(1, .monotonic);
}
fn toggle(x: *A(bool)) void {
    x.store(!x.load(.acquire), .release);
}
fn num(x: []const u8) !f64 {
    return std.fmt.parseFloat(f64, x);
}
pub fn main() !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = try std.process.argsAlloc(a);
    if (args.len != 8 and args.len != 9) return error.NeedTwoFilesTemposAnchorsAndHostBpm;
    const smoke = args.len == 9 and std.mem.eql(u8, args[8], "--smoke");
    if (args.len == 9 and !smoke) return error.BadOption;
    var h = Host{ .lanes = .{ try a.create(Lane), try a.create(Lane) }, .bpm = try num(args[7]) };
    if (!(h.bpm >= 40 and h.bpm <= 240)) return error.BadTempo;
    const one = h.lanes[0];
    const two = h.lanes[1];
    try one.prepare(args[1], try num(args[2]), try num(args[3]));
    defer one.src.file.close();
    try two.prepare(args[4], try num(args[5]), try num(args[6]));
    defer two.src.file.close();
    const ta = try std.Thread.spawn(.{}, s.Cache.worker, .{ &one.cache, one.src });
    defer one.cache.stop(ta);
    const tb = try std.Thread.spawn(.{}, s.Cache.worker, .{ &two.cache, two.src });
    defer two.cache.stop(tb);
    if (SDL_Init(0x30) != 0) return error.Init;
    defer SDL_Quit();
    const win = SDL_CreateWindow("Relay | A/B play   Q align   K key lock   S sync   L slip   Z zoom   arrows mix   left drag scratch   right seek", 80, 80, w.W, w.H, 0) orelse return error.Window;
    defer SDL_DestroyWindow(win);
    const renderer = SDL_CreateRenderer(win, -1, 0) orelse return error.Renderer;
    defer SDL_DestroyRenderer(renderer);
    const texture = SDL_CreateTexture(renderer, 0x16362004, 1, w.W, w.H) orelse return error.Texture;
    defer SDL_DestroyTexture(texture);
    const canvas = try a.create(w.Canvas);
    const spec = Spec{ .userdata = &h };
    const dev = SDL_OpenAudioDevice(null, 0, &spec, null, 0);
    if (dev == 0) return error.Audio;
    defer SDL_CloseAudioDevice(dev);
    if (smoke) {
        toggle(&one.play);
        toggle(&two.play);
    }
    SDL_PauseAudioDevice(dev, 0);
    var old = [_]u8{0} ** 128;
    var mouse: ?usize = null;
    var prior: c_int = 0;
    var right = false;
    var zoom = false;
    var count: usize = 0;
    while (true) : (count += 1) {
        var ev: [128]u8 align(8) = undefined;
        while (SDL_PollEvent(&ev) != 0) if (std.mem.readInt(u32, ev[0..4], .little) == 0x100) return;
        const keys = SDL_GetKeyboardState(null);
        if (keys[20] > old[20]) h.arm.store(true, .release);
        if (keys[41] != 0) return;
        if (keys[4] > old[4]) toggle(&one.play);
        if (keys[5] > old[5]) toggle(&two.play);
        if (keys[14] > old[14]) for (h.lanes) |l| toggle(&l.key_lock);
        if (keys[22] > old[22]) for (h.lanes) |l| toggle(&l.sync_on);
        if (keys[15] > old[15]) for (h.lanes) |l| toggle(&l.slip);
        if (keys[29] > old[29]) zoom = !zoom;
        const delta = (@as(i32, keys[79]) - @as(i32, keys[80])) * 12;
        h.cross.store(std.math.clamp(h.cross.load(.monotonic) + delta, 0, 1000), .release);
        @memcpy(&old, keys[0..128]);
        var x: c_int = 0;
        var y: c_int = 0;
        const buttons = SDL_GetMouseState(&x, &y);
        const row: usize = if (y < 200) 0 else 1;
        if (buttons & 1 != 0) {
            if (mouse) |i| {
                _ = h.lanes[i].drag.fetchAdd(x - prior, .acq_rel);
            } else {
                mouse = row;
                h.lanes[row].touch.store(true, .release);
            }
        } else if (mouse) |i| {
            h.lanes[i].touch.store(false, .release);
            mouse = null;
        }
        prior = x;
        for (h.lanes, 0..) |l, i| {
            const total = d.f(l.src.frames) / d.f(l.src.rate);
            const now = d.f(l.shown.load(.acquire)) / d.f(l.src.rate);
            if (buttons & 4 != 0 and !right and i == row) {
                const span = if (zoom) @min(8, total) else total;
                const t = std.math.clamp(now - span / 2, 0, total - span) + span * @as(f64, @floatFromInt(std.math.clamp(x, 0, w.W - 1))) / w.W;
                l.seek.store(1 + @as(usize, @intFromFloat(t * d.f(l.src.rate))), .release);
            }
            if (l.cache.failed.load(.acquire)) return error.ReadFailure;
            canvas.draw(i, &l.wave, l.deck.grid, total, now, zoom, l.sync_on.load(.acquire), l.miss.load(.acquire) > 0);
        }
        right = buttons & 4 != 0;
        for (h.lanes, 0..) |l, i| {
            if (l.key_lock.load(.acquire)) for (i * 200 + 3..i * 200 + 8) |line| @memset(canvas.pixels[line][53..101], 0xffb68afe);
        }
        if (SDL_UpdateTexture(texture, null, &canvas.pixels, w.W * 4) != 0 or SDL_RenderCopy(renderer, texture, null, null) != 0) return error.Blit;
        SDL_RenderPresent(renderer);
        if (smoke and count >= 110) break;
        SDL_Delay(16);
    }
    SDL_PauseAudioDevice(dev, 1);
    std.debug.print("callbacks {d} frames {d} missed {d}/{d}\n", .{ h.blocks.load(.acquire), h.frame, one.deck.misses, two.deck.misses });
    std.debug.print("WSOLA hops {d}/{d}, fallback frames {d}/{d}\n", .{ one.deck.engine.hops, two.deck.engine.hops, one.deck.fallback_frames, two.deck.fallback_frames });
    if (h.frame < 48000) return error.ShortRun;
}
~~~

### File tests.zig

~~~zig
const std = @import("std");
const s = @import("stream.zig");
const d = @import("deck.zig");
const w = @import("wave.zig");
const expect = std.testing.expect;
const clock = d.Clock{ .beat = 0, .bpm = 120, .rate = 48000 };
fn preset(c: *s.Cache) void {
    c.* = .{};
    for (0..3) |j| {
        c.slots[j].tag = j;
        for (&c.slots[j].data, 0..) |*v, i| {
            const x: f32 = @floatCast(d.f(j * s.N + i) / 16000);
            v.* = .{ x, -x };
        }
    }
}
fn init() d.Deck {
    return .{ .grid = .{ .bpm = 120 }, .source_rate = 48000, .frames = s.N * 3 };
}
test "wrapped phase and piecewise tempo" {
    try expect(@abs(d.phase(0.02, 0.98) - 0.04) < 1e-10);
    const g = d.Grid{ .bpm = 120, .markers = &.{ .{ .beat = 0, .seconds = 0 }, .{ .beat = 2, .seconds = 1 }, .{ .beat = 4, .seconds = 2.2 } } };
    try g.validate();
    try expect(@abs(g.at(1.6).beat - 3) < 1e-8 and @abs(g.at(1).bpm - 100) < 1e-8);
    try std.testing.expectError(error.BadGrid, (d.Grid{ .bpm = 0 }).validate());
}
test "block landing and fade across page edge" {
    var c: s.Cache = undefined;
    preset(&c);
    var deck = init();
    var y: [256]s.Frame = undefined;
    deck.render(&c, clock, &.{ .{ .offset = 17, .op = .{ .seek = 4050.5 } }, .{ .offset = 17, .op = .{ .play = true } } }, &y);
    try expect(deck.pos == 4289.5 and y[16][0] == 0 and deck.misses == 0);
    try expect(@abs(y[150][0] - 4183.5 / 16000.0) < 1e-5 and y[150][0] == -y[150][1]);
}
test "reverse scratch and slip restore" {
    var c: s.Cache = undefined;
    preset(&c);
    var deck = init();
    var y: [512]s.Frame = undefined;
    deck.pos = 5000;
    deck.playing = true;
    deck.render(&c, clock, &.{ .{ .offset = 0, .op = .{ .touch = true } }, .{ .offset = 0, .op = .{ .drag = -1800 } } }, &y);
    try expect(deck.pos < 5000 and y[200][0] > y[300][0] and deck.shadow == 5512);
    deck.apply(.{ .touch = false });
    try expect(deck.pos == 5512);
    deck.apply(.{ .slip = false });
    deck.apply(.{ .touch = true });
    deck.apply(.{ .drag = -400 });
    deck.render(&c, clock, &.{}, &y);
    const at = deck.pos;
    deck.apply(.{ .touch = false });
    try expect(deck.pos == at and at < 5512);
}
test "nonblocking unavailable page then recover" {
    var c: s.Cache = undefined;
    preset(&c);
    var deck = init();
    var y: [128]s.Frame = undefined;
    c.slots[0].state.store(1, .release);
    deck.playing = true;
    deck.render(&c, clock, &.{}, &y);
    try expect(deck.misses == 128 and deck.pos == 128 and y[127][0] == 0);
    c.slots[0].state.store(0, .release);
    deck.render(&c, clock, &.{}, &y);
    try expect(y[0][0] == 0 and y[127][0] > 0 and deck.misses == 128);
}
test "different rates, lock and phase convergence" {
    var c: s.Cache = undefined;
    preset(&c);
    var deck = init();
    var y: [128]s.Frame = undefined;
    deck.source_rate = 44100;
    deck.grid.bpm = 100;
    deck.playing = true;
    deck.synced = true;
    deck.render(&c, clock, &.{}, &y);
    try expect(@abs(deck.pos - 128 * 44100.0 / 48000.0 * 1.2) < 1e-7);
    deck = init();
    deck.playing = true;
    deck.synced = true;
    deck.pos = 2400;
    for (0..64) |j| deck.render(&c, .{ .beat = d.f(j * 128) / 24000, .rate = 48000, .bpm = 120 }, &.{}, &y);
    try expect(deck.pos - 8192 < 2400 and deck.pos > 8192 and deck.misses == 0);
}
test "launch rounding and end stop" {
    try expect(d.nextBeat(24000, 48000, 120) == 24000 and d.nextBeat(24001, 48000, 120) == 48000);
    var c: s.Cache = undefined;
    preset(&c);
    var deck = init();
    var y: [256]s.Frame = undefined;
    deck.pos = d.f(deck.frames - 2);
    deck.playing = true;
    deck.render(&c, clock, &.{}, &y);
    try expect(!deck.playing and y[255][0] == 0 and deck.misses == 0);
}
test "paint waveform edges, cursor and cache warning" {
    var wave = w.Wave{};
    wave.bins[8191].hi = 1;
    const a = std.testing.allocator;
    const canvas = try a.create(w.Canvas);
    defer a.destroy(canvas);
    canvas.draw(0, &wave, .{ .bpm = 120 }, 16, 8, false, true, false);
    try expect(canvas.pixels[20][1023] == 0xff52d7c5 and canvas.pixels[100][512] == 0xffffffff);
    canvas.draw(1, &wave, .{ .bpm = 120 }, 16, 12, true, true, true);
    try expect(canvas.pixels[204][2] == 0xffff5959);
}
test "cache alias and reader exclusion" {
    var c: s.Cache = undefined;
    preset(&c);
    var l = s.Lease{ .cache = &c };
    try expect(l.get(0) != null and l.get(s.N * s.K) == null);
    try expect(c.slots[0].state.cmpxchgStrong(0, 1, .acquire, .monotonic) != null);
    l.release();
    try expect(c.slots[0].state.load(.acquire) == 0);
}
test "same output for one block and four slices" {
    var c: s.Cache = undefined;
    preset(&c);
    var one = init();
    one.playing = true;
    one.synced = true;
    one.pos = 481;
    var two = one;
    var x: [256]s.Frame = undefined;
    var y: [256]s.Frame = undefined;
    one.render(&c, clock, &.{.{ .offset = 128, .op = .{ .bend = 0.03 } }}, &x);
    for (0..4) |i| {
        if (i == 2) two.apply(.{ .bend = 0.03 });
        two.render(&c, .{ .rate = 48000, .bpm = 120, .beat = d.f(i * 64) / 24000 }, &.{}, y[i * 64 ..][0..64]);
    }
    for (x, y) |u, v| try expect(@abs(u[0] - v[0]) < 1e-6);
}

fn tone(c: *s.Cache, rate: usize, hz: f64) void {
    c.* = .{};
    for (&c.slots, 0..) |*slot, j| {
        slot.tag = j;
        for (&slot.data, 0..) |*x, i| {
            const v: f32 = @floatCast(0.35 * @sin(2 * std.math.pi * hz * d.f(j * s.N + i) / d.f(rate)));
            x.* = .{ v, -v };
        }
    }
}
fn pitched(rate: usize) d.Deck {
    return .{ .source_rate = rate, .frames = s.K * s.N, .grid = .{ .bpm = 120 }, .playing = true, .synced = true, .key_lock = true };
}
fn run(deck: *d.Deck, c: *s.Cache, y: []s.Frame, bpm: f64, start: f64, block: usize) void {
    var i: usize = 0;
    while (i < y.len) : (i += block) {
        deck.render(c, .{ .rate = 48000, .bpm = bpm, .beat = start + d.f(i) * bpm / (60 * 48000) }, &.{}, y[i..@min(y.len, i + block)]);
    }
}
fn frequency(y: []const s.Frame) !f64 {
    var first: f64 = 0;
    var last: f64 = 0;
    var count: usize = 0;
    for (1..y.len) |i| {
        const a: f64 = y[i - 1][0];
        const b: f64 = y[i][0];
        if (a <= 0 and b > 0) {
            last = d.f(i - 1) - a / (b - a);
            if (count == 0) first = last;
            count += 1;
        }
    }
    if (count < 3) return error.NoTone;
    return d.f(count - 1) * 48000 / (last - first);
}
test "key lock sweep and anti-phase stereo" {
    const a = std.testing.allocator;
    const c = try a.create(s.Cache);
    defer a.destroy(c);
    const y = try a.alloc(s.Frame, 28800);
    defer a.free(y);
    for ([_]usize{ 48000, 44100 }) |rate| {
        tone(c, rate, 440);
        for ([_]f64{ 0.5, 0.8, 1, 128.0 / 120.0, 1.25, 1.5, 2 }) |speed| {
            var deck = pitched(rate);
            run(&deck, c, y, 120 * speed, 0, 128);
            const hz = try frequency(y[1920..]);
            const cents = 1200 * @log2(hz / 440);
            std.debug.print(" {d} {d:.5}x -> {d:.3} Hz, {d:.3} cents\n", .{ rate, speed, hz, cents });
            try expect(@abs(cents) < 5 and deck.misses == 0 and deck.fallback_frames == 0);
            try expect(@abs(deck.pos - speed * 0.6 * d.f(rate)) < 0.001);
            for (y) |v| try expect(v[0] == -v[1]);
        }
    }
}
test "unlock and compare at +25 percent" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var deck = pitched(48000);
    deck.key_lock = false;
    var y: [12000]s.Frame = undefined;
    run(&deck, &c, &y, 150, 0, 256);
    try expect(@abs(try frequency(y[256..]) - 550) < 0.05);
}
test "tempo switch and callback partition invariance" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var x: [24000]s.Frame = undefined;
    var y: [24000]s.Frame = undefined;
    for ([_]usize{ 64, 251 }, 0..) |size, j| {
        var deck = pitched(48000);
        const out = if (j == 0) &x else &y;
        run(&deck, &c, out[0..12000], 96, 0, size);
        run(&deck, &c, out[12000..], 144, 0.4, size);
        try expect(@abs(deck.pos - 24000) < 0.0001);
        try expect(@abs(try frequency(out[2000..11000]) - 440) < 1 and @abs(try frequency(out[14000..]) - 440) < 1);
    }
    for (x, y) |u, v| try expect(@abs(u[0] - v[0]) < 1e-6);
}
test "key lock starvation and callback recovery" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var deck = pitched(48000);
    var y: [256]s.Frame = undefined;
    c.slots[0].state.store(1, .release);
    deck.render(&c, clock, &.{}, &y);
    try expect(deck.misses == 256 and deck.engine.hops == 0);
    c.slots[0].state.store(0, .release);
    deck.render(&c, clock, &.{}, &y);
    try expect(deck.engine.hops == 1 and deck.engine.cursor == 256 and y[0][0] == 0);
}
test "scratch bypass, re-prime, seek, EOF and unsupported ratio" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var deck = pitched(48000);
    var y: [512]s.Frame = undefined;
    deck.render(&c, clock, &.{ .{ .offset = 128, .op = .{ .touch = true } }, .{ .offset = 300, .op = .{ .touch = false } } }, &y);
    try expect(deck.engine.hops == 2 and deck.engine.cursor == 212 and deck.pos == 512);
    deck.render(&c, clock, &.{.{ .offset = 0, .op = .{ .seek = 65500 } }}, &y);
    try expect(!deck.playing and deck.pos == 65536 and y[511][0] == 0);
    deck = pitched(48000);
    run(&deck, &c, &y, 300, 0, 128);
    try expect(deck.fallback_frames == 512 and deck.engine.hops == 0);
}
test "duration control at 44100 output with noninteger speed" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var deck = pitched(48000);
    deck.frames = 48000;
    var y: [128]s.Frame = undefined;
    var t: usize = 0;
    while (deck.playing and t < 60000) : (t += 128) {
        deck.render(&c, .{ .rate = 44100, .bpm = 128, .beat = d.f(t) * 128 / (60 * 44100) }, &.{}, &y);
    }
    try expect(t >= 41344 and t < 41344 + 128 and !deck.playing and deck.fallback_frames == 0);
}
test "silence remains finite and unused tail cannot leak after seek" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var deck = pitched(48000);
    var y: [2048]s.Frame = undefined;
    run(&deck, &c, &y, 128, 0, 128);
    for (c.slots[4..]) |*slot| @memset(&slot.data, s.zero);
    deck.apply(.{ .seek = 20000 });
    run(&deck, &c, &y, 128, 0, 128);
    for (y[96..]) |v| try expect(v[0] == 0 and v[1] == 0);
}
test "isolated attack diagnostic" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 0);
    const src = 12480;
    c.slots[src / s.N].data[src % s.N] = .{ 0.8, 0.8 };
    for ([_]f64{ 0.8, 1.25 }) |v| {
        var deck = pitched(48000);
        var y: [24000]s.Frame = undefined;
        run(&deck, &c, &y, v * 120, 0, 128);
        var count: usize = 0;
        std.debug.print(" speed {d} ideal {d:.1} observed above 0.01:", .{ v, 12480.0 / v });
        for (y, 0..) |x, i| {
            try expect(std.math.isFinite(x[0]));
            if (@abs(x[0]) > 0.01) {
                try expect(@abs(d.f(i) - 12480.0 / v) < 0.51 and @abs(x[0] - 0.8) < 0.001);
                std.debug.print(" {d}@{d:.3}", .{ i, x[0] });
                count += 1;
            }
        }
        try expect(count == 1 and deck.engine.anchors > 0);
        std.debug.print(" count={d}\n", .{count});
    }
}
~~~

### File bench.zig

~~~zig
// DSP-only measurement. Keep timing and sorting outside the device callback.
const std = @import("std");
const d = @import("deck.zig");
const s = @import("stream.zig");
const l = @import("lock.zig");
pub fn main() !void {
    const alloc = std.heap.page_allocator;
    const cache = try alloc.create(s.Cache);
    defer alloc.destroy(cache);
    cache.* = .{};
    for (&cache.slots, 0..) |*slot, j| {
        slot.tag = j;
        for (&slot.data, 0..) |*v, i| {
            const t = d.f(j * s.N + i) / 48000;
            v.* = .{ @floatCast(0.3 * @sin(2 * std.math.pi * 226 * t)), @floatCast(0.3 * @sin(2 * std.math.pi * 471 * t)) };
        }
    }
    var lanes = [_]d.Deck{.{ .source_rate = 48000, .frames = 65536, .playing = true, .synced = true, .key_lock = true, .grid = .{ .bpm = 120 } }} ** 2;
    var y: [128]s.Frame = undefined;
    var elapsed: [2048]u64 = undefined;
    var total: f64 = 0;
    var timer = try std.time.Timer.start();
    for (&elapsed, 0..) |*ns, k| {
        const n = (k % 320) * 128;
        if (n == 0) for (&lanes) |*deck| deck.apply(.{ .seek = 0 });
        const clock = d.Clock{ .beat = d.f(n) * 132 / (48000 * 60), .rate = 48000, .bpm = 132 };
        timer.reset();
        for (&lanes) |*deck| {
            deck.render(cache, clock, &.{}, &y);
            total += y[127][0];
        }
        ns.* = timer.read();
    }
    std.mem.sort(u64, &elapsed, {}, std.sort.asc(u64));
    std.debug.print("bytes={d} two decks 128 frames ns median={d} p99={d} max={d} sum={d:.4} misses={d}\n", .{ @sizeOf(l.Lock), elapsed[1023], elapsed[2027], elapsed[2047], total, lanes[0].misses + lanes[1].misses });
}
~~~

### File fixture.zig

~~~zig
// Short, synthetic engineering signals. No music files needed.
const std = @import("std");
fn make(name: []const u8, rate: u32, bpm: u32, ch: u16) !void {
    const file = try std.fs.cwd().createFile(name, .{ .exclusive = true });
    defer file.close();
    var buf = std.io.bufferedWriter(file.writer());
    const out = buf.writer();
    const frames = rate * 6;
    const size = frames * ch * 2;
    try out.writeAll("RIFF");
    try out.writeInt(u32, size + 36, .little);
    try out.writeAll("WAVEfmt ");
    try out.writeInt(u32, 16, .little);
    try out.writeInt(u16, 1, .little);
    try out.writeInt(u16, ch, .little);
    try out.writeInt(u32, rate, .little);
    try out.writeInt(u32, rate * ch * 2, .little);
    try out.writeInt(u16, ch * 2, .little);
    try out.writeInt(u16, 16, .little);
    try out.writeAll("data");
    try out.writeInt(u32, size, .little);
    for (0..frames) |i| {
        const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(rate));
        const age = @mod(t, 60.0 / @as(f64, @floatFromInt(bpm)));
        const v: i16 = @intFromFloat(3600 * @exp(-age * 18) * @sin(2 * std.math.pi * 220 * age));
        for (0..ch) |_| try out.writeInt(i16, v, .little);
    }
    try buf.flush();
}
pub fn main() !void {
    try make("testA.wav", 44100, 120, 1);
    try make("testB.wav", 48000, 125, 2);
}
~~~
