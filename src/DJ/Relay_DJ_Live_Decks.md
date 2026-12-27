# Relay DJ • real-time decks inside a modular Zig DAW

**Native streaming, waveform rendering, scratching and beat sync**  
Developer guide and complete prototype • Zig 0.14.1 • 27 December 2026

## 1. Start with a pair of decks

Load two local WAV files, enter a confirmed tempo and beat anchor for each, set the project tempo and press **Q**. Both decks jump to their respective anchors on the next host beat. Hold the left mouse button over one waveform and drag it backwards. The audio reads backwards while the slip position keeps following the project. Release the mouse and the deck rejoins the advancing transport. Turn slip off with **L** to keep the new position instead.

The main result is a reusable native audio node. The included desktop program acts as a small DAW host so you can exercise two nodes now. For an existing DAW, import deck.zig, stream.zig and wave.zig. Let the DAW provide its callback, transport, input and graphics. The optional desktop adapter uses the SDL2 shared library through Zig extern declarations for windowing, input, texture transfer and audio device access. Every source listing is Zig. There is no browser or JavaScript.

**Scope.** This is a callback-driven prototype. It plays standard PCM16 mono/stereo WAV files from bounded read-ahead caches, draws actual signed waveform peaks, responds to controller-like drag events, and implements tempo and fractional beat following with varispeed. The node implements sample-offset commands. The standalone UI mostly polls controls at display rate. The demo has no hardware MIDI backend, embedded DAW editor, master key lock, DVS decoder, track browser or speaker calibration. It does not modify an existing DAW repository.

The earlier Relay DJ Remix Lab analyzed tempo, key and grid locations offline and rendered a complete time-stretched region. This companion addresses the time-sensitive path. It is self-contained. You do not need the earlier file to compile the examples.

| Section | Use it for |
|---|---|
| 2 | Building, running and playing the demonstration |
| 3 | Inserting the node into the DAW graph |
| 4 | Streaming files safely with two threads per deck role |
| 5 | Variable-rate playback, interpolation and discontinuity handling |
| 6 | Scratching, jog calibration, gesture smoothing and slip |
| 7 | Flexible grids, quantized launch and phase following |
| 8 | Waveform math and native rasterization |
| 9 | Performance capture, real-time budgets and missing production work |
| 10 | Test results and a hardware verification plan |
| Appendix | Six complete source files, including tests and generated fixtures |

## 2. Build and play

### 2.1 Extract the source

Use an empty directory. Copy each appendix listing to the filename above it. Alternatively, put this document one directory above the empty directory and run this optional POSIX shell command. It replaces matching files in the current directory. The command only writes out the Zig listings.

    awk '/^### File [a-z]+[.]zig$/ {name=$3} /^~~~zig$/ {copy=1;next} /^~~~$/ {if(copy)close(name);copy=0;next} copy {print > name}' ../Relay_DJ_Live_Decks.md

Install Zig 0.14.1. The three core files, tests and fixture program require only Zig. Use a 64-bit little-endian machine. The implementation uses usize for long-running frame counters and the SDL adapter assumes a little-endian float device format. Other Zig versions can require changes to file APIs and calling conventions.

    zig test tests.zig
    zig run fixture.zig

The fixture command creates testA.wav and testB.wav in the current directory, with exclusive creation to protect existing files. Each file is six seconds of low-level decaying test pulses. A is mono at 44.1 kHz and 120 BPM. B is stereo at 48 kHz and 125 BPM. Move existing test files first if you want to regenerate them. The command has no music dependency.

### 2.2 Run the desktop adapter

Build against SDL **2**, using its development library and linker path. On Linux with the usual development package the command is

    zig build-exe live.zig -O ReleaseSafe -lc -lSDL2
    ./live testA.wav 120 0 testB.wav 125 0 125

For macOS with SDL2 installed as a dylib in a nonstandard directory, add the library search path and ensure the dynamic loader can locate SDL2. For example, when using Homebrew and a matching SDL2 installation,

    zig build-exe live.zig -O ReleaseSafe -lc -L"$(brew --prefix sdl2)/lib" -lSDL2

The desktop adapter was tested on Linux only. Its small hand-declared SDL2 ABI should be checked against the target SDL2 headers before shipping. On Windows the core can be tested separately. A native Windows host can supply its own callback. The provided SDL executable has no Windows packaging, startup or DLL deployment automation.

