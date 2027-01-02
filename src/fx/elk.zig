//! Tube Amp: a tube amplifier. Its preamp stages are the solved load lines of
//! the preamp, one after the other with the capacitors between them. The tone
//! controls are the network of resistors and capacitors that such amplifiers
//! have, solved as a circuit, so that the three knobs pull on each other as they
//! do there. Behind it stand two output tubes that push and pull, a supply that
//! gives way when much is asked of it, and an output transformer. The voicings
//! are of a kind of amplifier, not of one amplifier, and none was measured.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Four = @import("four.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Elk = @This();

pub const Model = enum {
    clean,
    tweed,
    british,
    high_gain,
    bass,
    solid,
    pub const names = [_][]const u8{ "Clean", "Tweed", "British", "High gain", "Bass", "Solid state" };
};

pub const info = Info{ .name = "Tube Amp", .what = "Amplifier", .words = "amp guitar bass tube valve clean tweed british high gain tone stack preamp power sag", .cv = "Gain", .params = &.{
    d.choice("MODEL", &Model.names, 2),
    d.knob("GAIN", 40),
    d.knob("BASS", 50),
    d.knob("MID", 50),
    d.knob("TREBLE", 50),
    d.knob("PRESENCE", 40),
    d.knob("DEPTH", 40),
    d.knob("MASTER", 45),
    d.knob("SAG", 40),
    d.tenths("OUT DB", -240, 240, 0),
} };

const most = 4;

/// The parts of the tone network: the capacitors for treble, bass and middle,
/// the resistor that sets the slope, and the three knobs.
pub const Parts = struct {
    treble_cap: f64,
    bass_cap: f64,
    mid_cap: f64,
    slope: f64,
    treble_pot: f64,
    bass_pot: f64,
    mid_pot: f64,
    pub const american = Parts{ .treble_cap = 250e-12, .bass_cap = 100e-9, .mid_cap = 47e-9, .slope = 100e3, .treble_pot = 250e3, .bass_pot = 250e3, .mid_pot = 10e3 };
    pub const tweed = Parts{ .treble_cap = 250e-12, .bass_cap = 20e-9, .mid_cap = 20e-9, .slope = 56e3, .treble_pot = 250e3, .bass_pot = 1e6, .mid_pot = 25e3 };
    pub const british = Parts{ .treble_cap = 470e-12, .bass_cap = 22e-9, .mid_cap = 22e-9, .slope = 33e3, .treble_pot = 220e3, .bass_pot = 1e6, .mid_pot = 25e3 };
};

/// What tells one amplifier from another.
const Voice = struct {
    stages: usize,
    /// How much the stages lift together, at the two ends of the knob, in dB.
    low: f32,
    high: f32,
    /// What the capacitors between them let through, from and up to.
    from: f32,
    to: f32,
    /// After which stage the tone network stands.
    stack: usize,
    parts: Parts,
    /// How hard the output tubes are driven, and how much the supply gives way.
    power: f32,
    sag: f32,
    /// Whether tubes and iron are at the end, or transistors.
    tubes: bool = true,
    /// What makes up for the network, and what keeps them all about as loud.
    recover: f32 = 3.6,
    level: f32 = 0.5,
};
fn voice(m: Model) Voice {
    return switch (m) {
        .clean => .{ .stages = 2, .low = -12, .high = 20, .from = 40, .to = 12000, .stack = 1, .parts = .american, .power = 1.5, .sag = 0.35, .recover = 14, .level = 1.2 },
        .tweed => .{ .stages = 2, .low = -6, .high = 34, .from = 60, .to = 9000, .stack = 2, .parts = .tweed, .power = 1.6, .sag = 0.9 },
        .british => .{ .stages = 3, .low = 0, .high = 48, .from = 90, .to = 10000, .stack = 3, .parts = .british, .power = 1.0, .sag = 0.5, .level = 0.32 },
        .high_gain => .{ .stages = 4, .low = 12, .high = 70, .from = 150, .to = 8000, .stack = 4, .parts = .british, .power = 0.7, .sag = 0.2, .level = 0.31 },
        .bass => .{ .stages = 2, .low = -10, .high = 28, .from = 20, .to = 9000, .stack = 2, .parts = .tweed, .power = 1.0, .sag = 0.25, .recover = 7 },
        .solid => .{ .stages = 2, .low = -10, .high = 36, .from = 30, .to = 14000, .stack = 1, .parts = .american, .power = 1.6, .sag = 0, .tubes = false, .recover = 14 },
    };
}

/// What the tone network of a model does in the first moment after a click, for
/// the picture on its panel.
pub fn network(model: Model, bass: f32, mid: f32, treble: f32, rate: f32, out: []f32) void {
    var s = Stack{};
    s.set(voice(model).parts, 0.02 + 0.96 * @as(f64, treble), bass, 0.02 + 0.96 * @as(f64, mid), 1 / @as(f64, rate));
    for (out, 0..) |*y, i| y.* = @floatCast(s.tick(0, if (i == 0) 1 else 0));
}

