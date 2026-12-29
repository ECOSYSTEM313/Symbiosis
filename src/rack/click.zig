//! A metronome: a knock on every beat of the timeline, and a brighter one where a bar
//! begins. It is heard past the rack, so nothing that is recorded or exported has it.
const std = @import("std");
const sig = @import("signal.zig");
const bar = @import("track.zig").bar;
const Atomic = std.atomic.Value;
const Click = @This();
const beat = bar / 4;
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;

/// Set by the main thread: it knocks while the song plays.
on: Atomic(bool) = .init(false),
/// Set by the main thread before the song begins: so many bars are counted first.
/// That can be heard in any case, and only happens once.
count: Atomic(u32) = .init(0),
/// Set by the main thread: how loud it is, as a factor.
gain: Atomic(u32) = .init(@bitCast(@as(f32, 1))),
/// Read by the main thread: the ticks until the song begins, while they are counted.
left: Atomic(u32) = .init(0),

/// Frames so far, and those on which a knock begins. The rack may be heard much later
/// than the song is there.
now: u64 = 0,
due: [16]struct { at: u64, first: bool } = undefined,
waiting: usize = 0,
/// Seconds since the last one began, and its pitch.
since: f32 = 1,
pitch: f32 = 0,
level: f32 = 0,

/// Finds the beats in the next frames, which begin at a place on the timeline. Like a
/// note, a beat comes with the first frame that is not before it.
pub fn look(c: *Click, place: f64, increment: f64, done: usize, frames: usize, late: usize) void {
    c.schedule(&.{}, place, increment, done, frames, late, null);
}
pub fn lookIn(c: *Click, meters: *const @import("meter.zig"), place: f64, increment: f64, done: usize, frames: usize, late: usize) void {
    c.schedule(meters, place, increment, done, frames, late, null);
}
pub fn lookAt(c: *Click, ctx: *const sig.Context, place: f64, done: usize, late: usize) void {
    c.schedule(ctx.meters, place, ctx.increment, done, ctx.frames, late, ctx);
}
fn schedule(c: *Click, meters: *const @import("meter.zig"), place: f64, increment: f64, done: usize, frames: usize, late: usize, context: ?*const sig.Context) void {
    // Include a pulse between the previous sample and this block's first.
    if (increment <= 0) return;
    var tick: i64 = @as(i64, @intFromFloat(@floor(place - increment * (1 - epsilon)))) + 1;
    while (c.waiting < c.due.len) {
        const b = meters.at(tick);
        const pulse: i64 = @import("meter.zig").choices[b.meter].pulse();
        const at = @min(b.end, b.start + @divFloor(tick - b.start + pulse - 1, pulse) * pulse);
        const ticks = @as(f64, @floatFromInt(at)) - place;
        const offset = if (context) |ctx| ctx.frameOf(ctx.position + ticks) else ticks / increment;
        const frame = @max(0, @ceil(offset - epsilon));
        if (frame >= @as(f64, @floatFromInt(frames))) return;
        c.due[c.waiting] = .{ .at = c.now + done + @as(u64, @intFromFloat(frame)) + late, .first = at == b.start or at == b.end };
        c.waiting += 1;
        tick = at + 1;
    }
}
/// After all of the frames of a buffer have been played.
pub fn mix(c: *Click, rate: f32, out: []sig.Pair) void {
    defer c.now += out.len;
    for (out, 0..) |*y, i| {
        const now = c.now + i;
        if (c.waiting > 0 and c.due[0].at <= now) {
            c.since = 0;
            c.pitch = if (c.due[0].first) 1760 else 1174.7;
            c.level = @as(f32, if (c.due[0].first) 0.34 else 0.22) * @as(f32, @bitCast(c.gain.load(.monotonic)));
            c.waiting -= 1;
            std.mem.copyForwards(@TypeOf(c.due[0]), c.due[0..c.waiting], c.due[1 .. c.waiting + 1]);
        }
        if (c.since > 0.1) {
            if (c.waiting == 0) return;
            continue;
        }
        // Wood: two pitches that do not fit together, and the higher one is over first.
        const turn = c.since * c.pitch * 2 * std.math.pi;
        const x = @sin(turn) * @exp(-c.since / 0.014) + 0.5 * @sin(turn * 2.71) * @exp(-c.since / 0.004);
        y.* += sig.both(c.level * x);
        c.since += 1 / rate;
    }
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
test "every beat is found once, also between two frames" {
    for ([_]f64{ 40, 93.7, 120, 171.3, 240 }) |tempo| {
        const increment = tempo * beat / (60 * 44100);
        var c = Click{};
        var place: f64 = -2 * bar - 7.3;
        var next: f64 = -8;
        var random = std.Random.DefaultPrng.init(@intFromFloat(tempo));
        var frame: f64 = 0;
        while (next < 40) {
            const n = random.random().intRangeAtMost(usize, 1, 64);
            c.look(place, increment, 0, n, 0);
            for (c.due[0..c.waiting]) |d| {
                const due = @ceil((next * beat + 2 * bar + 7.3) / increment - 0.0001);
                try equal(due, frame + @as(f64, @floatFromInt(d.at)));
                try equal(@mod(next, 4) == 0, d.first);
                next += 1;
            }
            c.waiting = 0;
            frame += @floatFromInt(n);
            place += increment * @as(f64, @floatFromInt(n));
        }
    }
}
test "a knock comes with its frame, whatever the size of the buffers" {
    for ([_]usize{ 64, 471, 4096 }) |size| {
        var c = Click{};
        var out: [48000]sig.Pair = @splat(sig.both(0));
        // 25 frames for a tick. The beats lie on 6000, 30000 and 54000, and all of it is heard
        // a little later.
        var done: usize = 0;
        while (done < out.len) : (done += size) {
            const n = @min(size, out.len - done);
            c.look(3600 + @as(f64, @floatFromInt(done)) / 25, 1.0 / 25.0, 0, n, 100);
            c.mix(48000, out[done..][0..n]);
        }
        for (out, 0..) |x, i| {
            const loud = i > 6100 and i <= 6100 + 200 or i > 30_100 and i <= 30_100 + 200;
            if (loud) continue;
            const over = i <= 6100 or i > 6100 + 4900 and i <= 30_100 or i > 30_100 + 4900;
            if (over) try equal(sig.both(0), x);
        }
        // The first one is where a bar begins, so it is louder.
        var peaks: [2]f32 = @splat(0);
        for (&peaks, [_]usize{ 6100, 30_100 }) |*p, from| for (out[from..][0..200]) |x| {
            p.* = @max(p.*, @abs(x[0]));
        };
        try expect(peaks[0] > 0.25 and peaks[0] < 0.6 and peaks[1] > 0.15 and peaks[1] < peaks[0]);
    }
}
