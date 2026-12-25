//! What the oscillators do that their originals did not: playing a sound of
//! your own, and the two that had no original.
const std = @import("std");
const m = @import("math.zig");
const pitch = @import("pitch.zig");
const Table = @import("table.zig");
const Clip = @import("clip.zig");
const Wavetable = @import("wavetable.zig");
const Granular = @import("granular.zig");
const Pulsar = @import("pulsar.zig");
const Additive = @import("additive.zig");

const alloc = std.testing.allocator;
const rate = 48000;

/// How much of `x` swings at `hz`, as the loudness of a sine would be.
fn at(x: []const f32, hz: f64, r: f64) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    var sum: f64 = 0;
    for (x, 0..) |v, i| {
        const t = @as(f64, @floatFromInt(i));
        const w = 0.5 - 0.5 * @cos(std.math.tau * t / @as(f64, @floatFromInt(x.len)));
        re += v * w * @cos(std.math.tau * hz * t / r);
        im += v * w * @sin(std.math.tau * hz * t / r);
        sum += w;
    }
    return 2 * @sqrt(re * re + im * im) / sum;
}
/// The harmonic `h` of one whole cycle, which needs no window.
fn harmonic(cycle: []const f32, h: usize) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (cycle, 0..) |v, i| {
        const a = std.math.tau * @as(f64, @floatFromInt(h * i)) / @as(f64, @floatFromInt(cycle.len));
        re += v * @cos(a);
        im += v * @sin(a);
    }
    return 2 * @sqrt(re * re + im * im) / @as(f64, @floatFromInt(cycle.len));
}
/// A tone of harmonics whose brightness rises from one end to the other.
fn opening(out: []f32, hz: f64, r: f64) void {
    for (out, 0..) |*v, i| {
        const t = @as(f64, @floatFromInt(i)) / r;
        const far = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(out.len));
        var x = @sin(std.math.tau * hz * t);
        for (2..12) |h| x += far / @as(f64, @floatFromInt(h)) * @sin(std.math.tau * hz * t * @as(f64, @floatFromInt(h)) + @as(f64, @floatFromInt(h)));
        v.* = @floatCast(x * 0.3);
    }
}

test "the pitch of a sound is found, and noise has none" {
    var x: [24000]f32 = undefined;
    for ([_]f32{ 44100, 48000, 96000 }) |r| for ([_]f32{ 55, 196.3, 440, 1318.5 }) |hz| {
        for (&x, 0..) |*v, i| {
            const p = m.wrap(hz * m.fl(i) / r);
            v.* = 2 * p - 1;
        }
        const found = r / (pitch.find(&x, r) orelse return error.NoPitch);
        try std.testing.expectApproxEqRel(hz, found, 0.004);
    };
    var dice: u32 = 3;
    for (&x) |*v| v.* = m.bipolar(&dice);
    try std.testing.expectEqual(null, pitch.find(&x, rate));
}

test "a table made from a sound has its cycles lined up, brighter towards the end" {
    Wavetable.prepare();
    const x = try alloc.alloc(f32, rate);
    defer alloc.free(x);
    opening(x, 196, rate);
    const t = try Table.init(alloc, "opening", rate, x);
    defer t.destroy();
    try std.testing.expectEqual(Table.most, t.data.len);
    var bright: [2]f64 = undefined;
    for ([_]usize{ 0, t.data.len - 1 }, &bright) |frame, *out| {
        const c = &t.data[frame][0];
        // It begins at nothing and goes up first.
        try std.testing.expect(@abs(c[0]) < 0.45);
        try std.testing.expect(c[Table.size / 4] > c[Table.size * 3 / 4]);
        // Cycles that fit the table: the fifth harmonic is the fifth bin.
        out.* = harmonic(c, 5) / harmonic(c, 1);
    }
    try std.testing.expect(bright[1] > bright[0] * 5);
    // The simplest level holds the fundamental and nothing else.
    const last = &t.data[t.data.len - 1][Wavetable.levels - 1];
    try std.testing.expect(harmonic(last, 1) > 0.2);
    try std.testing.expect(harmonic(last, 3) < 1e-3);
    // What a song keeps makes the same table again.
    const again = try Table.restore(alloc, "opening", t.bytes);
    defer again.destroy();
    try std.testing.expectEqualSlices(f32, &t.data[40][2], &again.data[40][2]);
}

test "a ready table and a single cycle are taken as they are" {
    Wavetable.prepare();
    var x: [Table.size * 4]f32 = undefined;
    for (&x, 0..) |*v, i| {
        const cycle = i / Table.size + 1;
        v.* = @sin(m.tau * m.fl(cycle) * m.fl(i % Table.size) / Table.size);
    }
    const t = try Table.init(alloc, "four", rate, &x);
    defer t.destroy();
    try std.testing.expectEqual(4, t.data.len);
    for (0..4) |frame| try std.testing.expect(harmonic(&t.data[frame][0], frame + 1) > 0.95);
    var one: [600]f32 = undefined;
    for (&one, 0..) |*v, i| v.* = if (i < 300) 0.5 else -0.5;
    const square = try Table.init(alloc, "one", rate, &one);
    defer square.destroy();
    try std.testing.expectEqual(1, square.data.len);
    try std.testing.expectApproxEqAbs(1.0 / 3.0, harmonic(&square.data[0][0], 3) / harmonic(&square.data[0][0], 1), 0.03);
    try std.testing.expectError(error.NotASound, Table.init(alloc, "nothing", rate, &(@as([100]f32, @splat(0)))));
}

