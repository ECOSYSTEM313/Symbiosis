//! The wilds of a modular system: a filter that is heard at six places at once, a
//! sequence that is walked in three directions, a register that hands its values
//! on, an envelope of up to six stretches, and a switch between four sounds. Each
//! works on all voices at once.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Works = @import("works.zig");
const Param = Module.Param;
const Beat = Works.Beat;
const Pair = sig.Pair;
const both = sig.both;
const Wilds = @This();

pub const Kind = enum { dragonfly, beehive, centipede, switchback, crossroads };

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

/// Cells of Beehive: four floors of four rows of four. They are drawn on the
/// panel and not turned.
pub const side = 4;
pub const cells = side * side * side;
pub const first_cell = 13;
/// A cell that says nothing.
pub const rest = -25;
const way_names = [_][]const u8{ "Forward", "Backward", "To and fro", "Random" };
const hive_params = blk: {
    @setEvalBranchQuota(20000);
    var a: [first_cell + cells]Param = undefined;
    a[0] = choice("SYNC", &Works.division_names, 2);
    a[1] = Works.rate_hz;
    a[2] = choice("WAY X", &way_names, 0);
    a[3] = choice("WAY Y", &way_names, 0);
    a[4] = choice("WAY Z", &way_names, 0);
    a[5] = range("SIZE X", 1, side, side);
    a[6] = range("SIZE Y", 1, side, side);
    a[7] = range("SIZE Z", 1, side, side);
    a[8] = knob("LENGTH", 50);
    a[9] = range("GLIDE MS", 0, 1000, 0);
    a[10] = choice("SCALE", &Works.scale_names, 0);
    a[11] = choice("ROOT", &Works.root_names, 0);
    a[12] = knob("STRAY", 0);
    const floors = [side][16]i32{
        .{ 0, rest, 12, 7, 0, 3, rest, 10, 0, rest, 12, 7, 3, 5, 7, rest },
        .{ 8, rest, 12, 15, 8, 3, rest, 12, 8, rest, 15, 12, 3, 7, 8, rest },
        .{ 3, rest, 10, 15, 3, 7, rest, 10, 3, rest, 15, 10, 7, 10, 12, rest },
        .{ -2, rest, 10, 14, -2, 5, rest, 10, -2, rest, 14, 10, 5, 7, 10, 2 },
    };
    for (0..cells) |i| a[first_cell + i] = .{ .name = std.fmt.comptimePrint("CELL {d}", .{i + 1}), .min = rest, .max = 24, .initial = floors[i / 16][i % 16], .hidden = true };
    break :blk a;
};

pub const stages = 6;
pub const Loop = enum { off, held, always };
/// Where the knobs of the first stretch are. Each has a level, a time and a curve.
pub const first_stage = 5;
const switchback_params = blk: {
    var a: [first_stage + 3 * stages]Param = undefined;
    a[0] = range("STAGES", 1, stages, 5);
    a[1] = range("HOLD AT", 0, stages, 3);
    a[2] = choice("LOOP", &.{ "Off", "While held", "Always" }, 0);
    a[3] = range("LOOP TO", 1, stages, 1);
    a[4] = range("CV AMT", -100, 100, 50);
    const levels = [stages]i32{ 100, 45, 70, 25, 0, 0 };
    const times = [stages]i32{ 6, 90, 400, 120, 700, 300 };
    for (0..stages) |i| {
        const at = first_stage + 3 * i;
        a[at] = range(std.fmt.comptimePrint("LEVEL {d}", .{i + 1}), -100, 100, levels[i]);
        a[at + 1] = curved(std.fmt.comptimePrint("MS {d}", .{i + 1}), 1, 20000, times[i]);
        a[at + 2] = range(std.fmt.comptimePrint("CURVE {d}", .{i + 1}), -100, 100, 40);
    }
    break :blk a;
};
const lanes = 4;

