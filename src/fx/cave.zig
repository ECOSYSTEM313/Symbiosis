//! Crystal Caves, a rack of reverbs in one: rooms, plates, halls, a spring and
//! a network of neurons, each behind the same walls and the same electronics.
//! Ported from github.com/deastrobooking/Crystal-Caves.
const std = @import("std");
const d = @import("dsp.zig");
const Room = @import("z1.zig").Room;
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Cave = @This();
const tau = std.math.tau;
const clamp = std.math.clamp;

/// What the tail needs to know.
const Late = struct { size: f32, decay: f32, damping: f32, diffusion: f32, width: f32, larger: f32, darker: f32, frozen: bool };

fn between(x: f32, lo: f32, hi: f32) f32 {
    return lo + (hi - lo) * x;
}
/// 1 at the neutral place of a knob, and on to these at its ends.
fn around(x: f32, neutral: f32, lo: f32, hi: f32) f32 {
    return if (x <= neutral) between(x / neutral, lo, 1) else between((x - neutral) / (1 - neutral), 1, hi);
}
/// How much a one-pole keeps from frame to frame.
fn keeps(hz: f32, rate: f32) f32 {
    return @exp(-tau * hz / rate);
}

/// The rooms, the first four models.
const Hall = struct {
    room: Room,
    size: f32 = 0,
    damping: f32 = 0,
    width: f32 = 0,
    frozen: bool = false,
    fn init(alloc: std.mem.Allocator, rate: f32) !Hall {
        return .{ .room = try .init(alloc, rate) };
    }
    fn deinit(s: *Hall, alloc: std.mem.Allocator) void {
        s.room.deinit(alloc);
    }
    fn reset(s: *Hall) void {
        s.room.reset();
    }
    fn set(s: *Hall, p: *const Late) void {
        s.size = clamp(0.12 + p.size * 0.48 + p.decay * 0.36 + p.larger, 0, 1);
        s.damping = clamp(p.damping + p.darker, 0, 1);
        s.width = clamp(p.width / 1.5, 0, 1);
        s.frozen = p.frozen;
    }
    fn tick(s: *Hall, x: Pair) Pair {
        return s.room.tick(x, s.size, s.damping, s.width, s.frozen);
    }
};

