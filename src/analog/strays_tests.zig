//! The filters that go their own ways, and the tubes, against their equations.
const std = @import("std");
const testing = std.testing;
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const strays = @import("strays.zig");
const Tubes = @import("tubes.zig");
const bench = @import("bench.zig");
const Mode = strays.Mode;
const Bare = strays.Bare;
const Logic = strays.Logic;
const Bridge = strays.Bridge;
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
fn real(x: f64) Complex {
    return .init(x, 0);
}
fn check(comptime Core: type, comptime want: fn (Mode, f64, f64, Complex) Complex) !void {
    for ([_]f64{ 400, 5000 }) |cutoff| for ([_]f32{ 0, 0.5, 0.75 }) |knob| for (std.enums.values(Mode)) |mode| {
        const got = try bench.response(Core, .{ .k = all(knob), .mode = number(mode), .rate = inner }, cutoff, bench.tones);
        for (bench.tones, got) |hz, y| {
            errdefer std.debug.print("{s} {t}, {d} Hz of {d}, knob {d}\n", .{ @typeName(Core), mode, hz, cutoff, knob });
            const is = gain(want(mode, knob, cutoff, .init(0, bench.bent(hz, cutoff))));
            if (@abs(is - y) > 1e-3) try near(db(is), db(y), 0.08);
        }
    };
}
test "two bare amplifiers make a filter with two poles" {
    try check(Bare, struct {
        fn f(mode: Mode, knob: f64, _: f64, s: Complex) Complex {
            const d = Bare.brake * (1 - knob) - Bare.push;
            const over = switch (mode) {
                .low => real(1),
                .band => s,
                .high => s.mul(s),
                .both => s.mul(s).add(real(1)),
            };
            return over.div(poly(s, &.{ 1, d, 1 }));
        }
    }.f);
}
test "logic inverters do so as well, with a brake that depends on the frequency" {
    try check(Logic, struct {
        fn f(mode: Mode, knob: f64, cutoff: f64, s: Complex) Complex {
            const by = Logic.brake(all(@floatCast(knob)));
            // The corner of the brake, in terms of the filter's own.
            const turn = by.corner[0] / (2.0 * inner) / @tan(std.math.pi * cutoff / inner);
            const up: f64 = by.up[0];
            const down: f64 = by.down[0];
            const d = real(up).add(real((down - up) * turn).div(s.add(real(turn))));
            const p = s.mul(real(1 / @as(f64, Logic.bend)));
            const sum: f64 = Logic.gain.sum;
            const hold: f64 = Logic.gain.hold;
            const lag = Logic.lag * 2 * inner * @tan(std.math.pi * cutoff / inner) * Logic.bend;
            // The way around: p u1 = h, p u2 = hold u1, and the first inverter
            // adds up what comes back.
            const back = real(hold * hold).mul(real(1).add(real(lag / Logic.bend).mul(p).mul(real(Logic.bend)))).div(p).add(d.mul(real(hold)));
            const h = real(sum).div(real(1).add(back.mul(real(sum)).div(p)));
            const band = h.mul(real(hold)).div(p);
            const low = band.mul(real(hold)).div(p);
            return switch (mode) {
                .low => low,
                .band => band,
                .high => h,
                .both => low.add(h),
            };
        }
    }.f);
}
test "the bridge of diodes is three filters by where the sound comes in" {
    try check(Bridge, struct {
        fn f(mode: Mode, knob: f64, _: f64, s: Complex) Complex {
            // In terms of one capacitor and one pair.
            const p = s.mul(real(@sqrt(2.0)));
            const k = 1 + Bridge.least + knob;
            const under = poly(p, &.{ 1, 4 - 2 * k, 2 });
            const low = real(2);
            const band = p.mul(real(2));
            const high = p.mul(p.add(real(2)));
            const m = (switch (mode) {
                .low => low,
                .band => band,
                .high => high,
                .both => low.add(high),
            }).div(under);
            return m.mul(real(k)).div(real(1 + Bridge.least));
        }
    }.f);
}
test "two of them whistle at the end of the knob, and the logic one never does" {
    for ([_]Mode{ .low, .band, .high }) |mode| for ([_]bool{ false, true }) |whistles| {
        errdefer std.debug.print("{t} {}\n", .{ mode, whistles });
        try whistle(Bare, 1, mode, if (whistles) 1 else 0.96, whistles);
        try whistle(Bridge, 1 - Bridge.least, mode, if (whistles) 1.05 else 0.95, whistles);
        try whistle(Logic, 1, mode, 1, false);
    };
}
fn whistle(comptime Core: type, k: f32, mode: Mode, part: f32, whistles: bool) !void {
    var core = Core{};
    const g = w.tune(all(1000), inner) * all(Core.bend);
    var level: [2]f32 = .{ 0, 0 };
    var turns: f64 = 0;
    var last: f32 = 0;
    const long = 96000;
    for (0..2 * long) |i| {
        const y = core.tick(all(if (i < 20) 0.3 else 0), g, &.{ .k = all(k * part), .mode = number(mode), .rate = inner })[2];
        if (i > 1000) level[i / long] = @max(level[i / long], @abs(y));
        if (i >= long and last < 0 and y >= 0) turns += 1;
        last = y;
    }
    errdefer std.debug.print("{s}: {any}, {d} Hz\n", .{ @typeName(Core), level, turns });
    if (!whistles) return testing.expect(level[1] < 0.01 or level[1] < level[0] * 0.1);
    try testing.expect(level[1] > 1 and level[1] < 14);
    // A loud whistle is not where a quiet one would be, but near.
    try testing.expect(turns > 850 and turns < @as(f64, if (Core == Bridge) 1700 else 1200));
}
/// The same circuits once more for one voice, in small steps.
const Plain = struct {
    fn past(x: f64, rail: f64, by: f64) f64 {
        const soft = struct {
            fn f(v: f64, b: f64) f64 {
                return 0.5 * (v + @sqrt(v * v + b * b));
            }
        }.f;
        return std.math.sign(x) * (soft(@abs(x) - rail, by) - soft(-rail, by));
    }
    fn bare(q: [4]f64, x: f64, k: f64, _: f64) [5]f64 {
        const p = Bare.pair;
        const r = q[0] * q[0];
        const d = Bare.brake * (1 - k) - Bare.push * (1 - r) / (1 + r);
        return .{
            -(p * std.math.tanh((x + q[1] + d * q[0]) / p) + 8 * past(q[0], 11.5, 0.3)),
            p * std.math.tanh(q[0] / p) - 8 * past(q[1], 11.5, 0.3),
            0,
            0,
            -q[1],
        };
    }
    /// The amplifier's voltage has to be found before anything can flow.
    fn bridge(q: [4]f64, sound: f64, k: f64, _: f64) [5]f64 {
        const x = sound - past(sound, 13, 0.5);
        const pair = 2 * 1.752 * 0.02585;
        const m = q[2];
        const part = 1 / (Bridge.least + k);
        var lo: f64 = -2;
        var hi: f64 = 2;
        for (0..50) |_| {
            const u = (lo + hi) / 2;
            if (u * part + 2 * 2.52e-9 * 22e3 * std.math.sinh(u / (1.752 * 0.02585)) < m) lo = u else hi = u;
        }
        const back = m + lo;
        const a = q[0] + back;
        const b = q[1] + back;
        const la = @exp((a - x / 48) / pair);
        const ma = @exp((m - a) / pair);
        const bm = @exp((b - m) / pair);
        const rb = @exp((x / 48 - b) / pair);
        const y = back * 48 / (1 + Bridge.least);
        return .{ pair * (ma - la), pair * (rb - bm), pair * (bm - ma), 0, y - past(y, 13, 0.5) };
    }
    fn logic(q: [4]f64, x: f64, k: f64, second: f64) [5]f64 {
        const f = struct {
            fn hold(u: f64) f64 {
                const v = 0.93 * u;
                return v / std.math.pow(f64, 1 + std.math.pow(f64, @abs(v) / @as(f64, if (v > 0) 6.4 else 5.65), 4), 0.25);
            }
            fn sum(e: f64) f64 {
                const v = 0.84 * e;
                const n = v / @as(f64, if (v > 0) 5.85 else 5.5);
                return v / @sqrt(1 + n * n);
            }
        };
        const pair = 2 * 0.02585 / (0.9408 * 0.01626);
        const by = Logic.brake(all(@floatCast(k)));
        const b = f.hold(q[0] + 0.3979) - f.hold(0.3979);
        const l = f.hold(q[1] - 0.61) - f.hold(-0.61);
        const flow = pair * std.math.tanh(b / pair);
        const d = by.up[0] * b + (by.down[0] - by.up[0]) * q[2];
        const h = f.sum(0.4411 - (x + l + 0.93 * Logic.lag * second * flow + d)) - f.sum(0.4411);
        // The converters can push no further than this.
        const push = struct {
            fn stop(way: f64, u: f64) f64 {
                return if (way > 0 and u > 11.4 or way < 0 and u < -10.8) 0 else way;
            }
        };
        return .{ push.stop(pair * std.math.tanh(h / pair), q[0] + 0.3979), push.stop(flow, q[1] - 0.61), by.corner[0] / second * (b - q[2]), 0, -l };
    }
};
test "loud sounds go through them as the equations say" {
    const hz = 2000.0;
    inline for (.{ Bare, Bridge, Logic }, .{ Plain.bare, Plain.bridge, Plain.logic }, .{ 6.0, 5.0, 4.0 }) |Core, law, loud| for ([_]f64{ 0.2, 0.7 }) |k| {
        var filter = Core{};
        const g = w.tune(all(hz), inner) * all(Core.bend);
        const speed = @tan(std.math.pi * hz / @as(f64, inner)) * 2 * Core.bend;
        var q: [4]f64 = .{ 0, 0, 0, 0 };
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
                    s[n] = law(z, last + (x - last) * (@as(f64, @floatFromInt(j)) + ([_]f64{ 0, 0.5, 0.5, 1 })[n]) / fine, k, speed * inner);
                    if (n < 3) for (&z, q, s[n][0..4]) |*a, b, v| {
                        a.* = b + v * dt * ([_]f64{ 0.5, 0.5, 1 })[n];
                    };
                }
                for (&q, 0..) |*a, n| a.* += dt * (s[0][n] + 2 * s[1][n] + 2 * s[2][n] + s[3][n]) / 6;
            }
            last = x;
            const want = law(q, x, k, speed * inner)[4];
            const got = filter.tick(all(@floatCast(x)), g, &.{ .k = all(@floatCast(k)), .rate = inner });
            most = @max(most, @abs(want));
            worst = @max(worst, @abs(want - got[4]));
        }
        errdefer std.debug.print("{s}, knob {d}: off by {d:.4} of {d:.3}\n", .{ @typeName(Core), k, worst, most });
        try testing.expect(worst <= 0.04 * most);
    };
}
/// The second and third multiple of a sine, as parts of the first.
fn bends(comptime Core: type, peak: f64, k: f32) ![2]f64 {
    var f = Core{};
    const cycles = 341;
    const x = try testing.allocator.create([bench.size]f32);
    defer testing.allocator.destroy(x);
    for (0..bench.size + 8000) |i| {
        const t: f64 = @floatFromInt(i);
        const y = f.tick(all(@floatCast(peak * @sin(tau * @mod(cycles * t / bench.size, 1)))), w.tune(all(3000), inner) * all(Core.bend), &.{ .k = all(k), .rate = inner });
        if (i >= 8000) x[i - 8000] = y[0];
    }
    const s = bench.Spectrum.init(x);
    return .{ s.level[2 * cycles] / s.level[cycles], s.level[3 * cycles] / s.level[cycles] };
}
test "each of them bends a loud sound in its own way" {
    const logic = try bends(Logic, 5, 0.3);
    const bare = try bends(Bare, 7, 0.3);
    const bridge = try bends(Bridge, 7, 0.3);
    errdefer std.debug.print("{any} {any} {any}\n", .{ logic, bare, bridge });
    // The inverters do not end alike above and below.
    try testing.expect(logic[0] > 0.003 and logic[1] > 0.005);
    // The others have two equal halves.
    try testing.expect(bare[0] < 1e-3 and bare[1] > 0.01);
    try testing.expect(bridge[0] < 1e-3 and bridge[1] > 0.002);
    inline for (.{ Logic, Bare, Bridge }) |Core| try testing.expect((try bends(Core, 0.02, 0.3))[1] < 0.002);
}
test "nothing makes them blow up, and silence stays silent" {
    inline for (.{ Bare, Logic, Bridge }) |Core| for (std.enums.values(Mode)) |mode| {
        var r = w.Random.init(11);
        var bank = vcf.Bank(Core){};
        for (0..500) |_| try testing.expectEqual(0, w.largest(bank.tick(all(0), all(1000), &.{ .k = all(Core.top), .mode = number(mode), .rate = inner }, 2)));
        var hard: usize = 0;
        for (0..12000) |i| {
            const wild = i / 1000 % 3 == 0;
            const loud: f32 = 16 * Core.full;
            const x = if (i / 1000 % 2 == 0) r.bipolar() * all(loud) else @select(f32, r.bipolar() > all(0), all(loud * 0.8), all(-loud * 0.8));
            const hz = w.exp2(all(9.6) + r.bipolar() * all(if (wild) 5.3 else 0.01));
            const y = bank.tick(x, hz, &.{ .k = all(Core.top) * (all(0.5) + all(0.5) * @abs(r.bipolar())), .mode = number(mode), .rate = inner }, 2);
            try testing.expect(w.largest(y) < 200);
            hard += @intFromBool(bank.core.rounds == (if (Core == Bare) vcf.most else Core.rounds_most));
        }
        errdefer std.debug.print("{s} {t}: {d} of 12000 did not settle\n", .{ @typeName(Core), mode, hard });
        try testing.expect(hard <= 60);
        // A bad sample does not stay.
        const con = vcf.Control{ .k = all(0.2), .mode = number(mode), .rate = inner };
        _ = bank.tick(all(std.math.nan(f32)), all(1000), &con, 1);
        bank = .{ .core = bank.core };
        for (0..60000) |_| _ = bank.tick(all(0), all(1000), &con, 1);
        try testing.expect(w.largest(bank.tick(all(0), all(1000), &con, 1)) < 2e-3);
    };
}
test "twice the rate keeps them clean" {
    const x = try testing.allocator.create([bench.size]f32);
    defer testing.allocator.destroy(x);
    inline for (.{ Bare, Logic, Bridge }) |Core| for ([_]f64{ 0.5, 1 }, [_]f64{ -90, -70 }) |loud, limit| {
        var bank = vcf.Bank(Core){};
        for (0..bench.size + 8000) |i| {
            const t: f64 = @floatFromInt(i);
            const in = loud * Core.full * @sin(tau * @mod(1502 * t / bench.size, 1));
            const y = bank.tick(all(@floatCast(in)), all(6000), &.{ .k = all(0.4), .rate = inner }, 2);
            if (i >= 8000) x[i - 8000] = y[0];
        }
        const s = bench.Spectrum.init(x);
        const found = db(s.between(1502) / s.level[1502]);
        errdefer std.debug.print("{s} at {d}: {d:.1} dB\n", .{ @typeName(Core), loud, found });
        try testing.expect(found < limit);
    };
}