The argument order is **file A, BPM A, anchor A in seconds, file B, BPM B, anchor B in seconds, project BPM**. Enter time in seconds, not sample indices. The CLI accepts source grids from 20 to 400 BPM and host tempos from 40 to 240. Musical quality is best near unity speed. A narrow pitch range is advisable with this interpolation kernel. Start with monitoring turned down.

Example for two prepared recordings of your own:

    ./live "recording A.wav" 122 0.182 "recording B.wav" 126 0.407 124

The loader reads each track once to calculate its overview before playback. This costs startup time proportional to file length. It keeps only small summaries and a page cache. It does not retain both complete decoded files. In the production DAW, build and persist those summaries in the analysis service while a small initial page range loads.

### 2.3 Controls

| Action | Result |
|---|---|
| Q | Queue a simultaneous restart from the two anchor positions at the next host beat. Both decks start playing. Release scratch first. |
| A or B | Toggle the corresponding deck's play request. Use Q or seek to return from the end of a file. |
| S | Toggle tempo and phase following on both decks. Both start enabled. The project clock keeps running when decks pause. |
| L | Toggle slip on both decks. Starts enabled. Disable for a permanent hand reposition. |
| Left drag on a lane | Grab that lane. Horizontal displacement moves its target. Rightwards reads forward. A drag stays assigned to the original lane until release. |
| Right click | Seek to the source location under the pointer. A paused deck stays paused unless its play request is still set at end of file. |
| Z | Toggle whole-track and moving eight-second views. Shorter sources fill the window in either mode. |
| Left/right arrows | Move the shared crossfader toward A/B. The rate depends on UI polling. Initial position is center. |
| Escape or close | Close the audio device, stop the workers and release file handles. |

A is the upper turquoise lane, B the lower orange lane. The played region is desaturated. White marks the playhead. Gray-blue ticks mark source beats and brighter ones mark every fourth beat. The first anchor is assumed to be beat zero. A green stripe shows sync enabled. Gray means disabled. Red means at least one source frame was unavailable since startup. This cumulative warning remains red after recovery. The demo does not provide a separate slip indicator or fader readout.

### 2.4 Run without physical audio

On Linux, this test uses SDL's dummy backends and a real callback thread. It starts both decks, draws about 111 frames, pauses the device and prints counters.

    SDL_AUDIODRIVER=dummy SDL_VIDEODRIVER=dummy ./live testA.wav 120 0 testB.wav 125 0 125 --smoke

The adapter requests 48,000 stereo float frames per second and 256 frames per callback. It processes incoming buffers in chunks of up to 256 frames. Smoke mode requires at least 48,000 frames before exit. Check the printed miss counters separately. A zero value means that no active sample lookup in this run missed. It gives no information about the physical DAC or operating-system dropouts.

## 3. Make the deck a modular DAW device

### 3.1 Module boundaries

    Asset handle ──► PCM reader ──► per-deck page cache ──► fractional reader
    Grid revision ─────────────────────────────────────────► beat/rate model
    Project clock ──► scheduled commands ──► head and slip ─► fractional reader
    Jog or mouse ──► calibrated displacement ─────────────► head and slip
    Fractional reader ──► stereo output ─┬─► pre-fader cue
                                         ├─► retrospective tap
                                         └─► mixer strip ─► native FX ─► main
    Stored waveform ──► independent UI canvas ◄── published head and diagnostics

The reference desktop mixer directly combines both deck signals. Cue sends, capture and modular FX in the diagram are host connection points. Use one node for each deck. A deck owns its state but never starts its own device callback when embedded. The DAW invokes both render functions at the same project timestamp, then sends the outputs through its normal mixer.

| Port | Type and units | Owner |
|---|---|---|
| Audio out | Interleaved [2]f32 frames, nominally ±1 | Host supplies writable block. Each deck fills its own output. |
| Clock | Absolute project beat, current BPM, project sample rate | Host snapshots it at block start. Split at tempo discontinuities. |
| Grid | BPM and source seconds at beat zero, or ordered beat/seconds markers | Read-only until a revision is retired safely |
| Commands | Offset within block plus tagged operation | Host dispatches a sorted, finite, validated event slice |
| Source | Channel count, frames, sample rate, positioned file handle | One loader and one cache worker per active demo lane |
| Display | Position in source frames, cumulative missing frames | Audio thread publishes atomics, UI reads them |
| Visual output | 1024 × 400 ARGB8888 software buffer for the pair | UI thread uploads it to an SDL2 texture |

### 3.2 The callback contract

