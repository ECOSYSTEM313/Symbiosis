//! What the compressors, the ducker, the strings and the turning speaker of the
//! dynamics and physical modelling documents do to a sound.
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

fn rig(kind: fx.Kind, settings: []const Setting) !t.Rig {
    var r = try t.Rig.init(kind);
    for (settings) |v| r.set(v[0], v[1]);
    return r;
}
fn play(kind: fx.Kind, settings: []const Setting, s: t.Sound) !void {
    var r = try rig(kind, settings);
    defer r.deinit();
    r.run(s.x, s.y, .{});
}
fn db(y: []const Pair, hz: f32) f32 {
    return d.decibels(t.tone(y, hz, 0));
}

test "Boa also lifts what is quiet, drops it, and lifts what is loud, by its ratio" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const plain = [_]Setting{ .{ "THRESH", -200 }, .{ "RATIO", 20 }, .{ "KNEE", 0 }, .{ "MAKEUP", 0 }, .{ "DETECT", 1 }, .{ "RELEASE", 60 } };
    // The RMS of a sine at 0 dB is 3 dB lower. Each comes in 10 dB over or under.
    for ([_]struct { i32, f32, f32 }{ .{ 1, -27, 5 }, .{ 2, -27, -10 }, .{ 3, -7, 10 }, .{ 1, -7, 0 }, .{ 2, -7, 0 }, .{ 3, -27, 0 } }) |x| {
        t.sine(s.x, 1000, d.linear(x[1]));
        var r = try rig(.compressor, &plain);
        defer r.deinit();
        r.set("DOES", x[0]);
        r.run(s.x, s.y, .{});
        const got = db(s.y[rate / 2 ..], 1000) - x[1];
        errdefer std.debug.print("mode {d} at {d}: {d}\n", .{ x[0], x[1], got });
        try near(x[2], got, 0.4);
        // No further than it may.
        r.set("RANGE DB", 30);
        r.run(s.x, s.y, .{});
        try near(std.math.clamp(x[2], -3, 3), db(s.y[rate / 2 ..], 1000) - x[1], 0.4);
    }
}
test "the later knobs of Boa change nothing until they are turned, and nothing jumps when they are" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 300, 0.8);
    var r = try rig(.compressor, &.{ .{ "THRESH", -300 }, .{ "RELEASE", 500 } });
    defer r.deinit();
    r.run(s.x[0 .. rate / 2], s.y[0 .. rate / 2], .{});
    // The widest setting that still does the same thing.
    r.set("RANGE DB", 599);
    r.run(s.x[rate / 2 ..], s.y[rate / 2 ..], .{});
    var most: f32 = 0;
    for (s.y[rate / 2 - 200 .. rate / 2 + 2000], s.y[rate / 2 - 201 .. rate / 2 + 1999]) |a, b| most = @max(most, d.loudest(a - b));
    var usual: f32 = 0;
    for (s.y[rate / 4 .. rate / 4 + 2000], s.y[rate / 4 - 1 .. rate / 4 + 1999]) |a, b| usual = @max(usual, d.loudest(a - b));
    errdefer std.debug.print("{d} {d}\n", .{ most, usual });
    try expect(most < 1.15 * usual);
    try near(db(s.y[rate / 4 ..][0..9600], 300), db(s.y[3 * rate / 4 ..][0..9600], 300), 0.1);
}
test "hearing itself makes Boa quicker, HOLD keeps it down, and AUTO lets go of a long sound slowly" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    const after = struct {
        fn f(settings: []const Setting, sound: t.Sound, e: []f32) !void {
            var r = try rig(.compressor, &.{ .{ "THRESH", -300 }, .{ "RATIO", 80 }, .{ "ATTACK", 200 }, .{ "RELEASE", 50 } });
            defer r.deinit();
            for (settings) |v| r.set(v[0], v[1]);
            r.run(sound.x, sound.y, .{ .env = e });
        }
    }.f;
    t.sine(s.x, 1000, 0.7);
    @memset(s.x[rate..], both(0));
    try after(&.{.{ "RANGE DB", 599 }}, s, env);
    const slow = env[480];
    const gone = env[rate + rate / 5];
    try after(&.{.{ "LISTENS", 1 }}, s, env);
    errdefer std.debug.print("{d} {d}, {d}\n", .{ slow, env[480], gone });
    try expect(env[480] > 1.8 * slow and gone < 0.05);
    try after(&.{.{ "HOLD MS", 300 }}, s, env);
    try expect(env[rate + rate / 5] > 0.9 * env[rate - 1] and env[rate + rate / 2] < 0.1);
    try after(&.{.{ "AUTO", 1 }}, s, env);
    try expect(env[rate + rate / 5] > 0.4 * env[rate - 1]);
    // A single short peak is let go of at once.
    @memset(s.x[1000..], both(0));
    try after(&.{.{ "AUTO", 1 }}, s, env);
    try expect(env[rate / 4] < 0.06);
}

