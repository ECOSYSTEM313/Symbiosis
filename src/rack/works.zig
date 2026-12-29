//! The works of a modular system: what keeps time, what steps, what decides
//! and what adds up. A sequencer on a grid, a clock with four hands, a
//! quantizer, a judge of voltages, a mixer for them, a source of chaos, and a
//! matrix for sounds. Each works on all voices at once.
const std = @import("std");
const synth = @import("synth");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Param = Module.Param;
const Pair = sig.Pair;
const both = sig.both;
const Works = @This();

pub const Kind = enum { orb_weaver, cicada, stepping_stones, beaver, estuary, whirlpool, braided_river };

/// Quarter-note beats per cycle. The index after Off is saved in projects.
pub const beats = [_]f64{ 0.125, 0.25, 0.5, 1, 2, 4, 8, 16, 32 };
pub const division_names = [beats.len + 1][]const u8{ "Off", "1/32", "1/16", "1/8", "1/4", "1/2", "1/1", "2/1", "4/1", "8/1" };
/// Notes of a scale, the lowest bit for its root.
pub const scales = [_]struct { []const u8, u12 }{
    .{ "Chromatic", 0xfff },           .{ "Major", 0b101010110101 },      .{ "Minor", 0b010110101101 },
    .{ "Harmonic", 0b100110101101 },   .{ "Dorian", 0b011010101101 },     .{ "Phrygian", 0b010110101011 },
    .{ "Lydian", 0b101011010101 },     .{ "Mixolydian", 0b011010110101 }, .{ "Pent major", 0b001010010101 },
    .{ "Pent minor", 0b010010101001 }, .{ "Blues", 0b010011101001 },      .{ "Whole tone", 0b010101010101 },
    .{ "Fifths", 0b000010000001 },     .{ "Octaves", 0b000000000001 },
};
pub const scale_names = blk: {
    var a: [scales.len][]const u8 = undefined;
    for (&a, scales) |*n, s| n.* = s[0];
    break :blk a;
};
pub const root_names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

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
pub const rate_hz = Param{ .name = "RATE HZ", .min = 5, .max = 5000, .initial = 400, .log = true, .digits = 2 };

/// Steps of Orb Weaver. Their notes come first and then how often they sound,
/// both drawn on the panel and not turned.
pub const steps = 16;
pub const first_note = 9;
pub const first_chance = first_note + steps;
const weaver_params = blk: {
    var a: [first_chance + steps]Param = undefined;
    a[0] = choice("SYNC", &division_names, 2);
    a[1] = rate_hz;
    a[2] = choice("WALK", &.{ "Forward", "Backward", "To and fro", "Random", "Grid" }, 0);
    a[3] = range("STEPS", 1, steps, steps);
    a[4] = range("DOWN", 1, 16, 4);
    a[5] = knob("LENGTH", 50);
    a[6] = range("GLIDE MS", 0, 1000, 0);
    a[7] = choice("SCALE", &scale_names, 0);
    a[8] = choice("ROOT", &root_names, 0);
    const notes = [steps]i32{ 0, 0, 12, 0, 7, 0, 10, 12, 0, 3, 0, 12, 7, 5, 3, -2 };
    const chances = [steps]i32{ 100, 0, 100, 100, 0, 100, 100, 0, 100, 100, 0, 100, 100, 60, 100, 60 };
    for (0..steps) |i| {
        a[first_note + i] = .{ .name = std.fmt.comptimePrint("NOTE {d}", .{i + 1}), .min = -24, .max = 24, .initial = notes[i], .hidden = true };
        a[first_chance + i] = .{ .name = std.fmt.comptimePrint("CHANCE {d}", .{i + 1}), .initial = chances[i], .hidden = true };
    }
    break :blk a;
};
const hands = 4;
const first_hand = 4;
const cicada_params = blk: {
    var a: [first_hand + 4 * hands]Param = undefined;
    a[0] = choice("SYNC", &division_names, 2);
    a[1] = rate_hz;
    a[2] = knob("SWING", 0);
    a[3] = range("WIDTH", 1, 100, 50);
    // Every step, a rhythm of five in sixteen, each beat and each bar.
    const starts = [hands][4]i32{ .{ 1, 1, 1, 0 }, .{ 1, 5, 16, 0 }, .{ 4, 1, 1, 0 }, .{ 16, 1, 1, 0 } };
    for (starts, 0..) |s, i| {
        const at = first_hand + 4 * i;
        const letter = [1]u8{'A' + i};
        a[at] = range("DIVIDE " ++ letter, 1, 64, s[0]);
        a[at + 1] = range("HITS " ++ letter, 0, 32, s[1]);
        a[at + 2] = range("OF " ++ letter, 1, 32, s[2]);
        a[at + 3] = range("TURN " ++ letter, 0, 31, s[3]);
    }
    break :blk a;
};
const lanes = 4;
const river_params = blk: {
    var a: [lanes * lanes]Param = undefined;
    for (0..lanes) |out| for (0..lanes) |in| {
        a[out * lanes + in] = range(std.fmt.comptimePrint("{d} TO {c}", .{ in + 1, 'A' + out }), -100, 100, if (in == out) 100 else 0);
    };
    break :blk a;
};

