//! A bench for a Protein, away from the loudspeakers. It gets notes and sounds as they
//! occur in a song and as they never should, with its knobs everywhere, and what it
//! does is measured. A new version only plays once it has been here.
const std = @import("std");
const Program = @import("code.zig");
const Run = @import("run.zig");
const Trial = @This();
const Pair = Run.Pair;
const both = Run.both;

pub const Finding = enum { fine, silent, loud, lopsided, broken };
/// As loud as this is loud, and as far beside the middle is too far.
const loud = 2.0;
const lopsided = 0.1;

finding: Finding = .fine,
/// With the knobs where they start: the highest value, the loudness, and the middle.
peak: f32 = 0,
rms: f32 = 0,
middle: f32 = 0,
/// The highest value that it came to anywhere.
most: f32 = 0,
/// Nanoseconds for a frame of one voice.
cost: f32 = 0,
/// The box where it broke, and where the knobs were.
box: ?u16 = null,
knobs: Turned = .start,
/// How many ways it was tried.
ways: usize = 0,
/// The sound with the knobs where they start, the highest and lowest value in each
/// column.
picture: [columns][2]f32 = @splat(.{ 0, 0 }),
pub const columns = 200;
pub const Turned = enum {
    start,
    lowest,
    highest,
    somewhere,
    pub fn text(x: Turned) []const u8 {
        return switch (x) {
            .start => "with the knobs where they start",
            .lowest => "with all knobs at their lowest",
            .highest => "with all knobs at their highest",
            .somewhere => "with some of the knobs turned",
        };
    }
};
pub const Clock = *const fn () u64;
const frames = 9600;

/// Main thread. `now` gives nanoseconds. Takes a few hundredths of a second at most.
pub fn hold(alloc: std.mem.Allocator, text: []const u8, rate: f32, now: ?Clock) !Trial {
    var t = Trial{};
    var random = std.Random.DefaultPrng.init(7);
    const ways = [_]Turned{ .start, .lowest, .highest } ++ @as([5]Turned, @splat(.somewhere));
    for (ways, 0..) |turned, n| {
        var f = Program.Fault{};
        // The one who asks has translated it already.
        const r = try Run.create(alloc, try Program.compile(alloc, text, &f), rate, 1);
        defer r.destroy();
        var knobs: [Program.most_knobs]f32 = @splat(0);
        for (r.program.knobs[0..r.program.knob_count], knobs[0..r.program.knob_count]) |*k, *v| v.* = switch (turned) {
            .start => k.start,
            .lowest => k.at(0),
            .highest => k.at(1),
            .somewhere => k.at(random.random().float(f32)),
        };
        t.ways = n + 1;
        try t.one(r, &knobs, turned, if (n == 0) now else null);
        if (t.finding == .broken) return t;
    }
    // A control may stay on one side, and be quiet until something happens.
    const control = Program.head(text).?[0] == .control;
    t.finding = if (t.peak < 0.0001) .silent else if (t.peak > loud) .loud else if (!control and @abs(t.middle) > lopsided) .lopsided else .fine;
    return t;
}
fn one(t: *Trial, r: *Run, knobs: *const [Program.most_knobs]f32, turned: Turned, now: ?Clock) !void {
    const first = turned == .start;
    const inputs = r.program.sort.inputs();
    var squares: f64 = 0;
    var sum: f64 = 0;
    var phase: f32 = 0;
    var bits: u32 = 0x12345;
    var at: usize = 0;
    const from = if (now) |f| f() else 0;
    while (at < frames) {
        const n = @min(Run.block, frames - at);
        r.turn(knobs, n);
        // Notes from one end of a keyboard to the other, and sounds much louder than
        // they should be.
        const part = at * 4 / frames;
        const pitch: f32 = if (first) 0 else ([_]f32{ -5, 0, 3, 6 })[part];
        const gain: f32 = if (first) 0.7 else ([_]f32{ 0.5, 1, 4, 0 })[part];
        for (inputs, 0..) |name, jack| for (r.input(jack)[0..n], at..) |*x, i| {
            const open = i % (frames / 4) < frames / 6;
            x.* = if (std.mem.eql(u8, name, "in") or std.mem.eql(u8, name, "side")) blk: {
                phase += 0.0046;
                if (phase > 1) phase -= 1;
                bits = bits *% 1664525 +% 1013904223;
                const hiss = @as(f32, @floatFromInt(bits >> 16)) / 65536 - 0.5;
                const v = ((phase * 2 - 1) * 0.8 + hiss * 0.2) * gain;
                break :blk .{ v, -v };
            } else both(if (std.mem.eql(u8, name, "gate")) (if (open) 1 else 0) else if (std.mem.eql(u8, name, "pitch")) pitch else if (first) 0 else Run.sine(both(@as(f32, @floatFromInt(i)) * 0.0004))[0]);
        };
        const song = Run.Song{ .playing = true, .beats = @as(f64, @floatFromInt(at)) / 24000, .each = 1.0 / 24000.0 };
        if (!r.go(0, &song, 0, n)) {
            t.finding = .broken;
            t.box = r.culprit(n);
            t.knobs = turned;
            return;
        }
        for (r.output()[0..n], at..) |x, i| {
            const v = @reduce(.Max, @abs(x));
            t.most = @max(t.most, v);
            if (!first) continue;
            t.peak = @max(t.peak, v);
            squares += x[0] * x[0];
            sum += x[0];
            const column = &t.picture[i * columns / frames];
            column[0] = @min(column[0], x[0]);
            column[1] = @max(column[1], x[0]);
        }
        at += n;
    }
    if (now) |f| t.cost = @as(f32, @floatFromInt(f() -| from)) / frames;
    if (first) {
        t.rms = @floatCast(@sqrt(squares / frames));
        t.middle = @floatCast(sum / frames);
    }
}
/// The share of one core that so many voices take.
pub fn share(t: *const Trial, voices: usize, rate: f32) f32 {
    return t.cost * @as(f32, @floatFromInt(voices)) * rate * 1e-9;
}
