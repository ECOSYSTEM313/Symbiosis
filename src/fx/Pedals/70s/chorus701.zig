//! Stereo bucket-brigade chorus. Each clock moves its own recorded voltage
//! history, so a change of speed affects charge already in transit.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Self = @This();
const Pair = d.Pair;

pub const info = d.Info{
    .name = "Chorus701",
    .what = "Analog chorus",
    .words = "70s pedal guitar keys bass ensemble modulation bbd bucket brigade analog delay vibrato stereo split",
    .cv = "Rate",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Chorus", "Vibrato", "Split" }, 0),
        .{ .name = "RATE HZ", .min = 5, .max = 1200, .digits = 2, .initial = 76, .log = true },
        d.knob("DEPTH", 66),
        d.tenths("DELAY MS", 30, 120, 65),
        d.knob("WIDTH", 56),
        d.knob("DRIVE", 35),
    },
};

const Brigade = struct {
    // Two stages per clock period. The two extra slots preserve the outside
    // points for cubic interpolation around the 256-period output tap.
    const periods = 256;
    history: [periods + 2]f32 = @splat(0),
    write: usize = 0,
    fraction: f64 = 0,
    previous: f32 = 0,

    fn at(b: *const Brigade, offset: usize) f32 {
        return b.history[(b.write + offset) % b.history.len];
    }

    fn run(b: *Brigade, x: f32, clocks: f64) f32 {
        // 2 ms at 8 kHz is the fastest supported case, 16 clocks per
        // sample. A slow clock can also produce no transfers for a frame.
        const advance = std.math.clamp(clocks, 1.0 / 1000.0, 16);
        const end = b.fraction + advance;
        const count: usize = @intFromFloat(end);
        for (0..count) |i| {
            const t: f32 = @floatCast((@as(f64, @floatFromInt(i + 1)) - b.fraction) / advance);
            b.history[b.write] = b.previous + (x - b.previous) * t;
            b.write = (b.write + 1) % b.history.len;
        }
        b.previous = x;
        b.fraction = end - @as(f64, @floatFromInt(count));
        const t: f32 = @floatCast(b.fraction);
        const a = b.at(0);
        const y = b.at(1);
        const c = b.at(2);
        const e = b.at(3);
        const m1 = 0.5 * (c - a);
        const m2 = a - 2.5 * y + 2 * c - 0.5 * e;
        const m3 = 0.5 * (e - a) + 1.5 * (y - c);
        return ((m3 * t + m2) * t + m1) * t + y;
    }
};

os: Four = .{},
panel: Four.Slide(7) = .{},
rate: f32,
phase: f64 = 0,
drive: f32 = 1,
input: Pair = @splat(0),
load: Pair = @splat(0),
dc: Pair = @splat(0),
couple: f32,
treble: f32,
blocker: f32,
setup: d.Svf.Setup,
before: d.Svf = .{},
after: d.Svf = .{},
line: [2]Brigade = @splat(.{}),

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{
        .rate = rate,
        .couple = d.corner(22, rate * 4),
        .treble = d.corner(11500, rate * 4),
        .blocker = d.corner(13, rate * 4),
        .setup = .init(.low, @min(3800, 0.43 * rate), std.math.sqrt1_2, 0, rate),
    };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const core = p.pick("CORE");
    s.panel.set(.{
        p.get("RATE HZ"),        p.part("DEPTH"),         p.get("DELAY MS"), p.part("WIDTH"), p.part("DRIVE"),
        if (core == 1) 1 else 0, if (core == 2) 1 else 0,
    }, c.rate);
}

fn step(s: *Self, x: Pair) Pair {
    s.input += (x - s.input) * d.both(s.couple);
    s.load += (x - s.input - s.load) * d.both(s.treble);
    const bias = d.both(0.065);
    const y = d.tanh(s.load * d.both(s.drive) + bias) - d.tanh(bias);
    s.dc += (y - s.dc) * d.both(s.blocker);
    return y - s.dc;
}

