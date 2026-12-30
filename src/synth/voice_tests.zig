const std = @import("std");
const Chaos = @import("chaos.zig");
const Choir = @import("choir.zig");
const expect = std.testing.expect;
const rate = 48000;

/// The pitch that carries most of the sound, near the one asked for.
fn strength(y: []const f32, hz: f32) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (y, 0..) |v, i| {
        const a = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
        re += v * @cos(a);
        im += v * @sin(a);
    }
    return @floatCast(@sqrt(re * re + im * im) / @as(f64, @floatFromInt(y.len)) * 2);
}
fn loudness(y: []const f32) f32 {
    var sum: f64 = 0;
    for (y) |v| sum += v * v;
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(y.len))));
}

test "Tumbleweed sounds at the pitch of the key and stays within bounds" {
    var y: [rate]f32 = undefined;
    for (std.enums.values(Chaos.Body)) |body| for ([_]f32{ 110, 440 }) |hz| {
        const p = Chaos.Params{ .body = body, .chaos = 0.1, .lock = 0.6, .edge = 0 };
        var v = Chaos{};
        v.start(&p);
        for (0..rate / 4) |_| _ = v.tick(&p, hz, 0, rate);
        for (&y) |*o| o.* = v.tick(&p, hz, 0, rate)[0];
        try expect(loudness(&y) > 0.08);
        // Its own pitch, or for the spring a whole number of it, is there.
        try expect(strength(&y, hz) > 0.5 * loudness(&y));
    };
    for (std.enums.values(Chaos.Body)) |body| for ([_]f32{ 20, 1000, 9000 }) |hz| {
        const p = Chaos.Params{ .body = body, .chaos = 1, .lock = 0, .edge = 1, .spread = 1 };
        var v = Chaos{};
        for (0..rate / 4) |_| {
            const x = v.tick(&p, hz, 1, rate);
            try expect(@abs(x[0]) <= 1 and @abs(x[1]) <= 1);
        }
    };
}

test "Lark sings its vowels, walks its path and stays within bounds" {
    var y: [rate / 2]f32 = undefined;
    var bright: [2]f32 = undefined;
    for ([_]f32{ 0, 1 }, &bright) |vowel, *b| {
        const p = Choir.Params{ .vowel = vowel, .vibrato = 0, .breath = 0, .halo = 0 };
        var v = Choir{};
        v.start(&p, 0);
        for (0..rate / 4) |_| _ = v.tick(&p, 220, 0, rate);
        for (&y) |*o| o.* = v.tick(&p, 220, 0, rate)[0];
        try expect(loudness(&y) > 0.05);
        try expect(strength(&y, 220) > 0.01);
        // "ee" has much more around 2.6 kHz than "ooh".
        b.* = strength(&y, 2420) / loudness(&y);
    }
    try expect(bright[1] > 2 * bright[0]);
    const p = Choir.Params{ .path = .to_and_fro, .hold = 0.1, .glide = 0.1, .stages = .{ .ooh, .ah, .ee, .oh } };
    for ([_]f32{ 0.05, 0.25, 0.45, 0.65, 0.85, 1.05, 1.25 }, [_]Choir.Vowel{ .ooh, .ah, .ee, .oh, .ee, .ah, .ooh }) |time, vowel| {
        try expect(Choir.at(&p, time).from == @as(f32, @floatFromInt(@intFromEnum(vowel))));
    }
    var v = Choir{};
    const loud = Choir.Params{ .path = .round, .sharp = 1, .breath = 1, .halo = 1, .vibrato = 1, .size = 0.5, .hold = 0.02, .glide = 0.02 };
    for ([_]f32{ 30, 500, 3000 }) |hz| for (0..rate / 2) |_| {
        const x = v.tick(&loud, hz, 0.5, rate);
        try expect(std.math.isFinite(x[0]) and @abs(x[0]) <= 1);
    };
}

const odd = @import("odd.zig");
const Early = @import("early.zig");

