//! The marsh, where things come in twos, fours and swarms: a burst of hits for
//! every trigger, a melody that chooses its next note by the one before, four legs
//! of one slow wave, and two filters that are tied to each other. Each works on
//! all voices at once.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Works = @import("works.zig");
const Wilds = @import("wilds.zig");
const Wing = Wilds.Wing;
const Param = Module.Param;
const Beat = Works.Beat;
const lot = Works.lot;
const Pair = sig.Pair;
const both = sig.both;
const Marsh = @This();

pub const Kind = enum { burst_gate, melody_walker, quad_phase_lfo, twin_tied_filter };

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

/// Notes of Melody Walker. They are drawn on the panel and not turned.
pub const notes = 16;
pub const first_note = 15;
const bower_params = blk: {
    var a: [first_note + notes]Param = undefined;
    a[0] = choice("SYNC", &Works.division_names, 2);
    a[1] = Works.rate_hz;
    a[2] = choice("RULE", &.{ "Chain", "Growth" }, 0);
    a[3] = range("CHOICES", 2, notes, 8);
    a[4] = knob("STAY", 10);
    a[5] = knob("LEAP", 25);
    a[6] = knob("HOME", 15);
    a[7] = knob("GROWTH", 85);
    a[8] = range("PHRASE", 0, 64, 16);
    a[9] = knob("REPEAT", 50);
    a[10] = knob("REST", 15);
    a[11] = knob("LENGTH", 50);
    a[12] = choice("SCALE", &Works.scale_names, 0);
    a[13] = choice("ROOT", &Works.root_names, 0);
    a[14] = range("SEED", 0, 999, 1);
    const given = [notes]i32{ 0, 3, 7, 10, 12, 15, 19, 22, 24, 17, 14, 5, 2, -2, -5, -12 };
    for (given, 0..) |n, i| a[first_note + i] = .{ .name = std.fmt.comptimePrint("NOTE {d}", .{i + 1}), .min = -24, .max = 24, .initial = n, .hidden = true };
    break :blk a;
};

/// Quad Phase LFO's saved divisions start at a sixteenth.
const rounds = Works.beats[1..];
const round_names = [_][]const u8{"Off"} ++ Works.division_names[2..].*;
pub const legs = 4;

const table = blk: {
    @setEvalBranchQuota(20000);
    break :blk std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .burst_gate = .{ .name = "Burst Gate", .what = "Burst of hits", .words = "burst generator ratchet roll flam trigger repeat bouncing ball drum fill clock", .in = &.{ cv("Trig"), cv("Hits"), cv("Time") }, .out = &.{ cv("Pulse"), cv("Level"), cv("Busy"), cv("End") }, .params = &.{
            range("HITS", 1, 32, 5),
            choice("SYNC", &Works.division_names, 0),
            curved("GAP MS", 2, 2000, 90),
            range("HURRY", -100, 100, 0),
            range("FADE", -100, 100, 40),
            knob("CHANCE", 100),
            knob("SCATTER", 0),
            range("WIDTH", 1, 95, 40),
            range("TIME CV", -100, 100, 50),
            choice("MODE", &.{ "Start anew", "Let finish", "While held" }, 0),
        } },
        .melody_walker = .{ .name = "Melody Walker", .what = "Wandering melody", .words = "markov chain logistic map chaos random generative sequencer probability melody turing marbles", .in = &.{ cv("Clock"), cv("Reset"), cv("Add"), cv("Leap") }, .out = &.{ cv("Pitch"), cv("Gate"), cv("Value"), cv("Phrase") }, .params = &bower_params },
        .quad_phase_lfo = .{ .name = "Quad Phase LFO", .what = "Four phases", .words = "quadrature oscillator lfo batumi 281 quad phase harmonic divide multiply modulation", .in = &.{ cv("Rate"), cv("Reset") }, .out = &.{ cv("A"), cv("B"), cv("C"), cv("D"), cv("Round") }, .params = &.{
            choice("SYNC", &round_names, 0),
            .{ .name = "RATE HZ", .min = 1, .max = 100000, .initial = 50, .log = true, .digits = 2 },
            range("CV AMT", -100, 100, 50),
            choice("LEGS", &Leg.names, 0),
            knob("APART", 25),
            choice("WAVE", &Leg.waves, 0),
            range("LEAN", -100, 100, 0),
            knob("AMOUNT", 100),
            choice("RANGE", &.{ "-1 to 1", "0 to 1" }, 0),
        } },
        .twin_tied_filter = .{ .name = "Twin Tied Filter", .what = "Two tied filters", .words = "dual filter linked pair coupled serial parallel twin peaks bandpass vcf resonance stereo formant", .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Apart") }, .out = &.{ audio("Out"), audio("A"), audio("B") }, .params = &.{
            curved("CUTOFF", 20, 18000, 700),
            range("APART", -60, 60, 24),
            knob("SHAPE A", 67),
            knob("SHAPE B", 0),
            knob("RESO A", 30),
            knob("RESO B", 30),
            choice("TIED", &Two.names, 0),
            range("CROSS", -100, 100, 0),
            range("BALANCE", -100, 100, 0),
            range("CV AMT", -100, 100, 50),
            knob("KEY", 0),
            knob("DRIVE", 10),
        } },
    });
};
pub fn describe(kind: Kind) *const Module.Descriptor {
    return table.getPtrConst(kind);
}

