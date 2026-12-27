# Relay DJ • Harmonic–percussive separation and multiresolution key lock

**Native Zig 0.14.1 | Modular deck engineering guide | 27 December 2026**

## 1. Hear the problem in a single drum hit

A kick lands while a bass note is still ringing. If the deck protects the entire waveform around the kick, a fragment of bass gets replayed on the kick's clock. If the entire mix goes through one long phase vocoder, the kick can spread over time. This prototype gives the two sounds different paths and keeps them on a common transport.

**The useful result.** In a controlled four-attack experiment at 0.8×, both the previous hybrid and the new mode put all four peaks on their expected frames. The new mode reduced the error of the accompanying 220 Hz tone from −4.97 to −48.45 dB relative to the reference. This is a phase-sensitive measurement on a deliberately separable test signal. It is not a listening score. The new mode also missed a 128-frame processing deadline in a two-deck benchmark. Keep the older modes available for performance.

| Key | Engine | Practical use |
|---|---|---|
| 1 | WSOLA | Low-cost comparison on loops |
| 2 | Single 2,048-point phase vocoder | Hear sustained material without any protected attacks |
| 3 | Previous hybrid | Reinsert the whole waveform around indexed attacks |
| 4 | Multiresolution HPSS | Separate sustained, shorter tonal and percussive material before stretching |

The desktop demo starts in mode 4. The reusable Deck defaults to WSOLA with lock off. The complete appendix contains ten Zig files, including the earlier comparison algorithms, a native two-deck host, a PCM loader, waveform display, regression tests and timing harness. No prior files are needed. Only the optional desktop demo uses SDL2. All separation, spectral analysis, time stretching and tests are native Zig.

**Scope.** Preparation decodes the entire file and computes three stereo buffers before playback. Rendering consumes those prepared buffers at a variable tempo. This design targets a library of local DJ tracks. It cannot accept an unbounded live input as written. The separation follows spectrogram structure. It does not identify an instrument, isolate a singer or produce release-ready stems.

Read §2 to run the prototype, §§3–5 to follow the math, §6 to embed it, §7 for measurements and §8 for the release plan. The appendix can be extracted directly.
## 2. Build and audition

### Extract all source files

Save each fenced Zig block under its appendix heading in one clean folder. As an optional shortcut, put the Markdown document one directory above an empty working directory and run this POSIX shell command there. It overwrites matching filenames in that directory.

    awk '/^### File [a-z]+[.]zig$/ {name=$3} /^~~~zig$/ {copy=1;next} /^~~~$/ {if(copy)close(name);copy=0;next} copy {print > name}' ../Relay_DJ_HPSS_Multiresolution.md

Use Zig 0.14.1 on a 64-bit little-endian machine. The implementation uses large fixed arrays. If your test runner has a small stack, increase its stack allowance or allocate the large test fixtures on a control-thread heap. The desktop host already allocates lanes outside the callback.

    zig test tests.zig -O ReleaseSafe
    zig run bench.zig -O ReleaseSafe
    zig run fixture.zig

The last command exclusively creates testA.wav and testB.wav. Both are six-second decaying engineering pulses, one at 44.1 kHz mono and the other at 48 kHz stereo. Move any same-named files first. The regression suite generates its own tones, impulses and PCM cache data. No recording is bundled.

### Standalone desktop host

Install the SDL2 development library. On Linux with SDL2 on the linker search path:

    zig build-exe live.zig -O ReleaseSafe -lc -lSDL2
    ./live testA.wav 120 0 testB.wav 125 0 128

For macOS with a compatible Homebrew SDL2 dylib the build command can include an explicit library directory.

    zig build-exe live.zig -O ReleaseSafe -lc -L"$(brew --prefix sdl2)/lib" -lSDL2

The executable was tested on Linux only. Check the small hand-declared SDL2 ABI against the target headers before distribution. A DAW embedding the core should use its existing audio backend, transport and drawing layer. There is no need for a second audio device.

The arguments are file A, its original BPM and source beat-zero time in seconds, then the same three arguments for B and the project BPM. Use standard little-endian PCM16 RIFF WAV files. The loader accepts 8–96 kHz mono or stereo. The standalone callback requests 48 kHz float stereo. The reusable key-lock paths allow 44.1 or 48 kHz output. Other output rates fall back to varispeed.

    ./live "my source A.wav" 120 0.250 "my source B.wav" 125 0.500 128

To exercise the desktop code without physical hardware on Linux:

    SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy ./live testA.wav 120 0 testB.wav 125 0 128 --smoke

Smoke mode starts both lanes, draws roughly 111 display frames, then prints frames, missing samples, fallback and hop counters. The run checks that enough audio was processed. Inspect the counters separately. A successful exit alone does not establish a clean playback run.

### Controls and indicators

- **A / B** toggle the individual play requests. **Q** schedules both source anchors for a joint restart at the next project beat.
- **S** toggles tempo and phase following. **K** toggles the key-lock request. **1 / 2 / 3 / 4** select WSOLA, spectral, hybrid or multiresolution. A purple, blue, amber or pink stripe indicates the requested mode while K is enabled.
- **Left drag** scratches the selected lane. **L** toggles slip. **Right click** seeks in the visible window. **Z** changes between an overview and an eight-second view.
- **Arrow keys** move the shared crossfader. **Escape** closes the demo.
- The upper lane is turquoise and the lower lane orange. White shows nominal playback position. A separate green stripe indicates sync requested. Red means at least one in-file source read was unavailable during playback. The mode stripe does not indicate a temporary scratch or speed bypass.

### A practical audition sequence

Start with low monitoring gain. Move the fader to one side and compare replayed sections using Q. Compare at 120 → 120 first. Then compare a modest change such as 120 → 128. Restart at a slower project tempo such as 96 BPM for the expansion test. Keep source BPM and anchor values fixed. Toggle K for the speed-only reference. Select an algorithm before restarting each pass so the short mode-change ramp does not determine your impression. The pulse fixtures are for timing. Use local audio you have permission to use for full-mix listening.

## 3. Separate the signal at two resolutions

### 3.1 Why medians work

A sustained partial produces energy close to one frequency in successive frames. A sharp, broadband event produces energy in many adjacent frequencies at nearly the same time. At a time–frequency cell, ask two questions. Did the same bin stay energetic across time? Were neighboring bins energetic in this frame? A median lets four unusually large observations in a nine-element neighborhood pass without controlling the answer.

