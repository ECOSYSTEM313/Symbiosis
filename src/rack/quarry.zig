//! The quarry: filters that are not the usual ones, a delay of sixteen bands and a
//! contour, as modules of the rack. Each works on all voices at once. The oscillators
//! of that sort stand with the other oscillators.
const std = @import("std");
const synth = @import("synth");
const odd = synth.odd;
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Param = Module.Param;
const Pair = sig.Pair;
const both = sig.both;
const Quarry = @This();

pub const Kind = enum { icicle, resin, mangrove, toad, walrus, shale, lamprey, rainfall, butte };

fn audio(name: []const u8) Module.Port {
    return .{ .name = name, .type = .audio };
}
fn cv(name: []const u8) Module.Port {
    return .{ .name = name, .type = .cv };
}
fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
fn range(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}
fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
const cutoff = curved("CUTOFF HZ", 20, 16000, 900);
const cv_amt = range("CV AMT", -100, 100, 50);

const table = std.enums.EnumArray(Kind, Module.Descriptor).init(.{
    .icicle = .{ .name = "Icicle", .what = "Experimental filter", .words = "all-pass lattice mobius orbit volterra duffing phase chirp nonlinear experimental", .in = &.{ audio("In"), cv("CV") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &.{ "Lattice", "Orbit", "Growl" }, 0),
        cutoff,
        knob("RESO", 50),
        knob("DEPTH", 50),
        cv_amt,
        knob("MIX", 100),
    } },
    .resin = .{ .name = "Resin", .what = "Coil and bells", .words = "wave digital rlc tank passive inductor diode twin t formant resonator trautonium bell", .in = &.{ audio("In"), cv("CV") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &.{ "Coil", "Bells" }, 0),
        cutoff,
        knob("RESO", 60),
        knob("DIODES", 30),
        choice("TAP", &.{ "Capacitor", "Coil", "Resistor" }, 0),
        knob("SPREAD", 50),
        cv_amt,
        knob("MIX", 100),
    } },
    .mangrove = .{ .name = "Mangrove", .what = "Variable-Q filter", .words = "serge vcfq state variable four outputs resonance gain compensation ping", .in = &.{ audio("In"), cv("CV") }, .out = &.{ audio("Low"), audio("Band"), audio("High"), audio("Notch") }, .params = &.{
        cutoff,
        knob("RESO", 40),
        knob("HOLD GAIN", 50),
        knob("DRIVE", 20),
        cv_amt,
    } },
    .toad = .{ .name = "Toad", .what = "Resonant gate", .words = "vactrol dual borg ms20 lpg low pass gate pluck rubber resonance", .in = &.{ audio("In"), cv("CV"), cv("Strike") }, .out = &.{audio("Out")}, .params = &.{
        curved("BASE HZ", 20, 2000, 60),
        knob("OPEN", 0),
        knob("RESO", 55),
        knob("STRIKE", 80),
        cv_amt,
    } },
    .walrus = .{ .name = "Walrus", .what = "Studio filter", .words = "eml electrocomp 101 200 state variable op amp low high pass band reject scream", .in = &.{ audio("In"), cv("CV") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &.{ "One", "Pair in a row", "Pair side by side" }, 0),
        choice("MODE", &.{ "Low", "Band", "High", "Notch" }, 0),
        cutoff,
        range("APART", 0, 60, 24),
        knob("RESO", 40),
        knob("DRIVE", 30),
        cv_amt,
        knob("MIX", 100),
    } },
    .shale = .{ .name = "Shale", .what = "Early filters", .words = "sh-1 sh-5 sh-7 roland early ota ladder diode multimode parallel band pass japanese", .in = &.{ audio("In"), cv("CV") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &.{ "Early ladder", "Diode and band" }, 0),
        cutoff,
        knob("RESO", 45),
        choice("MODE", &.{ "Low", "Band", "High" }, 0),
        curved("BAND HZ", 100, 8000, 1450),
        curved("BAND Q", 1, 12, 3),
        knob("BAND MIX", 45),
        cv_amt,
        knob("MIX", 100),
    } },
    .lamprey = .{ .name = "Lamprey", .what = "Diode ladder", .words = "vcs3 synthi ems diode bridge ladder trapezoid squelch self oscillation english", .in = &.{ audio("In"), cv("CV") }, .out = &.{audio("Out")}, .params = &.{
        cutoff,
        knob("RESO", 60),
        knob("DRIVE", 30),
        knob("LEAN", 30),
        cv_amt,
        knob("MIX", 100),
    } },
    .rainfall = .{ .name = "Rainfall", .what = "16-band delay", .words = "spectral delay filter bank resonator echo smear cascade tilt chord", .in = &.{audio("In")}, .out = &.{audio("Out")}, .params = &.{
        choice("ORDER", &.{ "Together", "Rising", "Falling", "Scattered" }, 1),
        curved("TIME MS", 5, 1200, 240),
        knob("SMEAR", 60),
        range("FEEDBACK", 0, 98, 55),
        range("TILT", -100, 100, 0),
        curved("SHARP", 1, 30, 6),
        knob("CROSS", 20),
        knob("MIX", 45),
    } },
    .butte = .{ .name = "Butte", .what = "Contour", .words = "trapezoid shaper vcs3 synthi attack on decay off envelope lfo free running", .in = &.{ cv("Trig"), cv("Time") }, .out = &.{ cv("Out"), cv("End") }, .params = &.{
        choice("MODE", &.{ "Once", "Round" }, 0),
        curved("ATTACK MS", 1, 20000, 200),
        curved("ON MS", 1, 20000, 300),
        curved("DECAY MS", 1, 20000, 600),
        curved("OFF MS", 1, 20000, 300),
        choice("RANGE", &.{ "0 to 1", "-1 to 1" }, 0),
        range("LEVEL", -100, 100, 100),
    } },
});
pub fn describe(kind: Kind) *const Module.Descriptor {
    return table.getPtrConst(kind);
}

