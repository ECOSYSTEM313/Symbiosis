//! Modern hybrid percussion and earlier rhythm circuits. All sounds, including
//! the short quantised metal attacks, originate in the oscillators here.
const std = @import("std");
const x = @import("strike.zig");
const Control = @import("control.zig");
const math = @import("math.zig");
const c = @import("pulse_common.zig");
const metals = @import("pulse_metal.zig");
const machines = @import("pulse_vintage.zig");
const mix = std.math.lerp;

pub const Kick = c.Voice(Drum(.kick));
pub const Snare = c.Voice(Drum(.snare));
pub const Toms = c.Voice(Drum(.tom));
pub const Clap = c.Voice(Hands);
pub const Hat = c.Voice(metals.Steel(.hat));
pub const Cymbal = c.Voice(metals.Steel(.cymbal));
pub const Compact = c.Voice(machines.Machine(.compact, null));
pub const Box = c.Voice(machines.Machine(.box, null));
pub const Valve = c.Voice(machines.Machine(.valve, null));
pub const Lab = c.Voice(@import("pulse_lab.zig"));

pub fn Vintage(comptime family: machines.Series, comptime hit: machines.Instrument(family)) type {
    return c.Voice(machines.Machine(family, hit));
}

const Head = enum { kick, snare, tom };
const Size = enum(i32) { low, middle, high };

/// The pitched cores use reset triangle VCOs and nonlinear rounding, rather
/// than exciting the passive resonators used in the earlier machines.
fn Drum(comptime head: Head) type {
    const pitch: i32 = if (head == .kick) 52 else 180;
    const lifetime: i32 = switch (head) {
        .kick => 670,
        .snare => 190,
        .tom => 480,
    };
    const amount: i32 = switch (head) {
        .kick => 240,
        .snare => 27,
        .tom => 60,
    };
    const drop: i32 = switch (head) {
        .kick => 86,
        .snare => 44,
        .tom => 136,
    };
    const stick: i32 = switch (head) {
        .kick => 34,
        .snare => 64,
        .tom => 28,
    };
    return struct {
        const Self = @This();
        pub const Params = struct {
            sound: Size = .low,
            pitch: f64 = pitch,
            tune: f64 = 0,
            decay: f64 = math.fl(lifetime) / 1000,
            sweep: f64 = math.fl(amount) / 100,
            fall: f64 = math.fl(drop) / 1000,
            shape: f64 = 0.54,
            stick: f64 = math.fl(stick) / 100,
            tone: f64 = 0.58,
            drive: f64 = 0.25,
            level: f64 = 0.8,
        };
        pub const knobs = (if (head == .tom)
            [_]Control{ x.choice("sound", "SOUND", &.{ "Low", "Mid", "High" }), c.tune_knob }
        else
            [_]Control{x.pitch(if (head == .kick) 22 else 80, if (head == .kick) 190 else 420, pitch)}) ++ [_]Control{
            x.time("decay", "DECAY MS", 32, 2400, lifetime),
            x.octaves("sweep", "SWEEP", 0, 420, amount),
            x.time("fall", "FALL MS", 5, 420, drop),
            x.percent("shape", if (head == .snare) "UPPER" else "SHAPE", 54),
            x.percent("stick", if (head == .snare) "WIRES" else "ATTACK", stick),
            x.percent("tone", "COLOR", 58),
        };
        phase: f64 = 0,
        second: f64 = 0,
        step: f64 = 0,
        strength: f64 = 0,
        body: c.Env = .{},
        bend: c.Env = .{},
        click: c.Env = .{},
        hiss: c.Env = .{},
        high: x.Pole = .{},
        low: x.Pole = .{},
        high_a: f64 = 0,
        low_a: f64 = 0,
        smooth: x.Halve = .{},
        dust: c.Dust = .{},

        pub fn configure(s: *Self, p: *const Params, rate: f64, ratio: f64) void {
            const root = if (head == .tom) ([_]f64{ 99, 139, 194 })[@intCast(@backingInt(p.sound))] * @exp2(p.tune) else p.pitch;
            s.step = root * ratio / (2 * rate);
            const life = if (head == .tom) p.decay * @sqrt(99 / root) else p.decay;
            s.body.set(life, rate);
            s.bend.set(p.fall, rate * 2);
            s.click.set(0.007, rate);
            s.hiss.set(switch (head) {
                .kick => 0.019,
                .snare => 1.36 * life,
                .tom => 0.38 * life,
            }, rate);
            s.high_a = x.Pole.amount(450 + 2050 * p.tone, rate);
            s.low_a = x.Pole.amount(1700 + 11300 * p.tone, rate);
        }
        pub fn hit(s: *Self, _: *const Params, velocity: f64) void {
            s.phase = 0;
            s.second = 0;
            s.strength = 0.5 + 0.5 * velocity;
            s.body.value = 1;
            s.bend.value = 1;
            s.click.value = 1;
            s.hiss.value = 1;
            s.smooth = .{};
            s.high = .{};
            s.low = .{};
        }
        fn oscillator(s: *Self, p: *const Params) f64 {
            const dt = @min(0.214, s.step * @exp2(p.sweep * s.bend.next() * s.strength));
            const t = x.turn(&s.phase, dt);
            const triangle = x.triangle(t);
            const main = x.saturate(triangle * (if (head == .snare) @as(f64, 1.85) else 1.2 + 2.2 * p.shape));
            if (head == .kick) return main;
            const step = @min(0.22, dt * (if (head == .snare) @as(f64, 1.83) else 1.596));
            const q = x.turn(&s.second, step);
            if (head == .snare) return mix(main, x.saturate(2 * x.triangle(q)), p.shape * 0.8);
            return main + 0.32 * p.shape * x.sine(q) * s.body.value;
        }
        pub fn tick(s: *Self, p: *const Params) f64 {
            const first = s.oscillator(p);
            const second = s.oscillator(p);
            const tone = s.smooth.next(first, second) * s.body.next();
            const edge = s.click.next();
            const w = s.dust.white();
            const high = s.high.high(w, s.high_a);
            const air = s.hiss.next();
            const y = switch (head) {
                .kick => tone + p.stick * s.strength * (0.8 * edge + high * air),
                .snare => tone * (1 - 0.64 * p.stick) + p.stick * s.strength * (2.4 * high * air + 0.52 * edge * w),
                .tom => tone + p.stick * s.strength * (w * air + 0.7 * edge),
            };
            return s.low.low(y, s.low_a);
        }
        pub fn active(s: *const Self) bool {
            return s.body.active() or s.hiss.active() or @abs(s.low.at) > x.silence;
        }
    };
}