/// How a network is tuned. The delays are frames at 48 kHz.
const Tuning = struct {
    lines: []const f32,
    blurs: [2][]const f32,
    /// How fast each delay sways, in Hz.
    sway: []const f32,
    /// What each side sends to the lines and hears of them. Without these, half
    /// of the lines belongs mostly to one side and half to the other.
    in: ?[2][]const f32 = null,
    out: ?[2][]const f32 = null,
    blur: f32,
    size: [2]f32,
    /// The furthest that a delay may move, and how far it does.
    reach: f32,
    depth: f32,
    seconds: [2]f32,
    darkest: f32,
    gain: f32,
    low_cut: f32 = 0,
    high_cut: f32 = 0,
    /// A slow turn of the whole tail, and how far it goes.
    spin: f32 = 0,
    turn: f32 = 0,
    /// How much longer the bass lasts, and where it ends.
    bass: f32 = 1,
    bass_hz: f32 = 500,
};
/// Delays that all feed each other through a Householder matrix.
fn Net(comptime t: Tuning) type {
    const n = t.lines.len;
    const V = @Vector(n, f32);
    const lines: V = t.lines[0..n].*;
    const sway: V = t.sway[0..n].*;
    const gains = blk: {
        var g: [2][2][n]f32 = undefined;
        for (0..n) |i| {
            const left = i < n / 2;
            const sign: f32 = if (i % 2 == 0) 1 else -1;
            for (0..2) |side| {
                const near = left == (side == 0);
                g[0][side][i] = if (t.in) |x| x[side][i] else if (near) 0.5 else 0.15;
                g[1][side][i] = if (t.out) |x| x[side][i] else sign * @as(f32, if (near) 1 else 0.3);
            }
        }
        break :blk g;
    };
    return struct {
        const Net_ = @This();
        const Pass = struct { at: usize, len: usize, i: usize = 0 };
        rate: f32,
        /// One frame of all lines after the other.
        memory: []f32,
        mask: usize,
        head: usize = 0,
        /// The longest that each line can be.
        most: V,
        blur_memory: []f32,
        passes: [2][t.blurs[0].len]Pass,
        spins: d.Line,
        spin: f32 = 0,
        /// The delays in frames, and what they lose on the way.
        frames: V = @splat(1),
        back: V = @splat(0),
        deep: V = @splat(0),
        damp: f32 = 0,
        blur: f32 = t.blur,
        gain: f32 = 1,
        reach: f32 = 0,
        phase: V = @splat(0),
        sines: V = @splat(0),
        cosines: V = @splat(1),
        turn: [2]V,
        damped: V = @splat(0),
        low: V = @splat(0),
        cuts: [2]Pair = @splat(both(0)),

        fn init(alloc: std.mem.Allocator, rate: f32) !Net_ {
            const scale = rate / 48000;
            const long = @ceil(lines * all(t.size[1] * scale)) + all(@floor(t.reach) + 4);
            const frames = try std.math.ceilPowerOfTwo(usize, @intFromFloat(@reduce(.Max, long) + 2));
            const memory = try alloc.alloc(f32, frames * n);
            errdefer alloc.free(memory);
            var passes: [2][t.blurs[0].len]Pass = undefined;
            var total: usize = 0;
            for (&passes, t.blurs) |*side, lengths| for (side, lengths) |*p, len| {
                p.* = .{ .at = total, .len = @max(1, @as(usize, @intFromFloat(@round(len * scale)))) };
                total += p.len;
            };
            const blur_memory = try alloc.alloc(f32, total);
            errdefer alloc.free(blur_memory);
            const angle = sway * all(tau / rate);
            var s = Net_{ .rate = rate, .memory = memory, .mask = frames - 1, .most = long - all(2), .blur_memory = blur_memory, .passes = passes, .spins = try .init(alloc, 2 * t.turn + 8), .turn = .{ @sin(angle), @cos(angle) } };
            s.reset();
            return s;
        }
        fn deinit(s: *Net_, alloc: std.mem.Allocator) void {
            alloc.free(s.memory);
            alloc.free(s.blur_memory);
            s.spins.deinit(alloc);
        }
        fn all(x: f32) V {
            return @splat(x);
        }
        fn reset(s: *Net_) void {
            @memset(s.memory, 0);
            @memset(s.blur_memory, 0);
            @memset(s.spins.data, both(0));
            s.spin = 0;
            s.phase = all(0);
            s.sines = all(0);
            s.cosines = all(1);
            s.damped = all(0);
            s.low = all(0);
            s.cuts = @splat(both(0));
        }
        fn set(s: *Net_, p: *const Late) void {
            const scale = s.rate / 48000;
            const size = between(clamp(p.size + p.larger, 0, 1), t.size[0], t.size[1]);
            s.blur = clamp(t.blur + (p.diffusion - 0.65) * 0.32, 0.25, 0.86);
            s.frames = @min(s.most, @max(all(1), lines * all(size * around(p.diffusion, 0.65, 0.72, 1.18) * scale)));
            s.gain = if (p.frozen) 0 else around(p.diffusion, 0.65, 0.82, 1.08);
            s.reach = if (p.frozen) 0 else t.reach * t.depth * around(p.diffusion, 0.65, 0.65, 1.12);
            s.damp = if (p.frozen) 0 else clamp(p.damping + p.darker, 0, 1) * t.darkest;
            if (p.frozen) {
                // Whole frames lose no treble, so that nothing fades.
                s.frames = @round(s.frames);
                s.back = all(1);
                s.deep = all(1);
            } else {
                const seconds = t.seconds[0] * std.math.pow(f32, t.seconds[1] / t.seconds[0], clamp(p.decay, 0, 1));
                s.back = @exp(s.frames * all(-3 * std.math.ln10 / (seconds * s.rate)));
                s.deep = @min(all(0.9995), s.back * all(t.bass));
            }
            // The waves turn step by step within a block, and start each block
            // where they should be.
            s.sines = @sin(s.phase * all(tau));
            s.cosines = @cos(s.phase * all(tau));
        }
        fn diffuse(s: *Net_, side: usize, in: f32) f32 {
            var x = in;
            for (&s.passes[side]) |*p| {
                const cell = &s.blur_memory[p.at + p.i];
                const old = cell.*;
                const new = x - s.blur * old;
                cell.* = new;
                p.i = if (p.i + 1 == p.len) 0 else p.i + 1;
                x = old + s.blur * new;
            }
            return x;
        }
        fn tick(s: *Net_, in: Pair) Pair {
            var x = in;
            if (t.low_cut > 0) {
                const k = both(keeps(t.low_cut, s.rate));
                s.cuts[0] = (both(1) - k) * x + k * s.cuts[0];
                x -= s.cuts[0];
            }
            if (t.high_cut > 0) {
                const k = both(keeps(t.high_cut, s.rate));
                s.cuts[1] = (both(1) - k) * x + k * s.cuts[1];
                x = s.cuts[1];
            }
            const l = s.diffuse(0, x[0]);
            const r = s.diffuse(1, x[1]);
            const far = @min(s.most, @max(all(1), s.frames + s.sines * all(s.reach)));
            const whole = @floor(far);
            const at: [n]u32 = @as(@Vector(n, u32), @intFromFloat(whole));
            var one: [n]f32 = undefined;
            var two: [n]f32 = undefined;
            inline for (0..n) |i| {
                one[i] = s.memory[((s.head -% at[i]) & s.mask) * n + i];
                two[i] = s.memory[((s.head -% at[i] -% 1) & s.mask) * n + i];
            }
            const a: V = one;
            const heard = a + (@as(V, two) - a) * (far - whole);
            const mixed = heard - all(@reduce(.Add, heard) * (2.0 / @as(f32, n)));
            s.damped = all(1 - s.damp) * mixed + all(s.damp) * s.damped;
            var back = s.damped * s.back;
            if (t.bass != 1) {
                s.low += all(1 - keeps(t.bass_hz, s.rate)) * (s.damped - s.low);
                back += s.low * (s.deep - s.back);
            }
            s.memory[s.head * n ..][0..n].* = back + (all(l) * @as(V, gains[0][0]) + all(r) * @as(V, gains[0][1])) * all(s.gain);
            s.head = (s.head + 1) & s.mask;
            const old = s.sines;
            s.sines = old * s.turn[1] + s.cosines * s.turn[0];
            s.cosines = s.cosines * s.turn[1] - old * s.turn[0];
            s.phase += sway * all(1 / s.rate);
            s.phase -= @floor(s.phase);
            const y = Pair{ @reduce(.Add, heard * @as(V, gains[1][0])), @reduce(.Add, heard * @as(V, gains[1][1])) } * both(t.gain);
            if (t.spin == 0) return y;
            s.spins.push(y);
            const angle = s.spin * tau;
            s.spin += t.spin / s.rate;
            s.spin -= @floor(s.spin);
            return .{ s.spins.read(t.turn + 2 + @sin(angle) * t.turn)[0], s.spins.read(t.turn + 2 + @cos(angle) * t.turn)[1] };
        }
    };
}
const chamber = Tuning{ .lines = &.{ 1601, 1949, 2153, 2417, 2671, 2897, 3191, 3517 }, .blurs = .{ &.{ 142, 379, 107, 277 }, &.{ 149, 367, 113, 271 } }, .sway = &.{ 0.71, 0.93, 0.52, 1.14, 0.63, 0.87, 1.07, 0.79 }, .blur = 0.62, .size = .{ 0.6, 1.6 }, .reach = 7, .depth = 0.6, .seconds = .{ 0.3, 9 }, .darkest = 0.85, .gain = 0.55 };
const steel = Tuning{
    .lines = &.{ 1129, 1289, 1453, 1607, 1759, 1913, 2069, 2221 },
    .blurs = .{ &.{ 53, 89, 131, 181, 233, 281 }, &.{ 59, 97, 127, 173, 227, 293 } },
    .sway = &.{ 0.47, 0.61, 0.39, 0.73, 0.43, 0.67, 0.55, 0.51 },
    // One driver in the middle, and two pickups apart from each other.
    .in = .{ &.{ 0.35, 0.18, 0.35, 0.18, 0.35, 0.18, 0.35, 0.18 }, &.{ 0.18, 0.35, 0.18, 0.35, 0.18, 0.35, 0.18, 0.35 } },
    .out = .{ &.{ 0.70, 0.30, 0.50, -0.25, 0.40, -0.30, 0.22, -0.15 }, &.{ 0.30, 0.70, -0.25, 0.50, -0.30, 0.40, -0.15, 0.22 } },
    .blur = 0.7,
    .size = .{ 0.7, 1.5 },
    .reach = 4,
    .depth = 0.5,
    .seconds = .{ 0.4, 6 },
    .darkest = 0.9,
    .gain = 1.38,
    .high_cut = 8000,
};
const foil = Tuning{
    .lines = &.{ 607, 691, 773, 853, 937, 1019 },
    .blurs = .{ &.{ 19, 31, 43, 61, 79, 97, 113, 131 }, &.{ 23, 37, 47, 67, 83, 101, 109, 137 } },
    .sway = &.{ 0.33, 0.41, 0.29, 0.47, 0.31, 0.43 },
    .in = .{ &.{ 0.34, 0.18, 0.34, 0.18, 0.34, 0.18 }, &.{ 0.18, 0.34, 0.18, 0.34, 0.18, 0.34 } },
    .out = .{ &.{ 0.60, 0.50, 0.45, 0.40, 0.35, 0.30 }, &.{ 0.50, 0.60, 0.40, 0.45, 0.30, 0.35 } },
    .blur = 0.75,
    .size = .{ 0.7, 1.4 },
    .reach = 2.5,
    .depth = 0.5,
    .seconds = .{ 0.4, 3 },
    .darkest = 0.7,
    .gain = 0.95,
    .low_cut = 250,
};
const aurora = Tuning{ .lines = &.{ 1709, 2063, 2273, 2539, 2803, 3037, 3331, 3671 }, .blurs = .{ &.{ 167, 397, 113, 281 }, &.{ 173, 389, 127, 271 } }, .sway = &.{ 0.29, 0.37, 0.23, 0.41, 0.27, 0.39, 0.33, 0.31 }, .blur = 0.68, .size = .{ 0.7, 1.7 }, .reach = 5, .depth = 0.6, .seconds = .{ 0.5, 12 }, .darkest = 0.92, .gain = 0.65, .high_cut = 10000, .spin = 0.55, .turn = 5 };
const nonlin = Tuning{ .lines = &.{ 977, 1153, 1297, 1453, 1597, 1741, 1879, 2017 }, .blurs = .{ &.{ 131, 311, 89, 233 }, &.{ 137, 307, 97, 227 } }, .sway = &.{ 0.21, 0.27, 0.17, 0.31, 0.19, 0.29, 0.23, 0.25 }, .blur = 0.66, .size = .{ 0.6, 1.5 }, .reach = 2, .depth = 0.5, .seconds = .{ 0.3, 4 }, .darkest = 0.62, .gain = 0.55, .low_cut = 120 };
const concert = Tuning{ .lines = &.{ 1583, 1907, 2129, 2371, 2647, 2903, 3209, 3461 }, .blurs = .{ &.{ 157, 367, 101, 263 }, &.{ 163, 359, 109, 257 } }, .sway = &.{ 0.24, 0.31, 0.19, 0.35, 0.22, 0.33, 0.27, 0.29 }, .blur = 0.67, .size = .{ 0.7, 1.7 }, .reach = 3.5, .depth = 0.55, .seconds = .{ 0.4, 9 }, .darkest = 0.86, .gain = 0.49, .bass = 1.35, .bass_hz = 480 };
const random = Tuning{ .lines = &.{ 1831, 2179, 2417, 2683, 2953, 3221, 3517, 3923 }, .blurs = .{ &.{ 179, 421, 127, 293 }, &.{ 181, 409, 131, 283 } }, .sway = &.{ 0.39, 0.51, 0.33, 0.57, 0.43, 0.49, 0.61, 0.37 }, .blur = 0.69, .size = .{ 0.75, 1.8 }, .reach = 7, .depth = 0.8, .seconds = .{ 0.5, 12 }, .darkest = 0.88, .gain = 0.55, .bass = 1.3, .bass_hz = 520, .spin = 0.35, .turn = 3 };
const sanctuary = Tuning{ .lines = &.{ 1201, 1399, 1597, 1789, 1987, 2179, 2377, 2579, 2777, 2971, 3187, 3373, 3571, 3779, 3989, 4201 }, .blurs = .{ &.{ 149, 367, 101, 269, 197, 331 }, &.{ 157, 359, 109, 263, 193, 337 } }, .sway = &.{ 0.23, 0.31, 0.19, 0.37, 0.27, 0.33, 0.21, 0.29, 0.25, 0.35, 0.17, 0.39, 0.22, 0.30, 0.26, 0.34 }, .blur = 0.7, .size = .{ 0.7, 1.8 }, .reach = 3, .depth = 0.5, .seconds = .{ 0.5, 14 }, .darkest = 0.85, .gain = 0.32, .bass = 1.2 };

