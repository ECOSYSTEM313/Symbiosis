//! Magpie, and the devices for voices: Howler Monkey, Nightingale, Dawn Chorus, Still
//! Water and Foghorn. The voice that they hear here is made of pulses and resonances.
const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const t = @import("tests.zig");
const syrinx = fx.syrinx;
const Pair = d.Pair;
const both = d.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const Setting = struct { []const u8, i32 };
const rate = 48000;

fn rigAt(kind: fx.Kind, hz: f32, settings: []const Setting) !t.Rig {
    var r = t.Rig{ .kind = kind, .fx = try fx.create(alloc, kind, hz), .clock = .{ .rate = hz } };
    for (fx.params(kind), 0..) |p, i| r.values[i] = @floatFromInt(p.initial);
    for (settings) |v| r.set(v[0], v[1]);
    return r;
}
fn play(kind: fx.Kind, settings: []const Setting, x: []const Pair, y: []Pair, more: t.Rig.More) !void {
    var r = try rigAt(kind, rate, settings);
    defer r.deinit();
    r.run(x, y, more);
}
const ah = [3]f32{ 730, 1090, 2440 };
const ee = [3]f32{ 270, 2290, 3010 };
/// Someone who sings a vowel, with a vibrato of so many half steps.
const Singer = struct {
    phase: f64 = 0,
    turn: f64 = 0,
    rest: f32 = 0,
    mouth: [3]d.Svf = @splat(.{}),
    dull: d.Svf = .{},
    fn sing(s: *Singer, x: []Pair, at: f32, hz: f32, sway: f32, vowel: [3]f32, level: f32) void {
        var setups: [3]d.Svf.Setup = undefined;
        for (&setups, vowel) |*a, f| a.* = .init(.band, f, f / 90, 0, at);
        const dull = d.Svf.Setup.init(.low, 0.2 * at, 0.7, 0, at);
        for (x) |*y| {
            s.turn += 5.5 / @as(f64, at);
            const step = @as(f64, hz) * @exp2(@as(f64, sway) / 12 * @sin(std.math.tau * s.turn)) / at;
            s.phase += step;
            // The pulse lies between two frames.
            var pulse = s.rest - @as(f32, @floatCast(step));
            s.rest = 0;
            if (s.phase >= 1) {
                s.phase -= 1;
                s.rest = @floatCast(1 - s.phase / step);
                pulse += 1 - s.rest;
            }
            const p = s.dull.tick(&dull, both(pulse));
            var sum = both(0);
            for (&s.mouth, &setups, [_]f32{ 1, 0.7, 0.4 }) |*f, *setup, g| sum += f.tick(setup, p) * both(g);
            y.* = sum * both(level * 60);
        }
    }
};
/// The pitch of the last part of a sound, in half steps.
fn pitchOf(x: []const Pair, at: f32) f32 {
    var ear = syrinx.Ear.init(at, 60);
    for (x) |v| _ = ear.push(v[0]);
    return if (ear.hz > 0) 69 + 12 * @log2(ear.hz / 440) else 0;
}
fn note(key: f32) f32 {
    return 440 * @exp2((key - 69) / 12);
}
fn steepest(x: []const Pair) f32 {
    var most: f32 = 0;
    for (x[1..], x[0 .. x.len - 1]) |a, b| most = @max(most, d.loudest(a - b));
    return most;
}

