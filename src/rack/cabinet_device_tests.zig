const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Hand = @import("tests.zig").Hand;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const eps = 1e-5;

fn hand() !*Hand {
    const h = try alloc.create(Hand);
    h.in.count = @splat(0);
    return h;
}

test "cabinet Trident routes polyphonic pitches, shared bend and bipolar width in octave units" {
    const m = try Module.create(alloc, .trident, 1, 48000);
    defer m.release();
    try expect(m.setNamed("B TUNE", -12));
    try expect(m.setNamed("C TUNE", 7));
    try expect(m.setNamed("DETUNE", 12));
    try expect(m.setNamed("PWM AMT", -80));
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..4].* = .{ 2, 1, 2, 1 };
    h.hold(0, 0, 0);
    h.hold(0, 1, 1.5);
    h.hold(1, 0, 0.5);
    h.hold(2, 0, 0);
    h.hold(2, 1, 1);
    h.hold(3, 0, -0.5);
    h.in.values[3][0][6] = sig.both(3);
    h.run(m, 2, 7);
    for (m.out) |*out| try equal(2, out.count());
    for (0..2) |v| {
        const pitch: f32 = (if (v == 0) @as(f32, 0) else 1.5) + 1.0 / 12.0;
        const spread: f32 = if (v == 0) 12.0 / 1200.0 else 62.0 / 1200.0;
        try near(pitch, m.out[0].cv.data[v][0], eps);
        try near(pitch - 1 - spread, m.out[1].cv.data[v][0], eps);
        try near(pitch + 7.0 / 12.0 + spread, m.out[2].cv.data[v][0], eps);
        try near(0.4, m.out[3].cv.data[v][0], eps);
        try equal(-1, m.out[3].cv.data[v][6]);
    }
}

test "cabinet Geyser ends once per cycle, retriggers from the current level and releases mid-attack" {
    const h = try hand();
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .geyser, 1, 48000);
    defer m.release();
    try expect(m.setNamed("ATTACK", 1));
    try expect(m.setNamed("RELEASE", 1));
    try expect(m.setNamed("CURVE", 0));
    try expect(m.setNamed("MODE", 2));
    try expect(m.setNamed("VELO", 100));
    h.in.count[0..4].* = .{ 2, 1, 2, 1 };
    h.hold(0, 0, 1);
    h.hold(0, 1, 1);
    h.hold(1, 0, 0);
    h.hold(2, 0, 1);
    h.hold(2, 1, 0.25);
    h.hold(3, 0, 0.5); // 12 frames per segment
    @memset(h.in.values[0][1][6..], sig.both(0));
    h.run(m, 2, 19);
    try near(1, m.out[0].cv.data[0][11], eps);
    try near(0.125, m.out[0].cv.data[1][5], eps);
    try near(-0.125, m.out[1].cv.data[1][5], eps);
    for (0..19) |i| {
        try equal(0, m.out[2].cv.data[0][i]);
        try equal(@as(f32, if (i == 17) 1 else 0), m.out[2].cv.data[1][i]);
    }
    h.hold(0, 1, 0);
    h.run(m, 2, 34);
    for (0..34) |i| {
        try equal(@as(f32, if (i == 4 or i == 28) 1 else 0), m.out[2].cv.data[0][i]);
        try equal(0, m.out[0].cv.data[1][i]);
        try equal(0, m.out[2].cv.data[1][i]);
    }
    const before = m.out[0].cv.data[0][33];
    h.hold(1, 0, 1);
    h.run(m, 1, 13);
    try near(before + (1 - before) / 12, m.out[0].cv.data[0][0], eps);
    try near(1, m.out[0].cv.data[0][11], eps);
    try expect(m.out[0].cv.data[0][12] < 1);
}

