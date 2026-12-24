//! The small circuits of Sequential's synthesizers.
const std = @import("std");
const testing = std.testing;
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const p = @import("prophet.zig");
const bench = @import("bench.zig");
const Vco = @import("vco.zig");
const V = w.V;
const all = w.all;
const near = bench.near;
const tau = std.math.tau;
const Flags = @Vector(w.lanes, bool);
const Lanes = [w.lanes]f32;
const same: [3]V = @splat(@splat(1));

test "the envelope takes the times that the knobs say, at any speed" {
    const rate = 48000.0;
    // The last ones are eight times as fast, and half as fast.
    const faster: Lanes = .{ 1, 1, 1, 1, 1, 1, 8, 0.5 };
    const s = p.Adsr.setup(0.01, 0.1, 0.4, 0.2, rate, same);
    var e = p.Adsr{};
    var top: [w.lanes]f64 = @splat(0);
    var tenth: [w.lanes]f64 = @splat(0);
    const on: Flags = @splat(true);
    const off: Flags = @splat(false);
    for (0..48000) |i| {
        const y: Lanes = e.tick(&s, on, off, faster);
        const t = @as(f64, @floatFromInt(i + 1)) / rate;
        for (y, 0..) |v, k| {
            if (v == 1 and top[k] == 0) top[k] = t;
            // 2.13 times the resistor and the capacitor leave 0.119 of the way.
            if (top[k] > 0 and tenth[k] == 0 and v <= 0.4 + 0.6 * 0.1188) tenth[k] = t - top[k];
        }
    }
    for (top, tenth, faster) |a, d, f| {
        try near(0.01 / f, a, 0.0001);
        try near(0.1 / f, d, 0.0004);
    }
    const low: Lanes = e.tick(&s, on, off, faster);
    try near(0.4, low[0], 1e-5);
    var fades: [w.lanes]f64 = @splat(0);
    for (0..96000) |i| {
        const y: Lanes = e.tick(&s, off, off, faster);
        for (y, 0..) |v, k| if (fades[k] == 0 and v <= 0.4 * 0.1188) {
            fades[k] = @as(f64, @floatFromInt(i + 1)) / rate;
        };
    }
    for (fades, faster) |r, f| try near(0.2 / f, r, 0.0005);
    try testing.expectEqual(@as(Lanes, @splat(0)), @as(Lanes, e.tick(&s, off, off, faster)));
}
test "its attack is rounder than a straight line, as it only heads for 6.5 volts" {
    const s = p.Adsr.setup(0.1, 1, 1, 1, 48000, same);
    var e = p.Adsr{};
    var y: Lanes = undefined;
    for (0..2400) |_| y = e.tick(&s, @splat(true), @splat(false), all(1));
    // Half the time, and well over half the way.
    const half = 1.3 * (1 - @sqrt(0.3 / 1.3));
    try near(half, y[2], 1e-3);
}
test "slow times get to their end, and not only near it" {
    // Ten seconds, which single precision alone would never finish.
    const s = p.Adsr.setup(0.001, 10, 0.5, 10, 96000, same);
    var e = p.Adsr{};
    var y: Lanes = undefined;
    for (0..96000 * 12) |_| y = e.tick(&s, @splat(true), @splat(false), all(1));
    // After 1.2 times that, 0.078 of the way is left.
    try near(0.5 + 0.5 * @exp(-2.13 * 1.2), y[0], 5e-4);
}
test "a push at the trigger begins the attack again, but only while the gate is open" {
    const s = p.Adsr.setup(0.01, 0.05, 0.2, 0.05, 48000, same);
    var e = p.Adsr{};
    const up = Flags{ true, false, true, false, false, false, false, false };
    var y: Lanes = undefined;
    for (0..24000) |_| y = e.tick(&s, up, @splat(false), all(1));
    try near(0.2, y[0], 1e-3);
    // The third one is pushed, and the fourth one without a gate.
    const push = Flags{ false, false, true, true, false, false, false, false };
    var most: Lanes = @splat(0);
    for (0..4800) |_| {
        y = e.tick(&s, up, push, all(1));
        for (&most, y) |*a, b| a.* = @max(a.*, b);
    }
    try testing.expectEqual(1, most[2]);
    try testing.expect(most[0] < 0.21 and most[3] == 0);
    // Held down, it is only one push.
    try near(0.2, y[2], 0.05);
}
test "a voice that starts again goes on from where it is" {
    const s = p.Adsr.setup(0.05, 0.1, 0.8, 0.1, 48000, same);
    var e = p.Adsr{};
    for (0..9000) |_| _ = e.tick(&s, @splat(true), @splat(false), all(1));
    var last: Lanes = e.tick(&s, @splat(false), @splat(false), all(1));
    for (0..2000) |i| {
        const y: Lanes = e.tick(&s, @splat(i > 500), @splat(false), all(1));
        try testing.expect(@abs(y[0] - last[0]) < 0.01);
        last = y;
    }
}
test "an amplifier follows its voltage in two ways" {
    const x: V = .{ -1, 0, 0.25, 0.5, 0.75, 1, 2, 0.001 };
    const plain: Lanes = p.loudness(x, false);
    try testing.expectEqual(Lanes{ 0, 0, 0.25, 0.5, 0.75, 1, 1, 0.001 }, plain);
    const steep: Lanes = p.loudness(x, true);
    try testing.expect(steep[0] == 0 and steep[1] == 0);
    try near(1, steep[5], 1e-5);
    // Fifteen decibels for each quarter.
    try near(-15, bench.db(steep[4]), 0.05);
    try near(-30, bench.db(steep[3]), 0.3);
}
test "a voice is as loud at the sides as in the middle" {
    var x: f32 = -1.2;
    while (x <= 1.2) : (x += 0.05) {
        const y = p.sides(all(x));
        const at = std.math.clamp(x, -1, 1);
        try near(2, y[0][0] * y[0][0] + y[1][0] * y[1][0], 1e-4);
        try near(@sqrt(2.0) * @cos((at + 1) * std.math.pi / 4.0), y[0][0], 1e-4);
    }
    try testing.expectEqual(1, p.sides(all(0))[0][0]);
}
test "the stick shares four sounds out, and at each corner there is only one" {
    for ([_][2]f32{ .{ -1, 0 }, .{ 0, 1 }, .{ 1, 0 }, .{ 0, -1 } }, 0..) |at, i| {
        const y = p.stick(all(at[0]), all(at[1]));
        for (y, 0..) |v, k| try testing.expectEqual(@as(f32, if (i == k) 1 else 0), v[0]);
    }
    for (p.stick(all(0), all(0))) |v| try testing.expectEqual(0.25, v[0]);
    var r = w.Random.init(3);
    for (0..500) |_| {
        const y = p.stick(r.bipolar() * all(1.5), r.bipolar() * all(1.5));
        const sum: Lanes = y[0] + y[1] + y[2] + y[3];
        for (sum) |v| try near(1, v, 1e-6);
        for (y) |v| try testing.expect(@reduce(.Min, v) >= 0);
    }
}
test "the stick walks from point to point, around, and to and fro" {
    var s = p.Path.Setup{ .at = .{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 1 }, .{ -1, -1 } }, .pace = .{ 1, 0.1, 0.1, 0.1, 0.1 } };
    const Walk = struct {
        /// The points it passes, as numbers from 0 to 4.
        fn f(setup: *const p.Path.Setup, frames: usize, off: usize, out: *[64]u8) []const u8 {
            var path = p.Path{};
            var n: usize = 0;
            var last: ?u8 = null;
            for (0..frames) |i| {
                const now = path.tick(setup, 3, i < off, 1);
                const at: ?u8 = for (setup.at, 0..) |q, k| {
                    if (@abs(q[0] - now[0]) + @abs(q[1] - now[1]) < 1e-5) break @intCast(k + '0');
                } else null;
                if (at != null and at != last) {
                    out[n] = at.?;
                    n += 1;
                }
                if (at) |a| last = a;
            }
            return out[0..n];
        }
    }.f;
    var room: [64]u8 = undefined;
    try testing.expectEqualStrings("01234", Walk(&s, 200, 100, &room));
    // Let go on the way, it takes the shortest way to the end.
    try testing.expectEqualStrings("014", Walk(&s, 200, 16, &room));
    for ([_]struct { p.Path.Loop, []const u8 }{
        .{ .from0, "01230123012" },
        .{ .from1, "01231231231" },
        .{ .from2, "01232323232" },
        .{ .both0, "01232101232" },
        .{ .both1, "01232123212" },
        .{ .both2, "01232323232" },
    }) |x| {
        s.loop = x[0];
        const got = Walk(&s, 200, 104, &room);
        errdefer std.debug.print("{t}: {s}\n", .{ x[0], got });
        const n = @min(x[1].len, got.len - 2);
        try testing.expect(n >= 9);
        try testing.expectEqualStrings(x[1][0..n], got[0..n]);
        try testing.expectEqual('4', got[got.len - 1]);
    }
    // Other voices do not move with it, and nothing ever jumps by more than it may.
    var path = p.Path{};
    // Before the first key it rests at the last point.
    var last = path.tick(&s, 1, false, 1);
    var random = std.Random.DefaultPrng.init(4);
    const r = random.random();
    var open = false;
    s.pace = @splat(0.02);
    for (0..20000) |_| {
        if (r.uintLessThan(u32, 90) == 0) open = !open;
        if (r.uintLessThan(u32, 500) == 0) s.loop = r.enumValue(p.Path.Loop);
        const now = path.tick(&s, 1, open, 1);
        errdefer std.debug.print("{any} after {any}\n", .{ now, last });
        for (now, last) |a, b| try testing.expect(@abs(a - b) <= 0.0401);
        last = now;
    }
    try testing.expectEqual([2]f32{ 0, 0 }, path.voices[2].now);
}
test "a whole voice on one chip: its waves, its mixer and the filter that it moves by itself" {
    Vco.prepare();
    const rate = 48000.0;
    const Run = struct {
        fn f(s: *const p.Cem3394.Setup, hz: f32, k: f32, outside: f32, to: *[bench.size]f32) *bench.Spectrum {
            var chip = p.Cem3394.init(4);
            const times = p.Cem3394.over(rate);
            const cycles: [w.lanes]f64 = @splat(302.0 / @as(f64, bench.size));
            const width: Lanes = @splat(0.5);
            const con = vcf.Control{ .k = all(k), .rate = rate * @as(f32, @floatFromInt(times)) };
            for (0..bench.size + 4000) |i| {
                const other = outside * @sin(@as(f32, @floatCast(tau * @mod(1111 * @as(f64, @floatFromInt(i)) / bench.size, 1))));
                const y = chip.tick(s, &cycles, &width, all(other), all(hz), &con, times, rate, 0);
                if (i >= 4000) to[i - 4000] = y[6];
            }
            return bench.Spectrum.init(to);
        }
    }.f;
    const x = try testing.allocator.create([bench.size]f32);
    defer testing.allocator.destroy(x);
    // The levels of the data sheet, by the strength of the first partial.
    const wants = [_]struct { p.Cem3394.Wave, f32, f64 }{ .{ .triangle, 0, 250.0 / 200.0 * 8 / (std.math.pi * std.math.pi) }, .{ .saw, 0, 2.0 / std.math.pi }, .{ .off, 1, 0.8 * 4 / std.math.pi } };
    for (wants) |want| {
        const s = Run(&.{ .wave = want[0], .pulse = want[1] }, 18000, 0, 0, x);
        try near(want[2], s.level[302], 0.015);
        try testing.expect(bench.db(s.between(302)) < -80);
    }
    // In the middle both are at half, and at the end only the outside is left.
    var s = Run(&.{ .wave = .triangle, .balance = 0 }, 18000, 0, 1, x);
    try near(0.5, s.level[1111], 0.01);
    try near(0.5 * wants[0][2], s.level[302], 0.01);
    s = Run(&.{ .wave = .triangle, .balance = 1 }, 18000, 0, 1, x);
    try testing.expect(s.level[302] < 1e-4 and s.level[1111] > 0.98);
    // The resonance does not take as much of the bass as four poles would.
    const plain = Run(&.{ .wave = .saw }, 8000, 0, 0, x).level[302];
    const sharp = Run(&.{ .wave = .saw }, 8000, 3, 0, x).level[302];
    try testing.expect(sharp / plain > 0.35);
    // Moved by its own triangle, an outside tone gets sums and differences.
    s = Run(&.{ .wave = .off, .balance = 1, .wobble = 1 }, 1500, 0, 1, x);
    try testing.expect(s.level[1111 + 302] > 0.05 and s.level[1111 - 302] > 0.05);
    // Far beyond the cutoff it stops at nothing, and does not go wild.
    s = Run(&.{ .wave = .saw, .pulse = 1, .wobble = 2 }, 3000, 4.4, 0, x);
    for (x) |v| try testing.expect(@abs(v) < 12);
}
