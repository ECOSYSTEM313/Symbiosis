//! What the drums after published circuits share: a tail that does not click when it is
//! struck again, waves without the overtones that would fold back, a filter of two poles
//! that can be swept, and the way down from twice the rate.
const std = @import("std");
const math = @import("math.zig");
const Control = @import("control.zig");
const tau = std.math.tau;

/// Decay controls give the time to -60 dB.
pub fn keep(seconds: f64, rate: f64) f64 {
    return math.exp(-6.907755279 / @max(1, seconds * rate));
}
pub fn safeRate(hz: f64) f64 {
    return if (hz >= 1000 and hz <= 768000) hz else 48000;
}
pub fn saturate(x: f64) f64 {
    return x / @sqrt(1 + x * x);
}
/// Numbers so small that they only cost time become nothing.
pub fn fall(x: f64, coefficient: f64) f64 {
    return if (@abs(x) < 1e-9) 0 else x * coefficient;
}
/// Below this, nobody hears an envelope any more.
pub const silence = 0.00001;

/// The knobs that all of them have, in the order in which they stand: what it is, its
/// pitch, how it bends, how it rings, what is its own, and how loud it is.
pub fn pitch(low: i32, high: i32, initial: i32) Control {
    return .{ .field = "pitch", .name = "PITCH HZ", .min = low, .max = high, .initial = initial, .per = 1, .log = true };
}
pub fn time(field: []const u8, name: []const u8, low: i32, high: i32, initial: i32) Control {
    return .{ .field = field, .name = name, .min = low, .max = high, .initial = initial, .per = 1000, .log = true };
}
pub fn octaves(field: []const u8, name: []const u8, low: i32, high: i32, initial: i32) Control {
    return .{ .field = field, .name = name, .min = low, .max = high, .initial = initial, .per = 100, .digits = 2 };
}
pub fn choice(field: []const u8, name: []const u8, labels: []const []const u8) Control {
    return .{ .field = field, .name = name, .max = @intCast(labels.len - 1), .initial = 0, .labels = labels };
}
pub fn percent(field: []const u8, name: []const u8, initial: i32) Control {
    return Control.share(field, name, initial);
}
pub const level = Control.share("level", "LEVEL", 80);

/// Keeps a short piece of the last hit when the next one begins, because a phase that
/// jumps back would cut it off with a click.
pub const Tail = struct {
    old: f64 = 0,
    fade: f64 = 0,
    last: f64 = 0,
    left: f64 = 0,
    pub fn prepare(t: *Tail, rate: f64) void {
        t.left = keep(0.0025, rate);
    }
    pub fn hit(t: *Tail) void {
        t.old = t.last;
        t.fade = if (t.last == 0) 0 else 1;
    }
    pub fn next(t: *Tail, fresh: f64) f64 {
        t.fade = fall(t.fade, t.left);
        // On top of the new one, which keeps all of its attack.
        t.last = math.limit(-1, 1, fresh + t.fade * t.old);
        return t.last;
    }
};

/// Turns on by `step`, and says where it is, from 0 up to 1. A step may be negative.
pub fn turn(phase: *f64, step: f64) f64 {
    phase.* += step;
    phase.* -= @floor(phase.*);
    return phase.*;
}
/// What rounds a jump of two over the frames beside it.
fn corner(t: f64, step: f64) f64 {
    const d = if (t < step) t else if (t > 1 - step) t - 1 else return 0;
    const k = 1 - @abs(d) / step;
    return if (d >= 0) -k * k else k * k;
}
pub fn sine(t: f64) f64 {
    return math.sin(tau * t);
}
pub fn square(t: f64, step: f64) f64 {
    const half = if (t < 0.5) t + 0.5 else t - 0.5;
    return (if (t < 0.5) @as(f64, 1) else -1) + corner(t, step) - corner(half, step);
}
pub fn saw(t: f64, step: f64) f64 {
    return 2 * t - 1 - corner(t, step);
}
/// Its overtones fall fast enough to be left alone. It begins at zero and goes up.
pub fn triangle(t: f64) f64 {
    const x = t + 0.25;
    return 1 - 4 * @abs(x - @floor(x) - 0.5);
}

