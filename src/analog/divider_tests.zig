//! The instrument with a voice for every key.
const std = @import("std");
const testing = std.testing;
const Divider = @import("divider.zig");
const rate = 48000;
const Pair = @Vector(2, f32);

/// Blocks of 64 frames, into a buffer of them.
fn play(d: *Divider, s: *const Divider.Setup, out: []Pair) void {
    var from: usize = 0;
    while (from < out.len) : (from += 64) d.render(s, out[from..@min(out.len, from + 64)]);
}
fn loudest(x: []const Pair) f32 {
    var most: f32 = 0;
    for (x) |y| most = @max(most, @reduce(.Max, @abs(y)));
    return most;
}
/// How often a second the sound goes up through nothing, to a small part of one.
fn pitch(x: []const Pair) f64 {
    var first: ?f64 = null;
    var last: f64 = 0;
    var many: usize = 0;
    for (x[1..], x[0 .. x.len - 1], 1..) |now, before, i| if (before[0] <= 0 and now[0] > 0) {
        last = @as(f64, @floatFromInt(i)) - now[0] / (now[0] - before[0]);
        if (first == null) first = last else many += 1;
    };
    return @as(f64, @floatFromInt(many)) * rate / (last - first.?);
}
/// Plain enough to count its cycles.
const plain = Divider.Setup{ .wave = .triangle, .cutoff = 18000, .follow = 0, .attack = 0.001, .sustain = 1, .spread = 0 };

test "every key sounds at its pitch, halved down from the twelve at the top" {
    var out: [rate]Pair = undefined;
    for ([_]u7{ 33, 45, 57, 60, 69, 81, 93 }) |key| {
        var d = Divider.init(rate, 1);
        d.down(key, 1);
        play(&d, &plain, &out);
        const want = 440 * std.math.pow(f64, 2, (@as(f64, @floatFromInt(key)) - 69) / 12);
        try testing.expectApproxEqRel(want, pitch(out[rate / 10 ..]), 2e-4);
    }
    // The knob for octaves moves all of them.
    var d = Divider.init(rate, 1);
    d.down(57, 1);
    var high = plain;
    high.octave = 2;
    play(&d, &high, &out);
    try testing.expectApproxEqRel(880, pitch(out[rate / 10 ..]), 2e-4);
}

test "octaves of one note never drift apart, however far the oscillators do" {
    var setup = plain;
    setup.drift = 1;
    var out: [2 * rate]Pair = undefined;
    var found: [3]f64 = undefined;
    for ([_]u7{ 45, 57, 81 }, &found) |key, *x| {
        var d = Divider.init(rate, 7);
        d.down(key, 1);
        play(&d, &setup, &out);
        x.* = pitch(out[rate / 10 ..]);
    }
    try testing.expectApproxEqRel(2 * found[0], found[1], 2e-5);
    try testing.expectApproxEqRel(8 * found[0], found[2], 2e-5);
    // The oscillator itself is off, by some cents.
    try testing.expect(@abs(found[1] - 220) > 0.02 and @abs(found[1] - 220) < 2);
}

test "the temperament moves each note of the scale by what it says" {
    var out: [rate]Pair = undefined;
    for (std.enums.values(Divider.Temper), 0..) |temper, t| {
        var setup = plain;
        setup.temper = temper;
        for ([_]u7{ 60, 64, 67 }) |key| {
            var d = Divider.init(rate, 1);
            d.down(key, 1);
            play(&d, &setup, &out);
            const even = 440 * std.math.pow(f64, 2, (@as(f64, @floatFromInt(key)) - 69) / 12);
            const cents: f64 = Divider.temperaments[t][key % 12];
            try testing.expectApproxEqRel(even * std.math.pow(f64, 2, cents / 1200), pitch(out[rate / 10 ..]), 2e-4);
        }
    }
}

test "all the keys of a piano sound at once, and each is let go by itself" {
    var d = Divider.init(rate, 1);
    var out: [rate / 2]Pair = undefined;
    for (21..109) |k| d.down(@intCast(k), 1);
    play(&d, &.{}, &out);
    for (21..109) |k| try testing.expect(d.level[k] > 0.5);
    for (out) |x| try testing.expect(@reduce(.Max, @abs(x)) < 20);
    try testing.expect(loudest(&out) > 0.1);
    d.up(60);
    for (0..6) |_| play(&d, &.{}, &out);
    try testing.expect(!d.sounds(60) and d.sounds(59) and d.sounds(61));
    for (21..109) |k| if (k != 60) d.up(@intCast(k));
    for (0..6) |_| play(&d, &.{}, &out);
    try testing.expectEqual(0, loudest(&out));
    for (0..Divider.keys) |k| try testing.expect(!d.sounds(k) and d.one[k] == 0 and d.two[k] == 0);
}

