//! Flecks takes a brief piece from the recent past, strikes a pitched ping,
//! or does both. Each successful strike also holds a new Position for Grain.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Flecks = @This();

const divisions = [_]f64{ 0.0625, 0.125, 1.0 / 6.0, 0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 1 };
pub const info = d.Info{
    .name = "Flecks",
    .what = "Micro splicer",
    .words = "glitch clicks and cuts microsplice transient trigger ping reverse granular grain position sample hold",
    .cv = "Strike",
    .whole = true,
    .env = "Position",
    .mix = 75,
    .params = &.{
        d.choice("MODE", &.{ "Splice", "Ping", "Both" }, 2),
        d.choice("TRIGGER", &.{ "Grid", "Input", "Jack" }, 0),
        d.choice("GRID", &.{ "1/64", "1/32", "1/16T", "1/16", "1/8T", "1/8", "1/4T", "1/4" }, 3),
        d.knob("CHANCE", 100),
        d.range("THRESH DB", -60, 0, -18),
        d.curved("SIZE MS", 2, 120, 32),
        d.range("BACK MS", 0, 500, 70),
        d.knob("SCATTER", 50),
        d.knob("REVERSE", 35),
        d.range("PITCH", -24, 24, 0),
        d.curved("PING HZ", 60, 8000, 1400),
        d.knob("WIDTH", 60),
        d.range("SEED", 0, 999, 1),
    },
};

const Cut = struct {
    age: usize = 0,
    frames: usize = 0,
    splice: bool = false,
    back: f32 = 0,
    drift: f32 = 0,
    pan: Pair = both(1),
    ping: f32 = 0,
    radians: f32 = 0,
};

line: d.Line,
filled: usize = 0,
cuts: [8]Cut = @splat(.{}),
env: f32 = 0,
level: f32 = 0,
release: f32 = 0,
high: bool = false,
beat: f64 = 0,
step: f64 = 0,
division: f64 = 0,
last_slot: f64 = 0,
playing: bool = false,
number: i64 = 0,
seed: u64 = 0,
mode: usize = 0,
trigger: usize = 0,
chance: f32 = 0,
threshold: f32 = 0,
frames: usize = 0,
back: f32 = 0,
scatter: f32 = 0,
reverse: f32 = 0,
speed: f32 = 0,
radians: f32 = 0,
width: f32 = 0,
rate: f32,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Flecks {
    // At -4x the reader falls five frames behind per frame. Leave room for
    // that whole trip, even at maximum lookback and scatter.
    return .{ .rate = rate, .line = try .init(alloc, rate * 1.6), .release = @exp(-1 / (rate * 0.025)) };
}
pub fn deinit(s: *Flecks, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Flecks, p: d.Reader(info.params), c: *const d.Clock) void {
    s.mode = p.pick("MODE");
    const changed = s.trigger != p.pick("TRIGGER");
    if (changed) s.high = false;
    s.trigger = p.pick("TRIGGER");
    const division = divisions[p.pick("GRID")];
    const jump = c.playing and @abs(c.position - s.beat) > s.step * 0.5;
    s.step = if (c.playing and c.step > 0) c.step else @as(f64, c.tempo) / (60 * s.rate);
    if (c.playing) s.beat = c.position;
    // On a seek, only strike if a boundary actually falls on the first
    // sample. Across contiguous blocks keep the previous decision on ties.
    if (jump or changed or s.playing != c.playing or s.division != division)
        s.last_slot = @floor((s.beat - 0.5 * s.step) / division);
    s.playing = c.playing;
    s.division = division;
    s.chance = p.part("CHANCE");
    s.threshold = p.gain("THRESH DB");
    s.frames = @intFromFloat(@max(3, @round(p.get("SIZE MS") * 0.001 * s.rate)));
    s.back = p.get("BACK MS") * 0.001 * s.rate;
    s.scatter = p.part("SCATTER");
    s.reverse = p.part("REVERSE");
    s.speed = @exp2(p.get("PITCH") / 12);
    s.radians = std.math.tau * @min(0.45, p.get("PING HZ") / s.rate);
    s.width = p.part("WIDTH");
    s.seed = p.pick("SEED");
}

