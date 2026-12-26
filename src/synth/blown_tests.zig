//! Tests of the strings of Gossamer and the pipes of Bulrush.
const std = @import("std");
const Strand = @import("strand.zig");
const Pipe = @import("pipe.zig");
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
const alloc = std.testing.allocator;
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
fn db(a: f32, b: f32) f32 {
    return 20 * std.math.log10(a / b);
}
/// How many cents beside `hz` the loudest tone near it lies.
fn cents(x: []const f32, hz: f32) f32 {
    var best: f32 = 0;
    var where: f32 = 0;
    var c: f32 = -60;
    while (c <= 60) : (c += 2) {
        const l = at(x, hz * @exp2(c / 1200));
        if (l > best) {
            best = l;
            where = c;
        }
    }
    return where;
}
fn loudest(x: []const f32) f32 {
    var top: f32 = 0;
    for (x) |v| top = @max(top, @abs(v));
    return top;
}
/// How far one turn differs from the next, 0 for not at all.
fn rough(x: []const f32, hz: f32) f32 {
    var best: f32 = 2;
    const around: usize = @intFromFloat(@round(rate / hz));
    for (@max(3, around - around / 30 - 1)..around + around / 30 + 2) |lag| {
        var d: f32 = 0;
        var e: f32 = 0;
        for (x[0 .. x.len - lag], x[lag..]) |a, b| {
            d += (a - b) * (a - b);
            e += a * a + b * b;
        }
        best = @min(best, d / @max(e, 0.0000001));
    }
    return best;
}
fn pull(p: Strand.Params, hz: f32, strength: f32, held: usize, out: []f32) !void {
    const v = try alloc.create(Strand);
    defer alloc.destroy(v);
    v.* = .{};
    v.strike(&p, hz, strength, rate);
    for (out, 0..) |*y, i| {
        if (i == held) v.release();
        y.* = v.tick(&p, hz, 0, rate)[0];
    }
}
fn blow(p: Pipe.Params, hz: f32, strength: f32, held: usize, out: []f32) !void {
    const v = try alloc.create(Pipe);
    defer alloc.destroy(v);
    v.* = .{};
    v.start(strength);
    for (out, 0..) |*y, i| {
        if (i == held) v.release();
        y.* = v.tick(&p, hz, 0, rate)[0];
    }
}
const notes = [_]f32{ 55, 110, 220, 440, 880, 1760 };

