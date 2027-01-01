//! Concord against chords whose notes are known.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const rate = 48000;
const Setting = struct { []const u8, i32 };

fn hertz(key: f32) f32 {
    return 440 * @exp2((key - 69) / 12);
}
/// A note with eight partials, each half as loud per octave, added to what is there.
fn note(x: []Pair, key: f32, level: f32) void {
    for (1..9) |h| {
        const n: f64 = @floatFromInt(h);
        const step = hertz(key) * n / rate;
        for (x, 0..) |*y, i| y.* += both(@floatCast(level / n * @sin(std.math.tau * @mod(step * @as(f64, @floatFromInt(i)) + 0.13 * n * key, 1))));
    }
}
fn play(settings: []const Setting, s: t.Sound, more: t.Rig.More) !void {
    var r = try t.Rig.init(.pitch_map);
    defer r.deinit();
    for (settings) |v| r.set(v[0], v[1]);
    r.run(s.x, s.y, more);
}
/// How loud a key is in the last second, in dB, by its first partial.
fn db(y: []const Pair, key: f32) f32 {
    return d.decibels(t.tone(y[y.len - rate ..], hertz(key), 0));
}
const wide = 32768;
/// What lies further than some 8 Hz from every partial of these keys, against everything.
fn stray(y: []const Pair, keys: []const f32) !f32 {
    const F = fx.spectrum.Transform(wide);
    const f = try alloc.create(F);
    defer alloc.destroy(f);
    f.init();
    const re = try alloc.create([wide]f32);
    defer alloc.destroy(re);
    const im = try alloc.create([wide]f32);
    defer alloc.destroy(im);
    for (re, im, f.window, y[y.len - wide ..]) |*r, *i, w, x| {
        r.* = x[0] * w * w;
        i.* = 0;
    }
    f.run(re, im);
    var all: f32 = 0;
    var off: f32 = 0;
    for (1..wide / 2) |k| {
        const e = re[k] * re[k] + im[k] * im[k];
        all += e;
        const hz = @as(f32, @floatFromInt(k)) * rate / wide;
        const near = for (keys) |key| {
            const h = @max(1, @round(hz / hertz(key)));
            if (@abs(hz - h * hertz(key)) < 8) break true;
        } else false;
        if (!near) off += e;
    }
    return 10 * @log10(@max(1e-12, off / all));
}

