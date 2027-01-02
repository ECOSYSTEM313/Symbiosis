//! What the vintage compressor, the passive EQ, the drawn steps, the drive in
//! three bands, the time bender and the two that work on spectra do to a sound.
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

test "every cell of Vintage Comp settles at the level that its ratio says" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 1000, 1);
    for ([_]usize{ 0, 1, 3, 4 }) |cell| {
        try play(.vintage_comp, &.{ .{ "CELL", @intCast(cell) }, .{ "COLOR", 0 }, .{ "MAKEUP", 0 }, .{ "RELEASE", 100 }, .{ "ATTACK", 0 }, .{ "THRESH", -200 }, .{ "RATIO", 40 } }, s);
        const got = db(s.y[rate / 2 ..], 1000);
        errdefer std.debug.print("cell {d}: {d}\n", .{ cell, got });
        // 20 dB over, of which a quarter stays.
        try near(-15, got, 1.6);
    }
}
test "a tube turns down more steeply the further it is over, and a light cell lets go in two steps" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    var gone: [3]f32 = undefined;
    for (&gone, [_]f32{ 0.2, 0.4, 0.8 }) |*g, level| {
        t.sine(s.x, 1000, level);
        try play(.vintage_comp, &.{ .{ "CELL", 2 }, .{ "COLOR", 0 }, .{ "MAKEUP", 0 }, .{ "ATTACK", 0 }, .{ "THRESH", -200 }, .{ "RATIO", 100 } }, s);
        g.* = d.decibels(level) - db(s.y[rate..], 1000);
    }
    errdefer std.debug.print("{any}\n", .{gone});
    try expect(gone[1] - gone[0] > 1.2 and gone[2] - gone[1] > gone[1] - gone[0] + 0.3);
    // A second of a loud tone, then a soft one.
    t.sine(s.x, 1000, 0.8);
    for (s.x[rate..]) |*x| x.* *= both(0.02);
    var r = try rig(.vintage_comp, &.{ .{ "CELL", 1 }, .{ "COLOR", 0 }, .{ "MAKEUP", 0 }, .{ "THRESH", -300 }, .{ "RATIO", 60 }, .{ "RELEASE", 0 } });
    defer r.deinit();
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    r.run(s.x, s.y, .{ .env = env });
    const top = env[rate - 1];
    const soon = env[rate + rate / 5];
    const late = env[rate + 9 * rate / 10];
    errdefer std.debug.print("{d} {d} {d}\n", .{ top, soon, late });
    try expect(soon < 0.75 * top and soon > 0.2 * top);
    try expect(late < 0.92 * soon and late > 0.02 * top);
}
test "the cells of Vintage Comp bend more the further they turn down, and only with color" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 200, 0.7);
    const bent = struct {
        fn f(cell: i32, color: i32, thresh: i32, sound: t.Sound) !f32 {
            try play(.vintage_comp, &.{ .{ "CELL", cell }, .{ "COLOR", color }, .{ "THRESH", thresh }, .{ "RELEASE", 100 }, .{ "ATTACK", 0 } }, sound);
            const y = sound.y[rate / 2 ..];
            return (t.tone(y, 400, 0) + t.tone(y, 600, 0)) / t.tone(y, 200, 0);
        }
    }.f;
    for ([_]i32{ 0, 4 }) |cell| {
        const little = try bent(cell, 60, 0, s);
        const much = try bent(cell, 60, -300, s);
        const clean = try bent(cell, 0, -300, s);
        errdefer std.debug.print("cell {d}: {d} {d} {d}\n", .{ cell, little, much, clean });
        try expect(much > 0.0035 and much > 1.25 * little and clean < 0.3 * much);
    }
    try expect(try bent(3, 0, -300, s) < 0.01);
}
test "with LINK down, a loud left side leaves the right one alone" {
    const s = try t.Sound.init(rate / 2);
    defer s.deinit();
    t.sine(s.x, 1000, 1);
    for (s.x) |*x| x.*[1] *= 0.05;
    for ([_]i32{ 0, 100 }) |link| {
        try play(.vintage_comp, &.{ .{ "CELL", 3 }, .{ "COLOR", 0 }, .{ "MAKEUP", 0 }, .{ "LINK", link }, .{ "RELEASE", 100 } }, s);
        const right = d.decibels(t.tone(s.y[rate / 4 ..], 1000, 1) / 0.05);
        errdefer std.debug.print("link {d}: {d}\n", .{ link, right });
        if (link == 0) try near(0, right, 0.1) else try expect(right < -12);
    }
}

