//! The circuits of Sequential's synthesizers in the rack: what each new module
//! does, and what they do together.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Voices = @import("voices.zig");
const Rig = @import("tests.zig").Rig;
const Bench = @import("vintage_tests.zig").Bench;
const energy = @import("vintage_tests.zig").energy;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const expect = std.testing.expect;
const rate = 48000;

/// A sine at a jack, for the block with this number.
fn sing(b: Bench, jack: usize, voice: usize, hz: f64, n: usize) void {
    for (&b.hand.in.values[jack][voice], 0..) |*x, i| {
        const t = @as(f64, @floatFromInt(n * sig.block + i)) / rate;
        x.* = sig.both(@floatCast(0.5 * @sin(std.math.tau * @mod(hz * t, 1))));
    }
}
fn cvOf(b: Bench, jack: usize, voice: usize) []const f32 {
    return &b.m.out[jack].cv.data[voice];
}
fn audioOf(b: Bench, jack: usize, voice: usize) []const sig.Pair {
    return &b.m.out[jack].audio.data[voice];
}
fn same(a: []const sig.Pair, b: []const sig.Pair, limit: f32) !void {
    for (a, b) |x, y| try expect(@reduce(.Max, @abs(x - y)) <= limit);
}

test "with UNISON several voices play each key, apart in pitch and in place" {
    var v = Voices{};
    var out: [6]sig.Signal = @splat(.silent(.cv));
    var notes = sig.Notes{};
    for ([_]u7{ 60, 72, 67 }) |k| _ = notes.push(.{ .frame = 0, .on = true, .lane = 0, .pitch = k, .velocity = 127, .drum = false });
    // Eight voices make two keys of three, and the third key takes the oldest.
    v.process(&.{ .used = 8, .glide = 1, .legato = false, .each = 3, .detune = 0.1 }, &.{&notes}, &out, 64);
    for (&out) |*o| try equal(6, o.cv.voices);
    const pitches = [_]f32{ 7.0 / 12.0, 7.0 / 12.0, 7.0 / 12.0, 1, 1, 1 };
    for (pitches, [_]f32{ -1, 0, 1, -1, 0, 1 }, 0..) |p, place, k| {
        try near(p + place * 0.05, out[0].cv.data[k][63], 1e-5);
        try equal(1, out[1].cv.data[k][63]);
        try equal(place, out[5].cv.data[k][63]);
    }
    // More of them for each key than there are voices at all.
    v = .{};
    v.process(&.{ .used = 2, .glide = 1, .legato = false, .each = 8, .detune = 0.1 }, &.{&notes}, &out, 64);
    try equal(2, out[0].cv.voices);
    try near(7.0 / 12.0 - 0.05, out[0].cv.data[0][63], 1e-5);
    // Alone, each voice has a place of its own, and they balance each other.
    v = .{};
    v.process(&.{ .used = 8, .glide = 1, .legato = false, .detune = 0.1 }, &.{&notes}, &out, 64);
    var sum: f32 = 0;
    for (0..8) |k| {
        for (0..k) |other| try expect(out[5].cv.data[k][0] != out[5].cv.data[other][0]);
        sum += out[5].cv.data[k][0];
        if (k % 2 == 1) try equal(0, sum);
    }
    try equal(0, out[0].cv.data[0][63]);
}

test "a glide by RATE takes longer to notes that are further away" {
    // Frames until it is as good as there, from C4 to a note above it.
    const Run = struct {
        fn long(even: bool, octaves: u7) usize {
            var v = Voices{};
            var out: [6]sig.Signal = @splat(.silent(.cv));
            const time = 0.05;
            const how = Voices.Manner{ .used = 1, .legato = false, .even = even, .glide = if (even) 1.0 / (time * @as(f32, rate)) else 1 - @exp(-3 / (time * @as(f32, rate))) };
            var n: usize = 0;
            while (true) : (n += 1) {
                var notes = sig.Notes{};
                if (n == 0) _ = notes.push(.{ .frame = 0, .on = true, .lane = 0, .pitch = 60 + 12 * octaves, .velocity = 100, .drum = false });
                v.process(&how, &.{&notes}, &out, 64);
                for (out[0].cv.data[0], 0..) |x, i| if (@abs(x - @as(f32, @floatFromInt(octaves))) < 0.03) return n * 64 + i;
            }
        }
    };
    const one: f32 = @floatFromInt(Run.long(true, 1));
    const three: f32 = @floatFromInt(Run.long(true, 3));
    // Each octave takes the time on the knob, and the end a little longer.
    try near(2 * 0.05 * rate, three - one, 5);
    try expect(one > 0.05 * rate and one < 0.06 * rate);
    // By TIME, three octaves hardly take longer than one.
    try expect(@as(f32, @floatFromInt(Run.long(false, 3))) < 1.4 * @as(f32, @floatFromInt(Run.long(false, 1))));
}