test "the bands of Five-Band Comp add up to the level that went in, and each is pressed for itself" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const calm = [_]Setting{ .{ "COLOR", 0 }, .{ "RATIO 1", 10 }, .{ "RATIO 2", 10 }, .{ "RATIO 3", 10 }, .{ "RATIO 4", 10 }, .{ "RATIO 5", 10 } };
    for ([_]f32{ 40, 90, 180, 280, 600, 1200, 2500, 5000, 9000 }) |hz| {
        t.sine(s.x, hz, 0.25);
        try play(.five_band_comp, &calm, s);
        errdefer std.debug.print("{d} Hz: {d}\n", .{ hz, db(s.y[rate / 2 ..], hz) - d.decibels(0.25) });
        try near(d.decibels(0.25), db(s.y[rate / 2 ..], hz), 0.3);
    }
    // A loud bass leaves a soft treble where it is.
    for (s.x, 0..) |*x, i| {
        const at = std.math.tau * @as(f32, @floatFromInt(i % rate)) / rate;
        x.* = both(0.7 * @sin(50 * at) + 0.01 * @sin(9000 * at));
    }
    try play(.five_band_comp, &(calm ++ [_]Setting{ .{ "THRESH 1", -300 }, .{ "RATIO 1", 100 } }), s);
    const bass = db(s.y[rate / 2 ..], 50) - d.decibels(0.7);
    const treble = db(s.y[rate / 2 ..], 9000) - d.decibels(0.01);
    errdefer std.debug.print("bass {d}, treble {d}\n", .{ bass, treble });
    try expect(bass < -15 and @abs(treble) < 0.5);
    // One band alone.
    try play(.five_band_comp, &(calm ++ [_]Setting{.{ "HEAR", 5 }}), s);
    try expect(db(s.y[rate / 2 ..], 50) < -90 and @abs(db(s.y[rate / 2 ..], 9000) - d.decibels(0.01)) < 1);
}
test "in Dual Compressor one compressor hears what the other leaves, or both work at the same sound" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 1000, 1);
    const plain = [_]Setting{ .{ "CELL A", 3 }, .{ "CELL B", 3 }, .{ "HEARS B", 0 }, .{ "THRESH A", -200 }, .{ "THRESH B", -200 }, .{ "RATIO A", 40 }, .{ "RATIO B", 40 }, .{ "COLOR", 0 }, .{ "MAKEUP", 0 }, .{ "BACK A", 100 }, .{ "BACK B", 100 } };
    var got: [4]f32 = undefined;
    for (&got, 0..) |*g, route| {
        var r = try rig(.dual_compressor, &plain);
        defer r.deinit();
        r.set("ROUTE", @intCast(route));
        r.run(s.x, s.y, .{});
        g.* = db(s.y[rate / 2 ..], 1000);
    }
    errdefer std.debug.print("{any}\n", .{got});
    // 15 dB of 20 go. Of the 5 that are left, the second takes another 3.75.
    try near(-18.75, got[0], 0.8);
    try near(-15 + 6, got[1], 0.8);
    try near(-30, got[2], 0.8);
    try near(-15, got[3], 0.8);
    // The sound as it was can come through beside them, at the same time.
    t.hiss(s.x, 3, 0.2);
    try play(.dual_compressor, &.{ .{ "DRY", 100 }, .{ "DB A", -600 }, .{ "MAKEUP", 0 } }, s);
    for (s.x[100 .. rate - 100], s.y[100 + d.Twice.delay .. rate - 100 + d.Twice.delay]) |x, y| try expect(d.loudest(x - y) < 1e-5);
}
test "the slower Dual Compressor hears, the less it cares for a short peak" {
    const s = try t.Sound.init(rate / 2);
    defer s.deinit();
    @memset(s.x, both(0));
    t.sine(s.x[4800..4900], 2000, 1);
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    var most: [3]f32 = @splat(0);
    for (&most, 0..) |*m, hears| {
        var r = try rig(.dual_compressor, &.{ .{ "ROUTE", 1 }, .{ "CELL A", 3 }, .{ "QUICK A", 0 }, .{ "HEARS A", @intCast(hears) }, .{ "THRESH B", 0 }, .{ "DB B", -600 } });
        defer r.deinit();
        r.run(s.x, s.y, .{ .env = env });
        for (env) |e| m.* = @max(m.*, e);
    }
    errdefer std.debug.print("{any}\n", .{most});
    try expect(most[0] > 1.5 * most[1] and most[1] > 1.3 * most[2]);
}

