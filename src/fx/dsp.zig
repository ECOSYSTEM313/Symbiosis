//! What the effects are made of.
const std = @import("std");
pub const Pair = @Vector(2, f32);
pub fn both(v: f32) Pair {
    return @splat(v);
}

pub const Param = struct {
    name: []const u8,
    min: i32 = 0,
    max: i32 = 100,
    initial: i32,
    /// What each value is called, if it is a choice.
    labels: ?[]const []const u8 = null,
    /// Equal ratios take equal turns of the knob.
    log: bool = false,
    /// Decimals to show. The value 123 with one of them is 12.3.
    digits: u2 = 0,
    /// Has no place on the panel.
    hidden: bool = false,
    /// No clip moves it, because the sound comes out later or earlier with it.
    fixed: bool = false,
};
pub fn knob(name: []const u8, initial: i32) Param {
    return .{ .name = name, .initial = initial };
}
pub fn range(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
pub fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    if (min <= 0) @compileError("a knob that goes by ratios cannot begin at nothing");
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}
/// The same two with one decimal, in tenths.
pub fn tenths(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .digits = 1 };
}
pub fn fine(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .digits = 1, .log = true };
}
pub fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
pub fn toggle(name: []const u8, on: bool) Param {
    return choice(name, &.{ "Off", "On" }, @intFromBool(on));
}

pub const Info = struct {
    name: []const u8,
    /// What it is, for those who do not know the name. Beside it, there is room
    /// for some fifteen letters.
    what: []const u8 = "",
    /// Other words that somebody may look for.
    words: []const u8 = "",
    /// A second audio jack, and what it is called.
    side: ?[]const u8 = null,
    /// A CV jack. A knob says how far it reaches, unless `whole`.
    cv: ?[]const u8 = null,
    whole: bool = false,
    /// A CV output.
    env: ?[]const u8 = null,
    /// How much of the effect is heard at first, if that can be chosen.
    mix: ?i32 = null,
    params: []const Param,
};
/// Where the song is as a block begins.
pub const Clock = struct {
    rate: f32,
    tempo: f32 = 120,
    playing: bool = false,
    /// In beats, and beats per frame.
    position: f64 = 0,
    step: f64 = 0,
    /// Something is plugged into the side jack, or the CV jack.
    sided: bool = false,
    driven: bool = false,
    frames: usize = 1,
    /// The key and the chord that the song is in, if it has chords.
    song: ?Song = null,
    /// The words of the song, if it has lyrics.
    recital: ?*const @import("words").Recital = null,
    /// Speech made ahead of time, if something in the song talks.
    spoken: ?*const @import("words").Spoken = null,
    /// How far each key is from its usual pitch, in half steps.
    tuning: ?*const [128]f32 = null,
};
/// Pitch classes, one bit for each, with C first. There may be no chord yet.
pub const Song = struct { key: u12, chord: u12 = 0 };
/// Settings by name, in the units that the panel shows.
pub fn Reader(comptime params: []const Param) type {
    return struct {
        v: []const f32,
        const R = @This();
        fn index(comptime name: []const u8) usize {
            @setEvalBranchQuota(100000);
            inline for (params, 0..) |p, i| if (comptime std.mem.eql(u8, p.name, name)) return i;
            @compileError("no setting is called " ++ name);
        }
        pub fn get(r: R, comptime name: []const u8) f32 {
            const i = comptime index(name);
            return r.v[i] * comptime switch (params[i].digits) {
                0 => @as(f32, 1),
                1 => 0.1,
                2 => 0.01,
                3 => 0.001,
            };
        }
        pub fn part(r: R, comptime name: []const u8) f32 {
            return r.get(name) * 0.01;
        }
        pub fn gain(r: R, comptime name: []const u8) f32 {
            return linear(r.get(name));
        }
        pub fn pick(r: R, comptime name: []const u8) usize {
            return @intFromFloat(@max(0, @round(r.v[comptime index(name)])));
        }
        pub fn on(r: R, comptime name: []const u8) bool {
            return r.pick(name) != 0;
        }
    };
}

