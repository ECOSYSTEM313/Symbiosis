//! Compares the circuits with the tables in Docs/EQS, and the sound with the curve.
const std = @import("std");
const d = @import("dsp.zig");
const h = @import("heirloom.zig");
const Pair = d.Pair;
const Band = h.Band;
const Plan = h.Plan;
const t = std.testing;
/// The documents work at four times the rate, where a filter is not yet squeezed.
const fine = 192000;
const clean = h.Amp{ .on = false };

fn expect(p: Plan, points: []const [2]f32, off: f32) !void {
    for (points) |x| t.expectApproxEqAbs(x[1], p.db(x[0]), off) catch |e| {
        std.debug.print("{t} at {d} Hz\n", .{ p.model, x[0] });
        return e;
    };
}
fn bell(hz: f32, db: f32, q: f32) Band {
    return .{ .kind = .bell, .hz = hz, .db = db, .q = q };
}
/// The level of a tone after the rack has settled.
fn level(r: *h.Rack, hz: f32, size: f32, rate: f32) f32 {
    const settle: usize = @intFromFloat(rate * 0.4);
    const turns = @max(4, @round(hz * 0.2));
    const frames: usize = @intFromFloat(@round(turns * rate / hz));
    var sum = [2]f64{ 0, 0 };
    for (0..settle + frames) |i| {
        const a = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
        const y = r.tick(@splat(@as(f32, @floatCast(@sin(a))) * size));
        if (i < settle) continue;
        sum[0] += y[0] * @sin(a);
        sum[1] += y[0] * @cos(a);
    }
    const much = @sqrt(sum[0] * sum[0] + sum[1] * sum[1]) * 2 / @as(f64, @floatFromInt(frames));
    return @floatCast(20 * @log10(much / size));
}
/// Something on every band of a model.
fn busy(model: h.Model) h.Panel {
    return .of(model, .{ .hz = .{ 100, 400, 2500, 9000 }, .db = .{ 6, 5, 4, -5 }, .q = .{ 1, 2 }, .high = 60, .low = 12000, .dip = 4 });
}
fn every(comptime f: fn (h.Model) anyerror!void) !void {
    for (std.enums.values(h.Model)) |m| f(m) catch |e| {
        std.debug.print("{t}\n", .{m});
        return e;
    };
}

