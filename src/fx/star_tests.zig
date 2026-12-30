//! Whether the compressors named after stars do what their models are chosen for, and
//! whether a harness finds the level of what goes through it.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const star = fx.star;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;
const Setting = struct { []const u8, i32 };

fn rig(kind: fx.Kind, settings: []const Setting) !t.Rig {
    var r = try t.Rig.init(kind);
    for (settings) |v| r.set(v[0], v[1]);
    return r;
}
fn kindOf(m: star.Model) fx.Kind {
    return std.meta.stringToEnum(fx.Kind, @tagName(m)).?;
}
fn db(y: []const Pair, hz: f32) f32 {
    return d.decibels(t.tone(y, hz, 0));
}
/// Runs an engine by itself at levels in dB, and returns what it takes off at the end.
fn down(p: *star.Press, level: f32, ms: f32) f32 {
    const n: usize = @intFromFloat(ms * rate / 1000);
    for (0..n) |_| p.follow(both(level), false);
    return p.cut[0];
}

test "every star holds a loud tone back by its ratio, also those that listen to themselves" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.sine(s.x, 1000, 1);
    for (std.enums.values(star.Model)) |m| {
        var p = star.Press.init();
        p.begin(.{ .model = m, .threshold = -20, .ratio = 4, .color = 0, .attack = 1, .release = 5000 }, rate);
        for (s.x, s.y) |x, *y| {
            p.follow(p.level(p.listen(x)), false);
            y.* = p.turn(x, both(0));
        }
        const got = db(s.y[rate..], 1000);
        errdefer std.debug.print("{t}: {d}\n", .{ m, got });
        // The tube gets there little by little, so 20 dB over is not yet all of it.
        if (m == .algol) try expect(got < -10 and got > -15) else try near(-15, got, 0.9);
    }
}
test "twenty to one is twenty to one, though the sound it hears is already held" {
    var p = star.Press.init();
    p.begin(.{ .model = .sirius, .threshold = -20, .ratio = 20, .attack = 0.1, .release = 100 }, rate);
    const a = down(&p, -10, 2000);
    const b = down(&p, 0, 2000);
    // 10 dB more go in and half of one comes out.
    try near(9.5, b - a, 0.05);
}
test "automatic release lets go of a hit soon and of a long tone late" {
    var after: [2]f32 = undefined;
    for (&after, [_]f32{ 40, 4000 }) |*v, ms| {
        var p = star.Press.init();
        p.begin(.{ .model = .polaris, .threshold = -20, .ratio = 4, .attack = 1, .release = 100, .automatic = true, .slow = 1200 }, rate);
        const most = down(&p, 0, ms);
        v.* = down(&p, -90, 300) / most;
    }
    errdefer std.debug.print("{any}\n", .{after});
    try expect(after[0] < 0.35 and after[1] > 0.6);
}
test "Altair gets to a louder sound sooner, and lets go by the same dB in each second" {
    var p = star.Press.init();
    for ([_]f32{ 10, 20, 30 }, [_]f32{ 15, 5, 3 }) |over, ms| {
        p = star.Press.init();
        p.begin(.{ .model = .altair, .threshold = -40, .ratio = 1000, .attack = 15, .release = 83.3 }, rate);
        var n: f32 = 0;
        while (p.cut[0] < 0.63 * over) : (n += 1) p.follow(both(over - 40), false);
        errdefer std.debug.print("{d} dB: {d} ms\n", .{ over, n * 1000 / rate });
        try near(ms, n * 1000 / rate, 0.12 * ms);
    }
    _ = down(&p, -10, 500);
    const from = p.cut[0];
    try near(12, from - down(&p, -90, 100), 0.2);
}
test "the light cell of Scorpius lets go of half at once, and glows on the longer it was lit" {
    var half: [2]f32 = undefined;
    var late: [2]f32 = undefined;
    for (&half, &late, [_]f32{ 300, 15000 }) |*h, *l, ms| {
        var p = star.Press.init();
        p.begin(.{ .model = .scorpius, .threshold = -20, .ratio = 4, .attack = 10, .release = 60 }, rate);
        const most = down(&p, 0, ms);
        h.* = down(&p, -90, 100) / most;
        l.* = down(&p, -90, 900) / most;
    }
    errdefer std.debug.print("{any} {any}\n", .{ half, late });
    for (half) |h| try expect(h > 0.4 and h < 0.7);
    try expect(late[1] > 1.4 * late[0]);
}
test "a variable tube is as loud as it is told, and bends the more the sooner it shuts" {
    const s = try t.Sound.init(rate / 4);
    defer s.deinit();
    var third: [4]f32 = undefined;
    for (std.enums.values(star.Tube), &third) |tube, *got| {
        for ([_]f32{ 0, 6, 12, 20, 30 }) |less| {
            t.sine(s.x, 1000, 0.001);
            for (s.x, s.y) |x, *y| y.* = tube.pair(both(less), 1, 0, x);
            try near(-60 - less, db(s.y, 1000), 0.15);
        }
        t.sine(s.x, 1000, 0.5);
        for (s.x, s.y) |x, *y| y.* = tube.pair(both(14), 2, 0, x);
        got.* = db(s.y, 3000) - db(s.y, 1000);
        // A pair that is alike has no even overtones, and one that is not has.
        try expect(db(s.y, 2000) - db(s.y, 1000) < -90);
        for (s.x, s.y) |x, *y| y.* = tube.pair(both(14), 2, 0.2, x);
        try expect(db(s.y, 2000) - db(s.y, 1000) > -60);
    }
    errdefer std.debug.print("{any}\n", .{third});
    try expect(third[@backingInt(star.Tube.sharp)] > third[@backingInt(star.Tube.remote)] + 3);
}
test "Procyon adds the overtones that it is asked for" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 500, 0.3);
    var over: [4][2]f32 = undefined;
    for (&over, 0..) |*o, harm| {
        var r = try rig(.procyon, &.{ .{ "CURVE", 0 }, .{ "HARM", @intCast(harm) }, .{ "COLOR", 50 }, .{ "CIRCUIT", 1 } });
        defer r.deinit();
        r.run(s.x, s.y, .{});
        const y = s.y[rate / 2 ..];
        for (o, [_]f32{ 1000, 1500 }) |*v, hz| v.* = db(y, hz) - db(y, 500);
    }
    errdefer std.debug.print("{any}\n", .{over});
    try expect(over[0][0] < -80 and over[1][0] > -40 and over[1][0] > over[1][1] + 6);
    try expect(over[2][1] > -45 and over[2][0] < -80);
    try expect(over[3][0] > -40 and over[3][1] > -45);
}
test "the supply of Canopus gives way under a loud sound and comes back" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.sine(s.x[0..rate], 100, 0.9);
    t.sine(s.x[rate..], 100, 0.05);
    var level: [2][2]f32 = undefined;
    for (&level, [_]i32{ 0, 100 }) |*l, sag| {
        var r = try rig(.canopus, &.{ .{ "THRESH", 0 }, .{ "RATIO", 15 }, .{ "SAG", sag }, .{ "COLOR", 70 }, .{ "IRON", 1 }, .{ "MAKEUP", 0 } });
        defer r.deinit();
        r.run(s.x, s.y, .{});
        l.* = .{ db(s.y[rate / 2 .. rate], 100), db(s.y[rate + rate / 2 ..], 100) };
    }
    errdefer std.debug.print("{any}\n", .{level});
    try expect(level[1][0] < level[0][0] - 1 and @abs(level[1][1] - level[0][1]) < 0.5);
}
test "Spica sees a peak coming" {
    const s = try t.Sound.init(rate / 2);
    defer s.deinit();
    @memset(s.x, both(0.05));
    t.sine(s.x[rate / 4 ..], 1000, 1);
    var most: [2]f32 = @splat(0);
    for (&most, [_]i32{ 0, 50 }) |*m, look| {
        var r = try rig(.spica, &.{ .{ "RATIO", 1000 }, .{ "ATTACK", 47 }, .{ "LOOK MS", look }, .{ "MAKEUP", 0 } });
        defer r.deinit();
        r.run(s.x, s.y, .{});
        for (s.y) |y| m.* = @max(m.*, d.loudest(y));
    }
    errdefer std.debug.print("{any}\n", .{most});
    try expect(most[0] > 0.45 and most[1] < 0.4 * most[0]);
}