1. Validate all device commands outside the hot path. Set a hard event budget per block. Reject NaN, infinity, negative offsets, bad indices and unsorted lists. For this prototype use ordinary finite tempos and practical song-length positions. The engine assumes valid initialized Deck, Grid and Clock objects.
2. Split incoming commands by block. For a block starting at project frame $S$ of length $N$, deliver a command at frame $E$ only when $S\le E<S+N$, using offset $E-S$. Carry an event at $S+N$ into the next block. The renderer expects offsets beginning at zero and strictly below the block length. Ties preserve supplied order. Send seek before play.
3. Use one audio reader per cache. Call Deck.render sequentially for a given instance. The desktop UI uses atomics for requested state. A DAW host should submit prepared offset events for controller actions and automation.
4. Keep the file, cache and marker array alive until the callback has stopped using them. Publish replacement bundles at a block boundary and retire old ones on a control thread after acknowledgement. A bare pointer swap cannot establish lifetime.
5. Keep UI and file I/O off the callback. The core uses fixed working storage, atomic slot claims and no dynamic allocation. The demo's trigonometric functions and branch-heavy per-frame lookups are reference implementations. Benchmark before setting a production polyphony limit.

The renderer has no pending event queue. Passing an out-of-order event can prevent later events from being processed, since the cursor advances only on equality. If a transport seek creates a new epoch, invalidate queued commands from the prior epoch. Device release commands need a separate recovery policy. Send touch=false and bend=0 on controller disconnect. Limit repeated motion events by summing displacements in each timestamp bucket.

### 3.3 Reuse the previous project

The prior guide's Grid.anchor and Grid.bpm can initialize this Grid directly. Its Map uses the same beat and seconds fields. Copy immutable marker values into the new type on the control thread. One important difference is edge behavior. Offline clip capture rejected extrapolation to protect bounds. This live grid continues the first and last known slopes outside the edited range, avoiding sudden transport failure near the edges.

The prior CLI's beats_seconds[0] reports a pulse near the beginning, not necessarily a musical downbeat. Confirm the anchor first. The new demo accepts BPM and anchor as command arguments. It does not parse the earlier JSON automatically. The earlier WSOLA renderer remains an offline worker. Do not allocate a track-sized destination or run its search loop in the callback.

## 4. Streaming math, cache design and failure modes

### 4.1 Work in frames

For a PCM16 file with $C$ channels, source frame $j$ begins at byte $B_{data}+2Cj$. The byte stride is two for mono, four for stereo. A signed integer sample $q$ becomes $q/32768$. A mono source duplicates the sample into both output channels. Source.open walks RIFF chunks, skips odd-byte padding and checks the PCM format, channel count, block alignment and size of the data chunk. It accepts 8–96 kHz. RF64, compressed WAV, WAVE_FORMAT_EXTENSIBLE, MP3, AAC and FLAC require other worker decoders. Use trusted files and stable file contents for this prototype.

The worker reads by absolute byte offset, so scrolling the UI cannot change a shared sequential read pointer. Every slot holds $P=4096$ stereo frames. For source index $j$,

$$p=\lfloor j/P\rfloor,\quad o=j\bmod P,\quad s=p\bmod K,\qquad K=16.$$

Slots carry the full page number as a tag. Page 16 and page 0 share a slot but have distinct tags. A mismatched tag yields a miss. The worker first tries the requested page, then +1, −1, +2, −2 through +8. Near the beginning or end it skips invalid pages. A partial last page is safe because the reader clamps every interpolation index to the true source length.

### 4.2 Memory and scheduling margins

The decoded payload is $16\times4096\times2\times4=524288$ bytes per deck. The waveform adds $8192\times2\times4=65536$ bytes per deck. The shared raster costs $1024\times400\times4=1638400$ bytes. This excludes file structures, thread stacks, textures and operating-system buffers. Longer tracks do not expand those arrays.

At 48 kHz one page lasts 85.33 ms at unity speed. With eight full pages ahead, nominal forward reserve beyond the current page is 682.67 ms at 1× and 170.67 ms at 4×. A 96 kHz file at 4× has only 85.33 ms of that forward reserve. File boundaries, direction changes, random seeks, decoding and worker delays all reduce effective coverage. The worker's one-millisecond sleep is a polling choice, not a deadline guarantee.

For production size the runway from measured storage latency. Given worst expected seek-plus-decode time $T$, safety factor $h$ and maximum speed $v$,