const table = blk: {
    @setEvalBranchQuota(20000);
    break :blk std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .dragonfly = .{ .name = "Dragonfly", .what = "Six-way filter", .words = "multiphase filter 8 joranalogue multimode morph pole mixing notch highpass bandpass lowpass vcf resonance", .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Reso"), cv("Blend") }, .out = &.{ audio("Out"), audio("Low"), audio("Soft"), audio("Band"), audio("High"), audio("Notch") }, .params = &.{
            curved("CUTOFF", 20, 18000, 900),
            knob("RESO", 30),
            range("CV AMT", -100, 100, 50),
            knob("KEY", 0),
            knob("DRIVE", 10),
            knob("BLEND", 0),
            range("SPREAD", -100, 100, 0),
        } },
        .beehive = .{ .name = "Beehive", .what = "3D sequencer", .words = "cartesian cube rene three dimensional sequencer grid xyz 64 step pitch gate polymeter", .in = &.{ cv("X"), cv("Y"), cv("Z"), cv("Reset"), cv("Add") }, .out = &.{ cv("Pitch"), cv("Gate"), cv("Value"), cv("Round") }, .params = &hive_params },
        .centipede = .{ .name = "Centipede", .what = "Shift register", .words = "analog shift register asr turing machine rungler benjolin lfsr klee canon cascade random loop bits", .in = &.{ cv("In"), cv("Clock"), cv("Reset") }, .out = &.{ cv("A"), cv("B"), cv("C"), cv("D"), cv("Bits"), cv("Gate") }, .params = &.{
            choice("SYNC", &Works.division_names, 2),
            Works.rate_hz,
            choice("RULE", &Rule.names, 0),
            range("LONG", 2, 16, 8),
            knob("CHANGE", 8),
            range("SEED", 0, 999, 1),
            range("REACH", 0, 48, 24),
            choice("SCALE", &(.{"Off"} ++ Works.scale_names), 3),
            choice("ROOT", &Works.root_names, 0),
            range("APART", 1, 8, 2),
            range("GLIDE MS", 0, 1000, 0),
        } },
        .switchback = .{ .name = "Switchback", .what = "Six-stage slope", .words = "envelope multistage segment stages marf buchla 248 function generator adsr dahdsr loop lfo", .in = &.{ cv("Gate"), cv("Time"), cv("Size") }, .out = &.{ cv("Out"), cv("Stage"), cv("Busy"), cv("End") }, .params = &switchback_params },
        .crossroads = .{ .name = "Crossroads", .what = "Switch and fade", .words = "sequential switch crossfader scanner router selector morph fade quad vca", .in = &.{ audio("1"), audio("2"), audio("3"), audio("4"), cv("Step"), cv("Place") }, .out = &.{ audio("Out"), audio("A"), audio("B"), audio("C"), audio("D") }, .params = &.{
            choice("STEP BY", &([_][]const u8{"Cable"} ++ Works.division_names[1..].*), 0),
            choice("WALK", &way_names, 0),
            range("WAYS", 2, lanes, lanes),
            knob("PLACE", 0),
            range("CV AMT", -100, 100, 100),
            knob("BLEND", 0),
            choice("SENDS", &.{ "Input 1", "Out" }, 0),
        } },
    });
};
pub fn describe(kind: Kind) *const Module.Descriptor {
    return table.getPtrConst(kind);
}