/// How often a wave goes up through nothing in a second.
fn climbs(b: Bench, jack: usize, voice: usize, blocks: usize) f32 {
    var n: f32 = 0;
    var last: f32 = 0;
    for (0..blocks) |_| {
        b.run(8);
        for (audioOf(b, jack, voice)) |x| {
            if (last <= 0 and x[0] > 0) n += 1;
            last = x[0];
        }
    }
    return n * rate / @as(f32, @floatFromInt(blocks * sig.block));
}
test "FM at the Lin FM jack counts in cycles, and turns the wave around below nothing" {
    for ([_]Module.Kind{ .cem3340, .ssm2030, .discrete_vco }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        const b = try Bench.init(kind);
        defer b.deinit();
        b.set("AGE", 0);
        const jack = b.plug("Lin FM", 8);
        for (0..8) |v| b.hand.hold(jack, v, 0.25 * @as(f32, @floatFromInt(v)) - 0.75);
        try near(261.6, climbs(b, 3, 1, 750), 1.5);
        // At 100, one is four times the pitch: from 2 below to 5 above.
        b.set("LIN AMT", 100);
        for (0..40) |_| b.run(8);
        for ([_]usize{ 0, 1, 2, 4, 7 }) |v| {
            const times = 1 + 4 * (0.25 * @as(f32, @floatFromInt(v)) - 0.75);
            try near(261.6 * @abs(times), climbs(b, 3, v, 750), 2);
        }
        // A ramp that runs forwards rises slowly and jumps down, and one that
        // runs backwards falls slowly and jumps up.
        for ([_]usize{ 0, 1, 4, 7 }) |v| {
            var falls: usize = 0;
            for (0..4) |_| {
                b.run(8);
                const x = audioOf(b, 1, v);
                for (x[0..63], x[1..]) |p, q| falls += @intFromBool(q[0] < p[0]);
            }
            try expect(if (v < 2) falls > 200 else falls < 50);
        }
        // Where it stands still, it stays where it is.
        b.hand.hold(jack, 3, -0.25);
        b.run(8);
        const at = audioOf(b, 3, 3)[63];
        for (0..20) |_| b.run(8);
        try near(at[0], audioOf(b, 3, 3)[63][0], 1e-3);
    }
}

test "SYNC takes on the pitch of the other oscillator, hard, soft or by turning around" {
    // How well the sound repeats with the pitch of the oscillator at the jack.
    const again = struct {
        fn f(x: []const f32, period: usize) f32 {
            var ab: f32 = 0;
            var aa: f32 = 0;
            for (x[period..], x[0 .. x.len - period]) |a, c| {
                ab += a * c;
                aa += c * c;
            }
            return ab / aa;
        }
    }.f;
    const x = try alloc.alloc(f32, 9600);
    defer alloc.free(x);
    for ([_]Module.Kind{ .cem3340, .ssm2030, .discrete_vco }) |kind| for (0..4) |way| for ([_]i32{ 7, 0 }) |tune| {
        if (kind == .ssm2030 and way == 3) continue;
        errdefer std.debug.print("{t}, {d}, {d}\n", .{ kind, way, tune });
        const b = try Bench.init(kind);
        defer b.deinit();
        b.set("AGE", 0);
        b.set("TUNE", tune);
        b.set("SYNC", @intCast(way));
        const jack = b.plug("Sync", 1);
        // 2.5 cents above middle C, and of a whole number of frames.
        const period = 183;
        for (0..x.len / 64 + 20) |n| {
            for (&b.hand.in.values[jack][0], 0..) |*s, i| s.* = sig.both(if ((n * 64 + i) % period < period / 2) 0.5 else -0.5);
            b.run(1);
            if (n >= 20) for (audioOf(b, 1, 0), x[(n - 20) * 64 ..][0..64]) |y, *to| {
                to.* = y[0];
            };
        }
        const one = again(x, period);
        const two = again(x, 2 * period);
        switch (way) {
            // By itself it is a fifth higher, or so nearly the same that the
            // two cannot be told apart here.
            0 => try expect(tune == 0 or one < 0.98),
            1 => try expect(one > 0.99),
            // It only locks where it is nearly there by itself.
            2 => try expect((one > 0.99) == (tune == 0)),
            // It needs two rounds for one of its own.
            else => try expect(two > 0.99 and (tune == 0 or one < 0.9)),
        }
    };
}

