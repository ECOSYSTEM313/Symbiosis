//! The bench: what one needs beside a patch that does not make sound of its own. A scope
//! with jacks, a gate that tosses a coin, a recorder for voltages and a clock that
//! listens to another one.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Param = Module.Param;
const both = sig.both;
const Atomic = std.atomic.Value;
const Bench = @This();

pub const Kind = enum { dual_scope, coin_gate, volt_recorder, clock_multiplier };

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

/// The height of the screen of Dual Scope, at each choice of RANGE.
pub const ranges = [_]f32{ 1, 5, 0.2 };
/// Quarter notes in one round of Volt Recorder, at each choice of LENGTH.
const lengths = [_]f64{ 1, 2, 4, 8, 16, 32 };
/// How often Clock Multiplier ticks for one tick of its clock.
const times = [_]f64{ 1, 2, 3, 4, 6, 8 };

const table = std.enums.EnumArray(Kind, Module.Descriptor).init(.{
    .dual_scope = .{ .name = "Dual Scope", .what = "Scope", .words = "oscilloscope scope meter voltmeter tuner frequency view see signal trigger probe", .in = &.{ audio("A"), audio("B"), cv("Trig") }, .out = &.{ audio("A"), audio("B") }, .params = &.{
        curved("TIME MS", 1, 4000, 20),
        range("LEVEL", -100, 100, 0),
        choice("RANGE", &.{ "1", "5", "0.2" }, 0),
        choice("TRIGGER", &.{ "Rising", "Free" }, 0),
    } },
    .coin_gate = .{ .name = "Coin Gate", .what = "Coin toss", .words = "bernoulli gate coin chance random split probability either or branches", .in = &.{ cv("Gate"), cv("Chance") }, .out = &.{ cv("Heads"), cv("Tails") }, .params = &.{
        knob("CHANCE", 50),
        choice("MODE", &.{ "Toss", "Take turns" }, 0),
        choice("OUT", &.{ "As long as the gate", "Stays" }, 0),
    } },
    .volt_recorder = .{ .name = "Volt Recorder", .what = "Voltage recorder", .words = "cv recorder automation loop record gesture knob movement replay reverse", .in = &.{ cv("In"), cv("Rec") }, .out = &.{cv("Out")}, .params = &.{
        choice("BEATS", &.{ "1", "2", "4", "8", "16", "32" }, 2),
        range("SPEED %", -400, 400, 100),
        choice("RECORD", &.{ "Off", "On" }, 0),
    } },
    .clock_multiplier = .{ .name = "Clock Multiplier", .what = "Clock follower", .words = "clock multiplier delay follow tap tempo double triplet swing shift", .in = &.{cv("Clock")}, .out = &.{ cv("Times"), cv("Later") }, .params = &.{
        choice("TIMES", &.{ "x1", "x2", "x3", "x4", "x6", "x8" }, 1),
        range("LATER %", 0, 99, 50),
        range("WIDTH %", 5, 95, 40),
    } },
});
pub fn describe(kind: Kind) *const Module.Descriptor {
    return table.getPtrConst(kind);
}

/// Points across the screen of Dual Scope.
pub const points = 200;
const Scope = struct {
    /// What the screen shows, as the bits of numbers.
    shown: [2][points]Atomic(u32) = @splat(@splat(.init(0))),
    hz: Atomic(u32) = .init(0),
    now: Atomic(u32) = .init(0),
    at: usize = points,
    /// Frames since the last point, since the screen was full, and since the trigger.
    part: f32 = 0,
    idle: f32 = 0,
    since: f32 = 0,
    high: bool = false,
    period: f32 = 0,
};
const length = 8192;
const Record = struct {
    values: [length]f32,
    phase: f64 = 0,
    last: ?usize = null,
};
const Toss = struct { high: bool = false, heads: bool = true, seed: u32 };
const Follow = struct { high: bool = false, since: f32 = 0, period: f32 = 0, met: bool = false };

pub const State = union(Kind) {
    dual_scope: Scope,
    coin_gate: [sig.voices]Toss,
    volt_recorder: *Record,
    clock_multiplier: [sig.voices]Follow,
};

state: State,

pub fn create(alloc: std.mem.Allocator, kind: Kind, id: u32) !*Bench {
    const b = try alloc.create(Bench);
    errdefer alloc.destroy(b);
    b.state = switch (kind) {
        .dual_scope => .{ .dual_scope = .{} },
        .coin_gate => blk: {
            var all: [sig.voices]Toss = undefined;
            for (&all, 0..) |*t, v| t.* = .{ .seed = (id *% 2654435761 +% @as(u32, @intCast(v)) *% 40503) | 1 };
            break :blk .{ .coin_gate = all };
        },
        .volt_recorder => blk: {
            const r = try alloc.create(Record);
            r.* = .{ .values = @splat(0) };
            break :blk .{ .volt_recorder = r };
        },
        .clock_multiplier => .{ .clock_multiplier = @splat(.{}) },
    };
    return b;
}
/// What Volt Recorder has recorded. The audio thread writes into it while RECORD is on,
/// and a song that is saved then has whatever was there in that instant.
pub fn tape(b: *Bench) ?[]f32 {
    return if (b.state == .volt_recorder) &b.state.volt_recorder.values else null;
}
pub fn destroy(b: *Bench, alloc: std.mem.Allocator) void {
    if (b.state == .volt_recorder) alloc.destroy(b.state.volt_recorder);
    alloc.destroy(b);
}

fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}
fn chance(seed: *u32) f32 {
    var x = seed.*;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    seed.* = x;
    return @as(f32, @floatFromInt(x >> 8)) / (1 << 24);
}
fn flag(on: bool) f32 {
    return @floatFromInt(@intFromBool(on));
}

