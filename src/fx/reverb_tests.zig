//! What each of the reverbs claims to do, measured.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const tests = @import("tests.zig");
const Rig = tests.Rig;
const Sound = tests.Sound;
const hiss = tests.hiss;
const power = tests.power;
const Pair = d.Pair;
const both = d.both;
const Basin = fx.Basin;
const Lake = fx.Lake;
const Fossil = fx.Fossil;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqRel;
const alloc = std.testing.allocator;
const rate = 48000;

/// How loud a part of a sound is after a filter, taken twice.
fn heard(x: []const Pair, kind: d.Svf.Kind, hz: f32, q: f32, from: f32, long: f32) f32 {
    const setup = d.Svf.Setup.init(kind, hz, q, 0, rate);
    var one = d.Svf{};
    var two = d.Svf{};
    var sum: f64 = 0;
    const a: usize = @intFromFloat(from * rate);
    const b: usize = a + @as(usize, @intFromFloat(long * rate));
    for (x[0..b], 0..) |v, i| {
        const y = two.tick(&setup, one.tick(&setup, v));
        if (i >= a) sum += @reduce(.Add, y * y);
    }
    return @floatCast(sum / @as(f64, @floatFromInt(b - a)));
}
/// The seconds in which a tail falls by 60 dB, from two stretches of it.
fn lasting(x: []const Pair, kind: d.Svf.Kind, hz: f32, q: f32, early: f32, late: f32) f32 {
    const a = heard(x, kind, hz, q, early, 0.3);
    const b = heard(x, kind, hz, q, late, 0.3);
    return 60 * (late - early) / (10 * std.math.log10(a / b));
}
/// A short burst of noise, and silence after it.
fn burst(x: []Pair) void {
    @memset(x, both(0));
    hiss(x[0..2400], 11, 0.5);
}
fn set(r: *Rig, pairs: []const struct { []const u8, i32 }) void {
    for (pairs) |p| r.set(p[0], p[1]);
}

test "Great Basin lets the bass, the middle and the treble last as long as they are told" {
    const s = try Sound.init(rate * 3);
    defer s.deinit();
    burst(s.x);
    var a = try Rig.init(.great_basin);
    defer a.deinit();
    set(&a, &.{ .{ "MIX", 100 }, .{ "LOW S", 400 }, .{ "MID S", 200 }, .{ "HIGH S", 70 }, .{ "LOW HZ", 300 }, .{ "HIGH HZ", 3000 }, .{ "MOD", 0 }, .{ "EARLY", 0 }, .{ "LOW CUT", 20 } });
    const values = a.values[0..fx.params(.great_basin).len];
    // What the filters are worked out to do at the ends and in the middle.
    try near(4, Basin.lasts(values, 30, rate), 0.1);
    try near(2, Basin.lasts(values, 950, rate), 0.15);
    try near(0.7, Basin.lasts(values, 18000, rate), 0.15);
    a.run(s.x, s.y, .{});
    try near(Basin.lasts(values, 60, rate), lasting(s.y, .low, 80, 0.7, 0.5, 2), 0.2);
    try near(Basin.lasts(values, 950, rate), lasting(s.y, .band, 950, 2, 0.4, 1.4), 0.2);
    try near(Basin.lasts(values, 12000, rate), lasting(s.y, .high, 10000, 0.7, 0.2, 0.7), 0.25);
}

