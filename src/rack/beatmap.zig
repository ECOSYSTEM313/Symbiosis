//! Where all beats of a sound are, for a take of it or for a deck. A steady sound has a
//! tempo and no more than two pins. One that drifts has a pin for every bar, and for the
//! beats that a straight line would miss. How they are found is in `pulse.zig`.
const std = @import("std");
const Sound = @import("recording.zig");
const Pulse = @import("pulse.zig");
const Pins = @import("pins.zig");
const Pin = Pins.Pin;
const Map = @This();

/// Seconds that a beat may be beside the line between two pins.
const loose = 0.006;

alloc: std.mem.Allocator,
/// Beats per minute, and the same in hundredths, by which the pins count.
bpm: f64,
tempo: u32,
/// The even place of the first downbeat. That is its frame as well.
from: u32,
pins: []Pin,
/// It goes round without a seam, just as it is.
loop: bool = false,
steady: bool = true,

pub fn deinit(m: *Map) void {
    m.alloc.free(m.pins);
}
/// Even frames from one beat to the next.
pub fn each(m: *const Map, rate: f64) f64 {
    return rate * 6000 / fl(m.tempo);
}
/// What a deck goes by. It can have any tempo, so only a sound that drifts needs pins.
pub fn even(m: *const Map) f64 {
    return if (m.steady) m.bpm else fl(m.tempo) / 100;
}
pub fn bends(m: *const Map) []const Pin {
    return if (m.steady) &.{} else m.pins;
}
/// Seconds.
pub fn anchor(m: *const Map, rate: f32) f64 {
    return fl(m.from) / @as(f64, rate);
}
/// Null if nobody could tell where its beats are. `hint` is what somebody says.
pub fn find(alloc: std.mem.Allocator, y: *const Sound, hint: ?f64) !?Map {
    // The voice of a song has the beats of the song.
    const lead = y.lead();
    var p = try Pulse.find(alloc, y.rate, lead.frames, .{ .tempo = hint }) orelse return null;
    defer p.deinit();
    if (p.sure < Pulse.enough) return null;
    for (p.beats) |*b| b.* -= fl(lead.from);
    const long = fl(y.frames.len);
    var one = p.begin();
    while (one + Pulse.bar < p.beats.len and p.beats[one] < 0) one += Pulse.bar;
    if (p.beats[one] < 0) if (p.beats[one] > -0.02 * @as(f64, y.rate)) {
        p.beats[one] = 0;
    } else return null;
    if (p.beats[one] >= long) return null;
    if (round(y, &p, one)) |tempo| return .{ .alloc = alloc, .bpm = fl(tempo) / 100, .tempo = tempo, .from = 0, .pins = try alloc.alloc(Pin, 0), .loop = true };
    var m = Map{ .alloc = alloc, .bpm = p.tempo, .tempo = hundredths(p.tempo), .from = @intFromFloat(@round(p.beats[one])), .pins = &.{}, .steady = p.steady };
    m.pins = try chart(alloc, p.beats, one, .{ .frame = m.from, .at = fl(m.from) }, m.each(y.rate), y.rate, long, p.steady);
    return m;
}
fn hundredths(tempo: f64) u32 {
    return @intFromFloat(@round(std.math.clamp(tempo, 20, 400) * 100));
}
/// The tempo of a loop that somebody has cut to whole bars, by its length.
fn round(y: *const Sound, p: *const Pulse, one: usize) ?u32 {
    const time = y.time();
    if (time >= 60 or !p.steady) return null;
    const period = 60 / p.tempo;
    if (p.beats[one] / y.rate > 0.1 * period) return null;
    const bars = @round(time / period / Pulse.bar);
    if (bars < 1 or @abs(time / period - bars * Pulse.bar) > 0.1) return null;
    return hundredths(60 * bars * Pulse.bar / time);
}
/// Pins for the beats from `one` on and for those before it. The one of `start` is where
/// it says, and from each to the next it is `every` even frames.
pub fn chart(alloc: std.mem.Allocator, beats: []const f64, one: usize, start: Pin, every: f64, rate: f64, long: f64, steady: bool) ![]Pin {
    var all: std.ArrayList(Pin) = .empty;
    errdefer all.deinit(alloc);
    var early = one;
    while (early > 0 and beats[early - 1] >= 0) early -= 1;
    var end = one + 1;
    while (end < beats.len and beats[end] < long) end += 1;
    const last = end - 1;
    const at = struct {
        one: usize,
        start: Pin,
        each: f64,
        fn f(x: @This(), beat: f64, i: usize) Pin {
            const far = fl(i) - fl(x.one);
            return .{ .frame = if (i == x.one) x.start.frame else @intFromFloat(@round(beat)), .at = Pins.clean(x.start.at + far * x.each) };
        }
    }{ .one = one, .start = start, .each = every };
    if (steady) {
        if (last <= one + 1) return all.toOwnedSlice(alloc);
        const b = at.f(beats[last], last);
        // Its tempo has hundredths, and they are enough if it ends where it should.
        if (@abs(fl(b.frame - start.frame) - (b.at - start.at)) < 0.001 * rate) return all.toOwnedSlice(alloc);
        try all.append(alloc, start);
        try all.append(alloc, b);
        return all.toOwnedSlice(alloc);
    }
    // Every bar has one, and so have both ends.
    var i = early;
    while (i <= last) {
        var next = @min(last, i + 1);
        while (next < last and next % Pulse.bar != one % Pulse.bar) next += 1;
        const a = at.f(beats[i], i);
        const b = at.f(beats[next], next);
        try put(alloc, &all, a);
        if (next == i) break;
        for (i + 1..next) |k| {
            const line = beats[i] + (beats[next] - beats[i]) * fl(k - i) / fl(next - i);
            if (@abs(beats[k] - line) > loose * rate) try put(alloc, &all, at.f(beats[k], k));
        }
        if (next == last) {
            try put(alloc, &all, b);
            break;
        }
        i = next;
    }
    if (all.items.len < 2) all.clearRetainingCapacity();
    return all.toOwnedSlice(alloc);
}
fn put(alloc: std.mem.Allocator, all: *std.ArrayList(Pin), p: Pin) !void {
    if (all.items.len == Pins.most) return;
    if (all.items.len > 0 and !Pins.near(all.items[all.items.len - 1], p)) return;
    try all.append(alloc, p);
}