$$K_{ahead}\ge\left\lceil hTF_s |v|/P\right\rceil+1.$$

With 50 ms, $h=2$, 96 kHz and 4× speed, this suggests eleven pages ahead. The current eight can fall short. Prefer separate hot-cue prefetch, especially for arbitrary launches. A long scratch gesture can evict the underlying slip return. A second reserved window for the shadow head would avoid the cold return.

### 4.3 Slot ownership

| Value | Meaning | Who may access PCM |
|---:|---|---|
| 0 | Available, possibly containing a published page | A reader or writer must claim it first |
| 1 | Filling | Only the cache worker |
| 2 | Leased | Only the audio callback until the end of its current render slice |

A strong compare-and-exchange claims an available slot. The worker publishes the written samples and tag using release ordering. A successful reader acquire sees that publication. The reader releases at slice end. The single producer reads its own tag to skip redundant fills. No second producer may change that tag. The sample reader verifies the tag only after ownership. Lease.tried limits contention handling to one attempt per slot per slice. If the slot becomes available midway through a block it will be retried next block.

The first fill runs before the worker and audio device start. During shutdown stop audio, then request worker exit, join and close the file. On a file error the worker marks failure. The demo exits when the UI observes it. An embedded DAW should isolate the deck and preserve every other track.

### 4.4 Missing media during playback

On a miss the transport keeps moving. The last sample decays by $0.96$ each frame. At 48 kHz it falls by 60 dB in approximately $\ln(0.001)/\ln(0.96)=169.2$ frames or 3.53 ms. Recovery begins a new 96-frame ramp. This prevents an indefinite held DC value. It cannot reconstruct omitted audio. Track missing frames separately from backend underruns and cache misses per page.

A foreground play request should eventually have explicit states such as unloaded, priming, ready, active, stalled and failed. In a live set, either defer both sides of a scheduled transition or hold the current mix if a destination has not primed. This demo launches even if a requested distant anchor is cold. A red stripe is the observable warning.

## 5. Audio reader and transitions

### 5.1 Phase accumulator

Let $F_s$ be the file rate, $F_o$ the output rate and $v$ a dimensionless playback speed. Frame position $p$ is a double. Advance once per output frame.

$$p_{n+1}=p_n+v_n F_s/F_o.$$

At 44.1 kHz input and 48 kHz output a 1× source consumes 0.91875 frames per sample. Negative velocity reads backwards using the identical interpolation kernel. Store positions in f64 so a small fractional increment survives at high absolute indices. As a comparison, f32 loses single-frame integer resolution beyond $2^{24}$ frames, just under 350 seconds at 48 kHz.

### 5.2 Four-point interpolation

Write $j=\lfloor p\rfloor$ and $u=p-j$. Let $a,b,c,d$ denote frames at $j-1,j,j+1,j+2$. Evaluate each channel separately at the same $u$.

$$y=b+\tfrac12u\left[(c-a)+u\left(2a-5b+4c-d+u(3(b-c)+d-a)\right)\right].$$

This Catmull–Rom cubic interpolant returns the exact sample $b$ at zero fraction. Clamping the support indices at the ends prevents out-of-bounds reads. Cubic interpolation can overshoot and is not band-limited. The final demo bus clamps its output. The most audible problem at high scratch speeds is aliasing. A production reader should use a rate-dependent low-pass resampler, with normalized source-domain cutoff below $0.5/\max(1,|v|F_s/F_o)$ cycles per source frame. A polyphase windowed-sinc bank or filtered multiresolution PCM can handle demanding speeds. Include its group delay in the host latency report.

### 5.3 Jumps, gain and crossfade

On a seek, touch change or play transition the prototype holds the old output sample $o$ and blends toward the new reader $x_n$ with $w_n=1-n/96$ for the first 96 output frames. The output is $w_no+(1-w_n)x_n$. At 48 kHz that takes 2 ms. This low-cost approximation avoids jumping directly to an unrelated amplitude. A true dual-reader crossfade preserves the old waveform instead of briefly sustaining its last value. Budget the extra page leases for that upgrade.

The master control moves as $m\leftarrow m+0.005(m_{target}-m)$ and uses $g_A=0.65\cos(\pi m/2)$, $g_B=0.65\sin(\pi m/2)$. Equal-power mixing maintains $g_A^2+g_B^2=0.65^2$. Identical unity inputs have a combined maximum of about 0.919 before interpolation overshoot. The clamped stereo result is a basic listening guard. It does not replace true-peak measurement or the DAW's master processor.