fn passive_eq(k: fx.Sandstone.Knobs, hz: f32) f32 {
    var out: [16384]f32 = undefined;
    fx.Sandstone.impulse(k, 700, 0, rate, &out);
    var re: f64 = 0;
    var im: f64 = 0;
    for (out, 0..) |v, i| {
        const a = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
        re += v * @cos(a);
        im += v * @sin(a);
    }
    return @floatCast(10 * std.math.log10(re * re + im * im));
}
test "Passive EQ is flat until a knob is turned, and lifts and cuts where it says" {
    for ([_]f32{ 30, 100, 1000, 8000, 16000 }) |hz| try near(0, passive_eq(.{}, hz), 0.3);
    const low = passive_eq(.{ .low_lift = 1 }, 30);
    const high = passive_eq(.{ .high_lift = 1, .width = 0 }, 10000);
    const wide = passive_eq(.{ .high_lift = 1, .width = 1 }, 10000);
    const cut = passive_eq(.{ .low_cut = 1 }, 30);
    const top = passive_eq(.{ .top_cut = 1 }, 15000);
    errdefer std.debug.print("{d} {d} {d} {d} {d}\n", .{ low, high, wide, cut, top });
    try expect(low > 9 and low < 16 and high > 10 and high < 20);
    // Wider is also lower, as there is only one coil.
    try expect(wide > 2 and wide < high - 4);
    try expect(cut < -10 and top < -8);
    try expect(@abs(passive_eq(.{ .high_lift = 1, .width = 0 }, 1000)) < 2);
}
test "lifting and cutting the bass of Passive EQ at once leaves a lift with a dip above it" {
    const k = fx.Sandstone.Knobs{ .low_lift = 0.8, .low_cut = 0.55 };
    const deep = passive_eq(k, 25);
    const dip = passive_eq(k, 350);
    errdefer std.debug.print("{d} {d} {d}\n", .{ deep, dip, passive_eq(k, 5000) });
    try expect(deep > 2 and dip < -1);
}

test "the steps of Drawn Steps come when they should, and go out as CV" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    @memset(s.x, both(0.5));
    var r = try rig(.drawn_steps, &.{ .{ "GLIDE", 0 }, .{ "STEPS", 4 }, .{ "S 1", 100 }, .{ "S 2", 0 }, .{ "S 3", 50 }, .{ "S 4", 0 } });
    defer r.deinit();
    r.clock.step = 120.0 / 60.0 / 48000.0;
    r.clock.playing = true;
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    r.run(s.x, s.y, .{ .env = env });
    // A sixteenth at 120 beats is 6000 frames.
    for ([_]f32{ 1, 0, 0.5, 0, 1, 0, 0.5, 0 }, 0..) |want, i| {
        const at = i * 6000 + 3000;
        errdefer std.debug.print("step {d}: {d}\n", .{ i, env[at] });
        try near(want, env[at], 0.001);
        try near(0.5 * want * want, s.y[at][0], 0.001);
    }
}
test "Wildfire burns only the band that is driven, and FOLLOW burns what is loud" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const third = struct {
        fn f(settings: []const Setting, hz: f32, level: f32, sound: t.Sound) !f32 {
            t.sine(sound.x, hz, level);
            try play(.wildfire, settings, sound);
            const y = sound.y[rate / 2 ..];
            return t.tone(y, 3 * hz, 0) / t.tone(y, hz, 0);
        }
    }.f;
    const top = [_]Setting{ .{ "LOW DB", 0 }, .{ "MID DB", 0 }, .{ "HIGH DB", 240 }, .{ "SHAPE", 1 } };
    const bass = try third(&top, 60, 0.5, s);
    const treble = try third(&top, 5000, 0.5, s);
    errdefer std.debug.print("{d} {d}\n", .{ bass, treble });
    try expect(bass < 0.01 and treble > 0.1);
    const follow = [_]Setting{ .{ "MID DB", 60 }, .{ "FOLLOW", 100 } };
    const plain = [_]Setting{ .{ "MID DB", 60 }, .{ "FOLLOW", 0 } };
    try expect(try third(&follow, 700, 0.8, s) > 1.3 * try third(&plain, 700, 0.8, s));
    try expect(try third(&follow, 700, 0.03, s) <= try third(&plain, 700, 0.03, s) + 0.0001);
}

