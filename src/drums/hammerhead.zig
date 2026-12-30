//! Hammerhead and Cowbird: drums whose circuits have a network that rings when a pulse
//! knocks at it, or an oscillator that is dragged down.
//!
//! Hammerhead is three ways to a bass drum. "Struck" is a bridged-T network: nothing in
//! it oscillates, a pulse of a millisecond makes it ring, and while the pulse is there
//! the network is tuned higher. "Bent" is a triangle that waits at the top for a moment
//! before it falls, which is what one hears as the knock, then goes through diodes to
//! become nearly a sine. "Tight" falls along a squared straight line, so it reaches its
//! end and stays there, and can begin in the middle of its wave.
const std = @import("std");
const Control = @import("control.zig");
const math = @import("math.zig");
const noise = @import("tones.zig").noise;
const x = @import("strike.zig");
const Hammerhead = @This();

pub const Core = enum(i32) { struck, bent, tight };
pub const Parameters = struct {
    core: Core = .struck,
    pitch: f64 = 50,
    sweep: f64 = 1.6,
    fall: f64 = 0.06,
    hold: f64 = 0.0025,
    decay: f64 = 0.7,
    click: f64 = 0.35,
    drive: f64 = 0.25,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    x.choice("core", "CORE", &.{ "Struck", "Bent", "Tight" }),
    x.pitch(25, 200, 50),
    x.octaves("sweep", "SWEEP", 0, 500, 160),
    x.time("fall", "FALL MS", 5, 600, 60),
    .{ .field = "hold", .name = "HOLD MS", .max = 200, .initial = 25, .per = 10000, .digits = 1 },
    x.time("decay", "DECAY MS", 30, 4000, 700),
    x.percent("click", "CLICK", 35),
    x.percent("drive", "DRIVE", 25),
    x.level,
};
parameters: Parameters = .{},
rate: f64 = 48000,
tuned: f64 = 1,
tail: x.Tail = .{},
phase: f64 = 0,
ring: [2]f64 = @splat(0),
age: f64 = 0,
env: f64 = 0,
env_keep: f64 = 0,
drop: f64 = 0,
drop_keep: f64 = 0,
tick: f64 = 0,
tick_keep: f64 = 0,
hiss: x.Pole = .{},
steady: x.Pole = .{},
seed: u32 = 0x3b29,
velocity: f64 = 0,