/// Four gentle slopes in a row, with a way back from the last to the first. What
/// stands between them, added up in the right shares, is every kind of filter.
pub const Wing = struct {
    states: [4]Pair = @splat(both(0)),
    octave: Pair = both(std.math.nan(f32)),
    /// What the present octave means, so that it is only worked out when it moves.
    known: Pair = both(std.math.nan(f32)),
    g: Pair = both(0),
    grain: u32 = 0x3779b97f,

    /// The shares of what goes in and of the four steps.
    const low = [5]f32{ 0, 0, 0, 0, 1 };
    const soft = [5]f32{ 0, 0, 1, 0, 0 };
    // Turned over, so that it is in step with the low and the high ones, and what
    // lies between two of them has no hole.
    const band = [5]f32{ 0, 0, -4, 8, -4 };
    const high = [5]f32{ 1, -4, 6, -4, 1 };
    const notch = [5]f32{ 1, -2, 2, 0, 0 };
    const All = struct { low: Pair, soft: Pair, band: Pair, high: Pair, notch: Pair, blend: Pair };

    /// Bent at the ends, as a circuit is.
    fn bent(x: Pair) Pair {
        const t = @max(both(-3), @min(both(3), x * both(0.5)));
        return both(2) * t * (both(27) + t * t) / (both(27) + both(9) * t * t);
    }
    fn mixed(points: *const [5]Pair, by: [5]f32) Pair {
        var y = both(0);
        for (points, by) |p, a| y += p * both(a);
        return y;
    }
    /// From low over band and high to the notch. Between two of them, both sound.
    pub fn shares(blend: f32) [5]f32 {
        const ways = [_][5]f32{ low, band, high, notch };
        const at = std.math.clamp(blend, 0, 1) * 3;
        const k: usize = @min(2, @as(usize, @intFromFloat(at)));
        const t = at - @as(f32, @floatFromInt(k));
        var y: [5]f32 = undefined;
        for (&y, ways[k], ways[k + 1]) |*o, a, b| o.* = a + (b - a) * t;
        return y;
    }
    /// For the panel: how loud a frequency is, given as so many times the cutoff.
    pub fn response(blend: f32, reso: f32, times: f32) f32 {
        const y = turned(blend, reso, times);
        return @sqrt(y[0] * y[0] + y[1] * y[1]);
    }
    /// The same with how far it is turned, as a point.
    pub fn turned(blend: f32, reso: f32, times: f32) [2]f32 {
        const k = std.math.clamp(reso, 0, 1) * 4.6;
        // One step of the row, and then two and four of them.
        const long = 1 / (1 + times * times);
        const step = [2]f32{ long, -times * long };
        var way = [2]f32{ 1, 0 };
        var sum = [2]f32{ 0, 0 };
        for (shares(blend), 0..) |a, i| {
            // Put aside first, because the old one is read twice.
            const next = [2]f32{ way[0] * step[0] - way[1] * step[1], way[0] * step[1] + way[1] * step[0] };
            if (i > 0) way = next;
            for (&sum, way) |*to, x| to.* += a * x;
        }
        const under = [2]f32{ 1 + k * way[0], k * way[1] };
        const by = (1 + 0.5 * k) / @max(1e-4, under[0] * under[0] + under[1] * under[1]);
        return [2]f32{ by * (sum[0] * under[0] + sum[1] * under[1]), by * (sum[1] * under[0] - sum[0] * under[1]) };
    }
    pub fn tick(w: *Wing, x: Pair, octave: Pair, reso: f32, blend: f32, rate: f32) All {
        // So quickly that nobody hears it glide, and so slowly that it does not click.
        if (std.math.isNan(w.octave[0])) w.octave = octave;
        w.octave += (octave - w.octave) * both(@min(1, 1500 / rate));
        if (@reduce(.Or, w.octave != w.known)) {
            w.known = w.octave;
            const top = std.math.log2(0.45 * rate);
            const left = @tan(std.math.pi * @exp2(std.math.clamp(w.octave[0], 2, top)) / rate);
            const right = if (w.octave[1] == w.octave[0]) left else @tan(std.math.pi * @exp2(std.math.clamp(w.octave[1], 2, top)) / rate);
            const g = Pair{ left, right };
            w.g = g / (both(1) + g);
        }
        const g = w.g;
        // Above 4 it sings by itself.
        const k = std.math.clamp(reso, 0, 1) * 4.6;
        // No circuit is quite silent, and without a grain of dust nothing would begin.
        w.grain = w.grain *% 1664525 +% 1013904223;
        const dust = (@as(f32, @floatFromInt(w.grain >> 8)) / (1 << 24) - 0.5) * 1e-5;
        const kept = both(1) - g;
        var held = both(0);
        for (w.states) |s| held = held * g + s * kept;
        const back = (x * both(1 + 0.5 * k) + both(dust) - held * both(k)) / (both(1) + both(k) * g * g * g * g);
        var points: [5]Pair = undefined;
        points[0] = bent(back);
        for (&w.states, 0..) |*s, i| {
            const v = (points[i] - s.*) * g;
            points[i + 1] = v + s.*;
            s.* = points[i + 1] + v;
        }
        return .{ .low = points[4], .soft = points[2], .band = mixed(&points, band), .high = mixed(&points, high), .notch = mixed(&points, notch), .blend = mixed(&points, shares(blend)) };
    }
};

/// The n-th place on a way through so many.
pub fn along(way: u32, n: u64, many: u32, voice: usize, salt: u64) u32 {
    const walk: Works.Walk = switch (way) {
        0 => .forward,
        1 => .backward,
        2 => .to_and_fro,
        else => return @min(many - 1, @as(u32, @intFromFloat(Works.lot(n, voice, salt) * @as(f32, @floatFromInt(many))))),
    };
    return Works.stepAt(walk, n, 0, many);
}