/// The frequency of a tone from its crossings.
fn pitch(y: []const Pair) f32 {
    var first: usize = 0;
    var last: usize = 0;
    var count: usize = 0;
    for (1..y.len) |i| if (y[i - 1][0] < 0 and y[i][0] >= 0) {
        if (count == 0) first = i;
        last = i;
        count += 1;
    };
    if (count < 2) return 0;
    return @as(f32, @floatFromInt(count - 1)) * rate / @as(f32, @floatFromInt(last - first));
}
test "Time Bender plays at the speed that it says" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    t.sine(s.x, 400, 0.3);
    for ([_]struct { i32, f32 }{ .{ 0, 100 }, .{ 2, 200 }, .{ 5, 400 }, .{ 7, 800 }, .{ 9, 1600 } }) |c| {
        try play(.time_bender, &.{.{ "SPEED", c[0] }}, s);
        // Inside the second bar of two seconds.
        const got = pitch(s.y[rate * 2 + 3000 .. rate * 2 + 12000]);
        errdefer std.debug.print("speed {d}: {d}\n", .{ c[0], got });
        try near(c[1], got, c[1] * 0.02);
    }
}
test "Time Bender plays the last stretch from its end" {
    // Two bars of a quarter: a click at 4000 comes back as far after the edge at
    // 24000 as it was before it.
    const s = try t.Sound.init(rate);
    defer s.deinit();
    s.x[4000] = both(0.5);
    try play(.time_bender, &.{ .{ "MODE", 1 }, .{ "SPEED", 5 }, .{ "LENGTH", 8 } }, s);
    var at: usize = 24000;
    for (24000..s.y.len) |i| if (d.loudest(s.y[i]) > d.loudest(s.y[at])) {
        at = i;
    };
    errdefer std.debug.print("{d}\n", .{at});
    try near(44000, @as(f32, @floatFromInt(at)), 4);
    try expect(d.loudest(s.y[at]) > 0.3);
}
test "Time Bender brakes to silence, and a jack lets the sound go on" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.sine(s.x, 1000, 0.3);
    var r = try rig(.time_bender, &.{ .{ "MODE", 2 }, .{ "LENGTH", 10 }, .{ "RUN", 2 } });
    defer r.deinit();
    r.run(s.x[0..rate], s.y[0..rate], .{ .cv = 0 });
    try near(1000, pitch(s.y[0..rate]), 1);
    // One second to stand still.
    r.run(s.x, s.y, .{ .cv = 1 });
    const early = pitch(s.y[4000..8000]);
    const later = pitch(s.y[24000..32000]);
    errdefer std.debug.print("{d} {d}\n", .{ early, later });
    try expect(early > 800 and early < 960 and later > 250 and later < 560);
    try expect(t.power(s.y[rate + 4800 ..]) < 0.0001);
    r.run(s.x, s.y, .{ .cv = 0 });
    try near(1000, pitch(s.y[rate..]), 1);
}

