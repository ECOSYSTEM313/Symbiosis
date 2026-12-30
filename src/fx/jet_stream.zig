//! Jet Stream: two flangers in one, each after one of five old machines, and four ways
//! to put them together. A copy of the sound runs a few milliseconds behind it, and the
//! two dig a comb of notches into each other, which moves as the distance does.
//!
//! With MIX at 50 the sound and its copies are equally loud, so the notches go all the
//! way down. The tape machine has two reels: one is held back a little, so that the
//! other can overtake it. Whatever does not go through that machine then waits as well,
//! and `behind` says for how long.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const JetStream = @This();

pub const Model = enum {
    tape_tz,
    ada_1024,
    mistress,
    mxr_117,
    sbf_325,
    pub const names = [_][]const u8{ "Tape TZ", "A/DA 1024", "Mistress", "MXR 117", "SBF-325" };
    /// The nearest and the farthest that the copy gets, in milliseconds, and how much
    /// treble it keeps. A chip with a slower clock keeps less, down to `least` of it.
    const Make = struct { near: f32, far: f32, cut: f32, least: f32 = 1, most: f32 = 1 };
    fn make(m: Model) Make {
        return switch (m) {
            .tape_tz => .{ .near = 0, .far = 2 * reel_ms, .cut = 11500 },
            .ada_1024 => .{ .near = 0.4, .far = 11.5, .cut = 7200, .least = 0.45, .most = 1.15 },
            .mistress => .{ .near = 0.6, .far = 8.5, .cut = 5400, .least = 0.4, .most = 1.05 },
            .mxr_117 => .{ .near = 0.7, .far = 10.5, .cut = 6400, .least = 0.42, .most = 1.1 },
            .sbf_325 => .{ .near = 0.5, .far = 14, .cut = 13500 },
        };
    }
};
pub const Routing = enum {
    series,
    parallel,
    split,
    cross_fb,
    pub const names = [_][]const u8{ "Series", "Parallel", "Split L/R", "Cross FB" };
};
pub const Shape = enum {
    triangle,
    sine,
    log_sweep,
    random,
    pub const names = [_][]const u8{ "Triangle", "Sine", "Log", "Random" };
};
pub const Color = enum {
    clean,
    jfet,
    class_a_1073,
    triode,
    germanium,
    pub const names = [_][]const u8{ "Clean", "JFET A/DA", "1073 Class-A", "Triode", "Germanium" };
    pub fn circuit(c: Color) ?studio.Circuit {
        return switch (c) {
            .clean => null,
            .jfet => .jfet,
            .class_a_1073 => .class_a_1073,
            .triode => .triode,
            .germanium => .germanium,
        };
    }
};
/// How far the first reel of the tape machine is held back.
const reel_ms = 2.66;
fn reel(rate: f32) usize {
    return @intFromFloat(@round(reel_ms * 0.001 * rate));
}
/// Frames between two looks at the wave. In between, the copy moves evenly.
const pace = 8;

fn chosen(name: []const u8, comptime names: []const []const u8, initial: i32) d.Param {
    var p = d.choice(name, names, initial);
    // The sound comes out later with the tape machine.
    p.fixed = true;
    return p;
}
pub const info = Info{
    .name = "Jet Stream",
    .what = "Dual vintage flanger",
    .words = "flanger dual vintage tape thru zero through zero bbd ada electric mistress mxr m117 roland sbf-325 eventide instant jet comb chorus",
    .cv = "Manual",
    .mix = 50,
    .params = &.{
        chosen("MODEL A", &Model.names, 0),
        chosen("MODEL B", &Model.names, 1),
        chosen("ROUTING", &Routing.names, 0),
        d.choice("LFO SHAPE", &Shape.names, 0),
        .{ .name = "RATE A", .min = 5, .max = 1200, .initial = 32, .log = true, .digits = 2 },
        d.knob("DEPTH A", 65),
        d.knob("MANUAL A", 35),
        d.range("REGEN A", -98, 98, 55),
        .{ .name = "RATE B", .min = 5, .max = 1200, .initial = 48, .log = true, .digits = 2 },
        d.knob("DEPTH B", 55),
        d.knob("MANUAL B", 45),
        d.range("REGEN B", -98, 98, -45),
        d.range("PHASE B", 0, 360, 180),
        d.range("CROSS FB", -90, 90, 20),
        d.range("ENV MOD", -100, 100, 15),
        d.choice("COLOR", &Color.names, 1),
        d.choice("SYNC A", &d.sync_names, 0),
        d.choice("SYNC B", &d.sync_names, 0),
        d.knob("BALANCE", 50),
        d.range("STEREO", 0, 180, 45),
        d.curved("LOW CUT", 20, 2000, 80),
    },
};

