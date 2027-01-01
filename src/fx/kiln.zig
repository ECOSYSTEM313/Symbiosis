//! Kiln: a saturator for what has to stay intact, such as a voice, a bus or a mix. Only
//! the change that the curve makes is worked out at the higher rate. The sound itself
//! goes past it untouched and the change is added, so nothing is lost where nothing is
//! bent, and the change can be heard alone.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;
const Kiln = @This();

pub const info = d.Info{ .name = "Clean Saturator", .what = "Clean saturator", .words = "kiln saturation mastering mix bus warm soft clip harmonics delta difference bass protect oversampling transparent parallel mid side", .cv = "Drive", .params = &.{
    d.tenths("DRIVE DB", 0, 360, 60),
    d.range("BIAS", -100, 100, 0),
    d.knob("PROTECT", 30),
    d.curved("BASS HZ", 40, 400, 120),
    d.knob("EDGE", 20),
    d.tenths("FOCUS DB", -120, 120, 0),
    d.curved("FOCUS HZ", 500, 10000, 3000),
    d.range("PUNCH", -100, 100, 0),
    d.choice("SIDES", &.{ "Left right", "Mid side", "Mid only", "Sides only" }, 0),
    d.choice("LISTEN", &.{ "Output", "Change", "Clean" }, 0),
    d.toggle("MATCH", false),
    .{ .name = "QUALITY", .max = 2, .initial = 1, .labels = &.{ "2x", "4x", "8x" }, .fixed = true },
    d.tenths("OUT DB", -240, 120, 0),
    d.knob("MIX", 100),
} };

/// Goes to twice the rate and back with a filter that is zero at every other tap. There
/// and back takes `2 * q - 1` frames of the lower rate.
fn Half(comptime q: usize) type {
    return struct {
        const n = 2 * q;
        const Row = @Vector(n, f32);
        const side: Row = blk: {
            @setEvalBranchQuota(100000);
            var a: [n]f32 = undefined;
            var exact: [n]f64 = undefined;
            var sum: f64 = 0;
            const c: f64 = @floatFromInt(n - 1);
            for (&exact, 0..) |*x, i| {
                const t = 2.0 * @as(f64, @floatFromInt(i)) - c;
                x.* = @sin(std.math.pi * t / 2) / (std.math.pi * t) * (0.42 + 0.5 * @cos(std.math.pi * t / c) + 0.08 * @cos(2.0 * std.math.pi * t / c));
                sum += x.*;
            }
            for (&a, exact) |*x, e| x.* = @floatCast(e / sum * 0.5);
            break :blk a;
        };
        /// The newest stands first. Each is kept twice, so that they always stand in a row.
        const Past = struct {
            data: [2][2 * n]f32 = @splat(@splat(0)),
            at: usize = 0,
            fn push(p: *Past, x: Pair) void {
                p.at = if (p.at == 0) n - 1 else p.at - 1;
                const v: [2]f32 = x;
                for (&p.data, v) |*line, y| {
                    line[p.at] = y;
                    line[p.at + n] = y;
                }
            }
            fn back(p: *const Past, k: usize) Pair {
                return .{ p.data[0][p.at + k], p.data[1][p.at + k] };
            }
            fn sum(p: *const Past) Pair {
                @setFloatMode(.optimized);
                const l: Row = p.data[0][p.at..][0..n].*;
                const r: Row = p.data[1][p.at..][0..n].*;
                return .{ @reduce(.Add, l * side), @reduce(.Add, r * side) };
            }
        };
        up: Past = .{},
        even: Past = .{},
        odd: [q]Pair = @splat(both(0)),
        to: usize = 0,
        const Self = @This();
        fn rise(h: *Self, x: Pair) [2]Pair {
            h.up.push(x);
            return .{ h.up.sum() * both(2), h.up.back(q - 1) };
        }
        fn fall(h: *Self, y: [2]Pair) Pair {
            h.even.push(y[0]);
            const middle = h.odd[h.to];
            h.odd[h.to] = y[1];
            h.to = (h.to + 1) % q;
            return h.even.sum() + middle * both(0.5);
        }
    };
}
/// What the curve is at one frame.
const Bend = struct {
    gain: f32,
    bias: f32,
    edge: f32,
    /// What comes out when nothing goes in, and how steep the curve is there.
    rest: f32,
    steep: f32,
    fn init(gain: f32, bias: f32, edge: f32) Bend {
        const a = d.tanh(bias);
        return .{ .gain = gain, .bias = bias, .edge = edge, .rest = curve(bias, edge), .steep = (1 - edge) * (1 - a * a) + edge * (1 - bias * bias) };
    }
    /// How far the curve moves `u`.
    fn change(b: *const Bend, u: Pair) Pair {
        return (curve(u * both(b.gain) + both(b.bias), b.edge) - both(b.rest)) / both(b.steep * b.gain) - u;
    }
};
/// From a tanh to a cubic that ends flat.
fn curve(x: anytype, edge: f32) @TypeOf(x) {
    const T = @TypeOf(x);
    const c = struct {
        fn f(v: f32) T {
            return if (T == f32) v else @splat(v);
        }
    }.f;
    const a = d.tanh(x);
    const v = @min(c(1), @max(c(-1), x));
    return a + c(edge) * (v - v * v * v * c(1.0 / 3.0) - a);
}
/// What the panel draws. BIAS goes from -1 to 1 here, as the knob does.
pub fn drawn(x: f32, drive: f32, bias: f32, edge: f32) f32 {
    const b = Bend.init(d.linear(drive), bias * widest, edge);
    return x + b.change(both(x))[0];
}
const widest = 0.8;
const longest = 75;