/// One row of hits after a trigger.
pub const Burst = struct {
    hit: ?u32 = null,
    /// How long this one has lasted, and how long it will, in seconds.
    since: f64 = 0,
    gap: f32 = 1,
    level: f32 = 0,
    sounds: bool = false,
    high: bool = false,
    seed: u64 = 0,

    pub const Mode = enum { anew, finish, held };
    pub const Plan = struct { hits: u32, gap: f32, hurry: f32, fade: f32, chance: f32 = 1, scatter: f32 = 0, mode: Mode = .anew };
    /// How long a gap is beside the first one. The last is an eighth of it, or eight
    /// times as long, with HURRY at its ends.
    pub fn pace(plan: *const Plan, hit: u32) f32 {
        const way = @as(f32, @floatFromInt(hit)) / @as(f32, @floatFromInt(@max(1, plan.hits - 1)));
        return @exp2(-3 * plan.hurry * way);
    }
    pub fn loud(plan: *const Plan, hit: u32) f32 {
        const many: f32 = @floatFromInt(plan.hits);
        const k: f32 = @floatFromInt(hit);
        return if (plan.fade >= 0) 1 - plan.fade * k / many else 1 + plan.fade * (1 - (k + 1) / many);
    }
    fn strike(b: *Burst, plan: *const Plan, hit: u32, voice: usize) void {
        b.hit = hit;
        const n = b.seed *% 64 +% hit;
        // The first one is the trigger itself, and that always counts.
        b.sounds = hit == 0 or lot(n, voice, 71) < plan.chance;
        b.gap = @max(0.0005, plan.gap * pace(plan, hit) * (1 + 0.9 * plan.scatter * (2 * lot(n, voice, 72) - 1)));
        if (b.sounds) b.level = loud(plan, hit);
    }
    /// Whether the row has come to its end with this frame. `seed` counts if a row
    /// begins: with the same one, all chances fall in the same way.
    pub fn next(b: *Burst, plan: *const Plan, gate: bool, seed: u64, faster: f32, rate: f32, voice: usize) bool {
        const rise = gate and !b.high;
        b.high = gate;
        if (rise and (b.hit == null or plan.mode != .finish)) {
            b.seed = seed;
            b.since = 0;
            b.strike(plan, 0, voice);
            return false;
        }
        const hit = b.hit orelse return false;
        b.since += 1 / (@as(f64, rate) * faster);
        if (b.since < b.gap) return false;
        b.since = @min(b.since - b.gap, b.gap);
        if (hit + 1 < plan.hits) {
            b.strike(plan, hit + 1, voice);
            return false;
        }
        if (plan.mode == .held and gate) {
            b.seed +%= 1;
            b.strike(plan, 0, voice);
        } else b.hit = null;
        return true;
    }
};