// Grid draws are addressed by song time. Input and Jack count rising edges,
// including those that CHANCE skips. Editing one control leaves the other
// draws in place.
fn draw(s: *const Flecks, index: i64, lane: u64) f32 {
    var x = @as(u64, @bitCast(index)) *% 0x9e3779b97f4a7c15 +% (s.seed * 4 + lane + 1);
    x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
    return @as(f32, @floatFromInt((x ^ (x >> 31)) >> 40)) / (1 << 24);
}
fn strike(s: *Flecks, index: i64) void {
    if (s.draw(index, 0) >= s.chance) return;
    s.env = s.scatter * s.draw(index, 1);
    // Let busy voices finish their fades even under audio-rate triggers.
    for (&s.cuts) |*cut| {
        if (cut.age < cut.frames) continue;
        const speed = if (s.draw(index, 2) < s.reverse) -s.speed else s.speed;
        const pan = (2 * s.draw(index, 3) - 1) * s.width;
        const available: f32 = @floatFromInt(s.filled);
        const end: f32 = @floatFromInt(s.frames - 1);
        // A sped-up cut must not overtake the write head, and a backward
        // one should not run off the beginning while memory is filling.
        const earliest = available + @min(speed, 0) * end;
        const latest = @max(0, speed - 1) * end;
        const splice = s.mode != 1 and earliest >= latest;
        const ping = if (s.mode == 0) 0 else 0.55 * @min(s.level, 1);
        if (!splice and ping == 0) return;
        cut.* = .{
            .frames = s.frames,
            .splice = splice,
            .back = @max(latest, @min(earliest, s.back + s.env * 0.5 * s.rate)),
            .drift = 1 - speed,
            .pan = .{ @min(1, 1 - pan), @min(1, 1 + pan) },
            .ping = ping,
            .radians = s.radians,
        };
        break;
    }
}
pub fn tick(s: *Flecks, x: Pair, _: Pair, cv: f32) Pair {
    s.line.push(x);
    s.level = @max(d.loudest(x), s.level * s.release);
    if (s.level < 1e-8) s.level = 0;
    if (s.trigger == 0) {
        // Compare consecutive slots so a boundary exactly between two
        // samples can't be counted twice or missed through rounding.
        const slot = @floor((s.beat + 0.5 * s.step) / s.division);
        if (slot != s.last_slot) s.strike(@intFromFloat(slot));
        s.last_slot = slot;
    } else {
        const input = s.trigger == 1;
        const v = if (input) s.level else cv;
        const threshold = if (input) s.threshold else 0.5;
        if (!s.high and v >= threshold) {
            s.high = true;
            s.strike(s.number);
            s.number +%= 1;
        } else if (v < threshold * 0.5) s.high = false;
    }
    s.beat += s.step;
    s.filled = @min(s.filled + 1, s.line.data.len - 4);
    var wet = both(0);
    var weight: f32 = 0;
    var cover: f32 = 0;
    for (&s.cuts) |*cut| {
        if (cut.age >= cut.frames) continue;
        const t: f32 = @floatFromInt(cut.age);
        const phase = t / @as(f32, @floatFromInt(cut.frames - 1));
        const w = 0.5 - 0.5 * @cos(std.math.tau * phase);
        var piece = both(0);
        if (cut.splice) {
            piece = s.line.read(cut.back + t * cut.drift);
            cover += w;
        }
        if (cut.ping > 0) piece += both(cut.ping * @sin(t * cut.radians));
        wet += piece * cut.pan * both(w);
        weight += w;
        cut.age += 1;
    }
    const scale = 1 / @max(1, weight);
    return x * both(1 - cover * scale) + wet * both(scale);
}

const Rig = @import("tests.zig").Rig;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "Flecks holds a seeded Position between grid hits and finds it again on a transport jump" {
    var r = try Rig.init(.flecks);
    defer r.deinit();
    r.clock.playing = true;
    r.clock.step = 1.0 / 24000.0;
    r.set("GRID", 2); // Triplet sixteenths are 4000 frames at 120 BPM.
    r.set("SCATTER", 40);
    const x: [8001]Pair = @splat(both(0));
    var y: [x.len]Pair = undefined;
    var cv: [x.len]f32 = undefined;
    r.run(&x, &y, .{ .env = &cv, .block = 1 });
    for (cv, y, 0..) |v, out, i| {
        try expect(v > 0 and v <= 0.4);
        try equal(cv[i - i % 4000], v);
        try equal(both(0), out);
    }
    try expect(cv[0] != cv[4000] and cv[4000] != cv[8000]);
    r.clock.position = 1.0 / 6.0 - r.clock.step;
    var jump: [2]f32 = undefined;
    r.run(x[0..2], y[0..2], .{ .env = &jump });
    try equal(cv[8000], jump[0]);
    try equal(cv[4000], jump[1]);
    r.set("CHANCE", 0);
    r.clock.position = 0;
    r.run(x[0..2], y[0..2], .{ .env = &jump });
    try equal(cv[4000], jump[0]);
}