/// Four springs: one from each side to each side. High tones take longer
/// through the many all-passes than low ones, hence the chirp.
const Spring = struct {
    const V = @Vector(4, f32);
    const stages = 120;
    const bend = V{ 0.600, 0.611, 0.587, 0.623 };
    const stretch = V{ 1, 1.027, 0.943, 1.071 };
    rate: f32,
    /// What went into each all-pass in the last frame, and out of the last one.
    chain: [stages + 1]V = @splat(@splat(0)),
    memory: []V,
    head: usize = 0,
    frames: V = @splat(1),
    back: V = @splat(0),
    damp: f32 = 0,
    damped: V = @splat(0),
    before: V = @splat(0),
    after: V = @splat(0),
    gain: f32 = 1,
    fn init(alloc: std.mem.Allocator, rate: f32) !Spring {
        const memory = try alloc.alloc(V, try std.math.ceilPowerOfTwo(usize, @intFromFloat(2200 * rate / 48000 + 8)));
        @memset(memory, @splat(0));
        return .{ .rate = rate, .memory = memory };
    }
    fn deinit(s: *Spring, alloc: std.mem.Allocator) void {
        alloc.free(s.memory);
    }
    fn reset(s: *Spring) void {
        @memset(s.memory, @splat(0));
        s.chain = @splat(@splat(0));
        s.damped = @splat(0);
        s.before = @splat(0);
        s.after = @splat(0);
    }
    fn set(s: *Spring, p: *const Late) void {
        s.frames = stretch * @as(V, @splat(between(clamp(p.size + p.larger, 0, 1), 520, 1800) * s.rate / 48000));
        s.gain = if (p.frozen) 0 else 1;
        s.damp = if (p.frozen) 0 else 0.8 * clamp(p.damping + p.darker, 0, 1);
        const most: V = @splat(0.9995);
        if (p.frozen) {
            s.frames = @round(s.frames);
            s.back = most;
            return;
        }
        const one: V = @splat(1);
        const around_once = s.frames + @as(V, @splat(stages)) * (one + bend) / (one - bend);
        const seconds = 0.3 * std.math.pow(f32, 20, clamp(p.decay, 0, 1));
        s.back = @min(most, @exp(around_once * @as(V, @splat(-3 * std.math.ln10 / (seconds * s.rate)))));
    }
    fn tick(s: *Spring, in: Pair) Pair {
        const mask = s.memory.len - 1;
        const whole = @floor(s.frames);
        const at: [4]u32 = @as(@Vector(4, u32), @intFromFloat(whole));
        var one: [4]f32 = undefined;
        var two: [4]f32 = undefined;
        inline for (0..4) |i| {
            one[i] = s.memory[(s.head -% at[i]) & mask][i];
            two[i] = s.memory[(s.head -% at[i] -% 1) & mask][i];
        }
        const a: V = one;
        const old = a + (@as(V, two) - a) * (s.frames - whole);
        s.damped = @as(V, @splat(1 - s.damp)) * old + @as(V, @splat(s.damp)) * s.damped;
        const drive: V = @splat(1.2);
        var x = d.tanh((V{ in[0], in[1], in[0], in[1] } * @as(V, @splat(s.gain)) + s.damped * s.back) * drive) / drive;
        var last = s.chain[0];
        s.chain[0] = x;
        for (s.chain[1..]) |*cell| {
            const was = cell.*;
            x = bend * (x - was) + last;
            last = was;
            cell.* = x;
        }
        const out = x - s.before + @as(V, @splat(0.995)) * s.after;
        s.before = x;
        s.after = out;
        s.memory[s.head] = out;
        s.head = (s.head + 1) & mask;
        return Pair{ out[0] * 0.82 + out[3] * 0.52, out[1] * 0.82 + out[2] * 0.52 } * both(0.48);
    }
};

