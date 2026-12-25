//! The filters of Sequential's and Oberheim's synthesizers against what is
//! known about them.
const std = @import("std");
const testing = std.testing;
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const cells = @import("cells.zig");
const bench = @import("bench.zig");
const Mode = cells.Mode;
const Ssm2040 = cells.Ssm2040;
const Cem3320 = cells.Cem3320;
const Sem = cells.Sem;
const Complex = bench.Complex;
const V = w.V;
const all = w.all;
const near = bench.near;
const db = bench.db;
const gain = bench.gain;
const poly = bench.poly;
const inner = bench.inner;
const tau = std.math.tau;

fn number(mode: Mode) u8 {
    return @intCast(@backingInt(mode));
}
test "both chips have the four equal poles of their data sheets, in every wiring" {
    inline for (.{ Ssm2040, Cem3320 }) |Core| for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 3.4 }) |k| for (std.enums.values(Mode)) |mode| {
        const got = try bench.response(Core, .{ .k = all(k), .mode = number(mode), .rate = inner }, cutoff, bench.tones);
        for (bench.tones, got) |hz, y| {
            errdefer std.debug.print("{s} {t}, {d} Hz of {d}, resonance {d}\n", .{ @typeName(Core), mode, hz, cutoff, k });
            // The highpass begins lower than it whistles.
            const s = Complex.init(0, bench.bent(hz, cutoff) * @as(f64, if (mode == .high) 1 + @sqrt(2.0) else 1));
            const one = s.add(.init(1, 0));
            const four = poly(s, &.{ 1, 4, 6, 4, 1 });
            const two = s.mul(s);
            const want = gain(switch (mode) {
                .low24 => Complex.init(1, 0).div(four.add(.init(k, 0))),
                .low18 => one.div(four.add(.init(k, 0))),
                .low12 => one.mul(one).div(four.add(.init(k, 0))),
                .low6 => one.mul(one).mul(one).div(four.add(.init(k, 0))),
                .band => two.mul(.init(4, 0)).div(four.sub(two.mul(.init(k, 0)))),
                .high => two.mul(two).div(four.sub(two.mul(s).mul(.init(k * 3.3137 / 4.0, 0)))),
            });
            // Single precision has its floor far below what can be heard.
            if (@abs(want - y) > 5e-4) try near(db(want), db(y), 0.06);
        }
    };
}
test "the sum of the taps makes each of its fifteen shapes, with resonance too" {
    for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 3.4 }) |k| for (cells.shapes, 0..) |shape, mode| {
        const got = try bench.response(cells.Poles, .{ .k = all(k), .mode = @intCast(mode), .rate = inner }, cutoff, bench.tones);
        for (bench.tones, got) |hz, y| {
            errdefer std.debug.print("{s}, {d} Hz of {d}, resonance {d}\n", .{ shape.name, hz, cutoff, k });
            // One cell is 1 / (1 + s).
            const one = Complex.init(0, bench.bent(hz, cutoff)).add(.init(1, 0));
            var over = Complex.init(0, 0);
            var four = Complex.init(1, 0);
            var n: usize = 5;
            while (n > 0) {
                n -= 1;
                over = over.add(four.mul(.init(shape.mix[n], 0)));
                if (n > 0) four = four.mul(one);
            }
            const want = gain(over.div(four.add(.init(k, 0))));
            // Where much of the taps takes each other away, single precision
            // has less left.
            if (@abs(want - y) > 5e-4) try near(db(want), db(y), 0.06);
        }
    };
}
test "both chips whistle at the cutoff, in every wiring" {
    inline for (.{ Ssm2040, Cem3320 }) |Core| for ([_]Mode{ .low24, .low12, .band, .high }) |mode| for ([_]bool{ false, true }) |whistles| {
        errdefer std.debug.print("{s} {t} {}\n", .{ @typeName(Core), mode, whistles });
        try bench.whistle(Core, .{ .k = all(4), .mode = number(mode), .rate = inner }, if (whistles) 1.04 else 0.96, whistles, 0);
    };
}
/// The two chips once more, as plain equations for one voice.
const Plain = struct {
    const Chip = enum { ssm, cem };
    fn soft(x: f64, by: f64) f64 {
        return 0.5 * (x + @sqrt(x * x + by * by));
    }
    fn law(chip: Chip, u: f64) f64 {
        const pair = 0.01923 / (2 * 0.02585);
        return switch (chip) {
            .ssm => std.math.tanh(u * pair) / pair,
            .cem => soft(u + 1, 0.05) - soft(1, 0.05),
        };
    }
    /// Without what it does at rest.
    fn over(chip: Chip, v: f64) f64 {
        const slope = struct {
            fn f(far: f64, by: f64) f64 {
                return 0.5 - 0.5 * far / @sqrt(far * far + by * by);
            }
        }.f;
        return switch (chip) {
            .ssm => soft(-1, 0.04) - soft(-1 - v, 0.04) - v * slope(1, 0.04),
            .cem => std.math.sign(v) * (soft(@abs(v) - 1.05, 0.08) - soft(-1.05, 0.08)) - v * slope(1.05, 0.08),
        };
    }
    fn flows(chip: Chip, mode: Mode, q: *const [4]f64, sound: f64, k: f64) [5]f64 {
        const limit: f64 = if (chip == .ssm) 17 * 2 * 0.02585 else 0.1376;
        const end: f64 = if (chip == .ssm) 1 else 1.05;
        const low = mode == .low24;
        const x = if (low) sound else sound - std.math.sign(sound) * (soft(@abs(sound) - end, 0.08) - soft(-end, 0.08));
        const ways: [4]bool = switch (mode) {
            .low24 => @splat(true),
            .band => .{ false, false, true, true },
            else => @splat(false),
        };
        const last = if (mode == .high) x + q[0] + q[1] + q[2] + q[3] else q[3];
        const back = (if (mode == .band) k else -k) * limit * std.math.tanh(last / limit);
        var out: [5]f64 = undefined;
        var before = if (mode == .band) x + back else x;
        for (ways, 0..) |is_low, i| {
            const v = if (is_low) q[i] else before + q[i];
            const u = (if (is_low) before + v else v) + if (i == 0 and mode != .band) back else 0;
            out[i] = -law(chip, u) - 8 * over(chip, v);
            before = v;
        }
        out[4] = last;
        return out;
    }
};
test "loud sounds go through both chips as the equations say" {
    const hz = 2000.0;
    inline for (.{ Ssm2040, Cem3320 }, .{ Plain.Chip.ssm, Plain.Chip.cem }, .{ 2.5, 2.2 }) |Core, chip, loud| for ([_]Mode{ .low24, .band, .high }) |mode| {
        const k: f64 = 3.6;
        var filter = Core{};
        const g = w.tune(all(hz), inner);
        const part: f64 = if (mode == .high) 0.41421 else 1;
        const speed = @tan(std.math.pi * hz / @as(f64, inner)) * 2 * part;
        const kk = if (mode == .high) k * 3.3137 / 4.0 else k;
        var q: [4]f64 = @splat(0);
        var last: f64 = 0;
        var worst: f64 = 0;
        var most: f64 = 0;
        const fine = 24;
        for (0..1500) |i| {
            const t: f64 = @floatFromInt(i);
            const x = loud * (0.7 * @sin(tau * 310 * t / inner) + 0.4 * @sin(tau * 1430 * t / inner));
            const dt = speed / fine;
            for (0..fine) |j| {
                var s: [4][5]f64 = undefined;
                var z = q;
                for (0..4) |n| {
                    const at = last + (x - last) * (@as(f64, @floatFromInt(j)) + ([_]f64{ 0, 0.5, 0.5, 1 })[n]) / fine;
                    s[n] = Plain.flows(chip, mode, &z, at, kk);
                    if (n < 3) for (&z, q, s[n][0..4]) |*a, b, v| {
                        a.* = b + v * dt * ([_]f64{ 0.5, 0.5, 1 })[n];
                    };
                }
                for (&q, 0..) |*a, n| a.* += dt * (s[0][n] + 2 * s[1][n] + 2 * s[2][n] + s[3][n]) / 6;
            }
            last = x;
            const want = Plain.flows(chip, mode, &q, x, kk)[4] * @as(f64, if (mode == .band) 4 else 1);
            const got = filter.tick(all(@floatCast(x)), g, &.{ .k = all(@floatCast(k)), .mode = number(mode), .rate = inner });
            most = @max(most, @abs(want));
            worst = @max(worst, @abs(want - got[1]));
        }
        if (worst > 0.04 * most) std.debug.print("{t} {t}: off by {d:.4} of {d:.3}\n", .{ chip, mode, worst, most });
        try testing.expect(worst <= 0.04 * most);
    };
}
/// How much of a sine comes out as something else, and which multiples of it.
fn distortion(comptime Core: type, peak: f64, k: f32, cutoff: f32) struct { all: f64, second: f64, third: f64, first: f64 } {
    var f = Core{};
    const g = w.tune(all(cutoff), inner);
    const cycles = 341;
    const x = testing.allocator.create([bench.size]f32) catch unreachable;
    defer testing.allocator.destroy(x);
    for (0..bench.size + 4000) |i| {
        const t: f64 = @floatFromInt(i);
        const y = f.tick(all(@floatCast(peak * @sin(tau * @mod(cycles * t / bench.size, 1)))), g, &.{ .k = all(k), .rate = inner });
        if (i >= 4000) x[i - 4000] = y[0];
    }
    const s = bench.Spectrum.init(x);
    var sum: f64 = 0;
    for (2..12) |n| sum += s.level[n * cycles] * s.level[n * cycles];
    const one = s.level[cycles];
    return .{ .all = @sqrt(sum) / one, .second = s.level[2 * cycles] / one, .third = s.level[3 * cycles] / one, .first = one };
}
test "the SSM2040 bends a sine as much as its data sheet says" {
    // 0.04 % at -12 dBu, 0.15 % at -5 and 1 % at -2, with the filter wide open.
    for ([_]f64{ 0.275, 0.62, 0.87 }, [_]f64{ 0.04, 0.15, 1 }) |peak, want| {
        const d = distortion(Ssm2040, peak, 0, 20000);
        errdefer std.debug.print("{d} V: {d:.3} % instead of {d}\n", .{ peak, d.all * 100, want });
        try testing.expect(d.all * 100 < want * 1.5 and d.all * 100 > want / 1.7);
    }
    // Louder than that it stays where the followers end.
    try testing.expect(distortion(Ssm2040, 4, 0, 20000).first < 1.4);
    // Where the cells do not get the same, they do not bend both sides alike.
    const half = distortion(Ssm2040, 2, 0, 1500);
    try testing.expect(half.second > 0.01);
}
test "the CEM3320 is a straight line, but loud sounds take the resonance of both chips away" {
    const d = distortion(Cem3320, Cem3320.full, 0, 4000);
    try testing.expect(d.all < 0.0015);
    // How far a sound at the cutoff rises, when it is quiet, and louder.
    var left: [2][3]f64 = undefined;
    inline for (.{ Cem3320, Ssm2040 }, &left) |Core, *to| for ([_]f64{ 0.02, 0.5, 2 }, to) |loud, *x| {
        const y = distortion(Core, loud * Core.full, 3.6, 1000);
        x.* = db(y.first / (loud * Core.full));
    };
    errdefer std.debug.print("{any}\n", .{left});
    for (left) |x| try testing.expect(x[0] > 7 and x[1] < x[0] - 1 and x[2] < x[1] - 3);
}
test "with all of it given back, resonance does not take the bass" {
    inline for (.{ Ssm2040, Cem3320 }) |Core| for ([_]f32{ 0, 0.5, 1 }) |bass| {
        var f = Core{ .bass = bass };
        const g = w.tune(all(2000), inner);
        var y: V = undefined;
        for (0..20000) |_| y = f.tick(all(0.002), g, &.{ .k = all(3), .rate = inner });
        try near((1 + 3 * bass) / 4, y[0] / 0.002, 0.01);
    };
}
test "the filter of the SEM has two poles, and all of its outputs belong together" {
    for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 0.5, 0.9 }) |knob| {
        const d: f64 = Sem.damping(all(knob))[0];
        inline for (0..3) |which| {
            const One = struct {
                f: Sem = .{},
                pub const bend = 1.0;
                pub fn tick(x: *@This(), in: V, g: V, c: *const vcf.Control) V {
                    return x.f.tick(in, g, c)[which];
                }
            };
            const got = try bench.response(One, .{ .k = all(knob), .rate = inner }, cutoff, bench.tones);
            for (bench.tones, got) |hz, y| {
                errdefer std.debug.print("output {d}, {d} Hz of {d}, knob {d}\n", .{ which, hz, cutoff, knob });
                const s = Complex.init(0, bench.bent(hz, cutoff));
                // The small capacitor lets the low sound back a little sooner.
                const lag = 2e-6 * inner * @tan(std.math.pi * cutoff / inner);
                const under = poly(s, &.{ 1, d + lag, 1 });
                const over = switch (which) {
                    0 => Complex.init(1, 0),
                    1 => s,
                    else => s.mul(s),
                };
                const want = gain(over.div(under));
                if (@abs(want - y) > 5e-4) try near(db(want), db(y), 0.06);
            }
        }
    };
    // At rest the knob takes three times as much as comes around: that is a
    // resonance of a third.
    try near(100.0 / 33.0, Sem.damping(all(0))[0], 1e-5);
    try testing.expectEqual(0, Sem.damping(all(1))[0]);
}
test "the SEM sings, but does not whistle, and gets tamer when it is loud" {
    for ([_]f32{ 100, 1000, 10000 }) |cutoff| {
        var f = Sem{};
        const g = w.tune(all(cutoff), inner);
        const con = vcf.Control{ .k = all(1), .rate = inner };
        var most: [2]f32 = .{ 0, 0 };
        const long: usize = @intFromFloat(300 * inner / cutoff);
        for (0..2 * long) |i| {
            const y = f.tick(all(if (i < 5) 3 else 0), g, &con)[1];
            const at = &most[i / long];
            at.* = @max(at.*, @abs(y[3]));
        }
        errdefer std.debug.print("{d} Hz: {any}\n", .{ cutoff, most });
        try testing.expect(most[0] > 0.05 and most[1] < most[0] * 0.8);
    }
    // How far it rises above a sound at its own pitch, for quiet and loud ones.
    var rise: [3]f32 = undefined;
    for (&rise, [_]f32{ 0.01, 0.4, 5 }) |*to, loud| {
        var f = Sem{};
        const g = w.tune(all(1000), inner);
        var most: f32 = 0;
        for (0..60000) |i| {
            const x = loud * @sin(@as(f32, tau) * @as(f32, @floatFromInt(i % 96)) / 96);
            const y = f.tick(all(x), g, &.{ .k = all(1), .rate = inner })[1];
            if (i > 50000) most = @max(most, @abs(y[0]));
        }
        to.* = most / loud;
    }
    try testing.expect(rise[0] > 40 and rise[1] < rise[0] * 0.5 and rise[2] < 6 and rise[2] > 2);
}
test "the SEM's equations are solved for loud sounds too" {
    const hz = 2000.0;
    const pair = 220.0 / 100220.0 / (2 * 0.02585);
    for ([_]f32{ 0.3, 0.95, 1 }) |knob| {
        const d: f64 = Sem.damping(all(knob))[0];
        const lag = 2e-6 * inner * @tan(std.math.pi * hz / @as(f64, inner));
        const Way = struct {
            fn ends(v: f64) f64 {
                return std.math.sign(v) * (@abs(v) - Plain.soft(@abs(v) - 13, 1) + Plain.soft(-13, 1));
            }
            fn f(q: [2]f64, sound: f64, damp: f64, late: f64) [3]f64 {
                const x = ends(sound);
                const flow = std.math.tanh(q[0] * pair) / pair;
                const b = q[0];
                const sum = x - q[1] - late * flow - damp * b - 0.1394 * b * b * b / (b * b + 10);
                const high = ends(sum);
                return .{ std.math.tanh(high * pair) / pair, flow, high };
            }
        };
        var filter = Sem{};
        const g = w.tune(all(hz), inner);
        const speed = @tan(std.math.pi * hz / @as(f64, inner)) * 2;
        var q: [2]f64 = .{ 0, 0 };
        var last: f64 = 0;
        var worst: f64 = 0;
        var most: f64 = 0;
        const fine = 24;
        for (0..1500) |i| {
            const t: f64 = @floatFromInt(i);
            const x = 14 * (0.7 * @sin(tau * 310 * t / inner) + 0.4 * @sin(tau * 1430 * t / inner));
            const dt = speed / fine;
            for (0..fine) |j| {
                var s: [4][3]f64 = undefined;
                var z = q;
                for (0..4) |n| {
                    s[n] = Way.f(z, last + (x - last) * (@as(f64, @floatFromInt(j)) + ([_]f64{ 0, 0.5, 0.5, 1 })[n]) / fine, d, lag);
                    if (n < 3) for (&z, q, s[n][0..2]) |*a, b, v| {
                        a.* = b + v * dt * ([_]f64{ 0.5, 0.5, 1 })[n];
                    };
                }
                for (&q, 0..) |*a, n| a.* += dt * (s[0][n] + 2 * s[1][n] + 2 * s[2][n] + s[3][n]) / 6;
            }
            last = x;
            const got = filter.tick(all(@floatCast(x)), g, &.{ .k = all(knob), .rate = inner });
            for ([_]f64{ q[1], q[0], Way.f(q, x, d, lag)[2] }, got) |want, y| {
                most = @max(most, @abs(want));
                worst = @max(worst, @abs(want - y[5]));
            }
        }
        errdefer std.debug.print("knob {d}: off by {d:.4} of {d:.3}\n", .{ knob, worst, most });
        try testing.expect(worst <= 0.03 * most);
    }
}
test "nothing makes these filters blow up" {
    inline for (.{ Ssm2040, Cem3320, Sem }) |Core| for (std.enums.values(Mode)) |mode| {
        if (Core == Sem and mode != .low24) continue;
        var r = w.Random.init(11);
        var bank = vcf.Bank(Core){};
        if (Core != Sem) for (&bank.core.skew) |*x| {
            x.* = all(1) + r.bipolar() * all(0.08);
        };
        var hard: usize = 0;
        for (0..12000) |i| {
            const wild = i / 1000 % 3 == 0;
            const loud: f32 = 20 * Core.full;
            const x = if (i / 1000 % 2 == 0) r.bipolar() * all(loud) else @select(f32, r.bipolar() > all(0), all(loud * 0.8), all(-loud * 0.8));
            const hz = w.exp2(all(9.6) + r.bipolar() * all(if (wild) 5.3 else 0.01));
            const y = bank.tick(x, hz, &.{ .k = all(Core.top) * (all(0.5) + all(0.5) * @abs(r.bipolar())), .mode = number(mode), .rate = inner }, 2);
            for (if (Core == Sem) y else [1]V{y}) |v| try testing.expect(w.largest(v) < 200);
            hard += @intFromBool((if (Core == Sem) bank.core.rounds else bank.core.s.rounds) == vcf.most);
        }
        errdefer std.debug.print("{s} {t}: {d} of 12000 did not settle\n", .{ @typeName(Core), mode, hard });
        try testing.expect(hard <= 60);
        // A bad sample does not stay.
        const con = vcf.Control{ .k = all(Core.top / 4.0), .mode = number(mode), .rate = inner };
        _ = bank.tick(all(std.math.nan(f32)), all(1000), &con, 1);
        bank = .{ .core = bank.core };
        for (0..6000) |_| _ = bank.tick(all(0), all(1000), &con, 1);
        const y = bank.tick(all(0), all(1000), &con, 1);
        for (if (Core == Sem) y else [1]V{y}) |v| try testing.expect(w.largest(v) < 1e-3);
    };
}
test "twice the rate keeps these filters clean" {
    const x = try testing.allocator.create([bench.size]f32);
    defer testing.allocator.destroy(x);
    const Report = struct {
        fn f(comptime Core: type, k: f32, mode: Mode, loud: f32, to: *[bench.size]f32) f64 {
            var bank = vcf.Bank(Core){};
            for (0..bench.size + 4000) |i| {
                const t: f64 = @floatFromInt(i);
                const in = loud * Core.full * @sin(tau * @mod(1502 * t / bench.size, 1));
                const y = bank.tick(all(@floatCast(in)), all(6000), &.{ .k = all(k), .mode = number(mode), .rate = inner }, 2);
                if (i >= 4000) to[i - 4000] = (if (Core == Sem) y[0] else y)[0];
            }
            const s = bench.Spectrum.init(to);
            return db(s.between(1502) / s.level[1502]);
        }
    }.f;
    // A sine of 2.2 kHz, as loud as a full one at the jack, or twice and four
    // times that.
    var worst: [3]f64 = @splat(-200);
    inline for (.{ Ssm2040, Cem3320, Sem }) |Core| for ([_]Mode{ .low24, .band, .high }) |mode| {
        if (Core == Sem and mode != .low24) continue;
        for ([_]f32{ 1, 2, 4 }, &worst) |loud, *to| {
            to.* = @max(to.*, Report(Core, Core.top / 2.0, mode, loud, x));
        }
    };
    errdefer std.debug.print("{any}\n", .{worst});
    try testing.expect(worst[0] < -120 and worst[1] < -110 and worst[2] < -45);
}