pub const Rule = enum {
    loop,
    input,
    dice,
    feedback,
    pub const names = [_][]const u8{ "Loop", "With In", "Dice", "Feedback" };
};
/// A row of bits that move up by one with every step. What falls out at the end
/// decides what comes in at the beginning.
pub const Bits = struct {
    row: u16 = 1,

    /// Which bits have to be compared so that a row of that length comes back to
    /// where it was as late as possible.
    const taps = [17]u16{ 0, 0, 0x3, 0x6, 0xc, 0x14, 0x30, 0x60, 0xb8, 0x110, 0x240, 0x500, 0x829, 0x100d, 0x2015, 0x6000, 0xd008 };
    fn mask(long: u5) u16 {
        return @intCast((@as(u32, 1) << long) - 1);
    }
    pub fn begin(b: *Bits, long: u5, seed: u64, voice: usize) void {
        b.row = @as(u16, @intFromFloat(Works.lot(seed, voice, 31) * 65535)) & mask(long);
        if (b.row == 0) b.row = 1;
    }
    pub fn step(b: *Bits, rule: Rule, long: u5, in: bool, change: f32, dice: [2]f32) void {
        const last = b.row >> @intCast(long - 1) & 1 != 0;
        var new = switch (rule) {
            .loop => if (redraws(change, dice[0])) dice[1] < 0.5 else last != (change > 0.5),
            .input => last != in,
            .dice => dice[1] < 0.5,
            .feedback => @popCount(b.row & taps[long]) & 1 != 0,
        };
        if (rule != .loop and dice[0] < change) new = !new;
        b.row = (b.row << 1 | @intFromBool(new)) & mask(long);
        // Nothing but zeros would stay so for ever.
        if (rule == .feedback and b.row == 0) b.row = 1;
    }
    /// A bit that turns over now and then is as good as one that is thrown anew twice as
    /// often. It then no longer matters what it was before, and so its past can be found.
    fn redraws(change: f32, dice: f32) bool {
        return dice < 2 * @min(change, 1 - change);
    }
    /// The row as it is after the n-th step, without going through all of them. With
    /// `input`, what came in before is not known, and it is as if it had been the same.
    pub fn after(rule: Rule, long: u5, seed: u64, voice: usize, in: bool, change: f32, n: u64) Bits {
        var b = Bits{};
        b.begin(long, seed, voice);
        switch (rule) {
            .loop => {
                const first = b.row;
                b.row = 0;
                for (0..long) |i| {
                    var turned = false;
                    var bit: ?bool = null;
                    // Backward from round to round, to where it was thrown.
                    var k = @as(i64, @intCast(n)) - @as(i64, @intCast(i));
                    var left: u32 = 4096;
                    while (k > 0 and change > 0) : (k -= long) {
                        const dice = throw(@intCast(k), voice, seed);
                        if (redraws(change, dice[0])) {
                            bit = dice[1] < 0.5;
                            break;
                        }
                        turned = turned != (change > 0.5);
                        left -= 1;
                        if (left == 0) break;
                    }
                    if (bit == null and k > 0) {
                        const rounds = @divFloor(k + long - 1, long);
                        turned = turned != (change > 0.5 and @mod(rounds, 2) == 1);
                        k -= rounds * long;
                    }
                    const was = bit orelse (first >> @intCast(-k) & 1 != 0);
                    b.row |= @as(u16, @intFromBool(was != turned)) << @intCast(i);
                }
            },
            .feedback => {
                const start = n - n % again;
                b.row = orbit(b.row, long, start);
                for (@intCast(start + 1)..@intCast(n + 1)) |k| b.step(rule, long, in, change, throw(k, voice, seed));
            },
            // The last ones are all there is.
            .dice => for (@intCast(n -| 16)..@intCast(n + 1)) |k| if (k > 0) b.step(rule, long, in, change, throw(k, voice, seed)),
            .input => for (@intCast(n -| 1024)..@intCast(n + 1)) |k| if (k > 0) b.step(rule, long, in, change, throw(k, voice, seed)),
        }
        return b;
    }
    /// After so many steps, FEEDBACK is back on its own way, however often it was
    /// thrown off it.
    const again = 1024;
    /// One step of a row that comes from `after` or from this.
    pub fn go(b: *Bits, rule: Rule, long: u5, seed: u64, voice: usize, in: bool, change: f32, n: u64) void {
        if (rule == .feedback and n % again == 0) {
            b.begin(long, seed, voice);
            b.row = orbit(b.row, long, n);
        } else if (n > 0) b.step(rule, long, in, change, throw(n, voice, seed));
    }
    fn throw(n: u64, voice: usize, seed: u64) [2]f32 {
        return .{ Works.lot(n, voice, seed *% 64 +% 51), Works.lot(n, voice, seed *% 64 +% 52) };
    }
    /// Many steps of FEEDBACK at once: a step is a matrix of bits, and that is squared.
    fn orbit(row: u16, long: u5, n: u64) u16 {
        var way: [16]u16 = undefined;
        for (&way, 0..) |*w, i| {
            const one = @as(u16, 1) << @intCast(i);
            w.* = if (i >= long) 0 else (one << 1 | @as(u16, @popCount(one & taps[long]) & 1)) & mask(long);
        }
        var y = row;
        var left = n;
        while (left > 0) : (left >>= 1) {
            if (left & 1 != 0) y = through(&way, y);
            var twice: [16]u16 = undefined;
            for (&twice, way) |*t, w| t.* = through(&way, w);
            way = twice;
        }
        return y;
    }
    fn through(way: *const [16]u16, row: u16) u16 {
        var y: u16 = 0;
        for (way, 0..) |w, i| if (row >> @intCast(i) & 1 != 0) {
            y ^= w;
        };
        return y;
    }
    /// The newest eight as a number from 0 to 1.
    pub fn value(b: Bits, long: u5) f32 {
        const some: u16 = mask(@min(8, long));
        return @as(f32, @floatFromInt(b.row & some)) / @as(f32, @floatFromInt(some));
    }
};

