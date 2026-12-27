# Relay DJ • stereo phase vocoder and transient-preserving hybrid key lock

**Modular DAW engineering notebook and runnable prototype**  
Native Zig 0.14.1 • 27 December 2026 • companion to Relay DJ Key Lock

## 1. Choose the sound before choosing the algorithm

A DJ stretching a sustained synth pad needs stable harmonics. A DJ stretching a drum break needs the attacks to land on time. Try the same cue in three modes, at the same gain and tempo. Listen for the kick against the beat, the width of sustained chords, and whether a voice seems to acquire a second, diffuse copy.

| Press | Engine | First audition | What to listen for |
|---|---|---|---|
| 1 | WSOLA | Tight loops, speech, moderate tempo changes | Repeated attacks, rough low notes, flutter between matches |
| 2 | Phase vocoder | Sustained synths, held strings and tonal passages | Soft attacks, moving stereo detail, diffuse tails |
| 3 | Hybrid | Tonal material with occasional distinct attacks | Attack placement, changes in the surrounding tonal bed |
| K | Bypass or restore key lock | Reference for all three | Varispeed pitch shift, intentional pitch movement during scratches |

The desktop demo starts in hybrid mode. The reusable Deck retains WSOLA as its default algorithm and leaves key lock disabled until requested, preserving its prior API behavior. The host can select a different mode for each lane. The keyboard controls both lanes together for easy comparisons.

**Engineering status.** This is a file-backed real-time DSP prototype with a native two-deck test host. The source implements a stereo FFT phase vocoder with peak phase locking, a second path for short attacks, the previous WSOLA baseline, waveform drawing, a paged PCM reader, scratching and beat sync. The hybrid uses an offline index of local energy peaks and real-time resynthesis. It does not separate instruments or perform harmonic/percussive source separation. It is intended for professional-quality development. Commercial sound quality, physical output latency and sustained real-time safety have not been established.

The complete source is in this document. No previous project or browser layer is required. The DSP, tests and benchmark use the Zig standard library. The optional desktop demo links SDL2 for windowing, user input, texture transfer and audio device access. The code is supplied as an independently buildable module set, without modifying an existing DAW repository.

### Reading map

| Section | Engineering task |
|---|---|
| 2 | Build, run, listen and operate the deck |
| 3 | Separate timeline speed from pitch |
| 4 | Derive the FFT and weighted overlap-add |
| 5 | Estimate instantaneous frequency, propagate phase and preserve stereo |
| 6 | Detect and reinsert attacks |
| 7 | Integrate the processor into transport, scratch and cache handling |
| 8 | Compare output, test results and callback costs |
| 9 | Decide what is required before a studio release |
| Appendix | Nine complete Zig files |

## 2. Build and audition

### Extract all source files

Save each fenced Zig block under its appendix heading in one clean folder. As an optional shortcut, put the Markdown document one directory above an empty working directory and run this POSIX shell command there. It overwrites matching filenames in that directory.

    awk '/^### File [a-z]+[.]zig$/ {name=$3} /^~~~zig$/ {copy=1;next} /^~~~$/ {if(copy)close(name);copy=0;next} copy {print > name}' ../Relay_DJ_Hybrid_Key_Lock.md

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
- **S** toggles tempo and phase following. **K** toggles the key-lock request. **1 / 2 / 3** select WSOLA, spectral or hybrid. A purple, blue or amber stripe indicates the requested mode while K is enabled.
- **Left drag** scratches the selected lane. **L** toggles slip. **Right click** seeks in the visible window. **Z** changes between an overview and an eight-second view.
- **Arrow keys** move the shared crossfader. **Escape** closes the demo.
- The upper lane is turquoise and the lower lane orange. White shows nominal playback position. A separate green stripe indicates sync requested. Red means at least one in-file source read was unavailable during playback. The mode stripe does not indicate a temporary scratch or speed bypass.

### A practical audition sequence

Start with low monitoring gain. Move the fader to one side and compare replayed sections using Q. Compare at 120 → 120 first. Then compare a modest change such as 120 → 128. Restart at a slower project tempo such as 96 BPM for the expansion test. Keep source BPM and anchor values fixed. Toggle K for the speed-only reference. Select an algorithm before restarting each pass so the short mode-change ramp does not determine your impression. The pulse fixtures are for timing. Use local audio you have permission to use for full-mix listening.

## 3. What must stay invariant