test "SHAPE glides from the triangle over the saw to the pulse" {
    const b = try Bench.init(.discrete_vco);
    defer b.deinit();
    b.set("WIDTH", 30);
    b.set("SHAPE AMT", 100);
    const jack = b.plug("Shape", 1);
    const part = [_][3]f32{ .{ 0, 0, 1 }, .{ 0.5, 0, 0.5 }, .{ 1, 0, 0 }, .{ 0.25, 0.75, 0 }, .{ 0, 1, 0 }, .{ 0, 1, 0 } };
    for ([_]i32{ 0, 50, 100, 175, 200, 200 }, part, 0..) |shape, p, k| {
        // The last one with the jack instead of the knob, and past the end.
        b.hand.hold(jack, 0, if (k == 5) 3 else 0);
        b.set("SHAPE", if (k == 5) 50 else shape);
        for (0..100) |_| b.run(1);
        for (0..64) |i| {
            const want = p[0] * audioOf(b, 1, 0)[i][0] + p[1] * audioOf(b, 2, 0)[i][0] + p[2] * audioOf(b, 3, 0)[i][0];
            try near(want, audioOf(b, 0, 0)[i][0], 1e-4);
        }
    }
}

test "the modes of the SSM2040 and the CEM3320 are as steep as they say, and AGE sets voices apart" {
    for ([_]Module.Kind{ .ssm2040, .cem3320 }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        // From three octaves away from the cutoff to four, in decibels.
        for ([_]f32{ -24, -18, -12, -6, -12, -24 }, 0..) |slope, mode| {
            errdefer std.debug.print("mode {d}\n", .{mode});
            var level: [2]f32 = undefined;
            for (&level, [_]f64{ 3, 4 }) |*to, away| {
                const b = try Bench.init(kind);
                defer b.deinit();
                b.set("AGE", 0);
                b.set("RESO", 0);
                b.set("DRIVE DB", -18);
                b.set("MODE", @intCast(mode));
                const cutoff: f64 = if (mode == 5) 4000 else 250;
                b.set("CUTOFF", @intFromFloat(cutoff));
                const in = b.plug("In", 1);
                const hz = cutoff * @exp2(if (mode == 5) -away else away);
                var sum: f32 = 0;
                for (0..600) |n| {
                    sing(b, in, 0, hz, n);
                    b.run(1);
                    if (n >= 300) sum += energy(b.audio(0));
                }
                to.* = 10 * @log10(sum);
            }
            try near(slope, level[1] - level[0], @as(f32, if (mode < 5) 1.5 else 2.5));
        }
        const b = try Bench.init(kind);
        defer b.deinit();
        const in = b.plug("In", 1);
        b.set("CUTOFF", 500);
        for ([_]i32{ 0, 100 }) |age| {
            b.set("AGE", age);
            for (0..200) |n| {
                sing(b, in, 0, 500, n);
                b.run(8);
            }
            // The eight voices hear the same, and what they make of it is within
            // some decibels.
            var most: f32 = 0;
            for (1..8) |v| most = @max(most, @abs(10 * @log10(energy(b.audio(v)) / energy(b.audio(0)))));
            try expect(if (age == 0) most == 0 else most > 0.5 and most < 6);
        }
    }
}
test "BASS keeps the low tones that the resonance takes from a filter" {
    for ([_]Module.Kind{ .ssm2040, .cem3320 }) |kind| {
        var level: [3]f32 = undefined;
        for (&level, [_][2]i32{ .{ 0, 0 }, .{ 80, 0 }, .{ 80, 100 } }) |*to, k| {
            const b = try Bench.init(kind);
            defer b.deinit();
            for ([_]struct { []const u8, i32 }{ .{ "AGE", 0 }, .{ "DRIVE DB", -24 }, .{ "CUTOFF", 2000 }, .{ "RESO", k[0] }, .{ "BASS", k[1] } }) |x| b.set(x[0], x[1]);
            const in = b.plug("In", 1);
            var sum: f32 = 0;
            for (0..400) |n| {
                sing(b, in, 0, 100, n);
                b.run(1);
                if (n >= 200) sum += energy(b.audio(0));
            }
            to.* = 10 * @log10(sum);
        }
        // Feedback of 3.5 divides by 4.5, which is 13 dB.
        try near(-13.1, level[1] - level[0], 0.6);
        try near(level[0], level[2], 0.6);
    }
}
test "MORPH leads through the outputs of the SEM filter" {
    const b = try Bench.init(.sem_vcf);
    defer b.deinit();
    const in = b.plug("In", 2);
    const jack = b.plug("Morph", 1);
    for ([_][3]i32{ .{ 0, 0, 0 }, .{ 25, 0, 0 }, .{ 50, 0, 0 }, .{ 100, 0, 0 }, .{ 100, 100, 0 }, .{ 0, 0, 1 } }) |k| {
        b.set("MORPH", k[0]);
        b.set("BAND", k[1]);
        b.hand.hold(jack, 0, @floatFromInt(k[2]));
        for (0..60) |n| {
            for (0..2) |v| sing(b, in, v, 700 + 400 * @as(f64, @floatFromInt(v)), n);
            // The right side has something else, in one of the voices.
            for (&b.hand.in.values[in][1]) |*x| x.*[1] *= 0.5;
            b.run(2);
        }
        for (0..2) |v| for (0..64) |i| {
            const low = audioOf(b, 1, v)[i];
            const band = audioOf(b, 2, v)[i];
            const high = audioOf(b, 3, v)[i];
            const want = if (k[1] == 100) band else if (k[0] == 100 or k[2] == 1) high else if (k[0] == 50) low + high else if (k[0] == 25) low + high * sig.both(0.5) else low;
            try expect(@reduce(.Max, @abs(want - audioOf(b, 0, v)[i])) < 1e-4);
        };
    }
    try expect(@abs(audioOf(b, 0, 1)[5][0]) > 1.5 * @abs(audioOf(b, 0, 1)[5][1]));
}

