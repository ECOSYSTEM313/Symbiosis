//! Retrospective capture of the last eight *complete* beats of the master.
//! Each boundary comes from the callback's performance clock, including tempo
//! changes and rests. The audio thread owns all mutable state except the
//! snapshot exchange and atomic stereo frames shared with one main reader.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Exchange = @import("../rack/exchange.zig").Exchange;
const Print = @This();

const beats = 8;
const ticks = 960;
const epsilon = 0.000001;
const Window = struct { first: usize = 0, end: usize = 0 };

alloc: std.mem.Allocator,
rate: f64,
words: []u64,
/// Absolute frame up to which the writer has claimed space, exclusive.
reserved: std.atomic.Value(usize) = .init(0),
complete: Exchange(Window) = .{ .slots = @splat(.{}) },
// Audio thread.
written: usize = 0,
expected: ?f64 = null,
boundary: f64 = 0,
/// How far the beats of the song are from those of the performance clock, in ticks.
phase: f64 = 0,
starts: [beats]usize = undefined,
count: usize = 0,
oldest: usize = 0,

/// Main thread. Fourteen seconds includes the partial ninth beat at 40 BPM.
pub fn init(alloc: std.mem.Allocator, rate: f64) !*Print {
    if (!(rate >= 1 and rate <= 384000)) return error.UnsupportedRate;
    const p = try alloc.create(Print);
    errdefer alloc.destroy(p);
    const words = try alloc.alloc(u64, @intFromFloat(@ceil(rate * 14)));
    @memset(words, 0);
    p.* = .{ .alloc = alloc, .rate = rate, .words = words };
    return p;
}

/// Main thread, once rendering has stopped.
pub fn deinit(p: *Print) void {
    p.alloc.free(p.words);
    p.alloc.destroy(p);
}

/// Audio thread. Skip a full turn so an in-progress copy of the old
/// project also fails its final check, without clearing megabytes of PCM.
pub fn reset(p: *Print) void {
    p.written +%= p.words.len;
    p.reserved.store(p.written, .release);
    p.complete.publish(&.{});
    p.expected = null;
    p.count = 0;
    p.oldest = 0;
}

fn mark(p: *Print, frame: usize) void {
    if (p.count == beats) {
        p.complete.publish(&.{ .first = p.starts[p.oldest], .end = frame });
    } else p.count += 1;
    p.starts[p.oldest] = frame;
    p.oldest = (p.oldest + 1) % beats;
}

/// Audio thread, once per slice, after the master strip and before the
/// browser and metronome. Pass actual silence during rests. A gap breaks
/// the history so two unrelated pieces of a performance stay separate.
pub fn push(p: *Print, ctx: *const sig.Context, out: []const sig.Pair) void {
    if (out.len == 0) return;
    const start = ctx.performance;
    const step = ctx.increment;
    if (p.rate != ctx.rate or !(start >= 0 and start < 0x1p52 and step > 0 and step <= ticks)) {
        if (p.expected != null) p.reset();
        return;
    }
    if (p.expected) |at| {
        if (@abs(start - at) > epsilon) p.reset();
    }
    // While the song plays, its beats count. They move against the performance
    // clock when it starts, stops or jumps, and then eight new ones are needed.
    const phase = if (ctx.playing) ctx.position - start else 0;
    const turned = @abs(@mod(phase - p.phase + ticks / 2, ticks) - ticks / 2) > 1;
    if (p.expected == null or turned) {
        if (turned) {
            p.complete.publish(&.{});
            p.count = 0;
            p.oldest = 0;
        }
        p.phase = phase;
        p.boundary = @ceil((start + phase - epsilon) / ticks) * ticks - phase;
    }

    // Reserve before writing. Each stereo frame is one atomic word. A
    // reader that observes even one replacement also observes this claim
    // when it checks the window again, and discards the entire copy.
    const end = p.written +% out.len;
    p.reserved.store(end, .release);
    var i = p.written % p.words.len;
    for (out) |frame| {
        @atomicStore(u64, &p.words[i], @bitCast(frame), .release);
        i += 1;
        if (i == p.words.len) i = 0;
    }

    const n: f64 = @floatFromInt(out.len);
    const until = start + step * n;
    // Each marker addresses the first frame on or after the beat. An end
    // exactly at the block boundary completes a beat without borrowing
    // the first frame of the following block.
    while (p.boundary <= until + epsilon) : (p.boundary += ticks) {
        const offset: usize = @intFromFloat(std.math.clamp(@ceil((p.boundary - start - epsilon) / step), 0, n));
        p.mark(p.written +% offset);
    }
    p.written = end;
    p.expected = until;
}

fn check(p: *const Print, first: usize) !void {
    if (p.reserved.load(.acquire) -% first > p.words.len) return error.HistoryOverrun;
}

/// Main thread. Caller owns the result. Never retries or waits for a
/// quieter callback. A slow tempo or a writer that laps the copy is
/// reported explicitly so no incomplete take reaches the grid.
pub fn last(p: *Print, alloc: std.mem.Allocator) ![]sig.Pair {
    const w = (p.complete.take() orelse p.complete.current()).*;
    if (w.end == w.first) return error.IncompleteHistory;
    try p.check(w.first);
    const frames = try alloc.alloc(sig.Pair, w.end -% w.first);
    errdefer alloc.free(frames);
    var i = w.first % p.words.len;
    for (frames) |*frame| {
        frame.* = @bitCast(@atomicLoad(u64, &p.words[i], .acquire));
        i += 1;
        if (i == p.words.len) i = 0;
    }
    try p.check(w.first);
    return frames;
}

test {
    _ = @import("print_tests.zig");
}
