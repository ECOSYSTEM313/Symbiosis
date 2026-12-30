//! Jet Stream and Tall Grass: copies of the sound whose distance keeps changing.
const std = @import("std");
const fx = @import("root.zig");
const T = @import("tests.zig");
const d = fx.dsp;
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

const Set = struct { []const u8, i32 };
fn rig(kind: fx.Kind, settings: []const Set) !T.Rig {
    var a = try T.Rig.init(kind);
    for (settings) |v| a.set(v[0], v[1]);
    return a;
}
/// The loudest and the quietest that a sine is, in pieces of 10 ms.
fn swing(y: []const Pair, side: usize) [2]f32 {
    var most: f32 = 0;
    var least: f32 = 100;
    var i: usize = 0;
    while (i + 480 <= y.len) : (i += 480) {
        var top: f32 = 0;
        for (y[i..][0..480]) |v| top = @max(top, @abs(@as([2]f32, v)[side]));
        most = @max(most, top);
        least = @min(least, top);
    }
    return .{ most, least };
}
const alone = [_]Set{ .{ "BALANCE", 0 }, .{ "COLOR", 0 }, .{ "ENV MOD", 0 }, .{ "STEREO", 0 } };

test "Jet Stream sweeps as often as its knob says, and in time with the song" {
    const s = try T.Sound.init(rate * 5);
    defer s.deinit();
    T.sine(s.x, 1000, 0.2);
    // One sweep a second, by the knob or as a note of two beats at 120.
    for ([_][2]i32{ .{ 100, 0 }, .{ 500, 11 } }) |v| {
        var a = try rig(.jet_stream, &alone);
        defer a.deinit();
        for ([_]Set{ .{ "MODEL A", 1 }, .{ "RATE A", v[0] }, .{ "SYNC A", v[1] }, .{ "REGEN A", 0 }, .{ "DEPTH A", 60 } }) |x| a.set(x[0], x[1]);
        a.clock.playing = true;
        a.clock.step = 2.0 / 48000.0;
        a.run(s.x, s.y, .{});
        const y = s.y[rate..];
        const w = swing(y, 0);
        try expect(w[0] > 0.17 and w[1] < 0.06);
        for (y[0 .. 3 * rate], y[rate..]) |one, next| try expect(d.loudest(one - next) < 0.02);
        // Half a sweep later it is somewhere else.
        var most: f32 = 0;
        for (y[0..rate], y[rate / 2 ..][0..rate]) |one, next| most = @max(most, d.loudest(one - next));
        try expect(most > 0.1);
    }
}
test "the two reels of Jet Stream meet, and then nothing is left of what is turned over" {
    const s = try T.Sound.init(rate * 2);
    defer s.deinit();
    T.hiss(s.x, 5, 0.3);
    for ([_]i32{ 0, 1, 2 }) |routing| {
        var a = try rig(.jet_stream, &alone);
        defer a.deinit();
        for ([_]Set{ .{ "ROUTING", routing }, .{ "MANUAL A", 50 }, .{ "DEPTH A", 0 }, .{ "REGEN A", -1 } }) |x| a.set(x[0], x[1]);
        a.run(s.x, s.y, .{});
        // Side by side, the other engine is there for the right ear.
        var left: f32 = 0;
        for (s.y[rate..]) |v| left = @max(left, @abs(v[0]));
        errdefer std.debug.print("routing {d}: {d}\n", .{ routing, left });
        try expect(left < 0.02);
        // With the settings it starts with, the sweep goes through that point.
        a.set("DEPTH A", 65);
        a.set("MANUAL A", 35);
        a.set("RATE A", 100);
        T.sine(s.x, 150, 0.3);
        a.run(s.x, s.y, .{});
        const w = swing(s.y[rate..], 0);
        try expect(w[1] < 0.1 * w[0]);
        T.hiss(s.x, 5, 0.3);
    }
}
test "the notches of Jet Stream lie where the delay says, at every rate" {
    // Nothing moves: 0.4 ms times the ratio of its ends, to the power of the knob.
    const ms = 0.4 * std.math.pow(f64, 11.5 / 0.4, 0.5);
    for ([_]f32{ 44100, 48000, 96000, 192000 }) |hz| {
        const n: usize = @intFromFloat(hz);
        var values: [64]f32 = undefined;
        for (fx.params(.jet_stream), 0..) |p, i| values[i] = @floatFromInt(p.initial);
        for (alone ++ [_]Set{ .{ "MODEL A", 1 }, .{ "MODEL B", 1 }, .{ "MANUAL A", 50 }, .{ "DEPTH A", 0 }, .{ "REGEN A", 0 } }) |v| for (fx.params(.jet_stream), 0..) |p, i| if (std.mem.eql(u8, p.name, v[0])) {
            values[i] = @floatFromInt(v[1]);
        };
        const list = values[0..fx.params(.jet_stream).len];
        for ([_]f64{ 0.5, 1.0 }, [_]f32{ 0, 0.3 }) |turns, want| {
            const one = try fx.create(alloc, .jet_stream, hz);
            defer fx.destroy(one, alloc);
            const tone = turns / ms * 1000;
            const clock = fx.Clock{ .rate = hz, .frames = 64 };
            var i: usize = 0;
            var top: f32 = 0;
            while (i < n / 2) : (i += 64) {
                var x: [64]Pair = undefined;
                var y: [64]Pair = undefined;
                for (&x, i..) |*v, k| v.* = both(@floatCast(0.3 * @sin(std.math.tau * tone * @as(f64, @floatFromInt(k)) / hz)));
                fx.begin(one, list, &clock);
                fx.run(one, list, &.{ .audio = &x, .clock = &clock }, &y, null);
                if (i > n / 4) for (y) |v| {
                    top = @max(top, d.loudest(v));
                };
            }
            errdefer std.debug.print("{d} Hz, {d} turns: {d}\n", .{ hz, turns, top });
            try near(want, top, 0.02);
        }
    }
}
/// How far a slow sine is from the line through its neighbours, at the most. A jump of
/// the delay shows there, and one of the level too.
fn corner(y: []const Pair) f32 {
    var most: f32 = 0;
    for (y[1 .. y.len - 1], y[0 .. y.len - 2], y[2..]) |v, a, b| most = @max(most, d.loudest(v + v - a - b));
    return most;
}
test "nothing clicks while the knobs of Jet Stream are turned" {
    const s = try T.Sound.init(rate);
    defer s.deinit();
    T.sine(s.x, 150, 0.4);
    for ([_][]const u8{ "MANUAL A", "MANUAL B", "DEPTH A", "REGEN B", "CROSS FB", "BALANCE" }) |name| for (0..5) |model| {
        var a = try rig(.jet_stream, &.{ .{ "COLOR", 0 }, .{ "ROUTING", 3 }, .{ "LFO SHAPE", 3 }, .{ "RATE A", 300 }, .{ "MODEL A", @intCast(model) }, .{ "MODEL B", @intCast(model) } });
        defer a.deinit();
        const p = for (fx.params(.jet_stream)) |p| {
            if (std.mem.eql(u8, p.name, name)) break p;
        } else unreachable;
        for (0..10) |k| {
            a.set(name, if (k % 2 == 0) p.min else p.max);
            a.run(s.x[k * 4800 ..][0..4800], s.y[k * 4800 ..][0..4800], .{});
        }
        const worst = corner(s.y[2400..]);
        errdefer std.debug.print("{s} of model {d}: {d}\n", .{ name, model, worst });
        try expect(worst < 0.02);
    };
}
test "Jet Stream stays in bounds with everything fed back, and falls silent again" {
    const s = try T.Sound.init(rate * 8);
    defer s.deinit();
    T.hiss(s.x[0..rate], 5, 0.8);
    for (0..4) |routing| for (0..5) |model| {
        var a = try rig(.jet_stream, &.{ .{ "ROUTING", @intCast(routing) }, .{ "MODEL A", @intCast(model) }, .{ "MODEL B", @intCast((model + 1) % 5) }, .{ "REGEN A", 98 }, .{ "REGEN B", -98 }, .{ "CROSS FB", 90 }, .{ "COLOR", @intCast(model) }, .{ "LOW CUT", 20 } });
        defer a.deinit();
        a.run(s.x, s.y, .{});
        var top: f32 = 0;
        for (s.y) |v| top = @max(top, d.loudest(v));
        const last = T.power(s.y[s.y.len - 4800 ..]);
        errdefer std.debug.print("routing {d}, model {d}: {d}, then {d}\n", .{ routing, model, top, last });
        try expect(top > 0.3 and top < 6);
        try expect(last < 0.0001);
    };
}

