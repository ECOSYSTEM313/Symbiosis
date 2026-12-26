//! What the West Coast made of a synthesizer, as modules of the rack: a wave
//! folder and a low-pass gate, which sound goes through, and a slope and a
//! source of random voltages, which move other things. Each works on all
//! voices at once. The oscillators of that sort stand with the other
//! oscillators.
const std = @import("std");
const synth = @import("synth");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Param = Module.Param;
const Pair = sig.Pair;
const both = sig.both;
const West = @This();

pub const Kind = enum { fiddlehead, moonflower, foothills, dandelion };

/// Clock divisions of Dandelion, in beats.
const beats = [_]f64{ 0.125, 0.25, 0.5, 1, 2, 4 };
const division_names = [_][]const u8{ "Off", "1/32", "1/16", "1/8", "1/4", "1/2", "1 bar" };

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

const table = std.enums.EnumArray(Kind, Module.Descriptor).init(.{
    .fiddlehead = .{ .name = "Fiddlehead", .what = "Wave folder", .words = "wavefolder serge wave multiplier buchla 259 timbre shaper west coast", .in = &.{ audio("In"), cv("Fold") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODEL", &synth.fold.names, 0),
        knob("FOLD", 30),
        range("CV AMT", -100, 100, 50),
        range("SYMMETRY", -100, 100, 0),
        curved("TONE HZ", 200, 20000, 20000),
        knob("MIX", 100),
    } },
    .moonflower = .{ .name = "Moonflower", .what = "Low-pass gate", .words = "lpg buchla 292 vactrol optical pluck bongo strike west coast", .in = &.{ audio("In"), cv("CV"), cv("Strike"), cv("Velo") }, .out = &.{audio("Out")}, .params = &.{
        choice("MODE", &.{ "Both", "Filter", "Amp" }, 0),
        choice("CELL", &.{ "Optical", "Diode" }, 0),
        knob("OPEN", 70),
        range("CV AMT", -100, 100, 100),
        knob("STRIKE", 70),
        curved("DECAY MS", 20, 5000, 400),
        knob("RESO", 10),
        knob("VELO", 50),
    } },
    .foothills = .{ .name = "Foothills", .what = "Slope generator", .words = "function serge dusg maths rampage envelope lfo slew portamento rise fall", .in = &.{ cv("In"), cv("Trig"), cv("Time") }, .out = &.{ cv("Out"), cv("Rise end"), cv("End") }, .params = &.{
        choice("MODE", &.{ "Trigger", "Cycle", "Hold", "Slew" }, 0),
        curved("RISE MS", 1, 60000, 10),
        curved("FALL MS", 1, 60000, 400),
        range("CURVE", -100, 100, 40),
        range("LEVEL", -100, 100, 100),
        range("TIME CV", -100, 100, 50),
        choice("RANGE", &.{ "0 to 1", "-1 to 1" }, 0),
    } },
    .dandelion = .{ .name = "Dandelion", .what = "Random voltages", .words = "source of uncertainty buchla 266 marbles wogglebug sample hold turing quantize gate", .in = &.{ cv("Clock"), cv("Reset"), cv("Spread") }, .out = &.{ cv("Stepped"), cv("Smooth"), cv("Walk"), cv("Gate") }, .params = &.{
        choice("SYNC", &division_names, 3),
        .{ .name = "RATE HZ", .min = 5, .max = 5000, .initial = 400, .log = true, .digits = 2 },
        knob("SPREAD", 100),
        range("BIAS", -100, 100, 0),
        choice("SCALE", &synth.Uncertainty.scale_names, 0),
        range("OCTAVES", 1, 5, 1),
        range("LOOP", 0, synth.Uncertainty.longest, 0),
        knob("CHANGE", 0),
        knob("SMOOTH", 100),
        knob("CHANCE", 50),
        range("SEED", 0, 999, 1),
    } },
});
pub fn describe(kind: Kind) *const Module.Descriptor {
    return table.getPtrConst(kind);
}