test "a key that two hands hold sounds until the second one lets go" {
    var d = Divider.init(rate, 1);
    var out: [rate]Pair = undefined;
    d.down(60, 1);
    d.down(60, 1);
    d.up(60);
    play(&d, &.{ .release = 0.05 }, &out);
    try testing.expect(d.level[60] > 0.5);
    d.up(60);
    play(&d, &.{ .release = 0.05 }, &out);
    try testing.expectEqual(0, d.level[60]);
    // One hand too many does no harm.
    d.up(60);
    try testing.expectEqual(0, d.held[60]);
}

test "a block sounds as its frames one by one do" {
    var setup = Divider.Setup{ .wave = .saw, .cutoff = 900, .envelope = 0.4, .attack = 0.02, .pwm = 0.5 };
    setup.vibrato = 0;
    var whole = Divider.init(rate, 3);
    var single = Divider.init(rate, 3);
    var a: [4096]Pair = undefined;
    var b: [4096]Pair = undefined;
    for ([_]u7{ 48, 55, 64 }) |k| {
        whole.down(k, 1);
        single.down(k, 1);
    }
    play(&whole, &setup, &a);
    for (0..b.len) |i| single.render(&setup, b[i..][0..1]);
    for (a, b) |x, y| try testing.expect(@reduce(.Max, @abs(x - y)) < 0.02);
}

test "the peaks pass what is near them and hold back the rest" {
    var left: [2]f32 = undefined;
    for (&left, [_]f32{ 440, 2900 }) |*x, peak| {
        var d = Divider.init(rate, 1);
        d.down(69, 1);
        var setup = plain;
        setup.peaks = 1;
        setup.sweep = 0;
        setup.peak = peak;
        var out: [rate / 2]Pair = undefined;
        play(&d, &setup, &out);
        x.* = loudest(out[rate / 4 ..]);
    }
    // The tone is at the lowest of the three, and then far below all of them.
    try testing.expect(left[0] > 6 * left[1]);
}

test "whatever the knobs say, the sound stays finite" {
    var random = std.Random.DefaultPrng.init(9);
    const r = random.random();
    var d = Divider.init(rate, 2);
    var out: [64]Pair = undefined;
    for (0..1500) |_| {
        if (r.boolean()) d.down(r.int(u7), r.float(f32)) else d.up(r.int(u7));
        const s = Divider.Setup{
            .wave = r.enumValue(Divider.Wave),
            .width = r.float(f32),
            .pwm = r.float(f32),
            .octave = r.intRangeAtMost(i32, -2, 2),
            .temper = r.enumValue(Divider.Temper),
            .drift = r.float(f32),
            .cutoff = 20 + r.float(f32) * 19980,
            .resonance = r.float(f32),
            .envelope = r.float(f32) * 2 - 1,
            .follow = r.float(f32),
            .attack = r.float(f32) * 0.1,
            .decay = r.float(f32),
            .sustain = r.float(f32),
            .release = r.float(f32) * 0.1,
            .vibrato = r.float(f32) * 100,
            .bend = r.float(f32) * 4 - 2,
            .peaks = r.float(f32),
            .peak = 50 + r.float(f32) * 4950,
            .sweep = r.float(f32),
            .spread = r.float(f32),
        };
        d.render(&s, &out);
        for (out) |x| try testing.expect(@abs(x[0]) < 200 and @abs(x[1]) < 200);
    }
}

test "polyphony limits quickly fade stolen divide-down keys and keep doubled pitches held" {
    var d = Divider.init(rate, 3);
    const settings = Divider.Setup{ .attack = 0.001, .release = 20 };
    var frames: [1024]Pair = undefined;
    d.setKeyLimit(1);
    d.down(48, 0.5);
    d.down(48, 0.75);
    play(&d, &settings, &frames);
    try testing.expect(d.level[48] > 0.1);
    d.down(57, 0.25);
    d.up(48);
    play(&d, &settings, &frames);
    try testing.expect(!d.sounds(48) and d.sounds(57));
    d.up(57);
    play(&d, &settings, &frames);
    try testing.expect(d.held[48] == 1 and d.level[48] > 0.1 and !d.sounds(57));
    d.clear();
    for (0..128) |k| d.down(@intCast(k), 1);
    d.down(0, 1);
    try testing.expectEqual(128, d.count);
    try testing.expectEqual(2, d.held[0]);
    d.setKeyLimit(0);
    for (d.held) |held| try testing.expect(held != 0);
}