/// Where a melody is: the note it stands on, and a crowd that grows and starves.
pub const Bird = struct {
    note: u32 = 0,
    crowd: f32 = 0.5,

    pub const Plan = struct {
        many: u32,
        stay: f32,
        home: f32,
        /// How gladly it goes so many notes further. The nearest counts 1.
        reach: [notes]f32,
        /// How fast the crowd grows.
        growth: f32,
        phrase: u32,
        repeat: f32,
        seed: u64,

        pub fn far(leap: f32) [notes]f32 {
            var a: [notes]f32 = undefined;
            const wide = 0.35 + 12 * leap * leap;
            a[0] = 0;
            for (a[1..], 0..) |*w, i| w.* = @exp(-@as(f32, @floatFromInt(i)) / wide);
            return a;
        }
        /// Without a phrase, it still begins anew so rarely that nobody notices, so
        /// that any place of a song can be found again.
        fn long(p: *const Plan) u64 {
            return if (p.phrase == 0) 1024 else p.phrase;
        }
    };
    /// One step further. The two numbers are thrown for it.
    pub fn step(b: *Bird, p: *const Plan, dice: [2]f32) void {
        b.crowd = std.math.clamp(p.growth * b.crowd * (1 - b.crowd), 0.0001, 0.9999);
        const from = @min(b.note, p.many - 1);
        b.note = from;
        if (dice[0] < p.stay) return;
        if (dice[0] < p.stay + (1 - p.stay) * p.home) {
            b.note = 0;
            return;
        }
        var sum: f32 = 0;
        for (0..p.many) |j| sum += p.reach[if (j > from) j - from else from - j];
        var left = dice[1] * sum;
        for (0..p.many) |j| {
            const w = p.reach[if (j > from) j - from else from - j];
            if (w == 0) continue;
            b.note = @intCast(j);
            left -= w;
            if (left < 0) return;
        }
    }
    /// Which phrase is sung in that place: the first one again, or one of its own.
    fn which(p: *const Plan, phrase: u64, voice: usize) u64 {
        return if (phrase > 0 and lot(phrase, voice, p.seed *% 64 +% 81) < p.repeat) 0 else phrase;
    }
    /// What the numbers for a step are drawn with.
    fn ticket(p: *const Plan, n: u64, voice: usize) u64 {
        const long = p.long();
        return which(p, n / long, voice) *% long +% n % long;
    }
    pub fn rests(p: *const Plan, n: u64, chance: f32, voice: usize) bool {
        return lot(ticket(p, n, voice), voice, p.seed *% 64 +% 85) < chance;
    }
    /// To the n-th step. If the one before is not known, its phrase is gone through
    /// from the start, so that a place in a song always sounds the same.
    pub fn go(b: *Bird, p: *const Plan, n: u64, follows: bool, voice: usize) void {
        const long = p.long();
        const start = n - n % long;
        var k = if (follows) n else start;
        while (k <= n) : (k += 1) {
            const t = ticket(p, k, voice);
            const salt = p.seed *% 64;
            if (k == start) {
                b.* = .{ .crowd = 0.1 + 0.8 * lot(t, voice, salt +% 82) };
            } else b.step(p, .{ lot(t, voice, salt +% 83), lot(t, voice, salt +% 84) });
        }
    }
};

pub const Leg = struct {
    pub const names = [_][]const u8{ "Apart", "Slower", "Faster" };
    pub const waves = [_][]const u8{ "Sine", "Triangle", "Rise", "Fall", "Square" };
    /// How many rounds a leg makes while the first one makes one.
    pub fn ratio(way: u32, leg: usize) f64 {
        const n: f64 = @floatFromInt(leg + 1);
        return switch (way) {
            0 => 1,
            1 => 1 / n,
            else => n,
        };
    }
    /// The height at a place of the round. LEAN takes more time for the first half
    /// or for the second.
    pub fn at(wave: u32, lean: f32, place: f32) f32 {
        const half = 0.5 + 0.48 * std.math.clamp(lean, -1, 1);
        const p = if (place < half) 0.5 * place / half else 0.5 + 0.5 * (place - half) / (1 - half);
        return switch (wave) {
            0 => @sin(std.math.tau * p),
            1 => if (p < 0.25) 4 * p else if (p < 0.75) 2 - 4 * p else 4 * p - 4,
            2 => 2 * p - 1,
            3 => 1 - 2 * p,
            else => if (p < 0.5) 1 else -1,
        };
    }
};