const Fold = struct {
    folder: synth.fold.Folder = .{},
    /// What the blocker of standing voltage and the tone keep.
    in: f32 = 0,
    out: f32 = 0,
    low: f32 = 0,

    fn tick(f: *Fold, model: synth.fold.Model, x: f32, amount: f32, lean: f32, tone: f32, rate: f32) f32 {
        const y = f.folder.tick(model, x, amount, lean);
        f.out = y - f.in + (1 - std.math.tau * 8 / rate) * f.out;
        f.in = y;
        f.low += (f.out - f.low) * tone;
        return std.math.clamp(f.low, -1, 1);
    }
};
const Gate = struct {
    core: synth.Lpg = .{},
    struck: bool = false,
};
const Clocked = struct {
    core: synth.Uncertainty = .{},
    /// Where the free clock is, and whether the jacks were high.
    phase: f64 = 1,
    clock: bool = false,
    reset: bool = false,
};
pub const State = union(Kind) {
    fiddlehead: [sig.voices][2]Fold,
    moonflower: [sig.voices]Gate,
    foothills: [sig.voices]synth.Slope,
    dandelion: [sig.voices]Clocked,
};

state: State,

pub fn create(alloc: std.mem.Allocator, kind: Kind) !*West {
    const w = try alloc.create(West);
    w.state = switch (kind) {
        .fiddlehead => blk: {
            synth.fold.prepare();
            break :blk .{ .fiddlehead = @splat(@splat(.{})) };
        },
        .moonflower => .{ .moonflower = @splat(.{}) },
        .foothills => .{ .foothills = @splat(.{}) },
        .dandelion => .{ .dandelion = @splat(.{}) },
    };
    return w;
}

fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}