test "a long Great Basin does not grow, however its bands are set, and a frozen one holds" {
    const s = try Sound.init(rate * 9);
    defer s.deinit();
    burst(s.x);
    // Also where a short band lies between two long ones.
    for ([_][5]i32{ .{ 6000, 10, 6000, 1000, 1000 }, .{ 6000, 6000, 6000, 250, 4000 }, .{ 10, 6000, 10, 1000, 1000 }, .{ 6000, 5000, 6000, 50, 16000 } }) |c| {
        var a = try Rig.init(.great_basin);
        defer a.deinit();
        set(&a, &.{ .{ "MIX", 100 }, .{ "LOW S", c[0] }, .{ "MID S", c[1] }, .{ "HIGH S", c[2] }, .{ "LOW HZ", c[3] }, .{ "HIGH HZ", c[4] } });
        a.run(s.x, s.y, .{});
        try expect(power(s.y[rate * 8 ..]) < power(s.y[rate .. rate * 2]) * 1.02);
    }
    for (0..2) |matrix| {
        var a = try Rig.init(.great_basin);
        defer a.deinit();
        set(&a, &.{ .{ "MIX", 100 }, .{ "EARLY", 0 }, .{ "MATRIX", @intCast(matrix) } });
        hiss(s.x[0..rate], 3, 0.4);
        @memset(s.x[rate..], both(0));
        a.run(s.x[0..rate], s.y[0..rate], .{});
        a.set("FREEZE", 1);
        a.run(s.x[rate..], s.y[rate..], .{});
        try near(power(s.y[rate * 2 .. rate * 3]), power(s.y[rate * 8 ..]), 0.08);
        try expect(power(s.y[rate * 8 ..]) > 0.01);
    }
}

test "the first echoes of Great Basin come from the walls of its room" {
    const Room = Basin.Room;
    const small = Basin.Early.of(Room{ .wide = 4, .deep = 5, .high = 2.5, .wall = 0 });
    const large = Basin.Early.of(Room{ .wide = 16, .deep = 20, .high = 10, .wall = 0 });
    const soft = Basin.Early.of(Room{ .wide = 4, .deep = 5, .high = 2.5, .wall = 6 });
    try equal(24, Basin.images.len);
    for (0..2) |side| for (0..Basin.images.len) |i| {
        // A room four times as large takes about four times as long.
        try expect(small.seconds[side][i] > 0 and large.seconds[side][i] > 0);
        try expect(soft.gain[side][i] < small.gain[side][i] * 0.5);
        try expect(small.gain[side][i] > 0 and small.gain[side][i] < 1.2);
    };
    var sums: [2]f32 = @splat(0);
    for (small.seconds[0], large.seconds[0]) |a, b| {
        sums[0] += a;
        sums[1] += b;
    }
    try expect(sums[1] > sums[0] * 2.5);
    // The two microphones do not hear the same.
    try expect(!std.meta.eql(small.seconds[0], small.seconds[1]));
}

test "Cistern fades in the time it says, and its old converters lose the top" {
    const s = try Sound.init(rate * 3);
    defer s.deinit();
    burst(s.x);
    var top: [3]f32 = undefined;
    for (0..3) |era| {
        var a = try Rig.init(.cistern);
        defer a.deinit();
        set(&a, &.{ .{ "MIX", 100 }, .{ "DECAY S", 20 }, .{ "DAMP HZ", 20000 }, .{ "BANDW HZ", 20000 }, .{ "MOD", 0 }, .{ "ERA", @intCast(era) } });
        a.run(s.x, s.y, .{});
        try near(2, lasting(s.y, .band, 600, 0.5, 0.4, 1.4), 0.25);
        top[era] = heard(s.y, .high, 15000, 0.7, 0.1, 0.5) / heard(s.y, .band, 1000, 0.5, 0.1, 0.5);
    }
    try expect(top[1] < top[0] * 0.2);
    try expect(top[2] < top[0] * 0.03);
    var a = try Rig.init(.cistern);
    defer a.deinit();
    set(&a, &.{ .{ "MIX", 100 }, .{ "MOD", 0 } });
    a.run(s.x[0..rate], s.y[0..rate], .{});
    a.set("FREEZE", 1);
    a.run(s.x, s.y, .{});
    try expect(power(s.y[rate * 2 ..]) > power(s.y[0..rate]) * 0.8);
}