/// Blocks until an envelope has fallen below some level, after so many with an
/// open gate.
fn fades(b: Bench, voice: usize, level: f32) usize {
    var n: usize = 0;
    while (cvOf(b, 0, voice)[63] >= level) : (n += 1) b.run(8);
    return n;
}
test "the envelope of the CEM3310 is faster for high notes, slower by its jack, and each voice has its own pace" {
    const b = try Bench.init(.cem3310);
    defer b.deinit();
    const gate = b.plug("Gate", 8);
    const pitch = b.plug("Pitch", 8);
    const time = b.plug("Time", 8);
    const velocity = b.plug("Velo", 8);
    for ([_]struct { []const u8, i32 }{ .{ "ATTACK", 20 }, .{ "DECAY", 400 }, .{ "SUSTAIN", 0 }, .{ "KEY", 100 }, .{ "TIME AMT", 25 }, .{ "AGE", 0 }, .{ "VELO", 100 } }) |x| b.set(x[0], x[1]);
    for (0..8) |v| {
        b.hand.hold(gate, v, 0);
        b.hand.hold(pitch, v, if (v == 1) 1 else 0);
        b.hand.hold(time, v, if (v == 2) 1 else 0);
        b.hand.hold(velocity, v, if (v == 3) 0.5 else 1);
    }
    b.run(8);
    var last: [8]usize = @splat(0);
    var top: [8]f32 = @splat(0);
    for (0..8) |v| b.hand.hold(gate, v, 1);
    for (0..1500) |n| {
        b.run(8);
        for (0..8) |v| {
            for (cvOf(b, 0, v), cvOf(b, 1, v)) |x, y| {
                top[v] = @max(top[v], x);
                try near(1, x + y, 1e-6);
            }
            if (cvOf(b, 0, v)[63] > 0.11 * top[v]) last[v] = n;
        }
    }
    const long: f32 = @floatFromInt(last[0]);
    try near(0.42 * rate / 64, long, 12);
    try near(1, top[0], 0.01);
    try near(0.5, top[3], 0.01);
    // An octave higher is over in half the time, and one at the jack doubles it.
    try near(long / 2, @as(f32, @floatFromInt(last[1])), 6);
    try near(long * 2, @as(f32, @floatFromInt(last[2])), 12);
    try equal(last[0], last[4]);
    // A push at the trigger begins it again while the key is down.
    const trigger = b.plug("Trigger", 8);
    for (0..8) |v| b.hand.hold(trigger, v, if (v == 5) 1 else 0);
    for (0..20) |_| b.run(8);
    try expect(cvOf(b, 0, 5)[63] > 0.8 and cvOf(b, 0, 4)[63] < 0.1);
    // With AGE, no two voices take quite as long.
    b.set("AGE", 100);
    for (0..8) |v| {
        b.hand.hold(gate, v, 0);
        b.hand.hold(pitch, v, 0);
        b.hand.hold(time, v, 0);
        b.hand.hold(velocity, v, 1);
        b.hand.hold(trigger, v, 0);
    }
    for (0..1500) |_| b.run(8);
    for (0..8) |v| b.hand.hold(gate, v, 1);
    last = @splat(0);
    for (0..1500) |n| {
        b.run(8);
        for (0..8) |v| if (cvOf(b, 0, v)[63] > 0.11) {
            last[v] = n;
        };
    }
    std.mem.sort(usize, &last, {}, std.sort.asc(usize));
    try expect(@as(f32, @floatFromInt(last[7])) > 1.15 * @as(f32, @floatFromInt(last[0])));
    try expect(@as(f32, @floatFromInt(last[7])) < 1.9 * @as(f32, @floatFromInt(last[0])));
}