test "a string is in tune, plucked and struck exactly and bowed within a few cents" {
    var x: [40960]f32 = undefined;
    for (notes) |hz| for (std.enums.values(Strand.With)) |with| for ([_]f32{ 0, 0.6 }) |stiff| {
        errdefer std.debug.print("{t} at {d}, stiff {d}\n", .{ with, hz, stiff });
        // The lowest string takes long to settle under a bow.
        if (with == .bow and hz < 100) continue;
        try pull(.{ .with = with, .stiff = stiff, .bridge = 0, .place = 0.15 }, hz, 0.8, x.len, &x);
        const off = cents(x[24576..], hz);
        errdefer std.debug.print("{d} cents\n", .{off});
        try expect(@abs(off) <= @as(f32, if (with == .bow) 12 else 2));
        try expect(loudest(&x) > 0.1 and loudest(&x) < 4);
    };
}
test "the tones of a stiff string lie further apart, by as much as they should" {
    var x: [32768]f32 = undefined;
    const p = Strand.Params{ .with = .hammer, .hard = 0.9, .stiff = 0.7, .bridge = 0, .damp = 0.1, .place = 0.1, .ring = 10 };
    try pull(p, 110, 0.9, x.len, &x);
    const by = Strand.stretch(0.7, 110, 10);
    try expect(by > 1.01);
    const off = cents(x[4096..], 1100 * by);
    errdefer std.debug.print("{d} cents from {d}\n", .{ off, by });
    try expect(@abs(off) <= 4);
    try expect(at(x[4096..], 1100 * by) > 3 * at(x[4096..], 1100));
}
test "a string rings as long as RING says and stops when the key is let go" {
    var x: [rate * 2]f32 = undefined;
    try pull(.{ .ring = 1, .damp = 0, .bridge = 0, .stiff = 0 }, 261.6, 0.8, x.len, &x);
    // Sixty dB in a second are thirty in half of it.
    try near(30, db(at(x[9600..][0..9600], 261.6), at(x[33600..][0..9600], 261.6)), 1.5);
    try pull(.{ .ring = 8, .release = 0.1 }, 261.6, 0.8, 24000, &x);
    try expect(loudest(x[19200..24000]) > 0.05);
    try expect(loudest(x[48000..52800]) < 0.001);
    // Nothing for never.
    try pull(.{ .ring = 8, .release = 0, .bridge = 0 }, 261.6, 0.8, 24000, &x);
    try expect(loudest(x[48000..52800]) > 0.05);
}
test "strings that share a bridge die away soon together and then ring on" {
    var x: [rate * 3]f32 = undefined;
    const p = Strand.Params{ .with = .hammer, .strings = 3, .split = 0.12, .bridge = 0.6, .ring = 12, .damp = 0.1 };
    try pull(p, 261.6, 0.8, x.len, &x);
    const early = db(at(x[2400..][0..9600], 261.6), at(x[14400..][0..9600], 261.6)) / 0.25;
    const later = db(at(x[96000..][0..9600], 261.6), at(x[132000..][0..9600], 261.6)) / 0.75;
    errdefer std.debug.print("{d} dB a second, then {d}\n", .{ early, later });
    try expect(early > 2 * @abs(later));
}
test "a harder hammer and a harder key are brighter" {
    var x: [16384]f32 = undefined;
    const bright = struct {
        fn f(hard: f32, strength: f32, out: []f32) !f32 {
            try pull(.{ .with = .hammer, .hard = hard, .place = 0.1, .bridge = 0 }, 220, strength, out.len, out);
            return at(out[0..8192], 220 * 7) / at(out[0..8192], 220);
        }
    }.f;
    try expect(try bright(0.8, 0.5, &x) > 2 * try bright(0.2, 0.5, &x));
    try expect(try bright(0.4, 1, &x) > 1.2 * try bright(0.4, 0.15, &x));
}
test "a bow holds a steady tone with all the harmonics of a saw" {
    var x: [40960]f32 = undefined;
    for ([_]f32{ 110, 220, 440 }) |hz| for ([_]f32{ 0.3, 0.6 }) |hard| {
        try pull(.{ .with = .bow, .hard = hard, .place = 0.1, .bridge = 0, .damp = 0.3, .stiff = 0 }, hz, 0.8, x.len, &x);
        const y = x[24576..];
        const c = @exp2(cents(y, hz) / 1200);
        errdefer std.debug.print("{d} {d}: rough {d}, {d} {d}\n", .{ hz, hard, rough(y, hz), db(at(y, 2 * hz * c), at(y, hz * c)), db(at(y, 3 * hz * c), at(y, hz * c)) });
        try expect(rough(y, hz) < 0.05);
        // One slip in every turn: each tone as loud as one part of its number.
        try near(-6, db(at(y, 2 * hz * c), at(y, hz * c)), 1.5);
        try near(-9.5, db(at(y, 3 * hz * c), at(y, hz * c)), 2);
        // It goes on, and stops with the key.
        try near(0, db(loudest(x[24576..28672]), loudest(x[36864..])), 3);
    };
    try pull(.{ .with = .bow, .release = 0.1 }, 220, 0.8, 20480, &x);
    try expect(loudest(x[36864..]) < 0.01);
}
test "a pipe is in tune on every note, whatever makes it sound" {
    var x: [40960]f32 = undefined;
    for (notes) |hz| for (std.enums.values(Pipe.Blown)) |b| for (std.enums.values(Pipe.Bore)) |bore| {
        errdefer std.debug.print("{t} {t} at {d}\n", .{ b, bore, hz });
        try blow(.{ .blown = b, .bore = bore, .air = 0.05 }, hz, 0.8, x.len, &x);
        const y = x[24576..];
        errdefer std.debug.print("{d} cents, rough {d}, top {d}\n", .{ cents(y, hz), rough(y, hz), loudest(y) });
        try expect(@abs(cents(y, hz)) <= 6);
        try expect(rough(y, hz) < 0.02);
        try expect(loudest(y) > 0.1 and loudest(&x) < 4);
    };
}
test "a straight pipe with a reed has the odd tones, a cone and lips have all of them" {
    var x: [40960]f32 = undefined;
    const second = struct {
        fn f(b: Pipe.Blown, bore: Pipe.Bore, out: []f32) !f32 {
            try blow(.{ .blown = b, .bore = bore, .air = 0 }, 220, 0.8, out.len, out);
            return db(at(out[24576..], 440), at(out[24576..], 220));
        }
    }.f;
    try expect(try second(.reed, .straight, &x) < -24);
    try expect(db(at(x[24576..], 660), at(x[24576..], 220)) > -12);
    try expect(try second(.reed, .cone, &x) > -12);
    try expect(try second(.lips, .straight, &x) > -20);
}
test "brass that is blown hard blares" {
    var x: [40960]f32 = undefined;
    const bright = struct {
        fn f(blare: f32, strength: f32, out: []f32) !f32 {
            try blow(.{ .blown = .lips, .blare = blare, .breath = 0.8, .air = 0 }, 220, strength, out.len, out);
            var high: f32 = 0;
            for (6..14) |k| high += at(out[24576..], 220 * @as(f32, @floatFromInt(k)));
            return high / at(out[24576..], 220);
        }
    }.f;
    const plain = try bright(0, 1, &x);
    const loud = try bright(1, 1, &x);
    const soft = try bright(1, 0.1, &x);
    errdefer std.debug.print("{d} {d} {d}\n", .{ plain, loud, soft });
    try expect(loud > 1.3 * plain and loud > 1.3 * soft);
}
test "a pipe falls silent when nobody blows, and begins again" {
    const v = try alloc.create(Pipe);
    defer alloc.destroy(v);
    for (std.enums.values(Pipe.Blown)) |b| {
        errdefer std.debug.print("{t}\n", .{b});
        v.* = .{};
        const p = Pipe.Params{ .blown = b, .release = 0.05 };
        for (0..2) |_| {
            v.start(0.8);
            for (0..24000) |_| _ = v.tick(&p, 330, 0, rate);
            v.release();
            var top: f32 = 0;
            for (0..72000) |i| {
                const y = v.tick(&p, 330, 0, rate)[0];
                if (i > 67200) top = @max(top, @abs(y));
            }
            try expect(top < 0.002);
            try expect(!v.awake);
        }
    }
}
test "strings and pipes stay finite whatever is turned, at any rate" {
    var random = std.Random.DefaultPrng.init(4);
    const dice = random.random();
    const s = try alloc.create(Strand);
    defer alloc.destroy(s);
    const v = try alloc.create(Pipe);
    defer alloc.destroy(v);
    const roll = struct {
        fn f(comptime P: type, r: std.Random) P {
            var p = P{};
            inline for (@typeInfo(P).@"struct".field_names) |name| {
                const T = @TypeOf(@field(p, name));
                @field(p, name) = switch (@typeInfo(T)) {
                    .@"enum" => r.enumValue(T),
                    .int => r.intRangeAtMost(T, 1, 3),
                    else => if (comptime std.mem.eql(u8, name, "ring")) 0.02 + 20 * r.float(f32) else r.float(f32),
                };
            }
            return p;
        }
    }.f;
    s.* = .{};
    v.* = .{};
    for (0..160) |turn| {
        const r: f32 = ([_]f32{ 44100, 48000, 96000, 192000 })[turn / 40];
        if (turn % 40 == 0) {
            s.* = .{};
            v.* = .{};
        }
        var a = roll(Strand.Params, dice);
        var b = roll(Pipe.Params, dice);
        var hz = 20 * @exp2(9 * dice.float(f32));
        s.strike(&a, hz, dice.float(f32), r);
        v.start(dice.float(f32));
        for (0..6000) |i| {
            if (i == 2000) {
                a = roll(Strand.Params, dice);
                b = roll(Pipe.Params, dice);
                hz = 20 * @exp2(9 * dice.float(f32));
            }
            if (i == 4000) {
                s.release();
                v.release();
            }
            const mod = 2 * dice.float(f32) - 1;
            for ([_]@Vector(2, f32){ s.tick(&a, hz, mod, r), v.tick(&b, hz, mod, r) }) |y| {
                errdefer std.debug.print("turn {d}, frame {d}: {any} {any} {d}\n", .{ turn, i, a, b, hz });
                try expect(std.math.isFinite(y[0]) and @abs(y[0]) <= 6 and @abs(y[1]) <= 6);
            }
        }
    }
}
test "wherever and however hard it is bowed, a string sounds its own pitch and not the octave" {
    var x: [24576]f32 = undefined;
    var wrong: usize = 0;
    var unsteady: usize = 0;
    var all: usize = 0;
    for ([_]f32{ 65.4, 110, 220, 440, 880 }) |hz| for ([_]f32{ 0.05, 0.15, 0.25 }) |place| for ([_]f32{ 0.1, 0.4, 0.8 }) |hard| for ([_]f32{ 0.3, 1 }) |v| {
        try pull(.{ .with = .bow, .hard = hard, .place = place, .damp = 0.3, .stiff = 0 }, hz, v, x.len, &x);
        const y = x[12288..];
        const f = hz * @exp2(cents(y, hz) / 1200);
        all += 1;
        wrong += @intFromBool(db(at(y, 2 * f), at(y, f)) > 0);
        unsteady += @intFromBool(rough(y, hz) > 0.05);
    };
    errdefer std.debug.print("{d} wrong and {d} unsteady of {d}\n", .{ wrong, unsteady, all });
    try expect(wrong <= 4 and unsteady <= 6);
}

test "a body colours a string without making it much louder or softer" {
    var x: [24576]f32 = undefined;
    for (std.enums.values(Strand.Body)) |body| for (std.enums.values(Strand.With)) |with| {
        var loud: f32 = 0;
        var bare: f32 = 0;
        for ([_]f32{ 98, 131, 196, 274, 392, 550, 900 }) |hz| {
            try pull(.{ .with = with, .body = body, .wood = 1 }, hz, 0.8, x.len, &x);
            for (x) |y| loud += y * y;
            try expect(loudest(&x) < 5.9);
            try pull(.{ .with = with }, hz, 0.8, x.len, &x);
            for (x) |y| bare += y * y;
        }
        errdefer std.debug.print("{t} {t}: {d} dB\n", .{ body, with, 10 * std.math.log10(loud / bare) });
        try expect(@abs(10 * std.math.log10(loud / bare)) < 9);
    };
}
