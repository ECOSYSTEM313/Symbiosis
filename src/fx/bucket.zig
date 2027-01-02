//! A chorus made of bucket brigades, the chips that pass a sound on from
//! capacitor to capacitor. Their clock sets the delay, and the sound is sampled
//! at that clock instead of ours. So what folds back in the chip folds back
//! here, and nothing else does. After Martin Holters and Julian Parker, "A
//! combined model for a bucket brigade device and its input and output filters"
//! (DAFx 2018), with a filter of my own on both sides: four poles at 10 kHz.
//!
//! The first three modes have the speeds and delays that were measured on a
//! Juno-60: https://github.com/pendragon-andyh/Juno60 (Chorus/README.md).
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const both = d.both;
const Chorus = @This();

pub const info = Info{ .name = "BBD chorus", .words = "poly synth ensemble bucket brigade analog chorus", .cv = "Clock", .mix = 50, .params = &.{
    d.choice("MODE", &.{ "I", "II", "I + II", "Ensemble", "By hand" }, 0),
    .{ .name = "RATE HZ", .min = 1, .max = 2000, .initial = 80, .log = true, .digits = 2 },
    d.knob("DEPTH", 50),
    d.fine("DELAY MS", 6, 130, 35),
    d.range("DRIVE DB", -12, 24, 0),
    d.knob("NOISE", 0),
    d.range("WIDTH", 0, 200, 100),
} };
/// Milliseconds, and how far they swing to both sides.
const Sweep = struct { hz: f32, delay: f32, swing: f32, fast: f32 = 0, shiver: f32 = 0, apart: f32 = 0.5 };
const sweeps = [_]Sweep{
    .{ .hz = 0.513, .delay = 3.505, .swing = 1.845 },
    .{ .hz = 0.863, .delay = 3.505, .swing = 1.845 },
    // Both buttons pressed: quick, small, and the same on both sides.
    .{ .hz = 9.75, .delay = 3.5, .swing = 0.2, .apart = 0 },
    // Three lines a third of a cycle apart that sway slowly and shiver, as
    // string machines have them. These numbers are not measured.
    .{ .hz = 0.6, .delay = 5, .swing = 1.6, .fast = 6, .shiver = 0.2, .apart = 1.0 / 3.0 },
};
/// The delayed sound of the Juno-60 is 1.62 dB below the other one.
const below = 0.83;
/// The chip has 256 stages, and every other one holds a sample.
const pairs = 128;

lines: [3]Chip(pairs) = @splat(.{}),
filter: Filter,
rate: f32,
noise: d.Noise = .{},
phases: [2]f32 = @splat(0),
sweep: Sweep = sweeps[0],
steps: [2]f32 = @splat(0),
ensemble: bool = false,
drive: f32 = 1,
make: f32 = 1,
hiss: f32 = 0,
width: f32 = 1,

pub fn init(_: std.mem.Allocator, rate: f32) !Chorus {
    return .{ .filter = .init(10000, rate), .rate = rate };
}
pub fn begin(s: *Chorus, p: d.Reader(info.params), _: *const Clock) void {
    const mode = p.pick("MODE");
    s.ensemble = mode == 3;
    s.sweep = if (mode < sweeps.len) sweeps[mode] else .{ .hz = p.get("RATE HZ"), .delay = p.get("DELAY MS"), .swing = p.part("DEPTH") * 0.9 * p.get("DELAY MS") };
    s.steps = .{ s.sweep.hz / s.rate, s.sweep.fast / s.rate };
    // At 0 dB a full sound has a third of a percent of distortion. Louder ones
    // are held, and what is lost there is made up for at a usual level.
    s.drive = 0.2 * p.gain("DRIVE DB");
    s.make = 0.35 / d.tanh(0.35 * s.drive);
    s.hiss = p.part("NOISE") * 0.02;
    s.width = p.part("WIDTH");
}
pub fn tick(s: *Chorus, x: Pair, _: Pair, cv: f32) Pair {
    const bend = @exp2(-cv);
    const in = [_]f32{ x[0], x[1], (x[0] + x[1]) * 0.5 };
    var y: [3]f32 = @splat(0);
    const count: usize = if (s.ensemble) 3 else 2;
    for (y[0..count], s.lines[0..count], in[0..count], 0..) |*to, *line, sound, k| {
        const at = @as(f32, @floatFromInt(k)) * s.sweep.apart;
        var ms = s.sweep.delay + s.sweep.swing * triangle(s.phases[0] + at);
        if (s.sweep.fast > 0) ms += s.sweep.shiver * triangle(s.phases[1] + at);
        // A sample waits for as many ticks as there are pairs of stages.
        const speed = pairs / (std.math.clamp(ms * bend, 0.3, 30) * 0.001 * s.rate);
        to.* = line.tick(&s.filter, sound, speed, s.drive, s.make, s.hiss, &s.noise);
    }
    for (&s.phases, s.steps) |*p, step| {
        p.* += step;
        p.* -= @floor(p.*);
    }
    const wet = if (s.ensemble) Pair{ y[0] + 0.7 * y[2], y[1] + 0.7 * y[2] } * both(0.82) else Pair{ y[0], y[1] };
    return d.widen(wet * both(below), s.width);
}
fn triangle(p: f32) f32 {
    return 4 * @abs(p - @floor(p) - 0.5) - 1;
}

