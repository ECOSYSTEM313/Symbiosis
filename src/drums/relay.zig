//! Reduced circuit models. Each pad keeps its own charge, oscillator state
//! and noise stream. The trigger, output stage and CV convention are shared.
const std = @import("std");
const math = @import("math.zig");
const x = @import("strike.zig");
const Control = @import("control.zig");
const noise = @import("tones.zig").noise;
const mix = std.math.lerp;
const drive = x.percent("drive", "DRIVE", 25);
const accent = x.percent("accent", "ACCENT", 50);
const tuning = x.octaves("tune", "TUNE", -200, 200, 0);

pub const Kick = Voice(Bass);
pub const Snare = Voice(Wire);
pub const Clap = Voice(Hands);
pub const Metal = Voice(Brass);
pub const Skin = Voice(Shell);

/// Accent controls the influence of a 4 to 14 V trigger on the excitation.
/// Velocity also acts at the output so an arbitrarily light hit stays quiet.
fn Voice(comptime Circuit: type) type {
    return struct {
        const Self = @This();
        pub const Parameters = Circuit.Params;
        pub const controls = Circuit.knobs;
        parameters: Parameters = .{},
        rate: f64 = 48000,
        tuned: f64 = 1,
        circuit: Circuit = .{},
        tail: x.Tail = .{},
        velocity: f64 = 0,
        active: bool = false,

        pub fn prepare(s: *Self, rate: f64) void {
            s.rate = x.safeRate(rate);
            s.reset();
        }
        pub fn reset(s: *Self) void {
            s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
            s.tail.prepare(s.rate);
            s.shape();
        }
        fn shape(s: *Self) void {
            s.circuit.configure(&s.parameters, s.rate, s.tuned);
        }
        pub fn setParameters(s: *Self, p: Parameters) void {
            if (std.meta.eql(p, s.parameters)) return;
            s.parameters = p;
            s.shape();
        }
        pub fn tune(s: *Self, by: f64) void {
            s.tuned = @exp2(std.math.clamp(by, -6, 6));
            s.shape();
        }
        pub fn trigger(s: *Self, velocity: f64) void {
            if (!(velocity > 0)) return;
            s.velocity = @min(velocity, 1);
            s.tail.hit();
            s.active = true;
            const volts = 4 + 10 * mix(@as(f64, 1), s.velocity, s.parameters.accent);
            s.circuit.hit(&s.parameters, volts / 14);
        }
        pub fn isActive(s: *const Self) bool {
            return s.active;
        }
        pub fn next(s: *Self) f64 {
            if (!s.active) return 0;
            const p = &s.parameters;
            const raw = s.circuit.tick(p);
            const out = x.saturate(raw * (1.2 + 4 * p.drive));
            s.active = s.circuit.ringing();
            return s.tail.next(s.velocity * p.level * out);
        }
    };
}

/// Two energy coordinates of a damped resonator. Bilinear rotation with
/// prewarped tuning preserves radius through changes of pitch. Loss in the
/// feedback path is strictly dissipative, increasing with diode conduction.
const Bridge = struct {
    re: f64 = 0,
    im: f64 = 0,
    g: f64 = 0,
    keep: f64 = 0,
    loss: f64 = 0,

    fn configure(b: *Bridge, hz: f64, seconds: f64, rate: f64, conduction: f64) void {
        b.g = @tan(std.math.pi * std.math.clamp(hz / rate, 0.00001, 0.42));
        b.keep = x.keep(seconds, rate);
        b.loss = 45 * conduction / rate;
    }
    fn strike(b: *Bridge, amp: f64) void {
        b.re = amp;
        b.im = 0;
    }
    fn tick(b: *Bridge, bend: f64) f64 {
        const g = @min(b.g * bend, 4);
        const square = g * g;
        const excess = @max(0, @abs(b.im) - 0.45);
        const norm = b.keep / ((1 + square) * (1 + b.loss * excess * excess));
        const a = norm * (1 - square);
        const v = norm * 2 * g;
        const re = a * b.re - v * b.im;
        b.im = v * b.re + a * b.im;
        b.re = re;
        return b.im;
    }
    fn ringing(b: *const Bridge) bool {
        return b.re * b.re + b.im * b.im >= x.silence * x.silence;
    }
};

