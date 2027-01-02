//! High-gain pedal. Linked input gate, four nonlinear gain paths and resonant EQ.
//! The dry tap bypasses the gate. All nonlinear stages run at fourfold rate.
const std = @import("std");
const d = @import("../../../dsp.zig");
const Four = @import("../../70s/four.zig");
const junction = @import("../../70s/drive701.zig").junction;
const Pair = d.Pair;
const both = d.both;
const Self = @This();

pub const info = d.Info{
    .name = "Fang X",
    .what = "Metal drive",
    .words = "modern metal high gain distortion guitar gate tight scoop lead cold clipper dual silicon saw tone parametric",
    .cv = "Gain",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Saw", "Scoop", "Lead", "Tight" }, 1),
        d.choice("GATE", &.{ "Off", "Soft", "Fast" }, 2),
        d.choice("VOICE", &.{ "Open", "Cab", "Dark" }, 1),
        d.knob("GAIN", 74),
        d.knob("TIGHT", 60),
        d.range("THRESH DB", -90, -12, -38),
        d.curved("RELEASE MS", 10, 350, 45),
        d.range("LOW DB", -15, 15, 2),
        d.curved("MID HZ", 200, 5000, 850),
        d.range("MID DB", -15, 15, -4),
        d.range("HIGH DB", -15, 15, 3),
        d.knob("PRESENCE", 50),
        d.tenths("LEVEL DB", -300, 60, -55),
    },
};
const Core = enum(u8) { saw, scoop, lead, tight };

os: Four = .{},
panel: Four.Slide(5) = .{},
rate: f32,
attack: f32,
decay: f32,
grid_in: f32,
grid_out: f32,
couple: [4]f32,
dc: f32,
threshold: f32 = 0,
open: f32 = 1,
shut: f32 = 1,
gate: f32 = 0,
detector: f32 = 0,
latched: bool = false,
core: Core = .scoop,
gain: f32 = 0,
level: f32 = 1,
tight: f32 = 0,
roll: f32 = 0,
trim: f32 = 1,
input: Pair = @splat(0),
inter: [3]Pair = @splat(@splat(0)),
bias: [2]Pair = @splat(@splat(0)),
diodes: [2]f64 = @splat(0),
fizz: Pair = @splat(0),
out: Pair = @splat(0),
filters: [4]d.Svf = @splat(.{}),
setup: [4]d.Svf.Setup = @splat(.{}),

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    const hz = 4 * rate;
    return .{
        .rate = hz,
        .attack = d.reach(0.4, hz),
        .decay = d.reach(15, hz),
        .grid_in = d.reach(3, hz),
        .grid_out = d.reach(50, hz),
        .couple = .{ d.corner(160, hz), d.corner(140, hz), d.corner(90, hz), d.corner(720, hz) },
        .dc = d.corner(20, hz),
    };
}

pub fn begin(s: *Self, p: d.Reader(info.params), _: *const d.Clock) void {
    const mode = p.pick("CORE");
    const gate_mode = p.pick("GATE");
    s.threshold = if (gate_mode == 0) 0 else p.gain("THRESH DB");
    s.open = switch (gate_mode) {
        1 => d.reach(2.5, s.rate),
        2 => d.reach(0.5, s.rate),
        else => 1,
    };
    s.shut = d.reach(p.get("RELEASE MS"), s.rate);
    const core: Core = @fromBackingInt(@intCast(mode));
    if (core != s.core) {
        // Internal stages have different roles across circuits. Never reuse a
        // previous core's bias or coupling voltage as the new circuit's input.
        s.inter = @splat(@splat(0));
        s.bias = @splat(@splat(0));
        s.diodes = @splat(0);
        s.core = core;
    }
    const low: f32 = switch (core) {
        .saw => 105,
        .scoop => 100,
        .lead, .tight => 95,
    };
    const high: f32 = switch (core) {
        .saw => 1300,
        .scoop => 3800,
        .lead, .tight => 3200,
    };
    const saw = core == .saw;
    s.setup[0] = .init(.bell, low, if (saw) 1.35 else 0.9, p.get("LOW DB") + if (saw) @as(f32, 10) else 0, s.rate);
    s.setup[1] = .init(.bell, p.get("MID HZ"), if (core == .scoop) 1.4 else 0.95, p.get("MID DB"), s.rate);
    s.setup[2] = .init(.bell, high, if (saw) 1.6 else 0.85, p.get("HIGH DB") + if (saw) @as(f32, 12) else 0, s.rate);
    s.setup[3] = .init(.high_shelf, 4800, 0.7, (p.get("PRESENCE") - 50) * 0.18, s.rate);
    const cutoff: f32 = switch (core) {
        .saw => 140,
        .scoop => 220,
        .lead => 110,
        .tight => 320,
    };
    const trim: f32 = switch (core) {
        .saw => 0.35,
        .scoop => 0.76,
        .lead => 0.8,
        .tight => 0.76,
    };
    const roll: f32 = switch (p.pick("VOICE")) {
        0 => 11500,
        1 => 6800,
        else => 3600,
    };
    s.panel.set(.{ p.part("GAIN"), p.gain("LEVEL DB"), d.corner(cutoff + 340 * p.part("TIGHT"), s.rate), d.corner(roll, s.rate), trim }, s.rate * 0.25);
}

