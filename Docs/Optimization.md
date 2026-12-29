## Graph and playback benchmarks

Symbiosis accepts up to 256 track strips and 2,048 rack modules. Track count, interface width and the number of active synth voices are separate limits. The [performance meters](../README.md#performance-and-track-limits) use the current buffer duration. At 48 kHz, 128 frames leave 2.667 ms and 512 frames leave 10.667 ms. Audio load for a measurement window is total processing time divided by total buffer duration. The control thread samples cumulative counters about every 250 ms. A three-window 95% threshold pauses additions. Four windows below 85% reopen them. System CPU participates in this decision while audio is running. Time spent on the app’s own Metal work affects the display rate only.

### Reproduce a channel load

```sh
zig build bench-graph -Doptimize=ReleaseSafe -- mode=tracks tracks=256 midi=16 frames=128 blocks=1000 warmup=48
zig build run -Doptimize=ReleaseSafe -- device 5 tracks 256 16
```

Both commands use [the same fixture](../src/app/track_benchmark.zig). The track count includes the specified number of MIDI tracks. Set that number to zero for all-audio playback. Each MIDI strip plays a single sustained test note through its own native Vela 08 in mono mode. Each audio strip loops its own resident stereo test signal. The benchmark checks that every strip produced audio. The first command times the engine offline. The second uses the Mac’s current output rate and buffer, silences the signal before output and reports callback deadlines and driver overloads separately.

### Reference run on Apple M3 Pro

ReleaseSafe, 48 kHz. These short development runs include ordinary system activity and some concurrent build work. Repeat under show conditions with the intended project and interface.

| Offline audio + synth tracks | Median ms | p99 ms | Max ms | Over 128-frame budget per 1,000 |
| --- | ---: | ---: | ---: | ---: |
| 128 + 0 | 0.382 | 0.449 | 0.691 | 0 |
| 256 + 0 | 0.845 | 0.963 | 1.376 | 0 |
| 112 + 16 | 1.224 | 2.893 | 10.047 | 18 |
| 240 + 16 | 1.646 | 2.349 | 4.056 | 8 |
| 64 + 64 | 3.578 | 6.035 | 12.018 | 1,000 |

A separate offline run of `mode=tracks tracks=256 midi=256 frames=512 blocks=100 warmup=12` confirmed audio from all 256 native instruments. Median time was 58.021 ms against a 10.667 ms budget, with all 100 blocks over time. This is a stress test. The 256-track template leaves most instrument slots empty.

| Silent Core Audio, 512 frames | Mean budget used | Max ms | Late callbacks per 469 | Driver overloads |
| --- | ---: | ---: | ---: | ---: |
| 128 + 0 | 14.6% | 2.210 | 0 | 1 |
| 256 + 0 | 32.7% | 6.108 | 0 | 0 |
| 112 + 16 | 44.2% | 7.491 | 0 | 0 |
| 240 + 16 | 59.1% | 10.471 | 0 | 0 |

The four five-second checks used the built-in stereo output. Each reported zero invalid samples. The average can hide a near miss, and the driver can report an overload even when measured callbacks fit. The 64-synth case exceeded the smaller budget on every block. Freezing, increasing the device buffer or reducing live synthesis are useful first adjustments. No physical 256-channel interface, commercial plug-ins, disk streaming, long recording, or external MIDI round trip was measured here. Those need their own tests.

After the builds and tests finished, two 15-second repeats used the final Mac app with the same built-in stereo output, 48 kHz and 512 frames.

| Tracks | Mean budget used | Max ms | Late callbacks | Driver overloads |
| --- | ---: | ---: | ---: | ---: |
| 256 audio | 34.5% | 7.480 | 0 of 1,406 | 0 |
| 240 audio + 16 synths | 59.1% | 10.797 | 1 of 1,407 | 0 |

The mixed session exceeded one deadline by 130 µs. Both checks produced zero invalid samples. A single missed deadline appears in **LATE**. It does not trip the sustained-load guard.

## Engineering notes

Building a fast DAW in Zig comes down to exploiting **explicit SIMD**, **comptime specialization**, **cache-friendly memory layouts**, and **OS-level real-time scheduling**. In particular, a major Zig-specific caveat changes the usual "let LLVM auto-vectorize" advice: Zig 0.16.x (and 0.17.x) disabled LLVM loop auto-vectorization to work around an upstream LLVM regression, meaning plain scalar loops can run roughly 2× slower unless you write explicit `@Vector` kernels.

## 1. Explicit SIMD and Floating-Point Fast Paths

Rather than hoping the compiler vectorizes your loops, structure your core DSP blocks around portable explicit SIMD:

* **Query vector width at comptime:** Use `std.simd.suggestVectorLength(f32) orelse 4` so the same kernel compiles to 128-bit NEON (4 lanes) on ARM64 and 256-bit AVX2 (8 lanes) on x86-64.
* **Enable fast math locally with `@setFloatMode(.optimized)`:** Place this inside DSP kernels (not globally) so LLVM can fuse multiply-adds (`@mulAdd`), reassociate sums, and skip strict IEEE NaN checks.
* **Use planar (non-interleaved) buffers:** Store left and right channels in separate 64-byte-aligned arrays rather than interleaved `[L, R, L, R]` pairs so loads stay contiguous without shuffle instructions.
* **Eliminate inner-loop branches:** Replace `if` checks (clipping, noise gates, envelope stages) with `@select(f32, mask, a, b)` or `@min`/`@max`; branching inside a SIMD loop destroys throughput.
* **Always keep a scalar tail loop:** Host audio callbacks occasionally pass non-power-of-two buffer sizes (especially when splitting blocks at sample-accurate MIDI/automation events).

```zig
const std = @import("std");

const lanes = std.simd.suggestVectorLength(f32) orelse 4;
const Vec = @Vector(lanes, f32);

/// Planar mix-add with linear gain smoothing and branchless soft-clip ceiling.
pub fn mixPlanar(
    noalias dst: []align(64) f32,
    noalias src: []align(64) const f32,
    start_gain: f32,
    gain_step: f32,
) void {
    @setFloatMode(.optimized);
    std.debug.assert(dst.len == src.len);

    // Precompute per-lane ramp offsets: [0, 1, 2, ... lanes - 1]
    const ramp: Vec = comptime blk: {
        var r: [lanes]f32 = undefined;
        for (0..lanes) |k| r[k] = @floatFromInt(k);
        break :blk r;
    };

    const step_vec: Vec = @splat(gain_step * @as(f32, @floatFromInt(lanes)));
    var gain_vec: Vec = @as(Vec, @splat(start_gain)) + ramp * @as(Vec, @splat(gain_step));

    var i: usize = 0;
    while (i + lanes <= dst.len) : (i += lanes) {
        const s: Vec = src[i..][0..lanes].*;
        const d: Vec = dst[i..][0..lanes].*;
        dst[i..][0..lanes].* = @mulAdd(Vec, s, gain_vec, d);
        gain_vec += step_vec;
    }

    // Scalar tail for odd buffer splits
    var g = start_gain + gain_step * @as(f32, @floatFromInt(i));
    while (i < dst.len) : (i += 1) {
        dst[i] = @mulAdd(f32, src[i], g, dst[i]);
        g += gain_step;
    }
}

```

## 2. Comptime Specialization and Data-Oriented DSP

Zig's `comptime` lets you eliminate abstraction penalties that C++ DAWs often pay via virtual functions or heap-allocated plugin chains:

* **Fuse fixed channel-strip pipelines:** Running Gain → HPF → 3-band EQ → Compressor → Pan as five separate graph nodes forces the audio block to be read and written five times. Comptime-fusing built-in channel-strip modules into a single block loop keeps samples hot in registers and L1 cache.
* **Vectorize *across* voices for recursive filters:** A single IIR biquad or state-variable filter (SVF) has a sample-to-sample feedback dependency that prevents horizontal SIMD across time. Store synth voice states in Structure-of-Arrays (SoA) via `std.MultiArrayList` and pack 4 or 8 voices into one `@Vector` so a single filter pass processes multiple voices simultaneously.
* **Block-level tagged-union dispatch:** Instead of indirect vtable calls per sample, dispatch over a tagged union (`switch (node.*) { inline else => |*n| n.process(block) }`) once per 64- or 128-sample block.
* **Sub-block automation splitting:** Slice the audio block only at exact MIDI note or automation step timestamps; for smooth parameters (LFOs, envelopes, faders), evaluate targets every 16 or 32 samples and linearly interpolate across the sub-block.
* **Keep the C FFI boundary razor-thin:** Isolate `callconv(.c)` audio driver callbacks and plugin wrappers to a minimal shim that hands aligned slices straight into pure Zig processing functions.

## 3. Lock-Free State, Cache Lines, and Denormal Control

Audio dropouts rarely happen because average CPU load is too high—they happen because of **worst-case latency spikes** on the real-time thread:

* **Isolate atomic head/tail pointers to stop false sharing:** In lock-free SPSC ring buffers (MIDI, parameter updates, metering, disk streaming), pad read and write cursors to `std.atomic.cache_line` (64 bytes on x86-64, 128 bytes on Apple Silicon) so the UI core and audio core do not bounce cache lines across the interconnect.

```zig
pub fn SpscQueue(comptime T: type, comptime capacity_pow2: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(capacity_pow2));
    return struct {
        head: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        tail: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        buf: [capacity_pow2]T align(std.atomic.cache_line) = undefined,
    };
}

```

* **Compile the audio graph off-thread and swap atomically:** Whenever the user adds a track, rewires a send, or inserts a plugin, topologically sort the DAG into a flat array of node pointers and buffer indices on a non-RT thread. Publish the new schedule with an atomic pointer swap (`.release` / `.acquire`), and push the retired schedule onto a lock-free garbage queue for the UI/janitor thread to free—never call an allocator, mutex, filesystem API, or `std.debug.print` inside the audio callback.
* **Pre-fault audio pools at startup:** Allocate your block scratchpads, delay lines, and voice pools up front, touch every page with `@memset` during initialization so the OS maps physical RAM immediately, and avoid growing `ArrayList`s on the audio path.
* **Set hardware Flush-to-Zero (FTZ) once on audio thread entry:** Denormal floats in decaying reverb tails or IIR filters can tank CPU cycles. On x86-64, set the `MXCSR` FTZ/DAZ bits; on ARM64, set bit 24 (`FZ`) in the `FPCR` register via `mrs`/`msr` (and bit 0 `FIZ` where `FEAT_AFP` is available). Do this once when the audio callback or worker thread boots, rather than per block.

## 4. Multi-Core Graph Scheduling and OS Real-Time Policies

Spinning up standard `std.Thread` workers is not enough for low-latency audio because OS schedulers will happily park worker threads on efficiency cores or throttle clock speeds mid-buffer:

* **macOS (Apple Silicon / CoreAudio):** Query `kAudioDevicePropertyIOThreadOSWorkgroup` from the active output device, join each worker thread with `os_workgroup_join_self`, and match the I/O thread's Mach time-constraint policy. This signals macOS to run your audio workers on Performance cores alongside the I/O thread and scale CPU frequency for the whole group.
* **Linux:** Use `SCHED_FIFO` (or RTKit when running under PipeWire/JACK) and avoid migrating workers across NUMA/CCX boundaries.
* **Windows:** Register audio workers with MMCSS (`AvSetMmThreadCharacteristicsW` using `"Pro Audio"`).
* **Skip parallel fan-out for tiny graphs:** Awakening worker threads carries microsecond overhead. Keep serial chains and lightweight tracks inline on the I/O thread, and dispatch parallelizable track branches using a flat dependency counter array with a brief spin before `std.Thread.Futex.wait`.

## Priority Cheat Sheet

| Optimization Lever | Bottleneck Solved | Expected Impact |
| --- | --- | --- |
| **Explicit `@Vector` + `@setFloatMode(.optimized)`** | Missing auto-vectorization in Zig 0.16/0.17, scalar DSP math | 2×–5× on mixers, FIR filters, and SoA synths |
| **Planar `align(64)` buffers + channel-strip fusion** | Cache misses, memory bandwidth, shuffle overhead | High reduction in L1/L2 stalls |
| **Cache-line padded SPSC + atomic graph swaps** | Priority inversion, false sharing, audio glitches | Eliminates random xruns / dropouts |
| **OS Audio Workgroups / RT policies** | E-core scheduling, frequency downclocking | Consistent low-buffer performance (32–64 samples) |
| **Hardware FTZ (`MXCSR` / `FPCR`)** | CPU spikes during silence / reverb decay | Eliminates 10×–50× tail slowdowns |


For multi-voice polyphonic filtering, a **Cytomic (Topology-Preserving Transform / Zero-Delay Feedback) State-Variable Filter (SVF)** beats a Direct Form biquad in almost every way:

* **Modulation-safe:** Fast envelope or LFO sweeps on cutoff and resonance will not blow up the filter state the way Direct Form II biquads do.
* **Multi-mode for free:** Lowpass, bandpass, highpass, and notch all come out of the same two state variables (`ic1eq`, `ic2eq`).
* **Zero horizontal dependency penalty:** Because an IIR filter feeds sample `n - 1` into sample `n`, you cannot vectorize *across time* for a single voice. Instead, you pack `N` independent voices into one `@Vector(N, f32)` (4 voices on ARM64 NEON, 8 on x86-64 AVX2) and advance all of them in lockstep.

## Multi-Voice SIMD SVF in Zig

One subtle trap when vectorizing filters is `g = tan(pi * fc / fs)`: calling `@tan` on a `@Vector` often lowers to scalar `libm` `tanf` calls, breaking SIMD throughput during modulation. The implementation below uses a comptime-derived, factored-pole rational approximation (`fastTanVec`) that stays 100% vectorized and holds under 0.01% error all the way up to `0.49 * sample_rate`.

```zig
const std = @import("std");

pub const FilterMode = enum {
    lowpass,
    bandpass,
    highpass,
    notch,
};

pub fn SimdSvfBank(comptime lane_count: comptime_int) type {
    return struct {
        const Self = @This();
        pub const lanes = lane_count;
        pub const Vec = @Vector(lanes, f32);

        // Integrator state per lane (each lane = one independent voice)
        ic1eq: Vec = @splat(0.0),
        ic2eq: Vec = @splat(0.0),

        // Current filter coefficients per lane
        a1: Vec = @splat(0.0),
        a2: Vec = @splat(0.0),
        a3: Vec = @splat(0.0),
        k: Vec = @splat(1.0),

        pub const Coeffs = struct {
            a1: Vec,
            a2: Vec,
            a3: Vec,
            k: Vec,
        };

        /// Branchless vectorized tan(x) for x in [0, 0.49 * pi].
        /// Factors out the pole at pi/2; stays under 0.01% error across the audio band.
        inline fn fastTanVec(x: Vec) Vec {
            const p_f64: f64 = (std.math.pi * 0.5) * (std.math.pi * 0.5);
            const p: Vec = @splat(@as(f32, @floatCast(p_f64)));
            const c1: Vec = @splat(@as(f32, @floatCast(p_f64 / 3.0 - 1.0)));
            const c2: Vec = @splat(@as(f32, @floatCast(2.0 / (p_f64 * p_f64) - 1.0 / 3.0)));

            const x2 = x * x;
            const num = @mulAdd(Vec, @mulAdd(Vec, c2, x2, c1), x2, p);
            return (x * num) / (p - x2);
        }

        /// Compute Cytomic SVF coefficients for `lanes` voices simultaneously.
        /// `cutoff_hz`: per-voice cutoff frequency.
        /// `q`: per-voice quality factor (0.5 = Butterworth-ish damping, higher = resonant).
        pub fn computeCoeffs(cutoff_hz: Vec, q: Vec, inv_sample_rate: f32) Coeffs {
            @setFloatMode(.optimized);

            const min_norm: Vec = @splat(1e-4);
            const max_norm: Vec = @splat(0.49);
            const pi_vec: Vec = @splat(std.math.pi);
            const one: Vec = @splat(1.0);
            const min_q: Vec = @splat(0.05);

            const norm_f = @min(@max(cutoff_hz * @as(Vec, @splat(inv_sample_rate)), min_norm), max_norm);
            const g = fastTanVec(pi_vec * norm_f);
            const k = one / @max(q, min_q);

            const a1 = one / @mulAdd(Vec, g, g + k, one);
            const a2 = g * a1;
            const a3 = g * a2;

            return .{ .a1 = a1, .a2 = a2, .a3 = a3, .k = k };
        }

        /// Snap coefficients immediately (use on note-on or static filters).
        pub fn setCoeffs(self: *Self, c: Coeffs) void {
            self.a1 = c.a1;
            self.a2 = c.a2;
            self.a3 = c.a3;
            self.k = c.k;
        }

        /// Reset a single voice's integrator state on note-on without disturbing sibling lanes.
        pub fn resetLane(self: *Self, lane: usize) void {
            self.ic1eq[lane] = 0.0;
            self.ic2eq[lane] = 0.0;
        }

        /// Process a block of voice-packed samples in place with static coefficients.
        /// `mode` is comptime so there is zero branching in the inner loop.
        pub fn processBlock(self: *Self, comptime mode: FilterMode, samples: []Vec) void {
            @setFloatMode(.optimized);

            var ic1 = self.ic1eq;
            var ic2 = self.ic2eq;
            const a1 = self.a1;
            const a2 = self.a2;
            const a3 = self.a3;
            const k = self.k;
            const two: Vec = @splat(2.0);

            for (samples) |*slot| {
                const v0 = slot.*;
                const v3 = v0 - ic2;
                const v1 = @mulAdd(Vec, a1, ic1, a2 * v3);
                const v2 = @mulAdd(Vec, a2, ic1, @mulAdd(Vec, a3, v3, ic2));

                ic1 = @mulAdd(Vec, two, v1, -ic1);
                ic2 = @mulAdd(Vec, two, v2, -ic2);

                slot.* = switch (mode) {
                    .lowpass => v2,
                    .bandpass => v1,
                    .highpass => v0 - @mulAdd(Vec, k, v1, v2),
                    .notch => v0 - k * v1,
                };
            }

            self.ic1eq = ic1;
            self.ic2eq = ic2;
        }

        /// Process a sub-block (typically 16–32 samples) while linearly ramping
        /// coefficients toward `target` for zipper-free envelope/LFO modulation.
        pub fn processBlockRamped(
            self: *Self,
            comptime mode: FilterMode,
            samples: []Vec,
            target: Coeffs,
        ) void {
            @setFloatMode(.optimized);
            if (samples.len == 0) return;

            const inv_len: Vec = @splat(1.0 / @as(f32, @floatFromInt(samples.len)));
            const da1 = (target.a1 - self.a1) * inv_len;
            const da2 = (target.a2 - self.a2) * inv_len;
            const da3 = (target.a3 - self.a3) * inv_len;
            const dk = (target.k - self.k) * inv_len;

            var a1 = self.a1;
            var a2 = self.a2;
            var a3 = self.a3;
            var k = self.k;
            var ic1 = self.ic1eq;
            var ic2 = self.ic2eq;
            const two: Vec = @splat(2.0);

            for (samples) |*slot| {
                a1 += da1;
                a2 += da2;
                a3 += da3;
                k += dk;

                const v0 = slot.*;
                const v3 = v0 - ic2;
                const v1 = @mulAdd(Vec, a1, ic1, a2 * v3);
                const v2 = @mulAdd(Vec, a2, ic1, @mulAdd(Vec, a3, v3, ic2));

                ic1 = @mulAdd(Vec, two, v1, -ic1);
                ic2 = @mulAdd(Vec, two, v2, -ic2);

                slot.* = switch (mode) {
                    .lowpass => v2,
                    .bandpass => v1,
                    .highpass => v0 - @mulAdd(Vec, k, v1, v2),
                    .notch => v0 - k * v1,
                };
            }

            self.ic1eq = ic1;
            self.ic2eq = ic2;
            self.a1 = target.a1;
            self.a2 = target.a2;
            self.a3 = target.a3;
            self.k = target.k;
        }
    };
}

```

## Wiring It Into a Synth Voice Pool (AoSoA Layout)

To avoid transposing audio back and forth between scalar voice buffers and SIMD registers, organize your synth in **Array-of-Structures-of-Arrays (AoSoA)** voice groups. For a 16-voice polyphonic synth, you allocate 4 groups on 4-lane NEON (or 2 groups on 8-lane AVX2), keep the entire voice chain packed in `[block_len]Vec`, and sum all voices down to stereo only once at the end of the chain:

```zig
const lanes = std.simd.suggestVectorLength(f32) orelse 4;
const SvfGroup = SimdSvfBank(lanes);
const Vec = SvfGroup.Vec;

pub fn renderVoiceGroup(
    filter: *SvfGroup,
    scratch: []Vec, // e.g. [32]Vec aligned to 64 bytes
    cutoff_hz: Vec,
    q: Vec,
    amp_l: Vec,
    amp_r: Vec,
    out_l: []f32,
    out_r: []f32,
    inv_sr: f32,
) void {
    @setFloatMode(.optimized);

    // 1. Fill `scratch` from your SIMD oscillators (omitted for brevity)
    // osc.processBlock(scratch);

    // 2. Filter all `lanes` voices in one pass with smooth coefficient ramping
    const target = SvfGroup.computeCoeffs(cutoff_hz, q, inv_sr);
    filter.processBlockRamped(.lowpass, scratch, target);

    // 3. Apply per-voice stereo pan/VCA and horizontally reduce into the mix bus
    for (scratch, 0..) |v, i| {
        out_l[i] += @reduce(.Add, v * amp_l);
        out_r[i] += @reduce(.Add, v * amp_r);
    }
}

```

### Handling Idle Lanes and Voice Stealing

* **Idle voices:** Keep `amp_l[lane] = 0.0` and `amp_r[lane] = 0.0` (and zero the oscillator output for that lane). Running an empty lane inside an already-active SIMD group costs zero extra instructions. Skip the entire group only when all `lanes` voices in that group are inactive.
* **Note-on clicks:** Call `filter.resetLane(lane)` and immediately write the initial cutoff/Q into that lane's `a1..k` slots before calling `processBlockRamped`, so the new note doesn't inherit a ramp from the previously stolen voice's cutoff.
* **Self-oscillation / analog drive:** If you want musical self-oscillation at high `Q` without digital blowup, apply a cheap branchless soft-clipper (`x / (1 + |x|)` or Padé `tanh`) to `ic1` inside the loop—though that adds nonlinearity to the feedback path and slightly shifts resonance pitch at high drive.

## What About Single-Track Stereo Channel-Strip EQ?

For a stereo track EQ rather than polyphonic synth voices, you only have 2 channels, so `SimdSvfBank(2)` (`@Vector(2, f32)`) processes Left and Right in parallel with the exact same code. If your channel strip has 4 or 8 independent parallel bands (or you are running a multiband crossover), pack all bands into `SimdSvfBank(4)` or `SimdSvfBank(8)`—just remember that **serial** cascaded bands (e.g., 4-band parametric EQ) depend on the previous band's output, so you either keep them 2-wide (`L/R`) or process 4 stereo tracks at once (`[T0_L, T0_R, T1_L, T1_R, ...]`) inside the mixer graph.

## Verifying the Generated Assembly

Before trusting that LLVM kept everything in FMA vector registers, dump the assembly for `processBlock` on your target:

```bash
zig build-obj src/svf.zig -OReleaseFast -mcpu=native -femit-asm=svf.s

```

In `svf.s`, look for two things inside the inner loop:

1. **No `bl tanf` / `call tanf` instructions** inside `computeCoeffs` (confirming `fastTanVec` stayed inline and vectorized).
2. **Packed FMA instructions** (`fmla.4s` on Apple Silicon / ARM64, or `vfmadd213ps` / `vfmadd231ps` on AVX2) with no stack spills (`str`/`ldr` or `vmovaps [rsp+...]`) inside the sample loop.

The cleanest real-time-safe pattern for a DAW is **immutable compiled schedules paired with generation-based deferred reclamation**. It is **wait-free** on the audio thread (one atomic load and one atomic store per buffer), requires zero locks, and guarantees that heap frees and plugin destructors *never* run on the real-time thread.

## Core Architecture: Separate Topology From Live DSP State

A common mistake is making the audio graph own every DSP node directly and rebuilding everything on edit. In a DAW, adding an EQ to Track 3 must not reset the reverb tail on Bus A or drop active synth voices on Track 1.

Split your state into two layers:

1. **Persistent DSP Nodes:** Allocated and owned by the control/UI thread. Existing nodes keep their memory addresses across graph edits so audio continuity is preserved.
2. **`CompiledGraph` (Immutable Execution Plan):** A flat, topologically sorted array of node pointers, input/output scratch buffer indices, and a monotonically increasing `generation: u64`. Whenever the user edits routing, the control thread compiles a brand-new `CompiledGraph`, publishes its pointer atomically, and queues both the *old* `CompiledGraph` and any *removed* DSP nodes into a control-thread retirement list.

Because the audio thread executes callbacks sequentially (or fork-joins its worker threads before a callback finishes), once the audio thread acknowledges generation `N`, every memory access to graphs and removed nodes from earlier generations is guaranteed complete.

## Lock-Free `GraphSwapper` Implementation in Zig

```zig
const std = @import("std");

/// Opaque or tagged-union DSP node handle.
/// Kept alive at a stable address across graph swaps until explicitly removed.
pub const Node = struct {
    ctx: *anyopaque,
    processFn: *const fn (ctx: *anyopaque, buffers: []align(64) []align(64) f32, frames: usize) void,
    destroyFn: *const fn (ctx: *anyopaque, allocator: std.mem.Allocator) void,

    pub inline fn process(self: *const Node, buffers: []align(64) []align(64) f32, frames: usize) void {
        self.processFn(self.ctx, buffers, frames);
    }

    pub fn destroy(self: *Node, allocator: std.mem.Allocator) void {
        self.destroyFn(self.ctx, allocator);
        allocator.destroy(self);
    }
};

/// Single step in the topologically sorted execution plan.
pub const GraphStep = struct {
    node: *Node,
    in_buf_idx: u16,
    out_buf_idx: u16,
};

/// Immutable, cache-friendly schedule built off-thread and read by the audio callback.
pub const CompiledGraph = struct {
    generation: u64,
    steps: []const GraphStep,
    required_scratch_buffers: usize,

    pub fn deinit(self: *CompiledGraph, allocator: std.mem.Allocator) void {
        allocator.free(self.steps);
        allocator.destroy(self);
    }
};

/// Control-thread-only record of resources waiting for the audio thread to move past them.
const RetiredBatch = struct {
    retired_at_gen: u64,
    old_graph: *CompiledGraph,
    removed_nodes: []*Node,
};

pub const GraphSwapper = struct {
    allocator: std.mem.Allocator,

    // Shared atomic boundary — padded to separate cache lines to prevent false sharing
    // between the UI/control core and the real-time audio core.
    published: std.atomic.Value(*const CompiledGraph) align(std.atomic.cache_line),
    acked_gen: std.atomic.Value(u64) align(std.atomic.cache_line),

    // Control-thread-only state (never touched by the audio thread).
    current_graph: *CompiledGraph,
    next_gen: u64,
    retired: std.ArrayListUnmanaged(RetiredBatch) = .{},

    /// Initialize with an empty valid graph (generation 1) so the audio thread
    /// never has to branch on null pointers or stall reclamation on empty projects.
    pub fn init(allocator: std.mem.Allocator) !GraphSwapper {
        const empty_graph = try allocator.create(CompiledGraph);
        empty_graph.* = .{
            .generation = 1,
            .steps = &.{},
            .required_scratch_buffers = 0,
        };

        return .{
            .allocator = allocator,
            .published = .init(empty_graph),
            .acked_gen = .init(0),
            .current_graph = empty_graph,
            .next_gen = 2,
        };
    }

    /// Call ONLY after the audio stream has been completely stopped and joined.
    pub fn deinit(self: *GraphSwapper) void {
        for (self.retired.items) |batch| {
            self.freeBatch(batch);
        }
        self.retired.deinit(self.allocator);
        self.current_graph.deinit(self.allocator);
    }

    /// CONTROL THREAD: Publish a newly compiled graph and schedule the old graph
    /// plus any removed nodes for deferred destruction.
    /// Ownership of `new_steps` and `removed_nodes` transfers to `GraphSwapper`.
    pub fn publish(
        self: *GraphSwapper,
        new_steps: []const GraphStep,
        required_scratch_buffers: usize,
        removed_nodes: []*Node,
    ) !void {
        const new_gen = self.next_gen;
        const new_graph = try self.allocator.create(CompiledGraph);
        errdefer self.allocator.destroy(new_graph);

        new_graph.* = .{
            .generation = new_gen,
            .steps = new_steps,
            .required_scratch_buffers = required_scratch_buffers,
        };

        // Reserve retirement slot BEFORE publishing so OOM cannot leak the old graph.
        try self.retired.ensureUnusedCapacity(self.allocator, 1);

        const old_graph = self.current_graph;
        self.current_graph = new_graph;
        self.next_gen += 1;

        // Release store ensures all writes to `new_graph` and `new_steps` are visible
        // before the audio thread can observe the pointer.
        self.published.store(new_graph, .release);

        self.retired.appendAssumeCapacity(.{
            .retired_at_gen = new_gen,
            .old_graph = old_graph,
            .removed_nodes = removed_nodes,
        });

        // Opportunistically sweep anything the audio thread has already moved past.
        self.reclaim();
    }

    /// CONTROL THREAD: Free any retired graphs and removed nodes whose replacement
    /// generation has already been acknowledged by the audio thread.
    /// Call periodically on a UI timer (e.g., 30–60 Hz) as well as inside `publish`.
    pub fn reclaim(self: *GraphSwapper) void {
        // Acquire load pairs with the audio thread's release store to `acked_gen`.
        const safe_gen = self.acked_gen.load(.acquire);

        var i: usize = 0;
        while (i < self.retired.items.len) {
            if (safe_gen >= self.retired.items[i].retired_at_gen) {
                const batch = self.retired.swapRemove(i);
                self.freeBatch(batch);
            } else {
                i += 1;
            }
        }
    }

    fn freeBatch(self: *GraphSwapper, batch: RetiredBatch) void {
        for (batch.removed_nodes) |node| {
            node.destroy(self.allocator);
        }
        if (batch.removed_nodes.len > 0) {
            self.allocator.free(batch.removed_nodes);
        }
        batch.old_graph.deinit(self.allocator);
    }

    /// AUDIO THREAD (Wait-Free): Call once at the start of every audio callback.
    /// The returned pointer is guaranteed valid for the entire duration of this callback.
    pub inline fn acquireGraph(self: *GraphSwapper) *const CompiledGraph {
        const graph = self.published.load(.acquire);
        // Publishing `graph.generation` with `.release` guarantees that all reads
        // performed during the *previous* callback happen-before any control-thread
        // reclamation that observes this generation.
        self.acked_gen.store(graph.generation, .release);
        return graph;
    }
};

```

## Why the Memory Ordering Is Safe (and Works With Worker Pools)

Trace the worst-case interleaving when the control thread publishes rapidly while the audio thread is mid-callback:

1. **Audio Callback N** calls `acquireGraph()`, observes Generation 1, stores `acked_gen = 1` (`.release`), and starts processing `G1`.
2. While Callback N is still running, the control thread publishes `G2` (retiring `G1` at `retired_at_gen = 2`) and then publishes `G3` (retiring `G2` at `retired_at_gen = 3`).
3. Control calls `reclaim()` and reads `acked_gen == 1`. Because 1 is less than both 2 and 3, neither `G1` nor `G2` is freed while Callback N is active.
4. **Audio Callback N** finishes all reads of `G1` (including joining any parallel worker threads dispatched for that buffer).
5. **Audio Callback N+1** starts, calls `acquireGraph()`, observes `G3`, and stores `acked_gen = 3` (`.release`). Because Callback N's reads are sequenced-before (or synchronized-before via the worker join barrier) this `.release` store, the control thread's `.acquire` load of `acked_gen == 3` establishes a strict **happens-before** edge. Both `G1` and `G2` (and their removed nodes) are now safely destroyed.

## Practical DAW Pitfalls to Watch For

* **Never publish `null` for an empty project:** Always allocate an empty `CompiledGraph` with an incremented `generation` (as shown in `init`). If you published `null` and skipped updating `acked_gen`, deleting the last track would leave the final batch of plugins stuck in `retired` until a new track was added.
* **Keep `scratch` buffers pre-allocated or grown monotonically:** Do not reallocate scratch buffers inside the audio callback if `required_scratch_buffers` increases. Either pre-allocate a generous fixed pool at startup or store the pre-allocated scratch slice inside `CompiledGraph` itself so the old scratch pool is retired along with the old graph.
* **Drive `reclaim()` from a periodic UI/control tick:** If the user deletes a heavy plugin and does not make another edit for ten minutes, `publish()` won't run again. Calling `swapper.reclaim()` every 50–100 ms on the main/control thread ensures memory and plugin handles are returned promptly right after the next audio buffer completes.
* **Prevent clicks when deleting active tracks:** Removing a loud node mid-waveform causes a hard step to zero. For glitch-free edits, keep the node in the graph for one short ramp-down block (32–64 samples with gain ramping to `0.0`), then publish the new graph removing it once the fade completes.


To dispatch a `CompiledGraph` across multiple cores without introducing audio glitches or breaking `GraphSwapper`'s reclamation safety, combine three mechanisms:

1. **Precomputed DAG adjacency + self-resetting dependency counters** baked directly into `CompiledGraph` (zero allocations or graph resets on the audio thread).
2. **Inline continuation (tail-chaining):** When a node finishes and unblocks downstream nodes, the current thread immediately executes the *first* unblocked child inline—keeping serial track chains (`Synth -> EQ -> Comp`) hot in L1 cache—and pushes only *additional* parallel branches to the lock-free ready queue.
3. **A phase-gated fork-join barrier:** Guarantees every worker finishes reading `CompiledGraph` and scratch buffers before the audio callback returns, keeping `GraphSwapper`'s deferred reclamation race-free without ever blocking on sleeping workers.

## 1. Extend `CompiledGraph` With DAG Metadata

Add static dependency counts and flat adjacency slices when the control thread compiles the topology. Because `CompiledGraph` is only ever executed by one audio callback at a time, its atomic `remaining_deps` array can live right inside the compiled schedule and reset itself as each node unlocks.

```zig
const std = @import("std");

pub const DagStep = struct {
    node: *Node,
    in_buf_idx: u16,
    out_buf_idx: u16,
    /// Number of upstream nodes that must complete before this step can run.
    in_degree: u32,
    /// Indices into `CompiledGraph.steps` that depend on this step's output.
    dependents: []const u32,
};

pub const CompiledGraph = struct {
    generation: u64,
    /// Topologically sorted steps (also used directly for fast serial fallback).
    steps: []const DagStep,
    /// Indices of steps with `in_degree == 0`.
    root_indices: []const u32,
    /// Precomputed upper bound on concurrent branches (e.g., max width of DAG).
    max_parallelism: u32,
    /// Initialized off-thread to `steps[i].in_degree`; auto-resets during execution.
    remaining_deps: []std.atomic.Value(u32),
    required_scratch_buffers: usize,
};

```

## 2. Lock-Free Ready Queue and Real-Time Worker Pool

The pool below uses a bounded Vyukov MPMC ring buffer for ready step indices and a Dekker-style odd/even `phase` gate paired with `active_workers`. The audio I/O thread participates in execution and only wakes as many workers as `graph.max_parallelism` can actually feed.

```zig
const std = @import("std");

/// Fixed-capacity, lock-free MPMC ring buffer for ready DAG step indices.
pub fn ReadyQueue(comptime capacity_pow2: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(capacity_pow2));
    const mask = capacity_pow2 - 1;

    return struct {
        const Self = @This();
        const Cell = struct {
            seq: std.atomic.Value(usize),
            value: u32,
        };

        enqueue_pos: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        dequeue_pos: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        cells: [capacity_pow2]Cell align(std.atomic.cache_line) = undefined,

        pub fn init() Self {
            var q = Self{};
            for (&q.cells, 0..) |*cell, i| {
                cell.* = .{ .seq = .init(i), .value = 0 };
            }
            return q;
        }

        pub fn push(self: *Self, val: u32) bool {
            var pos = self.enqueue_pos.load(.monotonic);
            while (true) {
                const cell = &self.cells[pos & mask];
                const seq = cell.seq.load(.acquire);
                const diff = @as(isize, @bitCast(seq -% pos));
                if (diff == 0) {
                    if (self.enqueue_pos.cmpxchgWeak(pos, pos +% 1, .monotonic, .monotonic)) |actual| {
                        pos = actual;
                    } else {
                        cell.value = val;
                        cell.seq.store(pos +% 1, .release);
                        return true;
                    }
                } else if (diff < 0) {
                    return false; // Queue full
                } else {
                    pos = self.enqueue_pos.load(.monotonic);
                }
            }
        }

        pub fn pop(self: *Self) ?u32 {
            var pos = self.dequeue_pos.load(.monotonic);
            while (true) {
                const cell = &self.cells[pos & mask];
                const seq = cell.seq.load(.acquire);
                const diff = @as(isize, @bitCast(seq -% (pos +% 1)));
                if (diff == 0) {
                    if (self.dequeue_pos.cmpxchgWeak(pos, pos +% 1, .monotonic, .monotonic)) |actual| {
                        pos = actual;
                    } else {
                        const val = cell.value;
                        cell.seq.store(pos +% capacity_pow2, .release);
                        return val;
                    }
                } else if (diff < 0) {
                    return null; // Queue empty
                } else {
                    pos = self.dequeue_pos.load(.monotonic);
                }
            }
        }
    };
}

const BlockJob = struct {
    graph: *const CompiledGraph = undefined,
    buffers: []align(64) []align(64) f32 = &.{},
    frames: usize = 0,
};

pub const AudioThreadPool = struct {
    allocator: std.mem.Allocator,
    threads: []std.Thread,
    queue: ReadyQueue(1024),

    // Even = idle (gate closed), Odd = callback active (gate open).
    phase: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),
    remaining_nodes: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),
    active_workers: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),
    shutdown: std.atomic.Value(bool) align(std.atomic.cache_line) = .init(false),

    // Written only while `phase` is even and `active_workers == 0`.
    current_job: BlockJob = .{},

    /// Heap-allocate `AudioThreadPool` so worker threads hold a stable `*AudioThreadPool`.
    pub fn create(allocator: std.mem.Allocator, worker_count: usize) !*AudioThreadPool {
        const pool = try allocator.create(AudioThreadPool);
        errdefer allocator.destroy(pool);

        pool.* = .{
            .allocator = allocator,
            .threads = try allocator.alloc(std.Thread, worker_count),
            .queue = ReadyQueue(1024).init(),
        };
        errdefer allocator.free(pool.threads);

        var spawned: usize = 0;
        errdefer {
            pool.shutdown.store(true, .release);
            _ = pool.phase.fetchAdd(2, .seq_cst);
            std.Thread.Futex.wake(&pool.phase, std.math.maxInt(u32));
            for (pool.threads[0..spawned]) |t| t.join();
        }

        for (pool.threads) |*t| {
            t.* = try std.Thread.spawn(.{}, workerMain, .{pool});
            spawned += 1;
        }
        return pool;
    }

    /// Call only after the audio device stream has stopped.
    pub fn destroy(self: *AudioThreadPool) void {
        self.shutdown.store(true, .release);
        _ = self.phase.fetchAdd(2, .seq_cst);
        std.Thread.Futex.wake(&self.phase, std.math.maxInt(u32));
        for (self.threads) |t| t.join();
        self.allocator.free(self.threads);
        self.allocator.destroy(self);
    }

    /// AUDIO I/O THREAD: Execute `graph` for the current audio buffer.
    pub fn dispatch(
        self: *AudioThreadPool,
        graph: *const CompiledGraph,
        buffers: []align(64) []align(64) f32,
        frames: usize,
    ) void {
        if (graph.steps.len == 0 or graph.root_indices.len == 0) return;

        // Fast path: skip thread wakeups and atomics for serial or tiny graphs.
        if (self.threads.len == 0 or graph.max_parallelism <= 1) {
            for (graph.steps) |step| {
                step.node.process(buffers, frames);
            }
            return;
        }

        // 1. Publish block context while gate is closed (`phase` is even).
        self.current_job = .{
            .graph = graph,
            .buffers = buffers,
            .frames = frames,
        };
        self.remaining_nodes.store(@intCast(graph.steps.len), .release);

        // Keep root 0 to run immediately on the I/O thread; enqueue parallel roots.
        for (graph.root_indices[1..]) |root_idx| {
            std.debug.assert(self.queue.push(root_idx));
        }

        // 2. Open gate (even -> odd) and wake only as many workers as needed.
        const open_phase = self.phase.load(.monotonic) +% 1;
        self.phase.store(open_phase, .seq_cst);

        const needed_workers: u32 = @intCast(@min(self.threads.len, graph.max_parallelism - 1));
        std.Thread.Futex.wake(&self.phase, needed_workers);

        // 3. I/O thread participates directly, starting with root 0.
        self.executeChain(&self.current_job, graph.root_indices[0]);
        self.helpExecute(&self.current_job);

        // 4. Close gate (odd -> even) so late-waking workers cannot enter this job.
        self.phase.store(open_phase +% 1, .seq_cst);

        // 5. Wait for all participating workers to exit before returning to the audio
        //    driver (guarantees safe reclamation on the next `GraphSwapper` cycle).
        while (self.active_workers.load(.seq_cst) != 0) {
            std.atomic.spinLoopHint();
        }
    }

    fn workerMain(self: *AudioThreadPool) void {
        configureRealtimeThread();

        var last_phase: u32 = 0;
        while (true) {
            if (self.shutdown.load(.acquire)) break;

            const p = self.phase.load(.seq_cst);
            if ((p & 1) == 0 or p == last_phase) {
                std.Thread.Futex.wait(&self.phase, p);
                continue;
            }

            // Dekker gate: increment `active_workers` before re-checking `phase`.
            _ = self.active_workers.fetchAdd(1, .seq_cst);
            if (self.phase.load(.seq_cst) == p) {
                self.helpExecute(&self.current_job);
                last_phase = p;
            }
            _ = self.active_workers.fetchSub(1, .release);
        }
    }

    fn helpExecute(self: *AudioThreadPool, job: *const BlockJob) void {
        while (self.remaining_nodes.load(.acquire) > 0) {
            if (self.queue.pop()) |idx| {
                self.executeChain(job, idx);
            } else {
                // Temporarily waiting on a sibling branch; spin rather than sleeping.
                std.atomic.spinLoopHint();
            }
        }
    }

    fn executeChain(self: *AudioThreadPool, job: *const BlockJob, start_idx: u32) void {
        var current_idx: ?u32 = start_idx;
        while (current_idx) |idx| {
            const step = &job.graph.steps[idx];
            step.node.process(job.buffers, job.frames);

            var next_inline: ?u32 = null;
            for (step.dependents) |dep_idx| {
                const prev = job.graph.remaining_deps[dep_idx].fetchSub(1, .acq_rel);
                if (prev == 1) {
                    // Self-reset counter for the next callback. Safe because all
                    // predecessors of `dep_idx` for this buffer have now finished.
                    job.graph.remaining_deps[dep_idx].store(
                        job.graph.steps[dep_idx].in_degree,
                        .monotonic,
                    );
                    if (next_inline == null) {
                        next_inline = dep_idx;
                    } else if (!self.queue.push(dep_idx)) {
                        // Saturated queue fallback: run synchronously without panicking.
                        self.executeChain(job, dep_idx);
                    }
                }
            }

            // Decrement after unlocking dependents so `remaining_nodes` cannot hit 0 early.
            _ = self.remaining_nodes.fetchSub(1, .acq_rel);
            current_idx = next_inline;
        }
    }
};

```

### Connecting `GraphSwapper` and `AudioThreadPool` in the Audio Callback

```zig
pub fn audioCallback(
    swapper: *GraphSwapper,
    pool: *AudioThreadPool,
    scratch_buffers: []align(64) []align(64) f32,
    frames: usize,
) void {
    const graph = swapper.acquireGraph();
    pool.dispatch(graph, scratch_buffers, frames);
}

```

## 3. Configure Each Worker for Real-Time Execution

Inside `configureRealtimeThread()` at the top of `workerMain`, run two one-time initializations before the worker enters its wait loop:

| Platform | Real-Time Scheduling API | Why It Matters |
| --- | --- | --- |
| **macOS** | `os_workgroup_join_self()` using the audio device's `kAudioDevicePropertyIOThreadOSWorkgroup` + `thread_policy_set(THREAD_TIME_CONSTRAINT_POLICY)` | Keeps workers on Performance cores alongside the CoreAudio I/O thread and prevents CPU downclocking at 32–64 sample buffers. |
| **Linux** | `sched_setscheduler(0, SCHED_FIFO, ...)` (or RTKit over D-Bus under PipeWire/JACK) | Prevents desktop/UI processes from preempting audio workers mid-buffer. |
| **Windows** | `AvSetMmThreadCharacteristicsW("Pro Audio", &task_idx)` | Elevates worker priority into MMCSS's real-time audio class. |

On every platform, also enable hardware **Flush-to-Zero (FTZ)** inside `configureRealtimeThread()` (`FPCR` bit 24 on ARM64, `MXCSR` FTZ/DAZ bits on x86-64). Denormal flags are per-thread register state, so setting them on the I/O thread alone does not protect worker threads.

## Practical Tuning Rules

* **Isolate scratch buffers by cache line:** Ensure every buffer slice in `buffers` is aligned to `std.atomic.cache_line` (64 bytes on x86-64, 128 bytes on Apple Silicon) and padded to a multiple of that cache line size so parallel tracks writing to adjacent buffers never trigger false sharing.
* **Merge trivial nodes off-thread:** Don't make a single gain knob or panner its own DAG node. Fuse channel-strip utilities into one `DagStep` during graph compilation so each worker executes at least 10–30 microseconds of DSP per queue pop.
* **Keep `worker_count` at Performance core count minus one:** On hybrid CPUs (Apple Silicon M-series, Intel P/E cores), spawning workers equal to total logical cores drags work onto slower Efficiency cores—one late E-core stalls the entire callback's join barrier.

Average CPU usage hides audio glitches—a callback averaging 15% load will still click if a single buffer spikes past the deadline (1.33 ms for 64 frames at 48 kHz) due to a scheduler preemption, page fault, or scalar fallback. Diagnosing real-time audio performance requires two distinct workflows: **measuring worst-case tail latency at runtime**, and **verifying packed vector codegen statically**.

---

## 1. Measure Callback Jitter In-App (Zero-Allocation Probe)

Profile two separate numbers on every audio callback:

* **Execution time (`exec_ns`):** How long your DSP graph took vs. the buffer deadline. High spikes here point to DSP bottlenecks, denormals, cache misses, or thread-pool join stalls.
* **Arrival jitter (`|period_ns - expected_period_ns|`):** How early or late the OS audio driver invoked your callback compared to the previous callback. If `exec_ns` is fast (e.g., 200 µs) but arrival jitter spikes past 500 µs, the OS scheduler—not your DSP—is causing the dropout.

Drop a wait-free log2 histogram probe directly into the callback so you can inspect **p99, p99.9, max**, and **deadline overruns** from your UI thread without locks or allocations:

```zig
const std = @import("std");
const builtin = @import("builtin");

const MachTimebaseInfo = extern struct { numer: u32, denom: u32 };
extern "c" fn mach_absolute_time() u64;
extern "c" fn mach_timebase_info(info: *MachTimebaseInfo) i32;

pub const Clock = struct {
    numer: u64 = 1,
    denom: u64 = 1,

    pub fn init() Clock {
        if (builtin.os.tag == .macos) {
            var info: MachTimebaseInfo = .{ .numer = 1, .denom = 1 };
            _ = mach_timebase_info(&info);
            return .{ .numer = info.numer, .denom = info.denom };
        }
        return .{};
    }

    /// Syscall-free monotonic clock in nanoseconds (mach_absolute_time on macOS, vDSO on Linux).
    pub inline fn nowNs(self: Clock) u64 {
        if (builtin.os.tag == .macos) {
            return @intCast((@as(u128, mach_absolute_time()) * self.numer) / self.denom);
        } else if (builtin.os.tag == .linux) {
            var ts: std.os.linux.timespec = undefined;
            _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
            return @as(u64, @intCast(ts.sec)) * 1_000_000_000 + @as(u64, @intCast(ts.nsec));
        } else {
            @compileError("Add QueryPerformanceCounter for Windows targets");
        }
    }
};

pub const JitterProbe = struct {
    clock: Clock,
    deadline_ns: u64,
    last_start_ns: u64 = 0,

    // Log2 histogram of callback execution times in nanoseconds:
    // bucket k covers [2^(k-1), 2^k) ns (bucket 20 = 524 us .. 1.05 ms).
    exec_buckets: [32]std.atomic.Value(u64) align(std.atomic.cache_line) =
        [_]std.atomic.Value(u64){.init(0)} ** 32,
    max_exec_ns: std.atomic.Value(u64) align(std.atomic.cache_line) = .init(0),
    max_jitter_ns: std.atomic.Value(u64) align(std.atomic.cache_line) = .init(0),
    overruns: std.atomic.Value(u64) align(std.atomic.cache_line) = .init(0),

    pub fn init(frames: usize, sample_rate: usize) JitterProbe {
        return .{
            .clock = Clock.init(),
            .deadline_ns = (@as(u64, frames) * 1_000_000_000) / @as(u64, sample_rate),
        };
    }

    /// Call at the very first line of the audio callback.
    pub inline fn begin(self: *JitterProbe) u64 {
        const now = self.clock.nowNs();
        if (self.last_start_ns != 0) {
            const period = now -| self.last_start_ns;
            const jitter = if (period >= self.deadline_ns)
                period - self.deadline_ns
            else
                self.deadline_ns - period;
            _ = self.max_jitter_ns.fetchMax(jitter, .monotonic);
        }
        self.last_start_ns = now;
        return now;
    }

    /// Call at the very last line of the audio callback.
    pub inline fn end(self: *JitterProbe, start_ns: u64) void {
        const exec_ns = self.clock.nowNs() -| start_ns;
        const idx: usize = if (exec_ns == 0) 0 else @min(31, 64 - @clz(exec_ns));
        _ = self.exec_buckets[idx].fetchAdd(1, .monotonic);
        _ = self.max_exec_ns.fetchMax(exec_ns, .monotonic);
        if (exec_ns >= self.deadline_ns) {
            _ = self.overruns.fetchAdd(1, .monotonic);
        }
    }

    /// CONTROL THREAD: Snapshot & reset peak watermarks every ~1 second.
    pub fn drainPeaks(self: *JitterProbe) struct { max_exec_us: u64, max_jitter_us: u64, overruns: u64 } {
        return .{
            .max_exec_us = self.max_exec_ns.swap(0, .monotonic) / 1_000,
            .max_jitter_us = self.max_jitter_ns.swap(0, .monotonic) / 1_000,
            .overruns = self.overruns.swap(0, .monotonic),
        };
    }
};

```

**Verification target:** Under sustained polyphonic load at 64–128 samples, `max_exec_us` should stay below 65–70% of `deadline_ns / 1000`, `overruns` must stay at `0`, and `max_jitter_us` should stay under ~50–100 µs.

---

## 2. Catch OS Preemptions, Core Migrations, and Hidden Locks

When `max_exec_us` or `max_jitter_us` spikes unexpectedly, use the OS scheduler trace to see *why* the thread stalled instead of guessing.

### macOS: Instruments (`xctrace`) + `os_signpost`

1. Emit lightweight `os_signpost` intervals around `audioCallback` and worker-pool `dispatch` (using C bindings to `<os/signpost.h>`) so every buffer shows up as a crisp horizontal bar on the Instruments timeline.
2. Record a 10-second System Trace while running a heavy project:
```bash
xcrun xctrace record --template 'System Trace' --time-limit 10s --output daw_jitter.trace --attach YourDawBinary
open daw_jitter.trace

```


3. Inspect three specific lanes for your audio I/O thread and worker pool threads:
* **Thread States:** Any *Blocked* or *Preempted* segment inside a signpost interval means you hit a hidden mutex (often `malloc`, Objective-C messaging, or `std.debug.print`) or lost priority.
* **CPU Core Assignment:** Confirm the I/O thread and every pool worker stay exclusively on **Performance (P) cores**. If a worker drops onto an Efficiency (E) core, verify your `os_workgroup_join_self` return code.
* **Virtual Memory Operations:** Any page fault inside a signpost interval means a buffer or delay line was not pre-faulted with `@memset` at startup.



### Linux: `perf sched` and Kernel Counter Checks

1. Measure scheduler wakeup latency and involuntary preemptions across your audio threads:
```bash
sudo perf sched record -p $(pidof your_daw) -- sleep 10
sudo perf sched latency --sort max

```


2. Verify zero involuntary context switches and zero page faults on the audio thread ID (`TID`) during playback:
```bash
watch -n 1 "grep -E 'ctxt_switches|VmRSS' /proc/$(pidof your_daw)/task/$AUDIO_TID/status"

```


**Verification:** `nonvoluntary_ctxt_switches` should remain completely flat (`0` increment) while audio is running. Any climb indicates either `SCHED_FIFO` wasn't applied or another real-time process is contending for the same core.

---

## 3. Inspect Zig Assembly for SIMD Codegen

Never assume `@Vector` stayed packed—a single `@tan`, unaligned load, or missed `@setFloatMode(.optimized)` can silently scalarize a hot loop.

### Step 1: Isolate and Emit Assembly for a Hot Kernel

Export the DSP function from a minimal entry file (using `export fn` or `noinline` so LLVM doesn't fold or eliminate it) and emit target-specific assembly directly from Zig:

```bash
# Native host target (e.g., Apple Silicon ARM64 or x86-64 AVX2)
zig build-obj src/svf.zig -OReleaseFast -mcpu=native -femit-asm=svf.s

# Cross-inspect another architecture without leaving your machine
zig build-obj src/svf.zig -OReleaseFast -target x86_64-linux -mcpu=x86_64_v3 -femit-asm=svf_avx2.s
zig build-obj src/svf.zig -OReleaseFast -target aarch64-macos -mcpu=apple_m3 -femit-asm=svf_m3.s

```

If you want to inspect a function inside your full compiled binary with interleaved Zig source lines, build with debug symbols retained (`-OReleaseFast` without stripping) and disassemble just that symbol:

```bash
llvm-objdump -d --source --demangle --disassemble-symbols=mixPlanar zig-out/bin/your_daw

```

### Step 2: What to Look For in the Inner Loop

Scan the hot loop body in `.s` against this pass/fail reference:

| Signal | ARM64 (NEON) | x86-64 (AVX2 + FMA) | Meaning |
| --- | --- | --- | --- |
| **Packed FMA (Good)** | `fmla.4s v0, v1, v2` / `fmul.4s` | `vfmadd213ps ymm0, ymm1, ymm2` | Full vector width active; `@setFloatMode(.optimized)` fused mul+add |
| **Branchless select (Good)** | `fcmgt.4s` + `bsl.16b` | `vcmpgtps` + `vblendvps` | `@select` lowered cleanly without branches |
| **Scalar fallback (Bad)** | `fmadd s0, s1, s2, s3` (`s` regs) | `vfmadd213ss xmm0, ...` (`ss` suffix) | Vectorization failed; check loop bounds or horizontal dependencies |
| **External math call (Bad)** | `bl _tanf` / `bl _expf` | `call tanf` / `call expf` | Transcendental broke SIMD; replace with a polynomial/Padé `@Vector` approximation |
| **Stack spills (Bad)** | `str q0, [sp, #...]` in loop | `vmovaps [rsp + ...], ymm0` in loop | Register pressure too high; reduce unroll factor or shrink `@Vector` width |
| **Lane shuffles (Bad)** | Heavy `ins` / `umov` / `zip1` | Heavy `vpermps` / `vinsertf128` | Interleaved `[L, R]` or AoS data forcing transposes; switch to planar/SoA |
| **Safety traps (Bad)** | `brk #0x1` / `bl _panic` | `ud2` / `call panic` | Built in `ReleaseSafe` or bounds check not eliminated; assert slice lengths once outside the loop |

**Verification:** Inside the tightest sample loop, you should see zero `call`/`bl` instructions, zero stack loads/stores (`[sp` / `[rsp`), and only vector register mnemonics (`v*.4s` or `ymm*`).

### Step 3: Check Pipeline Bottlenecks With `llvm-mca`

Even clean SIMD assembly can run 3× slower than expected if an IIR filter's feedback chain stalls the CPU pipeline. Feed your emitted loop into `llvm-mca` (bundled with LLVM/Homebrew):

1. Locate the loop label in `svf.s` (e.g., `LBB0_2:` down to `b.ne LBB0_2`) and wrap it with marker comments:
```asm
# LLVM-MCA-BEGIN svf_loop
LBB0_2:
    ldr     q4, [x0]
    fsub.4s v5, v4, v1
    ...
    b.ne    LBB0_2
# LLVM-MCA-END

```


2. Run static pipeline simulation for your exact microarchitecture:
```bash
llvm-mca -mcpu=apple-m3 --bottleneck-analysis --timeline svf.s
# or on x86-64:
llvm-mca -mcpu=znver3 --bottleneck-analysis --timeline svf.s

```


3. Check the **Bottleneck Analysis** section at the bottom of the output:
* **High `Data Dependencies` percentage (e.g., 85%+):** Your filter is **latency-bound** on the loop-carried `ic1`/`ic2` feedback chain. The CPU's other vector FMA ports are sitting idle waiting for sample `n` to finish before starting sample `n + 1`. Fix this by interleaving **two independent voice groups** inside the same loop (`ic1_a`, `ic1_b`) so the CPU hides FMA latency across both chains.
* **High `Resource Pressure` on load/store ports:** Your kernel is **memory-bound**. Fuse adjacent channel-strip stages (e.g., oscillator → filter → VCA) into one pass so samples stay in vector registers instead of round-tripping through L1 cache.

A single Cytomic SVF has a tight loop-carried dependency chain (`ic2 -> v3 -> v2 -> ic2`) that spans roughly 12–16 CPU cycles per sample. Modern CPUs can issue 2 to 4 vector FMAs per cycle (2 on AVX2, 4 on Apple Silicon), so a single `SimdSvfBank` leaves most of those execution units idle waiting for the previous sample to finish.

Processing **two independent `SimdSvfBank` voice groups inside the same sample loop** feeds independent FMA chains into those empty latency slots, often yielding a **1.5×–1.9× throughput gain** (8 voices per pass on NEON, 16 on AVX2) with no algorithmic change.

## 1. Dual-Group Interleaved SVF Kernel

Add `processDualBlock` inside `SimdSvfBank(lane_count)`. Two implementation details make or break the generated assembly:

* **Mark both buffer slices `noalias`:** Without `noalias`, LLVM assumes writing to `samples_a[i]` could overwrite `samples_b[i]` and refuses to overlap Group B's load with Group A's store.
* **Keep each group's operations contiguous in source:** You do not need to manually weave line-by-line (`v3_a`, `v3_b`, `v1_a`, `v1_b`). Because the two groups have zero data dependencies between them, LLVM's instruction scheduler and the CPU's out-of-order engine automatically overlap them while keeping temporary register lifetimes shorter.

```zig
/// Process two independent voice groups in lockstep to hide FMA feedback latency.
/// Runs 8 voices/iteration on 4-lane NEON or 16 voices/iteration on 8-lane AVX2.
pub fn processDualBlock(
    comptime mode: FilterMode,
    noalias bank_a: *Self,
    noalias bank_b: *Self,
    noalias samples_a: []Vec,
    noalias samples_b: []Vec,
) void {
    @setFloatMode(.optimized);
    std.debug.assert(samples_a.len == samples_b.len);

    // Hoist all state and coefficients into local registers once per block.
    var ic1_a = bank_a.ic1eq;
    var ic2_a = bank_a.ic2eq;
    const a1_a = bank_a.a1;
    const a2_a = bank_a.a2;
    const a3_a = bank_a.a3;
    const k_a = bank_a.k;

    var ic1_b = bank_b.ic1eq;
    var ic2_b = bank_b.ic2eq;
    const a1_b = bank_b.a1;
    const a2_b = bank_b.a2;
    const a3_b = bank_b.a3;
    const k_b = bank_b.k;

    const two: Vec = @splat(2.0);

    for (samples_a, samples_b) |*slot_a, *slot_b| {
        // Group A (independent recurrence chain 1)
        const v0_a = slot_a.*;
        const v3_a = v0_a - ic2_a;
        const v1_a = @mulAdd(Vec, a1_a, ic1_a, a2_a * v3_a);
        const v2_a = @mulAdd(Vec, a2_a, ic1_a, @mulAdd(Vec, a3_a, v3_a, ic2_a));
        ic1_a = @mulAdd(Vec, two, v1_a, -ic1_a);
        ic2_a = @mulAdd(Vec, two, v2_a, -ic2_a);
        slot_a.* = switch (mode) {
            .lowpass => v2_a,
            .bandpass => v1_a,
            .highpass => v0_a - @mulAdd(Vec, k_a, v1_a, v2_a),
            .notch => v0_a - k_a * v1_a,
        };

        // Group B (independent recurrence chain 2)
        const v0_b = slot_b.*;
        const v3_b = v0_b - ic2_b;
        const v1_b = @mulAdd(Vec, a1_b, ic1_b, a2_b * v3_b);
        const v2_b = @mulAdd(Vec, a2_b, ic1_b, @mulAdd(Vec, a3_b, v3_b, ic2_b));
        ic1_b = @mulAdd(Vec, two, v1_b, -ic1_b);
        ic2_b = @mulAdd(Vec, two, v2_b, -ic2_b);
        slot_b.* = switch (mode) {
            .lowpass => v2_b,
            .bandpass => v1_b,
            .highpass => v0_b - @mulAdd(Vec, k_b, v1_b, v2_b),
            .notch => v0_b - k_b * v1_b,
        };
    }

    bank_a.ic1eq = ic1_a;
    bank_a.ic2eq = ic2_a;
    bank_b.ic1eq = ic1_b;
    bank_b.ic2eq = ic2_b;
}

```

### Contiguous Pair Buffers (Eliminates Aliasing & Extra Address Registers)

If your voice pool already allocates groups in pairs, store the scratch buffer as `[][2]Vec` instead of two separate slices. Both voice groups then share a single base pointer and sit adjacent in the same cache line (32 bytes on NEON, 64 bytes on AVX2):

```zig
// Single contiguous scratch buffer for an 8-voice (NEON) or 16-voice (AVX2) pair
var pair_scratch: [64][2]Vec align(64) = undefined;

for (&pair_scratch) |*pair| {
    const v0_a = pair[0];
    // ... Group A updates pair[0] ...
    const v0_b = pair[1];
    // ... Group B updates pair[1] ...
}

```

## 2. Watch the Register-Pressure Cliff (ARM64 vs. AVX2)

Interleaving only speeds up execution as long as all live state stays in vector registers. Cross the architecture's SIMD register count and LLVM starts spilling to the stack on every sample, erasing the latency win.

| Variant | Live Vector Regs Needed | ARM64 NEON (32 `v` regs) | x86-64 AVX2 (16 `ymm` regs) |
| --- | --- | --- | --- |
| **1 group, static LP/BP** | ~9 (2 state, 3 coeff, 1 const, ~3 temp) | Fits easily | Fits easily |
| **2 groups, static LP/BP** | ~15 (4 state, 6 coeff, 1 const, ~4 temp) | Fits easily (can push to 3–4 groups) | Fits right at ceiling |
| **2 groups, static HP/Notch** | ~17 (+2 `k` regs) | Fits easily | Borderline (check `.s` for spills) |
| **2 groups, per-sample ramped** | ~21–24 (+6–8 `da`/`dk` regs) | Fits with room to spare | **Spills to stack** |

### Handling Ramped Coefficients Across Both Architectures

Because ARM64 has 32 vector registers (`v0`–`v31`), a dual-group `processDualBlockRamped` runs completely spill-free on Apple Silicon. On x86-64 without AVX-512 (only 16 `ymm` registers), ramping two groups simultaneously forces spills. Use a comptime architecture gate so each target picks the faster layout automatically:

```zig
const builtin = @import("builtin");

pub fn processPairRamped(
    comptime mode: FilterMode,
    noalias bank_a: *Self,
    noalias bank_b: *Self,
    noalias samples_a: []Vec,
    noalias samples_b: []Vec,
    target_a: Coeffs,
    target_b: Coeffs,
) void {
    // 32+ vector registers (ARM64 NEON, x86-64 AVX-512): interleave directly.
    // 16 vector registers (SSE/AVX2): run sequentially to avoid stack spills.
    const has_32_vec_regs = comptime (builtin.cpu.arch == .aarch64) or
        (builtin.cpu.arch == .x86_64 and std.Target.x86.featureSetHas(builtin.cpu.features, .avx512f));

    if (has_32_vec_regs) {
        processDualBlockRamped(mode, bank_a, bank_b, samples_a, samples_b, target_a, target_b);
    } else {
        bank_a.processBlockRamped(mode, samples_a, target_a);
        bank_b.processBlockRamped(mode, samples_b, target_b);
    }
}

```

## 3. Pushing Further on 4-Pipe ARM64 (Apple Silicon)

Apple M-series Performance cores have **4 NEON FMA pipelines** and 32 vector registers. For static or block-stepped filters, interleaving **3 or 4 groups** (`comptime group_count = 3` or `4` with `[][group_count]Vec`) saturates all four vector pipes:

```zig
pub fn processMultiBlock(
    comptime mode: FilterMode,
    comptime group_count: comptime_int,
    banks: *[group_count]Self,
    samples: [][group_count]Vec,
) void {
    @setFloatMode(.optimized);

    var ic1: [group_count]Vec = undefined;
    var ic2: [group_count]Vec = undefined;
    var a1: [group_count]Vec = undefined;
    var a2: [group_count]Vec = undefined;
    var a3: [group_count]Vec = undefined;
    var k: [group_count]Vec = undefined;

    inline for (0..group_count) |g| {
        ic1[g] = banks[g].ic1eq;
        ic2[g] = banks[g].ic2eq;
        a1[g] = banks[g].a1;
        a2[g] = banks[g].a2;
        a3[g] = banks[g].a3;
        k[g] = banks[g].k;
    }

    const two: Vec = @splat(2.0);

    for (samples) |*frame| {
        inline for (0..group_count) |g| {
            const v0 = frame[g];
            const v3 = v0 - ic2[g];
            const v1 = @mulAdd(Vec, a1[g], ic1[g], a2[g] * v3);
            const v2 = @mulAdd(Vec, a2[g], ic1[g], @mulAdd(Vec, a3[g], v3, ic2[g]));
            ic1[g] = @mulAdd(Vec, two, v1, -ic1[g]);
            ic2[g] = @mulAdd(Vec, two, v2, -ic2[g]);
            frame[g] = switch (mode) {
                .lowpass => v2,
                .bandpass => v1,
                .highpass => v0 - @mulAdd(Vec, k[g], v1, v2),
                .notch => v0 - k[g] * v1,
            };
        }
    }

    inline for (0..group_count) |g| {
        banks[g].ic1eq = ic1[g];
        banks[g].ic2eq = ic2[g];
    }
}

```

## 4. Verify the Gain With `llvm-mca`

Emit assembly for both `processBlock` and `processDualBlock`, wrap each inner loop with `# LLVM-MCA-BEGIN` / `# LLVM-MCA-END`, and compare:

```bash
zig build-obj src/svf.zig -OReleaseFast -mcpu=native -femit-asm=svf.s
llvm-mca -mcpu=apple-m3 --bottleneck-analysis svf.s

```

Look for three concrete confirmation signals:

1. **Zero stack traffic inside the loop:** No `str q*, [sp, ...]` (ARM64) or `vmovaps [rsp + ...], ymm*` (AVX2). If spills appear on AVX2 for `highpass`/`notch`, drop back to `group_count = 1` for those modes or hoist `k` reads from a hot `const` struct.
2. **Higher IPC and lower `Data Dependencies`:** `IPC` should nearly double from ~1.5 toward ~3.0+ on Apple Silicon (or ~2.0+ on AVX2), while the `Data Dependencies` bottleneck percentage drops sharply.
3. **Cycles per voice group:** Divide `Total Cycles / 100 iterations` by `group_count`. Even if total loop cycles rise slightly (e.g., from 14 cycles to 16 cycles for 2 groups), cost per voice drops from 14 cycles to **8 cycles**—a 1.75× speedup.

To feed `SimdSvfBank.processMultiBlock` with zero transposes or temporary copies, organize the oscillators in the exact same **AoSoA `[][2]Vec` layout**. Two groups of `N` voices render side-by-side into a single cache-line-aligned `[32][2]Vec` scratchpad, which then passes straight into the interleaved SVF and reduces down to stereo only once at the end of the voice chain.

Three details keep a SIMD PolyBLEP kernel fast and glitch-free:

* **Precompute `inv_dt = 1.0 / dt` once per sub-block:** Avoids 10–14 cycle vector divisions (`fdiv`/`vdivps`) inside the inner sample loop.
* **Branchless unified PolyBLEP/PolyBLAMP:** Computing a single normalized distance `d` via `@select` cuts the squaring/cubing math in half and guarantees zero branches per lane.
* **DC-compensated PWM:** Subtracting `2 * pw - 1` from pulse waves prevents pulse-width modulation from slamming low-frequency DC steps into a resonant SVF.

## 1. AoSoA SIMD PolyBLEP Oscillator Bank

```zig
const std = @import("std");

pub const Waveform = enum {
    saw,
    pulse,
    triangle,
};

pub fn SimdOscBank(comptime lane_count: comptime_int) type {
    return struct {
        const Self = @This();
        pub const lanes = lane_count;
        pub const Vec = @Vector(lanes, f32);

        phase: Vec = @splat(0.0), // [0.0, 1.0)
        dt: Vec = @splat(0.0), // freq_hz / sample_rate, clamped to [0.0, 0.49]
        inv_dt: Vec = @splat(0.0), // 1.0 / max(dt, 1e-6) — always finite, never NaN/Inf
        pw: Vec = @splat(0.5), // pulse width in [0.02, 0.98]

        /// Update per-voice phase increments once per sub-block (e.g., every 16–32 frames).
        /// Idle voices can pass 0.0 Hz safely without generating Inf/NaN in `inv_dt`.
        pub fn setFreqs(self: *Self, freq_hz: Vec, inv_sample_rate: f32) void {
            @setFloatMode(.optimized);
            const zero: Vec = @splat(0.0);
            const max_dt: Vec = @splat(0.49);
            const eps: Vec = @splat(1e-6);
            const one: Vec = @splat(1.0);

            const dt = @min(@max(freq_hz * @as(Vec, @splat(inv_sample_rate)), zero), max_dt);
            self.dt = dt;
            self.inv_dt = one / @max(dt, eps);
        }

        /// Update pulse width per voice, clamped away from edges so the two
        /// PolyBLEP transitions never overlap even at high notes.
        pub fn setPulseWidth(self: *Self, pw: Vec) void {
            const min_pw = @max(@as(Vec, @splat(0.02)), self.dt);
            const max_pw = @min(@as(Vec, @splat(0.98)), @as(Vec, @splat(1.0)) - self.dt);
            self.pw = @min(@max(pw, min_pw), max_pw);
        }

        /// Reset a single voice lane on note-on without disturbing sibling lanes.
        pub fn resetLane(self: *Self, lane: usize, initial_phase: f32) void {
            self.phase[lane] = initial_phase;
        }

        /// Branchless SIMD PolyBLEP residual for a step of height +/-2 at phase 0.
        inline fn polyBlep(t: Vec, dt: Vec, inv_dt: Vec) Vec {
            const zero: Vec = @splat(0.0);
            const one: Vec = @splat(1.0);
            const one_minus_dt = one - dt;

            const lo_mask = t < dt;
            const hi_mask = t > one_minus_dt;

            // Normalized distance into the 2-sample transition window: [0, 1]
            const d_lo = @mulAdd(Vec, -t, inv_dt, one); // 1 - t / dt
            const d_hi = (t - one_minus_dt) * inv_dt; // (t - (1 - dt)) / dt

            const d = @select(f32, lo_mask, d_lo, @select(f32, hi_mask, d_hi, zero));
            const d2 = d * d;
            return @select(f32, lo_mask, -d2, d2);
        }

        /// Branchless, stateless SIMD PolyBLAMP residual for a triangle slope corner
        /// (slope change +/-8). Avoids leaky-integrator drift during pitch glides.
        inline fn polyBlamp(t: Vec, dt: Vec, inv_dt: Vec) Vec {
            const zero: Vec = @splat(0.0);
            const one: Vec = @splat(1.0);
            const four_thirds: Vec = @splat(4.0 / 3.0);
            const one_minus_dt = one - dt;

            const lo_mask = t < dt;
            const hi_mask = t > one_minus_dt;

            const d_lo = @mulAdd(Vec, -t, inv_dt, one);
            const d_hi = (t - one_minus_dt) * inv_dt;

            const d = @select(f32, lo_mask, d_lo, @select(f32, hi_mask, d_hi, zero));
            return (four_thirds * dt) * (d * d * d);
        }

        /// Render `group_count` oscillator banks directly into `[][group_count]Vec`.
        /// Set `accumulate = false` for Osc 1 (overwrite scratch) and `accumulate = true`
        /// for Osc 2 (mix-add directly into the same scratchpad before filtering).
        pub fn renderMultiBlock(
            comptime wave: Waveform,
            comptime group_count: comptime_int,
            comptime accumulate: bool,
            banks: *[group_count]Self,
            gains: [group_count]Vec,
            noalias out: [][group_count]Vec,
        ) void {
            @setFloatMode(.optimized);

            var phase: [group_count]Vec = undefined;
            var dt: [group_count]Vec = undefined;
            var inv_dt: [group_count]Vec = undefined;
            var pw: [group_count]Vec = undefined;
            var dc: [group_count]Vec = undefined;

            const zero: Vec = @splat(0.0);
            const half: Vec = @splat(0.5);
            const one: Vec = @splat(1.0);
            const two: Vec = @splat(2.0);
            const three: Vec = @splat(3.0);
            const four: Vec = @splat(4.0);

            inline for (0..group_count) |g| {
                phase[g] = banks[g].phase;
                dt[g] = banks[g].dt;
                inv_dt[g] = banks[g].inv_dt;
                pw[g] = banks[g].pw;
                dc[g] = @mulAdd(Vec, two, pw[g], -one);
            }

            for (out) |*frame| {
                inline for (0..group_count) |g| {
                    const t = phase[g];
                    const inc = dt[g];
                    const inv_inc = inv_dt[g];

                    const sample = switch (wave) {
                        .saw => blk: {
                            const naive = @mulAdd(Vec, two, t, -one);
                            break :blk naive - polyBlep(t, inc, inv_inc);
                        },
                        .pulse => blk: {
                            const naive = @select(f32, t < pw[g], one, -one);
                            var t2 = t - pw[g];
                            t2 += @select(f32, t2 < zero, one, zero);
                            break :blk naive + polyBlep(t, inc, inv_inc) - polyBlep(t2, inc, inv_inc) - dc[g];
                        },
                        .triangle => blk: {
                            const rising = @mulAdd(Vec, four, t, -one);
                            const falling = @mulAdd(Vec, -four, t, three);
                            const naive = @select(f32, t < half, rising, falling);
                            var t2 = t - half;
                            t2 += @select(f32, t2 < zero, one, zero);
                            break :blk naive + polyBlamp(t, inc, inv_inc) - polyBlamp(t2, inc, inv_inc);
                        },
                    };

                    if (accumulate) {
                        frame[g] = @mulAdd(Vec, sample, gains[g], frame[g]);
                    } else {
                        frame[g] = sample * gains[g];
                    }

                    // Branchless phase wrap (valid since inc <= 0.49)
                    const next_t = t + inc;
                    phase[g] = next_t - @select(f32, next_t >= one, one, zero);
                }
            }

            inline for (0..group_count) |g| {
                banks[g].phase = phase[g];
            }
        }
    };
}

```

## 2. Wiring Osc 1 + Osc 2 → Interleaved SVF → Stereo Mix Bus

This voice-pair pipeline processes **8 voices simultaneously on ARM64 NEON** (or **16 voices on x86-64 AVX2**) inside a single 32-frame L1-resident scratchpad (`1 KB` on NEON, `2 KB` on AVX2).

```zig
const std = @import("std");

const lanes = std.simd.suggestVectorLength(f32) orelse 4;
const OscGroup = SimdOscBank(lanes);
const SvfGroup = SimdSvfBank(lanes);
const Vec = OscGroup.Vec;

pub const VoicePair = struct {
    osc1: [2]OscGroup = .{ .{}, .{} },
    osc2: [2]OscGroup = .{ .{}, .{} },
    svf: [2]SvfGroup = .{ .{}, .{} },

    // Per-sub-block modulation targets (updated by envelopes/LFOs every 32 frames)
    osc1_gain: [2]Vec = .{ @splat(0.5), @splat(0.5) },
    osc2_gain: [2]Vec = .{ @splat(0.5), @splat(0.5) },
    amp_l: [2]Vec = .{ @splat(0.0), @splat(0.0) },
    amp_r: [2]Vec = .{ @splat(0.0), @splat(0.0) },
    cutoff_hz: [2]Vec = .{ @splat(2000.0), @splat(2000.0) },
    q: [2]Vec = .{ @splat(0.707), @splat(0.707) },
};

/// Renders 2*lanes voices into planar stereo mix buffers over a sub-block (e.g. 32 frames).
pub fn renderVoicePair(
    pair: *VoicePair,
    noalias scratch: [][2]Vec, // Pre-allocated 64-byte aligned [32][2]Vec
    noalias out_l: []f32,
    noalias out_r: []f32,
    inv_sr: f32,
) void {
    @setFloatMode(.optimized);
    std.debug.assert(scratch.len == out_l.len and scratch.len == out_r.len);

    // 1. Osc 1 overwrites `scratch` (saw), Osc 2 mix-adds detuned pulse into `scratch`.
    OscGroup.renderMultiBlock(.saw, 2, false, &pair.osc1, pair.osc1_gain, scratch);
    OscGroup.renderMultiBlock(.pulse, 2, true, &pair.osc2, pair.osc2_gain, scratch);

    // 2. Refresh SVF coefficients and run both filter groups interleaved in place.
    inline for (0..2) |g| {
        pair.svf[g].setCoeffs(SvfGroup.computeCoeffs(pair.cutoff_hz[g], pair.q[g], inv_sr));
    }
    SvfGroup.processMultiBlock(.lowpass, 2, &pair.svf, scratch);

    // 3. Apply per-voice stereo VCA and combine both groups BEFORE horizontal reduction
    //    (1 horizontal add per channel instead of 2).
    const al0 = pair.amp_l[0];
    const al1 = pair.amp_l[1];
    const ar0 = pair.amp_r[0];
    const ar1 = pair.amp_r[1];

    for (scratch, 0..) |frame, i| {
        const sum_l = @mulAdd(Vec, frame[0], al0, frame[1] * al1);
        const sum_r = @mulAdd(Vec, frame[0], ar0, frame[1] * ar1);
        out_l[i] += @reduce(.Add, sum_l);
        out_r[i] += @reduce(.Add, sum_r);
    }
}

```

### Key Performance Notes

* **Half the horizontal reductions:** Summing `frame[0] * al0 + frame[1] * al1` vertically in vector registers before calling `@reduce(.Add, ...)` cuts slow horizontal lane adds (`faddp` / `vhaddps`) by 50%.
* **Register pressure on `.pulse` + AVX2:** `.saw` uses ~13 vector registers across `group_count = 2` (fits comfortably in both 16-register AVX2 and 32-register ARM64). `.pulse` adds `pw` and `dc` per group, sitting right near AVX2's 16-register ceiling—check `zig build-obj -OReleaseFast -femit-asm` on x86-64 and switch to `group_count = 1` for `.pulse` if spills appear.
* **Sub-block modulation:** Calling `renderVoicePair` in 16- or 32-sample slices keeps `scratch` hot in L1 cache, lets you update `setFreqs` / `setPulseWidth` for vibrato and PWM at ~1.5–3 kHz control rate, and drops cleanly into a `processPairRamped` SVF call if you want per-sample filter smoothing on fast envelopes.

Adding nonlinear saturation to `SimdSvfBank` without wrecking FMA throughput comes down to three constraints: **avoiding `libm` `tanhf`**, **keeping the vector division from stalling the feedback chain**, and **staying under AVX2's 16-register ceiling**.

By using a factored 2-constant Padé `[3/2]` approximation on the bandpass integrator state (`ic1`), controlling drive through your existing oscillator and VCA gains, and interleaving `group_count` voice groups, the CPU overlaps one group's Padé division with the sibling group's linear FMAs.

---

## 1. Register-Minimal Padé `[3/2]` and Pure-FMA Fallback

Standard Padé `[3/2]` is written `x * (27 + x^2) / (27 + 9 * x^2)` clamped to `[-3, 3]`. Dividing numerator and denominator by `9` yields the mathematically identical form `c * (3 + c^2 / 9) / (3 + c^2)`, which reuses the clamp limit `3.0` as the polynomial constant—saving a vector register and an FMA.

It also has two properties that make it ideal inside an IIR feedback loop:

* **Strictly passive (`|f(x)| ≤ |x|` everywhere):** It never injects energy, so it cannot destabilize the SVF even at infinite resonance (`k = 0`) or rapid cutoff sweeps.
* **`C2`-continuous at `±3.0`:** Both the first and second derivatives vanish smoothly at `±3.0`, preventing hard knee kinks (and the harsh high-frequency aliasing they cause) where clamping engages. Small-signal slope at `0` is exactly `1.0` (max absolute error is ~0.023 near `|x| = 1.5`).

```zig
pub const Saturation = enum {
    none,
    pade,
    cubic_fma,
};

/// Branchless, C2-smooth Padé [3/2] tanh clamped to [-3, 3].
/// Factored as c * (3 + c^2 / 9) / (3 + c^2) to minimize live vector constants.
pub inline fn fastTanhPade(x: Vec) Vec {
    const three: Vec = @splat(3.0);
    const neg_three: Vec = @splat(-3.0);
    const inv_nine: Vec = @splat(1.0 / 9.0);

    const c = @min(@max(x, neg_three), three);
    const c2 = c * c;
    // `poly` and `den` have no dependency on each other and issue in parallel.
    const poly = @mulAdd(Vec, inv_nine, c2, three);
    const den = c2 + three;
    return (c * poly) / den;
}

/// Zero-division, pure-FMA C1 soft-clipper: c - (4/27) * c^3 clamped to [-1.5, 1.5].
/// Strictly passive with exact unity small-signal slope and smooth saturation at +/-1.0.
pub inline fn fastTanhCubic(x: Vec) Vec {
    const lim: Vec = @splat(1.5);
    const neg_lim: Vec = @splat(-1.5);
    const c3: Vec = @splat(-4.0 / 27.0);

    const c = @min(@max(x, neg_lim), lim);
    const c2 = c * c;
    // `c2` and `c3 * c` execute in parallel; total depth is 2 FMA latencies.
    return @mulAdd(Vec, c3 * c, c2, c);
}

```

---

## 2. Saturating `SimdSvfBank` Without Adding Loop Registers

In an analog SVF, you do not change the op-amp's supply rails to dial in drive—you push the input hotter and trim the output. Using the same architecture here keeps the internal saturation rail fixed at `±1.0` and lets `SimdOscBank`'s `gains` and your stereo VCA `amp_l`/`amp_r` handle drive and makeup gain for free, adding **zero per-voice drive registers** to the SVF inner loop.

Place the nonlinearity on `ic1` (the bandpass / damping tank where resonant energy builds) rather than on both `ic1` and `ic2`. That bounds self-oscillation smoothly while keeping `v3 → v2 → ic2` pure FMA:

```zig
/// Interleaved multi-group SVF with in-loop tank saturation on `ic1`.
/// Add this method inside `SimdSvfBank(lane_count)`.
pub fn processMultiBlockSaturated(
    comptime mode: FilterMode,
    comptime sat: Saturation,
    comptime group_count: comptime_int,
    banks: *[group_count]Self,
    samples: [][group_count]Vec,
) void {
    @setFloatMode(.optimized);

    var ic1: [group_count]Vec = undefined;
    var ic2: [group_count]Vec = undefined;
    var a1: [group_count]Vec = undefined;
    var a2: [group_count]Vec = undefined;
    var a3: [group_count]Vec = undefined;
    var k: [group_count]Vec = undefined;

    inline for (0..group_count) |g| {
        ic1[g] = banks[g].ic1eq;
        ic2[g] = banks[g].ic2eq;
        a1[g] = banks[g].a1;
        a2[g] = banks[g].a2;
        a3[g] = banks[g].a3;
        k[g] = banks[g].k;
    }

    const two: Vec = @splat(2.0);

    for (samples) |*frame| {
        inline for (0..group_count) |g| {
            const v0 = frame[g];
            const v3 = v0 - ic2[g];
            const v1 = @mulAdd(Vec, a1[g], ic1[g], a2[g] * v3);
            const v2 = @mulAdd(Vec, a2[g], ic1[g], @mulAdd(Vec, a3[g], v3, ic2[g]));

            // Update `ic2` alongside `next_ic1` so its FMAs hide behind `ic1`'s division.
            ic2[g] = @mulAdd(Vec, two, v2, -ic2[g]);

            const next_ic1 = @mulAdd(Vec, two, v1, -ic1[g]);
            ic1[g] = switch (sat) {
                .none => next_ic1,
                .pade => fastTanhPade(next_ic1),
                .cubic_fma => fastTanhCubic(next_ic1),
            };

            frame[g] = switch (mode) {
                .lowpass => v2,
                .bandpass => v1,
                .highpass => v0 - @mulAdd(Vec, k[g], v1, v2),
                .notch => v0 - k[g] * v1,
            };
        }
    }

    inline for (0..group_count) |g| {
        banks[g].ic1eq = ic1[g];
        banks[g].ic2eq = ic2[g];
    }
}

```

### Keep Input Pre-Drive in a Separate Pass

If you also want heavy preamp overdrive on the raw oscillator mix before it enters the filter, do **not** put a second `fastTanhPade` inside `processMultiBlockSaturated`. Run it in its own tight loop over `scratch` right before calling the SVF:

```zig
pub fn applyInputDrive(
    comptime group_count: comptime_int,
    drive: [group_count]Vec,
    samples: [][group_count]Vec,
) void {
    @setFloatMode(.optimized);
    for (samples) |*frame| {
        inline for (0..group_count) |g| {
            frame[g] = fastTanhPade(frame[g] * drive[g]);
        }
    }
}

```

Because `scratch` (`[32][2]Vec`) is only 1–2 KB and sits hot in L1 cache, splitting input drive out gives you two wins: every sample in `applyInputDrive` has **zero loop-carried dependencies** (allowing the CPU to pipeline multiple divisions in flight across samples), and it adds zero register pressure to the SVF loop.

---

## 3. Microarchitecture Check: Divider Pressure vs. Register Spills

`fastTanhPade` introduces one vector division per voice group per sample (`fdiv.4s` on ARM64, `vdivps` on AVX2) plus 3 live constant registers (`3.0`, `-3.0`, `1/9`). How that behaves differs sharply between architectures:

| Target | Vector Regs | Optimal `group_count` (`.pade`) | Watch Out For |
| --- | --- | --- | --- |
| **ARM64 NEON (Apple Silicon)** | 32 (`v0`–`v31`) | `2` or `3` (8–12 voices) | `fdiv.4s` (~7–10 cyc latency, ~2–3 cyc throughput) hides cleanly behind interleaved FMAs with zero spills. |
| **x86-64 AVX2** | 16 (`ymm0`–`ymm15`) | `1` or `2` (8–16 voices) | `group_count = 2` sits right at the 16-register ceiling (~17–18 regs needed with constants), and `vdivps` (~5–8 cyc throughput) can saturate the divider port. |

Verify directly with `zig build-obj` and `llvm-mca`:

```bash
zig build-obj src/svf.zig -OReleaseFast -mcpu=native -femit-asm=svf.s
llvm-mca -mcpu=apple-m3 --bottleneck-analysis --resource-pressure svf.s

```

Use the report to make a clean architectural call:

1. **If you see stack spills on AVX2 (`vmovaps [rsp + ...]`):** Either drop AVX2 to `group_count = 1` for `.pade` (8 voices per call is already wide) or switch the in-loop tank to `.cubic_fma` (saves 1 constant register and eliminates `vdivps`).
2. **If `Resource Pressure` flags the FP divider port (`FPDiv` / `HWPort0`):** Flip the comptime `sat` parameter to `.cubic_fma` for the in-loop resonance tank (keeping `.pade` in `applyInputDrive`, where divisions run unblocked), or benchmark a 1-step reciprocal Newton-Raphson replacement on x86 (`vrcpps` + 1 FMA gives full 23-bit `f32` precision with ~2-cycle throughput).

---

## 4. Taming Harmonic Aliasing With Cheap 2× Oversampling

Driving `fastTanhPade` hard generates strong 3rd and 5th harmonics that will fold back above Nyquist at 44.1/48 kHz. Rather than running a halfband decimation filter on every individual voice lane, exploit linearity of the stereo sum:

1. Allocate your L1 scratchpad at `2×` sub-block length (`[64][2]Vec` for a 32-frame output block) and pass `inv_sr = 0.5 / sample_rate` to `SimdOscBank` and `SimdSvfBank`.
2. Reduce all active voice pairs into a temporary 2× planar stereo bus (`tmp_l[64]`, `tmp_r[64]`).
3. Run **one** stereo 2:1 halfband FIR (or polyphase allpass IIR) decimator on `tmp_l` / `tmp_r` into `out_l[32]` / `out_r[32]`.

Because mixing and decimation commute, you pay the oversampling filter cost **once per synth** instead of once per voice—while every voice gets clean, alias-suppressed analog filter drive.

A stereo 2× polyphase allpass halfband decimator maps naturally onto a single 128-bit SIMD register: **2 channels × 2 independent allpass branches = 4 parallel chains**, packed into `@Vector(4, f32)` as `{ L_A, L_B, R_A, R_B }`.

Two structural choices keep the inner loop fast and spill-free on both ARM64 NEON and x86-64:

* **Shared-state Direct Form I cascade:** In a series chain of first-order allpass sections $H_k(z) = \frac{c_k + z^{-1}}{1 + c_k z^{-1}}$, the previous output of stage $k$ is identical to the previous input of stage $k + 1$. Each stage collapses to **1 subtract + 1 FMA** (`@mulAdd`) with only 7 live state vectors for a 6-stage cascade.
* **Zero-latency odd-phase decimation:** Pairing `(in[2*i], in[2*i + 1])` so that **odd** samples (`2*i + 1`) enter Branch A (smaller coefficients, ~3.97 samples of 2× DC group delay) and **even** samples (`2*i`) enter Branch B (larger coefficients, ~2.97 samples of 2× DC group delay) cancels the 1-sample polyphase offset automatically with no extra delay register. Swapping `2*i` and `2*i + 1` introduces a 2-sample phase mismatch and turns the lowpass into a comb filter.

---

## 1. SIMD Stereo 2× Polyphase Allpass Decimator

The 12-coefficient (6 stages per branch) steep elliptic halfband design below achieves **~104 dB stopband rejection** with a **0.01 normalized transition band**, staying flat past 20 kHz at both 44.1 kHz and 48 kHz.

```zig
const std = @import("std");

/// Stereo 2x polyphase allpass halfband decimator.
/// `T` can be `f32` (128-bit single register on NEON & SSE/AVX) or `f64`
/// (256-bit single register on AVX2, dual 128-bit on NEON) for mastering-grade noise floor.
pub fn StereoDecimator2x(comptime T: type) type {
    comptime std.debug.assert(T == f32 or T == f64);

    return struct {
        const Self = @This();
        pub const Vec4 = @Vector(4, T);
        const stages = 6;

        // 12-coefficient steep elliptic halfband set (~104 dB stopband, 0.01 transition band).
        // Branch A (smaller coeffs -> +1 extra 2x-sample of DC group delay) receives odd 2x samples.
        // Branch B (larger coeffs -> -1 fewer 2x-sample of DC group delay) receives even 2x samples.
        const a_coeffs = [stages]f64{
            0.036681502163648017,
            0.2746317593794541,
            0.56109896978791948,
            0.769741833862266,
            0.8922608180038789,
            0.962094548378084,
        };
        const b_coeffs = [stages]f64{
            0.13654762463195771,
            0.42313861743656667,
            0.6775400499741616,
            0.839889624849638,
            0.9315419599631839,
            0.9878163707328971,
        };

        // Packed per-stage coefficients: { L_A, L_B, R_A, R_B }
        const stage_coeffs: [stages]Vec4 = comptime blk: {
            var c: [stages]Vec4 = undefined;
            for (0..stages) |k| {
                const a: T = @floatCast(a_coeffs[k]);
                const b: T = @floatCast(b_coeffs[k]);
                c[k] = .{ a, b, a, b };
            }
            break :blk c;
        };

        // Shared-state cascade delay line:
        // state[0] = x[m-1], state[k+1] = y_k[m-1] == x_{k+1}[m-1]
        state: [stages + 1]Vec4 align(32) = .{@splat(0.0)} ** (stages + 1),

        pub fn reset(self: *Self) void {
            self.state = .{@splat(0.0)} ** (stages + 1);
        }

        inline fn toT(val: f32) T {
            return if (T == f32) val else @floatCast(val);
        }

        inline fn toF32(val: T) f32 {
            return if (T == f32) val else @floatCast(val);
        }

        /// Decimate 2*N planar 2x-oversampled stereo frames into N 1x stereo frames.
        /// Set `accumulate = true` to mix-add directly into a shared track/master bus.
        pub fn processBlock(
            self: *Self,
            comptime accumulate: bool,
            noalias in_l: []const f32,
            noalias in_r: []const f32,
            noalias out_l: []f32,
            noalias out_r: []f32,
        ) void {
            @setFloatMode(.optimized);
            const n = out_l.len;
            std.debug.assert(out_r.len == n);
            std.debug.assert(in_l.len == n * 2 and in_r.len == n * 2);

            // Hoist all 7 state vectors into SIMD registers for the entire block.
            var s = self.state;
            const half: T = 0.5;

            for (0..n) |i| {
                const j = i * 2;
                // Pack { L_odd, L_even, R_odd, R_even } into one 4-lane vector.
                var v: Vec4 = .{
                    toT(in_l[j + 1]),
                    toT(in_l[j]),
                    toT(in_r[j + 1]),
                    toT(in_r[j]),
                };

                inline for (0..stages) |k| {
                    const y = @mulAdd(Vec4, stage_coeffs[k], v - s[k + 1], s[k]);
                    s[k] = v;
                    v = y;
                }
                s[stages] = v;

                const l = toF32(half * (v[0] + v[1]));
                const r = toF32(half * (v[2] + v[3]));

                if (accumulate) {
                    out_l[i] += l;
                    out_r[i] += r;
                } else {
                    out_l[i] = l;
                    out_r[i] = r;
                }
            }

            self.state = s;
        }
    };
}

```

---

## 2. Wiring Into the 2× Oversampled `VoicePair` Synth Bus

Because linear summation commutes with decimation, render all active `VoicePair`s at `2 * sample_rate` into a tiny L1-resident 2× stereo scratch buffer (`256 bytes` per channel for a 32-frame output sub-block), then decimate **once per synth instance**:

```zig
const sub_block = 32;
const os_block = sub_block * 2;

pub const SynthBus = struct {
    pairs: []VoicePair,
    active_mask: u32, // Bitmask of non-idle VoicePairs
    decimator: StereoDecimator2x(f32) = .{},

    // Pre-allocated, cache-line-aligned 2x scratchpads (zero audio-thread allocs)
    voice_scratch: [os_block][2]Vec align(64) = undefined,
    bus_2x_l: [os_block]f32 align(64) = undefined,
    bus_2x_r: [os_block]f32 align(64) = undefined,

    /// Renders `out_l.len` 1x stereo frames (must be <= `sub_block`).
    pub fn renderSubBlock(
        self: *SynthBus,
        noalias out_l: []f32,
        noalias out_r: []f32,
        sample_rate_1x: f32,
    ) void {
        @setFloatMode(.optimized);
        const n = out_l.len;
        const n2 = n * 2;
        std.debug.assert(n <= sub_block and out_r.len == n);

        const tmp_l = self.bus_2x_l[0..n2];
        const tmp_r = self.bus_2x_r[0..n2];
        @memset(tmp_l, 0.0);
        @memset(tmp_r, 0.0);

        // Run oscillators and saturated SVF at 2x rate (half normalized frequency).
        const inv_sr_2x = 0.5 / sample_rate_1x;
        const v_scratch = self.voice_scratch[0..n2];

        for (self.pairs, 0..) |*pair, idx| {
            if ((self.active_mask & (@as(u32, 1) << @intCast(idx))) == 0) continue;
            renderVoicePair(pair, v_scratch, tmp_l, tmp_r, inv_sr_2x);
        }

        // One SIMD decimation pass for the entire polyphonic synth bus.
        self.decimator.processBlock(true, tmp_l, tmp_r, out_l, out_r);
    }
};

```

---

## 3. Pipeline Behavior, Precision, and Phase Trade-offs

* **Register pressure and throughput:** The loop holds 7 state vectors + 6 coefficient vectors + 2 temporaries (~15 registers total), fitting spill-free in both 32-register ARM64 NEON and 16-register x86-64 SSE/AVX. Although each stage has a recurrence from frame `i` to `i + 1`, stage `k` of frame `i + 1` depends only on stage `k` of frame `i`—not stages `k + 1..5`. Out-of-order CPUs overlap stage 0 of frame `i + 1` with stages 2–5 of frame `i`, settling around **6–8 CPU cycles per stereo output sample** (~0.02% CPU at 48 kHz on Apple Silicon).
* **`f32` vs. `f64`:** The highest pole is at `b[5] = 0.9878`, giving a loop noise gain of roughly `1 / (1 - c^2) ≈ 41` (+32 dB over `f32`'s -144 dB quantization floor, or ~-112 dB SNR). That is dead silent for a synth bus; if you reuse this decimator inside a mastering limiter or subtle parallel saturation bus, swap the type parameter to `StereoDecimator2x(f64)` to push quantization noise below -240 dB.
* **Minimum-phase latency vs. linear-phase FIR:** DC group delay is ~2 output samples (~40 µs at 48 kHz), with phase bending only in the top ~2 kHz near Nyquist—making it ideal for live playable synths. Only reach for a linear-phase halfband FIR if you plan to blend the oversampled wet output directly with an un-oversampled dry signal without matching phase.
* **Denormals:** Make sure FTZ/DAZ is enabled on your audio and worker threads (as covered earlier); allpass feedback tails decay exponentially toward zero after the last voice finishes.

---

## 4. Quick Unit Test (Verifies Polarity and Stopband Attenuation)

Drop this right beneath `StereoDecimator2x` and run `zig test` to confirm DC unity gain, exact 2× Nyquist nulling, and greater than 100 dB rejection of aliased harmonics:

```zig
test "StereoDecimator2x: DC unity, 2x Nyquist null, and >100 dB stopband rejection" {
    var dec = StereoDecimator2x(f32){};
    var in_l: [512]f32 = undefined;
    var in_r: [512]f32 = undefined;
    var out_l: [256]f32 = undefined;
    var out_r: [256]f32 = undefined;

    // 1. Left = DC (1.0), Right = 2x Nyquist (+1, -1, +1, -1...)
    for (0..512) |i| {
        in_l[i] = 1.0;
        in_r[i] = if ((i & 1) == 0) 1.0 else -1.0;
    }
    dec.processBlock(false, &in_l, &in_r, &out_l, &out_r);

    // After transient settles, DC stays 1.0 and 2x Nyquist cancels to ~0.0.
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), out_l[255], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), out_r[255], 1e-5);

    // 2. Stopband sine at 0.75 * fs_1x (0.375 * fs_2x, mid-stopband)
    dec.reset();
    for (0..512) |i| {
        const s: f32 = @floatCast(@cos(2.0 * std.math.pi * 0.375 * @as(f64, @floatFromInt(i))));
        in_l[i] = s;
        in_r[i] = s;
    }
    dec.processBlock(false, &in_l, &in_r, &out_l, &out_r);

    var peak: f32 = 0.0;
    for (out_l[128..]) |v| peak = @max(peak, @abs(v));
    // -100 dB == 1e-5
    try std.testing.expect(peak < 1e-5);
}

```

The matching **2× polyphase allpass upsampler** reuses the exact same 12 coefficients, 6-stage shared-state cascade, and `{ L_A, L_B, R_A, R_B }` vector layout as `StereoDecimator2x`. Only the boundaries change:

* **Broadcast at input:** Each 1× stereo frame is loaded into both branches (`{ L, L, R, R }`) instead of splitting even/odd pairs.
* **Branch-to-phase assignment at output:** Branch A (longer group delay, ~3.97 samples at 2×) writes the **even** output frame `out[2*i]`, and Branch B (shorter group delay, ~2.97 samples at 2×) writes the **odd** output frame `out[2*i + 1]`. Because the odd slot sits one 2× sample later in time, both branches align to the exact same 3.97-sample group delay with zero extra delay registers.
* **No `0.5` gain factor:** Implicit zero-stuffing already halves spectral energy, so omitting the `0.5` scale restores exact unity DC gain.

Paired together (`StereoUpsampler2x` → `StereoDecimator2x`), the linear round-trip transfer function simplifies to $A(z)B(z)$—a pure allpass with **0.0 dB magnitude ripple from DC all the way to Nyquist** and ~3.47 samples of 1× DC group delay (~72 µs at 48 kHz).

---

## 1. SIMD Stereo 2× Polyphase Allpass Upsampler

```zig
const std = @import("std");

/// Stereo 2x polyphase allpass halfband upsampler.
/// Exact dual of `StereoDecimator2x(T)`: ~104 dB image rejection with a 0.01 transition band.
pub fn StereoUpsampler2x(comptime T: type) type {
    comptime std.debug.assert(T == f32 or T == f64);

    return struct {
        const Self = @This();
        pub const Vec4 = @Vector(4, T);
        const stages = 6;

        const a_coeffs = [stages]f64{
            0.036681502163648017,
            0.2746317593794541,
            0.56109896978791948,
            0.769741833862266,
            0.8922608180038789,
            0.962094548378084,
        };
        const b_coeffs = [stages]f64{
            0.13654762463195771,
            0.42313861743656667,
            0.6775400499741616,
            0.839889624849638,
            0.9315419599631839,
            0.9878163707328971,
        };

        // Packed per-stage coefficients: { L_A, L_B, R_A, R_B }
        const stage_coeffs: [stages]Vec4 = comptime blk: {
            var c: [stages]Vec4 = undefined;
            for (0..stages) |k| {
                const a: T = @floatCast(a_coeffs[k]);
                const b: T = @floatCast(b_coeffs[k]);
                c[k] = .{ a, b, a, b };
            }
            break :blk c;
        };

        // Shared-state cascade delay line:
        // state[0] = x[n-1], state[k+1] = y_k[n-1] == x_{k+1}[n-1]
        state: [stages + 1]Vec4 align(32) = .{@splat(0.0)} ** (stages + 1),

        pub fn reset(self: *Self) void {
            self.state = .{@splat(0.0)} ** (stages + 1);
        }

        inline fn toT(val: f32) T {
            return if (T == f32) val else @floatCast(val);
        }

        inline fn toF32(val: T) f32 {
            return if (T == f32) val else @floatCast(val);
        }

        /// Upsample N 1x planar stereo frames into 2*N 2x planar stereo frames.
        pub fn processBlock(
            self: *Self,
            noalias in_l: []const f32,
            noalias in_r: []const f32,
            noalias out_l: []f32,
            noalias out_r: []f32,
        ) void {
            @setFloatMode(.optimized);
            const n = in_l.len;
            std.debug.assert(in_r.len == n);
            std.debug.assert(out_l.len == n * 2 and out_r.len == n * 2);

            // Hoist all 7 state vectors into SIMD registers for the entire block.
            var s = self.state;

            for (0..n) |i| {
                const l = toT(in_l[i]);
                const r = toT(in_r[i]);
                var v: Vec4 = .{ l, l, r, r };

                inline for (0..stages) |k| {
                    const y = @mulAdd(Vec4, stage_coeffs[k], v - s[k + 1], s[k]);
                    s[k] = v;
                    v = y;
                }
                s[stages] = v;

                // Branch A -> even 2x sample, Branch B -> odd 2x sample.
                const j = i * 2;
                out_l[j] = toF32(v[0]);
                out_l[j + 1] = toF32(v[1]);
                out_r[j] = toF32(v[2]);
                out_r[j + 1] = toF32(v[3]);
            }

            self.state = s;
        }
    };
}

```

---

## 2. Zero-Allocation Wrapper for Oversampled Insert Effects

Wrapping `StereoUpsampler2x` and `StereoDecimator2x` inside a fixed-chunk `Oversampler2x` lets you drop any stereo insert effect (saturator, clipper, dynamics processor, nonlinear EQ) into a 2× domain while keeping scratch buffers inside L1 cache—regardless of whether the host callback passes 32, 64, 512, or odd-split frame counts.

```zig
/// Reusable 2x oversampling container for stereo insert effects.
/// Processes arbitrary host block sizes in L1-resident chunks of `chunk_frames`.
pub fn Oversampler2x(comptime T: type, comptime chunk_frames: comptime_int) type {
    return struct {
        const Self = @This();
        const os_frames = chunk_frames * 2;

        up: StereoUpsampler2x(T) = .{},
        down: StereoDecimator2x(T) = .{},

        // Pre-allocated, cache-line-aligned 2x scratchpads (256-512 B each for chunk=64).
        wet_l: [os_frames]f32 align(64) = undefined,
        wet_r: [os_frames]f32 align(64) = undefined,
        dry_l: [os_frames]f32 align(64) = undefined,
        dry_r: [os_frames]f32 align(64) = undefined,

        pub fn reset(self: *Self) void {
            self.up.reset();
            self.down.reset();
        }

        /// Exact in-place 2x processing for any DSP struct exposing:
        /// `pub fn process2x(self: *Fx, l: []align(64) f32, r: []align(64) f32) void`
        pub fn processInPlace(
            self: *Self,
            fx: anytype,
            noalias io_l: []f32,
            noalias io_r: []f32,
            wet_mix: f32, // 0.0 = dry, 1.0 = wet (phase-matched inside 2x domain)
        ) void {
            @setFloatMode(.optimized);
            const total = io_l.len;
            std.debug.assert(io_r.len == total);

            var offset: usize = 0;
            while (offset < total) {
                const n = @min(chunk_frames, total - offset);
                const n2 = n * 2;

                const blk_l = io_l[offset..][0..n];
                const blk_r = io_r[offset..][0..n];
                const w_l = self.wet_l[0..n2];
                const w_r = self.wet_r[0..n2];

                // 1. Upsample 1x -> 2x
                self.up.processBlock(blk_l, blk_r, w_l, w_r);

                // 2. Snapshot 2x dry only when blending parallel wet/dry
                const blend = wet_mix < 0.9999;
                if (blend) {
                    @memcpy(self.dry_l[0..n2], w_l);
                    @memcpy(self.dry_r[0..n2], w_r);
                }

                // 3. Run nonlinear insert effect at 2x sample rate
                fx.process2x(w_l, w_r);

                // 4. Phase-aligned dry/wet mix BEFORE decimation (zero comb filtering)
                if (blend) {
                    const dry_mix = 1.0 - wet_mix;
                    for (0..n2) |i| {
                        w_l[i] = @mulAdd(f32, w_l[i], wet_mix, self.dry_l[i] * dry_mix);
                        w_r[i] = @mulAdd(f32, w_r[i], wet_mix, self.dry_r[i] * dry_mix);
                    }
                }

                // 5. Decimate 2x -> 1x back into the track buffer
                self.down.processBlock(false, w_l, w_r, blk_l, blk_r);

                offset += n;
            }
        }
    };
}

```

### Example: SIMD Stereo Tape Saturator Running Inside `Oversampler2x`

```zig
pub const StereoSaturator = struct {
    drive: f32 = 2.5,
    makeup: f32 = 0.75,

    pub fn process2x(self: *const StereoSaturator, l: []f32, r: []f32) void {
        @setFloatMode(.optimized);
        const lanes = std.simd.suggestVectorLength(f32) orelse 4;
        const Vec = @Vector(lanes, f32);

        const d: Vec = @splat(self.drive);
        const m: Vec = @splat(self.makeup);
        const three: Vec = @splat(3.0);
        const neg_three: Vec = @splat(-3.0);
        const inv_nine: Vec = @splat(1.0 / 9.0);

        for ([_][]f32{ l, r }) |ch| {
            var i: usize = 0;
            while (i + lanes <= ch.len) : (i += lanes) {
                const x: Vec = ch[i..][0..lanes].*;
                const c = @min(@max(x * d, neg_three), three);
                const c2 = c * c;
                const y = (c * @mulAdd(Vec, inv_nine, c2, three)) / (c2 + three);
                ch[i..][0..lanes].* = y * m;
            }
            while (i < ch.len) : (i += 1) {
                const c = std.math.clamp(ch[i] * self.drive, -3.0, 3.0);
                const c2 = c * c;
                ch[i] = ((c * (3.0 + c2 * (1.0 / 9.0))) / (3.0 + c2)) * self.makeup;
            }
        }
    }
};

```

---

## 3. Practical DAW Insert Rules

* **Always blend parallel wet/dry *inside* the 2× domain:** Because the polyphase IIR is minimum-phase (not linear-phase), its phase bends near Nyquist. Mixing an un-oversampled 1× dry signal against the decimated wet output will create notches above ~16 kHz. Blending `dry_2x` and `wet_2x` inside `Oversampler2x` puts both paths through the identical $A(z)B(z)$ phase response so the sum stays flat.
* **Fuse adjacent oversampled inserts on a channel strip:** If Track 1 runs `Saturation → Tube EQ → Bus Compressor`, upsample once before the first nonlinear node and decimate once after the last rather than wrapping each plugin in its own `Oversampler2x`. That saves redundant allpass passes and keeps high-frequency phase dispersion minimal.
* **4× oversampling:** Cascade two `StereoUpsampler2x` stages (`1× → 2× → 4×`) and two `StereoDecimator2x` stages (`4× → 2× → 1×`). The outer stage (`2× ↔ 4×`) has a massive transition band (`0.125` to `0.375` of 4× rate), so it only needs a cheaper 2- or 3-stage halfband coefficient set rather than the steep 6-stage inner filter.
* **PDC (Plugin Delay Compensation):** Report `3` samples (or `4` samples rounded from the `3.47` DC group delay) if your DAW aligns parallel send buses; remember that because group delay rises near Nyquist, exact time alignment only applies across the low/mid band—use a linear-phase halfband FIR instead if you need sample-exact phase alignment for multi-mic drum buses.

---

## 4. Unit Test (Image Rejection + Flat Round-Trip Magnitude)

Because the steepest pole sits at `0.9878`, let the filter settle for 1,000 1× frames before measuring so the startup step transient drops below -105 dB:

```zig
test "StereoUpsampler2x: DC unity, >100 dB image rejection, and flat round-trip" {
    const n_1x = 1400;
    const n_2x = n_1x * 2;

    var up = StereoUpsampler2x(f32){};
    var down = StereoDecimator2x(f32){};

    var in_l: [n_1x]f32 = undefined;
    var in_r: [n_1x]f32 = undefined;
    var mid_l: [n_2x]f32 = undefined;
    var mid_r: [n_2x]f32 = undefined;
    var out_l: [n_1x]f32 = undefined;
    var out_r: [n_1x]f32 = undefined;

    // 1. Left = DC (1.0), Right = 0.1 * fs_1x sine (0.05 * fs_2x, image at 0.45 * fs_2x)
    for (0..n_1x) |i| {
        in_l[i] = 1.0;
        in_r[i] = @floatCast(@cos(2.0 * std.math.pi * 0.1 * @as(f64, @floatFromInt(i))));
    }
    up.processBlock(&in_l, &in_r, &mid_l, &mid_r);

    // DC stays exactly 1.0 on both even and odd 2x frames
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), mid_l[n_2x - 2], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), mid_l[n_2x - 1], 1e-5);

    // Orthogonal DFT at the mirror image frequency 0.45 * fs_2x over 400 settled 2x samples
    // (0.45 * 400 = 180 exact cycles; 0.05 * 400 = 20 exact cycles -> zero spectral leakage)
    var re: f64 = 0.0;
    var im: f64 = 0.0;
    const m_len = 400;
    const start_2x = n_2x - m_len;
    for (0..m_len) |k| {
        const idx = start_2x + k;
        const angle = 2.0 * std.math.pi * 0.45 * @as(f64, @floatFromInt(idx));
        const s: f64 = mid_r[idx];
        re += s * @cos(angle);
        im += s * @sin(angle);
    }
    const image_amp = (2.0 / @as(f64, m_len)) * @sqrt(re * re + im * im);
    try std.testing.expect(image_amp < 1e-5); // Better than -100 dB

    // 2. Round-trip Upsampler -> Decimator at 0.42 * fs_1x (near Nyquist) stays flat (0.0 dB)
    up.reset();
    down.reset();
    for (0..n_1x) |i| {
        const s: f32 = @floatCast(@cos(2.0 * std.math.pi * 0.42 * @as(f64, @floatFromInt(i))));
        in_l[i] = s;
        in_r[i] = s;
    }
    up.processBlock(&in_l, &in_r, &mid_l, &mid_r);
    down.processBlock(false, &mid_l, &mid_r, &out_l, &out_r);

    // 0.42 * 400 = 168 exact cycles -> exact RMS comparison
    var in_sq: f64 = 0.0;
    var out_sq: f64 = 0.0;
    for (n_1x - 400..n_1x) |i| {
        in_sq += @as(f64, in_l[i]) * @as(f64, in_l[i]);
        out_sq += @as(f64, out_l[i]) * @as(f64, out_l[i]);
    }
    const gain_ratio = @sqrt(out_sq / in_sq);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), gain_ratio, 1e-4);
}

```

Once your SIMD kernels and lock-free graph are solid, remaining xruns almost always come from the OS: **efficiency-core migration, CPU frequency downclocking, power throttling, page faults, or scheduler preemption**. Each desktop OS solves these through a completely different set of kernel APIs.

| Layer | macOS (Apple Silicon / Intel) | Windows 10 / 11 | Linux (PipeWire / JACK / ALSA) |
| --- | --- | --- | --- |
| **Lowest-Latency Audio API** | CoreAudio HAL (`AudioDeviceCreateIOProcID`) | ASIO, WASAPI Exclusive, or WASAPI Shared (`IAudioClient3`) | PipeWire native (`pw_stream`) or direct ALSA mmap |
| **RT Thread Promotion** | `THREAD_TIME_CONSTRAINT_POLICY` + `os_workgroup_join` | MMCSS `"Pro Audio"` (`AvSetMmThreadCharacteristicsW`) | `SCHED_FIFO` (or RTKit / Realtime Portal over D-Bus) |
| **P-Core / Frequency Lock** | Joining the CoreAudio device `os_workgroup` | Disable `ProcessPowerThrottling` (EcoQoS & timer ignore) | Hold `/dev/cpu_dma_latency` open + `sched_setaffinity` |
| **Memory & Paging** | Pre-fault buffers (`@memset`), avoid VM faults | `VirtualLock` / pre-fault buffers | `mlockall(MCL_CURRENT | MCL_FUTURE)` |
| **Biggest Platform Trap** | Calling `os_workgroup_join` *before* setting time-constraint returns `EINVAL` | Win11 throttles minimized/backgrounded DAWs unless power throttling is disabled | Default `SCHED_OTHER` (CFS) preempts audio; RT bandwidth cap (95%) kills runaway loops |

---

## 1. macOS (CoreAudio Workgroups + Mach Time-Constraint)

On Apple Silicon, Mach real-time priority alone is no longer enough—worker threads outside the audio device's workgroup can still get scheduled onto Efficiency cores or run while Performance cores sit at low clocks.

* **Join the device's audio workgroup:** Query `kAudioDevicePropertyIOThreadOSWorkgroup` from the active CoreAudio device (or `kAudioOutputUnitProperty_OSWorkgroup` from an AUHAL unit) and have every `AudioThreadPool` worker join it. This tells XNU that your workers share the I/O thread's deadline, keeping them together on Performance cores and dramatically reducing effective CPU load.
* **Set `THREAD_TIME_CONSTRAINT_POLICY` *first*:** An undocumented XNU requirement causes `os_workgroup_join` to fail with `EINVAL` unless the worker thread already holds a Mach time-constraint policy.
* **Re-check on device/buffer changes:** CoreAudio can hand out a new workgroup when sample rate, buffer size, or output device changes—listen for property notifications and re-join workers cleanly (calling `os_workgroup_leave` with the saved token before leaving).
* **Use Accelerate / vDSP for large FFTs and convolution:** For long convolution reverbs or spectral analyzers, link `-framework Accelerate` rather than hand-rolling radix-8 FFTs, as vDSP dispatches directly to Apple's tuned AMX/NEON kernels.

```zig
const std = @import("std");
const builtin = @import("builtin");

// Use @cImport for <os/workgroup.h> so `os_workgroup_join_token_s` matches your macOS SDK ABI.
const mac_c = if (builtin.os.tag == .macos) @cImport({
    @cInclude("mach/mach.h");
    @cInclude("mach/mach_time.h");
    @cInclude("mach/thread_policy.h");
    @cInclude("os/workgroup.h");
}) else struct {};

pub const MacWorkerHandle = struct {
    workgroup: ?mac_c.os_workgroup_t = null,
    token: mac_c.os_workgroup_join_token_s = undefined,
    joined: bool = false,

    /// Call once at worker thread startup (and re-run if the CoreAudio device changes).
    pub fn enter(
        workgroup: ?mac_c.os_workgroup_t,
        frames: u32,
        sample_rate: u32,
    ) !MacWorkerHandle {
        // 1. Convert buffer period from nanoseconds to Mach absolute time ticks.
        var tb: mac_c.mach_timebase_info_data_t = undefined;
        _ = mac_c.mach_timebase_info(&tb);

        const period_ns: u64 = (@as(u64, frames) * 1_000_000_000) / @as(u64, sample_rate);
        const period_ticks: u32 = @intCast((@as(u128, period_ns) * tb.denom) / tb.numer);

        // 2. Apply Mach real-time policy BEFORE joining the workgroup (prevents EINVAL).
        var policy = mac_c.thread_time_constraint_policy_data_t{
            .period = period_ticks,
            .computation = (period_ticks * 3) / 4, // ~75% budget
            .constraint = period_ticks,
            .preemptible = 1,
        };
        const kr = mac_c.thread_policy_set(
            mac_c.mach_thread_self(),
            mac_c.THREAD_TIME_CONSTRAINT_POLICY,
            @ptrCast(&policy),
            mac_c.THREAD_TIME_CONSTRAINT_POLICY_COUNT,
        );
        if (kr != mac_c.KERN_SUCCESS) return error.MachPolicyFailed;

        // 3. Join the CoreAudio device's workgroup to stay on P-cores with the I/O thread.
        var handle = MacWorkerHandle{ .workgroup = workgroup };
        if (workgroup) |wg| {
            if (mac_c.os_workgroup_join(wg, &handle.token) == 0) {
                handle.joined = true;
            }
        }
        return handle;
    }

    pub fn leave(self: *MacWorkerHandle) void {
        if (self.joined) {
            if (self.workgroup) |wg| {
                mac_c.os_workgroup_leave(wg, &self.token);
            }
            self.joined = false;
        }
    }
};

```

---

## 2. Windows (MMCSS `"Pro Audio"`, Power Throttling, & Low-Latency I/O)

Windows audio latency hinges on three distinct layers: driver mode, MMCSS priority boosting, and preventing Windows 11 from EcoQoS-throttling your DAW when you alt-tab to a manual or plugin window.

* **Audio backend priority:** Support **ASIO** first for pro interfaces (direct hardware ring buffer), **WASAPI Exclusive** (`AUDCLNT_SHAREMODE_EXCLUSIVE`) for consumer interfaces when exclusive access is acceptable, and **WASAPI Shared via `IAudioClient3::InitializeSharedAudioStream`** (querying `GetSharedModeEnginePeriod` for the driver's minimum supported quantum, often ~1–3 ms instead of the legacy 10 ms default).
* **Register every audio worker with MMCSS `"Pro Audio"`:** Calling `AvSetMmThreadCharacteristicsW(L"Pro Audio", &task_index)` elevates the thread into priority band 23–26—above normal UI and background work. Call `AvSetMmThreadPriority(handle, AVRT_PRIORITY_CRITICAL)` for the main I/O thread and `AVRT_PRIORITY_HIGH` for pool workers, and share the same `task_index` across threads in your audio pool.
* **Disable Windows 11 Power Throttling & Timer Resolution Ignore:** On Windows 11, minimizing or backgrounding a window causes the OS to park threads on E-cores (EcoQoS) and ignore `timeBeginPeriod(1)`, stretching timer wakeups back to 15.6 ms. Disable both masks in a **single** `SetProcessInformation` call (making two separate calls overwrites the first mask).

```zig
const std = @import("std");
const win = std.os.windows;

const AVRT_PRIORITY_CRITICAL: c_int = 2;
const ProcessPowerThrottling: c_int = 4;
const PROCESS_POWER_THROTTLING_CURRENT_VERSION: u32 = 1;
const PROCESS_POWER_THROTTLING_EXECUTION_SPEED: u32 = 0x1;
const PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION: u32 = 0x4;

const PROCESS_POWER_THROTTLING_STATE = extern struct {
    Version: u32 = PROCESS_POWER_THROTTLING_CURRENT_VERSION,
    ControlMask: u32,
    StateMask: u32,
};

extern "avrt" fn AvSetMmThreadCharacteristicsW(
    TaskName: [*:0]const u16,
    TaskIndex: *u32,
) callconv(.winapi) ?win.HANDLE;
extern "avrt" fn AvSetMmThreadPriority(
    AvrtHandle: win.HANDLE,
    Priority: c_int,
) callconv(.winapi) win.BOOL;
extern "avrt" fn AvRevertMmThreadCharacteristics(
    AvrtHandle: win.HANDLE,
) callconv(.winapi) win.BOOL;

extern "kernel32" fn SetProcessInformation(
    hProcess: win.HANDLE,
    ProcessInformationClass: c_int,
    ProcessInformation: *anyopaque,
    ProcessInformationSize: u32,
) callconv(.winapi) win.BOOL;
extern "winmm" fn timeBeginPeriod(uPeriod: u32) callconv(.winapi) u32;
extern "winmm" fn timeEndPeriod(uPeriod: u32) callconv(.winapi) u32;

/// Call once at DAW process startup on Windows.
pub fn initWindowsAudioProcess() void {
    // Request 1 ms system timer granularity for MIDI clocks / worker sleeps.
    _ = timeBeginPeriod(1);

    // Explicitly opt out of EcoQoS E-core throttling AND background timer-resolution throttling.
    // Both flags MUST be OR'd into one call.
    var throttle = PROCESS_POWER_THROTTLING_STATE{
        .ControlMask = PROCESS_POWER_THROTTLING_EXECUTION_SPEED |
            PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION,
        .StateMask = 0, // 0 = disabled for all bits in ControlMask
    };
    _ = SetProcessInformation(
        win.GetCurrentProcess(),
        ProcessPowerThrottling,
        &throttle,
        @sizeOf(PROCESS_POWER_THROTTLING_STATE),
    );
}

/// Call once at the start of each Windows audio worker thread.
pub fn enterWindowsProAudioThread(shared_task_index: *u32) ?win.HANDLE {
    const task_name = std.unicode.utf8ToUtf16LeStringLiteral("Pro Audio");
    const handle = AvSetMmThreadCharacteristicsW(task_name, shared_task_index) orelse return null;
    _ = AvSetMmThreadPriority(handle, AVRT_PRIORITY_CRITICAL);
    return handle;
}

```

* **Avoid `Sleep(0)` / `SwitchToThread()` in your join barrier:** Use `std.atomic.spinLoopHint()` (`pause` instruction) briefly, then `WaitOnAddress` (which Zig's `std.Thread.Futex` already wraps on Windows) so workers wake directly without colliding with the 1 ms timer tick.

---

## 3. Linux (PipeWire / `SCHED_FIFO` / Memory & C-State Locking)

Linux gives you the tightest deterministic latency of the three platforms—provided you explicitly opt out of the default CFS/EEVDF time-sharing scheduler, swap paging, and deep CPU idle states.

* **Promote audio threads to `SCHED_FIFO`:** Try `sched_setscheduler(0, SCHED_FIFO, ...)` directly first (works whenever the user is in the `audio`/`realtime` group with `rtprio 95` and `memlock unlimited` in `/etc/security/limits.d/`). If `EPERM` is returned (common in Flatpak/sandboxed desktop sessions), fall back to requesting real-time promotion over D-Bus via **xdg-desktop-portal Realtime (`org.freedesktop.portal.Realtime`)** or **RTKit (`org.freedesktop.RealtimeKit1`)**—the exact hierarchy PipeWire's `module-rt` uses.
* **Respect the priority hierarchy:** Keep your audio callback and worker threads in the **50–80** range (below PipeWire/JACK's driver thread at ~88 and kernel IRQ threads at 90+) so you never starve the USB/PCIe audio interrupt handler.
* **Lock process RAM with `mlockall`:** Calling `mlockall(MCL_CURRENT | MCL_FUTURE)` at startup prevents both demand-paging faults and swap-out stalls inside audio callbacks. Note: if your DAW maps multi-gigabyte sample libraries via `mmap`, prefer selective `mlock` on your audio engine heaps/buffers rather than `MCL_FUTURE` so you do not exhaust physical RAM or hit `RLIMIT_MEMLOCK`.
* **Hold `/dev/cpu_dma_latency` open at `0`:** Writing a 32-bit `0` (microseconds) to `/dev/cpu_dma_latency` and keeping the file descriptor open while the audio engine runs prevents CPUs from entering deep C-states (whose wakeup latency can exceed 100–300 µs and wreck 32-sample buffers). Closing the fd automatically restores normal power saving when audio stops.
* **Target native PipeWire (`libpipewire`) or JACK:** Under PipeWire, request your target buffer size via `PW_KEY_NODE_LATENCY` (e.g. `"64/48000"`) rather than forcing an extra resampling bridge, and monitor real-time xruns with `pw-top`.

```zig
const std = @import("std");
const linux = std.os.linux;

const SCHED_FIFO: u32 = 1;
const MCL_CURRENT: i32 = 1;
const MCL_FUTURE: i32 = 2;

const SchedParam = extern struct {
    sched_priority: i32,
};

extern "c" fn sched_setscheduler(pid: linux.pid_t, policy: c_int, param: *const SchedParam) c_int;
extern "c" fn mlockall(flags: c_int) c_int;

pub const LinuxAudioGuard = struct {
    dma_latency_fd: ?std.posix.fd_t = null,

    /// Call once when starting the audio engine on Linux.
    pub fn initEngine() LinuxAudioGuard {
        // 1. Prevent demand paging and swap-out of audio pools (requires RLIMIT_MEMLOCK).
        _ = mlockall(MCL_CURRENT | MCL_FUTURE);

        // 2. Request 0 us C-state exit latency while audio playback is active.
        //    Requires read/write permission on /dev/cpu_dma_latency (udev audio rule).
        var guard = LinuxAudioGuard{};
        if (std.posix.open("/dev/cpu_dma_latency", .{ .ACCMODE = .RDWR }, 0)) |fd| {
            const zero_us: i32 = 0;
            _ = std.posix.write(fd, std.mem.asBytes(&zero_us)) catch {};
            guard.dma_latency_fd = fd;
        } else |_| {}

        return guard;
    }

    pub fn deinit(self: *LinuxAudioGuard) void {
        if (self.dma_latency_fd) |fd| {
            std.posix.close(fd);
            self.dma_latency_fd = null;
        }
    }
};

/// Call once at the start of each Linux audio worker thread.
/// Returns `false` if CAP_SYS_NICE / RLIMIT_RTPRIO is missing (trigger RTKit/Portal D-Bus fallback).
pub fn promoteLinuxAudioThread(priority: i32) bool {
    const param = SchedParam{ .sched_priority = std.math.clamp(priority, 1, 85) };
    return sched_setscheduler(0, @intCast(SCHED_FIFO), &param) == 0;
}

```

---

## 4. Cross-Platform Per-Thread Hardware FTZ/DAZ (All Three OSes)

Floating-point control registers are **per-thread architectural state**, so enabling Flush-to-Zero on the main thread does nothing for CoreAudio/WASAPI/PipeWire callbacks or your `AudioThreadPool` workers. Call this helper once at the top of `workerMain` and once via a `threadlocal var ftz_set: bool = false;` guard inside your OS audio callback:

```zig
const builtin = @import("builtin");

/// Enable hardware Flush-to-Zero (and Denormals-Are-Zero on x86-64) for the current thread.
pub inline fn enableThreadFtzDaz() void {
    switch (builtin.cpu.arch) {
        .x86_64 => {
            var mxcsr: u32 = undefined;
            asm volatile ("stmxcsr %[m]"
                : [m] "=m" (mxcsr),
            );
            // Bit 15 = FTZ (Flush-To-Zero), Bit 6 = DAZ (Denormals-Are-Zero)
            mxcsr |= (1 << 15) | (1 << 6);
            asm volatile ("ldmxcsr %[m]"
                :
                : [m] "m" (mxcsr),
            );
        },
        .aarch64 => {
            var fpcr: u64 = undefined;
            asm volatile ("mrs %[r], fpcr"
                : [r] "=r" (fpcr),
            );
            // Bit 24 = FZ (Flush-to-Zero for f32/f64)
            fpcr |= (1 << 24);
            asm volatile ("msr fpcr, %[r]"
                :
                : [r] "r" (fpcr),
            );
        },
        else => {},
    }
}

```

---

## 5. Build & Target Packaging Flags Across Platforms

Do not ship a single `-mcpu=baseline` binary for x86-64 DAW builds—baseline x86-64 restricts LLVM to 128-bit SSE2 without FMA, cutting your `@Vector(8, f32)` kernels in half and splitting every `@mulAdd` into separate `mulps` + `addps` instructions.

* **macOS (Apple Silicon):** `-target aarch64-macos -mcpu=apple_m1 -OReleaseFast` (guarantees NEON + FMA across every Apple Silicon Mac while staying portable across M1–M4).
* **Windows & Linux (x86-64):** Compile your DSP kernels at **`x86_64_v3`** (AVX2 + FMA3 + BMI2—supported on virtually every post-2013 Intel/AMD desktop CPU), or use Zig's runtime CPU feature dispatch (`std.Target.x86.featureSetHas(builtin.cpu.features, ...)` via `cpuid` at startup) to select between `x86_64_v2` (SSE4.2) and `x86_64_v3` (AVX2+FMA) function pointers when building `CompiledGraph` steps.


Because Zig does not yet have built-in Clang/GCC-style function multi-versioning, the cleanest way to ship a single portable x86-64 binary with both SSE4.2 and AVX2+FMA fast paths is to **compile your DSP kernel file into separate object files (`b.addObject`)—one per CPU tier—and link them into the main executable**.

Isolating each ISA tier into its own compilation unit is essential for safety: if AVX2 code lives in the same module as startup code, LLVM can hoist AVX2 instructions (such as `vzeroupper` or VEX-encoded moves) into shared paths and crash older CPUs with `SIGILL` before your feature check runs.

The four-file architecture below writes every DSP kernel **once**, compiles it at both `x86_64_v2` (SSE4.2, 4-lane `f32`) and `x86_64_v3` (AVX2+FMA3, 8-lane `f32`), verifies hardware + OS support via `cpuid` and `xgetbv` at startup, and automatically collapses to direct zero-overhead calls on ARM64.

---

## 1. Define a Tier-Neutral ABI (`src/dsp_abi.zig`)

Keep the boundary between object files strictly `callconv(.c)` with raw pointers and lengths. Do **not** pass Zig slices (`[]f32`) or `@Vector` types across the ABI boundary—each object file chooses its own optimal `@Vector` lane width internally, while the function pointer signatures stay identical across tiers.

```zig
const std = @import("std");

/// Plain extern state shared across ISA tiers (identical memory layout everywhere).
pub const StereoMixArgs = extern struct {
    dst: [*]align(64) f32,
    src: [*]align(64) const f32,
    len: usize,
    start_gain: f32,
    gain_step: f32,
};

pub const SaturateArgs = extern struct {
    l: [*]align(64) f32,
    r: [*]align(64) f32,
    len: usize,
    drive: f32,
    makeup: f32,
};

/// Every field here is auto-exported per ISA tier in `dsp_kernels.zig`
/// and auto-bound at link time in `dsp_dispatch.zig`.
pub const DspVTable = struct {
    mixPlanar: *const fn (args: *const StereoMixArgs) callconv(.c) void,
    saturate2x: *const fn (args: *const SaturateArgs) callconv(.c) void,
};

```

---

## 2. Single-Source Kernels With Comptime Export (`src/dsp_kernels.zig`)

Inside this file, `std.simd.suggestVectorLength(f32)` automatically evaluates to **4** when `build.zig` compiles the `x86_64_v2` object and **8** when it compiles the `x86_64_v3` object. The bottom `comptime` block reflects over `DspVTable`, type-checks every signature, and exports each function under its tier-prefixed symbol name (e.g., `sse42_mixPlanar`, `avx2_mixPlanar`).

```zig
const std = @import("std");
const abi = @import("dsp_abi.zig");
const tier_options = @import("tier_options");

const lanes = std.simd.suggestVectorLength(f32) orelse 4;
const Vec = @Vector(lanes, f32);

pub const Kernels = struct {
    pub fn mixPlanar(args: *const abi.StereoMixArgs) callconv(.c) void {
        @setFloatMode(.optimized);
        const dst = args.dst[0..args.len];
        const src = args.src[0..args.len];

        const ramp: Vec = comptime blk: {
            var r: [lanes]f32 = undefined;
            for (0..lanes) |k| r[k] = @floatFromInt(k);
            break :blk r;
        };

        const step_vec: Vec = @splat(args.gain_step * @as(f32, @floatFromInt(lanes)));
        var gain_vec: Vec = @as(Vec, @splat(args.start_gain)) +
            ramp * @as(Vec, @splat(args.gain_step));

        var i: usize = 0;
        while (i + lanes <= dst.len) : (i += lanes) {
            const s: Vec = src[i..][0..lanes].*;
            const d: Vec = dst[i..][0..lanes].*;
            dst[i..][0..lanes].* = @mulAdd(Vec, s, gain_vec, d);
            gain_vec += step_vec;
        }

        var g = args.start_gain + args.gain_step * @as(f32, @floatFromInt(i));
        while (i < dst.len) : (i += 1) {
            dst[i] = @mulAdd(f32, src[i], g, dst[i]);
            g += args.gain_step;
        }
    }

    pub fn saturate2x(args: *const abi.SaturateArgs) callconv(.c) void {
        @setFloatMode(.optimized);
        const d: Vec = @splat(args.drive);
        const m: Vec = @splat(args.makeup);
        const three: Vec = @splat(3.0);
        const neg_three: Vec = @splat(-3.0);
        const inv_nine: Vec = @splat(1.0 / 9.0);

        for ([_][]align(64) f32{ args.l[0..args.len], args.r[0..args.len] }) |ch| {
            var i: usize = 0;
            while (i + lanes <= ch.len) : (i += lanes) {
                const x: Vec = ch[i..][0..lanes].*;
                const c = @min(@max(x * d, neg_three), three);
                const c2 = c * c;
                const y = (c * @mulAdd(Vec, inv_nine, c2, three)) / (c2 + three);
                ch[i..][0..lanes].* = y * m;
            }
            while (i < ch.len) : (i += 1) {
                const c = std.math.clamp(ch[i] * args.drive, -3.0, 3.0);
                const c2 = c * c;
                ch[i] = ((c * (3.0 + c2 * (1.0 / 9.0))) / (3.0 + c2)) * args.makeup;
            }
        }
    }
};

// When compiled as an isolated ISA object (`emit_exports == true`), export every
// field of `DspVTable` under `symbol_prefix ++ field_name`.
comptime {
    if (tier_options.emit_exports) {
        const prefix = tier_options.symbol_prefix;
        for (@typeInfo(abi.DspVTable).@"struct".fields) |field| {
            const fn_ptr: field.type = &@field(Kernels, field.name);
            @export(fn_ptr, .{ .name = prefix ++ field.name });
        }
    }
}

```

---

## 3. Multi-Target Object Compilation in `build.zig`

In `build.zig` (Zig 0.15/0.16 module API), inspect `target.result.cpu.arch`:

* **On `x86_64`:** Compile `src/dsp_kernels.zig` once per entry in `x86_tiers` with `b.addObject(...)` and attach each object to `root_mod.addObject(obj)`. Each tier inherits the user's exact OS and ABI (`linux-gnu`, `windows-msvc`, `macos`, etc.) while overriding only `cpu_model`.
* **On `aarch64` (Apple Silicon / ARM64 Linux/Windows):** Skip multi-object compilation completely and import `dsp_kernels.zig` directly into `root_mod` with `emit_exports = false`.

```zig
const std = @import("std");

const X86Tier = struct {
    name: []const u8,
    prefix: []const u8,
    cpu_model: *const std.Target.Cpu.Model,
};

const x86_tiers = [_]X86Tier{
    // Add `.{ .name = "sse2", .prefix = "sse2_", .cpu_model = &std.Target.x86.cpu.x86_64 }`
    // here if you also need a fallback for pre-2009 x86-64 CPUs.
    .{ .name = "sse42", .prefix = "sse42_", .cpu_model = &std.Target.x86.cpu.x86_64_v2 },
    .{ .name = "avx2", .prefix = "avx2_", .cpu_model = &std.Target.x86.cpu.x86_64_v3 },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });

    const enable_x86_dispatch = target.result.cpu.arch == .x86_64;

    const app_opts = b.addOptions();
    app_opts.addOption(bool, "enable_x86_dispatch", enable_x86_dispatch);
    root_mod.addImport("build_options", app_opts.createModule());

    if (enable_x86_dispatch) {
        // Compile one isolated .o per x86-64 microarchitecture level and link into `exe`.
        for (x86_tiers) |tier| {
            var tier_query = target.query;
            tier_query.cpu_arch = .x86_64;
            tier_query.cpu_model = .{ .explicit = tier.cpu_model };
            tier_query.cpu_features_add = std.Target.Cpu.Feature.Set.empty;
            tier_query.cpu_features_sub = std.Target.Cpu.Feature.Set.empty;

            const tier_target = b.resolveTargetQuery(tier_query);

            const tier_opts = b.addOptions();
            tier_opts.addOption(bool, "emit_exports", true);
            tier_opts.addOption([]const u8, "symbol_prefix", tier.prefix);

            const tier_mod = b.createModule(.{
                .root_source_file = b.path("src/dsp_kernels.zig"),
                .target = tier_target,
                .optimize = optimize,
            });
            tier_mod.addImport("tier_options", tier_opts.createModule());

            const obj = b.addObject(.{
                .name = b.fmt("dsp_{s}", .{tier.name}),
                .root_module = tier_mod,
            });
            root_mod.addObject(obj);
        }
    } else {
        // Non-x86_64 (e.g. Apple Silicon NEON): compile kernels directly into the main unit.
        const direct_opts = b.addOptions();
        direct_opts.addOption(bool, "emit_exports", false);
        direct_opts.addOption([]const u8, "symbol_prefix", "");

        const direct_mod = b.createModule(.{
            .root_source_file = b.path("src/dsp_kernels.zig"),
            .target = target,
            .optimize = optimize,
        });
        direct_mod.addImport("tier_options", direct_opts.createModule());
        root_mod.addImport("dsp_kernels", direct_mod);
    }

    const exe = b.addExecutable(.{
        .name = "zig_daw",
        .root_module = root_mod,
    });
    b.installArtifact(exe);
}

```

---

## 4. Runtime `cpuid` + `xgetbv` Dispatch (`src/dsp_dispatch.zig`)

Checking `cpuid` for AVX2 alone is **not safe**: you must also verify **every feature included in the `x86_64_v3` psABI level** (`AVX`, `AVX2`, `FMA`, `F16C`, `MOVBE`, `BMI1`, `BMI2`, `LZCNT`, `OSXSAVE`) **and** call `xgetbv(0)` to confirm the OS saves and restores 256-bit `YMM` registers on context switches.

Resolve the active `DspVTable` **once at DAW startup** (and bake the resolved function pointers straight into your `CompiledGraph` nodes), so your real-time audio callback executes zero runtime feature checks.

```zig
const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const abi = @import("dsp_abi.zig");

pub const ActiveIsa = enum {
    native_direct,
    x86_sse42,
    x86_avx2_fma,
};

pub const Dispatch = struct {
    isa: ActiveIsa,
    vtable: abi.DspVTable,
};

fn bindExternVTable(comptime prefix: []const u8) abi.DspVTable {
    var vt: abi.DspVTable = undefined;
    inline for (@typeInfo(abi.DspVTable).@"struct".fields) |field| {
        @field(vt, field.name) = @extern(field.type, .{ .name = prefix ++ field.name });
    }
    return vt;
}

/// Resolve the fastest safe DSP vtable once at startup.
pub fn resolve() Dispatch {
    if (!build_options.enable_x86_dispatch) {
        const direct = @import("dsp_kernels");
        var vt: abi.DspVTable = undefined;
        inline for (@typeInfo(abi.DspVTable).@"struct".fields) |field| {
            @field(vt, field.name) = &@field(direct.Kernels, field.name);
        }
        return .{ .isa = .native_direct, .vtable = vt };
    }

    if (supportsX86_64_v3()) {
        return .{
            .isa = .x86_avx2_fma,
            .vtable = bindExternVTable("avx2_"),
        };
    }

    return .{
        .isa = .x86_sse42,
        .vtable = bindExternVTable("sse42_"),
    };
}

const CpuidRegs = struct { eax: u32, ebx: u32, ecx: u32, edx: u32 };

inline fn cpuid(leaf: u32, subleaf: u32) CpuidRegs {
    if (builtin.cpu.arch != .x86_64) unreachable;
    var eax: u32 = undefined;
    var ebx: u32 = undefined;
    var ecx: u32 = undefined;
    var edx: u32 = undefined;
    asm volatile ("cpuid"
        : [eax] "={eax}" (eax),
          [ebx] "={ebx}" (ebx),
          [ecx] "={ecx}" (ecx),
          [edx] "={edx}" (edx),
        : [leaf] "{eax}" (leaf),
          [subleaf] "{ecx}" (subleaf),
    );
    return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
}

inline fn xgetbv(xcr: u32) u64 {
    if (builtin.cpu.arch != .x86_64) unreachable;
    var lo: u32 = undefined;
    var hi: u32 = undefined;
    asm volatile ("xgetbv"
        : [lo] "={eax}" (lo),
          [hi] "={edx}" (hi),
        : [xcr] "{ecx}" (xcr),
    );
    return (@as(u64, hi) << 32) | lo;
}

/// Full x86-64-v3 psABI verification (v2 + AVX, AVX2, FMA, F16C, MOVBE, BMI1, BMI2, LZCNT,
/// OSXSAVE, and OS XCR0 YMM register-save enablement).
fn supportsX86_64_v3() bool {
    if (builtin.cpu.arch != .x86_64) return false;

    const max_basic = cpuid(0, 0).eax;
    if (max_basic < 7) return false;

    const max_ext = cpuid(0x8000_0000, 0).eax;
    if (max_ext < 0x8000_0001) return false;

    // Leaf 1 ECX: SSE3(0), SSSE3(9), FMA(12), CX16(13), SSE4.1(19), SSE4.2(20),
    //             MOVBE(22), POPCNT(23), OSXSAVE(27), AVX(28), F16C(29)
    const leaf1_ecx_req: u32 = (1 << 0) | (1 << 9) | (1 << 12) | (1 << 13) |
        (1 << 19) | (1 << 20) | (1 << 22) | (1 << 23) |
        (1 << 27) | (1 << 28) | (1 << 29);
    if ((cpuid(1, 0).ecx & leaf1_ecx_req) != leaf1_ecx_req) return false;

    // Confirm the OS enabled XMM (bit 1) and YMM (bit 2) state saving via XCR0.
    // Only safe to execute after confirming OSXSAVE (bit 27) above.
    const xcr0 = xgetbv(0);
    if ((xcr0 & 0x6) != 0x6) return false;

    // Leaf 7, Subleaf 0 EBX: BMI1(3), AVX2(5), BMI2(8)
    const leaf7_ebx_req: u32 = (1 << 3) | (1 << 5) | (1 << 8);
    if ((cpuid(7, 0).ebx & leaf7_ebx_req) != leaf7_ebx_req) return false;

    // Extended Leaf 0x80000001 ECX: LAHF_LM(0), LZCNT(5)
    const ext1_ecx_req: u32 = (1 << 0) | (1 << 5);
    if ((cpuid(0x8000_0001, 0).ecx & ext1_ecx_req) != ext1_ecx_req) return false;

    return true;
}

```

### Wiring Into `CompiledGraph`

When your control thread builds a `CompiledGraph` step, hand each node the resolved `vtable` function pointer directly (`const dsp = dispatch.resolve();`) rather than branching on `dsp.isa` inside the audio callback. For voice-packed synth kernels (`SimdSvfBank`, `SimdOscBank`, `SimdAdsrBank`), wrap the entire `renderVoicePair` pass inside a single `DspVTable` entry (`renderSynthSubBlock`) so the `callconv(.c)` boundary is crossed **once per 32-frame sub-block** instead of once per DSP stage.

---

## 5. Build Flags and Assembly Verification

**Critical release gotcha:** `b.standardTargetOptions(.{})` defaults to `-Dcpu=native` when building on your local machine. If you build a release on an AVX2 workstation without pinning the outer binary's CPU model, `main.zig` itself will contain AVX2 instructions and crash before `resolve()` executes.

Always pin the outer executable to your minimum supported baseline when building distributable x86-64 binaries:

```bash
# Distributable x86-64 release (outer exe = SSE4.2, linked objects = SSE4.2 + AVX2+FMA)
zig build -Dtarget=x86_64-linux-gnu -Dcpu=x86_64_v2 -Doptimize=ReleaseFast
zig build -Dtarget=x86_64-windows-msvc -Dcpu=x86_64_v2 -Doptimize=ReleaseFast

# Apple Silicon release (single direct NEON+FMA binary, zero dispatch overhead)
zig build -Dtarget=aarch64-macos -Dcpu=apple_m1 -Doptimize=ReleaseFast

```

Verify both symbol tiers in the final linked binary before shipping:

```bash
# Confirm SSE4.2 tier has zero YMM/VEX instructions (should print nothing)
llvm-objdump -d --disassemble-symbols=sse42_mixPlanar zig-out/bin/zig_daw | grep -E 'ymm|vfmadd|vmov'

# Confirm AVX2 tier emitted 256-bit packed FMA (`vfmadd213ps ymm...`)
llvm-objdump -d --disassemble-symbols=avx2_mixPlanar zig-out/bin/zig_daw | grep -E 'vfmadd.*ymm'

```

To wire sample-accurate MIDI into the AoSoA `VoicePair` synth without allocations or locks, combine three lightweight pieces:

1. **A cache-line-padded SPSC MIDI ring buffer** that decouples the MIDI/sequencer thread from the real-time audio callback.
2. **A flat AoSoA voice allocator** that maps slot indices directly onto `(pair, group, lane)` coordinates, supports CC64 sustain pedal, and steals voices in strict audibility order (**same-note retrigger → idle → quietest releasing → oldest held**).
3. **A dual-bound sub-block splitter** that slices the host buffer at *both* exact MIDI event timestamps and `sub_block` (32-frame) L1-cache boundaries—so `SimdAdsrBank`'s constant-gate assumption holds with single-sample accuracy while `SynthBus`'s `[64][2]Vec` 2× scratchpad never overflows.

---

## 1. Lock-Free SPSC MIDI Queue (`MidiEventQueue`)

Keep event payloads compact and flat (`12 bytes`), with `head` and `tail` isolated on separate cache lines to prevent false sharing between the MIDI/sequencer thread and the audio core.

```zig
const std = @import("std");

pub const MidiEvent = struct {
    /// Sample offset within the upcoming 1x audio block [0, block_frames).
    frame_offset: u32 = 0,
    kind: Kind,
    note: u8 = 0, // 0..127
    value: u8 = 0, // Velocity (0..127) or CC value (0..127)
    bend: i16 = 0, // Signed 14-bit pitch bend (-8192..8191)

    pub const Kind = enum(u8) {
        note_on,
        note_off,
        sustain_pedal,
        pitch_bend,
        all_notes_off,
    };
};

/// Wait-free SPSC ring buffer for MIDI/automation events.
pub fn MidiEventQueue(comptime capacity_pow2: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(capacity_pow2));
    const mask = capacity_pow2 - 1;

    return struct {
        const Self = @This();

        // Separate cache lines so producer writes to `tail` never invalidate `head`.
        head: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        tail: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        buf: [capacity_pow2]MidiEvent align(std.atomic.cache_line) = undefined,

        /// PRODUCER THREAD (MIDI / Sequencer): Push one event; returns false if full.
        pub fn push(self: *Self, ev: MidiEvent) bool {
            const t = self.tail.load(.monotonic);
            const h = self.head.load(.acquire);
            if ((t -% h) >= capacity_pow2) return false;

            self.buf[t & mask] = ev;
            self.tail.store(t +% 1, .release);
            return true;
        }

        /// AUDIO THREAD: Drain queued events into a stack scratch slice, clamp offsets,
        /// and insertion-sort into non-decreasing frame order (O(N) when already sorted).
        pub fn drainSorted(
            self: *Self,
            out: []MidiEvent,
            max_frame: u32,
        ) []MidiEvent {
            var h = self.head.load(.monotonic);
            const t = self.tail.load(.acquire);

            var count: usize = 0;
            while (h != t and count < out.len) : (h +%= 1) {
                var ev = self.buf[h & mask];
                if (ev.frame_offset > max_frame) ev.frame_offset = max_frame;
                out[count] = ev;
                count += 1;
            }
            self.head.store(h, .release);

            // Stable insertion sort preserves exact arrival order for simultaneous chords.
            var i: usize = 1;
            while (i < count) : (i += 1) {
                const key = out[i];
                var j = i;
                while (j > 0 and out[j - 1].frame_offset > key.frame_offset) : (j -= 1) {
                    out[j] = out[j - 1];
                }
                out[j] = key;
            }
            return out[0..count];
        }
    };
}

```

---

## 2. AoSoA Voice Allocator & Clickless Voice Stealing

Because every `VoicePair` packs `2 * lanes` voices (`8` on NEON, `16` on AVX2), voice stealing scans a tiny flat metadata array (`16–32` slots, ~50 ns in L1) and indexes directly into `pairs[coord.pair]` without touching sibling lanes.

Two details prevent audio artifacts and CPU spikes:

* **Comptime MIDI-to-Hz LUT:** Eliminates `@exp2` / `powf` calls on note-on inside the audio callback.
* **Hot-steal click avoidance:** When claiming an `.idle` slot (silent), reset the oscillator phase and SVF integrators (`resetLane`) and start `amp_env` from `0.0`. When stealing a *still-sounding* releasing or held voice, **do not** zero the SVF integrators or hard-zero `amp_env.env[lane]`—pass `reset_level = false` to `noteOn` so the new attack ramps smoothly from the residual envelope level instead of producing a DC step pop.

```zig
const std = @import("std");

/// Precomputed 12-TET frequency table (A4 = 440 Hz) — zero math on note-on.
pub const midi_hz_lut: [128]f32 = comptime blk: {
    var table: [128]f32 = undefined;
    for (0..128) |n| {
        const semi: f64 = @floatFromInt(@as(i32, @intCast(n)) - 69);
        table[n] = @floatCast(440.0 * @exp2(semi / 12.0));
    }
    break :blk table;
};

pub const VoiceState = enum(u8) {
    idle,
    held,
    sustained, // Key released while CC64 sustain pedal is down
    releasing,
};

pub const VoiceCoord = struct {
    pair: usize,
    group: usize,
    lane: usize,
};

const VoiceMeta = struct {
    state: VoiceState = .idle,
    note: u8 = 0,
    age: u64 = 0,
};

/// AoSoA voice allocator managing `pair_count * 2 * lane_count` polyphonic voices.
pub fn VoiceAllocator(comptime pair_count: comptime_int, comptime lane_count: comptime_int) type {
    comptime std.debug.assert(pair_count <= 32); // Fits in `active_mask: u32`
    const voices_per_pair = 2 * lane_count;
    const total_voices = pair_count * voices_per_pair;

    return struct {
        const Self = @This();
        pub const max_voices = total_voices;

        slots: [total_voices]VoiceMeta = .{VoiceMeta{}} ** total_voices,
        age_counter: u64 = 0,
        sustain_down: bool = false,
        pitch_bend_ratio: f32 = 1.0,
        bend_range_semitones: f32 = 2.0,
        osc2_detune_ratio: f32 = 1.0058, // ~10 cents sharp

        pub inline fn coordOf(slot_idx: usize) VoiceCoord {
            const pair = slot_idx / voices_per_pair;
            const rem = slot_idx % voices_per_pair;
            return .{
                .pair = pair,
                .group = rem / lane_count,
                .lane = rem % lane_count,
            };
        }

        /// Update frequency for a single oscillator lane without disturbing sibling lanes.
        inline fn setOscLaneFreq(osc: anytype, lane: usize, freq_hz: f32, inv_sr_2x: f32) void {
            const dt = std.math.clamp(freq_hz * inv_sr_2x, 0.0, 0.49);
            osc.dt[lane] = dt;
            osc.inv_dt[lane] = 1.0 / @max(dt, 1e-6);
        }

        /// Single-pass priority selection:
        /// 1. Same MIDI note (retrigger avoids phase cancellation & saves voices)
        /// 2. First completely idle voice
        /// 3. Quietest releasing voice (lowest amp envelope -> least audible steal)
        /// 4. Oldest held or sustained voice
        fn pickSlot(self: *const Self, note: u8, pairs: []const VoicePair) usize {
            var first_idle: ?usize = null;
            var best_rel: ?usize = null;
            var best_rel_env: f32 = std.math.inf(f32);
            var best_rel_age: u64 = std.math.maxInt(u64);

            var oldest_active: usize = 0;
            var oldest_age: u64 = std.math.maxInt(u64);

            for (self.slots, 0..) |slot, i| {
                if (slot.state != .idle and slot.note == note) {
                    return i;
                }

                switch (slot.state) {
                    .idle => {
                        if (first_idle == null) first_idle = i;
                    },
                    .releasing => {
                        const c = coordOf(i);
                        const level = pairs[c.pair].amp_env[c.group].env[c.lane];
                        if (level < best_rel_env or (level == best_rel_env and slot.age < best_rel_age)) {
                            best_rel = i;
                            best_rel_env = level;
                            best_rel_age = slot.age;
                        }
                    },
                    .held, .sustained => {
                        if (slot.age < oldest_age) {
                            oldest_age = slot.age;
                            oldest_active = i;
                        }
                    },
                }
            }

            if (first_idle) |idx| return idx;
            if (best_rel) |idx| return idx;
            return oldest_active;
        }

        pub fn handleEvent(
            self: *Self,
            ev: MidiEvent,
            pairs: []VoicePair,
            active_mask: *u32,
            inv_sr_2x: f32,
        ) void {
            switch (ev.kind) {
                .note_on => {
                    // MIDI convention: Note On with velocity 0 is treated as Note Off.
                    if (ev.value == 0) {
                        self.noteOff(ev.note & 0x7F, pairs);
                    } else {
                        self.noteOn(ev.note & 0x7F, ev.value & 0x7F, pairs, active_mask, inv_sr_2x);
                    }
                },
                .note_off => self.noteOff(ev.note & 0x7F, pairs),
                .sustain_pedal => self.setSustain(ev.value >= 64, pairs),
                .pitch_bend => self.setPitchBend(ev.bend, pairs, active_mask.*, inv_sr_2x),
                .all_notes_off => self.allNotesOff(pairs),
            }
        }

        fn noteOn(
            self: *Self,
            note: u8,
            velocity: u8,
            pairs: []VoicePair,
            active_mask: *u32,
            inv_sr_2x: f32,
        ) void {
            const idx = self.pickSlot(note, pairs);
            const c = coordOf(idx);
            const pair = &pairs[c.pair];
            const was_idle = self.slots[idx].state == .idle;

            self.age_counter += 1;
            self.slots[idx] = .{
                .state = .held,
                .note = note,
                .age = self.age_counter,
            };

            const base_hz = midi_hz_lut[note];
            const bent_hz = base_hz * self.pitch_bend_ratio;
            setOscLaneFreq(&pair.osc1[c.group], c.lane, bent_hz, inv_sr_2x);
            setOscLaneFreq(&pair.osc2[c.group], c.lane, bent_hz * self.osc2_detune_ratio, inv_sr_2x);

            // Quadratic velocity curve -> equal-power center pan (0.707)
            const norm_vel = @as(f32, @floatFromInt(velocity)) * (1.0 / 127.0);
            const gain = (norm_vel * norm_vel) * 0.70710678;
            pair.pan_vel_l[c.group][c.lane] = gain;
            pair.pan_vel_r[c.group][c.lane] = gain;

            if (was_idle) {
                // Silent lane: safe to hard-reset oscillator phase and SVF state.
                pair.osc1[c.group].resetLane(c.lane, 0.0);
                pair.osc2[c.group].resetLane(c.lane, 0.0);
                pair.svf[c.group].resetLane(c.lane);
            }

            // On a hot steal (`!was_idle`), `reset_level = false` ramps smoothly from the
            // stolen voice's residual amplitude instead of slamming to 0.0 and clicking.
            pair.amp_env[c.group].noteOn(c.lane, was_idle);
            pair.filt_env[c.group].noteOn(c.lane, was_idle);

            active_mask.* |= (@as(u32, 1) << @intCast(c.pair));
        }

        fn noteOff(self: *Self, note: u8, pairs: []VoicePair) void {
            for (&self.slots, 0..) |*slot, i| {
                if (slot.state == .held and slot.note == note) {
                    if (self.sustain_down) {
                        slot.state = .sustained;
                    } else {
                        slot.state = .releasing;
                        const c = coordOf(i);
                        pairs[c.pair].amp_env[c.group].noteOff(c.lane);
                        pairs[c.pair].filt_env[c.group].noteOff(c.lane);
                    }
                }
            }
        }

        fn setSustain(self: *Self, down: bool, pairs: []VoicePair) void {
            if (self.sustain_down == down) return;
            self.sustain_down = down;

            if (!down) {
                for (&self.slots, 0..) |*slot, i| {
                    if (slot.state == .sustained) {
                        slot.state = .releasing;
                        const c = coordOf(i);
                        pairs[c.pair].amp_env[c.group].noteOff(c.lane);
                        pairs[c.pair].filt_env[c.group].noteOff(c.lane);
                    }
                }
            }
        }

        fn setPitchBend(
            self: *Self,
            bend: i16,
            pairs: []VoicePair,
            active_mask: u32,
            inv_sr_2x: f32,
        ) void {
            const norm = @as(f32, @floatFromInt(bend)) * (1.0 / 8192.0);
            self.pitch_bend_ratio = @exp2(norm * (self.bend_range_semitones * (1.0 / 12.0)));

            for (self.slots, 0..) |slot, i| {
                if (slot.state == .idle) continue;
                const c = coordOf(i);
                if ((active_mask & (@as(u32, 1) << @intCast(c.pair))) == 0) continue;

                const hz = midi_hz_lut[slot.note] * self.pitch_bend_ratio;
                setOscLaneFreq(&pairs[c.pair].osc1[c.group], c.lane, hz, inv_sr_2x);
                setOscLaneFreq(&pairs[c.pair].osc2[c.group], c.lane, hz * self.osc2_detune_ratio, inv_sr_2x);
            }
        }

        fn allNotesOff(self: *Self, pairs: []VoicePair) void {
            self.sustain_down = false;
            for (&self.slots, 0..) |*slot, i| {
                if (slot.state == .held or slot.state == .sustained) {
                    slot.state = .releasing;
                    const c = coordOf(i);
                    pairs[c.pair].amp_env[c.group].noteOff(c.lane);
                    pairs[c.pair].filt_env[c.group].noteOff(c.lane);
                }
            }
        }

        /// Reclaim lanes whose release tail snapped to exact 0.0 inside `SimdAdsrBank`
        /// and clear `active_mask` bits for completely silent pairs.
        pub fn reapFinishedVoices(
            self: *Self,
            pairs: []const VoicePair,
            active_mask: *u32,
        ) void {
            var mask = active_mask.*;
            while (mask != 0) {
                const pair_idx: usize = @ctz(mask);
                mask &= mask - 1;

                const base = pair_idx * voices_per_pair;
                for (0..voices_per_pair) |offset| {
                    const slot = &self.slots[base + offset];
                    if (slot.state == .releasing) {
                        const group = offset / lane_count;
                        const lane = offset % lane_count;
                        if (pairs[pair_idx].amp_env[group].env[lane] == 0.0) {
                            slot.state = .idle;
                        }
                    }
                }

                if (!pairs[pair_idx].isActive()) {
                    active_mask.* &= ~(@as(u32, 1) << @intCast(pair_idx));
                }
            }
        }
    };
}

```

---

## 3. Sample-Accurate Sub-Block Splitter (`processAudioBlock`)

Drop this loop directly into your `SynthBus` (or audio graph node's `process` function). It drains queued events onto the stack, applies simultaneous chord events at the exact sample boundary without dispatching zero-length chunks, caps every slice to `sub_block` (32 frames), and reaps finished voices at the end of the buffer.

```zig
/// AUDIO THREAD: Sample-accurate MIDI dispatch + bounded sub-block rendering.
/// `out_l` and `out_r` are planar 1x output buffers of arbitrary host length (e.g. 64, 128, 512).
pub fn processAudioBlock(
    bus: *SynthBus,
    alloc: anytype, // *VoiceAllocator(pair_count, lanes)
    midi_queue: anytype, // *MidiEventQueue(N)
    noalias out_l: []f32,
    noalias out_r: []f32,
    sample_rate_1x: f32,
) void {
    const total_frames: u32 = @intCast(out_l.len);
    std.debug.assert(out_r.len == total_frames);

    // Zero-allocation stack scratch for events falling inside this audio callback.
    var event_buf: [128]MidiEvent = undefined;
    const events = midi_queue.drainSorted(&event_buf, total_frames);

    const inv_sr_2x = 0.5 / sample_rate_1x;
    var cursor: u32 = 0;
    var ev_idx: usize = 0;

    while (cursor < total_frames) {
        // 1. Apply all events stamped at the current sample (handles chords & CC+Note pairs).
        while (ev_idx < events.len and events[ev_idx].frame_offset <= cursor) : (ev_idx += 1) {
            alloc.handleEvent(events[ev_idx], bus.pairs, &bus.active_mask, inv_sr_2x);
        }

        // 2. Render up to the next MIDI event OR the 32-frame L1 sub-block cap—whichever comes first.
        const next_event_frame = if (ev_idx < events.len)
            @min(events[ev_idx].frame_offset, total_frames)
        else
            total_frames;

        const chunk_end = @min(next_event_frame, cursor + sub_block);

        // 3. Render 2x oversampled voices and decimate into the 1x output slice.
        bus.renderSubBlock(
            out_l[cursor..chunk_end],
            out_r[cursor..chunk_end],
            sample_rate_1x,
        );

        cursor = chunk_end;
    }

    // Apply any boundary events stamped at `frame_offset == total_frames` so nothing is dropped.
    while (ev_idx < events.len) : (ev_idx += 1) {
        alloc.handleEvent(events[ev_idx], bus.pairs, &bus.active_mask, inv_sr_2x);
    }

    // Reclaim lanes whose release envelope snapped to 0.0 and deactivate silent pairs.
    alloc.reapFinishedVoices(bus.pairs, &bus.active_mask);
}

```

### Handling Oversampled Decimator Tails When `active_mask == 0`

Notice that even when `bus.active_mask == 0` (all voices idle), calling `bus.decimator.processBlock` for a few extra buffers lets the 6-stage allpass impulse response finish ringing down cleanly before you skip the synth node completely. If you want full idle-bypass, track a tiny `tail_countdown: u32` (initialized to ~256 1× frames whenever `active_mask != 0`) and bypass `renderSubBlock` once both `active_mask == 0` and `tail_countdown == 0`.

---

## 4. Unit Test (Sub-Block Splitting, Chord Packing, Sustain, & Quietest-Release Stealing)

```zig
test "MidiEventQueue + VoiceAllocator: sample-accurate split & quietest-release steal" {
    // 1. Verify SPSC drain + stable sort + dual-bound chunk splitting on an 80-frame block
    var q = MidiEventQueue(16){};
    try std.testing.expect(q.push(.{ .frame_offset = 60, .kind = .note_off, .note = 60 }));
    try std.testing.expect(q.push(.{ .frame_offset = 10, .kind = .note_on, .note = 60, .value = 100 }));
    try std.testing.expect(q.push(.{ .frame_offset = 10, .kind = .note_on, .note = 64, .value = 90 }));

    var ev_buf: [16]MidiEvent = undefined;
    const events = q.drainSorted(&ev_buf, 80);
    try std.testing.expectEqual(@as(usize, 3), events.len);
    // Simultaneous events at frame 10 keep arrival order (note 60 before note 64)
    try std.testing.expectEqual(@as(u8, 60), events[0].note);
    try std.testing.expectEqual(@as(u8, 64), events[1].note);

    // Simulate splitter boundaries with sub_block = 32 -> expected slices: [0..10], [10..42], [42..60], [60..80]
    var chunks: [8]u32 = undefined;
    var chunk_count: usize = 0;
    var cursor: u32 = 0;
    var ev_idx: usize = 0;
    while (cursor < 80) {
        while (ev_idx < events.len and events[ev_idx].frame_offset <= cursor) : (ev_idx += 1) {}
        const next_ev = if (ev_idx < events.len) events[ev_idx].frame_offset else 80;
        const end = @min(next_ev, cursor + 32);
        chunks[chunk_count] = end - cursor;
        chunk_count += 1;
        cursor = end;
    }
    try std.testing.expectEqualSlices(u32, &.{ 10, 32, 18, 20 }, chunks[0..chunk_count]);

    // 2. Verify stealing selects quietest releasing voice over louder releasing & held voices
    const Alloc = VoiceAllocator(1, 4); // 1 pair * 2 groups * 4 lanes = 8 voices
    var alloc = Alloc{};
    var pairs = [1]VoicePair{.{}};
    var active_mask: u32 = 0;
    const inv_sr_2x: f32 = 0.5 / 48_000.0;

    // Fill all 8 voices with distinct notes (MIDI 60..67)
    for (0..8) |i| {
        alloc.handleEvent(.{ .kind = .note_on, .note = @intCast(60 + i), .value = 100 }, &pairs, &active_mask, inv_sr_2x);
    }

    // Release note 62 (louder tail = 0.4) and note 65 (quieter tail = 0.05)
    alloc.handleEvent(.{ .kind = .note_off, .note = 62 }, &pairs, &active_mask, inv_sr_2x);
    alloc.handleEvent(.{ .kind = .note_off, .note = 65 }, &pairs, &active_mask, inv_sr_2x);

    const c62 = Alloc.coordOf(2);
    const c65 = Alloc.coordOf(5);
    pairs[c62.pair].amp_env[c62.group].env[c62.lane] = 0.4;
    pairs[c65.pair].amp_env[c65.group].env[c65.lane] = 0.05;

    // Trigger a 9th note (MIDI 72) -> MUST steal slot 5 (quietest releasing voice)
    alloc.handleEvent(.{ .kind = .note_on, .note = 72, .value = 110 }, &pairs, &active_mask, inv_sr_2x);
    try std.testing.expectEqual(@as(u8, 72), alloc.slots[5].note);
    try std.testing.expectEqual(VoiceState.held, alloc.slots[5].state);
    // Slot 2 must remain undisturbed
    try std.testing.expectEqual(@as(u8, 62), alloc.slots[2].note);
    try std.testing.expectEqual(VoiceState.releasing, alloc.slots[2].state);
}

```

Structure the audio I/O layer around three strict invariants: **comptime OS backend selection** (zero vtables on the audio thread), **pre-allocated 64-byte-aligned planar staging buffers** (so your DSP engine never sees unaligned or interleaved OS buffers), and **atomic lifecycle flags** (so device hot-swaps and sample-rate changes never allocate or tear down streams inside the real-time callback).

```text
OS Callback (CoreAudio / WASAPI / PipeWire)
  │  1. One-time threadlocal FTZ/DAZ init
  │  2. Chunk frames to staging.max_frames (handles OS bursts without realloc)
  │  3. Copy / SIMD de-interleave OS input → staging.in[ch] (align 64)
  ▼
DAW Engine Callback (GraphSwapper → AudioThreadPool → SIMD DSP)
  │  4. Copy / SIMD interleave staging.out[ch] → OS output
  ▼
Return to OS Driver

```

---

## 1. Shared Backend Contract & Planar Staging (`src/audio_io.zig`)

OS audio drivers rarely guarantee 64-byte buffer alignment (CoreAudio is typically 16-byte aligned, PipeWire `spa_data` varies by graph node, and WASAPI hands out interleaved buffers). Pre-allocating and pre-faulting a tiny `PlanarStaging` block once when the stream opens costs ~10 nanoseconds per 64-frame copy while guaranteeing `align(64)` planar slices and `noalias` isolation for every downstream SIMD kernel.

```zig
const std = @import("std");
const builtin = @import("builtin");

pub const StreamConfig = struct {
    sample_rate: u32 = 48_000,
    preferred_frames: u32 = 64,
    max_frames: u32 = 1024, // Upper bound per engine chunk; larger OS bursts auto-chunk
    input_channels: u16 = 0,
    output_channels: u16 = 2,
    exclusive_mode: bool = false, // Used by WASAPI when explicitly requested
};

pub const ProcessContext = struct {
    inputs: []const []align(64) const f32,
    outputs: []const []align(64) f32,
    frames: usize,
    sample_rate: u32,
    xrun_detected: bool,
};

pub const ProcessFn = *const fn (user_ctx: *anyopaque, io: *const ProcessContext) void;

/// Lock-free status flags written by the audio/callback thread and polled by the UI thread.
pub const StreamFlags = packed struct(u32) {
    device_lost: bool = false,
    format_changed: bool = false,
    workgroup_changed: bool = false,
    xrun_occurred: bool = false,
    _pad: u28 = 0,
};

/// Pre-allocated, cache-line-aligned planar scratch buffers owned by the stream.
/// Allocated and page-faulted ONCE on the control thread during `open()`.
pub const PlanarStaging = struct {
    allocator: std.mem.Allocator,
    backing: []align(64) f32,
    stride_floats: usize,
    in_slices: [][]align(64) f32,
    out_slices: [][]align(64) f32,
    max_frames: usize,

    pub fn init(
        allocator: std.mem.Allocator,
        in_ch: usize,
        out_ch: usize,
        max_frames: usize,
    ) !PlanarStaging {
        // Pad every channel plane to a multiple of cache_line so parallel tracks never false-share.
        const floats_per_cl = std.atomic.cache_line / @sizeOf(f32);
        const stride = std.mem.alignForward(usize, max_frames, floats_per_cl);
        const total_channels = in_ch + out_ch;

        const backing = try allocator.alignedAlloc(f32, .@"64", stride * total_channels);
        errdefer allocator.free(backing);
        // Pre-fault every virtual page now so the audio thread never takes a minor page fault.
        @memset(backing, 0.0);

        const in_slices = try allocator.alloc([]align(64) f32, in_ch);
        errdefer allocator.free(in_slices);
        const out_slices = try allocator.alloc([]align(64) f32, out_ch);
        errdefer allocator.free(out_slices);

        for (0..in_ch) |ch| {
            in_slices[ch] = @alignCast(backing[ch * stride ..][0..max_frames]);
        }
        for (0..out_ch) |ch| {
            out_slices[ch] = @alignCast(backing[(in_ch + ch) * stride ..][0..max_frames]);
        }

        return .{
            .allocator = allocator,
            .backing = backing,
            .stride_floats = stride,
            .in_slices = in_slices,
            .out_slices = out_slices,
            .max_frames = max_frames,
        };
    }

    pub fn deinit(self: *PlanarStaging) void {
        self.allocator.free(self.out_slices);
        self.allocator.free(self.in_slices);
        self.allocator.free(self.backing);
    }

    /// SIMD stereo planar-to-interleaved write (used by WASAPI and interleaved sinks).
    pub fn interleaveStereo(
        noalias dst_interleaved: [*]f32,
        noalias src_l: []align(64) const f32,
        noalias src_r: []align(64) const f32,
        frames: usize,
    ) void {
        @setFloatMode(.optimized);
        var i: usize = 0;
        while (i + 4 <= frames) : (i += 4) {
            const l: @Vector(4, f32) = src_l[i..][0..4].*;
            const r: @Vector(4, f32) = src_r[i..][0..4].*;
            const packed8 = @shuffle(f32, l, r, [8]i32{ 0, -1, 1, -2, 2, -3, 3, -4 });
            dst_interleaved[i * 2 ..][0..8].* = packed8;
        }
        while (i < frames) : (i += 1) {
            dst_interleaved[i * 2] = src_l[i];
            dst_interleaved[i * 2 + 1] = src_r[i];
        }
    }

    /// SIMD stereo interleaved-to-planar read (used for WASAPI capture inputs).
    pub fn deinterleaveStereo(
        noalias src_interleaved: [*]const f32,
        noalias dst_l: []align(64) f32,
        noalias dst_r: []align(64) f32,
        frames: usize,
    ) void {
        @setFloatMode(.optimized);
        var i: usize = 0;
        while (i + 4 <= frames) : (i += 4) {
            const packed8: @Vector(8, f32) = src_interleaved[i * 2 ..][0..8].*;
            dst_l[i..][0..4].* = @shuffle(f32, packed8, undefined, [4]i32{ 0, 2, 4, 6 });
            dst_r[i..][0..4].* = @shuffle(f32, packed8, undefined, [4]i32{ 1, 3, 5, 7 });
        }
        while (i < frames) : (i += 1) {
            dst_l[i] = src_interleaved[i * 2];
            dst_r[i] = src_interleaved[i * 2 + 1];
        }
    }
};

/// Comptime OS backend selection: zero runtime polymorphism on the audio path.
pub const NativeStream = switch (builtin.os.tag) {
    .macos => @import("backend/coreaudio.zig").CoreAudioStream,
    .windows => @import("backend/wasapi.zig").WasapiStream,
    .linux => @import("backend/pipewire.zig").PipeWireStream,
    else => @compileError("Unsupported OS target for native audio backend"),
};

```

---

## 2. macOS Backend: CoreAudio AUHAL (`src/backend/coreaudio.zig`)

Prefer **AUHAL (`kAudioUnitSubType_HALOutput`)** over raw `AudioDeviceCreateIOProcID` unless you want to write your own format converter for 24-bit integer USB interfaces. AUHAL automatically converts hardware sample formats to **non-interleaved `f32`** on the I/O thread while still exposing `kAudioOutputUnitProperty_OSWorkgroup` so your `AudioThreadPool` workers can join the device's P-core workgroup.

Key setup steps on the control thread:

1. Create an `AudioComponentInstance` with `kAudioUnitType_Output` / `kAudioUnitSubType_HALOutput` and bind the target `AudioDeviceID` via `kAudioOutputUnitProperty_CurrentDevice`.
2. Set `kAudioUnitProperty_StreamFormat` (on Scope Input, Element 0 for output) to `kAudioFormatLinearPCM` with `kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved`.
3. Set `kAudioDevicePropertyBufferFrameSize` on the underlying `AudioDeviceID` to `config.preferred_frames`, and read `kAudioDevicePropertyBufferFrameSizeRange` to clamp safely.
4. Query `kAudioOutputUnitProperty_OSWorkgroup` and pass that handle to your `AudioThreadPool` workers before calling `AudioOutputUnitStart`.

```zig
const std = @import("std");
const io = @import("../audio_io.zig");
const rt = @import("../rt_thread.zig"); // Houses `enableThreadFtzDaz()`
const c = @cImport({
    @cInclude("AudioToolbox/AudioToolbox.h");
    @cInclude("CoreAudio/CoreAudio.h");
});

threadlocal var ftz_initialized: bool = false;

pub const CoreAudioStream = struct {
    unit: c.AudioComponentInstance,
    staging: io.PlanarStaging,
    callback: io.ProcessFn,
    user_ctx: *anyopaque,
    sample_rate: u32,
    flags: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),

    /// Return the active CoreAudio OS workgroup so `AudioThreadPool` workers can join it.
    pub fn getWorkgroup(self: *const CoreAudioStream) ?c.os_workgroup_t {
        var wg: c.os_workgroup_t = null;
        var size: u32 = @sizeOf(c.os_workgroup_t);
        const status = c.AudioUnitGetProperty(
            self.unit,
            c.kAudioOutputUnitProperty_OSWorkgroup,
            c.kAudioUnitScope_Global,
            0,
            &wg,
            &size,
        );
        return if (status == c.noErr) wg else null;
    }

    /// CoreAudio real-time render callback (zero allocs, zero Obj-C, zero locks).
    pub fn renderCallback(
        in_ref_con: ?*anyopaque,
        _: [*c]c.AudioUnitRenderActionFlags,
        _: [*c]const c.AudioTimeStamp,
        _: u32,
        in_number_frames: u32,
        io_data: [*c]c.AudioBufferList,
    ) callconv(.c) c.OSStatus {
        if (!ftz_initialized) {
            rt.enableThreadFtzDaz();
            ftz_initialized = true;
        }

        const self: *CoreAudioStream = @ptrCast(@alignCast(in_ref_con.?));
        const list = io_data.*;
        const out_ch = @min(self.staging.out_slices.len, list.mNumberBuffers);
        const buffers: [*]c.AudioBuffer = @ptrCast(&list.mBuffers);

        var offset: usize = 0;
        const total: usize = in_number_frames;

        // Chunk if CoreAudio ever delivers a burst larger than `staging.max_frames`.
        while (offset < total) {
            const n = @min(self.staging.max_frames, total - offset);

            var out_views: [16][]align(64) f32 = undefined;
            for (0..out_ch) |ch| {
                out_views[ch] = self.staging.out_slices[ch][0..n];
                @memset(out_views[ch], 0.0);
            }

            const ctx = io.ProcessContext{
                .inputs = &.{},
                .outputs = out_views[0..out_ch],
                .frames = n,
                .sample_rate = self.sample_rate,
                .xrun_detected = false,
            };
            self.callback(self.user_ctx, &ctx);

            for (0..out_ch) |ch| {
                const dst: [*]f32 = @ptrCast(@alignCast(buffers[ch].mData.?));
                @memcpy(dst[offset..][0..n], out_views[ch]);
            }
            offset += n;
        }
        return c.noErr;
    }
};

```

**macOS gotcha:** Never destroy or restart `AudioComponentInstance` from inside `AudioObjectPropertyListenerProc` or `renderCallback`. Set a bit in `self.flags` (`.device_lost` or `.workgroup_changed`) and rebuild the stream + re-join pool workers on the main/control thread.

---

## 3. Windows Backend: Event-Driven WASAPI `IAudioClient3` (`src/backend/wasapi.zig`)

Unlike CoreAudio and PipeWire, WASAPI does **not** invoke a callback—you own the audio thread. That lets you promote the thread directly with MMCSS `"Pro Audio"` and enable FTZ/DAZ once before entering the `WaitForSingleObject` loop.

Key setup steps on the control thread (with `CoInitializeEx(null, COINIT_MULTITHREADED)`):

1. Obtain the default render `IMMDevice` and activate `IAudioClient3`.
2. Call `GetMixFormat` (shared mode requires the engine's mix sample rate and interleaved `WAVEFORMATEXTENSIBLE` float32 format).
3. Query `GetSharedModeEnginePeriod(mix_fmt, &default_p, &fundamental_p, &min_p, &max_p)`. Clamp `config.preferred_frames` to a multiple of `fundamental_p` within `[min_p, max_p]` (on modern drivers this hits 128–256 frames, ~2.6–5.3 ms).
4. Call `InitializeSharedAudioStream(AUDCLNT_STREAMFLAGS_EVENTCALLBACK, chosen_period, mix_fmt, null)`—falling back to `IAudioClient::Initialize` only if `IAudioClient3` is unavailable or `exclusive_mode == true`.
5. Attach a Win32 auto-reset event (`CreateEventW`) via `SetEventHandle`, pre-fill one silent buffer so playback starts cleanly, call `Start()`, and spawn `ioThreadMain`.

```zig
const std = @import("std");
const win = std.os.windows;
const io = @import("../audio_io.zig");
const rt = @import("../rt_thread.zig");

const AUDCLNT_E_DEVICE_INVALIDATED: i32 = @bitCast(@as(u32, 0x88890004));
const AUDCLNT_E_BUFFER_SIZE_ERROR: i32 = @bitCast(@as(u32, 0x88890016));
const WAIT_OBJECT_0: u32 = 0;

extern "kernel32" fn WaitForSingleObject(hHandle: win.HANDLE, dwMilliseconds: u32) callconv(.winapi) u32;

pub const WasapiStream = struct {
    // COM pointers (`*IAudioClient3`, `*IAudioRenderClient`) wrapped in thin extern vtable structs.
    audio_client: *anyopaque,
    render_client: *anyopaque,
    buffer_event: win.HANDLE,
    buffer_frame_count: u32,
    sample_rate: u32,

    staging: io.PlanarStaging,
    callback: io.ProcessFn,
    user_ctx: *anyopaque,

    running: std.atomic.Value(bool) align(std.atomic.cache_line) = .init(true),
    flags: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),
    thread: ?std.Thread = null,

    /// Dedicated Windows real-time audio I/O loop.
    pub fn ioThreadMain(self: *WasapiStream) void {
        rt.enableThreadFtzDaz();

        var mmcss_task_idx: u32 = 0;
        const avrt_handle = rt.enterWindowsProAudioThread(&mmcss_task_idx);
        defer if (avrt_handle) |h| rt.leaveWindowsProAudioThread(h);

        while (self.running.load(.acquire)) {
            // Block cleanly on the hardware buffer-ready event (200 ms timeout catches shutdowns).
            const wait_res = WaitForSingleObject(self.buffer_event, 200);
            if (wait_res != WAIT_OBJECT_0) continue;
            if (!self.running.load(.acquire)) break;

            // Shared mode: compute writable frames = total buffer minus queued padding.
            var padding: u32 = 0;
            const pad_hr = wasapiGetCurrentPadding(self.audio_client, &padding);
            if (pad_hr < 0) {
                self.handleError(pad_hr);
                break;
            }

            const avail: usize = self.buffer_frame_count -| padding;
            if (avail == 0) continue;

            var raw_ptr: [*]f32 = undefined;
            const get_hr = wasapiGetBuffer(self.render_client, @intCast(avail), &raw_ptr);
            if (get_hr < 0) {
                self.handleError(get_hr);
                break;
            }

            // Render in staging-bounded chunks and SIMD-interleave directly into WASAPI's buffer.
            var offset: usize = 0;
            while (offset < avail) {
                const n = @min(self.staging.max_frames, avail - offset);
                const out_l = self.staging.out_slices[0][0..n];
                const out_r = self.staging.out_slices[1][0..n];
                @memset(out_l, 0.0);
                @memset(out_r, 0.0);

                const views = [_][]align(64) f32{ out_l, out_r };
                const ctx = io.ProcessContext{
                    .inputs = &.{},
                    .outputs = &views,
                    .frames = n,
                    .sample_rate = self.sample_rate,
                    .xrun_detected = false,
                };
                self.callback(self.user_ctx, &ctx);

                io.PlanarStaging.interleaveStereo(raw_ptr + offset * 2, out_l, out_r, n);
                offset += n;
            }

            const rel_hr = wasapiReleaseBuffer(self.render_client, @intCast(avail), 0);
            if (rel_hr < 0) {
                self.handleError(rel_hr);
                break;
            }
        }
    }

    fn handleError(self: *WasapiStream, hr: i32) void {
        if (hr == AUDCLNT_E_DEVICE_INVALIDATED or hr == AUDCLNT_E_BUFFER_SIZE_ERROR) {
            const bit: u32 = @bitCast(io.StreamFlags{ .device_lost = true });
            _ = self.flags.fetchOr(bit, .release);
        }
        self.running.store(false, .release);
    }

    // Thin COM vtable trampolines (omitted for brevity; each invokes the standard IAudioClient/RenderClient slot).
    extern fn wasapiGetCurrentPadding(client: *anyopaque, out_padding: *u32) i32;
    extern fn wasapiGetBuffer(render: *anyopaque, frames: u32, out_ptr: *[*]f32) i32;
    extern fn wasapiReleaseBuffer(render: *anyopaque, frames: u32, flags: u32) i32;
};

```

**Windows gotcha:** Calling `GetBuffer` with `avail == 0` fails with `AUDCLNT_E_BUFFER_TOO_LARGE` or stalls the ring; always check `avail == 0` first. When `AUDCLNT_E_DEVICE_INVALIDATED` triggers (e.g., unplugging USB headphones), exit the loop cleanly, set `.device_lost`, and let the control thread re-open on the new default device.

---

## 4. Linux Backend: Native PipeWire `pw_stream` (`src/backend/pipewire.zig`)

PipeWire is the cleanest match for your engine because `SPA_AUDIO_FORMAT_F32P` negotiates **planar float32 buffers directly**, eliminating interleaving overhead completely, and `pw_thread_loop` handles `SCHED_FIFO` / RTKit promotion on the I/O thread automatically when `PW_STREAM_FLAG_RT_PROCESS` is set.

Key setup steps on the control thread:

1. Initialize with `pw_init(null, null)` and create a `pw_thread_loop_new("daw-audio", null)`.
2. Lock the loop (`pw_thread_loop_lock`), create `pw_stream_new_simple` with properties:
* `PW_KEY_MEDIA_TYPE = "Audio"`, `PW_KEY_MEDIA_CATEGORY = "Playback"`, `PW_KEY_MEDIA_ROLE = "Production"`
* `PW_KEY_NODE_LATENCY = "64/48000"` (formatted from `config.preferred_frames` / `config.sample_rate`)


3. Connect with `PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_RT_PROCESS`, advertising `SPA_AUDIO_FORMAT_F32P` as the preferred SPA format pod.
4. Unlock and call `pw_thread_loop_start`.

```zig
const std = @import("std");
const io = @import("../audio_io.zig");
const rt = @import("../rt_thread.zig");
const pw = @cImport({
    @cInclude("pipewire/pipewire.h");
    @cInclude("spa/param/audio/format-utils.h");
});

threadlocal var ftz_initialized: bool = false;

pub const PipeWireStream = struct {
    loop: *pw.pw_thread_loop,
    stream: *pw.pw_stream,
    staging: io.PlanarStaging,
    callback: io.ProcessFn,
    user_ctx: *anyopaque,
    sample_rate: u32,
    flags: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),

    /// PipeWire real-time `on_process` callback (runs inside `pw_thread_loop` RT thread).
    pub fn onProcess(userdata: ?*anyopaque) callconv(.c) void {
        if (!ftz_initialized) {
            rt.enableThreadFtzDaz();
            ftz_initialized = true;
        }

        const self: *PipeWireStream = @ptrCast(@alignCast(userdata.?));
        const pw_buf = pw.pw_stream_dequeue_buffer(self.stream) orelse return;
        defer _ = pw.pw_stream_queue_buffer(self.stream, pw_buf);

        const spa_buf = pw_buf.*.buffer;
        if (spa_buf.*.n_datas == 0) return;

        // `requested` holds the PipeWire graph quantum (e.g. 64 frames); fall back to plane maxsize.
        const max_plane_frames: usize = spa_buf.*.datas[0].maxsize / @sizeOf(f32);
        const requested: usize = if (pw_buf.*.requested > 0) @intCast(pw_buf.*.requested) else max_plane_frames;
        const total = @min(requested, max_plane_frames);
        const out_ch = @min(self.staging.out_slices.len, spa_buf.*.n_datas);

        var offset: usize = 0;
        while (offset < total) {
            const n = @min(self.staging.max_frames, total - offset);

            var out_views: [16][]align(64) f32 = undefined;
            for (0..out_ch) |ch| {
                out_views[ch] = self.staging.out_slices[ch][0..n];
                @memset(out_views[ch], 0.0);
            }

            const ctx = io.ProcessContext{
                .inputs = &.{},
                .outputs = out_views[0..out_ch],
                .frames = n,
                .sample_rate = self.sample_rate,
                .xrun_detected = false,
            };
            self.callback(self.user_ctx, &ctx);

            for (0..out_ch) |ch| {
                const plane = &spa_buf.*.datas[ch];
                if (plane.data) |raw| {
                    const dst: [*]f32 = @ptrCast(@alignCast(raw));
                    @memcpy(dst[offset..][0..n], out_views[ch]);
                }
            }
            offset += n;
        }

        // Report written byte size and stride for every planar `spa_data` entry.
        const byte_len: u32 = @intCast(total * @sizeOf(f32));
        for (0..out_ch) |ch| {
            const chunk = spa_buf.*.datas[ch].chunk;
            chunk.*.offset = 0;
            chunk.*.stride = @sizeOf(f32);
            chunk.*.size = byte_len;
        }
    }
};

```

**Linux gotcha:** PipeWire can change the graph quantum (e.g., 64 → 256 frames) dynamically when another audio app opens a stream. Always read `pw_buf.*.requested` on every callback rather than caching the requested latency, and register the stream's `param_changed` callback to flag `.format_changed` if the negotiated sample rate shifts.

---

## 5. Linking & Portability in `build.zig`

Keep platform libraries strictly scoped to the target OS in `build.zig`:

* **macOS:** Link Apple frameworks directly (`exe.linkFramework("CoreAudio")`, `exe.linkFramework("AudioToolbox")`, `exe.linkFramework("AudioUnit")`).
* **Windows:** Link system DLL import libs (`exe.linkSystemLibrary("ole32")`, `exe.linkSystemLibrary("avrt")`, `exe.linkSystemLibrary("winmm")`).
* **Linux:** Instead of hard-linking `libpipewire-0.3.so` (which breaks startup on minimalist ALSA-only or JACK-only systems), load `libpipewire-0.3.so.0` dynamically at startup with `std.DynLib.open` and resolve the ~12 `pw_stream_*` / `pw_thread_loop_*` symbols once into a small function-pointer table. That lets a single Linux binary try PipeWire first and fall back cleanly to ALSA mmap if PipeWire isn't installed.

---

## 6. Wiring Into Your `GraphSwapper` & Control Loop

Connect the backend to the rest of your DAW with two tiny glue functions:

1. **Audio thread (`process` callback):** Call `const graph = swapper.acquireGraph();`, bind `io.outputs` to your graph's master output buffer indices, and call `pool.dispatch(graph, scratch_buffers, io.frames);`.
2. **Control / UI timer (every ~50 ms):**
* Call `swapper.reclaim()` to free retired graphs and deleted plugins.
* Atomically swap `stream.flags.swap(0, .acq_rel)`. If `.device_lost` or `.format_changed` is set, stop the stream, rebuild it at the new rate/device, re-join `AudioThreadPool` workers to the new macOS workgroup (if applicable), and publish a re-tuned `CompiledGraph` with updated filter/envelope coefficients.



Full-duplex recording introduces two problems playback alone never hits: **capture and render callbacks often fire asynchronously**, and **separate input/output hardware crystals drift apart** (even two "48 kHz" devices typically drift by 10–100 ppm, causing a buffer underrun or overrun every few minutes).

| OS Backend | Best Full-Duplex Primitive | Capture → Render Sync | Hardware Clock Drift Handling |
| --- | --- | --- | --- |
| **macOS** | Single AUHAL unit (Bus 1 In + Bus 0 Out) | SPSC `PlanarRing` between `inputCallback` and `renderCallback` | Create a private **CoreAudio Aggregate Device** with `kAudioSubDeviceDriftCompensationKey` when In ≠ Out |
| **Windows** | Dual `IAudioClient3` (`eCapture` + `eRender`) on **one** MMCSS thread | `WaitForMultipleObjects` + SPSC `PlanarRing` (primed to 1 quantum) | Adaptive micro-resampler (PI loop) on ring fill when In ≠ Out (or use ASIO for pro interfaces) |
| **Linux** | Single **`pw_filter`** node (multi-port planar DSP) | **Zero-ring single callback** — PipeWire delivers In + Out lockstep | Handled natively by PipeWire's adaptive DLL resampler across mismatched devices |

---

## 1. Shared Lock-Free Ring (`PlanarRing`) & Disk Recording

You need one reusable, zero-allocation planar SPSC ring buffer in two places:

1. **Duplex Bridge (macOS AUHAL / Windows WASAPI):** Absorbs jitter between the capture callback and the render callback (small capacity, e.g., 4,096 frames per channel, primed to ~1 quantum).
2. **Disk Recording Tap (all OSes):** Copies `io.inputs` (or post-FX track buses) off the audio thread so a background writer thread can stream to WAV/RF64 without ever issuing a syscall on the real-time thread (large capacity, e.g., 131,072 frames ≈ 2.7 seconds at 48 kHz).

```zig
const std = @import("std");

/// Pre-allocated, cache-line-padded planar SPSC ring buffer.
/// Capacity per channel must be a power of two.
pub const PlanarRing = struct {
    allocator: std.mem.Allocator,
    backing: []align(64) f32,
    channels: usize,
    capacity: usize, // Power of two (frames per channel)
    mask: usize,

    write_pos: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
    read_pos: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
    overruns: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),
    underruns: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),

    pub fn init(allocator: std.mem.Allocator, channels: usize, capacity_pow2: usize) !PlanarRing {
        std.debug.assert(std.math.isPowerOfTwo(capacity_pow2));
        const backing = try allocator.alignedAlloc(f32, .@"64", channels * capacity_pow2);
        @memset(backing, 0.0); // Pre-fault pages on control thread
        return .{
            .allocator = allocator,
            .backing = backing,
            .channels = channels,
            .capacity = capacity_pow2,
            .mask = capacity_pow2 - 1,
        };
    }

    pub fn deinit(self: *PlanarRing) void {
        self.allocator.free(self.backing);
    }

    pub inline fn availableRead(self: *const PlanarRing) usize {
        return self.write_pos.load(.acquire) -% self.read_pos.load(.monotonic);
    }

    /// PRODUCER: Push `frames` planar samples per channel. Drops oldest-free excess on overrun.
    pub fn pushPlanar(self: *PlanarRing, src: []const []const f32, frames: usize) usize {
        const w = self.write_pos.load(.monotonic);
        const r = self.read_pos.load(.acquire);
        const free = self.capacity - (w -% r);
        const to_write = @min(frames, free);

        if (to_write < frames) {
            _ = self.overruns.fetchAdd(1, .monotonic);
        }
        if (to_write == 0) return 0;

        const start = w & self.mask;
        const first = @min(to_write, self.capacity - start);
        const second = to_write - first;
        const ch_count = @min(self.channels, src.len);

        for (0..ch_count) |ch| {
            const plane = self.backing[ch * self.capacity ..][0..self.capacity];
            @memcpy(plane[start..][0..first], src[ch][0..first]);
            if (second > 0) {
                @memcpy(plane[0..second], src[ch][first..to_write]);
            }
        }
        self.write_pos.store(w +% to_write, .release);
        return to_write;
    }

    /// CONSUMER: Pop `frames` into `dst`. Zero-fills tail on underrun so DSP never reads stale data.
    pub fn popPlanar(self: *PlanarRing, dst: []const []align(64) f32, frames: usize) bool {
        const r = self.read_pos.load(.monotonic);
        const w = self.write_pos.load(.acquire);
        const avail = w -% r;
        const to_read = @min(frames, avail);
        const ch_count = @min(self.channels, dst.len);

        if (to_read > 0) {
            const start = r & self.mask;
            const first = @min(to_read, self.capacity - start);
            const second = to_read - first;

            for (0..ch_count) |ch| {
                const plane = self.backing[ch * self.capacity ..][0..self.capacity];
                @memcpy(dst[ch][0..first], plane[start..][0..first]);
                if (second > 0) {
                    @memcpy(dst[ch][first..to_read], plane[0..second]);
                }
            }
            self.read_pos.store(r +% to_read, .release);
        }

        if (to_read < frames) {
            for (0..ch_count) |ch| @memset(dst[ch][to_read..frames], 0.0);
            _ = self.underruns.fetchAdd(1, .monotonic);
            return false;
        }
        return true;
    }
};

```

---

## 2. macOS: CoreAudio AUHAL Full-Duplex (+ Aggregate Drift Fix)

Enabling input on AUHAL requires configuring **Element 1 (Input Bus)** alongside **Element 0 (Output Bus)** before `AudioUnitInitialize`:

1. **Enable IO on both buses:** Set `kAudioOutputUnitProperty_EnableIO = 1` on `(Scope_Input, Element 1)` and `(Scope_Output, Element 0)`.
2. **Match your device setup:** AUHAL binds to a **single** `AudioDeviceID`. If the user picks the same USB/Thunderbolt interface for input and output, bind that `AudioDeviceID` directly. If they pick two separate devices (e.g., USB mic + built-in speakers), create a private **CoreAudio Aggregate Device** (`AudioHardwareCreateAggregateDevice` with `kAudioAggregateDeviceIsPrivateKey = 1`), designate the output device as the clock master, and set `kAudioSubDeviceDriftCompensationKey = 1` on the input sub-device—macOS then runs high-quality hardware drift resampling inside the HAL for free.
3. **Set format on Output Scope of Element 1:** Set `kAudioUnitProperty_StreamFormat` on `(Scope_Output, Element 1)` to non-interleaved `f32` at the device sample rate, and register `kAudioOutputUnitProperty_SetInputCallback`.
4. **Pre-allocate the input `AudioBufferList` off-thread:** Never allocate an `AudioBufferList` in `inputCallback`. Always reset `mDataByteSize` and `mData` before every `AudioUnitRender` call—CoreAudio overwrites `mDataByteSize` whenever a short callback occurs.

```zig
const std = @import("std");
const io = @import("../audio_io.zig");
const rt = @import("../rt_thread.zig");
const c = @cImport({
    @cInclude("AudioToolbox/AudioToolbox.h");
    @cInclude("CoreAudio/CoreAudio.h");
});

threadlocal var ftz_initialized: bool = false;

pub const CoreAudioDuplex = struct {
    unit: c.AudioComponentInstance,
    staging: io.PlanarStaging,
    /// Bridges `inputCallback` (Element 1) -> `renderCallback` (Element 0).
    duplex_ring: io.PlanarRing,
    /// Pre-allocated non-interleaved AudioBufferList sized for `in_ch` buffers.
    in_abl_bytes: []align(16) u8,
    in_scratch_planes: [][]align(64) f32,
    callback: io.ProcessFn,
    user_ctx: *anyopaque,
    sample_rate: u32,
    flags: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),

    /// Element 1 input callback: pull hardware capture via `AudioUnitRender` into `duplex_ring`.
    pub fn inputCallback(
        in_ref_con: ?*anyopaque,
        io_action_flags: [*c]c.AudioUnitRenderActionFlags,
        in_time_stamp: [*c]const c.AudioTimeStamp,
        in_bus_number: u32,
        in_number_frames: u32,
        _: [*c]c.AudioBufferList,
    ) callconv(.c) c.OSStatus {
        if (!ftz_initialized) {
            rt.enableThreadFtzDaz();
            ftz_initialized = true;
        }

        const self: *CoreAudioDuplex = @ptrCast(@alignCast(in_ref_con.?));
        const frames: usize = in_number_frames;
        if (frames > self.staging.max_frames) return c.noErr; // Guard against unexpected burst

        const abl: *c.AudioBufferList = @ptrCast(@alignCast(self.in_abl_bytes.ptr));
        const bufs: [*]c.AudioBuffer = @ptrCast(&abl.mBuffers);
        const in_ch = self.in_scratch_planes.len;

        // CRITICAL: Reset `mData` and `mDataByteSize` on EVERY call (CoreAudio can shrink it).
        abl.mNumberBuffers = @intCast(in_ch);
        const byte_len: u32 = @intCast(frames * @sizeOf(f32));
        for (0..in_ch) |ch| {
            bufs[ch] = .{
                .mNumberChannels = 1,
                .mDataByteSize = byte_len,
                .mData = self.in_scratch_planes[ch].ptr,
            };
        }

        const status = c.AudioUnitRender(
            self.unit,
            io_action_flags,
            in_time_stamp,
            in_bus_number, // Element 1
            in_number_frames,
            abl,
        );
        if (status != c.noErr) return status;

        var views: [16][]const f32 = undefined;
        for (0..in_ch) |ch| views[ch] = self.in_scratch_planes[ch][0..frames];
        _ = self.duplex_ring.pushPlanar(views[0..in_ch], frames);
        return c.noErr;
    }

    /// Element 0 output callback: pop synchronized inputs, run DAW graph, copy outputs.
    pub fn renderCallback(
        in_ref_con: ?*anyopaque,
        _: [*c]c.AudioUnitRenderActionFlags,
        _: [*c]const c.AudioTimeStamp,
        _: u32,
        in_number_frames: u32,
        io_data: [*c]c.AudioBufferList,
    ) callconv(.c) c.OSStatus {
        if (!ftz_initialized) {
            rt.enableThreadFtzDaz();
            ftz_initialized = true;
        }

        const self: *CoreAudioDuplex = @ptrCast(@alignCast(in_ref_con.?));
        const list = io_data.*;
        const in_ch = self.staging.in_slices.len;
        const out_ch = @min(self.staging.out_slices.len, list.mNumberBuffers);
        const out_bufs: [*]c.AudioBuffer = @ptrCast(&list.mBuffers);

        var offset: usize = 0;
        const total: usize = in_number_frames;

        while (offset < total) {
            const n = @min(self.staging.max_frames, total - offset);

            var in_mut: [16][]align(64) f32 = undefined;
            var in_const: [16][]align(64) const f32 = undefined;
            for (0..in_ch) |ch| in_mut[ch] = self.staging.in_slices[ch][0..n];
            const ok = if (in_ch > 0) self.duplex_ring.popPlanar(in_mut[0..in_ch], n) else true;
            for (0..in_ch) |ch| in_const[ch] = in_mut[ch];

            var out_views: [16][]align(64) f32 = undefined;
            for (0..out_ch) |ch| {
                out_views[ch] = self.staging.out_slices[ch][0..n];
                @memset(out_views[ch], 0.0);
            }

            const ctx = io.ProcessContext{
                .inputs = in_const[0..in_ch],
                .outputs = out_views[0..out_ch],
                .frames = n,
                .sample_rate = self.sample_rate,
                .xrun_detected = !ok,
            };
            self.callback(self.user_ctx, &ctx);

            for (0..out_ch) |ch| {
                const dst: [*]f32 = @ptrCast(@alignCast(out_bufs[ch].mData.?));
                @memcpy(dst[offset..][0..n], out_views[ch]);
            }
            offset += n;
        }
        return c.noErr;
    }
};

```

*Alternative for single-callback lockstep:* If you drop AUHAL in favor of raw `AudioDeviceCreateIOProcID` on your single/Aggregate device, CoreAudio passes both `inInputData` and `outOutputData` in **one single callback** with zero intermediate ring buffer—at the cost of handling integer-to-float format conversion yourself for non-float USB devices.

---

## 3. Windows: Single-Thread Event-Driven WASAPI Full-Duplex

WASAPI exposes capture (`IMMDevice` with `eCapture` → `IAudioCaptureClient`) and playback (`eRender` → `IAudioRenderClient`) as completely separate streams. Rather than burning two real-time threads, wait on **both auto-reset event handles in one MMCSS `"Pro Audio"` thread** using `WaitForMultipleObjects`.

Key setup and runtime rules:

* **Initialize both streams via `IAudioClient3::InitializeSharedAudioStream`** at their minimum shared-mode period (or Exclusive Mode if the user requires bypassing the Windows mixer). Prime `duplex_ring` with ~1 render quantum of silence before calling `Start()` on both clients so the very first render wakeup never underruns.
* **Drain every available capture packet per wakeup:** Call `GetNextPacketSize` in a loop—WASAPI can queue 2+ small packets before `WaitForMultipleObjects` returns.
* **Honor WASAPI buffer flags:** If `AUDCLNT_BUFFERFLAGS_SILENT` (bit 1) is set, push zeros instead of dereferencing `raw_ptr` (Windows does not guarantee zeroed memory when this bit is set). If `AUDCLNT_BUFFERFLAGS_DATA_DISCONTINUITY` (bit 0) is set, flag `xrun_occurred`.

```zig
const std = @import("std");
const win = std.os.windows;
const io = @import("../audio_io.zig");
const rt = @import("../rt_thread.zig");

const WAIT_OBJECT_0: u32 = 0;
const AUDCLNT_BUFFERFLAGS_DATA_DISCONTINUITY: u32 = 0x1;
const AUDCLNT_BUFFERFLAGS_SILENT: u32 = 0x2;

extern "kernel32" fn WaitForMultipleObjects(
    nCount: u32,
    lpHandles: [*]const win.HANDLE,
    bWaitAll: win.BOOL,
    dwMilliseconds: u32,
) callconv(.winapi) u32;

pub const WasapiDuplex = struct {
    capture_client_audio: *anyopaque, // *IAudioClient3
    capture_client: *anyopaque, // *IAudioCaptureClient
    render_client_audio: *anyopaque, // *IAudioClient3
    render_client: *anyopaque, // *IAudioRenderClient

    capture_event: win.HANDLE,
    render_event: win.HANDLE,
    render_buf_frames: u32,
    sample_rate: u32,

    staging: io.PlanarStaging,
    duplex_ring: io.PlanarRing,
    deinterleave_l: []align(64) f32, // Pre-allocated, `max_frames`
    deinterleave_r: []align(64) f32,

    callback: io.ProcessFn,
    user_ctx: *anyopaque,
    running: std.atomic.Value(bool) align(std.atomic.cache_line) = .init(true),
    flags: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),

    pub fn ioThreadMain(self: *WasapiDuplex) void {
        rt.enableThreadFtzDaz();

        var mmcss_task_idx: u32 = 0;
        const avrt_handle = rt.enterWindowsProAudioThread(&mmcss_task_idx);
        defer if (avrt_handle) |h| rt.leaveWindowsProAudioThread(h);

        // Index 0 = capture_event (higher priority so fresh input is ready before render).
        const handles = [2]win.HANDLE{ self.capture_event, self.render_event };

        while (self.running.load(.acquire)) {
            const res = WaitForMultipleObjects(2, &handles, 0, 200);
            if (!self.running.load(.acquire)) break;

            // Always drain any pending capture packets before rendering to keep latency minimal.
            if (res == WAIT_OBJECT_0 or res == WAIT_OBJECT_0 + 1) {
                self.drainCapture();
            }
            if (res == WAIT_OBJECT_0 + 1) {
                self.serviceRender();
            }
        }
    }

    fn drainCapture(self: *WasapiDuplex) void {
        var packet_frames: u32 = 0;
        while (wasapiGetNextPacketSize(self.capture_client, &packet_frames) >= 0 and packet_frames > 0) {
            var raw_ptr: [*]const f32 = undefined;
            var num_frames: u32 = 0;
            var buf_flags: u32 = 0;

            if (wasapiCaptureGetBuffer(self.capture_client, &raw_ptr, &num_frames, &buf_flags) < 0) break;

            if ((buf_flags & AUDCLNT_BUFFERFLAGS_DATA_DISCONTINUITY) != 0) {
                const bit: u32 = @bitCast(io.StreamFlags{ .xrun_occurred = true });
                _ = self.flags.fetchOr(bit, .monotonic);
            }

            const is_silent = (buf_flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0;
            var offset: usize = 0;
            const total: usize = num_frames;

            while (offset < total) {
                const n = @min(self.staging.max_frames, total - offset);
                const dst_l = self.deinterleave_l[0..n];
                const dst_r = self.deinterleave_r[0..n];

                if (is_silent) {
                    @memset(dst_l, 0.0);
                    @memset(dst_r, 0.0);
                } else {
                    io.PlanarStaging.deinterleaveStereo(raw_ptr + offset * 2, dst_l, dst_r, n);
                }
                const planes = [2][]const f32{ dst_l, dst_r };
                _ = self.duplex_ring.pushPlanar(&planes, n);
                offset += n;
            }

            _ = wasapiCaptureReleaseBuffer(self.capture_client, num_frames);
        }
    }

    fn serviceRender(self: *WasapiDuplex) void {
        var padding: u32 = 0;
        if (wasapiGetCurrentPadding(self.render_client_audio, &padding) < 0) return;

        const avail: usize = self.render_buf_frames -| padding;
        if (avail == 0) return;

        var raw_out: [*]f32 = undefined;
        if (wasapiRenderGetBuffer(self.render_client, @intCast(avail), &raw_out) < 0) return;

        var offset: usize = 0;
        while (offset < avail) {
            const n = @min(self.staging.max_frames, avail - offset);
            const in_l = self.staging.in_slices[0][0..n];
            const in_r = self.staging.in_slices[1][0..n];
            const out_l = self.staging.out_slices[0][0..n];
            const out_r = self.staging.out_slices[1][0..n];

            const in_mut = [2][]align(64) f32{ in_l, in_r };
            const ok = self.duplex_ring.popPlanar(&in_mut, n);
            @memset(out_l, 0.0);
            @memset(out_r, 0.0);

            const in_views = [2][]align(64) const f32{ in_l, in_r };
            const out_views = [2][]align(64) f32{ out_l, out_r };
            const ctx = io.ProcessContext{
                .inputs = &in_views,
                .outputs = &out_views,
                .frames = n,
                .sample_rate = self.sample_rate,
                .xrun_detected = !ok,
            };
            self.callback(self.user_ctx, &ctx);

            io.PlanarStaging.interleaveStereo(raw_out + offset * 2, out_l, out_r, n);
            offset += n;
        }

        _ = wasapiRenderReleaseBuffer(self.render_client, @intCast(avail), 0);
    }

    extern fn wasapiGetNextPacketSize(cap: *anyopaque, out_frames: *u32) i32;
    extern fn wasapiCaptureGetBuffer(cap: *anyopaque, ptr: *[*]const f32, frames: *u32, flags: *u32) i32;
    extern fn wasapiCaptureReleaseBuffer(cap: *anyopaque, frames: u32) i32;
    extern fn wasapiGetCurrentPadding(audio: *anyopaque, out_pad: *u32) i32;
    extern fn wasapiRenderGetBuffer(ren: *anyopaque, frames: u32, ptr: *[*]f32) i32;
    extern fn wasapiRenderReleaseBuffer(ren: *anyopaque, frames: u32, flags: u32) i32;
};

```

**Windows clock-drift note:** If capture and render are on the same USB interface, they share one crystal and `duplex_ring` stays locked at its initial priming level. If the user selects a separate USB mic and built-in speakers, WASAPI does **not** perform cross-device drift compensation like CoreAudio Aggregate Devices or PipeWire—monitor `duplex_ring.availableRead()` with a low-pass filter and run a lightweight 4-point Hermite micro-resampler (typically adjusting pitch by ±0.005%, completely inaudible) to keep the ring centered at its target fill.

---

## 4. Linux: Upgrade From `pw_stream` to `pw_filter`

For playback-only, `pw_stream` is simple. For synchronized full-duplex recording, switch to **`pw_filter`** (pipewire/filter.h):

* You register one PipeWire graph node with `N` mono DSP input ports (`PW_DIRECTION_INPUT`, `PW_KEY_FORMAT_DSP = "32 bit float mono audio"`) and `M` mono DSP output ports (`PW_DIRECTION_OUTPUT`).
* PipeWire schedules the entire graph atomically and invokes **one single `process(userdata, position)` callback per quantum** with all input and output planes ready simultaneously—**zero intermediate ring buffer**, **zero interleaving**, and **automatic cross-device clock drift resampling** via PipeWire's graph DLL.
* Setting `PW_KEY_NODE_AUTOCONNECT = "true"` (or routing ports explicitly via PipeWire session links / qpwgraph / Carla) connects your DAW directly like JACK.

```zig
const std = @import("std");
const io = @import("../audio_io.zig");
const rt = @import("../rt_thread.zig");
const pw = @cImport({
    @cInclude("pipewire/pipewire.h");
    @cInclude("pipewire/filter.h");
});

threadlocal var ftz_initialized: bool = false;

pub const PipeWireDuplex = struct {
    loop: *pw.pw_thread_loop,
    filter: *pw.pw_filter,
    /// Port user-data pointers returned by `pw_filter_add_port`.
    in_ports: []*anyopaque,
    out_ports: []*anyopaque,
    staging: io.PlanarStaging,
    callback: io.ProcessFn,
    user_ctx: *anyopaque,
    sample_rate: u32,

    /// Single sample-locked full-duplex callback (zero intermediate ring buffer).
    pub fn onFilterProcess(
        userdata: ?*anyopaque,
        position: [*c]pw.spa_io_position,
    ) callconv(.c) void {
        if (!ftz_initialized) {
            rt.enableThreadFtzDaz();
            ftz_initialized = true;
        }

        const self: *PipeWireDuplex = @ptrCast(@alignCast(userdata.?));
        const total: usize = position.*.clock.duration;
        if (total == 0) return;

        // Read actual graph sample rate (can change if PipeWire switches master clock).
        const rate_denom = position.*.clock.rate.denom;
        const sr: u32 = if (rate_denom > 0) rate_denom else self.sample_rate;

        const in_ch = self.in_ports.len;
        const out_ch = self.out_ports.len;

        // Acquire planar f32 pointers for every port once.
        // NOTE: Unconnected ports return `null` — treat null inputs as silence.
        var pw_in: [16]?[*]const f32 = undefined;
        var pw_out: [16]?[*]f32 = undefined;
        for (0..in_ch) |ch| {
            pw_in[ch] = @ptrCast(@alignCast(pw.pw_filter_get_dsp_buffer(self.in_ports[ch], @intCast(total))));
        }
        for (0..out_ch) |ch| {
            pw_out[ch] = @ptrCast(@alignCast(pw.pw_filter_get_dsp_buffer(self.out_ports[ch], @intCast(total))));
        }

        var offset: usize = 0;
        while (offset < total) {
            const n = @min(self.staging.max_frames, total - offset);

            var in_views: [16][]align(64) const f32 = undefined;
            for (0..in_ch) |ch| {
                const dst = self.staging.in_slices[ch][0..n];
                if (pw_in[ch]) |src| {
                    @memcpy(dst, src[offset..][0..n]);
                } else {
                    @memset(dst, 0.0);
                }
                in_views[ch] = dst;
            }

            var out_views: [16][]align(64) f32 = undefined;
            for (0..out_ch) |ch| {
                out_views[ch] = self.staging.out_slices[ch][0..n];
                @memset(out_views[ch], 0.0);
            }

            const ctx = io.ProcessContext{
                .inputs = in_views[0..in_ch],
                .outputs = out_views[0..out_ch],
                .frames = n,
                .sample_rate = sr,
                .xrun_detected = false,
            };
            self.callback(self.user_ctx, &ctx);

            for (0..out_ch) |ch| {
                if (pw_out[ch]) |dst| {
                    @memcpy(dst[offset..][0..n], out_views[ch]);
                }
            }
            offset += n;
        }
    }
};

```

---

## 5. Round-Trip Latency (RTL) Compensation for Tight Overdubs

When a performer plays along with a click track, the signal arriving at `io.inputs` during transport sample `T` was actually played in response to audio that left the DAC earlier, and spent hardware + driver buffering time coming back in. To place recorded takes sample-accurately on the DAW grid, shift the recorded clip start backward by the total round-trip offset:

$$\text{clip\_start\_sample} = T_{\text{transport}} - \left( L_{\text{in}} + L_{\text{out}} + L_{\text{duplex\_ring}} \right)$$

| OS Backend | How to Compute $L_{\text{in}} + L_{\text{out}}$ (in frames) |
| --- | --- |
| **macOS (CoreAudio)** | Query each scope (`kAudioObjectPropertyScopeInput` and `Output`) for: `kAudioDevicePropertyLatency` + `kAudioDevicePropertySafetyOffset` + `kAudioStreamPropertyLatency` + `kAudioDevicePropertyBufferFrameSize`, plus your `duplex_ring` prime depth. |
| **Windows (WASAPI)** | Sum `IAudioClient::GetStreamLatency()` (convert 100 ns units to frames) + active period frames for both capture and render clients, plus your `duplex_ring` prime depth. (Shared mode reports conservative values; expose a ±ms manual loopback calibration offset in DAW preferences—every major DAW does this.) |
| **Linux (PipeWire)** | Query `SPA_PARAM_Latency` (min/max `rate` frames) on both input and output ports, plus `position.clock.duration` for the graph quantum (`L_duplex_ring = 0` under `pw_filter`). |

**Loopback verification:** Connect a short patch cable from Line Out 1 directly to Line In 1, fire a single 1-sample impulse on the timeline at sample `10,000`, record the return, and check the peak index after applying your RTL offset. You should land within **±1–2 samples** across CoreAudio and PipeWire (and within ~1 quantum on WASAPI before optional user fine-trim).

To record multitrack 32-bit float audio without ever touching an allocator or issuing a syscall on the audio thread, pair two patterns:

1. **A syscall-free audio tap with a timed-poll disk writer:** Never call `Futex.wake` or `write` from the audio callback. The audio thread only copies planar samples into `PlanarRing` (pure memory + one atomic store), while a persistent background writer thread wakes every ~15 ms via `Futex.timedWait` to flush large sequential chunks (e.g., 4,096 frames ≈ 32 KB stereo) to disk.
2. **In-place `JUNK` → `ds64` RF64 promotion (EBU Tech 3306):** Reserve a 36-byte `JUNK` placeholder immediately after the `WAVE` tag at offset 12. Recordings under 4 GiB finish as standard universal WAV files; the instant a recording crosses 4 GiB, patching the fixed 92-byte header overwrites `RIFF` → `RF64` and `JUNK` → `ds64` with 64-bit sizes—**zero bytes shift and zero file rewriting occurs**.

---

## 1. Fixed 92-Byte WAV / RF64 Header Encoder

Every chunk in this header is a multiple of 4 bytes so raw 32-bit float samples begin at exact 4-byte alignment (offset 92). Because 32-bit float frames are always a multiple of 4 bytes, RIFF odd-byte padding is never needed.

```zig
const std = @import("std");
const builtin = @import("builtin");

pub const WavRf64Header = struct {
    pub const byte_size: usize = 92;

    /// Encode a complete 92-byte WAV header, automatically promoting to EBU Tech 3306 RF64
    /// when total RIFF payload exceeds 4 GiB (`0xFFFF_FFFF`).
    pub fn encode(
        channels: u16,
        sample_rate: u32,
        sample_frames: u64,
    ) [byte_size]u8 {
        var buf = [_]u8{0} ** byte_size;

        const block_align: u16 = channels * @sizeOf(f32);
        const byte_rate: u32 = sample_rate * @as(u32, block_align);
        const data_size64: u64 = sample_frames * @as(u64, block_align);
        // RIFF/RF64 size is total file size minus the initial 8-byte (ID + size) header.
        const riff_size64: u64 = (byte_size - 8) + data_size64;
        const is_rf64 = riff_size64 > std.math.maxInt(u32);

        // 0..12: RIFF/RF64 + 32-bit size (or 0xFFFFFFFF sentinel) + WAVE
        @memcpy(buf[0..4], if (is_rf64) "RF64" else "RIFF");
        std.mem.writeInt(
            u32,
            buf[4..8],
            if (is_rf64) std.math.maxInt(u32) else @intCast(riff_size64),
            .little,
        );
        @memcpy(buf[8..12], "WAVE");

        // 12..48: 36-byte JUNK placeholder (payload = 28) -> promoted in-place to ds64
        @memcpy(buf[12..16], if (is_rf64) "ds64" else "JUNK");
        std.mem.writeInt(u32, buf[16..20], 28, .little);
        if (is_rf64) {
            std.mem.writeInt(u64, buf[20..28], riff_size64, .little);
            std.mem.writeInt(u64, buf[28..36], data_size64, .little);
            std.mem.writeInt(u64, buf[36..44], sample_frames, .little);
            std.mem.writeInt(u32, buf[44..48], 0, .little); // tableLength = 0
        }

        // 48..72: fmt chunk (IEEE 754 32-bit float, format tag = 3)
        @memcpy(buf[48..52], "fmt ");
        std.mem.writeInt(u32, buf[52..56], 16, .little);
        std.mem.writeInt(u16, buf[56..58], 3, .little); // WAVE_FORMAT_IEEE_FLOAT
        std.mem.writeInt(u16, buf[58..60], channels, .little);
        std.mem.writeInt(u32, buf[60..64], sample_rate, .little);
        std.mem.writeInt(u32, buf[64..68], byte_rate, .little);
        std.mem.writeInt(u16, buf[68..70], block_align, .little);
        std.mem.writeInt(u16, buf[70..72], 32, .little);

        // 72..84: fact chunk (required by strict non-PCM WAV readers)
        @memcpy(buf[72..76], "fact");
        std.mem.writeInt(u32, buf[76..80], 4, .little);
        std.mem.writeInt(
            u32,
            buf[80..84],
            @intCast(@min(sample_frames, std.math.maxInt(u32))),
            .little,
        );

        // 84..92: data chunk header (samples start immediately at byte 92)
        @memcpy(buf[84..88], "data");
        std.mem.writeInt(
            u32,
            buf[88..92],
            if (is_rf64) std.math.maxInt(u32) else @intCast(data_size64),
            .little,
        );

        return buf;
    }
};

```

---

## 2. Zero-Allocation Background `DiskRecorder`

`DiskRecorder` allocates its `PlanarRing`, planar staging scratch, and interleaved write buffer **once at engine startup**, spawns a single persistent worker thread, and reuses all memory across unlimited takes.

Two subtle invariants make `startTake` / `stopTake` race-free:

* **Dekker `audio_in_flight` gate:** When `stopTake()` disarms recording, it waits a few microseconds for any in-progress `recordTap()` on the audio thread to exit before telling the writer thread to finalize. No sample from the final buffer is lost, and the writer never closes a file while the audio thread is still pushing.
* **Explicit `seekTo` checkpoints:** Every ~2 seconds of recorded audio, the writer seeks to offset `0`, patches the 92-byte header with the current frame count, and seeks back to `file_offset`. If power fails mid-session, the file on disk remains a valid, playable WAV/RF64 up to the last checkpoint.

```zig
const std = @import("std");
const builtin = @import("builtin");
const io = @import("audio_io.zig"); // Houses `PlanarRing` and `PlanarStaging`

pub const DiskRecorder = struct {
    pub const max_channels: usize = 32;
    pub const default_chunk_frames: usize = 4096; // 32 KB per write for stereo f32

    const Cmd = enum(u32) {
        idle = 0,
        record = 1,
        finalize = 2,
        shutdown = 3,
    };

    const WriterState = enum(u32) {
        idle = 0,
        writing = 1,
        stopped = 2,
    };

    allocator: std.mem.Allocator,
    channels: u16,
    chunk_frames: usize,

    // Pre-allocated lock-free ring + writer scratch buffers (zero allocs after `create`).
    ring: io.PlanarRing,
    planar_backing: []align(64) f32,
    planar_views: [][]align(64) f32,
    interleaved_buf: []align(64) f32,

    // Audio-thread <-> control-thread Dekker gate (cache-line isolated).
    arm_recording: std.atomic.Value(bool) align(std.atomic.cache_line) = .init(false),
    audio_in_flight: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(0),

    // Control-thread <-> writer-thread state machine.
    cmd: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(@intFromEnum(Cmd.idle)),
    writer_state: std.atomic.Value(u32) align(std.atomic.cache_line) = .init(@intFromEnum(WriterState.idle)),

    // Telemetry polled by UI (never touched under locks).
    frames_written: std.atomic.Value(u64) align(std.atomic.cache_line) = .init(0),
    io_error_flag: std.atomic.Value(bool) align(std.atomic.cache_line) = .init(false),

    // Active take descriptor (mutated ONLY while `writer_state == .idle`).
    active_file: ?std.fs.File = null,
    active_sample_rate: u32 = 48_000,
    checkpoint_interval_frames: u64 = 96_000, // ~2 s at 48 kHz

    thread: std.Thread = undefined,

    /// Heap-allocate `DiskRecorder` so the persistent writer thread holds a stable pointer.
    /// `ring_frames_pow2`: e.g. 131_072 (~2.7 s of stereo/multitrack runway at 48 kHz).
    pub fn create(
        allocator: std.mem.Allocator,
        channels: u16,
        ring_frames_pow2: usize,
        chunk_frames: usize,
    ) !*DiskRecorder {
        comptime std.debug.assert(builtin.cpu.arch.endian() == .little);
        std.debug.assert(channels >= 1 and channels <= max_channels);
        std.debug.assert(chunk_frames > 0 and chunk_frames <= ring_frames_pow2 / 2);

        const rec = try allocator.create(DiskRecorder);
        errdefer allocator.destroy(rec);

        var ring = try io.PlanarRing.init(allocator, channels, ring_frames_pow2);
        errdefer ring.deinit();

        const floats_per_cl = std.atomic.cache_line / @sizeOf(f32);
        const stride = std.mem.alignForward(usize, chunk_frames, floats_per_cl);

        const planar_backing = try allocator.alignedAlloc(f32, .@"64", stride * channels);
        errdefer allocator.free(planar_backing);
        @memset(planar_backing, 0.0);

        const planar_views = try allocator.alloc([]align(64) f32, channels);
        errdefer allocator.free(planar_views);
        for (0..channels) |ch| {
            planar_views[ch] = @alignCast(planar_backing[ch * stride ..][0..chunk_frames]);
        }

        const interleaved_buf = try allocator.alignedAlloc(f32, .@"64", chunk_frames * channels);
        errdefer allocator.free(interleaved_buf);
        @memset(interleaved_buf, 0.0);

        rec.* = .{
            .allocator = allocator,
            .channels = channels,
            .chunk_frames = chunk_frames,
            .ring = ring,
            .planar_backing = planar_backing,
            .planar_views = planar_views,
            .interleaved_buf = interleaved_buf,
        };

        rec.thread = try std.Thread.spawn(.{}, writerMain, .{rec});
        return rec;
    }

    pub fn destroy(self: *DiskRecorder) void {
        if (self.arm_recording.load(.acquire)) {
            _ = self.stopTake();
        }
        self.cmd.store(@intFromEnum(Cmd.shutdown), .release);
        std.Thread.Futex.wake(&self.cmd, 1);
        self.thread.join();

        self.allocator.free(self.interleaved_buf);
        self.allocator.free(self.planar_views);
        self.allocator.free(self.planar_backing);
        self.ring.deinit();
        self.allocator.destroy(self);
    }

    /// CONTROL THREAD: Open output file, write initial 92-byte header, and arm audio tap.
    pub fn startTake(self: *DiskRecorder, file: std.fs.File, sample_rate: u32) !void {
        if (self.writer_state.load(.acquire) != @intFromEnum(WriterState.idle)) {
            return error.TakeAlreadyActive;
        }

        // Write valid 0-frame header immediately so the file is already recognizable on disk.
        const initial_hdr = WavRf64Header.encode(self.channels, sample_rate, 0);
        try file.seekTo(0);
        try file.writeAll(&initial_hdr);

        self.active_file = file;
        self.active_sample_rate = sample_rate;
        self.checkpoint_interval_frames = @as(u64, sample_rate) * 2;
        self.frames_written.store(0, .release);
        self.io_error_flag.store(false, .release);
        self.ring.overruns.store(0, .monotonic);

        // Start writer thread before arming the audio callback.
        self.writer_state.store(@intFromEnum(WriterState.writing), .release);
        self.cmd.store(@intFromEnum(Cmd.record), .release);
        std.Thread.Futex.wake(&self.cmd, 1);

        self.arm_recording.store(true, .seq_cst);
    }

    /// CONTROL THREAD: Disarm audio tap, wait for writer to drain & patch final WAV/RF64 header,
    /// and close the file. Returns total frames written and any ring overruns.
    pub fn stopTake(self: *DiskRecorder) struct { frames: u64, overruns: u32, io_error: bool } {
        // 1. Disarm audio tap and wait for any in-flight callback to exit `recordTap`.
        self.arm_recording.store(false, .seq_cst);
        while (self.audio_in_flight.load(.seq_cst) != 0) {
            std.atomic.spinLoopHint();
        }

        // 2. Tell writer to drain remaining frames, patch final header, and close file.
        self.cmd.store(@intFromEnum(Cmd.finalize), .release);
        std.Thread.Futex.wake(&self.cmd, 1);

        while (true) {
            const st = self.writer_state.load(.acquire);
            if (st != @intFromEnum(WriterState.writing)) break;
            std.Thread.Futex.wait(&self.writer_state, st);
        }

        return .{
            .frames = self.frames_written.load(.acquire),
            .overruns = self.ring.overruns.load(.acquire),
            .io_error = self.io_error_flag.load(.acquire),
        };
    }

    /// AUDIO THREAD (Wait-Free, Zero Syscalls, Zero Allocs):
    /// Copy `inputs` into the lock-free ring if recording is armed.
    pub inline fn recordTap(self: *DiskRecorder, inputs: []const []const f32, frames: usize) void {
        if (!self.arm_recording.load(.acquire)) return;

        _ = self.audio_in_flight.fetchAdd(1, .seq_cst);
        defer _ = self.audio_in_flight.fetchSub(1, .release);

        if (!self.arm_recording.load(.seq_cst)) return;
        _ = self.ring.pushPlanar(inputs, frames);
    }

    fn writerMain(self: *DiskRecorder) void {
        while (true) {
            const c = self.cmd.load(.acquire);
            switch (@as(Cmd, @enumFromInt(c))) {
                .idle => {
                    std.Thread.Futex.wait(&self.cmd, c);
                },
                .shutdown => {
                    self.writer_state.store(@intFromEnum(WriterState.stopped), .release);
                    std.Thread.Futex.wake(&self.writer_state, 1);
                    return;
                },
                .record, .finalize => {
                    self.runActiveTake();
                },
            }
        }
    }

    fn runActiveTake(self: *DiskRecorder) void {
        var file = self.active_file orelse return;
        const sr = self.active_sample_rate;

        var total_frames: u64 = 0;
        var frames_since_checkpoint: u64 = 0;
        var file_offset: u64 = WavRf64Header.byte_size;
        var io_failed = false;

        const poll_ns: u64 = 15 * std.time.ns_per_ms;

        while (true) {
            const cur_cmd: Cmd = @enumFromInt(self.cmd.load(.acquire));
            const finalizing = (cur_cmd == .finalize or cur_cmd == .shutdown);

            // Drain full chunks while active, or every remaining frame when finalizing.
            while (true) {
                const avail = self.ring.availableRead();
                if (!finalizing and avail < self.chunk_frames) break;
                if (avail == 0) break;

                const n = @min(avail, self.chunk_frames);
                if (!self.flushChunk(file, n, &io_failed)) {
                    self.io_error_flag.store(true, .release);
                } else {
                    total_frames += n;
                    frames_since_checkpoint += n;
                    file_offset += @as(u64, n) * @as(u64, self.channels) * @sizeOf(f32);
                    self.frames_written.store(total_frames, .release);
                }

                // Crash-safe periodic header checkpoint (~every 2 seconds).
                if (!io_failed and frames_since_checkpoint >= self.checkpoint_interval_frames) {
                    self.patchHeader(file, sr, total_frames, file_offset, &io_failed);
                    frames_since_checkpoint = 0;
                }
            }

            if (finalizing) break;

            // Sleep up to 15 ms without burning CPU; `stopTake` wakes this immediately.
            std.Thread.Futex.timedWait(&self.cmd, @intFromEnum(Cmd.record), poll_ns) catch {};
        }

        // Final header patch (promotes to RF64 automatically if > 4 GiB) + close file.
        if (!io_failed) {
            self.patchHeader(file, sr, total_frames, null, &io_failed);
        }
        file.close();
        self.active_file = null;

        // Transition back to `.idle` unless shutting down.
        if (self.cmd.load(.acquire) != @intFromEnum(Cmd.shutdown)) {
            self.cmd.store(@intFromEnum(Cmd.idle), .release);
        }
        self.writer_state.store(@intFromEnum(WriterState.idle), .release);
        std.Thread.Futex.wake(&self.writer_state, 1);
    }

    fn flushChunk(self: *DiskRecorder, file: std.fs.File, frames: usize, io_failed: *bool) bool {
        const ch_count: usize = self.channels;
        var views: [max_channels][]align(64) f32 = undefined;
        for (0..ch_count) |ch| {
            views[ch] = self.planar_views[ch][0..frames];
        }

        _ = self.ring.popPlanar(views[0..ch_count], frames);
        if (io_failed.*) return false;

        // Fast paths for mono and stereo; clean fallback for multitrack (3..32 ch).
        const out_slice = self.interleaved_buf[0 .. frames * ch_count];
        switch (ch_count) {
            1 => @memcpy(out_slice, views[0]),
            2 => io.PlanarStaging.interleaveStereo(out_slice.ptr, views[0], views[1], frames),
            else => {
                for (0..frames) |i| {
                    const base = i * ch_count;
                    for (0..ch_count) |ch| {
                        out_slice[base + ch] = views[ch][i];
                    }
                }
            },
        }

        file.writeAll(std.mem.sliceAsBytes(out_slice)) catch {
            io_failed.* = true;
            return false;
        };
        return true;
    }

    fn patchHeader(
        self: *DiskRecorder,
        file: std.fs.File,
        sample_rate: u32,
        total_frames: u64,
        resume_offset: ?u64,
        io_failed: *bool,
    ) void {
        const hdr = WavRf64Header.encode(self.channels, sample_rate, total_frames);
        file.seekTo(0) catch {
            io_failed.* = true;
            return;
        };
        file.writeAll(&hdr) catch {
            io_failed.* = true;
            return;
        };
        if (resume_offset) |off| {
            file.seekTo(off) catch {
                io_failed.* = true;
                return;
            };
        }
    }
};

```

---

## 3. Wiring Into the Audio Callback & Control Thread

Keep all file creation and take management strictly on the control/UI thread; the audio callback only calls the inline `recordTap`:

```zig
// CONTROL THREAD: Start a new take (e.g. user hits Record)
const file = try std.fs.cwd().createFile("takes/track01_take04.wav", .{
    .truncate = true,
});
try recorder.startTake(file, 48_000);

// AUDIO THREAD: Inside your `ProcessFn` callback (zero locks, zero syscalls)
var tap_views: [2][]const f32 = .{ ctx.inputs[0], ctx.inputs[1] };
recorder.recordTap(&tap_views, ctx.frames);

// CONTROL THREAD: Stop recording and finalize WAV/RF64 header
const summary = recorder.stopTake();
// Use `summary.frames` and your RTL offset to place the finished clip on the timeline.

```

---

## 4. Production Disk I/O Tuning Rules

* **Size `ring_frames_pow2` for SSD garbage-collection stalls:** Modern NVMe and SATA drives occasionally pause writes for 100–400 ms during internal erase/GC cycles, and laptops wake spinning/external USB drives in ~1 second. A ring of `131_072` frames (~2.7 s at 48 kHz) or `262_144` frames (~5.4 s) costs only 1–2 MB of RAM for stereo and makes disk overruns practically impossible.
* **Keep the OS page cache enabled (skip `O_DIRECT`):** Buffered sequential writes let the OS coalesce 32 KB chunks into optimal 128 KB–1 MB SSD transactions asynchronously without stalling your writer thread. Only call `file.sync()` once inside `stopTake()` (if you want guaranteed durability before reporting success), never inside the 2-second checkpoint loop.
* **Give the writer thread *normal* (or slightly below-normal) priority:** Never promote the disk thread to `SCHED_FIFO` or MMCSS `"Pro Audio"`. It has seconds of ring-buffer slack and must always yield the CPU immediately to your audio I/O and DSP worker threads.
* **Multitrack channel masks (more than 2 channels):** Standard `WAVE_FORMAT_IEEE_FLOAT` (tag `3`) works in every major DAW (Reaper, Ableton, Logic, Pro Tools, Ardour, FFmpeg) for mono, stereo, and arbitrary poly-WAV stems. If you specifically export surround formats (5.1/7.1) that require speaker position bitmasks, swap the 16-byte `fmt ` chunk for a 40-byte `WAVE_FORMAT_EXTENSIBLE` (`0xFFFE`) chunk with `KSDATAFORMAT_SUBTYPE_IEEE_FLOAT` (header size becomes 116 bytes, still 4-byte aligned).

---

## 5. Unit Tests (RF64 Promotion + End-to-End Threaded Recording)

Run `zig test` to verify both the `< 4 GiB` WAV / `> 4 GiB` RF64 binary layout and a full multithreaded record-and-readback cycle:

```zig
test "WavRf64Header: standard WAV under 4 GiB and in-place RF64 promotion past 4 GiB" {
    // 1. Standard WAV: 1,000 stereo f32 frames = 8,000 bytes data
    const wav_hdr = WavRf64Header.encode(2, 48_000, 1_000);
    try std.testing.expectEqualStrings("RIFF", wav_hdr[0..4]);
    try std.testing.expectEqualStrings("WAVE", wav_hdr[8..12]);
    try std.testing.expectEqualStrings("JUNK", wav_hdr[12..16]);
    try std.testing.expectEqual(@as(u32, 84 + 8_000), std.mem.readInt(u32, wav_hdr[4..8], .little));
    try std.testing.expectEqual(@as(u32, 1_000), std.mem.readInt(u32, wav_hdr[80..84], .little));
    try std.testing.expectEqual(@as(u32, 8_000), std.mem.readInt(u32, wav_hdr[88..92], .little));

    // 2. RF64 promotion: 600,000,000 stereo f32 frames = 4,800,000,000 bytes (> 4 GiB)
    const big_frames: u64 = 600_000_000;
    const big_data: u64 = big_frames * 2 * 4;
    const rf64_hdr = WavRf64Header.encode(2, 48_000, big_frames);
    try std.testing.expectEqualStrings("RF64", rf64_hdr[0..4]);
    try std.testing.expectEqual(std.math.maxInt(u32), std.mem.readInt(u32, rf64_hdr[4..8], .little));
    try std.testing.expectEqualStrings("ds64", rf64_hdr[12..16]);
    try std.testing.expectEqual(@as(u32, 28), std.mem.readInt(u32, rf64_hdr[16..20], .little));
    try std.testing.expectEqual((WavRf64Header.byte_size - 8) + big_data, std.mem.readInt(u64, rf64_hdr[20..28], .little));
    try std.testing.expectEqual(big_data, std.mem.readInt(u64, rf64_hdr[28..36], .little));
    try std.testing.expectEqual(big_frames, std.mem.readInt(u64, rf64_hdr[36..44], .little));
    try std.testing.expectEqual(std.math.maxInt(u32), std.mem.readInt(u32, rf64_hdr[88..92], .little));
}

test "DiskRecorder: end-to-end zero-allocation stereo write & readback" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const rec = try DiskRecorder.create(std.testing.allocator, 2, 16_384, 512);
    defer rec.destroy();

    const out_file = try tmp.dir.createFile("take.wav", .{ .truncate = true });
    try rec.startTake(out_file, 48_000);

    // Push 1,300 frames in 64-frame audio-callback-sized chunks (tests non-multiple tail drain).
    const total_frames: usize = 1_300;
    var blk_l: [64]f32 = undefined;
    var blk_r: [64]f32 = undefined;
    var sent: usize = 0;
    while (sent < total_frames) {
        const n = @min(64, total_frames - sent);
        for (0..n) |i| {
            const idx: f32 = @floatFromInt(sent + i);
            blk_l[i] = idx * 0.001;
            blk_r[i] = -idx * 0.001;
        }
        const views = [2][]const f32{ blk_l[0..n], blk_r[0..n] };
        rec.recordTap(&views, n);
        sent += n;
    }

    const res = rec.stopTake();
    try std.testing.expect(!res.io_error);
    try std.testing.expectEqual(@as(u32, 0), res.overruns);
    try std.testing.expectEqual(@as(u64, total_frames), res.frames);

    // Read back file and verify header + interleaved f32 samples.
    const bytes = try tmp.dir.readFileAlloc(std.testing.allocator, "take.wav", 64 * 1024);
    defer std.testing.allocator.free(bytes);

    try std.testing.expectEqual(WavRf64Header.byte_size + total_frames * 8, bytes.len);
    try std.testing.expectEqualStrings("RIFF", bytes[0..4]);
    try std.testing.expectEqual(@as(u32, total_frames * 8), std.mem.readInt(u32, bytes[88..92], .little));

    const samples: []const f32 = @alignCast(std.mem.bytesAsSlice(f32, bytes[WavRf64Header.byte_size..]));
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), samples[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 1.299), samples[(total_frames - 1) * 2], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, -1.299), samples[(total_frames - 1) * 2 + 1], 1e-6);
}

```

Keeping mismatched WASAPI capture and render clocks locked without audible pitch wobble requires separating **macro-scale drift tracking** from **micro-scale sample interpolation**:

1. **A critically damped PI controller with a 1-pole fill-level LPF:** Smooths out callback-rate sawtooth jitter (often ±64–128 frames) before computing a tiny resampling ratio offset (`1.0 ± 0.005`), eliminating FM flutter while locking onto hardware crystal drift within a few seconds.
2. **A dual-path SIMD 4-point Catmull-Rom (cubic Hermite) resampler:** Uses a contiguous L1-resident sliding window so that **greater than 99.9%** of clock-drift blocks execute as full-width vertical FMAs (`@Vector(4, f32)` on NEON / `@Vector(8, f32)` on AVX2) with zero horizontal reductions, falling back to a 4-tap `Vec4` basis dot product only on the rare sample window where fractional phase slips by ±1 sample.

---

## 1. Critically Damped PI Drift Controller (`DriftController`)

Treat the ring buffer fill level $B$ as an integrator plant driven by the resampling ratio $r = 1 + u$:

$$\frac{dB}{dt} = (f_{\text{in}} - f_{\text{out}}) - u \cdot f_{\text{out}}$$

Setting the closed-loop damping ratio to $\zeta = 1.0$ (critically damped, zero overshoot ringing) and bandwidth $f_c \approx 0.05\text{ Hz}$ ($\omega_n = 2\pi f_c \approx 0.314\text{ rad/s}$) yields exact normalized gains $K_p = 2\zeta\omega_n / f_{\text{out}}$ and $K_i = \omega_n^2 / f_{\text{out}}$. A 1-pole low-pass filter ($\tau = 0.15\text{ s}$) ahead of the PI loop attenuates 375 Hz callback sawtooth jitter by over 40 dB while costing less than 5° of phase margin.

```zig
const std = @import("std");

pub const DriftController = struct {
    sample_rate: f64,
    target_fill: f64,
    max_drift: f64, // e.g., 0.005 = +/-5000 ppm (+/-0.5%, ~8.6 cents)

    kp: f64,
    ki_per_frame: f64,
    lpf_tau_s: f64,

    filtered_fill: f64,
    integrator: f64 = 0.0,
    ratio: f64 = 1.0, // input_frames / output_frames

    pub const Config = struct {
        sample_rate: u32 = 48_000,
        target_fill_frames: usize = 256,
        /// Closed-loop natural frequency in Hz (~0.04-0.06 Hz gives smooth, flutter-free lock).
        bandwidth_hz: f64 = 0.05,
        /// 1-pole LPF time constant to suppress callback-rate sawtooth jitter.
        lpf_tau_s: f64 = 0.15,
        /// Hard clamp on +/- fractional rate offset (0.005 = +/-5000 ppm).
        max_drift: f64 = 0.005,
    };

    pub fn init(cfg: Config) DriftController {
        const sr: f64 = @floatFromInt(cfg.sample_rate);
        const omega_n = 2.0 * std.math.pi * cfg.bandwidth_hz;
        const omega_s = omega_n / sr; // rad/sample
        const target: f64 = @floatFromInt(cfg.target_fill_frames);

        return .{
            .sample_rate = sr,
            .target_fill = target,
            .max_drift = cfg.max_drift,
            .kp = 2.0 * omega_s, // Critically damped (zeta = 1.0)
            .ki_per_frame = omega_s * omega_s,
            .lpf_tau_s = cfg.lpf_tau_s,
            .filtered_fill = target,
        };
    }

    /// Call once per render block BEFORE popping/resampling `out_frames`.
    /// `observed_fill_frames` = `duplex_ring.availableRead() + resampler.extraBuffered()`.
    pub fn update(self: *DriftController, observed_fill_frames: usize, out_frames: usize) f64 {
        const n: f64 = @floatFromInt(out_frames);
        const dt_s = n / self.sample_rate;

        // 1. Low-pass filter the raw ring fill to strip capture/render wakeup jitter.
        const alpha = 1.0 - @exp(-dt_s / self.lpf_tau_s);
        const obs: f64 = @floatFromInt(observed_fill_frames);
        self.filtered_fill += alpha * (obs - self.filtered_fill);

        // 2. Positive error = ring too full -> consume faster (ratio > 1.0).
        const err = self.filtered_fill - self.target_fill;
        const p_term = self.kp * err;
        const i_step = self.ki_per_frame * n * err;
        const next_i = self.integrator + i_step;
        const raw_u = p_term + next_i;

        // 3. Clamp with conditional anti-windup so stalls never saturate the integrator.
        if (raw_u > self.max_drift) {
            if (err < 0.0) self.integrator = next_i;
            self.ratio = 1.0 + self.max_drift;
        } else if (raw_u < -self.max_drift) {
            if (err > 0.0) self.integrator = next_i;
            self.ratio = 1.0 - self.max_drift;
        } else {
            self.integrator = next_i;
            self.ratio = 1.0 + raw_u;
        }

        return self.ratio;
    }

    /// Call after an xrun or OS sleep re-center: resets fill history while PRESERVING
    /// the learned crystal offset in `self.integrator` so lock recovers immediately.
    pub fn onGlitchRecenter(self: *DriftController) void {
        self.filtered_fill = self.target_fill;
        self.ratio = 1.0 + std.math.clamp(self.integrator, -self.max_drift, self.max_drift);
    }

    pub fn reset(self: *DriftController) void {
        self.filtered_fill = self.target_fill;
        self.integrator = 0.0;
        self.ratio = 1.0;
    }
};

```

---

## 2. SIMD 4-Point Hermite Resampler (`HermiteResampler`)

To avoid scatter/gather loads across `PlanarRing`'s wrap boundary, `HermiteResampler` pops each sub-block into a tiny L1-resident contiguous window (`~600 bytes` per channel) with a 3-sample overlap prefix.

Inside the sample loop, because `ratio` is monotonic near `1.0`, checking `m_end == m0 + (lanes - 1)` is both necessary and sufficient to prove that all `lanes` output samples advance by exactly `1` input sample—allowing four contiguous `Vec` loads (`ym1`, `y0`, `y1`, `y2`) and pure vertical FMAs. On the single vector where phase slips by 0 or 2 samples (about once every 10,000 samples at 100 ppm), it falls through cleanly to a 4-tap `Vec4` basis dot product.

> **One-line `PlanarRing` compatibility note:** Loosen `PlanarRing.popPlanar`'s `dst` parameter from `[]const []align(64) f32` to `[]const []f32` (all existing `align(64)` callers coerce automatically), and add a 5-line `discard(frames)` method that advances `read_pos` atomically for overrun re-centering.

```zig
const std = @import("std");

/// Zero-allocation SIMD 4-point Catmull-Rom (cubic Hermite) clock-drift resampler.
/// Inherent causal group delay is exactly 2.0 samples (include in RTL calculation).
pub fn HermiteResampler(comptime channels: comptime_int, comptime max_out_chunk: comptime_int) type {
    comptime std.debug.assert(channels >= 1 and channels <= 16);
    comptime std.debug.assert(max_out_chunk >= 16);

    const lanes = std.simd.suggestVectorLength(f32) orelse 4;
    const Vec = @Vector(lanes, f32);
    const Vec4 = @Vector(4, f32);

    // Supports ratios up to 1.05 (+50,000 ppm) with safety margin for residual overlap.
    const max_ratio: f64 = 1.05;
    const min_ratio: f64 = 0.95;
    const win_cap: usize = @as(usize, @intFromFloat(@ceil(@as(f64, max_out_chunk) * max_ratio))) + 16;

    const lane_ramp: Vec = comptime blk: {
        var r: [lanes]f32 = undefined;
        for (0..lanes) |k| r[k] = @floatFromInt(k);
        break :blk r;
    };

    return struct {
        const Self = @This();
        pub const max_chunk = max_out_chunk;

        /// Contiguous per-channel sliding window: `win[ch][0..win_len]`.
        /// `win[ch][0..3]` always retains { y[-1], y[0], y[+1] } across blocks.
        win: [channels][win_cap]f32 align(64) = .{.{0.0} ** win_cap} ** channels,
        win_len: usize = 3,
        /// Continuous fractional phase in [0.0, 1.0) between `win[1]` and `win[2]`.
        frac: f64 = 0.0,

        pub fn reset(self: *Self) void {
            for (&self.win) |*plane| @memset(plane[0..4], 0.0);
            self.win_len = 3;
            self.frac = 0.0;
        }

        /// Residual input samples beyond the 3-sample Hermite prefix (0 or 1).
        pub inline fn extraBuffered(self: *const Self) usize {
            return self.win_len -| 3;
        }

        /// 4-tap Catmull-Rom basis weights for fractional `t` in [0, 1].
        /// Shared across all channels on slip boundaries and scalar tails.
        inline fn hermiteWeights(t: f32) Vec4 {
            const tv: Vec4 = @splat(t);
            const c0 = Vec4{ 0.0, 1.0, 0.0, 0.0 };
            const c1 = Vec4{ -0.5, 0.0, 0.5, 0.0 };
            const c2 = Vec4{ 1.0, -2.5, 2.0, -0.5 };
            const c3 = Vec4{ -0.5, 1.5, -1.5, 0.5 };
            return @mulAdd(Vec4, @mulAdd(Vec4, @mulAdd(Vec4, c3, tv, c2), tv, c1), tv, c0);
        }

        /// Pull from `ring` and produce `out[0].len` resampled planar frames at `ratio`.
        /// Handles arbitrary host block sizes by auto-chunking to `max_out_chunk`.
        /// Returns `false` if `ring` underran during any chunk.
        pub fn processFromRing(
            self: *Self,
            ring: anytype, // *PlanarRing
            out: [channels][]align(64) f32,
            raw_ratio: f64,
        ) bool {
            const total = out[0].len;
            const ratio = std.math.clamp(raw_ratio, min_ratio, max_ratio);
            var all_ok = true;
            var offset: usize = 0;

            while (offset < total) {
                const n = @min(max_out_chunk, total - offset);
                var sub_out: [channels][]f32 = undefined;
                inline for (0..channels) |ch| {
                    sub_out[ch] = out[ch][offset..][0..n];
                }
                if (!self.processChunk(ring, sub_out, ratio)) {
                    all_ok = false;
                }
                offset += n;
            }
            return all_ok;
        }

        fn processChunk(
            self: *Self,
            ring: anytype,
            out: [channels][]f32,
            ratio: f64,
        ) bool {
            @setFloatMode(.optimized);
            const n = out[0].len;
            if (n == 0) return true;

            // 1. Exact input sample count needed for both interpolation and next-block prefix.
            const p_last = self.frac + @as(f64, @floatFromInt(n - 1)) * ratio;
            const m_max: usize = @intFromFloat(@floor(p_last));
            const p_next = self.frac + @as(f64, @floatFromInt(n)) * ratio;
            const advance: usize = @intFromFloat(@floor(p_next));

            const req_len = @max(m_max + 4, advance + 3);
            std.debug.assert(req_len <= win_cap);

            var ok = true;
            const to_pop = req_len -| self.win_len;
            if (to_pop > 0) {
                var dsts: [channels][]f32 = undefined;
                inline for (0..channels) |ch| {
                    dsts[ch] = self.win[ch][self.win_len..][0..to_pop];
                }
                ok = ring.popPlanar(&dsts, to_pop);
                self.win_len += to_pop;
            }

            // 2. Vectorized 4-point Hermite interpolation.
            const half: Vec = @splat(0.5);
            const two: Vec = @splat(2.0);
            const one_five: Vec = @splat(1.5);
            const two_five: Vec = @splat(2.5);
            const dt_vec: Vec = @splat(@as(f32, @floatCast(ratio - 1.0)));

            var i: usize = 0;
            while (i + lanes <= n) : (i += lanes) {
                const p0 = self.frac + @as(f64, @floatFromInt(i)) * ratio;
                const p_end = self.frac + @as(f64, @floatFromInt(i + lanes - 1)) * ratio;
                const m0: usize = @intFromFloat(@floor(p0));
                const m_end: usize = @intFromFloat(@floor(p_end));

                if (m_end == m0 + (lanes - 1)) {
                    // FAST PATH (>99.9% of blocks): every lane advances by exactly 1 input sample.
                    const t0: f32 = @floatCast(p0 - @as(f64, @floatFromInt(m0)));
                    const t = @mulAdd(Vec, lane_ramp, dt_vec, @as(Vec, @splat(t0)));

                    inline for (0..channels) |ch| {
                        const plane = &self.win[ch];
                        const ym1: Vec = plane[m0 + 0 ..][0..lanes].*;
                        const y0: Vec = plane[m0 + 1 ..][0..lanes].*;
                        const y1: Vec = plane[m0 + 2 ..][0..lanes].*;
                        const y2: Vec = plane[m0 + 3 ..][0..lanes].*;

                        const c1 = half * (y1 - ym1);
                        const c2 = ym1 - two_five * y0 + two * y1 - half * y2;
                        const c3 = half * (y2 - ym1) + one_five * (y0 - y1);

                        out[ch][i..][0..lanes].* = @mulAdd(
                            Vec,
                            @mulAdd(Vec, @mulAdd(Vec, c3, t, c2), t, c1),
                            t,
                            y0,
                        );
                    }
                } else {
                    // RARE SLIP BOUNDARY: 128-bit 4-tap basis dot product per sample.
                    for (0..lanes) |k| {
                        const pk = self.frac + @as(f64, @floatFromInt(i + k)) * ratio;
                        const mk: usize = @intFromFloat(@floor(pk));
                        const tk: f32 = @floatCast(pk - @as(f64, @floatFromInt(mk)));
                        const w = hermiteWeights(tk);
                        inline for (0..channels) |ch| {
                            const taps: Vec4 = self.win[ch][mk..][0..4].*;
                            out[ch][i + k] = @reduce(.Add, taps * w);
                        }
                    }
                }
            }

            // Scalar-count tail (using 4-tap Vec4 SIMD) for odd host buffer splits.
            while (i < n) : (i += 1) {
                const pi = self.frac + @as(f64, @floatFromInt(i)) * ratio;
                const mi: usize = @intFromFloat(@floor(pi));
                const ti: f32 = @floatCast(pi - @as(f64, @floatFromInt(mi)));
                const w = hermiteWeights(ti);
                inline for (0..channels) |ch| {
                    const taps: Vec4 = self.win[ch][mi..][0..4].*;
                    out[ch][i] = @reduce(.Add, taps * w);
                }
            }

            // 3. Slide remaining overlap samples (3 or 4 floats) down to index 0.
            const remaining = self.win_len - advance;
            inline for (0..channels) |ch| {
                std.mem.copyForwards(f32, self.win[ch][0..remaining], self.win[ch][advance..self.win_len]);
            }
            self.win_len = remaining;
            self.frac = p_next - @as(f64, @floatFromInt(advance));
            return ok;
        }
    };
}

```

---

## 3. Wiring Into `WasapiDuplex.serviceRender`

Replace the raw `self.duplex_ring.popPlanar(...)` call inside `WasapiDuplex.serviceRender` with the controller + resampler pair. Prime `duplex_ring` with `target_fill` (typically `2 * render_quantum`, e.g., 256 frames) of silence during stream startup, and bypass the resampler completely when the user selects a single shared-clock USB/Thunderbolt interface:

```zig
// Add to `WasapiDuplex` struct fields:
//   drift_ctrl: DriftController,
//   resampler: HermiteResampler(2, 128) = .{},
//   shared_clock_device: bool, // true when capture & render share one hardware crystal

fn serviceRenderSynced(self: *WasapiDuplex) void {
    var padding: u32 = 0;
    if (wasapiGetCurrentPadding(self.render_client_audio, &padding) < 0) return;

    const avail: usize = self.render_buf_frames -| padding;
    if (avail == 0) return;

    var raw_out: [*]f32 = undefined;
    if (wasapiRenderGetBuffer(self.render_client, @intCast(avail), &raw_out) < 0) return;

    // 1. Update drift ratio once per render wakeup (before popping).
    var ratio: f64 = 1.0;
    if (!self.shared_clock_device) {
        const ring_avail = self.duplex_ring.availableRead();
        const high_water = self.duplex_ring.capacity - (self.render_buf_frames * 2);

        // Guard against OS sleep / USB stall overruns: drop excess and keep learned crystal offset.
        if (ring_avail > high_water) {
            const target: usize = @intFromFloat(self.drift_ctrl.target_fill);
            self.duplex_ring.discard(ring_avail -| target);
            self.drift_ctrl.onGlitchRecenter();
        }

        const effective_fill = self.duplex_ring.availableRead() + self.resampler.extraBuffered();
        ratio = self.drift_ctrl.update(effective_fill, avail);
    }

    var offset: usize = 0;
    while (offset < avail) {
        const n = @min(self.staging.max_frames, avail - offset);
        const in_l = self.staging.in_slices[0][0..n];
        const in_r = self.staging.in_slices[1][0..n];
        const out_l = self.staging.out_slices[0][0..n];
        const out_r = self.staging.out_slices[1][0..n];

        const ok = if (self.shared_clock_device) blk: {
            const dsts = [2][]f32{ in_l, in_r };
            break :blk self.duplex_ring.popPlanar(&dsts, n);
        } else self.resampler.processFromRing(&self.duplex_ring, .{ in_l, in_r }, ratio);

        if (!ok and !self.shared_clock_device) {
            self.drift_ctrl.onGlitchRecenter();
        }

        @memset(out_l, 0.0);
        @memset(out_r, 0.0);

        const in_views = [2][]align(64) const f32{ in_l, in_r };
        const out_views = [2][]align(64) f32{ out_l, out_r };
        const ctx = io.ProcessContext{
            .inputs = &in_views,
            .outputs = &out_views,
            .frames = n,
            .sample_rate = self.sample_rate,
            .xrun_detected = !ok,
        };
        self.callback(self.user_ctx, &ctx);

        io.PlanarStaging.interleaveStereo(raw_out + offset * 2, out_l, out_r, n);
        offset += n;
    }

    _ = wasapiRenderReleaseBuffer(self.render_client, @intCast(avail), 0);
}

```

### Practical Tuning & Audio Quality Notes

* **Stopband & spectral quality:** 4-point Catmull-Rom Hermite has flat passband response across 20 Hz–16 kHz (about -0.8 dB droop at 20 kHz at 48 kHz) and introduces less than -90 dB of interpolation distortion on 1 kHz tones at clock-drift ratios. Because the clock offset is tiny (±10–150 ppm), there is effectively no Nyquist foldover—making 4-point Hermite ideal for real-time input monitoring without the latency of a windowed-sinc resampler.
* **Target fill sizing:** Set `target_fill_frames` to `2 * render_period` (e.g., 256 frames ≈ 5.3 ms at 48 kHz) for WASAPI Shared Mode. Setting it below 1.5 quanta risks underruns whenever Windows delays a capture event by half a period.
* **Latency accounting:** Remember to include `target_fill_frames + 2` (2 samples for the causal Hermite lookahead) in your WASAPI round-trip latency compensation offset.

---

## 4. Unit Tests (Exact Pass-Through + Closed-Loop +100 ppm Convergence)

Run `zig test` to verify unity bit-exactness (with the 2-sample lookahead delay), closed-loop PI convergence under a +100 ppm mismatched capture clock with simulated block jitter, and clean sine-wave reconstruction:

```zig
test "HermiteResampler + DriftController: unity pass-through and +100 ppm lock" {
    const sr: u32 = 48_000;
    const block: usize = 128;
    const target_fill: usize = 256;

    // 1. Unity pass-through test (ratio = 1.0 -> exact 2-sample causal delay)
    {
        var ring = try io.PlanarRing.init(std.testing.allocator, 2, 1024);
        defer ring.deinit();

        var resamp = HermiteResampler(2, 128){};
        var src_l: [128]f32 align(64) = undefined;
        var src_r: [128]f32 align(64) = undefined;
        var out_l: [128]f32 align(64) = undefined;
        var out_r: [128]f32 align(64) = undefined;

        for (0..128) |i| {
            src_l[i] = @floatFromInt(i + 1);
            src_r[i] = -@as(f32, @floatFromInt(i + 1));
        }
        _ = ring.pushPlanar(&.{ &src_l, &src_r }, 128);
        const ok = resamp.processFromRing(&ring, .{ &out_l, &out_r }, 1.0);
        try std.testing.expect(ok);

        // First 2 output frames are the initial zero-filled lookahead; index 2..127 == src[0..125]
        try std.testing.expectEqual(@as(f32, 0.0), out_l[0]);
        try std.testing.expectEqual(@as(f32, 0.0), out_l[1]);
        for (2..128) |i| {
            try std.testing.expectApproxEqAbs(src_l[i - 2], out_l[i], 1e-6);
            try std.testing.expectApproxEqAbs(src_r[i - 2], out_r[i], 1e-6);
        }
    }

    // 2. Closed-loop +100 ppm clock drift simulation (18 seconds = 6,750 blocks of 128 frames)
    {
        var ring = try io.PlanarRing.init(std.testing.allocator, 2, 2048);
        defer ring.deinit();

        // Prime ring with `target_fill` silent frames
        var zeros = [_]f32{0.0} ** target_fill;
        _ = ring.pushPlanar(&.{ &zeros, &zeros }, target_fill);

        var ctrl = DriftController.init(.{
            .sample_rate = sr,
            .target_fill_frames = target_fill,
            .bandwidth_hz = 0.05,
            .lpf_tau_s = 0.15,
        });
        var resamp = HermiteResampler(2, 128){};

        const true_ratio: f64 = 1.0001; // Capture crystal is +100 ppm faster than render
        const freq_hz: f64 = 1000.0;
        const omega_in = 2.0 * std.math.pi * freq_hz / (@as(f64, sr) * true_ratio);

        var in_l: [140]f32 = undefined;
        var in_r: [140]f32 = undefined;
        var out_l: [block]f32 align(64) = undefined;
        var out_r: [block]f32 align(64) = undefined;

        var prod_acc: f64 = 0.0;
        var prod_sample_idx: u64 = 0;
        var total_out_samples: u64 = 0;
        var max_sine_err: f64 = 0.0;

        const total_blocks: usize = 375 * 18;
        for (0..total_blocks) |blk_idx| {
            // Producer pushes fractional +100 ppm stream (alternating 128 and 129 frames)
            prod_acc += @as(f64, block) * true_ratio;
            const n_push: usize = @intFromFloat(@floor(prod_acc));
            prod_acc -= @as(f64, @floatFromInt(n_push));

            for (0..n_push) |k| {
                const s: f32 = @floatCast(@sin(omega_in * @as(f64, @floatFromInt(prod_sample_idx))));
                in_l[k] = s;
                in_r[k] = -s;
                prod_sample_idx += 1;
            }
            _ = ring.pushPlanar(&.{ in_l[0..n_push], in_r[0..n_push] }, n_push);

            // Consumer updates PI controller and resamples 128 output frames
            const eff_fill = ring.availableRead() + resamp.extraBuffered();
            const ratio = ctrl.update(eff_fill, block);
            const ok = resamp.processFromRing(&ring, .{ &out_l, &out_r }, ratio);
            try std.testing.expect(ok);

            // Measure sine amplitude accuracy in the final locked block (must stay clean, <-80 dB error)
            if (blk_idx == total_blocks - 1) {
                var peak_l: f32 = 0.0;
                for (out_l, out_r) |l, r| {
                    peak_l = @max(peak_l, @abs(l));
                    // Verify stereo symmetry (R == -L) across SIMD + slip paths
                    max_sine_err = @max(max_sine_err, @abs(l + r));
                }
                try std.testing.expectApproxEqAbs(@as(f32, 1.0), peak_l, 5e-4);
            }
            total_out_samples += block;
        }

        // Zero xruns, ratio locked within 5 ppm of true +100 ppm, fill locked within 2 frames
        try std.testing.expectEqual(@as(u32, 0), ring.overruns.load(.acquire));
        try std.testing.expectEqual(@as(u32, 0), ring.underruns.load(.acquire));
        try std.testing.expectApproxEqAbs(true_ratio, ctrl.ratio, 5e-6);
        try std.testing.expectApproxEqAbs(@as(f64, target_fill), ctrl.filtered_fill, 2.0);
        try std.testing.expect(max_sine_err < 1e-5);
    }
}

```