test "cabinet Geyser gate, one shot and standalone trigger agree across feedback and whole block rendering" {
    const h = try hand();
    defer alloc.destroy(h);
    for (0..3) |case| {
        const a = try Module.create(alloc, .geyser, 1, 48000);
        defer a.release();
        const b = try Module.create(alloc, .geyser, 2, 48000);
        defer b.release();
        for ([_]*Module{ a, b }) |m| {
            try expect(m.setNamed("ATTACK", 1));
            try expect(m.setNamed("RELEASE", 1));
            try expect(m.setNamed("MODE", @intFromBool(case == 1)));
            try expect(m.setNamed("VELO", 100)); // no cable, full peak
        }
        const jack: usize = if (case == 2) 1 else 0;
        h.in.count[0..4].* = .{ 0, 0, 0, 1 };
        h.in.count[jack] = 1;
        h.hold(3, 0, 0.5);
        h.hold(jack, 0, 0);
        @memset(h.in.values[jack][0][3..if (case == 0) 40 else if (case == 1) 4 else 64], sig.both(1));
        h.run(a, 1, 64);
        h.in.loop = true;
        for (0..64) |i| b.process(&h.in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 }, i, i + 1);
        for (a.out, b.out) |*x, *y| try std.testing.expectEqualSlices(f32, &x.cv.data[0], &y.cv.data[0]);
        try equal(0, a.out[0].cv.data[0][2]);
        try equal(1, a.out[0].cv.data[0][14]);
        if (case == 0) try equal(1, a.out[0].cv.data[0][39]);
        for (0..64) |i| {
            const end: usize = if (case == 0) 51 else 26;
            try equal(@as(f32, if (i == end) 1 else 0), a.out[2].cv.data[0][i]);
        }
    }
}

test "cabinet Headwaters distinguishes an unplugged VCA from silent audio and zero control" {
    const m = try Module.create(alloc, .headwaters, 1, 48000);
    defer m.release();
    try expect(m.setNamed("A", 100));
    try expect(m.setNamed("B", 100));
    try expect(m.setNamed("VELO", 100));
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..6].* = .{ 1, 0, 2, 1, 2, 2 };
    @memset(&h.in.values[0][0], sig.Pair{ 0.5, -0.25 });
    h.hold(2, 0, 0.5);
    h.hold(2, 1, 0);
    h.hold(3, 0, 0.5);
    h.hold(4, 0, 1);
    h.hold(4, 1, 0.5);
    h.hold(5, 0, -1);
    h.hold(5, 1, 1);
    h.run(m, 2, 1);
    try near(0.25, m.out[1].audio.data[0][0][0], eps);
    try near(-0.05, m.out[2].audio.data[0][0][1], eps);
    try near(0.35, m.out[0].audio.data[0][0][0], eps);
    try equal(0, m.out[0].audio.data[0][0][1]);
    try equal(0, m.out[0].audio.data[1][0][0]);
    try near(-0.025, m.out[0].audio.data[1][0][1], eps);
    h.hold(1, 0, 0);
    h.in.count[1] = 1;
    h.run(m, 2, 1);
    try equal(sig.both(0), m.out[2].audio.data[0][0]);
    try equal(sig.both(0), m.out[0].audio.data[1][0]);
    h.in.count[2..6].* = @splat(0);
    h.run(m, 1, 1);
    try equal(h.in.values[0][0][0], m.out[0].audio.data[0][0]);
}

test "cabinet Spillway has a clean bus, bounded biased output, inverted tap and silence at rest" {
    const m = try Module.create(alloc, .spillway, 1, 48000);
    defer m.release();
    try expect(m.setNamed("BIAS", 75));
    try expect(m.setNamed("LEVEL", 80));
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..5].* = .{ 1, 1, 1, 1, 1 };
    for (0..4) |j| {
        h.hold(j, 0, 0);
        h.in.values[j][0][1] = .{ -0.25, 0.25 };
        h.in.values[j][0][2] = .{ -0.25, 0.25 };
        h.in.values[j][0][3] = .{ -100, 100 };
        h.in.values[j][0][4] = sig.both(std.math.nan(f32));
    }
    h.hold(4, 0, 0);
    h.in.values[4][0][2] = sig.both(1);
    h.run(m, 1, 5);
    const wet = &m.out[0].audio.data[0];
    try equal(sig.both(0), wet[0]);
    try equal(sig.both(0), wet[4]);
    try equal(sig.Pair{ -0.5, 0.5 }, m.out[2].audio.data[0][1]);
    try equal(m.out[2].audio.data[0][1], m.out[2].audio.data[0][2]);
    try expect(-wet[1][0] > wet[1][1]);
    try expect(wet[2][1] > wet[1][1]);
    for (0..5) |i| {
        try expect(@reduce(.Max, @abs(wet[i])) <= 0.8);
        try equal(-wet[i], m.out[1].audio.data[0][i]);
    }
}