The source grid is expressed in source seconds. The project transport is expressed in output frames and beats. The phase vocoder runs on an analysis lattice measured in output-rate samples. Mixing these units produces a pitch error even with correct FFT code.

| Symbol | Meaning |
|---|---|
| $F_s,F_o$ | Source and output sample rates |
| $q=F_s/F_o$ | Source frames per natural-rate output sample |
| $B_s,B_h$ | Local source grid BPM and host BPM |
| $v$ | Dimensionless playback speed, approximately $B_h/B_s$ |
| $P_m$ | Ideal source-frame cursor at synthesis hop $m$ |
| $N=2048$ | Transform length per channel |
| $M=N/2=1024$ | Center index and highest unique real-signal bin |
| $H=256$ | Synthesis hop in output frames |
| $A_m$ | Observed analysis advance between centers in output-rate units |

For a source sine $x[j]=\sin(2\pi f_0j/F_s)$, a conventional variable-rate reader samples at $j=nqv$. Its output frequency is $vf_0$ and the pitch displacement in cents is $1200\log_2(v)$. At 120 → 128 BPM, $v=16/15$, duration becomes $15/16$ of the original and varispeed moves a 440 Hz tone to 469.33 Hz. A successful locked reader still finishes in $15/16$ of the source duration while retaining the 440 Hz center.

Keep the ideal transport integral independent of the chosen algorithm.

$$P_{m+1}=P_m+q\sum_{j=0}^{H-1}v_{mH+j}.$$

The STFT reader takes natural-rate samples within a frame, separated by $q$ source frames. It changes the distance between analysis centers instead of changing the pitch inside the frame. The actual advance is

$$A_m=(C_m-C_{m-1})/q,\qquad C_m=P_m+(M-H)q.$$

For constant speed, $A_m=Hv$. Calculate the difference from actual centers. Using the most recent speed multiplied by H gives the wrong phase increment when a speed change happened inside the last hop. The constant center bias cancels in the difference. Its role in alignment is explained below.

**Worked case.** At 44,100 → 48,000 Hz, $q=0.91875$. With 120 → 128 BPM, the nominal transport advances 0.98 source frame per output frame. One output hop advances 250.88 source frames or 273.06667 analysis samples. Using 250.88 directly in the phase formula would mix source and lattice units.

## 4. FFT, windows and reconstruction

### 4.1 Implement a fixed-size transform

The Zig implementation uses an in-place radix-2 decimation-in-time transform. Bit reversal uses 11 bits because $2048=2^{11}$. Each stage doubles the butterfly length from 2 to N. With $W_N=e^{-j2\pi/N}$ and stage length $L$,

$$u=a[r],\qquad v=W_N^{jN/L}a[r+L/2],\qquad a'[r]=u+v,\quad a'[r+L/2]=u-v.$$

An inverse transform conjugates the twiddle and divides all outputs by N. The sine/cosine table is built at compile time in f64. Phase, power and normalization weights also use f64. PCM and rolling stereo sums use f32. A regular stereo hop takes two forward and two inverse transforms, or $4(N/2)\log_2 N=45,056$ complex butterflies. At 48 kHz this is 187.5 hops per second per deck. The cost is periodic. A fast average does not bound the busiest block.

The root table, output arrays and index width must be changed together if you choose a different N. This implementation does not expose arbitrary FFT sizes. The complex round-trip unit test compares both real and imaginary components against the original values within $10^{-10}$.

### 4.2 Frame geometry

Use the periodic Hann window

$$w[n]=\frac12-\frac12\cos(2\pi n/N),\qquad 0\le n<N.$$

For each channel $c$, sample at $x_n=C_m+(n-M)q=P_m+(n-H)q$. The analysis frame is

$$X_{m,c}[k]=\sum_{n=0}^{N-1}w[n]\,r_c(x_n)e^{-j2\pi kn/N}.$$

Here $r_c$ is the interpolated source after removing any protected attack region. The first sample reaches 256 lattice samples behind the nominal position. The far edge reaches 1,791 ahead, about 37.31 ms at 48 kHz. The source reader uses a four-point cubic interpolator with up to two further source-frame neighbors. This is a requirement on decoded media availability. A file-backed deck can read ahead. A live microphone would need a different latency and buffering policy.

The implementation emits indices $H$ through $2H-1$ of the current overlap array. In natural-rate coordinates the current frame at index H corresponds exactly to the ideal transport cursor. This is a deliberately truncated overlap policy. The next analysis frame would contribute its rising first H samples to that interval in a conventional symmetric full-overlap reconstruction. Relay emits before that frame is processed. The denominator therefore uses only contributions actually present.