/// Switching out 47 k for the first few milliseconds raises the resonance.
/// Control of the bridge ratio is independent of final tuning.
fn bridgeHz(switched: bool) f64 {
    const r: f64 = 6800 + (if (switched) @as(f64, 0) else 47000);
    const effective: f64 = 1.0 / (1.0 / r + 1.0 / 1e6 + 1.0 / 470e3);
    return 1.0 / (std.math.tau * @sqrt(effective * 1e6 * 15e-9 * 15e-9));
}

const Bass = struct {
    const Params = struct {
        pitch: f64 = 50,
        decay: f64 = 1.02,
        sweep: f64 = 0.85,
        switch_time: f64 = 0.004,
        knock: f64 = 0.32,
        tone: f64 = 3500,
        loss: f64 = 0.24,
        accent: f64 = 0.5,
        drive: f64 = 0.25,
        level: f64 = 0.8,
    };
    const knobs = [_]Control{
        x.pitch(22, 175, 50),
        x.time("decay", "DECAY MS", 80, 4000, 1020),
        x.percent("sweep", "SWEEP", 85),
        x.time("switch_time", "SWITCH MS", 1, 35, 4),
        x.percent("knock", "KNOCK", 32),
        .{ .field = "tone", .name = "TONE HZ", .min = 220, .max = 9800, .initial = 3500, .per = 1, .log = true },
        x.percent("loss", "LOSS", 24),
        accent,
        drive,
        x.level,
    };
    body: Bridge = .{},
    low: x.Pole = .{},
    tone_a: f64 = 0,
    pulse: f64 = 0,
    pulse_a: f64 = 0,
    voltage: f64 = 0,
    hold: usize = 0,
    left: usize = 0,

    fn configure(s: *Bass, p: *const Params, rate: f64, tuned: f64) void {
        s.body.configure(p.pitch * tuned, p.decay, rate, p.loss);
        s.hold = @intFromFloat(@round(p.switch_time * rate));
        s.tone_a = x.Pole.amount(p.tone, rate);
        s.pulse_a = x.keep(0.003, rate);
    }
    fn hit(s: *Bass, _: *const Params, voltage: f64) void {
        s.left = s.hold;
        s.voltage = voltage;
        s.body.strike(voltage);
        s.pulse = voltage;
        s.low = .{};
    }
    fn tick(s: *Bass, p: *const Params) f64 {
        const ratio = comptime bridgeHz(true) / bridgeHz(false);
        const bend = if (s.left > 0) 1 + (ratio - 1) * p.sweep * s.voltage else 1;
        const wet = s.body.tick(bend);
        if (s.left > 0) {
            s.left -= 1;
            // The coupling capacitor injects a second, smaller impulse when
            // the switch opens. Keep the charge already in the bridge.
            if (s.left == 0) s.body.re += 0.23 * s.voltage * p.sweep;
        }
        const edge = p.knock * s.pulse;
        s.pulse = x.fall(s.pulse, s.pulse_a);
        return s.low.low(wet + edge, s.tone_a);
    }
    fn ringing(s: *const Bass) bool {
        return s.left != 0 or s.body.ringing() or @abs(s.low.at) > x.silence;
    }
};

