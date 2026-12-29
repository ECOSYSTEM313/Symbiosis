# Relay DAW | Audio graph compiler, memory architecture and execution scheduler

**Engineering guide and executable reference · Native Zig 0.14.1 · Desktop CPU**

Build one reliable block renderer first. Use its output as the reference for every faster schedule. The central design decision is that **the compiler must prove when a buffer can be overwritten under the schedule that will actually run**. A legal optimization for a serial mixer can corrupt samples as soon as another core starts rendering.

The guide follows a two-input session from saved identities through latency compensation and scratch allocation into three execution modes. The final appendix contains one self-contained Zig file with tests. It needs only Zig and its standard library. The session uses mono signals to make every sample and allocation auditable. The production sections extend that design to stereo decks, live instruments, sidechains, automation and large plugin graphs.

## Reading map

| Part | Engineering question |
|---|---|
| 1–2 | What deadline must we meet and what data survives an edit? |
| 3–5 | How do dependencies, delay and feedback become executable work? |
| 6–8 | When is memory reusable and what does parallel execution cost? |
| 9–11 | How should workers communicate, plans change and future audio be prepared? |
| 12–14 | How do we run, verify and extend the reference? |
| Appendix | Complete Zig source and seven tests |

## 1. Define the contract before choosing a scheduler

Let $F_s$ denote device frames per second, $B$ the actual number of frames requested, $Q$ the prepared maximum and $P$ the total number of participating execution lanes including the calling thread. A stereo frame contains two samples. Device time advances by $B$ frames even when there are hundreds of tracks.

$$
T_B = B/F_s,\quad U = T_{\mathrm{render}}/T_B,\quad
S = T_B-J-T_{\mathrm{io}}-T_{\mathrm{render}}.
$$

Here $J$ is the late-start allowance, $T_{\mathrm{io}}$ is time reserved inside the period for boundary work excluded from the render measurement, and $S$ is remaining slack. Count each component once. When the backend exposes a reliable deadline, measure slack against that timestamp directly. Skip utilization ratios for zero-frame calls.

| Frames | 48 kHz period | 96 kHz period | Illustrative render budget at 48 kHz with 25% reserved |
|---:|---:|---:|---:|
| 32 | 666.67 µs | 333.33 µs | 500 µs |
| 64 | 1,333.33 µs | 666.67 µs | 1,000 µs |
| 128 | 2,666.67 µs | 1,333.33 µs | 2,000 µs |
| 256 | 5,333.33 µs | 2,666.67 µs | 4,000 µs |

At 64 frames and 48 kHz there are 750 callbacks per second. An hour contains 2.7 million callbacks. Even a 99.99th percentile below the deadline leaves roughly 270 observations in the uncharacterized tail. Track actual overruns, longest consecutive run, maximum lateness and driver underruns separately. A fast render can still start too late.

**Distinguish three quantities throughout the engine.** Signal latency counts how many frames a processor delays audio. CPU work counts how long its calculation occupies a processor. Scheduling delay counts time lost waiting for resources. A cheap 2,048-frame delay line has high signal latency. An expensive zero-lookahead waveshaper may have zero signal latency. The compiler keeps separate recurrences for these quantities.

### Callback ownership

The backend loans input and output slices for the duration of a call. The engine promises to fill every requested output frame and release all references to borrowed memory before returning. The serial prototype accepts matching lengths from zero through 128. A shape failure clears the supplied output and returns false without advancing history. The host must decide whether to reset or resynchronize before resuming. A production backend should negotiate the maximum or subdivide oversized calls with correctly rebased events and transport.

The callback may read a prepared plan, mutate exclusively owned DSP state, consume a bounded number of events and publish compact counters. Allocate, decode, scan plugins, open files, destroy state and format diagnostics on other threads. Pre-touch scratch pages and exercise cold processing paths before starting the stream. These steps reduce avoidable variability. They cannot guarantee a deadline on a general-purpose operating system.

## 2. High-level model and lowered data

### 2.1 The document is a versioned graph

Keep a track as the musician's editing unit. Lower it to multiple processors whenever routing demands it. A pre-fader send taps the signal before the fader. A post-fader send observes volume automation and possibly mute according to the chosen semantics. Modeling both as references to one undifferentiated track output loses information.

| Record | Identity and fields | Invariant |
|---|---|---|
| Session revision | project ID, revision, sample-rate policy, tempo-map revision | Compiler reads a consistent snapshot |
| Channel strip | track ID, ordered device IDs, input, taps, output | Order defines connections between successive devices |
| Device instance | stable instance ID, type, state schema, parameters, port descriptors | Two equal presets still have distinct mutable state |
| Port | instance, port ID, direction, domain, channel layout, rate | Layout includes channel meaning and order |
| Route | route ID, source tap, destination port, matrix, gain, timing group | Multiple sends between the same endpoints may be intentional |
| Sink | destination, monitor policy, capture policy | Recording, cue and external sends can remain live with master muted |
| Automation | parameter ID, time domain, sorted segments, revision | Event order is stable for equal timestamps |
| Runtime binding | instance ID, generation, configuration fingerprint, state slot | Reject stale references after slot recycling |

The executable subset uses `Project`, `Node` and a tagged `Kind`. Its two incoming references retain operand order. IDs survive array reordering. The compiler resolves IDs to indexes before playback. A session loader must validate lengths, IDs, numbers and limits before trusting data. Serialize fields explicitly with a schema version and byte order. Raw Zig structs may include padding, pointers and target-dependent sizes.

