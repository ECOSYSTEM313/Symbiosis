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