test "the CEM3360 gives each voice its place without changing how loud it is" {
    const b = try Bench.init(.cem3360);
    defer b.deinit();
    const in = b.plug("In", 1);
    const pan = b.plug("Pan", 8);
    b.set("DRIVE DB", -24);
    b.set("PAN AMT", 100);
    b.hand.hold(in, 0, 0.5);
    for (0..8) |v| b.hand.hold(pan, v, @as(f32, @floatFromInt(v)) / 3.5 - 1);
    for (0..40) |_| b.run(8);
    for (0..8) |v| {
        const y = b.audio(v)[63];
        try near(0.5, @reduce(.Add, y * y), 1e-3);
        try expect((y[0] > y[1]) == (v < 4));
    }
    try near(0, b.audio(0)[63][1], 1e-3);
    // The knob adds to the jack.
    b.set("PAN", 100);
    for (0..40) |_| b.run(8);
    for (0..8) |v| try expect(b.audio(v)[63][0] <= b.audio(v)[63][1] + 1e-3);
    // By decibels, half of the way is thirty decibels down.
    b.set("PAN", 0);
    b.set("PAN AMT", 0);
    b.set("LAW", 1);
    const cv = b.plug("CV", 1);
    for ([_]f32{ 1, 0.5, 0 }, [_]f32{ 0.5, 0.0153, 0 }) |x, y| {
        b.hand.hold(cv, 0, x);
        for (0..100) |_| b.run(8);
        try near(y, b.audio(2)[63][0], 2e-3 * y + 1e-7);
        try equal(b.audio(2)[63][0], b.audio(2)[63][1]);
    }
}