/// How far a stretch has come after a share of its time.
pub fn bend(curve: f32, t: f32) f32 {
    const k = -6 * std.math.clamp(curve, -1, 1);
    if (@abs(k) < 0.01) return t;
    return (@exp(k * t) - 1) / (@exp(k) - 1);
}
/// One way up and down through the stretches.
pub const Path = struct {
    stage: ?u32 = null,
    /// How far this stretch has gone, and from where it came.
    t: f64 = 0,
    from: f32 = 0,
    value: f32 = 0,
    high: bool = false,

    pub const Plan = struct { many: u32, hold: u32, loop: Loop, to: u32, levels: [stages]f32, times: [stages]f32, curves: [stages]f32 };
    fn go(p: *Path, stage: ?u32) void {
        p.stage = stage;
        p.t = 0;
        p.from = p.value;
    }
    /// Whether it has come to its end with this frame.
    pub fn next(p: *Path, plan: *const Plan, gate: bool, faster: f32, rate: f32) bool {
        // To go round while a key is held, something has to be held.
        const hold = if (plan.loop == .always) 0 else if (plan.loop == .held and plan.hold == 0) plan.many else @min(plan.hold, plan.many);
        const rise = gate and !p.high;
        const fall = p.high and !gate;
        p.high = gate;
        if (rise or plan.loop == .always and p.stage == null) p.go(0);
        if (fall and hold > 0) if (p.stage) |s| if (s < hold) {
            p.go(if (hold < plan.many) hold else null);
            if (p.stage == null) return true;
        };
        const s = p.stage orelse return false;
        if (s >= plan.many) {
            p.go(null);
            return true;
        }
        const goal = plan.levels[s];
        p.t += 1 / @max(2, @as(f64, plan.times[s] * faster) * rate);
        if (p.t < 1) {
            p.value = p.from + (goal - p.from) * bend(plan.curves[s], @floatCast(p.t));
            return false;
        }
        p.value = goal;
        const back = @min(plan.to, plan.many) - 1;
        if (s + 1 == hold and gate) {
            if (plan.loop == .held) p.go(back) else p.t = 1;
            return false;
        }
        if (s + 1 < plan.many) p.go(s + 1) else if (plan.loop == .always) p.go(back) else {
            p.go(null);
            return true;
        }
        return false;
    }
};

/// How long a step has been going on for its gate. A key that starts a row in the middle
/// of a step gets all of a gate, or what is left of the step.
pub const Opening = struct {
    since: f64 = 0,
    pub fn share(o: *Opening, at: f64, anew: bool) f32 {
        if (anew) o.since = @max(0, at);
        if (at < o.since or at >= 1) o.since = 0;
        // Shut for a moment, so that an envelope hears the next one.
        if (at < 0 or anew) return 1;
        return @floatCast(at - @floor(at) - o.since);
    }
};
const Cell = struct { beat: Beat = .{}, opening: Opening = .{}, ups: [2]u64 = .{ 0, 0 }, high: [2]bool = .{ false, false }, tick: ?u64 = null, seen: [2]u64 = .{ 0, 0 }, cell: u32 = 0, pitch: f32 = 0, goal: f32 = 0, value: f32 = 0, sounds: bool = false, fresh: bool = true };
/// As many values as the last of four hands can be behind.
const memory = 32;
const Legs = struct { beat: Beat = .{}, bits: Bits = .{}, tick: ?u64 = null, held: [memory]f32 = @splat(0), head: usize = 0, at: [lanes]f32 = @splat(0), new: bool = false, fresh: bool = true };
const Slope = struct { path: Path = .{}, left: u32 = 0 };
const Turnout = struct { beat: Beat = .{}, gains: [lanes]f32 = @splat(std.math.nan(f32)) };
pub const State = union(Kind) {
    dragonfly: [sig.voices]Wing,
    beehive: [sig.voices]Cell,
    centipede: [sig.voices]Legs,
    switchback: [sig.voices]Slope,
    crossroads: [sig.voices]Turnout,
};