### 2.2 Three lifetimes

1. **Document snapshot.** Owns names, routing intentions, plugin blobs and edit history. Its revision can become obsolete while a worker is compiling.
2. **Immutable plan.** Owns execution order, operand indexes, slot assignments, delay lengths and job ranges. Once published, no code writes these arrays.
3. **Mutable runtime.** Owns filter histories, delay cursors, voice envelopes, active notes, stream cursors and scratch. A state has one writer at a time. Two simultaneously rendered plans need separate state unless shared work is explicitly executed once.

A knob movement can be a timestamped event. Adding a cable changes topology. A plugin changing its lookahead invalidates downstream alignment. A sample-rate change can invalidate nearly everything. Distinguishing those edits prevents expensive rebuilds during ordinary performance.

### 2.3 Production layout

Use dense compiler-local indexes for the hot path. A useful production lowering has the following arrays.

| Array | Suggested fields | Access pattern |
|---|---|---|
| Operations | opcode, state index, first input, input count, output index | Sequential per job |
| Input bindings | source slot, channel span, matrix index, delay-state index | Contiguous per operation |
| Schedule | job offsets, operation indexes, phase boundaries | Sequential per lane |
| Successors | offsets of length $V+1$, destination indexes of length $E$ | Completion traversal |
| Processor states | type-specific pools with generation table | Indexed by operation |
| Audio storage | aligned planar samples | Linear inner loops |
| Debug mapping | operation to stable device ID and source route | Cold inspection only |

For a compressed successor table, successors of $v$ occupy $[\mathrm{offset}[v],\mathrm{offset}[v+1])$. Count edges, prefix-sum counts, then scatter destinations using a separate write cursor. Construction costs $O(V+E)$ after ID resolution. Retain duplicate audio operands even if a scheduler deduplicates dependency notifications. A sum of a signal with itself must still double its amplitude.

The reference uses machine-sized indexes and fixed arrays for readability. For a production compact plan use checked narrowing to `u32` after validation. Keep compiler-only fields such as last-use and cost out of a final hot instruction when they are no longer consumed.

## 3. Compile a real routing example

Two decks feed the master. Deck A passes through a gain of 0.5. Deck B goes through a processor modeled as a pure three-frame latency. An unused gain branches off A. The sink appears first in the input document deliberately.

| ID | Operation | Source IDs | Cost units | Live |
|---:|---|---|---:|---|
| 50 | Master sum | 30, 40 | 5 | Yes |
| 10 | A input | — | 2 | Yes |
| 20 | B input | — | 3 | Yes |
| 30 | A gain | 10 | 4 | Yes |
| 40 | B processor | 20 | 7 | Yes |
| 60 | Unused gain | 10 | 1 | No |

Costs are synthetic weights for arithmetic, never performance measurements. The sink cost includes its alignment work in this model.

```mermaid
flowchart LR
    A["10 · Deck A"] --> G["30 · Gain 0.5"]
    B["20 · Deck B"] --> D["40 · Latency 3"]
    G --> P["Pad A by 3"]
    P --> M["50 · Master"]
    D --> M
```

The compiler folds the pad into the sum's input binding. There are five scheduled operations. The diagram shows the pad separately to make its purpose clear.

### 3.1 Normalize and validate

Resolve every ID, reject duplicates, validate arity and channel range, reject nonfinite gains, then compute the backward closure from the sink. The implementation checks malformed references even in disconnected nodes. Cycle checks apply to the live closure. On error leave the last valid plan active. A full editor should return the offending route IDs and highlight a concrete path.

Maintain a set of roots in a production graph. Start from main output, headphone cue, armed recorders, external sends, MIDI outputs and explicitly observable analysis. Walk input dependencies in reverse. A zero gain does not prove that a processor is disposable. It can have automation, tails, MIDI output or a required state transition.

### 3.2 Build ordered levels

For a directed edge $u\to v$, the current block of $v$ needs the current block of $u$. Assign

$$
\ell(v)=
\begin{cases}
0 & \mathrm{pred}(v)=\varnothing\\
1+\max_{u\in\mathrm{pred}(v)}\ell(u) & \text{otherwise}.
\end{cases}
$$

In each scan admit only nodes whose predecessors were complete **before** that scan. Mark the entire newly selected frontier complete together. If live nodes remain and a scan adds none, report a cycle. This gives stable document order inside each level. A production implementation can use Kahn's algorithm with separate current and next frontiers. Never put a newly released child in the current frontier.

| Stage | Operations | Required completed stage | Output slots |
|---:|---|---:|---|
| 0 | 10, 20 | — | 0, 1 |
| 1 | 30, 40 | 0 | 2, 3 |
| 2 | 50 | 1 | 0 |

The reference uses linear resolution, repeated closure scans, frontier scans and first-fit slot scans. With at most two operands each, worst-case compilation is $O(V^2)$ and bounded by 32 nodes. Large sessions should use indexed resolution, reverse DFS or BFS and adjacency-based traversal. Slot allocation with a heap of expiration times costs $O(V\log V)$ for one interchangeable buffer class. Compilation complexity and callback complexity have distinct budgets.

### 3.3 Safe algebraic changes

