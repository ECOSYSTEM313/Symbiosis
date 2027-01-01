const std = @import("std");
const sig = @import("../signal.zig");
const Module = @import("../module.zig");
const Hand = @import("../tests.zig").Hand;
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

test "cabinet Vesta1 Steps counts samples across blocks and pulses once per cycle" {
    const m = try Module.create(alloc, .vesta1_steps, 1, 48000);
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

test "cabinet Vesta1 Steps external edges skip stages and stop until reset" {
    const m = try Module.create(alloc, .vesta1_steps, 1, 48000);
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

test "cabinet Vesta1 Relay selects and distributes independent lanes with reset priority" {
    const m = try Module.create(alloc, .vesta1_relay, 1, 48000);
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

test "Pluto1 center ramps track A440 and the divider follows at half speed" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0] = 1;
    h.hold(0, 0, 0.75);
    for (0..6) |model| {
        const m = try Module.create(alloc, .pluto1_vco, 11, 48000);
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

test "Pluto1 filters differ on an identical stereo impulse and isolate the silent side" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0] = 1;
    h.hold(0, 0, 0);
    var responses: [6][256]f32 = undefined;
    for (&responses, 0..) |*response, index| {
        const m = try Module.create(alloc, .pluto1_vcf, 9, 48000);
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

test "Pluto1 all 36 pairings accept live model changes and hold finite output" {
    const osc = try Module.create(alloc, .pluto1_vco, 49, 48000);
    defer osc.release();
    const filter = try Module.create(alloc, .pluto1_vcf, 50, 48000);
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

test "Pales3 Mirage moves the upper and lower sidebands in opposite directions" {
    const m = try Module.create(alloc, .pales3_mirage, 1, 48000);
    defer m.release();
    const h = try hand();
    defer alloc.destroy(h);
    try expect(m.setNamed("Shift Hz", 250));
    h.in.count[0] = 1;
    var last = [_]f32{ 0, 0 };
    var crossings = [_]usize{ 0, 0 };
    // Count positive zero crossings for 100 ms after the allpass transient.
    for (0..150) |block| {
        for (0..64) |i| h.in.values[0][0][i] = sig.both(@sin(@as(f32, @floatFromInt((block * 64 + i) % 48)) * (2 * std.math.pi / 48.0)));
        h.run(m, 1, 64);
        for (0..2) |k| for (m.out[k + 2].audio.data[0][0..64]) |sample| {
            if (block >= 75 and last[k] <= 0 and sample[0] > 0) crossings[k] += 1;
            last[k] = sample[0];
        };
    }
    try expect(crossings[0] >= 124 and crossings[0] <= 126);
    try expect(crossings[1] >= 74 and crossings[1] <= 76);
}

test "Pales3 Dune one-hot clocks, wrap and reset" {
    const m = try Module.create(alloc, .pales3_dune, 1, 48000);
    defer m.release();
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..3].* = .{ 1, 1, 1 };
    h.hold(0, 0, 1);
    h.hold(1, 0, 0);
    h.hold(2, 0, 0);
    for (0..8) |i| h.in.values[1][0][2 * i] = sig.both(1);
    h.in.values[2][0][14] = sig.both(1);
    h.run(m, 1, 16);
    for (0..8) |i| {
        const active = if (i == 7) 0 else i % 5;
        for (0..5) |k| try equal(@as(f32, if (k == active) 1 else 0), m.out[5 + k].cv.data[0][2 * i]);
        try equal(@as(f32, if (i == 5) 1 else 0), m.out[4].cv.data[0][2 * i]);
        try equal(0, m.out[3].cv.data[0][2 * i + 1]);
    }
}

test "Pales3 Prism odd and even bands reconstruct wet stereo without leaking into idle voices" {
    const m = try Module.create(alloc, .pales3_prism, 1, 48000);
    defer m.release();
    const h = try hand();
    defer alloc.destroy(h);
    try expect(m.setNamed("Mix", 100));
    h.in.count[0] = 2;
    h.hold(0, 0, 0);
    h.hold(0, 1, 0);
    h.in.values[0][0][0] = .{ 0.8, -0.4 };
    h.run(m, 2, 64);
    var energy: f32 = 0;
    for (0..64) |i| inline for (0..2) |k| {
        const value = m.out[0].audio.data[0][i][k];
        try near(value, m.out[1].audio.data[0][i][k] + m.out[2].audio.data[0][i][k], eps);
        try equal(0, m.out[0].audio.data[1][i][k]);
        energy += value * value;
    };
    try expect(energy > 0.001);
}

test "Pales3 Kite interpolates independent bipolar inputs and sums the outputs" {
    const m = try Module.create(alloc, .pales3_kite, 1, 48000);
    defer m.release();
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..5].* = .{ 1, 1, 1, 1, 1 };
    h.hold(0, 0, 0.5);
    h.hold(1, 0, -1);
    h.hold(2, 0, 1);
    h.hold(3, 0, 0);
    h.hold(4, 0, -0.5);
    h.in.values[3][0][1] = sig.both(1);
    h.in.values[3][0][2] = sig.both(-1);
    h.run(m, 1, 3);
    for ([_]f32{ 0, 1, -1 }, 0..) |y, i| {
        try near(y + 0.25, m.out[0].cv.data[0][i], eps);
        try near(-0.25, m.out[1].cv.data[0][i], eps);
        try near(y, m.out[2].cv.data[0][i], eps);
    }
}

test "Pales3 Glow isolates one struck gate and retains its optical tail" {
    const m = try Module.create(alloc, .pales3_glow, 1, 48000);
    defer m.release();
    const h = try hand();
    defer alloc.destroy(h);
    for (0..4) |k| {
        h.in.count[k] = 1;
        h.hold(k, 0, 0.5);
    }
    h.in.count[6] = 1;
    h.hold(6, 0, 1);
    for (0..24) |_| h.run(m, 1, 64);
    h.hold(6, 0, 0);
    h.run(m, 1, 64);
    const c = m.out[3].audio.data[0][63][0];
    try expect(c > 0.01);
    for ([_]usize{ 1, 2, 4 }) |k| try near(0, m.out[k].audio.data[0][63][0], eps);
    try near(c * 0.5, m.out[0].audio.data[0][63][0], eps);
}

test "Cardea6 held switch crossfades to an already running circuit at three rates" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..2].* = .{ 1, 1 };
    h.hold(0, 0, 0);
    h.hold(1, 0, 1);
    for ([_]u32{ 44100, 48000, 96000 }) |hz| {
        const rate: f32 = @floatFromInt(hz);
        const a = try Module.create(alloc, .cardea6, 7, rate);
        defer a.release();
        const b = try Module.create(alloc, .cardea6, 7, rate);
        defer b.release();
        const live = try Module.create(alloc, .cardea6, 7, rate);
        defer live.release();
        b.set(0, 1);
        var difference: f32 = 0;
        for (0..62) |block| {
            if (block == 14) live.set(0, 1);
            if (block == 37) live.set(0, 0);
            for ([_]*Module{ a, b, live }) |m| h.run(m, 1, 64);
            for (0..64) |i| {
                const sample = block * 64 + i;
                const elapsed: f32 = @floatFromInt(if (block < 14) 0 else if (block < 37) sample - 14 * 64 + 1 else sample - 37 * 64 + 1);
                const d = @min(1, elapsed / (rate * 0.016));
                // At 96 kHz the reversal comes 64 samples before the fade ends.
                const turn = @min(1, 23 * 64 / (rate * 0.016));
                const weight = if (block < 37) d else @max(0, turn - d);
                errdefer std.debug.print("rate {d} sample {d} mix {d}\n", .{ hz, sample, weight });
                const y = a.out[0].audio.data[0][i][0];
                const z = b.out[0].audio.data[0][i][0];
                try near(y + (z - y) * weight, live.out[0].audio.data[0][i][0], 0.00005);
                difference += @abs(y - z);
            }
        }
        try expect(difference > 1);
    }
}