pub fn linear(db: f32) f32 {
    return @exp(db * (std.math.ln10 / 20.0));
}
pub fn decibels(x: f32) f32 {
    return @log(@max(x, 1e-9)) * (20.0 / std.math.ln10);
}
pub fn loudest(x: Pair) f32 {
    return @reduce(.Max, @abs(x));
}
pub fn swap(x: Pair) Pair {
    return .{ x[1], x[0] };
}
/// Any float or vector of them.
pub fn tanh(x: anytype) @TypeOf(x) {
    const T = @TypeOf(x);
    const c = struct {
        fn f(v: f32) T {
            return if (T == f32) v else @splat(v);
        }
    }.f;
    const e = @exp(@min(c(18), @max(c(-18), x * c(2))));
    return (e - c(1)) / (e + c(1));
}
pub fn limit(x: Pair, top: f32) Pair {
    return @min(both(top), @max(both(-top), x));
}
/// How far a one-pole moves per frame to get most of the way in this time.
pub fn reach(ms: f32, rate: f32) f32 {
    return 1 - @exp(-1000 / (@max(0.01, ms) * rate));
}
/// The same for a corner frequency.
pub fn corner(hz: f32, rate: f32) f32 {
    return 1 - @exp(-std.math.tau * @min(hz, rate * 0.49) / rate);
}
/// The end of a knob that cuts treble, where nothing is cut.
pub fn open(hz: f32) bool {
    return hz > 19900;
}
/// Mid and side of a stereo signal, each at half level, scaled and put back.
pub fn widen(x: Pair, width: f32) Pair {
    const mid = (x[0] + x[1]) * 0.5;
    const side = (x[0] - x[1]) * 0.5 * width;
    return .{ mid + side, mid - side };
}

pub const Noise = struct {
    state: u32 = 0x9e3779b9,
    /// From -1 to 1.
    pub fn next(n: *Noise) f32 {
        n.state ^= n.state << 13;
        n.state ^= n.state >> 17;
        n.state ^= n.state << 5;
        return @as(f32, @floatFromInt(@as(i32, @bitCast(n.state)))) / 2147483648.0;
    }
    pub fn pair(n: *Noise) Pair {
        const a = n.next();
        return .{ a, n.next() };
    }
};

/// A second-order filter after Andrew Simper, which stays stable while its
/// cutoff moves. The setup is shared, the state is not.
pub const Svf = struct {
    one: Pair = both(0),
    two: Pair = both(0),
    pub const Kind = enum { low, band, high, notch, all, bell, low_shelf, high_shelf };
    pub const Setup = struct {
        a1: f32 = 1,
        a2: f32 = 0,
        a3: f32 = 0,
        m0: f32 = 1,
        m1: f32 = 0,
        m2: f32 = 0,
        pub fn init(kind: Kind, hz: f32, q: f32, db: f32, rate: f32) Setup {
            const a = @exp(db * (std.math.ln10 / 40.0));
            var g = @tan(std.math.pi * std.math.clamp(hz, 5, rate * 0.49) / rate);
            var k = 1 / @max(0.05, q);
            switch (kind) {
                .bell => k /= a,
                .low_shelf => g /= @sqrt(a),
                .high_shelf => g *= @sqrt(a),
                else => {},
            }
            const m: [3]f32 = switch (kind) {
                .low => .{ 0, 0, 1 },
                .band => .{ 0, k, 0 },
                .high => .{ 1, -k, -1 },
                .notch => .{ 1, -k, 0 },
                .all => .{ 1, -2 * k, 0 },
                .bell => .{ 1, k * (a * a - 1), 0 },
                .low_shelf => .{ 1, k * (a - 1), a * a - 1 },
                .high_shelf => .{ a * a, k * (1 - a) * a, 1 - a * a },
            };
            const a1 = 1 / (1 + g * (g + k));
            return .{ .a1 = a1, .a2 = g * a1, .a3 = g * g * a1, .m0 = m[0], .m1 = m[1], .m2 = m[2] };
        }
    };
    pub fn tick(f: *Svf, s: *const Setup, x: Pair) Pair {
        const v3 = x - f.two;
        const v1 = both(s.a1) * f.one + both(s.a2) * v3;
        const v2 = f.two + both(s.a2) * f.one + both(s.a3) * v3;
        f.one = v1 + v1 - f.one;
        f.two = v2 + v2 - f.two;
        return both(s.m0) * x + both(s.m1) * v1 + both(s.m2) * v2;
    }
};
const flat = std.math.sqrt1_2;
/// Three bands that add up to the input again, turned in phase but not in level.
pub const Split = struct {
    low: [2]Svf = @splat(.{}),
    rest: [2]Svf = @splat(.{}),
    turn: Svf = .{},
    mid: [2]Svf = @splat(.{}),
    high: [2]Svf = @splat(.{}),
    pub const Setup = struct {
        lo: Svf.Setup = .{},
        hi: Svf.Setup = .{},
        lo2: Svf.Setup = .{},
        hi2: Svf.Setup = .{},
        turn: Svf.Setup = .{},
        pub fn init(first: f32, second: f32, rate: f32) Setup {
            return .{ .lo = .init(.low, first, flat, 0, rate), .hi = .init(.high, first, flat, 0, rate), .lo2 = .init(.low, second, flat, 0, rate), .hi2 = .init(.high, second, flat, 0, rate), .turn = .init(.all, second, flat, 0, rate) };
        }
    };
    pub fn tick(f: *Split, s: *const Setup, x: Pair) [3]Pair {
        const low = f.low[1].tick(&s.lo, f.low[0].tick(&s.lo, x));
        const rest = f.rest[1].tick(&s.hi, f.rest[0].tick(&s.hi, x));
        return .{ f.turn.tick(&s.turn, low), f.mid[1].tick(&s.lo2, f.mid[0].tick(&s.lo2, rest)), f.high[1].tick(&s.hi2, f.high[0].tick(&s.hi2, rest)) };
    }
};

