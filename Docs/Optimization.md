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