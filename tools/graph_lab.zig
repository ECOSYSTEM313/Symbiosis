//! Offline experiment from Docs/Relay_DAW_Graph_Memory_Scheduler.md.
//! Run with zig test tools/graph_lab.zig or zig build bench-scheduler.
//! Both threaded paths require a level barrier. Never start a thread or
//! spin on this helper in live audio.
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
        o.* = .{ .kind = n.kind };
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
    var live: [N]bool = @splat(false);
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
    var done: [N]bool = @splat(false);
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
            o.finish += nodes[i].cost;
            p.work += nodes[i].cost;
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
    var free_at: [N]usize = @splat(0);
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
    data: []f32 = &.{},
    pos: usize = 0,

    fn push(r: *Ring, x: f32) f32 {
        if (r.data.len == 0) return x;
        const y = r.data[r.pos];
        r.data[r.pos] = x;
        r.pos += 1;
        if (r.pos == r.data.len) r.pos = 0;
        return y;
    }
};

/// A runtime belongs to one immutable plan for its whole lifetime. Reserve
/// one slab before dispatch. The prefix holds reusable aligned slots. The
/// suffix keeps disjoint, persistent delay lines only for reachable edges.
const Runtime = struct {
    plan: *const Plan,
    slab: []align(64) f32,
    history: [N][2]Ring = @splat(@splat(.{})),

    fn prepare(alloc: std.mem.Allocator, plan: *const Plan) !Runtime {
        comptime std.debug.assert(@sizeOf([B]f32) % 64 == 0);
        const live = plan.order[0..plan.count];
        var size = plan.slots * B;
        for (live) |i| {
            const op = &plan.ops[i];
            for (op.pad[0..op.inputs]) |delay| size += delay;
        }
        const slab = try alloc.alignedAlloc(f32, .@"64", size);
        @memset(slab, 0);
        var rt = Runtime{ .plan = plan, .slab = slab };
        var at = plan.slots * B;
        for (live) |i| {
            const op = &plan.ops[i];
            for (op.pad[0..op.inputs], 0..) |delay, j| {
                rt.history[i][j].data = slab[at..][0..delay];
                at += delay;
            }
        }
        std.debug.assert(at == slab.len);
        return rt;
    }

    fn deinit(rt: *Runtime, alloc: std.mem.Allocator) void {
        alloc.free(rt.slab);
    }

    fn audio(rt: *Runtime, slot: usize) *align(64) [B]f32 {
        std.debug.assert(slot < rt.plan.slots);
        return @alignCast(rt.slab[slot * B ..][0..B]);
    }
};

