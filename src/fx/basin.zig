//! Great Basin: a hall of sixteen delays that all feed each other, in which the
//! bass, the middle and the treble each last as long as they are told to. The
//! first echoes are those of a room of a given size, with walls of a given stuff.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Basin = @This();

const n = 16;
const V = @Vector(n, f32);
fn all(x: f32) V {
    return @splat(x);
}
/// Milliseconds around one delay at the middle of SIZE. No two share a rhythm.
const lengths = V{ 23.1, 26.3, 29.9, 33.1, 36.7, 40.9, 44.3, 49.1, 53.9, 58.3, 63.7, 68.9, 74.3, 80.9, 88.1, 97.3 };
/// How fast each delay sways, in Hz.
const sway = V{ 0.11, 0.73, 0.29, 0.53, 0.17, 0.89, 0.41, 0.67, 0.23, 0.79, 0.37, 0.61, 0.13, 0.97, 0.47, 0.71 };
/// Rows of a Hadamard matrix, so that the two sides hear the tail differently.
fn signs(comptime bits: usize) V {
    var a: [n]f32 = undefined;
    for (&a, 0..) |*x, i| x.* = if (@popCount(i & bits) % 2 == 0) 1 else -1;
    return a;
}
const feed_left = signs(3);
const feed_right = signs(6);
const hear_left = signs(5);
const hear_right = signs(10);

/// Four all-passes for each side, in milliseconds, that blur what goes in.
const blurs = [4][2]f32{ .{ 4.1, 4.3 }, .{ 5.7, 6.1 }, .{ 7.9, 8.3 }, .{ 10.3, 11.1 } };

/// What the walls are made of: how much they swallow at each bounce, and above
/// which frequency they swallow the treble.
const Stuff = struct { name: []const u8, swallows: f32, keeps: f32 };
pub const walls = [_]Stuff{
    .{ .name = "Concrete", .swallows = 0.02, .keeps = 9000 },
    .{ .name = "Brick", .swallows = 0.05, .keeps = 7000 },
    .{ .name = "Glass", .swallows = 0.07, .keeps = 12000 },
    .{ .name = "Wood", .swallows = 0.13, .keeps = 5500 },
    .{ .name = "Carpet", .swallows = 0.35, .keeps = 2600 },
    .{ .name = "Curtain", .swallows = 0.55, .keeps = 2200 },
    .{ .name = "Foam", .swallows = 0.82, .keeps = 1500 },
};
const wall_names = blk: {
    var a: [walls.len][]const u8 = undefined;
    for (&a, walls) |*x, w| x.* = w.name;
    break :blk a;
};
/// Every mirror image of the source behind one wall or two.
pub const images = blk: {
    var a: [24][3]i8 = undefined;
    var many: usize = 0;
    var x: i8 = -2;
    while (x <= 2) : (x += 1) {
        var y: i8 = -2;
        while (y <= 2) : (y += 1) {
            var z: i8 = -2;
            while (z <= 2) : (z += 1) {
                const bounces = @abs(x) + @abs(y) + @abs(z);
                if (bounces == 0 or bounces > 2) continue;
                a[many] = .{ x, y, z };
                many += 1;
            }
        }
    }
    std.debug.assert(many == a.len);
    break :blk a;
};
pub const Room = struct { wide: f32, deep: f32, high: f32, wall: usize };
/// The first echoes of a room: how many seconds after the sound itself each one
/// comes to two microphones, and how loud.
pub const Early = struct {
    seconds: [2][images.len]f32,
    gain: [2][images.len]f32,
    pub fn of(r: Room) Early {
        const source = [3]f32{ r.wide * 0.32, r.deep * 0.22, @min(1.5, r.high * 0.6) };
        const hearer = [3]f32{ r.wide * 0.58, r.deep * 0.71, @min(1.7, r.high * 0.7) };
        const size = [3]f32{ r.wide, r.deep, r.high };
        const back = @sqrt(1 - walls[r.wall].swallows);
        var out: Early = undefined;
        for (0..2) |side| {
            const left = side == 0;
            const mic = [3]f32{ hearer[0] + @as(f32, if (left) -0.15 else 0.15), hearer[1], hearer[2] };
            const direct = distance(source, mic);
            for (images, 0..) |image, i| {
                var at: [3]f32 = undefined;
                var bounces: u32 = 0;
                for (0..3) |k| {
                    const steps = image[k];
                    // Every second image is the source seen from the other side.
                    at[k] = @as(f32, @floatFromInt(steps)) * size[k] + if (@mod(steps, 2) == 0) source[k] else size[k] - source[k];
                    bounces += @abs(steps);
                }
                const far = distance(at, mic);
                // The microphones look to the front and a little to their side.
                const toward = ((at[0] - mic[0]) * @as(f32, if (left) -0.707 else 0.707) - (at[1] - mic[1]) * 0.707) / @max(0.01, far);
                out.seconds[side][i] = @max(0, far - direct) / 343;
                out.gain[side][i] = direct / @max(0.01, far) * std.math.pow(f32, back, @floatFromInt(bounces)) * (0.65 + 0.35 * toward);
            }
        }
        return out;
    }
    fn distance(a: [3]f32, b: [3]f32) f32 {
        var sum: f32 = 0;
        for (a, b) |x, y| sum += (x - y) * (x - y);
        return @sqrt(sum);
    }
};