test "the odd filters pass sound, hold their bounds and ring where they should" {
    var seed: u32 = 7;
    var lattice = odd.Lattice{};
    var orbit = odd.Orbit{};
    var growl = odd.Growl{};
    var coil = odd.Coil{};
    var bells = odd.Bells{};
    var q = odd.VariableQ{};
    var gate = odd.LightGate{};
    var studio = odd.Studio101{};
    var sum: [8]f64 = @splat(0);
    for (0..rate) |i| {
        seed = seed *% 1664525 +% 1013904223;
        // Noise for half a second, and then only what rings on.
        const x: f32 = if (i < rate / 2) @as(f32, @floatFromInt(seed >> 16)) / 32768 - 1 else 0;
        const hz: f32 = 200 + @as(f32, @floatFromInt(i)) * 0.05;
        const out = [8]f32{
            lattice.tick(x, hz, 0.7, 0.9, rate),
            orbit.tick(x, hz, 0.9, 0.9, rate),
            growl.tick(x, hz, 0.8, 0.9, rate),
            coil.tick(x, hz, 0.95, 0.5, .capacitor, rate),
            bells.tick(x, 220, 0.5, 0.5, rate),
            q.tick(x, hz, 1, 1, 0.5, rate).band,
            gate.tick(x, if (i < rate / 4) 1 else 0, 60, 0.7, rate),
            studio.tick(x, hz, 0.95, 0.6, .low, rate),
        };
        for (out, &sum) |y, *s| {
            try expect(std.math.isFinite(y) and @abs(y) < 24);
            if (i < rate / 4) s.* += y * y;
        }
    }
    for (sum) |s| try expect(s > 1);
}

test "Ammonite plays each of its shapes at the pitch, without a standing voltage" {
    var y: [rate]f32 = undefined;
    for (std.enums.values(Early.Model)) |model| for ([_]f32{ 0, 0.5, 1 }) |shape| {
        const p = Early.Params{ .model = model, .shape = shape };
        var v = Early{};
        for (0..rate / 4) |_| _ = v.tick(&p, 440, 0, rate);
        for (&y) |*o| o.* = v.tick(&p, 440, 0, rate);
        var mean: f64 = 0;
        for (y) |s| mean += s;
        try expect(@abs(mean / rate) < 0.02);
        try expect(loudness(&y) > 0.05 and loudness(&y) < 1);
        // The diode sine folds to twice the pitch at both ends.
        const at: f32 = if (model == .diode and shape != 0.5) 880 else 440;
        try expect(strength(&y, at) > 0.3 * loudness(&y));
    };
}

test "the early ladders and the diode ladder stay in bounds, pass the low and whistle" {
    var ladder = odd.EarlyLadder{};
    var band = odd.DiodeBand{};
    var trap = odd.Trapezoid{};
    const side = odd.DiodeBand.Side{ .hz = 1450, .sharp = 3, .mix = 0.45 };
    var low: [3]f64 = @splat(0);
    var high: [3]f64 = @splat(0);
    for ([_]f32{ 100, 6000 }, [_]*[3]f64{ &low, &high }) |hz, sum| for (0..rate / 2) |i| {
        const x: f32 = 0.5 * @sin(std.math.tau * hz * @as(f32, @floatFromInt(i)) / rate);
        const y = [_]f32{ ladder.tick(x, 500, 0.3, rate), band.tick(x, 500, 0.3, .low, side, rate), trap.tick(x, 500, 0.3, 0.3, 0.3, rate) };
        for (y, sum) |o, *t| {
            try expect(std.math.isFinite(o) and @abs(o) < 4);
            if (i > rate / 8) t.* += @as(f64, o) * o;
        }
    };
    for (low, high) |a, b| try expect(a > 8 * b);
    // Full resonance rings on after a single push.
    for ([_]bool{ false, true }) |diodes| {
        var one = odd.EarlyLadder{};
        var two = odd.Trapezoid{};
        var tail: f64 = 0;
        for (0..rate) |i| {
            const x: f32 = if (i < 16) 1 else 0;
            const y = if (diodes) two.tick(x, 800, 1, 0.3, 0.3, rate) else one.tick(x, 800, 1, rate);
            try expect(std.math.isFinite(y) and @abs(y) < 4);
            if (i > rate / 2) tail += @as(f64, y) * y;
        }
        errdefer std.debug.print("{}: {d}\n", .{ diodes, tail });
        try expect(tail > 1);
    }
}
