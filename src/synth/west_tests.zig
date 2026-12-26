const std = @import("std");
const m = @import("math.zig");
const fold = @import("fold.zig");
const Complex = @import("complex.zig");
const Sub = @import("sub.zig");
const Lpg = @import("lpg.zig");
const Slope = @import("slope.zig");
const Uncertainty = @import("uncertainty.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

/// How much of the sound stands at this many cycles per second.
fn at(x: []const f32, hz: f32) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    var window_sum: f64 = 0;
    for (x, 0..) |v, i| {
        const way = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(x.len));
        const window = 0.5 - 0.5 * @cos(std.math.tau * way);
        const turn = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
        re += window * v * @cos(turn);
        im += window * v * @sin(turn);
        window_sum += window;
    }
    return @floatCast(2 * std.math.hypot(re, im) / window_sum);
}
fn loudest(x: []const f32) f32 {
    var top: f32 = 0;
    for (x) |v| top = @max(top, @abs(v));
    return top;
}

test "the parallel folder works as the five cells of the schematic do" {
    var f = fold.Folder{};
    // Standing at 2 volts, the first and the fourth cell are past their
    // thresholds of 0.6 and 1.8 volts.
    const x: f32 = @floatCast((2.0 / (0.6 + 9.4 * 0.5)));
    _ = f.tick(.parallel, x, 0.5, 0);
    const volts = 10.0 - 12.0 * (100.0 / 120.0) * 1.4 + 17.647 * 0.5743 * 0.2;
    try near(volts / 4.2, f.tick(.parallel, x, 0.5, 0), 0.001);
    // At no amount the shape stays.
    var clean = fold.Folder{};
    var k: u32 = 0;
    var before: f32 = 0;
    while (k < 100) : (k += 1) {
        const in = @sin(std.math.tau * @as(f32, @floatFromInt(k)) / 100);
        const out = clean.tick(.parallel, in, 0, 0);
        const half = (in + before) / 2;
        try near(half * 3.0 / 4.2, out, 0.002);
        before = in;
    }
}
test "folding adds overtones, stays in bounds, and aliases less than folding each sample" {
    fold.prepare();
    var out: [9600]f32 = undefined;
    var naive: [9600]f32 = undefined;
    for (std.enums.values(fold.Model)) |model| {
        errdefer std.debug.print("{t}\n", .{model});
        var bright: [2]f32 = undefined;
        for (&bright, [_]f32{ 0.02, 0.8 }) |*b, amount| {
            var f = fold.Folder{};
            for (&out, 0..) |*y, i| y.* = f.tick(model, @sin(std.math.tau * 500 * @as(f32, @floatFromInt(i)) / rate), amount, 0);
            b.* = 0;
            for (2..20) |h| b.* += at(&out, 500 * @as(f32, @floatFromInt(h)));
            try expect(loudest(&out) <= 1.01);
        }
        try expect(bright[1] > bright[0] + 0.1);
    }
    // A high note, folded hard. What comes back from above half the rate lands
    // between the harmonics.
    var f = fold.Folder{};
    for (&out, &naive, 0..) |*y, *z, i| {
        const in = @sin(std.math.tau * 3100 * @as(f32, @floatFromInt(i)) / rate);
        y.* = f.tick(.triangle, in, 1, 0);
        z.* = m.fold(7 * in);
    }
    var clean: f32 = 0;
    var dirty: f32 = 0;
    for ([_]f32{ 1100, 2900, 4100, 5000 }) |hz| {
        clean += at(&out, hz);
        dirty += at(&naive, hz);
    }
    try expect(clean < dirty * 0.5);
}
test "Lyrebird keeps its pitch under deep FM, and its modulator goes with the keys" {
    fold.prepare();
    var out: [24000]f32 = undefined;
    const Run = struct {
        fn of(p: Complex.Params, x: []f32) void {
            var v = Complex{};
            for (x) |*y| y.* = v.tick(&p, 220, 0, rate)[0];
        }
    };
    Run.of(.{ .fold = 0, .shape = 0 }, &out);
    try expect(at(&out, 220) > 0.4);
    try expect(at(&out, 440) < 0.01);
    // Modulated at the octave through zero, the note is still there.
    Run.of(.{ .fold = 0, .fm = 1, .ratio = 12 }, &out);
    try expect(at(&out, 220) > 0.03);
    try expect(at(&out, 660) > 0.02);
    for ([_]f32{ 233, 207 }) |off| try expect(at(&out, off) < 0.01);
    // A fifth above, the sidebands are a fifth above.
    Run.of(.{ .fold = 0, .am = 1, .ratio = 19 }, &out);
    const second = 220 * m.semitones(19);
    try expect(at(&out, second + 220) > 0.05);
    try expect(at(&out, second - 220) > 0.05);
    // Set to run by itself it does not move with the note.
    Run.of(.{ .fold = 0, .am = 1, .mode = .free, .rate = 7 }, &out);
    try expect(at(&out, 227) > 0.05);
    // Synced, everything falls on the harmonics of the modulator.
    Run.of(.{ .fold = 0, .sync = .hard, .ratio = -5 }, &out);
    try expect(at(&out, 220 * m.semitones(-5)) > 0.05);
    for (std.enums.values(Complex.Sync)) |sync| {
        Run.of(.{ .fold = 1, .fm = 1, .am = 1, .stir = 1, .symmetry = 1, .sync = sync, .shape = 1, .blend = 0.5 }, &out);
        try expect(loudest(&out) <= 1.3);
        try expect(loudest(&out) > 0.1);
    }
}
test "Taproot sounds whole parts of the note, and they never drift from it" {
    var out: [48000]f32 = undefined;
    var v = Sub{};
    const p = Sub.Params{ .wave = .triangle, .divide = .{ 3, 2, 2, 2 }, .level = .{ 0.8, 0.8, 0, 0, 0 }, .peak = 0, .spread = 0 };
    for (&out) |*y| y.* = v.tick(&p, 600, 0, rate)[0];
    try expect(at(&out, 600) > 0.1);
    try expect(at(&out, 200) > 0.1);
    try expect(at(&out, 300) < 0.005);
    // Ten minutes on, the third still starts where the note starts.
    for (0..rate * 600) |_| _ = v.tick(&p, 600.37, 0, rate);
    var found = false;
    for (0..400) |_| {
        const before = v.cycle;
        _ = v.tick(&p, 600.37, 0, rate);
        if (v.cycle != before and v.cycle % 3 == 0) found = true;
    }
    try expect(found);
    // The formant stands out.
    var plain: [9600]f32 = undefined;
    var peaked: [9600]f32 = undefined;
    for ([_]f32{ 0, 1 }, [_]*[9600]f32{ &plain, &peaked }) |peak, into| {
        var x = Sub{};
        const q = Sub.Params{ .formant = 1500, .peak = peak };
        for (into) |*y| y.* = x.tick(&q, 100, 0, rate)[0];
        try expect(loudest(into) <= 1.5);
    }
    try expect(at(&peaked, 1500) > at(&plain, 1500) * 2);
}
test "Moonflower grows dull as it dies away, and shut it is silent" {
    var head: [2400]f32 = undefined;
    var tail: [2400]f32 = undefined;
    for (std.enums.values(Lpg.Cell)) |cell| {
        errdefer std.debug.print("{t}\n", .{cell});
        var v = Lpg{};
        const p = Lpg.Params{ .cell = cell, .decay = 0.4 };
        v.strike(1);
        for (0..rate / 5 + head.len) |i| {
            const in: f32 = if ((i * 440 / (rate / 2)) % 2 == 0) 0.5 else -0.5;
            const y = v.tick(&p, m.both(in), 0, rate)[0];
            if (i < head.len) head[i] = y;
            if (i >= rate / 5) tail[i - rate / 5] = y;
        }
        try expect(loudest(&head) > 0.2);
        try expect(loudest(&tail) < loudest(&head) * 0.6);
        // The overtones go before the note does.
        try expect(at(&tail, 440 * 9) / @max(1e-9, at(&tail, 440)) < at(&head, 440 * 9) / at(&head, 440) * 0.5);
        for (0..rate * 10) |_| _ = v.tick(&p, m.both(0.5), 0, rate);
        try equal(0, v.tick(&p, m.both(0.5), 0, rate)[0]);
    }
    // The lamp lingers where the diode does not.
    var lamp = Lpg{};
    var diode = Lpg{};
    lamp.strike(1);
    diode.strike(1);
    for (0..rate / 2) |_| {
        _ = lamp.tick(&.{ .cell = .optical }, m.both(0), 0, rate);
        _ = diode.tick(&.{ .cell = .diode }, m.both(0), 0, rate);
    }
    try expect(lamp.open(&.{ .cell = .optical }) > diode.open(&.{ .cell = .diode }) * 3);
}
test "Foothills rises and falls in the times it is given, and says when" {
    const step = struct {
        fn f(s: *Slope, p: Slope.Params, gate: bool) Slope.Out {
            return s.tick(&p, gate, 0, 1000);
        }
    }.f;
    for ([_]f32{ -1, 0, 0.6 }) |curve| {
        var s = Slope{};
        const p = Slope.Params{ .rise = 0.1, .fall = 0.3, .curve = curve };
        var top: ?usize = null;
        var end: ?usize = null;
        for (0..600) |i| {
            const o = step(&s, p, i < 5);
            try expect(o.value >= 0 and o.value <= 1);
            if (top == null and o.value == 1) top = i;
            if (end == null and o.done) end = i;
        }
        try near(100.0, @as(f32, @floatFromInt(top.?)), 3);
        try near(400.0, @as(f32, @floatFromInt(end.?)), 5);
    }
    // A long curved slope still gets there.
    for ([_]f32{ -1, 1 }) |curve| {
        var long = Slope{};
        const p = Slope.Params{ .rise = 20, .fall = 20, .curve = curve };
        var top: usize = 0;
        var i: usize = 0;
        while (i < 192000 * 41) : (i += 1) {
            const o = long.tick(&p, i == 0, 0, 192000);
            if (top == 0 and o.value == 1) top = i;
            if (o.done) break;
        }
        try near(40.0, @as(f32, @floatFromInt(i)) / 192000, 0.1);
        try expect(top > 0);
    }
    // Round and round by itself.
    var s = Slope{};
    var tops: u32 = 0;
    var was = false;
    for (0..4000) |_| {
        const o = step(&s, .{ .mode = .cycle, .rise = 0.1, .fall = 0.1 }, false);
        if (o.falling and !was) tops += 1;
        was = o.falling;
    }
    try expect(tops >= 19 and tops <= 20);
    // Held for as long as the gate is.
    var h = Slope{};
    for (0..500) |_| _ = step(&h, .{ .mode = .hold, .rise = 0.05, .fall = 0.05 }, true);
    try equal(1, h.value);
    for (0..100) |_| _ = step(&h, .{ .mode = .hold, .rise = 0.05, .fall = 0.05 }, false);
    try equal(0, h.value);
    // A jump comes through as a slope.
    var w = Slope{};
    var half: f32 = 0;
    for (0..200) |i| {
        const o = w.tick(&.{ .mode = .slew, .rise = 0.1 }, false, 1, 1000);
        if (i == 49) half = o.value;
    }
    try near(0.5, half, 0.02);
    try equal(1, w.value);
}
test "Dandelion gives the same numbers for the same seed, keeps a loop and stays in the scale" {
    const Run = struct {
        /// A tick every hundred frames.
        fn of(p: Uncertainty.Params, out: []f32) void {
            var u = Uncertainty{};
            var k: usize = 0;
            var i: usize = 0;
            while (k < out.len) : (i += 1) {
                const o = u.next(&p, i % 100 == 0, rate);
                if (i % 100 == 50) {
                    out[k] = o.stepped;
                    k += 1;
                }
            }
        }
    };
    var a: [64]f32 = undefined;
    var b: [64]f32 = undefined;
    Run.of(.{ .seed = 7 }, &a);
    Run.of(.{ .seed = 7 }, &b);
    try std.testing.expectEqualSlices(f32, &a, &b);
    Run.of(.{ .seed = 8 }, &b);
    try expect(!std.mem.eql(f32, &a, &b));
    // Five steps kept, and nothing changes them.
    Run.of(.{ .loop = 5 }, &a);
    for (5..a.len) |i| try equal(a[i - 5], a[i]);
    Run.of(.{ .loop = 5, .change = 1 }, &a);
    var same: u32 = 0;
    for (5..a.len) |i| same += @intFromBool(a[i - 5] == a[i]);
    try equal(0, same);
    // Only notes of a major scale, over two octaves.
    Run.of(.{ .scale = .major, .range = 2 }, &a);
    for (a) |v| {
        const half_steps = @round(v * 12);
        try near(half_steps, v * 12, 0.001);
        const note: u32 = @intFromFloat(half_steps);
        try expect(std.mem.findScalar(u32, &.{ 0, 2, 4, 5, 7, 9, 11 }, note % 12) != null);
        try expect(note <= 24);
    }
    // No chance, no gate. Every chance, one at every tick.
    for ([_]f32{ 0, 1 }) |chance| {
        var u = Uncertainty{};
        var opened: u32 = 0;
        var was = false;
        for (0..2000) |i| {
            const o = u.next(&.{ .chance = chance }, i % 100 == 0, rate);
            // Before the second tick nobody knows how long a tick is.
            if (i >= 200 and o.gate and !was) opened += 1;
            was = o.gate;
        }
        try equal(@as(u32, @intFromFloat(chance * 18)), opened);
    }
}
test "Dandelion wanders about as far at every sample rate" {
    var far: [3]f32 = undefined;
    for (&far, [_]u32{ 8000, 48000, 192000 }) |*f, r| {
        var sum: f64 = 0;
        var n: f64 = 0;
        for (1..9) |seed| {
            var u = Uncertainty{};
            for (0..r * 20) |i| {
                const o = u.next(&.{ .seed = @intCast(seed) }, i % (r / 4) == 0, @floatFromInt(r));
                sum += @abs(o.walk);
                n += 1;
                try expect(@abs(o.walk) <= 1);
            }
        }
        f.* = @floatCast(sum / n);
        errdefer std.debug.print("{d}\n", .{f.*});
        try expect(f.* > 0.15 and f.* < 0.7);
    }
    try expect(@abs(far[0] - far[2]) < 0.15);
}
