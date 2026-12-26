const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Wilds = @import("wilds.zig");
const tests = @import("tests.zig");
const Rig = tests.Rig;
const Hand = tests.Hand;
const Pair = sig.Pair;
const both = sig.both;
const Wing = Wilds.Wing;
const Bits = Wilds.Bits;
const Path = Wilds.Path;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

/// A module on a bench: what goes in is written by hand, and what comes out is kept.
const Bench = struct {
    m: *Module,
    hand: *Hand,
    fn init(kind: Module.Kind, settings: []const struct { []const u8, i32 }) !Bench {
        const b = Bench{ .m = try .create(alloc, kind, 1, rate), .hand = try alloc.create(Hand) };
        b.hand.* = .{};
        b.hand.in.count = @splat(0);
        for (settings) |s| try expect(b.m.setNamed(s[0], s[1]));
        return b;
    }
    fn deinit(b: *const Bench) void {
        b.m.release();
        alloc.destroy(b.hand);
    }
    fn put(b: *const Bench, jack: usize, value: f32) void {
        b.hand.in.count[jack] = 1;
        b.hand.hold(jack, 0, value);
    }
    fn go(b: *const Bench) void {
        b.hand.run(b.m, 1, sig.block);
    }
    fn at(b: *const Bench, jack: usize, i: usize) f32 {
        return b.m.out[jack].at(0, i)[0];
    }
    /// One tick of a clock: low for a block and then high for one.
    fn tick(b: *const Bench, jack: usize) void {
        b.put(jack, 0);
        b.go();
        b.put(jack, 1);
        b.go();
    }
};
/// How loud a frequency is in it.
fn tone(x: []const f32, hz: f32) f32 {
    var sum = [2]f64{ 0, 0 };
    for (x, 0..) |v, i| {
        const a = std.math.tau * hz * @as(f64, @floatFromInt(i)) / rate;
        sum[0] += v * @cos(a);
        sum[1] += v * @sin(a);
    }
    return @floatCast(2 * @sqrt(sum[0] * sum[0] + sum[1] * sum[1]) / @as(f64, @floatFromInt(x.len)));
}

