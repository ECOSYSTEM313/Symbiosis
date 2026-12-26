//! What the engines of Chameleon sound like.
const std = @import("std");
const synth = @import("root.zig");
const Macro = synth.Macro;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const rate = 48000;
var sound: [2 * rate]f32 = undefined;

fn play(p: *const Macro.Params, hz: f32) []f32 {
    var v = Macro{};
    v.strike(p, hz, 1, rate);
    for (&sound) |*y| y.* = v.tick(p, hz, 0, rate)[0];
    return &sound;
}
fn tone(x: []const f32, hz: f32) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (x, 0..) |v, i| {
        const t: f64 = @floatFromInt(i);
        const window = 0.5 - 0.5 * @cos(std.math.tau * t / @as(f64, @floatFromInt(x.len)));
        re += v * window * @cos(std.math.tau * hz * t / rate);
        im += v * window * @sin(std.math.tau * hz * t / rate);
    }
    return @floatCast(4 * @sqrt(re * re + im * im) / @as(f64, @floatFromInt(x.len)));
}
fn rms(x: []const f32) f32 {
    var sum: f64 = 0;
    for (x) |v| sum += v * v;
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(x.len))));
}
/// Where the middle of the spectrum is, from how fast it changes.
fn middle(x: []const f32) f32 {
    var d: f64 = 0;
    var s: f64 = 0;
    for (x[1..], x[0 .. x.len - 1]) |a, b| {
        d += (a - b) * (a - b);
        s += a * a;
    }
    return @floatCast(@sqrt(d / s) * rate / std.math.tau);
}