/// 48 neurons that all hear each other. Their weights only turn the state and
/// never let it grow, so that a sound goes round in them and fades.
const Neurons = struct {
    const n = 48;
    const V = @Vector(n, f32);
    rate: f32,
    /// What each neuron tells all the others.
    tells: *[n]V,
    in: [2]V,
    out: [2]V,
    state: V = @splat(0),
    keep: f32 = 0,
    gain: f32 = 0,
    damp: f32 = 0,
    damped: Pair = both(0),
    before: Pair = both(0),
    after: Pair = both(0),
    fn init(alloc: std.mem.Allocator, rate: f32) !Neurons {
        const Chance = struct {
            state: u32 = 0x1234567,
            fn next(r: *@This()) f32 {
                r.state = r.state *% 1664525 +% 1013904223;
                return @as(f32, @floatFromInt(r.state >> 9)) / (1 << 22) - 1;
            }
        };
        var chance = Chance{};
        var q: [n][n]f64 = undefined;
        for (&q) |*row| for (row) |*x| {
            x.* = chance.next();
        };
        // Rows at right angles to each other, all of length 1.
        for (0..n) |i| {
            for (0..2) |_| for (0..i) |k| {
                var dot: f64 = 0;
                for (q[i], q[k]) |a, b| dot += a * b;
                for (&q[i], q[k]) |*a, b| a.* -= dot * b;
            };
            var sum: f64 = 0;
            for (q[i]) |a| sum += a * a;
            const long = @sqrt(@max(1e-24, sum));
            for (&q[i]) |*a| a.* /= long;
        }
        // Each pair of rows turns by another angle, seen from the angle of `q`.
        var turned: [n][n]f64 = undefined;
        for (0..n / 2) |k| {
            const angle = std.math.pi * (@as(f64, @floatFromInt(k)) + 0.5) / (n / 2.0);
            for (0..n) |j| {
                turned[2 * k][j] = @cos(angle) * q[2 * k][j] - @sin(angle) * q[2 * k + 1][j];
                turned[2 * k + 1][j] = @sin(angle) * q[2 * k][j] + @cos(angle) * q[2 * k + 1][j];
            }
        }
        const tells = try alloc.create([n]V);
        for (tells, 0..) |*column, j| {
            var c: [n]f32 = undefined;
            for (&c, 0..) |*x, i| {
                var sum: f64 = 0;
                for (0..n) |k| sum += q[k][i] * turned[k][j];
                x.* = @floatCast(sum);
            }
            column.* = c;
        }
        var weights: [4][n]f32 = undefined;
        for (0..n) |i| for (0..4) |k| {
            weights[k][i] = if (k < 2) chance.next() else chance.next() / @sqrt(@as(f32, n));
        };
        return .{ .rate = rate, .tells = tells, .in = .{ weights[0], weights[1] }, .out = .{ weights[2], weights[3] } };
    }
    fn deinit(s: *Neurons, alloc: std.mem.Allocator) void {
        alloc.destroy(s.tells);
    }
    fn reset(s: *Neurons) void {
        s.state = @splat(0);
        s.damped = both(0);
        s.before = both(0);
        s.after = both(0);
    }
    fn set(s: *Neurons, p: *const Late) void {
        const decay = clamp(p.decay + p.larger * 0.5, 0, 1);
        s.keep = clamp(1 - if (p.frozen) @as(f32, 5e-7) else 6e-4 * std.math.pow(f32, 0.05, decay), 0, 0.9999999);
        s.damp = 0.85 * clamp(p.damping + p.darker, 0, 1);
        s.gain = if (p.frozen) 0 else between(clamp(p.size, 0, 1), 0.5, 1.4);
    }
    fn tick(s: *Neurons, x: Pair) Pair {
        const state: [n]f32 = s.state;
        var sum: V = @splat(0);
        for (s.tells, state) |column, v| sum += column * @as(V, @splat(v));
        const in = x * both(s.gain);
        s.state = d.tanh(@as(V, @splat(s.keep)) * sum + s.in[0] * @as(V, @splat(in[0])) + s.in[1] * @as(V, @splat(in[1])));
        const y = Pair{ @reduce(.Add, s.out[0] * s.state), @reduce(.Add, s.out[1] * s.state) };
        s.damped = both(1 - s.damp) * y + both(s.damp) * s.damped;
        const out = s.damped - s.before + both(0.995) * s.after;
        s.before = s.damped;
        s.after = out;
        return out * both(0.72);
    }
};