/// What a sound loses each time around the lines: it is split into three bands,
/// each with a gain of its own. The crossovers are of Linkwitz and Riley, and
/// the low band is turned in phase as the second one turns the others. So the
/// gain at every frequency is a mean of the three, and a long tail can not grow
/// where two bands meet.
pub const Loss = struct {
    /// How far the one-poles of each crossover move per frame.
    low: f32 = 0,
    high: f32 = 0,
    gains: [3]V = @splat(@splat(1)),
    fn pole(hz: f32, rate: f32) f32 {
        const g = @tan(std.math.pi * @min(hz, rate * 0.45) / rate);
        return g / (1 + g);
    }
    /// The gain of each line at one frequency.
    pub fn at(s: *const Loss, hz: f32, rate: f32) V {
        const w = std.math.tau * hz / rate;
        const c = @cos(w);
        const minus = -@sin(w);
        const Complex = struct {
            re: f32,
            im: f32,
            const C = @This();
            fn times(a: C, b: C) C {
                return .{ .re = a.re * b.re - a.im * b.im, .im = a.re * b.im + a.im * b.re };
            }
        };
        // For each crossover, what its low and its high side let through: the
        // one-pole G (1 + 1/z) / (1 - (1 - 2G) / z) twice, and what is left of
        // it, twice and turned over.
        var side: [2][2]Complex = undefined;
        var turned: Complex = undefined;
        for ([2]f32{ s.low, s.high }, &side, 0..) |g, *out, which| {
            const top = Complex{ .re = g * (1 + c), .im = g * minus };
            const k = 1 - 2 * g;
            const under = Complex{ .re = 1 - k * c, .im = -k * minus };
            const size = under.re * under.re + under.im * under.im;
            const lp = Complex{ .re = (top.re * under.re + top.im * under.im) / size, .im = (top.im * under.re - top.re * under.im) / size };
            const rest = Complex{ .re = 1 - lp.re, .im = -lp.im };
            const high = rest.times(rest);
            out.* = .{ lp.times(lp), .{ .re = -high.re, .im = -high.im } };
            // Both sides of a crossover add up to an all-pass.
            if (which == 1) turned = .{ .re = 2 * lp.re - 1, .im = 2 * lp.im };
        }
        const low = side[0][0].times(turned);
        const upper_re = s.gains[1] * all(side[1][0].re) + s.gains[2] * all(side[1][1].re);
        const upper_im = s.gains[1] * all(side[1][0].im) + s.gains[2] * all(side[1][1].im);
        const re = s.gains[0] * all(low.re) + upper_re * all(side[0][1].re) - upper_im * all(side[0][1].im);
        const im = s.gains[0] * all(low.im) + upper_re * all(side[0][1].im) + upper_im * all(side[0][1].re);
        return @sqrt(re * re + im * im);
    }
    /// `frames` around each line, and how many seconds each band shall last.
    pub fn init(frames: V, seconds: [3]f32, corners: [2]f32, rate: f32) Loss {
        var s = Loss{ .low = pole(corners[0], rate), .high = pole(@max(corners[1], corners[0]), rate) };
        for (&s.gains, seconds) |*g, t| g.* = @exp(frames * all(-3 * std.math.ln10 / (@max(0.05, t) * rate)));
        return s;
    }
};
/// What the decay knobs ask for. Frequencies are those where the bands meet.
fn asked(p: Reader(info.params)) struct { [3]f32, [2]f32 } {
    return .{ .{ p.get("LOW S"), p.get("MID S"), p.get("HIGH S") }, .{ p.get("LOW HZ"), p.get("HIGH HZ") } };
}
fn scale(size: f32) f32 {
    return 0.3 * std.math.pow(f32, 20.0 / 3.0, size);
}
/// How many seconds a frequency lasts with these settings, as they stand on the
/// panel: what the decay curve beside the knobs shows.
pub fn lasts(values: []const f32, hz: f32, rate: f32) f32 {
    const p = Reader(info.params){ .v = values };
    const frames = lengths * all(scale(p.part("SIZE")) * rate / 1000);
    const seconds, const corners = asked(p);
    const loss = Loss.init(frames, seconds, corners, rate);
    // The mean of the lines, each of which loses its share in its own time.
    const g = loss.at(hz, rate);
    var sum: f32 = 0;
    inline for (0..n) |i| sum += -3 * std.math.ln10 * frames[i] / (@min(-1e-9, @log(@max(1e-9, g[i]))) * rate);
    return sum / n;
}