test "the Wavetable osc plays your table at the note, from either end" {
    Wavetable.prepare();
    const x = try alloc.alloc(f32, rate);
    defer alloc.free(x);
    opening(x, 147, rate);
    const t = try Table.init(alloc, "opening", rate, x);
    defer t.destroy();
    var heard: [2][9600]f32 = undefined;
    for (&heard, [_]f32{ 0, 1 }) |*out, position| {
        const setup = Wavetable.Setup.init(.{ .table = Wavetable.own, .position = position, .mine = t });
        var v = Wavetable{};
        for (out) |*o| o.* = v.tick(&setup, 330, 0, rate)[0];
        try std.testing.expect(at(out, 330, rate) > 0.1);
        try std.testing.expect(at(out, 147, rate) < 0.01);
    }
    try std.testing.expect(at(&heard[1], 330 * 4, rate) > at(&heard[0], 330 * 4, rate) * 4);
    // The jack reaches the far end too.
    const setup = Wavetable.Setup.init(.{ .table = Wavetable.own, .mine = t });
    var v = Wavetable{};
    var swept: [9600]f32 = undefined;
    for (&swept) |*o| o.* = v.tick(&setup, 330, 4, rate)[0];
    for (swept, heard[1]) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-6);
    // Without a table of its own it plays the saw.
    const empty = Wavetable.Setup.init(.{ .table = Wavetable.own });
    const saw = Wavetable.Setup.init(.{ .table = 2 });
    var a = Wavetable{};
    var b = Wavetable{};
    for (0..500) |_| try std.testing.expectEqual(b.tick(&saw, 220, 0, rate), a.tick(&empty, 220, 0, rate));
}

test "the grains of your own sound follow the keys, and never leave it" {
    Granular.prepare();
    const x = try alloc.alloc(f32, rate);
    defer alloc.free(x);
    for (x, 0..) |*v, i| v.* = @sin(m.tau * 440 * m.fl(i) / rate);
    const clip = try Clip.init(alloc, "a", rate, x);
    defer clip.destroy();
    try std.testing.expectApproxEqRel(@as(f32, 440), clip.root, 0.002);
    for ([_]f32{ 220, 330, 1760 }) |hz| {
        const p = Granular.Params{ .mine = clip, .spray = 0, .jitter = 0, .density = 60, .size_ms = 100 };
        var v = Granular{};
        v.restart(&p, 60, 1, hz, rate);
        var out: [24000]f32 = undefined;
        for (&out) |*o| o.* = v.tick(&p, hz, rate)[0];
        const there = at(out[4800..], hz, rate);
        try std.testing.expect(there > 0.01);
        try std.testing.expect(there > 8 * at(out[4800..], 440, rate));
    }
    // A sound shorter than a grain, at both ends, backwards and far up and down.
    const short = try Clip.init(alloc, "short", rate, x[0..100]);
    defer short.destroy();
    try std.testing.expectEqual(@as(f32, Clip.middle), short.root);
    for ([_]*const Clip{ clip, short }) |mine| for ([_]f32{ 0, 1 }) |position| for ([_]f32{ 0, 1 }) |reverse| for ([_]f32{ 1, 20000 }) |hz| {
        const p = Granular.Params{ .mine = mine, .position = position, .reverse = reverse, .size_ms = 800, .density = 300, .spray = 1, .cloud = 24 };
        var v = Granular{};
        v.restart(&p, 60, 1, hz, rate);
        for (0..3000) |_| {
            const y = v.tick(&p, hz, rate);
            try std.testing.expect(std.math.isFinite(y[0]) and @abs(y[0]) < 20);
        }
    };
}