test "a spectrum that nobody changes comes out as the sound that went in" {
    const s = try t.Sound.init(20000);
    defer s.deinit();
    t.hiss(s.x, 9, 0.5);
    const stream = try fx.spectrum.Stream.create(alloc);
    defer alloc.destroy(stream);
    const nothing = struct {
        fn f(_: void, _: *fx.spectrum.Bins, _: *const fx.spectrum.Bins) void {}
    }.f;
    for (s.x, s.y) |x, *y| y.* = stream.tick(x, both(0), false, {}, nothing);
    for (s.x[4096..16000], s.y[4096 + fx.spectrum.delay ..][0 .. 16000 - 4096]) |x, y| try expect(d.loudest(x - y) < 0.00002);
}
test "River Stone takes off a whistle and leaves the noise around it" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.hiss(s.x, 9, 0.1);
    const plain = try alloc.dupe(Pair, s.x);
    defer alloc.free(plain);
    for (s.x, 0..) |*x, i| x.* += both(0.2 * @sin(std.math.tau * 3000 * @as(f32, @floatFromInt(i % 48000)) / rate));
    var r = try rig(.river_stone, &.{ .{ "DEPTH", 100 }, .{ "MOST DB", 240 } });
    defer r.deinit();
    const env = try alloc.alloc(f32, s.x.len);
    defer alloc.free(env);
    r.run(s.x, s.y, .{ .env = env });
    const whistle = db(s.y[rate..], 3000) - db(s.x[rate..], 3000);
    errdefer std.debug.print("whistle {d}\n", .{whistle});
    try expect(whistle < -10 and env[rate] > 0.4);
    // Noise alone keeps most of what it has.
    @memcpy(s.x, plain);
    r.run(s.x, s.y, .{});
    const left = d.decibels(t.power(s.y[rate..]) / t.power(s.x[rate..]));
    errdefer std.debug.print("noise {d}\n", .{left});
    try expect(left > -4);
}
test "River Stone ducks only where the side is, and only while it plays" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    const side = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(side);
    t.sine(side, 200, 0.5);
    t.sine(s.x, 200, 0.2);
    for (s.x, 0..) |*x, i| x.* += both(0.2 * @sin(std.math.tau * 2000 * @as(f32, @floatFromInt(i % 48000)) / rate));
    var r = try rig(.river_stone, &.{ .{ "MODE", 1 }, .{ "DEPTH", 100 }, .{ "FROM HZ", 40 } });
    defer r.deinit();
    r.run(s.x, s.y, .{ .side = side });
    const y = s.y[rate..];
    errdefer std.debug.print("{d} {d}\n", .{ db(y, 200), db(y, 2000) });
    try expect(db(y, 200) < d.decibels(0.2) - 10);
    try near(d.decibels(0.2), db(y, 2000), 0.2);
    @memset(side, both(0));
    r.run(s.x, s.y, .{ .side = side });
    try near(d.decibels(0.2), db(s.y[rate..], 200), 0.3);
}
test "Spectral Freeze holds a moment, and lets go of it" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    t.sine(s.x, 441, 0.3);
    var r = try rig(.spectral_freeze, &.{ .{ "MIX", 100 }, .{ "BLUR", 0 }, .{ "DRIFT", 0 } });
    defer r.deinit();
    r.run(s.x[0..rate], s.y[0..rate], .{ .cv = 0 });
    r.run(s.x[0..rate], s.y[0..rate], .{ .cv = 1 });
    @memset(s.x, both(0));
    r.run(s.x, s.y, .{ .cv = 1 });
    // Three seconds after the sound has ended, it is as loud and as high.
    const y = s.y[2 * rate ..];
    errdefer std.debug.print("{d} at {d}\n", .{ db(y, 441), pitch(y) });
    try near(d.decibels(0.3), db(y, 441), 1);
    try near(441, pitch(y), 1);
    r.run(s.x, s.y, .{ .cv = 0 });
    try expect(t.power(s.y[rate..]) < 0.00001);
}
test "the echo of Spectral Freeze gives low and high bands times of their own" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    s.x[0] = both(1);
    var when: [2]f32 = undefined;
    var r = try rig(.spectral_freeze, &.{ .{ "MIX", 100 }, .{ "BLUR", 0 }, .{ "ECHO", 100 }, .{ "FEEDBACK", 0 }, .{ "TIME MS", 500 }, .{ "CURVE", 1 }, .{ "SPREAD", 80 } });
    defer r.deinit();
    r.run(s.x, s.y, .{});
    for (&when, [_]f32{ 150, 9000 }) |*w, hz| {
        var best: f32 = 0;
        var at: usize = 6000;
        while (at + 2400 < s.y.len) : (at += 600) {
            const v = t.tone(s.y[at..][0..2400], hz, 0);
            if (v > best) {
                best = v;
                w.* = @floatFromInt(at + 1200);
            }
        }
    }
    errdefer std.debug.print("{any}\n", .{when});
    try expect(when[0] < 24000 and when[1] > when[0] + 12000);
}
test "MAKEUP of Vintage Comp leaves a sound about as loud as it was, in every cell and with ALL IN" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    t.sine(s.x, 440, 0.25);
    for (0..6) |i| {
        const cell: i32 = if (i == 5) 0 else @intCast(i);
        try play(.vintage_comp, &.{ .{ "CELL", cell }, .{ "ALL IN", @intFromBool(i == 5) } }, s);
        const more = db(s.y[rate / 2 ..], 440) - db(s.x[rate / 2 ..], 440);
        errdefer std.debug.print("case {d}: {d} dB\n", .{ i, more });
        try expect(@abs(more) < 5);
    }
}