## 6. Scratch mechanics and jog wheels

### 6.1 Gesture calibration

In this desktop prototype one pixel represents 1/400 of a second of source displacement. Dragging 100 pixels left moves the target back by 0.25 seconds, or 12,000 source frames at 48 kHz. This is independent of waveform zoom. A right click is instead an absolute seek. Separate those operations so zooming does not change the hand response.

For an absolute wheel reporting an unsigned position $u$ with $R$ counts per revolution, unwrap the shortest signed motion first.

$$\Delta c=((u_n-u_{n-1}+R/2)\bmod R)-R/2.$$

At $R=4096$ the change 4090 to 6 is +12 counts. This assumes less than half a turn between reports. Reject discontinuities after reconnect or timestamp gaps. For an ideal platter at $r$ RPM the calibrated drag is

$$\Delta p = \Delta c\frac{60 F_s}{rR}.$$

At $33\tfrac13$ RPM the travel per revolution is 1.8 seconds. At 48 kHz and 4096 counts it is 21.09375 source frames per count. This assumes a full physical revolution and a genuine position report. Some jog encoders emit relative acceleration or device-specific increments. Profile their units separately. Scale a non-touch jog movement into the bend operation bounded to ±8%, then return bend to zero on release. Hardware decoding is outside this desktop adapter.

### 6.2 Servo and stationary contact

On contact, copy the audible position to the target and shadow. Accumulate calibrated deltas into the target and clamp it to the file. Convert position error to requested playback speed with a six-millisecond chase time. Smooth the speed with a three-millisecond time constant.

$$v^*=\operatorname{clip}((p_{target}-p)/(0.006F_s),-4,4),\qquad \alpha=1-e^{-1/(0.003F_o)},$$

$$v\leftarrow v+\alpha(v^*-v),\qquad p\leftarrow p+vF_s/F_o.$$

Near rest the scratch gain is $\min(1,15|v|)$ and the read is suppressed below a speed magnitude of 0.001. This avoids holding a single nonzero PCM value at the output when the finger stops. The velocity and gain thresholds affect the feel of slow drags. They are tunable design choices. The algorithm can overshoot a target slightly. Record the input deltas and timestamps if you want to replay a scratch exactly.

### 6.3 Two heads, one decision on release

| State | Audible position | Shadow position |
|---|---|---|
| Free playback | Advances by normal source step | Copied on next touch |
| Held during playback | Tracks hand movement | Advances with nominal sync and bend |
| Held while paused | Can scrub audibly | Frozen |
| Release with slip | Returns to the shadow | No separate reader needed after release |
| Release without slip | Keeps the hand position | Discard until next touch |

If the track is advancing at 125 BPM and a scratch lasts 0.48 seconds, the hidden position advances one beat even while the hand moves backwards. Synchronization measures shadow phase during the gesture. Otherwise the sync controller would attempt to correct the intentional backwards displacement. With slip disabled the release may be out of phase. Allow a manual cue jump or a bounded recovery. The desktop S toggle is global to both lanes.

SDL mouse polling is intentionally simple. At roughly 60 Hz a gesture can be coarsely sampled or a very short press missed. The demo converts accumulated displacements at a render boundary. For hardware, timestamp every touch and delta, map to project frames, and use the offset-event path. If an input and audio device clock differ, estimate their offset and drift. Measure physical gesture-to-audio latency by loopback rather than inferring it from the buffer size.

## 7. Beat sync inside the DAW

### 7.1 Define the authority

Give the DAW transport sole authority over project beats. With project BPM $B_h$, block start beat $b_0$ and offset $i$, the host beat is $b_h=b_0+iB_h/(60F_o)$. The desktop adapter derives the block start from accumulated rendered frames. Both decks follow that same clock. The host starts running when the device opens and continues through deck pauses. An integrated DAW can instead freeze or reposition the project and supply the desired beat each block.

For a source at time $t$ with constant tempo $B_s$ and anchor $a$, its beat is $(t-a)B_s/60$. With adjacent markers $(t_i,b_i)$ and $(t_{i+1},b_{i+1})$ use

$$s_i=\frac{b_{i+1}-b_i}{t_{i+1}-t_i},\qquad b_s=b_i+(t-t_i)s_i,\qquad B_s=60s_i.$$

