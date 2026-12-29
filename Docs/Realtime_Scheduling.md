# Symbiosis on multiple cores, from a live rack to a dedicated instrument

**Engineering guide and executable experiment · Zig 0.17.1 · 28 December 2026**

A guitarist can move a pedal halfway through a buffer. A DJ can reverse a deck after the engine has already prepared the next block. A musician can unplug a controller while an effect is releasing its tail. The device still needs exactly the requested frames on time. This guide works through which parts of that job can move to another core, how to recover when a result arrives late, and which parts of Symbiosis can run on smaller hardware.

**Decision.** Keep the existing rack as the reference renderer. Use independent, private snapshots for parallel work. The audio owner can always complete the current block without a worker. Start with predictable playback, followed by live returns with small copyable state. A global barrier would make the slowest thread part of every buffer's deadline.

| Delivered in this tree | Current boundary |
| --- | --- |
| [Mac callback changes](../src/app/audio.zig) | Production stereo output and float validation. Multichannel routing, output protection and CV remain in place. |
| [Executable listing](#executable-zig-prototype) | Two persistent helpers, one-block prediction, serial fallback, real Three Rivers filters, tests and benchmarks. Runs outside the shipping callback. |
| [Pedal](../src/pedal/root.zig) | Fixed-memory Rust Dragon effect with a C boundary. The board supplies startup and I/O. |
| [Linux player](../src/player.zig) and [image staging](../hardware/linux/stage.zig) | One project at boot, optional performance screen, external controls, MIDI, capture and recording. The full editor still depends on Mac APIs. |

### Reproduce from the repository root

```sh
zig version
zig build test-realtime test-pedal test-appliance
zig build test-realtime test-pedal test-appliance -Doptimize=ReleaseSafe
zig build bench-realtime -Doptimize=ReleaseSafe
zig build test -Doptimize=ReleaseSafe
```

[build.zig](../build.zig) extracts the single Zig listing below into the build cache and supplies the existing [tone module](../src/fx/tone.zig). Editing the listing changes the code that runs. The tests use no audio hardware. The benchmark needs a threaded host and writes one JSON object per case. Run benchmarks after the builds and tests finish. Avoid running them alongside a show.

This extends the [graph, memory and scheduling guide](Relay_DAW_Graph_Memory_Scheduler.md), [prior measurements](Optimization.md#graph-and-playback-benchmarks), [hardware survey](HARDWARE.md) and [platform report](PLATFORMS.md). The earlier experiment is still available through `zig build test-graph` and `zig build bench-scheduler -Doptimize=ReleaseSafe`. Its per-level waits are a useful control.

## 1. What fits from Behringer KICK

I reviewed [deastrobooking/Behringer_KICK at 94674c5](https://github.com/deastrobooking/Behringer_KICK/tree/94674c5fc93e19e7a1dec0f9a3ea16b51c376617). This is a source inspection. I did not build KICK or run its hardware. The useful transfer is its separation of responsibilities. Symbiosis already has a native Zig graph and audio object model. Adding another audio graph, JUCE and a second clock would create two sets of routing, project state and latency rules to keep synchronized. No KICK source or assets are included.

| Review finding | Effect on Symbiosis | Decision |
| --- | --- | --- |
| [KICK applications and tests](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/Kick/README.md) separate the application, GUI, hardware control, audio model and engine. [KickMain](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/Kick/apps/kick_main/kick_main.cpp) is a useful place to study process supervision. | A rebooting panel should not terminate a playing song. | Keep project edits and panel traffic in a control layer. Supervise a headless player as a first step. The desktop can continue in process. |
| [Serial protocol](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/ComProtocol/README.md) separates packet framing from the physical connection. | A footswitch, a MIDI pad and a front panel can express the same control gesture. | Translate input to timestamped control IDs at the edge. Validate and bound packets before enqueueing. Keep serial reads and parsing away from DSP. |
| [Device adapter](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/juce_modules/AudIO_juce/DeviceBlocks.h#L6-L30) copies the previously computed output before processing the newly accumulated block. [DawEngine](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/AudIO/Daw/DawEngine.cpp#L19-L24) uses a 480-frame default. | One staged block costs `480 / 48000 = 10 ms` even at an exact block boundary. [The bridge](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/src/juce_adapter.cpp#L40-L55) and its adapter also clear the output in succession on the normal path. | Retain Symbiosis's partial-block processing. Test 1, 17, 63, 64 and 65 frames. Pay pipeline latency only for a processor that explicitly needs it, and report that latency. |
| [PatchQueue](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/AudIO/Core/PatchQueue.h#L81-L106) ignores the boolean result of [SPSC push](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/AudIO/Core/SPSCQueue.h#L10-L18). The ring reserves a position to distinguish empty from full. | The 64-position ring accepts 63 pending entries. Saturation can silently drop a graph edit in this path. | Publish complete compiled plans. A full speculative slot means run the work locally. Count misses. Never treat a skipped MIDI note-off as a disposable prediction. |
| [Design processing](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/AudIO/Core/DesignImpl.cpp#L28-L64) checks clear, removal and sorting before DSP. The [sort has a dirty guard](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/AudIO/Core/DesignImpl.cpp#L326-L350). [Removal](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/AudIO/AudIO/Core/DesignImpl.cpp#L393-L464) can erase owned objects. | During an edit, callback cost can include topology work and destruction. The displayed DSP loop processes its ordered objects serially. | Keep compilation, memory sizing and reclamation on the editor side. Adding processes alone does not shorten the graph's critical path. |
| [KICK Linux configuration](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/Linux/buildroot/configs/KTKick_defconfig#L1-L35) selects AArch64, systemd, an i.MX8M Mini board overlay and specific kernel inputs. The [Linux notes](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/Linux/README.md) describe development access settings. | Those settings and board files are hardware specific. | Keep a small application overlay separate from the base image. Supply each board's own boot chain, firmware, device tree and access policy. |

KICK's [application licensing notes](https://github.com/deastrobooking/Behringer_KICK/blob/94674c5fc93e19e7a1dec0f9a3ea16b51c376617/Kick/README.md) distinguish the repository license and third-party components. Keep a manifest of the exact dependencies, corresponding source, firmware, notices and licensed content distributed in a device. The examples here use the existing Symbiosis modules.

## 2. Deadline, latency and work

### Start at the converter clock

Let $f_s$ be frames per second, $N_i$ the actual frame count requested in callback $i$, $r_i$ the intended wake time, $s_i$ the observed entry time, $e_i$ the exit time and $d_i$ the time by which the device needs this buffer. In the ideal periodic model,

$$
B_i=\frac{N_i}{f_s},\qquad r_{i+1}=r_i+B_i,\qquad d_i=r_i+B_i.
$$

Write $J_i=s_i-r_i$ and $C_i=e_i-s_i$. Subtracting $e_i=s_i+C_i$ from $d_i$ gives

$$
S_i=d_i-e_i=B_i-J_i-C_i,\qquad L_i=\max(0,-S_i).
$$

A driver with a different deadline contract supplies its own $d_i$. A measurement starting inside the callback sees $C_i$ and misses wakeup delay. Symbiosis counts $C_i>B_i$ and hardware overload notifications separately. A positive local margin can coexist with an underrun. Use the device's monotonic timebase for comparisons. A transport position that can seek or loop is unsuitable as a timing clock.

| Rate and request | Period | Callbacks/second | Budget after an illustrative 25% reserve |
| --- | ---: | ---: | ---: |
| 44.1 kHz, 128 | 2.9025 ms | 344.53 | 2.1769 ms |
| 48 kHz, 64 | 1.3333 ms | 750 | 1.0000 ms |
| 48 kHz, 256 | 5.3333 ms | 187.5 | 4.0000 ms |
| 48 kHz, 512 | 10.6667 ms | 93.75 | 8.0000 ms |
| 96 kHz, 32 | 0.3333 ms | 3,000 | 0.2500 ms |

The reserve above illustrates a calculation. Measure wake jitter, converter behavior, I/O work and the tail of the DSP distribution on each board before setting a product target. Do not sum per-node p99 measurements and label the result a callback p99. Events can coincide.

For a device request of $N$ frames the rack executes $q=\lceil N/64\rceil$ nonempty spans. Span $j$ has $n_j=\min(64,N-64j)$ frames for $0\le j<q$. A 65-frame request costs a 64-frame span and a one-frame tail. A zero-frame request produces no span. An AU or CLAP parameter flush can still be meaningful without advancing audio. [Host handling](../src/plug/core.zig) retains that distinction.

### Audio latency is a separate quantity

A first-order round-trip estimate at one common rate is

$$
T_{\rm round}\simeq
\frac{Q_{\rm in}+Q_{\rm out}+D_{\rm adapters}+D_{\rm graph}}{f_s}
+T_{\rm ADC}+T_{\rm DAC}.
$$

Use actual queued frames rather than assuming a period equals a full device buffer. Avoid counting conversion delays already included in a driver estimate. Test physical latency using a loopback impulse. Additional prepared playback pages do not require delaying a live note when the live path can always run on time.

For an acyclic feed-forward graph, node $v$ with algorithmic latency $\ell_v$ has input alignment point $A_v$ and output latency $D_v$,

$$
A_v=\max_{u\to v}D_u,\qquad
P_{u,v}=A_v-D_u,\qquad D_v=A_v+\ell_v.
$$

The maximum over an empty predecessor set is zero. A dry route meeting a 15-frame oversampled effect needs 15 frames of padding. The pedal uses the same aligned dry tap. A feedback component is a unit for this calculation. Adding internal compensation could change its sound. The existing [compiler and delay transfer](../src/rack/patch.zig) already distinguish held edges, loop edges, recorder returns and next-block note feeds.

### How much parallelism is available

Collapse strongly connected feedback components. Add dependencies for automation, sidechains, shared state, routing, tap capture and any processor that must execute in sequence. Let $c_v$ be a cost in comparable time units on a specified core. For the resulting DAG,

$$
W=\sum_v c_v,\quad F_v=c_v+\max_{u\to v}F_u,\quad
T_\infty=\max_{\rm sinks}F_v,\quad T_P\ge\max(W/P,T_\infty).
$$

Every processor contributes at most $T_P$ time to the work and every edge on a dependent path imposes ordering. Those are the two lower bounds. Ideal speedup is at most $\min(P,W/T_\infty)$. The bound omits dispatch, contention and wake jitter. With serial fraction $s$, the Amdahl limit is $1/(s+(1-s)/P)$. Four cores and a 40% serial fraction cap speedup at about 1.82 even with free dispatch. For heterogeneous cores estimate $c_{v,p}$ per worker class. Do not budget four efficiency cores as four copies of the fastest core.

The experiment splits nine equalizer stages into chains of four, two and three, then mixes in a fixed order. With unit stage cost and negligible mix cost, $W=9$, $T_\infty=4$. Three equal cores can achieve at most $9/4=2.25$ within this idealized block. Rendering one branch early changes where that work falls in time. It still consumes three stages of throughput per output block.

A level scheduler with $K$ barriers spends roughly

$$
T_{\rm levels}=\sum_{k=1}^{K}\left(\max_p\sum_{v\in L_{k,p}}c_{v,p}+b_k\right).
$$

A worker arriving late adds to the maximum. The earlier [graph lab](../tools/graph_lab.zig) measured that cost on small graphs. In this experiment the coordinator does useful work and probes each result exactly once. No abandoned task can retain a device pointer.


## 3. A scheduler without a callback barrier

### High-level data model

| Owner | Data and permitted actions | Lifetime |
| --- | --- | --- |
| Project editor | Modules, cables, track and clip identity, automation edits, audio files, UI, undo | Mutable between publications |
| Compiler | Topological schedule, feedback groups, delay layout, activation serial, dependencies, eligible branches | Immutable topology after publication |
| Coordinator | Transport, current graph, committed filter histories, event order, buffer cursor, final mix | One audio owner |
| Live helper | Input snapshot, initial filter snapshot, parameter values, private output | One posted job through publication |
| Ahead helper | Predicted source samples with gain applied, initial playback state, private output | One predicted block in this prototype |
| Driver | Hardware buffers, device clock, error/restart notifications | Borrowed for the duration of the callback |
| Non-audio control layer | Device lifecycle, storage, MIDI enumeration, panel translation, reports, thermal policy | May block outside DSP |

The current [rack plan](../src/rack/patch.zig) has a shared `inputs` workspace. `Plan.run` leads automation after tracks, reads the master's VCA values, renders feedback one sample at a time, hands pads to their rack, then finishes modules, captures taps and sends delayed MIDI. [Engine.play](../src/rack/engine.zig) also consumes live events, transport, click, monitor input and history. Running its group loop on several threads would race on scratch state and could duplicate externally visible actions.

### Partitioning the production rack

1. Build a complete dependency graph from active audio, CV, MIDI, automation, sidechain, send and return routes. Add implicit relationships such as drum pads owned by a rack and control values read from another device.
2. Collapse each strongly connected component. Preserve the existing sample order inside it. Record external effects such as recording, outbound MIDI, CV output and UI publication on the owning component.
3. Mark unpredictable sources. Propagate this mask downstream in topological order. A compressor fed by a recorded stem and a live kick sidechain has a live dependency. Its recorded input may still be prepared independently.
4. Mark every non-copyable or side-effecting component. A worker job ends before such a component. A safe job has isolated input, isolated mutable state, a fixed cost ceiling per block, and one deterministic commit.
5. Compute earliest finish and remaining critical path. For a deadline $D$, a sink's latest finish is $D$ and an internal node's is the minimum latest start of its successors. Subtract each cost to get its latest start. Prioritize ready work with the least slack, then the longest remaining path. Retain a stable ordinal for ties and for all mix reductions.
6. Group cheap compatible processors into coarse jobs. Give each job dedicated scratch and a declared read/write set. Submit at most the number of jobs for which memory and fallback time have been reserved.

| Branch in Symbiosis | Allowed first implementation | Why |
| --- | --- | --- |
| Monitored input through two independent EQ returns | Render the longer return directly, offer the shorter one to the live helper | Both see a known input block. The filters have bounded value state. |
| Immutable recorded audio through a copyable insert chain | Prepare the next block after committing the current one | Source position, events and state can be known in advance. |
| A frozen track before a live fader | Prepare the frozen source and apply the fader during the live mix | The performer retains immediate control. |
| [DJ decks](../src/DJ/deck.zig) | Decode or prepare immutable source material. Keep scratch, transport and key-lock transitions under their existing owner. | Reverse, cue, loop edits and sync changes can invalidate a page at any time. |
| External CV, MIDI, a pad hit, punch-in or a recorder tap | Audio owner only | Events and side effects must happen once at the actual frame. |
| Shared feedback or a plug-in with opaque state | Original serial path | Replaying a call can advance the device twice. A saved preset is insufficient as a per-block checkpoint. |

The generic compiler pass above is a design for integrating larger graphs. The executable below hard-codes the three safe chains. It does not classify arbitrary plug-ins or tapes automatically.

### One callback, three paths

```text
time ──────────────────────────────────────────────────────────────────→

owner    snapshot B │ run A │ accept B or run B │ accept C or run C │ post C' │ sum
live B     input + private EQ ───────→ ready
tape C   from previous callback ─────→ ready                           next C' ───→
output   no worker receives the address of this buffer
```

A is the four-stage direct return. B is a two-stage return from the same live input. C is a three-stage playback return. C' starts with the history that actually produced C. In-place I/O works because the owner writes the output after all reads of that block's input. Zero-length requests never consume a ticket.

For branch $j$ with state $x_j$, input $u_j$ and fixed parameters $\theta_j$,

$$
(y_j,x'_j)=F_j(x_j,u_j,\theta_j),\qquad
y=\tfrac14((y_A+y_B)+y_C).
$$

Only the owner assigns the committed $x'_j$. If it accepts a completed result, the key, input and initial state select the same $F_j$ as the serial path. Otherwise the unmodified $x_j$ remains available to compute it locally. By induction from identical initial state, each committed state and output equals the serial result. This relies on deterministic DSP, identical floating-point settings, no input mutation, and the indicated addition order. A mutable global noise source, callback into a host, or differing denormal mode breaks the proof.

### Cost of a miss

Let $M$ be mandatory work including A and the mix, $H$ the cost of dispatch, copying and probing, $C_j$ the local cost for branch $j$, $A_j$ the acceptance cost and $I_j$ a hit indicator. A useful first approximation is

$$
C=M+H+\sum_{j\in\{B,C\}}\left(I_j A_j+(1-I_j)C_j\right).
$$

With hit probability $p_j$, the expected savings over serial are $\sum_j p_j(C_j-A_j)-H$. This needs no assumption that hits are independent. For a single helper the break-even hit probability is $H/(C_j-A_j)$ when $C_j>A_j$. If $H$ is larger than the possible savings, fuse more work or run serially. Avoid admitting a job on the strength of this mean alone.

Reserve the fallback path first. If $G$ is measured protection for jitter, late entry and system interference, a conservative planning condition is

$$
M_{\rm hi}+H_{\rm hi}+\sum_j\max(A_{j,\rm hi},C_{j,\rm hi})+G < B.
$$

The high estimates must account for interference from late helpers that are still executing. No finite desktop benchmark proves a worst-case bound. When the condition is not met, lower work or increase the buffer. A fallback cannot manufacture time. The prototype selects the policy explicitly for measurement. Production admission, hysteresis and backoff remain separate work.

## 4. Anticipative rendering and exact invalidation

### From a transport position to a page

For forward or reverse unit-speed traversal, take length $L$, starting index $a$ and direction $\sigma\in\{-1,+1\}$, the address at sample $j$ is

$$
r(j)=(a+\sigma j)\bmod L,\qquad a_{\rm next}=r(N).
$$

The code adds $L$ before subtracting for reverse playback. Its source length is 2,048 and $N\le64$, so there is no unsigned underflow. At event offset $k$, gain switches from $g_0$ to $g_1$ **on** frame $k$. Samples before the event use $g_0$. The next span starts at $g_1$ with no predicted event. An actual extra event causes an exact-key miss.

For a variable-speed deck, generalize with a source clock $f_{\rm src}$ and signed rate ratio $v[j]$,

$$
p(j)=p(0)+\frac{f_{\rm src}}{f_s}\sum_{m=0}^{j-1} v[m].
$$

Retain fractional phase and interpolation history, plus loop boundaries and any stretch or grain state. Use the existing deck's source mapping on both paths. A worker must preserve the exact phase accumulator and event segmentation. Approximating the ratio once per page changes the result on a bend.

For a song at tempo $b(t)$ beats/minute and $P$ ticks per beat, the map advances by

$$
\Delta q=\frac{P}{60}\int_0^{N/f_s} b(t)\,dt.
$$

A time-linear ramp $b(t)=b_0+kt$ yields $P(b_0T+kT^2/2)/60$ for $T=N/f_s$. A ramp parameterized in beats is different. Split at tempo, loop, launch and automation boundaries and use Symbiosis's transport mapping. The listing uses a frame clock to isolate the scheduling question.

### Choosing the lead

Suppose $Q$ is time in a worker queue, $R$ render time, $P_b$ publish time and $G$ a guard. A full-block lead of $H$ periods gives a nominal window $HB$. If the job is posted $t_p$ into a period and first probed $t_c$ into the future period, its window is $HB+t_c-t_p$. Thus choose

$$
H\ge\max\left(1,\left\lceil\frac{Q+R+P_b+G+t_p-t_c}{B}\right\rceil\right).
$$

Use the sum of actual periods for variable-size callbacks. For $N=64$ at 48 kHz, a 2.1 ms combined requirement at equal offsets requires two periods, about 2.67 ms. A larger horizon absorbs a burst. It cannot repair insufficient throughput. With $m$ comparable workers and branch costs $R_j$ per period, require $\sum_j E[R_j]/(mB)<1$, with real headroom. A stateful chain also needs each predecessor checkpoint, even when there are idle workers.

**Important measurement detail.** The benchmark calls the coordinator as fast as it can. A prediction here has only the end of the current call and the start of the next call to finish. There is no simulated 1.33 ms sleep. This tests correctness and contention under load. A real audio driver also introduces sleep, wake latency, preemption and cache changes.

### Low-level state and ownership

| Type in the listing | Fields and invariants |
| --- | --- |
| `Take` | Immutable stereo PCM and a version token. Change the token whenever the source changes. The audio owner reads the take only during the call. |
| `Span` | Epoch, source index, direction, sample rate, frame count, gain, optional event and predictability flag. All are compared as values. |
| `Key` | Monotonic audio ticket, take token and full span. Position can repeat during a loop. Ticket space saturates into serial mode. |
| `Kernel` | Four in-place Three Rivers filter states. A branch uses two, three or four. No pointer into a rack module survives a call. |
| `Slot` | One atomic phase, a stop request, fixed lane, key, state copy and up to 64 stereo pairs. The worker transforms its own samples in place. |
| `Engine` | The three committed histories, preceding key, serial and audio-owned statistics. Only one coordinator mutates these. |
| `Helpers` | Two separately aligned slots and up to two joinable threads. Their addresses stay stable until join. |

The coordinator owns an idle slot or a published response. It fills the private payload and release-stores `posted`. The worker acquires that phase, runs one job, and release-stores `ready`. The owner acquire-loads `ready` before reading or overwriting the payload. It can discard an obsolete response and immediately post another. Only the permanently assigned worker can process that slot. There is no work stealing and no competing producer.

```text
free ── publish ──→ posted ── worker finishes ──→ ready
                       │                          │
                       │ owner misses             ├── consume ──→ free
                       └── keep worker ownership  └── retire and publish ──→ posted
```

On a miss, the owner never changes `posted` to `free`. The worker may still be inside the filter. A stalled job occupies one slot, so further offers return busy. It cannot pin a retired rack plan or write to a recycled hardware address. Stop and join happen outside the callback, before freeing the slots. The test that withholds service for eight callbacks exercises this transition deterministically.

| Change | Prototype action | Full engine extension |
| --- | --- | --- |
| New take, seek or reversal | Reject an old key and restart the recorded history. | Add the deck's transition, chase and crossfade policy. |
| New epoch or sample rate | Reject and clear all three histories. | Raise epoch on plan replacement and other discontinuities. Migrate only compatible histories. |
| Frame count, gain or sample event changes | Preserve history on a continuous stream and render the actual span. | Include the exact event slice, parameter revision, speed map and loop revision. |
| Unpredictable dependency | Bypass prediction for that block. The authoritative tape branch still runs. | A live sidechain must feed the live computation. |
| Source position repeats | A different serial prevents accepting the former lap. | Avoid recycling a generation while any old task can return. |
| Invalid shape | Clear the supplied output slice and leave the clock and histories alone. | Validate driver-provided sizes before constructing that slice. |

A wider future page cache needs one producer lineage per stateful branch. Store a generation, starting frame, valid length and the identity of its input checkpoint. When a local fallback produces a different history, invalidate every descendant of the discarded checkpoint. Consume through an audio-owned cursor for short reads. A page can be recycled only after producer completion and reader release. Disk reads, decoding and cache page faults belong outside the callback.

### Space and bandwidth

A stereo float pair occupies eight bytes. One 64-frame block is 512 bytes. On this arm64 build the benchmark reports `Kernel` at 1,120 bytes, `Engine` at 3,496 and `Helpers` at 3,968. The three explicit temporary arrays contribute another 1,536 bytes of sample payload. Compiler spills, thread stacks, allocator metadata, source samples and the benchmark's reference buffers are separate. Check the generated stack usage for each target.

A conservative logical payload count for a posted and accepted live job is $2(K+8N)$ bytes, with snapshot size $K$. At $K=1120$, $N=64$ and 750 periods/s, that is 2,448,000 bytes/s for one branch before coherence, reads and extra work on misses. At 96 kHz and 32 frames it rises to 8,256,000 bytes/s. A shorter callback multiplies the fixed state-copy cost per second. Do not clone a whole sampler, a long reverb delay or a plug-in instance for this strategy.

For $J$ predictable returns, $H$ future pages per return, $N$ frames and $C$ channels, the PCM storage alone is $4JHNC$ bytes. Six stereo returns, four 64-frame pages each need 12,288 bytes. Add checkpoints, alignment, free/ready ownership and decoder windows separately.


## 5. The live callback changes

### Remove unnecessary passes over stereo output

[Audio.spread](../src/app/audio.zig) uses the short path when the device has two output channels and `sides.used == 0`. A stereo master fills every sample. The code loads two stereo pairs per iteration, writes the four output values and tracks the largest absolute encoding. It retains the original floating-point addition to zero, including the behavior of signed zeros. The scalar tail handles one final stereo pair. A NaN in the vector peak calculation triggers the original ordered reduction. When direct outputs are in use, the original routing path still adds those signals in order.

At $C$ output channels, $N$ frames and $f_s/N$ callbacks per second, a full write pass moves $4CN$ bytes per callback and $4Cf_s$ bytes/s. Avoiding one separate stereo clear avoids 384,000 logical store bytes/s at 48 kHz. The previous accumulation also read the destination. Traffic at the memory controller depends on the cache. Small buffers make branch cost and scalar loop overhead especially important.

### Validate four floats together

[Audio.guard](../src/app/audio.zig) treats a float as its unsigned binary32 representation $u$. Let $m=u\mathbin{\&}\texttt{0x7fffffff}$. Removing the sign bit makes the positive encodings monotone up to positive infinity.

- $m\ge\texttt{0x7f800000}$ means infinity or NaN.
- $0<m<\texttt{0x00800000}$ means subnormal.
- With unsigned wrapping subtraction, the second predicate is $((m-1)\bmod 2^{32})<\texttt{0x007fffff}$. Zero wraps to the largest unsigned value, preserving both signs of zero.

The fast path never rewrites a vector whose lanes are all ordinary values. Exceptional lanes become silence. The audio owner collects counts locally and updates the diagnostic counters once per call when needed. Integer classification also works in flush-to-zero mode. The remaining zero to three floats use scalar classification. The existing monitor processing, CV insertion policy and output protection remain separate.

### Local measurements of the changed functions

A paired scratch harness on the M3 Pro alternated earlier and updated functions in the same ReleaseSafe binary across 11 trials. These medians exclude all rack DSP, device I/O, room processing and output protection. The permanent regression tests exercise the code paths. The scratch harness is separate from the scheduler benchmark.

| Operation | Earlier ns | Updated ns | Reduction |
| --- | ---: | ---: | ---: |
| Stereo spread and validation, 64 frames | 100.01 | 37.61 | 62.4% |
| Stereo spread and validation, 512 frames | 747.02 | 310.42 | 58.4% |
| Validation only, 64 channels × 512 frames | 13,595.38 | 5,002.28 | 63.2% |

At 64 frames the saving is 62.4 ns, about 0.0047% of the 48 kHz period. A large percentage in this table translates to a modest full-callback gain. A differential check over every length from 0 through 4,096 compared sample bits, peaks and counters in ordinary and ARM flush-to-zero modes. An initial signaling-NaN peak discrepancy led to the ordered fallback. Test mono, odd channel counts, extra output pairs and misaligned starts when changing this code again.

### Callback contract

| Phase | Allowed work | Keep elsewhere |
| --- | --- | --- |
| Entry | Validate the driver shape, capture timestamps and acquire a prepared plan | Enumerating devices, format negotiation, allocation |
| Render | Bounded span processing, event order, DSP, fixed copies and one-shot worker checks | File access, unbounded draining, locks, worker startup and join |
| Commit | Ordered reduction, single state transition, device routing and sample validation | Project serialization, topology mutation and deallocation |
| Report | Cheap bounded counter updates | Text formatting, histogram sorting, system calls to a process supervisor |

The production callback's existing [deadline counters](../src/app/audio.zig) track timed calls, the maximum duration, overruns, worst excess and longest run. The [settings panel](../src/app/ui/wires.zig) presents them beside driver and MIDI diagnostics. For a time-series trace, reserve an SPSC ring of fixed-size records with clock ticks, plan serial, span length, hit mask and queue pressure. On saturation drop the trace record and count it. Keep the statistics consumer off the audio core. The listing reports per-branch hits, stale responses and busy offers. It does not stream records into the GUI.

## 6. Measuring the result

### Four independent policies

| Benchmark mode | Coordinator | Other threads |
| --- | --- | --- |
| `serial` | A, B and C in order | None |
| `live` | A and C, plus B if required | One current-input helper |
| `ahead` | A and B, plus C if required | One next-playback helper |
| `combined` | A, any missed branches and all commits | One helper of each kind |

Inputs are seeded stereo test values. The playback take wraps at 2,048 frames. Each policy starts with fresh filter histories. Each mode warms up for 256 blocks and times 10,000 calls. The complete output including warmup must match the serial bytes. A nonfinite or completely silent result fails. Timers are read outside the callback. Per-mode distributions are sorted after shutdown. For $n$ sorted times the nearest-rank percentile uses the one-based index $\lceil pn\rceil$. One p99.9 estimate at $n=10,000$ leaves only ten observations above that rank.

Seven runs on an Apple M3 Pro used Zig 0.17.1 in ReleaseSafe. Each run tested serial, live, ahead and combined in that order. Each row covers 70,000 timed calls. Columns p50 through p99.9 and the hit counts are medians of seven per-run measurements. Hits are per 10,000 timed calls. The maximum is the largest single observation over all seven runs. Times are nanoseconds.

| Rate / frames | Policy | p50 | p99 | p99.9 | Maximum | Live hits | Ahead hits |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 48,000 / 64 | serial | 7,709 | 10,000 | 16,208 | 52,458 | — | — |
| 48,000 / 64 | live | 6,292 | 8,166 | 12,750 | 55,291 | 9,948 | — |
| 48,000 / 64 | ahead | 5,458 | 7,125 | 10,750 | 160,208 | — | 9,951 |
| 48,000 / 64 | combined | 4,000 | 5,000 | 7,458 | 29,834 | 9,981 | 9,978 |
| 96,000 / 32 | serial | 3,917 | 5,042 | 11,166 | 131,125 | — | — |
| 96,000 / 32 | live | 3,291 | 4,250 | 5,583 | 70,958 | 9,933 | — |
| 96,000 / 32 | ahead | 2,834 | 3,625 | 4,500 | 39,542 | — | 9,975 |
| 96,000 / 32 | combined | 2,208 | 2,750 | 3,583 | 21,750 | 9,968 | 9,981 |

The combined policy halved p99 at 48 kHz and reduced it by about 45% at 96 kHz. All 560,000 timed blocks stayed inside their nominal periods. The 48 kHz ahead-only maximum was 160,208 ns, well above its serial counterpart. Looking only at median time would hide that spike. The graph has only nine EQ stages, fixed routing and no driver. Policy order, CPU frequency, worker polling and the absence of other heavy DSP all affect these numbers.

Two separate ten-second silent checks ran the **production serial** callback on the built-in MacBook Pro stereo output at 48 kHz and 512 frames. Six decks without key lock produced 938 calls with a maximum of 3,320 µs. With key lock, 937 calls reached 3,733 µs. Both reported zero late calls, driver overloads and invalid samples. This checks the changed output path at one device setting. It supplies no hardware timing evidence for the experimental workers.

### How to interpret a run

A live hit avoids recomputing the current return. An ahead hit uses a prediction built after the previous committed block. An offer can fail because a previous job is still running. A stale count represents an old completed job discarded by either a key mismatch or a later offer. Busy and stale counters can describe the same job at different times. They should not be summed as missed audio deadlines.

```sh
zig build bench-scheduler -Doptimize=ReleaseSafe
zig build bench-graph -Doptimize=ReleaseSafe -- mode=decks rate=96000 frames=32 blocks=100000 warmup=256
zig build run -Doptimize=ReleaseSafe -- device 10 decks
zig build run -Doptimize=ReleaseSafe -- device 10 locked
```

The first command measures the older barrier scheduler. The second renders six actual decks offline with and without key lock. The two `device` commands run the production serial Mac callback and silence the physical output. They use the current device settings. The [previous 96 kHz runs](Optimization.md#measurements-on-an-apple-m3-pro) found occasional misses. A favorable EQ benchmark cannot clear those cases.

### Platform scheduling

- **macOS.** Before enabling a current-buffer helper, integrate the device's audio workgroup lifecycle using [Apple's parallel audio guidance](https://developer.apple.com/documentation/audiotoolbox/adding-parallel-real-time-threads-to-audio-workgroups). Handle device changes and thread exit. Keep decoder, analysis and unrelated background tasks out of that deadline group.
- **Linux.** [The existing driver](../src/drivers/root.zig) requests round-robin real-time scheduling at priority 70 on its audio thread. The service sets an allowed priority ceiling. Check the actual scheduling policy at runtime. An [RT-preemptible kernel](https://docs.kernel.org/core-api/real-time/index.html) reduces some scheduling delays. It cannot bound arbitrary plug-ins or device firmware. Protect audio interrupts from competing workers and verify temperature and throttling during a full set.
- **Plug-in builds.** Respect the host's buffer, events, thread policy and bypass. A host may already parallelize tracks. A worker per instance can oversubscribe the machine. Keep serial as the default, including hosts that flush parameters with zero frames.
- **MCUs.** Use a bounded per-half-buffer loop. The pedal needs no worker pool, dynamic scheduler, files, UI or project decoder.

The experiment polls on helpers and periodically yields. This consumes idle core time. The callback never waits, sleeps or signals an OS condition variable. A shipping implementation needs measured wake and idle behavior, a way to park helpers when stopped and a tested path for sample-rate changes and core pressure.

## 7. One source tree, different products

```text
src/fx/tone.zig and dsp.zig ───────────────────┐
   │                                         │
   ├── Three Rivers EQ → scheduling lab       ├── Rust Dragon → pedal object → board SDK
   │                                         │
   └── full effects library → rack → session ┘
                                 │
                    ┌────────────┼──────────────┐
                    │            │              │
              desktop host   AU/VST3/CLAP   Linux player
              Core Audio     host buffers   ALSA or JACK
                    │                           │
               Mac editor                 systemd overlay → board image
```

The dependency rule is to import the smallest usable DSP entry point. A freestanding build imports the tone module directly. It does not initialize a session and then disable unwanted devices. Desktop and player builds keep the shared rack. Link selection stays in [the build graph](../build.zig). A fully interactive Linux editor will need a separate native display and input adapter.

| Build | Processor examples | Driver and control owner | What is present today |
| --- | --- | --- | --- |
| `zig build` | Apple Silicon or compatible Mac | macOS app | Window, projects, devices, live performance, recording |
| `zig build plugins` | Mac host | DAW host | AU, VST3 and CLAP bundles |
| `zig build player` | 64-bit x86 and Arm Linux | ALSA or JACK | Playback, capture, MIDI and optional touch |
| Linux appliance overlay | N150 or Ryzen, Pi 5 or CM5 class | systemd plus board audio | Single project at boot, configuration and restart policy |
| UEFI image recipe | x86-64 mini PC | Debian image, RT kernel | Configured and statically checked here. Requires Linux image build and boot test. |
| `zig build pedal` | Cortex-M7, Cortex-M33, RV32 with float | Board firmware | One stereo Rust Dragon instance at 48 kHz per state |

The estimates in [HARDWARE.md](HARDWARE.md) are useful for choosing boards to test. A Geekbench ratio does not predict p99.9 DSP time. A target that cross-compiles can still miss its deadlines. Choose a 64-bit Linux userspace for the full engine. The 32-bit pedal sidesteps desktop-sized atomics by making a single audio owner responsible for a small state object.


### Fixed-memory pedal

The [pedal root](../src/pedal/root.zig) imports `tone.Pedal`, the same Rust Dragon DSP used by the rack. Each `State` contains its delay storage. It binds the internal slice only during processing, so copying an idle state cannot leave a pointer back to another pedal's history. There is no allocator in the processing path. Control values are clamped against the effect's existing parameter descriptions. The EQ setup is recalculated when settings change. Saturated input, nonfinite input, a changing mix and a completely dry route have explicit handling.

```sh
zig build pedal -Doptimize=ReleaseSmall -Dtarget=thumb-freestanding-eabihf \
  -Dcpu=cortex_m7+fp_armv8d16 --prefix zig-out/pedal-m7
zig build pedal -Doptimize=ReleaseSmall -Dtarget=thumb-freestanding-eabihf \
  -Dcpu=cortex_m33+fp_armv8d16sp --prefix zig-out/pedal-m33
zig build pedal -Doptimize=ReleaseSmall -Dtarget=riscv32-freestanding-none \
  -Dcpu=generic_rv32+m+a+f+c --prefix zig-out/pedal-rv32
```

Each prefix receives `lib/symbiosis-pedal.o` and [the board header](../src/pedal/symbiosis_pedal.h) under `include/`. Verify the CPU extensions, hard-float ABI and linker settings against the specific board. These are architecture probes. A generic RV32 profile has no knowledge of the peripherals on a particular Espressif board.

| Target | Object text | Object read-only data | Static initialized data | Text with Zig runtime in link check | Read-only data with runtime |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cortex-M7 | 2,720 B | 1,072 B | 968 B | 5,730 B | 3,920 B |
| Cortex-M33 | 2,732 B | 1,072 B | 968 B | 10,012 B | 3,952 B |
| RV32 IMAFC | 3,280 B | 1,104 B | 968 B | 12,320 B | 4,016 B |

The object still has runtime dependencies, including math helpers. The link-only check below retained the process symbol and resolved the runtime references. It intentionally has no board entry point. Do not flash this ELF. The table excludes unwind metadata, startup, stack, DMA, codec, transport and panel firmware. A board's linker map is authoritative.

```sh
zig build-exe -target thumb-freestanding-eabihf -mcpu cortex_m7+fp_armv8d16 \
  -OReleaseSmall -fcompiler-rt -fno-strip -fentry=symbiosis_pedal_process \
  zig-out/pedal-m7/lib/symbiosis-pedal.o -femit-bin=zig-out/pedal-m7/link-check.elf
```

**Board boundary.** Zig firmware can own multiple separate `State` values. The exported C functions share a single non-reentrant instance. Call `symbiosis_pedal_reset()` between buffers. Pass a writable interleaved `float*`, a `uint32_t` stereo frame count and a pointer to a stable controls snapshot to `symbiosis_pedal_process`. It returns 0 on success. A nonempty null input or controls pointer, or more than 64 frames, returns −1. Zero frames accept nulls. On rejection, silence the known DMA region before handing it back. Never allow a panel interrupt to write the live control structure partway through a read.

| Offset in 14-byte controls ABI | Field | Representation |
| ---: | --- | --- |
| 0 | mode | u8, overdrive 0, distortion 1, fuzz 2 |
| 1 | gain | u8, percent |
| 2 | bass | i16, tenths of a dB |
| 4 | mid | i16, tenths of a dB |
| 6 | mid_hz | u16, Hz |
| 8 | treble | i16, tenths of a dB |
| 10 | sub | u8, switch |
| 11 | wet | u8, percent |
| 12 | output | i16, tenths of a dB |

This native ABI is suitable for the board's own compiler. Serialize fields individually with defined byte order and revision for a cable protocol. The dry tap waits 15 frames, or 0.3125 ms at 48 kHz. A full wet transition takes 96 samples at that rate. Keeping wet DSP running through bypass avoids a cold filter on re-entry. The ramp is $w_{n+1}=w_n+\mathrm{clamp}(w^*-w_n,-1/96,1/96)$ and $y_n=(1-w_n)d_{n-15}+w_n f_n$.

For a DMA half-buffer of $N$ stereo frames, $b$ bytes per channel and CPU clock $f_c$, two halves in each of two directions require $2\cdot2\cdot N\cdot2\cdot b$ bytes. At 64 frames and 32-bit slots that is 2,048 bytes. The time between interrupts permits $f_cN/f_s$ cycles, 640,000 cycles at an illustrative 480 MHz, 64 frames and 48 kHz. Subtract interrupt entry, conversion, cache maintenance and other interrupts. Measure actual DSP cycles on the board.

A board port must place the buffers in DMA-accessible memory, satisfy the peripheral's alignment and cache requirements, and transfer ownership at half/full completion. Use the correct cache policy for the MCU, as described in [ST AN4839](https://www.st.com/resource/en/application_note/an4839-level-1-cache-on-stm32f7-series-and-stm32h7-series-stmicroelectronics.pdf). Measure the maximum cycle count while sweeping every control. Verify the codec using silence, impulse, a continuous test signal, bypass transitions and an overrun counter. Keep logging, display refresh and flash writes outside the interrupt.

### Linux appliance staging

The first product is a headless player with one project. Stage its application files on a development machine. Each command requires a fresh output directory and leaves existing directories alone. The supplied Field project exercises internal routing without a commercial plug-in dependency.

```sh
zig run hardware/linux/stage.zig -- x86_64 zig-out/field-x86 Docs/Field.symbiosis
zig run hardware/linux/stage.zig -- aarch64 zig-out/field-arm Docs/Field.symbiosis
```

| Target path | Purpose |
| --- | --- |
| `/usr/bin/symbiosis-player` | ReleaseSafe ELF64 program for the selected CPU, dynamically linked to glibc |
| `/usr/share/symbiosis/Performance.symbiosis` | Exact project bytes, including embedded sampler and pad data |
| `/usr/share/symbiosis/Performance Sounds/` | Referenced WAVs and a generated `Collected.json` when external files are present |
| `/usr/share/doc/symbiosis/` | Repository, Grain and font licenses |
| `/etc/symbiosis/player.conf` | ALSA device, requested sample rate, period and optional `HARDWARE` arguments |
| `/etc/systemd/system/symbiosis-player.service` | [Service definition](../hardware/linux/symbiosis-player.service) with a relative enablement link under `multi-user.target.wants` |

The stager checks the ELF class, byte order and CPU before enabling the service. It reads external deck, clip, timeline, take and part-origin references. Collect WAVs beside the project or in its collected sounds directory. Missing, unsupported, ambiguous and symlinked media can fail packaging. Distinct source paths that collapse to the same file need explicit collection mappings. Plug-in entries generate a warning. Print or freeze them and verify the actual set. The stager checks packaging. Project loading and an audition on the destination still matter.

The unit uses [systemd's service lifecycle](https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html) and [execution settings](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html). It requests a dynamic user with access through the audio group, read-only system paths, and an RT priority limit of 70. It selects ALSA and starts the player without a duration limit. Device failure triggers a retry after ten seconds. A restart reloads the song from its beginning. Projects can still reach the end of their arrangement. Define intentional looping in a performance project.

The [player](../src/player.zig) reports levels, dropouts and usage every 30 seconds in indefinite playback. It joins the stream before freeing the session or bridge. Short validation with `--silent` still opens the audio endpoint. Run this on a test Linux system while the appliance service is stopped so the two processes do not compete for the device.

```sh
symbiosis-player devices
symbiosis-player --silent --system alsa --device default --rate 48000 --frames 256 \
  --seconds 30 /usr/share/symbiosis/Performance.symbiosis
```

The [ALSA backend](../src/drivers/alsa.zig) negotiates the period and reads the actual values back. For playback alone it requests three periods of storage at up to 256 frames and two above that. Duplex mode requests three playback periods and a separate capture buffer. It primes the hardware with silence while capture starts. At 48 kHz, 256 frames request a 5.33 ms period and 16 ms of storage. The [ALSA PCM interface](https://www.alsa-project.org/alsa-doc/alsa-lib/pcm.html) distinguishes a period, a buffer and a stream underrun. The negotiated values and the physical loopback measurement determine the usable configuration. Select a stable card name in [player.conf](../hardware/linux/player.conf) for a dedicated box.

### A UEFI mini-PC image

The [image recipe](../hardware/linux/image/mkosi.conf) targets a Debian 13 x86-64 Linux build host with Zig 0.17.1, [mkosi 25.3](https://manpages.debian.org/trixie/mkosi/mkosi.1.en.html), its dependencies, systemd-repart, systemd-ukify and access to Debian packages. It requests [Debian's RT kernel](https://packages.debian.org/trixie/linux-image-rt-amd64), systemd-boot, unified kernel images, udev, ALSA and the staged project. Run from the repository root. The commands produce files only.

```sh
umask 022
zig run hardware/linux/stage.zig -- x86_64 zig-out/mini-root Docs/Field.symbiosis
mkdir -p zig-out/images
mkosi --directory=hardware/linux/image --extra-tree="$PWD/zig-out/mini-root" \
  --output-directory="$PWD/zig-out/images" summary
mkosi --directory=hardware/linux/image --extra-tree="$PWD/zig-out/mini-root" \
  --output-directory="$PWD/zig-out/images" build
```

The intended output is `zig-out/images/symbiosis-x86_64.raw` plus a package manifest. A [preset](../hardware/linux/image/mkosi.extra/usr/lib/systemd/system-preset/00-symbiosis.preset) requests player enablement. [The finalization check](../hardware/linux/image/mkosi.finalize) checks the staged player, service, project, configuration, architecture, audio group, ALSA library and enablement before accepting an image. It does not execute the player in the build environment.

This development recipe uses current Debian packages and produces an unsigned image. It provisions no management account or recovery UI. For an actual appliance, test firmware compatibility, choose a supported boot trust policy, add a recovery route and persist user projects separately from system updates. Capture the package manifest and versions. Boot will attempt audible playback. Begin with the monitoring path muted and test on a disposable machine before connecting a live rig.

The Mac run verified both application overlays, ELF architecture, executable permissions, project identity, configuration and boot links. It also exercised the finalization checks on local fixtures. Building the actual raw image, UEFI boot, RT priority, device permissions, physical ALSA playback and recovery after hot removal still need Linux hardware. The AArch64 overlay requires its own board kernel, boot firmware, device tree and codec drivers. The x86-64 image recipe does not produce a Pi image.

### Performance controls and live input

The [setup guide](PLATFORMS.md#linux-performance-setup) lists commands, assignments and device permissions. The control loop owns every hardware handle except the audio stream. Adding a new surface requires a translator from the physical protocol to [actions](../src/performance/control.zig). A surface can consume the same copied `View` as the [touch panel](../src/performance/panel.zig).

| Boundary | Ownership and work |
| --- | --- |
| [Linux adapters](../src/performance/ports.zig) | Poll the sequencer, keys and touch on the control thread. Retry unavailable peripherals every two seconds. Redraw changed snapshots at most about 30 times per second. |
| [Commands](../src/performance/control.zig) | A single producer loop serializes events into 128 slots. Each event carries a source generation and monotonic time. Stale gestures expire on disconnect. Adjacent moves of the same fader coalesce. Overflow clears stale requests, releases keys and retains an incoming stop or panic. |
| [Session adapter](../src/performance/live.zig) | Resolve track IDs, apply transport and scene actions, and deliver notes through the engine inbox. Remember unreleased keys and pedal state until the audio queue accepts their releases. |
| [Engine](../src/rack/engine.zig) | Borrow the interleaved input only for this render. Copy the current block into the existing planar workspace. A missing frame becomes silence in the backend. |
| [WAV recorder](../src/drivers/record.zig) | The audio producer submits complete callbacks to a bounded ring. The control thread drains it and updates the WAV header. Stop and join the stream before the final drain and sync. |

The Linux recording ring has $C\max(8192,\lfloor f_s/2\rfloor)$ float slots for $C$ input channels. At 48 kHz stereo the allocation is 192,000 bytes and covers half a second. Recording ends on overflow instead of silently overwriting the take. A slow display or disk can still delay outgoing MIDI because those operations share a thread. The engine timestamps outgoing notes using playback delay. The player currently timestamps input at receipt.

### Extending the player to a standalone DAW

1. Measure end-to-end control jitter under disk and display load, then decide whether to move disk writes to a dedicated consumer.
2. Measure hardware clock drift and add compensation for separately clocked interfaces. Validate external transport and timestamp conversion.
3. Bring the full editor to Linux, retaining the small-screen performance layout and adding desktop view locking.
4. Add board-specific display, touch and panel transports. Test hot removal with a physical controller and screen while recording.
5. Bring up plug-ins individually per CPU and ABI. Keep state restore, compatibility checks and scanning outside the callback. Preserve an offline/frozen playback route for shows.

This leaves the existing human-performance workflow intact. The shell, DSP and controller should remain useful without a network connection.

## 8. Verification and release criteria

| Failure or question | Evidence in this tree | Further check before a live release |
| --- | --- | --- |
| Late worker or a full mailbox | Withhold both helpers for eight calls. Verify private storage, local completion, stale rejection and later recovery. | Inject variable worker delays under a real driver and test worker parking. |
| Wrong page after seek, source replacement or reverse | Force a completed prediction to mismatch each key field. Check the next recovery hit. | Add continuous deck scratch, sync, loop edits and stem-routing transitions. |
| Corrupt state after concurrent edits | Two persistent threads, 4,096 randomized calls, serial byte comparisons including in-place buffers. | Arm and punch tracks during repeated plan replacements. Verify device lifetimes and MIDI exactly once. |
| Invalid callback or a zero-length flush | Shape, offset, gain, sample-rate and ticket-exhaustion tests plus production buffer guards. | Fuzz each hardware adapter's actual channel layout. |
| Race in the final mix | One audio writer with a fixed reduction tree. The benchmark rejects any byte difference. | Validate worker floating-point state on all supported CPUs and with denormals. |
| Pedal memory or ABI drift | Host equivalence tests plus three freestanding object and runtime link checks. | Board linker map, measured stack, codec loopback, cache and cycle tests. |
| Booting the wrong program or missing samples | Overlay tests and image preflight. | Boot two machines, power cycle, unplug and reattach audio, restore the last good image. |

Before enabling a scheduler in the shipped rack, compare identical projects at equal block sizes. Include a nearly serial feedback patch, many independent tracks, six locked decks with cue and effects, a monitored input and recording. Run in the foreground and with a busy UI. Include warm and cold starts, a thermal soak and a device change. Retain raw counts and test duration. Record p50, p99, p99.9, worst slack, hardware overloads, worker hits, busy/stale counts, CPU residency and power. Require stable output, improved tail time and no regression in overloads or control responsiveness. Disable parallel admission when overhead consumes the margin.

A short run with zero misses gives limited evidence. With $n$ independent equal-probability trials, $\Pr(0\text{ misses})=(1-p)^n$. A one-sided 95% upper bound is $1-0.05^{1/n}\simeq3/n$. Correlated wake delays and thermal events violate that independence premise. Report the longest run of consecutive misses and test across real sets.

## Executable Zig prototype

This is the complete experiment. The only project dependency is the existing `Eq3` implementation imported as `tone`. It has no third-party package, DAW window, device permission or audio-file dependency. `zig build test-realtime` and `zig build bench-realtime -Doptimize=ReleaseSafe` use this exact source. For an independent extraction on macOS or Linux, use the following from the repository root.

```sh
tmp=$(mktemp -d)
awk '/^```zig$/{inside=1;next} /^```$/{inside=0} inside' Docs/Realtime_Scheduling.md > "$tmp/realtime.zig"
zig fmt --check "$tmp/realtime.zig"
zig test --dep tone -Mroot="$tmp/realtime.zig" -Mtone=src/fx/tone.zig
zig test -OReleaseSafe --dep tone -Mroot="$tmp/realtime.zig" -Mtone=src/fx/tone.zig
zig run -OReleaseSafe --dep tone -Mroot="$tmp/realtime.zig" -Mtone=src/fx/tone.zig
```

```zig
//! Offline experiment with the DAW's actual Three Rivers EQ.
const std = @import("std");
const Eq = @import("tone").Eq3;
const Pair = @Vector(2, f32);
const quantum = 64;
const Samples = [quantum]Pair;
const silence: Pair = @splat(0);
const Mode = enum { serial, live, ahead, combined };
const Lane = enum { main, live, tape };

fn uses(mode: Mode, lane: Lane) bool {
    return switch (lane) {
        .main => false,
        .live => mode == .live or mode == .combined,
        .tape => mode == .ahead or mode == .combined,
    };
}

// The caller pins one immutable take. Its token changes with the audio.
// No worker ever dereferences this object.
const Take = struct {
    token: u64,
    pcm: [2048]Pair,
};

const Span = struct {
    epoch: u64 = 1,
    at: usize = 0,
    reverse: bool = false,
    rate: u32 = 48_000,
    frames: usize = quantum,
    // A single sample-accurate pre-EQ tape gain change, in per mille.
    gain: u16 = 750,
    event: ?struct { offset: usize, gain: u16 } = null,
    predictable: bool = true,

    fn valid(s: Span, length: usize) bool {
        if (s.frames > quantum or s.at >= length or s.rate < 32_000 or
            s.rate > 192_000 or s.gain > 1000) return false;
        if (s.event) |e| if (e.offset >= s.frames or e.gain > 1000) return false;
        return true;
    }

    fn advance(s: Span, length: usize, n: usize) usize {
        return (if (s.reverse) s.at + length - n else s.at + n) % length;
    }

    fn next(s: Span, length: usize) Span {
        var r = s;
        r.at = s.advance(length, s.frames);
        if (s.event) |e| r.gain = e.gain;
        r.event = null;
        return r;
    }

    fn read(s: Span, take: *const Take, dst: []Pair) void {
        var g = s.gain;
        for (dst, 0..) |*frame, i| {
            if (s.event) |e| if (e.offset == i) {
                g = e.gain;
            };
            frame.* = take.pcm[s.advance(take.pcm.len, i)] *
                @as(Pair, @splat(@as(f32, @floatFromInt(g)) * 0.001));
        }
    }
};

const Key = struct { serial: u64, take: u64, span: Span };

// Only pointer-free filters qualify. The state is the exact prefix of
// the stream immediately before the job. Each stage owns both channels.
const Kernel = struct {
    eq: [4]Eq = @splat(.{}),

    fn run(k: *Kernel, lane: Lane, rate: u32, samples: []Pair) void {
        const stages: usize = switch (lane) {
            .main => 4,
            .live => 2,
            .tape => 3,
        };
        const mid: f32 = switch (lane) {
            .main => 98,
            .live => 108,
            .tape => 91,
        };
        // Clean, so the last two, which are about the old circuits, change nothing.
        const settings = [Eq.info.params.len]f32{ 91, mid, 105, 0, 0, 0, 250, 2500, 0, 1, 0 };
        for (k.eq[0..stages]) |*eq| {
            eq.begin(.{ .v = &settings }, &.{ .frames = samples.len, .rate = @floatFromInt(rate) });
            for (samples) |*pair| pair.* = eq.tick(pair.*, silence, 0);
        }
    }
};

const Stats = struct {
    blocks: u64 = 0,
    live_hits: u64 = 0,
    tape_hits: u64 = 0,
    busy: u64 = 0,
    stale: u64 = 0,
    rejected: u64 = 0,
};

const Phase = enum(u8) { free, posted, ready };
const Slot = struct {
    // Exactly one coordinator and one permanently assigned worker per slot.
    phase: std.atomic.Value(Phase) align(128) = .init(.free),
    stop: std.atomic.Value(bool) = .init(false),
    lane: Lane,
    key: Key align(128) = undefined,
    state: Kernel = .{},
    samples: Samples = undefined,

    fn reserve(s: *Slot, key: Key, k: *const Kernel, stats: *Stats) bool {
        switch (s.phase.load(.acquire)) {
            .posted => {
                stats.busy +|= 1;
                return false;
            },
            .ready => stats.stale +|= 1,
            .free => {},
        }
        // The worker only acts on posted. It has released an old ready job.
        s.key = key;
        s.state = k.*;
        return true;
    }

    fn submitLive(s: *Slot, key: Key, k: *const Kernel, x: []const Pair, stats: *Stats) void {
        if (!s.reserve(key, k, stats)) return;
        @memcpy(s.samples[0..x.len], x);
        s.phase.store(.posted, .release);
    }

    fn submitTape(s: *Slot, key: Key, k: *const Kernel, take: *const Take, stats: *Stats) void {
        if (!s.reserve(key, k, stats)) return;
        key.span.read(take, s.samples[0..key.span.frames]);
        s.phase.store(.posted, .release);
    }

    fn work(s: *Slot) bool {
        if (s.phase.load(.acquire) != .posted) return false;
        const span = s.key.span;
        s.state.run(s.lane, span.rate, s.samples[0..span.frames]);
        s.phase.store(.ready, .release);
        return true;
    }

    // A single probe. A late worker retains its own samples and state.
    fn accept(s: *Slot, key: Key, k: *Kernel, dst: []Pair, stats: *Stats) bool {
        if (s.phase.load(.acquire) != .ready) return false;
        defer s.phase.store(.free, .release);
        if (!std.meta.eql(s.key, key)) {
            stats.stale +|= 1;
            return false;
        }
        k.* = s.state;
        @memcpy(dst, s.samples[0..dst.len]);
        return true;
    }

    // Offline benchmark policy only. A device needs platform-specific
    // worker scheduling and power measurements before deployment.
    fn loop(s: *Slot) void {
        var idle: u8 = 0;
        while (!s.stop.load(.acquire)) {
            if (s.work()) {
                idle = 0;
                continue;
            }
            idle +%= 1;
            if (idle == 0) std.Thread.yield() catch {} else std.atomic.spinLoopHint();
        }
    }
};

const Helpers = struct {
    live: Slot = .{ .lane = .live },
    tape: Slot = .{ .lane = .tape },
    threads: [2]?std.Thread = .{ null, null },

    // Non-audio thread. Keep this object's address stable through join.
    fn start(h: *Helpers, mode: Mode) !void {
        errdefer h.shutdown();
        if (uses(mode, .live)) h.threads[0] = try std.Thread.spawn(.{}, Slot.loop, .{&h.live});
        if (uses(mode, .tape)) h.threads[1] = try std.Thread.spawn(.{}, Slot.loop, .{&h.tape});
    }
    fn shutdown(h: *Helpers) void {
        h.live.stop.store(true, .release);
        h.tape.stop.store(true, .release);
        for (&h.threads) |*thread| if (thread.*) |t| {
            t.join();
            thread.* = null;
        };
    }
};

const Engine = struct {
    direct: Kernel = .{},
    parallel: Kernel = .{},
    recorded: Kernel = .{},
    previous: ?Key = null,
    serial: u64 = 0,
    stats: Stats = .{},

    // Coordinator only. Input and output can be the same slice. The device
    // adapter breaks longer requests into quanta of at most 64 frames.
    fn callback(e: *Engine, h: *Helpers, mode: Mode, take: *const Take, span: Span, input: []const Pair, out: []Pair) bool {
        if (input.len != span.frames or out.len != span.frames or !span.valid(take.pcm.len)) {
            @memset(out, silence);
            e.stats.rejected +|= 1;
            return false;
        }
        if (span.frames == 0) return true;
        // Serial fallback at exhaustion prevents a wrapped ticket matching
        // an old result. A new engine requires a fresh set of joined slots.
        const active: Mode = if (e.serial == std.math.maxInt(u64)) .serial else mode;
        const key = Key{ .serial = e.serial, .take = take.token, .span = span };
        if (e.previous) |old| {
            const restart = old.span.rate != span.rate or old.span.epoch != span.epoch;
            if (restart) {
                e.direct = .{};
                e.parallel = .{};
            }
            if (restart or old.take != take.token or old.span.reverse != span.reverse or
                old.span.advance(take.pcm.len, old.span.frames) != span.at)
                e.recorded = .{};
        }

        // Dispatch only the independent return. The direct path is useful
        // work while the helper processes its own input and filter snapshot.
        const live = uses(active, .live);
        if (live) h.live.submitLive(key, &e.parallel, input, &e.stats);
        var main_buf: Samples = undefined;
        const dry = main_buf[0..span.frames];
        @memcpy(dry, input);
        e.direct.run(.main, span.rate, dry);

        var aux_buf: Samples = undefined;
        const aux = aux_buf[0..span.frames];
        if (live and h.live.accept(key, &e.parallel, aux, &e.stats)) {
            e.stats.live_hits +|= 1;
        } else {
            @memcpy(aux, input);
            e.parallel.run(.live, span.rate, aux);
        }

        var tape_buf: Samples = undefined;
        const playback = tape_buf[0..span.frames];
        const ahead = uses(active, .tape) and span.predictable;
        if (ahead and h.tape.accept(key, &e.recorded, playback, &e.stats)) {
            e.stats.tape_hits +|= 1;
        } else {
            span.read(take, playback);
            e.recorded.run(.tape, span.rate, playback);
        }

        // Predict only after this block's actual state has been committed.
        if (ahead and e.serial < std.math.maxInt(u64) - 1) {
            const future = Key{ .serial = e.serial + 1, .take = take.token, .span = span.next(take.pcm.len) };
            h.tape.submitTape(future, &e.recorded, take, &e.stats);
        }
        for (out, dry, aux, playback) |*y, a, b, c| {
            y.* = ((a + b) + c) * @as(Pair, @splat(0.25));
        }
        e.previous = key;
        e.serial +|= 1;
        e.stats.blocks +|= 1;
        return true;
    }
};

fn fixture(token: u64) Take {
    var take: Take = undefined;
    take.token = token;
    var prng = std.Random.DefaultPrng.init(token);
    const random = prng.random();
    for (&take.pcm) |*p| p.* = .{ random.float(f32) - 0.5, random.float(f32) - 0.5 };
    return take;
}

const T = std.testing;
fn same(a: []const Pair, b: []const Pair) !void {
    try T.expectEqualSlices(u8, std.mem.sliceAsBytes(a), std.mem.sliceAsBytes(b));
}
fn check(actual: *Engine, h: *Helpers, mode: Mode, reference: *Engine, take: *const Take, s: Span) !void {
    var no_helpers = Helpers{};
    var want: Samples = undefined;
    var got: Samples = undefined;
    const input = take.pcm[(actual.serial % 256)..][0..s.frames];
    try T.expect(reference.callback(&no_helpers, .serial, take, s, input, want[0..s.frames]));
    @memcpy(got[0..s.frames], input);
    try T.expect(actual.callback(h, mode, take, s, got[0..s.frames], got[0..s.frames]));
    try same(want[0..s.frames], got[0..s.frames]);
}

test "empty or malformed spans never advance state or enqueue work" {
    var e = Engine{};
    var h = Helpers{};
    const t = fixture(8);
    var buf: [65]Pair = @splat(@splat(1));
    try T.expect(e.callback(&h, .combined, &t, .{ .frames = 0 }, &.{}, buf[0..0]));
    try T.expect(!e.callback(&h, .combined, &t, .{ .frames = 65 }, &buf, &buf));
    for (buf) |frame| try T.expectEqual(silence, frame);
    const bad = [_]Span{
        .{ .frames = 63 },                           .{ .at = t.pcm.len },                         .{ .rate = 0 }, .{ .gain = 1001 },
        .{ .event = .{ .offset = 64, .gain = 10 } }, .{ .event = .{ .offset = 0, .gain = 1001 } },
    };
    for (bad) |s| try T.expect(!e.callback(&h, .combined, &t, s, buf[0..64], buf[0..64]));
    try T.expectEqual(0, e.serial);
    try T.expect(e.previous == null and !h.live.work() and !h.tape.work());
    try T.expectEqual(bad.len + 1, e.stats.rejected);
}

test "sample gain, reversal, wrap and exact event boundary" {
    const t = fixture(101);
    const s = Span{ .frames = 3, .at = 0, .reverse = true, .gain = 1000, .event = .{ .offset = 1, .gain = 0 } };
    var dst: [3]Pair = undefined;
    s.read(&t, &dst);
    try T.expectEqual(t.pcm[0], dst[0]);
    try T.expectEqual(silence, dst[1]);
    try T.expectEqual(silence, dst[2]);
    const next = s.next(t.pcm.len);
    try T.expectEqual(t.pcm.len - 3, next.at);
    try T.expect(next.gain == 0 and next.event == null);
    const end = Span{ .frames = 2, .at = t.pcm.len - 1, .gain = 1000 };
    end.read(&t, dst[0..2]);
    try T.expectEqual(t.pcm[0], dst[1]);
}

test "ready live state is committed once and matches serial processing" {
    const t = fixture(3);
    var h = Helpers{};
    var stats = Stats{};
    var a = Kernel{};
    var b = Kernel{};
    for (0..32) |i| {
        var buf: Samples = undefined;
        const x = t.pcm[i..][0..quantum];
        const key = Key{ .serial = i, .take = t.token, .span = .{} };
        h.live.submitLive(key, &a, x, &stats);
        try T.expect(h.live.work());
        try T.expect(!h.live.work());
        try T.expect(h.live.accept(key, &a, &buf, &stats));
        try T.expect(!h.live.accept(key, &a, &buf, &stats));
        var ref: Samples = undefined;
        @memcpy(&ref, x);
        b.run(.live, 48000, &ref);
        try same(&buf, &ref);
    }
}

test "stalled workers keep their storage and cannot publish into a later block" {
    const t = fixture(5);
    var r = Engine{};
    var e = Engine{};
    var h = Helpers{};
    var s = Span{};
    // No worker services either slot for eight callbacks.
    for (0..8) |_| {
        try check(&e, &h, .combined, &r, &t, s);
        s = s.next(t.pcm.len);
    }
    try T.expectEqual(14, e.stats.busy);
    try T.expectEqual(0, h.live.key.serial);
    try T.expectEqual(1, h.tape.key.serial);
    try T.expect(h.live.work() and h.tape.work());
    try check(&e, &h, .combined, &r, &t, s);
    try T.expectEqual(2, e.stats.stale);
    try T.expectEqual(0, e.stats.tape_hits);
    try T.expect(h.tape.work());
    try check(&e, &h, .combined, &r, &t, s.next(t.pcm.len));
    try T.expectEqual(1, e.stats.tape_hits);
}

test "ready predictions are invalidated on changes and bypassed on live dependencies" {
    const a = fixture(24);
    const b = fixture(25);
    for (0..9) |change| {
        var r = Engine{};
        var e = Engine{};
        var h = Helpers{};
        const first = Span{ .at = 2020 };
        try check(&e, &h, .ahead, &r, &a, first);
        try T.expect(h.tape.work());
        var s = first.next(a.pcm.len);
        switch (change) {
            0 => s.at += 100,
            1 => s.reverse = true,
            2 => s.epoch += 1,
            3 => s.rate = 96000,
            4 => s.frames = 17,
            5 => s.gain = 20,
            6 => s.event = .{ .offset = 3, .gain = 10 },
            7 => s.predictable = false,
            else => {},
        }
        const take = if (change == 8) &b else &a;
        try check(&e, &h, .ahead, &r, take, s);
        try T.expectEqual(0, e.stats.tape_hits);
        if (s.predictable) {
            try T.expectEqual(1, e.stats.stale);
            try T.expect(h.tape.work());
            try check(&e, &h, .ahead, &r, take, s.next(take.pcm.len));
            try T.expectEqual(1, e.stats.tape_hits);
        } else try T.expect(!h.tape.work());
    }
}

test "exhausted ticket space selects serial processing" {
    const t = fixture(1);
    var h = Helpers{};
    var e = Engine{ .serial = std.math.maxInt(u64) - 1 };
    var r = e;
    try check(&e, &h, .combined, &r, &t, .{});
    try T.expect(h.live.work() and !h.tape.work());
    try check(&e, &h, .combined, &r, &t, .{ .at = 64 });
    try check(&e, &h, .combined, &r, &t, .{ .at = 128 });
    try T.expectEqual(0, e.stats.live_hits);
    try T.expectEqual(std.math.maxInt(u64), e.serial);
}

test "two persistent workers and a serial oracle under random performance edits" {
    const takes = [_]Take{ fixture(29), fixture(31) };
    var h = Helpers{};
    try h.start(.combined);
    defer h.shutdown();
    var e = Engine{};
    var r = Engine{};
    var prng = std.Random.DefaultPrng.init(0xa410);
    const random = prng.random();
    var s = Span{};
    var source: usize = 0;
    for (0..4096) |_| {
        s = s.next(takes[0].pcm.len);
        s.predictable = true;
        switch (random.uintLessThan(u8, 18)) {
            0 => s.epoch += 1,
            1 => s.frames = random.intRangeAtMost(usize, 1, quantum),
            2 => s.reverse = !s.reverse,
            3 => s.at = random.uintLessThan(usize, takes[0].pcm.len),
            4 => s.rate = if (s.rate == 48000) 96000 else 48000,
            5 => source ^= 1,
            6 => s.event = .{ .offset = random.uintLessThan(usize, s.frames), .gain = random.intRangeAtMost(u16, 0, 1000) },
            7 => s.predictable = false,
            else => {},
        }
        const mode: Mode = switch (random.uintLessThan(u8, 16)) {
            0 => .serial,
            1 => .live,
            2 => .ahead,
            else => .combined,
        };
        try check(&e, &h, mode, &r, &takes[source], s);
    }
    try T.expectEqual(4096, e.stats.blocks);
}

const warm = 256;
const count = 10_000;
const al = std.heap.smp_allocator;

fn benchmark(io: std.Io, w: *std.Io.Writer, frames: usize, rate: u32) !void {
    const take = fixture(490);
    const gold = try al.alloc(Samples, warm + count);
    defer al.free(gold);
    const trial = try al.alloc(Samples, warm + count);
    defer al.free(trial);
    const times = try al.alloc(u64, count);
    defer al.free(times);
    const budget = frames * std.time.ns_per_s / rate;
    for ([_]Mode{ .serial, .live, .ahead, .combined }) |mode| {
        const outputs = if (mode == .serial) gold else trial;
        @memset(outputs, @splat(silence));
        @memset(times, 0);
        var e = Engine{};
        var h = Helpers{};
        var s = Span{ .frames = frames, .rate = rate };
        var before = Stats{};
        var late: usize = 0;
        {
            try h.start(mode);
            defer h.shutdown();
            for (outputs, 0..) |*dst, i| {
                if (i == warm) before = e.stats;
                const input = take.pcm[i % 512 ..][0..frames];
                const begin = std.Io.Clock.awake.now(io).nanoseconds;
                const ok = e.callback(&h, mode, &take, s, input, dst[0..frames]);
                const end = std.Io.Clock.awake.now(io).nanoseconds;
                if (!ok) return error.InvalidSpan;
                if (i >= warm) {
                    const ns: u64 = @intCast(end - begin);
                    times[i - warm] = ns;
                    late += @intFromBool(ns > budget);
                }
                s = s.next(take.pcm.len);
            }
        }
        if (mode != .serial and !std.mem.eql(u8, std.mem.sliceAsBytes(gold), std.mem.sliceAsBytes(trial)))
            return error.ChangedAudio;
        var peak: f32 = 0;
        for (outputs) |*buf| for (buf[0..frames]) |pair| {
            if (!std.math.isFinite(pair[0]) or !std.math.isFinite(pair[1])) return error.InvalidSample;
            peak = @max(peak, @abs(pair[0]), @abs(pair[1]));
        };
        if (peak == 0) return error.SilentOutput;
        std.mem.sort(u64, times, {}, std.sort.asc(u64));
        try std.json.Stringify.value(.{
            .mode = @tagName(mode),
            .rate = rate,
            .frames = frames,
            .warmup = warm,
            .blocks = count,
            .budget_ns = budget,
            .median_ns = times[count / 2 - 1],
            .p99_ns = times[count * 99 / 100 - 1],
            .p999_ns = times[count * 999 / 1000 - 1],
            .max_ns = times[count - 1],
            .late = late,
            .live_hits = e.stats.live_hits - before.live_hits,
            .ahead_hits = e.stats.tape_hits - before.tape_hits,
            .busy = e.stats.busy - before.busy,
            .stale = e.stats.stale - before.stale,
            .kernel_bytes = @sizeOf(Kernel),
            .engine_bytes = @sizeOf(Engine),
            .helper_bytes = @sizeOf(Helpers),
            .peak = peak,
        }, .{}, w);
        try w.writeByte('\n');
        try w.flush();
    }
}

pub fn main(init: std.process.Init) !void {
    var buf: [2048]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buf);
    try benchmark(init.io, &stdout.interface, 64, 48000);
    try benchmark(init.io, &stdout.interface, 32, 96000);
}
```