test "heirloom circuits have the curves of the documents" {
    const one = struct {
        fn f(model: h.Model, b: Band) Plan {
            return .init(model, &.{b}, clean, fine);
        }
    }.f;
    // Half of the decibels at the frequency of a shelf.
    try expect(one(.oak73, .{ .kind = .low, .hz = 110, .db = 12 }), &.{ .{ 1, 12 }, .{ 110, 6 }, .{ 10000, 0 } }, 0.02);
    try expect(one(.oak73, .{ .kind = .high, .hz = 12000, .db = -12 }), &.{ .{ 20, 0 }, .{ 12000, -6 } }, 0.05);
    try expect(one(.oak81, bell(1000, 12, 0.9)), &.{ .{ 500, 4.469 }, .{ 1000, 12 } }, 0.02);
    try expect(one(.oak81, bell(1000, 12, 2.4)), &.{ .{ 500, 1.080 }, .{ 1000, 12 } }, 0.02);
    try expect(one(.brown_e, bell(100, 12, 0.7)), &.{.{ 50, 5.747 }}, 0.02);
    try expect(one(.black_e, bell(100, 12, 1)), &.{.{ 50, 3.964 }}, 0.02);
    // The further, the narrower.
    const small = one(.flint55, bell(1500, 4, 1));
    const large = one(.flint55, bell(1500, 12, 1));
    try t.expect(small.db(750) / small.db(1500) > 2 * large.db(750) / large.db(1500));
}
test "heirloom cuts fall as steeply as their order" {
    for ([_]h.Model{ .brown_e, .black_e, .oak73 }, [_]f32{ -12.30, -18.13, -18.13 }) |m, at| {
        const p = h.Panel.of(m, .{ .high = 80 });
        try expect(p.plan(m, clean, fine), &.{ .{ 40, at }, .{ 80, -3.01 }, .{ 2000, 0 } }, 0.02);
    }
}
test "heirloom bands on one node pull on each other" {
    // An idle neighbor, wherever its switch stands.
    for ([_]f32{ 250, 500, 1000, 2000 }, [_]f32{ 5.682, 5.524, 4.933, 3.777 }, [_]f32{ 11.993, 11.969, 11.862, 11.157 }) |hz, below, at|
        try expect(.init(.fern_a, &.{ bell(hz, 0, 1.05), bell(3000, 12, 1.25) }, clean, fine), &.{ .{ 2000, below }, .{ 3000, at } }, 0.03);
    try expect(.init(.fern_a, &.{ .{ .kind = .low, .hz = 150, .db = 6 }, bell(2000, 9, 1.05), bell(3000, -6, 1.25), .{ .kind = .high, .hz = 8000, .db = 5 } }, clean, fine), &.{ .{ 50, 5.366 }, .{ 1000, 2.291 }, .{ 2000, 7.051 }, .{ 3000, -1.785 }, .{ 8000, 2.469 } }, 0.05);
    try expect(.init(.clay_m5, &.{ bell(500, 6, 0.85), bell(1000, -6, 1.4), bell(3000, 6, 1.1) }, clean, fine), &.{ .{ 500, 5.024 }, .{ 1000, -3.717 }, .{ 1500, -0.748 }, .{ 3000, 5.695 } }, 0.03);
    try expect(.init(.clay_m5, &.{ bell(500, 6, 0.85), bell(500, -6, 1.4) }, clean, fine), &.{.{ 500, 0.493 }}, 0.03);
    // The knobs of the document are gain and width, so the widths are only close.
    try expect(.init(.basalt, &.{ .{ .kind = .low, .hz = 220, .db = 6.494, .q = 1.753 }, bell(560, -6.04, 2.475), bell(470, 5.846, 2.1), .{ .kind = .high, .hz = 1200, .db = 4.774, .q = 2.096 } }, clean, fine), &.{ .{ 80, 5.416 }, .{ 470, 2.432 }, .{ 560, -1.353 }, .{ 1200, -0.761 }, .{ 5000, 4.396 } }, 0.35);
}
test "heirloom program equalizer lifts and cuts the bass at once" {
    const boost = 20 * @log10(10.0 / (1 + 9 * (1 - 0.94 * 0.8)));
    const cut = 20 * @log10((10 + 24 * 0.25) / 10.0);
    try expect(.program(.{ .low = 60, .lift = boost }, clean, fine), &.{.{ 20, 9.158 }}, 0.05);
    const p = Plan.program(.{ .low = 60, .lift = boost, .cut = cut }, clean, fine);
    try expect(p, &.{ .{ 20, 5.737 }, .{ 60, 2.581 }, .{ 240, -1.118 } }, 0.05);
    try expect(.program(.{ .top = 10000, .fall = 20 * @log10(1.9) }, clean, fine), &.{.{ 16000, -4.612 }}, 0.1);
    try expect(.program(.{ .high = 8000, .peak = 11.58, .q = 2 }, clean, fine), &.{.{ 8000, 11.58 }}, 0.05);
}
test "heirloom cuts mirror lifts" {
    try every(struct {
        fn f(m: h.Model) !void {
            // Passive bridge/shunt models use different branches for boost and cut.
            if (m == .clay_m5 or m == .clay_p1 or m == .helios69) return;
            const up = [_]Band{ .{ .kind = .low, .hz = 100, .db = 7, .q = 1 }, bell(400, 5, 1), bell(2500, 9, 2), .{ .kind = .high, .hz = 8000, .db = 6, .q = 1 } };
            var down = up;
            for (&down) |*b| b.db = -b.db;
            const a = Plan.init(m, &up, clean, 48000);
            const b = Plan.init(m, &down, clean, 48000);
            for ([_]f32{ 30, 100, 300, 700, 2500, 7000, 15000 }) |hz| try t.expectApproxEqAbs(0, a.db(hz) + b.db(hz), 0.01);
        }
    }.f);
}
test "heirloom sound follows the curve at every rate" {
    try every(struct {
        fn f(m: h.Model) !void {
            for ([_]f32{ 44100, 96000 }) |rate| {
                const p = busy(m).plan(m, clean, rate);
                for ([_]f32{ 47, 100, 390, 1000, 2700, 9000, 15000 }) |hz| {
                    var r = h.Rack{};
                    r.set(p, true);
                    try t.expectApproxEqAbs(p.db(hz), level(&r, hz, 0.1, rate), 0.03);
                }
            }
        }
    }.f);
}
test "heirloom amplifiers keep the level and add to a loud sound" {
    try every(struct {
        fn f(m: h.Model) !void {
            for ([_]f32{ 0, 12 }) |drive| {
                const p = h.Panel.of(m, .{}).plan(m, .{ .db = drive }, 48000);
                var r = h.Rack{};
                r.set(p, true);
                const much = level(&r, 1000, 0.25, 48000);
                try t.expectApproxEqAbs(p.db(1000), much, 0.8);
                // Loud, and still in bounds.
                r = .{};
                r.set(p, true);
                try t.expect(level(&r, 1000, 1, 48000) < 1.5);
            }
        }
    }.f);
}
test "heirloom silence stays silent and nothing runs away" {
    try every(struct {
        fn f(m: h.Model) !void {
            var noise = d.Noise{};
            for ([_]f32{ 44100, 48000, 192000 }) |rate| {
                var r = h.Rack{};
                var k = h.Knobs{ .hz = .{ 500, 3000, 10000, 20000 }, .db = @splat(15), .bell = @splat(true), .q = @splat(6), .high = 500, .low = 3000, .dip = 15 };
                r.set(h.Panel.of(m, k).plan(m, .{ .db = 24 }, rate), true);
                // Turned from end to end all the while.
                for (0..60) |i| {
                    for (0..400) |_| {
                        const y = r.tick(noise.pair());
                        try t.expect(@abs(y[0]) < 200 and @abs(y[1]) < 200);
                    }
                    for (&k.db, 0..) |*x, n| x.* = if ((i + n) % 2 == 0) 15 else -15;
                    k.hz = if (i % 3 == 0) .{ 20, 80, 300, 1500 } else .{ 500, 3000, 10000, 20000 };
                    r.set(h.Panel.of(m, k).plan(m, .{ .db = 24 }, rate), false);
                }
                var last: Pair = @splat(1);
                for (0..@intFromFloat(rate * 3)) |_| last = r.tick(@splat(0));
                try t.expect(d.loudest(last) < 1e-3);
            }
        }
    }.f);
}
test "heirloom models change without a click" {
    // A low tone has no quick steps of its own.
    var r = h.Rack{};
    var phase: f32 = 0;
    var last: f32 = 0;
    var before: f32 = 0;
    var worst: f32 = 0;
    for (0..96000) |i| {
        if (i % 6000 == 0) {
            const n = i / 6000;
            const m: h.Model = @fromBackingInt(@intCast(n % h.Model.names.len));
            r.set(if (n % 5 == 4) null else busy(m).plan(m, .{}, 48000), i == 0);
        }
        // Twice more, while the first change still runs.
        if (i % 6000 == 300) r.set(busy(.fern_a).plan(.fern_a, .{}, 48000), false);
        if (i % 6000 == 310) r.set(busy(.clay_p1).plan(.clay_p1, .{}, 48000), false);
        phase = @mod(phase + 100.0 / 48000.0, 1);
        const y = r.tick(@splat(0.25 * @sin(std.math.tau * phase)))[0];
        const bend = @abs((y - last) - (last - before));
        if (i > 2000) worst = @max(worst, bend);
        before = last;
        last = y;
    }
    try t.expect(worst < 0.003);
}
test "heirloom panels snap to the switches and leave out what a model lacks" {
    const k = h.Knobs{ .hz = .{ 90, 800, 3000, 9000 }, .db = .{ 5, 4, 3, 2 }, .q = .{ 1, 3 }, .high = 100, .low = 11000 };
    const a = h.Panel.of(.oak73, k);
    try t.expectEqual(110, a.bands[0].hz);
    try t.expectEqual(.off, a.bands[1].kind);
    try t.expectEqual(3200, a.bands[2].hz);
    try t.expectEqual(12000, a.bands[3].hz);
    try t.expectEqual(80, a.high.?.hz);
    const b = h.Panel.of(.flint55, k);
    // Steps of the gain: 5 is between 4 and 6, and 3 between 2 and 4.
    try t.expect(b.bands[0].db == 4 or b.bands[0].db == 6);
    try t.expectEqual(2, b.bands[3].db);
    try t.expectEqual(2.4, h.Panel.of(.oak81, k).bands[2].q);
    // A peak only lifts, and the dip finds its place between the two.
    const c = h.Panel.of(.clay_m5, .{ .hz = .{ 90, 500, 2000, 9000 }, .db = .{ 5, -4, 3, 2 }, .dip = 4 });
    try t.expectEqual(0, c.bands[1].db);
    try t.expectEqual(1000, c.dip.hz);
    try t.expectEqual(-4, c.dip.db);
    const e = h.Panel.of(.clay_p1, .{ .db = .{ 6, 0, 0, 5 }, .hz = .{ 60, 400, 2000, 15000 }, .dip = 3 });
    try t.expectEqual(16000, e.program.?.high);
    try t.expectEqual(5, e.program.?.peak);
    try t.expectEqual(3, e.program.?.cut);
}
