//! Warble, measured by what it does to the pitch of a steady tone.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;
const Setting = struct { []const u8, i32 };
const still = [_]Setting{ .{ "WOW", 0 }, .{ "FLUTTER", 0 }, .{ "SCRAPE", 0 }, .{ "CHANCE", 0 } };

fn rig(settings: []const Setting) !t.Rig {
    var r = try t.Rig.init(.tape_wobble);
    for (still) |v| r.set(v[0], v[1]);
    for (settings) |v| r.set(v[0], v[1]);
    r.clock.step = r.clock.tempo / 60.0 / rate;
    return r;
}
/// The pitch of one side against `hz` in cents, once every 240 frames.
fn bend(y: []const Pair, side: usize, hz: f64, out: []f32) []f32 {
    const hop = 240;
    var last: f64 = 0;
    var n: usize = 0;
    while ((n + 2) * hop <= y.len and n < out.len) : (n += 1) {
        var re: f64 = 0;
        var im: f64 = 0;
        for (0..2 * hop) |i| {
            const at = n * hop + i;
            const w = 0.5 - 0.5 * @cos(std.math.tau * @as(f64, @floatFromInt(i)) / (2 * hop));
            const a = std.math.tau * @mod(hz * @as(f64, @floatFromInt(at)) / rate, 1);
            const v: [2]f32 = y[at];
            re += v[side] * @cos(a) * w;
            im -= v[side] * @sin(a) * w;
        }
        const phase = std.math.atan2(im, re);
        var turn = (phase - last) / std.math.tau;
        turn -= @round(turn);
        last = phase;
        out[n] = @floatCast(1200 * @log2(1 + turn * rate / hop / hz));
    }
    return out[@min(n, 1)..n];
}
fn most(x: []const f32) f32 {
    var a: f32 = 0;
    for (x) |v| a = @max(a, @abs(v));
    return a;
}

