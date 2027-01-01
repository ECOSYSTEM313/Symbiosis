//! Moog's circuits against what is known about them.
const std = @import("std");
const testing = std.testing;
const w = @import("../wide.zig");
const vcf = @import("../vcf.zig");
const vesta = @import("circuits.zig");
const bench = @import("../bench.zig");
const Vco = @import("../vco.zig");
const V = w.V;
const all = w.all;
const near = bench.near;
const db = bench.db;
const gain = bench.gain;
const inner = bench.inner;
const size = bench.size;
const Complex = bench.Complex;
const Spectrum = bench.Spectrum;
const tau = std.math.tau;
const Flags = @Vector(w.lanes, bool);
const Lanes = [w.lanes]f32;
const same: [3]V = @splat(@splat(1));

test "the 904B lets the high tones through four equal poles, with the resonance of the patent" {
    for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 3.4 }) |k| {
        const got = try bench.response(vesta.Drains, .{ .k = all(k), .rate = inner }, cutoff, bench.tones);
        for (bench.tones, got) |hz, y| {
            errdefer std.debug.print("{d} Hz of {d}, resonance {d}\n", .{ hz, cutoff, k });
            const s = Complex.init(0, bench.bent(hz, cutoff));
            const two = s.mul(s);
            const four = two.mul(two);
            const want = gain(four.div(bench.poly(s, &.{ 1, 4, 6, 4, 1 }).add(four.mul(.init(k, 0)))));
            if (@abs(want - y) > 5e-4) try near(db(want), db(y), 0.06);
        }
    };
    for ([_]bool{ false, true }) |whistles| try bench.whistle(vesta.Drains, .{ .k = all(4), .rate = inner }, if (whistles) 1.04 else 0.96, whistles, 0);
}
/// Both filters of the modular system once more, as plain equations for one voice.
const Plain = struct {
    const Way = enum { low, high };
    /// How fast the four voltages change, in radians per second of the cutoff.
    fn flows(way: Way, q: *const [4]f64, x: f64, k: f64) [5]f64 {
        var out: [5]f64 = undefined;
        switch (way) {
            .low => {
                out[4] = std.math.tanh(q[3]);
                var below = std.math.tanh(x - k * out[4]);
                for (q, out[0..4]) |v, *o| {
                    const t = std.math.tanh(v);
                    o.* = below - t;
                    below = t;
                }
            },
            // Here the voltages lie across the capacitors, and the last one of the
            // outputs has to be found first.
            .high => {
                const sum = x + q[0] + q[1] + q[2] + q[3];
                var low: f64 = -100;
                var high: f64 = 100;
                for (0..80) |_| {
                    const v = (low + high) / 2;
                    if (v + k * 0.25 * std.math.tanh(v / 0.25) > sum) high = v else low = v;
                }
                out[4] = (low + high) / 2;
                var before = x - k * 0.25 * std.math.tanh(out[4] / 0.25);
                for (q, out[0..4]) |v, *o| {
                    before += v;
                    o.* = -std.math.sinh(before);
                }
            },
        }
        return out;
    }
};
test "loud sounds go through both filters of the modular system as the equations say" {
    const hz = 2000.0;
    inline for (.{ vcf.Ladder904, vesta.Drains }, .{ Plain.Way.low, Plain.Way.high }, .{ 2.0, 5.0 }) |Core, way, loud| for ([_]f64{ 0, 3.6 }) |k| {
        var filter = Core{};
        const g = w.tune(all(hz), inner);
        const speed = @tan(std.math.pi * hz / @as(f64, inner)) * 2;
        var q: [4]f64 = @splat(0);
        var last: f64 = 0;
        var worst: f64 = 0;
        var most: f64 = 0;
        const fine = 200;
        for (0..1500) |i| {
            const t: f64 = @floatFromInt(i);
            const x = loud * (0.7 * @sin(tau * 310 * t / inner) + 0.4 * @sin(tau * 1430 * t / inner));
            const dt = speed / fine;
            for (0..fine) |j| {
                var s: [4][5]f64 = undefined;
                var z = q;
                for (0..4) |n| {
                    const at = last + (x - last) * (@as(f64, @floatFromInt(j)) + ([_]f64{ 0, 0.5, 0.5, 1 })[n]) / fine;
                    s[n] = Plain.flows(way, &z, at, k);
                    if (n < 3) for (&z, q, s[n][0..4]) |*a, b, v| {
                        a.* = b + v * dt * ([_]f64{ 0.5, 0.5, 1 })[n];
                    };
                }
                for (&q, 0..) |*a, n| a.* += dt * (s[0][n] + 2 * s[1][n] + 2 * s[2][n] + s[3][n]) / 6;
            }
            last = x;
            const want = Plain.flows(way, &q, x, k)[4];
            const got = filter.tick(all(@floatCast(x)), g, &.{ .k = all(@floatCast(k)), .rate = inner });
            most = @max(most, @abs(want));
            worst = @max(worst, @abs(want - got[1]));
        }
        if (worst > 0.03 * most) std.debug.print("{t}, resonance {d}: off by {d:.4} of {d:.3}\n", .{ way, k, worst, most });
        try testing.expect(worst <= 0.03 * most);
    };
}
test "loud peaks lose more in the 904B than quiet ones, and in the 904A everything ends at its last pair" {
    // A tone two octaves above the cutoff of the one, and as far below that of
    // the other.
    const Run = struct {
        fn f(comptime Core: type, loud: f64, cutoff: f32) f64 {
            var filter = Core{};
            const g = w.tune(all(cutoff), inner);
            const x = testing.allocator.create([size]f32) catch unreachable;
            defer testing.allocator.destroy(x);
            const cycles = 341;
            for (0..size + 4000) |i| {
                const y = filter.tick(all(@floatCast(loud * @sin(tau * @mod(cycles * @as(f64, @floatFromInt(i)) / size, 1)))), g, &.{ .rate = inner });
                if (i >= 4000) x[i - 4000] = y[4];
            }
            return Spectrum.init(x).level[cycles] / loud;
        }
    }.f;
    var last: f64 = 2;
    for ([_]f64{ 0.1, 1, 3, 10 }) |loud| {
        const now = Run(vesta.Drains, loud, 250);
        errdefer std.debug.print("{d}: {d} after {d}\n", .{ loud, now, last });
        try testing.expect(now < last - 0.02);
        last = now;
    }
    try testing.expect(last < 0.35);
    // The first partial of a square is a little higher than itself.
    const ends = Run(vcf.Ladder904, 20, 4000) * 20;
    const goes_on = Run(vcf.Ladder, 20, 4000) * 20;
    errdefer std.debug.print("{d} and {d}\n", .{ ends, goes_on });
    try testing.expect(ends < 4.0 / std.math.pi and goes_on > 1.2 * ends);
}
test "the ladder can be left after one, two or three of its rungs, and still whistles at the cutoff" {
    const cutoff = 700.0;
    inline for (.{ vcf.Ladder, vcf.Ladder904 }) |Core| for (std.enums.values(Core.Mode), 0..) |mode, short| {
        const number: u8 = @intCast(@backingInt(mode));
        for ([_]f32{ 0, 3 }) |k| {
            const got = try bench.response(Core, .{ .k = all(k), .mode = number, .rate = inner }, cutoff, bench.tones);
            for (bench.tones, got) |hz, y| {
                errdefer std.debug.print("{t}, {d} Hz, resonance {d}\n", .{ mode, hz, k });
                const s = Complex.init(0, bench.bent(hz, cutoff));
                var above = Complex.init(1, 0);
                for (0..short) |_| above = above.mul(s.add(.init(1, 0)));
                const want = gain(above.div(bench.poly(s, &.{ 1, 4, 6, 4, 1 }).add(.init(k, 0))));
                if (@abs(want - y) > 5e-4) try near(db(want), db(y), 0.06);
            }
        }
        for ([_]bool{ false, true }) |whistles| try bench.whistle(Core, .{ .k = all(4), .mode = number, .rate = inner }, if (whistles) 1.04 else 0.96, whistles, 0);
    };
    // With all of it given back, resonance does not take the bass.
    for ([_]f32{ 0, 0.5, 1 }) |bass| {
        var f = vcf.Ladder{ .bass = bass };
        var y: V = undefined;
        for (0..20000) |_| y = f.tick(all(0.002), w.tune(all(2000), inner), &.{ .k = all(3), .rate = inner });
        try near((1 + 3 * bass) / 4, y[0] / 0.002, 0.01);
    }
}