For a route matrix $M$, gain $g$ and column vector of samples $x$, $y=gMx$. Two static matrices can be combined as $M_2M_1$ when the intermediate tap is unobserved. Two gains may be replaced with their product under a specified rounding tolerance. Never move a gain across a compressor merely because both have one input. Generally $f(gx)\ne gf(x)$.

An equal-power crossfade uses $g_A=\cos(\pi t/2)$ and $g_B=\sin(\pi t/2)$ for $0\le t\le1$. With equal RMS and correlation $\rho$, normalized power becomes $1+2\rho g_Ag_B$. At the center, identical signals rise by about 3.01 dB. For a transition between highly correlated old and new renders, a linear crossfade can be preferable after aligning latency. Always budget headroom.

## 4. Signal alignment and delay memory

For intrinsic latency $d_v$ and compensated arrival $A_v$ in frames, define

$$
I_v=\max_{u\in\mathrm{pred}(v)} A_u,\qquad
p_{u,v}=I_v-A_u,\qquad A_v=I_v+d_v.
$$

Use zero as the empty maximum. Apply this to inputs that should share a timing reference. Intentional musical delay remains part of the effect. Compensating an echo as if it were technical latency changes the arrangement. For an oversampled path convert latency to the common base rate, including conversion filters. A fractional remainder needs an explicit approximation or fractional-delay policy. The prototype accepts integer base-rate delays only.

| Node | Incoming maximum | Intrinsic frames | Input padding | Arrival |
|---|---:|---:|---|---:|
| 10, 20 | 0 | 0 | — | 0 |
| 30 | 0 | 0 | 0 | 0 |
| 40 | 0 | 3 | 0 | 3 |
| 50 | 3 | 0 | A gets 3, B gets 0 | 3 |

For zero-initialized history the independent oracle is

$$
y[n]=\begin{cases}0&n<3\\0.5a[n-3]+b[n-3]&n\ge3.\end{cases}
$$

An impulse of amplitude one on each input must produce exactly 1.5 at frame three. With two-frame callbacks expect $[0,0]$ then $[0,1.5]$. Restarting the ring at every callback would lose the impulse.

For a delay of $d>0$, read the old value at cursor $q$, write the current input there, then advance $q=(q+1)\bmod d$. Bypass the ring for zero delay. A three-frame pad on one branch and three frames of processing delay on the other need six stored mono samples in a tightly sized implementation. Signal latency at the sink is still three frames. In the reference, `pad[0]` on a latency operation implements the actual processor delay. Never add it a second time when hosting a plugin that already delays its own samples.

A sidechain detector can deliberately listen ahead of the main signal. Group alignment by semantic intent. For a required offset $r_i$ relative to a reference, choose $T=\max_i(A_i-r_i)$ and $p_i=T+r_i-A_i$. Then $p_i\ge0$ and each arrival is $T+r_i$. A larger positive offset means later arrival. Use signed checked arithmetic. Evaluate live-monitor latency before accepting the result.

## 5. Feedback and state dependencies

The prototype rejects every live cycle, including a cycle involving its latency node. A processor that delays audio internally still has one block-level call consuming current input. Breaking that dependency requires a different execution contract.

For $y[n]=x[n]+g\,y[n-d]$ with $d\ge1$, history makes a causal implementation possible. With finite real constant $g$, the isolated linear loop is BIBO stable for $|g|<1$. For $0<|g|<1$, the time for the echo envelope to decay by 60 dB is approximately

$$
T_{60}=\frac{d}{F_s}\frac{\ln(10^{-3})}{\ln|g|}.
$$

At $d=2400$, $F_s=48000$ and $g=0.5$, this gives about 0.498 seconds, with echoes only at 50 ms intervals. Nonlinear or time-varying loops need their own stability analysis.

**Production lowering.** Compute strongly connected components. For an explicit delay, split history read from history commit. If the chunk has $q\le d$ frames, every requested historical sample precedes the chunk. Render the now-acyclic body and commit its outputs afterward. With multiple cut edges choose $q$ no larger than their minimum delay and verify the remaining graph is acyclic. Keep the smaller chunk local to that component. A one-sample delay can force sample processing there. Do not silently substitute a full device block. Reject algebraic loops unless a specialized processor owns a bounded solver and a documented failure behavior.


## 6. Memory architecture and the reuse proof

For each logical value $v$ define birth $b_v=\ell(v)$ and last reader $e_v=\max(\{\ell(v)\}\cup\{\ell(w):v\to w\})$. Extend an exported value through its final copy. In this single-sink graph the only exported value is born in the final level. With multiple sinks add explicit export jobs or pin the buffers through the final stage.

$$
K=\max_j\sum_v \mathbf 1[b_v\le j\le e_v].
$$

For equal-size buffers without in-place operations, $K$ is a lower bound because all intervals containing a level coexist. Processing births in sorted order and reusing any expired slot attains that bound. Whenever a new slot must be added every existing slot is occupied at that birth. This proof depends on the level barrier.

| Value | Birth | Last read | Assigned slot |
|---|---:|---:|---:|
| A | 0 | 1 | 0 |
| B | 0 | 1 | 1 |
| Gain A | 1 | 2 | 2 |
| Delayed B | 1 | 2 | 3 |
| Master | 2 | 2 | 0 |

The counts are 2, 4 and 3. The allocator sets `free_at = last + 1`. An equality check against `last` would let a writer clobber a current reader. The reference keeps four logical slots in use while reserving capacity for 32. To realize a physical saving, allocate the committed slab from the compiled slot count during preparation.