/// Two hits a second that ring out.
fn hits(x: []Pair, hz: f32, level: f32) void {
    for (x, 0..) |*y, i| {
        const at = @as(f32, @floatFromInt(i % (rate / 2))) / rate;
        y.* = both(level * @exp(-at * 14) * @sin(std.math.tau * hz * at));
    }
}
test "a harness does the same to a soft track as to a loud one" {
    const s = try t.Sound.init(rate * 6);
    defer s.deinit();
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    for ([_]fx.Kind{ .perseids, .almanac }) |kind| {
        var most: [2]f32 = @splat(0);
        for (&most, [_]f32{ 0.9, 0.05 }) |*m, level| {
            hits(s.x, 180, level);
            // Without what bends, which does mind how loud it is.
            var r = try rig(kind, &.{.{ "COLOR", -100 }});
            defer r.deinit();
            r.run(s.x, s.y, .{ .env = env });
            for (env[4 * rate ..]) |e| m.* = @max(m.*, e * 24);
        }
        errdefer std.debug.print("{t}: {any}\n", .{ kind, most });
        try near(most[0], most[1], 0.3);
        try expect(most[0] > 2 and most[0] < 9);
    }
}
test "any star can be put into any harness, and stays near the level of the sound" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    hits(s.x, 180, 0.7);
    for ([_]fx.Kind{ .perseids, .almanac }) |kind| {
        const many: usize = if (kind == .perseids) fx.harness.drums.len else fx.harness.others.len;
        for (0..many) |h| for (0..star.Model.count + 1) |m| {
            var r = try rig(kind, &.{ .{ "HARNESS", @intCast(h) }, .{ "MODEL", @intCast(m) } });
            defer r.deinit();
            r.run(s.x, s.y, .{});
            const power = struct {
                fn f(x: []const Pair) f32 {
                    var sum: f32 = 0;
                    for (x) |v| sum += v[0] * v[0];
                    return 10 * @log10(sum);
                }
            }.f;
            const change = power(s.y[rate..]) - power(s.x[rate..]);
            errdefer std.debug.print("{t} {d} with {d}: {d} dB\n", .{ kind, h, m, change });
            try expect(@abs(change) < 7);
        };
    }
}
test "PUNCH lifts the front of a hit, BODY what follows, and TIGHT shortens the tail" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    hits(s.x, 180, 0.5);
    const Got = struct { front: f32, body: f32, tail: f32 };
    const run = struct {
        fn f(x: t.Sound, more: []const Setting) !Got {
            var r = try rig(.perseids, &.{ .{ "SQUEEZE", 0 }, .{ "COLOR", -100 }, .{ "DRY", -100 }, .{ "PUNCH", -25 }, .{ "BODY", -8 }, .{ "TIGHT", -100 } });
            defer r.deinit();
            for (more) |v| r.set(v[0], v[1]);
            r.run(x.x, x.y, .{});
            const y = x.y[3 * rate + d.Twice.delay ..];
            var g = Got{ .front = 0, .body = 0, .tail = 0 };
            for (y[0..480]) |v| g.front = @max(g.front, @abs(v[0]));
            for (y[4800..7200]) |v| g.body = @max(g.body, @abs(v[0]));
            for (y[16800..19200]) |v| g.tail = @max(g.tail, @abs(v[0]));
            return .{ .front = d.decibels(g.front), .body = d.decibels(g.body), .tail = d.decibels(g.tail) };
        }
    }.f;
    const plain = try run(s, &.{});
    const punch = try run(s, &.{.{ "PUNCH", 50 }});
    const body = try run(s, &.{.{ "BODY", 50 }});
    const tight = try run(s, &.{.{ "TIGHT", 75 }});
    errdefer std.debug.print("{any}\n{any}\n{any}\n{any}\n", .{ plain, punch, body, tight });
    try expect(punch.front > plain.front + 3 and @abs(punch.body - plain.body) < 1.5);
    try expect(body.body > plain.body + 4 and body.front < plain.front + 3);
    try expect(tight.tail < plain.tail - 10 and @abs(tight.front - plain.front) < 1);
}
test "a second sound can be the key of a harness, join it, or duck the sound" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    const side = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(side);
    t.sine(s.x, 440, 0.2);
    @memset(side, both(0));
    t.sine(side[rate..][0 .. rate / 2], 100, 0.8);
    var r = try rig(.perseids, &.{ .{ "SIDE IS", 2 }, .{ "DUCK DB", 200 }, .{ "DUCK MS", 50 } });
    defer r.deinit();
    r.run(s.x, s.y, .{ .side = side });
    const before = db(s.y[rate / 2 .. rate], 440);
    const under = db(s.y[rate + rate / 8 .. rate + rate / 2], 440);
    const later = db(s.y[rate + 7 * rate / 8 ..], 440);
    errdefer std.debug.print("{d} {d} {d}\n", .{ before, under, later });
    try near(-20, under - before, 1.5);
    try near(before, later, 1);
    // As the key alone, it is what is listened to, and nothing of it is heard.
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    for ([_]i32{ 0, 1 }) |role| {
        var k = try rig(.perseids, &.{ .{ "SIDE IS", role }, .{ "LEVEL", 1 }, .{ "THRESH", -300 }, .{ "KEY CUT", -100 } });
        defer k.deinit();
        k.run(s.x, s.y, .{ .side = side, .env = env });
        const quiet = env[rate - 1];
        try expect(env[rate + rate / 4] > 0.3);
        try expect(if (role == 0) quiet < 0.001 else quiet > 0.05);
        try expect(db(s.y[rate..][0 .. rate / 2], 100) < -45);
    }
}
test "CLIP holds the peaks and leaves what is soft" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    for ([_]f32{ 1, 0.02 }) |level| {
        t.sine(s.x, 200, level);
        var out: [2]f32 = undefined;
        for (&out, [_]i32{ 0, 100 }) |*o, clip| {
            var r = try rig(.perseids, &.{ .{ "SQUEEZE", 0 }, .{ "COLOR", -100 }, .{ "DRY", -100 }, .{ "CLIP", clip } });
            defer r.deinit();
            r.run(s.x, s.y, .{});
            o.* = 0;
            for (s.y[rate / 2 ..]) |y| o.* = @max(o.*, d.loudest(y));
        }
        errdefer std.debug.print("{any}\n", .{out});
        if (level == 1) try expect(out[1] < 0.27) else try near(out[0], out[1], 0.0002);
    }
}
