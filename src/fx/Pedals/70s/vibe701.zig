//! Four staggered RC phase sections. The two lamps can run out of phase,
//! but the cells and audio histories on the two sides never feed each other.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Self = @This();
const Pair = d.Pair;

pub const info = d.Info{
    .name = "Vibe701",
    .what = "Lamp phaser",
    .words = "70s pedal guitar keys bass optical photocell lamp phase shifter chorus vibrato throb stereo swirl",
    .cv = "Rate",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Chorus", "Vibrato", "Inverse" }, 0),
        .{ .name = "RATE HZ", .min = 5, .max = 1200, .digits = 2, .initial = 185, .log = true },
        d.knob("DEPTH", 82),
        d.knob("BIAS", 66),
        d.knob("WIDTH", 42),
        d.knob("DRIVE", 30),
    },
};

const lamp_caps = [_]f32{ 220e-9, 15e-9, 4.7e-9, 470e-12 };
const spread = [_]f32{ 0.96, 1.03, 0.98, 1.05 };
const Cell = struct {
    light: Pair = @splat(0),
    state: Pair = @splat(0),

    fn turn(c: *Cell, x: Pair, g: Pair) Pair {
        // Trapezoidal RC. Going through the low-pass tap fixes the sign:
        // each section is +1 at DC, -1 at Nyquist, and -j at its pole.
        const v = (x - c.state) * g / (d.both(1) + g);
        const low = c.state + v;
        c.state = low + v;
        return low + low - x;
    }
};

os: Four = .{},
panel: Four.Slide(7) = .{},
rate: f32,
phase: f64 = 0,
heat: f32,
cool: f32,
on: f32,
off: f32,
filament: Pair = @splat(0),
cells: [4]Cell = @splat(.{}),
rc: [4]f32 = undefined,
prime: bool = true,
input: Pair = @splat(0),
output: Pair = @splat(0),
couple: f32,
blocker: f32,
drive: f32 = 1,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    var s: Self = .{
        .rate = rate,
        .heat = d.reach(12, rate),
        .cool = d.reach(32, rate),
        .on = d.reach(8, rate),
        .off = d.reach(45, rate),
        .couple = d.corner(35, rate * 4),
        .blocker = d.corner(20, rate),
    };
    for (&s.rc, lamp_caps) |*scale, cap| scale.* = 1 / (2 * rate * cap);
    return s;
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const core = p.pick("CORE");
    s.panel.set(.{
        p.get("RATE HZ"),        p.part("DEPTH"),         p.part("BIAS"), p.part("WIDTH"), p.part("DRIVE"),
        if (core == 1) 1 else 0, if (core == 2) 1 else 0,
    }, c.rate);
}

fn step(s: *Self, x: Pair) Pair {
    s.input += (x - s.input) * d.both(s.couple);
    return d.tanh((x - s.input) * d.both(s.drive));
}

fn shift(s: *Self, x: Pair, lamp: Pair) Pair {
    if (s.prime) s.filament = lamp;
    s.filament += (lamp - s.filament) * @select(f32, lamp > s.filament, d.both(s.heat), d.both(s.cool));
    var wet = x;
    for (&s.cells, s.rc, spread) |*cell, scale, sensitivity| {
        const target = @min(d.both(1), s.filament * d.both(sensitivity));
        if (s.prime) cell.light = target;
        const recovery = d.both(s.off) / (d.both(2.4) - cell.light * d.both(1.4));
        cell.light += (target - cell.light) * @select(f32, target > cell.light, d.both(s.on), recovery);

        // Conductances add. Each light-sensitive resistor spans 198 kΩ to
        // 4.5 kΩ in parallel with 100 kΩ. g = 1 / (2 * rate * R * C).
        const conductance = d.both(1.0 / 100000.0) + @exp2(cell.light * d.both(@log2(44.0))) * d.both(1.0 / 198000.0);
        wet = cell.turn(wet, conductance * d.both(scale));
    }
    s.prime = false;
    return wet;
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const speed, const depth, const bias, const width, const drive, const vibrato, const inverse = s.panel.next();
    const control = if (std.math.isFinite(cv)) std.math.clamp(cv, -1, 1) else 0;
    const hz = std.math.clamp(speed * @exp2(2 * control), 0.05, 12);
    s.phase += @as(f64, hz) / s.rate;
    if (s.phase >= 1) s.phase -= 1;
    const angle: f32 = @floatCast(s.phase * std.math.tau);
    const raw = d.both(0.5) + d.both(0.5) * @sin(d.both(angle) + Pair{ 0, std.math.pi * width });
    const pulse = raw + (raw * raw - raw) * d.both(bias);
    const lamp = d.both(0.38) + (pulse - d.both(0.38)) * d.both(depth);

    s.drive = 1 + 2 * drive * drive;
    const pre = s.os.run(d.limit(x, 16), s, step) * d.both(1 / (1 + drive * drive));
    const wet = s.shift(pre, lamp);
    const mixed = pre * d.both(0.5 * (1 - vibrato)) + wet * d.both(0.5 * (1 + vibrato) - inverse);
    s.output += (mixed - s.output) * d.both(s.blocker);
    return mixed - s.output;
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Vibe701 static RC cell preserves amplitude and turns the pole by minus ninety degrees" {
    // g = tan(pi/4) = 1, so a quarter-rate sine emerges one frame later.
    var cell = Cell{};
    for ([_]f32{ 0, 1, 0, -1, 0 }, [_]f32{ 0, 0, 1, 0, -1 }) |x, y| {
        const out = cell.turn(.{ x, -x }, @splat(1));
        try std.testing.expectEqual(Pair{ y, -y }, out);
    }
    // Four fixed sections should redistribute, but conserve, impulse energy.
    var s = try init(std.testing.allocator, 48000);
    var power: f64 = 0;
    for (0..8000) |i| {
        const y = s.shift(.{ if (i == 0) 1 else 0, 0 }, @splat(0.5));
        power += y[0] * y[0];
        try std.testing.expectEqual(@as(f32, 0), y[1]);
    }
    try std.testing.expectApproxEqAbs(@as(f64, 1), power, 0.00005);
}