test "the ear of Syrinx hears sung notes at every rate, and nothing in noise" {
    for ([_]f32{ 22050, 44100, 48000, 96000, 192000 }) |at| {
        const x = try alloc.alloc(Pair, @intFromFloat(0.4 * at));
        defer alloc.free(x);
        for ([_]f32{ 40, 45, 52, 57.3, 64, 69.4, 76, 81 }) |key| for ([_][3]f32{ ah, ee }) |vowel| {
            var s = Singer{};
            s.sing(x, at, note(key), 0, vowel, 0.2);
            const got = pitchOf(x, at);
            errdefer std.debug.print("{d} Hz: {d} and not {d}\n", .{ at, got, key });
            try near(key, got, 0.06);
        };
        t.hiss(x, 3, 0.3);
        var ear = syrinx.Ear.init(at, 60);
        var found: usize = 0;
        var all: usize = 0;
        for (x) |v| if (ear.push(v[0])) {
            all += 1;
            found += @intFromBool(ear.hz > 0);
        };
        errdefer std.debug.print("{d} Hz: a pitch in {d} of {d} looks at noise\n", .{ at, found, all });
        try expect(found * 20 < all);
    }
}
test "a voice that Nightingale does not move comes out as it went in" {
    for ([_]f32{ 44100, 48000, 96000 }) |at| for (0..3) |range| {
        const n: usize = @intFromFloat(at);
        const x = try alloc.alloc(Pair, n);
        defer alloc.free(x);
        const y = try alloc.alloc(Pair, n);
        defer alloc.free(y);
        var s = Singer{};
        // Words: noise, a note with a vibrato, silence, and another one.
        t.hiss(x[0 .. n / 8], 9, 0.2);
        s.sing(x[n / 8 .. n / 2], at, 200, 0.6, ah, 0.2);
        @memset(x[n / 2 .. n * 5 / 8], both(0));
        s.sing(x[n * 5 / 8 ..], at, 290, 0.2, ee, 0.2);
        var r = try rigAt(.nightingale, at, &.{ .{ "AMOUNT", 0 }, .{ "RANGE", @intCast(range) } });
        defer r.deinit();
        r.run(x, y, .{});
        const late = fx.behind(.nightingale, r.values[0..fx.params(.nightingale).len], at);
        for (y[late..], x[0 .. n - late]) |a, b| try expect(d.loudest(a - b) < 1e-6);
    };
}
/// The lowest and the highest pitch of the pieces after the first third of a second.
fn reachOf(y: []const Pair) [2]f32 {
    var low: f32 = 1000;
    var high: f32 = 0;
    var ear = syrinx.Ear.init(rate, 60);
    for (y, 0..) |v, i| if (ear.push(v[0]) and i > rate / 3) {
        const key = if (ear.hz > 0) 69 + 12 * @log2(ear.hz / 440) else 0;
        low = @min(low, key);
        high = @max(high, key);
    };
    return .{ low, high };
}
/// How much louder what lies around one frequency is than what lies around another.
fn between(y: []const Pair, a: f32, b: f32) f32 {
    var sums = [2]f32{ 1e-9, 1e-9 };
    for (&sums, [_]f32{ a, b }) |*sum, hz| {
        const setup = d.Svf.Setup.init(.band, hz, 4, 0, rate);
        var f = [2]d.Svf{ .{}, .{} };
        for (y, 0..) |v, i| {
            const z = f[1].tick(&setup, f[0].tick(&setup, v))[0];
            if (i > y.len / 4) sum.* += z * z;
        }
    }
    return 10 * @log10(sums[0] / sums[1]);
}
test "Nightingale puts a voice on the notes of its scale, up and down, and leaves the throat as it is" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    // A fourth too high for C major, and too low.
    for ([_][2]f32{ .{ 45.35, 45 }, .{ 57.7, 57 }, .{ 58.6, 59 }, .{ 69.4, 69 }, .{ 76.35, 76 } }) |keys| {
        var singer = Singer{};
        singer.sing(s.x, rate, note(keys[0]), 0, ah, 0.2);
        for ([_]i32{ 0, 7, -5 }) |up| {
            if (keys[0] > 70 and up > 0) continue;
            try play(.nightingale, &.{ .{ "SCALE", 1 }, .{ "GLIDE MS", 0 }, .{ "SHIFT", up } }, s.x, s.y, .{});
            const low, const high = reachOf(s.y);
            const goal = keys[1] + @as(f32, @floatFromInt(up));
            errdefer std.debug.print("{d} up {d}: {d} to {d}\n", .{ keys[0], up, low, high });
            try expect(low > goal - 0.1 and high < goal + 0.1);
            // About as loud, and the resonance of the mouth is where it was.
            try expect(t.power(s.y[12000..]) > 0.5 * t.power(s.x) and t.power(s.y[12000..]) < 1.5 * t.power(s.x));
            if (keys[0] < 60) try near(between(s.x, 1000, 1900), between(s.y, 1000, 1900), 5);
        }
    }
    // Another throat moves it, and not the pitch.
    var singer = Singer{};
    singer.sing(s.x, rate, note(50), 0, ah, 0.2);
    for ([_]i32{ -60, 60 }) |size| {
        try play(.nightingale, &.{ .{ "GLIDE MS", 0 }, .{ "THROAT", size } }, s.x, s.y, .{});
        const low, const high = reachOf(s.y);
        // The first two resonances are at 730 and 1090 Hz, and move by a third.
        const goal: [2]f32 = if (size < 0) .{ 550, 1090 } else .{ 1455, 650 };
        const by = between(s.y, goal[0], goal[1]) - between(s.x, goal[0], goal[1]);
        errdefer std.debug.print("throat {d}: {d} to {d}, by {d} dB\n", .{ size, low, high, by });
        try expect(low > 49.9 and high < 50.1);
        try expect(by > 5);
    }
}
test "Nightingale holds a swinging voice still, or lets it swing around the right note" {
    const s = try t.Sound.init(2 * rate);
    defer s.deinit();
    var singer = Singer{};
    singer.sing(s.x, rate, note(57.2), 0.4, ah, 0.2);
    const before = reachOf(s.x);
    try expect(before[1] - before[0] > 0.7);
    try play(.nightingale, &.{ .{ "SCALE", 1 }, .{ "GLIDE MS", 0 }, .{ "HUMAN", 0 } }, s.x, s.y, .{});
    const still = reachOf(s.y);
    errdefer std.debug.print("{any} {any}\n", .{ before, still });
    try expect(still[1] - still[0] < 0.25 and @abs(still[0] + still[1] - 114) < 0.1);
    try play(.nightingale, &.{ .{ "SCALE", 1 }, .{ "GLIDE MS", 0 }, .{ "HUMAN", 100 } }, s.x, s.y, .{});
    const free = reachOf(s.y);
    errdefer std.debug.print("free {any}\n", .{free});
    try expect(free[1] - free[0] > 0.6 and @abs(free[0] + free[1] - 114) < 0.2);
    // Slowly, it takes its time.
    singer.sing(s.x, rate, note(57.45), 0, ah, 0.2);
    try play(.nightingale, &.{ .{ "SCALE", 1 }, .{ "GLIDE MS", 400 } }, s.x, s.y, .{});
    try expect(pitchOf(s.y[0..12000], rate) > 57.2);
    try near(57, pitchOf(s.y, rate), 0.06);
}
test "Nightingale sings what comes in by cable, the chords of the song and other tunings, and says what it sings" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const env = try alloc.alloc(f32, rate);
    defer alloc.free(env);
    var singer = Singer{};
    singer.sing(s.x, rate, note(56.7), 0, ah, 0.2);
    try play(.nightingale, &.{ .{ "FOLLOW", 3 }, .{ "GLIDE MS", 0 } }, s.x, s.y, .{ .cv = 0.25, .env = env });
    try near(63, pitchOf(s.y, rate), 0.06);
    try near(0.25, env[rate - 1], 0.01);
    var r = try rigAt(.nightingale, rate, &.{ .{ "FOLLOW", 2 }, .{ "GLIDE MS", 0 } });
    defer r.deinit();
    // G major in the key of C, and an A is nearer to the G than to the B.
    r.clock.song = .{ .key = 0b101010110101, .chord = 1 << 7 | 1 << 11 | 1 << 2 };
    r.run(s.x, s.y, .{});
    try near(55, pitchOf(s.y, rate), 0.06);
    r.set("FOLLOW", 1);
    r.run(s.x, s.y, .{});
    try near(57, pitchOf(s.y, rate), 0.06);
    var off: [128]f32 = @splat(0);
    off[57] = -0.31;
    r.clock.tuning = &off;
    r.run(s.x, s.y, .{});
    try near(56.69, pitchOf(s.y, rate), 0.06);
}
test "Dawn Chorus sings thirds of the scale, small ones and large ones, or the notes of the chord" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    const one = [_]Setting{ .{ "LEAD", 0 }, .{ "LEVEL 2", 0 }, .{ "LEVEL 3", 0 }, .{ "HUMAN", 0 }, .{ "GLIDE MS", 0 }, .{ "TIGHT", 100 } };
    for ([_][3]f32{ .{ 60.2, 2, 64 }, .{ 61.8, 2, 65 }, .{ 60, -1, 59 }, .{ 57.1, -7, 45 }, .{ 55, 4, 62 } }) |want| {
        var singer = Singer{};
        singer.sing(s.x, rate, note(want[0]), 0, ah, 0.2);
        try play(.dawn, &(one ++ [_]Setting{.{ "STEP 1", @intFromFloat(want[1]) }}), s.x, s.y, .{});
        errdefer std.debug.print("{d}\n", .{want[0]});
        try near(want[2], pitchOf(s.y, rate), 0.08);
    }
    var singer = Singer{};
    singer.sing(s.x, rate, note(60), 0, ah, 0.2);
    var r = try rigAt(.dawn, rate, &(one ++ [_]Setting{ .{ "STEP 1", 1 }, .{ "FOLLOW", 2 } }));
    defer r.deinit();
    r.clock.song = .{ .key = 0b101010110101, .chord = 1 << 5 | 1 << 9 | 1 << 0 };
    r.run(s.x, s.y, .{});
    try near(65, pitchOf(s.y, rate), 0.08);
    // All of them, with the lead on its own when they are down.
    try play(.dawn, &.{ .{ "LEAD", 100 }, .{ "SINGERS", 0 } }, s.x, s.y, .{});
    const late = syrinx.Throat.lateBy(1, rate);
    for (s.y[late..], s.x[0 .. rate - late]) |y, x| try expect(d.loudest(y - x) < 1e-6);
    // The first one stands on the left.
    try play(.dawn, &(one ++ [_]Setting{.{ "PAN 1", -100 }}), s.x, s.y, .{});
    var sides = both(0);
    for (s.y) |y| sides += y * y;
    try expect(sides[0] > 0.1 and sides[1] < 0.001 * sides[0]);
}
test "the mouth of Howler Monkey rings where its vowels do, at every rate" {
    for ([_]f32{ 44100, 48000, 96000, 192000 }) |at| {
        const n: usize = @intFromFloat(at);
        const x = try alloc.alloc(Pair, n);
        defer alloc.free(x);
        const y = try alloc.alloc(Pair, n);
        defer alloc.free(y);
        t.hiss(x, 5, 0.3);
        for ([_]struct { i32, [3]f32 }{ .{ 4, ah }, .{ 9, ee }, .{ 6, .{ 660, 1720, 2410 } } }) |want| {
            var r = try rigAt(.howler, at, &.{ .{ "MODEL", 4 }, .{ "MOTION", 2 }, .{ "VOWEL A", want[0] }, .{ "NEAR", 0 }, .{ "FOCUS", 100 } });
            defer r.deinit();
            r.run(x, y, .{});
            const part = y[n / 4 ..];
            var bands: [40]f32 = undefined;
            for (&bands, 0..) |*b, i| {
                const hz = 100 + 100 * @as(f32, @floatFromInt(i));
                const setup = d.Svf.Setup.init(.band, hz, hz / 60, 0, at);
                var f = [2]d.Svf{ .{}, .{} };
                b.* = 0;
                for (part) |v| {
                    const z = f[1].tick(&setup, f[0].tick(&setup, v))[0];
                    b.* += z * z;
                }
            }
            for (want[1]) |hz| {
                const i: usize = @intFromFloat(@round(hz / 100) - 1);
                const top = @max(bands[i - 1], bands[i], bands[i + 1]);
                errdefer std.debug.print("{d} Hz, vowel {d}: nothing at {d}: {any}\n", .{ at, want[0], hz, bands });
                try expect(top > 1.5 * bands[@max(3, i) - 3] or i < 3);
                try expect(top > 1.5 * bands[i + 3] or hz > 1000 and hz < 1100 or i > 21);
            }
            // Nothing above the mouth.
            const over = d.Svf.Setup.init(.high, 9000, 0.7, 0, at);
            var f = [2]d.Svf{ .{}, .{} };
            var high: f32 = 0;
            for (part) |v| {
                const z = f[1].tick(&over, f[0].tick(&over, v))[0];
                high += z * z;
            }
            try expect(@sqrt(high / @as(f32, @floatFromInt(part.len))) < 0.03 * t.power(part));
        }
    }
}
test "Howler Monkey says with an instrument what a voice says, and closes its mouth with it" {
    const s = try t.Sound.init(2 * rate);
    defer s.deinit();
    const voice = try alloc.alloc(Pair, s.x.len);
    defer alloc.free(voice);
    t.hiss(s.x, 5, 0.3);
    var scores: [2]f32 = undefined;
    for (&scores, [_][3]f32{ ah, ee }) |*score, vowel| {
        var singer = Singer{};
        singer.sing(voice[0..rate], rate, note(48), 0.2, vowel, 0.2);
        @memset(voice[rate..], both(0));
        try play(.howler, &.{ .{ "MODEL", 4 }, .{ "NEAR", 0 }, .{ "CRISP", 0 }, .{ "LIPS", 100 } }, s.x, s.y, .{ .side = voice });
        score.* = between(s.y[0..rate], 1000, 2500);
        const loud = t.power(s.y[rate / 4 .. rate]);
        const shut = t.power(s.y[rate + rate / 2 ..]);
        errdefer std.debug.print("loud {d} shut {d}\n", .{ loud, shut });
        try expect(loud > 0.03 and shut < 0.02 * loud);
    }
    errdefer std.debug.print("{any}\n", .{scores});
    try expect(scores[0] - scores[1] > 12);
}
test "Howler Monkey speaks in time with the song, and all its parts are about as loud" {
    const s = try t.Sound.init(2 * rate);
    defer s.deinit();
    var singer = Singer{};
    singer.sing(s.x, rate, 110, 0, .{ 500, 1500, 2500 }, 0.2);
    for (0..5) |model| for (0..6) |motion| {
        var r = try rigAt(.howler, rate, &.{ .{ "MODEL", @intCast(model) }, .{ "MOTION", @intCast(motion) }, .{ "PHRASE", @intCast(motion) } });
        defer r.deinit();
        r.clock.playing = true;
        r.clock.step = 2.0 / 48000.0;
        r.run(s.x, s.y, .{});
        const loud = t.power(s.y[rate / 2 ..]);
        try expect(loud > 0.02 and loud < 0.4);
    };
    for ([_]i32{ -12, 0, 12, 24, 36 }) |drive| {
        try play(.howler, &.{ .{ "MOTION", 2 }, .{ "VOWEL A", 4 }, .{ "DRIVE DB", drive } }, s.x, s.y, .{});
        const loud = t.power(s.y[rate / 2 ..]);
        try expect(loud > 0.03 and loud < 0.3);
    }
}
test "Still Water evens out a voice, and holds back what is sharp, airy or windy" {
    const s = try t.Sound.init(4 * rate);
    defer s.deinit();
    const plain = [_]Setting{ .{ "RIDE", 0 }, .{ "ESSES", 0 }, .{ "BREATHS", 0 }, .{ "POPS", 0 }, .{ "MUD DB", 0 }, .{ "NEAR DB", 0 }, .{ "AIR DB", 0 }, .{ "LOW CUT", 20 } };
    // First soft and then loud.
    var singer = Singer{};
    singer.sing(s.x[0 .. 2 * rate], rate, 200, 0.3, ah, 0.15);
    singer.sing(s.x[2 * rate ..], rate, 200, 0.3, ah, 0.6);
    const apart = struct {
        fn f(y: []const Pair) f32 {
            return d.decibels(t.power(y[3 * rate .. 4 * rate]) / t.power(y[rate .. 2 * rate]));
        }
    }.f;
    try play(.still_water, &plain, s.x, s.y, .{});
    try near(apart(s.x), apart(s.y), 0.2);
    var r = try rigAt(.still_water, rate, &plain);
    defer r.deinit();
    r.set("RIDE", 100);
    r.run(s.x, s.y, .{});
    errdefer std.debug.print("{d} dB apart, and then {d}\n", .{ apart(s.x), apart(s.y) });
    try expect(apart(s.y) < 0.35 * apart(s.x));
    // A voice, a sharp S as loud as it, a breath, and wind.
    singer.sing(s.x, rate, 200, 0.3, ah, 0.2);
    const spots = [3]usize{ rate, 2 * rate, 3 * rate };
    const long = rate / 4;
    var noise = d.Noise{};
    var f: d.Svf = .{};
    var low: d.Svf = .{};
    const high = d.Svf.Setup.init(.high, 6500, 0.7, 0, rate);
    const deep = d.Svf.Setup.init(.low, 50, 0.7, 0, rate);
    for (0..long) |i| {
        const w = @sin(std.math.pi * @as(f32, @floatFromInt(i)) / long);
        s.x[spots[0] + i] = f.tick(&high, both(noise.next())) * both(0.3 * w);
        s.x[spots[1] + i] = both(noise.next() * 0.015 * w);
        s.x[spots[2] + i] += low.tick(&deep, both(noise.next())) * both(9 * w);
    }
    for ([_][]const u8{ "ESSES", "BREATHS", "POPS" }, spots, 0..) |name, at, i| {
        try play(.still_water, &plain, s.x, s.y, .{});
        const before = t.power(s.y[at + long / 4 ..][0 .. long / 2]);
        const voice = t.power(s.y[at + rate / 2 ..][0..long]);
        try play(.still_water, &(plain ++ [_]Setting{.{ name, 100 }}), s.x, s.y, .{});
        const after = t.power(s.y[at + long / 4 ..][0 .. long / 2]);
        errdefer std.debug.print("{s}: {d} to {d}, the voice {d} to {d}\n", .{ name, before, after, voice, t.power(s.y[at + rate / 2 ..][0..long]) });
        const most = [_]f32{ 0.35, 0.2, 0.6 };
        try expect(after < before * most[i]);
        try near(0, d.decibels(t.power(s.y[at + rate / 2 ..][0..long]) / voice), 0.5);
    }
}
test "Foghorn lets through what its machines do, and is silent when nobody speaks" {
    const s = try t.Sound.init(2 * rate);
    defer s.deinit();
    for (0..8) |model| {
        const only = [_]Setting{ .{ "MODEL", @intCast(model) }, .{ "GATE", 0 } };
        var got: [3]f32 = undefined;
        for (&got, [_]f32{ 60, 1500, 9000 }) |*g, hz| {
            t.sine(s.x, hz, 0.25);
            try play(.foghorn, &(only ++ [_]Setting{ .{ "NOISE", 0 }, .{ "CODEC", 0 }, .{ "SQUEEZE", 0 }, .{ "DRIVE DB", 0 }, .{ "WOBBLE", 0 } }), s.x, s.y, .{});
            g.* = t.tone(s.y[rate..], hz, 0);
        }
        errdefer std.debug.print("model {d}: {any}\n", .{ model, got });
        try expect(got[0] < 0.2 * got[1] and got[2] < 0.15 * got[1]);
        var singer = Singer{};
        singer.sing(s.x[0..rate], rate, 150, 0.4, ah, 0.2);
        @memset(s.x[rate..], both(0));
        try play(.foghorn, &.{ .{ "MODEL", @intCast(model) }, .{ "NOISE", 100 } }, s.x, s.y, .{});
        const loud = t.power(s.y[rate / 4 .. rate]);
        try expect(loud > 0.05 and loud < 0.4);
        errdefer std.debug.print("then {d}, {any}\n", .{ t.power(s.y[rate * 7 / 4 ..]), s.y[2 * rate - 1] });
        try expect(t.power(s.y[rate * 7 / 4 ..]) < 1e-4);
    }
}
test "Magpie opens the bands of the voice, silent without it, and as loud with every bank and carrier" {
    const s = try t.Sound.init(2 * rate);
    defer s.deinit();
    var singer = Singer{};
    singer.sing(s.x, rate, 130, 0.3, ah, 0.2);
    var least: f32 = 100;
    var most: f32 = 0;
    for (0..4) |model| for (1..5) |carrier| {
        try play(.vox330, &.{ .{ "MODEL", @intCast(model) }, .{ "CARRIER", @intCast(carrier) }, .{ "ENSEMBLE", 0 } }, s.x, s.y, .{});
        const loud = t.power(s.y[rate / 2 ..]);
        least = @min(least, loud);
        most = @max(most, loud);
    };
    try expect(most < 2 * least);
    for (0..4) |model| {
        var scores: [2]f32 = undefined;
        for (&scores, [_][3]f32{ ah, ee }) |*score, vowel| {
            singer.sing(s.x, rate, 130, 0.3, vowel, 0.2);
            try play(.vox330, &.{.{ "MODEL", @intCast(model) }}, s.x, s.y, .{});
            score.* = between(s.y, 1000, 2300);
        }
        errdefer std.debug.print("bank {d}: {any}\n", .{ model, scores });
        try expect(scores[0] - scores[1] > 9);
    }
    @memset(s.x, both(0));
    try play(.vox330, &.{}, s.x, s.y, .{});
    try expect(t.power(s.y) < 1e-6);
}
test "Magpie holds a vowel, plays the chord of the song, stays as loud when it is spread, and folds nothing back" {
    const s = try t.Sound.init(2 * rate);
    defer s.deinit();
    var singer = Singer{};
    singer.sing(s.x, rate, 130, 0.3, ah, 0.2);
    var r = try rigAt(.vox330, rate, &.{});
    defer r.deinit();
    r.run(s.x, s.y, .{});
    const loud = t.power(s.y[rate..]);
    r.set("HOLD", 1);
    @memset(s.x, both(0));
    r.run(s.x, s.y, .{});
    try near(0, d.decibels(t.power(s.y[rate..]) / loud), 4);
    // F major over a note of C2, so C, F and A.
    singer.sing(s.x, rate, 130, 0.3, ah, 0.2);
    var a = try rigAt(.vox330, rate, &.{ .{ "CHORD", 10 }, .{ "NOTE", 60 }, .{ "CARRIER", 3 }, .{ "ENSEMBLE", 0 }, .{ "COLOR", 0 } });
    defer a.deinit();
    a.clock.song = .{ .key = 0b101010110101, .chord = 1 << 5 | 1 << 9 | 1 << 0 };
    a.run(s.x, s.y, .{});
    const part = s.y[rate..];
    for ([_]f32{ 60, 65, 69 }) |key| {
        // It swings, so all of a small stretch counts.
        var there: f32 = 0;
        var beside: f32 = 0;
        for (0..12) |i| {
            const by = @as(f32, @floatFromInt(i)) * 0.02 - 0.11;
            there += t.tone(part, note(key + by), 0);
            beside += t.tone(part, note(key + 1.5 + by), 0);
        }
        errdefer std.debug.print("{d}: {d} and {d}\n", .{ key, there, beside });
        try expect(there > 4 * beside);
    }
    var levels: [2]f32 = undefined;
    for (&levels, [_]i32{ 0, 100 }) |*level, spread| {
        try play(.vox330, &.{ .{ "SPREAD", spread }, .{ "ENSEMBLE", 0 }, .{ "MODEL", 3 } }, s.x, s.y, .{});
        level.* = t.power(s.y[rate..]);
    }
    try near(0, d.decibels(levels[1] / levels[0]), 1);
    // A high saw has nothing between its overtones.
    t.hiss(s.x, 3, 0.3);
    try play(.vox330, &.{ .{ "CARRIER", 3 }, .{ "CHORD", 1 }, .{ "NOTE", 84 }, .{ "MODEL", 3 }, .{ "ENSEMBLE", 0 }, .{ "SIBILANCE", 0 }, .{ "COLOR", 0 }, .{ "HOLD", 0 }, .{ "RELEASE", 1500 } }, s.x, s.y, .{});
    const base = note(84);
    var own: f32 = 0;
    var other: f32 = 0;
    for (0..9) |i| {
        const by = @as(f32, @floatFromInt(i)) * 0.004 - 0.016;
        own += t.tone(s.y[rate..], base * (3 + by), 0);
        other += t.tone(s.y[rate..], base * (2.5 + by), 0);
    }
    errdefer std.debug.print("{d} and {d}\n", .{ own, other });
    try expect(own > 20 * other);
}
test "Magpie lets consonants through as a hiss, of soft voices too" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    for ([_]f32{ 0.3, 0.01 }) |level| {
        var f: d.Svf = .{};
        var n = d.Noise{};
        const high = d.Svf.Setup.init(.high, 5000, 0.7, 0, rate);
        for (s.x) |*x| x.* = f.tick(&high, both(n.next())) * both(level);
        var got: [2]f32 = undefined;
        for (&got, [_]i32{ 0, 100 }) |*g, amount| {
            try play(.vox330, &.{ .{ "SIBILANCE", amount }, .{ "MODEL", 3 }, .{ "ENSEMBLE", 0 }, .{ "NOTE", 36 }, .{ "CARRIER", 1 } }, s.x, s.y, .{});
            g.* = t.power(s.y[rate / 4 ..]);
        }
        errdefer std.debug.print("{d}: {any}\n", .{ level, got });
        try expect(got[1] > 2 * got[0]);
    }
}
test "all voices run at 192 kHz, and their lines never run over" {
    const s = try t.Sound.init(96000);
    defer s.deinit();
    var singer = Singer{};
    singer.sing(s.x, 192000, 180, 0.3, ah, 0.2);
    for ([_]fx.Kind{ .vox330, .howler, .nightingale, .dawn, .kelpie, .still_water, .foghorn }) |kind| for ([_]bool{ false, true }) |full| {
        var r = try rigAt(kind, 192000, &.{});
        defer r.deinit();
        if (full) for (fx.params(kind), 0..) |p, i| {
            if (p.labels == null and !std.mem.eql(u8, p.name, "OUT DB")) r.values[i] = @floatFromInt(p.max);
        };
        r.run(s.x, s.y, .{ .side = s.x });
        for (s.y) |y| try expect(d.loudest(y) < 20);
        if (!full) try expect(t.power(s.y[48000..]) > 0.01);
    };
}
test "Kelpie says the same vowels as loud as before, at another pitch, or without any" {
    const s = try t.Sound.init(rate);
    defer s.deinit();
    var singer = Singer{};
    for (0..5) |cords| {
        var scores: [2]f32 = undefined;
        for (&scores, [_][3]f32{ ah, ee }) |*score, vowel| {
            singer.sing(s.x, rate, note(50.3), 0.2, vowel, 0.2);
            try play(.kelpie, &.{ .{ "CORDS", @intCast(cords) }, .{ "NOTE", 43 } }, s.x, s.y, .{});
            score.* = between(s.y, 1000, 2300);
            const db = d.decibels(t.power(s.y[rate / 4 ..]) / t.power(s.x[rate / 4 ..]));
            errdefer std.debug.print("cords {d}: {d} dB, sings {d}\n", .{ cords, db, pitchOf(s.y, rate) });
            try expect(@abs(db) < 4);
            if (cords < 2) try near(43, pitchOf(s.y, rate), 0.15);
            if (cords == 3) try expect(pitchOf(s.y, rate) == 0);
        }
        errdefer std.debug.print("cords {d}: {any}\n", .{ cords, scores });
        try expect(scores[0] - scores[1] > 6);
    }
    singer.sing(s.x, rate, note(50.3), 0, ah, 0.2);
    for ([_]struct { i32, i32, f32 }{ .{ 0, 0, 50.3 }, .{ 0, -12, 38.3 }, .{ 1, 0, 50 }, .{ 1, 12, 62 } }) |want| {
        try play(.kelpie, &.{ .{ "TUNE", want[0] }, .{ "SHIFT", want[1] } }, s.x, s.y, .{});
        try near(want[2], pitchOf(s.y, rate), 0.15);
    }
    @memset(s.x, both(0));
    try play(.kelpie, &.{}, s.x, s.y, .{});
    try expect(t.power(s.y) < 1e-6);
}