### 4.3 Weighted overlap-add and startup

After inverse transformation, multiply by the same window. Let $U[n]$ be accumulated stereo output and $D[n]$ the accumulated squared window.

$$U_c[n]\leftarrow U_c[n]+w[n]\,\operatorname{Re}(\operatorname{IFFT}(Y_c)[n]),\qquad D[n]\leftarrow D[n]+w[n]^2.$$

$$y_c[i]=U_c[H+i]/\max(D[H+i],10^{-9}),\quad 0\le i<H.$$

Shift U and D left by H and zero the newly exposed tail. In a unity-speed, zero-correction pass every overlapping observation describes the same sample, so the window products cancel. A fixed normalization constant is inappropriate for the startup and truncated overlap. The unity regression checks independent left and right signals with attack masks active.

A naïve reset required four complete stereo STFT passes to establish the first output. All three historical priming frames use exactly the same initial phase correction of zero. Their FFTs and inverse FFTs cancel algebraically. The revised implementation seeds their sums directly. For each relevant index $t$ accumulate $w[t+jH]^2$ for $j=1,2,3$ inside the window. Multiply that sum by the common masked natural-rate sample. Then perform only the current stereo transform. This avoids twelve transforms at each restart. It still needs extra source reads during priming. No sample before the new cue is intentionally used as a frame center. The cubic interpolation kernel can reach one source neighbor before a fractional cue.

### 4.4 Sample-rate conversion

For fractional coordinate $p$ let $j=\lfloor p\rfloor$ and $u=p-j$. The original deck reader uses neighbors $a,b,c,d$ from frames $j-1$ through $j+2$:

$$\mathcal I(p)=b+\tfrac12u[(c-a)+u(2a-5b+4c-d+u(3(b-c)+d-a))].$$

The same coordinate is used on both channels. This reader preserves original samples at integer positions but can overshoot. It has no band-limiting filter. A professional deployment needs an anti-aliased converter for downsampling, especially 96 kHz sources and fast scratch gestures. A stopband test should precede claims about transparency at those rates.

## 5. Phase propagation without independent left/right drift

### 5.1 Derive a shared frequency observation

A stationary sinusoidal component near FFT bin $k$ should advance by $\omega_k A_m$, with $\omega_k=2\pi k/N$. The complex inter-frame product measures observed rotation. Sum channel evidence before taking the argument.

$$Z_m[k]=X_{m,L}[k]\overline{X_{m-1,L}[k]}+X_{m,R}[k]\overline{X_{m-1,R}[k]}.$$

For anti-phase stereo $R=-L$, both products add. A mono downmix would have canceled the signal. When left and right contain unrelated material at one bin with inconsistent phase motion, their products can disagree or cancel. This shared model is a tradeoff. A coherence gate or independently tracked components may be needed.

Let $\operatorname{wrap}(x)=x-2\pi\operatorname{round}(x/(2\pi))$. Estimate the residual angle and instantaneous angular frequency.

$$\epsilon_m[k]=\operatorname{wrap}(\arg Z_m[k]-\omega_k A_m),\qquad
\widehat\omega_m[k]=\omega_k+\epsilon_m[k]/A_m.$$

The residual is only determined modulo $2\pi$. For a single isolated component its local deviation from the bin center should be smaller than $\pi/A_m$ radians per sample. At $A_m=512$ and 48 kHz this corresponds to roughly ±46.875 Hz. Leakage, multiple partials and noise complicate this ideal interpretation.

### 5.2 Accumulate a correction, not an absolute output phase

The input already contains the observed advance. To obtain the desired advance $\widehat\omega H$, add the difference.

$$\psi_m[k]=\operatorname{wrap}(\psi_{m-1}[k]+(H-A_m)\widehat\omega_m[k]).$$

At unity speed the new increment is zero. At startup the correction is zero. If the previous mode accumulated a phase correction, returning to unity while still playing can retain that correction. This is intentional continuity. A reset returns it to zero.

For example, a 440 Hz sinusoid at 48 kHz travels 0.057596 radians per sample. At 1.25×, $A=320$ and the correction per hop is about −3.686 radians before wrapping. The original frame advanced too far for the output interval. Subtracting the excess restores the intended phase travel modulo full turns.

### 5.3 Lock bins to local peaks