pub fn process(w: *West, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    switch (w.state) {
        .fiddlehead => |*voices| {
            const model: synth.fold.Model = @fromBackingInt(@intCast(m.nearest(0)));
            const hz = @exp2(s[4]);
            // All the way up, nothing is taken away.
            const tone = if (hz >= 19999) 1 else 1 - @exp(-std.math.tau * @min(hz, rate * 0.45) / rate);
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const amount = s[1] * 0.01 + finite(in.cvAt(1, v, i)) * s[2] * 0.01;
                const x = Module.finite(in.get(0, v, i));
                const pair = &voices[v];
                const left = pair[0].tick(model, x[0], amount, s[3] * 0.01, tone, rate);
                const right = pair[1].tick(model, x[1], amount, s[3] * 0.01, tone, rate);
                const mix = s[5] * 0.01;
                m.out[0].audio.data[v][i] = x + (Pair{ left, right } - x) * both(mix);
            };
            bypass(m, in, from, to);
        },
        .moonflower => |*voices| {
            const p = synth.Lpg.Params{ .mode = @fromBackingInt(@intCast(m.nearest(0))), .cell = @fromBackingInt(@intCast(m.nearest(1))), .decay = @exp2(s[5]) / 1000, .reso = s[6] * 0.01 };
            // Without a cable there is no key that could be hit harder or softer.
            const touch = if (in.count[3] == 0) 0 else s[7] * 0.01;
            for (0..in.voices) |v| if (rested(m, in, v, from, to)) continue else for (from..to) |i| {
                const g = &voices[v];
                const hard = 1 - touch + touch * std.math.clamp(finite(in.cvAt(3, v, i)), 0, 1);
                const struck = in.cvAt(2, v, i) >= 0.5;
                if (struck and !g.struck) g.core.strike(s[4] * 0.01 * hard);
                g.struck = struck;
                const control = s[2] * 0.01 + finite(in.cvAt(1, v, i)) * s[3] * 0.01 * hard;
                m.out[0].audio.data[v][i] = g.core.tick(&p, Module.finite(in.get(0, v, i)), control, rate);
            };
            bypass(m, in, from, to);
        },
        .foothills => |*voices| {
            const level = s[4] * 0.01;
            const lopsided = m.nearest(6) == 1;
            for (0..in.voices) |v| for (from..to) |i| {
                // One unit of the cable is four octaves at the end of the knob.
                const faster = @exp2(std.math.clamp(-finite(in.cvAt(2, v, i)) * s[5] * 0.04, -12, 12));
                const p = synth.Slope.Params{ .mode = @fromBackingInt(@intCast(m.nearest(0))), .rise = @exp2(s[1]) / 1000 * faster, .fall = @exp2(s[2]) / 1000 * faster, .curve = s[3] * 0.01 };
                const o = voices[v].tick(&p, in.cvAt(1, v, i) >= 0.5, in.cvAt(0, v, i), rate);
                // What is slowed down keeps its own range.
                const value = if (lopsided and p.mode != .slew) o.value * 2 - 1 else o.value;
                m.out[0].cv.data[v][i] = value * level;
                m.out[1].cv.data[v][i] = @floatFromInt(@intFromBool(o.falling));
                m.out[2].cv.data[v][i] = @floatFromInt(@intFromBool(o.done));
            };
        },
        .dandelion => |*voices| {
            var p = synth.Uncertainty.Params{ .bias = s[3] * 0.01, .scale = @fromBackingInt(@intCast(m.nearest(4))), .range = @floatFromInt(m.nearest(5)), .loop = @intCast(m.nearest(6)), .change = s[7] * 0.01, .smooth = s[8] * 0.01, .chance = s[9] * 0.01 };
            const sync: usize = @intCast(m.nearest(0));
            const hz = @exp2(s[1]) * 0.01;
            const cycle = if (sync > 0) beats[sync - 1] else 1;
            for (0..in.voices) |v| for (from..to) |i| {
                const c = &voices[v];
                // Each voice has numbers of its own.
                p.seed = @intCast(m.nearest(10) + @as(i32, @intCast(v)) * 1009);
                p.spread = std.math.clamp(s[2] * 0.01 + finite(in.cvAt(2, v, i)), 0, 1);
                const reset = in.cvAt(1, v, i) >= 0.5;
                if (reset and !c.reset) {
                    c.core.restart(p.seed);
                    c.phase = 1;
                }
                c.reset = reset;
                var tick = false;
                if (in.count[0] > 0) {
                    const clock = in.cvAt(0, v, i) >= 0.5;
                    tick = clock and !c.clock;
                    c.clock = clock;
                } else if (sync > 0 and ctx.playing) {
                    const at = @mod((ctx.position + ctx.increment * @as(f64, @floatFromInt(i))) / (960 * cycle), 1);
                    tick = at < c.phase or c.phase >= 1;
                    c.phase = at;
                } else {
                    const step = if (sync > 0) ctx.tempo / 60 / cycle / rate else hz / rate;
                    if (c.phase >= 1) {
                        tick = true;
                        c.phase = @mod(c.phase, 1);
                    }
                    c.phase += step;
                }
                const o = c.core.next(&p, tick, rate);
                m.out[0].cv.data[v][i] = o.stepped;
                m.out[1].cv.data[v][i] = o.smooth;
                m.out[2].cv.data[v][i] = o.walk;
                m.out[3].cv.data[v][i] = @floatFromInt(@intFromBool(o.gate));
            };
        },
    }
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
    // A glide starts at its first goal, which has to be this one.
    if (goal == 1 and m.through.value < 0) m.through.value = 1;
    if (goal == 1 and m.through.value == 1) return;
    for (from..to) |i| {
        const share = both(m.through.next(goal, m.rate));
        for (m.out[0].audio.data[0..in.voices], 0..) |*y, v| y[i] = Module.finite(in.get(0, v, i)) * (both(1) - share) + y[i] * share;
    }
}
