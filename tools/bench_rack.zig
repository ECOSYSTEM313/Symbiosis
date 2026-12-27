//! Invoked by bench_rack.sh in a temporary project. Timings are medians,
//! with alternating order to reduce bias from warming up the machine.
const std = @import("std");
const Module = @import("rack/module.zig");
const sig = @import("rack/signal.zig");
const Before = struct {
    const Strip = @import("rack/old_strip.zig");
    const Ring = @import("rack/old_ring.zig").Ring;
};
const After = struct {
    const Strip = @import("rack/strip.zig");
    const Ring = @import("rack/ring.zig").Ring;
};
const Case = enum { plain, sends, moving, single_frame, queue, peek_and_pop };
pub fn main(init: std.process.Init) !void {
    std.debug.print("Queue storage in bytes  {d} -> {d}\n", .{ @sizeOf(Before.Ring([2]usize, 1024)), @sizeOf(After.Ring([2]usize, 1024)) });
    for (std.enums.values(Case)) |case| {
        // The two-thread timings are particularly sensitive to CPU scheduling.
        const trials: usize = switch (case) {
            .queue, .peek_and_pop => 33,
            else => 11,
        };
        var old: [33]f64 = undefined;
        var new: [33]f64 = undefined;
        for (0..trials) |n| {
            if (n % 2 == 0) old[n] = try measure(Before, init.io, case);
            new[n] = try measure(After, init.io, case);
            if (n % 2 != 0) old[n] = try measure(Before, init.io, case);
        }
        std.mem.sort(f64, old[0..trials], {}, std.sort.asc(f64));
        std.mem.sort(f64, new[0..trials], {}, std.sort.asc(f64));
        const unit = switch (case) {
            .queue, .peek_and_pop => "message",
            .single_frame => "frame",
            else => "64 frames",
        };
        std.debug.print("{s} median ns/{s}  {d:.2} -> {d:.2}\n", .{ @tagName(case), unit, old[trials / 2], new[trials / 2] });
    }
}

fn elapsed(io: std.Io, start: std.Io.Timestamp, comptime n: usize) f64 {
    return @as(f64, @floatFromInt(start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds())) / n;
}

fn measure(comptime impl: type, io: std.Io, case: Case) !f64 {
    switch (case) {
        .queue => return queue(impl, io, false),
        .peek_and_pop => return queue(impl, io, true),
        else => {},
    }
    const m = try Module.create(std.heap.smp_allocator, .channel, 1, 48000);
    defer m.release();
    var strip = impl.Strip{};
    var in: Module.Inputs = undefined;
    in.count[0] = 1;
    for (&in.values[0][0], 0..) |*p, i| {
        const x: f32 = @floatFromInt(i);
        p.* = .{ x / 128, -x / 64 };
    }
    const frames: usize = if (case == .single_frame) 1 else sig.block;
    const ctx = sig.Context{ .rate = 48000, .tempo = 128, .playing = true, .jump = false, .position = 0, .increment = 0, .frames = frames };
    if (case == .sends) {
        m.set(1, -33);
        m.set(0, 65);
        m.set(impl.Strip.width, 127);
        m.set(impl.Strip.polarity, 1);
        m.set(Module.first_send, 65);
        m.set(Module.first_send + 1, 20);
        m.set(impl.Strip.pre + 1, 1);
    }
    strip.process(m, &in, &ctx, 0, frames);
    const n = 100_000;
    const start = std.Io.Clock.awake.now(io);
    for (0..n) |k| {
        if (case == .moving) m.params[0].store(@intCast(k % 120), .monotonic);
        in.values[0][0][0][1] = @as(f32, @floatFromInt(k % 127)) / 128;
        strip.process(m, &in, &ctx, 0, frames);
        std.mem.doNotOptimizeAway(m.out.ptr);
    }
    return elapsed(io, start, n);
}

fn queue(comptime impl: type, io: std.Io, comptime peek: bool) !f64 {
    const Q = impl.Ring([2]usize, 1024);
    const n = 2_097_152;
    const producer = struct {
        fn send(q: *Q) void {
            for (0..n) |i| while (!q.push(.{ i, ~i })) std.atomic.spinLoopHint();
        }
    };
    var q = Q{};
    const start = std.Io.Clock.awake.now(io);
    const worker = try std.Thread.spawn(.{}, producer.send, .{&q});
    for (0..n) |i| {
        if (peek) {
            const front = while (true) {
                if (q.first()) |msg| break msg;
                std.atomic.spinLoopHint();
            };
            if (front[0] != i or front[1] != ~i) @panic("unexpected front of queue");
        }
        const item = while (true) {
            if (q.pop()) |msg| break msg;
            std.atomic.spinLoopHint();
        };
        if (item[0] != i or item[1] != ~i) @panic("unexpected message");
    }
    worker.join();
    return elapsed(io, start, n);
}
