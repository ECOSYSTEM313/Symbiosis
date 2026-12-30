//! Garnet, which works on single waves, Sapphire, which places a sound around the head,
//! and Amethyst, which makes one sound of two.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;
const Setting = struct { []const u8, i32 };

fn play(kind: fx.Kind, settings: []const Setting, s: t.Sound, side: ?[]const Pair) !void {
    var r = try t.Rig.init(kind);
    defer r.deinit();
    for (settings) |v| r.set(v[0], v[1]);
    r.run(s.x, s.y, .{ .side = side });
}
fn saw(x: []Pair, hz: f32, level: f32) void {
    for (x, 0..) |*y, i| {
        const p = @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
        var sum: f64 = 0;
        var h: f64 = 1;
        while (h * hz < 9000) : (h += 1) sum += @sin(std.math.tau * p * h) / h;
        y.* = both(@floatCast(sum * level * 0.6));
    }
}
fn steepest(x: []const Pair) f32 {
    var most: f32 = 0;
    for (x[1..], x[0 .. x.len - 1]) |a, b| most = @max(most, d.loudest(a - b));
    return most;
}

test "Garnet leaves a sound alone whose waves it does not take, and says how late it is" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.hiss(s.x, 9, 0.4);
    try play(.garnet, &.{.{ "CHANCE", 0 }}, s, null);
    const late = fx.behind(.garnet, &(@as([8]f32, @splat(0))), rate);
    for (s.y[late + 100 ..], s.x[100 .. s.x.len - late]) |y, x| try expect(d.loudest(y - x) < 1e-6);
}
test "each way of Garnet does to a wave what it says" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const y = s.y[rate / 2 ..];
    // All waves of a steady tone are the same, so holding one changes nothing.
    t.sine(s.x, 440, 0.5);
    for ([_]i32{ 0, 3, 7 }) |mode| {
        try play(.garnet, &.{.{ "MODE", mode }}, s, null);
        errdefer std.debug.print("mode {d}: {d}\n", .{ mode, t.tone(y, 440, 0) });
        try near(0.5, t.tone(y, 440, 0), 0.02);
        try expect(t.tone(y, 1320, 0) < 0.02);
    }
    try play(.garnet, &.{.{ "MODE", 1 }}, s, null);
    try expect(t.power(y) < 1e-4);
    // A sawtooth that turns around is a sawtooth upside down, and as bright.
    saw(s.x, 200, 0.5);
    const bright = t.tone(s.x[rate / 2 ..], 800, 0);
    try play(.garnet, &.{ .{ "MODE", 2 }, .{ "GROUP", 1 } }, s, null);
    try near(bright, t.tone(y, 800, 0), 0.02);
    // Only the lowest tone stays of a sawtooth, as loud as all of it.
    try play(.garnet, &.{.{ "MODE", 4 }}, s, null);
    try near(t.power(s.x) * std.math.sqrt2, t.tone(y, 200, 0), 0.02);
    try expect(t.tone(y, 400, 0) < 0.01 and t.tone(y, 600, 0) < 0.01);
    t.sine(s.x, 200, 0.5);
    try play(.garnet, &.{.{ "MODE", 5 }}, s, null);
    try expect(t.tone(y, 600, 0) > 0.1 and t.tone(y, 400, 0) < 0.01);
    try play(.garnet, &.{.{ "MODE", 6 }}, s, null);
    try expect(t.tone(y, 400, 0) > 0.1 and t.tone(y, 1000, 0) > 0.05);
}
test "EVEN of Garnet lifts the quiet waves, and none of its ways clicks on two sides that differ" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    for (s.x, 0..) |*x, i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / rate;
        const swell = 0.55 + 0.45 * @sin(a * 9);
        x.* = both(0.4 * swell) * Pair{ @sin(a * 220), @sin(a * 331 + 1) };
    }
    for (0..fx.Garnet.Mode.names.len) |mode| {
        if (mode == 5) continue;
        try play(.garnet, &.{ .{ "MODE", @intCast(mode) }, .{ "CHANCE", 50 } }, s, null);
        const jump = steepest(s.y[rate / 4 ..]);
        errdefer std.debug.print("mode {d}: {d}\n", .{ mode, jump });
        try expect(jump < 0.12);
    }
    try play(.garnet, &.{.{ "MODE", 7 }}, s, null);
    try expect(t.power(s.y[rate / 4 ..]) > 1.15 * t.power(s.x));
}

