//! Two cascaded nonlinear feedback networks. In each network the two diodes,
//! feedback resistor and Miller capacitor see the same solved node voltage.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const junction = @import("drive701.zig").junction;
const Pair = d.Pair;
const Self = @This();

pub const info = d.Info{
    .name = "Fuzz703",
    .what = "Sustain fuzz",
    .words = "70s pedal feedback fuzz sustain mid scoop distortion guitar IC op amp miller capacitor diode tone stack",
    .cv = "Sustain",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Warm", "Hollow", "IC", "Deep" }, 0),
        d.knob("SUSTAIN", 72),
        d.knob("TONE", 50),
        d.knob("FLAT", 0),
        d.knob("MILLER", 50),
        d.tenths("LEVEL DB", -300, 60, -65),
    },
};

const Voicing = struct { inlet: f32, coupling: f32, low: f32, high: f32, rin: f32, pf: f32 };
const voices = [_]Voicing{
    .{ .inlet = 28, .coupling = 55, .low = 480, .high = 1350, .rin = 10000, .pf = 500 },
    .{ .inlet = 42, .coupling = 75, .low = 410, .high = 1750, .rin = 10000, .pf = 470 },
    .{ .inlet = 52, .coupling = 95, .low = 440, .high = 1580, .rin = 4700, .pf = 330 },
    .{ .inlet = 20, .coupling = 38, .low = 440, .high = 1480, .rin = 10000, .pf = 560 },
};

const Branch = struct {
    v: f64 = 0,
    current: f64 = 0,

    fn solve(b: *Branch, input: f64, gin: f64, gc: f64) f64 {
        // Trapezoidal companion. Keeping voltage and current separately lets
        // a change of capacitor rebuild the history source without a reset.
        const history = gc * b.v + b.current;
        const conductance = gc + 1.0 / 470e3;
        const target = (history - input * gin) / conductance;
        const nvt = 1.752 * 0.025852;
        const solved = junction(target, b.v, 2.52e-9 / conductance, nvt, nvt);
        b.current = gc * solved - history;
        b.v = solved;
        return solved;
    }
};

const Stage = struct {
    coupling: Pair = @splat(0),
    branches: [2]Branch = @splat(.{}),

    fn run(q: *Stage, input: Pair, hp: f32, gin: f32, gc: f32) Pair {
        q.coupling += d.both(hp) * (input - q.coupling);
        const ac = input - q.coupling;
        var y: Pair = undefined;
        inline for (&q.branches, 0..) |*branch, i| y[i] = @floatCast(branch.solve(ac[i], gin, gc));
        return y;
    }
};

os: Four = .{},
panel: Four.Slide(11) = .{},
input: Pair = @splat(0),
collector: Pair = @splat(0),
stages: [2]Stage = @splat(.{}),
dark: Pair = @splat(0),
bright: Pair = @splat(0),
output: Pair = @splat(0),
pre: f32,
dc: f32,
sustain: f32 = 0,
tone: f32 = 0,
flat: f32 = 0,
hp: f32 = 0,
coupling: f32 = 0,
low: f32 = 0,
high: f32 = 0,
gin: f32 = 0,
gc: f32 = 0,
ic: f32 = 0,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{ .pre = d.corner(7200, rate * 4), .dc = d.corner(18, rate * 4) };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const model = p.pick("CORE");
    const v = voices[model];
    const hz = 4 * c.rate;
    const cap = v.pf * 1e-12 * @exp2(2 * p.part("MILLER") - 1);
    s.panel.set(.{
        p.part("SUSTAIN"),     p.gain("LEVEL DB"),       p.part("TONE"),           p.part("FLAT"),
        d.corner(v.inlet, hz), d.corner(v.coupling, hz), d.corner(v.low, hz),      d.corner(v.high, hz),
        1 / v.rin,             2 * cap * hz,             if (model == 2) 1 else 0,
    }, c.rate);
}

fn step(s: *Self, x: Pair) Pair {
    s.input += d.both(s.hp) * (x - s.input);
    const ac = x - s.input;
    const transistor = d.both(1.1) * d.tanh(ac * d.both(4.2));
    // The IC preamp and recovery stages encounter finite supply rails. Keep
    // those limits outside the diode solve so capacitor current stays physical.
    const opamp = d.limit(ac * d.both(8), 3.4);
    const pre = transistor + d.both(s.ic) * (opamp - transistor);
    s.collector += d.both(s.pre) * (pre - s.collector);
    const first = s.stages[0].run(s.collector * d.both(s.sustain), s.coupling, s.gin, s.gc);
    const second = s.stages[1].run(first, s.coupling, s.gin, s.gc);

    s.dark += d.both(s.low) * (second - s.dark);
    s.bright += d.both(s.high) * (second - s.bright);
    const stack = s.dark * d.both(1 - s.tone) + (second - s.bright) * d.both(s.tone);
    const voice = stack + d.both(s.flat) * (second * d.both(0.75) - stack);
    const recovery = d.tanh(voice * d.both(3.8));
    const clipped = d.limit(voice * d.both(5), 1);
    const wet = recovery + d.both(s.ic) * (clipped - recovery);
    s.output += d.both(s.dc) * (wet - s.output);
    return wet - s.output;
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const amount, const gain, s.tone, s.flat, s.hp, s.coupling, s.low, s.high, s.gin, s.gc, s.ic = s.panel.next();
    s.sustain = 0.08 + 1.35 * std.math.pow(f32, std.math.clamp(amount + cv, 0, 1), 1.7);
    return s.os.run(x, s, step) * d.both(gain);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Fuzz703 implicit feedback obeys KCL through capacitor changes and reversals" {
    var branch = Branch{};
    for ([_]f64{ 8000, 48000, 384000 }) |rate| for (voices) |voice| {
        const gin = 1 / @as(f64, voice.rin);
        const gc = 8 * rate * voice.pf * 1e-12;
        for ([_]f64{ 0, 2, -3.25, 0.001, 4, 0, -0.2 }) |ac| {
            const before = branch;
            const y = branch.solve(ac, gin, gc);
            const u = y / (1.752 * 0.025852);
            const residual = ac * gin + y / 470e3 + gc * (y - before.v) - before.current + 2.52e-9 * (@exp(u) - @exp(-u));
            try std.testing.expect(@abs(residual) < 1e-10);
        }
    };
}

test "Fuzz703 all cores retain state through changes, without linking the channels" {
    var s = try init(std.testing.allocator, 48000);
    var energy: [4]f32 = @splat(0);
    for (&energy, 0..) |*sum, core| {
        s.begin(.{ .v = &.{ @floatFromInt(core), 85, 50, 0, 50, -60 } }, &.{ .rate = 48000 });
        for (0..2048) |i| {
            const x: Pair = .{ 0.12 * @sin(0.13 * @as(f32, @floatFromInt(i))), 0 };
            const y = s.tick(x, @splat(0), 0);
            try std.testing.expect(y[1] == 0 and @abs(y[0]) < 1.5);
            if (i >= 512) sum.* += y[0] * y[0];
        }
        try std.testing.expect(sum.* > 1);
    }
    try std.testing.expect(@abs(energy[1] - energy[0]) > 0.01 and @abs(energy[2] - energy[3]) > 0.01);
}