### Why changing the scheduler can break a correct allocator

Imagine two unrelated chains. A slow job in level one still reads slot zero. A fast chain releases a level-two job that writes slot zero. An asynchronous ready queue may start the writer before the reader finishes, even though the topological order used by the allocator was valid. This can produce intermittent noise without an out-of-bounds access.

For an asynchronous schedule require every old reader to happen before the next writer. Prove it through existing reachability, insert explicit reader-to-writer dependencies, or assign different storage. Recompute the critical path after adding dependencies. For an in-place gain, prove exclusive last consumption, compatible shape, processor alias support and no outstanding observer. Never pass overlapping buffers to a kernel that assumes disjoint memory.

### Size the slab

Let $C$ be channels per slot, $s$ bytes per sample, $a$ alignment in bytes and $Q$ maximum frames. The planar channel stride is $R=a\lceil Qs/a\rceil$. Bytes for a slot pool are $KCR$. Plane $(k,c)$ starts at offset $(kC+c)R$. Check multiplication and rounding for overflow before allocating. Align the base as well as the stride.

For $K=4,C=2,Q=128,s=4,a=64$, the pool uses 4,096 bytes. A 97-frame call still uses the prepared stride and processes only 97 samples. Vector tails must avoid stale padding. For pools with different channel layouts or rates, sum each class's requirement. Add persistent history, worker scratch, event queues, pinned media and overlapping generations separately.

| Measured on x86-64 with the supplied code | Bytes | Interpretation |
|---|---:|---|
| Op | 96 | Includes analysis fields and machine-size indexes |
| Plan | 3,632 | Fixed arrays for 32 operations |
| Ring | 1,032 | 256 floats plus cursor |
| Runtime | 82,432 | 16,384 audio bytes and 64 rings |

The largest waste in this example is reserving two full rings for every node. A production compiler should prefix-sum actual delay lengths and allocate a flat history slab with independent cursor records. Allocate history per channel and per independently advanced edge. Keep persistent memory separate from reusable block storage. The example initializes runtime in tests on the stack. A backend should prepare it in stable storage outside the callback.

### Bandwidth and locality

For a kernel reading two mono arrays and writing one, logical traffic is $12B$ bytes per block in f32. One addition per frame gives about 0.083 arithmetic operations per byte. For $m$ such channels the logical rate is $12mF_s$ bytes/s. Cache residency, write allocation, delay reads and temporary copies change physical traffic. Compare measured throughput with $\min(P_{\rm peak},I\,BW)$ using arithmetic intensity $I$ and bandwidth measured at the appropriate memory level. Treat this as a ceiling.

Keep worker-written counters on separate cache lines where measurements justify it. Pack read-only routing metadata together. Group related voices for vector execution, but keep a delay cursor close to the operation that updates it. Cache-line padding every read-only field can increase misses.

## 7. Scheduling mathematics

Let $c_v$ be estimated processing time on a reference core. Define total work $W$, earliest finish $F$ and span $L$.

$$
W=\sum_v c_v,\quad F_v=c_v+\max_{u\to v}F_u,\quad L=\max_v F_v.
$$

With equivalent cores, nonnegative work and no communication overhead,

$$
T_P\ge\max(W/P,L),\qquad \mathrm{speedup}\le\min(P,W/L).
$$

The example has $W=21$, $F_{30}=6$, $F_{40}=10$, $F_{50}=15$. Even infinitely many cores give at most $21/15=1.4$ times speedup under this model. Two lanes take $3+7+5=15$ units before overhead. If each of the two parallel stages adds three units of coordination, serial execution ties the parallel version.

For an assignment $J_{jk}$ of jobs at level $j$ to lane $k$ and dispatch cost $h_j$,

$$
T_{\rm levels}\approx\sum_j\left(h_j+\max_k\sum_{v\in J_{jk}}c_{vk}\right).
$$

Estimate $c_{vk}$ by processor class, quality, active voices, block size and core type. Record whole-block timings too. Summing individual 99th percentiles does not yield the graph's 99th percentile. Shared caches, bursty plugins and correlated voice starts matter.

### Static assignment versus dynamic release

The prototype uses alternating indexes. Costs [9, 2, 8, 1] give loads 17 and 3. Sorting by decreasing cost and assigning to the least-loaded lane yields loads 10 and 10. Compile lane lists off-thread. Preserve operand order at reductions even if independent producers finish in different orders.

For dynamic release, compute reverse priority $r_v=c_v+\max_{v\to w}r_w$. Start ready jobs with high remaining cost first. Maintain a pending count for each job, decrement exactly once per recorded predecessor edge and enqueue only on transition from one to zero. Completion publication must make all input writes visible to the consumer. A multi-producer ready queue requires its own correct synchronization. Allocate all queue capacity ahead of time. Revisit the slot proof in section 6 before enabling this path.

A graph with chains costing [9,1] and [1,9] pays 18 units under barriers. Independent chains on two lanes can finish in 10. The eight-unit opportunity is a reason to consider asynchronous scheduling only after measuring how often this shape occurs.

## 8. Three executors in the appendix

| Entry point | Behavior | Use |
|---|---|---|
| `Block.render` | One thread walks the prepared plan | Reference callback candidate |
| `Block.offlineTwo` | Starts and joins a helper per wide level | Independent offline scheduling check |
| `Duo.process` | Reuses a persistent helper with atomics | Concurrency experiment |