test "Poly-Mod adds its sources and hands them on, each by its knob" {
    const b = try Bench.init(.poly_mod);
    defer b.deinit();
    const env = b.plug("Env", 2);
    const osc = b.plug("Osc B", 2);
    for ([_]struct { []const u8, i32 }{ .{ "ENV", 50 }, .{ "OSC B", -20 }, .{ "FREQ", 24 }, .{ "WIDTH", 100 }, .{ "FILTER", -50 } }) |x| b.set(x[0], x[1]);
    for (0..2) |v| {
        b.hand.hold(env, v, if (v == 0) 1 else 0.4);
        b.hand.hold(osc, v, if (v == 0) 0.5 else -1);
    }
    for (0..40) |_| b.run(2);
    for ([_]f32{ 0.5 - 0.1, 0.2 + 0.2 }, 0..) |sum, v| {
        // 24 semitones are two octaves.
        try near(2 * sum, cvOf(b, 0, v)[63], 1e-5);
        try near(sum, cvOf(b, 1, v)[63], 1e-5);
        try near(-0.5 * sum, cvOf(b, 2, v)[63], 1e-5);
    }
    // Without a cable, DEPTH is as if one was there.
    const depth = b.plug("Depth", 1);
    b.hand.hold(depth, 0, 0.25);
    b.run(2);
    try near(0.25 * 0.8, cvOf(b, 0, 0)[63], 1e-5);
    // A sound that has gone wrong stays outside.
    b.hand.hold(osc, 0, std.math.inf(f32));
    b.run(2);
    try near(0.25, cvOf(b, 0, 0)[63], 1e-5);
}

test "the stick of the vector mixer finds each of four sounds in its corner" {
    const b = try Bench.init(.vector_mixer);
    defer b.deinit();
    for ([_][]const u8{ "A", "B", "C", "D" }, 0..) |name, k| b.hand.hold(b.plug(name, 1), 0, @floatFromInt(std.math.pow(u32, 10, @intCast(k))));
    const Case = struct { i32, i32, i32, i32, f32 };
    for ([_]Case{
        .{ -100, 0, 100, 0, 1 },
        .{ 0, 100, 100, 0, 10 },
        .{ 100, 0, 100, 0, 100 },
        .{ 0, -100, 100, 0, 1000 },
        .{ 0, 0, 100, 0, 1111.0 / 4.0 },
        .{ 0, 0, 100, 1, 1111.0 / 2.0 },
        // Between A and B.
        .{ -50, 50, 100, 0, 5.5 },
        // Without the stick, all of them as they are.
        .{ 33, -20, 0, 1, 1111 },
        .{ 0, -100, 50, 1, 1055.5 },
    }) |c| {
        errdefer std.debug.print("{any}\n", .{c});
        b.set("X", c[0]);
        b.set("Y", c[1]);
        b.set("VECTOR", c[2]);
        b.set("LAW", c[3]);
        for (0..60) |_| b.run(1);
        try std.testing.expectApproxEqRel(c[4], b.audio(0)[63][0], 1e-3);
    }
    // The jacks move it as well, for each voice.
    const x = b.plug("X", 8);
    const y = b.plug("Y", 8);
    for ([_]struct { []const u8, i32 }{ .{ "X", 0 }, .{ "Y", 0 }, .{ "VECTOR", 100 }, .{ "LAW", 0 }, .{ "C", 50 } }) |k| b.set(k[0], k[1]);
    for (0..8) |v| {
        b.hand.hold(x, v, if (v == 2) 1 else if (v == 0) -1 else 0);
        b.hand.hold(y, v, if (v == 1) 1 else if (v == 3) -1 else 0);
    }
    for (0..60) |_| b.run(8);
    for ([_]f32{ 1, 10, 50, 1000 }, 0..) |want, v| try std.testing.expectApproxEqRel(want, b.audio(v)[63][0], 1e-3);
}

