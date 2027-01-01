//! Push Note Repeat runs in the live input path. A held pitch stays on
//! until the next off/on pair or release, just as if played by hand.
const std = @import("std");
const sig = @import("signal.zig");
const Repeat = @This();

const Key = struct {
    port: u8,
    channel: u4,
    pitch: u7,
    velocity: u7,
    period: u32 = 0,
    next: f64 = 0,
    ending: bool = false,

    fn event(k: Key, frame: u32, on: bool) sig.Live {
        return .{ .port = k.port, .channel = k.channel, .pitch = k.pitch, .velocity = if (on) k.velocity else 0, .on = on, .frame = frame };
    }
    fn start(k: *Key, at: f64, period: u32, playing: bool) void {
        k.period = period;
        if (period == 0) return;
        const step: f64 = @floatFromInt(period);
        // At rest, the first strike starts a local clock. In playback the
        // first strike stays immediate and the song supplies the next grid.
        k.next = if (playing) (@floor((at + epsilon) / step) + 1) * step else at + step;
    }
};
const epsilon = 0.000001;

periods: [sig.devices]std.atomic.Value(u32) = @splat(.init(0)),
// Audio thread only. The ordinary keys still work when all slots are busy.
keys: [64]Key = undefined,
count: usize = 0,
playing: bool = false,
// Track.merged makes room for the engine's 1024 live events. Never displace
// a physical message or split an off/on pair to make room for a repeat.
merged: [1024]sig.Live = undefined,

pub fn set(r: *Repeat, port: usize, ticks: u32) void {
    // The piano roll's longest division is 8 whole notes, its shortest 1/32 T.
    if (port < sig.devices) r.periods[port].store(if (ticks >= 80 and ticks <= 32 * 960) ticks else 0, .release);
}
fn remove(r: *Repeat, i: usize) void {
    r.count -= 1;
    r.keys[i] = r.keys[r.count];
}
fn receive(r: *Repeat, e: sig.Live, now: f64, due: *f64) void {
    if (e.port >= sig.devices or e.move != null or e.trial) return;
    // The disconnect and all-notes-off paths emit ordinary note offs.
    for (r.keys[0..r.count], 0..) |k, i| {
        if (k.port == e.port and k.channel == e.channel and k.pitch == e.pitch) {
            r.remove(i);
            break;
        }
    }
    if (!e.pad or !e.on or r.count == r.keys.len) return;
    const k = &r.keys[r.count];
    r.count += 1;
    k.* = .{ .port = e.port, .channel = e.channel, .pitch = e.pitch, .velocity = e.velocity };
    k.start(now, r.periods[e.port].load(.acquire), r.playing);
    if (k.period != 0) due.* = @min(due.*, k.next);
}
fn time(ctx: *const sig.Context, frame: u32) f64 {
    const f: f64 = @floatFromInt(frame);
    return if (ctx.playing) ctx.at(f) else ctx.performance + f * ctx.increment;
}

pub fn play(r: *Repeat, ctx: *const sig.Context, input: []const sig.Live) []const sig.Live {
    if (ctx.frames == 0) return input;
    const stopped = r.playing and !ctx.playing;
    const sync = ctx.playing and (!r.playing or ctx.jump);
    r.playing = ctx.playing;
    if (r.count == 0) {
        for (input) |e| {
            if (e.pad and e.on) break;
        } else return input;
    }

    var due = std.math.inf(f64);
    const begin = time(ctx, 0);
    for (r.keys[0..r.count]) |*k| {
        const period = r.periods[k.port].load(.acquire);
        if (k.period != 0 and (period == 0 or stopped)) k.ending = true;
        if (k.ending) {
            due = begin;
        } else if (period != 0) {
            if (period != k.period) {
                k.start(begin, period, ctx.playing);
            } else if (sync) {
                const step: f64 = @floatFromInt(period);
                k.next = @ceil((begin - epsilon) / step) * step;
            }
            due = @min(due, k.next);
        }
    }
    if (input.len == 0 and due > time(ctx, @intCast(ctx.frames - 1)) + epsilon) return input;

    var room = r.merged.len - input.len;
    var n: usize = 0;
    var read: usize = 0;
    for (0..ctx.frames) |f| {
        const frame: u32 = @intCast(f);
        const now = time(ctx, frame);
        // A release on the grid wins over the scheduled strike.
        while (read < input.len and input[read].frame == frame) : (read += 1) {
            const e = input[read];
            r.receive(e, now, &due);
            r.merged[n] = e;
            n += 1;
        }
        if (now + epsilon < due) continue;
        due = std.math.inf(f64);
        var i: usize = 0;
        while (i < r.count) {
            const k = &r.keys[i];
            if (k.ending and room != 0) {
                r.merged[n] = k.event(frame, false);
                n += 1;
                room -= 1;
                r.remove(i);
                continue;
            }
            i += 1;
            if (k.ending or k.period == 0) continue;
            if (now + epsilon >= k.next) {
                k.next += @floatFromInt(k.period);
                if (room >= 2) {
                    r.merged[n] = k.event(frame, false);
                    r.merged[n + 1] = k.event(frame, true);
                    n += 2;
                    room -= 2;
                }
            }
            due = @min(due, k.next);
        }
    }
    return r.merged[0..n];
}