All three read the same plan. The inputs are borrowed, immutable and disjoint from runtime scratch. Output must be writable and separate from scratch. Never run two blocks concurrently on one runtime. A successful level computes every destination exactly once. Per-node ring ownership avoids cross-lane writes. A failed offline thread creation may occur after partial processing. Discard or restore that runtime before retrying.

### Persistent worker protocol

The coordinator writes a block descriptor and level, then release-stores a new sequence. The helper acquire-loads that sequence before reading the descriptor. It writes its assigned destinations, then release-stores completion. The coordinator observes completion with acquire ordering before reusing the descriptor or starting the next stage. There is at most one outstanding dispatch. The sequence wraps with unsigned arithmetic. No dispatch can lap an unacknowledged one. Shutdown occurs between calls and joins the helper before storage expires.

**The helper spins indefinitely if its partner stops running.** It also consumes CPU while idle. Keep this experiment out of live playback. A timeout followed by a serial rerun on the same buffers would race with a late worker and could advance a delay twice. Start with serial live rendering. Move predictable tracks into an ahead-of-time pool first. For live parallel jobs use owned input copies and isolated output/state generations if a deadline escape is required. A late generation must remain quarantined until all writers acknowledge completion. On exhaustion use a prepared degraded path and resynchronize state. A fallback cannot recover an arbitrary plugin's lost internal history automatically.

## 9. Plan publication and reclamation

Use one compiler publisher, one audio coordinator and a fixed collection of prepared bundles. Each bundle owns plan storage, bindings and any fresh runtime. A simple implementation uses two bounded single-producer/single-consumer queues, one for prepared indexes and one for retired indexes.

1. The compiler builds revision $r$ in a free bundle, validates capacities and prepares new state. Discard obsolete builds off-thread.
2. Publish the ready index with release ordering. If full, retain or coalesce unpublished edits off-thread.
3. At a quiescent block boundary check that retirement capacity exists. Acquire at most one eligible replacement. Keep the active plan if retirement would overflow.
4. Preserve compatible state through stable bindings. The compiler may inspect descriptors while audio owns mutable samples. It must never copy a live ring concurrently.
5. After the last reader finishes, release-publish the retired index. The reclaimer acquires it before cleanup. With background readers use explicit acknowledgements from every participating domain.

For a ring with $M$ cells and a reserved empty cell, usable capacity is $M-1$. The producer checks the consumer cursor with acquire before recycling, writes the cell then publishes the write cursor with release. The consumer reads the write cursor with acquire, copies the cell then publishes its read cursor with release. Keep cursor writers unique. An atomic pointer exchange alone says nothing about when a previous reader has finished.

The prototype indexes history by document position. Reordering nodes invalidates this mapping. Use a fresh runtime for each prototype plan. Production migration keys should include device identity, port, rate, layout, delay length and state schema. Crossfading both graphs temporarily increases render work and memory. If both plans share a stateful synth, render that synth once into a pinned common input or use separately owned states.

## 10. Events, transport and anticipative rendering

For block start $s$ and length $B$ consume events with $s\le t<s+B$. The frame offset is $t-s$. An event exactly at the upper endpoint belongs to the next call. Sort equal timestamps by an explicit sequence key. At a loop boundary split the timeline lookup while retaining monotonic device time. Key queued automation by stable parameter identity and generation, then resolve it to plan-local indexes.

For a linear ramp between $(s_0,v_0)$ and $(s_1,v_1)$ use $v(t)=v_0+(t-s_0)(v_1-v_0)/(s_1-s_0)$ for $s_1>s_0$. Treat equal endpoints as a step. Recompute from absolute position after seeking. Apply events before rendering their target sample. Split only affected processors where dependencies permit. Bound events per block and reserve note-off recovery capacity.

A prerecorded deck with stable tempo can render ahead. A live cue scrub, microphone or live sidechain makes its downstream dependents live. Propagate live status forward. Keep an independent dry branch eligible when only the wet branch depends on live input. A prepared block key should include source revision, timeline epoch, sample range, warp and tempo revisions, processor configuration and relevant state checkpoint.

For a modeled preparation disturbance of $J$ seconds, an initial queue depth is $H=\lceil JF_s/B\rceil$ blocks. At 48 kHz and 64 frames, 10 ms requires eight blocks. Four stereo decks at eight blocks use $4\cdot8\cdot64\cdot2\cdot4=16{,}384$ PCM bytes before metadata and processing history. Sustained preparation must outrun consumption. A queue cannot compensate indefinitely for insufficient throughput. On seek, increment the epoch, reject obsolete results and prime state with valid preroll. Keep the callback independent of disk completion.

## 11. Diagnostics and release criteria

Capture fixed-size records with frame index, revision, elapsed ticks, stage, peak queue occupancy, missing media, active voices and error flags. Sample detailed node costs on selected blocks to limit measurement interference. Convert ticks and format text away from audio. Count dropped telemetry records. Test both instrumented and minimally instrumented builds.

| Stress case | Required evidence |
|---|---|
| Wide mixer and long serial chain | Compare measured times with work, span and stage estimates |
| One source feeding 32 sends | Input remains unchanged until the last consumer finishes |
| Random graph edits during recording | No state reuse before retirement and no stale handle accepted |
| Repeated seeks and reversed DJ deck | Obsolete prepared pages never reach output |
| Changing plugin latency | Impulses align after the documented transition |
| Worker delayed by OS | No use of abandoned callback buffers |
| Sample-rate and buffer changes | New capacities validated before activation |
| NaN-producing plugin | Contain invalid output and report the responsible instance |
| Thermal soak and busy UI | Report actual underruns, tail times and worst slack |