test "Cardea6 external zero CV breaks the sweep normal and clock holds random voltage" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..2].* = .{ 1, 1 };
    h.hold(0, 0, 0);
    h.hold(1, 0, 1);
    h.in.count[10] = 1;
    h.hold(10, 0, 0);
    h.hold(8, 0, 0);
    const ref = try Module.create(alloc, .cardea6, 13, 48000);
    defer ref.release();
    const patched = try Module.create(alloc, .cardea6, 13, 48000);
    defer patched.release();
    ref.set(46, 0);
    patched.set(46, 3);
    for (0..16) |_| {
        h.in.count[8] = 0;
        h.run(ref, 1, 64);
        h.in.count[8] = 1;
        h.run(patched, 1, 64);
        try equal(0, patched.out[8].cv.data[0][63]);
        for (0..64) |i| try equal(ref.out[0].audio.data[0][i][0], patched.out[0].audio.data[0][i][0]);
    }
    h.in.count[8] = 0;
    h.hold(10, 0, 1);
    h.run(ref, 1, 64);
    h.run(patched, 1, 64);
    try expect(@abs(patched.out[8].cv.data[0][63]) > 0.00001);
    var difference: f32 = 0;
    for (0..64) |i| difference += @abs(ref.out[0].audio.data[0][i][0] - patched.out[0].audio.data[0][i][0]);
    try expect(difference > 0.0001);
}