pub fn prepare(s: *Hammerhead, rate: f64) void {
    s.rate = x.safeRate(rate);
    s.reset();
}
pub fn reset(s: *Hammerhead) void {
    s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
    s.tail.prepare(s.rate);
    s.shape();
}
pub fn setParameters(s: *Hammerhead, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
fn shape(s: *Hammerhead) void {
    s.env_keep = x.keep(s.parameters.decay, s.rate);
    s.drop_keep = x.keep(s.parameters.fall, s.rate);
    s.tick_keep = x.keep(0.009, s.rate);
}
/// Octaves away from the knob.
pub fn tune(s: *Hammerhead, by: f64) void {
    s.tuned = @exp2(std.math.clamp(by, -6, 6));
}
pub fn trigger(s: *Hammerhead, velocity: f64) void {
    const v = math.clamp01(velocity);
    if (v == 0) return;
    s.tail.hit();
    s.velocity = v;
    s.age = 0;
    s.env = 1;
    s.drop = 1;
    s.tick = 1;
    s.ring = @splat(0);
    s.steady = .{};
    // A part of the wave is skipped, so the first frame is a jump.
    s.phase = if (s.parameters.core == .tight) 0.25 * s.parameters.click else 0;
}
pub fn isActive(s: *const Hammerhead) bool {
    return s.env >= x.silence;
}
pub fn next(s: *Hammerhead) f64 {
    if (!s.isActive()) return 0;
    const p = &s.parameters;
    const seconds = s.age / s.rate;
    s.age += 1;
    const waits = seconds < p.hold;
    if (!waits) s.drop = x.fall(s.drop, s.drop_keep);
    const way = switch (p.core) {
        .struck, .bent => s.drop,
        .tight => blk: {
            const left = std.math.clamp(1 - (seconds - p.hold) / (1.6 * p.fall), 0, 1);
            break :blk left * left;
        },
    };
    // Harder hits begin higher.
    const hz = @min(0.3 * s.rate, p.pitch * s.tuned * @exp2(p.sweep * way * (0.55 + 0.45 * s.velocity)));
    const step = hz / s.rate;
    const white = noise(&s.seed);
    const sharp = s.hiss.high(white, x.Pole.amount(1800, s.rate));
    s.tick = x.fall(s.tick, s.tick_keep);
    var y: f64 = switch (p.core) {
        .struck => blk: {
            // The pulse, for a millisecond. The network turns as a pointer, whose length
            // is what still rings.
            const push: f64 = if (seconds < 0.001) 1 / (0.001 * s.rate) else 0;
            const c = math.cos(std.math.tau * step);
            const d = math.sin(std.math.tau * step);
            const re = s.ring[0] * c - s.ring[1] * d + push;
            s.ring[1] = s.ring[0] * d + s.ring[1] * c;
            s.ring[0] = re;
            // The pulse itself is heard through the network as well.
            break :blk 0.95 * s.ring[1] + 0.8 * p.click * (s.tick * s.tick * s.tick);
        },
        .bent => blk: {
            const t = x.triangle(x.turn(&s.phase, step));
            // Diodes round the tips, one side a little earlier.
            const bent = 1.2 * x.saturate(1.35 * t + 0.08) - 0.095;
            break :blk bent + p.click * s.tick * (0.9 * sharp + 0.35);
        },
        .tight => x.sine(x.turn(&s.phase, step)) + 0.5 * p.click * s.tick * s.tick * sharp,
    };
    y *= s.env;
    // An amplifier that has less room on one side. What that leaves standing goes away.
    const gain = 1 + 9 * p.drive * p.drive;
    const lean = 0.18 * p.drive;
    y = x.saturate(gain * (y + lean)) - x.saturate(gain * lean);
    y = s.steady.high(y, x.Pole.amount(8, s.rate));
    s.env *= s.env_keep;
    return s.tail.next(p.level * s.velocity * std.math.clamp((1.15 - 0.2 * p.drive) * y, -1, 1));
}

/// Three things in one shell: a bell of two pulses in one narrow band, a stick on the rim
/// of two networks that only ring for a moment, and the shell of a snare, whose two
/// lowest tones are not in tune with each other, with the wires below.
pub const Cowbird = struct {
    pub const Thing = enum(i32) { bell, rim, shell };
    pub const Settings = struct {
        thing: Thing = .bell,
        pitch: f64 = 0,
        spread: f64 = 1,
        decay: f64 = 1,
        color: f64 = 0.5,
        snap: f64 = 0.5,
        drive: f64 = 0.2,
        level: f64 = 0.8,
    };
    pub const Parameters = Settings;
    pub const controls = [_]Control{
        x.choice("thing", "SOUND", &.{ "Bell", "Rim", "Snare" }),
        .{ .field = "pitch", .name = "PITCH", .min = -240, .max = 240, .initial = 0, .per = 10, .digits = 1 },
        .{ .field = "spread", .name = "SPREAD", .min = 50, .max = 200, .initial = 100 },
        .{ .field = "decay", .name = "DECAY", .min = 10, .max = 400, .initial = 100, .log = true },
        x.percent("color", "COLOR", 50),
        x.percent("snap", "SNAP", 50),
        x.percent("drive", "DRIVE", 20),
        x.level,
    };
    /// The two tones, how long they ring, and how loud each is.
    const Pair = struct { hz: [2]f64, decay: [2]f64, amp: [2]f64 };
    fn pairOf(t: Thing) Pair {
        return switch (t) {
            .bell => .{ .hz = .{ 540, 800 }, .decay = .{ 0.4, 0.4 }, .amp = .{ 0.5, 0.5 } },
            .rim => .{ .hz = .{ 460, 1660 }, .decay = .{ 0.055, 0.035 }, .amp = .{ 0.55, 0.75 } },
            .shell => .{ .hz = .{ 185, 330 }, .decay = .{ 0.19, 0.11 }, .amp = .{ 0.7, 0.45 } },
        };
    }
    parameters: Settings = .{},
    rate: f64 = 48000,
    tuned: f64 = 1,
    tail: x.Tail = .{},
    steps: [2]f64 = @splat(0),
    keeps: [2]f64 = @splat(0),
    amps: [2]f64 = @splat(0),
    rings: [2]f64 = @splat(0),
    phases: [2]f64 = @splat(0),
    wires: f64 = 0,
    wires_keep: f64 = 0,
    knock: f64 = 0,
    knock_keep: f64 = 0,
    band: x.Poles = .{},
    set: x.Poles.Set = .{ .g = 0, .k = 1, .d = 1 },
    top: x.Pole = .{},
    top_at: f64 = 0,
    seed: u32 = 0x7713,
    velocity: f64 = 0,

    pub fn prepare(s: *Cowbird, rate: f64) void {
        s.rate = x.safeRate(rate);
        s.reset();
    }
    pub fn reset(s: *Cowbird) void {
        s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
        s.tail.prepare(s.rate);
        s.shape();
    }
    pub fn setParameters(s: *Cowbird, p: Settings) void {
        if (std.meta.eql(p, s.parameters)) return;
        s.parameters = p;
        s.shape();
    }
    pub fn tune(s: *Cowbird, by: f64) void {
        const to = @exp2(std.math.clamp(by, -6, 6));
        if (to == s.tuned) return;
        s.tuned = to;
        s.shape();
    }
    fn shape(s: *Cowbird) void {
        const p = &s.parameters;
        const own = pairOf(p.thing);
        const by = s.tuned * @exp2(p.pitch / 12);
        for (&s.steps, &s.keeps, &s.amps, own.hz, own.decay, own.amp, 0..) |*step, *k, *a, hz, decay, amp, i| {
            step.* = @min(0.4, hz * by * (if (i == 1) p.spread else 1) / s.rate);
            k.* = x.keep(decay * p.decay, s.rate);
            a.* = amp;
        }
        const wide = switch (p.thing) {
            // Between the overtones of both, where such a bell has its one band.
            .bell => 1200 * @exp2(2.3 * p.color) * by,
            .rim => 900 * @exp2(2 * p.color) * by,
            .shell => 1100 * @exp2(2.5 * p.color),
        };
        s.set = .at(@min(wide, 0.42 * s.rate), if (p.thing == .bell) 0.55 else 1.2, s.rate);
        s.top_at = x.Pole.amount(wide, s.rate);
        s.wires_keep = x.keep(0.24 * p.decay, s.rate);
        s.knock_keep = x.keep(if (p.thing == .bell) 0.03 else 0.004, s.rate);
    }
    pub fn trigger(s: *Cowbird, velocity: f64) void {
        const v = math.clamp01(velocity);
        if (v == 0) return;
        s.tail.hit();
        s.velocity = v;
        s.rings = @splat(1);
        s.phases = @splat(0);
        s.wires = 1;
        s.knock = 1;
        // What they still hold is in the tail.
        s.band = .{};
        s.top = .{};
    }
    pub fn isActive(s: *const Cowbird) bool {
        return @max(@max(s.rings[0], s.rings[1]), if (s.parameters.thing == .shell) s.wires else 0) >= x.silence;
    }
    pub fn next(s: *Cowbird) f64 {
        if (!s.isActive()) return 0;
        const p = &s.parameters;
        const white = noise(&s.seed);
        var y: f64 = 0;
        for (&s.phases, &s.rings, s.steps, s.keeps, s.amps) |*phase, *ring, step, k, amp| {
            const t = x.turn(phase, step);
            y += amp * ring.* * if (p.thing == .bell) x.square(t, step) else x.sine(t);
            ring.* *= k;
        }
        const knock = s.knock;
        s.knock = x.fall(s.knock, s.knock_keep);
        s.wires = x.fall(s.wires, s.wires_keep);
        y = switch (p.thing) {
            // Loud for some milliseconds, and then the tail.
            .bell => 1.5 * s.band.next(y, &s.set)[1] * (1 - 0.45 * p.snap + 1.6 * p.snap * knock),
            // The pulse is heard next to what it makes ring.
            .rim => y + p.snap * (s.band.next(knock * (0.6 + 0.8 * white), &s.set)[2] + 0.4 * knock),
            .shell => (1 - 0.5 * p.snap) * y + p.snap * (1.5 * s.wires * s.top.high(white, s.top_at) + 0.25 * knock),
        };
        const gain = 1 + 8 * p.drive * p.drive;
        return s.tail.next(p.level * s.velocity * x.saturate(gain * 1.3 * y));
    }
};