/// When a click arrives on one side: its loudest frame.
fn arrival(y: []const Pair, side: usize) usize {
    var most: f32 = 0;
    var when: usize = 0;
    for (y, 0..) |v, i| {
        const pair: [2]f32 = v;
        if (@abs(pair[side]) > most) {
            most = @abs(pair[side]);
            when = i;
        }
    }
    return when;
}
test "Sapphire lets the far ear hear later and duller, by as much as a head does" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const flat = [_]Setting{ .{ "ROOM", 0 }, .{ "EARS", 0 }, .{ "WIDTH", 0 }, .{ "DOPPLER", 0 } };
    s.x[2000] = both(1);
    try play(.sapphire, &(flat ++ [_]Setting{.{ "ANGLE", 90 }}), s, null);
    const left = arrival(s.y, 0);
    const right = arrival(s.y, 1);
    // Straight to one ear, and a quarter around the head to the other: 0.66 ms.
    errdefer std.debug.print("{d} {d}\n", .{ left, right });
    try near(31.5, @as(f32, @floatFromInt(left - right)), 1.6);
    t.hiss(s.x, 3, 0.3);
    var level: [2][2]f32 = undefined;
    for ([_]f32{ 150, 7000 }, &level) |hz, *l| {
        t.sine(s.x, hz, 0.5);
        try play(.sapphire, &(flat ++ [_]Setting{ .{ "ANGLE", 90 }, .{ "AWAY M", 100 } }), s, null);
        for (l, 0..) |*v, side| v.* = d.decibels(t.tone(s.y[rate / 2 ..], hz, side));
    }
    errdefer std.debug.print("{any}\n", .{level});
    try expect(level[0][1] - level[0][0] < 3 and level[1][1] - level[1][0] > 12);
    // From ahead both hear the same, and on the other side it is the other way round.
    try play(.sapphire, &(flat ++ [_]Setting{.{ "ANGLE", 0 }}), s, null);
    for (s.y) |v| try expect(@abs(v[0] - v[1]) < 1e-4);
    try play(.sapphire, &(flat ++ [_]Setting{.{ "ANGLE", -90 }}), s, null);
    try expect(t.tone(s.y[rate / 2 ..], 7000, 0) > 4 * t.tone(s.y[rate / 2 ..], 7000, 1));
}
test "Sapphire tells height by the ridges of the ear, and gets quieter with distance" {
    const s = try t.Sound.init(rate / 2);
    defer s.deinit();
    t.hiss(s.x, 3, 0.3);
    var up: [2]f32 = undefined;
    for ([_]i32{ -30, 60 }, &up) |height, *u| {
        try play(.sapphire, &.{ .{ "ROOM", 0 }, .{ "EARS", 100 }, .{ "WIDTH", 0 }, .{ "ANGLE", 0 }, .{ "HEIGHT", height } }, s, null);
        var sum: f32 = 0;
        for (0..20) |k| sum += t.tone(s.y[rate / 4 ..], 6000 + 20 * @as(f64, @floatFromInt(k)), 0);
        u.* = sum / t.power(s.y[rate / 4 ..]);
    }
    errdefer std.debug.print("{any}\n", .{up});
    try expect(@abs(d.decibels(up[0] / up[1])) > 1);
    try play(.sapphire, &.{ .{ "ROOM", 0 }, .{ "AWAY M", 10 } }, s, null);
    const close = t.power(s.y);
    try play(.sapphire, &.{ .{ "ROOM", 0 }, .{ "AWAY M", 200 } }, s, null);
    try expect(t.power(s.y) < 0.2 * close);
    try play(.sapphire, &.{ .{ "ROOM", 100 }, .{ "AWAY M", 200 } }, s, null);
    try expect(t.power(s.y) < 0.6 * close);
}
test "Sapphire moves without clicks, and a flight past bends the pitch" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.sine(s.x, 500, 0.5);
    for (1..fx.Sapphire.Move.names.len) |move| {
        try play(.sapphire, &.{ .{ "MOVE", @intCast(move) }, .{ "SPEED", 200 }, .{ "REACH", 180 }, .{ "DOPPLER", 100 } }, s, null);
        const jump = steepest(s.y[2400..]);
        errdefer std.debug.print("{d}: {d}\n", .{ move, jump });
        // The tone itself goes 0.033 in a frame.
        try expect(jump < 0.16);
        // On both ears in turn.
        var most: [2]f32 = .{ 0, 0 };
        for (s.y[2400..]) |v| most = .{ @max(most[0], @abs(v[0])), @max(most[1], @abs(v[1])) };
        try expect(most[0] > 0.05 and most[1] > 0.05);
    }
    try play(.sapphire, &.{ .{ "MOVE", 3 }, .{ "SPEED", 50 }, .{ "REACH", 180 }, .{ "DOPPLER", 100 }, .{ "ROOM", 0 }, .{ "WIDTH", 0 }, .{ "ANGLE", 0 } }, s, null);
    // 32 m in two seconds: 5 % higher as it comes, 5 % lower as it goes.
    const come = s.y[rate / 4 .. rate / 2];
    const gone = s.y[rate + rate / 2 .. rate + 3 * rate / 4];
    errdefer std.debug.print("{d} {d}, {d} {d}\n", .{ t.tone(come, 523, 1), t.tone(come, 478, 1), t.tone(gone, 523, 1), t.tone(gone, 478, 1) });
    try expect(t.tone(come, 523, 1) > 3 * t.tone(come, 478, 1) and t.tone(gone, 478, 1) > 3 * t.tone(gone, 523, 1));
}
test "Sapphire keeps the longest ridge of the ear where it belongs at 192 kHz" {
    const fast = 192000;
    var a = try fx.Sapphire.init(alloc, fast);
    defer a.deinit(alloc);
    var values: [fx.Sapphire.info.params.len]f32 = undefined;
    // From the left and below, the left ear has its longest ridge: 5 sin 65° + 13 frames at
    // 44.1 kHz, which is 76.3 frames here.
    for (fx.Sapphire.info.params, &values) |p, *v| {
        v.* = @floatFromInt(p.initial);
        for ([_]Setting{ .{ "ANGLE", -90 }, .{ "HEIGHT", -40 }, .{ "WIDTH", 0 }, .{ "DOPPLER", 0 }, .{ "ROOM", 0 }, .{ "EARS", 100 } }) |set| {
            if (std.mem.eql(u8, p.name, set[0])) v.* = @floatFromInt(set[1]);
        }
    }
    a.begin(.{ .v = &values }, &.{ .rate = fast });
    var y: [400]f32 = undefined;
    for (&y, 0..) |*v, i| v.* = a.tick(both(if (i == 100) 1 else 0), both(0), 0)[0];
    var first: usize = 0;
    for (y, 0..) |v, i| {
        if (@abs(v) > @abs(y[first])) first = i;
    }
    // The click itself is a step, and so is each ridge that answers it. Between them the
    // shadow of the head only fades.
    var late: usize = 72;
    for (72..90) |lag| {
        if (@abs(y[first + lag] - y[first + lag - 1]) > @abs(y[first + late] - y[first + late - 1])) late = lag;
    }
    const step = @abs(y[first + late] - y[first + late - 1]);
    errdefer std.debug.print("click at {d} of {d}, the last ridge {d} frames later with a step of {d}\n", .{ first, y[first], late, step });
    // The near ear is 12 frames away at 192 kHz.
    try expect(first > 100 and first < 120);
    try expect(late == 76);
    try expect(step > 0.05 * @abs(y[first]));
}

