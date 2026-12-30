const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Dice = @import("dice.zig");
const Pair = sig.Pair;
const both = sig.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const rate = 48000;
const beat = rate / 2;
const Setting = struct { []const u8, i32 };

/// A DICE with a sound that is never twice the same, and what came out of it.
const Table = struct {
    m: *Module,
    in: *Module.Inputs,
    x: []Pair,
    y: []Pair,
    wet: []Pair,
    cv: [4][]f32,
    fn init(frames: usize, settings: []const Setting) !Table {
        const n = frames - frames % sig.block;
        var t = Table{ .m = try .create(alloc, .dice, 1, rate), .in = try alloc.create(Module.Inputs), .x = try alloc.alloc(Pair, n), .y = try alloc.alloc(Pair, n), .wet = try alloc.alloc(Pair, n), .cv = undefined };
        for (&t.cv) |*c| c.* = try alloc.alloc(f32, n);
        t.in.count = @splat(0);
        t.in.note_count = 0;
        t.in.rewired = false;
        t.in.voices = 1;
        var random = std.Random.DefaultPrng.init(3);
        var low = both(0);
        for (t.x) |*v| {
            low += (Pair{ random.random().float(f32) - 0.5, random.random().float(f32) - 0.5 } - low) * both(0.2);
            v.* = low;
        }
        for (settings) |s| try expect(t.m.setNamed(s[0], s[1]));
        return t;
    }
    fn deinit(t: *const Table) void {
        t.m.release();
        alloc.destroy(t.in);
        for ([_][]Pair{ t.x, t.y, t.wet }) |a| alloc.free(a);
        for (t.cv) |c| alloc.free(c);
    }
    const Cable = struct { jack: usize, from: usize = 0, to: usize = std.math.maxInt(usize), value: f32 = 1 };
    fn run(t: *const Table, playing: bool, cables: []const Cable) void {
        const step = 960.0 * 2 / @as(f64, rate);
        var i: usize = 0;
        while (i < t.x.len) : (i += sig.block) {
            t.in.count[0] = 1;
            t.in.values[0][0] = t.x[i..][0..sig.block].*;
            for (cables) |c| {
                t.in.count[c.jack] = 1;
                for (&t.in.values[c.jack][0], i..) |*v, k| v.* = both(if (k >= c.from and k < c.to) c.value else 0);
            }
            t.m.process(t.in, &.{ .rate = rate, .tempo = 120, .playing = playing, .jump = playing and i == 0, .position = @as(f64, @floatFromInt(i)) * step, .increment = if (playing) step else 0, .frames = sig.block }, 0, sig.block);
            t.y[i..][0..sig.block].* = t.m.out[0].audio.data[0];
            t.wet[i..][0..sig.block].* = t.m.out[1].audio.data[0];
            for (t.cv, 2..) |c, k| c[i..][0..sig.block].* = t.m.out[k].cv.data[0];
        }
    }
    /// How far two stretches of sound are from each other, as a part of their size.
    fn apart(a: []const Pair, b: []const Pair) f32 {
        var d: f32 = 0;
        var n: f32 = 0;
        for (a, b) |x, y| {
            d += @reduce(.Add, (x - y) * (x - y));
            n += @reduce(.Add, x * x);
        }
        return @sqrt(d / @max(1e-12, n));
    }
};
const cell = beat / 4;

