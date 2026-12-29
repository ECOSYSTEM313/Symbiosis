//! Takes along what the rack plays, for whoever writes it to files: the master,
//! and the tracks one by one, or whatever else gives sound. What comes late through effects that look ahead is
//! moved back to its place in the song, so that all of them begin with the same
//! beat. The audio thread fills the rings, and one other thread empties them.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Plan = @import("patch.zig").Plan;
const Track = @import("track.zig");
const Pair = sig.Pair;
const Atomic = @import("wide").Value;
const Outlet = @This();
const never = std.math.maxInt(u64);

pub const Tap = struct {
    /// What is heard here, with all of its voices. Null for the master.
    module: ?*Module,
    output: u8 = 0,
    ring: []Pair,
    /// How many frames have gone in and come out.
    given: Atomic(u64) = .init(0),
    taken: Atomic(u64) = .init(0),
    // Audio thread.
    /// How many frames it is behind the song, and whether the rack has it.
    late: u32 = 0,
    here: bool = false,
    /// So many of the next frames lie before the beginning. Below zero, as many
    /// are missing, and silence takes their place.
    skip: i64 = 0,

    /// What has come in, or its first part. It belongs to whoever asks, until
    /// `drop` gives the room back.
    pub fn next(t: *const Tap) []Pair {
        const r = t.taken.load(.monotonic);
        const n = t.given.load(.acquire) - r;
        const at: usize = @intCast(r % t.ring.len);
        return t.ring[at..][0..@min(n, t.ring.len - at)];
    }
    pub fn drop(t: *Tap, frames: usize) void {
        t.taken.store(t.taken.load(.monotonic) + frames, .release);
    }
    /// Puts in as many as fit before the end. Null is silence.
    fn put(t: *Tap, from: ?[]const Pair, frames: usize, end: u64) usize {
        const w = t.given.load(.monotonic);
        const room = t.ring.len - (w - t.taken.load(.acquire));
        const n: usize = @intCast(@min(frames, room, end -| w));
        const at: usize = @intCast(w % t.ring.len);
        const first = @min(n, t.ring.len - at);
        for ([_][]Pair{ t.ring[at..][0..first], t.ring[0 .. n - first] }, [_]usize{ 0, first }) |to, done| {
            if (from) |x| @memcpy(to, x[done..][0..to.len]) else @memset(to, sig.both(0));
        }
        t.given.store(w + n, .release);
        return n;
    }
    /// What the module gives in this block. `room` is for whoever has several voices.
    fn sound(t: *const Tap, m: *const Module, room: *[sig.block]Pair, frames: usize) []const Pair {
        const from = &m.out[t.output];
        if (from.* == .audio and from.count() == 1) return from.audio.data[0][0..frames];
        @memset(room, sig.both(0));
        for (0..from.count()) |v| for (room[0..frames], 0..) |*x, i| {
            x.* += from.at(v, i);
        };
        return room[0..frames];
    }
    fn fill(t: *Tap, o: *Outlet, from: ?[]const Pair, frames: usize, end: u64) void {
        const before: usize = @intCast(std.math.clamp(t.skip, 0, @as(i64, @intCast(frames))));
        t.skip -= @intCast(before);
        if (t.skip > 0) return;
        if (t.skip < 0) t.skip += @intCast(t.put(null, @intCast(-t.skip), end));
        const more = frames - before;
        const done = if (t.skip < 0) 0 else t.put(if (from) |x| x[before..] else null, more, end);
        // The end may be set to a place that already lies behind.
        if (done == more or t.given.load(.monotonic) >= end) return;
        t.skip -= @intCast(more - done);
        o.lost.store(true, .monotonic);
    }
};

taps: []Tap,
/// Begins with the next bar, and ends after so many ticks of the song, if that
/// is known. Otherwise somebody calls `begin`.
bar: bool = false,
ticks: ?f64 = null,
/// Count actual downbeats across loops and signature changes for live exports.
bars: u32 = 0,
passed: u32 = 0,
/// All of them get this many frames.
end: Atomic(u64) = .init(never),
/// Main thread: it ends with the bar.
enough: Atomic(bool) = .init(false),
/// Audio thread: it has begun, and how many frames of the song have passed since.
runs: Atomic(bool) = .init(false),
count: Atomic(u64) = .init(0),
/// The count when the song was stopped, or the largest number while it plays.
stopped: Atomic(u64) = .init(never),
/// A ring was full. What could not get in is silent.
lost: Atomic(bool) = .init(false),
// Audio thread.
serial: u64 = 0,
/// The tick of its beginning.
origin: f64 = 0,

/// With the first frame of the next block.
pub fn begin(o: *Outlet) void {
    o.start(0, 0);
}
fn start(o: *Outlet, frame: usize, tick: f64) void {
    o.origin = tick;
    for (o.taps) |*t| t.skip = @as(i64, t.late) + @as(i64, @intCast(frame));
    o.runs.store(true, .release);
}
/// Everybody has all of it.
pub fn over(o: *const Outlet) bool {
    const end = o.end.load(.acquire);
    for (o.taps) |*t| if (t.given.load(.acquire) < end) return false;
    return true;
}
/// The frame of this block where the next bar begins.
fn line(ctx: *const sig.Context) ?struct { usize, f64 } {
    const x = Track.downbeat(ctx) orelse return null;
    return .{ x.frame, @floatFromInt(x.tick) };
}
/// Audio thread, after every block.
pub fn take(o: *Outlet, p: *const Plan, ctx: *const sig.Context, master: []const Pair) void {
    if (p.serial != o.serial) o.meet(p);
    var from: usize = 0;
    if (!o.runs.load(.monotonic)) {
        if (!o.bar or !ctx.playing) return;
        const frame, const tick = line(ctx) orelse return;
        o.start(frame, tick);
        from = frame;
    }
    const count = o.count.load(.monotonic);
    if (o.bar and ctx.playing and o.end.load(.monotonic) == never) {
        if (line(ctx)) |x| {
            const frame, const tick = x;
            // Several bars may have gone by while the song stood somewhere else.
            if (count + frame > from and o.bars != 0) o.passed += 1;
            const full = if (o.bars != 0) o.passed >= o.bars else if (o.ticks) |n| tick - o.origin >= n - 1e-6 else false;
            if (count + frame > from and (full or o.enough.load(.acquire))) o.end.store(count + frame - from, .release);
        }
    }
    if (ctx.playing) o.stopped.store(never, .release) else if (o.stopped.load(.monotonic) == never) o.stopped.store(count, .release);
    const end = o.end.load(.acquire);
    var room: [sig.block]Pair = undefined;
    for (o.taps) |*t| t.fill(o, if (t.module) |m| (if (t.here) t.sound(m, &room, ctx.frames) else null) else master, ctx.frames, end);
    o.count.store(count + ctx.frames - from, .release);
}
/// Another plan is in use. Some are later than before, or earlier.
fn meet(o: *Outlet, p: *const Plan) void {
    o.serial = p.serial;
    for (o.taps) |*t| {
        var late = t.late;
        if (t.module) |m| {
            t.here = false;
            for (p.groups) |g| for (g.nodes) |n| if (n.module == m) {
                t.here = true;
                late = n.ready;
            };
        } else late = p.late;
        if (o.runs.load(.monotonic)) t.skip += @as(i64, late) - t.late;
        t.late = late;
    }
}