test "Amethyst lets one sound speak with the voice of the other, and is silent with it" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const side = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(side);
    saw(s.x, 150, 0.5);
    // A voice with one loud place around 1500 Hz.
    t.hiss(side, 4, 0.6);
    var f = d.Svf{};
    const setup = d.Svf.Setup.init(.band, 1500, 4, 0, rate);
    for (side) |*x| x.* = f.tick(&setup, x.*);
    const y = s.y[rate / 2 ..];
    try play(.amethyst, &.{.{ "MODE", 0 }}, s, side);
    errdefer std.debug.print("{d} {d} {d}\n", .{ t.tone(y, 1500, 0), t.tone(y, 300, 0), t.tone(y, 6000, 0) });
    try expect(t.tone(y, 1500, 0) > 3 * t.tone(y, 300, 0) and t.tone(y, 1500, 0) > 3 * t.tone(y, 6000, 0));
    // An octave up, the loud place is at 3000 Hz, and the notes stay.
    try play(.amethyst, &.{ .{ "MODE", 0 }, .{ "SHIFT", 12 } }, s, side);
    try expect(t.tone(y, 3000, 0) > 1.5 * t.tone(y, 1500, 0));
    try expect(t.tone(y, 3000, 0) > 10 * t.tone(y, 3070, 0));
    @memset(side, both(0));
    for ([_]i32{ 0, 2, 3, 5 }) |mode| {
        try play(.amethyst, &.{.{ "MODE", mode }}, s, side);
        errdefer std.debug.print("mode {d}: {d}\n", .{ mode, t.power(y) });
        if (mode != 5) try expect(t.power(y) < 1e-3);
    }
}
test "Amethyst without a second sound leaves the first one, and SHIFT moves its voice alone" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.hiss(s.x, 8, 0.4);
    const y = s.y[rate / 2 ..];
    const x = s.x[rate / 2 - fx.spectrum.delay ..][0..y.len];
    for ([_]Setting{ .{ "MODE", 0 }, .{ "MODE", 1 }, .{ "MODE", 5 } }) |mode| {
        try play(.amethyst, &.{ mode, .{ "SLOW MS", 1 } }, s, null);
        var ab: f32 = 0;
        for (x, y) |a, b| ab += a[0] * b[0];
        var aa: f32 = 0;
        var bb: f32 = 0;
        for (x, y) |a, b| {
            aa += a[0] * a[0];
            bb += b[0] * b[0];
        }
        errdefer std.debug.print("{d}: {d}\n", .{ mode[1], ab / @sqrt(aa * bb) });
        try expect(ab / @sqrt(aa * bb) > 0.97 and @abs(d.decibels(@sqrt(bb / aa))) < 1);
    }
}
test "Amethyst blends from one sound to the other, and keeps or carves what they share" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const side = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(side);
    t.sine(s.x, 400, 0.4);
    t.sine(side, 1700, 0.4);
    const y = s.y[rate / 2 ..];
    for ([_]i32{ 0, 100 }, [_]f32{ 400, 1700 }, [_]f32{ 1700, 400 }) |blend, there, gone| {
        try play(.amethyst, &.{ .{ "MODE", 1 }, .{ "BLEND", blend }, .{ "SLOW MS", 1 } }, s, side);
        errdefer std.debug.print("{d}: {d} {d}\n", .{ blend, t.tone(y, there, 0), t.tone(y, gone, 0) });
        try near(0.4, t.tone(y, there, 0), 0.03);
        try expect(t.tone(y, gone, 0) < 0.003);
    }
    for (s.x, side) |*x, z| x.* += z;
    try play(.amethyst, &.{.{ "MODE", 3 }}, s, side);
    try near(0.4, t.tone(y, 1700, 0), 0.03);
    try expect(t.tone(y, 400, 0) < 0.01);
    try play(.amethyst, &.{.{ "MODE", 4 }}, s, side);
    try near(0.4, t.tone(y, 400, 0), 0.03);
    try expect(t.tone(y, 1700, 0) < 0.02);
}
