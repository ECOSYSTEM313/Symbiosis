//! Tests of the drums after published circuits and chips.
const std = @import("std");
const drums = @import("root.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const Synth = drums.Synth;
const kinds = [_]drums.Kind{ .hammerhead, .cowbird, .razorbill, .hailstone, .starfall, .taiga, .gale, .cinder, .mantis, .locust, .coyote, .prism_16, .relay_kick, .relay_snare, .relay_clap, .relay_metal, .relay_skin };
const alloc = std.testing.allocator;

/// Sets knobs by their names. The others stay where they begin.
fn turn(s: Synth, knobs: anytype) !void {
    var values: [16]i32 = undefined;
    const all = drums.controls(s);
    for (all, 0..) |c, i| values[i] = c.initial;
    inline for (knobs) |k| {
        const i = for (all, 0..) |c, i| {
            if (std.mem.eql(u8, c.name, k[0])) break i;
        } else return error.NoSuchKnob;
        values[i] = k[1];
    }
    s.set(values[0..all.len]);
}
fn play(s: Synth, out: []f64) void {
    for (out) |*y| y.* = s.next()[0];
}
/// Its pitch, by the times that it goes up through zero.
fn pitchOf(x: []const f64, rate: f64) f64 {
    var first: ?f64 = null;
    var last: f64 = 0;
    var n: f64 = 0;
    for (x[1..], x[0 .. x.len - 1], 0..) |b, a, i| if (a <= 0 and b > 0) {
        const at = @as(f64, @floatFromInt(i)) + a / (a - b);
        if (first == null) first = at else n += 1;
        last = at;
    };
    return if (n == 0) 0 else rate * n / (last - first.?);
}
/// How much of it is high, as its slope against its size.
fn bright(x: []const f64) f64 {
    var slope: f64 = 0;
    var size: f64 = 1e-12;
    for (x[1..], x[0 .. x.len - 1]) |b, a| {
        slope += (b - a) * (b - a);
        size += b * b;
    }
    return slope / size;
}

test "every new drum sounds the same after a reset, follows the force of a hit and dies away, whatever its sound" {
    for (kinds) |kind| {
        errdefer std.debug.print("Voice {s}\n", .{drums.name(kind)});
        const all = drums.controls(kind);
        const sounds: usize = if (all[0].labels) |l| l.len else 1;
        for (0..sounds) |sound| {
            errdefer std.debug.print("Sound {d}\n", .{sound});
            const s = try Synth.create(alloc, kind, 48000);
            defer s.destroy(alloc);
            var values: [16]i32 = undefined;
            for (all, 0..) |c, i| values[i] = c.initial;
            if (sounds > 1) values[0] = @intCast(sound);
            s.set(values[0..all.len]);
            try expect(!s.active());
            s.trigger(1, 36, false);
            try expect(s.active());
            var loud: [4096]f64 = undefined;
            play(s, &loud);
            var peak: f64 = 0;
            for (loud) |x| peak = @max(peak, @abs(x));
            try expect(peak > 0.2 and peak <= 1);
            s.reset();
            s.trigger(1, 36, false);
            for (loud) |x| try equal(x, s.next()[0]);
            var last: f64 = 0;
            for (0..6 * 48000) |_| {
                if (!s.active()) break;
                last = s.next()[0];
            }
            try expect(!s.active());
            // It has not been cut off while it could still be heard.
            try expect(@abs(last) < 0.001);
            try equal([2]f64{ 0, 0 }, s.next());
            s.reset();
            s.trigger(0.2, 36, false);
            var soft: f64 = 0;
            for (0..loud.len) |_| soft = @max(soft, @abs(s.next()[0]));
            try expect(soft > 0 and soft < peak * 0.65);
        }
    }
}
test "the new drums stay within bounds at the ends of their knobs, in rolls, with a moving pitch, at every rate" {
    for (kinds) |kind| {
        errdefer std.debug.print("Voice {s}\n", .{drums.name(kind)});
        const all = drums.controls(kind);
        for ([_]f64{ 8000, 44100, 192000 }) |rate| {
            const s = try Synth.create(alloc, kind, rate);
            defer s.destroy(alloc);
            var dice = std.Random.DefaultPrng.init(7);
            const r = dice.random();
            for (0..14) |pass| {
                var values: [16]i32 = undefined;
                for (all, 0..) |c, i| {
                    const max: i32 = if (c.labels) |l| @intCast(l.len - 1) else c.max;
                    values[i] = switch (pass) {
                        0 => c.min,
                        1 => max,
                        2 => if (i % 2 == 0) max else c.min,
                        3 => if (i % 2 == 0) c.min else max,
                        else => r.intRangeAtMost(i32, c.min, max),
                    };
                }
                s.set(values[0..all.len]);
                for (0..1500) |i| {
                    if (i < 24 or i % 137 == 0) s.trigger(r.float(f64), 47, false);
                    if (i % 11 == 0) s.tune(r.float(f64) * 20 - 10);
                    for (s.next()) |x| try expect(std.math.isFinite(x) and @abs(x) <= 1);
                }
            }
        }
    }
}
test "a drum that is struck again while it sounds has no step in its wave" {
    for ([_]drums.Kind{ .hammerhead, .hailstone, .starfall, .razorbill, .cinder }) |kind| {
        errdefer std.debug.print("Voice {s}\n", .{drums.name(kind)});
        const s = try Synth.create(alloc, kind, 48000);
        defer s.destroy(alloc);
        // A click is meant to be one.
        if (kind == .hailstone) try turn(s, .{.{ "CLICK", 0 }});
        s.trigger(1, 36, false);
        var before: f64 = 0;
        for (0..1777) |_| before = s.next()[0];
        // Wait for a place where the wave stands high.
        while (@abs(before) < 0.15) before = s.next()[0];
        s.trigger(1, 36, false);
        const now = s.next()[0];
        try expect(@abs(now - before) < 0.5 * @abs(before) + 0.12);
    }
}
test "drums with a pitch in hertz ring there, and an octave on the cable is an octave" {
    var x: [24000]f64 = undefined;
    for ([_]struct { drums.Kind, f64 }{ .{ .hammerhead, 80 }, .{ .hailstone, 80 }, .{ .starfall, 80 }, .{ .coyote, 80 }, .{ .razorbill, 80 } }) |k| {
        errdefer std.debug.print("Voice {s}\n", .{drums.name(k[0])});
        const s = try Synth.create(alloc, k[0], 48000);
        defer s.destroy(alloc);
        for ([_]f64{ 0, 1, 2 }) |octave| {
            s.reset();
            switch (k[0]) {
                .coyote => try turn(s, .{ .{ "PITCH HZ", 80 }, .{ "DECAY MS", 6000 }, .{ "TENSION", 0 }, .{ "DAMP", 100 }, .{ "STRETCH", 0 } }),
                .razorbill => try turn(s, .{ .{ "PITCH HZ", 80 }, .{ "DECAY MS", 5000 }, .{ "SWEEP", 0 }, .{ "INDEX", 0 }, .{ "FOLD", 0 } }),
                .hammerhead => try turn(s, .{ .{ "PITCH HZ", 80 }, .{ "DECAY MS", 4000 }, .{ "SWEEP", 0 } }),
                else => try turn(s, .{ .{ "PITCH HZ", 80 }, .{ "DECAY MS", 5000 }, .{ "SWEEP", 0 }, .{ "NOISE", 0 } }),
            }
            s.tune(octave);
            s.trigger(1, 36, false);
            play(s, &x);
            play(s, &x);
            try std.testing.expectApproxEqRel(k[1] * @exp2(octave), pitchOf(&x, 48000), 0.006);
        }
    }
}
test "the bent triangle of Hammerhead waits before it falls, and the tight one gets to its end" {
    const s = try Synth.create(alloc, .hammerhead, 48000);
    defer s.destroy(alloc);
    var x: [960]f64 = undefined;
    try turn(s, .{ .{ "CORE", 1 }, .{ "PITCH HZ", 50 }, .{ "SWEEP", 400 }, .{ "HOLD MS", 200 }, .{ "FALL MS", 20 }, .{ "CLICK", 0 }, .{ "DRIVE", 0 } });
    s.trigger(1, 36, false);
    play(s, &x);
    try std.testing.expectApproxEqRel(@as(f64, 800), pitchOf(&x, 48000), 0.02);
    try turn(s, .{ .{ "CORE", 2 }, .{ "PITCH HZ", 50 }, .{ "SWEEP", 400 }, .{ "HOLD MS", 0 }, .{ "FALL MS", 40 }, .{ "CLICK", 0 }, .{ "DRIVE", 0 }, .{ "DECAY MS", 4000 } });
    s.reset();
    s.trigger(1, 36, false);
    for (0..4) |_| play(s, &x);
    var rest: [9600]f64 = undefined;
    play(s, &rest);
    try std.testing.expectApproxEqRel(@as(f64, 50), pitchOf(&rest, 48000), 0.005);
}
test "Razorbill keeps its middle when the index goes up through zero, and folds the start brighter than the end" {
    const s = try Synth.create(alloc, .razorbill, 48000);
    defer s.destroy(alloc);
    var x: [9600]f64 = undefined;
    // With a ratio of one, all tones are above each other in whole steps, and the wave
    // comes back after each turn of the pitch.
    try turn(s, .{ .{ "PITCH HZ", 100 }, .{ "SWEEP", 0 }, .{ "RATIO", 100 }, .{ "INDEX", 60 }, .{ "INDEX MS", 3000 }, .{ "FEEDBACK", 0 }, .{ "DECAY MS", 5000 } });
    s.trigger(1, 36, false);
    play(s, &x);
    var far: f64 = 0;
    var size: f64 = 0;
    for (x[4800..9120], x[5280..9600]) |a, b| {
        far += (a - b) * (a - b);
        size += a * a;
    }
    try expect(far < 0.01 * size);
    try turn(s, .{ .{ "INDEX", 0 }, .{ "FOLD", 100 }, .{ "SWEEP", 0 }, .{ "DECAY MS", 3000 } });
    s.reset();
    s.trigger(1, 36, false);
    play(s, &x);
    const start = bright(x[0..2400]);
    play(s, &x);
    try expect(start > 1.5 * bright(&x));
}
test "Taiga howls at its corner without a tone, and falls silent with the hit" {
    const s = try Synth.create(alloc, .taiga, 48000);
    defer s.destroy(alloc);
    var x: [9600]f64 = undefined;
    var peaks: [2]f64 = undefined;
    for ([_]i32{ 0, 100 }, &peaks) |howl, *peak| {
        s.reset();
        try turn(s, .{ .{ "HOWL", howl }, .{ "F SWEEP", 0 }, .{ "CUTOFF", 1500 }, .{ "NOISE", 100 }, .{ "DECAY MS", 1000 } });
        s.trigger(1, 36, false);
        play(s, &x);
        // The band around the corner against everything.
        var f = @import("strike.zig").Poles{};
        const set = @import("strike.zig").Poles.Set.at(1500, 0.1, 48000);
        var inside: f64 = 0;
        var all: f64 = 0;
        for (x) |v| {
            const b = f.next(v, &set)[1];
            inside += b * b;
            all += v * v;
        }
        peak.* = inside / all;
    }
    errdefer std.debug.print("{any}\n", .{peaks});
    try expect(peaks[1] > 2 * peaks[0]);
}
test "the wind of Gale spreads a tone into noise and leaves it alone at zero" {
    const s = try Synth.create(alloc, .gale, 48000);
    defer s.destroy(alloc);
    var x: [9600]f64 = undefined;
    var last: f64 = 0;
    for ([_]i32{ 0, 50, 100 }) |wind| {
        s.reset();
        try turn(s, .{ .{ "WIND", wind }, .{ "NOISE", 0 }, .{ "SWEEP", 0 } });
        s.trigger(1, 36, false);
        play(s, &x);
        const now = bright(&x);
        try expect(now > 1.5 * last);
        last = now;
        if (wind == 0) try std.testing.expectApproxEqRel(@as(f64, 130), pitchOf(&x, 48000), 0.005);
    }
}
test "Cinder sags when it is loud, comes back, and no two hits are alike with chaos" {
    const s = try Synth.create(alloc, .cinder, 48000);
    defer s.destroy(alloc);
    try turn(s, .{ .{ "SAG", 100 }, .{ "CHAOS", 0 }, .{ "BACK MS", 100 } });
    s.trigger(1, 36, false);
    for (0..1500) |_| _ = s.next();
    const low = s.cinder.rail;
    try expect(low < 0.7);
    for (0..24000) |_| _ = s.next();
    try expect(s.cinder.rail > low + 0.2);
    var x: [2][2000]f64 = undefined;
    for ([_]i32{ 0, 100 }, [_]bool{ true, false }) |chaos, same| {
        s.reset();
        try turn(s, .{ .{ "SAG", 0 }, .{ "CHAOS", chaos }, .{ "NOISE", 0 } });
        for (&x) |*take| {
            s.trigger(1, 36, false);
            play(s, take);
            while (s.active()) _ = s.next();
        }
        var far: f64 = 0;
        for (x[0], x[1]) |a, b| far = @max(far, @abs(a - b));
        errdefer std.debug.print("{d} {any} {any}\n", .{ far, x[0][0..4].*, x[1][0..4].* });
        try expect((far < 0.02) == same);
    }
}
test "the chip drums have a clock of their own, so they sound at the same pitch in every studio" {
    var x: [48000]f64 = undefined;
    for ([_]f64{ 44100, 48000, 96000 }) |rate| {
        const s = try Synth.create(alloc, .mantis, rate);
        defer s.destroy(alloc);
        // The tom without what moves it is a sine.
        try turn(s, .{ .{ "SOUND", 0 }, .{ "BRIGHT", 0 }, .{ "SWEEP", 0 }, .{ "DECAY", 400 }, .{ "PITCH", 120 }, .{ "OUTPUT", 2 } });
        s.trigger(1, 36, false);
        const part = x[0..@intFromFloat(rate * 0.25)];
        play(s, part);
        play(s, part);
        try std.testing.expectApproxEqRel(@as(f64, 96), pitchOf(part, rate), 0.01);
    }
}
test "the metal of Locust is not a tone, and its noise and its snare are something else" {
    const s = try Synth.create(alloc, .locust, 48000);
    defer s.destroy(alloc);
    var x: [4][2400]f64 = undefined;
    for (&x, 0..) |*take, i| {
        s.reset();
        try turn(s, .{ .{ "SOUND", @as(i32, @intCast(i)) }, .{ "DECAY", 400 } });
        s.trigger(1, 36, false);
        play(s, take);
    }
    try expect(bright(&x[0]) > 0.5 and bright(&x[2]) > 0.5);
    try expect(bright(&x[3]) < bright(&x[0]));
    // How like itself it is after any time that a tone could have.
    var best: f64 = 0;
    for (20..600) |lag| {
        var sum: f64 = 0;
        var size: f64 = 1e-9;
        for (x[0][0..1800], x[0][lag..][0..1800]) |a, b| {
            sum += a * b;
            size += 0.5 * (a * a + b * b);
        }
        best = @max(best, sum / size);
    }
    try expect(best < 0.8);
}
test "Coyote's overtones move apart with STRETCH, and a hard hit begins higher" {
    const s = try Synth.create(alloc, .coyote, 48000);
    defer s.destroy(alloc);
    var x: [4800]f64 = undefined;
    var at: [2]f64 = undefined;
    for ([_]i32{ 0, 100 }, &at) |tension, *hz| {
        s.reset();
        try turn(s, .{ .{ "PITCH HZ", 150 }, .{ "DAMP", 100 }, .{ "STRETCH", 0 }, .{ "TENSION", tension }, .{ "HARD", 0 } });
        s.trigger(1, 36, false);
        play(s, &x);
        hz.* = pitchOf(x[480..2400], 48000);
    }
    errdefer std.debug.print("{any}\n", .{at});
    try expect(at[1] > 1.1 * at[0]);
    // A loop without all-pass filters repeats itself. With them it does not.
    var like: [2]f64 = undefined;
    for ([_]i32{ 0, 100 }, &like) |stretch, *l| {
        s.reset();
        try turn(s, .{ .{ "PITCH HZ", 150 }, .{ "DAMP", 60 }, .{ "STRETCH", stretch }, .{ "TENSION", 0 }, .{ "HARD", 60 }, .{ "DECAY MS", 3000 } });
        s.trigger(1, 36, false);
        play(s, &x);
        var sum: f64 = 0;
        var size: f64 = 0;
        for (x[960..4000], x[1280..4320]) |a, b| {
            sum += a * b;
            size += 0.5 * (a * a + b * b);
        }
        l.* = sum / size;
    }
    errdefer std.debug.print("{any}\n", .{like});
    try expect(like[0] > 0.9 and like[1] < 0.8);
}