Grid.validate rejects non-finite points, a single dangling marker, decreasing time and slopes outside 20–400 BPM. Validate again when publishing a new revision. Grid.at selects a segment with binary search and uses the adjacent slope outside the marker range. The playback API supports these arrays even though the demonstration command accepts one tempo per track. The waveform uses the same mapping. At an abrupt slope change the speed changes immediately. Crossfade or smooth extreme edits before production use.

### 7.2 Separate rate from phase

Tempo ratio alone holds an existing timing error. Wrap the beat difference into the nearest half-open cycle and apply bounded proportional feedback.

$$e=((b_h-b_s+0.5)\bmod1)-0.5,$$

$$v=\frac{B_h}{B_s}\left(1+\operatorname{clip}(0.12e,-0.03,0.03)\right)(1+\text{bend}).$$

At host phase 0.02 and source phase 0.98, the source trails by 0.04 beats. The additional speed is 0.48%. If the host is 125 and the source is 120, the feed-forward rate is approximately 1.041667 and the corrected rate is approximately 1.046667. When sync is off, the only speed modification is bend. At exactly half a beat the code chooses the negative direction. It cannot infer the intended bar from a fractional phase error.

Within the unclipped region, ignoring tempo changes and bend, $de/dt\approx-0.12 B_h e/60$. At 125 BPM this gives a four-second time constant. A large offset can take many seconds to settle. Use Q for deterministic alignment. The green stripe indicates the control is **enabled**, not proof of convergence. A useful future lock indicator would require absolute error below 0.01 beats for multiple blocks with hysteresis on disengagement.

This is varispeed sync. The pitch offset in semitones is $12\log_2|v|$ at nonzero constant speed. Moving from 120 to 125 BPM raises pitch about 0.707 semitones. To keep pitch, use a bounded streaming time-scale processor at duration factor $1/v$ for forward playback. Crossfade to the reversible reader while a wheel is touched. On handoff, prime both paths at the same logical phase and compensate their different latencies. The earlier whole-track WSOLA routine is not callback-safe.

### 7.3 Quantized launch

The desktop adapter accepts a Q request at a block boundary. With $D=60F_o/B_h$ frames per beat, take the first rounded absolute boundary at or after the request. Recompute each boundary from its beat index rather than adding a rounded period forever. At 48 kHz and 120 BPM a request at frame 24000 can fire immediately. A request at 24001 fires at 48000.

The callback dispatches two events per deck at the same frame offset, first seek, then play. It uses a single pending request, so repeated Q presses can coalesce. Q restarts the anchors and does not force sync on. It does not independently prepare distant pages. For the DAW, predict the boundary using the project tempo map, reserve the two anchor neighborhoods, and commit both launches only after both decks acknowledge readiness. A restarter on a four-beat bar can replace the unit beat period with four beats and incorporate a signed downbeat offset.

If project BPM varies continuously, use the host's authoritative time conversion. For a linear ramp in wall time, $B(t)=B_0+kt$, the integrated beat increment is $(B_0t+kt^2/2)/60$. The current Clock assumes constant BPM over one slice. Divide a ramp into sufficiently short slices or supply per-sample beat values. A transport seek must cancel the pending sample-frame launch before changing epochs.

## 8. Waveforms as a native rendering module

### 8.1 Build once, draw many times

Wave.scan reads up to 4096 frames per file operation and places each frame in one of 8192 uniform time bins. For a file with $F$ frames, frame $j$ contributes to $k=\lfloor8192j/F\rfloor$. Each bin includes zero and stores the lowest and highest value across both channels. A short opposite-polarity transient survives aggregation. The algorithm intentionally sacrifices separate channel detail. Scanning is $O(F)$ in time with fixed summary storage.

For a window starting at $t_0$ seconds with span $T$ and width $W$, a pixel column covers $[t_0+xT/W,t_0+(x+1)T/W)$. Take the floor of the first projected bin and ceiling of the last, then merge the covered extrema. This conservative raster can show one peak on two adjacent columns. The cursor uses $x=\operatorname{clip}((t_{head}-t_0)W/T,0,W-1)$. The same transform, inverted, maps right clicks back to seconds.

The viewport slides to keep the head near center until it reaches an endpoint. The metrical lines compare consecutive integer beats and multiples of four. At overview zoom, several beats can fall inside one pixel. The display cannot reveal all of them. A long track may appear almost completely filled with beat lines. A production renderer should suppress minor ticks below a minimum pixel spacing.

### 8.2 Resolution limits and a next step