/// The tone network as a filter. Its three capacitors are each a resistor beside
/// a source, so that the voltages in it follow from what comes in and what the
/// capacitors hold, in one small table.
pub const Stack = struct {
    /// From the input and the three capacitors: what comes out, and the voltage
    /// across each capacitor.
    table: [4][4]f64 = @splat(@splat(0)),
    /// Twice each capacitance over the step.
    conductance: [3]f64 = @splat(0),
    held: [2][3]f64 = @splat(@splat(0)),
    flowing: [2][3]f64 = @splat(@splat(0)),

    const points = 7;
    /// The two ends of each capacitor: from the source to the treble knob, from
    /// the slope resistor to the bottom of it, and to the wiper of the middle.
    const caps = [3][2]usize{ .{ 0, 1 }, .{ 3, 2 }, .{ 3, 5 } };
    const output = 6;
    const source: f64 = 38000;

    /// `treble`, `bass` and `mid` are how far the knobs are up.
    pub fn set(s: *Stack, p: Parts, treble: f64, bass: f64, mid: f64, step: f64) void {
        // The points are: the source behind its resistance, the top of the
        // treble knob, its bottom, the slope resistor's end, the top of the
        // middle knob, its wiper, and the wiper of the treble knob.
        var g: [points][points + 4]f64 = @splat(@splat(0));
        const ground = points;
        const join = struct {
            fn resistor(m: *[points][points + 4]f64, a: usize, b: usize, r: f64) void {
                const k = 1 / @max(r, 1);
                if (a < points) m[a][a] += k;
                if (b < points) m[b][b] += k;
                if (a < points and b < points) {
                    m[a][b] -= k;
                    m[b][a] -= k;
                }
            }
        }.resistor;
        // The knob for the bass is the kind whose resistance grows slowly at first.
        const taper = bass * bass;
        join(&g, 0, ground, source);
        join(&g, 0, 3, p.slope);
        join(&g, 1, output, (1 - treble) * p.treble_pot);
        join(&g, output, 2, treble * p.treble_pot);
        join(&g, 2, 4, taper * p.bass_pot);
        join(&g, 4, 5, (1 - mid) * p.mid_pot);
        join(&g, 5, ground, mid * p.mid_pot);
        join(&g, output, ground, 1e6);
        for (&s.conductance, [3]f64{ p.treble_cap, p.bass_cap, p.mid_cap }) |*c, farad| c.* = 2 * farad / step;
        for (caps, s.conductance) |ends, c| join(&g, ends[0], ends[1], 1 / c);
        // Four inputs: the source, and a current into each capacitor's two ends.
        g[0][points] = 1 / source;
        for (caps, 1..) |ends, k| {
            g[ends[0]][points + k] += 1;
            g[ends[1]][points + k] -= 1;
        }
        for (0..points) |col| {
            const pivot = g[col][col];
            for (col..points + 4) |k| g[col][k] /= pivot;
            for (0..points) |row| {
                if (row == col) continue;
                const f = g[row][col];
                if (f == 0) continue;
                for (col..points + 4) |k| g[row][k] -= f * g[col][k];
            }
        }
        for (0..4) |from| {
            s.table[0][from] = g[output][points + from];
            for (caps, 1..) |ends, k| s.table[k][from] = g[ends[0]][points + from] - g[ends[1]][points + from];
        }
    }
    pub fn tick(s: *Stack, side: usize, x: f64) f64 {
        var in: [4]f64 = .{ x, 0, 0, 0 };
        for (0..3) |k| in[k + 1] = s.conductance[k] * s.held[side][k] + s.flowing[side][k];
        var out: [4]f64 = @splat(0);
        for (&out, &s.table) |*y, row| for (row, in) |a, b| {
            y.* += a * b;
        };
        for (0..3) |k| {
            const v = out[k + 1];
            s.flowing[side][k] = s.conductance[k] * v - in[k + 1];
            s.held[side][k] = v;
        }
        return out[0];
    }
};

stages: [most]studio.Stage,
/// What the capacitor in front of each stage holds, and what the stray
/// capacitance behind it does.
coupling: [most]Pair = @splat(both(0)),
stray: [most]Pair = @splat(both(0)),
stack: Stack = .{},
presence: d.Svf = .{},
resonance: d.Svf = .{},
shelves: [2]d.Svf.Setup = @splat(.{}),
iron: studio.Iron = .{},
iron_setup: studio.Iron.Setup = .{},
four: Four = .{},
model: Model = .british,
ready: bool = false,
/// How much each stage lifts, and where the knob wants it.
lift: f32 = 1,
goal: f32 = 1,
drive: f32 = 1,
power: f32 = 1,
sag: f32 = 0,
/// How much is asked of the supply.
asked: Pair = both(0),
attack: f32 = 0,
release: f32 = 0,
from: f32 = 0,
to: f32 = 1,
out: f32 = 1,
steady: Pair = both(0),
creep: f32 = 0,