/// Two poles, solved without a delay in the feedback, so the corner may run as fast as
/// it likes.
pub const Poles = struct {
    a: f64 = 0,
    b: f64 = 0,
    pub const Set = struct {
        g: f64,
        k: f64,
        d: f64,
        /// `k` is two for no resonance at all and near zero for a whistle.
        pub fn at(hz: f64, k: f64, rate: f64) Set {
            const g = @tan(std.math.pi * std.math.clamp(hz / rate, 0.0002, 0.45));
            return .{ .g = g, .k = k, .d = 1 / (1 + g * (g + k)) };
        }
    };
    /// Low, band and high. The band comes out as loud as it goes in.
    pub fn next(f: *Poles, x: f64, s: *const Set) [3]f64 {
        const v3 = x - f.b;
        const v1 = s.d * (f.a + s.g * v3);
        const v2 = f.b + s.g * v1;
        f.a = 2 * v1 - f.a;
        f.b = 2 * v2 - f.b;
        return .{ v2, s.k * v1, x - s.k * v1 - v2 };
    }
};
/// One pole, for the colour of a noise and for what lets no steady voltage through.
pub const Pole = struct {
    at: f64 = 0,
    pub fn amount(hz: f64, rate: f64) f64 {
        return 1 - math.exp(-tau * @min(0.45, hz / rate));
    }
    pub fn low(p: *Pole, x: f64, a: f64) f64 {
        p.at += a * (x - p.at);
        return p.at;
    }
    pub fn high(p: *Pole, x: f64, a: f64) f64 {
        return x - p.low(x, a);
    }
};
/// Four poles in a row, whose last one goes back to the first. The pair of transistors
/// at the entry is what limits the whistle. The loop is solved as if that were a
/// straight line, and then bent once.
pub const Four = struct {
    s: [4]f64 = @splat(0),
    /// At four it holds a tone by itself.
    pub fn next(f: *Four, x: f64, hz: f64, k: f64, rate: f64) f64 {
        const g = @tan(std.math.pi * std.math.clamp(hz / rate, 0.0002, 0.45));
        const d = 1 / (1 + g);
        const q = g * d;
        // What the four hold, as it arrives at the end.
        const held = d * (f.s[3] + q * (f.s[2] + q * (f.s[1] + q * f.s[0])));
        const q4 = q * q * q * q;
        const end = (held + q4 * x) / (1 + k * q4);
        var y = saturate(x - k * end);
        for (&f.s) |*s| {
            const v = (y - s.*) * q;
            y = v + s.*;
            s.* = y + v;
        }
        return y;
    }
};

/// From twice the rate to once. Two rows of all-pass filters that cancel each other
/// above the middle.
pub const Halve = struct {
    x: [2][4]f64 = @splat(@splat(0)),
    y: [2][4]f64 = @splat(@splat(0)),
    const c = [2][4]f64{
        .{ 0.07711507983241622, 0.4820706250610472, 0.7968204713315797, 0.9412514277740471 },
        .{ 0.2659685265210946, 0.6651041532634957, 0.8841015085506159, 0.9820054141886075 },
    };
    /// The two frames in the order in which they come.
    pub fn next(h: *Halve, first: f64, second: f64) f64 {
        var out: f64 = 0;
        // Within one row, every step looks back by two frames of the fast rate, which is
        // one of the slow rate.
        for (0..2, [2]f64{ second, first }) |row, in| {
            var v = in;
            for (c[row], &h.x[row], &h.y[row]) |a, *x, *y| {
                const now = x.* + a * (v - y.*);
                x.* = v;
                y.* = if (@abs(now) < 1e-30) 0 else now;
                v = now;
            }
            out += v;
        }
        return 0.5 * out;
    }
};

test "the way down from twice the rate keeps what can be heard and takes the rest away" {
    for ([_]f64{ 0.02, 0.1, 0.2, 0.29, 0.35, 0.45 }) |hz| {
        var h = Halve{};
        var phase: f64 = 0;
        var sum: f64 = 0;
        for (0..6000) |i| {
            const a = sine(turn(&phase, hz));
            const b = sine(turn(&phase, hz));
            const y = h.next(a, b);
            if (i >= 2000) sum += y * y;
        }
        const db = 10 * std.math.log10(2 * sum / 4000 + 1e-20);
        if (hz < 0.23) try std.testing.expect(@abs(db) < 0.01) else try std.testing.expect(db < -65);
    }
}
test "a filter of four poles begins to whistle at four and stays within bounds" {
    for ([_]f64{ 3.4, 4.6 }, [_]bool{ false, true }) |k, whistles| {
        var f = Four{};
        _ = f.next(1, 800, k, 48000);
        var peak: f64 = 0;
        for (0..48000) |i| {
            const y = f.next(0, 800, k, 48000);
            if (i > 40000) peak = @max(peak, @abs(y));
        }
        try std.testing.expect((peak > 0.02) == whistles and peak < 1.5);
    }
}