/// Raises a sound by an octave with two grains that take turns.
const Octave = struct {
    line: d.Line,
    long: f32,
    back: f32,
    fn tick(s: *Octave, x: Pair) Pair {
        s.line.push(x);
        s.back -= 1;
        if (s.back < 0) s.back += s.long;
        const other = if (s.back + s.long * 0.5 >= s.long) s.back - s.long * 0.5 else s.back + s.long * 0.5;
        const share = 0.5 - 0.5 * @cos(tau * s.back / s.long);
        return s.line.read(s.back) * both(share) + s.line.read(other) * both(1 - share);
    }
};

const Cores = struct {
    hall: Hall,
    chamber: Net(chamber),
    steel: Net(steel),
    foil: Net(foil),
    aurora: Net(aurora),
    nonlin: Net(nonlin),
    concert: Net(concert),
    random: Net(random),
    spring: Spring,
    sanctuary: Net(sanctuary),
    neurons: Neurons,
};
const Core = std.meta.FieldEnum(Cores);
/// What stands behind a model, and how it bends the shared knobs.
const Model = struct { name: []const u8, core: Core, larger: f32, darker: f32, early: f32, late: f32, pre: f32, move: f32, walls: u2 };
const models = [_]Model{
    .{ .name = "Cave", .core = .hall, .larger = 0.04, .darker = -0.04, .early = 1, .late = 1, .pre = 0, .move = 1, .walls = 0 },
    .{ .name = "Plate", .core = .hall, .larger = -0.18, .darker = -0.18, .early = 0.66, .late = 0.92, .pre = -12, .move = 0.56, .walls = 1 },
    .{ .name = "Hall", .core = .hall, .larger = 0.10, .darker = 0.04, .early = 0.82, .late = 1.08, .pre = 10, .move = 0.82, .walls = 2 },
    .{ .name = "Bloom", .core = .hall, .larger = 0.22, .darker = 0.10, .early = 1.18, .late = 1.18, .pre = 22, .move = 1.26, .walls = 2 },
    .{ .name = "Chamber", .core = .chamber, .larger = 0, .darker = 0, .early = 0.85, .late = 1, .pre = 6, .move = 1, .walls = 0 },
    .{ .name = "Steel plate", .core = .steel, .larger = 0, .darker = 0, .early = 0.45, .late = 1, .pre = 0, .move = 0.9, .walls = 1 },
    .{ .name = "Gold foil", .core = .foil, .larger = 0, .darker = -0.08, .early = 0.40, .late = 1, .pre = 0, .move = 0.8, .walls = 1 },
    .{ .name = "Aurora", .core = .aurora, .larger = 0.12, .darker = 0.06, .early = 0.78, .late = 1.10, .pre = 14, .move = 1, .walls = 2 },
    .{ .name = "Nonlin", .core = .nonlin, .larger = 0.06, .darker = -0.06, .early = 0.78, .late = 1, .pre = 4, .move = 0.7, .walls = 3 },
    .{ .name = "Concert", .core = .concert, .larger = 0.14, .darker = 0.04, .early = 0.82, .late = 1.12, .pre = 16, .move = 1, .walls = 2 },
    .{ .name = "Random", .core = .random, .larger = 0.18, .darker = 0.06, .early = 0.88, .late = 1.20, .pre = 20, .move = 1.2, .walls = 2 },
    .{ .name = "Spring", .core = .spring, .larger = 0, .darker = 0, .early = 0.40, .late = 1, .pre = 0, .move = 0.5, .walls = 3 },
    .{ .name = "Sanctuary", .core = .sanctuary, .larger = 0.15, .darker = 0.05, .early = 1.10, .late = 1.10, .pre = 12, .move = 0.9, .walls = 2 },
    .{ .name = "Neural", .core = .neurons, .larger = 0.05, .darker = 0, .early = 0.70, .late = 1, .pre = 8, .move = 0.8, .walls = 2 },
};
pub const model_names = blk: {
    var a: [models.len][]const u8 = undefined;
    for (&a, models) |*x, m| x.* = m.name;
    break :blk a;
};
const taps = 7;
/// The first echoes in milliseconds, left and right, and how loud they are.
const Walls = struct { ms: [2][taps]f32, gain: [2][taps]f32 };
const walls = [4]Walls{
    .{ .ms = .{ .{ 7, 13, 19, 29, 43, 67, 101 }, .{ 9, 15.5, 24, 34, 51, 79, 113 } }, .gain = .{ .{ 0.56, -0.38, 0.31, -0.24, 0.19, -0.14, 0.10 }, .{ -0.48, 0.35, -0.29, 0.22, -0.17, 0.13, -0.09 } } },
    .{ .ms = .{ .{ 3.2, 5.6, 8.9, 13.5, 19.8, 29.7, 43.8 }, .{ 3.9, 6.8, 10.7, 15.9, 23.6, 34.1, 49.7 } }, .gain = .{ .{ 0.42, 0.35, -0.30, 0.26, -0.21, 0.16, -0.11 }, .{ 0.38, -0.34, 0.29, -0.25, 0.20, -0.15, 0.10 } } },
    .{ .ms = .{ .{ 11, 21, 36, 57, 83, 116, 151 }, .{ 14, 26, 43, 66, 94, 129, 163 } }, .gain = .{ .{ 0.51, -0.34, 0.28, 0.23, -0.18, 0.14, -0.10 }, .{ -0.44, 0.33, 0.27, -0.22, 0.18, -0.13, 0.09 } } },
    .{ .ms = .{ .{ 4.5, 16, 31, 49, 72, 96, 128 }, .{ 6.5, 19, 35, 55, 78, 107, 139 } }, .gain = .{ .{ 0.58, -0.17, 0.35, -0.12, 0.23, -0.09, 0.14 }, .{ -0.49, 0.20, -0.32, 0.14, -0.21, 0.10, -0.13 } } },
};