test "the modes of Frozen Lake are those of a thin steel sheet" {
    const sheet = Lake.Sheet{};
    // A sheet of 1 by 2 meters and half a millimeter thick.
    try near(1.50, sheet.frequency(1, 1), 0.01);
    try near(5.10, sheet.frequency(2, 1), 0.01);
    try near(2.40, sheet.frequency(1, 2), 0.01);
    try near(149.96, sheet.frequency(10, 10), 0.01);
    try near(599.83, sheet.frequency(20, 20), 0.01);
    var modes: [2048]Lake.Mode = undefined;
    for ([_]usize{ 512, 2048 }) |count| {
        const many = Lake.pick(sheet, count, 12000, &modes);
        try expect(many > count * 9 / 10 and many <= count);
        var stands: f32 = 0;
        var whole: usize = 0;
        for (modes[0..many]) |m| {
            try expect(m.hz >= 25 and m.hz <= 12000);
            try near(sheet.frequency(m.m, m.n), m.hz, 0.0001);
            stands += m.many;
            whole += @intFromBool(m.many == 1 and m.hz < 100);
        }
        // Each low mode is there once.
        var real: usize = 0;
        for (1..20) |m| for (1..40) |k| {
            const hz = sheet.frequency(@intCast(m), @intCast(k));
            real += @intFromBool(hz >= 25 and hz < 100);
        };
        if (count == 2048) try expect(whole >= real * 9 / 10 and whole <= real);
        // Together they stand for all of the real sheet's, 1.3 in each Hz.
        try near(1.309 * 12000, stands, 0.12);
    }
}

test "Frozen Lake rings as long as it says, and its pickups hear different modes" {
    const s = try Sound.init(rate * 3);
    defer s.deinit();
    burst(s.x);
    var a = try Rig.init(.frozen_lake);
    defer a.deinit();
    set(&a, &.{ .{ "MIX", 100 }, .{ "DECAY S", 20 }, .{ "DAMP HZ", 16000 } });
    a.run(s.x, s.y, .{});
    try near(2, lasting(s.y, .band, 400, 1, 0.3, 1.3), 0.2);
    // The treble is damped sooner.
    try expect(lasting(s.y, .band, 8000, 1, 0.1, 0.6) < 1.7);
    const first = try alloc.dupe(Pair, s.y);
    defer alloc.free(first);
    var b = try Rig.init(.frozen_lake);
    defer b.deinit();
    set(&b, &.{ .{ "MIX", 100 }, .{ "DECAY S", 20 }, .{ "DAMP HZ", 16000 }, .{ "PICK X", 30 }, .{ "METAL", 2 }, .{ "MODES", 2 } });
    b.run(s.x, s.y, .{});
    var apart: f64 = 0;
    for (first, s.y) |x, y| apart += @reduce(.Add, (x - y) * (x - y));
    try expect(apart > 0.1);
}

test "in Hot Spring the low notes come back before the high ones" {
    const s = try Sound.init(rate / 4);
    defer s.deinit();
    s.x[0] = both(1);
    var a = try Rig.init(.hot_spring);
    defer a.deinit();
    set(&a, &.{ .{ "MIX", 100 }, .{ "WOBBLE", 0 }, .{ "DRIVE", 0 }, .{ "TONE HZ", 8000 }, .{ "LOW CUT", 20 } });
    a.run(s.x, s.y, .{});
    // The middle of the energy of the first echo, in two bands.
    var middle: [2]f32 = undefined;
    for (&middle, [2]f32{ 500, 3500 }) |*t, hz| {
        const setup = d.Svf.Setup.init(.band, hz, 4, 0, rate);
        var one = d.Svf{};
        var two = d.Svf{};
        var sum: f64 = 0;
        var weighed: f64 = 0;
        for (s.y[0 .. rate * 115 / 1000], 0..) |v, i| {
            const y = two.tick(&setup, one.tick(&setup, v));
            const e: f64 = @reduce(.Add, y * y);
            sum += e;
            weighed += e * @as(f64, @floatFromInt(i));
        }
        t.* = @floatCast(weighed / sum / rate);
    }
    try expect(middle[1] - middle[0] > 0.012);
}

test "a pulse kicks Hot Spring, which rings by itself" {
    const s = try Sound.init(rate);
    defer s.deinit();
    var a = try Rig.init(.hot_spring);
    defer a.deinit();
    a.set("MIX", 100);
    a.run(s.x, s.y, .{ .cv = 0 });
    try equal(0, power(s.y));
    a.run(s.x, s.y, .{ .cv = 1 });
    try expect(power(s.y[0 .. rate / 2]) > 0.005);
    // One blow for one pulse, though the signal stays up.
    try expect(power(s.y[rate * 3 / 4 ..]) < power(s.y[0 .. rate / 4]) * 0.3);
}

