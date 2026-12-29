//! One audio writer and an occasional UI reader. Keep four bars of recent
//! notes or three sampled CVs. No clip allocation or sorting on the audio thread.
const std = @import("std");
const c = @import("common.zig");
const Track = @import("../rack/track.zig");
const Note = @import("../rack/signal.zig").Note;
const Capture = @This();
const Atomic = @import("wide").Value;
const room = 2048;
const span = Track.bar * 4;
const Record = packed struct(u64) {
    x: u10,
    y: u10,
    z: u10,
    kind: enum(u2) { cv, on, off },
    tick: u32,
};
data: [room]Atomic(u64) = @splat(.init(0)),
head: Atomic(u64) = .init(0),
first: Atomic(u64) = .init(0),
end: Atomic(u32) = .init(0),
origin: Atomic(u32) = .init(0),
channels: usize = 3,
next: u32 = 0,
pub fn reset(s: *Capture, tick: u32) void {
    s.origin.store(tick, .release);
    s.first.store(s.head.load(.monotonic), .release);
    s.next = 0;
    s.end.store(0, .release);
}
fn add(s: *Capture, e: Record) void {
    const i = s.head.load(.monotonic);
    s.data[@intCast(i % room)].store(@bitCast(e), .release);
    s.head.store(i + 1, .release);
}
pub fn note(s: *Capture, tick: u32, n: Note) void {
    s.add(.{ .tick = tick, .kind = if (n.on) .on else .off, .x = n.pitch, .y = n.velocity, .z = n.lane });
}
fn encode(v: f32) u10 {
    return @intFromFloat(@round((1 + c.clip(v)) * 511.5));
}
pub fn cv(s: *Capture, tick: u32, x: f32, y: f32, z: f32) void {
    if (tick < s.next) return;
    s.next = tick +| 60;
    s.add(.{ .tick = tick, .kind = .cv, .x = encode(x), .y = encode(y), .z = encode(z) });
}
pub fn write(s: *const Capture, clip: *Track.Clip) !void {
    const first = s.first.load(.acquire);
    const stop = s.head.load(.acquire);
    const start = @max(first, stop -| room);
    if (start >= stop) return error.NoMotion;
    const last = s.end.load(.acquire);
    const origin = s.origin.load(.acquire);
    var records: [room]Record = undefined;
    for (records[0 .. stop - start], start..) |*r, i| r.* = @bitCast(s.data[i % room].load(.acquire));
    if (s.first.load(.acquire) != first or s.head.load(.acquire) > start + room) return error.MotionBusy;
    const oldest = @max(if (start > first) records[0].tick else origin, last -| span);
    // What no longer fits goes in whole bars, so that the clip keeps the beat.
    const begin = @min(last, origin + (oldest -| origin + Track.bar - 1) / Track.bar * Track.bar);
    const duration = @max(1, last -| begin);
    clip.steps = @intCast(@min(64, (duration + Track.ticks_per_step - 1) / Track.ticks_per_step));
    var points: [3][258]Track.Curves.Point = undefined;
    var count: usize = 0;
    var active: [4][128]?usize = @splat(@splat(null));
    // Notes already sounding at the left edge begin at zero. Anything
    // still held at the right edge ends at the captured duration.
    var carried: [4][128]u7 = @splat(@splat(0));
    var before: usize = 0;
    for (records[0 .. stop - start]) |r| {
        if (r.tick >= begin) break;
        if (r.kind != .cv) carried[r.z][r.x] = if (r.kind == .on) @intCast(r.y) else 0;
        before += 1;
    }
    for (&carried, 0..) |*keys, lane| for (keys, 0..) |vel, key| if (vel != 0) {
        active[lane][key] = clip.count;
        if (!clip.add(.{ .start = 0, .length = duration, .pitch = @intCast(key), .lane = @intCast(lane), .velocity = vel })) return error.TooManyNotes;
    };
    for (records[before .. stop - start]) |r| {
        if (r.tick < begin or r.tick >= last) continue;
        const at = r.tick - begin;
        switch (r.kind) {
            .cv => {
                if (count >= points[0].len) break;
                for (&points, [_]u10{ r.x, r.y, r.z }, 0..) |*line, value, i| {
                    const w = Track.Curves.Wheel.of(0, @intCast(i + 1), null);
                    line[count] = .{ .at = at, .value = Track.Curves.valueOf(c.num(value) / 1023), .wheel = w };
                }
                count += 1;
            },
            .on => {
                active[r.z][r.x] = clip.count;
                if (!clip.add(.{ .start = at, .length = duration - at, .pitch = @intCast(r.x), .lane = @intCast(r.z), .velocity = @intCast(r.y) })) return error.TooManyNotes;
            },
            .off => if (active[r.z][r.x]) |i| {
                clip.played[i].length = @max(1, at -| clip.played[i].start);
                active[r.z][r.x] = null;
            },
        }
    }
    if (count > 0) for (points[0..s.channels]) |*line| {
        _ = clip.curves.put(line[0].wheel, line[0..count]);
    };
    if (count == 0 and clip.count == 0) return error.NoMotion;
}