/// One wave of Moog's oscillator, over a whole number of cycles.
fn wave(s: Vco.Setup, cycles: usize, comptime shape: fn (Vco.Out) f32, to: *[size]f32) *Spectrum {
    Vco.prepare();
    var setup = s;
    setup.model = .moog;
    var o = Vco.init(1);
    const pitch = @as(f64, @floatFromInt(cycles)) / size;
    for (0..200) |_| _ = o.tick(&setup, pitch, 0.5, null, 48000);
    for (to) |*x| x.* = shape(o.tick(&setup, pitch, 0.5, null, 48000));
    return Spectrum.init(to);
}
const Shapes = struct {
    fn saw(y: Vco.Out) f32 {
        return y[0];
    }
    fn triangle(y: Vco.Out) f32 {
        return y[2];
    }
    fn shark(y: Vco.Out) f32 {
        return Vco.shark(y[0], y[2]);
    }
    fn sine(y: Vco.Out) f32 {
        return y[3];
    }
};
test "Moog's oscillator folds its ramp so that the triangle is highest where the ramp jumps" {
    const x = try testing.allocator.create([size]f32);
    defer testing.allocator.destroy(x);
    for ([_]usize{ 302, 902, 2702 }) |cycles| {
        var s = wave(.{}, cycles, Shapes.triangle, x);
        var i: usize = 1;
        while (i * cycles < size * 18 / 48) : (i += 1) {
            const k: f64 = @floatFromInt(i);
            try near(if (i % 2 == 1) 8 / (std.math.pi * std.math.pi * k * k) else 0, s.level[i * cycles], 3e-4);
        }
        try testing.expect(db(s.between(cycles)) < -80);
        // The saw has its partials a quarter of a turn beside those of the
        // triangle, so that their squares add up.
        s = wave(.{}, cycles, Shapes.shark, x);
        i = 1;
        while (i * cycles < size * 18 / 48) : (i += 1) {
            const k: f64 = @floatFromInt(i);
            const one = 0.1685 * 2 / (std.math.pi * k);
            const two = if (i % 2 == 1) 0.7065 * 8 / (std.math.pi * std.math.pi * k * k) else 0;
            try near(@sqrt(one * one + two * two), s.level[i * cycles], 4e-4);
        }
        try testing.expect(db(s.between(cycles)) < -80);
    }
    // As the drawing has it: down to the middle, up to a tooth, and a step.
    _ = wave(.{}, 64, Shapes.shark, x);
    try near(1.75 / 2.0, std.mem.max(f32, x), 0.02);
    try near(-1.413 / 2.0, std.mem.min(f32, x), 0.01);
    var step: f32 = 0;
    for (x[0 .. size - 3], x[3..]) |a, b| step = @max(step, a - b);
    try near(0.674 / 2.0, step, 0.03);
}
test "the round saw of a Voyager has a stronger first partial, and is as clean as the straight one" {
    const x = try testing.allocator.create([size]f32);
    defer testing.allocator.destroy(x);
    for ([_]f32{ 0, 0.5, 1 }) |round| for ([_]usize{ 302, 2702 }) |cycles| {
        const s = wave(.{ .round = round }, cycles, Shapes.saw, x);
        var i: usize = 1;
        while (i * cycles < size * 18 / 48) : (i += 1) {
            const k: f64 = @floatFromInt(i);
            // Half a turn of a cosine, over and over.
            const want = 2.0 / std.math.pi * ((1 - round) / k + round * k / (k * k - 0.25));
            errdefer std.debug.print("round by {d}, partial {d}\n", .{ round, i });
            try near(0, db(s.level[i * cycles] / want), 0.1);
        }
        // Where it bends, the highest notes get a little less clean.
        try testing.expect(db(s.between(cycles)) < @as(f64, if (cycles > 1000 and round > 0) -64 else -80));
    };
}
test "the sine of the 921 is as pure as a pair of transistors can make it" {
    const x = try testing.allocator.create([size]f32);
    defer testing.allocator.destroy(x);
    for ([_]usize{ 30, 902, 4099 }) |cycles| {
        const s = wave(.{}, cycles, Shapes.sine, x);
        try near(1, s.level[cycles], 0.002);
        var others: f64 = 0;
        for (2..@min(12, size * 18 / 48 / cycles + 1)) |i| others += s.level[i * cycles] * s.level[i * cycles];
        errdefer std.debug.print("{d} cycles: {d:.2} %\n", .{ cycles, 100 * @sqrt(others) });
        try testing.expect(@sqrt(others) < 0.014 and (cycles > 2000 or @sqrt(others) > 0.011));
        // The seventh partial of six kilohertz comes back beside the first.
        const folds = db(s.between(cycles));
        errdefer std.debug.print("folds back: {d}\n", .{folds});
        try testing.expect(folds < @as(f64, if (cycles > 4000) -60 else -80));
    }
}
test "a trigger starts the wave wherever the knob says" {
    Vco.prepare();
    const rate = 48000.0;
    for ([_]f64{ 0, 0.25, 0.5, 0.8 }) |start| for ([_]f64{ 0.1, 0.8 }) |since| {
        var o = Vco.init(7);
        const s = Vco.Setup{ .model = .moog, .start = start };
        const pitch = 110.0 / rate;
        for (0..777) |_| _ = o.tick(&s, pitch, 0.5, null, rate);
        _ = o.tick(&s, pitch, 0.5, since, rate);
        try near(start + pitch * since, o.phase, 1e-9);
        var y: Vco.Out = undefined;
        for (0..60) |_| y = o.tick(&s, pitch, 0.5, null, rate);
        // The joints hand out the wave a few samples later.
        const late = 60 + since;
        var p = start + pitch * (late - @import("../joint.zig").late);
        p -= @floor(p);
        try near(2 * p - 1, y[0], 0.01);
    };
}