fn strength(x: []const Pair) f32 {
    var sum: f32 = 0;
    for (x) |a| sum += a[0] * a[0];
    return @sqrt(sum / @as(f32, @floatFromInt(x.len)));
}

test "the talking toy says a voice back at its pitch or at another, and is still without one" {
    const x = try alloc.alloc(Pair, rate);
    defer alloc.free(x);
    const y = try alloc.alloc(Pair, rate);
    defer alloc.free(y);
    @memset(x, both(0));
    try play(.utterance, &.{}, x, y, .{});
    try expect(strength(y) < 1e-3);
    var singer = Singer{};
    singer.sing(x, rate, note(48), 0, ah, 0.2);
    try play(.utterance, &.{}, x, y, .{});
    const half = y[rate / 2 ..];
    try expect(strength(half) > 0.02 and strength(half) < 1);
    try near(48, pitchOf(y, rate), 1);
    try play(.utterance, &.{.{ "SHIFT", 7 }}, x, y, .{});
    try near(55, pitchOf(y, rate), 1);
    try play(.utterance, &.{ .{ "PITCH", 1 }, .{ "NOTE", 40 } }, x, y, .{});
    try near(40, pitchOf(y, rate), 1);
}

test "the talking toy spells by itself in time, at every rate, and survives being bent" {
    for ([_]f32{ 22050, 48000, 192000 }) |at| {
        const n: usize = @intFromFloat(at * 2);
        const x = try alloc.alloc(Pair, n);
        defer alloc.free(x);
        const y = try alloc.alloc(Pair, n);
        defer alloc.free(y);
        @memset(x, both(0));
        for ([_]i32{ 1, 2, 3 }) |source| {
            var r = try rigAt(.utterance, at, &.{ .{ "SOURCE", source }, .{ "BEND", if (source == 3) 100 else 0 } });
            defer r.deinit();
            r.run(x, y, .{});
            try expect(strength(y) > 0.01 and strength(y) < 2);
            for (y) |v| try expect(d.loudest(v) < 8);
        }
    }
}

