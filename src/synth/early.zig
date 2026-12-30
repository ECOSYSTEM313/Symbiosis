//! Ammonite: oscillators as they were before one shape of them was agreed on. A sine
//! that diodes make out of a triangle, a wave that goes from a ramp over a square to a
//! falling ramp, one knob from triangle over square to saw, and a triangle that is
//! flattened and then throws spikes, and a table of 64 waves of 128 steps in eight bits
//! that jumps from one wave to the next.
const std = @import("std");
const m = @import("math.zig");
const Early = @This();

pub const Model = enum(i32) { diode, morph, sweep, overtone, stepped };
pub const Params = struct {
    model: Model = .diode,
    shape: f32 = 0.5,
};

phase: f32 = 0,
low: f32 = 0,
rest: f32 = 0,

pub fn start(v: *Early) void {
    v.* = .{};
}
fn triangle(t: f32) f32 {
    return 4 * @abs(t - 0.5) - 1;
}
fn step(t: f32, dt: f32) f32 {
    if (t < dt) {
        const x = t / dt;
        return x + x - x * x - 1;
    }
    if (t > 1 - dt) {
        const x = (t - 1) / dt;
        return x * x + x + x + 1;
    }
    return 0;
}
fn saw(t: f32, dt: f32) f32 {
    return 2 * t - 1 - step(t, dt);
}
fn square(t: f32, dt: f32) f32 {
    return (if (t < 0.5) @as(f32, 1) else -1) + step(t, dt) - step(m.wrap(t + 0.5), dt);
}
/// A wave that rises for `up` of the cycle and falls for the rest.
fn skew(t: f32, up: f32) f32 {
    const u = m.clamp(up, 0.02, 0.98);
    return if (t < u) 2 * t / u - 1 else 1 - 2 * (t - u) / (1 - u);
}

const frames = 64;
const steps = 128;
/// The waves are worked out as they are read: a fundamental, and a hump of overtones
/// that climbs from one frame to the next. Neither the place in the wave nor the frame
/// is smoothed, and the height has 255 steps, which is what gives the old sound.
fn stored(t: f32, shape: f32) f32 {
    const frame = @round(shape * (frames - 1)) / (frames - 1);
    const at = @floor(t * steps) / steps;
    const peak = 1 + 9 * frame;
    var sum: f32 = 0;
    var all: f32 = 0;
    for (1..13) |k| {
        const n: f32 = @floatFromInt(k);
        const far = n - peak;
        const amp = @exp(-0.5 * far * far) + @as(f32, if (k == 1) 0.6 else 0);
        sum += amp * @sin(m.tau * n * at);
        all += amp;
    }
    return @round(sum / all * 127) / 127;
}
/// `mod` moves the SHAPE.
pub fn tick(v: *Early, p: *const Params, hz: f32, mod: f32, rate: f32) f32 {
    const shape = m.clamp(p.shape + (if (std.math.isFinite(mod)) mod else 0), 0, 1);
    const dt = m.clamp(hz, 1, rate * 0.24) / rate;
    v.phase = m.wrap(v.phase + dt);
    const t = v.phase;
    const y: f32 = switch (p.model) {
        // From a sine folded up, over the sine, to one folded down.
        .diode => blk: {
            const s = std.math.tanh(1.5 * triangle(t)) / std.math.tanh(@as(f32, 1.5));
            const way = 2 * shape - 1;
            break :blk m.lerp(s, (2 * @abs(s) - 1.27) * std.math.sign(way), @abs(way));
        },
        // A ramp at one end, a square in the middle, the other ramp at the other.
        .morph => blk: {
            const way = 2 * shape - 1;
            const ramp = if (way < 0) saw(t, dt) else -saw(t, dt);
            const flat = square(t, dt) * 0.75 + skew(t, 0.5) * 0.25;
            break :blk m.lerp(flat, ramp, @abs(way));
        },
        .stepped => stored(t, shape),
        // Triangle, then square, then saw.
        .sweep => if (shape < 0.5)
            m.lerp(triangle(t), square(t, dt), shape * 2)
        else
            m.lerp(square(t, dt), saw(t, dt), shape * 2 - 1),
        // Flattened at the top first, then spikes where it turns.
        .overtone => blk: {
            const tri = triangle(t);
            const gain = 1 + shape * 5;
            const flat = std.math.tanh(tri * gain) / std.math.tanh(gain);
            const near = @max(0, @abs(tri) - 0.82) / 0.18;
            const spike = near * near * std.math.sign(tri);
            break :blk m.lerp(flat, spike, m.clamp((shape - 0.65) / 0.35, 0, 1));
        },
    };
    v.rest += (y - v.rest) * (m.tau * 6 / rate);
    return (y - v.rest) * 0.65;
}