test "cabinet Twin Lag latches both delays per key and cancels on reset or release" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..3].* = .{ 2, 1, 1 };
    for (0..2) |series| {
        const m = try Module.create(alloc, .twin_lag, 1, 48000);
        defer m.release();
        try expect(m.setNamed("A MS", 1));
        try expect(m.setNamed("B MS", 1));
        try expect(m.setNamed("MODE", @intCast(series)));
        h.hold(0, 0, 1);
        h.hold(0, 1, 1);
        h.hold(1, 0, 0);
        h.hold(2, 0, 0);
        h.run(m, 2, 32);
        h.hold(0, 1, 0);
        h.hold(1, 0, 1);
        h.run(m, 2, 64);
        for (0..64) |i| {
            try equal(@as(f32, if (i >= 16) 1 else 0), m.out[0].cv.data[0][i]);
            try equal(@as(f32, if (i >= 16 and series == 0) 1 else 0), m.out[1].cv.data[0][i]);
            try equal(0, m.out[0].cv.data[1][i]);
        }
        h.in.values[2][0][1] = sig.both(1);
        h.run(m, 2, 4);
        try equal(1, m.out[1].cv.data[0][0]);
        try equal(0, m.out[1].cv.data[0][1]);
        try equal(0, m.out[0].cv.data[0][3]);
    }
}

test "cabinet Prism CV sums signed per-note signals with a shared offset and clips symmetrically" {
    const m = try Module.create(alloc, .prism_cv, 1, 48000);
    defer m.release();
    try expect(m.setNamed("B", -50));
    try expect(m.setNamed("BIAS", 10));
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..2].* = .{ 2, 1 };
    h.hold(0, 0, 0.4);
    h.hold(0, 1, -1);
    h.hold(1, 0, 0.5);
    h.run(m, 2, 1);
    try near(0.25, m.out[0].cv.data[0][0], eps);
    try near(-0.25, m.out[1].cv.data[0][0], eps);
    try equal(-1, m.out[0].cv.data[1][0]);
    try equal(1, m.out[1].cv.data[1][0]);
}

test "cabinet Mesa 960 counts samples across blocks and pulses once per cycle" {
    const m = try Module.create(alloc, .mesa960, 1, 48000);
    defer m.release();
    try expect(m.setNamed("STEP", 6));
    try expect(m.setNamed("LENGTH", 2));
    try expect(m.setNamed("A1", 50));
    try expect(m.setNamed("A2", -50));
    const h = try hand();
    defer alloc.destroy(h);
    var elapsed: usize = 0;
    while (elapsed < 6040) {
        const frames: usize = if (elapsed % 2 == 0) 37 else 63;
        h.run(m, 1, frames);
        for (0..frames) |i| {
            const sample = elapsed + i;
            try near(if (sample / 3000 % 2 == 0) @as(f32, 0.5) else -0.5, m.out[0].cv.data[0][i], eps);
            try equal(@as(f32, if (sample == 6000) 1 else 0), m.out[4].cv.data[0][i]);
        }
        elapsed += frames;
    }
}

test "cabinet Mesa 960 external edges skip stages and stop until reset" {
    const m = try Module.create(alloc, .mesa960, 1, 48000);
    defer m.release();
    try expect(m.setNamed("STAGE 2", 1));
    try expect(m.setNamed("STAGE 3", 2));
    try expect(m.setNamed("C3", 75));
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[1] = 1;
    h.in.count[2] = 1;
    h.hold(1, 0, 0);
    h.hold(2, 0, 0);
    for ([_]usize{ 1, 2, 4, 7 }) |i| h.in.values[1][0][i] = sig.both(1);
    h.in.values[2][0][6] = sig.both(1);
    h.run(m, 1, 8);
    for ([_]f32{ 0, 0.75, 0.75, 0.75, 0.75, 0.75, 0, 0.75 }, 0..) |x, i| {
        try near(x, m.out[2].cv.data[0][i], eps);
        try equal(0, m.out[3].cv.data[0][i]);
    }
}