test "the curve of Drawn Ducker starts with the beat, a hit or a gate, and leaves the treble alone if it is told to" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    @memset(s.x, both(0.5));
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    {
        var r = try rig(.drawn_ducker, &.{ .{ "LASTS", 9 }, .{ "SOFT MS", 1 }, .{ "DEPTH DB", 200 } });
        defer r.deinit();
        r.clock.step = 120.0 / 60.0 / 48000.0;
        r.clock.playing = true;
        r.run(s.x, s.y, .{ .env = env });
        // A beat is half a second.
        for ([_]usize{ 0, 24000 }) |at| {
            try near(0.05, d.loudest(s.y[at + 700]), 0.004);
            try near(0.5, d.loudest(s.y[at + 23000]), 0.001);
        }
        try expect(env[12000] > env[6000] and env[6000] > env[2000]);
    }
    {
        var r = try rig(.drawn_ducker, &.{ .{ "START", 1 }, .{ "LASTS", 0 }, .{ "TIME MS", 200 } });
        defer r.deinit();
        const side = try alloc.alloc(Pair, s.x.len);
        defer alloc.free(side);
        @memset(side, both(0));
        t.sine(side[10000..14000], 60, 0.9);
        r.run(s.x, s.y, .{ .side = side, .env = env });
        try expect(env[9900] > 0.99 and env[10600] < 0.1 and env[10000 + 9600 + 500] > 0.99);
    }
    {
        var r = try rig(.drawn_ducker, &.{ .{ "START", 2 }, .{ "LASTS", 0 } });
        defer r.deinit();
        r.run(s.x[0..4800], s.y[0..4800], .{ .cv = 0, .env = env });
        try expect(env[4799] > 0.999);
        r.run(s.x[4800..9600], s.y[4800..9600], .{ .cv = 1, .env = env });
        try expect(env[1000] < 0.1);
    }
    for (s.x, 0..) |*x, i| {
        const at = std.math.tau * @as(f32, @floatFromInt(i % rate)) / rate;
        x.* = both(0.3 * @sin(50 * at) + 0.3 * @sin(5000 * at));
    }
    var flat: [16]Setting = undefined;
    var names: [16][4]u8 = undefined;
    for (&flat, &names, 1..) |*f, *n, i| f.* = .{ try std.fmt.bufPrint(n, "S {d}", .{i}), 0 };
    for ([_]struct { i32, f32, f32 }{ .{ 1, 50, 5000 }, .{ 2, 5000, 50 } }) |x| {
        var r = try rig(.drawn_ducker, &flat);
        defer r.deinit();
        for ([_]Setting{ .{ "ON", x[0] }, .{ "HZ", 500 }, .{ "DEPTH DB", 240 }, .{ "LASTS", 12 }, .{ "EVERY", 11 } }) |v| r.set(v[0], v[1]);
        r.clock.step = 120.0 / 60.0 / 48000.0;
        r.run(s.x, s.y, .{});
        const part = s.y[4800..][0..9600];
        errdefer std.debug.print("{d}: {d} {d}\n", .{ x[0], db(part, x[1]), db(part, x[2]) });
        try expect(db(part, x[1]) < d.decibels(0.3) - 18);
        try near(d.decibels(0.3), db(part, x[2]), 0.3);
    }
}