const Block = struct {
    rt: *Runtime,
    in: [2][]const f32,
    out: []f32,
    fn check(b: Block) bool {
        const n = b.out.len;
        if (n <= B and b.in[0].len == n and b.in[1].len == n) return true;
        @memset(b.out, 0);
        return false;
    }
    fn run(b: Block, i: usize) void {
        const o = &b.rt.plan.ops[i];
        const dst = b.rt.audio(o.slot)[0..b.out.len];
        switch (o.kind) {
            .input => |ch| @memcpy(dst, b.in[ch]),
            .gain => |g| {
                const src = b.rt.audio(b.rt.plan.ops[o.src[0]].slot);
                for (dst, 0..) |*y, k| y.* = src[k] * g;
            },
            .latency, .sum => {
                const x = b.rt.audio(b.rt.plan.ops[o.src[0]].slot);
                const h = &b.rt.history[i];
                for (dst, 0..) |*y, k| {
                    y.* = h[0].push(x[k]);
                    if (o.inputs == 2) {
                        const z = b.rt.audio(b.rt.plan.ops[o.src[1]].slot);
                        y.* += h[1].push(z[k]);
                    }
                }
            },
        }
    }
    fn lane(b: Block, l: usize, id: usize, stride: usize) void {
        var k = b.rt.plan.begin[l] + id;
        while (k < b.rt.plan.begin[l + 1]) : (k += stride) b.run(b.rt.plan.order[k]);
    }
    fn copyOut(b: Block) void {
        @memcpy(b.out, b.rt.audio(b.rt.plan.ops[b.rt.plan.sink].slot)[0..b.out.len]);
    }
    fn render(b: Block) bool {
        if (!b.check()) return false;
        for (0..b.rt.plan.levels) |l| b.lane(l, 0, 1);
        b.copyOut();
        return true;
    }
    // Offline correctness harness only. Never spawn or join in the callback.
    fn offlineTwo(b: Block) !void {
        if (!b.check()) return error.Shape;
        for (0..b.rt.plan.levels) |l| {
            if (b.rt.plan.begin[l + 1] - b.rt.plan.begin[l] < 2) {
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
    var rt = try Runtime.prepare(T.allocator, &p);
    defer rt.deinit(T.allocator);
    try T.expectEqual(4 * B + 6, rt.slab.len);
    for (0..p.slots) |i| try T.expectEqual(0, @intFromPtr(rt.audio(i)) % 64);
}
test "impulse across callbacks" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    var out: [2]f32 = undefined;
    const a = [_]f32{ 1, 0 };
    const z = [_]f32{ 0, 0 };
    var b = Block{ .rt = &r, .in = .{ &a, &a }, .out = &out };
    try T.expect(b.render());
    try T.expectEqualSlices(f32, &z, &out);
    b.in = .{ &z, &z };
    try T.expect(b.render());
    try T.expectEqualSlices(f32, &.{ 0, 1.5 }, &out);
}
test "parallel and serial agree with independent sample equation" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    var s = try Runtime.prepare(T.allocator, &p);
    defer s.deinit(T.allocator);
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
        var b = Block{ .rt = &r, .in = .{ a[k..][0..n], z[k..][0..n] }, .out = out[k..][0..n] };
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
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    const a: [B]f32 = @splat(1);
    var out: [B]f32 = undefined;
    const b = Block{ .rt = &r, .in = .{ &a, &a }, .out = &out };
    for (0..3) |j| {
        try T.expect(b.render());
        for (out) |x| try T.expect(x == if (j == 2) @as(f32, 1.5) else @as(f32, 0));
    }
}
test "reject oversized callback without touching history" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    const a: [B + 1]f32 = @splat(1);
    var out: [B + 1]f32 = undefined;
    const b = Block{ .rt = &r, .in = .{ &a, &a }, .out = &out };
    try T.expect(!b.render());
    for (out) |x| try T.expect(x == 0);
    try T.expect(r.history[0][0].pos == 0);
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
        if (!b.check()) return error.Shape;
        for (0..b.rt.plan.levels) |l| {
            if (b.rt.plan.begin[l + 1] - b.rt.plan.begin[l] < 2) {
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

/// A second plan fans out to eight delayed branches and mixes them through
/// a balanced tree. Costs use the same abstract units as the small demo.
const wide = blk: {
    var nodes: [25]Node = undefined;
    for (0..2) |i| nodes[i] = .{ .id = i, .kind = .{ .input = i }, .cost = 2 + i };
    for (0..8) |i| {
        nodes[2 + i] = .{ .id = 2 + i, .kind = .{ .gain = 0.125 }, .a = i % 2, .cost = 4 };
        nodes[10 + i] = .{ .id = 10 + i, .kind = .{ .latency = 1 + i * 11 }, .a = 2 + i, .cost = 7 };
    }
    for (18..25) |i| {
        const a = 10 + (i - 18) * 2;
        nodes[i] = .{ .id = i, .kind = .sum, .a = a, .b = a + 1, .cost = 5 };
    }
    break :blk nodes;
};

const frames = 64;
const warmup = 256;
const blocks = 10_000;
const Samples = [frames]f32;
const Times = struct { median_ns: u64, p99_ns: u64, max_ns: u64 };

fn measure(io: std.Io, rt: *Runtime, output: []Samples, comptime parallel: bool) !Times {
    var elapsed: [blocks]u64 = @splat(0);
    @memset(output, @splat(0));
    var source = std.Random.DefaultPrng.init(0xdecaf);
    const random = source.random();
    {
        var duo = Duo{};
        const thread = if (parallel) try std.Thread.spawn(.{}, Duo.helper, .{&duo});
        defer if (parallel) duo.stop(thread);
        for (output, 0..) |*out, i| {
            var input: [2]Samples = undefined;
            for (&input) |*channel| {
                for (channel) |*x| x.* = (1 + @as(f32, @floatFromInt(random.int(u16)))) / 65536;
            }
            const b = Block{ .rt = rt, .in = .{ &input[0], &input[1] }, .out = out };
            const start = std.Io.Clock.awake.now(io).nanoseconds;
            if (parallel) try duo.process(b) else if (!b.render()) return error.Shape;
            const end = std.Io.Clock.awake.now(io).nanoseconds;
            if (i >= warmup) elapsed[i - warmup] = @intCast(end - start);
        }
    }
    std.mem.sort(u64, &elapsed, {}, std.sort.asc(u64));
    return .{
        .median_ns = elapsed[blocks / 2 - 1] + (elapsed[blocks / 2] - elapsed[blocks / 2 - 1]) / 2,
        .p99_ns = elapsed[blocks * 99 / 100 - 1],
        .max_ns = elapsed[blocks - 1],
    };
}

fn compare(io: std.Io, writer: *std.Io.Writer, name: []const u8, project: Project) !void {
    const alloc = std.heap.smp_allocator;
    const plan = try compile(project);
    var a = try Runtime.prepare(alloc, &plan);
    defer a.deinit(alloc);
    var b = try Runtime.prepare(alloc, &plan);
    defer b.deinit(alloc);
    const reference_output = try alloc.alloc(Samples, warmup + blocks);
    defer alloc.free(reference_output);
    const result = try alloc.alloc(Samples, warmup + blocks);
    defer alloc.free(result);

    // Neither the serial run nor output verification competes with a spinning helper.
    const serial = try measure(io, &a, reference_output, false);
    const persistent = try measure(io, &b, result, true);
    if (!std.mem.eql(u8, std.mem.sliceAsBytes(reference_output), std.mem.sliceAsBytes(result))) return error.OutputMismatch;
    for (result[warmup..]) |*samples| {
        for (samples) |x| if (!std.math.isFinite(x) or x <= 0) return error.InvalidOutput;
    }
    try std.json.Stringify.value(.{
        .graph = name,
        .frames = frames,
        .blocks = blocks,
        .warmup = warmup,
        .work = plan.work,
        .span = plan.ops[plan.sink].finish,
        .slots = plan.slots,
        .sample_slab_bytes = a.slab.len * @sizeOf(f32),
        .serial = serial,
        .persistent = persistent,
    }, .{}, writer);
    try writer.writeByte('\n');
}

pub fn main(init: std.process.Init) !void {
    var buffer: [2048]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    try compare(init.io, &stdout.interface, "demo", .{ .nodes = &demo, .sink = 50 });
    try compare(init.io, &stdout.interface, "wide", .{ .nodes = &wide, .sink = 24 });
    try stdout.interface.flush();
}

test "persistent helper and serial agree over 1000 blocks" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    var s = try Runtime.prepare(T.allocator, &p);
    defer s.deinit(T.allocator);
    var team = Duo{};
    const thread = try std.Thread.spawn(.{}, Duo.helper, .{&team});
    defer team.stop(thread);
    var a: [B]f32 = undefined;
    var x: [B]f32 = undefined;
    var y: [B]f32 = undefined;
    for (0..1000) |i| {
        const n = 1 + i % B;
        @memset(&a, @floatFromInt(i));
        var b = Block{ .rt = &r, .in = .{ a[0..n], a[0..n] }, .out = x[0..n] };
        try T.expect(b.render());
        b.rt = &s;
        b.out = y[0..n];
        try team.process(b);
        try T.expectEqualSlices(f32, x[0..n], y[0..n]);
    }
}

test "invalid graph limits, sink, channel, gain, arity and accumulated compensation" {
    const too_many: [N + 1]Node = @splat(demo[1]);
    try T.expectError(error.Capacity, compile(.{ .nodes = &too_many, .sink = 10 }));
    try T.expectError(error.Missing, compile(.{ .nodes = &demo, .sink = 9000 }));
    var ns = demo;
    ns[2].kind = .{ .input = 2 };
    try T.expectError(error.Channel, compile(.{ .nodes = &ns, .sink = 50 }));
    ns = demo;
    ns[1].a = 20;
    try T.expectError(error.Arity, compile(.{ .nodes = &ns, .sink = 50 }));
    ns = demo;
    ns[0].b = null;
    try T.expectError(error.Arity, compile(.{ .nodes = &ns, .sink = 50 }));
    ns = demo;
    // Even a disconnected processor must have valid settings.
    for ([_]f32{ std.math.nan(f32), std.math.inf(f32), -std.math.inf(f32) }) |value| {
        ns[5].kind = .{ .gain = value };
        try T.expectError(error.Gain, compile(.{ .nodes = &ns, .sink = 50 }));
    }
    ns = demo;
    ns[4].kind = .{ .latency = D + 1 };
    try T.expectError(error.Delay, compile(.{ .nodes = &ns, .sink = 50 }));
    // Two legal, serial delays may together need an illegal alignment
    // buffer on the dry input. The delayed branch alone is still valid.
    ns[4].kind = .{ .latency = D };
    ns[5] = .{ .id = 60, .kind = .{ .latency = 1 }, .a = 40 };
    ns[0].b = 60;
    try T.expectError(error.Delay, compile(.{ .nodes = &ns, .sink = 50 }));
    const p = try compile(.{ .nodes = &ns, .sink = 60 });
    try T.expectEqual(D + 1, p.ops[p.sink].arrival);
}

test "a direct input sink prunes disconnected cycles without reserving their storage" {
    var ns = demo;
    ns[3].a = 50;
    const p = try compile(.{ .nodes = &ns, .sink = 20 });
    try T.expectEqual(1, p.count);
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    try T.expectEqual(B, r.slab.len);
    var out: [2]f32 = undefined;
    const b = Block{ .rt = &r, .in = .{ &.{ 1, 2 }, &.{ 3, 4 } }, .out = &out };
    try T.expect(b.render());
    try T.expectEqualSlices(f32, b.in[1], &out);
}

test "a full chain uses two slots and sums identical operands exactly twice" {
    var nodes: [N]Node = undefined;
    nodes[0] = .{ .id = 0, .kind = .{ .input = 0 } };
    for (1..N - 1) |i| nodes[i] = .{ .id = i, .kind = .{ .gain = 1 }, .a = i - 1 };
    nodes[N - 1] = .{ .id = N - 1, .kind = .sum, .a = N - 2, .b = N - 2 };
    const p = try compile(.{ .nodes = &nodes, .sink = N - 1 });
    try T.expectEqual(N, p.count);
    try T.expectEqual(N, p.levels);
    try T.expectEqual(2, p.slots);
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    try T.expectEqual(2 * B, r.slab.len);
    var out: [2]f32 = undefined;
    const b = Block{ .rt = &r, .in = .{ &.{ 0.25, -0.75 }, &.{ 0, 0 } }, .out = &out };
    try T.expect(b.render());
    try T.expectEqualSlices(f32, &.{ 0.5, -1.5 }, &out);
}

test "every executor clears a malformed output and leaves the next sample on time" {
    const p = try compile(.{ .nodes = &demo, .sink = 50 });
    var r = try Runtime.prepare(T.allocator, &p);
    defer r.deinit(T.allocator);
    var team = Duo{};
    const thread = try std.Thread.spawn(.{}, Duo.helper, .{&team});
    defer team.stop(thread);
    var out: [2]f32 = undefined;
    var b = Block{ .rt = &r, .in = .{ &.{ 1, 0 }, &.{ 1, 0 } }, .out = &out };
    try team.process(b);
    for (0..2) |channel| {
        b.in = .{ &.{ 0, 0 }, &.{ 0, 0 } };
        b.in[channel] = &.{0};
        @memset(&out, 1);
        try T.expect(!b.render());
        try T.expectEqualSlices(f32, &.{ 0, 0 }, &out);
        @memset(&out, 1);
        try T.expectError(error.Shape, b.offlineTwo());
        try T.expectEqualSlices(f32, &.{ 0, 0 }, &out);
        @memset(&out, 1);
        try T.expectError(error.Shape, team.process(b));
        try T.expectEqualSlices(f32, &.{ 0, 0 }, &out);
    }
    b.in = .{ &.{ 0, 0 }, &.{ 0, 0 } };
    try team.process(b);
    try T.expectEqualSlices(f32, &.{ 0, 1.5 }, &out);
}

/// An independent renderer for a document in known dependency order. Give
/// every logical value a private buffer for the whole stream. Delay by array
/// indexing so neither block boundaries, slots nor ring cursors are shared
/// with the implementation under test.
const Stream = [2 * D + 7]f32;
fn reference(nodes: []const Node, inputs: *const [2]Stream, values: *[N]Stream) !void {
    var latency: [N]usize = @splat(0);
    for (nodes, 0..) |node, i| {
        const dst = &values[i];
        if (node.kind == .input) {
            dst.* = inputs[node.kind.input];
            continue;
        }
        const a = try resolve(nodes[0..i], node.a.?);
        latency[i] = latency[a];
        switch (node.kind) {
            .input => unreachable,
            .gain => |g| for (dst, values[a]) |*y, x| {
                y.* = g * x;
            },
            .latency => |d| {
                latency[i] += d;
                @memset(dst[0..d], 0);
                @memcpy(dst[d..], values[a][0 .. dst.len - d]);
            },
            .sum => {
                const b = try resolve(nodes[0..i], node.b.?);
                latency[i] = @max(latency[a], latency[b]);
                const left = latency[i] - latency[a];
                const right = latency[i] - latency[b];
                for (dst, 0..) |*y, k| {
                    const x = if (k >= left) values[a][k - left] else 0;
                    const z = if (k >= right) values[b][k - right] else 0;
                    y.* = x + z;
                }
            },
        }
    }
}

test "random DAGs match unique buffers for shuffled documents, jobs and block sizes" {
    var prng = std.Random.DefaultPrng.init(0x5eed);
    const random = prng.random();
    var input: [2]Stream = undefined;
    for (&input) |*channel| for (channel) |*x| {
        x.* = random.float(f32) - 0.5;
    };
    for (0..128) |trial| {
        errdefer std.debug.print("graph {d}\n", .{trial});
        var graph: [N]Node = undefined;
        const nodes = graph[0..random.intRangeAtMost(usize, 3, N)];
        nodes[0] = .{ .id = 100, .kind = .{ .input = 0 } };
        nodes[1] = .{ .id = 101, .kind = .{ .input = 1 } };
        for (nodes[2..], 2..) |*node, i| {
            const a = nodes[random.uintLessThan(usize, i)].id;
            const b = nodes[random.uintLessThan(usize, i)].id;
            node.* = .{ .id = 100 + i, .kind = .sum, .a = a };
            switch (random.uintLessThan(u8, 4)) {
                0 => node.kind = .{ .gain = random.float(f32) * 2 - 1 },
                // Even a chain spanning every node stays inside the delay limit.
                1 => node.kind = .{ .latency = random.intRangeAtMost(u16, 0, D / N) },
                else => node.b = b,
            }
        }
        var values: [N]Stream = undefined;
        try reference(nodes, &input, &values);
        const sink = nodes[nodes.len - 1].id;
        random.shuffle(Node, nodes);
        const p = try compile(.{ .nodes = nodes, .sink = sink });
        var r = try Runtime.prepare(T.allocator, &p);
        defer r.deinit(T.allocator);
        var output: [B]f32 = undefined;
        var at: usize = 0;
        while (at < input[0].len) {
            const n = @min(random.intRangeAtMost(usize, 1, B), input[0].len - at);
            const b = Block{ .rt = &r, .in = .{ input[0][at..][0..n], input[1][at..][0..n] }, .out = output[0..n] };
            const poison = std.math.nan(f32);
            @memset(r.slab[0 .. p.slots * B], poison);
            var order = p.order;
            for (0..p.levels) |level| {
                const jobs = order[p.begin[level]..p.begin[level + 1]];
                random.shuffle(usize, jobs);
                for (jobs) |i| {
                    const dst = r.audio(p.ops[i].slot);
                    try T.expect(std.math.isNan(dst[0]));
                    b.run(i);
                    const expected = &values[nodes[i].id - 100];
                    try T.expectEqualSlices(f32, expected[at..][0..n], dst[0..n]);
                    for (dst[n..]) |x| try T.expect(std.math.isNan(x));
                }
                // Readers in this level all finish before a slot can expire.
                for (p.order[0..p.count]) |i| {
                    if (p.ops[i].last == level and i != p.sink) @memset(r.audio(p.ops[i].slot), poison);
                }
            }
            b.copyOut();
            try T.expectEqualSlices(f32, values[sink - 100][at..][0..n], b.out);
            at += n;
        }
    }
}
