//! Mockingbird: an echo that answers in another voice. **Climb** shifts every
//! repeat by the same interval again, so that they go up or down in steps.
//! **Chord** has four taps one after the other, each at its own note of a chord
//! over what was played. **Reverse** plays every echo backwards, at a pitch of
//! its own. The pitch is moved by reading the past at another speed with two
//! heads that take turns, which is heard as a slight shimmer and does not keep
//! the voice of a singer.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Mockingbird = @This();

pub const Mode = enum {
    climb,
    chord,
    reverse,
    pub const names = [_][]const u8{ "Climb", "Chord", "Reverse" };
};
pub const chord_names = [_][]const u8{ "Major", "Minor", "Major 7", "Minor 7", "Seventh", "Sus 4", "Fifths", "Octaves" };
/// The half steps of the four taps over the note.
pub const chords = [_][4]i8{
    .{ 4, 7, 12, 16 }, .{ 3, 7, 12, 15 }, .{ 4, 7, 11, 12 },  .{ 3, 7, 10, 12 },
    .{ 4, 7, 10, 12 }, .{ 5, 7, 12, 17 }, .{ 7, 12, 19, 24 }, .{ 12, 24, -12, 0 },
};
const loudness = [4]f32{ 1, 0.85, 0.72, 0.6 };
const longest = 1.0;

pub const info = Info{ .name = "Mockingbird", .what = "Pitch echo", .words = "delay pitch shifter harmonizer shimmer crystals reverse chord interval", .cv = "Pitch", .mix = 35, .params = &.{
    d.choice("MODE", &Mode.names, 0),
    d.choice("SYNC", &d.sync_names, 6),
    d.curved("TIME MS", 50, 1000, 375),
    d.range("INTERVAL", -24, 24, 12),
    d.choice("CHORD", &chord_names, 1),
    d.range("FEEDBACK", 0, 95, 45),
    d.range("DETUNE", 0, 50, 8),
    d.range("GRAIN MS", 20, 200, 70),
    d.curved("LOW CUT", 20, 2000, 100),
    d.curved("HIGH CUT", 500, 20000, 8000),
} };

line: d.Line,
rate: f32,
mode: Mode = .climb,
time: f32 = -1,
goal: f32 = 1,
glide: f32 = 0,
grain: f32 = 1,
interval: f32 = 12,
chord: usize = 1,
feedback: f32 = 0,
detune: f32 = 0,
/// Where each pair of heads is in its turn, one for each side.
phases: [4]Pair = @splat(both(0)),
low: d.Svf = .{},
high: d.Svf = .{},
setups: [2]d.Svf.Setup = @splat(.{}),

pub fn init(alloc: std.mem.Allocator, rate: f32) !Mockingbird {
    // Four taps of a second, and a grain beyond them.
    return .{ .line = try .init(alloc, rate * (4 * longest + 0.5)), .rate = rate };
}
pub fn deinit(s: *Mockingbird, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Mockingbird, p: Reader(info.params), c: *const Clock) void {
    s.mode = @fromBackingInt(@intCast(p.pick("MODE")));
    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
    while (seconds > longest) seconds /= 2;
    s.goal = seconds * c.rate;
    if (s.time < 0) s.time = s.goal;
    s.glide = d.reach(80, c.rate);
    s.grain = p.get("GRAIN MS") * c.rate / 1000;
    s.interval = p.get("INTERVAL");
    s.chord = p.pick("CHORD");
    s.feedback = p.part("FEEDBACK");
    s.detune = p.get("DETUNE") / 100;
    s.setups = .{ .init(.high, p.get("LOW CUT"), 0.6, 0, c.rate), .init(.low, p.get("HIGH CUT"), 0.6, 0, c.rate) };
}

/// How fast the past is read for a shift of so many half steps, a little more
/// on the left and a little less on the right.
fn speeds(s: *const Mockingbird, steps: f32) Pair {
    return .{ @exp2((steps + s.detune) / 12), @exp2((steps - s.detune) / 12) };
}

/// The past `back` frames ago, read at another speed. Two heads a half turn
/// apart move through a grain, and each is silent while it jumps back.
fn shifted(s: *Mockingbird, which: usize, back: f32, speed: Pair) Pair {
    const grain = @min(s.grain, back * 1.5);
    const phase = &s.phases[which];
    phase.* += (both(1) - speed) / both(grain);
    phase.* -= @floor(phase.*);
    // Nothing to shift: one head stands in the middle.
    const still = @abs(speed - both(1)) < both(0.0001);
    const at = @select(f32, still, both(0.5), phase.*);
    const other = at + both(0.5) - @floor(at + both(0.5));
    const first = @sin(at * both(std.math.pi));
    const share = first * first;
    const base = @max(1, back - grain * 0.5);
    const a = s.line.apart(both(base) + at * both(grain));
    const b = s.line.apart(both(base) + other * both(grain));
    return a * share + b * (both(1) - share);
}

/// The last `back` frames, from the newest to the oldest, faster or slower.
fn reversed(s: *Mockingbird, back: f32, speed: Pair) Pair {
    // Over one turn the head goes back as far as two echoes.
    const turn = both(2 * back) / (both(1) + speed);
    const phase = &s.phases[0];
    phase.* += both(1) / turn;
    phase.* -= @floor(phase.*);
    var out = both(0);
    for ([2]f32{ 0, 0.5 }) |offset| {
        const at = phase.* + both(offset) - @floor(phase.* + both(offset));
        const window = @sin(at * both(std.math.pi));
        out += s.line.apart(@max(both(1), at * turn * (both(1) + speed))) * window * window;
    }
    return out;
}

pub fn tick(s: *Mockingbird, in: Pair, _: Pair, cv: f32) Pair {
    s.time += (s.goal - s.time) * s.glide;
    const time = s.time;
    const bend = cv * 12;
    var out = both(0);
    var round = both(0);
    switch (s.mode) {
        .climb => {
            out = s.shifted(0, time, s.speeds(s.interval + bend));
            // What was shifted goes round and is shifted again.
            round = out;
        },
        .chord => {
            for (chords[s.chord], 0..) |steps, k| {
                const far = time * @as(f32, @floatFromInt(k + 1));
                out += s.shifted(k, far, s.speeds(@as(f32, @floatFromInt(steps)) + bend)) * both(loudness[k]);
            }
            out *= both(0.6);
            // The whole figure comes again, as it was played.
            round = s.line.read(@max(1, 4 * time - 1));
        },
        .reverse => {
            out = s.reversed(time, s.speeds(s.interval + bend));
            round = out;
        },
    }
    const back = s.high.tick(&s.setups[1], s.low.tick(&s.setups[0], round));
    s.line.push(in + d.tanh(back * both(s.feedback)));
    return out;
}