test "cabinet Relay 962 selects and distributes independent lanes with reset priority" {
    const m = try Module.create(alloc, .relay962, 1, 48000);
    defer m.release();
    try expect(m.setNamed("GLIDE MS", 0));
    try expect(m.setNamed("ORDER", 1));
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..6].* = .{ 1, 1, 1, 2, 1, 1 };
    for ([_]f32{ 0.25, 0.5, 0.75, 0, 0, -1 }, 0..) |x, j| h.hold(j, 0, x);
    h.hold(3, 1, 0);
    for ([_]usize{ 1, 2, 4, 6 }) |i| h.in.values[3][0][i] = sig.both(1);
    h.in.values[4][0][6] = sig.both(1);
    h.run(m, 2, 7);
    for ([_]usize{ 0, 2, 2, 2, 1, 1, 0 }, 0..) |j, i| {
        try near(0.25 * @as(f32, @floatFromInt(j + 1)), m.out[0].cv.data[0][i], eps);
        try equal(-1, m.out[j + 1].cv.data[0][i]);
        try equal(0.25, m.out[0].cv.data[1][i]);
    }
}

test "R Series center ramps track A440 and the divider follows at half speed" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0] = 1;
    h.hold(0, 0, 0.75);
    for (0..6) |model| {
        const m = try Module.create(alloc, .r_vco, 11, 48000);
        defer m.release();
        try expect(m.setNamed("MODEL", @intCast(model)));
        try expect(m.setNamed("COLOR", 0));
        try expect(m.setNamed("AGE", 0));
        var counts = [_]usize{ 0, 0 };
        var last = [_]f32{ 0, 0 };
        for (0..188) |_| {
            h.run(m, 1, 64);
            for ([_]usize{ 1, 4 }, 0..) |jack, j| {
                for (m.out[jack].audio.data[0][0..64]) |x| {
                    try expect(std.math.isFinite(x[0]));
                    if (last[j] < 0 and x[0] >= 0) counts[j] += 1;
                    last[j] = x[0];
                }
            }
        }
        errdefer std.debug.print("model {d} counts {any}\n", .{ model, counts });
        try expect(counts[0] >= 108 and counts[0] <= 112);
        try expect(counts[1] >= 53 and counts[1] <= 57);
    }
}

test "R Series filters differ on an identical stereo impulse and isolate the silent side" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0] = 1;
    h.hold(0, 0, 0);
    var responses: [6][256]f32 = undefined;
    for (&responses, 0..) |*response, index| {
        const m = try Module.create(alloc, .r_vcf, 9, 48000);
        defer m.release();
        try expect(m.setNamed("MODEL", @intCast(index)));
        for (0..4) |block| {
            h.in.values[0][0][0] = .{ if (block == 0) 0.9 else 0, 0 };
            h.run(m, 1, 64);
            for (m.out[0].audio.data[0][0..64], 0..) |x, i| {
                try expect(std.math.isFinite(x[0]) and x[1] == 0);
                response[block * 64 + i] = x[0];
            }
        }
        for (responses[0..index]) |previous| {
            var diff: f32 = 0;
            for (previous, response) |a, b| diff += @abs(a - b);
            try expect(diff > 0.001);
        }
    }
}

test "R Series all 36 pairings accept live model changes and hold finite output" {
    const osc = try Module.create(alloc, .r_vco, 49, 48000);
    defer osc.release();
    const filter = try Module.create(alloc, .r_vcf, 50, 48000);
    defer filter.release();
    const a = try hand();
    defer alloc.destroy(a);
    const b = try hand();
    defer alloc.destroy(b);
    a.in.count[0] = 1;
    a.hold(0, 0, -1);
    b.in.count[0] = 1;
    try expect(filter.setNamed("DRIVE DB", 24));
    try expect(filter.setNamed("RESO", 97));
    for (0..6) |source| {
        try expect(osc.setNamed("MODEL", @intCast(source)));
        for (0..6) |destination| {
            try expect(filter.setNamed("MODEL", @intCast(destination)));
            var energy: f32 = 0;
            for (0..10) |_| {
                a.run(osc, 1, sig.block);
                @memcpy(b.in.values[0][0][0..sig.block], osc.out[0].audio.data[0][0..sig.block]);
                b.run(filter, 1, sig.block);
                for (filter.out[0].audio.data[0][0..sig.block]) |pair| {
                    try expect(std.math.isFinite(pair[0]) and @abs(pair[0]) < 8);
                    energy += pair[0] * pair[0];
                }
            }
            try expect(energy > 1e-6);
        }
    }
}