/// The past of a stereo signal.
pub const Line = struct {
    data: []Pair,
    head: usize = 0,
    pub fn init(alloc: std.mem.Allocator, frames: f32) !Line {
        const n = try std.math.ceilPowerOfTwo(usize, @as(usize, @intFromFloat(@ceil(frames))) + 4);
        const data = try alloc.alloc(Pair, n);
        @memset(data, both(0));
        return .{ .data = data };
    }
    pub fn deinit(l: *Line, alloc: std.mem.Allocator) void {
        alloc.free(l.data);
    }
    pub fn push(l: *Line, x: Pair) void {
        l.data[l.head] = x;
        l.head = (l.head + 1) & (l.data.len - 1);
    }
    /// 0 is what was pushed last.
    pub fn tap(l: *const Line, frames: usize) Pair {
        return l.data[(l.head -% 1 -% frames) & (l.data.len - 1)];
    }
    pub fn most(l: *const Line) f32 {
        return @floatFromInt(l.data.len - 4);
    }
    /// Between two frames.
    pub fn read(l: *const Line, frames: f32) Pair {
        const d = std.math.clamp(frames, 0, l.most());
        const whole: usize = @intFromFloat(d);
        const a = l.tap(whole);
        return a + (l.tap(whole + 1) - a) * both(d - @floor(d));
    }
    /// Along a curve through four frames, which keeps the treble. At least one
    /// frame back.
    pub fn smooth(l: *const Line, frames: f32) Pair {
        const d = std.math.clamp(frames, 1, l.most());
        const whole: usize = @intFromFloat(d);
        const t = both(d - @floor(d));
        const a = l.tap(whole - 1);
        const b = l.tap(whole);
        const c = l.tap(whole + 1);
        const e = l.tap(whole + 2);
        const c1 = (c - a) * both(0.5);
        const c2 = a - b * both(2.5) + c * both(2) - e * both(0.5);
        const c3 = (e - a) * both(0.5) + (b - c) * both(1.5);
        return ((c3 * t + c2) * t + c1) * t + b;
    }
    /// Another distance for each side.
    pub fn apart(l: *const Line, frames: Pair) Pair {
        return .{ l.smooth(frames[0])[0], l.smooth(frames[1])[1] };
    }
};

/// Runs a distortion at twice the rate, so that fewer of its overtones fold
/// back. Everything comes out `delay` frames later.
pub const Twice = struct {
    up: [taps]Pair = @splat(both(0)),
    down: [2 * taps]Pair = @splat(both(0)),
    at: usize = 0,
    to: usize = 0,
    pub const delay = 15;
    const taps = 16;
    /// Every other tap of a half-band filter. The rest are 0, but for the middle.
    const side = blk: {
        @setEvalBranchQuota(10000);
        var a: [taps]f32 = undefined;
        var sum: f64 = 0;
        var exact: [taps]f64 = undefined;
        for (&exact, 0..) |*x, i| {
            const n = @as(f64, @floatFromInt(i)) * 2 - 15;
            const w = 0.42 + 0.5 * @cos(std.math.pi * n / 16.0) + 0.08 * @cos(2.0 * std.math.pi * n / 16.0);
            x.* = @sin(std.math.pi * n / 2.0) / (std.math.pi * n) * w;
            sum += x.*;
        }
        for (&a, exact) |*x, e| x.* = @floatCast(e / sum * 0.5);
        break :blk a;
    };
    pub fn run(t: *Twice, x: Pair, ctx: anytype, comptime shape: fn (@TypeOf(ctx), Pair) Pair) Pair {
        const early, const late = t.rise(x);
        return t.fall(.{ shape(ctx, early), shape(ctx, late) });
    }
    /// The two halves of that, for many that rise and only one that falls.
    pub fn rise(t: *Twice, x: Pair) [2]Pair {
        t.at = (t.at + taps - 1) % taps;
        t.up[t.at] = x;
        var between = both(0);
        for (side, 0..) |c, i| between += t.up[(t.at + i) % taps] * both(2 * c);
        // The newest frame that lies on the grid is seven back, and the point
        // before it is the one that was just worked out.
        return .{ between, t.up[(t.at + 7) % taps] };
    }
    pub fn fall(t: *Twice, y: [2]Pair) Pair {
        t.to = (t.to + taps - 1) % taps;
        // Two histories, one for each half of the frame.
        t.down[t.to] = y[0];
        t.down[taps + t.to] = y[1];
        var out = t.down[taps + (t.to + 8) % taps] * both(0.5);
        for (side, 0..) |c, i| out += t.down[(t.to + i) % taps] * both(c);
        return out;
    }
};
/// The highest point of the wave between the frames, as a converter would draw it: at
/// four places for each frame. It is known `delay` frames later.
pub const Peaks = struct {
    past: [2 * taps]Pair = @splat(both(0)),
    at: usize = 0,
    pub const delay = 8;
    const taps = 16;
    const parts = blk: {
        @setEvalBranchQuota(20000);
        var a: [3][taps]f32 = undefined;
        for (&a, 1..) |*row, k| {
            var sum: f64 = 0;
            var exact: [taps]f64 = undefined;
            for (&exact, 0..) |*x, i| {
                const n = @as(f64, @floatFromInt(i)) - 8 + @as(f64, @floatFromInt(k)) * 0.25;
                const w = 0.42 + 0.5 * @cos(std.math.pi * n / 8.5) + 0.08 * @cos(2.0 * std.math.pi * n / 8.5);
                x.* = @sin(std.math.pi * n) / (std.math.pi * n) * w;
                sum += x.*;
            }
            for (row, exact) |*x, e| x.* = @floatCast(e / sum);
        }
        break :blk a;
    };
    pub fn next(p: *Peaks, x: Pair) Pair {
        p.at = (p.at + taps - 1) % taps;
        // Twice, so that the last ones always stand in a row.
        p.past[p.at] = x;
        p.past[p.at + taps] = x;
        const row = p.past[p.at..][0..taps];
        var most = @abs(row[delay]);
        for (&parts) |*part| {
            var y = both(0);
            for (row, part) |v, c| y += v * both(c);
            most = @max(most, @abs(y));
        }
        return most;
    }
};