fn run(e: *vesta.Contour, s: *const vesta.Contour.Setup, gate: Flags, trigger: Flags, frames: usize) Lanes {
    var y: V = undefined;
    for (0..frames) |_| y = e.tick(s, gate, trigger, all(1));
    return y;
}
const on: Flags = @splat(true);
const off: Flags = @splat(false);
test "the contour generator waits, rises, stays, falls and dies away in the times that the knobs say" {
    const rate = 48000;
    const s = vesta.Contour.setup(.{ .delay = 0.02, .attack = 0.05, .hold = 0.03, .decay = 0.1, .sustain = 0.4, .release = 0.2 }, rate, same);
    // The last two are four times as fast, and half as fast.
    const faster: Lanes = .{ 1, 1, 1, 1, 1, 1, 4, 0.5 };
    var e = vesta.Contour{};
    var at: [4]Lanes = @splat(@splat(0));
    for (0..rate) |i| {
        const y: Lanes = e.tick(&s, on, off, faster);
        const t = @as(f32, @floatFromInt(i + 1)) / rate;
        for (y, 0..) |v, k| {
            if (v > 0 and at[0][k] == 0) at[0][k] = t;
            if (v == 1 and at[1][k] == 0) at[1][k] = t;
            if (at[1][k] > 0 and v < 1 and at[2][k] == 0) at[2][k] = t;
            if (at[2][k] > 0 and v <= 0.4 + 0.6 * 0.1188 and at[3][k] == 0) at[3][k] = t;
        }
    }
    for (0..w.lanes) |k| {
        errdefer std.debug.print("voice {d}: {d} {d} {d} {d}\n", .{ k, at[0][k], at[1][k], at[2][k], at[3][k] });
        try near(0.02 / faster[k], at[0][k], 0.0001);
        try near(0.05 / faster[k], at[1][k] - at[0][k], 0.0002);
        try near(0.03 / faster[k], at[2][k] - at[1][k], 0.0001);
        try near(0.1 / faster[k], at[3][k] - at[2][k], 0.0005);
    }
    try near(0.4, run(&e, &s, on, off, 1)[0], 1e-4);
    // Let go, a tenth and a bit is left after the time of the knob.
    try near(0.4 * 0.1188, run(&e, &s, off, off, rate / 5)[0], 1e-3);
    try testing.expectEqual(0, run(&e, &s, off, off, rate)[0]);
}
test "its attack is nearly a straight line, and goes on from wherever the voltage is" {
    const rate = 48000;
    const s = vesta.Contour.setup(.{ .attack = 0.1, .decay = 0.1, .sustain = 0.5, .release = 0.5 }, rate, same);
    var e = vesta.Contour{};
    // Charged from twelve volts to five and a half, half of the time makes
    // 0.576 of the way. Where it heads for 1.3, that would be 0.676.
    const half = 12.0 / 5.5 * (1 - @sqrt(1 - 5.5 / 12.0));
    try near(half, run(&e, &s, on, off, rate / 20)[0], 1e-3);
    _ = run(&e, &s, on, off, rate);
    const before = run(&e, &s, off, off, rate / 10)[3];
    try testing.expect(before > 0.2 and before < 0.45);
    const after = run(&e, &s, on, off, 1)[3];
    try testing.expect(after > before and after < before + 0.001);
}
test "it goes around as long as the key is down" {
    const rate = 48000;
    for ([_]f32{ 0, 0.3 }) |sustain| {
        const s = vesta.Contour.setup(.{ .delay = 0.05, .attack = 0.02, .hold = 0.01, .decay = 0.04, .sustain = sustain, .release = 0.05, .loops = true }, rate, same);
        var e = vesta.Contour{};
        var tops: usize = 0;
        var first: usize = 0;
        var last: usize = 0;
        var least: f32 = 1;
        var before: f32 = 0;
        for (0..rate) |i| {
            const y = run(&e, &s, on, off, 1)[5];
            if (y == 1 and before < 1) {
                if (tops == 0) first = i;
                last = i;
                tops += 1;
            }
            if (tops > 0) least = @min(least, y);
            before = y;
        }
        // It turns where a tenth and a bit is left, and does not wait again. The
        // way up is that much shorter.
        const low = sustain + (1 - sustain) * 0.1188;
        const aim = vesta.Contour.aim;
        const up = 0.02 * @log((aim - low) / (aim - 1)) / @log(aim / (aim - 1));
        try near(low, least, 0.002);
        const every = @as(f64, @floatFromInt(last - first)) / @as(f64, @floatFromInt(tops - 1)) / rate;
        try near(up + 0.01 + 0.04, every, 0.0002);
        try near(0.07, @as(f64, @floatFromInt(first)) / rate, 0.0002);
        // After the key it dies away for good.
        try testing.expectEqual(0, run(&e, &s, off, off, rate)[5]);
    }
}
test "a trigger begins it again, and the delay lets go of what was there" {
    const rate = 48000;
    const s = vesta.Contour.setup(.{ .delay = 0.1, .attack = 0.01, .decay = 0.05, .sustain = 0.6, .release = 0.01 }, rate, same);
    var e = vesta.Contour{};
    const up = Flags{ true, false, true, false, false, false, false, false };
    var y = run(&e, &s, up, off, rate / 2);
    try near(0.6, y[0], 1e-3);
    // The third one is pushed, and the fourth one without a key.
    const push = Flags{ false, false, true, true, false, false, false, false };
    y = run(&e, &s, up, push, rate * 9 / 100);
    try near(0.6, y[0], 1e-3);
    try testing.expect(y[2] < 0.001 and y[3] == 0);
    var most: f32 = 0;
    for (0..rate / 10) |_| most = @max(most, run(&e, &s, up, push, 1)[2]);
    try testing.expectEqual(1, most);
}