/// A setting on its way to where the knob is.
const Slow = struct {
    now: f32 = std.math.nan(f32),
    goal: f32 = 0,
    fn next(s: *Slow, reach: f32) f32 {
        s.now = if (std.math.isNan(s.now) or @abs(s.goal - s.now) < 0.0001) s.goal else s.now + (s.goal - s.now) * reach;
        return s.now;
    }
};
/// The sound itself, held back by whole frames. A new distance is faded over to.
const Wait = struct {
    line: d.Line,
    now: usize = 0,
    old: usize = 0,
    turn: f32 = 1,
    fn to(w: *Wait, frames: usize) void {
        if (frames == w.now) return;
        w.old = w.now;
        w.now = frames;
        w.turn = 0;
    }
    fn tick(w: *Wait, x: Pair) Pair {
        w.line.push(x);
        const y = w.line.tap(w.now);
        if (w.turn >= 1) return y;
        w.turn += 1.0 / 256.0;
        const before = w.line.tap(w.old);
        return before + (y - before) * both(@min(1, w.turn));
    }
};
const Engine = struct {
    line: d.Line,
    model: Model = .tape_tz,
    lfo: d.Lfo = .{},
    /// Where on its wave it starts, and how much later the right side is.
    ahead: f32 = 0,
    apart: f32 = 0,
    depth: Slow = .{},
    manual: Slow = .{},
    regen: Slow = .{},
    cross: Slow = .{},
    gain: Slow = .{},
    /// The two that go round, held to what is safe.
    round: f32 = 0,
    over: f32 = 0,
    /// The copy of the tape machine is upside down when it is fed back that way.
    sign: Slow = .{},
    /// Frames to the copy on each side, and how they change with each frame.
    far: Pair = both(-1),
    step: Pair = both(0),
    keep: f32 = 1,
    warm: Pair = both(0),
    low: d.Svf = .{},
    /// What goes round.
    back: Pair = both(0),

    /// Once every few frames.
    fn look(e: *Engine, shape: Shape, push: f32, reach: f32, rate: f32) void {
        const make = e.model.make();
        const depth = e.depth.next(reach);
        const center = std.math.clamp(e.manual.next(reach) + push, 0, 1);
        // Together they never give back more than they got.
        const regen = e.regen.next(reach);
        const cross = e.cross.next(reach);
        const held = @min(1, 0.98 / @max(0.01, @abs(regen) + @abs(cross)));
        e.round = regen * held;
        e.over = cross * held;
        _ = e.gain.next(reach);
        e.sign.goal = if (e.model == .tape_tz and e.regen.goal < 0) -1 else 1;
        _ = e.sign.next(reach);

        var goal: [2]f32 = undefined;
        for (&goal, [_]f32{ 0, e.apart + @as(f32, if (e.model == .sbf_325) 0.25 else 0) }) |*to, later| {
            const at = e.ahead + later;
            const wave = switch (shape) {
                .triangle => e.lfo.at(1, at),
                .sine => e.lfo.at(0, at),
                .log_sweep => (@exp2(e.lfo.at(1, at) + 1) - 1) * (2.0 / 3.0) - 1,
                .random => e.lfo.at(6, at),
            };
            const x = std.math.clamp(center + wave * depth * 0.5, 0, 1);
            // The reels drift past each other evenly, and halfway they meet. The clock of
            // a chip goes by ratios.
            const frames = if (e.model == .tape_tz) @as(f32, @floatFromInt(2 * reel(rate))) * x else make.near * @exp(x * @log(make.far / make.near)) * 0.001 * rate;
            to.* = @max(1, frames);
        }
        if (e.far[0] < 0) e.far = goal;
        // Reels are heavy.
        const glide: f32 = if (e.model == .tape_tz) d.reach(12, rate / pace) else 1;
        e.step = (@as(Pair, goal) - e.far) * both(glide / pace);
        const ms = (e.far[0] + e.far[1]) * 500 / rate;
        e.keep = d.corner(make.cut * std.math.clamp(3 / @max(0.8, ms), make.least, make.most), rate);
    }
    fn tick(e: *Engine, x: Pair, other: Pair, low: *const d.Svf.Setup) Pair {
        e.lfo.next();
        e.far += e.step;
        e.line.push(x + soft(e.back * both(e.round) + other * both(e.over)));
        const y = e.line.apart(e.far);
        e.warm += (y - e.warm) * both(e.keep);
        // The bass goes round only once, so that it stays firm.
        e.back = e.low.tick(low, e.warm);
        return switch (e.model) {
            .tape_tz => y * both(e.sign.now),
            .sbf_325 => e.warm * Pair{ 1, -1 },
            else => e.warm,
        };
    }
};
/// Straight for usual levels, and never more than 2.5.
fn soft(x: Pair) Pair {
    const u = d.limit(x * both(0.4), 3);
    return u * (both(27) + u * u) / (both(27) + both(9) * u * u) * both(2.5);
}

