//! Five full-range speaker feeds with an independent low-frequency send.
//! Each rack cable carries a stereo pair. There is no matrix encoding.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Self = @This();

pub const params = [_]Module.Param{
    .{ .name = "AZIMUTH", .min = -180, .max = 180, .initial = 0 },
    .{ .name = "INPUT", .max = 1, .labels = &.{ "Mono", "Stereo" }, .initial = 0 },
    .{ .name = "WIDTH", .max = 180, .initial = 60 },
    .{ .name = "CENTER", .initial = 100 },
    .{ .name = "SPREAD", .initial = 0 },
    .{ .name = "LFE", .initial = 0 },
    .{ .name = "LFE HZ", .min = 40, .max = 120, .initial = 100 },
    .{ .name = "LEVEL", .initial = 100 },
    .{ .name = "CV DEG", .min = -180, .max = 180, .initial = 180 },
};

const Gains = @Vector(5, f32); // front L/R, surround L/R, center
const Controls = [params.len]f32;

fn wrap(degrees: f32) f32 {
    return degrees - 360 * @floor((degrees + 180) / 360);
}

fn pair(t: f32) sig.Pair {
    if (t <= 0) return .{ 1, 0 };
    if (t >= 1) return .{ 0, 1 };
    const angle = t * (std.math.pi / 2.0);
    return .{ @cos(angle), @sin(angle) };
}

// Adjacent speakers share a quarter-sine crossfade. The rear arc continues
// through +/-180. Center can be replaced by a phantom image on the front pair.
fn gains(azimuth: f32, center: f32, spread: f32) Gains {
    const angle = wrap(azimuth);
    const a = @abs(angle);
    const f: usize = if (angle < 0) 0 else 1;
    const r = f + 2;
    var g: [5]f32 = @splat(0);
    if (a <= 30) {
        const side = pair(a / 30);
        const phantom = pair((angle + 30) / 60);
        g[0] = phantom[0] * (1 - center);
        g[1] = phantom[1] * (1 - center);
        g[4] = side[0] * center;
        g[f] += side[1] * center;
    } else if (a < 110) {
        const side = pair((a - 30) / 80);
        g[f] = side[0];
        g[r] = side[1];
    } else {
        const rear = pair((a - 110) / 140);
        g[r] = rear[0];
        g[r ^ 1] = rear[1];
    }
    const field: Gains = .{ 1, 1, 1, 1, center };
    const v = @as(Gains, g) * @as(Gains, @splat(1 - spread)) + field * @as(Gains, @splat(spread));
    return v / @as(Gains, @splat(@sqrt(@reduce(.Add, v * v))));
}

// Two matched Butterworth sections, -6 dB at cutoff. Trapezoidal state
// variables keep their history as the cutoff moves.
const Section = struct {
    band: f64 = 0,
    low: f64 = 0,

    fn tick(s: *Section, x: f64, g: f64, d: f64) f64 {
        const band = (s.band + g * (x - s.low)) * d;
        const low = s.low + g * band;
        s.band = 2 * band - s.band;
        s.low = 2 * low - s.low;
        if (@abs(s.low) + @abs(s.band) < 1e-30) s.* = .{};
        return low;
    }
};
const Sub = struct {
    sections: [2]Section = @splat(.{}),
    cutoff: f32 = 0,
    g: f64 = 0,
    d: f64 = 0,

    fn tick(s: *Sub, x: f32, cutoff: f32, rate: f32) f32 {
        if (s.cutoff != cutoff) {
            s.cutoff = cutoff;
            s.g = @tan(std.math.pi * @as(f64, cutoff) / rate);
            s.d = 1 / (1 + s.g * (s.g + std.math.sqrt2));
        }
        var y: f64 = x;
        for (&s.sections) |*section| y = section.tick(y, s.g, s.d);
        return @floatCast(y);
    }
};

sub: Sub = .{},
started: bool = false,
control: Controls = undefined,

// Pan by the short arc across the rear seam. Slew panel moves and mode
// changes, while the Rotate jack is always sampled directly.
fn glide(current: *Controls, target: Controls, k: f32) void {
    for (current, target, 0..) |*x, y, j| {
        if (x.* == y) continue;
        const delta = if (j == 0) wrap(y - x.*) else y - x.*;
        const next = x.* + k * delta;
        if (next == x.* or @abs(delta) < 0.00001) {
            x.* = y;
        } else {
            x.* = if (j == 0) wrap(next) else next;
        }
    }
}

pub fn process(s: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0 and (ctx.jump or in.rewired)) s.* = .{};
    var target: Controls = undefined;
    for (&target, 0..) |*x, j| x.* = m.heard(j);
    if (!s.started) {
        s.started = true;
        s.control = target;
    }
    const slew = 1 - @exp(-1 / (0.006 * m.rate));
    for (from..to) |i| {
        glide(&s.control, target, slew);
        const p = &s.control;
        const angle = p[0] + p[8] * std.math.clamp(in.cvAt(1, 0, i), -1, 1);
        const x = Module.finite(in.sum(0, i)) * sig.both(p[7] * 0.01);
        const mono = x[0] * 0.5 + x[1] * 0.5;
        const center = p[3] * 0.01;
        const spread = p[4] * 0.01;
        var y: Gains = @splat(0);
        if (p[1] < 1) y = gains(angle, center, spread) * @as(Gains, @splat(mono * (1 - p[1])));
        if (p[1] > 0) {
            y += gains(angle - p[2] * 0.5, center, spread) * @as(Gains, @splat(x[0] * p[1]));
            y += gains(angle + p[2] * 0.5, center, spread) * @as(Gains, @splat(x[1] * p[1]));
        }
        const lfe = s.sub.tick(mono, p[6], m.rate) * (p[5] * 0.01);
        m.out[0].audio.data[0][i] = Module.finite(.{ y[0], y[1] });
        m.out[1].audio.data[0][i] = Module.finite(.{ y[2], y[3] });
        m.out[2].audio.data[0][i] = Module.finite(.{ y[4], lfe });
    }
}