const table = blk: {
    @setEvalBranchQuota(20000);
    break :blk std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .orb_weaver = .{ .name = "Orb Weaver", .what = "Step sequencer", .words = "cartesian grid rene cv sequencer 16 step pitch gate probability moog 960 sq-10 marbles", .in = &.{ cv("Clock"), cv("Reset"), cv("Down"), cv("Add") }, .out = &.{ cv("Pitch"), cv("Gate"), cv("Round") }, .params = &weaver_params },
        .cicada = .{ .name = "Cicada", .what = "Clock and rhythms", .words = "clock divider euclidean trigger pulse swing master pamela tempi", .in = &.{ cv("Clock"), cv("Reset") }, .out = &.{ cv("A"), cv("B"), cv("C"), cv("D"), cv("Ramp") }, .params = &cicada_params },
        .stepping_stones = .{ .name = "Stepping Stones", .what = "Quantizer", .words = "quantize scale sample hold pitch notes key", .in = &.{ cv("In"), cv("Trig"), cv("Add") }, .out = &.{ cv("Out"), cv("New") }, .params = &.{
            choice("SCALE", &scale_names, 1),
            choice("ROOT", &root_names, 0),
            range("REACH", -200, 200, 100),
            range("MOVE", -36, 36, 0),
            knob("STEADY", 20),
            range("GLIDE MS", 0, 1000, 0),
        } },
        .beaver = .{ .name = "Beaver", .what = "Compare and decide", .words = "comparator logic gate and or xor window schmitt flip flop divider maximum minimum rectify", .in = &.{ cv("A"), cv("B") }, .out = &.{ cv("A over"), cv("B over"), cv("Logic"), cv("Flip"), cv("Higher"), cv("Lower") }, .params = &.{
            range("OVER A", -100, 100, 50),
            range("OVER B", -100, 100, 50),
            knob("MARGIN", 5),
            choice("LOGIC", &.{ "And", "Or", "One of", "Not and", "Neither", "Same" }, 0),
        } },
        .estuary = .{ .name = "Estuary", .what = "Voltage mixer", .words = "attenuverter offset attenuator inverter cv mixer sum slew lag scale", .in = &.{ cv("1"), cv("2"), cv("3"), cv("4") }, .out = &.{ cv("1"), cv("2"), cv("3"), cv("4"), cv("Sum"), cv("Minus") }, .params = &.{
            range("AMT 1", -200, 200, 100), range("AMT 2", -200, 200, 100),                       range("AMT 3", -200, 200, 100), range("AMT 4", -200, 200, 100),
            range("PLUS 1", -100, 100, 0),  range("PLUS 2", -100, 100, 0),                        range("PLUS 3", -100, 100, 0),  range("PLUS 4", -100, 100, 0),
            range("SLEW MS", 0, 2000, 0),   choice("LIMIT", &.{ "Off", "-1 to 1", "0 to 1" }, 0),
        } },
        .whirlpool = .{ .name = "Whirlpool", .what = "Chaos", .words = "chaos lorenz rossler double scroll chua attractor quadrature lfo sine cosine random wander", .in = &.{ cv("Rate"), cv("Reset") }, .out = &.{ cv("X"), cv("Y"), cv("Z"), cv("Gate") }, .params = &.{
            choice("SHAPE", &Eddy.names, 1),
            .{ .name = "RATE HZ", .min = 1, .max = 10000, .initial = 50, .log = true, .digits = 2 },
            range("CV AMT", -100, 100, 50),
            knob("CHAOS", 50),
            knob("AMOUNT", 100),
            choice("RANGE", &.{ "-1 to 1", "0 to 1" }, 0),
        } },
        .braided_river = .{ .name = "Braided River", .what = "Matrix mixer", .words = "matrix mixer router feedback 4x4 patchbay send", .in = &.{ audio("1"), audio("2"), audio("3"), audio("4") }, .out = &.{ audio("A"), audio("B"), audio("C"), audio("D") }, .params = &river_params },
    });
};
pub fn describe(kind: Kind) *const Module.Descriptor {
    return table.getPtrConst(kind);
}