test "Spectral Comp presses what stands over its line, and lifts what lies under it but not silence" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const plain = [_]Setting{ .{ "TILT", 0 }, .{ "LINE DB", -300 }, .{ "ROOM DB", 0 }, .{ "MOST DB", 360 }, .{ "SHARP", 100 } };
    t.sine(s.x, 1000, 0.5);
    try play(.spectral_comp, &(plain ++ [_]Setting{.{ "RATIO", 200 }}), s);
    const pressed = db(s.y[rate / 2 ..], 1000);
    t.sine(s.x, 1000, 0.002);
    try play(.spectral_comp, &(plain ++ [_]Setting{.{ "LIFT", 100 }}), s);
    const lifted = db(s.y[rate / 2 ..], 1000);
    errdefer std.debug.print("{d} {d}\n", .{ pressed, lifted });
    try expect(pressed < -15 and lifted > -54 + 12);
    t.sine(s.x, 1000, 0.000003);
    try play(.spectral_comp, &(plain ++ [_]Setting{.{ "LIFT", 100 }}), s);
    try expect(db(s.y[rate / 2 ..], 1000) < -104);
}
test "Spectral Comp gives a sound the balance of another one, and keeps it when that one ends" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    t.hiss(s.x, 9, 0.2);
    const side = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(side);
    t.hiss(side, 11, 0.2);
    // The other one is dark.
    var low = d.Svf{};
    const setup = d.Svf.Setup.init(.high_shelf, 2000, 0.7, -12, rate);
    for (side) |*x| x.* = low.tick(&setup, x.*);
    @memset(side[2 * rate ..], both(0));
    var r = try rig(.spectral_comp, &.{ .{ "MODE", 2 }, .{ "LEARN S", 10 }, .{ "MOST DB", 240 }, .{ "SHARP", 0 }, .{ "RELEASE", 100 } });
    defer r.deinit();
    r.run(s.x, s.y, .{ .side = side });
    const band = struct {
        fn f(x: []const Pair, hz: f32) f32 {
            var a = d.Svf{};
            const b = d.Svf.Setup.init(.band, hz, 2, 0, rate);
            var sum: f64 = 0;
            for (x) |v| sum += std.math.pow(f64, a.tick(&b, v)[0], 2);
            return @floatCast(10 * std.math.log10(sum / @as(f64, @floatFromInt(x.len))));
        }
    }.f;
    for ([_]usize{ rate, 3 * rate }) |from| {
        const before = band(s.x[from..][0..rate], 8000) - band(s.x[from..][0..rate], 400);
        const after = band(s.y[from..][0..rate], 8000) - band(s.y[from..][0..rate], 400);
        errdefer std.debug.print("{d}: {d} {d}\n", .{ from, before, after });
        try near(-12, after - before, 2.5);
    }
}

test "the strings of Cobweb answer their own tones, longer than others, and die away" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    const answer = struct {
        fn f(settings: []const Setting, hz: f32, sound: t.Sound) !f32 {
            @memset(sound.x, both(0));
            t.sine(sound.x[0 .. rate / 2], hz, 0.3);
            var r = try rig(.cobweb, &.{ .{ "MIX", 100 }, .{ "LOOSE", 0 }, .{ "OCTAVE", 3 }, .{ "TUNING", 7 }, .{ "STRINGS", 3 } });
            defer r.deinit();
            for (settings) |v| r.set(v[0], v[1]);
            r.run(sound.x, sound.y, .{});
            return t.power(sound.y[3 * rate / 4 .. rate]);
        }
    }.f;
    const c3 = 130.8128;
    const own = try answer(&.{}, c3, s);
    const long = t.power(s.y[2 * rate .. 2 * rate + 12000]);
    const wrong = try answer(&.{}, c3 * 1.06, s);
    errdefer std.debug.print("own {d}, later {d}, wrong {d}\n", .{ own, long, wrong });
    try expect(own > 0.02 and own > 8 * wrong);
    try expect(long < 0.5 * own and long > 0.02 * own);
    // It sounds at the pitch of the string.
    _ = try answer(&.{}, c3, s);
    const y = s.y[rate / 2 + 4800 ..][0..48000];
    try expect(t.tone(y, c3, 0) > 20 * t.tone(y, c3 * 1.02, 0));
    _ = try answer(&.{.{ "RING MS", 200 }}, c3, s);
    try expect(t.power(s.y[2 * rate .. 2 * rate + 12000]) < 1e-4);
    // Rattling adds overtones, and stays in hand.
    _ = try answer(&.{ .{ "BUZZ", 100 }, .{ "DRIVE DB", 120 } }, c3, s);
    for (s.y) |v| try expect(d.loudest(v) < 8);
}
test "however its strings are set, Cobweb never grows by itself" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    @memset(s.x, both(0));
    t.hiss(s.x[0..2400], 4, 1);
    for ([_]i32{ 0, 100 }) |bridge| for ([_]i32{ 0, 100 }) |buzz| for ([_]i32{ 0, 100 }) |damp| for ([_]i32{ 1, 5 }) |octave| {
        try play(.cobweb, &.{ .{ "MIX", 100 }, .{ "BRIDGE", bridge }, .{ "BUZZ", buzz }, .{ "DAMP", damp }, .{ "OCTAVE", octave }, .{ "STRINGS", 16 }, .{ "RING MS", 30000 }, .{ "TUNING", 10 } }, s);
        const early = t.power(s.y[4800..][0..24000]);
        const later = t.power(s.y[rate..][0..24000]);
        const last = t.power(s.y[rate + 24000 ..]);
        errdefer std.debug.print("bridge {d} buzz {d} damp {d} octave {d}: {d} {d} {d}\n", .{ bridge, buzz, damp, octave, early, later, last });
        try expect(later <= 1.02 * early and last <= 1.02 * later);
    };
}