pub fn init(_: std.mem.Allocator, _: f32) !Elk {
    return .{ .stages = @splat(.{ .curve = &studio.curves()[0] }) };
}
pub fn begin(s: *Elk, p: Reader(info.params), c: *const Clock) void {
    const rate = 4 * c.rate;
    const model: Model = @fromBackingInt(@intCast(p.pick("MODEL")));
    const v = voice(model);
    const anew = !s.ready or model != s.model;
    if (anew) {
        s.model = model;
        const kind: studio.Circuit = if (v.tubes) .triode else .opamp;
        for (&s.stages) |*stage| {
            stage.* = .{ .curve = &studio.curves()[@backingInt(kind)] };
            stage.set(kind, if (v.tubes) 0.1 else 0, rate);
        }
        s.coupling = @splat(both(0));
        s.stray = @splat(both(0));
        s.stack = .{};
        s.iron = .{};
    }
    s.stack.set(v.parts, 0.02 + 0.96 * @as(f64, p.part("TREBLE")), p.part("BASS"), 0.02 + 0.96 * @as(f64, p.part("MID")), 1 / @as(f64, rate));
    const gain = p.part("GAIN");
    s.goal = d.linear((v.low + (v.high - v.low) * gain) / @as(f32, @floatFromInt(v.stages)));
    // What the output tubes get.
    const master = p.part("MASTER");
    s.drive = v.power * (0.25 + 3 * master * master);
    s.sag = v.sag * p.part("SAG");
    s.shelves = .{
        .init(.high_shelf, 2500, 0.7, 12 * p.part("PRESENCE") - 2, rate),
        .init(.low_shelf, 110, 0.9, 10 * p.part("DEPTH") - 2, rate),
    };
    s.iron_setup = .init(2, rate);
    s.from = d.corner(v.from, rate);
    s.to = d.corner(v.to, rate);
    s.attack = d.reach(4, rate);
    s.release = d.reach(90, rate);
    s.creep = d.corner(8, c.rate);
    // A master that is turned down is also heard as quieter.
    s.out = p.gain("OUT DB") * (0.55 + 0.45 * master) / (0.6 + 0.4 * @min(1.5, s.drive));
    if (anew) s.lift = s.goal;
    s.ready = true;
}

/// Two output tubes, one for each half of the wave, which between them bend
/// only in the same way up as down.
fn pushed(curve: *const studio.Curve, x: Pair) Pair {
    return (curve.at(x) - curve.at(-x)) * both(0.5);
}

fn sound(s: *Elk, x: Pair, v: Voice) Pair {
    const curve = &studio.curves()[@backingInt(studio.Circuit.pentode)];
    var y = x;
    for (s.stages[0..v.stages], 0..) |*stage, i| {
        s.coupling[i] += (y - s.coupling[i]) * both(s.from);
        y = stage.tick((y - s.coupling[i]) * both(s.lift));
        s.stray[i] += (y - s.stray[i]) * both(s.to);
        // Each stage turns the wave over, so the next one bends the other side.
        y = -s.stray[i];
        if (i + 1 == v.stack) {
            const a: [2]f32 = y;
            const b: [2]f32 = .{ @floatCast(s.stack.tick(0, a[0])), @floatCast(s.stack.tick(1, a[1])) };
            // The network takes 12 dB and more.
            y = @as(Pair, b) * both(v.recover);
        }
    }
    y = s.presence.tick(&s.shelves[0], y);
    y = s.resonance.tick(&s.shelves[1], y);
    // When much is drawn, the voltage falls and there is less room.
    const room = both(1) / (both(1) + s.asked * both(s.sag * 1.4));
    const u = y * both(s.drive);
    var z = if (v.tubes) pushed(curve, u / room) * room else d.limit(u, 1.4);
    const need = @abs(z);
    s.asked += (need - s.asked) * @select(f32, need > s.asked, both(s.attack), both(s.release));
    if (v.tubes) z = s.iron.tick(&s.iron_setup, z * both(0.5)) * both(2);
    return z;
}

pub fn tick(s: *Elk, x: Pair, _: Pair, cv: f32) Pair {
    const v = voice(s.model);
    s.lift += (s.goal * d.linear(cv * 24 / @as(f32, @floatFromInt(v.stages))) - s.lift) * 0.002;
    var four = s.four.up(x);
    for (&four) |*y| y.* = s.sound(d.limit(y.*, 8), v);
    var y = s.four.down(four);
    s.steady += (y - s.steady) * both(s.creep);
    y -= s.steady;
    // With everything up, the end rounds off instead of jumping out.
    return d.tanh(y * both(s.out * v.level * 0.6)) / both(0.6);
}