/// Where a module is in its steps: the whole ones since the start and how far
/// the present one has gone.
pub const Beat = struct {
    /// Before the first tick there is nothing yet.
    at: f64 = -1,
    /// Where the song was when it began anew.
    base: f64 = 0,
    period: f64 = 0.5,
    since: f64 = 0,
    clock: bool = false,
    again: bool = false,
    /// It has gone by the song, so what came before does not count.
    locked: bool = false,

    pub const Source = struct { clock: ?f32, reset: f32, cycle: ?f64, hz: f64, rate: f64, ctx: *const sig.Context };
    pub fn next(b: *Beat, s: *const Source, i: usize) f64 {
        const reset = s.reset >= 0.5;
        const anew = reset and !b.again;
        b.again = reset;
        if (s.clock) |x| {
            const up = x >= 0.5;
            const tick = up and !b.clock;
            b.clock = up;
            b.since += 1 / s.rate;
            if (b.locked) b.at = -1;
            b.locked = false;
            var whole = @floor(b.at);
            // After a reset, the next tick is the first.
            if (anew) whole = -1;
            if (tick) {
                if (b.at >= 0 and !anew) b.period = std.math.clamp(b.since, 0.0005, 16);
                b.since = 0;
                whole += 1;
            }
            b.at = if (whole < 0) -1 else whole + @min(0.9999, b.since / b.period);
            return b.at;
        }
        if (s.cycle) |cycle| if (s.ctx.playing) {
            const now = (s.ctx.position + s.ctx.increment * @as(f64, @floatFromInt(i))) / (960 * cycle);
            if (!b.locked or s.ctx.jump and i == 0) b.base = 0;
            // A song begins at its beginning, but for the last bit of a tick.
            if (anew) b.base = @floor(now + 1e-6);
            b.locked = true;
            b.at = @max(0, now + 1e-9 - b.base);
            return b.at;
        };
        b.locked = false;
        const step = if (s.cycle) |cycle| s.ctx.tempo / 60 / cycle / s.rate else s.hz / s.rate;
        b.at = if (anew or b.at < 0) 0 else b.at + step;
        // Far too many for anybody to count, but a number has only so many digits.
        if (b.at > 1e9) b.at -= 1e9;
        return b.at;
    }
};

/// A number from 0 to 1 that is always the same for the same step.
pub fn lot(step: u64, voice: usize, salt: u64) f32 {
    var x = step *% 0x9e3779b97f4a7c15 +% (@as(u64, voice) << 40) +% salt *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
    x ^= x >> 31;
    return @as(f32, @floatFromInt(x >> 40)) / (1 << 24);
}
pub const Walk = enum { forward, backward, to_and_fro, random, grid };
/// Which step is on with the n-th tick.
pub fn stepAt(walk: Walk, n: u64, down: u64, many: u32) u32 {
    const all: u64 = @max(1, many);
    return @intCast(switch (walk) {
        .forward => n % all,
        .backward => all - 1 - n % all,
        // The ends are not played twice.
        .to_and_fro => blk: {
            const round = @max(1, 2 * all - 2);
            const k = n % round;
            break :blk if (k < all) k else round - k;
        },
        .random => @min(all - 1, @as(u64, @intFromFloat(lot(n, 0, 77) * @as(f32, @floatFromInt(all))))),
        .grid => (n % 4 + 4 * (down % 4)) % all,
    });
}
/// Whether one of so many hits falls on this step, as evenly as can be.
pub fn falls(step: u64, hits: u32, of: u32, turn: u32) bool {
    const n: u64 = @max(1, of);
    const h: u64 = @min(hits, n);
    const i = (step + turn) % n;
    return (i * h) % n < h;
}
/// The nearest note of a scale, in octaves. `held` is the one before, which
/// keeps its place until another is nearer by more than `steady` half steps.
pub fn nearest(x: f32, mask: u12, root: u32, held: ?f32, steady: f32) f32 {
    const half = std.math.clamp(x, -12, 12) * 12;
    const middle: i32 = @intFromFloat(@round(half));
    var best: f32 = half;
    var off: f32 = 1000;
    // Outward from the nearest key. The first that belongs to the scale is it,
    // or the one as far away on the other side.
    for (0..13) |away| {
        for ([_]i32{ 1, -1 }) |side| {
            const k = middle + side * @as(i32, @intCast(away));
            const step: u4 = @intCast(@mod(k - @as(i32, @intCast(root)), 12));
            if (mask >> step & 1 == 0) continue;
            const d = @abs(half - @as(f32, @floatFromInt(k)));
            if (d >= off) continue;
            off = d;
            best = @floatFromInt(k);
        }
        if (off < 1000) break;
    }
    if (held) |h| if (@abs(half - h * 12) <= off + steady) return h;
    return best / 12;
}