const Wire = struct {
    const Params = struct {
        pitch: f64 = 180,
        upper: f64 = 330,
        decay: f64 = 0.18,
        tension: f64 = 0.38,
        snap: f64 = 0.57,
        rattle: f64 = 0.25,
        color: f64 = 0.6,
        accent: f64 = 0.5,
        drive: f64 = 0.25,
        level: f64 = 0.8,
    };
    const knobs = [_]Control{
        x.pitch(80, 440, 180),
        .{ .field = "upper", .name = "UPPER HZ", .min = 130, .max = 920, .initial = 330, .per = 1, .log = true },
        x.time("decay", "DECAY MS", 25, 850, 180),
        x.percent("tension", "UPPER", 38),
        x.percent("snap", "SNAP", 57),
        x.time("rattle", "WIRE MS", 25, 1200, 250),
        x.percent("color", "COLOR", 60),
        accent,
        drive,
        x.level,
    };
    body: Bridge = .{},
    upper: Bridge = .{},
    low: x.Pole = .{},
    high: x.Pole = .{},
    low_a: f64 = 0,
    high_a: f64 = 0,
    env: f64 = 0,
    keep: f64 = 0,
    seed: u32 = 0x458bc2,

    fn configure(s: *Wire, p: *const Params, rate: f64, tuned: f64) void {
        s.body.configure(p.pitch * tuned, p.decay, rate, 0.1);
        s.upper.configure(p.upper * tuned, p.decay * 11 / 18, rate, 0.15);
        s.high_a = x.Pole.amount(250 + p.color * 750, rate);
        s.low_a = x.Pole.amount(2000 + p.color * 10000, rate);
        s.keep = x.keep(p.rattle, rate);
    }
    fn hit(s: *Wire, _: *const Params, voltage: f64) void {
        s.body.strike(voltage);
        s.upper.strike(voltage);
        s.env = voltage * voltage;
    }
    fn tick(s: *Wire, p: *const Params) f64 {
        const tone = mix(s.body.tick(1), s.upper.tick(1), p.tension);
        const wire = s.low.low(s.high.high(noise(&s.seed), s.high_a), s.low_a);
        const env = s.env;
        s.env = x.fall(s.env, s.keep);
        return mix(tone, 2.4 * wire * env, p.snap);
    }
    fn ringing(s: *const Wire) bool {
        return s.env > x.silence or s.body.ringing() or s.upper.ringing();
    }
};

const Hands = struct {
    const Sound = enum(i32) { clap, maraca };
    const Params = struct {
        sound: Sound = .clap,
        bursts: i32 = 4,
        spacing: f64 = 0.011,
        width: f64 = 0.021,
        tail: f64 = 0.18,
        room: f64 = 0.47,
        color: f64 = 0.5,
        accent: f64 = 0.5,
        drive: f64 = 0.25,
        level: f64 = 0.8,
    };
    const knobs = [_]Control{
        x.choice("sound", "SOUND", &.{ "Clap", "Maraca" }),
        .{ .field = "bursts", .name = "BURSTS", .min = 2, .max = 8, .initial = 4, .per = 1 },
        x.time("spacing", "SPACE MS", 3, 28, 11),
        x.time("width", "BURST MS", 6, 65, 21),
        x.time("tail", "TAIL MS", 45, 900, 180),
        x.percent("room", "ROOM", 47),
        x.percent("color", "COLOR", 50),
        accent,
        drive,
        x.level,
    };
    burst: x.Poles = .{},
    room: x.Poles = .{},
    front: x.Poles.Set = undefined,
    back: x.Poles.Set = undefined,
    seed: u32 = 0x23d04f,
    remaining: i32 = 0,
    until: usize = 0,
    spacing: usize = 0,
    fast: f64 = 0,
    slow: f64 = 0,
    tick_a: f64 = 0,
    cloud_a: f64 = 0,
    charge: f64 = 0,
    rise: f64 = 0,
    rise_a: f64 = 0,

    fn configure(s: *Hands, p: *const Params, rate: f64, tuned: f64) void {
        const shaker = p.sound == .maraca;
        const hz = (700 + 2600 * p.color) * tuned;
        s.front = x.Poles.Set.at(if (shaker) 2.5 * hz else hz, 0.95, rate);
        s.back = x.Poles.Set.at(if (shaker) 3.8 * hz else hz * 0.67, 0.53, rate);
        s.spacing = @intFromFloat(@round(p.spacing * rate));
        s.tick_a = x.keep(if (shaker) 3 * p.width else p.width, rate);
        s.cloud_a = x.keep(p.tail, rate);
        s.rise_a = x.keep(0.007, rate);
    }
    fn hit(s: *Hands, p: *const Params, voltage: f64) void {
        s.remaining = if (p.sound == .maraca) 1 else p.bursts;
        s.until = 0;
        s.charge = voltage;
        s.fast = 0;
        s.slow = 0;
        s.rise = if (p.sound == .maraca) 1 else 0;
    }
    fn tick(s: *Hands, p: *const Params) f64 {
        if (s.remaining > 0 and s.until == 0) {
            s.remaining -= 1;
            s.until = s.spacing;
            s.fast = s.charge;
            s.charge *= 0.955;
            if (s.remaining == 0) s.slow = s.charge;
        }
        if (s.until > 0) s.until -= 1;
        const hiss: f64 = noise(&s.seed);
        const hand = s.burst.next(hiss, &s.front)[1] * s.fast;
        const cloud = s.room.next(hiss, &s.back)[1] * s.slow;
        const y = (hand + p.room * cloud) * (1 - s.rise);
        s.fast = x.fall(s.fast, s.tick_a);
        s.slow = x.fall(s.slow, s.cloud_a);
        s.rise = x.fall(s.rise, s.rise_a);
        return 2.5 * y;
    }
    fn ringing(s: *const Hands) bool {
        return s.remaining > 0 or @max(s.fast, s.slow) > x.silence;
    }
};