test "Cardea6 1047 rings at the selected pitch with the entire audio mixer closed" {
    const h = try hand();
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .cardea6, 7, 48000);
    defer m.release();
    for ([_][]const u8{ "A LEVEL", "B LEVEL", "C LEVEL", "NOISE", "EXT", "RING", "BLEED", "ENV AMT", "SWEEP AMT", "Q MOD AMT" }) |name| try expect(m.setNamed(name, 0));
    try expect(m.setNamed("CUTOFF", 1000));
    try expect(m.setNamed("RESO", 100));
    try expect(m.setNamed("1047", 1));
    try expect(m.setNamed("PING", 45));
    _ = m.follow(48000);
    h.in.count[1] = 1;
    h.hold(1, 0, 1);
    var last: f32 = 0;
    var cycles: usize = 0;
    var peaks = [_]f32{ 0, 0 };
    for (0..75) |block| {
        h.run(m, 1, 64);
        for (m.out[5].audio.data[0][0..64]) |sample| {
            if (sample[0] > 0 and last <= 0) cycles += 1;
            last = sample[0];
            const j: usize = if (block < 37) 0 else 1;
            peaks[j] = @max(peaks[j], @abs(last));
        }
    }
    try expect(cycles >= 99 and cycles <= 101);
    try expect(peaks[1] > 0.001 and peaks[1] < peaks[0] * 0.5);
}

test "Cardea6 4072 ceiling differs from the early four pole at high cutoff" {
    const h = try hand();
    defer alloc.destroy(h);
    const a = try Module.create(alloc, .cardea6, 8, 48000);
    defer a.release();
    const b = try Module.create(alloc, .cardea6, 8, 48000);
    defer b.release();
    for ([_]*Module{ a, b }) |m| {
        m.set(0, 1);
        for ([_][]const u8{ "SWEEP AMT", "TOLERANCE", "ENV AMT", "TRACK" }) |name| try expect(m.setNamed(name, 0));
        try expect(m.setNamed("CUTOFF", if (m == a) 13000 else 19000));
        _ = m.follow(48000);
    }
    for (0..2) |revision| {
        for ([_]*Module{ a, b }) |m| m.set(26, @intCast(revision));
        for (0..72) |_| for ([_]*Module{ a, b }) |m| h.run(m, 1, 64);
        var error_sum: f32 = 0;
        for (0..64) |i| error_sum += @abs(a.out[5].audio.data[0][i][0] - b.out[5].audio.data[0][i][0]);
        if (revision == 0) try expect(error_sum > 0.001) else try expect(error_sum < 0.0001);
    }
}