/// A rig with Fossil, playing a response of its own.
fn fossil(sound: []const Pair, at: u32) !Rig {
    var a = try Rig.init(.fossil);
    errdefer a.deinit();
    set(&a, &.{ .{ "MIX", 100 }, .{ "SPACE", Fossil.own }, .{ "LOW CUT", 20 } });
    a.fx.fossil.state.load(try .init(alloc, "Test", at, sound));
    return a;
}

test "Fossil gives what a plain convolution gives, and nothing of it comes late" {
    const frames = 9000;
    const sound = try alloc.alloc(Pair, frames);
    defer alloc.free(sound);
    hiss(sound, 21, 0.9);
    for (sound, 0..) |*x, i| x.* *= both(@exp(-@as(f32, @floatFromInt(i)) / 2000));
    const s = try Sound.init(20000);
    defer s.deinit();
    hiss(s.x[300..6000], 9, 0.3);
    var a = try fossil(sound, rate);
    defer a.deinit();
    a.run(s.x, s.y, .{ .block = 37 });
    // The same by hand, through the low cut and then every frame of the response.
    const state = &a.fx.fossil.state;
    const shape = state.kernels[state.active].shape;
    const response = try alloc.alloc(Pair, frames);
    defer alloc.free(response);
    for (response, 0..) |*y, i| y.* = shape.at(state.latest, i, rate);
    const cut = d.Svf.Setup.init(.high, 20, std.math.sqrt1_2, 0, rate);
    var filter = d.Svf{};
    const x = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(x);
    for (x, s.x) |*y, v| y.* = filter.tick(&cut, v);
    var worst: f32 = 0;
    var loudest: f32 = 0;
    for (300..s.x.len) |n| {
        var sum: Pair = both(0);
        for (response[0..@min(frames, n + 1)], 0..) |h, k| sum += h * x[n - k];
        worst = @max(worst, d.loudest(sum - s.y[n]));
        loudest = @max(loudest, d.loudest(sum));
    }
    try expect(loudest > 0.05);
    try expect(worst < loudest * 0.001);
    // The first frame that sounds is the first frame that went in.
    try expect(d.loudest(s.y[299]) == 0 and d.loudest(s.y[300]) > 0);
}

test "what Fossil plays after a change is what it would have played all along" {
    const s = try Sound.init(rate * 2);
    defer s.deinit();
    hiss(s.x, 4, 0.3);
    var a = try Rig.init(.fossil);
    defer a.deinit();
    set(&a, &.{ .{ "MIX", 100 }, .{ "SPACE", 0 } });
    a.run(s.x[0..rate], s.y[0..rate], .{});
    a.set("SPACE", 1);
    a.set("LENGTH", 80);
    a.run(s.x[rate..], s.y[rate..], .{});
    var b = try Rig.init(.fossil);
    defer b.deinit();
    set(&b, &.{ .{ "MIX", 100 }, .{ "SPACE", 1 }, .{ "LENGTH", 80 } });
    const all = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(all);
    b.run(s.x, all, .{});
    var worst: f32 = 0;
    for (s.y[rate * 3 / 2 ..], all[rate * 3 / 2 ..]) |x, y| worst = @max(worst, d.loudest(x - y));
    try expect(worst < 0.0005);
    try expect(power(all[rate..]) > 0.05);
    // The change itself does not jump further than the sound does.
    var step: [2]f32 = @splat(0);
    for (1..s.y.len) |i| {
        const which: usize = @intFromBool(i > rate and i < rate + rate / 8);
        step[which] = @max(step[which], d.loudest(s.y[i] - s.y[i - 1]));
    }
    try expect(step[1] < step[0] * 1.3);
}