test "Flecks takes pitched stereo splices in either direction and ignores a held Strike" {
    const silent: [960]Pair = @splat(both(0));
    var history: [960]Pair = @splat(both(0));
    var y: [960]Pair = undefined;
    // At the middle of a 10 ms window the envelope is fully open. The
    // source has travelled 480 frames in either direction at +12.
    for ([_]i32{ 0, 100 }) |reverse| {
        var r = try Rig.init(.flecks);
        defer r.deinit();
        r.set("TRIGGER", 2);
        r.set("MODE", 0);
        r.set("SIZE MS", 10);
        r.set("BACK MS", 10);
        r.set("SCATTER", 0);
        r.set("REVERSE", reverse);
        r.set("PITCH", 12);
        r.set("WIDTH", 0);
        r.set("MIX", 100);
        const point = Pair{ 0.5, -0.25 };
        @memset(&history, both(0));
        var live = silent;
        if (reverse == 0) live[0] = point else history[0] = point;
        // Even the very end of the backwards cut must fit in recorded
        // history or the reader moves the start closer to the present.
        r.run(&silent, &y, .{ .cv = 0 });
        r.run(&history, &y, .{ .cv = 0 });
        @memset(live[480..], both(0.2));
        r.run(&live, &y, .{ .cv = 1 });
        try expect(d.loudest(y[240] - point) < 0.0001);
        try equal(live[0], y[0]);
        for (y[480..]) |sample| try equal(both(0.2), sample);
    }
}

test "Flecks strikes a short ping on input peaks and rearms only after release" {
    var r = try Rig.init(.flecks);
    defer r.deinit();
    r.set("MODE", 1);
    r.set("TRIGGER", 1);
    r.set("THRESH DB", -12);
    r.set("SIZE MS", 10);
    r.set("PING HZ", 1000);
    var x: [6000]Pair = @splat(both(0));
    x[0] = both(0.1);
    x[1] = both(0.8);
    x[600] = both(0.9);
    x[5999] = both(0.8);
    var y: [x.len]Pair = undefined;
    var cv: [x.len]f32 = undefined;
    r.run(&x, &y, .{ .env = &cv });
    try equal(0, cv[0]);
    try expect(cv[1] > 0 and d.loudest(y[253]) > 0.2);
    try equal(cv[1], cv[5998]);
    try expect(cv[5999] != cv[1]);
    for (y[481..5999], x[481..5999]) |a, b| try equal(a, b);
}

test "Flecks hits a half-frame boundary only once at 44.1 kHz" {
    // 5512.5 frames between triplet sixteenths, 1837.5 between 64ths.
    // Count ping voices, since two strikes at one slot give the same CV.
    for ([_]f64{ 80, 90 }, [_]usize{ 2, 0 }, [_]usize{ 55125, 18375 }) |bpm, grid, ten| {
        var s = try init(std.testing.allocator, 44100);
        defer s.deinit(std.testing.allocator);
        const p = d.Reader(info.params){ .v = &.{ 1, 0, @floatFromInt(grid), 100, -18, 10, 0, 50, 0, 0, 800, 0, 5 } };
        var clock = d.Clock{ .rate = 44100, .tempo = @floatCast(bpm), .step = bpm / (60 * 44100), .playing = true, .frames = 64 };
        var hits: usize = 0;
        for (0..5 * ten) |frame| {
            if (frame % 64 == 0) {
                clock.position = @as(f64, @floatFromInt(frame)) * clock.step;
                s.begin(p, &clock);
            }
            _ = s.tick(both(0.6), both(0), 0);
            for (&s.cuts) |*cut| if (cut.age == 1) {
                try expect(cut.ping > 0);
                try expect(@abs(@as(i64, @intCast(10 * frame)) - @as(i64, @intCast(hits * ten))) <= 5);
                hits += 1;
            };
        }
        try equal(50, hits);
    }
}

test "Flecks keeps Position active through silence without stealing ping voices" {
    var r = try Rig.init(.flecks);
    defer r.deinit();
    r.set("MODE", 1);
    r.set("TRIGGER", 2);
    r.set("SIZE MS", 120);
    r.set("PING HZ", 1000);
    var x: [3000]Pair = @splat(both(0));
    var y: [x.len]Pair = undefined;
    var cv: [1]f32 = undefined;
    var last: f32 = 0;
    for (0..8) |_| {
        r.run(x[0..1], y[0..1], .{ .cv = 1, .env = &cv });
        try expect(cv[0] != last);
        last = cv[0];
        r.run(x[0..1], y[0..1], .{ .cv = 0 });
    }
    x[0] = both(1);
    r.run(&x, &y, .{ .cv = 1 });
    try expect(d.loudest(y[2892]) > 0.3);
}
