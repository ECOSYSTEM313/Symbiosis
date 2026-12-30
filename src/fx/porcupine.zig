//! Fuzz Pedals: six drive and fuzz pedals, each worked out as its circuit. Where
//! diodes clip, their current is solved against the resistors and capacitors
//! around them at every step, at four times the sample rate. The germanium fuzz
//! has both of its transistors and the resistor between them solved together, so
//! that it cleans up and changes with what is in front of it, as such a pedal
//! does. The values are those commonly given for these circuits. None of them
//! was measured from a pedal.
const std = @import("std");
const d = @import("dsp.zig");
const Four = @import("four.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Porcupine = @This();

pub const Circuit = enum {
    mid,
    uneven,
    blend,
    hard,
    wall,
    germanium,
    pub const names = [_][]const u8{ "Mid drive", "Uneven", "Clear blend", "Hard", "Wall", "Germanium" };
};

pub const info = Info{ .name = "Fuzz Pedals", .what = "Circuit pedals", .words = "pedal overdrive distortion fuzz tube screamer sd-1 klon rat big muff fuzz face diode transistor", .cv = "Gain", .params = &.{
    d.choice("CIRCUIT", &Circuit.names, 0),
    d.knob("GAIN", 50),
    d.knob("TONE", 50),
    d.knob("PICKUP", 30),
    d.tenths("OUT DB", -240, 240, 0),
} };

/// The voltage at room temperature that sets how sharply a junction opens.
const vt = 0.025852;

/// A diode, or some of them in a row.
const Diode = struct {
    /// Its leak in ampere, and the volts over which its current grows e times.
    is: f64,
    slope: f64,
    fn silicon(count: f64) Diode {
        return .{ .is = 2.52e-9, .slope = 1.752 * vt * count };
    }
    const germanium = Diode{ .is = 2e-7, .slope = 1.3 * vt };
    /// The current through it at `v` volts, and how that changes.
    fn at(k: Diode, v: f64) [2]f64 {
        const u = v / k.slope;
        // Past here a straight line goes on, so that nothing overflows.
        const top = 40.0;
        const e = @exp(@min(u, top));
        const grown = if (u > top) e * (1 + u - top) else e;
        return .{ k.is * (grown - 1), k.is * e / k.slope };
    }
};

/// One point of a circuit: a resistor and a capacitor to ground, and a diode
/// each way beside them. Current goes in and a voltage comes out.
const Node = struct {
    v: f64 = 0,
    /// What flowed through the capacitor a step ago.
    charging: f64 = 0,

    /// The same with no diodes beside them, which needs no searching. The
    /// voltage stops at the `rail` of the supply.
    fn plain(n: *Node, g: f64, gc: f64, rail: f64, current: f64) f64 {
        const v = std.math.clamp((current + gc * n.v + n.charging) / (g + gc), -rail, rail);
        n.charging = gc * (v - n.v) - n.charging;
        n.v = v;
        return v;
    }
    /// `g` is one over the resistance, `gc` twice the capacitance over the step.
    fn tick(n: *Node, g: f64, gc: f64, up: Diode, down: Diode, current: f64) f64 {
        const want = current + gc * n.v + n.charging;
        var v = n.v;
        for (0..40) |_| {
            const a = up.at(v);
            const b = down.at(-v);
            const step = std.math.clamp(((g + gc) * v + a[0] - b[0] - want) / (g + gc + a[1] + b[1]), -0.1, 0.1);
            v -= step;
            // What is left is about the square of this.
            if (@abs(step) < 1e-4) break;
        }
        n.charging = gc * (v - n.v) - n.charging;
        n.v = v;
        return v;
    }
};

/// A resistor and a capacitor in a row, from a voltage to ground. It gives the
/// current through them.
const Branch = struct {
    held: f64 = 0,
    current: f64 = 0,
    /// `half` is the step over twice the capacitance.
    fn tick(b: *Branch, v: f64, r: f64, half: f64) f64 {
        const i = (v - b.held - half * b.current) / (r + half);
        b.held += half * (i + b.current);
        b.current = i;
        return i;
    }
};

/// One resistor and one capacitor, which let through what is below their corner.
const Lag = struct {
    y: f64 = 0,
    fn low(l: *Lag, x: f64, k: f64) f64 {
        l.y += (x - l.y) * k;
        return l.y;
    }
    fn high(l: *Lag, x: f64, k: f64) f64 {
        return x - l.low(x, k);
    }
};

/// The germanium fuzz: two transistors, and the resistor from the second one back
/// to the first. The unknown voltages are at the base of the first, between the
/// two, at the emitter of the second, at the wiper of the fuzz knob and at the
/// collector of the second.
pub const Fuzz = struct {
    x: [5]f64 = @splat(0),
    /// What the capacitor at the input holds and lets flow, and the same for the
    /// one at the knob.
    in_held: f64 = 0,
    in_current: f64 = 0,
    knob_held: f64 = 0,
    knob_current: f64 = 0,

    const supply: f64 = 9;
    const load_one: f64 = 33000;
    const load_two: f64 = 8670;
    const tap: f64 = 470;
    const back: f64 = 100000;
    const pot: f64 = 1000;
    const leak: f64 = 3e-7;
    const gain_forward: f64 = 75;
    const gain_backward: f64 = 4;

    pub const Parts = struct {
        /// How far the fuzz knob is up, 0 to 1.
        fuzz: f64,
        /// The resistance of what plays into the pedal.
        source: f64,
        step: f64,
    };

    const Transistor = struct {
        collector: f64,
        base: f64,
        /// How the two change with the voltages from base to emitter and to
        /// collector.
        c_be: f64,
        c_bc: f64,
        b_be: f64,
        b_bc: f64,
    };
    fn transistor(be: f64, bc: f64) Transistor {
        const f = Diode.at(.{ .is = leak, .slope = vt }, be);
        const r = Diode.at(.{ .is = leak, .slope = vt }, bc);
        return .{
            .collector = f[0] - r[0] * (1 + 1.0 / gain_backward),
            .base = f[0] / gain_forward + r[0] / gain_backward,
            .c_be = f[1],
            .c_bc = -r[1] * (1 + 1.0 / gain_backward),
            .b_be = f[1] / gain_forward,
            .b_bc = r[1] / gain_backward,
        };
    }

    /// One step of the solver: how far the voltages are off, and the step that
    /// would put that right. `caps` is false to find where the circuit rests,
    /// with no current through the capacitors.
    fn solve(z: *const Fuzz, x: [5]f64, p: Parts, volts: f64, in: f64, caps: bool) [5]f64 {
        const above = (1 - p.fuzz) * pot + 1;
        const below = p.fuzz * pot + 1;
        const half_in = p.step / (2 * 2.2e-6);
        const full = 2 * 20e-6 / p.step;
        const q1 = transistor(x[0], x[0] - x[1]);
        const q2 = transistor(x[1] - x[2], x[1] - x[4]);
        const gi: f64 = if (caps) 1 / (p.source + half_in) else 0;
        const i_in = gi * (in - x[0] - z.in_held - half_in * z.in_current);
        const i_knob = if (caps) full * (x[3] - z.knob_held) - z.knob_current else 0;
        const gc: f64 = if (caps) full else 0;
        // Each row is the current that leaves a point, with how it changes.
        var m: [5][6]f64 = @splat(@splat(0));
        m[0][0] = 1 / back + q1.b_be + q1.b_bc + gi;
        m[0][1] = -q1.b_bc;
        m[0][2] = -1 / back;
        m[0][5] = (x[0] - x[2]) / back + q1.base - i_in;
        m[1][0] = q1.c_be + q1.c_bc;
        m[1][1] = 1 / load_one - q1.c_bc + q2.b_be + q2.b_bc;
        m[1][2] = -q2.b_be;
        m[1][4] = -q2.b_bc;
        m[1][5] = (x[1] - volts) / load_one + q1.collector + q2.base;
        m[2][0] = -1 / back;
        m[2][1] = -(q2.c_be + q2.c_bc + q2.b_be + q2.b_bc);
        m[2][2] = 1 / back + 1 / above + q2.c_be + q2.b_be;
        m[2][3] = -1 / above;
        m[2][4] = q2.c_bc + q2.b_bc;
        m[2][5] = (x[2] - x[0]) / back + (x[2] - x[3]) / above - q2.collector - q2.base;
        m[3][2] = -1 / above;
        m[3][3] = 1 / above + 1 / below + gc;
        m[3][5] = (x[3] - x[2]) / above + x[3] / below + i_knob;
        m[4][1] = q2.c_be + q2.c_bc;
        m[4][2] = -q2.c_be;
        m[4][4] = 1 / load_two - q2.c_bc;
        m[4][5] = (x[4] - volts) / load_two + q2.collector;
        for (0..5) |col| {
            var best = col;
            for (col + 1..5) |row| if (@abs(m[row][col]) > @abs(m[best][col])) {
                best = row;
            };
            std.mem.swap([6]f64, &m[col], &m[best]);
            for (col + 1..5) |row| {
                const f = m[row][col] / m[col][col];
                for (col..6) |k| m[row][k] -= f * m[col][k];
            }
        }
        var out: [5]f64 = undefined;
        var row: usize = 5;
        while (row > 0) {
            row -= 1;
            var v = m[row][5];
            for (row + 1..5) |k| v -= m[row][k] * out[k];
            out[row] = v / m[row][row];
        }
        return out;
    }
    /// Takes as much of a step as no junction minds, and tells how large it was.
    fn take(x: *[5]f64, step: [5]f64) f64 {
        const junctions = [3]f64{ @abs(step[0]), @abs(step[1] - step[2]), @max(if (x[0] - x[1] > -0.1) @abs(step[0] - step[1]) else 0, if (x[1] - x[4] > -0.1) @abs(step[1] - step[4]) else 0) };
        const most = @max(junctions[0], @max(junctions[1], junctions[2]));
        const share = @min(1, 0.04 / @max(most, 1e-12));
        var size: f64 = 0;
        for (x, step) |*v, s| {
            v.* = std.math.clamp(v.* - s * share, -2, supply + 1);
            size = @max(size, @abs(s));
        }
        return size;
    }
    /// Where everything is with nothing playing, found while the battery comes up.
    pub fn rest(z: *Fuzz, p: Parts) void {
        z.* = .{};
        var x: [5]f64 = @splat(0);
        for (1..91) |k| {
            const volts = supply * @as(f64, @floatFromInt(@min(k, 60))) / 60;
            for (0..30) |_| if (take(&x, z.solve(x, p, volts, 0, false)) < 1e-9) break;
        }
        z.x = x;
        z.in_held = -x[0];
        z.knob_held = x[3];
    }
    /// One step with `in` volts at the input. What comes out is the voltage at
    /// the point that the volume knob hangs on.
    pub fn tick(z: *Fuzz, p: Parts, in: f64) f64 {
        var x = z.x;
        // What is left after a step is about its square over 50 mV.
        for (0..30) |_| if (take(&x, z.solve(x, p, supply, in, true)) < 3e-4) break;
        z.x = x;
        const half_in = p.step / (2 * 2.2e-6);
        const i_in = (in - x[0] - z.in_held - half_in * z.in_current) / (p.source + half_in);
        z.in_held += half_in * (i_in + z.in_current);
        z.in_current = i_in;
        z.knob_current = 2 * 20e-6 / p.step * (x[3] - z.knob_held) - z.knob_current;
        z.knob_held = x[3];
        return supply - (supply - x[4]) * (tap / load_two);
    }
};

/// What one side of the pedal remembers.
const Side = struct {
    ground: [2]Branch = @splat(.{}),
    nodes: [2]Node = @splat(.{}),
    lags: [6]Lag = @splat(.{}),
    fuzz: Fuzz = .{},
    /// The op-amp of the hard pedal, which cannot move as fast as it is asked to.
    amp: f64 = 0,

    fn reset(s: *Side) void {
        s.* = .{};
    }
};

sides: [2]Side = @splat(.{}),
/// Whether both sides have heard the same ever since they began, so that one
/// of them can be worked out for both.
twin: bool = true,
wet: Four = .{},
circuit: Circuit = .mid,
ready: bool = false,
gain: f32 = 0.5,
goal: f32 = 0.5,
tone: f32 = 0.5,
/// The corners of the fixed filters, as shares per step.
poles: [6]f64 = @splat(1),
source: f64 = 100,
out: f32 = 1,
steady: Pair = both(0),
creep: f32 = 0,
step: f64 = 1.0 / 192000.0,

pub fn begin(s: *Porcupine, p: Reader(info.params), c: *const Clock) void {
    const circuit: Circuit = @fromBackingInt(@intCast(p.pick("CIRCUIT")));
    s.goal = p.part("GAIN");
    s.tone = p.part("TONE");
    s.step = 1 / (4 * @as(f64, c.rate));
    s.source = sourceOhms(p.part("PICKUP"));
    s.out = p.gain("OUT DB");
    s.creep = d.corner(12, c.rate);
    if (!s.ready or circuit != s.circuit) {
        s.circuit = circuit;
        s.start();
        s.ready = true;
    }
    s.corners();
}
/// Both sides as they are a moment after the pedal is switched on.
fn start(s: *Porcupine) void {
    for (&s.sides) |*side| side.reset();
    s.twin = true;
    // The germanium fuzz comes up with its battery already in, so that
    // choosing it makes no thump.
    if (s.circuit == .germanium) for (&s.sides) |*side| {
        side.fuzz.rest(s.parts(s.goal));
        side.lags[0].y = side.fuzz.tick(s.parts(s.goal), 0);
    };
    s.gain = s.goal;
}
fn corners(s: *Porcupine) void {
    const tone: f64 = s.tone;
    const hz: [6]f64 = switch (s.circuit) {
        // In front, between, and the two of the tone control.
        .mid, .uneven => .{ 15, 723 * std.math.pow(f64, 6, tone), 3000, 15, 15, 15 },
        .blend => .{ 120, 500, 3200, 15, 15, 15 },
        .hard => .{ 30, 1 / (std.math.tau * (1500 + (1 - tone) * 100000) * 3.3e-9), 15, 15, 15, 15 },
        .wall => .{ 100, 150, 408, 1860, 15, 15 },
        .germanium => .{ 32, 600 * std.math.pow(f64, 20, tone), 15, 15, 15, 15 },
    };
    for (&s.poles, hz) |*k, f| k.* = 1 - @exp(-std.math.tau * f * s.step);
}
/// One cycle of what a pedal makes of a tone, as tall as it gets, for the
/// picture on its panel.
pub fn picture(circuit: Circuit, gain: f32, tone: f32, pickup: f32, out: []f32) void {
    var s = Porcupine{ .circuit = circuit, .goal = gain, .tone = tone, .source = sourceOhms(pickup) };
    s.start();
    s.corners();
    // A few cycles to settle, and then the one that is drawn.
    const hz = 220.0;
    const cycle = 1 / (hz * s.step);
    const settle = 6;
    var at: f64 = 0;
    var sum: f64 = 0;
    for (out, 0..) |*y, i| {
        const until = (settle + @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(out.len))) * cycle;
        var v: f64 = 0;
        while (at <= until) : (at += 1) v = s.sound(&s.sides[0], 0.25 * @sin(std.math.tau * at / cycle), gain);
        y.* = @floatCast(v);
        sum += v;
    }
    const middle: f32 = @floatCast(sum / @as(f64, @floatFromInt(out.len)));
    var most: f32 = 1e-6;
    for (out) |*y| {
        y.* -= middle;
        most = @max(most, @abs(y.*));
    }
    for (out) |*y| y.* /= most;
}
/// The resistance of a pickup, from a little to a lot.
fn sourceOhms(pickup: f32) f64 {
    return 100 * std.math.pow(f64, 500, pickup);
}
fn parts(s: *const Porcupine, gain: f32) Fuzz.Parts {
    return .{ .fuzz = 0.02 + 0.97 * @as(f64, gain), .source = s.source, .step = s.step };
}