test "Spectral Freeze resonates at chromatic pitches between FFT bins and releases by 60 dB" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    const params = fx.params(.spectral_freeze);
    try std.testing.expectEqualStrings("MIX", params[11].name);
    try std.testing.expectEqualStrings("RESONATE", params[12].name);
    try expect(params[11].initial == 60 and params[12].initial == 0);
    var r = try rig(.spectral_freeze, &.{ .{ "MIX", 100 }, .{ "BLUR", 0 }, .{ "RESONATE", 100 }, .{ "MIDI NOTE", 69 }, .{ "RING MS", 1000 } });
    defer r.deinit();
    try expect(fx.behind(.spectral_freeze, &r.values, rate) == 2048);
    t.sine(s.x[0 .. rate / 2], 440, 0.25);
    for (s.x) |*x| x[1] = 0;
    r.run(s.x, s.y, .{ .block = 17 });
    try near(0.24, t.tone(s.y[rate * 3 / 8 .. rate / 2], 440, 0), 0.025);
    // 440 Hz is between bins 18 and 19 at 48 kHz. A bin hold would
    // produce 421.875 or 445.3125 Hz instead.
    try near(440, pitch(s.y[rate * 3 / 5 .. rate]), 0.2);
    const early = t.tone(s.y[rate * 3 / 5 .. rate * 4 / 5], 440, 0);
    const late = t.tone(s.y[rate * 8 / 5 .. rate * 9 / 5], 440, 0);
    try expect(early > 0.05);
    try near(-60, d.decibels(late / early), 0.4);
    for (s.y) |y| try expect(@abs(y[0]) < 0.3 and @abs(y[1]) < 0.000001);
    r.set("MIDI NOTE", 70);
    t.sine(s.x[0 .. rate / 2], 466.164, 0.25);
    r.run(s.x[0..rate], s.y[0..rate], .{});
    try near(466.164, pitch(s.y[rate * 3 / 5 .. rate]), 0.2);
}

test "Spectral Freeze damping shortens upper modes and turning resonance off forgets the tail" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    var r = try rig(.spectral_freeze, &.{ .{ "MIX", 100 }, .{ "BLUR", 0 }, .{ "RESONATE", 100 }, .{ "MIDI NOTE", 57 }, .{ "RING MS", 1000 }, .{ "DAMPING", 100 } });
    defer r.deinit();
    t.sine(s.x[0 .. rate / 2], 220, 0.2);
    t.sine(s.y[0 .. rate / 2], 660, 0.2);
    for (s.x[0 .. rate / 2], s.y[0 .. rate / 2]) |*x, y| x[1] = y[1];
    r.run(s.x, s.y, .{});
    const fundamental = t.tone(s.y[rate * 4 / 5 ..], 220, 0);
    const third = t.tone(s.y[rate * 4 / 5 ..], 660, 1);
    try expect(fundamental > 0.01 and third > 0.0001 and third < 0.1 * fundamental);
    r.set("RESONATE", 0);
    @memset(s.x, both(0));
    r.run(s.x[0..4096], s.y[0..4096], .{});
    r.set("RESONATE", 100);
    r.run(s.x[0..4096], s.y[0..4096], .{});
    try expect(t.power(s.y[0..4096]) == 0);
}