one: Half(32) = .{},
two: Half(8) = .{},
four: Half(8) = .{},
/// One frame more in each of the inner stages, so that the whole takes a whole number.
spare_two: Pair = both(0),
spare_four: Pair = both(0),
past: [128]Pair = @splat(both(0)),
head: usize = 0,
quality: usize = 0,
late: usize = 63,
/// Gain, bias, edge, protect, mix, output, and how loud each of the three is heard.
now: @Vector(9, f32) = @splat(0),
goal: @Vector(9, f32) = @splat(0),
fresh: bool = true,
glide: f32 = 0,
low: Pair = both(0),
low_step: f32 = 0,
steady: Pair = both(0),
steady_step: f32 = 0,
lift: d.Svf = .{},
lower: d.Svf = .{},
lift_setup: d.Svf.Setup = .{},
lower_setup: d.Svf.Setup = .{},
sides: usize = 0,
punch: f32 = 0,
quick: f32 = 0,
slow: f32 = 0,
quick_steps: [2]f32 = @splat(0),
slow_steps: [2]f32 = @splat(0),
match: bool = false,
power: [2]f32 = @splat(0),
power_step: f32 = 0,
level: f32 = 1,
/// The loudest that came in lately, and the gain of MATCH, for the panel.
shown: [2]std.atomic.Value(u32) = .{ .init(0), .init(@bitCast(@as(f32, 1))) },

