//! Two directly coupled transistor stages. The emitter bypass and battery
//! current each advance once per oversample, never once per Newton iteration.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Pair = d.Pair;
const Self = @This();

pub const info = d.Info{
    .name = "Fuzz702",
    .what = "Feedback fuzz",
    .words = "70s pedal twin transistor pair feedback fuzz emitter guitar cleanup germanium battery gate",
    .cv = "Fuzz",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Soft", "Hot", "Bright" }, 0),
        d.knob("FUZZ", 86),
        d.knob("GUITAR", 100),
        d.tenths("BATTERY V", 40, 96, 90),
        d.range("TEMP C", 5, 50, 24),
        d.tenths("LEVEL DB", -300, 60, -40),
    },
};

os: Four = .{},
panel: Four.Slide(10) = .{},
input: Pair = @splat(0),
base: Pair = @splat(0),
bypass: Pair = @splat(0),
load: Pair = @splat(0),
miller: Pair = @splat(0),
output: Pair = @splat(0),
rate: f32,
dc: f32,
fall: f32,
rise: f32,
attenuation: f32 = 0,
hp: f32 = 0,
feedback: f32 = 0,
first: f32 = 0,
second: f32 = 0,
supply: f32 = 9,
ratio: f32 = 0.5,
cut: f32 = 0,
cap: f32 = 0,
slow: f32 = 0,
fast: f32 = 0,
starve: f32 = 0,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{
        .rate = rate * 4,
        .dc = d.corner(1.0 / (std.math.tau * 500e3 * 10e-9), rate * 4),
        .fall = d.reach(18, rate * 4),
        .rise = d.reach(150, rate * 4),
    };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const pair = [_][3]f32{ .{ 80, 115, 6500 }, .{ 92, 153, 5100 }, .{ 65, 105, 9500 } };
    const q1, const q2, const roll = pair[p.pick("CORE")];
    const guitar = p.part("GUITAR");
    const src = 8000 + 250e3 * guitar * (1 - guitar);
    const zin = 12000 * 80 / q1;
    const vcc = p.get("BATTERY V");
    const leak = 0.045 * (@exp2((p.get("TEMP C") - 24) * 0.1) - 1);
    const bias = std.math.clamp(0.5 - leak - (9 - vcc) * 0.045, 0.16, 0.82);
    s.panel.set(.{
        p.part("FUZZ"),                                                p.gain("LEVEL DB"),                guitar * zin / (src + zin),
        d.corner(1.0 / (std.math.tau * (src + zin) * 2.2e-6), s.rate), 0.18 + 0.45 * src / (src + 100e3), q1 * (6.5 / 80.0),
        q2 / 115,                                                      vcc,                               bias,
        d.corner(roll, s.rate),
    }, c.rate);
}

fn step(s: *Self, x: Pair) Pair {
    const source = x * d.both(s.attenuation);
    s.input += d.both(s.hp) * (source - s.input);
    const ac = source - s.input;
    // Use a positive coordinate for inverted collector magnitude. In this
    // convention the emitter opposes the base. Solve with the cap history fixed.
    const follow = s.fast + s.slow * s.cap;
    const offset = ac - s.bypass * d.both(s.feedback * s.slow * (1 - s.cap));
    const slope = d.both(s.first * s.feedback * follow);
    var v = s.base;
    for (0..3) |_| {
        const h = d.tanh(offset * d.both(s.first) - slope * v);
        v -= (v - d.both(1.4) * h) / (d.both(1) + d.both(1.4) * slope * (d.both(1) - h * h));
    }
    s.base = v;
    s.bypass += d.both(s.cap) * (v - s.bypass);
    const demand = @abs(v) * d.both(0.15 + (9 - s.supply) * 0.06);
    const speed = @select(f32, demand > s.load, d.both(s.fall), d.both(s.rise));
    s.load += (demand - s.load) * speed;
    const rail = d.both(s.supply) - s.load;
    const working = v - d.both(s.slow) * s.bypass;
    const magnitude = working * working;
    const gate = (magnitude + d.both(1e-9)) / (magnitude + d.both(1e-9 + s.starve));
    const swing = gate * working * d.both(s.second);
    const head = @select(f32, swing >= d.both(0), d.both(1 - s.ratio), d.both(s.ratio)) * rail;
    const clipped = head * d.tanh(swing / head);
    s.miller += d.both(s.cut) * (clipped - s.miller);
    const tap = s.miller * d.both(3.8 * 470 / (8200.0 + 470.0));
    s.output += d.both(s.dc) * (tap - s.output);
    return d.tanh(tap - s.output);
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const amount, const level, s.attenuation, s.hp, s.feedback, s.first, const beta, s.supply, s.ratio, s.cut = s.panel.next();
    const fuzz = std.math.clamp(amount + cv, 0, 1);
    const taper = std.math.pow(f32, fuzz, 2.2);
    s.second = (3.2 + 42 * taper) * beta;
    s.cap = d.reach(20 * (1.04 - 0.88 * fuzz), s.rate);
    s.slow = 1 - 0.72 * taper;
    s.fast = 0.28 * (1 - taper);
    const gate = @max(0, 6.8 - s.supply) * 0.065;
    s.starve = gate * gate;
    return s.os.run(x, s, step) * d.both(level);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Fuzz702 source loading cleans up the two-stage feedback and weak batteries gate quiet notes" {
    var energy: [3]f32 = @splat(0);
    for (&energy, 0..) |*sum, mode| {
        var s = try init(std.testing.allocator, 48000);
        s.begin(.{ .v = &.{ 0, 95, if (mode == 0) 100 else 45, if (mode == 2) 54 else 90, 24, 0 } }, &.{ .rate = 48000 });
        for (0..4096) |i| {
            const y = s.tick(.{ 0.04 * @sin(@as(f32, @floatFromInt(i)) * 0.06), 0 }, @splat(0), 0);
            try std.testing.expect(y[1] == 0 and @abs(y[0]) < 1.2);
            if (i >= 1024) sum.* += y[0] * y[0];
        }
    }
    try std.testing.expect(energy[0] > 4 * energy[1] and energy[1] > 8 * energy[2]);
}