/// Six rectangular oscillators, continuously phased across strikes. The
/// bell taps just the 800 and 540 Hz pair. Band shaping and the first
/// saturation run at twice the host rate, before the half-band filter.
const Brass = struct {
    const Sound = enum(i32) { closed, open, crash, bell };
    const Params = struct {
        sound: Sound = .closed,
        tune: f64 = 0,
        decay: f64 = 0.45,
        spread: f64 = 0.5,
        body: f64 = 0.4,
        shine: f64 = 0.55,
        grit: f64 = 0.3,
        accent: f64 = 0.5,
        drive: f64 = 0.25,
        level: f64 = 0.8,
    };
    const knobs = [_]Control{
        x.choice("sound", "SOUND", &.{ "Closed", "Open", "Crash", "Bell" }), tuning,
        x.time("decay", "DECAY MS", 60, 1900, 450),                          x.percent("spread", "SPREAD", 50),
        x.percent("body", "BODY", 40),                                       x.percent("shine", "SHINE", 55),
        x.percent("grit", "GRIT", 30),                                       accent,
        drive,                                                               x.level,
    };
    phases: [6]f64 = .{ 0.03, 0.23, 0.67, 0.88, 0.16, 0.37 },
    steps: [6]f64 = undefined,
    bands: [3]x.Poles = @splat(.{}),
    sets: [3]x.Poles.Set = undefined,
    hp: x.Pole = .{},
    hp_a: f64 = 0,
    halve: x.Halve = .{},
    env: [3]f64 = @splat(0),
    keep: [3]f64 = undefined,

    fn configure(s: *Brass, p: *const Params, rate: f64, tuned: f64) void {
        const ratio = tuned * @exp2(p.tune);
        const fast = 2 * rate;
        for ([_]f64{ 205.3, 369.6, 304.4, 522.7, 800, 540 }, &s.steps, 0..) |hz, *step, i| {
            const stretch = 1 + (p.spread - 0.5) * (math.fl(i) - 2.5) * 0.21;
            step.* = @min(0.22, hz * ratio * stretch / fast);
        }
        const tones: [3]f64 = switch (p.sound) {
            .bell => .{ 710, 2640, 4700 },
            .crash => .{ 3500, 7100, 10000 },
            .closed, .open => .{ 4800, 7100, 11200 },
        };
        const times: [3]f64 = switch (p.sound) {
            .closed => .{ 0.09, 0.145, 0.06 },
            .open => .{ 0.84, 1, 0.53 },
            .crash => .{ 3.6, 3, 1.05 },
            .bell => .{ 0.78, 0.1, 0.052 },
        };
        for (&s.sets, &s.keep, tones, times, [_]f64{ 0.56, 0.66, 1.25 }) |*band, *keep, hz, time, k| {
            band.* = x.Poles.Set.at(@min(0.43 * rate, hz * @sqrt(ratio)), k, fast);
            keep.* = x.keep(p.decay * time, rate);
        }
        s.hp_a = x.Pole.amount(@min(0.29 * rate, 5000 * @sqrt(ratio)), fast);
    }
    fn hit(s: *Brass, _: *const Params, voltage: f64) void {
        s.env = .{ voltage, voltage, voltage * voltage };
    }
    fn sample(s: *Brass, p: *const Params) f64 {
        var sum: f64 = 0;
        const bell = p.sound == .bell;
        for (&s.phases, s.steps, 0..) |*phase, step, i| {
            const q = x.turn(phase, step);
            if (!bell or i >= 4) sum += x.square(q, step);
        }
        const source = x.saturate(sum * (0.35 + 1.5 * p.grit));
        const input = if (p.sound == .closed or p.sound == .open) s.hp.high(source, s.hp_a) else source;
        var tap: [3]f64 = undefined;
        for (&tap, &s.bands, &s.sets, s.env) |*out, *f, *set, gain| out.* = gain * f.next(input, set)[1];
        return (if (bell) @as(f64, 1.9) else 4.6) * (p.body * tap[0] + 0.65 * tap[1] + p.shine * tap[2]);
    }
    fn tick(s: *Brass, p: *const Params) f64 {
        const first = s.sample(p);
        const second = s.sample(p);
        for (&s.env, s.keep) |*e, k| e.* = x.fall(e.*, k);
        return s.halve.next(first, second);
    }
    fn ringing(s: *const Brass) bool {
        return @max(s.env[0], s.env[1], s.env[2]) > x.silence;
    }
};