pub const Params = struct {
    model: usize = 0,
    mix: f32 = 0.36,
    pre_ms: f32 = 34,
    size: f32 = 0.62,
    decay: f32 = 0.66,
    distance: f32 = 0.35,
    diffusion: f32 = 0.65,
    tail: f32 = 0.55,
    damping: f32 = 0.45,
    low_cut: f32 = 80,
    high_cut: f32 = 12000,
    eq_hz: f32 = 1000,
    eq_db: f32 = 0,
    eq_q: f32 = 1,
    /// The cuts and the EQ also change the sound that goes in, as they do in
    /// the original. Off, they shape the reverb alone.
    eq_all: bool = false,
    width: f32 = 1.05,
    mod_hz: f32 = 0.18,
    mod: f32 = 0.18,
    duck: f32 = 0.2,
    freeze: bool = false,
    db: f32 = 0,
    gate: usize = 0,
    gate_ms: f32 = 250,
    shimmer: f32 = 0,
    dynamics: f32 = 0,
    color: usize = 0,
    drive: f32 = 0,
    converter: usize = 0,
    noise: f32 = 0,
};
pub const info = Info{ .name = "Crystal Caves", .what = "Reverb", .words = "room hall plate spring shimmer freeze", .cv = "Decay", .params = &.{
    d.choice("MODEL", &model_names, 0),
    d.knob("SIZE", 62),
    d.knob("DECAY", 66),
    d.knob("DAMP", 45),
    d.choice("PRE SYNC", &d.sync_names, 0),
    d.range("PRE MS", 0, 1000, 34),
    d.knob("DISTANCE", 35),
    d.knob("DIFFUSE", 65),
    d.knob("TAIL", 55),
    d.range("WIDTH", 0, 150, 105),
    d.Param{ .name = "MOD HZ", .min = 2, .max = 200, .initial = 18, .log = true, .digits = 2 },
    d.knob("MOD", 18),
    d.knob("SHIMMER", 0),
    d.toggle("FREEZE", false),
    d.knob("DUCK", 20),
    d.knob("DYNAMICS", 0),
    d.choice("GATE", &.{ "Off", "Gated", "Reverse" }, 0),
    d.curved("GATE MS", 10, 1000, 250),
    d.choice("COLOR", &.{ "Off", "Tube", "Tape", "Transistor", "Vintage" }, 0),
    d.knob("DRIVE", 0),
    d.choice("CONVERT", &.{ "Clean", "16-bit", "12-bit", "Crunch" }, 0),
    d.knob("NOISE", 0),
    d.curved("LOW CUT", 20, 1000, 80),
    d.curved("HIGH CUT", 1000, 20000, 12000),
    d.curved("EQ HZ", 100, 16000, 1000),
    d.tenths("EQ DB", -180, 180, 0),
    d.fine("EQ Q", 2, 80, 10),
    d.choice("EQ ON", &.{ "Reverb", "All" }, 0),
    d.tenths("OUT DB", -240, 120, 0),
    d.knob("LEVEL", 36),
} };

/// Frames between a tail and its octave, which goes back in.
const round = 64;

rate: f32,
p: Params = .{},
cores: Cores,
model: *const Model = &models[0],
core: Core = .hall,
leaving: ?Core = null,
fade: f32 = 1,
before: d.Line,
first: d.Line,
swirl: d.Line,
phase: f32 = 0,
octave: Octave,
again: [round]Pair = @splat(both(0)),
again_at: usize = 0,
shine: Pair = both(0),
/// Dry, wet and all, as they are and as they should be at the end of the block.
levels: [3]f32 = .{ -1, 0, 0 },
goals: [3]f32 = @splat(0),
frames: f32 = 1,
low: d.Svf = .{},
high: d.Svf = .{},
bell: d.Svf = .{},
setups: [3]d.Svf.Setup = @splat(.{}),
rates: struct { duck: [2]f32 = @splat(0), gate: [2]f32 = @splat(0), shine: f32 = 0 } = .{},
/// What follows from the knobs.
pre: Pair = both(1),
tap_frames: [2][taps]f32 = undefined,
early: f32 = 0,
late_in: f32 = 0,
late_out: f32 = 0,
early_out: f32 = 0,
move: f32 = 0,
width: f32 = 1,
ducked: f32 = 0,
/// The level of the block that just went by, and its slow average.
heard: f32 = 0,
loud: f32 = 0,
bend: f32 = 0,
gate_env: [2]f32 = @splat(0),
gate_at: ?f32 = null,
tape: Pair = both(0),
wire: Pair = both(0),
chance: [2]u32 = .{ 0x1234567, 0x89abcdef },