test "Maple Seed turns at the speed it is given, takes its time, and bends the pitch" {
    const s = try t.Sound.init(rate * 8);
    defer s.deinit();
    t.sine(s.x, 3000, 0.3);
    var r = try rig(.maple_seed, &.{ .{ "SPEED", 2 }, .{ "INERTIA", 0 }, .{ "DRIVE", 0 }, .{ "BOX", 0 }, .{ "DOPPLER", 0 }, .{ "NEAR", 80 } });
    defer r.deinit();
    r.run(s.x, s.y, .{});
    // How often the level goes up and down in the last four seconds.
    const env = try alloc.alloc(f32, 4 * rate);
    defer alloc.free(env);
    var level: f32 = 0;
    var mean: f64 = 0;
    for (env, s.y[4 * rate ..]) |*e, y| {
        level += (@abs(y[0]) - level) * 0.004;
        e.* = level;
        mean += level;
    }
    mean /= @floatFromInt(env.len);
    var turns: u32 = 0;
    var above = env[0] > mean;
    for (env) |e| {
        if (!above and e > 1.1 * mean) {
            above = true;
            turns += 1;
        } else if (above and e < 0.9 * mean) above = false;
    }
    errdefer std.debug.print("{d} turns in 4 s\n", .{turns});
    try expect(turns >= 26 and turns <= 28);
    // At rest it stands still. The jack makes it fast.
    r.set("SPEED", 1);
    r.set("DOPPLER", 100);
    r.run(s.x, s.y, .{});
    const still = db(s.y[7 * rate ..], 3000);
    r.run(s.x, s.y, .{ .cv = 1 });
    const spread = db(s.y[7 * rate ..], 3000);
    errdefer std.debug.print("{d} {d}\n", .{ still, spread });
    // A tone that is bent all the time has less at its own place.
    try expect(spread < still - 6 or spread < -20);
}
test "a sound on the left stays on the left where the middle and the edges are worked on apart" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    for (s.x, 0..) |*x, i| x.* = .{ 0.01 * @sin(std.math.tau * 440 * @as(f32, @floatFromInt(i)) / rate), 0 };
    // Nothing is loud enough to be turned down, so both have to come out as they were.
    for ([_]struct { fx.Kind, i32 }{ .{ .vintage_comp, 1 }, .{ .drawn_ducker, 1 }, .{ .drawn_ducker, 2 } }) |c| {
        var r = try rig(c[0], &.{.{ "SIDES", c[1] }});
        defer r.deinit();
        if (c[0] == .drawn_ducker) r.set("DEPTH DB", 0) else for ([_][]const u8{ "COLOR", "THRESH", "MAKEUP" }) |n| r.set(n, 0);
        r.run(s.x, s.y, .{});
        const y = s.y[rate / 2 ..];
        errdefer std.debug.print("{t}: {d} and {d}\n", .{ c[0], t.tone(y, 440, 0), t.tone(y, 440, 1) });
        try near(0.01, t.tone(y, 440, 0), 0.0006);
        try expect(t.tone(y, 440, 1) < 0.0002);
    }
}