test "the spaces of Fossil ring for their own time, and can be cut, stretched and turned round" {
    const s = try Sound.init(rate * 3);
    defer s.deinit();
    s.x[0] = both(1);
    var late: [2]f32 = undefined;
    for (&late, [_]i32{ 0, 3 }) |*x, space| {
        var a = try Rig.init(.fossil);
        defer a.deinit();
        set(&a, &.{ .{ "MIX", 100 }, .{ "SPACE", space } });
        a.run(s.x, s.y, .{});
        x.* = power(s.y[rate * 2 ..]);
    }
    try equal(0, late[0]);
    try expect(late[1] > 0.00001);
    const at = struct {
        fn of(shape: Fossil.Shape, out: []f32) void {
            Fossil.outline(shape, null, rate, out);
        }
    };
    var plain: [60]f32 = undefined;
    var turned: [60]f32 = undefined;
    var cut: [60]f32 = undefined;
    at.of(.{}, &plain);
    at.of(.{ .reverse = true }, &turned);
    at.of(.{ .length = 40 }, &cut);
    try expect(plain[5] > plain[50] * 4);
    try expect(turned[50] > turned[5] * 4);
    try expect(plain[40] > 0 and cut[40] == 0);
    const half = Fossil.Shape{ .stretch = 50 };
    try equal((Fossil.Shape{}).frames(null, rate)[0] / 2, half.frames(null, rate)[0]);
}

test "the reverbs take any sample rate, with every setting at either end" {
    var random = std.Random.DefaultPrng.init(12);
    const r = random.random();
    const s = try Sound.init(24000);
    defer s.deinit();
    hiss(s.x, 8, 0.6);
    for ([_]f32{ 8000, 22050, 96000, 192000 }) |hz| for ([_]fx.Kind{ .great_basin, .cistern, .frozen_lake, .hot_spring, .fossil }) |kind| for (0..6) |round| {
        var a = Rig{ .kind = kind, .fx = try fx.create(alloc, kind, hz), .clock = .{ .rate = hz } };
        defer a.deinit();
        for (fx.params(kind), 0..) |p, i| a.values[i] = @floatFromInt(switch (round) {
            0 => p.min,
            1 => p.max,
            else => if (r.boolean()) p.min else p.max,
        });
        a.run(s.x, s.y, .{ .cv = if (round % 2 == 0) 1 else -1 });
        for (s.y) |y| {
            errdefer std.debug.print("{t} at {d}, round {d}\n", .{ kind, hz, round });
            try expect(d.loudest(y) <= 64);
        }
    };
}

test "Rev independent surfaces, resonance, pre-delay, dry bypass and tail" {
    const s = try Sound.init(rate * 2);
    defer s.deinit();
    s.x[0] = both(0.8);
    const original = try alloc.alloc(Pair, s.y.len);
    defer alloc.free(original);
    for (0..6) |version| {
        var a = try Rig.init(.rev);
        defer a.deinit();
        set(&a, &.{ .{ "MIX", 100 }, .{ "PRE MS", 50 }, .{ "WALLS", 7 }, .{ "FLOOR", 2 }, .{ "CEILING", 3 }, .{ "RESONANCE", 100 } });
        switch (version) {
            1 => a.set("WALLS", 6),
            2 => a.set("FLOOR", 6),
            3 => a.set("CEILING", 6),
            4 => a.set("RESONANCE", 0),
            5 => a.set("MIX", 0),
            else => {},
        }
        a.run(s.x, s.y, .{});
        if (version == 5) {
            try expect(std.mem.eql(u8, std.mem.sliceAsBytes(s.x), std.mem.sliceAsBytes(s.y)));
            continue;
        }
        var late: f64 = 0;
        var difference: f64 = 0;
        for (s.y, 0..) |v, i| {
            try expect(std.math.isFinite(v[0]) and std.math.isFinite(v[1]));
            if (i < 2399) try equal(both(0), v);
            if (i > rate / 4) late += @reduce(.Add, v * v);
            if (version == 0) original[i] = v else difference += @reduce(.Add, (v - original[i]) * (v - original[i]));
        }
        try expect(late > 1e-12);
        if (version != 0) try expect(difference > 1e-7);
    }
}