/// Three numbers that chase each other round. Two of them are equations of the
/// weather and of nothing in particular, one is an electric circuit, and one is
/// only a circle.
pub const Eddy = struct {
    pub const names = [_][]const u8{ "Circle", "Lorenz", "Rossler", "Two scrolls" };
    x: [3]f32 = .{ 0.1, 0, 0 },
    shape: ?u32 = null,

    /// About how long one round takes, in the time of the equations.
    const rounds = [_]f32{ std.math.tau, 0.75, 6, 2.4 };
    fn begin(e: *Eddy, shape: u32, voice: usize) void {
        const off = @as(f32, @floatFromInt(voice)) * 0.013;
        e.shape = shape;
        e.x = switch (shape) {
            0 => .{ 0, 1, 0 },
            1 => .{ 2 + off, 3, 20 },
            2 => .{ 3 + off, 1, 0.2 },
            else => .{ 0.3 + off, 0, 0 },
        };
    }
    fn slope(shape: u32, chaos: f32, p: @Vector(3, f32)) @Vector(3, f32) {
        const x = p[0];
        const y = p[1];
        const z = p[2];
        return switch (shape) {
            1 => .{ 10 * (y - x), x * (24.5 + 20 * chaos - z) - y, x * y - 8.0 / 3.0 * z },
            2 => .{ -y - z, x + 0.2 * y, 0.2 + z * (x - 3 - 5 * chaos) },
            // The circuit of Leon Chua, with a cubic for its odd resistor.
            else => blk: {
                const a = 8.8 + 1.4 * chaos;
                break :blk .{ a * (y - x * x * x / 16 + x / 6), x - y + z, -14 * y };
            },
        };
    }
    fn next(e: *Eddy, shape: u32, chaos: f32, share: f32, voice: usize) [3]f32 {
        if (e.shape != shape) e.begin(shape, voice);
        const dt = @min(share, 0.25) * rounds[@min(shape, rounds.len - 1)];
        if (shape == 0) {
            // Turned as a pointer, and kept at its length.
            const re = e.x[1] * @cos(dt) - e.x[0] * @sin(dt);
            const im = e.x[0] * @cos(dt) + e.x[1] * @sin(dt);
            const long = 1 / @sqrt(re * re + im * im);
            e.x = .{ im * long, re * long, 0 };
            return .{ e.x[0], e.x[1], 2 * e.x[0] * e.x[1] };
        }
        const many: u32 = @intFromFloat(@max(1, @ceil(dt / 0.01)));
        const h: @Vector(3, f32) = @splat(dt / @as(f32, @floatFromInt(many)));
        const half: @Vector(3, f32) = @splat(0.5);
        const two: @Vector(3, f32) = @splat(2);
        const six: @Vector(3, f32) = @splat(6);
        var p: @Vector(3, f32) = e.x;
        for (0..many) |_| {
            const a = slope(shape, chaos, p);
            const b = slope(shape, chaos, p + a * h * half);
            const c = slope(shape, chaos, p + b * h * half);
            const d = slope(shape, chaos, p + c * h);
            p += (a + two * b + two * c + d) * h / six;
        }
        e.x = p;
        for (e.x) |v| if (!(@abs(v) < 1000)) {
            e.begin(shape, voice);
            break;
        };
        const v = e.x;
        const o: [3]f32 = switch (shape) {
            1 => .{ v[0] / 22, v[1] / 28, (v[2] - 25) / 26 },
            2 => .{ v[0] / 14, v[1] / 14, v[2] / 16 - 1 },
            else => .{ v[0] / 3.6, v[1] / 0.75, v[2] / 5 },
        };
        return .{ std.math.clamp(o[0], -1, 1), std.math.clamp(o[1], -1, 1), std.math.clamp(o[2], -1, 1) };
    }
    /// A round trip for the panel.
    pub fn picture(shape: u32, chaos: f32, out: [][2]f32) void {
        var e = Eddy{};
        for (0..400) |_| _ = e.next(shape, chaos, 0.02, 0);
        for (out) |*p| {
            const o = e.next(shape, chaos, 0.02, 0);
            p.* = .{ o[0], if (shape == 1) o[2] else o[1] };
        }
    }
};