const testClock = sig.Context{ .rate = 48000, .tempo = 120, .increment = 0.04, .position = 0, .playing = false, .jump = false, .frames = 64 };
const strike = sig.Live{ .frame = 3, .port = 1, .channel = 9, .on = true, .pitch = 36, .velocity = 103, .pad = true };
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "Push 1 Note Repeat at rest keeps a translated velocity and stops on the last pad release" {
    var r = Repeat{};
    r.set(1, 240);
    var ctx = testClock;
    const in = [_]sig.Live{ .{ .frame = 0, .on = true, .port = 1, .pitch = 99 }, strike };
    try equal(2, r.play(&ctx, &in).len);
    try equal(1, r.count);
    // 120 BPM, 1/16 = 6000 frames. Vary the buffer lengths.
    var samples: usize = 64;
    while (samples < 6000) {
        ctx.frames = @min(37, 6000 - samples);
        ctx.performance = 0.04 * @as(f64, @floatFromInt(samples));
        try equal(0, r.play(&ctx, &.{}).len);
        samples += ctx.frames;
    }
    ctx.frames = 64;
    ctx.performance = 240;
    const hits = r.play(&ctx, &.{.{ .frame = 2, .move = .{ .number = 1, .value = 0.2 }, .port = 1 }});
    try equal(3, hits.len);
    try expect(hits[0].move != null);
    try expect(!hits[1].on and hits[2].on);
    try equal(3, hits[1].frame);
    try equal(3, hits[2].frame);
    try equal(1, hits[2].port);
    try equal(9, hits[2].channel);
    try equal(36, hits[2].pitch);
    try equal(103, hits[2].velocity);
    // An ordinary note off at precisely the next strike cancels it.
    ctx.performance = 480;
    const off = sig.Live{ .frame = 3, .port = 1, .channel = 9, .pitch = 36 };
    try equal(1, r.play(&ctx, &.{off}).len);
    try equal(0, r.count);
}

test "Push 1 Note Repeat follows transport and handles Repeat after a pad, release, and stop" {
    var r = Repeat{};
    var ctx = testClock;
    ctx.playing = true;
    ctx.position = 230;
    _ = r.play(&ctx, &.{strike});
    r.set(1, 240);
    ctx.position = 238;
    const pair = r.play(&ctx, &.{});
    try equal(2, pair.len);
    try equal(50, pair[0].frame);
    // Change to a triplet division while held, under a different tempo.
    r.set(1, 160);
    ctx.tempo = 90;
    ctx.increment = 0.03;
    ctx.position = 319.7;
    try equal(10, r.play(&ctx, &.{})[0].frame);
    r.set(1, 0);
    ctx.position = 324;
    const off = r.play(&ctx, &.{});
    try equal(1, off.len);
    try expect(!off[0].on);
    try equal(0, r.count);
    r.set(1, 160);
    _ = r.play(&ctx, &.{strike});
    ctx.playing = false;
    try equal(1, r.play(&ctx, &.{}).len);
    try equal(0, r.count);
    ctx.performance = 800;
    try equal(0, r.play(&ctx, &.{}).len);
}

test "Push 1 Note Repeat never drops a source message or emits half a pair" {
    var r = Repeat{};
    var ctx = testClock;
    r.set(1, 80);
    _ = r.play(&ctx, &.{strike});
    ctx.performance = 80;
    const full: [1024]sig.Live = @splat(.{ .frame = 0, .port = 2, .pitch = 36 });
    try equal(1023, r.play(&ctx, full[0..1023]).len);
    ctx.performance = 160;
    r.set(1, 0);
    try equal(1024, r.play(&ctx, &full).len);
    try equal(1, r.count);
    try equal(1, r.play(&ctx, &.{}).len);
    try equal(0, r.count);
}

test "Push 1 Note Repeat keeps simultaneous pad releases and controller ports independent" {
    var r = Repeat{};
    var ctx = testClock;
    var second = strike;
    second.pitch = 41;
    second.velocity = 76;
    var other = strike;
    other.port = 2;
    r.set(1, 120);
    r.set(2, 240);
    _ = r.play(&ctx, &.{ strike, second, other });
    ctx.performance = 120;
    const hits = r.play(&ctx, &.{});
    try equal(4, hits.len);
    try equal(36, hits[1].pitch);
    try equal(41, hits[3].pitch);
    try equal(76, hits[3].velocity);
    r.set(1, 0);
    ctx.performance = 240;
    const end = r.play(&ctx, &.{});
    try equal(4, end.len);
    try expect(!end[0].on and !end[1].on);
    try equal(1, end[0].port);
    try equal(1, end[1].port);
    try equal(2, end[3].port);
    try equal(1, r.count);
    r.set(2, 0);
    ctx.performance = 245;
    try equal(1, r.play(&ctx, &.{}).len);
    try equal(0, r.count);
}