test "DICE leaves the sound alone until it throws, and then repeats a slice on the grid" {
    const t = try Table.init(5 * beat, &.{});
    defer t.deinit();
    t.run(true, &.{});
    // The last beat of the bar, four times the same sixteenth.
    try expect(Table.apart(t.x[0 .. 3 * beat + cell], t.y[0 .. 3 * beat + cell]) < 1e-6);
    for (1..4) |k| {
        const at = 3 * beat + k * cell;
        errdefer std.debug.print("{d}: {d}\n", .{ k, Table.apart(t.x[3 * beat + 400 ..][0 .. cell - 600], t.y[at + 400 ..][0 .. cell - 600]) });
        try expect(Table.apart(t.x[3 * beat + 400 ..][0 .. cell - 600], t.y[at + 400 ..][0 .. cell - 600]) < 1e-4);
        try expect(t.cv[0][at + 10] == 1 and t.cv[1][at + 10] == 1 and t.cv[1][at + 1000] == 0);
    }
    try expect(Table.apart(t.x[4 * beat + 400 ..], t.y[4 * beat + 400 ..]) < 1e-6);
}
test "DICE holds a slice for half a minute, and lets go of it without a jump" {
    const t = try Table.init(32 * rate, &.{.{ "THROW", 0 }});
    defer t.deinit();
    const from = rate / 2;
    t.run(false, &.{.{ .jack = 2, .from = from, .to = 31 * rate }});
    for ([_]usize{ 1, 7, 100, 240 }) |k| {
        errdefer std.debug.print("{d}\n", .{k});
        try expect(Table.apart(t.x[from + 400 ..][0 .. cell - 600], t.y[from + k * cell + 400 ..][0 .. cell - 600]) < 1e-3);
    }
    try expect(Table.apart(t.x[31 * rate + 400 ..], t.y[31 * rate + 400 ..]) < 1e-6);
    // The joins are no rougher than the sound itself.
    var usual: f32 = 0;
    for (t.x[1..rate], t.x[0 .. rate - 1]) |a, b| usual = @max(usual, @reduce(.Max, @abs(a - b)));
    var most: f32 = 0;
    for (t.y[1..], t.y[0 .. t.y.len - 1]) |a, b| most = @max(most, @reduce(.Max, @abs(a - b)));
    try expect(most < 1.6 * usual);
}
test "CATCH takes what has just been, at once" {
    const t = try Table.init(3 * rate, &.{ .{ "THROW", 0 }, .{ "CATCH", 1 } });
    defer t.deinit();
    t.run(false, &.{.{ .jack = 1, .from = rate, .to = rate + 100 }});
    for (0..4) |k| try expect(Table.apart(t.x[rate - cell + 400 ..][0 .. cell - 600], t.y[rate + k * cell + 400 ..][0 .. cell - 600]) < 1e-3);
}
test "a step an octave up is twice as quick, and one that rests is silent, all on the grid" {
    const t = try Table.init(2 * rate, &.{ .{ "THROW", 0 }, .{ "STEP 2", 12 }, .{ "STEP 3", Dice.rest } });
    defer t.deinit();
    t.run(false, &.{.{ .jack = 1, .from = rate, .to = rate + 100 }});
    var d: f32 = 0;
    var n: f32 = 0;
    for (300..cell / 2 - 300) |i| {
        const e = t.y[rate + cell + i] - t.x[rate + 2 * i];
        d += e[0] * e[0];
        n += t.x[rate + 2 * i][0] * t.x[rate + 2 * i][0];
    }
    errdefer std.debug.print("{d}\n", .{@sqrt(d / n)});
    try expect(@sqrt(d / n) < 0.01);
    for (t.y[rate + 2 * cell + 200 ..][0 .. cell - 300]) |y| try expect(@reduce(.Max, @abs(y)) < 1e-6);
    try expect(Table.apart(t.x[rate + 400 ..][0 .. cell - 600], t.y[rate + 3 * cell + 400 ..][0 .. cell - 600]) < 1e-3);
}
test "HURRY makes the hits quicker, and the last still ends with the beat" {
    const t = try Table.init(3 * rate, &.{ .{ "THROW", 0 }, .{ "LASTS", 8 }, .{ "HURRY", 70 } });
    defer t.deinit();
    t.run(false, &.{.{ .jack = 1, .from = rate, .to = rate + 100 }});
    var hits: [16]usize = undefined;
    var many: usize = 0;
    for (t.cv[1][1..], t.cv[1][0 .. t.cv[1].len - 1], 1..) |a, b, i| if (a == 1 and b == 0) {
        hits[many] = i;
        many += 1;
    };
    try std.testing.expectEqual(8, many);
    for (1..7) |k| try expect(hits[k + 1] - hits[k] < hits[k] - hits[k - 1]);
    const stop = std.mem.findScalarPos(f32, t.cv[0], rate + 10, 0).?;
    try expect(@abs(@as(i64, @intCast(stop)) - (rate + 2 * beat)) <= 2);
}
test "the same seed throws the same, KEEP throws it again, and another seed does not" {
    const wild = [_]Setting{ .{ "THROW", 3 }, .{ "OFFSET", 0 }, .{ "SKIPS", 30 }, .{ "BACKS", 40 }, .{ "JUMPS", 40 }, .{ "GRIDS", 50 }, .{ "PLACES", 30 }, .{ "CHANCE", 70 } };
    var made: [3]Table = undefined;
    for (&made, [_]i32{ 1, 1, 2 }) |*t, seed| {
        t.* = try .init(17 * beat, &wild);
        try expect(t.m.setNamed("SEED", seed) and t.m.setNamed("KEEP", 1));
        t.run(true, &.{});
    }
    defer for (&made) |*t| t.deinit();
    try expect(std.mem.eql(f32, made[0].cv[3], made[1].cv[3]));
    try expect(Table.apart(made[0].y, made[1].y) < 1e-6);
    try expect(!std.mem.eql(f32, made[0].cv[3], made[2].cv[3]));
    // The second bar and the third have the same numbers.
    const bar = 4 * beat;
    var same: usize = 0;
    for (made[0].cv[3][bar + 200 .. 2 * bar - 200], made[0].cv[3][2 * bar + 200 .. 3 * bar - 200]) |a, b| same += @intFromBool(a == b);
    try expect(same > (bar - 400) * 99 / 100);
}
test "no setting and no cable of DICE makes it loud or breaks it, whole or frame by frame" {
    var random = std.Random.DefaultPrng.init(11);
    const r = random.random();
    for (0..40) |round| {
        var two: [2]Table = undefined;
        for (&two) |*t| t.* = try .init(2 * rate, &.{});
        defer for (&two) |*t| t.deinit();
        for (Dice.about.params) |p| {
            const v = switch (r.int(u2)) {
                0 => p.min,
                1 => p.max,
                else => r.intRangeAtMost(i32, p.min, p.max),
            };
            for (&two) |*t| try expect(t.m.setNamed(p.name, v));
        }
        const cables = [_]Table.Cable{ .{ .jack = 1, .from = r.uintLessThan(usize, rate), .to = 2 * rate }, .{ .jack = 2, .from = r.uintLessThan(usize, 2 * rate), .to = 2 * rate - 9000 }, .{ .jack = 3, .value = r.float(f32) * 2 - 1 }, .{ .jack = 4, .value = r.float(f32) * 6 - 3 }, .{ .jack = 5, .value = r.float(f32) }, .{ .jack = 6, .value = r.float(f32) } };
        for (&two) |*t| t.run(round % 2 == 0, cables[0 .. round % 7]);
        errdefer std.debug.print("round {d}\n", .{round});
        for (two[0].y, two[1].y) |a, b| {
            try expect(std.math.isFinite(a[0]) and std.math.isFinite(a[1]) and @reduce(.Max, @abs(a)) < 8);
            try expect(a[0] == b[0] and a[1] == b[1]);
        }
    }
}