## 12. Run the embedded reference

Save this Markdown file in the current directory. The command extracts the single Zig fence. The Python package used to obtain the compiler in the test environment is optional. The implementation itself uses native Zig only.

```sh
awk '/^```zig$/{copy=1;next} /^```$/{copy=0} copy' Relay_DAW_Graph_Memory_Scheduler.md > relay.zig
zig version
zig fmt --check relay.zig
zig test relay.zig
zig test relay.zig -O ReleaseSafe
```

Use Zig 0.14.1 for reproducibility. Both modes passed all seven tests on the x86-64 Linux test host. The tests cover graph ordering and costs, delay continuity, serial versus threaded output against an independent oracle, invalid graphs, fan-out with maximum delay, oversized output handling and 1,000 persistent-helper blocks. These are correctness checks. No audio device, plugin, deadline distribution or ARM target was measured.

## 13. Next implementation steps

First add a debug renderer that assigns every logical value its own slot. Generate random DAGs and compare the compact plan against that renderer under randomized independent job order. Poison expired buffers in test builds. Add negative tests for all validation errors and for cumulative compensation exceeding the per-edge limit. Exercise identical operands, a sink that is itself an input and a graph exactly at capacity.

Then add stereo channel matrices, multi-root exports and exact-sized slabs. Introduce stable state bindings and retirement tests before allowing playback edits. Move deterministic playback branches ahead of the device clock. Adopt a more complex live scheduler only if recorded traces show meaningful slack improvement at the desired buffer size.

## 14. Technical references