/// One complex number for each of the two pairs of poles.
const Poles = struct {
    re: Pair = both(0),
    im: Pair = both(0),
    fn times(a: Poles, b: Poles) Poles {
        return .{ .re = a.re * b.re - a.im * b.im, .im = a.re * b.im + a.im * b.re };
    }
    fn plus(a: Poles, b: Poles, share: f32) Poles {
        return .{ .re = a.re + b.re * both(share), .im = a.im + b.im * both(share) };
    }
    fn real(a: Poles, b: Poles) f32 {
        return @reduce(.Add, a.re * b.re - a.im * b.im);
    }
};
const one = Poles{ .re = both(1) };
/// Four poles of Butterworth's, as the sum of what each of them does. The same
/// filter stands before the chip and behind it.
pub const Filter = struct {
    const parts = 256;
    /// What is left of a pole's charge after each part of a frame.
    fall: [parts + 1]Poles,
    /// Twice the share that each pair of poles has in the sound.
    share: Poles,
    /// One over the way of the poles in one frame.
    over: Poles,
    /// How late it all is, in frames.
    late: f32,
    pub fn init(hz: f64, rate: f64) Filter {
        const C = std.math.Complex(f64);
        const w = std.math.tau * hz / rate;
        var poles: [4]C = undefined;
        for (0..2) |i| {
            const a = std.math.pi * (5.0 + 2.0 * @as(f64, @floatFromInt(i))) / 8.0;
            poles[i] = .init(w * @cos(a), w * @sin(a));
            poles[2 + i] = poles[i].conjugate();
        }
        var f: Filter = undefined;
        f.late = 0;
        inline for (0..2) |i| {
            const p = poles[i];
            var under = p;
            for (poles, 0..) |q, k| if (k != i) {
                under = under.mul(p.sub(q));
            };
            const share = C.init(2 * w * w * w * w, 0).div(under);
            const over = C.init(1, 0).div(p);
            f.share.re[i] = @floatCast(share.re);
            f.share.im[i] = @floatCast(share.im);
            f.over.re[i] = @floatCast(over.re);
            f.over.im[i] = @floatCast(over.im);
            f.late += @floatCast(share.mul(over).re);
            for (&f.fall, 0..) |*x, k| {
                const t = @as(f64, @floatFromInt(k)) / parts;
                x.re[i] = @floatCast(@exp(p.re * t) * @cos(p.im * t));
                x.im[i] = @floatCast(@exp(p.re * t) * @sin(p.im * t));
            }
        }
        return f;
    }
    fn after(f: *const Filter, t: f32) Poles {
        const at = std.math.clamp(t, 0, 1) * parts;
        const i: usize = @intFromFloat(@min(parts - 1, at));
        const a = &f.fall[i];
        return a.plus(f.fall[i + 1].plus(a.*, -1), at - @as(f32, @floatFromInt(i)));
    }
};
/// One chip. Every other stage holds a sample, `most` of them at most.
pub fn Chip(comptime most: usize) type {
    return struct {
        const Bucket = @This();
        pairs: usize = most,
        held: [most]f32 = @splat(0),
        head: usize = 0,
        /// Ticks until the next one.
        left: f32 = 1,
        /// The frame before. Between two frames the sound is a straight line.
        before: f32 = 0,
        in: Poles = .{},
        out: Poles = .{},
        last: f32 = 0,
        pub fn tick(b: *Bucket, f: *const Filter, x: f32, speed: f32, drive: f32, make: f32, hiss: f32, noise: *d.Noise) f32 {
            const from = b.before;
            const rise = x - from;
            b.before = x;
            // Each pole follows the line, after what is left of its own charge.
            const way = b.in.plus(one, from).plus(f.over, rise);
            const heard = way.times(f.share);
            b.out = b.out.times(f.fall[Filter.parts]);
            const wait = 1 / speed;
            var t = b.left * wait;
            while (t < 1) : (t += wait) {
                const y = from + rise * (t - f.late) + heard.real(f.after(t));
                const now = b.held[b.head];
                b.held[b.head] = d.tanh(y * drive) * make + hiss * noise.next();
                b.head = if (b.head + 1 < b.pairs) b.head + 1 else 0;
                b.out = b.out.plus(f.after(1 - t), now - b.last);
                b.last = now;
            }
            b.left = (t - 1) * speed;
            b.in = way.times(f.fall[Filter.parts]).plus(one, -x).plus(f.over, -rise);
            return b.last + f.share.real(b.out);
        }
    };
}