pub const info = Info{ .name = "Great Basin", .what = "Decay EQ hall", .words = "reverb hall fdn room walls freeze", .cv = "Decay", .mix = 30, .params = &.{
    d.Param{ .name = "LOW S", .min = 10, .max = 6000, .initial = 280, .log = true, .digits = 2 },
    d.Param{ .name = "MID S", .min = 10, .max = 6000, .initial = 220, .log = true, .digits = 2 },
    d.Param{ .name = "HIGH S", .min = 10, .max = 6000, .initial = 110, .log = true, .digits = 2 },
    d.curved("LOW HZ", 50, 1000, 250),
    d.curved("HIGH HZ", 1000, 16000, 4000),
    d.knob("SIZE", 50),
    d.choice("MATRIX", &.{ "Hadamard", "Holder" }, 0),
    d.knob("DIFFUSE", 75),
    d.range("PRE MS", 0, 250, 10),
    d.fine("ROOM W", 20, 600, 80),
    d.fine("ROOM D", 20, 1000, 120),
    d.fine("ROOM H", 20, 300, 40),
    d.choice("WALLS", &wall_names, 3),
    d.knob("EARLY", 40),
    d.knob("MOD", 25),
    d.knob("DUCK", 0),
    d.curved("LOW CUT", 20, 1000, 40),
    d.range("WIDTH", 0, 200, 100),
    d.toggle("FREEZE", false),
} };

