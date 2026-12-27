const std = @import("std");
const c = @import("common.zig");
const Osc = @This();
const start = @import("catalog.zig").curve_start;
const mix = c.mix;
const sin = c.sin;
last: f32 = 0,
held: f32 = 0,
play: bool = true,
smooth: [4]f32 = @splat(0),
fn wave(o: *const Osc, kind: usize, t: f32) f32 {
    return switch (kind) {
        0 => sin(t),
        1 => 1 - 4 * @abs(t - 0.5),
        2 => 2 * t - 1,
        3 => 1 - 2 * t,
        4 => if (t < 0.5) 1 else -1,
        5 => o.held,
        6 => mix(o.last, o.held, t * t * (3 - 2 * t)),
        7 => @sin(4 * sin(t)),
        8 => c.steps(2 * t - 1, 8),
        9 => 2 * t * t * t - 1,
        10 => 2 * @abs(sin(2 * t)) * (1 - t) - 0.5,
        else => c.clip(2 - 8 * @abs(t - 0.5)),
    };
}
pub fn tick(o: *Osc, k: c.Kind, p: *const c.Params, r: *c.Random, phase: f32, edge: bool, cycle: u64, shape: f32, pm: f32, slew: f32) [4]f32 {
    if (edge) {
        o.last = o.held;
        if (k == .random_walk) {
            if (r.next() < p.unit(11)) o.held = c.clip(o.held + (r.signed() + p.unit(10) + shape) * p.unit(9));
        } else o.held = r.signed();
        o.play = k != .universal_lfo or r.next() < p.unit(11);
    }
    const ended = (k == .function_generator or k == .curve_lab) and p.n(9) == 0 and cycle > 0;
    const ph = c.wrap(phase + p.unit(5) + pm);
    for (&o.smooth, 0..) |*y, i| {
        const shift = if (k == .phase_bank) p.unit(10) + shape else @as(f32, 0.25);
        const t = c.wrap(ph + shift * c.num(i));
        const z: f32 = switch (k) {
            .universal_lfo => blk: {
                const w = std.math.clamp(p.unit(10) + shape, 0.01, 0.99);
                break :blk if (!o.play) 0 else o.wave(p.n(9), if (t < w) t * 0.5 / w else 0.5 + 0.5 * (t - w) / (1 - w));
            },
            .curve_lab => blk: {
                const x = if (ended) 15 else t * (if (p.n(9) == 0) @as(f32, 15) else 16);
                const j: usize = @min(15, @as(usize, @intFromFloat(x)));
                break :blk mix(p.unit(start + j), p.unit(start + (j + 1) % 16), c.bend(c.wrap(x), c.clip(p.unit(10) + shape)));
            },
            .wave_morph => mix(o.wave(p.n(9), t), o.wave(p.n(10), t), c.unit(p.unit(11) + shape)),
            .phase_bank => o.wave(p.n(9), t),
            .random_walk => switch (i) {
                0 => o.held,
                1 => mix(o.last, o.held, t),
                2 => o.last,
                else => c.clip(o.held - o.last),
            },
            .function_generator => blk: {
                const a = std.math.clamp(p.unit(10) + shape, 0.01, 0.99);
                break :blk if (ended) -1 else 2 * c.bend(if (t < a) t / a else (1 - t) / (1 - a), p.unit(11)) - 1;
            },
            .rhythm_shaper => blk: {
                const b = p.n(10);
                const q = sin((c.num(cycle % b) + t) * p.f(9) / p.f(10));
                break :blk switch (i) {
                    0 => q * sin(t),
                    1 => q,
                    2 => sin(t),
                    else => if (q > shape) 1 else -1,
                };
            },
            .harmonic_lfo => (sin(t) + p.unit(9) * sin(2 * t) + p.unit(10) * sin(3 * t) + p.unit(11) * sin(4 * t)) / (1 + p.unit(9) + p.unit(10) + p.unit(11)),
            else => unreachable,
        };
        const stepped = c.steps(z, p.n(7));
        y.* = mix(y.*, p.unit(4) + p.unit(3) * (if (p.n(8) == 1) 0.5 + 0.5 * stepped else stepped), slew);
    }
    return o.smooth;
}