For a six-minute track, each of 8192 bins spans 43.95 ms. At eight seconds per 1024 pixels a column spans 7.8125 ms. The summary is about 5.6 times coarser than that zoom level. Enlargement is useful for navigation but cannot show sample-accurate edits. On the same file the project should provide a local high-resolution tile near the playhead. Never claim new detail by stretching an overview.

A practical pyramid starts with 64-frame blocks. At level $m$, a block covers $64\times2^m$ frames. Merge children using minimum of lows and maximum of highs. Choose the largest block no wider than a screen pixel. Retrieve the raw local PCM when fewer than 64 frames fit a pixel. At 48 kHz, an eight-second view on this canvas has 375 frames per pixel, suggesting a 256-frame level. Cache tiles by media identity, decoder revision and scale. Overlay cue and grid revisions separately so moving a cue does not force another file scan.

### 8.3 Graphics handoff

The renderer writes 32-bit ARGB pixels in Zig. A native DAW may upload the canvas to one texture or use its own line primitives over the same bins. The standalone adapter updates the entire 1.56 MiB texture on each draw. At 60 updates per second that is about 93.75 MiB/s before backend overhead. Separate cached static waveforms from moving playheads and selection overlays to reduce bandwidth. Publish the playhead at callback completion and account for output queue latency when matching the cursor to what the performer actually hears. No hardware latency measurement is included here.

## 9. Turn performance into an editable remix

Route each deck to a stereo strip and an independent retrospective tap. For a straight source capture retain asset ID, grid revision, source-frame range and project launch position. A scratch or reverse pass can visit the same source coordinate repeatedly. Two endpoints alone cannot represent it.

For each take keep the following fields.

| Data | Why it matters |
|---|---|
| Transport epoch, absolute output frame, sample rate | Reconstruct the common time base across seeks |
| Asset ID, source rate and immutable grid revision | Resolve which data and beat mapping was used |
| Touch edges, drag deltas, bend and slip decisions | Reproduce the hand path and its release policy |
| Clock segments, sync state and measured seek points | Reproduce phase feedback under the original tempo map |
| Engine revision, constants and ordered offsets | Prevent edits from silently changing the sound of old takes |
| Dry and processed PCM captures | Preserve a reliable print if a later plugin, decoder or algorithm differs |
| Cache miss spans | Flag material that a clean offline re-render might change |

A useful arrangement action is **Keep previous four bars**. With a four-beat bar and current project beat 35.6, the most recent completed bar ends at 32. Capture [16,32). At 120 BPM and 48 kHz this is 384000 stereo frames, or about 2.93 MiB at f32. Under tempo automation, obtain endpoints from the project map. Retain pages under a bounded protocol and hand them to a worker. Create a single undoable transaction for source references, gestures and the print. Audition the print muted by default while the live signal remains active. Capture and persistent edit commands are integration designs, outside the runnable demo.

### Deadline budget

| Block at 48 kHz | Entire graph deadline |
|---:|---:|
| 64 frames | 1.333 ms |
| 128 frames | 2.667 ms |
| 256 frames | 5.333 ms |
| 512 frames | 10.667 ms |

The deadline includes every node, host scheduling and device work. Measure worst observed and high-percentile callback time under load. A small mean does not guarantee the absence of glitches. Count source misses separately. Test UI work, page churn and other plugins concurrently. Profile the per-frame grid search, cosine/sine pair and scalar cubic reader before optimizing. A block-local segment cursor, precomputed gain table and vectorized stereo processing are reasonable candidates.

### Failure handling for a production version

- When a file disappears, keep the other deck and host transport alive. Post an error to the UI and mute the failed path safely.
- When a device disconnects, release scratch and clear every held gesture. Fade outputs before restarting a backend.
- When a bank or clip changes, clear relative deltas from the prior owner. A gesture ID plus an explicit release is preferable to several unrelated atomics.
- When an anchor is cold, queue the transfer early or defer the joint launch. Never block the callback waiting for the disk.
- When latency changes, version the projected output positions used for the visual marker and capture. A screen cursor sampled at callback time generally leads physical playback.
- Before using the SDL adapter as a distributable application, verify the audio format and struct layouts against the actual platform SDK. Add proper device selection and user-facing errors.

## 10. Verification and release criteria

### Automated checks included