/// One step of one side. In and out are in the units of the song.
fn sound(s: *Porcupine, side: *Side, x: f64, gain: f64) f64 {
    const t = s.step;
    const k = &s.poles;
    switch (s.circuit) {
        // Diodes around the amplifier, which lifts only above some 720 Hz.
        .mid, .uneven => {
            const lopsided = s.circuit == .uneven;
            const v = side.lags[0].high(x * 0.6, k[0]);
            const i = side.ground[0].tick(v, 4700, t / (2 * 47e-9));
            const rf = if (lopsided) 33000 + gain * 1e6 else 51000 + gain * 5e5;
            const over = side.nodes[0].tick(1 / rf, 2 * 51e-12 / t, .silicon(if (lopsided) 2 else 1), .silicon(1), i);
            const y = std.math.clamp(v + over, -4.2, 4.2);
            const tone = side.lags[1].low(y, k[1]);
            return tone * (if (lopsided) @as(f64, 0.48) else 0.68);
        },
        // What clips and what was left alone, side by side.
        .blend => {
            const v = x * 0.6;
            const lifted = std.math.clamp(side.lags[0].high(v, k[0]) * (1 + gain * gain * 220), -8, 8);
            const dirty = side.nodes[0].tick(1.0 / 2200.0, 2 * 1e-9 / t, .germanium, .germanium, lifted / 2200);
            const y = dirty * 1.6 + v * (1.5 - 0.9 * gain);
            const treble = side.lags[1].high(y, k[2]);
            return (y + treble * (2 * @as(f64, s.tone) - 1) * 1.5) * 0.45;
        },
        // A great gain, then diodes to ground, then a knob that takes treble away.
        .hard => {
            const v = side.lags[0].high(x * 0.6, k[0]);
            const i = side.ground[0].tick(v, 47, t / (2 * 2.2e-6)) + side.ground[1].tick(v, 560, t / (2 * 4.7e-6));
            const rf = 100 + gain * gain * gain * 1e5;
            const over = side.nodes[0].plain(1 / rf, 2 * 100e-12 / t, 4.2, i);
            const asked = std.math.clamp(v + over, -4.2, 4.2);
            // The old op-amp of this pedal slews at 0.3 volts per microsecond.
            const fastest = 0.3e6 * t;
            side.amp += std.math.clamp(asked - side.amp, -fastest, fastest);
            const clipped = side.nodes[1].tick(1.0 / 1000.0, 2 * 1e-9 / t, .silicon(1), .silicon(1), side.amp / 1000);
            return side.lags[1].low(clipped, k[1]) * 0.45;
        },
        // Two stages that clip in a row, and two filters that leave the middle out.
        .wall => {
            const v = std.math.clamp(side.lags[0].high(x * 0.6, k[0]) * 8, -4.2, 4.2);
            const sustain = (1 - gain) * (1 - gain);
            const one = -side.nodes[0].tick(1.0 / 470000.0, 2 * 500e-12 / t, .silicon(1), .silicon(1), v / (10000 + sustain * 400000));
            const two = -side.nodes[1].tick(1.0 / 470000.0, 2 * 500e-12 / t, .silicon(1), .silicon(1), side.lags[1].high(one, k[1]) / 10000);
            const low = side.lags[2].low(two, k[2]);
            const high = side.lags[3].high(two, k[3]);
            return (low * (1 - @as(f64, s.tone)) + high * @as(f64, s.tone)) * 1.5;
        },
        .germanium => {
            const y = side.fuzz.tick(s.parts(@floatCast(gain)), x * 0.5);
            const open = side.lags[0].high(y, k[0]);
            return side.lags[1].low(open, k[1]) * 1.3;
        },
    }
}

pub fn tick(s: *Porcupine, x: Pair, _: Pair, cv: f32) Pair {
    s.gain += (s.goal - s.gain) * 0.002;
    const gain: f64 = std.math.clamp(s.gain + cv, 0, 1);
    const in = s.wet.up(x);
    var out: [4]Pair = undefined;
    for (in, &out) |v, *y| {
        const from: [2]f32 = v;
        if (s.twin and from[0] != from[1]) {
            s.sides[1] = s.sides[0];
            s.twin = false;
        }
        const left: f32 = @floatCast(s.sound(&s.sides[0], std.math.clamp(from[0], -8, 8), gain));
        const right: f32 = if (s.twin) left else @floatCast(s.sound(&s.sides[1], std.math.clamp(from[1], -8, 8), gain));
        y.* = .{ left, right };
    }
    var y = s.wet.down(out);
    s.steady += (y - s.steady) * both(s.creep);
    y -= s.steady;
    return y * both(s.out);
}