const bands = 16;
/// The longest time that TIME MS asks for, in seconds.
const longest = 1.2;
/// The sixteen bands of one side. Their lines stand in one piece, each `reach` long:
/// a second and a bit at whatever rate the device was made for.
const Side = struct { filters: [bands]odd.Pair2 = @splat(.{}) };
const Rain = struct {
    sides: [2]Side = @splat(.{}),
    lines: []f32,
    reach: usize,
    at: usize = 0,
    smear: f32 = 0,
    fn line(r: *Rain, side: usize, band: usize) []f32 {
        return r.lines[(side * bands + band) * r.reach ..][0..r.reach];
    }
};
/// Counted in milliseconds, with room for stages of many minutes: a small number
/// would stop growing after two of them.
const Contour = struct {
    part: enum { rest, attack, on, decay, off } = .rest,
    time: f64 = 0,
    value: f64 = 0,
    high: bool = false,
};
pub const State = union(Kind) {
    icicle: [sig.voices][2]struct { lattice: odd.Lattice = .{}, orbit: odd.Orbit = .{}, growl: odd.Growl = .{} },
    resin: [sig.voices][2]struct { coil: odd.Coil = .{}, bells: odd.Bells = .{} },
    mangrove: [sig.voices][2]odd.VariableQ,
    toad: [sig.voices]struct { gates: [2]odd.LightGate = @splat(.{}), struck: bool = false, ping: f32 = 0 },
    walrus: [sig.voices][2][2]odd.Studio101,
    shale: [sig.voices][2]struct { ladder: odd.EarlyLadder = .{}, diode: odd.DiodeBand = .{} },
    lamprey: [sig.voices][2]odd.Trapezoid,
    /// Far too big to stand in the module itself.
    rainfall: *Rain,
    butte: [sig.voices]Contour,
};

state: State,

pub fn create(alloc: std.mem.Allocator, kind: Kind, rate: f32) !*Quarry {
    const q = try alloc.create(Quarry);
    errdefer alloc.destroy(q);
    q.state = switch (kind) {
        .icicle => .{ .icicle = @splat(@splat(.{})) },
        .resin => .{ .resin = @splat(@splat(.{})) },
        .mangrove => .{ .mangrove = @splat(@splat(.{})) },
        .toad => .{ .toad = @splat(.{}) },
        .walrus => .{ .walrus = @splat(@splat(@splat(.{}))) },
        .shale => .{ .shale = @splat(@splat(.{})) },
        .lamprey => .{ .lamprey = @splat(@splat(.{})) },
        .rainfall => blk: {
            const r = try alloc.create(Rain);
            errdefer alloc.destroy(r);
            const frames: usize = @intFromFloat(std.math.clamp(longest * rate + 2, 1 << 16, 1 << 20));
            const reach = std.math.ceilPowerOfTwoAssert(usize, frames);
            const lines = try alloc.alloc(f32, 2 * bands * reach);
            @memset(lines, 0);
            r.* = .{ .lines = lines, .reach = reach };
            break :blk .{ .rainfall = r };
        },
        .butte => .{ .butte = @splat(.{}) },
    };
    return q;
}
pub fn destroy(q: *Quarry, alloc: std.mem.Allocator) void {
    if (q.state == .rainfall) {
        alloc.free(q.state.rainfall.lines);
        alloc.destroy(q.state.rainfall);
    }
    alloc.destroy(q);
}

fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}
/// The corner of this voice: the knob, and four octaves for a unit at the end of CV AMT.
fn corner(hz: f32, in: *const Module.Inputs, amount: f32, v: usize, i: usize) f32 {
    return std.math.clamp(hz * @exp2(std.math.clamp(finite(in.cvAt(1, v, i)) * amount * 0.04, -10, 10)), 10, 20000);
}

pub fn process(q: *Quarry, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    switch (q.state) {
        .icicle => |*voices| {
            const model = m.nearest(0);
            const hz = @exp2(s[1]);
            const reso = s[2] * 0.01;
            const depth = s[3] * 0.01;
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const x = Module.finite(in.get(0, v, i));
                const at = corner(hz, in, s[4], v, i);
                var y: Pair = undefined;
                inline for (0..2) |c| {
                    const f = &voices[v][c];
                    y[c] = switch (model) {
                        0 => f.lattice.tick(x[c], at, depth * 2, reso, rate) * 0.7,
                        1 => f.orbit.tick(x[c], at, depth, reso, rate),
                        else => f.growl.tick(x[c], at, depth, reso, rate),
                    };
                    y[c] = odd.soft(y[c]);
                }
                m.out[0].audio.data[v][i] = x + (y - x) * both(s[5] * 0.01);
            };
            bypass(m, in, from, to);
        },
        .resin => |*voices| {
            const bells = m.nearest(0) == 1;
            const hz = @exp2(s[1]);
            const tap: odd.Coil.Tap = @fromBackingInt(@intCast(m.nearest(4)));
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const x = Module.finite(in.get(0, v, i));
                const at = corner(hz, in, s[6], v, i);
                var y: Pair = undefined;
                inline for (0..2) |c| {
                    const f = &voices[v][c];
                    y[c] = odd.soft(if (bells) f.bells.tick(x[c], at, s[5] * 0.01, s[2] * 0.01, rate) else f.coil.tick(x[c], at, s[2] * 0.01, s[3] * 0.01, tap, rate));
                }
                m.out[0].audio.data[v][i] = x + (y - x) * both(s[7] * 0.01);
            };
            bypass(m, in, from, to);
        },
        .mangrove => |*voices| {
            const hz = @exp2(s[0]);
            for (0..in.voices) |v| {
                if (in.asleep >> @intCast(v) & 1 != 0) {
                    for (0..4) |j| @memset(m.out[j].audio.data[v][from..to], both(0));
                    continue;
                }
                for (from..to) |i| {
                    const x = Module.finite(in.get(0, v, i));
                    const at = corner(hz, in, s[4], v, i);
                    var o: [2]odd.VariableQ.Out = undefined;
                    inline for (0..2) |c| o[c] = voices[v][c].tick(x[c], at, s[1] * 0.01, s[2] * 0.01, s[3] * 0.01, rate);
                    m.out[0].audio.data[v][i] = .{ odd.soft(o[0].low), odd.soft(o[1].low) };
                    m.out[1].audio.data[v][i] = .{ odd.soft(o[0].band), odd.soft(o[1].band) };
                    m.out[2].audio.data[v][i] = .{ odd.soft(o[0].high), odd.soft(o[1].high) };
                    m.out[3].audio.data[v][i] = .{ odd.soft(o[0].notch), odd.soft(o[1].notch) };
                }
            }
            bypass(m, in, from, to);
        },
        .toad => |*voices| {
            const base = @exp2(s[0]);
            const fade = 1 - @exp(-1 / (0.02 * rate));
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const g = &voices[v];
                const struck = in.cvAt(2, v, i) >= 0.5;
                if (struck and !g.struck) g.ping = s[3] * 0.01;
                g.struck = struck;
                g.ping -= g.ping * fade;
                const lamp = s[1] * 0.01 + g.ping * 1.6 + finite(in.cvAt(1, v, i)) * s[4] * 0.01;
                const x = Module.finite(in.get(0, v, i));
                var y: Pair = undefined;
                inline for (0..2) |c| y[c] = odd.soft(g.gates[c].tick(x[c], lamp, base, s[2] * 0.01, rate));
                m.out[0].audio.data[v][i] = y;
            };
            bypass(m, in, from, to);
        },
        .walrus => |*voices| {
            const model = m.nearest(0);
            const mode: odd.Studio101.Mode = @fromBackingInt(@intCast(m.nearest(1)));
            const hz = @exp2(s[2]);
            const apart = @exp2(s[3] / 24);
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const x = Module.finite(in.get(0, v, i));
                const at = corner(hz, in, s[6], v, i);
                var y: Pair = undefined;
                inline for (0..2) |c| {
                    const f = &voices[v][c];
                    const reso = s[4] * 0.01;
                    const drive = s[5] * 0.01;
                    y[c] = switch (model) {
                        0 => f[0].tick(x[c], at, reso, drive, mode, rate),
                        // A high pass below and a low pass above: a band, or a hole.
                        1 => f[1].tick(f[0].tick(x[c], at / apart, reso, drive, .high, rate), at * apart, reso, drive, .low, rate),
                        else => (f[0].tick(x[c], at / apart, reso, drive, .low, rate) + f[1].tick(x[c], at * apart, reso, drive, .high, rate)) * 0.7,
                    };
                    y[c] = odd.soft(y[c]);
                }
                m.out[0].audio.data[v][i] = x + (y - x) * both(s[7] * 0.01);
            };
            bypass(m, in, from, to);
        },
        .shale => |*voices| {
            const diode = m.nearest(0) == 1;
            const hz = @exp2(s[1]);
            const reso = s[2] * 0.01;
            const mode: odd.DiodeBand.Mode = @fromBackingInt(@intCast(m.nearest(3)));
            const side = odd.DiodeBand.Side{ .hz = @exp2(s[4]), .sharp = @exp2(s[5]), .mix = s[6] * 0.01 };
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const x = Module.finite(in.get(0, v, i));
                const at = corner(hz, in, s[7], v, i);
                var y: Pair = undefined;
                inline for (0..2) |c| {
                    const f = &voices[v][c];
                    y[c] = odd.soft(if (diode) f.diode.tick(x[c], at, reso, mode, side, rate) else f.ladder.tick(x[c], at, reso, rate));
                }
                m.out[0].audio.data[v][i] = x + (y - x) * both(s[8] * 0.01);
            };
            bypass(m, in, from, to);
        },
        .lamprey => |*voices| {
            const hz = @exp2(s[0]);
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const x = Module.finite(in.get(0, v, i));
                const at = corner(hz, in, s[4], v, i);
                var y: Pair = undefined;
                inline for (0..2) |c| y[c] = odd.soft(voices[v][c].tick(x[c], at, s[1] * 0.01, s[2] * 0.01, s[3] * 0.01, rate) * 1.3);
                m.out[0].audio.data[v][i] = x + (y - x) * both(s[5] * 0.01);
            };
            bypass(m, in, from, to);
        },
        .rainfall => |r| rain(r, m, in, from, to),
        .butte => |*voices| {
            const round = m.nearest(0) == 1;
            const signed = m.nearest(5) == 1;
            const level = s[6] * 0.01;
            for (0..in.voices) |v| for (from..to) |i| {
                const c = &voices[v];
                const faster = @exp2(std.math.clamp(-finite(in.cvAt(1, v, i)) * 2, -8, 8));
                const high = in.cvAt(0, v, i) >= 0.5;
                if (high and !c.high) {
                    c.part = .attack;
                    c.time = 0;
                }
                c.high = high;
                if (round and c.part == .rest) c.part = .attack;
                var done = false;
                const dt = 1000 / rate;
                switch (c.part) {
                    .rest => {},
                    .attack => {
                        c.value = @min(1, c.value + dt / @max(0.02, @exp2(s[1]) * faster));
                        if (c.value >= 1) {
                            c.part = .on;
                            c.time = 0;
                        }
                    },
                    .on => {
                        c.time += dt;
                        // A gate that is still high holds it up.
                        if (c.time >= @exp2(s[2]) * faster and !(high and !round)) c.part = .decay;
                    },
                    .decay => {
                        c.value = @max(0, c.value - dt / @max(0.02, @exp2(s[3]) * faster));
                        if (c.value <= 0) {
                            c.part = .off;
                            c.time = 0;
                            done = true;
                        }
                    },
                    .off => {
                        c.time += dt;
                        if (c.time >= @exp2(s[4]) * faster) c.part = if (round) .attack else .rest;
                    },
                }
                const out: f32 = @floatCast(if (signed) 2 * c.value - 1 else c.value);
                m.out[0].cv.data[v][i] = out * level;
                m.out[1].cv.data[v][i] = @floatFromInt(@intFromBool(done or c.part == .off));
            };
        },
    }
}
/// The voices go in together, and what comes out stands in the first one.
fn rain(r: *Rain, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const s = m.smooth;
    const rate = m.rate;
    const order = m.nearest(0);
    const time = @exp2(s[1]) / 1000 * rate;
    const smear = s[2] * 0.01;
    const back = s[3] * 0.01;
    const tilt = s[4] * 0.01;
    const k = 1 / @max(1, @exp2(s[5]));
    const cross = s[6] * 0.01;
    const reach = r.reach;
    var tune: [bands]f32 = undefined;
    var late: [bands]usize = undefined;
    var keep: [bands]f32 = undefined;
    for (0..bands) |b| {
        const f: f32 = @floatFromInt(b);
        // 70 Hz to 11 kHz, the same number of bands in every octave.
        tune[b] = odd.tangent(70 * @exp2(f * 7.3 / (bands - 1)), rate);
        const place: f32 = switch (order) {
            0 => 1,
            1 => f / (bands - 1),
            2 => 1 - f / (bands - 1),
            else => @mod(f * 0.618 + 0.17, 1),
        };
        late[b] = @intFromFloat(std.math.clamp(time * (1 - smear * 0.9 * (1 - place)), 1, @as(f32, @floatFromInt(reach - 1))));
        keep[b] = std.math.clamp(back * (1 + tilt * (f / (bands - 1) - 0.5)), 0, 0.985);
    }
    for (from..to) |i| {
        var x = both(0);
        for (0..in.voices) |v| x += Module.finite(in.get(0, v, i));
        var wet = [2]f32{ 0, 0 };
        for (0..bands) |b| {
            var heard: [2]f32 = undefined;
            for (0..2) |c| heard[c] = r.line(c, b)[(r.at + reach - late[b]) & (reach - 1)];
            for (&r.sides, 0..) |*side, c| {
                const band = side.filters[b].tick(@as([2]f32, x)[c], tune[b], k).band * k;
                const around = heard[c] + (heard[1 - c] - heard[c]) * cross;
                r.line(c, b)[r.at] = odd.soft(band + around * keep[b]);
                wet[c] += heard[c];
            }
        }
        r.at = (r.at + 1) & (reach - 1);
        const mix = s[7] * 0.01;
        const y = Pair{ odd.soft(wet[0] * 1.3), odd.soft(wet[1] * 1.3) };
        m.out[0].audio.data[0][i] = x + (y - x) * both(mix);
        for (m.out[0].audio.data[1..in.voices]) |*other| other[i] = both(0);
    }
    bypass(m, in, from, to);
}
/// A voice that nobody hears stands still and says nothing.
fn rested(m: *Module, in: *const Module.Inputs, voice: usize, from: usize, to: usize) bool {
    if (in.asleep >> @intCast(voice) & 1 == 0) return false;
    @memset(m.out[0].audio.data[voice][from..to], both(0));
    return true;
}
/// Switched off, what comes in goes out unchanged, with a short way between.
fn bypass(m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const goal: f32 = if (m.off.load(.monotonic)) 0 else 1;
    if (goal == 1 and m.through.value < 0) m.through.value = 1;
    if (goal == 1 and m.through.value == 1) return;
    for (from..to) |i| {
        const share = both(m.through.next(goal, m.rate));
        for (m.out[0].audio.data[0..in.voices], 0..) |*y, v| y[i] = Module.finite(in.get(0, v, i)) * (both(1) - share) + y[i] * share;
    }
}
