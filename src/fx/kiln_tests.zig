//! Kiln against the listing that it was designed from, and by what it adds to a tone.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;
const Setting = struct { []const u8, i32 };
const plain = [_]Setting{ .{ "PROTECT", 0 }, .{ "EDGE", 0 }, .{ "DRIVE DB", 120 } };

fn rig(settings: []const Setting) !t.Rig {
    var r = try t.Rig.init(.kiln);
    for (plain) |v| r.set(v[0], v[1]);
    for (settings) |v| r.set(v[0], v[1]);
    return r;
}
fn play(settings: []const Setting, x: []const Pair, y: []Pair) !void {
    var r = try rig(settings);
    defer r.deinit();
    r.run(x, y, .{});
}

/// The reference of the design, in double precision and with every tap written out.
const Reference = struct {
    up: [2][127]f64 = @splat(@splat(0)),
    down: [2][127]f64 = @splat(@splat(0)),
    dry: [2][64]f64 = @splat(@splat(0)),
    low: [2]f64 = @splat(0),
    dc: [2]f64 = @splat(0),
    gain: f64,
    bias: f64,
    edge: f64,
    protect: f64,
    fn push(line: []f64, x: f64) void {
        std.mem.copyBackwards(f64, line[1..], line[0 .. line.len - 1]);
        line[0] = x;
    }
    fn tap(i: usize) f64 {
        const n = @as(f64, @floatFromInt(i)) - 63;
        if (n == 0) return 0.5;
        if (i % 2 == 1) return 0;
        return @sin(std.math.pi * n / 2) / (std.math.pi * n) * (0.42 + 0.5 * @cos(std.math.pi * n / 63) + 0.08 * @cos(2.0 * std.math.pi * n / 63));
    }
    fn sum(h: *const [127]f64, line: *const [127]f64) f64 {
        var y: f64 = 0;
        for (h, line) |a, b| y += a * b;
        return y;
    }
    fn curve(u: f64, e: f64) f64 {
        const a = std.math.tanh(u);
        const v = std.math.clamp(u, -1, 1);
        return a + e * (v - v * v * v / 3 - a);
    }
    fn tick(s: *Reference, h: *const [127]f64, side: usize, x: f64) f64 {
        push(&s.dry[side], x);
        s.low[side] += (1 - @exp(-2.0 * std.math.pi * 120 / @as(f64, rate))) * (x - s.low[side]);
        const src = x - s.protect * s.low[side];
        const a = std.math.tanh(s.bias);
        const slope = (1 - s.edge) * (1 - a * a) + s.edge * (1 - s.bias * s.bias);
        var change: f64 = 0;
        for (0..2) |phase| {
            push(&s.up[side], if (phase == 0) 2 * src else 0);
            const u = sum(h, &s.up[side]);
            push(&s.down[side], (curve(u * s.gain + s.bias, s.edge) - curve(s.bias, s.edge)) / (slope * s.gain) - u);
            if (phase == 0) change = sum(h, &s.down[side]);
        }
        s.dc[side] += (1 - @exp(-2.0 * std.math.pi * 5 / @as(f64, rate))) * (change - s.dc[side]);
        return s.dry[side][63] + change - s.dc[side];
    }
};
test "the same as the listing that it was designed from" {
    var h: [127]f64 = undefined;
    for (&h, 0..) |*v, i| v.* = Reference.tap(i);
    const s = try t.Sound.init(6000);
    defer s.deinit();
    t.hiss(s.x, 3, 0.4);
    for (s.x, 0..) |*x, i| x.* += both(@floatCast(0.4 * @sin(std.math.tau * 90 * @as(f64, @floatFromInt(i)) / rate)));
    for ([_][4]i32{ .{ 0, 0, 0, 0 }, .{ 120, 44, 0, 0 }, .{ 240, -100, 100, 100 }, .{ 360, 20, 45, 70 } }) |c| {
        var r = Reference{ .gain = @exp(@as(f64, @floatFromInt(c[0])) * 0.011512925464970229), .bias = @as(f64, @floatFromInt(c[1])) * 0.008, .edge = @as(f64, @floatFromInt(c[2])) * 0.01, .protect = @as(f64, @floatFromInt(c[3])) * 0.01 };
        try play(&.{ .{ "QUALITY", 0 }, .{ "DRIVE DB", c[0] }, .{ "BIAS", c[1] }, .{ "EDGE", c[2] }, .{ "PROTECT", c[3] } }, s.x, s.y);
        for (s.x, s.y) |x, y| {
            const in: [2]f32 = x;
            const out: [2]f32 = y;
            for (in, out, 0..) |a, b, side| try near(r.tick(&h, side, a), b, 1e-5);
        }
    }
}
test "what is not bent is not touched" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.hiss(s.x, 4, 0.5);
    for ([_]i32{ 0, 1, 2 }, [_]usize{ 63, 71, 75 }) |quality, late| {
        var r = try rig(&.{ .{ "QUALITY", quality }, .{ "MIX", 0 }, .{ "DRIVE DB", 300 } });
        defer r.deinit();
        try std.testing.expectEqual(late, fx.behind(.kiln, r.values[0..fx.params(.kiln).len], rate));
        r.run(s.x, s.y, .{});
        for (s.x[0 .. rate - late], s.y[late..]) |x, y| try expect(@reduce(.And, x == y));
    }
    // A quiet sound runs along the straight part, whatever is lifted in front of the curve.
    for (s.x) |*x| x.* *= both(1e-4);
    for ([_]i32{ -120, 120 }) |focus| {
        try play(&.{ .{ "FOCUS DB", focus }, .{ "BIAS", 40 }, .{ "DRIVE DB", 60 } }, s.x, s.y);
        for (s.x[0 .. rate - 71], s.y[71..]) |x, y| try expect(d.loudest(x - y) < 2e-7);
    }
}
test "the change arrives with the sound at every quality" {
    const s = try t.Sound.init(4000);
    defer s.deinit();
    s.x[1000] = both(1);
    for ([_]i32{ 0, 1, 2 }, [_]usize{ 63, 71, 75 }) |quality, late| {
        try play(&.{ .{ "QUALITY", quality }, .{ "LISTEN", 1 } }, s.x, s.y);
        var at: usize = 0;
        for (s.y, 0..) |y, i| if (d.loudest(y) > d.loudest(s.y[at])) {
            at = i;
        };
        try expect(at == 1000 + late);
        for (1..20) |k| try near(s.y[at - k][0], s.y[at + k][0], 2e-3);
    }
}
test "each quality folds less back" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    // The overtones of 7000 Hz that fold land between its multiples.
    t.sine(s.x, 7000, 0.5);
    var before: f32 = 0;
    for ([_]i32{ 0, 1, 2 }, 0..) |quality, i| {
        try play(&.{ .{ "QUALITY", quality }, .{ "DRIVE DB", 300 } }, s.x, s.y);
        var folded: f32 = 0;
        for ([_]f64{ 1000, 2000, 3000, 4000, 5000, 6000, 8000, 9000, 10000, 11000, 12000, 13000, 15000, 16000, 17000, 18000, 19000 }) |hz| folded = @max(folded, t.tone(s.y[rate / 2 ..], hz, 0));
        const db = d.decibels(folded / t.tone(s.y[rate / 2 ..], 7000, 0));
        errdefer std.debug.print("{d}: {d} dB after {d}\n", .{ quality, db, before });
        try expect(db < ([_]f32{ -20, -33, -55 })[i] and db < before - 4);
        before = db;
    }
}
test "bias brings even overtones, and protection keeps the bass clean" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 1000, 0.25);
    try play(&.{}, s.x, s.y);
    const loud = t.tone(s.y[rate / 2 ..], 1000, 0);
    try expect(t.tone(s.y[rate / 2 ..], 2000, 0) < loud * 1e-4);
    try play(&.{.{ "BIAS", 44 }}, s.x, s.y);
    try near(0.12, t.tone(s.y[rate / 2 ..], 2000, 0) / t.tone(s.y[rate / 2 ..], 1000, 0), 0.005);
    // A bass and a tone above it: the bass moves the tone to both sides.
    t.sine(s.x, 50, 0.5);
    for (s.x, 0..) |*x, i| x.* += both(@floatCast(0.1 * @sin(std.math.tau * 2000 * @as(f64, @floatFromInt(i)) / rate)));
    try play(&.{}, s.x, s.y);
    const open = t.tone(s.y[rate / 2 ..], 2100, 0);
    try play(&.{.{ "PROTECT", 100 }}, s.x, s.y);
    try expect(t.tone(s.y[rate / 2 ..], 2100, 0) < open * 0.55);
}
test "the output is the clean sound and the change" {
    const s = try t.Sound.init(rate / 2);
    defer s.deinit();
    const a = try t.Sound.init(rate / 2);
    defer a.deinit();
    t.hiss(s.x, 6, 0.4);
    var alone: [2]f32 = undefined;
    for ([_]i32{ 0, 1, 2, 3 }) |sides| {
        const more = [_]Setting{ .{ "SIDES", sides }, .{ "MIX", 100 }, .{ "OUT DB", -60 }, .{ "FOCUS DB", 60 } };
        try play(&(more ++ [_]Setting{.{ "LISTEN", 0 }}), s.x, s.y);
        try play(&(more ++ [_]Setting{.{ "LISTEN", 1 }}), s.x, a.x);
        try play(&(more ++ [_]Setting{.{ "LISTEN", 2 }}), s.x, a.y);
        for (s.y, a.x, a.y) |y, change, clean| try expect(d.loudest(y - change - clean) < 1e-6);
        // What is on the left alone is half in the middle and half at the sides, so taken
        // apart it goes half as far along the curve. Nothing of it may come out on the right.
        if (sides <= 1) {
            for (a.y, s.x) |*y, x| y.* = .{ x[0], 0 };
            try play(&(more ++ [_]Setting{.{ "LISTEN", 1 }}), a.y, a.x);
            for (a.x) |c| try expect(@abs(c[1]) < 1e-6);
            alone[@intCast(sides)] = t.power(a.x);
        }
        if (sides >= 2) for (a.x) |c| try expect(@abs(if (sides == 2) c[0] - c[1] else c[0] + c[1]) < 1e-6);
    }
    try expect(alone[1] > 0.005 and alone[1] < 0.8 * alone[0]);
}
test "matched, it is as loud as what came in" {
    const s = try t.Sound.init(rate * 8);
    defer s.deinit();
    t.hiss(s.x, 8, 0.8);
    try play(&.{.{ "DRIVE DB", 240 }}, s.x, s.y);
    const last = rate * 7;
    try expect(t.power(s.y[last..]) < t.power(s.x[last..]) * 0.5);
    try play(&.{ .{ "DRIVE DB", 140 }, .{ "MATCH", 1 } }, s.x, s.y);
    try near(0, d.decibels(t.power(s.y[last..]) / t.power(s.x[last..])), 0.3);
    // It waits in silence, so that the next note is as loud.
    @memset(s.x[rate * 4 .. last], both(0));
    try play(&.{ .{ "DRIVE DB", 140 }, .{ "MATCH", 1 } }, s.x, s.y);
    try near(0, d.decibels(t.power(s.y[last + 480 ..][0..2400]) / t.power(s.x[last + 480 ..][0..2400])), 0.5);
}
test "punch spares a hit, or bends it more" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 500, 0.02);
    for (s.x[rate / 2 ..][0..4800]) |*x| x.* *= both(30);
    var heard: [3]f32 = undefined;
    for (&heard, [_]i32{ -100, 0, 100 }) |*h, punch| {
        try play(&.{ .{ "PUNCH", punch }, .{ "LISTEN", 1 } }, s.x, s.y);
        h.* = t.power(s.y[rate / 2 + 71 ..][0..480]);
    }
    errdefer std.debug.print("{any}\n", .{heard});
    try expect(heard[0] > heard[1] * 1.15 and heard[2] < heard[1] * 0.6);
}
test "silence, broken numbers and every knob at once" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    t.hiss(s.x[0..rate], 2, 4);
    s.x[500] = .{ std.math.nan(f32), 1 };
    s.x[501] = both(std.math.inf(f32));
    s.x[502] = both(1e30);
    for ([_]i32{ 0, 1, 2 }) |quality| {
        var r = try rig(&.{ .{ "QUALITY", quality }, .{ "DRIVE DB", 360 }, .{ "BIAS", 100 }, .{ "EDGE", 100 }, .{ "PROTECT", 100 }, .{ "FOCUS DB", 120 }, .{ "PUNCH", -100 }, .{ "MATCH", 1 }, .{ "SIDES", 1 } });
        defer r.deinit();
        r.run(s.x, s.y, .{ .cv = 1 });
        for (s.y) |y| try expect(d.loudest(y) < 64);
        for (s.y[s.y.len - 4800 ..]) |y| try expect(d.loudest(y) < 1e-4);
    }
}