pub fn behind(p: Reader(info.params), _: f32) u32 {
    return ([_]u32{ 63, 71, longest })[@min(2, p.pick("QUALITY"))];
}
pub fn begin(s: *Kiln, p: Reader(info.params), c: *const Clock) void {
    const quality = @min(2, p.pick("QUALITY"));
    if (quality != s.quality) {
        // The stages would go on with what they heard long ago.
        s.one = .{};
        s.two = .{};
        s.four = .{};
        s.spare_two = both(0);
        s.spare_four = both(0);
    }
    s.quality = quality;
    s.late = behind(p, c.rate);
    const listen = p.pick("LISTEN");
    s.goal = .{ p.gain("DRIVE DB"), p.part("BIAS") * widest, p.part("EDGE"), p.part("PROTECT"), p.part("MIX"), p.gain("OUT DB"), @floatFromInt(@intFromBool(listen == 0)), @floatFromInt(@intFromBool(listen == 1)), @floatFromInt(@intFromBool(listen == 2)) };
    if (s.fresh) s.now = s.goal;
    s.fresh = false;
    s.glide = d.reach(10, c.rate);
    s.low_step = d.corner(p.get("BASS HZ"), c.rate);
    s.steady_step = d.corner(5, c.rate);
    // Lifted before the curve and lowered behind it, so that only the change is colored.
    s.lift_setup = .init(.high_shelf, p.get("FOCUS HZ"), std.math.sqrt1_2, p.get("FOCUS DB"), c.rate);
    s.lower_setup = .init(.high_shelf, p.get("FOCUS HZ"), std.math.sqrt1_2, -p.get("FOCUS DB"), c.rate);
    s.sides = p.pick("SIDES");
    s.punch = p.part("PUNCH");
    s.quick_steps = .{ d.reach(0.3, c.rate), d.reach(50, c.rate) };
    s.slow_steps = .{ d.reach(40, c.rate), d.reach(250, c.rate) };
    s.match = p.on("MATCH");
    s.power_step = d.reach(700, c.rate);
    s.shown[0].store(@bitCast(s.quick), .monotonic);
    s.shown[1].store(@bitCast(if (s.match) s.level else 1), .monotonic);
}
fn follow(now: *f32, x: f32, steps: [2]f32) void {
    now.* += (x - now.*) * steps[@intFromBool(x < now.*)];
}
fn bent(s: *Kiln, b: *const Bend, x: Pair) Pair {
    const a = s.one.rise(x);
    if (s.quality == 0) return s.one.fall(.{ b.change(a[0]), b.change(a[1]) });
    var y: [2]Pair = undefined;
    for (&y, a) |*out, u| {
        const e = s.two.rise(u);
        var z: [2]Pair = undefined;
        if (s.quality == 1) {
            for (&z, e) |*v, w| v.* = b.change(w);
        } else for (&z, e) |*v, w| {
            const f = s.four.rise(w);
            v.* = s.spare_four;
            s.spare_four = s.four.fall(.{ b.change(f[0]), b.change(f[1]) });
        }
        out.* = s.spare_two;
        s.spare_two = s.two.fall(z);
    }
    return s.one.fall(y);
}
pub fn tick(s: *Kiln, in: Pair, _: Pair, cv: f32) Pair {
    // NaN would stay in the filters for good.
    const x = if (d.loudest(in) <= 32) in else if (in[0] == in[0] and in[1] == in[1]) d.limit(in, 32) else both(0);
    s.past[s.head] = x;
    const clean = s.past[(s.head -% s.late) & (s.past.len - 1)];
    s.head = (s.head + 1) & (s.past.len - 1);
    s.now += (s.goal - s.now) * @as(@Vector(9, f32), @splat(s.glide));
    const v: [9]f32 = s.now;

    follow(&s.quick, d.loudest(x), s.quick_steps);
    follow(&s.slow, d.loudest(x), s.slow_steps);
    var gain = v[0];
    if (cv != 0) gain *= d.linear(cv * 24);
    if (s.punch != 0 and s.quick > s.slow) {
        // A hit stands out from what was there before. Up to 12 dB less for it, or more.
        gain *= d.linear(-12 * s.punch * (1 - s.slow / s.quick));
    }
    const b = Bend.init(std.math.clamp(gain, 0.01, 1000), v[1], v[2]);

    var u = if (s.sides == 0) x else Pair{ (x[0] + x[1]) / 2, (x[0] - x[1]) / 2 };
    if (s.sides == 2) u[1] = 0;
    if (s.sides == 3) u[0] = 0;
    s.low += (u - s.low) * both(s.low_step);
    u = s.lift.tick(&s.lift_setup, u - s.low * both(v[3]));
    var change = s.lower.tick(&s.lower_setup, s.bent(&b, u));
    s.steady += (change - s.steady) * both(s.steady_step);
    change -= s.steady;
    if (s.sides != 0) {
        const mid, const side = [2]f32{ change[0], change[1] };
        change = .{ mid + side, mid - side };
    }

    const out = clean + change * both(v[4]);
    if (s.match) {
        // In silence, it stays as it was.
        if (s.quick > 1e-3) for (&s.power, [_]Pair{ clean, out }) |*e, w| {
            e.* += (@reduce(.Add, w * w) - e.*) * s.power_step;
        };
        const want = if (s.power[1] > 1e-9) std.math.clamp(@sqrt(s.power[0] / s.power[1]), 0.25, 4) else 1;
        s.level += (want - s.level) * s.power_step * 4;
    }
    return (out * both(v[6] * if (s.match) s.level else 1) + change * both(v[7]) + clean * both(v[8])) * both(v[5]);
}