test "all engines of Chameleon are about as loud as each other, wherever their knobs stand" {
    var all: [Macro.names.len]f32 = undefined;
    for (std.enums.values(Macro.Engine), &all) |e, *a| {
        const p = Macro.Params{ .engine = e };
        const y = play(&p, 220);
        a.* = rms(if (e.struck()) y[0..4800] else y[4800..rate]);
        errdefer std.debug.print("{t}: {any}\n", .{ e, all[0 .. @backingInt(e) + 1] });
        try expect(a.* > 0.11 and a.* < 0.55);
        for (0..27) |k| {
            const q = Macro.Params{ .engine = e, .harmonics = @as(f32, @floatFromInt(k % 3)) / 2, .timbre = @as(f32, @floatFromInt(k / 3 % 3)) / 2, .morph = @as(f32, @floatFromInt(k / 9)) / 2 };
            for ([_]f32{ 40, 220, 1700, 7000 }) |hz| {
                const x = play(&q, hz);
                for (x) |v| try expect(std.math.isFinite(v));
                const loud = rms(x[0..rate]);
                errdefer std.debug.print("{t} {any} at {d}: {d}\n", .{ e, .{ q.harmonics, q.timbre, q.morph }, hz, loud });
                try expect(loud < 0.95);
                if (hz == 220 and e != .dust) try expect(loud > 0.012);
            }
        }
    }
}
test "engines with a pitch play the key" {
    const E = Macro.Engine;
    // The knobs stand where the first tone is there and nothing else is lower.
    for ([_]struct { E, f32, f32, f32 }{ .{ .pair, 0, 0.3, 0 }, .{ .folded, 0, 0.3, 0 }, .{ .fm, 0.1, 0.2, 0 }, .{ .formant, 0.2, 0, 0.5 }, .{ .harmonics, 0, 0.3, 0 }, .{ .distorted, 0, 0.5, 0 }, .{ .chord, 0.1, 0, 0.3 }, .{ .vowel, 0.6, 0.3, 0 }, .{ .bits, 0, 0, 0.2 }, .{ .string, 0, 0.6, 0.8 }, .{ .bell, 0.3, 0.5, 0 } }) |c| for ([_]f32{ 110, 440 }) |hz| {
        const p = Macro.Params{ .engine = c[0], .harmonics = c[1], .timbre = c[2], .morph = c[3], .decay = 3 };
        const y = play(&p, hz)[rate / 2 .. rate / 2 + rate / 2];
        const on = tone(y, hz);
        errdefer std.debug.print("{t} at {d}: {d}, beside {d} and {d}\n", .{ c[0], hz, on, tone(y, hz * 0.97), tone(y, hz * 1.03) });
        try expect(on > 0.006 and on > 6 * tone(y, hz * 0.95) and on > 6 * tone(y, hz * 1.05));
    };
}
test "TIMBRE makes an engine brighter, and the cable is added to it" {
    const E = Macro.Engine;
    for ([_]E{ .pair, .folded, .fm, .formant, .distorted, .swarm, .noise, .string, .bell, .snare, .hat }) |e| {
        var p = Macro.Params{ .engine = e, .harmonics = 0.2, .timbre = 0.1, .morph = 0.4 };
        const dark = middle(play(&p, 220)[0 .. rate / 4]);
        p.timbre = 0.9;
        const bright = middle(play(&p, 220)[0 .. rate / 4]);
        errdefer std.debug.print("{t}: {d} to {d}\n", .{ e, dark, bright });
        try expect(bright > 1.12 * dark);
        p.timbre = 0.1;
        var v = Macro{};
        v.strike(&p, 220, 1, rate);
        for (&sound) |*y| y.* = v.tick(&p, 220, 0.8, rate)[0];
        // What is struck has been struck by then.
        if (!e.struck()) try near(1, middle(sound[0 .. rate / 4]) / bright, 0.1);
    }
}
test "what is struck dies away in its time, and what is not goes on" {
    for (std.enums.values(Macro.Engine)) |e| {
        var p = Macro.Params{ .engine = e, .decay = 0.2 };
        const y = play(&p, 220);
        const start = rms(y[0..4800]);
        const end = rms(y[rate + rate / 2 ..]);
        errdefer std.debug.print("{t}: {d} to {d}\n", .{ e, start, end });
        try expect(if (e.struck()) end < 0.002 * start else end > 0.2 * start);
        if (!e.struck()) continue;
        p.decay = 3;
        try expect(rms(play(&p, 220)[rate / 2 .. rate]) > 0.02 * start);
    }
}
test "changing the engine in the middle of a note leaves nothing behind and stays finite" {
    var random = std.Random.DefaultPrng.init(3);
    const dice = random.random();
    var v = Macro{};
    for (0..600) |_| {
        const p = Macro.Params{ .engine = @fromBackingInt(@intCast(dice.uintLessThan(u32, Macro.names.len))), .harmonics = dice.float(f32), .timbre = dice.float(f32), .morph = dice.float(f32), .decay = 0.01 + 4 * dice.float(f32), .spread = dice.float(f32) };
        const hz = @exp2(3 + 11 * dice.float(f32));
        const r: f32 = if (dice.boolean()) 44100 else 192000;
        if (dice.boolean()) v.strike(&p, hz, dice.float(f32), r);
        for (0..200) |_| for (@as([2]f32, v.tick(&p, hz, dice.float(f32) * 2 - 1, r))) |y| try expect(std.math.isFinite(y) and @abs(y) <= 1.5);
    }
}
test "a softer key is softer with every engine, and Chaos leaves no spike to the next one" {
    for (std.enums.values(Macro.Engine)) |e| {
        const p = Macro.Params{ .engine = e };
        var loud: [2]f32 = undefined;
        for (&loud, [_]f32{ 1, 0.25 }) |*l, velocity| {
            var v = Macro{};
            v.strike(&p, 220, velocity, rate);
            for (sound[0..12000]) |*y| y.* = v.tick(&p, 220, 0, rate)[0];
            l.* = rms(sound[1000..12000]);
        }
        errdefer std.debug.print("{t}: {any}\n", .{ e, loud });
        try expect(loud[1] < 0.5 * loud[0] and loud[1] > 0.02 * loud[0]);
    }
    for (std.enums.values(Macro.Engine)) |e| {
        var v = Macro{};
        const chaos = Macro.Params{ .engine = .chaos, .harmonics = 1 };
        v.strike(&chaos, 220, 1, rate);
        for (0..5000) |i| {
            _ = v.tick(&chaos, 220, 0, rate);
            if (i % 97 != 0) continue;
            var w = v;
            const y = w.tick(&.{ .engine = e }, 220, 0, rate);
            for (@as([2]f32, w.phases[0..2].*)) |x| try expect(e == .chaos or x >= 0 and x <= 1);
            try expect(@abs(y[0]) < 1.5);
        }
    }
}