state: State,
/// Which step is on, for the panel. Nothing of Switchback is the highest number.
shown: std.atomic.Value(u32) = .init(0),

pub fn create(alloc: std.mem.Allocator, kind: Kind) !*Wilds {
    const w = try alloc.create(Wilds);
    w.* = .{ .state = switch (kind) {
        .dragonfly => .{ .dragonfly = @splat(.{}) },
        .beehive => .{ .beehive = @splat(.{}) },
        .centipede => .{ .centipede = @splat(.{}) },
        .switchback => .{ .switchback = @splat(.{}) },
        .crossroads => .{ .crossroads = @splat(.{}) },
    } };
    return w;
}

fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}
fn flag(yes: bool) f32 {
    return if (yes) 1 else 0;
}
fn glideOf(ms: f32, rate: f32) f32 {
    return if (ms < 0.5) 1 else 1 - @exp(-3 / (ms * 0.001 * rate));
}
/// What the settings of Switchback say.
pub fn planOf(m: *const Module) Path.Plan {
    var p = Path.Plan{ .many = @intCast(m.nearest(0)), .hold = @intCast(m.nearest(1)), .loop = @fromBackingInt(@intCast(m.nearest(2))), .to = @intCast(m.nearest(3)), .levels = undefined, .times = undefined, .curves = undefined };
    for (&p.levels, &p.times, &p.curves, 0..) |*l, *t, *c, i| {
        const at = first_stage + 3 * i;
        l.* = m.heard(at) * 0.01;
        t.* = m.heard(at + 1) * 0.001;
        c.* = m.heard(at + 2) * 0.01;
    }
    return p;
}

