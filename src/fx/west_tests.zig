//! What the effects of the modular systems do to a sound: a cube of filters, a memory
//! that is read in the wrong order, bits, and bands that trade their loudness.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;
const Setting = struct { []const u8, i32 };

fn rig(kind: fx.Kind, settings: []const Setting) !t.Rig {
    var r = try t.Rig.init(kind);
    for (settings) |v| r.set(v[0], v[1]);
    return r;
}
fn play(kind: fx.Kind, settings: []const Setting, s: t.Sound) !void {
    var r = try rig(kind, settings);
    defer r.deinit();
    r.run(s.x, s.y, .{});
}
fn db(y: []const Pair, hz: f32) f32 {
    return d.decibels(t.tone(y, hz, 0));
}

test "a corner of Filter Cube is its own filter, the panel draws what is heard, and all corners are about as loud" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    // Down at one corner of the passes there is a low pass, and beside it a high pass.
    var got: [2][2]f32 = undefined;
    for ([_]i32{ 0, 100 }, &got) |x, *g| for ([_]f32{ 100, 6000 }, g) |hz, *v| {
        t.sine(s.x, hz, 0.01);
        try play(.filter_cube, &.{ .{ "CUBE", 1 }, .{ "X", x }, .{ "Y", 0 }, .{ "Z", 0 } }, s);
        v.* = db(s.y[rate / 2 ..], hz) + 40;
    };
    errdefer std.debug.print("{any}\n", .{got});
    try expect(got[0][0] > got[0][1] + 60 and got[1][1] > got[1][0] + 60);
    var curve: [90]f32 = undefined;
    for (0..fx.Geode.Cube.names.len) |cube| {
        const settings = [_]Setting{ .{ "CUBE", @intCast(cube) }, .{ "X", 35 }, .{ "Y", 70 }, .{ "Z", 20 }, .{ "RESO", 35 }, .{ "FREQ", 5 } };
        fx.Geode.picture(@fromBackingInt(@intCast(cube)), .{ 0.35, 0.7, 0.2 }, 5, 0.35, &curve);
        for ([_]usize{ 10, 25, 40, 60 }) |at| {
            const hz = 40 * @exp2(9 * @as(f32, @floatFromInt(at)) / 90);
            t.sine(s.x, hz, 0.003);
            try play(.filter_cube, &settings, s);
            errdefer std.debug.print("cube {d} at {d}: {d}, drawn {d}\n", .{ cube, hz, db(s.y[rate / 2 ..], hz) - d.decibels(0.003), curve[at] });
            try near(curve[at], db(s.y[rate / 2 ..], hz) - d.decibels(0.003), 0.6);
        }
        // Noise with as much in every octave, at the corners and in the middle.
        t.hiss(s.x, 5, 0.3);
        var low: [3]Pair = @splat(both(0));
        for (s.x) |*x| {
            const w = x.*;
            low[0] = both(0.99765) * low[0] + w * both(0.0990460);
            low[1] = both(0.96300) * low[1] + w * both(0.2965164);
            low[2] = both(0.57000) * low[2] + w * both(1.0526913);
            x.* = (low[0] + low[1] + low[2] + w * both(0.1848)) * both(0.1);
        }
        for (0..9) |k| {
            const at = struct {
                fn f(corner: usize, axis: u2) i32 {
                    return if (corner == 8) 50 else if (corner >> axis & 1 != 0) 100 else 0;
                }
            }.f;
            try play(.filter_cube, &.{ .{ "CUBE", @intCast(cube) }, .{ "X", at(k, 0) }, .{ "Y", at(k, 1) }, .{ "Z", at(k, 2) } }, s);
            const change = d.decibels(t.power(s.y[rate / 4 ..]) / t.power(s.x[rate / 4 ..]));
            errdefer std.debug.print("cube {d}, corner {d}: {d} dB\n", .{ cube, k, change });
            // Between them, parts of different filters take from each other.
            try expect(@abs(change) < @as(f32, if (k == 8) 9 else 6));
        }
    }
}
test "Filter Cube moves by itself and by its cable, without a click" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 330, 0.1);
    for (1..5) |move| {
        try play(.filter_cube, &.{ .{ "MOVE", @intCast(move) }, .{ "AMOUNT", 100 }, .{ "RATE HZ", 200 } }, s);
        var least: f32 = 100;
        var top: f32 = 0;
        var jump: f32 = 0;
        for (0..10) |k| {
            const p = t.power(s.y[k * 4800 ..][0..4800]);
            least = @min(least, p);
            top = @max(top, p);
        }
        for (s.y[1..], s.y[0 .. s.y.len - 1]) |a, b| jump = @max(jump, d.loudest(a - b));
        errdefer std.debug.print("move {d}: {d} to {d}, jump {d}\n", .{ move, least, top, jump });
        try expect(top > 1.15 * least and jump < 0.12);
    }
}
test "Memory Scramble plays on untouched without a chance, and each of its tricks moves only what it says" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    // Every frame says when it was.
    for (s.x, 0..) |*x, i| x.* = both(@as(f32, @floatFromInt(i)) / 200000);
    try play(.memory_scramble, &.{.{ "CHANCE", 0 }}, s);
    for (s.x, s.y) |a, b| try equal(a, b);
    const plain = [_]Setting{ .{ "SYNC", 0 }, .{ "LENGTH", 200 }, .{ "CHANCE", 100 }, .{ "PARTS", 4 }, .{ "SMOOTH", 1 } };
    const when = struct {
        fn f(y: Pair) f32 {
            return y[0] * 200000;
        }
    }.f;
    const long = 9600;
    // The stretch from the fourth on, half way through its pieces.
    for (std.enums.values(fx.Packrat.Does)[1..]) |does| {
        try play(.memory_scramble, &(plain ++ [_]Setting{.{ "DOES", @backingInt(does) }}), s);
        var late: usize = 0;
        for (4 * long..8 * long) |i| {
            const at = when(s.y[i]);
            // Never from the future.
            try expect(at <= @as(f32, @floatFromInt(i)) + 0.6);
            late += @intFromBool(@abs(at - @as(f32, @floatFromInt(i))) > 2);
        }
        errdefer std.debug.print("{t}: {d} of {d} moved\n", .{ does, late, 4 * long });
        try expect(late > long);
        const a = 5 * long + 700;
        switch (does) {
            .backward => {
                try near(-1, when(s.y[a + 1]) - when(s.y[a]), 0.2);
                try near(5 * long, (when(s.y[a]) + a) / 2, 2);
            },
            .repeat => try expect(when(s.y[6 * long - 100]) < 5 * long + long / 2 + 2 or when(s.y[6 * long - 100]) > 6 * long - 110),
            .gap => try expect(s.y[5 * long + 3600][0] == 0 and @abs(when(s.y[a]) - a) < 1),
            .scramble => try expect(when(s.y[a]) < 5 * long + 1 and when(s.y[a]) > 4 * long - 1),
            else => {},
        }
    }
    // The same dice throw the same, and others something else.
    const first = try alloc.dupe(Pair, s.y);
    defer alloc.free(first);
    const any = plain ++ [_]Setting{ .{ "CHANCE", 80 }, .{ "BITS", 40 }, .{ "LOSS", 20 }, .{ "AGAIN", 50 } };
    try play(.memory_scramble, &any, s);
    @memcpy(first, s.y);
    try play(.memory_scramble, &any, s);
    try expect(std.mem.eql(u8, std.mem.sliceAsBytes(first), std.mem.sliceAsBytes(s.y)));
    try play(.memory_scramble, &(any ++ [_]Setting{.{ "SEED", 2 }}), s);
    try expect(!std.mem.eql(u8, std.mem.sliceAsBytes(first), std.mem.sliceAsBytes(s.y)));
}
test "Memory Scramble repeats every piece at any tempo, and a long stretch still runs backward to its end" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    for (s.x, 0..) |*x, i| x.* = both(@as(f32, @floatFromInt(i)) / 200000);
    for ([_]f32{ 120, 125, 130, 140, 174 }) |tempo| for ([_]i32{ 7, 8, 32 }) |parts| {
        var r = try rig(.memory_scramble, &.{ .{ "DOES", 1 }, .{ "CHANCE", 100 }, .{ "PARTS", parts }, .{ "SMOOTH", 1 }, .{ "SYNC", 9 } });
        defer r.deinit();
        r.clock.playing = true;
        r.clock.tempo = tempo;
        r.clock.step = tempo / 60.0 / rate;
        r.run(s.x, s.y, .{});
        const beats = fx.dsp.lengths[8];
        const long = beats * 60 / tempo * rate;
        const each = long / @as(f32, @floatFromInt(parts));
        // In the second stretch, every piece is one of the first four of it.
        for (0..@intCast(parts)) |j| {
            const at = long + (@as(f32, @floatFromInt(j)) + 0.6) * each;
            const from = s.y[@intFromFloat(at)][0] * 200000;
            errdefer std.debug.print("{d} bpm, {d} parts, piece {d}: from {d}, stretch at {d}\n", .{ tempo, parts, j, from, long });
            try expect(from >= long - 2 and from < long + 4 * each + 2);
        }
    };
    // Four bars at 60 bpm are too long for the memory, so it turns half of that.
    const u = try t.Sound.init(rate * 20);
    defer u.deinit();
    for (u.x, 0..) |*x, i| x.* = both(@as(f32, @floatFromInt(i)) / 1000000);
    var r = try rig(.memory_scramble, &.{ .{ "DOES", 2 }, .{ "CHANCE", 100 }, .{ "SMOOTH", 1 }, .{ "SYNC", @intCast(fx.dsp.lengths.len) } });
    defer r.deinit();
    r.clock.playing = true;
    r.clock.tempo = 60;
    r.clock.step = 1.0 / @as(f64, rate);
    r.run(u.x, u.y, .{});
    var back: usize = 0;
    var i: usize = 10 * rate;
    while (i < 20 * rate) : (i += 100) back += @intFromBool(u.y[i][0] < u.y[i - 50][0]);
    try expect(back > 95 * rate / 1000);
}
test "Memory Scramble jumps back into the same stretch as if it had just begun, and its fades end in time" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.sine(s.x, 220, 0.5);
    // The quickest pieces with the longest fade: no step is larger than a fade's.
    var steps: [2]f32 = undefined;
    for (&steps, [_]i32{ 100, 300 }) |*most, smooth| {
        try play(.memory_scramble, &.{ .{ "SYNC", 0 }, .{ "LENGTH", 500 }, .{ "DOES", 8 }, .{ "CHANCE", 100 }, .{ "PARTS", 32 }, .{ "SMOOTH", smooth } }, s);
        most.* = 0;
        for (s.y[1..], s.y[0 .. s.y.len - 1]) |a, b| most.* = @max(most.*, @abs(a[0] - b[0]));
    }
    errdefer std.debug.print("{any}\n", .{steps});
    try expect(steps[0] < 0.03 and steps[1] < 0.03);
    // Always the same beat of a song: what is read stays as near as it was.
    for (s.x, 0..) |*x, i| x.* = both(@as(f32, @floatFromInt(i)) / 200000);
    var r = try rig(.memory_scramble, &.{ .{ "DOES", 1 }, .{ "CHANCE", 100 }, .{ "PARTS", 4 }, .{ "SMOOTH", 1 }, .{ "SYNC", 9 } });
    defer r.deinit();
    r.clock.playing = true;
    r.clock.step = 2.0 / @as(f64, rate);
    const part = 6000;
    for (0..s.x.len / part) |k| {
        r.clock.position = 0;
        r.run(s.x[k * part ..][0..part], s.y[k * part ..][0..part], .{});
        const far = (s.x[k * part + part - 1][0] - s.y[k * part + part - 1][0]) * 200000;
        errdefer std.debug.print("round {d}: {d} frames back\n", .{ k, far });
        try expect(far < part + 2);
    }
}
test "Memory Scramble does the same at the same place of a song, wherever the song starts" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.sine(s.x, 440, 0.5);
    const settings = [_]Setting{ .{ "DOES", 8 }, .{ "CHANCE", 50 }, .{ "PARTS", 2 } };
    var quiet: [2]u8 = @splat(0);
    for (&quiet, [_]f64{ 0, 2 }) |*q, start| {
        var r = try rig(.memory_scramble, &settings);
        defer r.deinit();
        r.clock.playing = true;
        r.clock.step = 2.0 / 48000.0;
        r.clock.position = start;
        r.run(s.x, s.y, .{});
        // The third beat of the song and the one after it, whether they have a gap.
        for (0..2) |beat| {
            const at: usize = @intFromFloat((2 + @as(f64, @floatFromInt(beat)) - start) * 24000 + 18000);
            if (t.power(s.y[at..][0..2000]) < 0.01) q.* |= @as(u8, 1) << @intCast(beat);
        }
    }
    try equal(quiet[0], quiet[1]);
}
test "Bit Logic counts there and back, and every bit does what bits do" {
    const T = fx.Termite;
    try equal(173, T.encode(T.decode(173)));
    try equal(251, T.gray(173));
    for (0..256) |i| {
        const x: u8 = @intCast(i);
        try equal(x, T.encode(T.decode(x)));
        try equal(x, T.ungray(T.gray(x)));
        try equal(x, T.unsized(T.sized(x)));
        if (i < 255) try equal(1, @popCount(T.gray(x) ^ T.gray(x + 1)));
    }
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 300, 0.3);
    // With all bits as they were, it is the sound with a little noise, whatever the code.
    for (0..4) |code| {
        try play(.bit_logic, &.{ .{ "MIX", 100 }, .{ "LOGIC", 0 }, .{ "CODE", @intCast(code) }, .{ "TONE HZ", 20000 } }, s);
        try near(0, db(s.y[rate / 2 ..], 300) - d.decibels(0.3), 0.2);
    }
    // The sign turned over turns the sound over, and without it there is no tone.
    try play(.bit_logic, &.{ .{ "MIX", 100 }, .{ "LOGIC", 0 }, .{ "BIT 1", 2 } }, s);
    var up: f64 = 0;
    for (s.x[rate / 2 ..], s.y[rate / 2 ..]) |a, b| up += a[0] * b[0];
    try expect(up < -500);
    // By the bits of itself it is a buzz, and silence stays silent.
    try play(.bit_logic, &.{.{ "MIX", 100 }}, s);
    try expect(t.power(s.y[rate / 2 ..]) > 0.05);
    @memset(s.x, both(0));
    for (0..4) |with| for (0..6) |logic| {
        try play(.bit_logic, &.{ .{ "MIX", 100 }, .{ "WITH", @intCast(with) }, .{ "LOGIC", @intCast(logic) }, .{ "CODE", 0 } }, s);
        errdefer std.debug.print("with {d}, logic {d}: {d}\n", .{ with, logic, t.power(s.y[rate / 2 ..]) });
        try expect(t.power(s.y[rate / 2 ..]) < 0.0001);
    };
}
test "the bands of Tuned Bands stand on their notes, ring as long as they say and trade what they have" {
    const R = fx.Rainbow;
    // C2 and its chord.
    for ([_]f32{ 36, 43, 48, 52, 55, 60, 64, 67 }, 0..) |key, i| try near(key, 69 + 12 * @log2(R.place(.major, 36, i) / 440), 0.01);
    for (std.enums.values(R.Tuning)) |tuning| for (1..R.bands) |i| {
        errdefer std.debug.print("{t} {d}: {d}\n", .{ tuning, i, R.place(tuning, 36, i) });
        try expect(R.place(tuning, 36, i) > R.place(tuning, 36, i - 1));
    };
    for (0..6) |trade| {
        var seen: u16 = 0;
        for (0..R.bands) |i| seen |= @as(u16, 1) << @intCast(R.giver(trade, i));
        try equal(0xffff, seen);
    }
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const hz = R.place(.major, 36, 4);
    t.sine(s.x, hz, 0.3);
    try play(.tuned_bands, &.{.{ "RING MS", 1000 }}, s);
    const on = db(s.y[rate / 2 ..], hz);
    t.sine(s.x, hz * 1.03, 0.3);
    try play(.tuned_bands, &.{.{ "RING MS", 1000 }}, s);
    errdefer std.debug.print("on {d}, beside {d}\n", .{ on, db(s.y[rate / 2 ..], hz * 1.03) });
    try expect(on > db(s.y[rate / 2 ..], hz * 1.03) + 10);
    @memset(s.x, both(0));
    s.x[0] = both(1);
    try play(.tuned_bands, &.{ .{ "RING MS", 500 }, .{ "TUNED", 9 } }, s);
    try near(-24, d.decibels(t.power(s.y[14400..15000]) / t.power(s.y[4800..5400])), 5);
    // A low tone with a soft hiss: mirrored, the top takes the loudness of the bottom.
    var r = d.Noise{};
    for (s.x, 0..) |*x, i| x.* = both(0.4 * @sin(std.math.tau * 60 * @as(f32, @floatFromInt(i)) / rate)) + r.pair() * both(0.01);
    const about = [_]Setting{ .{ "TUNED", 0 }, .{ "RING MS", 5 } };
    try play(.tuned_bands, &about, s);
    const before = t.power(s.y[rate / 2 ..]);
    const cut = about ++ [_]Setting{ .{ "L 1", 0 }, .{ "L 2", 0 }, .{ "L 3", 0 }, .{ "L 4", 0 }, .{ "L 5", 0 }, .{ "L 6", 0 }, .{ "L 7", 0 }, .{ "L 8", 0 } };
    try play(.tuned_bands, &cut, s);
    const without = t.power(s.y[rate / 2 ..]);
    try play(.tuned_bands, &(cut ++ [_]Setting{.{ "TRADE", 2 }}), s);
    const top = t.power(s.y[rate / 2 ..]);
    errdefer std.debug.print("{d} {d} {d}\n", .{ before, without, top });
    try expect(top > 2 * without and before > without);
}