const near = std.testing.expectApproxEqAbs;

test "Surround 5.1 keeps unit power throughout the full circle, including phantom and diffuse positions" {
    for ([_]f32{ 0, 0.37, 1 }) |center| {
        for ([_]f32{ 0, 0.6, 1 }) |spread| {
            for (0..721) |i| {
                const g = gains(@as(f32, @floatFromInt(i)) - 360, center, spread);
                try near(1, @reduce(.Add, g * g), 0.000001);
                if (center == 0) try near(0, g[4], 0.000001);
            }
        }
    }
    const phantom = gains(0, 0, 0);
    try near(0.70710678, phantom[0], 0.000001);
    try near(phantom[0], phantom[1], 0.000001);
    var current: Controls = @splat(0);
    var target = current;
    current[0] = 179;
    target[0] = -179;
    glide(&current, target, 0.5);
    const seam = gains(current[0], 1, 0);
    try near(0.70710678, seam[2], 0.000001);
    try near(seam[2], seam[3], 0.000001);
}

test "Surround 5.1 routes the rack pairs and follows audio-rate rotation across all five speakers" {
    const b = try @import("vintage_tests.zig").Bench.init(.surround51);
    defer b.deinit();
    const input = b.plug("In", 2);
    const cv = b.plug("Rotate", 1);
    b.hand.hold(input, 0, 0.25);
    b.hand.hold(input, 1, 0.5);
    for ([_]f32{ -30, 30, -110, 110, 0 }, 0..) |angle, i| {
        b.hand.in.values[cv][0][i] = sig.both(angle / 180);
    }
    b.run(2);
    for (0..5) |i| for (0..6) |j| {
        const output: [2]f32 = b.m.out[j / 2].audio.data[0][i];
        try near(if (i == j) @as(f32, 0.75) else 0, output[j % 2], 0.000001);
    };
}

test "Surround 5.1 preserves the stereo front at 60 degrees and isolates the sub send" {
    const b = try @import("vintage_tests.zig").Bench.init(.surround51);
    defer b.deinit();
    const input = b.plug("In", 1);
    b.set("INPUT", 1);
    b.set("LFE", 50);
    @memset(&b.hand.in.values[input][0], .{ 0.75, -0.25 });
    for (0..80) |_| b.run(1);
    try std.testing.expectEqual(sig.Pair{ 0.75, -0.25 }, b.audio(0)[63]);
    try std.testing.expectEqual(sig.both(0), b.m.out[1].audio.data[0][63]);
    const aux = b.m.out[2].audio.data[0][63];
    try near(0, aux[0], 0.000001);
    try near(0.125, aux[1], 0.000001);
}

test "Surround 5.1 LFE low pass has two Butterworth sections at the chosen corner" {
    for ([_]u32{ 8000, 48000, 96000 }) |rate| {
        for ([_]f64{ 100, 400 }) |hz| {
            var sub = Sub{};
            var energy: f64 = 0;
            for (0..rate) |i| {
                const t = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(rate));
                const v = sub.tick(@floatCast(@sin(std.math.tau * hz * t)), 100, @floatFromInt(rate));
                if (i >= rate / 2) energy += v * v;
            }
            const gain = @sqrt(4 * energy / @as(f64, @floatFromInt(rate)));
            if (hz == 100) try near(0.5, gain, 0.000001) else try std.testing.expect(gain < 0.004);
        }
    }
}

test "Surround 5.1 reaches three separate hardware pairs without entering the stereo master" {
    const alloc = std.testing.allocator;
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    sides.* = .{ .count = 3 };
    var rig = @import("tests.zig").Rig.init(48000);
    defer rig.deinit();
    rig.engine.sides = sides;
    const input = try rig.patch.add(.estuary);
    try std.testing.expect(input.setNamed("PLUS 1", 20));
    const pan = try rig.patch.add(.surround51);
    try rig.patch.connect(input, 0, pan, 0);
    try std.testing.expect(pan.setNamed("AZIMUTH", 50));
    try std.testing.expect(pan.setNamed("SPREAD", 25));
    try std.testing.expect(pan.setNamed("CENTER", 40));
    try std.testing.expect(pan.setNamed("LFE", 50));
    for ([_]i32{ 0, 2, 1 }, 0..) |output, k| {
        const hardware = try rig.patch.add(.outward);
        hardware.set(0, output);
        try rig.patch.connect(pan, @intCast(k), hardware, 0);
    }
    try rig.engine.publish(&rig.patch);
    var master: [256]sig.Pair = undefined;
    for (0..24) |_| rig.engine.render(&master);
    try std.testing.expectEqual(sig.both(0), master[255]);
    try std.testing.expectEqual(7, sides.used & 7);
    const g = gains(50, 0.4, 0.25);
    const expected = [_]sig.Pair{ .{ g[0], g[1] }, .{ g[4], 0.5 }, .{ g[2], g[3] } };
    for (expected, 0..) |want, j| {
        const got = sides.data[j][255];
        try near(want[0] * 0.2, got[0], 0.00001);
        try near(want[1] * 0.2, got[1], 0.00001);
    }
}