fn highpass(state: *Pair, x: Pair, k: f32) Pair {
    state.* += both(k) * (x - state.*);
    return x - state.*;
}

fn tube(s: *Self, n: usize, x: Pair, amount: f32) Pair {
    const bias = &s.bias[n];
    const charge = @max(both(0), x - bias.* - both(0.35)) * both(0.45);
    bias.* += (charge - bias.*) * @select(f32, charge > bias.*, both(s.grid_in), both(s.grid_out));
    const drive = (x - bias.*) * both(amount);
    const limit = @select(f32, drive >= both(0), both(1.15), both(0.9));
    return -limit * d.tanh(drive / limit);
}

fn offset(x: Pair, shift: f32) Pair {
    return d.tanh(x + both(shift)) - d.tanh(both(shift));
}

fn shape(s: *Self, x: Pair) Pair {
    const power = s.gain * s.gain;
    switch (s.core) {
        .saw => {
            const first = offset(x * both(8 + power * 95), 0.12);
            return offset(first * both(3.8), -0.08);
        },
        .scoop => {
            const first = d.tanh(x * both(10 + power * 120));
            const second = highpass(&s.inter[0], first, d.corner(180, s.rate));
            var out: Pair = undefined;
            inline for (&s.diodes, 0..) |*v, i| {
                v.* = junction(second[i] * 4.5, v.*, 2.52e-6, 0.045293, 0.045293);
                out[i] = @floatCast(1.5 * v.*);
            }
            return out;
        },
        .lead => {
            const first = s.tube(0, x, 2.8 + s.gain * 14);
            const second = s.tube(1, highpass(&s.inter[0], first, s.couple[0]), 4.5 + s.gain * 8);
            // The deliberately cold third stage clips one side well before the other.
            const cold = offset(highpass(&s.inter[1], second, s.couple[1]) * both(5.2), 0.55);
            return d.tanh(highpass(&s.inter[2], cold, s.couple[2]) * both(1.8));
        },
        .tight => {
            const edge = highpass(&s.inter[0], x, s.couple[3]);
            const boost = x * both(0.35) + edge * both(1.95);
            return d.tanh(offset(boost * both(7 + power * 85), 0.18) * both(2.4));
        },
    }
}

fn step(s: *Self, input: Pair) Pair {
    const loud = d.loudest(input);
    s.detector += (loud - s.detector) * if (loud > s.detector) s.attack else s.decay;
    if (s.detector >= s.threshold) {
        s.latched = true;
    } else if (s.detector < 0.55 * s.threshold) s.latched = false;
    const target: f32 = if (s.latched) 1 else 0;
    s.gate += (target - s.gate) * if (s.latched) s.open else s.shut;
    const x = highpass(&s.input, input * both(s.gate), s.tight);
    const raw = s.shape(x);
    s.fizz += both(s.roll) * (raw - s.fizz);
    var y = s.fizz;
    for (&s.filters, &s.setup) |*f, *coeff| y = f.tick(coeff, y);
    // A second gain cell below the threshold tames the noise magnification of
    // the gain stages. The envelope remains keyed from the unfuzzed input.
    const limited = d.tanh(y * both(s.level * s.trim * s.gate));
    return highpass(&s.out, limited, s.dc);
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const gain, s.level, s.tight, s.roll, s.trim = s.panel.next();
    s.gain = std.math.clamp(gain + cv, 0, 1);
    return s.os.run(x, s, step);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}
pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Fang X all four cores open on accents and close on hum" {
    for (0..4) |core| {
        var s = try init(std.testing.allocator, 48000);
        const p = d.Reader(info.params){ .v = &.{ @floatFromInt(core), 2, 1, 85, 60, -32, 25, 2, 850, -4, 3, 50, -55 } };
        s.begin(p, &.{ .rate = 48000 });
        var attack: f32 = 0;
        var tail: f32 = 0;
        for (0..18000) |i| {
            const t: f32 = @floatFromInt(i);
            const x = if (i < 3000) 0.45 * @sin(t * 0.023) else 0.003 * @sin(t * 0.00785);
            const y = s.tick(.{ x, 0 }, @splat(0), 0);
            try std.testing.expect(y[1] == 0 and @abs(y[0]) < 1.5);
            if (i > 512 and i < 3000) attack += y[0] * y[0];
            if (i > 16000) tail += y[0] * y[0];
        }
        try std.testing.expect(attack > 1 and tail < 0.001);
        try std.testing.expectEqual(@as(u32, 23), behind(p, 48000));
    }
}