| Test | Assertion |
|---|---|
| Wrapped phase and variable grid | Crossing beat zero takes the short direction. A 120→100 BPM marker change maps 1.6 seconds to beat 3. |
| Scheduled seek | Offset 17 changes position mid-block. Interpolation crosses a page edge with opposite-polarity stereo. |
| Scratch and slip | Negative motion reads backwards, slip restores the expected frame, slip-off keeps the displaced head. |
| Forced starvation | A writer-owned page cannot stall the reader. Transport moves, misses count, recovery ramps. |
| Rate conversion and feedback | 44.1→48 kHz with 100→120 BPM follow advances by the expected amount. Small phase error shrinks. |
| Quantized restart and EOF | Exact boundary is included. One frame late advances to the next beat. Playback fades to silence at EOF. |
| Raster output | Final waveform bin, cursor pixels, zoom and warning color are checked in memory. |
| Cache identity | A page with the same slot index but different tag is rejected. Writer claim fails while leased. |
| Block invariance | A 256-frame render agrees with four 64-frame slices for the same scheduled bend, within tolerance. |

The development run on Linux x86-64 with Zig 0.14.1 passed all nine tests. A headless run of the two provided generated WAV files produced 388 callbacks and 99,328 output frames with zero missed source frames on either lane. Callback counts vary with scheduling. The test uses dummy audio and video drivers. The environment had no physical sound device. No analog listening, physical wheel test, screen inspection on a live desktop, long-duration soak or end-to-end latency measurement is implied.

### Hardware acceptance pass

1. Route each deck individually to an audio loopback and capture a launch. Measure the output time against the requested timestamp after subtracting known device latency. Compare Q with direct A/B playback.
2. Loop test material from authorized local files at 44.1, 48 and 96 kHz. Seek near the start and end repeatedly. Compare cold versus warm pages. Inject decoder stalls deliberately in a test build and watch the miss counter.
3. Test oppositely phased inputs, slow finger stops, abrupt reversals and hand release at beat boundaries. Listen for interpolation noise, discontinuities and repeated samples.
4. Sweep the master within a moderate range, then test intentionally wrong grids. Measure whether correction converges without objectionable pitch modulation. Compare slip and non-slip release.
5. Test two simultaneous streams while recording, exporting waveforms, dragging the window and changing device buffer size. Log callback duration, queue depth, actual output underruns and cache misses.
6. Connect a hardware wheel through the DAW adapter. Verify the exact encoder format, short touches, reconnects, shifted banks and return to neutral. Confirm that the UI and MIDI layer produce the same ordered command stream.

### Reference notes

The SDL adapter uses the public SDL2 interfaces for [audio format and callback layout](https://wiki.libsdl.org/SDL2/SDL_AudioSpec), [opening the audio device](https://wiki.libsdl.org/SDL2/SDL_OpenAudioDevice), [mouse state](https://wiki.libsdl.org/SDL2/SDL_GetMouseState), [event polling](https://wiki.libsdl.org/SDL2/SDL_PollEvent) and [texture updates](https://wiki.libsdl.org/SDL2/SDL_UpdateTexture). The DSP constants and the memory budget are choices for this prototype. The previous Relay DJ Remix Lab supplies the offline workflow this document extends.

## Appendix • Complete source

The three core modules are independent of SDL. Only live.zig links SDL2. Tests and the fixture generator can run without the desktop adapter. All code belongs in one directory.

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
pub const Op = union(enum) { play: bool, sync_on: bool, seek: f64, touch: bool, drag: f64, bend: f64, slip: bool };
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
        d.origin = d.last;
        d.fade = 96;
    }
    pub fn apply(d: *Deck, op: Op) void {
        switch (op) {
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
            var v = stream.zero;
            if (active and d.pos >= 0 and d.pos < f(d.frames)) {
                if (sample(&l, d.pos, d.frames)) |x| {
                    if (d.starving) {
                        d.transition();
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
    const win = SDL_CreateWindow("Relay | A/B play   Q align   S sync   L slip   Z zoom   arrows mix   left drag scratch   right seek", 80, 80, w.W, w.H, 0) orelse return error.Window;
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
        if (SDL_UpdateTexture(texture, null, &canvas.pixels, w.W * 4) != 0 or SDL_RenderCopy(renderer, texture, null, null) != 0) return error.Blit;
        SDL_RenderPresent(renderer);
        if (smoke and count >= 110) break;
        SDL_Delay(16);
    }
    SDL_PauseAudioDevice(dev, 1);
    std.debug.print("callbacks {d} frames {d} missed {d}/{d}\n", .{ h.blocks.load(.acquire), h.frame, one.deck.misses, two.deck.misses });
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
