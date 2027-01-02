//! Stereo wet return. Clock, input bandwidth, word and reconstruction
//! change together. No delay memory in the feedback loop runs on this clock.
const std = @import("std");
const d = @import("../../dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Self = @This();
pub const Profile = enum { studio, floating, sar };
pub const names = [_][]const u8{ "Studio", "Float 12", "SAR 16" };

const Word = struct {
    range: u3 = 0,

    // Five binary gains, one sign bit and eleven magnitude bits.
    // Leave headroom when going up in gain to avoid range chatter.
    fn floating(w: *Word, x: f32) f32 {
        var gain: f32 = @floatFromInt(@as(u32, 1) << w.range);
        while (w.range > 0 and @abs(x) * gain > 0.98) {
            w.range -= 1;
            gain *= 0.5;
        }
        while (w.range < 4 and @abs(x) * gain < 0.44) {
            w.range += 1;
            gain *= 2;
        }
        return std.math.clamp(@round(x * gain * 2048), -2048, 2047) / (2048 * gain);
    }

    // Ideal settled successive approximation. Rounding the offset
    // binary code gives the same decisions as 16 ideal comparator trials.
    fn sar(x: f32) f32 {
        const code = std.math.clamp(@floor(x * 32768 + 0.5), -32768, 32767);
        return code / 32768;
    }
};

const Path = struct {
    // Ratio <= 1. One host frame can contain at most one acquisition.
    ratio: f64,
    phase: f64 = 0,
    previous: Pair = both(0),
    held: Pair = both(0),
    words: [2]Word = @splat(.{}),
    setup: [2]d.Svf.Setup,
    anti_alias: [2]d.Svf = @splat(.{}),
    reconstruction: [2]d.Svf = @splat(.{}),

    fn init(rate: f32, clock: f32, hz: f32) Path {
        const cut = @min(hz, rate * 0.39);
        return .{
            .ratio = @min(1, @as(f64, clock) / rate),
            .setup = .{ d.Svf.Setup.init(.low, cut, 0.5411961, 0, rate), d.Svf.Setup.init(.low, cut, 1.306563, 0, rate) },
        };
    }
    fn tick(s: *Path, soft: Pair, comptime profile: Profile) Pair {
        var limited = soft;
        for (&s.anti_alias, &s.setup) |*filter, *cfg| limited = filter.tick(cfg, limited);
        s.phase += s.ratio;
        if (s.phase >= 1) {
            s.phase -= 1;
            const sampled = limited + (s.previous - limited) * both(@floatCast(s.phase / s.ratio));
            inline for (0..2) |i| s.held[i] = switch (profile) {
                .floating => s.words[i].floating(sampled[i]),
                .sar => Word.sar(sampled[i]),
                .studio => unreachable,
            };
        }
        s.previous = limited;
        var y = s.held;
        for (&s.reconstruction, &s.setup) |*filter, *cfg| y = filter.tick(cfg, y);
        return y;
    }
};

classic: Path,
pcm: Path,
studio: Pair = both(0),
pole: f32,
smooth: f32,
target: Profile = .studio,
weights: [3]f32 = .{ 1, 0, 0 },

pub fn init(rate: f32) Self {
    return .{
        .classic = Path.init(rate, 25600, 8800),
        .pcm = Path.init(rate, 33850, 12000),
        .pole = 1 - @exp(-std.math.tau * @min(12800, 0.36 * rate) / rate),
        .smooth = 1 - @exp(-1 / (0.004 * rate)),
    };
}
pub fn select(s: *Self, profile: Profile, first: bool) void {
    s.target = profile;
    if (first) {
        s.weights = @splat(0);
        s.weights[@backingInt(profile)] = 1;
    }
}
pub fn tick(s: *Self, x: Pair) Pair {
    const soft = x / @sqrt(both(1) + x * x * both(0.36));
    s.studio += (soft - s.studio) * both(s.pole);
    // Run the other two short paths through switches to keep the filters
    // warm. No click, allocation, or dependence on control block boundaries.
    const paths = [_]Pair{ s.studio, s.classic.tick(soft, .floating), s.pcm.tick(soft, .sar) };
    var y = both(0);
    for (&s.weights, paths, 0..) |*weight, sample, i| {
        const target: f32 = @floatFromInt(@intFromBool(i == @backingInt(s.target)));
        weight.* += s.smooth * (target - weight.*);
        if (@abs(weight.* - target) < 0.00005) weight.* = target;
        y += sample * both(weight.*);
    }
    return y;
}

test "Lattice converter floating thresholds have hysteresis and SAR matches bit decisions" {
    const t = std.testing;
    var w = Word{};
    _ = w.floating(0.46);
    try t.expectEqual(0, w.range);
    _ = w.floating(0.4);
    _ = w.floating(0.46);
    try t.expectEqual(1, w.range);
    _ = w.floating(-0.5);
    try t.expectEqual(0, w.range);
    try t.expectEqual(@as(f32, 1.0 / 32768.0), w.floating(1.0 / 32768.0));
    try t.expectEqual(4, w.range);
    for (0..65536) |i| {
        const x = (@as(f32, @floatFromInt(i)) - 32768 + (if (i % 2 == 0) @as(f32, 0.25) else 0.75)) / 32768;
        var code: u16 = 0;
        var bit: u16 = 0x8000;
        while (bit != 0) : (bit >>= 1) {
            if (@as(f32, @floatFromInt(code | bit)) / 32768 - 1 - 0.5 / 32768.0 <= x) code |= bit;
        }
        try t.expectEqual(@as(f32, @floatFromInt(code)) / 32768 - 1, Word.sar(x));
    }
    try t.expectEqual(@as(f32, 32767.0 / 32768.0), Word.sar(1.5));
    try t.expectEqual(@as(f32, -1), Word.sar(-1.5));
}

test "Lattice converter profiles suppress ultrasonic images, isolate channels and switch smoothly" {
    const t = std.testing;
    for ([_]Profile{ .floating, .sar }) |profile| {
        var s = init(96000);
        s.select(profile, true);
        for ([_]f32{ 500, 22000 }, 0..) |hz, j| {
            var energy: f64 = 0;
            for (0..9600) |i| {
                const y = s.tick(.{ 0.1 * @sin(@as(f32, @floatFromInt(i)) * (std.math.tau * hz / 96000)), 0 });
                try t.expectEqual(@as(f32, 0), y[1]);
                if (i >= 4800) energy += y[0] * y[0];
            }
            const rms = @sqrt(energy / 4800);
            if (j == 0) try t.expect(rms > 0.066 and rms < 0.073) else try t.expect(rms < 0.004);
        }
        s.select(.studio, false);
        _ = s.tick(both(0));
        try t.expect(s.weights[0] > 0 and s.weights[0] < 0.01);
    }
}