Independently rotating neighboring bins can disturb the phase relationships that make a partial sound focused. Compute joint power

$$E[k]=|X_L[k]|^2+|X_R[k]|^2.$$

A peak exceeds its left neighbor, equals or exceeds its right neighbor and clears a small power floor. For each interior bin choose its nearest local peak within four bins, breaking equal-distance ties toward the lower index. If none qualifies, keep the bin itself. With owner $p(k)$,

$$Y_{m,c}[k]=X_{m,c}[k]e^{j\psi_m[p(k)]}.$$

The same unit-magnitude rotation applies to both channels and bins under the same peak. At any nonzero bin, $Y_L\overline{Y_R}=X_L\overline{X_R}$ before overlap. This preserves the within-frame cross-spectrum. It does not guarantee unchanged spatial perception after multiple frames overlap. The algorithm stores the owner's correction into the follower's state for continuity if the peak moves.

The real DC and Nyquist bins remain unrotated. Conjugate symmetry is restored at $N-k$ before inverse transformation. Weak bins reset their correction. A stronger future version would track peak identity across frames, test coherence and smooth ownership transitions rather than recomputing local ownership independently.

## 6. Hybrid attack protection

### 6.1 Why a second path is useful

An isolated attack occupies many channels of the spectrum at one instant. A phase vocoder estimates local sinusoidal motion and can spread that impulse through time. In the test below, pure spectral processing at 0.8× produced a strongest sample 458 output frames early. At 48 kHz this is 9.54 ms. Measuring only the frequency of a held tone would miss it completely.

The hybrid factors the input into a masked background for the phase vocoder and a short original-rate interval around each detected peak. Both derive timing from one source map. There is no learned separator, external model or requirement for stored stems.

### 6.2 Detect attacks once on a worker

The optional host runs Index.scan when loading a file. It scans a page at a time and divides decoded PCM into groups of 32 source frames. For stereo power $e_i=L_i^2+R_i^2$, measure peak $p_j$ and mean $\bar e_j$. The running background follows

$$F_{j+1}=0.93F_j+0.07\bar e_j.$$

Save the source frame of the maximum when $p_j>0.0025$, $p_j>12F_j$ and the previous saved peak is at least 40 ms away. The factor 12 corresponds to roughly 10.8 dB in power. This is the first qualifying block's maximum, not necessarily the physical attack onset. A slow fade can cross the threshold. Quiet percussion, rolls and a weak snare over sustained bass can be missed. The 40 ms minimum prevents closely spaced events from being indexed separately. The adaptation time varies with source rate because the block length is in frames.

The fixed table holds 8,192 source locations, approximately 64 KiB on 64-bit targets. Overflow is flagged and scanning stops. Later material outside any retained marker's support takes the spectral path. For product use, replace this demo scan with immutable analysis revisions in the library. Let users add or remove anchors, audition a marker and preserve those edits when reanalyzing a track.

### 6.3 Split with a complementary mask

Let $a$ be the nearest indexed source position and $d=(x-a)/q$ the local source distance in natural-rate output frames. Define the asymmetric coordinate

$$r(d)=\begin{cases}-d/112&d<0\\d/384&d\ge0\end{cases},\qquad
u=\operatorname{clip}(2r-1,0,1),\qquad m(d)=1-u^2(3-2u).$$

The attack is fully protected through half each side's radius. Outside the full radius its mask is zero. At 48 kHz the full support reaches about 2.33 ms before and 8 ms after the peak. The flat center spans 56 samples before through 192 after. Both channels share this mask. The background sent to the FFT uses $[1-m(d)]x$. Binary search locates the nearest marker without allocating. The reference uses one search per sample, so it remains an obvious optimization target.

### 6.4 Put the attack back on beat

At synthesis-hop start the nominal position is P. For output offset $i$ the local prediction is $x=P+iqv$. The anchor is expected at local output offset $(a-P)/(qv)$. Distance from that desired output event is

$$d_o=(x-a)/(qv)=i-(a-P)/(qv).$$

Read the protected audio at $x_d=a+q d_o$ and add $m(d_o)\mathcal I(x_d)$ to the spectral result. The derivative of $x_d$ with respect to i is q. Thus the attack travels at natural pitch and its center follows the project time. At unity speed the two masks are complementary in the same coordinates. At other speeds the background is transformed and may move relative to the dry interval. The recombination is approximate, especially when a chord continues under percussion.

