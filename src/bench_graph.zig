//! Hardware-free benchmark. Time Engine.render only, excluding setup, output
//! validation and device I/O. Emit one JSON object per scenario on stdout.
const std = @import("std");
const builtin = @import("builtin");
const Decks = @import("app/decks.zig");
const DeckBenchmark = @import("app/deck_benchmark.zig");

comptime {
    if (builtin.os.tag != .macos) _ = @import("elsewhere.zig");
}

const Patch = @import("rack/patch.zig");
const sig = @import("rack/signal.zig");
const alloc = std.heap.smp_allocator;
const Writer = std.Io.Writer;
const Mode = enum { all, decks, graph, tracks, pdc };

const Options = struct {
    rate: usize = 48000,
    frames: usize = 64,
    blocks: usize = 1000,
    warmup: usize = 128,
    mode: Mode = .all,
    tracks: usize = 128,
    midi: usize = 0,

    fn parse(args: []const [:0]const u8) !Options {
        var o: Options = .{};
        args: for (args) |arg| {
            const eq = std.mem.findScalar(u8, arg, '=') orelse return error.InvalidArgument;
            const value = arg[eq + 1 ..];
            inline for (@typeInfo(Options).@"struct".field_names) |name| {
                if (std.mem.eql(u8, arg[0..eq], name)) {
                    @field(o, name) = if (@FieldType(Options, name) == Mode)
                        std.meta.stringToEnum(Mode, value) orelse return error.InvalidArgument
                    else
                        try std.fmt.parseInt(usize, value, 10);
                    continue :args;
                }
            }
            return error.InvalidArgument;
        }
        if (o.rate < 8000 or o.rate > 192000 or o.frames == 0 or o.frames > sig.Sides.room or
            o.tracks == 0 or o.tracks > @import("app/session.zig").max_strips or o.midi > o.tracks or
            o.blocks == 0 or o.blocks > 1_000_000 or o.warmup > 100_000) return error.OutOfRange;
        return o;
    }
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const o = Options.parse(args[1..]) catch |err| {
        std.debug.print("Usage: bench-graph [mode=all|decks|graph|tracks|pdc] [tracks=128] [midi=0] [rate=48000] [frames=64] [blocks=1000] [warmup=128]\n", .{});
        return err;
    };
    var buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buf);
    const w = &stdout.interface;
    if (o.mode == .pdc) return comparePdc(init.io, w, o);
    if (o.mode == .tracks) return trackLoad(init.io, w, o);
    if (o.mode != .graph) {
        try decks(init.io, w, o, false);
        try decks(init.io, w, o, true);
    }
    if (o.mode != .decks) for ([_]usize{ 256, 512, 1023 }) |edges| {
        try compileGraph(init.io, w, o.rate, edges, true);
        try compileGraph(init.io, w, o.rate, edges, false);
    };
}

fn report(w: *Writer, value: anytype) !void {
    try std.json.Stringify.value(value, .{}, w);
    try w.writeByte('\n');
    try w.flush();
}

fn now(io: std.Io) i128 {
    return std.Io.Clock.awake.now(io).nanoseconds;
}

// Nearest rank, including for runs shorter than 1,000 blocks.
fn percentile(sorted: []const u64, permille: usize) u64 {
    return sorted[(sorted.len * permille + 999) / 1000 - 1];
}

fn peak(samples: []const sig.Pair) !f32 {
    var high: f32 = 0;
    for (samples) |pair| {
        if (!std.math.isFinite(pair[0]) or !std.math.isFinite(pair[1])) return error.NonFiniteAudio;
        high = @max(high, @abs(pair[0]), @abs(pair[1]));
    }
    return high;
}