a: Engine,
b: Engine,
/// The sound as it came, the one that the first engine gets, and the one for the second.
clean: Wait,
first: Wait,
second: Wait,
routing: Routing = .series,
shape: Shape = .triangle,
rate: f32,
reach: f32 = 1,
low: d.Svf.Setup = .{},
follow: f32 = 0,
env: f32 = 0,
rise: f32 = 0.01,
fall: f32 = 0.001,
curves: *const [studio.Circuit.count]studio.Curve,
stage: studio.Stage,
color: Color = .clean,
even: Pair = both(0),
settle: f32 = 0,
count: usize = 0,
late: Pair = both(0),

pub fn init(alloc: std.mem.Allocator, rate: f32) !JetStream {
    var lines: [5]d.Line = undefined;
    var n: usize = 0;
    errdefer for (lines[0..n]) |*l| l.deinit(alloc);
    for (&lines, [_]f32{ 0.015, 0.015, 0.006, 0.003, 0.003 }) |*l, seconds| {
        l.* = try .init(alloc, rate * seconds);
        n += 1;
    }
    const curves = studio.curves();
    return .{
        .a = .{ .line = lines[0] },
        .b = .{ .line = lines[1] },
        .clean = .{ .line = lines[2] },
        .first = .{ .line = lines[3] },
        .second = .{ .line = lines[4] },
        .rate = rate,
        .curves = curves,
        .stage = .{ .curve = &curves[0] },
    };
}
pub fn deinit(s: *JetStream, alloc: std.mem.Allocator) void {
    for ([_]*d.Line{ &s.a.line, &s.b.line, &s.clean.line, &s.first.line, &s.second.line }) |l| l.deinit(alloc);
}
/// How long the sound waits before the first engine, and before the second behind it.
fn waits(p: Reader(info.params), rate: f32) [2]usize {
    const a = p.pick("MODEL A") == @backingInt(Model.tape_tz);
    const b = p.pick("MODEL B") == @backingInt(Model.tape_tz);
    if (p.pick("ROUTING") == @backingInt(Routing.series)) return .{ if (a) reel(rate) else 0, if (b) reel(rate) else 0 };
    // Side by side, both wait for the one that has to.
    return .{ if (a or b) reel(rate) else 0, 0 };
}
pub fn behind(p: Reader(info.params), rate: f32) u32 {
    const w = waits(p, rate);
    return @intCast(w[0] + w[1]);
}
pub fn begin(s: *JetStream, p: Reader(info.params), c: *const Clock) void {
    s.rate = c.rate;
    s.reach = d.reach(30, c.rate / pace);
    s.routing = @fromBackingInt(@intCast(p.pick("ROUTING")));
    s.shape = @fromBackingInt(@intCast(p.pick("LFO SHAPE")));
    const cross: f32 = if (s.routing == .cross_fb) p.part("CROSS FB") * 0.5 else 0;
    const balance = p.part("BALANCE");
    inline for (.{ &s.a, &s.b }, .{ " A", " B" }) |e, side| {
        e.model = @fromBackingInt(@intCast(p.pick("MODEL" ++ side)));
        e.lfo.begin(c, p.get("RATE" ++ side), p.pick("SYNC" ++ side));
        e.depth.goal = p.part("DEPTH" ++ side);
        e.manual.goal = p.part("MANUAL" ++ side);
        e.regen.goal = p.part("REGEN" ++ side);
        e.cross.goal = cross;
        e.apart = p.get("STEREO") / 360;
    }
    s.a.gain.goal = @min(1, 2 - 2 * balance);
    s.b.gain.goal = @min(1, 2 * balance);
    s.b.ahead = p.get("PHASE B") / 360;
    s.follow = p.part("ENV MOD") * 0.45;
    s.rise = d.reach(8, c.rate);
    s.fall = d.reach(140, c.rate);
    s.settle = d.corner(8, c.rate);
    s.low = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    const w = waits(p, c.rate);
    s.first.to(w[0]);
    s.second.to(w[1]);
    s.clean.to(w[0] + w[1]);
    const color: Color = @fromBackingInt(@intCast(p.pick("COLOR")));
    if (color == s.color) return;
    s.color = color;
    if (color.circuit()) |k| {
        s.stage = .{ .curve = &s.curves[@backingInt(k)] };
        s.stage.set(k, 0, c.rate);
    }
}
pub fn tick(s: *JetStream, in: Pair, _: Pair, cv: f32) Pair {
    const loud = 0.5 * (@abs(in[0]) + @abs(in[1]));
    s.env += (loud - s.env) * (if (loud > s.env) s.rise else s.fall);
    if (s.count == 0) {
        const push = s.env * s.follow + cv * 0.35;
        s.a.look(s.shape, push, s.reach, s.rate);
        s.b.look(s.shape, push, s.reach, s.rate);
    }
    s.count = (s.count + 1) % pace;

    s.late = s.clean.tick(in);
    var x = in;
    if (s.color != .clean) {
        x = s.stage.tick(in * both(1.5)) * both(1.0 / 1.5);
        s.even += (x - s.even) * both(s.settle);
        x -= s.even;
    }
    const base = s.first.tick(x);
    const ga = both(s.a.gain.now);
    const gb = both(s.b.gain.now);
    // The machine with two reels moves its copy around the sound that waits. The others
    // are always behind the sound that they get, so theirs has waited already.
    const xa = if (s.a.model == .tape_tz) x else base;
    // All of it, as it should be heard with MIX in the middle, and twice as loud.
    const all = switch (s.routing) {
        .series => blk: {
            const half = both(std.math.sqrt1_2);
            const one = (base + ga * s.a.tick(xa, both(0), &s.low)) * half;
            const late = s.second.tick(one);
            break :blk (late + gb * s.b.tick(one, both(0), &s.low)) * both(std.math.sqrt2);
        },
        .parallel, .cross_fb => blk: {
            const xb = if (s.b.model == .tape_tz) x else base;
            const back = s.a.back;
            const ya = s.a.tick(xa, s.b.back, &s.low);
            const yb = s.b.tick(xb, back, &s.low);
            break :blk base + (ya * ga + yb * gb) / @sqrt(ga * ga + gb * gb);
        },
        .split => blk: {
            const xb = if (s.b.model == .tape_tz) x else base;
            const ya = s.a.tick(both(xa[0]), both(0), &s.low);
            const yb = s.b.tick(both(xb[1]), both(0), &s.low);
            break :blk base + Pair{ (ya * ga)[0], (yb * gb)[1] };
        },
    };
    // The sound itself is added after this.
    return all - s.late;
}
pub fn dry(s: *const JetStream, _: Pair) Pair {
    return s.late;
}