const Weaver = struct { beat: Beat = .{}, tick: ?u64 = null, down: u64 = 0, high: bool = false, pitch: f32 = 0, goal: f32 = 0, sounds: bool = false, fresh: bool = true };
const Stone = struct { held: ?f32 = null, seen: f32 = std.math.nan(f32), at: f32 = 0, trig: bool = false, left: u32 = 0, fresh: bool = true };
const Judge = struct { over: [2]bool = .{ false, false }, yes: bool = false, flip: bool = false };
const Pool = struct { eddy: Eddy = .{}, reset: bool = false };
pub const State = union(Kind) {
    orb_weaver: [sig.voices]Weaver,
    cicada: [sig.voices]Beat,
    stepping_stones: [sig.voices]Stone,
    beaver: [sig.voices]Judge,
    estuary: [sig.voices][lanes]?f32,
    whirlpool: [sig.voices]Pool,
    /// The gains, as they glide.
    braided_river: [lanes * lanes]?f32,
};

state: State,
/// Which step is on, for the panel.
shown: std.atomic.Value(u32) = .init(0),

pub fn create(alloc: std.mem.Allocator, kind: Kind) !*Works {
    const w = try alloc.create(Works);
    w.* = .{ .state = switch (kind) {
        .orb_weaver => .{ .orb_weaver = @splat(.{}) },
        .cicada => .{ .cicada = @splat(.{}) },
        .stepping_stones => .{ .stepping_stones = @splat(.{}) },
        .beaver => .{ .beaver = @splat(.{}) },
        .estuary => .{ .estuary = @splat(@splat(null)) },
        .whirlpool => .{ .whirlpool = @splat(.{}) },
        .braided_river => .{ .braided_river = @splat(null) },
    } };
    return w;
}

fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) x else 0;
}
fn high(yes: bool) f32 {
    return if (yes) 1 else 0;
}

