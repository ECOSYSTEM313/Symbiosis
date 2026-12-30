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
