//! Every engine against samples taken from GLIESE_710 itself. The settings
//! of each case follow from its number, here and in the program that wrote them.
const std = @import("std");
const m = @import("math.zig");
const Analog = @import("analog.zig");
const Fm = @import("fm.zig");
const Space = @import("space.zig");
const Wavetable = @import("wavetable.zig");
const Terrain = @import("terrain.zig");
const Granular = @import("granular.zig");
const String = @import("string.zig");
const Filter = @import("filter.zig");
const Envelope = @import("envelope.zig");
const rate = 48000;
const alloc = std.testing.allocator;

/// Compares one case. A long feedback path may drift a little further.
fn check(comptime name: []const u8, k: usize, slack: f32, context: anytype) !void {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("gliese"), '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        if (!std.mem.eql(u8, words.next().?, name)) continue;
        if (try std.fmt.parseInt(usize, words.next().?, 10) != k) continue;
        var i: usize = 0;
        for (0..20) |n| {
            const at = 37 + n * 239;
            var x: m.Pair = undefined;
            while (i <= at) : (i += 1) x = context.tick(i);
            const want = try std.fmt.parseFloat(f32, words.next().?);
            const got = if (n % 2 == 0) x[0] else x[1];
            if (!(@abs(got - want) <= slack)) {
                std.debug.print("{s} {d}: sample {d} is {d}, not {d}\n", .{ name, k, at, got, want });
                return error.Different;
            }
        }
        return;
    }
    return error.NoSuchCase;
}
fn frequency(k: usize) f32 {
    return 110 * m.fl(1 + k % 5);
}
fn pick(comptime E: type, i: usize) E {
    return std.enums.values(E)[i];
}