test "each jack of Dragonfly lets through what it is called after, as the panel draws it" {
    const cutoff = 1000;
    var y: [6][9600]f32 = undefined;
    for ([_]f32{ 125, 500, 1000, 2000, 8000 }) |hz| for ([_]f32{ 0, 0.5 }) |reso| {
        var w = Wing{};
        for (0..19200) |i| {
            const x = both(0.01 * @sin(std.math.tau * hz * @as(f32, @floatFromInt(i % rate)) / rate));
            const o = w.tick(x, both(@log2(@as(f32, cutoff))), reso, 1.0 / 6.0, rate);
            if (i >= 9600) for (&y, [_]Pair{ o.low, o.band, o.high, o.notch, o.blend, o.soft }) |*to, v| {
                to[i - 9600] = v[0];
            };
        }
        // The first four are what BLEND shows at its thirds.
        for ([_]f32{ 0, 1.0 / 3.0, 2.0 / 3.0, 1, 1.0 / 6.0 }, y[0..5]) |blend, *heard| {
            const want = Wing.response(blend, reso, @tan(std.math.pi * hz / rate) / @tan(std.math.pi * @as(f32, cutoff) / rate));
            const got = tone(heard, hz) / 0.01;
            errdefer std.debug.print("{d} Hz, reso {d}, blend {d}: {d}, not {d}\n", .{ hz, reso, blend, got, want });
            try near(want, got, 0.02 + 0.03 * want);
        }
    };
    // On the way from one to the next there is no hole.
    for (0..50) |i| {
        const blend = @as(f32, @floatFromInt(i)) / 50 * 2.0 / 3.0;
        for (0..40) |k| {
            const times = @exp2(@as(f32, @floatFromInt(k)) / 10 - 2);
            const low = Wing.response(0, 0, times);
            const high = Wing.response(2.0 / 3.0, 0, times);
            try expect(Wing.response(blend, 0, times) > 0.99 * @min(low, high));
        }
    }
    // Far from the cutoff, four steps take away a hundred times and more.
    try expect(Wing.response(0, 0, 8) < 0.001 and Wing.response(0, 0, 0.1) > 0.95);
    try expect(Wing.response(2.0 / 3.0, 0, 0.125) < 0.001 and Wing.response(2.0 / 3.0, 0, 10) > 0.95);
    try near(1, Wing.response(1.0 / 3.0, 0, 1), 0.01);
    try expect(Wing.response(1, 0, 1) < 0.01);
}
test "Dragonfly sings by itself in tune when RESO is all the way up, and stays in its bounds" {
    for ([_]f32{ 220, 880, 3520 }) |hz| {
        var w = Wing{};
        var y: [24000]f32 = undefined;
        for (0..rate) |_| _ = w.tick(both(0), both(@log2(hz)), 1, 0, rate);
        for (&y) |*v| v.* = w.tick(both(0), both(@log2(hz)), 1, 0, rate).low[0];
        errdefer std.debug.print("{d}: {d}, beside it {d}\n", .{ hz, tone(&y, hz), tone(&y, hz * 1.02) });
        try expect(tone(&y, hz) > 0.15 and tone(&y, hz) < 1 and tone(&y, hz * 1.02) < 0.1 * tone(&y, hz));
    }
    var random = std.Random.DefaultPrng.init(3);
    const dice = random.random();
    var w = Wing{};
    for (0..rate) |i| {
        const loud: f32 = if (i % 9000 < 3000) 30 else 0.5;
        const o = w.tick(both((dice.float(f32) - 0.5) * loud), .{ 20 * dice.float(f32), 20 * dice.float(f32) }, dice.float(f32) * 2, dice.float(f32), rate);
        for ([_]Pair{ o.low, o.soft, o.band, o.high, o.notch, o.blend }) |y| for (@as([2]f32, y)) |v| try expect(@abs(v) < 60);
    }
}
test "Beehive goes through its rows and floors one after the other, and each can have a clock of its own" {
    // Every cell says its own number, as far as there are notes.
    const b = try Bench.init(.beehive, &.{ .{ "SIZE X", 3 }, .{ "SIZE Y", 2 }, .{ "SIZE Z", 2 } });
    defer b.deinit();
    const wants = [_]u32{ 0, 1, 2, 4, 5, 6, 16, 17, 18, 20, 21, 22, 0, 1 };
    for (wants) |want| {
        b.tick(0);
        try equal(want, b.m.state.wilds.shown.load(.monotonic));
        try near(@as(f32, @floatFromInt(b.m.get(Wilds.first_cell + want))) / 12, if (b.at(1, 0) > 0.5) b.at(0, 1) else @as(f32, Wilds.rest) / 12, 0.001);
        // The round is high with its first cell only.
        try equal(want == 0, b.at(3, 1) > 0.5);
    }
    // With a cable for Y, the row only changes with that.
    b.put(3, 1);
    b.go();
    b.put(3, 0);
    b.put(1, 0);
    b.go();
    for ([_]u32{ 0, 1, 2, 0 }) |want| {
        b.tick(0);
        try equal(want, b.m.state.wilds.shown.load(.monotonic));
    }
    b.tick(1);
    try equal(4, b.m.state.wilds.shown.load(.monotonic));
    b.put(0, 0);
    b.go();
    b.put(0, 1);
    b.go();
    try equal(5, b.m.state.wilds.shown.load(.monotonic));
}
test "a cell of Beehive that rests opens no gate and leaves the pitch, and STRAY never leaves the cube" {
    const b = try Bench.init(.beehive, &.{ .{ "SIZE X", 2 }, .{ "SIZE Y", 1 }, .{ "SIZE Z", 1 }, .{ "CELL 1", 7 }, .{ "CELL 2", Wilds.rest } });
    defer b.deinit();
    b.tick(0);
    try expect(b.at(1, 1) == 1);
    try near(7.0 / 12.0, b.at(0, 1), 0.0001);
    b.tick(0);
    try expect(b.at(1, 1) == 0);
    try near(7.0 / 12.0, b.at(0, 1), 0.0001);
    // What is plugged in at Add moves all of it.
    b.put(4, 1);
    b.tick(0);
    try near(19.0 / 12.0, b.at(0, 1), 0.0001);
    try expect(b.m.setNamed("STRAY", 100) and b.m.setNamed("SIZE Y", 3) and b.m.setNamed("SIZE Z", 2));
    var seen: u64 = 0;
    for (0..300) |_| {
        b.tick(0);
        seen |= @as(u64, 1) << @intCast(b.m.state.wilds.shown.load(.monotonic));
    }
    try equal(0x0333_0333, seen);
}
test "Beehive lands on the same cell wherever a song starts" {
    var cell: [2]u32 = undefined;
    for (&cell, [_]f64{ 0, 960 * 3 }) |*c, start| {
        const b = try Bench.init(.beehive, &.{ .{ "SYNC", 3 }, .{ "STRAY", 40 }, .{ "WAY Z", 3 } });
        defer b.deinit();
        const step = 960.0 * 2 / @as(f64, rate);
        var position = start;
        while (position < 960 * 9.25) : (position += step * sig.block) {
            b.hand.in.voices = 1;
            b.m.process(&b.hand.in, &.{ .rate = rate, .tempo = 120, .playing = true, .jump = position == start, .position = position, .increment = step, .frames = sig.block }, 0, sig.block);
        }
        c.* = b.m.state.wilds.shown.load(.monotonic);
    }
    try equal(cell[0], cell[1]);
}
test "the bits of Centipede loop, drift or run through all they can be" {
    for (2..17) |long| {
        var b = Bits{};
        b.begin(@intCast(long), 5, 0);
        const first = b.row;
        // As late as possible is once for every row but the one of zeros.
        var n: u32 = 0;
        while (true) {
            b.step(.feedback, @intCast(long), false, 0, .{ 1, 1 });
            n += 1;
            if (b.row == first) break;
            try expect(n < 70000);
        }
        try equal((@as(u32, 1) << @intCast(long)) - 1, n);
        for (0..long) |_| b.step(.loop, @intCast(long), false, 0, .{ 1, 1 });
        try equal(first, b.row);
        // With every bit turned over, it takes two rounds.
        for (0..long) |_| b.step(.loop, @intCast(long), false, 1, .{ 0, 0 });
        try expect(b.row != first);
        for (0..long) |_| b.step(.loop, @intCast(long), false, 1, .{ 0, 0 });
        try equal(first, b.row);
        try expect(b.value(@intCast(long)) >= 0 and b.value(@intCast(long)) <= 1);
    }
}
test "Centipede hands what comes in from A to D, each some steps later" {
    const b = try Bench.init(.centipede, &.{ .{ "APART", 2 }, .{ "SCALE", 0 } });
    defer b.deinit();
    var given: [24]f32 = undefined;
    for (&given, 0..) |*g, i| {
        g.* = @sin(@as(f32, @floatFromInt(i * i)));
        b.put(0, g.*);
        b.tick(1);
        // Between two steps it does not listen.
        b.put(0, 9);
        b.go();
        if (i >= 6) for (0..4) |k| try near(given[i - 2 * k], b.at(k, 5), 0.0001);
    }
    // By a scale, and without a cable from its own bits.
    try expect(b.m.setNamed("SCALE", 2) and b.m.setNamed("CHANGE", 0) and b.m.setNamed("LONG", 5));
    b.hand.in.count[0] = 0;
    var first: [5]f32 = undefined;
    for (0..20) |i| {
        b.tick(1);
        const half = b.at(0, 5) * 12;
        try near(@round(half), half, 0.001);
        try expect(half >= 0 and half <= 24);
        const note: u4 = @intCast(@mod(@as(i32, @intFromFloat(@round(half))), 12));
        try expect(@as(u12, 0b101010110101) >> note & 1 != 0);
        if (i < 5) first[i] = half else try near(first[i % 5], half, 0.001);
    }
}
test "the row of Centipede is found for any step without going there" {
    for ([_]Wilds.Rule{ .loop, .dice, .feedback }) |rule| for ([_]u5{ 5, 8, 16 }) |long| for ([_]f32{ 0, 0.01, 0.08, 0.5, 0.9, 1 }) |change| for (0..2) |voice| {
        var b = Bits.after(rule, long, 7, voice, false, change, 0);
        for (1..5000) |n| {
            b.go(rule, long, 7, voice, false, change, n);
            if (n % 331 != 0 and n % 1024 > 1) continue;
            errdefer std.debug.print("{t}, {d} bits, change {d}, step {d}\n", .{ rule, long, change, n });
            try equal(b.row, Bits.after(rule, long, 7, voice, false, change, n).row);
        }
    };
    // Without a change, the row of FEEDBACK runs on over the place where it is set right.
    var b = Bits{};
    b.begin(11, 3, 0);
    for (1..3000) |n| {
        b.step(.feedback, 11, false, 0, .{ 1, 1 });
        if (n % 500 == 0) try equal(b.row, Bits.after(.feedback, 11, 3, 0, false, 0, n).row);
    }
    // And one that changes a little does so about as often as it says.
    b = Bits.after(.loop, 8, 1, 0, false, 0.1, 0);
    var turned: f32 = 0;
    for (1..4000) |n| {
        const last = b.row >> 7 & 1;
        b.go(.loop, 8, 1, 0, false, 0.1, n);
        turned += @floatFromInt(@intFromBool(b.row & 1 != last));
    }
    try near(400, turned, 60);
}
test "Centipede plays the same at the same place of a song, wherever it starts" {
    var heard: [2][4]f32 = undefined;
    // So far in that a loop of seven has gone round for more than a thousand steps.
    for (&heard, [_]f64{ 0, 960 * 300.5 }) |*h, start| {
        const b = try Bench.init(.centipede, &.{ .{ "CHANGE", 5 }, .{ "APART", 3 }, .{ "LONG", 7 } });
        defer b.deinit();
        const step = 960.0 * 20 / @as(f64, rate);
        var position = start;
        while (position < 960 * 303.1) : (position += step * sig.block) {
            b.hand.in.voices = 1;
            b.m.process(&b.hand.in, &.{ .rate = rate, .tempo = 1200, .playing = true, .jump = position == start, .position = position, .increment = step, .frames = sig.block }, 0, sig.block);
        }
        for (h, 0..) |*v, k| v.* = b.at(k, 0);
    }
    try equal(heard[0], heard[1]);
}
test "Centipede knows all four of its values when a song starts in the middle" {
    var heard: [2][4]f32 = undefined;
    for (&heard, [_]f64{ 0, 960 * 25 }) |*h, start| {
        const b = try Bench.init(.centipede, &.{ .{ "APART", 6 }, .{ "SCALE", 0 } });
        defer b.deinit();
        const step = 960.0 * 20 / @as(f64, rate);
        var position = start;
        while (position < 960 * 25.2) : (position += step * sig.block) {
            b.hand.in.voices = 1;
            b.m.process(&b.hand.in, &.{ .rate = rate, .tempo = 1200, .playing = true, .jump = position == start, .position = position, .increment = step, .frames = sig.block }, 0, sig.block);
        }
        for (h, 0..) |*v, k| v.* = b.at(k, 0);
    }
    try equal(heard[0], heard[1]);
    try expect(heard[0][0] != heard[0][1] or heard[0][1] != heard[0][2]);
}
test "the clocks for the rows of Beehive go on while its reset is held" {
    const b = try Bench.init(.beehive, &.{});
    defer b.deinit();
    b.put(3, 1);
    b.put(1, 0);
    b.tick(0);
    for ([_]u32{ 4, 8 }) |want| {
        b.tick(1);
        try equal(want, b.m.state.wilds.shown.load(.monotonic));
    }
}
test "Switchback glides when its level is turned while it waits, and ends its longest stretch in time" {
    const b = try Bench.init(.switchback, &.{ .{ "STAGES", 1 }, .{ "HOLD AT", 1 }, .{ "MS 1", 1 } });
    defer b.deinit();
    b.put(0, 1);
    for (0..50) |_| b.go();
    try near(1, b.at(0, 5), 0.0001);
    try expect(b.m.setNamed("LEVEL 1", 20));
    var was = b.at(0, sig.block - 1);
    for (0..400) |_| {
        b.go();
        for (0..sig.block) |i| {
            try expect(@abs(b.at(0, i) - was) < 0.15);
            was = b.at(0, i);
        }
    }
    try near(0.2, was, 0.001);
    // Twenty seconds, sixteen times as slow.
    const plan = Path.Plan{ .many = 1, .hold = 0, .loop = .off, .to = 1, .levels = @splat(1), .times = @splat(20), .curves = @splat(0) };
    var p = Path{};
    var n: usize = 0;
    while (!p.next(&plan, true, 16, 8000)) : (n += 1) try expect(n < 2_600_000);
    try near(2_560_000, @as(f32, @floatFromInt(n)), 100);
}
test "Switchback goes up and down through its stretches, waits for the key, and goes on when it is let go" {
    const plan = Path.Plan{ .many = 4, .hold = 2, .loop = .off, .to = 1, .levels = .{ 1, 0.5, -0.5, 0, 0, 0 }, .times = .{ 0.01, 0.02, 0.01, 0.03, 1, 1 }, .curves = @splat(0) };
    var p = Path{};
    // It says nothing before a key.
    for (0..1000) |_| try expect(!p.next(&plan, false, 1, rate) and p.value == 0);
    var y: [rate]f32 = undefined;
    var ends: usize = 0;
    for (&y, 0..) |*v, i| {
        ends += @intFromBool(p.next(&plan, i < rate / 2, 1, rate));
        v.* = p.value;
    }
    try near(0.5, y[239], 0.01);
    try near(1, y[480], 0.01);
    try near(0.5, y[480 + 960], 0.01);
    try equal(0.5, y[rate / 2 - 1]);
    try near(-0.5, y[rate / 2 + 480], 0.01);
    try equal(0, y[rate - 1]);
    try equal(1, ends);
    // Nowhere does it jump.
    for (y[1..], y[0 .. rate - 1]) |a, b| try expect(@abs(a - b) < 0.005);
    // A short key goes straight to what comes after the wait, from where it is.
    for (0..100) |_| _ = p.next(&plan, true, 1, rate);
    const high = p.value;
    _ = p.next(&plan, false, 1, rate);
    try equal(2, p.stage.?);
    try near(high, p.value, 0.01);
    // Without a wait the length of the key does not matter.
    var free = plan;
    free.hold = 0;
    p = .{};
    _ = p.next(&free, true, 1, rate);
    var long: usize = 1;
    while (p.stage != null) : (long += 1) _ = p.next(&free, false, 1, rate);
    try near(0.07 * rate, @as(f32, @floatFromInt(long)), 6);
}
test "Switchback goes round for as long as it is told to, and its curves meet at both ends" {
    var plan = Path.Plan{ .many = 3, .hold = 2, .loop = .held, .to = 1, .levels = .{ 1, 0, 0, 0, 0, 0 }, .times = @splat(0.01), .curves = @splat(0.6) };
    var p = Path{};
    var tops: usize = 0;
    for (0..rate) |i| {
        const before = p.stage;
        _ = p.next(&plan, i < rate / 2, 1, rate);
        tops += @intFromBool(before == 0 and p.stage == 1);
    }
    try expect(tops >= 24 and tops <= 26);
    try equal(null, p.stage);
    // Always needs no key at all, and twice as fast is twice as often.
    plan.loop = .always;
    for ([_]f32{ 1, 0.5 }, [_]f32{ 33.3, 66.6 }) |faster, want| {
        p = .{};
        tops = 0;
        for (0..rate) |_| {
            const before = p.stage;
            _ = p.next(&plan, false, faster, rate);
            tops += @intFromBool(before == 0 and p.stage == 1);
        }
        try near(want, @as(f32, @floatFromInt(tops)), 1.5);
    }
    for ([_]f32{ -1, -0.3, 0, 0.004, 0.5, 1 }) |c| {
        try near(0, Wilds.bend(c, 0), 0.0001);
        try near(1, Wilds.bend(c, 1), 0.0001);
        for (0..50) |i| try expect(Wilds.bend(c, @as(f32, @floatFromInt(i + 1)) / 50) > Wilds.bend(c, @as(f32, @floatFromInt(i)) / 50));
    }
    // Up is quick at first.
    try expect(Wilds.bend(0.5, 0.5) > 0.7 and Wilds.bend(-0.5, 0.5) < 0.3);
}
test "Crossroads opens one way after the other, and BLEND lets two of them sound as loud as one" {
    const b = try Bench.init(.crossroads, &.{.{ "WAYS", 3 }});
    defer b.deinit();
    for (0..4) |k| b.put(k, @as(f32, @floatFromInt(k + 1)) / 10);
    b.go();
    try near(0.1, b.at(0, 5), 0.0001);
    for ([_]usize{ 0, 1, 2, 0, 1 }) |want| {
        b.tick(4);
        for (0..20) |_| b.go();
        try near(@as(f32, @floatFromInt(want + 1)) / 10, b.at(0, 5), 0.0001);
        // The first sound goes out at the jack of the same way.
        for (0..4) |k| try near(if (k == want) @as(f32, 0.1) else 0, b.at(1 + k, 5), 0.0001);
    }
    // Whichever way it walks, the first is open until something moves it.
    for (1..4) |way| {
        const e = try Bench.init(.crossroads, &.{.{ "WALK", @intCast(way) }});
        defer e.deinit();
        for (0..4) |k| e.put(k, @as(f32, @floatFromInt(k + 1)) / 10);
        for (0..20) |_| e.go();
        try near(0.1, e.at(0, 5), 0.0001);
    }
    // Between the first two.
    const c = try Bench.init(.crossroads, &.{ .{ "BLEND", 100 }, .{ "WAYS", 2 }, .{ "PLACE", 50 }, .{ "SENDS", 1 } });
    defer c.deinit();
    c.put(0, 0.3);
    c.put(1, 0);
    for (0..50) |_| c.go();
    try near(0.3 * @sqrt(0.5), c.at(0, 5), 0.001);
    // What is heard is sent on, and shared out again.
    try near(0.15, c.at(1, 5), 0.001);
    try near(0.15, c.at(2, 5), 0.001);
    c.put(5, 0.5);
    for (0..50) |_| c.go();
    try near(0, c.at(0, 5), 0.001);
}
test "the wilds stay finite in a rack at any setting, and switched between two they do not click" {
    var r = Rig.init(rate);
    defer r.deinit();
    var random = std.Random.DefaultPrng.init(12);
    const dice = random.random();
    const out = try r.patch.add(.out);
    const lfo = try r.patch.add(.lfo);
    lfo.set(2, 700);
    const noise = try r.patch.add(.noise);
    var buf: [4800]Pair = undefined;
    r.engine.playing.store(true, .release);
    for (std.enums.values(Wilds.Kind)) |k| for (0..12) |_| {
        const m = try r.patch.add(std.meta.stringToEnum(Module.Kind, @tagName(k)).?);
        for (m.about.params, 0..) |p, i| m.set(i, dice.intRangeAtMost(i32, p.min, p.max));
        for (m.about.in, 0..) |j, i| if (dice.boolean()) try r.patch.connect(if (j.type == .audio) noise else lfo, 0, m, @intCast(i));
        const jack = dice.uintLessThan(u8, @intCast(m.about.out.len));
        try r.patch.connect(m, jack, out, 0);
        try r.engine.publish(&r.patch);
        r.engine.render(&buf);
        for (buf) |x| for (@as([2]f32, x)) |v| try expect(std.math.isFinite(v));
        for (m.out[0..m.about.out.len]) |*o| for (0..o.count()) |v| for (0..sig.block) |i| try expect(@abs(o.at(v, i)[0]) < 200);
        r.patch.remove(m.id);
    };
}
test "every jack of a module that runs once per voice has all the voices" {
    const hand = try alloc.create(Hand);
    defer alloc.destroy(hand);
    hand.* = .{};
    for (std.enums.values(Module.Kind)) |kind| if (Module.poly(kind)) {
        const m = try Module.create(alloc, kind, 1, rate);
        defer m.release();
        hand.in.count = @splat(0);
        errdefer std.debug.print("{t}\n", .{kind});
        for (0..4) |_| hand.run(m, 3, sig.block);
        for (m.out[0..m.about.out.len]) |*o| try equal(3, o.count());
    };
    // Three keys at the third jack of a mixer for voltages.
    const m = try Module.create(alloc, .estuary, 1, rate);
    defer m.release();
    hand.in.count[2] = 3;
    for (0..3) |v| hand.hold(2, v, @floatFromInt(v + 1));
    for (0..100) |_| hand.run(m, 3, sig.block);
    for (0..3) |v| try near(@as(f32, @floatFromInt(v + 1)), m.out[2].at(v, 9)[0], 0.001);
}