test "a tape that runs evenly changes nothing" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.hiss(s.x, 9, 0.5);
    for ([_]i32{ 0, 1, 2 }, [_]usize{ 384, 1200, 4320 }) |room, late| {
        var r = try rig(&.{.{ "ROOM", room }});
        defer r.deinit();
        try std.testing.expectEqual(late, fx.behind(.tape_wobble, r.values[0..fx.params(.tape_wobble).len], rate));
        for ([_]i32{ 100, 50 }) |mix| {
            r.set("MIX", mix);
            r.run(s.x, s.y, .{});
            for (s.x[9000 .. rate - late], s.y[9000 + late ..]) |x, y| try expect(d.loudest(x - y) < 1e-6);
        }
    }
}
test "a depth in cents is that depth at any rate" {
    const s = try t.Sound.init(rate * 8);
    defer s.deinit();
    t.sine(s.x, 1000, 0.5);
    var room: [1600]f32 = undefined;
    for ([_]i32{ 50, 200, 800 }) |hz| for ([_]i32{ 100, 500 }) |deep| {
        for ([_]i32{ 0, 1, 2, 3, 4 }) |shape| {
            // The room is too small for a slow sway that reaches far.
            if (hz == 50 and deep == 500 and shape == 3) continue;
            var r = try rig(&.{ .{ "WOW", deep }, .{ "WOW HZ", hz }, .{ "SHAPE", shape }, .{ "ROOM", 2 } });
            defer r.deinit();
            r.run(s.x, s.y, .{});
            const got = most(bend(s.y[rate..], 0, 1000, &room));
            const want = @as(f32, @floatFromInt(deep)) / 10;
            errdefer std.debug.print("{d} {d} {d}: {d}\n", .{ hz, deep, shape, got });
            try near(want, got, want * 0.12);
        }
    };
}
test "one reel moves every track alike, each time the song is played" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    const other = try alloc.alloc(Pair, s.y.len);
    defer alloc.free(other);
    t.sine(s.x, 700, 0.5);
    const all = [_]Setting{ .{ "WOW", 400 }, .{ "FLUTTER", 100 }, .{ "CHANCE", 60 }, .{ "SCRAPE", 50 }, .{ "SNAGS", 80 }, .{ "DROPS", 80 }, .{ "TILT", 50 } };
    var a = try rig(&all);
    defer a.deinit();
    a.clock.playing = true;
    a.clock.position = 37;
    a.run(s.x, s.y, .{});
    // This one has been running for a while, stops, and begins at the same bar.
    var b = try rig(&all);
    defer b.deinit();
    b.run(s.x, other, .{});
    b.clock.playing = true;
    b.clock.position = 37;
    b.run(s.x, other, .{ .block = 7 });
    for (s.y[6000..], other[6000..]) |x, y| try expect(d.loudest(x - y) < 1e-4);
    b.set("REEL", 2);
    b.clock.playing = false;
    b.run(s.x[0..640], other[0..640], .{});
    b.clock.playing = true;
    b.clock.position = 37;
    b.run(s.x, other, .{});
    var apart: f32 = 0;
    for (s.y[6000..], other[6000..]) |x, y| apart = @max(apart, d.loudest(x - y));
    try expect(apart > 0.3);
}
test "a loop of tape bends the same way on each pass" {
    // A bar lasts two seconds.
    const bar = rate * 2;
    const s = try t.Sound.init(bar * 8);
    defer s.deinit();
    t.sine(s.x, 1000, 0.5);
    var one: [400]f32 = undefined;
    var two: [400]f32 = undefined;
    for ([_]bool{ true, false }) |loops| {
        var r = try rig(&.{ .{ "WOW", 300 }, .{ "WOW HZ", 83 }, .{ "CHANCE", 70 }, .{ "FLUTTER", 80 }, .{ "SNAGS", 100 }, .{ "DROPS", 60 }, .{ "LOOP", @intFromBool(loops) } });
        defer r.deinit();
        r.clock.playing = true;
        r.run(s.x, s.y, .{});
        const a = bend(s.y[bar * 6 ..][0..bar], 0, 1000, &one);
        const b = bend(s.y[bar * 7 ..][0..bar], 0, 1000, &two);
        var off: f32 = 0;
        for (a, b) |x, y| off = @max(off, @abs(x - y));
        errdefer std.debug.print("{} {d}\n", .{ loops, off });
        try expect(if (loops) off < 0.5 else off > 10);
    }
}
test "treble does not flicker while the tape moves" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    for ([_]f32{ 5000, 12000, 16000 }, [_]f32{ 0.05, 0.05, 0.3 }) |hz, room| {
        t.sine(s.x, hz, 0.5);
        var r = try rig(&.{ .{ "WOW", 60 }, .{ "WOW HZ", 100 } });
        defer r.deinit();
        r.run(s.x, s.y, .{});
        var low: f32 = 1;
        var high: f32 = 0;
        var i: usize = rate / 2;
        while (i + 480 < s.y.len) : (i += 480) {
            const p = t.power(s.y[i..][0..480]);
            low = @min(low, p);
            high = @max(high, p);
        }
        errdefer std.debug.print("{d}: {d} dB\n", .{ hz, d.decibels(high / low) });
        try expect(d.decibels(high / low) < room);
    }
}
test "the sides move together, or against each other" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    t.sine(s.x, 1000, 0.5);
    var one: [800]f32 = undefined;
    var two: [800]f32 = undefined;
    for ([_]i32{ 0, 100 }) |spread| {
        var r = try rig(&.{ .{ "WOW", 200 }, .{ "WOW HZ", 100 }, .{ "SHAPE", 1 }, .{ "SPREAD", spread } });
        defer r.deinit();
        r.run(s.x, s.y, .{});
        const a = bend(s.y[rate..], 0, 1000, &one);
        const b = bend(s.y[rate..], 1, 1000, &two);
        for (a, b) |x, y| try expect(@abs(if (spread == 0) x - y else x + y) < 1);
    }
}
test "what the Pitch jack sends is what is heard" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    const env = try alloc.alloc(f32, s.y.len);
    defer alloc.free(env);
    t.sine(s.x, 1000, 0.5);
    var r = try rig(&.{ .{ "WOW", 500 }, .{ "WOW HZ", 150 }, .{ "CHANCE", 50 } });
    defer r.deinit();
    r.run(s.x, s.y, .{ .env = env });
    var room: [600]f32 = undefined;
    const heard = bend(s.y[rate..], 0, 1000, &room);
    for (heard, 1..) |x, n| try near(x, env[rate + n * 240 + 120] * 1200, 2.5);
}
test "snags, holes and a tilted head" {
    const s = try t.Sound.init(rate * 10);
    defer s.deinit();
    t.sine(s.x, 1000, 0.5);
    var room: [2000]f32 = undefined;
    {
        var r = try rig(&.{.{ "SNAGS", 100 }});
        defer r.deinit();
        r.run(s.x, s.y, .{});
        const x = bend(s.y[rate..], 0, 1000, &room);
        var deep: f32 = 0;
        for (x) |v| deep = @min(deep, v);
        try expect(deep < -40 and deep > -1200);
        // It catches up, and is then as before.
        var calm: usize = 0;
        for (x) |v| calm += @intFromBool(@abs(v) < 0.5);
        try expect(calm > x.len / 3);
    }
    {
        var r = try rig(&.{.{ "DROPS", 70 }});
        defer r.deinit();
        r.run(s.x, s.y, .{});
        var low: f32 = 1;
        var high: f32 = 0;
        var i: usize = rate;
        while (i + 480 < s.y.len) : (i += 480) {
            low = @min(low, t.power(s.y[i..][0..480]));
            high = @max(high, t.power(s.y[i..][0..480]));
        }
        try expect(low < high * 0.6 and high < 0.36);
    }
    {
        // Together in mono, the tops of the two sides cancel.
        t.sine(s.x, 6000, 0.5);
        var r = try rig(&.{.{ "TILT", 100 }});
        defer r.deinit();
        r.run(s.x, s.y, .{});
        for (s.y) |*y| y.* = both((y[0] + y[1]) / 2);
        try expect(t.power(s.y[rate..]) < 0.25);
    }
}
test "nothing tears when everything is turned up" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    t.sine(s.x, 200, 0.5);
    const steepest = 0.5 * std.math.tau * 200.0 / @as(f32, rate);
    for ([_]i32{ 0, 1, 2 }) |room| for ([_]f32{ -8, 0, 8 }) |cv| {
        var r = try rig(&.{ .{ "WOW", 2000 }, .{ "WOW HZ", 5 }, .{ "SHAPE", 3 }, .{ "CHANCE", 50 }, .{ "FLUTTER", 1000 }, .{ "SCRAPE", 100 }, .{ "SPREAD", 100 }, .{ "TILT", 100 }, .{ "SNAGS", 100 }, .{ "ROOM", room }, .{ "CV AMT", 100 } });
        defer r.deinit();
        r.run(s.x, s.y, .{ .cv = cv });
        for (s.y[rate / 2 .. s.y.len - 1], s.y[rate / 2 + 1 ..]) |a, b| {
            errdefer std.debug.print("{d} {d}: {d}\n", .{ room, cv, d.loudest(b - a) / steepest });
            try expect(d.loudest(b) < 0.6 and d.loudest(b - a) < 3 * steepest);
        }
    };
}
test "in time with the song" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    t.sine(s.x, 1000, 0.5);
    // A half note lasts a second at 120.
    const half = for (d.sync_names, 0..) |n, i| {
        if (std.mem.eql(u8, n, "1/2")) break i;
    } else unreachable;
    var r = try rig(&.{ .{ "WOW", 200 }, .{ "WOW HZ", 777 }, .{ "SHAPE", 1 }, .{ "SYNC", @intCast(half) } });
    defer r.deinit();
    r.clock.playing = true;
    r.run(s.x, s.y, .{});
    var room: [800]f32 = undefined;
    const x = bend(s.y, 0, 1000, &room);
    // Entry n is the pitch (n + 1) * 5 + 2.5 ms in.
    for (1..4) |k| {
        try near(20, x[k * 200 + 49], 1);
        try near(-20, x[k * 200 + 149], 1);
    }
}