pub fn process(w: *Wilds, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    switch (w.state) {
        .dragonfly => |*voices| {
            const drive = 1 + s[4] * s[4] * 0.0007;
            const quiet = 1 / @sqrt(drive);
            const apart = Pair{ -1, 1 } * both(s[6] * 0.01);
            for (0..in.voices) |v| {
                if (in.asleep >> @intCast(v) & 1 != 0) {
                    for (m.out[0..6]) |*o| @memset(o.audio.data[v][from..to], both(0));
                    continue;
                }
                for (from..to) |i| {
                    // As with the other filters, one unit of the cable is ten octaves.
                    const octave = s[0] + finite(in.cvAt(1, v, i)) * s[2] * 0.1 + finite(in.cvAt(2, v, i)) * s[3] * 0.01;
                    const y = voices[v].tick(Module.finite(in.get(0, v, i)) * both(drive), both(octave) + apart, s[1] * 0.01 + finite(in.cvAt(3, v, i)), s[5] * 0.01 + finite(in.cvAt(4, v, i)), rate);
                    for (m.out[0..6], [_]Pair{ y.blend, y.low, y.soft, y.band, y.high, y.notch }) |*o, x| o.audio.data[v][i] = x * both(quiet);
                }
            }
        },
        .beehive => |*voices| {
            const sync: usize = @intCast(m.nearest(0));
            const hz = @exp2(s[1]) * 0.01;
            var ways: [3]u32 = undefined;
            var sizes: [3]u32 = undefined;
            for (&ways, &sizes, 0..) |*a, *b, k| {
                a.* = @intCast(m.nearest(2 + k));
                b.* = @intCast(m.nearest(5 + k));
            }
            const length = s[8] * 0.01;
            const glide = glideOf(s[9], rate);
            const mask = Works.scales[@intCast(m.nearest(10))][1];
            const root: u32 = @intCast(m.nearest(11));
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    const held = x.beat.again;
                    const at = x.beat.next(&.{ .clock = if (in.count[0] > 0) in.cvAt(0, v, i) else null, .reset = in.cvAt(3, v, i), .cycle = if (sync > 0) Works.beats[sync - 1] else null, .hz = hz, .rate = rate, .ctx = ctx }, i);
                    for (&x.ups, &x.high, 1..) |*n, *was, jack| {
                        const up = in.cvAt(jack, v, i) >= 0.5;
                        if (up and !was.*) n.* += 1;
                        was.* = up;
                    }
                    const anew = x.beat.again and !held;
                    if (anew) x.ups = .{ 0, 0 };
                    if (at < 0) {
                        x.tick = null;
                        x.sounds = false;
                        // The first tick is the first cell, wherever the others are.
                        x.ups = .{ 0, 0 };
                    } else {
                        const n: u64 = @intFromFloat(@floor(at));
                        // A row that has no cable moves on when the one before it is through.
                        const ny = if (in.count[1] > 0) x.ups[0] else n / sizes[0];
                        const nz = if (in.count[2] > 0) x.ups[1] else ny / sizes[1];
                        const new = x.tick != n or x.seen[0] != ny or x.seen[1] != nz;
                        if (new) {
                            const strays = Works.lot(n, v, 41) < s[12] * 0.01;
                            const column = if (strays) along(3, n, sizes[0], v, 42) else along(ways[0], n, sizes[0], v, 43);
                            const row = if (strays) along(3, n, sizes[1], v, 44) else along(ways[1], ny, sizes[1], v, 45);
                            const floor = if (strays) along(3, n, sizes[2], v, 46) else along(ways[2], nz, sizes[2], v, 47);
                            x.cell = column + side * (row + side * floor);
                            x.tick = n;
                            x.seen = .{ ny, nz };
                            if (v == 0) w.shown.store(x.cell, .monotonic);
                        }
                        // The notes are looked up with every step and once in a block.
                        if (new or i == from) {
                            const note = m.nearest(first_cell + x.cell);
                            x.sounds = note != rest;
                            // A rest leaves the pitch where it was, for what still dies away.
                            if (x.sounds) {
                                x.goal = Works.nearest(@as(f32, @floatFromInt(note)) / 12, mask, root, null, 0);
                                x.value = @as(f32, @floatFromInt(note)) / 24;
                            }
                        }
                    }
                    if (x.fresh) x.pitch = x.goal;
                    if (x.sounds) x.fresh = false;
                    x.pitch += (x.goal - x.pitch) * glide;
                    const share = x.opening.share(at, anew);
                    m.out[0].cv.data[v][i] = x.pitch + finite(in.cvAt(4, v, i));
                    m.out[1].cv.data[v][i] = flag(x.sounds and !anew and (length >= 0.995 or share < length));
                    m.out[2].cv.data[v][i] = x.value;
                    m.out[3].cv.data[v][i] = flag(at >= 0 and share < 0.5 and x.tick.? % (sizes[0] * sizes[1] * sizes[2]) == 0);
                }
            }
        },
        .centipede => |*voices| {
            const sync: usize = @intCast(m.nearest(0));
            const hz = @exp2(s[1]) * 0.01;
            const rule: Rule = @fromBackingInt(@intCast(m.nearest(2)));
            const long: u5 = @intCast(m.nearest(3));
            const seed: u64 = @intCast(m.nearest(5));
            const scale: usize = @intCast(m.nearest(7));
            const root: u32 = @intCast(m.nearest(8));
            const apart: usize = @intCast(m.nearest(9));
            const glide = glideOf(s[10], rate);
            const cabled = in.count[0] > 0;
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    const at = x.beat.next(&.{ .clock = if (in.count[1] > 0) in.cvAt(1, v, i) else null, .reset = in.cvAt(2, v, i), .cycle = if (sync > 0) Works.beats[sync - 1] else null, .hz = hz, .rate = rate, .ctx = ctx }, i);
                    if (at < 0) x.tick = null else {
                        const n: u64 = @intFromFloat(@floor(at));
                        if (x.tick != n) {
                            const value = finite(in.cvAt(0, v, i));
                            // After a jump, the last values are worked out again, so that
                            // the same place of a song always sounds the same. Only what
                            // came in by cable before is not known.
                            const follows = x.tick != null and x.tick.? + 1 == n;
                            const least = if (follows) n else n -| (memory - 1);
                            const change = s[4] * 0.01;
                            // Nothing is known of what was before the first of them.
                            var fill = x.fresh or !follows and !cabled;
                            var k = least;
                            while (k <= n) : (k += 1) {
                                const anew = !follows and k == least;
                                if (anew) x.bits = Bits.after(rule, long, seed, v, value > 0, change, k) else x.bits.go(rule, long, seed, v, value > 0, change, k);
                                if (cabled and k < n) continue;
                                var held = if (cabled) value else x.bits.value(long) * s[6] / 12;
                                if (scale > 0) held = Works.nearest(held, Works.scales[scale - 1][1], root, null, 0);
                                x.head = (x.head + 1) % memory;
                                if (fill) x.held = @splat(held);
                                fill = false;
                                x.held[x.head] = held;
                            }
                            x.tick = n;
                            x.new = x.bits.row & 1 != 0;
                            if (v == 0) w.shown.store(x.bits.row, .monotonic);
                        }
                    }
                    for (m.out[0..lanes], &x.at, 0..) |*o, *y, k| {
                        const goal = x.held[(x.head + memory - k * apart) % memory];
                        if (x.fresh) y.* = goal;
                        y.* += (goal - y.*) * glide;
                        o.cv.data[v][i] = y.*;
                    }
                    if (at >= 0) x.fresh = false;
                    m.out[4].cv.data[v][i] = x.bits.value(long);
                    m.out[5].cv.data[v][i] = flag(at >= 0 and x.new and at - @floor(at) < 0.5);
                }
            }
        },
        .switchback => |*voices| {
            var plan = planOf(m);
            // While it waits it stands on its level, so a knob must not make it jump.
            for (&plan.levels, &plan.curves, 0..) |*l, *c, i| {
                l.* = s[first_stage + 3 * i] * 0.01;
                c.* = s[first_stage + 3 * i + 2] * 0.01;
            }
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    // One unit of the cable is four octaves at the end of the knob.
                    const faster = if (in.count[1] == 0) 1 else @exp2(std.math.clamp(-finite(in.cvAt(1, v, i)) * s[4] * 0.04, -8, 8));
                    if (x.path.next(&plan, in.cvAt(0, v, i) >= 0.5, faster, rate)) x.left = @intFromFloat(0.005 * rate);
                    m.out[0].cv.data[v][i] = x.path.value * if (in.count[2] == 0) 1 else finite(in.cvAt(2, v, i));
                    m.out[1].cv.data[v][i] = if (x.path.stage) |k| @as(f32, @floatFromInt(k)) / (stages - 1) else 0;
                    m.out[2].cv.data[v][i] = flag(x.path.stage != null);
                    m.out[3].cv.data[v][i] = flag(x.left > 0);
                    x.left -|= 1;
                }
            }
            w.shown.store(voices[0].path.stage orelse std.math.maxInt(u32), .monotonic);
        },
        .crossroads => |*voices| {
            const by: usize = @intCast(m.nearest(0));
            const way: u32 = @intCast(m.nearest(1));
            const ways: u32 = @intCast(m.nearest(2));
            const around: f32 = @floatFromInt(ways);
            const wide = @max(0.001, s[5] * 0.01);
            const heard = m.nearest(6) == 1;
            const reach = 1 - @exp(-1 / (0.002 * rate));
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    const cable = in.count[4] > 0;
                    const at = if (!cable and by == 0) 0 else x.beat.next(&.{ .clock = if (cable) in.cvAt(4, v, i) else null, .reset = 0, .cycle = if (by > 0) Works.beats[by - 1] else null, .hz = 1, .rate = rate, .ctx = ctx }, i);
                    // Before the first tick, the first way is open.
                    const n: u64 = if (at < 0) 0 else @intFromFloat(@floor(at));
                    const step: f32 = if (at < 0 or !cable and by == 0) 0 else @floatFromInt(along(way, n, ways, v, 61));
                    const place = @mod(step + std.math.clamp(s[3] * 0.01 + finite(in.cvAt(5, v, i)) * s[4] * 0.01, -8, 8) * (around - 1), around);
                    if (v == 0) w.shown.store(@as(u32, @intFromFloat(@round(place))) % ways, .monotonic);
                    var sum = both(0);
                    for (&x.gains, 0..) |*g, k| {
                        const straight = @abs(place - @as(f32, @floatFromInt(k)));
                        const far = if (k < ways) @min(straight, around - straight) else 9;
                        // Two that are half open are together as loud as one.
                        const goal = @sqrt(std.math.clamp(0.5 + (0.5 - far) / wide, 0, 1));
                        if (std.math.isNan(g.*)) g.* = goal;
                        g.* = if (@abs(goal - g.*) < 1e-5) goal else g.* + (goal - g.*) * reach;
                        sum += Module.finite(in.get(k, v, i)) * both(g.*);
                    }
                    m.out[0].audio.data[v][i] = sum;
                    const sent = if (heard) sum else Module.finite(in.get(0, v, i));
                    for (m.out[1 .. 1 + lanes], x.gains) |*o, g| o.audio.data[v][i] = sent * both(g);
                }
            }
        },
    }
}
test {
    _ = @import("wilds_tests.zig");
}