/// Two filters of the kind that is in Dragonfly.
pub const Two = struct {
    wings: [2]Wing = .{ .{}, .{ .grain = 0x2545f491 } },
    /// What each of them said last, for the other one.
    said: [2]Pair = @splat(both(0)),

    pub const Tie = enum { row, beside, less };
    pub const names = [_][]const u8{ "In a row", "Beside", "Difference" };
    pub const Setup = struct { shapes: [2]f32, resos: [2]f32, tie: Tie, cross: f32, balance: f32 };
    /// How loud each of them is in the end.
    fn shares(s: *const Setup) [2]f32 {
        if (s.tie == .row) return .{ 0, 1 };
        const a = @min(1, 1 - s.balance);
        const b = @min(1, 1 + s.balance);
        return .{ a, if (s.tie == .less) -b else b };
    }
    pub fn tick(t: *Two, s: *const Setup, x: Pair, octaves: [2]Pair, rate: f32) [3]Pair {
        const cross = both(s.cross);
        const a = t.wings[0].tick(x + t.said[1] * cross, octaves[0], s.resos[0], s.shapes[0], rate).blend;
        const into = if (s.tie == .row) a else x + t.said[0] * cross;
        const b = t.wings[1].tick(into, octaves[1], s.resos[1], s.shapes[1], rate).blend;
        t.said = .{ a, b };
        const by = shares(s);
        return .{ a * both(by[0]) + b * both(by[1]), a, b };
    }
    /// For the panel: how loud a frequency is, given as so many times each cutoff and
    /// as a share of the rate, because what crosses comes a frame later.
    pub fn response(s: *const Setup, times: [2]f32, hz: f32) f32 {
        const a = Wing.turned(s.shapes[0], s.resos[0], times[0]);
        const b = Wing.turned(s.shapes[1], s.resos[1], times[1]);
        const ab = mul(a, b);
        const by = shares(s);
        const late = [2]f32{ s.cross * @cos(std.math.tau * hz), -s.cross * @sin(std.math.tau * hz) };
        // What goes round between them is added up without an end.
        const once = mul(late, ab);
        const round = if (s.tie == .row) once else mul(late, once);
        const under = [2]f32{ 1 - round[0], -round[1] };
        const over: [2]f32 = if (s.tie == .row) ab else .{
            by[0] * (a[0] + once[0]) + by[1] * (b[0] + once[0]),
            by[0] * (a[1] + once[1]) + by[1] * (b[1] + once[1]),
        };
        return @sqrt((over[0] * over[0] + over[1] * over[1]) / @max(1e-4, under[0] * under[0] + under[1] * under[1]));
    }
    fn mul(a: [2]f32, b: [2]f32) [2]f32 {
        return .{ a[0] * b[0] - a[1] * b[1], a[0] * b[1] + a[1] * b[0] };
    }
};

const Pecker = struct { burst: Burst = .{}, count: u64 = 0, left: u32 = 0 };
const Singer = struct { beat: Beat = .{}, opening: Wilds.Opening = .{}, bird: Bird = .{}, tick: ?u64 = null, sounds: bool = false, pitch: f32 = 0 };
pub const State = union(Kind) {
    burst_gate: [sig.voices]Pecker,
    melody_walker: [sig.voices]Singer,
    quad_phase_lfo: [sig.voices]Beat,
    twin_tied_filter: [sig.voices]Two,
};

state: State,
/// Which note is on, for the panel. None is the highest number.
shown: std.atomic.Value(u32) = .init(std.math.maxInt(u32)),

pub fn create(alloc: std.mem.Allocator, kind: Kind) !*Marsh {
    const w = try alloc.create(Marsh);
    w.* = .{ .state = switch (kind) {
        .burst_gate => .{ .burst_gate = @splat(.{}) },
        .melody_walker => .{ .melody_walker = @splat(.{}) },
        .quad_phase_lfo => .{ .quad_phase_lfo = @splat(.{}) },
        .twin_tied_filter => .{ .twin_tied_filter = @splat(.{}) },
    } };
    return w;
}

fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}
fn flag(yes: bool) f32 {
    return if (yes) 1 else 0;
}
/// What the settings of Burst Gate say, with gaps of so many seconds.
pub fn burstOf(m: *const Module, gap: f32) Burst.Plan {
    return .{ .hits = @intCast(m.nearest(0)), .gap = gap, .hurry = m.heard(3) * 0.01, .fade = m.heard(4) * 0.01, .chance = m.heard(5) * 0.01, .scatter = m.heard(6) * 0.01, .mode = @fromBackingInt(@intCast(m.nearest(9))) };
}
/// What the settings of Twin Tied Filter say.
pub fn pairOf(m: *const Module) Two.Setup {
    return .{ .shapes = .{ m.heard(2) * 0.01, m.heard(3) * 0.01 }, .resos = .{ m.heard(4) * 0.01, m.heard(5) * 0.01 }, .tie = @fromBackingInt(@intCast(m.nearest(6))), .cross = m.heard(7) * 0.01, .balance = m.heard(8) * 0.01 };
}

pub fn process(w: *Marsh, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    switch (w.state) {
        .burst_gate => |*voices| {
            const sync: usize = @intCast(m.nearest(1));
            const plain = burstOf(m, if (sync > 0) @floatCast(60 / @max(1, ctx.tempo) * Works.beats[sync - 1]) else @exp2(s[2]) * 0.001);
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    var plan = plain;
                    // One unit of the cable is eight hits.
                    if (in.count[1] > 0) plan.hits = @intFromFloat(std.math.clamp(@round(@as(f32, @floatFromInt(plain.hits)) + finite(in.cvAt(1, v, i)) * 8), 1, 32));
                    // One unit of the cable is four octaves at the end of the knob.
                    const slower = if (in.count[2] == 0) 1 else @exp2(std.math.clamp(finite(in.cvAt(2, v, i)) * s[8] * 0.04, -8, 8));
                    // In a song, the same place throws the same dice.
                    const seed: u64 = if (ctx.playing) @intFromFloat(@max(0, @round(ctx.position + ctx.increment * @as(f64, @floatFromInt(i))))) else x.count;
                    const was = x.burst.high;
                    if (x.burst.next(&plan, in.cvAt(0, v, i) >= 0.5, seed, slower, rate, v)) x.left = @intFromFloat(0.005 * rate);
                    if (x.burst.high and !was) x.count +%= 1;
                    const b = &x.burst;
                    m.out[0].cv.data[v][i] = flag(b.hit != null and b.sounds and b.since < b.gap * s[7] * 0.01);
                    m.out[1].cv.data[v][i] = b.level;
                    m.out[2].cv.data[v][i] = flag(b.hit != null);
                    m.out[3].cv.data[v][i] = flag(x.left > 0);
                    x.left -|= 1;
                }
            }
            w.shown.store(voices[0].burst.hit orelse std.math.maxInt(u32), .monotonic);
        },
        .melody_walker => |*voices| {
            const sync: usize = @intCast(m.nearest(0));
            const hz = @exp2(s[1]) * 0.01;
            const grows = m.nearest(2) == 1;
            var plan = Bird.Plan{ .many = @intCast(m.nearest(3)), .stay = s[4] * 0.01, .home = s[6] * 0.01, .reach = Bird.Plan.far(s[5] * 0.01), .growth = 2.8 + 1.1999 * s[7] * 0.01, .phrase = @intCast(m.nearest(8)), .repeat = s[9] * 0.01, .seed = @intCast(m.nearest(14)) };
            const length = s[11] * 0.01;
            const mask = Works.scales[@intCast(m.nearest(12))][1];
            const root: u32 = @intCast(m.nearest(13));
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    const held = x.beat.again;
                    const at = x.beat.next(&.{ .clock = if (in.count[0] > 0) in.cvAt(0, v, i) else null, .reset = in.cvAt(1, v, i), .cycle = if (sync > 0) Works.beats[sync - 1] else null, .hz = hz, .rate = rate, .ctx = ctx }, i);
                    if (at < 0) {
                        x.tick = null;
                        x.sounds = false;
                    } else {
                        const n: u64 = @intFromFloat(@floor(at));
                        const new = x.tick != n;
                        if (new) {
                            if (in.count[3] > 0) plan.reach = Bird.Plan.far(std.math.clamp(s[5] * 0.01 + finite(in.cvAt(3, v, i)), 0, 1));
                            x.bird.go(&plan, n, x.tick != null and x.tick.? + 1 == n, v);
                            x.sounds = !Bird.rests(&plan, n, s[10] * 0.01, v);
                            x.tick = n;
                        }
                        // The notes are looked up with every step and once in a block.
                        if (new or i == from) {
                            const note = noteOf(&x.bird, &plan, grows);
                            if (v == 0) w.shown.store(note, .monotonic);
                            // One that is silent leaves the pitch to what still dies away.
                            if (x.sounds) x.pitch = Works.nearest(@as(f32, @floatFromInt(m.nearest(first_note + note))) / 12, mask, root, null, 0);
                        }
                    }
                    const anew = x.beat.again and !held;
                    const share = x.opening.share(at, anew);
                    m.out[0].cv.data[v][i] = x.pitch + finite(in.cvAt(2, v, i));
                    m.out[1].cv.data[v][i] = flag(x.sounds and !anew and (length >= 0.995 or share < length));
                    m.out[2].cv.data[v][i] = if (grows) x.bird.crowd else @as(f32, @floatFromInt(@min(x.bird.note, plan.many - 1))) / @as(f32, @floatFromInt(plan.many - 1));
                    m.out[3].cv.data[v][i] = flag(at >= 0 and share < 0.5 and x.tick.? % plan.long() == 0);
                }
            }
        },
        .quad_phase_lfo => |*voices| {
            const sync: usize = @intCast(m.nearest(0));
            const hz = @exp2(s[1]) * 0.01;
            const way: u32 = @intCast(m.nearest(3));
            const wave: u32 = @intCast(m.nearest(5));
            const up = m.nearest(8) == 1;
            const amount = s[7] * 0.01;
            for (0..in.voices) |v| for (from..to) |i| {
                // One unit of the cable is four octaves at the end of the knob.
                const bend = if (in.count[0] == 0) 1 else @exp2(std.math.clamp(finite(in.cvAt(0, v, i)) * s[2] * 0.04, -8, 8));
                const at = voices[v].next(&.{ .clock = null, .reset = in.cvAt(1, v, i), .cycle = if (sync > 0) rounds[sync - 1] else null, .hz = @min(hz * bend, 0.45 * rate), .rate = rate, .ctx = ctx }, i);
                for (m.out[0..legs], 0..) |*o, k| {
                    const place = at * Leg.ratio(way, k) + @as(f64, @floatFromInt(k)) * s[4] * 0.01;
                    const y = Leg.at(wave, s[6] * 0.01, @min(0.999999, @as(f32, @floatCast(place - @floor(place)))));
                    o.cv.data[v][i] = amount * if (up) 0.5 + 0.5 * y else y;
                }
                m.out[legs].cv.data[v][i] = flag(at - @floor(at) < 0.5);
            };
        },
        .twin_tied_filter => |*voices| {
            const drive = 1 + s[11] * s[11] * 0.0007;
            const quiet = 1 / @sqrt(drive);
            const setup = Two.Setup{ .shapes = .{ s[2] * 0.01, s[3] * 0.01 }, .resos = .{ s[4] * 0.01, s[5] * 0.01 }, .tie = @fromBackingInt(@intCast(m.nearest(6))), .cross = s[7] * 0.01, .balance = s[8] * 0.01 };
            for (0..in.voices) |v| {
                if (in.asleep >> @intCast(v) & 1 != 0) {
                    for (m.out[0..3]) |*o| @memset(o.audio.data[v][from..to], both(0));
                    continue;
                }
                for (from..to) |i| {
                    // As with the other filters, one unit of the cable is ten octaves.
                    const octave = s[0] + finite(in.cvAt(1, v, i)) * s[9] * 0.1 + finite(in.cvAt(2, v, i)) * s[10] * 0.01;
                    // Both go away from the middle, by five octaves for a unit.
                    const half = (s[1] / 12 + finite(in.cvAt(3, v, i)) * 5) / 2;
                    const y = voices[v].tick(&setup, Module.finite(in.get(0, v, i)) * both(drive), .{ both(octave - half), both(octave + half) }, rate);
                    for (m.out[0..3], y) |*o, x| o.audio.data[v][i] = x * both(quiet);
                }
            }
        },
    }
}
fn noteOf(b: *const Bird, p: *const Bird.Plan, grows: bool) u32 {
    return @min(p.many - 1, if (grows) @as(u32, @intFromFloat(b.crowd * @as(f32, @floatFromInt(p.many)))) else b.note);
}
test {
    _ = @import("marsh_tests.zig");
}