test "a dozen throws on top of each other do not click" {
    const t = try Table.init(3 * rate, &.{ .{ "THROW", 0 }, .{ "CATCH", 1 }, .{ "SMOOTH", 3000 }, .{ "TONE", -80 } });
    defer t.deinit();
    // A slow tone, so that every jump shows.
    for (t.x, 0..) |*x, i| x.* = both(0.5 * @sin(@as(f32, @floatFromInt(i % 48000)) * std.math.tau * 110 / 48000));
    const wide = rate + 40 * 700;
    // The cable is a square wave: a throw every 1400 frames.
    const step = 960.0 * 2 / @as(f64, rate);
    var i: usize = 0;
    while (i < t.x.len) : (i += sig.block) {
        t.in.count[0] = 1;
        t.in.count[1] = 1;
        t.in.values[0][0] = t.x[i..][0..sig.block].*;
        for (&t.in.values[1][0], i..) |*v, k| v.* = both(if (k > rate and k < wide and k / 700 % 2 == 0) 1 else 0);
        t.m.process(t.in, &.{ .rate = rate, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = step, .frames = sig.block }, 0, sig.block);
        t.y[i..][0..sig.block].* = t.m.out[0].audio.data[0];
    }
    var most: f32 = 0;
    for (t.y[1..], t.y[0 .. t.y.len - 1]) |a, b| most = @max(most, @abs(a[0] - b[0]));
    errdefer std.debug.print("{d}\n", .{most});
    // The tone itself moves by 0.0072 in a frame.
    try expect(most < 0.03);
}

test "a throw on the first beat is not missed where the song starts" {
    const t = try Table.init(beat, &.{.{ "OFFSET", 0 }});
    defer t.deinit();
    t.run(true, &.{});
    try expect(t.cv[0][0] == 1 and t.cv[1][0] == 1);
    try expect(Table.apart(t.x[400..][0 .. cell - 600], t.y[2 * cell + 400 ..][0 .. cell - 600]) < 1e-3);
}