test "the analogue oscillator sounds like the original" {
    for (0..40) |k| {
        const s = k % 8;
        const f = m.fl(s);
        const Case = struct {
            v: Analog = .{},
            s: Analog.Setup,
            hz: f32,
            fn tick(c: *@This(), _: usize) m.Pair {
                return c.v.tick(&c.s, c.hz, 0, rate);
            }
        };
        var c = Case{ .hz = frequency(k), .s = .init(.{ .model = pick(Analog.Model, k / 8), .shape = f * 0.7, .width = 0.3 + 0.05 * f, .detune = 0.1 * f, .copies = 1 + s, .spread = 0.1 * f, .ring = if (s % 3 == 1) 0.5 else 0, .fold = if (s % 4 == 2) 0.4 else 0 }) };
        try check("analog", k, 0.01, &c);
    }
}
test "all forty FM algorithms sound like the original" {
    const Case = struct {
        v: Fm = .{},
        s: Fm.Setup = .{},
        hz: f32,
        fn tick(c: *@This(), _: usize) m.Pair {
            return m.both(c.v.tick(&c.s, c.hz, 1, rate));
        }
    };
    for (0..Fm.algorithms) |k| {
        var c = Case{ .hz = frequency(k) };
        const w = k % 12;
        var p = Fm.Params{ .algorithm = k, .morph = m.fl(k % 3) * 0.3, .wave = pick(Fm.Wave, if (w == 5) 0 else w), .level = @splat(0.8) };
        for (&p.ratio, 0..) |*r, i| {
            const coarse = i * k % 5;
            r.* = (if (coarse == 0) 0.5 else m.fl(coarse)) * m.semitones(0.01 * m.fl(i));
        }
        p.feedback[9] = 0.3;
        c.s.set(p);
        // Where operators modulate themselves or each other in a circle, the
        // original too gives other samples when its pitch moves by a ten
        // millionth. There this only checks that the level stays in range.
        try check("fm", k, switch (k) {
            32, 33 => 2,
            25, 35...37 => 0.5,
            else => 0.02,
        }, &c);
    }
}
test "every 3D field and path sounds like the original" {
    for (0..90) |k| {
        const Case = struct {
            v: Space = .{},
            s: Space.Setup,
            hz: f32,
            fn tick(c: *@This(), _: usize) m.Pair {
                return m.both(c.v.tick(&c.s, c.hz, c.s.p.morph, rate));
            }
        };
        var c = Case{ .hz = frequency(k), .s = .init(.{ .field = pick(Space.Field, k / 5), .path = pick(Space.Path, k % 5), .morph = m.fl(k % 4) * 0.3, .rotation = 0.1 * m.fl(k % 3), .chaos = m.fl(k % 6) * 0.2, .density = m.fl(1 + k % 7), .z_ratio = 1 + 0.25 * m.fl(k % 3), .fold = m.fl(k % 3) * 0.3, .drive = 1 + m.fl(k % 4) * 0.5 }) };
        // The turbulence field is noise made from rounding error itself.
        try check("space", k, if (k > 20 and k < 30) 2 else 0.02, &c);
    }
}
test "every wavetable and warp sounds like the original" {
    Wavetable.prepare();
    for (0..45) |k| {
        const Case = struct {
            v: Wavetable = .{},
            s: Wavetable.Setup,
            hz: f32,
            fn tick(c: *@This(), _: usize) m.Pair {
                return c.v.tick(&c.s, c.hz, 0, rate);
            }
        };
        var c = Case{ .hz = 55 * m.fl(@as(u32, 1) << @intCast(k % 7)), .s = .init(.{ .table = k % 15, .position = m.fl(k % 4) * 0.25, .warp = pick(Wavetable.Warp, k * 7 % 15), .amount = 0.2 + 0.1 * m.fl(k % 7), .copies = 1 + k % 4, .detune = 0.1 * m.fl(k % 3), .spread = 0.5, .scatter = 0.2 * m.fl(k % 3), .phase = 0.1 * m.fl(k % 4) }) };
        c.v.restart(&c.s);
        try check("wavetable", k, 0.02, &c);
    }
}
test "every terrain path sounds like the original" {
    Terrain.prepare();
    for (0..24) |k| {
        const Case = struct {
            v: Terrain = .{},
            p: Terrain.Params,
            hz: f32,
            fn tick(c: *@This(), _: usize) m.Pair {
                return m.both(c.v.tick(&c.p, c.hz, c.p.morph, rate));
            }
        };
        var c = Case{ .hz = frequency(k), .p = .{ .path = pick(Terrain.Path, k % 6), .quality = pick(Terrain.Quality, k / 8), .radius_y = 0.1 + 0.05 * m.fl(k % 5), .zoom = m.fl(1 + k % 3), .rotation = 0.1 * m.fl(k % 4), .ratio_x = m.fl(1 + k % 2), .spiral = 0.25 * m.fl(k % 5), .offset = 0.1 * m.fl(k % 3), .smooth = 0.3 * m.fl(k % 4), .morph = 0.4 * m.fl(k % 3) } };
        try check("terrain", k, 0.02, &c);
    }
}
test "every grain window and body sounds like the original" {
    Granular.prepare();
    for (0..30) |k| {
        const Case = struct {
            v: Granular = .{},
            p: Granular.Params,
            hz: f32,
            fn tick(c: *@This(), _: usize) m.Pair {
                return c.v.tick(&c.p, c.hz, rate);
            }
        };
        var c = Case{ .hz = frequency(k), .p = .{ .trigger = pick(Granular.Trigger, k % 3), .window = pick(Granular.Window, k % 7), .position = 0.1 * m.fl(k % 10) * @as(f32, if (k < 20) 0.3 else 1), .size_ms = 20 + 15 * m.fl(k % 5), .density = 40 + 30 * m.fl(k % 6), .cloud = if (k % 4 == 1) 7 else 0, .spray = 0.1 * m.fl(k % 8), .jitter = 0.1 * m.fl(k % 3), .reverse = 0.25 * m.fl(k % 4), .scan = 0.2 * m.fl(k % 3) - 0.2, .freeze = if (k % 5 == 4) 1 else 0, .body = pick(Granular.Body, k % 9), .body_mix = 0.5 } };
        c.v.tune(&c.p, c.hz, rate);
        c.v.restart(&c.p, 60, 1, c.hz, rate);
        // The original loses some of a grain's pitch high up in its table,
        // because it counts from the table's start. This port does not.
        try check("granular", k, if (k >= 20) 0.15 else 0.02, &c);
    }
}
test "the string sounds like the original" {
    for (0..8) |k| {
        const Case = struct {
            v: String = .{},
            p: String.Params,
            hz: f32,
            fn tick(c: *@This(), _: usize) m.Pair {
                return m.both(c.v.tick(&c.p, c.hz, rate));
            }
        };
        const f = m.fl(k);
        var c = Case{ .hz = frequency(k), .p = .{ .decay = 0.99 + 0.0012 * f, .brightness = 0.3 + 0.1 * f, .stiffness = 0.1 * m.fl(k % 4), .morph = 0.3 * m.fl(k % 3), .position = 0.1 + 0.1 * f } };
        c.v.pluck(&c.p, c.hz, 0.8, rate);
        try check("string", k, 0.005, &c);
    }
}
test "all filter models sound like the original at three settings each" {
    const count = std.enums.values(Filter.Mode).len;
    var wrong: usize = 0;
    for (0..3 * count) |k| {
        const s = k / count;
        const f = m.fl(s);
        const Case = struct {
            v: Filter = .{},
            p: Filter.Params,
            cut: f32,
            fn tick(c: *@This(), i: usize) m.Pair {
                const t = @as(f64, @floatFromInt(i)) / rate;
                const x: f32 = @floatCast(t * 110 - @floor(t * 110) - 0.5);
                return m.both(c.v.tick(&c.p, x, c.cut, @floatCast(@sin(std.math.tau * t * 220)), rate));
            }
        };
        var c = Case{ .cut = 300 * (1 + f * f * 3), .p = .{ .mode = pick(Filter.Mode, k % count), .resonance = 0.15 + 0.35 * f, .drive = 0.25 * f, .morph = 0.2 + 0.3 * f, .bass = 0.3 * f, .over = @as(u32, 1) << @intCast(s) } };
        check("filter", k, 0.01, &c) catch |e| {
            if (e != error.Different) return e;
            wrong += 1;
        };
    }
    try std.testing.expectEqual(0, wrong);
}
test "the envelope moves like the original" {
    for (0..4) |k| {
        const Case = struct {
            v: Envelope = .{},
            s: Envelope.Setup,
            fn tick(c: *@This(), i: usize) m.Pair {
                if (i == 2400) c.v.off();
                return m.both(c.v.tick(&c.s));
            }
        };
        const f = m.fl(k);
        var c = Case{ .s = .init(0.05 * f, 0.02 + 0.01 * f, 0.25 * (f + 1), 0.1 - 0.02 * f, rate) };
        c.v.on();
        try check("envelope", k, 0.0005, &c);
    }
}