- [Zig 0.14.1 language reference](https://ziglang.org/documentation/0.14.1/) covers language semantics, testing, memory layout and atomic operations.
- [PortAudio callback guidance](https://portaudio.com/docs/v19-doxydocs/writing_a_callback.html) explains the real-time restrictions that motivate the separation of preparation and rendering.
- [PortAudio ring buffer documentation](https://portaudio.com/docs/v19-doxydocs-dev/pa__ringbuffer_8h.html) documents a single-reader, single-writer design with preallocated storage.

## Appendix · Complete relay.zig

```zig
const std = @import("std");
const T = std.testing;
const N = 32;
const B = 128;
const D = 256;
const Id = u64;
const Kind = union(enum) { input: u8, gain: f32, sum, latency: u16 };
const Node = struct {
    id: Id,
    kind: Kind,
    a: ?Id = null,
    b: ?Id = null,
    cost: u32 = 1,
};
const Project = struct { nodes: []const Node, sink: Id };
const Op = struct {
    kind: Kind,
    src: [2]usize = .{ 0, 0 },
    pad: [2]usize = .{ 0, 0 },
    inputs: usize = 0,
    level: usize = 0,
    last: usize = 0,
    slot: usize = 0,
    arrival: usize = 0,
    finish: u64 = 0,
    cost: u32,
};
const Plan = struct {
    ops: [N]Op = undefined,
    order: [N]usize = undefined,
    begin: [N + 1]usize = undefined,
    levels: usize = 0,
    count: usize = 0,
    slots: usize = 0,
    sink: usize,
    work: u64 = 0,
};
fn resolve(nodes: []const Node, id: Id) !usize {
    for (nodes, 0..) |n, i| if (n.id == id) return i;
    return error.Missing;
}
fn compile(project: Project) !Plan {
    const nodes = project.nodes;
    if (nodes.len > N) return error.Capacity;
    var p = Plan{ .sink = try resolve(nodes, project.sink) };
    for (nodes, 0..) |n, i| {
        if (try resolve(nodes, n.id) != i) return error.Duplicate;
        const o = &p.ops[i];
        o.* = .{ .kind = n.kind, .cost = n.cost };
        o.inputs = switch (n.kind) {
            .input => |ch| if (ch < 2) @as(usize, 0) else return error.Channel,
            .sum => 2,
            .gain => |g| if (std.math.isFinite(g)) @as(usize, 1) else return error.Gain,
            .latency => |d| if (d <= D) @as(usize, 1) else return error.Delay,
        };
        for ([2]?Id{ n.a, n.b }, 0..) |id, j| {
            if ((id != null) != (j < o.inputs)) return error.Arity;
            if (id) |v| o.src[j] = try resolve(nodes, v);
        }
    }
    // Backward closure. Only the audible subgraph must be acyclic.
    var live = [_]bool{false} ** N;
    live[p.sink] = true;
    for (0..nodes.len) |_| {
        for (p.ops[0..nodes.len], 0..) |o, i| {
            if (live[i]) for (o.src[0..o.inputs]) |s| {
                live[s] = true;
            };
        }
    }
    for (live) |v| {
        p.count += @intFromBool(v);
    }
    var done = [_]bool{false} ** N;
    var end: usize = 0;
    p.begin[0] = 0;
    while (end < p.count) {
        const start = end;
        scan: for (p.ops[0..nodes.len], 0..) |*o, i| {
            if (!live[i] or done[i]) continue;
            for (o.src[0..o.inputs]) |s| if (!done[s]) continue :scan;
            o.level = p.levels;
            o.last = p.levels;
            for (o.src[0..o.inputs]) |s| {
                const pred = &p.ops[s];
                pred.last = p.levels;
                o.arrival = @max(o.arrival, pred.arrival);
                o.finish = @max(o.finish, pred.finish);
            }
            for (o.src[0..o.inputs], 0..) |s, j| {
                o.pad[j] = o.arrival - p.ops[s].arrival;
                if (o.pad[j] > D) return error.Delay;
            }
            if (o.kind == .latency) {
                o.pad[0] = o.kind.latency;
                o.arrival += o.pad[0];
            }
            o.finish += o.cost;
            p.work += o.cost;
            p.order[end] = i;
            end += 1;
        }
        if (end == start) return error.Cycle;
        for (p.order[start..end]) |i| {
            done[i] = true;
        }
        p.levels += 1;
        p.begin[p.levels] = end;
    }
    // Inclusive level lifetimes. No in-place writes.
    var free_at = [_]usize{0} ** N;
    for (p.order[0..end]) |i| {
        const o = &p.ops[i];
        var k: usize = 0;
        while (k < p.slots and free_at[k] > o.level) k += 1;
        if (k == p.slots) p.slots += 1;
        o.slot = k;
        free_at[k] = o.last + 1;
    }
    return p;
}
const Ring = struct {
    data: [D]f32 = [_]f32{0} ** D,
    pos: usize = 0,
    fn push(r: *Ring, x: f32, d: usize) f32 {
        if (d == 0) return x;
        const y = r.data[r.pos];
        r.data[r.pos] = x;
        r.pos += 1;
        if (r.pos == d) r.pos = 0;
        return y;
    }
};
const Runtime = struct {
    audio: [N][B]f32 align(64) = undefined,
    history: [N][2]Ring = [_][2]Ring{.{ .{}, .{} }} ** N,
};
const Block = struct {
    p: *const Plan,
    rt: *Runtime,
    in: [2][]const f32,
    out: []f32,
    fn valid(b: Block) bool {
        const n = b.out.len;
        return n <= B and b.in[0].len == n and b.in[1].len == n;
    }
    fn run(b: Block, i: usize) void {
        const o = &b.p.ops[i];
        const dst = b.rt.audio[o.slot][0..b.out.len];
        switch (o.kind) {
            .input => |ch| @memcpy(dst, b.in[ch]),
            .gain => |g| {
                const src = &b.rt.audio[b.p.ops[o.src[0]].slot];
                for (dst, 0..) |*y, k| y.* = src[k] * g;
            },
            .latency, .sum => {
                const x = &b.rt.audio[b.p.ops[o.src[0]].slot];
                const h = &b.rt.history[i];
                for (dst, 0..) |*y, k| {
                    y.* = h[0].push(x[k], o.pad[0]);
                    if (o.inputs == 2) {
                        const z = &b.rt.audio[b.p.ops[o.src[1]].slot];
                        y.* += h[1].push(z[k], o.pad[1]);
                    }
                }
            },
        }
    }
    fn lane(b: Block, l: usize, id: usize, stride: usize) void {
        var k = b.p.begin[l] + id;
        while (k < b.p.begin[l + 1]) : (k += stride) b.run(b.p.order[k]);
    }
    fn copyOut(b: Block) void {
        @memcpy(b.out, b.rt.audio[b.p.ops[b.p.sink].slot][0..b.out.len]);
    }
    fn render(b: Block) bool {
        if (!b.valid()) {
            @memset(b.out, 0);
            return false;
        }
        for (0..b.p.levels) |l| b.lane(l, 0, 1);
        b.copyOut();
        return true;
    }
    // Offline correctness harness only. Never spawn or join in the callback.
    fn offlineTwo(b: Block) !void {
        if (!b.valid()) return error.Shape;
        for (0..b.p.levels) |l| {
            if (b.p.begin[l + 1] - b.p.begin[l] < 2) {
                b.lane(l, 0, 1);
            } else {
                const t = try std.Thread.spawn(.{}, lane, .{ b, l, @as(usize, 1), @as(usize, 2) });
                b.lane(l, 0, 2);
                t.join();
            }
        }
        b.copyOut();
    }
};
const demo = [_]Node{
    .{ .id = 50, .kind = .sum, .a = 30, .b = 40, .cost = 5 },
    .{ .id = 10, .kind = .{ .input = 0 }, .cost = 2 },
    .{ .id = 20, .kind = .{ .input = 1 }, .cost = 3 },
    .{ .id = 30, .kind = .{ .gain = 0.5 }, .a = 10, .cost = 4 },
    .{ .id = 40, .kind = .{ .latency = 3 }, .a = 20, .cost = 7 },
    .{ .id = 60, .kind = .{ .gain = 9 }, .a = 10 },
};
test "unordered input, pruning, work, span, slots and padding" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    try T.expect(p.count == 5 and p.levels == 3 and p.slots == 4);
    try T.expect(p.work == 21 and p.ops[0].finish == 15);
    try T.expect(p.ops[0].arrival == 3 and p.ops[0].pad[0] == 3);
}
test "impulse across callbacks" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = Runtime{};
    var out: [2]f32 = undefined;
    const a = [_]f32{ 1, 0 };
    const z = [_]f32{ 0, 0 };
    var b = Block{ .p = &p, .rt = &r, .in = .{ &a, &a }, .out = &out };
    try T.expect(b.render());
    try T.expectEqualSlices(f32, &z, &out);
    b.in = .{ &z, &z };
    try T.expect(b.render());
    try T.expectEqualSlices(f32, &.{ 0, 1.5 }, &out);
}
test "parallel and serial agree with independent sample equation" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = Runtime{};
    var s = Runtime{};
    var a: [256]f32 = undefined;
    var z: [256]f32 = undefined;
    for (&a, &z, 0..) |*x, *y, k| {
        x.* = @floatFromInt(k % 13);
        y.* = @floatFromInt(k % 7);
    }
    var out: [256]f32 = undefined;
    var ref: [256]f32 = undefined;
    var k: usize = 0;
    for ([_]usize{ 0, 1, 2, 61, 128, 64 }) |n| {
        var b = Block{ .p = &p, .rt = &r, .in = .{ a[k..][0..n], z[k..][0..n] }, .out = out[k..][0..n] };
        try T.expect(b.render());
        b.rt = &s;
        b.out = ref[k..][0..n];
        try b.offlineTwo();
        k += n;
    }
    try T.expectEqualSlices(f32, &ref, &out);
    for (out, 0..) |v, i| try T.expectEqual(if (i < 3) @as(f32, 0) else a[i - 3] * 0.5 + z[i - 3], v);
}
test "feedback and malformed input" {
    var ns = demo;
    ns[3].a = 50;
    try T.expectError(error.Cycle, compile(.{ .nodes = &ns, .sink = 50 }));
    ns[3].a = 999;
    try T.expectError(error.Missing, compile(.{ .nodes = &ns, .sink = 50 }));
    ns[3].a = null;
    try T.expectError(error.Arity, compile(.{ .nodes = &ns, .sink = 50 }));
    ns = demo;
    ns[5].id = 10;
    try T.expectError(error.Duplicate, compile(.{ .nodes = &ns, .sink = 50 }));
}
test "diamond fanout and maximum ring" {
    var ns = demo;
    ns[4].a = 10;
    ns[4].kind = .{ .latency = D };
    const p = try compile(.{ .nodes = &ns, .sink = 50 });
    var r = Runtime{};
    const a = [_]f32{1} ** B;
    var out: [B]f32 = undefined;
    const b = Block{ .p = &p, .rt = &r, .in = .{ &a, &a }, .out = &out };
    for (0..3) |j| {
        try T.expect(b.render());
        for (out) |x| try T.expect(x == if (j == 2) @as(f32, 1.5) else @as(f32, 0));
    }
}
test "reject oversized callback without touching history" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = Runtime{};
    const a = [_]f32{1} ** (B + 1);
    var out: [B + 1]f32 = undefined;
    const b = Block{ .p = &p, .rt = &r, .in = .{ &a, &a }, .out = &out };
    try T.expect(!b.render());
    for (out) |x| try T.expect(x == 0);
    try T.expect(r.history[0][0].pos == 0);
    std.debug.print("\nOp {} Plan {} Runtime {} Ring {} bytes\n", .{ @sizeOf(Op), @sizeOf(Plan), @sizeOf(Runtime), @sizeOf(Ring) });
}

// Single coordinator and one persistent helper. Benchmark harness only.
const Duo = struct {
    const Atomic = std.atomic.Value(u64);
    sent: Atomic align(128) = Atomic.init(0),
    finished: Atomic align(128) = Atomic.init(0),
    block: Block align(128) = undefined,
    level: usize = 0,
    stopping: bool = false,
    fn helper(self: *Duo) void {
        var seen: u64 = 0;
        while (true) {
            const seq = self.sent.load(.acquire);
            if (seq == seen) {
                std.atomic.spinLoopHint();
                continue;
            }
            if (self.stopping) return;
            self.block.lane(self.level, 1, 2);
            seen = seq;
            self.finished.store(seq, .release);
        }
    }
    fn process(self: *Duo, b: Block) !void {
        if (!b.valid()) return error.Shape;
        for (0..b.p.levels) |l| {
            if (b.p.begin[l + 1] - b.p.begin[l] < 2) {
                b.lane(l, 0, 1);
                continue;
            }
            self.block = b;
            self.level = l;
            const seq = self.sent.load(.monotonic) +% 1;
            self.sent.store(seq, .release);
            b.lane(l, 0, 2);
            while (self.finished.load(.acquire) != seq) std.atomic.spinLoopHint();
        }
        b.copyOut();
    }
    fn stop(self: *Duo, t: std.Thread) void {
        self.stopping = true;
        self.sent.store(self.sent.load(.monotonic) +% 1, .release);
        t.join();
    }
};
test "persistent helper and serial agree over 1000 blocks" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = Runtime{};
    var s = Runtime{};
    var team = Duo{};
    const thread = try std.Thread.spawn(.{}, Duo.helper, .{&team});
    defer team.stop(thread);
    var a: [B]f32 = undefined;
    var x: [B]f32 = undefined;
    var y: [B]f32 = undefined;
    for (0..1000) |i| {
        const n = 1 + i % B;
        @memset(&a, @floatFromInt(i));
        var b = Block{ .p = &p, .rt = &r, .in = .{ a[0..n], a[0..n] }, .out = x[0..n] };
        try T.expect(b.render());
        b.rt = &s;
        b.out = y[0..n];
        try team.process(b);
        try T.expectEqualSlices(f32, x[0..n], y[0..n]);
    }
}
```