pub fn process(w: *Works, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    switch (w.state) {
        .orb_weaver => |*voices| {
            const sync: usize = @intCast(m.nearest(0));
            const walk: Walk = @fromBackingInt(@intCast(m.nearest(2)));
            const many: u32 = @intCast(m.nearest(3));
            const every: u64 = @intCast(m.nearest(4));
            const length = s[5] * 0.01;
            const hz = @exp2(s[1]) * 0.01;
            const glide = if (s[6] < 0.5) 1 else 1 - @exp(-3 / (s[6] * 0.001 * rate));
            const mask = scales[@intCast(m.nearest(7))][1];
            const root: u32 = @intCast(m.nearest(8));
            for (0..in.voices) |v| {
                const x = &voices[v];
                for (from..to) |i| {
                    const at = x.beat.next(&.{ .clock = if (in.count[0] > 0) in.cvAt(0, v, i) else null, .reset = in.cvAt(1, v, i), .cycle = if (sync > 0) beats[sync - 1] else null, .hz = hz, .rate = rate, .ctx = ctx }, i);
                    if (in.count[2] > 0) {
                        const h = in.cvAt(2, v, i) >= 0.5;
                        if (h and !x.high) x.down += 1;
                        x.high = h;
                    }
                    if (at < 0) {
                        x.tick = null;
                        x.sounds = false;
                        x.down = 0;
                    } else {
                        const n: u64 = @intFromFloat(@floor(at));
                        const step = stepAt(walk, n, if (in.count[2] > 0) x.down else n / every, many);
                        // The notes are looked up with every step and once in a block.
                        const look = x.tick != n or i == from;
                        if (x.tick != n) {
                            x.tick = n;
                            x.sounds = lot(n, v, 5) < @as(f32, @floatFromInt(m.nearest(first_chance + step))) * 0.01;
                            if (v == 0) w.shown.store(step, .monotonic);
                        }
                        // A step that is silent leaves the pitch where it was, so
                        // that a sound that is dying keeps its note.
                        if (x.sounds and look) x.goal = nearest(@as(f32, @floatFromInt(m.nearest(first_note + step))) / 12, mask, root, null, 0);
                    }
                    if (x.fresh) x.pitch = x.goal;
                    if (x.sounds) x.fresh = false;
                    x.pitch += (x.goal - x.pitch) * glide;
                    const share: f32 = if (at < 0) 1 else @floatCast(at - @floor(at));
                    m.out[0].cv.data[v][i] = x.pitch + finite(in.cvAt(3, v, i));
                    m.out[1].cv.data[v][i] = high(x.sounds and (length >= 0.995 or share < length));
                    m.out[2].cv.data[v][i] = high(at >= 0 and share < 0.5 and x.tick.? % @max(1, many) == 0);
                }
            }
        },
        .cicada => |*voices| {
            const sync: usize = @intCast(m.nearest(0));
            const width = @max(0.01, s[3] * 0.01);
            const hz = @exp2(s[1]) * 0.01;
            var plays: [hands][4]u32 = undefined;
            for (&plays, 0..) |*h, k| for (h, 0..) |*x, j| {
                x.* = @intCast(m.nearest(first_hand + 4 * k + j));
            };
            // How late the second of two steps comes: up to three quarters of the way.
            const swing = 0.5 + 0.25 * @as(f64, s[2]) * 0.01;
            for (0..in.voices) |v| for (from..to) |i| {
                const raw = voices[v].next(&.{ .clock = if (in.count[0] > 0) in.cvAt(0, v, i) else null, .reset = in.cvAt(1, v, i), .cycle = if (sync > 0) beats[sync - 1] else null, .hz = hz, .rate = rate, .ctx = ctx }, i);
                if (raw < 0) {
                    for (m.out[0 .. hands + 1]) |*o| o.cv.data[v][i] = 0;
                    continue;
                }
                const pairs = @floor(raw / 2);
                const inside = raw / 2 - pairs;
                const at = 2 * pairs + if (inside < swing) inside / swing else 1 + (inside - swing) / (1 - swing);
                for (plays, 0..) |h, k| {
                    const every: f64 = @floatFromInt(h[0]);
                    const long = at / every;
                    const n = @floor(long);
                    const on = falls(@intFromFloat(n), h[1], h[2], h[3]);
                    m.out[k].cv.data[v][i] = high(on and long - n < width);
                    if (v == 0 and k == 0) w.shown.store(@truncate(@as(u64, @intFromFloat(at))), .monotonic);
                }
                m.out[hands].cv.data[v][i] = @floatCast(at - @floor(at));
            };
        },
        .stepping_stones => |*voices| {
            const mask = scales[@intCast(m.nearest(0))][1];
            const root: u32 = @intCast(m.nearest(1));
            const glide = if (s[5] < 0.5) 1 else 1 - @exp(-3 / (s[5] * 0.001 * rate));
            const move = @as(f32, @floatFromInt(m.nearest(3))) / 12;
            for (0..in.voices) |v| for (from..to) |i| {
                const x = &voices[v];
                const trig = in.cvAt(1, v, i) >= 0.5;
                const wish = finite(in.cvAt(0, v, i)) * s[2] * 0.01 + finite(in.cvAt(2, v, i));
                // What stands still stays on its note, unless a knob has turned.
                if (in.count[1] == 0 and (wish != x.seen or i == from) or trig and !x.trig or x.held == null) {
                    x.seen = wish;
                    const note = nearest(wish, mask, root, if (in.count[1] == 0) x.held else null, s[4] * 0.01);
                    // A note that comes again with a trigger is a new one too.
                    if (x.held != note or trig and !x.trig) x.left = @intFromFloat(0.005 * rate);
                    x.held = note;
                }
                x.trig = trig;
                const goal = x.held.? + move;
                if (x.fresh) x.at = goal;
                x.fresh = false;
                x.at += (goal - x.at) * glide;
                m.out[0].cv.data[v][i] = x.at;
                m.out[1].cv.data[v][i] = high(x.left > 0);
                x.left -|= 1;
            };
        },
        .beaver => |*voices| {
            const margin = s[2] * 0.005;
            for (0..in.voices) |v| for (from..to) |i| {
                const x = &voices[v];
                const values = [2]f32{ finite(in.cvAt(0, v, i)), finite(in.cvAt(1, v, i)) };
                for (&x.over, values, 0..) |*o, a, k| {
                    const line = s[k] * 0.01;
                    // It has to go back a little further than it came.
                    o.* = if (o.*) a >= line - margin else a >= line + margin;
                }
                const a = x.over[0];
                const b = x.over[1];
                const yes = switch (m.nearest(3)) {
                    0 => a and b,
                    1 => a or b,
                    2 => a != b,
                    3 => !(a and b),
                    4 => !(a or b),
                    else => a == b,
                };
                if (yes and !x.yes) x.flip = !x.flip;
                x.yes = yes;
                const outs = [6]f32{ high(a), high(b), high(yes), high(x.flip), @max(values[0], values[1]), @min(values[0], values[1]) };
                for (m.out[0..6], outs) |*o, y| o.cv.data[v][i] = y;
            };
        },
        .estuary => |*voices| {
            const lag = if (s[8] < 0.5) 1 else 1 - @exp(-3 / (s[8] * 0.001 * rate));
            const bounds: [2]f32 = switch (m.nearest(9)) {
                0 => .{ -1000, 1000 },
                1 => .{ -1, 1 },
                else => .{ 0, 1 },
            };
            for (0..in.voices) |v| for (from..to) |i| {
                var sum: f32 = 0;
                for (0..lanes) |k| {
                    const goal = std.math.clamp(finite(in.cvAt(k, v, i)) * s[k] * 0.01 + s[4 + k] * 0.01, bounds[0], bounds[1]);
                    const was = voices[v][k] orelse goal;
                    const now = was + (goal - was) * lag;
                    voices[v][k] = now;
                    m.out[k].cv.data[v][i] = now;
                    sum += now;
                }
                sum = std.math.clamp(sum, bounds[0], bounds[1]);
                m.out[4].cv.data[v][i] = sum;
                m.out[5].cv.data[v][i] = -sum;
            };
        },
        .whirlpool => |*voices| {
            const shape: u32 = @intCast(m.nearest(0));
            const hz = @exp2(s[1]) * 0.01;
            const amount = s[4] * 0.01;
            const up = m.nearest(5) == 1;
            for (0..in.voices) |v| for (from..to) |i| {
                const x = &voices[v];
                const reset = in.cvAt(1, v, i) >= 0.5;
                if (reset and !x.reset) x.eddy.begin(shape, v);
                x.reset = reset;
                // One unit of the cable is four octaves at the end of the knob.
                const bend = if (in.count[0] == 0) 1 else @exp2(std.math.clamp(finite(in.cvAt(0, v, i)) * s[2] * 0.04, -8, 8));
                const o = x.eddy.next(shape, s[3] * 0.01, hz * bend / rate, v);
                for (m.out[0..3], o) |*y, value| y.cv.data[v][i] = amount * if (up) 0.5 + 0.5 * value else value;
                m.out[3].cv.data[v][i] = high(o[0] > 0);
            };
        },
        .braided_river => |*gains| {
            const reach = 1 - @exp(-1 / (0.005 * rate));
            for (from..to) |i| {
                var now: [lanes * lanes]f32 = undefined;
                for (gains, &now, 0..) |*g, *n, k| {
                    const goal = m.heard(k) * 0.01;
                    const was = g.* orelse goal;
                    n.* = if (@abs(goal - was) < 1e-5) goal else was + (goal - was) * reach;
                    g.* = n.*;
                }
                for (0..in.voices) |v| {
                    var x: [lanes]Pair = undefined;
                    for (&x, 0..) |*y, k| y.* = if (in.count[k] == 0) both(0) else Module.finite(in.get(k, v, i));
                    for (0..lanes) |out| {
                        var sum = both(0);
                        for (0..lanes) |k| sum += x[k] * both(now[out * lanes + k]);
                        m.out[out].audio.data[v][i] = sum;
                    }
                }
            }
        },
    }
}
test {
    _ = @import("works_tests.zig");
}