test "Fons4 empty matrix isolates the outputs and dense feedback stays bounded" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[1] = 1;
    h.hold(1, 0, 1);
    for ([_]f32{ 44100, 48000, 96000 }) |rate| {
        const m = try Module.create(alloc, .fons4, 7, rate);
        defer m.release();
        for (48..80) |k| m.set(k, 0);
        h.run(m, 1, 64);
        for (0..64) |i| try equal(sig.both(0), m.out[0].audio.data[0][i]);
        for (48..80) |k| m.set(k, 65535);
        m.set(14, 100);
        m.set(42, 100);
        m.set(43, 100);
        _ = m.follow(48000);
        for (0..64) |block| {
            if (block == 32) for (48..80) |k| {
                m.set(k, 21845);
            };
            h.run(m, 1, 64);
            for (0..64) |i| {
                const a = m.out[0].audio.data[0][i];
                try expect(@abs(a[0]) <= 1.36 and @abs(a[1]) <= 1.36);
            }
        }
    }
}

test "Fons4 one sample strike, manual latch and free cycling work without keyboard velocity" {
    const h = try hand();
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .fons4, 1, 48000);
    defer m.release();
    h.in.count[2] = 1;
    h.hold(2, 0, 0);
    h.in.count[5] = 1;
    h.hold(5, 0, 0);
    h.in.values[5][0][0] = sig.both(1);
    for (16..20) |k| m.set(k, 4);
    _ = m.follow(48000);
    var level: f32 = 0;
    for (0..16) |j| {
        h.run(m, 1, 64);
        if (j == 0) h.hold(5, 0, 0);
        for (0..64) |i| level = @max(level, @abs(m.out[0].audio.data[0][i][0]));
    }
    try expect(level > 0.01);
    try equal(@as(f32, 0), m.out[5].cv.data[0][63]);
    m.set(47, 1);
    for (0..8) |_| h.run(m, 1, 64);
    try expect(m.out[5].cv.data[0][63] > 0.8);
    m.set(47, 0);
    m.set(44, 2);
    var rises: usize = 0;
    var high = true;
    for (0..64) |_| {
        h.run(m, 1, 64);
        for (0..64) |i| {
            const next = m.out[5].cv.data[0][i] > 0.5;
            if (next and !high) rises += 1;
            high = next;
        }
    }
    try expect(rises >= 4);
}

test "Fons4 I8 converts pitch CV to 0.32 volts per octave" {
    const h = try hand();
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .fons4, 1, 48000);
    defer m.release();
    h.in.count[0] = 1;
    for (48..80) |k| m.set(k, 0);
    m.set(52, 1); // A3 direct oscillator one
    m.set(63, 1); // I8
    m.set(3, 0);
    m.set(41, 0);
    _ = m.follow(48000);
    for ([_]f32{ 0, 1, -1 }, [_]f32{ 262, 523, 131 }) |pitch, expected| {
        h.hold(0, 0, pitch);
        h.run(m, 1, 64);
        var previous: f32 = 0;
        var crossings: usize = 0;
        for (0..375) |_| {
            h.run(m, 1, 64);
            for (0..64) |i| {
                const a = m.out[1].audio.data[0][i][0];
                if (a > 0 and previous <= 0) crossings += 1;
                previous = a;
            }
        }
        try near(expected, @as(f32, @floatFromInt(2 * crossings)), 3);
    }
}

test "Consus7 2004 native voltage and rack octave agree, including phase and lock" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..4].* = .{ 1, 1, 1, 1 };
    h.hold(2, 0, 0);
    h.hold(3, 0, 0);
    const a = try Module.create(alloc, .consus7_vco, 34, 48000);
    defer a.release();
    const b = try Module.create(alloc, .consus7_vco, 34, 48000);
    defer b.release();
    var count: usize = 0;
    var last: f32 = 0;
    for (0..375) |block| {
        if (block == 330) h.hold(3, 0, 1);
        h.hold(0, 0, 1);
        h.hold(1, 0, 0);
        h.run(a, 1, 64);
        h.hold(0, 0, 0);
        h.hold(1, 0, 0.1);
        h.run(b, 1, 64);
        for (0..64) |i| {
            for (0..4) |k| try equal(a.out[k].audio.data[0][i], b.out[k].audio.data[0][i]);
            const sample = a.out[0].audio.data[0][i][0];
            if (last <= 0 and sample > 0) count += 1;
            last = sample;
        }
    }
    try expect(count >= 259 and count <= 264);
}