pub const shapes = [_][]const u8{ "Sine", "Triangle", "Saw up", "Saw down", "Square", "Random", "Drift" };
/// How long a cycle or an echo lasts, in beats.
pub const lengths = [_]f32{ 0.125, 1.0 / 6.0, 0.25, 1.0 / 3.0, 0.375, 0.5, 2.0 / 3.0, 0.75, 1, 1.5, 2, 3, 4, 8, 16, 32 };
pub const length_names = [_][]const u8{ "1/32", "1/16T", "1/16", "1/8T", "1/16.", "1/8", "1/4T", "1/8.", "1/4", "1/4.", "1/2", "1/2.", "1 bar", "2 bars", "4 bars", "8 bars" };
pub const sync_names = [_][]const u8{"Off"} ++ length_names;
/// A slow wave, free or in time with the song.
pub const Lfo = struct {
    phase: f64 = 0,
    step: f64 = 0,
    cycle: u32 = 0,
    /// `sync` counts from 1, for 0 is off.
    pub fn begin(l: *Lfo, c: *const Clock, hz: f32, sync: usize) void {
        l.step = @min(0.5, hz / c.rate);
        if (sync == 0) return;
        const beats: f64 = lengths[sync - 1];
        l.step = c.tempo / 60 / c.rate / beats;
        if (!c.playing) return;
        const x = c.position / beats;
        l.phase = x - @floor(x);
        l.cycle = @truncate(@as(u64, @bitCast(@as(i64, @intFromFloat(@floor(x))))));
    }
    pub fn next(l: *Lfo) void {
        l.phase += l.step;
        if (l.phase < 1) return;
        l.phase -= 1;
        l.cycle +%= 1;
    }
    fn chance(cycle: u32) f32 {
        var x = cycle *% 0x9e3779b9 +% 0x7f4a7c15;
        x = (x ^ x >> 15) *% 0x85ebca6b;
        x ^= x >> 13;
        return @as(f32, @floatFromInt(x >> 8)) / 8388608 - 1;
    }
    /// From -1 to 1. `ahead` is a share of the cycle.
    pub fn at(l: *const Lfo, shape: usize, ahead: f32) f32 {
        const x = l.phase + ahead;
        const p: f32 = @min(0.9999999, @as(f32, @floatCast(x - @floor(x))));
        const n = if (x >= 1) l.cycle +% 1 else l.cycle;
        return switch (shape) {
            0 => @sin(std.math.tau * p),
            1 => 1 - 4 * @abs(@mod(p + 0.25, 1) - 0.5),
            2 => 2 * p - 1,
            3 => 1 - 2 * p,
            4 => if (p < 0.5) 1 else -1,
            5 => chance(n),
            else => chance(n) + (chance(n +% 1) - chance(n)) * p * p * (3 - 2 * p),
        };
    }
};
