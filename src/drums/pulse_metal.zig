//! Source for the low-resolution attack memory. The entire transient is
//! calculated at compile time from four inharmonic pulse trains and a noise
//! difference, with a different stick spectrum for each playing surface.
//! The tail comes from a live resonator bank, so it can outlast this memory.
const std = @import("std");
const x = @import("strike.zig");
const math = @import("math.zig");
const c = @import("pulse_common.zig");
const Control = @import("control.zig");

const frames = 2048;
const clock = 32000;
const Kind = enum { hat, cymbal };
const Hats = enum(i32) { closed, open, pedal };
const Plates = enum(i32) { ride, crash, bell };
const frequencies = [6][4]u32{
    .{ 5651, 7327, 9059, 11251 },
    .{ 4873, 6731, 8501, 10579 },
    .{ 3779, 4387, 5737, 8111 },
    .{ 2077, 3233, 4447, 7081 },
    .{ 2753, 4507, 7013, 9137 },
    .{ 1261, 1871, 3299, 5171 },
};
const prints = blk: {
    @setEvalBranchQuota(500000);
    var data: [6][frames]i8 = undefined;
    for (&data, frequencies, 0..) |*row, hz, kind| {
        var phase = [4]u32{ 0, 4033, 9531, 19211 };
        var seed: u32 = @intCast(0x91723 + 7837 * kind);
        var prev: i32 = 0;
        const clang: i32 = ([_]i32{ 12, 11, 8, 20, 8, 24 })[kind];
        for (row, 0..) |*f, i| {
            var metal: i32 = 0;
            for (&phase, hz) |*a, h| {
                a.* = (a.* + h) % clock;
                metal += if (a.* < clock / 2) @as(i32, 1) else -1;
            }
            seed = seed *% 1664525 +% 1013904223;
            const next: i32 = @intCast(seed >> 24);
            const transient = @divTrunc((next - prev) * (34 - clang), 55);
            prev = next;
            const distance: i32 = @intCast(frames - i);
            const y = @divTrunc((transient + metal * clang) * distance * distance, frames * frames);
            f.* = @intCast(@min(127, @max(-127, y)));
        }
    }
    break :blk data;
};

pub fn Steel(comptime kind: Kind) type {
    const Sound = if (kind == .hat) Hats else Plates;
    return struct {
        const Self = @This();
        pub const Params = struct {
            sound: Sound = @fromBackingInt(0),
            tune: f64 = 0,
            life: f64 = 1,
            bits: i32 = 6,
            stick: f64 = 0.64,
            wash: f64 = 0.55,
            color: f64 = 0.55,
            drive: f64 = 0.25,
            level: f64 = 0.8,
        };
        pub const knobs = [_]Control{
            x.choice("sound", "SOUND", if (kind == .hat) &.{ "Closed", "Open", "Pedal" } else &.{ "Ride", "Crash", "Bell" }),
            c.tune_knob,
            c.life_knob,
            .{ .field = "bits", .name = "BITS", .min = 4, .max = 8, .initial = 6, .per = 1 },
            x.percent("stick", "STICK", 64),
            x.percent("wash", "WASH", 55),
            x.percent("color", "COLOR", 55),
        };
        start: usize = 0,
        pos: f64 = 0,
        step: f64 = 0,
        grains: f64 = 0,
        dac: x.Pole = .{},
        low: f64 = 0,
        air: x.Poles = .{},
        hp: x.Poles.Set = undefined,
        modes: [4]c.Mode = @splat(.{}),
        hiss: c.Dust = .{},
        body: c.Env = .{},
        edge: c.Env = .{},
        power: f64 = 0,
        impulse: f64 = 0,

        pub fn configure(s: *Self, p: *const Params, rate: f64, tune: f64) void {
            const n: usize = @intCast(@backingInt(p.sound));
            s.start = (if (kind == .hat) @as(usize, 0) else 3) + n;
            const ratio = tune * @exp2(p.tune);
            const life = p.life * ([_]f64{ 0.16, 0.86, 0.084, 1.82, 1.33, 0.97 })[s.start];
            s.body.set(life, rate);
            s.edge.set(life * 0.64, rate);
            s.step = math.limit(0.028, 4, ratio * clock / rate);
            s.grains = math.fl((@as(u32, 1) << @intCast(p.bits - 1)) - 1);
            s.low = x.Pole.amount(8000 + 7800 * p.color, rate);
            const cutoff = if (kind == .hat) 2200 + 5000 * p.color else 500 + 1800 * p.color;
            s.hp = x.Poles.Set.at(@min(rate * 0.35, cutoff), 1.1, rate);
            for (&s.modes, frequencies[s.start], [_]f64{ 1, 0.8, 0.6, 0.41 }) |*m, f, k| m.set(math.fl(f) * ratio, life * k, rate);
        }
        pub fn hit(s: *Self, _: *const Params, velocity: f64) void {
            s.pos = 0;
            s.power = 0.35 + 0.65 * velocity;
            s.dac = .{};
            s.air = .{};
            s.edge.value = 1;
            s.body.value = 1;
            s.impulse = 1;
            for (&s.modes) |*m| {
                m.a = 0;
                m.b = 0;
            }
        }
        fn tap(s: *const Self, i: usize) f64 {
            if (i >= frames) return 0;
            return @round(math.fl(prints[s.start][i]) * (s.grains / 127)) / s.grains;
        }
        pub fn tick(s: *Self, p: *const Params) f64 {
            var sample: f64 = 0;
            if (s.pos < frames) {
                const i: usize = @intFromFloat(s.pos);
                sample = std.math.lerp(s.tap(i), s.tap(i + 1), s.pos - math.fl(i));
                s.pos += s.step;
            }
            const env = s.body.next();
            const hit_sample = s.dac.low(sample, s.low) * s.power * env;
            var metal: f64 = 0;
            for (&s.modes, [_]f64{ 1, 0.85, 0.55, 0.4 }) |*m, w| metal += w * m.next(s.impulse, 1);
            s.impulse = 0;
            const hiss = s.hiss.white();
            const wash = ([_]f64{ 1, 1.15, 0.8, 0.55, 1.5, 0.18 })[s.start];
            const air = s.air.next(hiss, &s.hp)[2] * (0.5 * env + 0.8 * s.edge.next());
            const ring = ([_]f64{ 0.08, 0.095, 0.06, 0.26, 0.10, 0.4 })[s.start];
            return 2.7 * p.stick * hit_sample + (1.25 - p.wash) * ring * metal + 1.75 * p.wash * wash * air;
        }
        pub fn active(s: *const Self) bool {
            return s.body.active();
        }
    };
}