fn modulate(s: *Self, x: Pair, delay_ms: Pair) Pair {
    const band = s.before.tick(&s.setup, x);
    var moved: Pair = undefined;
    inline for (0..2) |channel| {
        const clocks = (Brigade.periods * 1000) / (@as(f64, s.rate) * delay_ms[channel]);
        moved[channel] = s.line[channel].run(band[channel], clocks);
    }
    return s.after.tick(&s.setup, moved);
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const speed, const depth, const center, const width, const drive, const vibrato, const split = s.panel.next();
    const control = if (std.math.isFinite(cv)) std.math.clamp(cv, -1, 1) else 0;
    const hz = std.math.clamp(speed * @exp2(2 * control), 0.05, 12);
    s.phase += @as(f64, hz) / s.rate;
    if (s.phase >= 1) s.phase -= 1;
    const phases = d.both(@floatCast(s.phase)) + Pair{ 0, 0.5 * width };
    const tri = d.both(1) - d.both(4) * @abs(phases - @floor(phases) - d.both(0.5));
    const round = tri * (d.both(1.5) - d.both(0.5) * tri * tri);
    const span = depth * @min(3.8 - 1.6 * vibrato, center - 2);
    const delay_ms = d.both(center) + round * d.both(span);

    s.drive = 1 + 3 * drive * drive;
    const pre = s.os.run(d.limit(x, 16), s, step) * d.both(1 / (1 + 1.5 * drive * drive));
    const wet = s.modulate(pre, delay_ms);
    // The dry-left / wet-right option never folds a stereo source to mono.
    const blend = d.both(0.5 + 0.5 * vibrato) + Pair{ -0.5, 0.5 } * d.both(split);
    return pre + (wet - pre) * blend;
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Chorus701 charge takes 256 clocks even when the clock rate changes mid-flight" {
    var b = Brigade{};
    try std.testing.expectEqual(@as(f32, 0), b.run(1, 1));
    for (0..128) |_| try std.testing.expectEqual(@as(f32, 0), b.run(0, 1));
    for (0..63) |_| try std.testing.expectEqual(@as(f32, 0), b.run(0, 2));
    try std.testing.expectEqual(@as(f32, 1), b.run(0, 2));
    try std.testing.expectEqual(@as(f32, 0), b.run(0, 2));
}

test "Chorus701 delay in milliseconds holds across clock rates, sample rates and ring wraps" {
    for ([_]f32{ 8000, 44100, 48000, 192000, 384000 }) |rate| {
        for ([_]f32{ 2, 6.5, 15.8 }) |ms| {
            const frames = @as(f64, rate) * ms * 0.001;
            const clocks = Brigade.periods / frames;
            var b = Brigade{};
            const length: usize = @intFromFloat(3 * frames);
            // An affine signal reconstructs exactly even at fractional ages.
            for (0..length) |i| {
                const y = b.run(@floatFromInt(i), clocks);
                if (i > length / 2) try std.testing.expectApproxEqAbs(@as(f32, @floatCast(@as(f64, @floatFromInt(i)) - frames)), y, 0.002);
            }
        }
    }
}

test "Chorus701 split leaves the dry attack on the left, the musical delay survives PDC" {
    var s = try init(std.testing.allocator, 48000);
    const p = d.Reader(info.params){ .v = &.{ 2, 50, 0, 65, 100, 50 } };
    s.begin(p, &.{ .rate = 48000 });
    var peak: Pair = @splat(0);
    for (0..700) |i| {
        const x = d.both(if (i == 0) 0.7 else 0);
        const y = s.tick(x, @splat(0), 0);
        if (i < 270) try std.testing.expectEqual(@as(f32, 0), y[1]);
        try std.testing.expectEqual(d.both(if (i == behind(p, 48000)) 0.7 else 0), s.dry(x));
        peak = @max(peak, @abs(y));
    }
    try std.testing.expect(peak[0] > 0.2 and peak[1] > 0.02);
}

test "Chorus701 pre and reconstruction filters both shape the wet path" {
    var s = try init(std.testing.allocator, 48000);
    var gains: [2]f32 = @splat(0);
    for (&gains, [_]f32{ 500, 8000 }) |*gain, hz| {
        var energy: f32 = 0;
        for (0..4800) |i| {
            const y = s.modulate(.{ @sin(std.math.tau * hz * @as(f32, @floatFromInt(i)) / 48000), 0 }, @splat(6.5));
            try std.testing.expectEqual(@as(f32, 0), y[1]);
            if (i >= 2400) energy += y[0] * y[0];
        }
        gain.* = @sqrt(energy / 1200);
    }
    try std.testing.expect(gains[0] > 0.97 and gains[1] < 0.06);
}

test "Chorus701 width opens dual mono without crosstalk or a reset on core changes" {
    for ([_]f32{ 8000, 48000, 384000 }) |rate| {
        var s = try init(std.testing.allocator, rate);
        var side: f32 = 0;
        for (0..12000) |i| {
            if (i % 1000 == 0) s.begin(.{ .v = &.{ if (i < 9000) 0 else 1, 400, 100, 30, if (i < 3000) 0 else 100, 100 } }, &.{ .rate = rate });
            const x = d.both(@sin(0.035 * @as(f32, @floatFromInt(i))));
            const y = s.tick(x, @splat(0), if (i < 6000) 1 else -1);
            try std.testing.expect(d.loudest(y) < 2);
            if (i < 3000) try std.testing.expectEqual(y[0], y[1]);
            side += @abs(y[0] - y[1]);
        }
        try std.testing.expect(side > 1);
    }
}