/// A clocked noise register, four staggered gates, and a second colour for
/// the reflected noise. The rim switch instead excites three damped modes.
const Hands = struct {
    const Sound = enum(i32) { clap, rim };
    pub const Params = struct {
        sound: Sound = .clap,
        tune: f64 = 0,
        space: f64 = 0.009,
        tail: f64 = 0.28,
        body: f64 = 0.56,
        color: f64 = 0.57,
        drive: f64 = 0.25,
        level: f64 = 0.8,
    };
    pub const knobs = [_]Control{
        x.choice("sound", "SOUND", &.{ "Clap", "Rim" }), c.tune_knob,
        x.time("space", "SPACE MS", 3, 24, 9),           x.time("tail", "TAIL MS", 48, 980, 280),
        x.percent("body", "BODY", 56),                   x.percent("color", "COLOR", 57),
    };
    modes: [3]c.Mode = @splat(.{}),
    band: [2]x.Poles = @splat(.{}),
    terms: [2]x.Poles.Set = undefined,
    burst: c.Env = .{},
    room: c.Env = .{},
    left: u8 = 0,
    gap: usize = 0,
    wait: usize = 0,
    lfsr: u32 = 0x1759,
    phase: f64 = 0,
    step: f64 = 0,
    amp: f64 = 0,
    pub fn configure(s: *Hands, p: *const Params, rate: f64, tuned: f64) void {
        const ratio = tuned * @exp2(p.tune);
        s.gap = @intFromFloat(@round(p.space * rate));
        // In rim mode SPACE sets the duration of the stick contact. Stop
        // tracking the tail once the slowest rim mode has died away.
        s.burst.set(if (p.sound == .rim) p.space * 1.8 else 0.017, rate);
        s.room.set(if (p.sound == .rim) p.tail * 0.18 else p.tail, rate);
        s.terms[0] = x.Poles.Set.at((800 + 1700 * p.color) * ratio, 0.73, rate);
        s.terms[1] = x.Poles.Set.at((420 + 1750 * p.color) * ratio, 0.41, rate);
        s.step = @min(1, (6000 + p.color * 18000) / rate);
        for (&s.modes, [_]f64{ 465, 1580, 2450 }, [_]f64{ 0.18, 0.13, 0.076 }) |*m, f, k| m.set(f * ratio, p.tail * k, rate);
    }
    pub fn hit(s: *Hands, p: *const Params, v: f64) void {
        s.amp = 0.68 + 0.32 * v;
        s.left = if (p.sound == .rim) 1 else 4;
        s.gap = @max(s.gap, 1);
        s.wait = 0;
        s.burst.value = 0;
        s.room.value = 0;
        s.band = @splat(.{});
        for (&s.modes) |*m| {
            m.a = 0;
            m.b = 0;
        }
    }
    pub fn tick(s: *Hands, p: *const Params) f64 {
        const edge = s.left > 0 and s.wait == 0;
        if (edge) {
            s.left -= 1;
            s.wait = s.gap;
            s.burst.value = s.amp;
            if (s.left == 0) s.room.value = 1;
        }
        if (s.wait != 0) s.wait -= 1;
        s.phase += s.step;
        if (s.phase >= 1) {
            s.phase -= 1;
            const bit = (s.lfsr ^ (s.lfsr >> 3)) & 1;
            s.lfsr = (s.lfsr >> 1) | (bit << 16);
        }
        const n = if (s.lfsr & 1 != 0) @as(f64, 1) else -1;
        const front = s.burst.next() * s.band[0].next(n, &s.terms[0])[1];
        const back = s.room.next() * s.band[1].next(n, &s.terms[1])[1];
        if (p.sound == .clap) return 1.8 * front + 1.6 * p.body * back;
        const poke: f64 = if (edge) s.amp else 0;
        var out = front * 0.4;
        for (&s.modes, [_]f64{ p.body, 0.65, p.color * 0.55 }) |*m, gain| out += gain * m.next(poke, 1);
        return out;
    }
    pub fn active(s: *const Hands) bool {
        if (s.left > 0 or s.burst.active()) return true;
        return s.room.active();
    }
};

test {
    _ = @import("pulse_tests.zig");
}