pub fn init(alloc: std.mem.Allocator, rate: f32) !Cave {
    var s: Cave = undefined;
    var made: usize = 0;
    const names = @typeInfo(Cores).@"struct".field_names;
    errdefer inline for (names, 0..) |name, i| if (i < made) @field(s.cores, name).deinit(alloc);
    inline for (names) |name| {
        @field(s.cores, name) = try .init(alloc, rate);
        made += 1;
    }
    var before = try d.Line.init(alloc, rate * 1.1);
    errdefer before.deinit(alloc);
    var first = try d.Line.init(alloc, rate * 0.42);
    errdefer first.deinit(alloc);
    var swirl = try d.Line.init(alloc, rate * 0.055);
    errdefer swirl.deinit(alloc);
    const long = rate * 0.12;
    return .{ .rate = rate, .cores = s.cores, .before = before, .first = first, .swirl = swirl, .octave = .{ .line = try .init(alloc, long + 2), .long = long, .back = long } };
}
pub fn deinit(s: *Cave, alloc: std.mem.Allocator) void {
    inline for (@typeInfo(Cores).@"struct".field_names) |name| @field(s.cores, name).deinit(alloc);
    for ([_]*d.Line{ &s.before, &s.first, &s.swirl, &s.octave.line }) |l| l.deinit(alloc);
}
pub fn begin(s: *Cave, p: Reader(info.params), c: *const Clock) void {
    const sync = p.pick("PRE SYNC");
    s.set(.{
        .model = p.pick("MODEL"),
        .mix = p.part("LEVEL"),
        .pre_ms = if (sync == 0) p.get("PRE MS") else @min(1000, d.lengths[sync - 1] * 60000 / c.tempo),
        .size = p.part("SIZE"),
        .decay = clamp(p.part("DECAY") + s.bend, 0, 1),
        .distance = p.part("DISTANCE"),
        .diffusion = p.part("DIFFUSE"),
        .tail = p.part("TAIL"),
        .damping = p.part("DAMP"),
        .low_cut = p.get("LOW CUT"),
        .high_cut = p.get("HIGH CUT"),
        .eq_hz = p.get("EQ HZ"),
        .eq_db = p.get("EQ DB"),
        .eq_q = p.get("EQ Q"),
        .eq_all = p.on("EQ ON"),
        .width = p.part("WIDTH"),
        .mod_hz = p.get("MOD HZ"),
        .mod = p.part("MOD"),
        .duck = p.part("DUCK"),
        .freeze = p.on("FREEZE"),
        .db = p.get("OUT DB"),
        .gate = p.pick("GATE"),
        .gate_ms = p.get("GATE MS"),
        .shimmer = p.part("SHIMMER"),
        .dynamics = p.part("DYNAMICS"),
        .color = p.pick("COLOR"),
        .drive = p.part("DRIVE"),
        .converter = p.pick("CONVERT"),
        .noise = p.part("NOISE"),
    }, c.frames);
}
/// Once per block of so many frames.
pub fn set(s: *Cave, p: Params, frames: usize) void {
    s.p = p;
    s.model = &models[p.model];
    const m = s.model;
    if (m.core != s.core) {
        // Two tails at once for a moment. On the way back, both keep what
        // they have.
        if (s.leaving == m.core) s.fade = 1 - s.fade else {
            switch (m.core) {
                inline else => |k| @field(s.cores, @tagName(k)).reset(),
            }
            s.fade = 0;
        }
        s.leaving = s.core;
        s.core = m.core;
    }
    const n: f32 = @floatFromInt(frames);
    // Loud input makes the tail shorter.
    const level = s.heard / @max(1, s.frames);
    s.loud += (level - s.loud) * (1 - @exp(-s.frames / s.rate / @as(f32, if (level > s.loud) 0.03 else 0.4)));
    s.heard = 0;
    s.frames = n;
    s.width = clamp(p.width * around(p.distance, 0.35, 1.04, 0.82), 0, 1.5);
    const late = Late{
        .size = p.size,
        .decay = clamp(p.decay * (1 - p.dynamics * @min(1, s.loud * 3)), 0, 1),
        .damping = clamp(p.damping * around(p.distance, 0.35, 0.85, 1.25), 0, 1),
        .diffusion = p.diffusion,
        .width = s.width,
        .larger = m.larger,
        .darker = m.darker,
        .frozen = p.freeze,
    };
    switch (s.core) {
        inline else => |k| @field(s.cores, @tagName(k)).set(&late),
    }
    if (s.leaving) |old| switch (old) {
        inline else => |k| @field(s.cores, @tagName(k)).set(&late),
    };
    const pre = clamp(p.pre_ms + m.pre + (p.distance - 0.35) * (12 + p.size * 36), 0, 1000) * s.rate / 1000;
    s.pre = Pair{ pre, pre * 1.037 };
    const size = between(p.size, 0.68, 1.72) * around(p.diffusion, 0.65, 0.78, 1.18) * around(p.distance, 0.35, 0.88, 1.12);
    for (&s.tap_frames, walls[m.walls].ms) |*to, from| for (to, from) |*x, ms| {
        x.* = ms * size * s.rate / 1000;
    };
    s.early = m.early * (0.28 + p.size * 0.30) * around(p.diffusion, 0.65, 0.72, 1.18) * around(p.distance, 0.35, 0.74, 1.22);
    s.late_in = around(p.tail, 0.55, 0.70, 1.18) * around(p.diffusion, 0.65, 0.90, 1.08);
    s.late_out = m.late * between(p.decay, 0.58, 1.16) * around(p.tail, 0.55, 0.62, 1.18);
    s.early_out = around(p.tail, 0.55, 1.38, 0.35);
    s.move = p.mod * m.move;
    s.goals = .{ @cos(p.mix * std.math.pi / 2.0), @sin(p.mix * std.math.pi / 2.0), d.linear(p.db) };
    if (s.levels[0] < 0) s.levels = s.goals;
    const flat = std.math.sqrt1_2;
    s.setups = .{ .init(.high, p.low_cut, flat, 0, s.rate), .init(.low, @min(p.high_cut, s.rate * 0.45), flat, 0, s.rate), if (@abs(p.eq_db) > 0.05) .init(.bell, p.eq_hz, p.eq_q, p.eq_db, s.rate) else .{} };
    if (d.open(p.high_cut) and !p.eq_all) s.setups[1] = .{};
    s.rates = .{ .duck = .{ d.reach(10, s.rate), d.reach(230, s.rate) }, .gate = .{ d.reach(1, s.rate), d.reach(50, s.rate) }, .shine = keeps(5000, s.rate) };
    if (p.gate == 0) {
        s.gate_env = @splat(0);
        s.gate_at = null;
    }
}
fn tail(s: *Cave, core: Core, x: Pair) Pair {
    return switch (core) {
        inline else => |k| @field(s.cores, @tagName(k)).tick(x),
    };
}
fn colored(s: *Cave, x: Pair) Pair {
    const drive = s.p.drive;
    if (s.p.color == 0 or drive <= 0.0001) return x;
    const lost: f32 = switch (s.p.color) {
        2 => 0.20 + drive * 0.45,
        4 => 0.45 + drive * 0.40,
        else => 0,
    };
    const lean: f32 = switch (s.p.color) {
        1 => 0.3 * drive,
        4 => 0.15 * drive,
        else => 0,
    };
    const g = 1 + drive * @as(f32, if (s.p.color == 4) 2.5 else 3);
    if (s.p.color == 3) return x / (both(1) + @abs(x * both(1 + drive * 6))) * both(1 + drive * 0.9);
    const y = (d.tanh(both(g) * x + both(lean)) - both(d.tanh(lean))) / both(g);
    const back = 1 + drive * ([_]f32{ 0.15, 0.55, 0, 1 })[s.p.color - 1];
    if (lost == 0) return y * both(back);
    s.tape = both(1 - lost) * y + both(lost) * s.tape;
    return s.tape * both(back);
}
fn converted(s: *Cave, x: Pair) Pair {
    var y = x;
    const c = s.p.converter;
    if (c == 3) y = d.tanh(y * both(1.35)) / both(1.35);
    if (c > 0) {
        const steps = both(([_]f32{ 32767, 2047, 511 })[c - 1]);
        s.wire += both(([_]f32{ 0.82, 0.56, 0.36 })[c - 1]) * (@round(d.limit(y, 1.5) * steps) / steps - s.wire);
        y = s.wire;
    }
    if (s.p.noise > 0.0001) {
        const amount = s.p.noise * s.p.noise * ([_]f32{ 0.00035, 0.00065, 0.00165, 0.00320 })[c];
        var hiss: [2]f32 = undefined;
        for (&hiss, &s.chance) |*h, *r| {
            r.* = r.* *% 1664525 +% 1013904223;
            h.* = @as(f32, @floatFromInt(r.* >> 8)) / 8388607.5 - 1;
        }
        y += @as(Pair, hiss) * both(amount);
    }
    return y;
}
/// How far a gate is open. A hit opens it for a while, then it slams shut.
fn gated(s: *Cave, level: f32) f32 {
    if (s.p.gate == 0) return 1;
    const top = 0.02;
    s.gate_env[1] = s.gate_env[0];
    s.gate_env[0] += s.rates.gate[if (level > s.gate_env[0]) 0 else 1] * (level - s.gate_env[0]);
    if (s.gate_env[0] > top and s.gate_env[1] <= top) s.gate_at = 0;
    const at = s.gate_at orelse return 0;
    s.gate_at = at + 1;
    const hold = @max(1, @floor(s.rate * s.p.gate_ms / 1000));
    const close = @max(1, @floor(s.rate * 0.012));
    if (at < hold) return if (s.p.gate == 2) at / hold else @min(1, at / @max(1, @floor(s.rate * 0.002)));
    if (at < hold + close) return 1 - (at - hold) / close;
    s.gate_at = null;
    return 0;
}
pub fn tick(s: *Cave, in: Pair, _: Pair, cv: f32) Pair {
    const p = &s.p;
    s.bend = cv;
    const x = d.limit(in, 2);
    const level = (@abs(in[0]) + @abs(in[1])) * 0.5;
    s.heard += level;
    s.before.push(x);
    const far = Pair{ s.before.read(s.pre[0])[0], s.before.read(s.pre[1])[1] };
    s.first.push(far);
    var early: [2]f32 = @splat(0);
    inline for (0..2) |side| {
        for (s.tap_frames[side], walls[s.model.walls].gain[side]) |frames, gain| early[side] += s.first.read(frames)[side] * gain;
    }
    const near = @as(Pair, early) * both(s.early);
    var wet = (far * both(0.84) + near) * both(s.late_in);
    const shimmer = @min(0.9, p.shimmer);
    if (shimmer > 0.0001) wet += s.again[s.again_at];
    if (s.leaving) |old| {
        s.fade = @min(1, s.fade + 1 / (s.rate * 0.02));
        const angle = s.fade * std.math.pi / 2.0;
        const gone = s.tail(old, wet) * both(@cos(angle));
        wet = s.tail(s.core, wet) * both(@sin(angle)) + gone;
        if (s.fade >= 1) s.leaving = null;
    } else wet = s.tail(s.core, wet);
    // The tail goes in again an octave higher, held back so that it does not
    // run away.
    if (shimmer > 0.0001) {
        s.shine = both(1 - s.rates.shine) * s.octave.tick(wet) + both(s.rates.shine) * s.shine;
        s.again[s.again_at] = d.tanh(s.shine * both(shimmer * 1.5)) * both(0.5);
    } else s.again[s.again_at] = both(0);
    s.again_at = (s.again_at + 1) % round;

    var y = wet * both(s.late_out) + (far * both(0.18) + near * both(0.38)) * both(s.early_out);
    s.swirl.push(y);
    const wave = both(0.5) + both(0.5) * @sin(Pair{ s.phase, s.phase + 0.37 } * both(tau));
    const back = (both(3.5) + both(s.move) * (both(2) + wave * both(8.5))) * both(s.rate / 1000);
    s.phase += p.mod_hz / s.rate;
    s.phase -= @floor(s.phase);
    y += (Pair{ s.swirl.read(back[0])[0], s.swirl.read(back[1])[1] } - y) * both(s.move * 0.36);
    y = s.converted(s.colored(y));
    s.ducked += s.rates.duck[if (level > s.ducked) 0 else 1] * (level - s.ducked);
    y = d.widen(y, s.width) * both((1 - p.duck * clamp(s.ducked * 1.65, 0, 0.78)) * s.gated(level));

    for (&s.levels, s.goals) |*now, goal| {
        const step = (goal - now.*) / s.frames;
        now.* = if (@abs(step) < 1e-7) goal else now.* + step;
    }
    const dry = in * both(s.levels[0]);
    y *= both(s.levels[1]);
    if (p.eq_all) y += dry;
    y = s.bell.tick(&s.setups[2], s.high.tick(&s.setups[1], s.low.tick(&s.setups[0], y)));
    if (!p.eq_all) y += dry;
    return y * both(s.levels[2]);
}