test "Katydid bursts once a cycle, and its formant stays where it is" {
    var out: [48000]f32 = undefined;
    for ([_]f32{ 100, 150 }) |note| {
        const p = Pulsar.Params{ .formant = 1500, .cycles = 4 };
        var v = Pulsar{};
        for (&out) |*o| o.* = v.tick(&p, note, 0, rate)[0];
        // Harmonics of the note, the strongest near the formant.
        try std.testing.expect(at(&out, 1500, rate) > 4 * at(&out, 3 * note, rate));
        try std.testing.expect(at(&out, note * 10.5, rate) < 0.01);
    }
    // One burst and one rest is an octave down.
    const p = Pulsar.Params{ .formant = 1500, .cycles = 4, .on = 1, .off = 1 };
    var v = Pulsar{};
    for (&out) |*o| o.* = v.tick(&p, 200, 0, rate)[0];
    try std.testing.expect(at(&out, 1500, rate) > 0.02);
    try std.testing.expect(at(&out, 1500, rate) > 4 * at(&out, 1450, rate));
    // With every burst skipped there is nothing.
    const gone = Pulsar.Params{ .skip = 1 };
    var w = Pulsar{};
    for (0..2000) |_| try std.testing.expectEqual(m.both(0), w.tick(&gone, 110, 0, rate));
    // Whatever the settings, it stays in bounds.
    var dice: u32 = 9;
    for (0..60) |k| {
        const s = Pulsar.Params{
            .wave = @fromBackingInt(@intCast(k % 3)),
            .window = @fromBackingInt(@intCast(k % 4)),
            .formant = if (k & 1 == 0) 40 else 8000,
            .second = 8000,
            .level = 1,
            .cycles = m.fl(1 + k % 8),
            .glide = if (k % 5 == 0) 36 else -36,
            .scatter = 1,
            .track = 1,
            .spread = 1,
        };
        var u = Pulsar{};
        const hz = 5 + m.unit(&dice) * 9000;
        const r: f32 = if (k % 3 == 0) 8000 else if (k % 3 == 1) 48000 else 192000;
        for (0..3000) |_| {
            const y = u.tick(&s, hz, m.bipolar(&dice) * 3, r);
            try std.testing.expect(std.math.isFinite(y[0]) and @abs(y[0]) < 8 and @abs(y[1]) < 8);
        }
    }
}

test "Aspen Grove sounds the partials it shows, and none that would fold back" {
    var out: [24000]f32 = undefined;
    // One partial alone is a sine, to a part in a few hundred.
    var one = Additive{};
    const sine = Additive.Params{ .count = 1 };
    for (&out) |*o| o.* = one.tick(&sine, 375, 0, rate)[0];
    const level = at(out[4800..], 375, rate);
    try std.testing.expect(level > 0.2);
    for ([_]f64{ 2, 3, 5, 7 }) |h| try std.testing.expect(at(out[4800..], 375 * h, rate) < level * 0.005);
    // A saw falls off as one over the number of the partial.
    var saw = Additive{};
    const p = Additive.Params{};
    for (&out) |*o| o.* = saw.tick(&p, 375, 0, rate)[0];
    const first = at(out[4800..], 375, rate);
    for ([_]f64{ 2, 4, 9 }) |h| try std.testing.expectApproxEqRel(first / h, at(out[4800..], 375 * h, rate), 0.03);
    // Pulled apart, the upper ones leave their places.
    var stiff = Additive{};
    const pulled = Additive.Params{ .stretch = 1 };
    for (&out) |*o| o.* = stiff.tick(&pulled, 375, 0, rate)[0];
    try std.testing.expect(Additive.place(&pulled, 1) == 1);
    try std.testing.expect(at(out[4800..], 375 * @as(f64, Additive.place(&pulled, 9)), rate) > 5 * at(out[4800..], 375 * 9, rate));
    // Nothing is made above what the rate holds.
    var levels: [Additive.partials]f32 = undefined;
    Additive.amplitudes(&.{ .count = 64, .tilt = 1 }, 2000, 0, rate, &levels);
    for (levels, 0..) |a, i| {
        if (2000 * (i + 1) > 23000) try std.testing.expectEqual(0, a);
    }
    // Upper partials come late, or die early.
    var soon: [Additive.partials]f32 = undefined;
    var late: [Additive.partials]f32 = undefined;
    for ([_]f32{ 1, -1 }) |bloom| {
        Additive.amplitudes(&.{ .bloom = bloom }, 100, 0.01, rate, &soon);
        Additive.amplitudes(&.{ .bloom = bloom }, 100, 3, rate, &late);
        try std.testing.expectEqual(soon[0], late[0]);
        try std.testing.expect(if (bloom > 0) late[30] > soon[30] * 20 else soon[30] > late[30] * 20);
    }
    // Every spectrum, pushed as far as it goes.
    var dice: u32 = 5;
    for (0..40) |k| {
        const s = Additive.Params{
            .from = @fromBackingInt(@intCast(k % Additive.names.len)),
            .into = @fromBackingInt(@intCast((k + 3) % Additive.names.len)),
            .morph = m.unit(&dice),
            .count = 64,
            .tilt = m.bipolar(&dice),
            .stretch = m.bipolar(&dice),
            .shift = m.bipolar(&dice) * 500,
            .comb = m.unit(&dice),
            .peak = 1,
            .shimmer = 1,
            .spread = 1,
            .bloom = m.bipolar(&dice),
        };
        var v = Additive{};
        const r: f32 = if (k % 3 == 0) 8000 else if (k % 3 == 1) 48000 else 192000;
        const hz = 8 + m.unit(&dice) * 6000;
        for (0..2000) |_| {
            const y = v.tick(&s, hz, m.bipolar(&dice), r);
            try std.testing.expect(std.math.isFinite(y[0]) and @abs(y[0]) < 6 and @abs(y[1]) < 6);
        }
    }
}