/// How often each tube starts over while the first one runs `cycles` times.
fn counts(setup: Tubes.Setup, cycles: f64, every: ?usize) [3]f64 {
    @import("joint.zig").prepare();
    var t = Tubes.init(5);
    var n: [3]f64 = @splat(0);
    var before: [3]f64 = @splat(0);
    const long: usize = @intFromFloat(960 / cycles);
    for (0..2 * long) |i| {
        _ = t.tick(&setup, cycles, if (every) |e| (if (i % e == 0) 0.5 else null) else null);
        for (&n, &before, t.tubes) |*sum, *last, tube| {
            if (i >= long and tube.v < last.*) sum.* += 1;
            last.* = tube.v;
        }
    }
    return n;
}
test "the tubes below light with every so many pushes, for all of the divisions" {
    for (1..25) |by| for ([_]f64{ 0, 0.5, 0.95 }) |curve| {
        const n = counts(.{ .by = .{ @floatFromInt(by), @floatFromInt(25 - by) }, .curve = curve }, 0.0123, null);
        errdefer std.debug.print("by {d}, curve {d}: {any}\n", .{ by, curve, n });
        try near(960, n[0], 1.01);
        try near(960 / @as(f64, @floatFromInt(by)), n[1], 1.01);
        try near(960 / @as(f64, @floatFromInt(25 - by)), n[2], 1.01);
    };
}
test "without a push they run free and flat, and a strong one lights them early" {
    const loose = counts(.{ .by = .{ 4, 7 }, .lock = 0 }, 0.01, null);
    try near(960.0 / 4.0 / Tubes.slack, loose[1], 1.5);
    try near(960.0 / 7.0 / Tubes.slack, loose[2], 1.5);
    const early = counts(.{ .by = .{ 4, 7 }, .lock = 2 }, 0.01, null);
    try near(960.0 / 3.0, early[1], 1.01);
    // The gas is unsure by less than what the push allows for.
    const hazy = counts(.{ .by = .{ 4, 7 }, .haze = 0.3 }, 0.01, null);
    try testing.expect(hazy[0] > 960 and hazy[0] < 990);
    try near(hazy[0] / 4, hazy[1], 4);
    // Something from outside takes the place of the first tube.
    const led = counts(.{ .by = .{ 4, 7 } }, 0.0099, 100);
    try near(960.0 * 0.99 / 0.99 / 0.99 * 0.99, led[0], 12);
    try near(led[0] / 4, led[1], 1.5);
}
test "the tubes are clean, centred, and as loud as other oscillators" {
    @import("joint.zig").prepare();
    const x = try testing.allocator.create([bench.size]f32);
    defer testing.allocator.destroy(x);
    for ([_]usize{ 0, 1, 2 }) |which| {
        var t = Tubes.init(5);
        const cycles = 1500;
        var sum: f64 = 0;
        var high: f32 = 0;
        for (0..bench.size * 2) |i| {
            const y = t.tick(&.{ .by = .{ 2, 5 } }, @as(f64, cycles) / bench.size, null);
            if (i < bench.size) continue;
            x[i - bench.size] = y[which];
            sum += y[which];
            high = @max(high, @abs(y[which]));
        }
        const s = bench.Spectrum.init(x);
        const own = ([_]usize{ 1500, 750, 300 })[which];
        errdefer std.debug.print("tube {d}: {d:.1} dB, mean {d}, peak {d}\n", .{ which, db(s.between(own) / s.level[own]), sum / bench.size, high });
        try testing.expect(db(s.between(own) / s.level[own]) < -75);
        try testing.expect(@abs(sum / bench.size) < 0.04 and high > 0.8 and high < 1.5);
    }
}