The starting points are [FitzGerald, Harmonic/Percussive Separation Using Median Filtering](https://www.audiolabs-erlangen.com/media/pages/resources/aps-w23/papers/7ef50065d9-1663763115/2010_FitzGerald_HarmonicPercussiveSep_DAFx.pdf) and [Driedger, Müller and Ewert, Improving Time-Scale Modification of Music Signals Using Harmonic-Percussive Separation](https://www.audiolabs-erlangen.de/resources/2014-SPL-HPTSM/). The former motivates directional median filtering. The latter motivates assigning different time-scale processors to the separated components. The specific cascade, mask parameters, three phase engines and residual attack path below are design choices for Relay. No published quality results are attributed to this code.

### 3.2 Signal graph

The two passes run in source time. Playback uses three independent synthesis states. The only subtraction takes place before any branch is stretched.

~~~mermaid
flowchart TD
    X["Stereo PCM"] --> A["4096-point tonal estimate"]
    X --> R["Subtract long estimate"]
    A --> R
    R --> B["1024-point tonal estimate"]
    B --> T["Subtract second estimate"]
    R --> T
    A --> L["Long phase vocoder"]
    B --> M["Medium phase vocoder"]
    T --> P["Short phase vocoder and attack replay"]
    L --> Y["Aligned stereo sum"]
    M --> Y
    P --> Y
~~~

Denote tonal estimation with an N-point transform by $\mathcal H_N$. For a stereo source $x$ compute

$$
h_1=\mathcal H_{4096}(x),\quad r=x-h_1,\quad
h_2=\mathcal H_{1024}(r),\quad p=r-h_2.
$$

Then $h_1+h_2+p=x$ up to floating-point error. This holds even for a bad classifier. The null test checks accounting, while the attack and tone tests check whether the routing is useful. The first buffer is called **low** in the code as a short label. It can carry a high sustained whistle as easily as a bass note. There are no fixed crossover frequencies.

The second pass analyzes reconstructed PCM on its own lattice. Subtracting masks bin by bin across transform sizes would confuse time, frequency and window support. Applying the second estimator to the residual gives each piece of input a single accounting path. It can still leak into multiple branches.

### 3.3 Window geometry

For the separator, set $D=N/4$ and $s_m=mD-(N-1)$. Zero-extend source samples outside $[0,L)$. Define a periodic Hann window and the forward transform for channel c.

$$
w_N[i]=\tfrac12-\tfrac12\cos(2\pi i/N),\quad
X_{m,c}[k]=\sum_{i=0}^{N-1} w_N[i]x_c[s_m+i]e^{-j2\pi ki/N}.
$$

| Analysis at 48 kHz | N | Step D | Window | Bin spacing | Span of nine frame centers | Span of nine bin centers |
|---|---:|---:|---:|---:|---:|---:|
| First pass | 4096 | 1024 | 85.33 ms | 11.72 Hz | 170.67 ms | 93.75 Hz |
| Residual pass | 1024 | 256 | 21.33 ms | 46.88 Hz | 42.67 ms | 375 Hz |

The center spans are $8D/F_s$ and $8F_s/N$. The total support of the temporal neighborhood includes one additional window length. A 50 ms tone can easily miss the majority threshold in the long pass yet occupy a majority in the short pass. Vibrato, chirps, snare resonances, pitched drums and sustained noise are ambiguous. A median is a local geometric test.

### 3.4 Stereo-linked soft masks

Use power summed across the channels. A polarity-reversed pair must still contribute evidence.

$$
E_{m,k}=|X_{m,L}[k]|^2+|X_{m,R}[k]|^2.
$$

$$
A_{m,k}=\operatorname{median}_{j=-4}^{4}E_{m+j,k},\qquad
B_{m,k}=\operatorname{median}_{j=-4}^{4}E_{m,\operatorname{clip}(k+j,0,N/2)}.
$$

$$
G_{m,k}=\frac{A_{m,k}}{A_{m,k}+B_{m,k}+10^{-24}},\qquad
\widetilde X_{m,c}[k]=G_{m,k}X_{m,c}[k].
$$

For $A=9,B=1$ the gain is approximately 0.9. For $A=1,B=9$ it is approximately 0.1. With no evidence the estimate is zero and the sample remains in the residual. A median of nine powers is the square of the corresponding median magnitude because squaring is monotone on nonnegative values. Squaring these power values again would sharpen the decision.

The same nonnegative real gain multiplies both channels. Whenever both coefficients survive, their complex ratio is unchanged in that cell. This does not guarantee stereo invariance after different time transforms. Frequency neighborhoods repeat the edge bins at DC and Nyquist. This can bias the mask near the lowest frequencies. Negative bins are reconstructed by conjugate symmetry for real output.

### 3.5 Reconstruction, ring storage and boundaries

With $D=N/4$, expanding the periodic Hann gives

$$
w_N[i]^2=\tfrac38-\tfrac12\cos(2\pi i/N)+\tfrac18\cos(4\pi i/N).
$$

The cosine terms cancel across four quarter-window translations, leaving $4(3/8)=1.5$. Let $U$ be the inverse transform including the $1/N$ scale. Synthesize

$$
h[n]=\frac{1}{1.5}\sum_{m:\,0\le n-s_m<N} w_N[n-s_m]\,\Re U_m[n-s_m].
$$

The first window ends at source index zero. The final included window starts no later than $L-1$. The number of intersecting frames is $1+\lfloor(L+N-2)/D\rfloor$. Every in-range sample sees four window positions even for a one-sample file. Extra temporal context frames inform the median without adding output. The separator computes its own overlap gain. The playback engine below has a different hop and startup policy.

The nine-frame ring inserts frame $t-4$ at slot $t\bmod9$. Once $t\ge8$, its center represents output frame $m=t-8$ at slot $(t-4)\bmod9$. The implementation overwrites the center complex spectrum with its inverse after masking. It retains a separate power ring, which future medians still need. The center spectrum is never masked twice. Insertion sort handles each fixed nine-value median with at most 36 pair comparisons. The two rings for the long pass occupy $9(2\cdot4096\cdot16+2049\cdot8)=1,327,176$ bytes, before other locals. Use a preparation thread with a sufficiently large stack or move scratch storage into a preallocated workspace.

## 4. Stretch three paths on one transport

### 4.1 Rate and position

Define $F_s$ as the source rate, $F_o$ as the output rate, $q=F_s/F_o$ and $v$ as the requested tempo relative to local source tempo. The source cursor $P$ advances by $qv$ per output sample. A direct reader would change pitch by $1200\log_2(v)$ cents. Key lock changes the distance between analysis windows while retaining natural-rate spacing inside a window.

For a constant speed the expected duration of L source samples is $L/(qv)$ output frames before rounding. For automation use

$$P[n]=P[0]+q\sum_{j=0}^{n-1}v[j].$$

For beat sync, $e=((b_{\rm host}-b_{\rm source}+0.5)\bmod1)-0.5$. The deck computes $v=(B_{\rm host}/B_{\rm source})(1+\operatorname{clip}(0.12e,-0.03,0.03))(1+u)$ with bend $u$ clamped to ±0.08. When sync is off, $v=1+u$. A wrapped beat error cannot repair a wrong downbeat. Use the correct anchor or piecewise grid.

| Branch | N | Output hop H | Hop time at 48 kHz | Bin spacing | Refills per 512 output frames |
|---|---:|---:|---:|---:|---:|
| Sustained | 4096 | 512 | 10.667 ms | 11.719 Hz | 1 |
| Residual tonal | 1024 | 128 | 2.667 ms | 46.875 Hz | 4 |
| Percussion | 512 | 64 | 1.333 ms | 93.750 Hz | 8 |

For 44.1 kHz audio at 48 kHz output and 120 → 128 BPM with no phase correction or bend, $q=0.91875$ and $qv=0.98$. The three hops consume 501.76, 125.44 and 62.72 source frames respectively. Four medium hops or eight short hops travel exactly as far as one long hop. All branches read the same P on each call. No branch rounds its own cursor forward.

### 4.2 Analysis and phase correction

For a branch with $M=N/2$, frame center $C_m=P[mH]+(M-H)q$ and actual lattice advance $A_m=(C_m-C_{m-1})/q$, take sample i at $P[mH]+(i-H)q$. In steady state $A_m=Hv$. Using observed centers handles changes within the previous hop. Different branches can still smear the same nonstationary event differently.

Use four source neighbors $a,b,c,d$ around the fractional position $j+t$ with $0\le t<1$, where b is sample j. The cubic reader computes

$$
\mathcal I(j+t)=b+\tfrac12t[(c-a)+t(2a-5b+4c-d+t(3(b-c)+d-a))].
$$

At integer positions it recovers b. It may overshoot and has no downsampling anti-alias filter. For high-rate sources, add band-limited conversion before trusting the treble.

After windowing, use the same radix-2 FFT at each size. A butterfly of length L forms $u\pm e^{-j2\pi r/L}v$ from the two input halves. The inverse conjugates the roots and divides by N. The generic Zig type sets the bit-reversal width to $\log_2N$ and builds the roots at compile time.

A stationary sinusoidal component near FFT bin $k$ should advance by $\omega_k A_m$, with $\omega_k=2\pi k/N$. The complex inter-frame product measures observed rotation. Sum channel evidence before taking the argument.

$$Z_m[k]=X_{m,L}[k]\overline{X_{m-1,L}[k]}+X_{m,R}[k]\overline{X_{m-1,R}[k]}.$$

For anti-phase stereo $R=-L$, both products add. A mono downmix would have canceled the signal. When left and right contain unrelated material at one bin with inconsistent phase motion, their products can disagree or cancel. This shared model is a tradeoff. A coherence gate or independently tracked components may be needed.

Let $\operatorname{wrap}(x)=x-2\pi\operatorname{round}(x/(2\pi))$. Estimate the residual angle and instantaneous angular frequency.

$$\epsilon_m[k]=\operatorname{wrap}(\arg Z_m[k]-\omega_k A_m),\qquad
\widehat\omega_m[k]=\omega_k+\epsilon_m[k]/A_m.$$

The residual is only determined modulo $2\pi$. For a single isolated component its local deviation from the bin center should be smaller than $\pi/A_m$ radians per sample. At $A_m=512$ and 48 kHz this corresponds to roughly ±46.875 Hz. Leakage, multiple partials and noise complicate this ideal interpretation.

### 4.3 Phase correction

The input already contains the observed advance. To obtain the desired advance $\widehat\omega H$, add the difference.

$$\psi_m[k]=\operatorname{wrap}(\psi_{m-1}[k]+(H-A_m)\widehat\omega_m[k]).$$

At unity speed the new increment is zero. At startup the correction is zero. If the same engine previously accumulated a phase correction, returning to unity while still playing can retain that correction. This is intentional continuity. A reset returns it to zero.

For example, a 440 Hz sinusoid at 48 kHz travels 0.057596 radians per sample. For the 256-frame baseline hop at 1.25×, $A=320$ and the correction per hop is about −3.686 radians before wrapping. The original frame advanced too far for the output interval. Subtracting the excess restores the intended phase travel modulo full turns.

### 4.4 Lock bins to local peaks

Independently rotating neighboring bins can disturb the phase relationships that make a partial sound focused. Compute joint power

$$E[k]=|X_L[k]|^2+|X_R[k]|^2.$$

A peak exceeds its left neighbor, equals or exceeds its right neighbor and clears a small power floor. For each interior bin choose its nearest local peak within four bins, breaking equal-distance ties toward the lower index. If none qualifies, keep the bin itself. With owner $p(k)$,

$$Y_{m,c}[k]=X_{m,c}[k]e^{j\psi_m[p(k)]}.$$

The same unit-magnitude rotation applies to both channels and bins under the same peak. At any nonzero bin, $Y_L\overline{Y_R}=X_L\overline{X_R}$ before overlap. This preserves the within-frame cross-spectrum. It does not guarantee unchanged spatial perception after multiple frames overlap. The algorithm stores the owner's correction into the follower's state for continuity if the peak moves.

The real DC and Nyquist bins remain unrotated. Conjugate symmetry is restored at $N-k$ before inverse transformation. Weak bins reset their correction. A stronger future version would track peak identity across frames, test coherence and smooth ownership transitions rather than recomputing local ownership independently.

### 4.5 Synthesis alignment

The branch accumulators add the windowed inverse transform and the squared window separately.

$$
U_c[i]\mathrel{+}=w_N[i]\Re\{\operatorname{IFFT}(Y_c)[i]\},\qquad
D[i]\mathrel{+}=w_N[i]^2.
$$

Emit $U_c[H+j]/\max(D[H+j],10^{-9})$ for $0\le j<H$. Shift both accumulators left by H and zero the vacated tail. The newest observation at index H corresponds to P in all three branches. The output deliberately omits the first H indices of a future frame that full symmetric synthesis would include. Dynamic normalization compensates for the actual window weights. Reusing the offline separator's constant 1.5 would be incorrect.

At a reset the code seeds three earlier zero-correction contributions using weighted PCM. Their forward and inverse transforms would cancel. It then computes the first new spectral frame. At unity with a fresh reset, all observations of a sample agree and normalization preserves it. Returning to unity from another speed may retain prior phase rotation. The reset null test is deliberately stricter about the initial state.

The long path asks for natural-rate positions from $P-512q$ through $P+3583q$, plus cubic neighbors. Forward file access thus reaches about 74.65 ms beyond P at 48 kHz. This describes source access, not a measured output delay. The file has already been decoded. The short path can react more quickly, but a new speed inside a long hop does not rewrite its remaining buffered output.

## 5. Protect attacks only in the percussion branch

### 5.1 Index the residual

Scan nonoverlapping 32-source-frame groups. Use stereo energy $e_i=p_L[i]^2+p_R[i]^2$. Record the local maximum at a if it exceeds 0.0025, exceeds twelve times the previous running floor and is at least $\lfloor F_s/25\rfloor$ source frames after the last accepted marker. Update the floor after each group using $F\leftarrow0.93F+0.07\bar e$.

At 48 kHz each decision covers about 0.667 ms and accepted markers are at least 40 ms apart. This rejects some flams and rolls. A leading tail can trigger a marker before its true peak. Low-level hits can miss the absolute threshold. The array holds 8,192 markers. Check Parts.overflow in a DAW and flag a partial index. Unindexed percussion still gets the short transform. The standalone display does not warn about overflow of this second index.

### 5.2 Remove, retime and restore

Let d measure output-rate samples relative to the nearest protected point. Define the envelope

$$
r(d)=\begin{cases}-d/112&d<0\\d/384&d\ge0\end{cases},\quad
t=\operatorname{clip}(2r-1,0,1),\quad
m(d)=1-t^2(3-2t).
$$

The gain is one at the center and falls to zero at −112 and +384 samples, approximately −2.33 and +8 ms at 48 kHz. The cubic shoulders have zero slope at both ends. For every analyzed source coordinate x, scale percussion by $1-m((x-a)/q)$ before the short FFT. Leave both tonal branches untouched.

For output sample i within the short hop, estimate nominal source coordinate $x=P+iqv$. At fixed local v the event belongs at offset $i_a=(a-P)/(qv)$. Compute

$$d_o=i-i_a,\qquad p_{\rm attack}[i]=m(d_o)\mathcal I_p(a+qd_o).$$

The derivative of the replay coordinate with respect to i is q. The protected sound therefore plays at natural pitch and its center follows tempo. Add the replay to the short spectral output. Ignore markers before the current reset. The renderer holds v for its short-hop prediction. A tempo ramp can change the predicted center between hops. A production host can integrate the known tempo curve and use a stable event timestamp.

### 5.3 Recombine or route the buses

$$
y=g_1\,\mathcal V_{4096}(h_1)+g_2\,\mathcal V_{1024}(h_2)+
g_3\big[\mathcal V_{512}(p_{\rm masked})+p_{\rm attack}\big].
$$

The default gains are all one. The dry event is already included in the third bus. Adding the original dry mix again would double energy. Independent phase evolution can move leaked partials in and out of phase, so leave headroom and monitor the sum. The separated branches only have an exact reconstruction guarantee before stretching, within numerical precision.

## 6. Embed in the modular DAW

### Ownership and routing

| Module | Responsibility | Thread or lifetime |
|---|---|---|
| multi.split / multi.load | Compute prepared components and index | Loader, before publishing a track |
| multi.Parts | Three equal-length stereo slices and marker list | Immutable through the final render |
| multi.Player | Three accumulators, phase histories, gains and reset | One mutable instance per voice |
| deck.Deck | Grid, gesture, effective lock, cursor, fallback and fade | Audio thread |
| stream.Cache | Original PCM for scratching, bypass and comparison modes | Producer plus audio leases |
| wave.Wave and live.Lane | Waveform overview, commands and status | Desktop example |

1. On a worker, validate the source, rate, BPM and grid. Obtain Parts with load for PCM16 or split for existing finite stereo f32 samples. Keep each Player at a stable address. Assign its prepared parts before setting the deck's multi pointer. Use the exact same source, length and sample rate for cache and parts. The render guard checks the long slice length only.
2. Publish a fully prepared voice at a block boundary. Send a mode event with value .multi and enable lock. The demo uses a loader arena and releases it after shutdown. With a general allocator, call Parts.deinit once on the owning instance after the last reader is done. Copies contain borrowed slices. Never free each player's copy when two voices share audio.
3. Supply a shared project beat for sample zero, an output rate and a constant tempo for each span. Split a span at tempo-map changes. Pass events in ascending offset order within $[0,L)$ and preserve insertion order at equal offsets. A launch at offset L belongs to the next span.
4. For stereo inserts use Deck.render. For modular breakout replace the multi pull at that call site with **one** Player.buses call per active frame. Store all three returns, apply branch gains, then sum them into the same transition and master path. Do not call pull as well. Both methods advance state. If exposing separate output ports, implement equivalent fades on those ports and specify where scratch and bypass are routed.
5. Keep UI parameter updates off the player's mutable fields. Deliver a gain target through the audio event queue and smooth each gain with $g[n]=g[n-1]+(1-e^{-1/(\tau F_o)})(g_* -g[n-1])$. A starting value of 5 ms gives gradual solo and mute transitions. This smoothing and a three-bus UI are host extensions. The included player exposes static gains and buses.

### Transport failures and recovery

Key lock is active during forward play at effective speeds 0.5× through 2× and output rates 44.1 or 48 kHz. Unsupported requests, including a missing prepared player, use the original varispeed reader and increment fallback_frames. A mode change, seek, touch, release or play-state change resets synthesis. For an active track replacement, publish a new lane or explicitly reset state. Repointing a slice to different equal-length audio would otherwise preserve stale phase and buffered output.

During scratch the signed platter velocity controls varispeed. Slip can advance a hidden reference position. On release the deck primes all active states from the selected position. The 96-frame transition holds the last sample and mixes it toward new output. At 48 kHz this is 2 ms. It can soften the first kick after a cue. For precise cue launches, prime a second voice before the boundary and finish crossfading before the attack.

The PCM cache still matters. A missing original page decays the last output by 0.96 each sample. A failed locked pull on a cache-backed mode waits 127 more samples before retry. The new mode reads resident parts directly, so its zero cache misses say little about deadline reliability. Never block a device callback to acquire missing storage.

### Capacity and scaling

Each prepared stereo frame costs $3\times2\times4=24$ bytes. Five minutes at 48 kHz requires 345,600,000 bytes, about 329.6 MiB per track or 659.2 MiB for two. During load add eight bytes per frame for decoded input, around 109.9 MiB for one such track. The measured Player size was 499,568 bytes excluding its external slices. The deck also retains its comparison engines and original PCM cache.

For a large collection, store component pages on disk indexed by source identity, preparation version, rate, channel mapping, FFT geometry and mask parameters. A tile needs contextual samples. For one offline pass a conservative neighborhood on each side is $(N-1)+4D$. Cascading both requires up to $8191+2047=10238$ frames of input context on each side for interior samples. Anchor the transform lattice to the file origin. Trim halos only after the second pass. Carry the marker floor, 32-frame grouping and last accepted event across tiles. Compare tiled and full-file outputs at every join. Tiling is a proposed optimization and is absent from the reference implementation.

## 7. Reproducible measurements

Linux, Zig 0.14.1, ReleaseSafe, synthetic inputs. All **29 tests** passed after extraction. The suite includes baseline deck tests, five new multiresolution checks and one comparative diagnostic. Tests use the Zig testing allocator for owned prepared buffers. The smoke run exercised the Linux desktop host through SDL dummy drivers.

### 7.1 The overlapping attack test

Create a 220 Hz tone of amplitude 0.15 with opposite polarity in each channel. Add four identical centered decaying chirps at source frames 12480, 16800, 21120 and 25440. Each lasts 720 samples and follows

$$b[i]=0.72e^{-i/110}\cos(0.43i+0.001i^2).$$

The construction gives a known reference. The mid channel $(L+R)/2$ contains the attacks and the side channel $(L-R)/2$ contains the tone. The processor still uses linked stereo power. It has no mid/side routing rule. The old hybrid receives the four exact markers. Mode 4 indexes its residual automatically.

In a 2,048-frame region around each ideal center, locate the largest absolute mid peak. Report the largest absolute position error across four regions. For the same regions compare the side signal with the natural-speed sine at output index n.

$$
E_{\rm dB}=10\log_{10}\frac{\sum_n(s[n]-0.15\sin(2\pi220n/48000))^2}{\sum_n(0.15\sin(2\pi220n/48000))^2}.
$$

| Speed | Mode | Worst peak error, frames | Tone error, dB |
|---|---|---:|---:|
| 0.8× | Single spectral | 489 | −49.63 |
| 0.8× | Previous hybrid | 0 | −4.97 |
| 0.8× | Multiresolution | 0 | −48.45 |
| 1.25× | Single spectral | 387 | −50.68 |
| 1.25× | Previous hybrid | 0 | −4.03 |
| 1.25× | Multiresolution | 0 | −50.30 |

The spectral baseline retains the most accurate side waveform here but displaces the transients. The new mode achieves the timing of the previous hybrid and comes within 1.2 dB of the spectral tone error at both speeds. The metric penalizes a harmless constant phase offset as well as audible modulation. This test deliberately makes the measurement easy. A mono kick and bass in the same frequency range are a harder case. The diagnostic checks finite output and transport counters. It prints the comparative numbers without enforcing a quality ranking.

### 7.2 Reconstruction and attack concentration

On 48,013 frames of independent stereo content with a left impulse, the maximum absolute sample error was $2.98\times10^{-8}$ for the component sum and $5.96\times10^{-8}$ after fresh unity playback through the three processors. The direct player test excludes the deck launch ramp.

A second fixture adds an equal-channel impulse of 0.8 at 12,480 to an inverted stereo tone. The automatic index must contain that frame. The concentration statistic divides mid energy within ±48 frames of the ideal output position by total mid energy.

| Speed | Expected and measured peak frame | Peak amplitude | Energy within ±1 ms |
|---|---:|---:|---:|
| 0.8× | 15600 | 0.79729 | 99.780% |
| 1.25× | 9984 | 0.79682 | 99.677% |

The test requires less than one frame of peak error, amplitude above 0.65 and concentration above 95%. It also checks that long-path energy exceeds percussion energy by a factor of 100 in a separate tone-only region. This checks routing on one stationary partial. It does not measure general source isolation.

### 7.3 Pitch, stereo and control behavior

For a 440 Hz inverted stereo tone, start at source frame 5,000 and render 24,000 samples at 48 kHz. Skip the first 5,000 output frames. For rising zero crossings at interpolated times $t_i$, estimate $\hat f=48000(K-1)/(t_K-t_1)$ and report $1200\log_2(\hat f/440)$ cents.

| Input | 0.5× | 0.8× | 1.25× | 2× |
|---|---:|---:|---:|---:|
| 44.1 kHz | −0.00093 | −0.00106 | −0.00010 | −0.00421 |
| 48 kHz | −0.00047 | +0.00025 | +0.00020 | −0.00508 |

All estimates were inside the five-cent test tolerance. Every sample passed $|L+R|<10^{-6}$. A frequency estimate averaged over a tone can hide short-term flutter. Other checks exercise 64- versus 251-frame partitions, a 96 to 144 BPM transition, touch release, absent-player fallback and a one-frame silence boundary.

### 7.4 Callback cost and a deadline miss

The included benchmark times 2,048 pairs of synchronized 128-frame renders from resident buffers, with source tempo 120, host tempo 132 and a seek every 320 blocks. It includes two different channel tones plus three impulses and excludes the UI, hardware, master chain and disk preparation. Both players share the same prepared audio and have independent phase histories. Here is the run from the extracted files.

| Two decks | Median µs | p99 µs | Maximum µs |
|---|---:|---:|---:|
| WSOLA | 5.8 | 258.0 | 343.2 |
| Spectral | 75.8 | 375.0 | 780.3 |
| Hybrid | 48.3 | 397.6 | 592.5 |
| Multiresolution | 293.9 | 1130.4 | **4345.3** |

The device period is $128/48000=2.667$ ms. The worst new-mode block exceeded it by about 1.68 ms. A separate run peaked at 4.08 ms. Neither run identifies how much came from scheduler interruptions versus the DSP. The extracted run prepared 65,536 frames in 69.74 ms. A dummy-driver smoke run completed 325 callbacks, 83,200 frames, 163 long hops per lane, zero missing frames and zero fallbacks. These counters do not measure device underruns.

Each steady stereo refill costs four transforms. Radix-2 butterfly work per second per deck is approximately

$$
\sum_b 4\frac{N_b}{2}\log_2N_b\frac{F_o}{H_b}
=16F_o(12+10+9)=23,808,000
$$

at 48 kHz, before phase estimation, peak search, interpolation, masks and accumulation. Every 512 frames all three paths can refill together on both decks. The benchmark demonstrates why budgeting by average CPU alone is risky.

## 8. Development priorities before a professional release

1. **Bound the worst callback.** Start by instrumenting refill and restart durations independently. Prepare future hops in a bounded worker queue. Tag every chunk with deck generation, output start frame and transport revision. Discard stale chunks after a seek. Schedule a known lookahead budget and keep scratch on the direct path. Test late work explicitly. Compare worker and callback renders for the same event sequence.
2. **Validate the second separation pass.** Repeat the overlap test with mono sources, bass glides, cymbal washes, vocals and close drum flams. Compare against a one-pass control that sends the entire first residual to the short engine. The current comparison changes both the separation and the synthesis geometry, so it cannot isolate the value of the second pass.
3. **Address phase and bleed.** Monitor the mono sum while soloing branches. Measure pre-attack energy, low-frequency envelope loss, interchannel phase and branch correlation. Try confidence-dependent phase resets or cross-branch phase alignment only where leakage is measurable. A wider mask can trade less musical noise for more bleed.
4. **Make preparation practical.** Implement the tiled cache, a load progress indicator and marker editing. Permit a track to play on the previous engine until its prepared parts are published. Offer a quantized switch at the next phrase. The current desktop loader waits for both tracks.
5. **Run a release audition.** Level-match randomized renders of cleared tracks at ±6%, ±12% and ±25%. Test isolated stems and complete mixes, listen in stereo and mono, and record judgments separately for attacks, tonal stability, width and groove. Repeat at 64, 128 and 256 frames on target interfaces with the master chain active. Treat the present mode as experimental until the listening and deadline tests pass.

## Appendix • Ten complete Zig files

Start with multi.zig for separation and branch routing, spectral.zig for the shared FFT and phase engine, and deck.zig for sample scheduling. Tests and benchmarks are independent of SDL2. Use the extraction command in §2. All source files belong in one directory.

### File multi.zig

~~~zig
const std = @import("std");
const sp = @import("spectral.zig");
const s = @import("stream.zig");
const F = s.Frame;
const A = std.mem.Allocator;
const Long = sp.Bank(4096, 512);
const Mid = sp.Bank(1024, 128);
const Short = sp.Bank(512, 64);
fn median(values: [9]f64) f64 {
    var a = values;
    for (1..9) |i| {
        const t = a[i];
        var j = i;
        while (j > 0 and a[j - 1] > t) : (j -= 1) a[j] = a[j - 1];
        a[j] = t;
    }
    return a[4];
}
// Offline. Nine complex stereo frames in chronological ring order.
fn separate(comptime n: usize, input: []const F, dst: []F) void {
    const B = sp.Bank(n, n / 8);
    const hop = n / 4;
    const bins = n / 2 + 1;
    var ring: [9][2][n]sp.C = undefined;
    var power: [9][bins]f64 = undefined;
    @memset(dst, s.zero);
    const count = (input.len + n - 2) / hop + 1;
    for (0..count + 8) |t| {
        const slot = t % 9;
        inline for (0..2) |ch| {
            const z = &ring[slot][ch];
            for (z, 0..) |*v, i| {
                const u = t * hop + i;
                const offset = n - 1 + 4 * hop;
                v.* = .{ .r = if (u >= offset and u - offset < input.len) B.window(i) * input[u - offset][ch] else 0 };
            }
            B.fft(z, false);
        }
        for (0..bins) |k| power[slot][k] = ring[slot][0][k].norm() + ring[slot][1][k].norm();
        if (t < 8) continue;
        const center = (t - 4) % 9;
        for (0..bins) |k| {
            var h: [9]f64 = undefined;
            var p: [9]f64 = undefined;
            for (0..9) |j| {
                h[j] = power[j][k];
                p[j] = power[center][@min(bins - 1, (k + j) -| 4)];
            }
            const a = median(h);
            const b = median(p);
            const gain = a / (a + b + 1e-24);
            inline for (0..2) |ch| {
                const z = &ring[center][ch];
                z[k].r *= gain;
                z[k].i *= gain;
                if (k != 0 and k != n / 2) z[n - k] = .{ .r = z[k].r, .i = -z[k].i };
            }
        }
        inline for (0..2) |ch| {
            const z = &ring[center][ch];
            B.fft(z, true);
            for (z, 0..) |v, i| {
                const u = (t - 8) * hop + i;
                if (u >= n - 1 and u - (n - 1) < input.len) dst[u - (n - 1)][ch] += @floatCast(v.r * B.window(i) / 1.5);
            }
        }
    }
}
pub const Parts = struct {
    low: []F,
    middle: []F,
    hit: []F,
    points: [8192]usize = undefined,
    count: usize = 0,
    overflow: bool = false,
    pub fn deinit(p: *Parts, a: A) void {
        a.free(p.low);
        a.free(p.middle);
        a.free(p.hit);
        p.* = undefined;
    }
    fn index(p: *Parts, rate: usize) void {
        var floor: f64 = 0;
        var i: usize = 0;
        while (i < p.hit.len) : (i += 32) {
            var peak: f64 = 0;
            var at: usize = i;
            var sum: f64 = 0;
            const end = @min(p.hit.len, i + 32);
            for (i..end) |j| {
                const v = p.hit[j];
                const e = @as(f64, v[0]) * v[0] + @as(f64, v[1]) * v[1];
                sum += e;
                if (e > peak) {
                    peak = e;
                    at = j;
                }
            }
            if (peak > 0.0025 and peak > 12 * floor and (p.count == 0 or at - p.points[p.count - 1] >= rate / 25)) {
                if (p.count == p.points.len) {
                    p.overflow = true;
                    return;
                }
                p.points[p.count] = at;
                p.count += 1;
            }
            floor = 0.93 * floor + 0.07 * sum / @as(f64, @floatFromInt(end - i));
        }
    }
};
pub fn split(a: A, x: []const F, rate: usize) !Parts {
    if (x.len == 0 or rate < 8000 or rate > 96000) return error.InvalidAudio;
    const low = try a.alloc(F, x.len);
    errdefer a.free(low);
    const middle = try a.alloc(F, x.len);
    errdefer a.free(middle);
    const hit = try a.alloc(F, x.len);
    errdefer a.free(hit);
    separate(4096, x, low);
    for (hit, x, low) |*r, v, h| inline for (0..2) |ch| {
        r[ch] = v[ch] - h[ch];
    };
    separate(1024, hit, middle);
    for (hit, middle) |*r, h| inline for (0..2) |ch| {
        r[ch] -= h[ch];
    };
    var p = Parts{ .low = low, .middle = middle, .hit = hit };
    p.index(rate);
    return p;
}
pub fn load(a: A, src: s.Source) !Parts {
    const tmp = std.heap.page_allocator;
    const x = try tmp.alloc(F, src.frames);
    defer tmp.free(x);
    var buf: [s.N]F = undefined;
    var i: usize = 0;
    while (i < x.len) : (i += s.N) {
        const n = try src.load(i / s.N, &buf);
        @memcpy(x[i..][0..n], buf[0..n]);
    }
    return split(a, x, src.rate);
}
fn read(x: []const F, pos: f64, n: usize) ?F {
    const i: usize = @intFromFloat(pos);
    const t: f32 = @floatCast(pos - @as(f64, @floatFromInt(i)));
    var y: F = undefined;
    inline for (0..2) |ch| y[ch] = @import("deck.zig").cubic(x[i -| 1][ch], x[i][ch], x[@min(i + 1, n - 1)][ch], x[@min(i + 2, n - 1)][ch], t);
    return y;
}
pub const Player = struct {
    parts: Parts = undefined,
    long: Long.Engine = .{},
    mid: Mid.Engine = .{},
    short: Short.Engine = .{},
    gains: [3]f32 = .{ 1, 1, 1 },
    pub fn reset(m: *Player) void {
        m.long.reset();
        m.mid.reset();
        m.short.reset();
    }
    pub fn buses(m: *Player, pos: f64, q: f64, v: f64) [3]F {
        const n = m.parts.low.len;
        return .{
            m.long.pull(m.parts.low, pos, n, q, v, &.{}, read).?,
            m.mid.pull(m.parts.middle, pos, n, q, v, &.{}, read).?,
            m.short.pull(m.parts.hit, pos, n, q, v, m.parts.points[0..m.parts.count], read).?,
        };
    }
    pub fn pull(m: *Player, pos: f64, q: f64, v: f64) F {
        const stems = m.buses(pos, q, v);
        var y = s.zero;
        for (stems, m.gains) |x, g| inline for (0..2) |ch| {
            y[ch] += x[ch] * g;
        };
        return y;
    }
};
~~~

### File spectral.zig

~~~zig
const std = @import("std");
const s = @import("stream.zig");
const Frame = s.Frame;
const tau = 2 * std.math.pi;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
pub const C = struct {
    r: f64 = 0,
    i: f64 = 0,
    fn mul(a: C, b: C) C {
        return .{ .r = a.r * b.r - a.i * b.i, .i = a.r * b.i + a.i * b.r };
    }
    fn conj(a: C) C {
        return .{ .r = a.r, .i = -a.i };
    }
    pub fn norm(a: C) f64 {
        return a.r * a.r + a.i * a.i;
    }
    fn unit(p: f64) C {
        return .{ .r = @cos(p), .i = @sin(p) };
    }
};
// Static analysis on the loader thread. Locations are source frames.
pub const Index = struct {
    points: [8192]usize = undefined,
    count: usize = 0,
    overflow: bool = false,
    pub fn scan(idx: *Index, src: s.Source) !void {
        idx.count = 0;
        idx.overflow = false;
        var data: [s.N]Frame = undefined;
        var page: usize = 0;
        var floor: f64 = 0;
        while (page * s.N < src.frames) : (page += 1) {
            const n = try src.load(page, &data);
            var j: usize = 0;
            while (j < n) : (j += 32) {
                var peak: f64 = 0;
                var at: usize = 0;
                var sum: f64 = 0;
                const end = @min(n, j + 32);
                for (j..end) |k| {
                    const v = data[k];
                    const e = @as(f64, v[0]) * v[0] + @as(f64, v[1]) * v[1];
                    sum += e;
                    if (e > peak) {
                        peak = e;
                        at = page * s.N + k;
                    }
                }
                if (peak > 0.0025 and peak > 12 * floor and (idx.count == 0 or at - idx.points[idx.count - 1] >= src.rate / 25)) {
                    if (idx.count == idx.points.len) {
                        idx.overflow = true;
                        return;
                    }
                    idx.points[idx.count] = at;
                    idx.count += 1;
                }
                floor = 0.93 * floor + 0.07 * sum / f(end - j);
            }
        }
    }
    pub fn slice(idx: *const Index) []const usize {
        return idx.points[0..idx.count];
    }
};
fn nearest(points: []const usize, p: f64) ?f64 {
    if (points.len == 0) return null;
    var l: usize = 0;
    var h = points.len;
    while (l < h) {
        const m = (l + h) / 2;
        if (f(points[m]) < p) l = m + 1 else h = m;
    }
    if (l == 0) return f(points[0]);
    if (l == points.len) return f(points[l - 1]);
    const a = f(points[l - 1]);
    const b = f(points[l]);
    return if (p - a < b - p) a else b;
}
// Full center, cubic shoulders. Distances measured at host rate.
fn mask(dx: f64) f64 {
    const a = if (dx < 0) -dx / 112 else dx / 384;
    const t = std.math.clamp((a - 0.5) * 2, 0, 1);
    return 1 - t * t * (3 - 2 * t);
}

pub const Standard = Bank(2048, 256);
pub const PV = Standard.Engine;
pub fn Bank(comptime N: comptime_int, comptime H: comptime_int) type {
    comptime {
        if (N < 16 or N & (N - 1) != 0 or H != N / 8) @compileError("power of two and 8 overlaps required");
    }
    return struct {
        const M = N / 2;
        const roots = blk: {
            @setEvalBranchQuota(500000);
            var table: [M]C = undefined;
            for (&table, 0..) |*v, j| v.* = C.unit(-tau * f(j) / N);
            break :blk table;
        };
        pub fn window(i: usize) f64 {
            return 0.5 - 0.5 * (if (i < M) roots[i].r else -roots[i - M].r);
        }
        pub fn fft(a: *[N]C, inverse: bool) void {
            for (0..N) |i| {
                const j = @bitReverse(i) >> (@bitSizeOf(usize) - @as(usize, @ctz(@as(usize, N))));
                if (j > i) std.mem.swap(C, &a[i], &a[j]);
            }
            var len: usize = 2;
            while (len <= N) : (len *= 2) {
                const half = len / 2;
                var start: usize = 0;
                while (start < N) : (start += len) {
                    for (0..half) |j| {
                        const root = roots[j * (N / len)];
                        const u = a[start + j];
                        const v = a[start + j + half].mul(if (inverse) root.conj() else root);
                        a[start + j] = .{ .r = u.r + v.r, .i = u.i + v.i };
                        a[start + j + half] = .{ .r = u.r - v.r, .i = u.i - v.i };
                    }
                }
            }
            if (inverse) for (a) |*z| {
                z.r /= N;
                z.i /= N;
            };
        }
        pub const Engine = struct {
            z: [2][N]C = undefined,
            previous: [2][M + 1]C = undefined,
            power: [M + 1]f64 = undefined,
            angle: [M + 1]f64 = undefined,
            owners: [M + 1]usize = undefined,
            sum: [N]Frame = undefined,
            weights: [N]f64 = undefined,
            output: [H]Frame = undefined,
            used: usize = H,
            fresh: bool = true,
            last_center: f64 = 0,
            start: f64 = 0,
            hops: u64 = 0,
            pub fn reset(p: *Engine) void {
                p.used = H;
                p.fresh = true;
            }
            fn transform(p: *Engine, advance: f64, first: bool) void {
                const valid = !first and advance > 0 and advance <= H * 2.01;
                for (0..M + 1) |k| {
                    const a = p.z[0][k];
                    const b = p.z[1][k];
                    p.power[k] = a.norm() + b.norm();
                    if (valid and k > 0 and k < M and p.power[k] > 1e-16) {
                        const u = a.mul(p.previous[0][k].conj());
                        const v = b.mul(p.previous[1][k].conj());
                        const omega = tau * f(k) / N;
                        const raw = std.math.atan2(u.i + v.i, u.r + v.r) - omega * advance;
                        const err = raw - tau * @round(raw / tau);
                        const theta = p.angle[k] + (omega + err / advance) * (H - advance);
                        p.angle[k] = theta - tau * @round(theta / tau);
                    } else p.angle[k] = 0;
                    p.previous[0][k] = a;
                    p.previous[1][k] = b;
                }
                // Assign each bin to the nearest local peak within four bins.
                for (1..M) |k| {
                    var owner = k;
                    var best: usize = 5;
                    for (@max(1, k -| 4)..@min(M, k + 5)) |j| {
                        const gap = @max(j, k) - @min(j, k);
                        if (gap < best and p.power[j] > 1e-14 and p.power[j] > p.power[j - 1] and p.power[j] >= p.power[j + 1]) {
                            owner = j;
                            best = gap;
                        }
                    }
                    p.owners[k] = owner;
                }
                for (1..M) |k| {
                    p.angle[k] = p.angle[p.owners[k]];
                    const turn = C.unit(p.angle[k]);
                    inline for (0..2) |ch| {
                        p.z[ch][k] = p.z[ch][k].mul(turn);
                        p.z[ch][N - k] = p.z[ch][k].conj();
                    }
                }
            }
            fn add(p: *Engine, l: anytype, center: f64, n: usize, q: f64, points: []const usize, first: bool, comptime read: anytype) bool {
                for (0..N) |i| {
                    const x = center + (f(i) - M) * q;
                    var v = s.zero;
                    if (x >= p.start and x < f(n)) v = read(l, x, n) orelse return false;
                    var gain = window(i);
                    if (nearest(points, x)) |at| {
                        if (at >= p.start) gain *= 1 - mask((x - at) / q);
                    }
                    inline for (0..2) |ch| p.z[ch][i] = .{ .r = gain * v[ch] };
                }
                inline for (0..2) |ch| fft(&p.z[ch], false);
                p.transform((center - p.last_center) / q, first);
                p.last_center = center;
                inline for (0..2) |ch| fft(&p.z[ch], true);
                for (0..N) |i| {
                    const w = window(i);
                    p.weights[i] += w * w;
                    inline for (0..2) |ch| p.sum[i][ch] += @floatCast(w * p.z[ch][i].r);
                }
                return true;
            }
            fn shift(p: *Engine) void {
                std.mem.copyForwards(Frame, p.sum[0 .. N - H], p.sum[H..]);
                std.mem.copyForwards(f64, p.weights[0 .. N - H], p.weights[H..]);
                @memset(p.sum[N - H ..], s.zero);
                @memset(p.weights[N - H ..], 0);
            }
            fn build(p: *Engine, l: anytype, pos: f64, n: usize, q: f64, speed: f64, points: []const usize, comptime read: anytype) bool {
                if (p.fresh) {
                    @memset(&p.sum, s.zero);
                    @memset(&p.weights, 0);
                    p.start = pos;
                    // The three initial frames have zero phase correction.
                    // Add their contributions directly, without twelve FFTs.
                    for (H..N - H) |t| {
                        const x = pos + (f(t) - H) * q;
                        if (x >= f(n)) continue;
                        const v = read(l, x, n) orelse return false;
                        var gain: f64 = 1;
                        if (nearest(points, x)) |at| {
                            if (at >= p.start) gain -= mask((x - at) / q);
                        }
                        var weight: f64 = 0;
                        for (1..M / H) |j| {
                            if (t + j * H >= N) break;
                            const w = window(t + j * H);
                            weight += w * w;
                        }
                        p.weights[t] = weight;
                        inline for (0..2) |ch| p.sum[t][ch] = @floatCast(gain * weight * v[ch]);
                    }
                }
                if (!p.add(l, pos + (M - H) * q, n, q, points, p.fresh, read)) return false;
                for (&p.output, 0..) |*v, i| {
                    const t = H + i;
                    inline for (0..2) |ch| v[ch] = @floatCast(p.sum[t][ch] / @max(p.weights[t], 1e-9));
                    const x = pos + f(i) * q * speed;
                    if (nearest(points, x)) |at| {
                        if (at < p.start) continue;
                        const dt = (x - at) / (q * speed);
                        const gain = mask(dt);
                        const dry = at + dt * q;
                        if (gain > 0 and dry >= p.start and dry < f(n)) {
                            const a = read(l, dry, n) orelse return false;
                            inline for (0..2) |ch| v[ch] += @floatCast(gain * a[ch]);
                        }
                    }
                }
                p.shift();
                p.fresh = false;
                p.used = 0;
                p.hops +|= 1;
                return true;
            }
            pub fn pull(p: *Engine, l: anytype, pos: f64, n: usize, q: f64, speed: f64, points: []const usize, comptime read: anytype) ?Frame {
                if (p.used == H and !p.build(l, pos, n, q, speed, points, read)) {
                    p.reset();
                    return null;
                }
                const v = p.output[p.used];
                p.used += 1;
                return v;
            }
        };
    };
}
test "FFT complex round trip" {
    var x: [2048]C = undefined;
    for (&x, 0..) |*v, i| v.* = .{ .r = @sin(f(i) * 0.014), .i = @cos(f(i) * 0.7) };
    const saved = x;
    Standard.fft(&x, false);
    Standard.fft(&x, true);
    for (x, saved) |u, v| try std.testing.expect(@abs(u.r - v.r) < 1e-10 and @abs(u.i - v.i) < 1e-10);
}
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
pub const Mode = enum(u8) { wsola, spectral, hybrid, multi };
pub const Op = union(enum) { mode: Mode, lock: bool, play: bool, sync_on: bool, seek: f64, touch: bool, drag: f64, bend: f64, slip: bool };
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
    multi: ?*@import("multi.zig").Player = null,
    mode: Mode = .wsola,
    points: []const usize = &.{},
    pv: @import("spectral.zig").PV = .{},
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
        d.pv.reset();
        if (d.multi) |m| m.reset();
        d.retry = 0;
        d.origin = d.last;
        d.fade = 96;
    }
    pub fn apply(d: *Deck, op: Op) void {
        switch (op) {
            .mode => |v| {
                if (v != d.mode) d.transition();
                d.mode = v;
            },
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
            const use = requested and (d.mode != .multi or (d.multi != null and d.multi.?.parts.low.len == d.frames)) and speed * (1 + d.bend) >= 0.5 - 1e-8 and speed * (1 + d.bend) <= 2.0 + 1e-8 and (clock.rate == 48000 or clock.rate == 44100);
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
                    const got = if (d.mode == .multi) d.multi.?.pull(d.pos, ratio, speed * (1 + d.bend)) else if (d.mode == .wsola) d.engine.pull(&l, d.pos, d.frames, ratio, speed * (1 + d.bend), sample) else d.pv.pull(&l, d.pos, d.frames, ratio, speed * (1 + d.bend), if (d.mode == .hybrid) d.points else &.{}, sample);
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
    player: @import("multi.zig").Player = .{},
    attacks: @import("spectral.zig").Index = .{},
    mode: A(u8) = A(u8).init(3),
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
    fn prepare(l: *Lane, allocator: std.mem.Allocator, path: []const u8, bpm: f64, anchor: f64) !void {
        const grid = d.Grid{ .bpm = bpm, .anchor = anchor };
        try grid.validate();
        const src = try s.Source.open(path);
        errdefer src.file.close();
        l.* = .{ .src = src, .deck = .{ .source_rate = src.rate, .frames = src.frames, .grid = grid } };
        if (!(anchor >= 0 and anchor * d.f(src.rate) < d.f(src.frames))) return error.BadAnchor;
        try l.wave.scan(src);
        try l.attacks.scan(src);
        if (l.attacks.overflow) std.debug.print("Attack list full, remaining audio uses spectral path.\n", .{});
        l.deck.points = l.attacks.slice();
        try l.cache.fill(src);
        l.player.parts = try @import("multi.zig").load(allocator, src);
        l.deck.multi = &l.player;
    }
    fn block(l: *Lane, clock: d.Clock, launch: ?usize, out: []s.Frame) void {
        const deck = &l.deck;
        deck.apply(.{ .mode = @enumFromInt(l.mode.load(.acquire)) });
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
    try one.prepare(a, args[1], try num(args[2]), try num(args[3]));
    defer one.src.file.close();
    try two.prepare(a, args[4], try num(args[5]), try num(args[6]));
    defer two.src.file.close();
    const ta = try std.Thread.spawn(.{}, s.Cache.worker, .{ &one.cache, one.src });
    defer one.cache.stop(ta);
    const tb = try std.Thread.spawn(.{}, s.Cache.worker, .{ &two.cache, two.src });
    defer two.cache.stop(tb);
    if (SDL_Init(0x30) != 0) return error.Init;
    defer SDL_Quit();
    const win = SDL_CreateWindow("Relay | A/B play   Q align   K lock  1/2/3/4 mode   S sync   L slip   Z zoom   arrows mix   left drag scratch   right seek", 80, 80, w.W, w.H, 0) orelse return error.Window;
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
        for (0..4) |m| {
            if (keys[30 + m] > old[30 + m]) for (h.lanes) |l| l.mode.store(@intCast(m), .release);
        }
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
            const colors = [_]u32{ 0xffb68afe, 0xff5ebaff, 0xffffcc48, 0xffea69cd };
            if (l.key_lock.load(.acquire)) for (i * 200 + 3..i * 200 + 8) |line| @memset(canvas.pixels[line][53..101], colors[l.mode.load(.acquire)]);
        }
        if (SDL_UpdateTexture(texture, null, &canvas.pixels, w.W * 4) != 0 or SDL_RenderCopy(renderer, texture, null, null) != 0) return error.Blit;
        SDL_RenderPresent(renderer);
        if (smoke and count >= 110) break;
        SDL_Delay(16);
    }
    SDL_PauseAudioDevice(dev, 1);
    std.debug.print("callbacks {d} frames {d} missed {d}/{d}\n", .{ h.blocks.load(.acquire), h.frame, one.deck.misses, two.deck.misses });
    std.debug.print("WSOLA hops {d}/{d}, fallback frames {d}/{d}\n", .{ one.deck.engine.hops, two.deck.engine.hops, one.deck.fallback_frames, two.deck.fallback_frames });
    std.debug.print("PV hops {d}/{d} attacks {d}/{d}\n", .{ one.deck.pv.hops, two.deck.pv.hops, one.attacks.count, two.attacks.count });
    std.debug.print("multi long hops {d}/{d} percussion markers {d}/{d}\n", .{ one.player.long.hops, two.player.long.hops, one.player.parts.count, two.player.parts.count });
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
test "spectral and hybrid tone stereo sweep" {
    const a = std.testing.allocator;
    const c = try a.create(s.Cache);
    defer a.destroy(c);
    const y = try a.alloc(s.Frame, 28800);
    defer a.free(y);
    for ([_]d.Mode{ .wsola, .spectral, .hybrid }) |mode| {
        for ([_]usize{ 44100, 48000 }) |rate| {
            tone(c, rate, 440);
            for ([_]f64{ 0.5, 0.8, 1, 128.0 / 120.0, 1.25, 1.5, 2 }) |speed| {
                var deck = pitched(rate);
                deck.mode = mode;
                run(&deck, c, y, 120 * speed, 0, 128);
                const hz = try frequency(y[4096..]);
                const cents = 1200 * @log2(hz / 440);
                std.debug.print(" {s} {d} {d:.5}x {d:.4} Hz {d:.4} cents\n", .{ @tagName(mode), rate, speed, hz, cents });
                try expect(@abs(cents) < 5 and deck.misses == 0 and deck.fallback_frames == 0);
                try expect(@abs(deck.pos - speed * 0.6 * d.f(rate)) < 0.001);
                for (y) |v| try expect(@abs(v[0] + v[1]) < 1e-6);
            }
        }
    }
}
test "energy concentration and onset placement" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 0);
    const src = 12480;
    c.slots[src / s.N].data[src % s.N] = .{ 0.8, -0.8 };
    for ([_]d.Mode{ .wsola, .spectral, .hybrid }) |m| {
        for ([_]f64{ 0.8, 1.25 }) |v| {
            var deck = pitched(48000);
            deck.mode = m;
            deck.points = &.{src};
            var y: [24000]s.Frame = undefined;
            run(&deck, &c, &y, v * 120, 0, 128);
            var max: f64 = 0;
            var at: usize = 0;
            var power: f64 = 0;
            var near: f64 = 0;
            for (y, 0..) |x, i| {
                const a: f64 = @abs(x[0]);
                try expect(std.math.isFinite(a));
                power += a * a;
                if (@abs(d.f(i) - 12480.0 / v) <= 48) near += a * a;
                if (a > max) {
                    max = a;
                    at = i;
                }
            }
            std.debug.print("{s} {d}x peak {d} at {d} concentration {d:.5}\n", .{ @tagName(m), v, max, at, near / @max(1e-12, power) });
            if (m == .hybrid) try expect(@abs(d.f(at) - 12480.0 / v) < 1 and near / power > 0.99);
        }
    }
}
test "hybrid unity null with attacks, independent stereo" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    for (&c.slots, 0..) |*slot, j| for (&slot.data, 0..) |*v, i| {
        v[1] = @floatCast(0.25 * @sin(0.073 * d.f(j * s.N + i)));
    };
    var deck = pitched(48000);
    deck.mode = .hybrid;
    deck.points = &.{ 1100, 4000, 6508 };
    var y: [9200]s.Frame = undefined;
    run(&deck, &c, &y, 120, 0, 127);
    var worst: f32 = 0;
    for (96..y.len) |i| for (0..2) |ch| {
        worst = @max(worst, @abs(y[i][ch] - c.slots[i / s.N].data[i % s.N][ch]));
    };
    std.debug.print(" unity max abs error {e}\n", .{worst});
    try expect(worst < 2e-6);
}
test "hybrid block boundaries, speed automation and release" {
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var x: [24000]s.Frame = undefined;
    var y: [24000]s.Frame = undefined;
    for ([_]usize{ 64, 251 }, 0..) |size, j| {
        var deck = pitched(48000);
        deck.mode = .hybrid;
        const out = if (j == 0) &x else &y;
        run(&deck, &c, out[0..12000], 96, 0, size);
        run(&deck, &c, out[12000..], 144, 0.4, size);
        try expect(@abs(deck.pos - 24000) < 0.0001);
        try expect(@abs(try frequency(out[4000..11000]) - 440) < 1 and @abs(try frequency(out[15500..]) - 440) < 1);
        deck.render(&c, clock, &.{ .{ .offset = 12, .op = .{ .touch = true } }, .{ .offset = 100, .op = .{ .touch = false } } }, out[0..128]);
        try expect(deck.pv.used == 28 and deck.misses == 0);
    }
    for (x, y) |u, v| try expect(@abs(u[0] - v[0]) < 1e-6);
}
test "automatic attack indexing from on-disk PCM" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try tmp.dir.createFile("hit.raw", .{ .read = true });
    defer file.close();
    var pcm = [_]u8{0} ** 48000;
    std.mem.writeInt(i16, pcm[24960..][0..2], 26214, .little);
    try file.writeAll(&pcm);
    const src = s.Source{ .file = file, .rate = 48000, .channels = 1, .frames = 24000, .base = 0 };
    var idx = @import("spectral.zig").Index{};
    try idx.scan(src);
    try expect(idx.count == 1 and idx.points[0] == 12480);
    var c = s.Cache{};
    try c.fill(src);
    var deck = pitched(48000);
    deck.frames = 24000;
    deck.mode = .hybrid;
    deck.points = idx.slice();
    var y: [18000]s.Frame = undefined;
    run(&deck, &c, &y, 96, 0, 128);
    try expect(y[15600][0] > 0.79 and deck.misses == 0);
}
const mr = @import("multi.zig");
const alloc = std.testing.allocator;
fn probe(x: []s.Frame, rate: usize, hz: f64) void {
    for (x, 0..) |*v, i| {
        const t: f32 = @floatCast(0.15 * @sin(2 * std.math.pi * hz * d.f(i) / d.f(rate)));
        v.* = .{ t, -t };
    }
}
test "multi complementary split and unity render of stereo mixture" {
    const x = try alloc.alloc(s.Frame, 48013);
    defer alloc.free(x);
    probe(x, 48000, 220);
    for (x, 0..) |*v, i| {
        v[1] += @floatCast(0.13 * @sin(0.09 * d.f(i)));
    }
    x[12480][0] += 0.8;
    const p = try alloc.create(mr.Player);
    defer alloc.destroy(p);
    p.* = .{ .parts = try mr.split(alloc, x, 48000) };
    defer p.parts.deinit(alloc);
    var raw: f32 = 0;
    var wet: f32 = 0;
    for (x, 0..) |v, i| {
        const y = p.pull(d.f(i), 1, 1);
        for (0..2) |ch| {
            raw = @max(raw, @abs(p.parts.low[i][ch] + p.parts.middle[i][ch] + p.parts.hit[i][ch] - v[ch]));
            wet = @max(wet, @abs(y[ch] - v[ch]));
        }
    }
    std.debug.print("split {e} rendered {e} hit {d} markers {d}\n", .{ raw, wet, p.parts.hit[12480][0], p.parts.count });
    try expect(raw < 1e-6 and wet < 2e-6 and p.parts.hit[12480][0] > 0.65);
}
test "multi automatic attack over sustained tone" {
    const x = try alloc.alloc(s.Frame, 48000);
    defer alloc.free(x);
    probe(x, 48000, 220);
    x[12480][0] += 0.8;
    x[12480][1] += 0.8;
    const p = try alloc.create(mr.Player);
    defer alloc.destroy(p);
    p.* = .{ .parts = try mr.split(alloc, x, 48000) };
    defer p.parts.deinit(alloc);
    try expect(std.mem.indexOfScalar(usize, p.parts.points[0..p.parts.count], 12480) != null);
    var energy: [3]f64 = .{ 0, 0, 0 };
    for (18000..38000) |i| {
        for ([_]f64{ p.parts.low[i][0], p.parts.middle[i][0], p.parts.hit[i][0] }, 0..) |v, k| energy[k] += v * v;
    }
    std.debug.print("quiet region branch energy {any}\n", .{energy});
    try expect(energy[0] > 100 * energy[2]);
    for ([_]f64{ 0.8, 1.25 }) |v| {
        p.reset();
        var at: usize = 0;
        var peak: f32 = 0;
        var total: f64 = 0;
        var near: f64 = 0;
        for (0..30000) |i| {
            const y = p.pull(d.f(i) * v, 1, v);
            const mid = 0.5 * (y[0] + y[1]);
            if (@abs(mid) > peak) {
                peak = @abs(mid);
                at = i;
            }
            total += mid * mid;
            if (@abs(d.f(i) - 12480 / v) <= 48) near += mid * mid;
        }
        std.debug.print("speed {d} at {d} peak {d} concentration {d}\n", .{ v, at, peak, near / total });
        try expect(@abs(d.f(at) - 12480 / v) < 1 and peak > 0.65 and near / total > 0.95);
    }
}
test "multi rate conversion stereo pitch and seek reset" {
    const p = try alloc.create(mr.Player);
    defer alloc.destroy(p);
    const x = try alloc.alloc(s.Frame, 65536);
    defer alloc.free(x);
    var y: [24000]s.Frame = undefined;
    for ([_]usize{ 44100, 48000 }) |rate| {
        probe(x, rate, 440);
        p.* = .{ .parts = try mr.split(alloc, x, rate) };
        defer p.parts.deinit(alloc);
        for ([_]f64{ 0.5, 0.8, 1.25, 2 }) |v| {
            p.reset();
            const q = d.f(rate) / 48000;
            for (&y, 0..) |*z, i| {
                z.* = p.pull(5000 + d.f(i) * v * q, q, v);
                try expect(@abs(z[0] + z[1]) < 1e-6);
            }
            const cents = 1200 * @log2(try frequency(y[5000..]) / 440);
            std.debug.print("{d} {d}x {d:.5} cents\n", .{ rate, v, cents });
            try expect(@abs(cents) < 5);
        }
    }
}
test "multi callback invariance and fallback" {
    const x = try alloc.alloc(s.Frame, 65536);
    defer alloc.free(x);
    probe(x, 48000, 440);
    const p = try alloc.create(mr.Player);
    defer alloc.destroy(p);
    p.* = .{ .parts = try mr.split(alloc, x, 48000) };
    defer p.parts.deinit(alloc);
    var c: s.Cache = undefined;
    tone(&c, 48000, 440);
    var out: [2][24000]s.Frame = undefined;
    for ([_]usize{ 64, 251 }, 0..) |size, j| {
        p.reset();
        var deck = pitched(48000);
        deck.mode = .multi;
        deck.multi = p;
        run(&deck, &c, out[j][0..12000], 96, 0, size);
        run(&deck, &c, out[j][12000..], 144, 0.4, size);
        try expect(@abs(deck.pos - 24000) < 0.001 and deck.fallback_frames == 0 and p.long.hops > 0);
        deck.render(&c, clock, &.{ .{ .offset = 12, .op = .{ .touch = true } }, .{ .offset = 100, .op = .{ .touch = false } } }, out[j][0..128]);
        try expect(p.long.used == 28 and p.short.used == 28);
        deck.multi = null;
        deck.render(&c, clock, &.{}, out[j][0..128]);
        try expect(deck.fallback_frames == 128);
    }
    for (out[0], out[1]) |a, b| try expect(@abs(a[0] - b[0]) < 1e-6);
}
test "multi tiny silent boundary" {
    var p = try mr.split(alloc, &.{s.zero}, 48000);
    defer p.deinit(alloc);
    try expect(p.count == 0 and p.hit[0][1] == 0 and p.low[0][0] == 0);
}
test "overlapping attack and tone diagnostic across deck modes" {
    const x = try alloc.alloc(s.Frame, 65536);
    defer alloc.free(x);
    probe(x, 48000, 220);
    var c: s.Cache = undefined;
    c = .{};
    const markers = [_]usize{ 12480, 16800, 21120, 25440 };
    for (markers) |at| for (0..720) |i| {
        const t = d.f(i);
        const amp: f32 = @floatCast(0.72 * @exp(-t / 110) * @cos(0.43 * t + 0.001 * t * t));
        x[at + i][0] += amp;
        x[at + i][1] += amp;
    };
    for (&c.slots, 0..) |*slot, j| {
        slot.tag = j;
        @memcpy(&slot.data, x[j * s.N ..][0..s.N]);
    }
    const p = try alloc.create(mr.Player);
    defer alloc.destroy(p);
    p.* = .{ .parts = try mr.split(alloc, x, 48000) };
    defer p.parts.deinit(alloc);
    var y: [36000]s.Frame = undefined;
    for ([_]f64{ 0.8, 1.25 }) |v| for ([_]d.Mode{ .spectral, .hybrid, .multi }) |m| {
        var deck = pitched(48000);
        deck.mode = m;
        deck.multi = p;
        deck.points = &markers;
        run(&deck, &c, &y, v * 120, 0, 128);
        var err: f64 = 0;
        var ref: f64 = 0;
        var largest: f64 = 0;
        for (markers) |at| {
            const center: usize = @intFromFloat(@round(d.f(at) / v));
            var max: f32 = 0;
            var where: usize = 0;
            for (center - 1024..center + 1024) |i| {
                const mid = @abs((y[i][0] + y[i][1]) * 0.5);
                if (mid > max) {
                    max = mid;
                    where = i;
                }
                const side = (y[i][0] - y[i][1]) * 0.5;
                const tone_ref = 0.15 * @sin(2 * std.math.pi * 220 * d.f(i) / 48000);
                err += (side - tone_ref) * (side - tone_ref);
                ref += tone_ref * tone_ref;
            }
            largest = @max(largest, @abs(d.f(where) - d.f(center)));
        }
        try expect(std.math.isFinite(err) and deck.fallback_frames == 0 and deck.misses == 0);
        std.debug.print("{s} {d}x largest peak error {d} tone error {d:.2} dB\n", .{ @tagName(m), v, largest, 10 * @log10(err / ref) });
    };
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
    const mr = @import("multi.zig");
    const input = try alloc.alloc(s.Frame, 65536);
    defer alloc.free(input);
    for (&cache.slots, 0..) |*slot, j| @memcpy(input[j * s.N ..][0..s.N], &slot.data);
    for ([_]usize{ 4000, 16000, 32000 }) |i| {
        input[i][0] += 0.6;
        cache.slots[i / s.N].data[i % s.N] = input[i];
    }
    var prep = try std.time.Timer.start();
    var parts = try mr.split(alloc, input, 48000);
    defer parts.deinit(alloc);
    std.debug.print("analysis ns {d} player bytes {d}\n", .{ prep.read(), @sizeOf(mr.Player) });
    var players = [_]mr.Player{.{ .parts = parts }} ** 2;
    for ([_]d.Mode{ .wsola, .spectral, .hybrid, .multi }) |mode| {
        std.debug.print("{s} PV bytes {d} ", .{ @tagName(mode), @sizeOf(@import("spectral.zig").PV) });
        var lanes = [_]d.Deck{.{ .source_rate = 48000, .frames = 65536, .playing = true, .synced = true, .key_lock = true, .grid = .{ .bpm = 120 } }} ** 2;
        for (&lanes, 0..) |*deck, id| {
            deck.multi = &players[id];
            deck.mode = mode;
            deck.points = &.{ 4000, 16000, 32000 };
        }
        var y: [128]s.Frame = undefined;
        var elapsed: [2048]u64 = undefined;
        var total: f64 = 0;
        var timer = try std.time.Timer.start();
        for (&elapsed, 0..) |*ns, k| {
            const n = (k % 320) * 128;
            if (n == 0) for (&lanes) |*deck| deck.apply(.{ .seek = 0 });
            const clock = d.Clock{ .beat = d.f(n) * 132 / (48000 * 60), .rate = 48000, .bpm = 132 };
            timer.reset();
            for (&lanes, 0..) |*deck, id| {
                deck.multi = &players[id];
                deck.render(cache, clock, &.{}, &y);
                total += y[127][0];
            }
            ns.* = timer.read();
        }
        std.mem.sort(u64, &elapsed, {}, std.sort.asc(u64));
        std.debug.print("bytes={d} two decks 128 frames ns median={d} p99={d} max={d} sum={d:.4} misses={d}\n", .{ @sizeOf(l.Lock), elapsed[1023], elapsed[2027], elapsed[2047], total, lanes[0].misses + lanes[1].misses });
    }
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
