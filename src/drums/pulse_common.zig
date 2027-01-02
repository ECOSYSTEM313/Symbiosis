//! The drum rack provides the trigger and choke bus. One pad owns all its
//! oscillators and decays. No file I/O or allocation on strike.
const std = @import("std");
const x = @import("strike.zig");
const Control = @import("control.zig");
const noise = @import("tones.zig").noise;

pub const gain = [_]Control{ x.percent("drive", "DRIVE", 25), x.level };
pub const tune_knob = x.octaves("tune", "TUNE", -150, 150, 0);
pub const life_knob = Control{ .field = "life", .name = "LIFE %", .initial = 100, .min = 15, .max = 230, .log = true };

pub fn Voice(comptime Machine: type) type {
    return struct {
        const Self = @This();
        pub const Parameters = Machine.Params;
        pub const controls = Machine.knobs ++ gain;
        parameters: Parameters = .{},
        rate: f64 = 48000,
        tuned: f64 = 1,
        velocity: f64 = 0,
        circuit: Machine = .{},
        tail: x.Tail = .{},

        pub fn prepare(s: *Self, hz: f64) void {
            s.rate = x.safeRate(hz);
            s.reset();
        }
        pub fn reset(s: *Self) void {
            s.* = .{ .rate = s.rate, .tuned = s.tuned, .parameters = s.parameters };
            s.tail.prepare(s.rate);
            s.adjust();
        }
        fn adjust(s: *Self) void {
            s.circuit.configure(&s.parameters, s.rate, s.tuned);
        }
        pub fn setParameters(s: *Self, p: Parameters) void {
            if (std.meta.eql(p, s.parameters)) return;
            s.parameters = p;
            s.adjust();
        }
        pub fn tune(s: *Self, by: f64) void {
            s.tuned = @exp2(std.math.clamp(by, -6, 6));
            s.adjust();
        }
        pub fn trigger(s: *Self, v: f64) void {
            if (!(v > 0)) return;
            s.tail.hit();
            s.velocity = @min(v, 1);
            s.circuit.hit(&s.parameters, s.velocity);
        }
        pub fn isActive(s: *const Self) bool {
            return s.circuit.active();
        }
        pub fn next(s: *Self) f64 {
            if (!s.isActive()) return 0;
            const p = &s.parameters;
            const signal = s.circuit.tick(p);
            const gain_in = 1.15 + 4 * p.drive;
            return s.tail.next(s.velocity * p.level * x.saturate(signal * gain_in));
        }
    };
}

pub const Env = struct {
    value: f64 = 0,
    retain: f64 = 0,

    pub fn set(s: *Env, seconds: f64, rate: f64) void {
        s.retain = x.keep(seconds, rate);
    }
    pub fn next(s: *Env) f64 {
        const y = s.value;
        s.value = x.fall(y, s.retain);
        return y;
    }
    pub fn active(s: *const Env) bool {
        return s.value > x.silence;
    }
};

/// The trigger pulse at the pad input excites a pair of conjugate
/// poles. A varying stiffness rotates the same two charge coordinates, so
/// retuning neither erases them nor injects energy.
pub const Mode = struct {
    a: f64 = 0,
    b: f64 = 0,
    g: f64 = 0,
    keep: f64 = 0,

    pub fn set(s: *Mode, hz: f64, decay: f64, rate: f64) void {
        s.g = @tan(std.math.pi * std.math.clamp(hz / rate, 0.00001, 0.42));
        s.keep = x.keep(decay, rate);
    }
    pub fn next(s: *Mode, push: f64, stretch: f64) f64 {
        const g = @min(4, s.g * stretch);
        const h = s.keep / (1 + g * g);
        const re = h * (1 - g * g);
        const im = h * (2 * g);
        const a = s.a + push;
        s.a = re * a - im * s.b;
        s.b = im * a + re * s.b;
        return s.b;
    }
};

/// Deterministic noise. The three time scales stay in seconds at all rates.
pub const Dust = struct {
    seed: u32 = 0x3615ef1,
    state: [3]x.Pole = @splat(.{}),
    widths: [3]f64 = @splat(0),
    pub fn set(s: *Dust, rate: f64) void {
        for (&s.widths, [_]f64{ 80, 630, 5050 }) |*a, hz| a.* = x.Pole.amount(hz, rate);
    }
    pub fn white(s: *Dust) f64 {
        return noise(&s.seed);
    }
    pub fn pink(s: *Dust) f64 {
        const w = s.white();
        var y = w * 0.11;
        for (&s.state, s.widths, [_]f64{ 2.8, 0.95, 0.32 }) |*pole, a, weight| y += weight * pole.low(w, a);
        return y;
    }
};

/// PolyBLEP square waves with continuous phases for metal oscillators.
pub fn bank(comptime n: usize, phases: *[n]f64, steps: [n]f64) [n]f64 {
    var waves: [n]f64 = undefined;
    for (phases, steps, &waves) |*ph, step, *wave| wave.* = x.square(x.turn(ph, step), step);
    return waves;
}