fn decks(io: std.Io, w: *Writer, o: Options, locked: bool) !void {
    const s = try DeckBenchmark.create(alloc, @floatFromInt(o.rate), locked);
    defer s.destroy();
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    sides.* = .{ .count = 2 };
    s.engine.sides = sides;
    defer s.engine.sides = null;

    const samples = try alloc.alloc(sig.Pair, o.frames);
    defer alloc.free(samples);
    const times = try alloc.alloc(u64, o.blocks);
    defer alloc.free(times);
    const budget = o.frames * std.time.ns_per_s / o.rate;
    var overruns: usize = 0;
    var streak: usize = 0;
    var longest: usize = 0;
    var master_peak: f32 = 0;
    var cue_peak: f32 = 0;
    for (0..o.warmup) |_| s.engine.render(samples);
    for (times) |*duration| {
        const start = now(io);
        s.engine.render(samples);
        duration.* = @intCast(now(io) - start);
        if (duration.* > budget) {
            overruns += 1;
            streak += 1;
            longest = @max(longest, streak);
        } else streak = 0;
        if (sides.used & 2 == 0) return error.NoCueRoute;
        master_peak = @max(master_peak, try peak(samples));
        cue_peak = @max(cue_peak, try peak(sides.data[1][0..o.frames]));
    }
    if (master_peak == 0 or cue_peak == 0) return error.SilentOutput;
    try DeckBenchmark.verify(s, locked);
    std.mem.sort(u64, times, {}, std.sort.asc(u64));
    const worst = times[times.len - 1];
    try report(w, .{
        .kind = "render",
        .optimize = @tagName(builtin.mode),
        .arch = @tagName(builtin.cpu.arch),
        .decks = Decks.count,
        .key_lock = locked,
        .rate = o.rate,
        .frames = o.frames,
        .quantum = sig.block,
        .blocks = o.blocks,
        .warmup = o.warmup,
        .budget_ns = budget,
        .median_ns = percentile(times, 500),
        .p99_ns = percentile(times, 990),
        .p999_ns = percentile(times, 999),
        .max_ns = worst,
        .overruns = overruns,
        .worst_lateness_ns = worst -| budget,
        .longest_overrun_streak = longest,
        .master_peak = master_peak,
        .cue_peak = cue_peak,
    });
}

// Compare equal cable counts. Fan out to independent branches and sum them
// back at the master. An odd count also sends a dry path directly to master.
fn compileGraph(io: std.Io, w: *Writer, rate: usize, edges: usize, wide: bool) !void {
    var patch = Patch{ .alloc = alloc, .rate = @floatFromInt(rate) };
    defer patch.deinit();
    const src = try patch.add(.amp);
    const out = try patch.add(.out);
    if (wide) {
        for (0..edges / 2) |_| {
            const branch = try patch.add(.amp);
            try patch.connect(src, 0, branch, 0);
            try patch.connect(branch, 0, out, 0);
        }
        if (edges % 2 != 0) try patch.connect(src, 0, out, 0);
    } else {
        var prev = src;
        for (1..edges) |_| {
            const next = try patch.add(.amp);
            try patch.connect(prev, 0, next, 0);
            prev = next;
        }
        try patch.connect(prev, 0, out, 0);
    }
    var times: [9]u64 = undefined;
    var capacity: usize = 0;
    (try patch.compile()).destroy();
    for (&times) |*duration| {
        const start = now(io);
        const plan = try patch.compile();
        duration.* = @intCast(now(io) - start);
        defer plan.destroy();
        if (plan.groups.len != patch.modules.items.len) return error.InvalidPlan;
        capacity = plan.arena.queryCapacity();
    }
    std.mem.sort(u64, &times, {}, std.sort.asc(u64));
    try report(w, .{
        .kind = "compile",
        .optimize = @tagName(builtin.mode),
        .arch = @tagName(builtin.cpu.arch),
        .shape = @as([]const u8, if (wide) "fanout" else "chain"),
        .rate = rate,
        .modules = patch.modules.items.len,
        .edges = patch.cables.items.len,
        .iterations = times.len,
        .warmup = 1,
        .median_ns = percentile(&times, 500),
        .max_ns = times[times.len - 1],
        .plan_bytes = @sizeOf(Patch.Plan),
        .arena_capacity_bytes = capacity,
    });
}