test "Consus7 2040 skips, stops until reset and handles sixteen skipped stages" {
    const h = try hand();
    defer alloc.destroy(h);
    const m = try Module.create(alloc, .consus7_stage, 1, 48000);
    defer m.release();
    h.in.count[0..3].* = .{ 1, 1, 1 };
    h.hold(0, 0, 1);
    h.hold(1, 0, 0);
    h.hold(2, 0, 0);
    m.set(5, 0);
    m.set(7, 2);
    h.run(m, 1, 1);
    try equal(@as(f32, 0), m.out[2].cv.data[0][0]);
    for (0..2) |_| {
        h.hold(1, 0, 1);
        h.run(m, 1, 23);
        try near(@as(f32, 2.0 / 15.0), m.out[2].cv.data[0][22], eps);
        try equal(@as(f32, 0), m.out[1].cv.data[0][22]);
        h.hold(1, 0, 0);
        h.run(m, 1, 7);
    }
    h.hold(2, 0, 1);
    h.run(m, 1, 1);
    try equal(@as(f32, 0), m.out[2].cv.data[0][0]);
    for (0..16) |j| m.set(3 + 2 * j, 0);
    h.hold(2, 0, 0);
    h.hold(1, 0, 1);
    h.run(m, 1, 1);
    for (0..3) |k| try equal(@as(f32, 0), m.out[k].cv.data[0][0]);
}

test "Consus7 2046 delay and 2048 hold cross block boundaries" {
    const h = try hand();
    defer alloc.destroy(h);
    const e = try Module.create(alloc, .consus7_contour, 1, 48000);
    defer e.release();
    const sh = try Module.create(alloc, .consus7_hold, 1, 48000);
    defer sh.release();
    e.set(0, 1);
    _ = e.follow(48000);
    h.in.count[0..2].* = .{ 1, 1 };
    h.hold(0, 0, 1);
    h.hold(1, 0, 1);
    h.run(e, 1, 31);
    h.run(e, 1, 20);
    try equal(@as(f32, 0), e.out[0].cv.data[0][16]);
    try expect(e.out[0].cv.data[0][17] > 0);
    h.run(sh, 1, 32);
    h.hold(0, 0, -1);
    h.run(sh, 1, 64);
    try near(@as(f32, 0.36), sh.out[0].cv.data[0][63], eps);
    h.hold(1, 0, 0);
    h.run(sh, 1, 1);
    h.hold(1, 0, 1);
    h.run(sh, 1, 1);
    try near(@as(f32, -0.36), sh.out[0].cv.data[0][0], eps);
}

test "Consus7 2020 maximum resonance stays bounded at three sample rates" {
    const h = try hand();
    defer alloc.destroy(h);
    h.in.count[0..3].* = .{ 1, 1, 1 };
    h.hold(2, 0, 1);
    for ([_]f32{ 44100, 48000, 96000 }) |rate| {
        const f = try Module.create(alloc, .consus7_lpf, 1, rate);
        defer f.release();
        var peak: f32 = 0;
        for (0..128) |block| {
            h.hold(1, 0, if (block % 2 == 0) 1 else -1);
            h.hold(0, 0, if (block < 2) 4 else 0);
            h.run(f, 1, 64);
            for (0..64) |i| {
                const a = @abs(f.out[0].audio.data[0][i][0]);
                try expect(a < 4);
                peak = @max(peak, a);
            }
        }
        try expect(peak > 0.02);
    }
}