test "the talking toy says the words of the song, and its clock and its jack do as they say" {
    const x = try alloc.alloc(Pair, 2 * rate);
    defer alloc.free(x);
    const y = try alloc.alloc(Pair, 2 * rate);
    defer alloc.free(y);
    const z = try alloc.alloc(Pair, 2 * rate);
    defer alloc.free(z);
    @memset(x, both(0));
    var lyrics: @import("words").Recital = .{};
    lyrics.read("shine on\nsilver river");
    for ([_]i32{ 4, 5 }) |source| {
        var r = try rigAt(.utterance, rate, &.{.{ "SOURCE", source }});
        defer r.deinit();
        r.run(x, y, .{});
        try expect(strength(y) > 0.01 and strength(y) < 2);
        var sung = try rigAt(.utterance, rate, &.{.{ "SOURCE", source }});
        defer sung.deinit();
        sung.clock.recital = &lyrics;
        sung.run(x, z, .{});
        try expect(strength(z) > 0.01 and strength(z) < 2);
        var apart: f32 = 0;
        for (y, z) |a, b| apart = @max(apart, @abs(a[0] - b[0]));
        try expect(apart > 0.05);
    }
    // Another size of mouth, the same pitch.
    var singer = Singer{};
    singer.sing(x, rate, note(48), 0, ah, 0.2);
    for ([_]i32{ 70, 140 }) |clock| {
        try play(.utterance, &.{.{ "CLOCK %", clock }}, x, y, .{});
        errdefer std.debug.print("clock {d}: {d}\n", .{ clock, pitchOf(y, rate) });
        try near(48, pitchOf(y, rate), 1);
    }
    // One volt is an octave.
    try play(.utterance, &.{}, x, y, .{ .cv = 1 });
    try near(60, pitchOf(y, rate), 1);
}
