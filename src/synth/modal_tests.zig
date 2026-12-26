const std = @import("std");
const m = @import("math.zig");
const Modal = @import("modal.zig");
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;

fn at(x: []const f32, hz: f32) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    var all: f64 = 0;
    for (x, 0..) |v, i| {
        const window = 0.5 - 0.5 * @cos(std.math.tau * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(x.len)));
        const turn = std.math.tau * @as(f64, hz) * @as(f64, @floatFromInt(i)) / rate;
        re += window * v * @cos(turn);
        im += window * v * @sin(turn);
        all += window;
    }
    return @floatCast(2 * std.math.hypot(re, im) / all);
}
fn loudest(x: []const f32) f32 {
    var top: f32 = 0;
    for (x) |v| top = @max(top, @abs(v));
    return top;
}
fn play(p: Modal.Params, hz: f32, strength: f32, held: usize, out: []f32) void {
    var v = Modal{};
    v.strike(&p, hz, strength, rate);
    for (out, 0..) |*y, i| {
        if (i == held) v.release();
        y.* = v.tick(&p, hz, 0, rate)[0];
    }
}

test "a struck body sounds at the pitch of its key, whatever strikes it and wherever" {
    var x: [24000]f32 = undefined;
    for (std.enums.values(Modal.Body)) |body| for ([_]f32{ 110, 440 }) |hz| for ([_]f32{ 0, 1 }) |hard| {
        errdefer std.debug.print("{t} {d} {d}\n", .{ body, hz, hard });
        play(.{ .body = body, .hard = hard }, hz, 0.8, x.len, &x);
        for (x) |y| try expect(std.math.isFinite(y));
        const here = at(x[4800..], hz);
        errdefer std.debug.print("here {d}, beside {d} {d}, top {d}\n", .{ here, at(x[4800..], hz * 1.06), at(x[4800..], hz * 0.94), loudest(&x) });
        try expect(here > 0.0005);
        try expect(here > 5 * at(x[4800..], hz * 1.06) and here > 5 * at(x[4800..], hz * 0.94));
        try expect(loudest(&x) < 4);
    };
}
test "a harder key is brighter, and so is a harder mallet" {
    var x: [12000]f32 = undefined;
    const bright = struct {
        fn f(p: Modal.Params, strength: f32, out: []f32) f32 {
            play(p, 220, strength, out.len, out);
            return at(out[0..4096], 220 * 5.404) / at(out[0..4096], 220);
        }
    }.f;
    const p = Modal.Params{ .body = .metal, .hard = 0.35, .damp = 0.1 };
    const soft = bright(p, 0.15, &x);
    const loud = bright(p, 1, &x);
    errdefer std.debug.print("{d} {d}\n", .{ soft, loud });
    try expect(loud > 1.3 * soft);
    var steel = p;
    steel.hard = 0.9;
    try expect(bright(steel, 0.5, &x) > 2 * bright(p, 0.5, &x));
}
test "a body rings as long as RING says, and a key that is let go stops it" {
    var x: [rate * 2]f32 = undefined;
    play(.{ .body = .string, .ring = 1, .damp = 0, .spread = 0, .place = 0 }, 261.6, 0.8, x.len, &x);
    const early = at(x[4800..][0..9600], 261.6);
    const later = at(x[4800 + 24000 ..][0..9600], 261.6);
    // Sixty dB in a second are thirty in half of it.
    try near(30, 20 * std.math.log10(early / later), 1.5);
    play(.{ .body = .bowl, .ring = 4, .release = 0.1 }, 261.6, 0.8, rate / 2, &x);
    try expect(loudest(x[rate / 2 - 4800 ..][0..4800]) > 0.02);
    try expect(loudest(x[rate - 4800 ..][0..4800]) < 0.0005);
}
test "a mallet leaves the body, and never gives it more than it brought" {
    for ([_]f32{ 0, 0.5, 1 }) |hard| for ([_]f32{ 0, 0.5, 1 }) |weight| for (std.enums.values(Modal.Body)) |body| {
        errdefer std.debug.print("{t} hard {d} weight {d}\n", .{ body, hard, weight });
        const p = Modal.Params{ .body = body, .hard = hard, .weight = weight, .ring = 20, .damp = 0 };
        var v = Modal{};
        v.strike(&p, 330, 1, rate);
        const brought = v.heavy;
        for (0..4800) |_| _ = v.tick(&p, 330, 0, rate);
        try expect(!v.flying);
        // Speeds of the tones, doubled because they stand in pairs that share them.
        var has: f32 = 0;
        for (0..v.count) |k| {
            const re = 0.5 * (v.tones[0][k].re + v.tones[1][k].re);
            const im = 0.5 * (v.tones[0][k].im + v.tones[1][k].im);
            has += (re * re + im * im) / 0.12;
        }
        try expect(has > 0 and has < 1.1 * brought);
    };
}
test "a bow keeps a body singing at its pitch for as long as the key is down" {
    var x: [rate * 3]f32 = undefined;
    for ([_]Modal.Body{ .metal, .bowl, .string, .tine }) |body| for ([_]f32{ 110, 330 }) |hz| for ([_]f32{ 0.2, 0.8 }) |hard| {
        play(.{ .body = body, .with = .bow, .hard = hard, .ring = 2 }, hz, 0.7, rate * 2, &x);
        const early = at(x[rate..][0..12000], hz);
        const later = at(x[rate + 36000 ..][0..12000], hz);
        errdefer std.debug.print("{t} {d} hard {d}: {d} {d} top {d}\n", .{ body, hz, hard, early, later, loudest(&x) });
        try expect(early > 0.01 and later > 0.5 * early and later < 2 * early);
        try expect(loudest(&x) < 4);
        try expect(loudest(x[rate * 3 - 2400 ..]) < 0.05 * loudest(x[rate..][0..rate]));
    };
}
test "a pickup bends the sound more the harder the key, and a magnet in the middle hears an octave up" {
    var x: [24000]f32 = undefined;
    const p = Modal.Params{ .body = .tine, .pickup = .magnet, .near = 0.7, .aside = 0.5, .hard = 0.3 };
    var bent: [2]f32 = undefined;
    for (&bent, [_]f32{ 0.15, 1 }) |*b, strength| {
        play(p, 220, strength, x.len, &x);
        b.* = (at(x[2400..][0..9600], 440) + at(x[2400..][0..9600], 660)) / at(x[2400..][0..9600], 220);
    }
    errdefer std.debug.print("{any}\n", .{bent});
    try expect(bent[1] > 1.8 * bent[0]);
    var middle = p;
    middle.aside = 0;
    play(middle, 220, 0.6, x.len, &x);
    try expect(at(x[2400..][0..9600], 440) > 5 * at(x[2400..][0..9600], 220));
    play(.{ .body = .reed, .pickup = .plate, .near = 0.8 }, 220, 1, x.len, &x);
    try expect(at(x[1200..][0..9600], 440) > 0.05 * at(x[1200..][0..9600], 220));
}
test "sample rates and pitches at the ends give no trouble" {
    for ([_]f32{ 22050, 192000 }) |r| for ([_]f32{ 8, 30, 9000 }) |hz| for (std.enums.values(Modal.With)) |with| for (std.enums.values(Modal.Body)) |body| for (std.enums.values(Modal.Pickup)) |pickup| {
        const p = Modal.Params{ .body = body, .with = with, .pickup = pickup, .hard = 1, .weight = 1, .near = 1, .split = 1, .ring = 30 };
        var v = Modal{};
        v.strike(&p, hz, 1, r);
        for (0..4000) |i| {
            if (i == 2000) v.strike(&p, hz * 1.5, 1, r);
            const y = v.tick(&p, hz, 1, r);
            errdefer std.debug.print("{t} {t} {t} {d} Hz at {d}: {any}, frame {d}\n", .{ body, with, pickup, hz, r, y, i });
            try expect(@abs(y[0]) < 12 and @abs(y[1]) < 12);
        }
    };
}