fn trackLoad(io: std.Io, w: *Writer, o: Options) !void {
    const tracks = @import("app/track_benchmark.zig");
    const s = try tracks.create(alloc, @floatFromInt(o.rate), o.tracks, o.midi);
    defer s.destroy();
    const samples = try alloc.alloc(sig.Pair, o.frames);
    defer alloc.free(samples);
    const times = try alloc.alloc(u64, o.blocks);
    defer alloc.free(times);
    const budget = o.frames * std.time.ns_per_s / o.rate;
    var overruns: usize = 0;
    var maximum: f32 = 0;
    for (0..o.warmup) |_| s.engine.render(samples);
    for (times) |*duration| {
        const start = now(io);
        s.engine.render(samples);
        duration.* = @intCast(now(io) - start);
        if (duration.* > budget) overruns += 1;
        maximum = @max(maximum, try peak(samples));
    }
    if (maximum == 0) return error.SilentOutput;
    try tracks.verify(s);
    std.mem.sort(u64, times, {}, std.sort.asc(u64));
    try report(w, .{
        .kind = "tracks",
        .optimize = @tagName(builtin.mode),
        .arch = @tagName(builtin.cpu.arch),
        .audio = o.tracks - o.midi,
        .midi = o.midi,
        .rate = o.rate,
        .frames = o.frames,
        .blocks = o.blocks,
        .warmup = o.warmup,
        .budget_ns = budget,
        .median_ns = percentile(times, 500),
        .p99_ns = percentile(times, 990),
        .max_ns = times[times.len - 1],
        .overruns = overruns,
        .master_peak = maximum,
    });
}

// One random source feeds two independent filters. The limiter on just
// one branch forces the other to wait at the master. Same seed in each run.
fn comparePdc(io: std.Io, w: *Writer, o: Options) !void {
    const Engine = @import("rack/engine.zig");
    const times = try alloc.alloc(u64, o.blocks);
    defer alloc.free(times);
    const audio = try alloc.alloc(sig.Pair, o.frames);
    defer alloc.free(audio);
    var reference: ?u64 = null;
    for ([_]bool{ false, true }) |offline| {
        if (offline and builtin.os.tag != .macos) break;
        var patch = Patch{ .alloc = alloc, .rate = @floatFromInt(o.rate), .offline = true };
        defer patch.deinit();
        var engine = Engine{ .alloc = alloc, .rate = @floatFromInt(o.rate) };
        defer engine.deinit();
        const source = try patch.add(.consus7_random);
        const a = try patch.add(.consus7_lpf);
        const b = try patch.add(.consus7_lpf);
        const late = try patch.add(.limiter);
        const out = try patch.add(.out);
        try patch.connect(source, 0, a, 0);
        try patch.connect(source, 0, b, 0);
        try patch.connect(a, 0, out, 0);
        try patch.connect(b, 0, late, 0);
        try patch.connect(late, 0, out, 0);
        try engine.publish(&patch);
        const plan = engine.plans.getLast();
        if (offline) {
            plan.prepareBounce();
            if (plan.spare_inputs == null) return error.MissingPair;
        }
        var fingerprint = std.hash.Wyhash.init(0);
        var maximum: f32 = 0;
        for (0..o.warmup) |_| engine.render(audio);
        for (times) |*elapsed| {
            const start = now(io);
            engine.render(audio);
            elapsed.* = @intCast(now(io) - start);
            maximum = @max(maximum, try peak(audio));
            fingerprint.update(std.mem.sliceAsBytes(audio));
        }
        if (maximum == 0) return error.SilentOutput;
        const hash = fingerprint.final();
        if (reference) |serial| if (serial != hash) return error.OutputChanged;
        reference = hash;
        std.mem.sort(u64, times, {}, std.sort.asc(u64));
        try report(w, .{ .kind = "pdc", .paired = offline, .rate = o.rate, .frames = o.frames, .blocks = o.blocks, .late = plan.late, .median_ns = percentile(times, 500), .p99_ns = percentile(times, 990), .worst_ns = times[times.len - 1], .peak = maximum, .hash = hash });
    }
}