test "Tall Grass can be built from any of its parts, stays in bounds and falls silent" {
    const s = try T.Sound.init(rate * 5);
    defer s.deinit();
    T.hiss(s.x[0..rate], 5, 0.5);
    for (0..8) |model| for (0..8) |line| {
        var a = try rig(.tall_grass, &.{ .{ "MODEL A", @intCast(model) }, .{ "LINE A", @intCast(line) }, .{ "MOTION A", @intCast((model + line) % 6) }, .{ "WIRING A", @intCast((model + 2 * line) % 5) }, .{ "MODEL B", @intCast(7 - model) }, .{ "ROUTING", @intCast(line % 4) }, .{ "FEEDBACK", if (model % 2 == 0) 90 else -90 }, .{ "DRIVE DB", 24 }, .{ "DEPTH A", 100 }, .{ "COLOR", @intCast(model % 5) } });
        defer a.deinit();
        a.run(s.x, s.y, .{});
        var top: f32 = 0;
        for (s.y) |v| top = @max(top, d.loudest(v));
        const last = T.power(s.y[s.y.len - 4800 ..]);
        errdefer std.debug.print("model {d}, line {d}: {d}, then {d}\n", .{ model, line, top, last });
        try expect(top > 0.3 and top < 5);
        try expect(last < 0.0001);
    };
}
test "each machine of Tall Grass is about as loud as the sound itself, and bends the pitch" {
    const s = try T.Sound.init(rate * 4);
    defer s.deinit();
    for (0..8) |model| {
        const settings = [_]Set{ .{ "MODEL A", @intCast(model) }, .{ "BLEND", 0 }, .{ "MIX", 100 } };
        var a = try rig(.tall_grass, &settings);
        defer a.deinit();
        T.hiss(s.x, 5, 0.3);
        // Both ears get the same here, so that nothing is lost in the middle.
        for (s.x) |*v| v.* = both(v[0]);
        a.run(s.x, s.y, .{});
        const loud = d.decibels(T.power(s.y[rate..]) / T.power(s.x[rate..]));
        // A tone that is bent is no longer all at its own pitch.
        T.sine(s.x, 2000, 0.3);
        a.run(s.x, s.y, .{});
        const left = T.tone(s.y[rate..], 2000, 0) / 0.3;
        errdefer std.debug.print("model {d}: {d} dB, {d} of the tone\n", .{ model, loud, left });
        try expect(loud > -7 and loud < 1);
        try expect(left < 0.7);
    }
}
test "the chips and coils of Tall Grass are as late as they should be" {
    const s = try T.Sound.init(rate / 2);
    defer s.deinit();
    s.x[9600] = both(1);
    // 5.5 ms, twice that, and at the most a clock of 200 kHz: 2048 samples in 10.24 ms.
    // Eighteen coils of 50 us each take 0.9 ms, and the wheel stands in their middle. The
    // filter for the tone adds the rest.
    for ([_]struct { i32, i32, i32, f32 }{ .{ 3, 100, 0, 5.5 }, .{ 3, 200, 0, 11 }, .{ 4, 100, 0, 10.24 }, .{ 5, 100, 0, 5.5 }, .{ 7, 100, 0, 5.5 }, .{ 6, 100, 100, 0.6 } }) |v| {
        var a = try rig(.tall_grass, &.{ .{ "MODEL A", 1 }, .{ "LINE A", v[0] }, .{ "TIME A", v[1] }, .{ "DEPTH A", v[2] }, .{ "MOTION A", 5 }, .{ "SPEED A", 1000 }, .{ "BLEND", 0 }, .{ "MIX", 100 }, .{ "LOW CUT", 20 } });
        defer a.deinit();
        // What they let through at the top comes late.
        if (v[0] == 6) a.set("TONE HZ", 3000);
        a.run(s.x, s.y, .{});
        // The middle of what arrives.
        var sum: f64 = 0;
        var all: f64 = 0;
        for (s.y[9600..11600], 0..) |y, i| {
            const w: f64 = y[0] * y[0];
            sum += w * @as(f64, @floatFromInt(i));
            all += w;
        }
        const ms = sum / all * 1000 / rate;
        errdefer std.debug.print("line {d}: {d} ms instead of {d}\n", .{ v[0], ms, v[3] });
        // The filters around a chip take a little, too.
        try near(v[3], ms, 0.25);
    }
}
test "nothing clicks while Tall Grass is rebuilt and its knobs are turned" {
    const s = try T.Sound.init(rate);
    defer s.deinit();
    T.sine(s.x, 150, 0.4);
    for ([_]struct { []const u8, i32, i32 }{ .{ "LINE A", 1, 7 }, .{ "LINE A", 6, 3 }, .{ "WIRING A", 1, 4 }, .{ "MODEL B", 0, 7 }, .{ "TIME A", 25, 400 }, .{ "DEPTH B", 0, 100 }, .{ "BLEND", 0, 100 }, .{ "MOTION A", 1, 5 } }) |v| {
        var a = try rig(.tall_grass, &.{});
        defer a.deinit();
        for (0..10) |k| {
            a.set(v[0], if (k % 2 == 0) v[1] else v[2]);
            a.run(s.x[k * 4800 ..][0..4800], s.y[k * 4800 ..][0..4800], .{});
        }
        const worst = corner(s.y[2400..]);
        errdefer std.debug.print("{s} from {d} to {d}: {d}\n", .{ v[0], v[1], v[2], worst });
        try expect(worst < 0.02);
    }
}
test "the slow wave of Tall Grass follows the song" {
    const s = try T.Sound.init(rate * 4);
    defer s.deinit();
    T.sine(s.x, 1000, 0.2);
    var a = try rig(.tall_grass, &.{ .{ "MODEL A", 1 }, .{ "LINE A", 7 }, .{ "SYNC A", 11 }, .{ "BLEND", 0 } });
    defer a.deinit();
    a.clock.playing = true;
    a.clock.step = 2.0 / 48000.0;
    a.run(s.x, s.y, .{});
    for (s.y[rate .. 3 * rate], s.y[2 * rate ..]) |one, next| try expect(d.loudest(one - next) < 0.02);
    const w = swing(s.y[rate..], 0);
    try expect(w[1] < 0.5 * w[0]);
}
test "an engine of Tall Grass that rested wakes between two looks at its wave, without a click" {
    const s = try T.Sound.init(rate);
    defer s.deinit();
    T.sine(s.x, 150, 0.4);
    // The second engine is never built at first, then it is, rests and is built again.
    for ([_]i32{ 0, 50 }) |first| {
        var a = try rig(.tall_grass, &.{.{ "BLEND", first }});
        defer a.deinit();
        // Pieces of 100 frames begin between two looks, which come every 8 frames.
        var i: usize = 0;
        while (i + 100 <= s.x.len) : (i += 100) {
            if (i == 4500) a.set("BLEND", 0);
            if (i == 24500) a.set("BLEND", 50);
            a.run(s.x[i..][0..100], s.y[i..][0..100], .{});
        }
        for (s.y) |v| try expect(std.math.isFinite(v[0]) and std.math.isFinite(v[1]) and d.loudest(v) < 2);
        // Both are heard at the end, which is not the sound of the first one alone.
        var single = try rig(.tall_grass, &.{.{ "BLEND", 0 }});
        defer single.deinit();
        const y = try alloc.alloc(Pair, s.x.len);
        defer alloc.free(y);
        single.run(s.x, y, .{});
        var apart: f32 = 0;
        for (s.y[rate - 4800 ..], y[rate - 4800 ..]) |both_of_them, one| apart = @max(apart, d.loudest(both_of_them - one));
        const worst = corner(s.y[2400..]);
        errdefer std.debug.print("BLEND {d} at first: {d} apart, corner {d}\n", .{ first, apart, worst });
        try expect(apart > 0.05);
        try expect(worst < 0.02);
    }
}