test "what nobody moves comes out as it went in" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    for ([_]i32{ 0, 1 }, [_]usize{ 4096, 8192 }) |window, late| {
        t.hiss(s.x, 5, 0.1);
        note(s.x, 61.3, 0.2);
        for (s.x) |*x| x[1] *= 0.4;
        try play(&.{ .{ "AMOUNT", 0 }, .{ "WINDOW", window } }, s, .{});
        for (s.x[rate / 2 .. s.x.len - late], s.y[rate / 2 + late ..]) |x, y| try expect(d.loudest(x - y) < 2e-4);
    }
}
test "a minor chord becomes a major one, and nothing else moves" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    for ([_]i32{ 0, 1 }) |window| for ([_]i32{ 0, 100 }) |alone| {
        @memset(s.x, both(0));
        for ([_]f32{ 60, 63, 67 }) |k| note(s.x, k, 0.15);
        // In E major there is no C, no Eb and no G.
        try play(&.{ .{ "KEY", 4 }, .{ "WINDOW", window }, .{ "PARTIALS", alone } }, s, .{});
        errdefer std.debug.print("window {d} partials {d}: C {d:.1} C# {d:.1} Eb {d:.1} E {d:.1}\n", .{ window, alone, db(s.y, 60), db(s.y, 61), db(s.y, 63), db(s.y, 64) });
        try expect(db(s.y, 60) < -50 and db(s.y, 67) < -50);
        // C minor in C major: the third is the only one that has to go.
        try play(&.{ .{ "KEY", 7 }, .{ "WINDOW", window }, .{ "PARTIALS", alone } }, s, .{});
        errdefer std.debug.print("in G: C {d:.1} D {d:.1} Eb {d:.1} E {d:.1} G {d:.1}\n", .{ db(s.y, 60), db(s.y, 62), db(s.y, 63), db(s.y, 64), db(s.y, 67) });
        try expect(@abs(db(s.y, 60) + 16.5) < 1 and @abs(db(s.y, 67) + 16.5) < 1);
        try expect(@max(db(s.y, 62), db(s.y, 64)) > -18 and db(s.y, 63) < -50);
    };
}
test "a chord that is out of tune gets in tune" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    for ([_]f32{ 48.3, 55.35, 64.2, 71.3 }) |k| note(s.x, k, 0.12);
    try play(&.{}, s, .{});
    const got = try stray(s.y, &.{ 48, 55, 64, 71 });
    errdefer std.debug.print("stray {d:.1}: {d:.1} {d:.1} {d:.1} {d:.1}\n", .{ got, db(s.y, 48), db(s.y, 55), db(s.y, 64), db(s.y, 71) });
    try expect(got < -25);
    for ([_]f32{ 48, 55, 64, 71 }) |k| try expect(@abs(db(s.y, k) + 18.4) < 1.5);
}
test "a second sound says which notes are allowed, and they hold when it ends" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    const side = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(side);
    for ([_]f32{ 60, 64, 67 }) |k| note(s.x, k, 0.15);
    @memset(side, both(0));
    // F minor: F, Ab and C.
    for ([_]f32{ 65, 68, 72 }) |k| note(side[0 .. rate * 2], k, 0.1);
    try play(&.{.{ "FOLLOW", 3 }}, s, .{ .side = side });
    errdefer std.debug.print("C {d:.1} E {d:.1} F {d:.1} G {d:.1} Ab {d:.1}\n", .{ db(s.y, 60), db(s.y, 64), db(s.y, 65), db(s.y, 67), db(s.y, 68) });
    try expect(db(s.y, 60) > -18 and db(s.y, 65) > -18 and db(s.y, 68) > -18);
    try expect(db(s.y, 64) < -45 and db(s.y, 67) < -45);
    // Nothing plugged in, and it goes by its own scale.
    try play(&.{.{ "FOLLOW", 3 }}, s, .{});
    try expect(db(s.y, 64) > -18 and db(s.y, 65) < -45);
}
test "notes outside fall silent if they shall not move" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    for ([_]f32{ 60, 66, 69 }) |k| note(s.x, k, 0.15);
    try play(&.{.{ "OTHERS", 1 }}, s, .{});
    errdefer std.debug.print("C {d:.1} F {d:.1} F# {d:.1} G {d:.1} A {d:.1}\n", .{ db(s.y, 60), db(s.y, 65), db(s.y, 66), db(s.y, 67), db(s.y, 69) });
    try expect(db(s.y, 60) > -17.5 and db(s.y, 69) > -17.5);
    for ([_]f32{ 65, 66, 67 }) |k| try expect(db(s.y, k) < -45);
}
test "a shift lands in the scale, and the bass below the border stays" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    for ([_]f32{ 36, 60, 64 }) |k| note(s.x, k, 0.15);
    // Up by four half steps: C to E, E to G# and so to G or A.
    try play(&.{ .{ "SHIFT", 4 }, .{ "FROM HZ", 100 } }, s, .{});
    errdefer std.debug.print("C2 {d:.1} E2 {d:.1} C {d:.1} E {d:.1} G {d:.1} G# {d:.1} A {d:.1}\n", .{ db(s.y, 36), db(s.y, 40), db(s.y, 60), db(s.y, 64), db(s.y, 67), db(s.y, 68), db(s.y, 69) });
    try expect(db(s.y, 36) > -18 and db(s.y, 40) < -40);
    try expect(db(s.y, 64) > -18.5 and @max(db(s.y, 67), db(s.y, 69)) > -18.5 and db(s.y, 68) < -40);
}
test "hiss stays as loud and as it is, and goes with its knob" {
    const s = try t.Sound.init(rate * 2);
    defer s.deinit();
    t.hiss(s.x, 9, 0.1);
    try play(&.{}, s, .{});
    const late = 8192;
    var off: f32 = 0;
    var all: f32 = 0;
    for (s.x[rate / 2 .. s.x.len - late], s.y[rate / 2 + late ..]) |x, y| {
        off += @reduce(.Add, (x - y) * (x - y));
        all += @reduce(.Add, x * x);
    }
    errdefer std.debug.print("changed by {d:.1} dB\n", .{10 * @log10(off / all)});
    try expect(10 * @log10(off / all) < -8);
    try play(&.{.{ "NOISE", 0 }}, s, .{});
    const left = d.decibels(t.power(s.y[rate..]) / t.power(s.x[rate..]));
    errdefer std.debug.print("left {d:.1} dB\n", .{left});
    try expect(left < -8);
}
test "both sides move alike" {
    const s = try t.Sound.init(rate * 3);
    defer s.deinit();
    for ([_]f32{ 61, 66 }) |k| note(s.x, k, 0.2);
    for (s.x) |*x| x[1] *= -0.5;
    try play(&.{}, s, .{});
    for (s.y[rate..]) |y| try expect(@abs(y[1] + 0.5 * y[0]) < 1e-3);
}
/// Chords of four notes that are struck again and again over a bass, as an instrument has
/// them: the partials fade, the high ones faster. With a key to add to each note.
fn piece(x: []Pair, chords: []const [5]f32) void {
    @memset(x, both(0));
    for (chords, 0..) |chord, c| for (chord) |key| for (1..13) |h| {
        const n: f64 = @floatFromInt(h);
        const from = c * rate / 2;
        for (x[from..@min(x.len, from + rate)], 0..) |*y, i| {
            const s = @as(f64, @floatFromInt(i)) / rate;
            const fade = @min(1, s / 0.004) * @exp(-s * (3 + n * 0.6)) * @min(1, (1 - s) / 0.05);
            y.* += both(@floatCast(0.12 / n * fade * @sin(std.math.tau * @mod(hertz(key) * n * s, 1))));
        }
    };
}
test "a piece in minor becomes the piece in major" {
    const s = try t.Sound.init(rate * 4);
    defer s.deinit();
    const want = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(want);
    // Each note a quarter of a step or less beside the one that it has to become.
    const goal = [_][5]f32{ .{ 36, 60, 64, 67, 71 }, .{ 41, 60, 65, 69, 72 }, .{ 43, 59, 62, 67, 74 }, .{ 45, 60, 64, 69, 76 }, .{ 38, 57, 62, 65, 72 }, .{ 43, 55, 59, 65, 74 }, .{ 36, 55, 60, 64, 67 } };
    var off = goal;
    for (&off, 0..) |*c, i| for (c, 0..) |*k, j| {
        k.* += if ((i + j) % 2 == 0) 0.25 else -0.2;
    };
    piece(s.x, &off);
    piece(want, &goal);
    for ([_]i32{ 0, 1 }, [_]usize{ 4096, 8192 }) |window, late| {
        try play(&.{.{ "WINDOW", window }}, s, .{});
        // How much of the sound is at the keys, at each of some moments, before and after.
        var before: f32 = 0;
        var after: f32 = 0;
        for (0..7) |i| {
            const from = i * rate / 2 + rate / 20;
            for (goal[i]) |k| for (1..5) |h| {
                const n = @as(f32, @floatFromInt(h));
                const w = t.tone(want[from..][0 .. rate / 4], hertz(k) * n, 0);
                before += @abs(t.tone(s.x[from..][0 .. rate / 4], hertz(k) * n, 0) - w);
                after += @abs(t.tone(s.y[from + late ..][0 .. rate / 4], hertz(k) * n, 0) - w);
            };
        }
        errdefer std.debug.print("window {d}: off by {d:.3} before, {d:.3} after; loudness {d:.2} dB\n", .{ window, before, after, 20 * @log10(t.power(s.y) / t.power(s.x)) });
        try expect(after < ([_]f32{ 0.4, 0.27 })[@intCast(window)] * before and @abs(20 * @log10(t.power(s.y) / t.power(s.x))) < 0.6);
    }
}