const Shell = struct {
    const Sound = enum(i32) { low, mid, high, low_conga, mid_conga, high_conga, rim, clave };
    const Params = struct {
        sound: Sound = .low,
        tune: f64 = 0,
        life: f64 = 1,
        bend: f64 = 0.5,
        stick: f64 = 0.5,
        skin: f64 = 0.36,
        loss: f64 = 0.35,
        accent: f64 = 0.5,
        drive: f64 = 0.25,
        level: f64 = 0.8,
    };
    const knobs = [_]Control{
        x.choice("sound", "SOUND", &.{ "Low tom", "Mid tom", "High tom", "Low conga", "Mid conga", "High conga", "Rim", "Clave" }),
        tuning,
        .{ .field = "life", .name = "LIFE %", .min = 10, .max = 350, .initial = 100, .log = true },
        x.percent("bend", "BEND", 50),
        x.percent("stick", "STICK", 50),
        x.percent("skin", "SHELL", 36),
        x.percent("loss", "LOSS", 35),
        accent,
        drive,
        x.level,
    };
    modes: [3]Bridge = @splat(.{}),
    gain: [3]f64 = undefined,
    air: x.Pole = .{},
    high: x.Pole = .{},
    air_a: f64 = 0,
    high_a: f64 = 0,
    tick_a: f64 = 0,
    pitch_a: f64 = 0,
    drop: f64 = 0,
    tick_gain: f64 = 0,
    seed: u32 = 0x70daff,
    stick: f64 = 0,
    bend: f64 = 0,

    fn configure(s: *Shell, p: *const Params, rate: f64, tuned: f64) void {
        const n: usize = @intCast(@backingInt(p.sound));
        const root = ([_]f64{ 75, 110, 165, 165, 230, 330, 480, 2500 })[n];
        const decay = ([_]f64{ 0.55, 0.4, 0.3, 0.22, 0.18, 0.13, 0.025, 0.09 })[n];
        const freq: [3]f64 = switch (p.sound) {
            .rim => .{ 480, 1650, 3100 },
            .clave => .{ 2500, 5000, 7000 },
            else => .{ root, root * 1.593, root * 2.139 },
        };
        const duration: [3]f64 = switch (p.sound) {
            .rim => .{ 0.025, 0.045, 0.018 },
            .clave => .{ 0.09, 0.025, 0.012 },
            else => .{ decay, 0.43 * decay, 0.17 * decay },
        };
        const ratio = tuned * @exp2(p.tune);
        for (&s.modes, freq, duration) |*m, hz, time| m.configure(hz * ratio, time * p.life, rate, p.loss);
        s.gain = switch (p.sound) {
            .rim => .{ 0.77, 1.32 * p.skin, 0.91 * p.skin },
            .clave => .{ 1, 0.33 * p.skin, 0.11 * p.skin },
            else => .{ 1, 0.67 * p.skin, 0.41 * p.skin },
        };
        s.tick_a = x.keep(if (n < 3) 0.12 else 0.018, rate);
        s.pitch_a = x.keep(0.2 * decay, rate);
        s.bend = 2 * p.bend * ([_]f64{ 0.35, 0.3, 0.25, 0.15, 0.12, 0.10, 0.03, 0.01 })[n];
        s.tick_gain = 2 * p.stick * ([_]f64{ 0.08, 0.06, 0.04, 0.02, 0.02, 0.02, 0.33, 0.05 })[n];
        s.air_a = x.Pole.amount(22 * root * ratio, rate);
        s.high_a = x.Pole.amount(4 * root * ratio, rate);
    }
    fn hit(s: *Shell, _: *const Params, voltage: f64) void {
        s.stick = voltage;
        s.drop = voltage * voltage;
        for (&s.modes) |*m| m.strike(voltage);
    }
    fn tick(s: *Shell, _: *const Params) f64 {
        const air = s.air.low(s.high.high(noise(&s.seed), s.high_a), s.air_a);
        var y = air * s.stick * s.tick_gain;
        const bend = 1 + s.bend * s.drop;
        for (&s.modes, s.gain) |*m, gain| y += gain * m.tick(bend);
        s.drop = x.fall(s.drop, s.pitch_a);
        s.stick = x.fall(s.stick, s.tick_a);
        return y;
    }
    fn ringing(s: *const Shell) bool {
        for (&s.modes) |*m| if (m.ringing()) return true;
        return s.stick > x.silence;
    }
};

