//! Tubes with gas in them, as the first electronic instruments used them around
//! 1930: a capacitor fills through a resistor until the gas lights and empties
//! it at once. Two more tubes are tuned far lower. They light a little early
//! when the first one gives them a push, so each divides its pitch by a whole
//! number, and what sounds are tones below the played one.
const std = @import("std");
const Joint = @import("joint.zig");
const Tubes = @This();
pub const late = Joint.late;
pub const Setup = struct {
    /// What the two lower tubes divide by.
    by: [2]f64 = .{ 2, 3 },
    /// How strong the push is. At 1 it is the middle of what works, at 0 the
    /// tubes run free, and at 2 they light one push too soon.
    lock: f64 = 1,
    /// From an almost straight way up, 0, to one that flattens.
    curve: f64 = 0.3,
    /// How unsure the gas is about when to light.
    haze: f64 = 0,
};
/// How much slower than its division a tube runs by itself.
pub const slack = 1.03;
/// A tube only ever lights this often within a sample.
const most = 3;

const Tube = struct {
    /// From nothing to 1, where it lights.
    v: f64 = 0,
    lights: f64 = 1,
    joint: Joint = .{},

    /// How fast it fills. `aim` is where it would end.
    const Way = struct { aim: f64, pace: f64, mean: f64 };
    fn after(t: *const Tube, way: Way, time: f64) f64 {
        return way.aim - (way.aim - t.v) * @exp(-way.pace * time);
    }
    fn fire(t: *Tube, way: Way, since: f64, haze: f64, random: *std.Random.Xoshiro256) void {
        t.joint.step(@floatCast(-2 * t.v), @floatCast(since));
        // It fills faster from the bottom.
        t.joint.corner(@floatCast(2 * way.pace * t.v), @floatCast(since));
        t.v = 0;
        t.lights = 1 - haze * random.random().float(f64);
    }
    /// One sample. Pushes come `at` shares of it, and `gap` below its end it is
    /// ready for one. Gives the times when it lit.
    fn tick(t: *Tube, way: Way, at: []const f64, gap: f64, haze: f64, random: *std.Random.Xoshiro256, lit: *[most * 2]f64) []const f64 {
        var now: f64 = 0;
        var n: usize = 0;
        var push: usize = 0;
        while (n < lit.len) {
            const next = if (push < at.len) at[push] else 1;
            const full = if (t.v >= t.lights) 0 else @log((way.aim - t.v) / (way.aim - t.lights)) / way.pace;
            if (now + full < next) {
                now += full;
                t.v = t.lights;
            } else {
                t.v = t.after(way, next - now);
                now = next;
                if (push == at.len) break;
                push += 1;
                if (t.v < t.lights - gap) continue;
            }
            t.fire(way, 1 - now, haze, random);
            lit[n] = now;
            n += 1;
        }
        return lit[0..n];
    }
    fn hear(t: *Tube, way: Way) f32 {
        return t.joint.next(@floatCast(2 * (t.v - way.mean)));
    }
};
tubes: [3]Tube = @splat(.{}),
random: std.Random.Xoshiro256,

pub fn init(seed: u32) Tubes {
    var t = Tubes{ .random = .init(seed) };
    // No two of them start together.
    for (&t.tubes) |*x| x.v = t.random.random().float(f64) * 0.9;
    return t;
}
fn bow(setup: *const Setup) f64 {
    return 0.02 + 0.93 * std.math.clamp(setup.curve, 0, 1);
}
fn path(x: f64, period: f64) Tube.Way {
    const log = -@log(1 - x);
    return .{ .aim = 1 / x, .pace = log / period, .mean = 1 / x - 1 / log };
}
/// The first tube and the two below it, 16 samples late. `cycles` is the pitch
/// for each sample. `since` is the share of a sample since something outside
/// lit the first one.
pub fn tick(t: *Tubes, setup: *const Setup, cycles: f64, since: ?f64) [3]f32 {
    const x = bow(setup);
    const period = 1 / std.math.clamp(cycles, 1e-6, 0.45);
    // A push from outside always lights it.
    const outside: [1]f64 = .{1 - (since orelse 0)};
    var lit: [most * 2]f64 = undefined;
    const first = path(x, period);
    const pushes = t.tubes[0].tick(first, outside[0..@intFromBool(since != null)], 1, setup.haze * 0.05, &t.random, &lit);
    var out: [3]f32 = undefined;
    out[0] = t.tubes[0].hear(first);
    for (t.tubes[1..], out[1..], setup.by) |*tube, *y, by| {
        const way = path(x, period * by * slack);
        // Half a push before the right one is the middle.
        const early = way.aim * (1 - @exp(-way.pace * period * (by - 0.5)));
        var own: [most * 2]f64 = undefined;
        _ = tube.tick(way, pushes, setup.lock * (1 - early), setup.haze * 0.05, &t.random, &own);
        y.* = tube.hear(way);
    }
    return out;
}
