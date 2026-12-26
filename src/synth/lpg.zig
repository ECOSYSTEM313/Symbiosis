//! Moonflower: a low-pass gate, after the Buchla 292. It opens in loudness and
//! in brightness at once, so that what dies away also grows dull, like anything
//! that has been struck. What moves it is a lamp that shines on a resistor,
//! which follows the light quickly upwards and slowly down again. The first
//! 292, of the summer of 1970, used diodes instead, and is quicker and
//! plainer. This is a model of how they behave, not of their parts.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Lpg = @This();

pub const Mode = enum { both, filter, amp };
pub const Cell = enum { optical, diode };

pub const Params = struct {
    mode: Mode = .both,
    cell: Cell = .optical,
    /// How far it falls shut takes about this long, in seconds.
    decay: f32 = 0.25,
    reso: f32 = 0,
};

/// The two memories of the resistor: what has just been lit, and the glow that
/// stays.
quick: f32 = 0,
slow: f32 = 0,
first: Pair = @splat(0),
second: Pair = @splat(0),

/// Lit at once, by a strike.
pub fn strike(v: *Lpg, by: f32) void {
    v.quick = @max(v.quick, by);
    v.slow = @max(v.slow, by);
}
/// How far it is open, 0 to 1.
pub fn open(v: *const Lpg, p: *const Params) f32 {
    return if (p.cell == .optical) v.quick * 0.82 + v.slow * 0.18 else v.quick;
}
fn towards(x: f32, to: f32, seconds: f32, rate: f32) f32 {
    return to + (x - to) * @exp(-1 / (@max(seconds, 1e-4) * rate));
}

/// `control` from 0 to 1 is what the voltage asks for.
pub fn tick(v: *Lpg, p: *const Params, x: Pair, control: f32, rate: f32) Pair {
    const want = if (std.math.isFinite(control)) m.clamp(control, 0, 1) else 0;
    switch (p.cell) {
        .optical => {
            // In the dark the resistor changes ever more slowly.
            const lag = 0.6 + 0.8 * (1 - v.quick);
            v.quick = towards(v.quick, want, if (want > v.quick) 0.004 else p.decay * 0.22 * lag, rate);
            v.slow = towards(v.slow, want, if (want > v.slow) 0.012 else p.decay * 1.1, rate);
        },
        .diode => {
            v.quick = towards(v.quick, want, if (want > v.quick) 0.001 else p.decay * 0.25, rate);
            v.slow = v.quick;
        },
    }
    const lit = v.open(p);
    // Shut is silent, and not only very quiet.
    if (lit < 1e-4 and want == 0) {
        v.first = @splat(0);
        v.second = @splat(0);
        return @splat(0);
    }
    const bright = if (p.mode == .amp) 1 else lit;
    const hz = @min(rate * 0.45, 30 * std.math.pow(f32, 600, bright));
    const g = @tan(m.pi * hz / rate);
    // Two poles with damping, which the resonance takes away.
    const damp = 1.6 - 1.45 * m.clamp(p.reso, 0, 1);
    const a = 1 / (1 + g * (g + damp));
    const high = (x - m.both(g + damp) * v.first - v.second) * m.both(a);
    const band = m.both(g) * high + v.first;
    const low = m.both(g) * band + v.second;
    v.first = band + m.both(g) * high;
    v.second = low + m.both(g) * band;
    const gain: f32 = if (p.mode == .filter) 1 else std.math.pow(f32, lit, 1.3);
    return low * m.both(gain);
}