test "the switched bridge tracks its network and returns to a tuned, damped pole pair" {
    try std.testing.expectApproxEqAbs(@as(f64, 49.5), bridgeHz(false), 0.3);
    try std.testing.expect(bridgeHz(true) > 2.5 * bridgeHz(false));
    for ([_]f64{ 8000, 44100, 96000 }) |rate| {
        var b: Bridge = .{};
        b.configure(50, 1, rate, 0);
        b.strike(1);
        for (0..@intFromFloat(rate)) |_| _ = b.tick(1);
        try std.testing.expectApproxEqAbs(@as(f64, 0.001), b.re, 1e-10);
        try std.testing.expectApproxEqAbs(@as(f64, 0), b.im, 1e-10);
    }
    var kick: Kick = .{};
    kick.prepare(48000);
    kick.trigger(1);
    for (0..192) |_| _ = kick.next();
    try std.testing.expectEqual(0, kick.circuit.left);
    const held = kick.circuit.body.re;
    const before = kick.circuit.body.g;
    kick.tune(1);
    try std.testing.expectApproxEqAbs(2 * before, kick.circuit.body.g, 1e-6);
    try std.testing.expectEqual(held, kick.circuit.body.re);
}

test "hand circuit spaces its impulses in real time and starts the room on the last" {
    var s: Clap = .{};
    s.prepare(48000);
    s.trigger(1);
    for (0..3) |n| {
        for (0..528) |_| _ = s.next();
        try std.testing.expectEqual(@as(i32, @intCast(3 - n)), s.circuit.remaining);
        try std.testing.expectEqual(0, s.circuit.slow);
    }
    _ = s.next();
    try std.testing.expectEqual(0, s.circuit.remaining);
    try std.testing.expect(s.circuit.slow > 0);
}

test "the metal bank keeps oscillator phase while changing its decay and switching to the bell" {
    var s: Metal = .{};
    s.prepare(48000);
    s.trigger(1);
    for (0..1200) |_| _ = s.next();
    const phases = s.circuit.phases;
    const closed = s.circuit.keep[1];
    s.setParameters(.{ .sound = .open });
    s.trigger(1);
    try std.testing.expect(s.circuit.keep[1] > closed);
    try std.testing.expectEqual(phases, s.circuit.phases);
    s.setParameters(.{ .sound = .bell });
    try std.testing.expectEqual(phases, s.circuit.phases);
    try std.testing.expectApproxEqAbs(@as(f64, 800), s.circuit.steps[4] * 96000, 1e-8);
    try std.testing.expectApproxEqAbs(@as(f64, 540), s.circuit.steps[5] * 96000, 1e-8);
}