test "a vector path goes from point to point, holds or loops, and leaves when the key does" {
    const b = try Bench.init(.vector_path);
    defer b.deinit();
    const gate = b.plug("Gate", 8);
    const time = b.plug("Time", 8);
    for (0..5) |k| {
        var name: [8]u8 = undefined;
        b.set(try std.fmt.bufPrint(&name, "X {d}", .{k}), @intCast(20 * k));
        b.set(try std.fmt.bufPrint(&name, "Y {d}", .{k}), -10);
        b.set(try std.fmt.bufPrint(&name, "TIME {d}", .{k}), 100);
    }
    for (0..8) |v| {
        b.hand.hold(gate, v, 0);
        b.hand.hold(time, v, if (v == 1) 0.5 else 0);
    }
    for (0..200) |_| b.run(8);
    try near(0.8, cvOf(b, 0, 0)[63], 1e-3);
    for (0..8) |v| b.hand.hold(gate, v, if (v < 2) 1 else 0);
    // A tenth of a second is 75 blocks.
    const at = struct {
        fn f(x: Bench, blocks: usize) f32 {
            for (0..blocks) |_| x.run(8);
            return x.m.out[0].cv.data[0][63];
        }
    }.f;
    try near(0, at(b, 75), 0.01);
    try near(0.1, at(b, 37), 0.01);
    // At the jack, half of what makes it four times as slow with 50 on the knob.
    try near(0.8 - 0.8 * 112.0 / 150.0, cvOf(b, 0, 1)[63], 0.01);
    try near(0.6, at(b, 188), 0.01);
    try near(0.6, at(b, 100), 1e-4);
    try near(-0.1, cvOf(b, 1, 0)[63], 1e-4);
    try near(0.8, cvOf(b, 0, 3)[63], 1e-4);
    // Around from the last point to the second one.
    b.set("LOOP", 2);
    b.run(8);
    try near(0.4, at(b, 37), 0.02);
    try near(0.2, at(b, 38), 0.02);
    try near(0.4, at(b, 75), 0.02);
    b.hand.hold(gate, 0, 0);
    try near(0.8, at(b, 76), 0.01);
}

test "a chip with its own amplifier rests when that is shut, and only then" {
    var r = Rig.init(rate);
    defer r.deinit();
    const p = &r.patch;
    const track = try p.add(.track);
    const voices = try p.add(.voices);
    const envelope = try p.add(.cem3310);
    const other = try p.add(.cem3340);
    const mod = try p.add(.poly_mod);
    const chip = try p.add(.cem3394);
    const out = try p.add(.out);
    try expect(envelope.setNamed("RELEASE", 10));
    try p.connect(track, 0, voices, 0);
    try p.connect(voices, 0, chip, 0);
    try p.connect(voices, 0, other, 0);
    try p.connect(voices, 1, envelope, 0);
    try p.connect(envelope, 0, chip, 4);
    // The second oscillator only moves the first one's pitch.
    try p.connect(other, 0, mod, 1);
    try p.connect(mod, 0, chip, 0);
    try p.connect(chip, 0, out, 0);
    try r.engine.publish(p);
    var buf: [256]sig.Pair = undefined;
    r.engine.render(&buf);
    for (0..8) |v| {
        try equal(0, energy(&chip.out[1].audio.data[v]));
        try equal(0, energy(&other.out[0].audio.data[v]));
    }
    for ([_]u7{ 60, 64 }) |k| _ = r.engine.inbox.push(.{ .time = 0, .on = true, .pitch = k, .velocity = 100 });
    r.engine.render(&buf);
    var sounds: usize = 0;
    for (0..8) |v| {
        const heard = energy(&chip.out[1].audio.data[v]) > 1;
        try equal(heard, energy(&other.out[0].audio.data[v]) > 1);
        try equal(heard, energy(&chip.out[0].audio.data[v]) > 0.01);
        sounds += @intFromBool(heard);
    }
    try equal(2, sounds);
    for ([_]u7{ 60, 64 }) |k| _ = r.engine.inbox.push(.{ .time = 0, .on = false, .pitch = k });
    for (0..20) |_| r.engine.render(&buf);
    for (0..8) |v| try equal(0, energy(&other.out[0].audio.data[v]));
    // Whoever listens to the oscillator itself still hears it.
    try p.connect(chip, 1, out, 0);
    try r.engine.publish(p);
    r.engine.render(&buf);
    for (0..8) |v| {
        try expect(energy(&chip.out[1].audio.data[v]) > 1);
        try equal(0, energy(&chip.out[0].audio.data[v]));
    }
}