test "Vibe701 filament warms faster than it cools and the photocells retain the dark tail" {
    var s = try init(std.testing.allocator, 48000);
    _ = s.shift(@splat(0), .{ 0, 1 });
    for (0..1200) |_| _ = s.shift(@splat(0), .{ 1, 0 });
    try std.testing.expect(s.filament[0] > 0.85 and s.filament[1] > 0.44);
    try std.testing.expect(s.cells[0].light[1] > s.filament[1] + 0.25);
    try std.testing.expect(s.cells[0].light[0] < s.cells[3].light[0]);
}

test "Vibe701 width opens dual mono, phase survives block boundaries, dry follows PDC" {
    for ([_]f32{ 8000, 48000, 384000 }) |rate| {
        var s = try init(std.testing.allocator, rate);
        var sum: f32 = 0;
        for (0..4000) |i| {
            const p = d.Reader(info.params){ .v = &.{ @floatFromInt((i / 1000) % 3), 200, 100, 85, if (i < 1000) 0 else 100, 100 } };
            if (i % 100 == 0) s.begin(p, &.{ .rate = rate });
            const x = d.both(0.35 * @sin(0.08 * @as(f32, @floatFromInt(i))));
            const y = s.tick(x, @splat(0), 1);
            if (i == behind(p, rate) + 1) try std.testing.expectApproxEqAbs(@as(f32, 0.35 * @sin(0.08)), s.dry(x)[0], 1e-6);
            if (i < 1000) try std.testing.expectEqual(y[0], y[1]);
            try std.testing.expect(d.loudest(y) < 2);
            sum += @abs(y[0] - y[1]);
        }
        const cycles = 4000.0 * 8 / @as(f64, rate);
        try std.testing.expectApproxEqAbs(@mod(cycles, 1.0), @mod(s.phase + 1e-8, 1.0), 1e-6);
        try std.testing.expect(sum > 0.001);
    }
}

test "Vibe701 subtracting the inverse mix from chorus recovers the phase path on both channels" {
    var chorus = try init(std.testing.allocator, 48000);
    var vibrato = chorus;
    var inverse = chorus;
    const clock = d.Clock{ .rate = 48000 };
    chorus.begin(.{ .v = &.{ 0, 520, 100, 76, 65, 45 } }, &clock);
    vibrato.begin(.{ .v = &.{ 1, 520, 100, 76, 65, 45 } }, &clock);
    inverse.begin(.{ .v = &.{ 2, 520, 100, 76, 65, 45 } }, &clock);
    var power: f32 = 0;
    for (0..2400) |i| {
        const x: Pair = .{ 0.25 * @sin(@as(f32, @floatFromInt(i)) * 0.041), 0 };
        const plus = chorus.tick(x, @splat(0), 0);
        const minus = inverse.tick(x, @splat(0), 0);
        const wet = vibrato.tick(x, @splat(0), 0);
        try std.testing.expect(d.loudest(plus - minus - wet) < 1e-6);
        try std.testing.expect(plus[1] == 0 and minus[1] == 0 and wet[1] == 0);
        power += wet[0] * wet[0];
    }
    try std.testing.expect(power > 10);
}