/// The beats behind a pin, found anew. That one is a beat, whatever is before it, and
/// `every` even frames are one. The first of what comes back is the pin itself.
pub fn onward(alloc: std.mem.Allocator, y: *const Sound, start: Pin, every: f64) ![]Pin {
    if (start.frame < 0 or start.frame >= y.frames.len) return error.NoBeat;
    // What begins right there needs a little silence before it to be heard.
    const lead = y.lead();
    const from = lead.from + @as(usize, @intCast(start.frame));
    var p = try Pulse.find(alloc, y.rate, lead.frames, .{ .from = from -| @as(usize, @intFromFloat(0.03 * y.rate)) }) orelse return error.NoBeat;
    defer p.deinit();
    if (p.sure < Pulse.enough) return error.NoBeat;
    const period = 60 * @as(f64, y.rate) / p.tempo;
    var beats: std.ArrayList(f64) = .empty;
    defer beats.deinit(alloc);
    try beats.append(alloc, fl(start.frame));
    for (p.beats) |b| {
        const at = b - fl(lead.from);
        if (at > fl(start.frame) + 0.5 * period and at < fl(y.frames.len)) try beats.append(alloc, at);
    }
    if (beats.items.len < 3) return error.NoBeat;
    // They may be found twice as fast as they are counted, or half as fast.
    const step = every / @exp2(@round(@log2(every / period)));
    const more = try chart(alloc, beats.items, 0, start, step, y.rate, fl(y.frames.len), p.steady);
    if (more.len > 1) return more;
    alloc.free(more);
    const last = beats.items.len - 1;
    return alloc.dupe(Pin, &.{ start, .{ .frame = @intFromFloat(@round(beats.items[last])), .at = Pins.clean(start.at + fl(last) * step) } });
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