rate: f32,
tank: []V,
head: usize = 0,
before: d.Line,
echoes: d.Line,
blur: [blurs.len]d.Line,
blur_frames: [blurs.len][2]u32,
loss: Loss = .{},
/// What the loss was worked out for.
made: [6]f32 = @splat(-1),
/// The two one-poles of each crossover, and the one that turns the low band.
states: [5]V = @splat(@splat(0)),
sines: V = @splat(0),
cosines: V = @splat(1),
turn: [2]V = @splat(@splat(0)),
reach: f32 = 0,
size: f32 = 0,
goal: f32 = 1,
glide: f32 = 1,
/// The room that was asked for, and its echoes as they are and as they become.
room: Room = .{ .wide = 0, .deep = 0, .high = 0, .wall = 0 },
early: Early = undefined,
frames: [2][images.len]f32 = undefined,
goals: [2][images.len]f32 = undefined,
early_gain: [2][images.len]f32 = undefined,
early_cut: d.Svf = .{},
early_setup: d.Svf.Setup = .{},
low: d.Svf = .{},
low_setup: d.Svf.Setup = .{},
frozen: bool = false,
open: f32 = 1,
/// Which matrix: all signs, or each delay minus twice the mean.
holder: bool = false,
level: f32 = 1,
soft: f32 = 0,
late: f32 = 0,
loud: f32 = 0,
width: f32 = 1,
duck: f32 = 0,
env: f32 = 0,
rates: [2]f32 = @splat(1),
seconds: [3]f32 = @splat(1),
corners: [2]f32 = @splat(1000),
bend: f32 = 0,
/// Frames until a signal at the jack may change the decay again.
wait: u8 = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Basin {
    const tank = try alloc.alloc(V, try std.math.ceilPowerOfTwo(usize, @intFromFloat(rate * 0.21)));
    errdefer alloc.free(tank);
    @memset(tank, all(0));
    var before = try d.Line.init(alloc, rate * 0.26);
    errdefer before.deinit(alloc);
    var echoes = try d.Line.init(alloc, rate * 0.95);
    errdefer echoes.deinit(alloc);
    var blur: [blurs.len]d.Line = undefined;
    var frames: [blurs.len][2]u32 = undefined;
    var got: usize = 0;
    errdefer for (blur[0..got]) |*l| l.deinit(alloc);
    for (&blur, &frames, blurs) |*l, *f, ms| {
        for (f, ms) |*x, m| x.* = @intFromFloat(m * rate / 1000);
        l.* = try .init(alloc, @floatFromInt(@max(f[0], f[1]) + 2));
        got += 1;
    }
    const angle = sway * all(std.math.tau / rate);
    var s = Basin{ .rate = rate, .tank = tank, .before = before, .echoes = echoes, .blur = blur, .blur_frames = frames, .turn = .{ @sin(angle), @cos(angle) } };
    // Each delay sways from a place of its own.
    var from: V = undefined;
    inline for (0..n) |i| from[i] = @as(f32, @floatFromInt(i * 7 % n)) / n * std.math.tau;
    s.sines = @sin(from);
    s.cosines = @cos(from);
    return s;
}
pub fn deinit(s: *Basin, alloc: std.mem.Allocator) void {
    alloc.free(s.tank);
    s.before.deinit(alloc);
    s.echoes.deinit(alloc);
    for (&s.blur) |*l| l.deinit(alloc);
}
pub fn begin(s: *Basin, p: Reader(info.params), c: *const Clock) void {
    const first = s.size == 0;
    s.goal = scale(p.part("SIZE"));
    if (first) s.size = s.goal;
    s.glide = d.reach(200, c.rate);
    s.frozen = p.on("FREEZE");
    s.holder = p.pick("MATRIX") == 1;
    const seconds, const corners = asked(p);
    s.seconds = seconds;
    s.corners = corners;
    s.work();
    s.reach = if (s.frozen) 0 else p.part("MOD") * 0.0009 * c.rate;
    s.soft = p.part("DIFFUSE") * 0.7;
    s.late = p.get("PRE MS") * c.rate / 1000;
    s.loud = p.part("EARLY");
    s.width = p.part("WIDTH");
    s.duck = p.part("DUCK");
    s.rates = .{ d.reach(4, c.rate), d.reach(220, c.rate) };
    s.low_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    const room = Room{ .wide = p.get("ROOM W"), .deep = p.get("ROOM D"), .high = p.get("ROOM H"), .wall = p.pick("WALLS") };
    if (!std.meta.eql(room, s.room)) {
        s.room = room;
        s.early = .of(room);
        for (&s.goals, s.early.seconds) |*side, from| for (side, from) |*x, t| {
            x.* = @min(s.echoes.most() - s.rate * 0.001, t * c.rate);
        };
        if (first) {
            s.frames = s.goals;
            s.early_gain = s.early.gain;
        }
        s.early_setup = .init(.low, walls[room.wall].keeps, std.math.sqrt1_2, 0, c.rate);
    }
    // The waves turn step by step, and keep their size.
    const length = @sqrt(s.sines * s.sines + s.cosines * s.cosines);
    s.sines /= length;
    s.cosines /= length;
}
/// The loss around the lines, anew where something has changed.
fn work(s: *Basin) void {
    const stretch = @exp2(s.bend * 2);
    const now = [6]f32{ s.seconds[0] * stretch, s.seconds[1] * stretch, s.seconds[2] * stretch, s.corners[0], s.corners[1], s.goal };
    if (std.mem.eql(f32, &now, &s.made)) return;
    s.made = now;
    s.loss = .init(lengths * all(s.goal * s.rate / 1000), now[0..3].*, s.corners, s.rate);
    // Long tails pile up, so they enter more quietly.
    const g = @min(0.99999, @reduce(.Add, s.loss.gains[1]) / n);
    s.level = std.math.pow(f32, 1 - g * g, 0.4);
}
fn hadamard(v: V) V {
    var x = v;
    inline for ([_]usize{ 1, 2, 4, 8 }) |span| {
        const other = comptime blk: {
            var m: [n]i32 = undefined;
            for (&m, 0..) |*y, i| y.* = @intCast(i ^ span);
            break :blk m;
        };
        x = @shuffle(f32, x, undefined, other) + x * signs(span);
    }
    return x * all(0.25);
}
/// One step of a one-pole.
fn onepole(state: *V, x: V, g: f32) V {
    const v = (x - state.*) * all(g);
    const y = v + state.*;
    state.* = y + v;
    return y;
}
pub fn tick(s: *Basin, in: Pair, _: Pair, cv: f32) Pair {
    if (s.wait > 0) s.wait -= 1 else if (cv != s.bend) {
        s.bend = std.math.clamp(cv, -4, 4);
        s.work();
        s.wait = 15;
    }
    s.open += ((if (s.frozen) @as(f32, 0) else 1) - s.open) * 0.002;
    s.size += (s.goal - s.size) * s.glide;
    if (@abs(s.goal - s.size) < 0.00001) s.size = s.goal;

    s.before.push(s.low.tick(&s.low_setup, in));
    const heard = s.before.read(s.late);
    s.echoes.push(heard);
    var taken: [2]f32 = @splat(0);
    for (0..2) |side| for (&s.frames[side], s.goals[side], &s.early_gain[side], s.early.gain[side]) |*at, goal, *g, wanted| {
        // A room that changes its size moves its walls, it does not jump.
        at.* += (goal - at.*) * 0.0004;
        g.* += (wanted - g.*) * 0.0004;
        const echo: [2]f32 = s.echoes.read(at.*);
        taken[side] += echo[side] * g.*;
    };
    const walled = s.early_cut.tick(&s.early_setup, @as(Pair, taken)) * both(0.45);

    var x = heard;
    for (&s.blur, s.blur_frames) |*l, f| {
        const old = Pair{ l.tap(f[0] - 1)[0], l.tap(f[1] - 1)[1] };
        const new = x - old * both(s.soft);
        l.push(new);
        x = old + new * both(s.soft);
    }

    var far = lengths * all(s.size * s.rate / 1000);
    if (s.reach > 0) far += s.sines * all(s.reach);
    const sine = s.sines;
    s.sines = sine * s.turn[1] + s.cosines * s.turn[0];
    s.cosines = s.cosines * s.turn[1] - sine * s.turn[0];
    // Between two frames some treble gets lost, which a frozen tail would not
    // survive.
    if (s.frozen) far = @round(far);
    var out: V = undefined;
    const mask = s.tank.len - 1;
    inline for (0..n) |i| {
        const at = std.math.clamp(far[i], 2, @as(f32, @floatFromInt(mask - 3)));
        const whole: usize = @intFromFloat(at);
        const t = at - @floor(at);
        const a = s.tank[(s.head -% whole +% 1) & mask][i];
        const b = s.tank[(s.head -% whole) & mask][i];
        const c = s.tank[(s.head -% whole -% 1) & mask][i];
        const e = s.tank[(s.head -% whole -% 2) & mask][i];
        const c1 = (c - a) * 0.5;
        const c2 = a - b * 2.5 + c * 2 - e * 0.5;
        const c3 = (e - a) * 0.5 + (b - c) * 1.5;
        out[i] = ((c3 * t + c2) * t + c1) * t + b;
    }

    var back = out;
    if (!s.frozen) {
        const one = onepole(&s.states[0], out, s.loss.low);
        const low = onepole(&s.states[1], one, s.loss.low);
        // What lies above the first crossover, and then the second one.
        const rest = one + one - low - out;
        const two = onepole(&s.states[2], rest, s.loss.high);
        const middle = onepole(&s.states[3], two, s.loss.high);
        const turned = onepole(&s.states[4], low, s.loss.high);
        back = (turned + turned - low) * s.loss.gains[0] + middle * s.loss.gains[1] + (two + two - middle - rest) * s.loss.gains[2];
    }
    back = if (s.holder) back - all(@reduce(.Add, back) * (2.0 / @as(f32, n))) else hadamard(back);
    x *= both(s.open * s.level * 0.25);
    s.tank[s.head] = back + feed_left * all(x[0]) + feed_right * all(x[1]);
    s.head = (s.head + 1) & mask;

    const tail = Pair{ @reduce(.Add, out * hear_left), @reduce(.Add, out * hear_right) } * both(0.35);
    const level = @min(1, d.loudest(in));
    s.env += (level - s.env) * s.rates[if (level > s.env) 0 else 1];
    return d.widen(tail + walled * both(s.loud), s.width) * both(1 / (1 + s.duck * s.env * 12));
}