pub fn process(b: *Bench, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate: f32 = @floatCast(m.rate);
    switch (b.state) {
        .dual_scope => |*x| {
            const step = @max(1, @exp2(s[0]) / 1000 * rate / points);
            const level = s[1] * 0.01 * ranges[@intCast(m.nearest(2))];
            const free = m.nearest(3) == 1;
            const own = in.count[2] > 0;
            for (from..to) |i| {
                const a = finite(in.cvAt(0, 0, i));
                const other = finite(in.cvAt(1, 0, i));
                const watched = if (own) finite(in.cvAt(2, 0, i)) else a;
                const high = watched > (if (own) 0.5 else level);
                const rose = high and !x.high;
                x.high = high;
                x.since += 1;
                if (rose) {
                    // The pitch is read between risings, a little smoothed.
                    if (x.since > 2) x.period = if (x.period > 0 and @abs(x.since - x.period) < 0.1 * x.period) x.period + 0.2 * (x.since - x.period) else x.since;
                    x.since = 0;
                }
                if (x.since > 2 * rate) x.period = 0;
                if (x.at >= points) {
                    x.idle += 1;
                    // With no trigger in sight it draws all the same.
                    if (free or rose or x.idle > @max(rate / 8, step * points)) {
                        x.at = 0;
                        x.part = step;
                        x.idle = 0;
                    }
                }
                if (x.at < points) {
                    x.part += 1;
                    if (x.part >= step) {
                        x.part -= step;
                        x.shown[0][x.at].store(@bitCast(a), .monotonic);
                        x.shown[1][x.at].store(@bitCast(other), .monotonic);
                        x.at += 1;
                    }
                }
                for (0..in.voices) |v| {
                    m.out[0].audio.data[v][i] = Module.finite(in.get(0, v, i));
                    m.out[1].audio.data[v][i] = Module.finite(in.get(1, v, i));
                }
            }
            x.hz.store(@bitCast(if (x.period > 0) rate / x.period else 0), .monotonic);
            if (to > from) x.now.store(@bitCast(finite(in.cvAt(0, 0, to - 1))), .monotonic);
        },
        .coin_gate => |*voices| {
            const turns = m.nearest(1) == 1;
            const stays = m.nearest(2) == 1;
            for (0..in.voices) |v| for (from..to) |i| {
                const t = &voices[v];
                const gate = finite(in.cvAt(0, v, i));
                const high = gate >= 0.5;
                if (high and !t.high) {
                    const heads = std.math.clamp(s[0] * 0.01 + finite(in.cvAt(1, v, i)), 0, 1);
                    t.heads = if (turns) !t.heads else chance(&t.seed) < heads;
                }
                t.high = high;
                const value = if (stays) 1 else if (high) gate else 0;
                m.out[0].cv.data[v][i] = if (t.heads) value else 0;
                m.out[1].cv.data[v][i] = if (t.heads) 0 else value;
            };
        },
        .volt_recorder => |r| {
            const beats = lengths[@intCast(m.nearest(0))];
            const speed: f64 = s[1] * 0.01;
            const knobbed = m.nearest(2) == 1;
            for (from..to) |i| {
                if (ctx.playing) {
                    const at = (ctx.position + ctx.increment * @as(f64, @floatFromInt(i))) / (960 * beats);
                    r.phase = at - @floor(at);
                } else {
                    r.phase += ctx.tempo / 60 / beats / m.rate;
                    r.phase -= @floor(r.phase);
                }
                const x = finite(in.cvAt(0, 0, i));
                var out = x;
                if (knobbed or in.cvAt(1, 0, i) >= 0.5) {
                    const at: usize = @min(length - 1, @as(usize, @intFromFloat(r.phase * length)));
                    // What was passed since the last frame gets the same value.
                    var k = if (r.last) |last| (last + 1) % length else at;
                    var left: usize = 64;
                    while (k != at and left > 0) : (left -= 1) {
                        r.values[k] = x;
                        k = (k + 1) % length;
                    }
                    r.values[at] = x;
                    r.last = at;
                } else {
                    r.last = null;
                    const where = r.phase * speed;
                    const at = (where - @floor(where)) * length;
                    const low: usize = @min(length - 1, @as(usize, @intFromFloat(at)));
                    const share: f32 = @floatCast(at - @floor(at));
                    out = r.values[low] + (r.values[(low + 1) % length] - r.values[low]) * share;
                }
                for (0..in.voices) |v| m.out[0].cv.data[v][i] = out;
            }
        },
        .clock_multiplier => |*voices| {
            const many: f32 = @floatCast(times[@intCast(m.nearest(0))]);
            const later = s[1] * 0.01;
            const width = s[2] * 0.01;
            for (0..in.voices) |v| for (from..to) |i| {
                const f = &voices[v];
                const high = in.cvAt(0, v, i) >= 0.5;
                f.since += 1;
                if (high and !f.high) {
                    // The first tick says nothing about the pace, and neither does one
                    // that comes after a rest: the next one does.
                    f.period = if (f.met and f.since < 8 * rate and (f.period == 0 or f.since < 4 * f.period)) f.since else 0;
                    f.met = true;
                    f.since = 0;
                }
                f.high = high;
                var one: f32 = flag(high);
                var two: f32 = 0;
                // A clock that has stopped is not guessed at for long.
                if (f.period > 0 and f.since < 1.5 * f.period) {
                    const at = f.since / f.period;
                    const fine = at * many;
                    one = flag(fine - @floor(fine) < width and at < 1.05);
                    const past = at - later;
                    two = flag(past - @floor(past) < width);
                }
                m.out[0].cv.data[v][i] = one;
                m.out[1].cv.data[v][i] = two;
            };
        },
    }
}