The code holds v constant across this 256-sample prediction. At 48 kHz that is about 5.33 ms. Speed automation within a hop can move the true attack time. A DAW with a known future tempo curve should solve for $i_a$ from $P+q\sum_{j<i_a}v_j=a$ and use the resulting fractional anchor offset. Use one stable event identity across hop boundaries. Rapid changes call for explicit scheduling and regression tests.

### 6.5 What is distinct from harmonic/percussive separation

The hybrid briefly protects every component near the event, including any sustained bass or vocal. A frequency-selective upgrade could estimate harmonic support from median magnitudes across time and percussive support across frequency. Define nonnegative estimates $h,p$ and $M_p=p^2/(h^2+p^2+\varepsilon)$, $M_h=1-M_p$. Link the masks across channels. Process the harmonic portion spectrally and the percussive portion with anchored grains. Align both synthesis paths before summing. This is a future experiment. The prototype uses the explicit time-domain masks above.

Background reading includes [Driedger, Müller and Ewert, Improving Time-Scale Modification of Music Signals Using Harmonic-Percussive Separation](https://www.audiolabs-erlangen.de/resources/2014-SPL-HPTSM/) and [Driedger and Müller, A Review of Time-Scale Modification of Music Signals](https://www.cs.bu.edu/fac/snyder/cs583/Literature%20and%20Resources/AReviewOfTimeScaleModification.pdf). The parameters, implementation and tests in this guide are project-specific. The research papers do not establish the quality of this implementation.

## 7. Integrate the processor into transport, scratch and cache handling

### Clock ownership

Run one Deck per independently controlled lane. Send each lane the same project beat at the start of a render span. The host owns the tempo map. Split a block at project tempo changes and pass the recalculated beat into each span. For an internal loop, schedule a seek at the wrap sample and rebase subsequent offsets. For a seamless production loop, prepare a second voice in advance.

For constant host BPM $B$ and sample rate $F_o$, the beat is $b(i)=b_0+iB/(60F_o)$. Let $g$ be the local source beat and $B_g$ its local BPM. The shortest signed error in beats is

$$e=(b-g)-\lfloor b-g+0.5\rfloor.$$

With sync enabled, compute

$$v={B\over B_g}\left[1+\operatorname{clamp}(0.12e,-0.03,0.03)\right](1+u),\qquad |u|\le0.08.$$

With sync off, $v=1+u$. A positive error advances a lagging deck. At 128 BPM against 120 BPM with a 0.1-beat lag and zero bend, the instantaneous speed is about 1.07947. The phase controller cannot distinguish the wrong bar from the right bar. Cue selection and bar alignment belong to the launch scheduler. If a cue deliberately starts off the grid, preserve the intended offset in the host reference.

The waveform cursor must follow the fractional transport position. Never add an FFT hop to it when a new analysis frame is requested. The pull function generates a hop on demand, while the audio thread consumes one stereo frame at a time. This is why changing callback size need not change pitch or travel distance.

### Event and state contract

| Situation | Prototype action | Host responsibility |
|---|---|---|
| Start, stop, seek or mode change | Invalidate synthesis state and start a 96-frame ramp | Deliver an ordered event at the intended frame |
| Key lock requested | Use the selected engine during forward playback at supported rates and speeds | Distinguish requested state, effective state and fallback counter |
| Touch or reverse drag | Read the source with signed varispeed and filtered platter velocity | Scale movement to source frames and preserve gesture order |
| Slip release | Resume from the hidden advancing position and prime fresh synthesis | Prefetch the shadow position when it diverges from the platter |
| Missing locked input | Decay the last output, skip 127 further attempts and then retry | Publish page demand and monitor missing frames |
| End of track | Stop and invalidate buffered audio | Decide whether to relaunch, loop or remain stopped |

The ramp mixes a held previous stereo value with the new output. For sample $j=0,\ldots,95$ use $y_j=(1-j/96)y_{-1}+(j/96)x_j$. This costs 2 ms of transition at 48 kHz and can attenuate a downbeat exactly on a seek. A cue-safe upgrade would pre-roll the incoming voice on the worker or on a spare render lane and finish the transition before the downbeat. Avoid applying another gain ramp inside the protected attack.

Platter tracking uses a target velocity of $(P_t-P)/(0.006 F_s)$ clipped to ±4 and a one-pole smoothing coefficient $1-\exp[-1/(0.003 F_o)]$. Scratch naturally changes pitch. In slip mode, the shadow transport continues to follow the host while the listener hears the moving platter. For a pad-triggered beat jump use a seek, since simulating a drag would engage the wrong path.

### Real-time boundaries

1. Validate positive rates and tempos, nonempty tracks, finite controls, ordered beat anchors, valid marker positions and event offsets before entering render. Each offset must be in the half-open interval $[0,L)$ for a span of L frames. Carry an event at L into the next span. Preserve insertion order on ties.
2. Decode PCM pages on a worker. Keep the marker slice immutable while the audio thread can see it. A track change should swap an entire prepared lane at a block boundary and retire the old storage only after the last render lease ends.
3. Reserve cache history and future coverage for the full analysis window, interpolation neighbors and protected-event reads. Check the union of both decks' working sets under slip and seek. The included simple demand position only follows the current head. Long jumps can starve it.
4. Route stereo output to the cue and master buses after rendering. Keep headphone gain, crossfader law and master limiting outside key lock. Compare modes at equal perceived level and leave headroom for overlap peaks.
5. Expose counters through a snapshot. Count failure frames separately from fallbacks and hardware underruns. Do all logging, memory allocation, decoding and UI drawing away from the audio callback.

The algorithm reads ahead in a file. Availability of future samples is the central difference between a deck and a live microphone insert. To adapt this code to a live stream, buffer enough input for the latest requested sample, timestamp the resulting output and report the measured end-to-end latency to the graph. A live stream running persistently faster than input eventually empties its buffer. A file deck can request additional pages.

## 8. Compare output, test results and callback costs

The Linux ReleaseSafe run passed **23 of 23 tests**. They include baseline deck behavior, FFT reconstruction, pitch and stereo checks, attack placement, transport discontinuities, callback partitioning, automatic marker detection and cache recovery. The numbers below are engineering measurements on synthetic data.

### Pitch and channel relationship

The sweep renders 28,800 output frames at 48 kHz from a 440 Hz tone at two source rates, with the right channel inverted. Discard 4,096 frames, interpolate rising zero crossings and estimate frequency from M crossings at positions $t_1,\ldots,t_M$.

$$\hat f={F_o(M-1)\over t_M-t_1},\qquad c=1200\log_2(\hat f/440).$$

| Speed | Phase vocoder at 44.1 kHz input, cents | Phase vocoder at 48 kHz input, cents |
|---:|---:|---:|
| 0.5 | 0.0000 | 0.0000 |
| 0.8 | 0.0000 | 0.0000 |
| 1.0 | 0.0000 | 0.0000 |
| 1.06667 | 0.0000 | 0.0000 |
| 1.25 | −0.0003 | −0.0004 |
| 1.5 | 0.0002 | 0.0002 |
| 2.0 | 0.0008 | 0.0008 |

The hybrid has no markers in this test and follows the same spectral path. The assertions require absolute pitch error below five cents, $|L+R|<10^{-6}$ throughout, correct source travel and zero fallbacks or misses. Rounded zeros describe this estimator's output. A stable average frequency can hide flutter. A polarity null is also only one stereo condition. A second unity-speed test with independent channels and attack masks measured about $5.96\times10^{-8}$ maximum absolute reconstruction error after startup.

### Attack placement

Place one impulse of magnitude 0.8 at source frame 12,480 and render at equal input and output rates of 48 kHz. The expected center is $n_*=12480/v$. Measure the strongest absolute left sample and the energy concentration

$$C={\sum_{|n-n_*|\le48}y_L[n]^2\over\sum_n y_L[n]^2}.$$

| Mode | Speed | Expected frame | Peak frame | Peak magnitude | C |
|---|---:|---:|---:|---:|---:|
| WSOLA | 0.8 | 15600 | 15600 | 0.8000 | 1.00000 |
| Spectral | 0.8 | 15600 | 15142 | 0.5002 | 0.01546 |
| Hybrid | 0.8 | 15600 | 15600 | 0.8000 | 1.00000 |
| WSOLA | 1.25 | 9984 | 9984 | 0.8000 | 1.00000 |
| Spectral | 1.25 | 9984 | 9984 | 0.2728 | 0.43829 |
| Hybrid | 1.25 | 9984 | 9984 | 0.8000 | 1.00000 |

At 0.8× the spectral peak arrives 458 samples, or about 9.54 ms, early. At 1.25× it arrives on time but much of the energy is dispersed. This is why peak timing alone is insufficient. Hybrid and WSOLA both preserve this isolated event. The comparison gives the hybrid a known marker. A separate disk test runs the automatic indexer on synthetic PCM and checks the detected frame and rendered attack. Neither test establishes detection accuracy in a dense track.

The automation test changes the master from 96 to 144 BPM against a 120 BPM grid. It compares renders partitioned into 64- and 251-frame spans. It also exercises touch and release. Keep these tests when replacing the FFT or changing queue sizes. A change that breaks partition invariance can produce different audio in a DAW bounce.

### Cost of two synchronized decks

The benchmark measures 2,048 pairs of 128-frame renders at 48 kHz with two resident synthetic channels, a 120 to 132 BPM change and a repeated seek every 320 blocks. Both lanes can refill on the same boundary. Here is one run, converted from nanoseconds to microseconds.

| Mode | Median µs | p99 µs | Maximum µs | Missing frames |
|---|---:|---:|---:|---:|
| WSOLA | 5.73 | 245.85 | 298.96 | 0 |
| Spectral | 50.69 | 362.29 | 2514.29 | 0 |
| Hybrid | 37.24 | 366.89 | 719.07 | 0 |

The entire device deadline is $10^6L/F_o=2666.67$ µs. The worst spectral block in this run left about 152 µs for everything else. A 256-frame synthesis hop creates uneven work across 128-frame callbacks, so the median obscures the cost of refill. Different scheduling and CPU conditions can change or reverse the observed ranking. The cache miss field does not count late callbacks. The desktop smoke test uses SDL dummy drivers, which cannot verify hardware performance.

A second run from the extracted listings measured maximum times of 441 µs for WSOLA, 480 µs for spectral and 551 µs for hybrid. The simulated device completed 367 callbacks with zero missing or fallback frames on both lanes. This variation is one reason to collect long runs on the intended hardware.

In this build the spectral state occupies 157,792 bytes and the WSOLA state occupies 38,432 bytes per deck. The two decks reserve 392,448 bytes for these two engines alone. Budget cache pages, waveform data, index storage, thread stacks and the rest of the graph separately.

## 9. Decide what is required before a studio release

**Keep all three modes available during development.** Use the spectral mode as a diagnostic control. Compare the hybrid against WSOLA on actual program material before choosing defaults for full tracks or stems.

| Next experiment | Failure it should expose | Measurement or decision |
|---|---|---|
| Dry kick under a sustained sub | Low end dips or doubles during reinsertion | Compare the low-band envelope and attack alignment over several bars |
| Close vocal with breath, consonants and vibrato | False events, chorus or brittle sibilance | Listen blind at ±6%, ±12% and ±25%, then inspect the marker overlay |
| Wide pads, hard pans and delayed stereo pairs | Wandering image or mono cancellation | Measure bandwise interchannel phase, correlation and mono fold-down |
| Dense hats over reverberant snare | Repeated or missed events | Hand-label a small evaluation set, report precision, recall and timing distribution |
| Repeated cue on the first kick | Ramp removes the leading edge | Compare a primed spare voice with the current cold restart |
| Four decks with the production master chain | Refill bursts and I/O contention | Record device underruns, maximum and p99.99 render time at 64, 128 and 256 frames |
| Variable tempo and abrupt rate automation | Timing errors straddling hop boundaries | Compare measured onset positions to an integrated tempo map |

First improve the worst callback. Keep the existing compile-time FFT table, prewarm caches and profile spectral peak assignment and trigonometric operations on the target CPU. If processing is moved to a worker, use a bounded queue with generation numbers for seek cancellation, a documented lead time and a tested failure path. Never block the audio thread waiting for a hop. Re-run the impulse and transport tests after each optimization.

Then improve the sound. Compare the full-band attack mask with a frequency-selective split, evaluate a longer bass window against the present one and test a band-limited resampler at high input rates. Expose an editable attack overlay before adding more automatic rules. A single incorrectly protected snare is much easier to diagnose when the user can bypass its marker.

A release decision needs listening trials on cleared material, real audio interfaces and long stress runs. These checks are outstanding. The numerical results here establish a reproducible starting point for those decisions.

## Appendix • Complete native Zig source

Extract all nine files together. Start with spectral.zig for DSP, deck.zig for state transitions, and tests.zig for executable examples. The desktop host and its fixture generator are optional for embedding.


### File spectral.zig

~~~zig
const std = @import("std");
const s = @import("stream.zig");
const Frame = s.Frame;
pub const N = 2048;
pub const H = 256;
const M = N / 2;
const tau = 2 * std.math.pi;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
const C = struct {
    r: f64 = 0,
    i: f64 = 0,
    fn mul(a: C, b: C) C {
        return .{ .r = a.r * b.r - a.i * b.i, .i = a.r * b.i + a.i * b.r };
    }
    fn conj(a: C) C {
        return .{ .r = a.r, .i = -a.i };
    }
    fn norm(a: C) f64 {
        return a.r * a.r + a.i * a.i;
    }
    fn unit(p: f64) C {
        return .{ .r = @cos(p), .i = @sin(p) };
    }
};
const roots = blk: {
    @setEvalBranchQuota(100000);
    var table: [M]C = undefined;
    for (&table, 0..) |*v, j| v.* = C.unit(-tau * f(j) / N);
    break :blk table;
};
fn window(i: usize) f64 {
    return 0.5 - 0.5 * (if (i < M) roots[i].r else -roots[i - M].r);
}
fn fft(a: *[N]C, inverse: bool) void {
    for (0..N) |i| {
        const j = @bitReverse(@as(u11, @intCast(i)));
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
test "FFT complex round trip" {
    var x: [N]C = undefined;
    for (&x, 0..) |*v, i| v.* = .{ .r = @sin(f(i) * 0.014), .i = @cos(f(i) * 0.7) };
    const saved = x;
    fft(&x, false);
    fft(&x, true);
    for (x, saved) |u, v| try std.testing.expect(@abs(u.r - v.r) < 1e-10 and @abs(u.i - v.i) < 1e-10);
}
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
pub const PV = struct {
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
    pub fn reset(p: *PV) void {
        p.used = H;
        p.fresh = true;
    }
    fn transform(p: *PV, advance: f64, first: bool) void {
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
    fn add(p: *PV, l: *s.Lease, center: f64, n: usize, q: f64, points: []const usize, first: bool, comptime read: anytype) bool {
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
    fn shift(p: *PV) void {
        std.mem.copyForwards(Frame, p.sum[0 .. N - H], p.sum[H..]);
        std.mem.copyForwards(f64, p.weights[0 .. N - H], p.weights[H..]);
        @memset(p.sum[N - H ..], s.zero);
        @memset(p.weights[N - H ..], 0);
    }
    fn build(p: *PV, l: *s.Lease, pos: f64, n: usize, q: f64, speed: f64, points: []const usize, comptime read: anytype) bool {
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
    pub fn pull(p: *PV, l: *s.Lease, pos: f64, n: usize, q: f64, speed: f64, points: []const usize, comptime read: anytype) ?Frame {
        if (p.used == H and !p.build(l, pos, n, q, speed, points, read)) {
            p.reset();
            return null;
        }
        const v = p.output[p.used];
        p.used += 1;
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
pub const Mode = enum(u8) { wsola, spectral, hybrid };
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
                    const got = if (d.mode == .wsola) d.engine.pull(&l, d.pos, d.frames, ratio, speed * (1 + d.bend), sample) else d.pv.pull(&l, d.pos, d.frames, ratio, speed * (1 + d.bend), if (d.mode == .hybrid) d.points else &.{}, sample);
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
    attacks: @import("spectral.zig").Index = .{},
    mode: A(u8) = A(u8).init(2),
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
        try l.attacks.scan(src);
        if (l.attacks.overflow) std.debug.print("Attack list full, remaining audio uses spectral path.\n", .{});
        l.deck.points = l.attacks.slice();
        try l.cache.fill(src);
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
    const win = SDL_CreateWindow("Relay | A/B play   Q align   K lock  1/2/3 mode   S sync   L slip   Z zoom   arrows mix   left drag scratch   right seek", 80, 80, w.W, w.H, 0) orelse return error.Window;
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
        for (0..3) |m| {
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
            const colors = [_]u32{ 0xffb68afe, 0xff5ebaff, 0xffffcc48 };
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
    for ([_]d.Mode{ .wsola, .spectral, .hybrid }) |mode| {
        std.debug.print("{s} PV bytes {d} ", .{ @tagName(mode), @sizeOf(@import("spectral.zig").PV) });
        var lanes = [_]d.Deck{.{ .source_rate = 48000, .frames = 65536, .playing = true, .synced = true, .key_lock = true, .grid = .{ .bpm = 120 } }} ** 2;
        for (&lanes) |*deck| {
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
            for (&lanes) |*deck| {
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
