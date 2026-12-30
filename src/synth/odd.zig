//! Filters that are not the usual ladder or two integrators: rows of all-pass filters,
//! a pair of integrators whose state is bent in the plane, springs that stiffen, a coil
//! with diodes, tuned bells, four taps with a resonance that stays loud, a gate of
//! light with a peak, and the two filters of an old American studio synthesizer.
//! All of them hold one channel.
const std = @import("std");
const m = @import("math.zig");

/// Two integrators that close their loop without a delay. Every filter here that has
/// a corner is made of it.
pub const Pair2 = struct {
    z: [2]f32 = @splat(0),
    pub const Out = struct { low: f32, band: f32, high: f32 };

    /// `g` is the tangent of the corner, `k` the damping, 2 for none of a peak.
    pub fn tick(s: *Pair2, x: f32, g: f32, k: f32) Out {
        const a1 = 1 / (1 + g * (g + k));
        const a2 = g * a1;
        const v3 = x - s.z[1];
        const band = a1 * s.z[0] + a2 * v3;
        const low = s.z[1] + a2 * s.z[0] + g * a2 * v3;
        s.z = .{ clamped(2 * band - s.z[0]), clamped(2 * low - s.z[1]) };
        return .{ .low = low, .band = band, .high = x - k * band - low };
    }
};
/// A charge must not grow without end, whatever is asked.
fn clamped(x: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, -16, 16) else 0;
}
/// Soft at both ends.
pub fn soft(x: f32) f32 {
    const y = std.math.clamp(x, -3, 3);
    return y * (27 + y * y) / (27 + 9 * y * y);
}
pub fn tangent(hz: f32, rate: f32) f32 {
    return @tan(m.pi * std.math.clamp(hz, 10, rate * 0.45) / rate);
}

/// Six all-pass filters in a row, fed back. Their corners stand around the cutoff, and
/// the further apart, the wider the teeth.
pub const Lattice = struct {
    z: [6]f32 = @splat(0),
    back: f32 = 0,

    pub fn tick(s: *Lattice, x: f32, hz: f32, apart: f32, reso: f32, rate: f32) f32 {
        var y = x + soft(s.back) * reso * 0.93;
        for (&s.z, 0..) |*z, i| {
            const g = tangent(hz * @exp2(apart * (m.fl(i) - 2.5) * 0.8), rate);
            const a = g / (1 + g);
            const v = (y - z.*) * a;
            const low = v + z.*;
            z.* = clamped(low + v);
            y = 2 * low - y;
        }
        s.back = y;
        return y;
    }
};
/// The two charges are taken as one point in the plane, and that point is moved by a
/// Möbius map after every step, `z / (1 + c z)`. What circled now draws an egg.
pub const Orbit = struct {
    core: Pair2 = .{},

    pub fn tick(s: *Orbit, x: f32, hz: f32, bend: f32, reso: f32, rate: f32) f32 {
        const out = s.core.tick(x, tangent(hz, rate), 2 * (1 - 0.97 * reso));
        var a = s.core.z[0];
        var b = s.core.z[1];
        // Inside a circle of one, the divisor stays away from nothing.
        const size = @sqrt(a * a + b * b);
        if (size > 1) {
            a /= size;
            b /= size;
        }
        const c = bend * 0.55;
        const re = 1 + c * a;
        const im = c * b;
        const under = re * re + im * im;
        // By a small share each time, so that it is the same at any pitch.
        const share = m.clamp(hz * 4 / rate, 0, 1);
        s.core.z[0] = m.lerp(s.core.z[0], (a * re + b * im) / under, share);
        s.core.z[1] = m.lerp(s.core.z[1], (b * re - a * im) / under, share);
        return out.low;
    }
};
/// A spring that gets stiffer the further it swings, and whose friction depends on
/// where it is. A hard hit rings higher and then sinks.
pub const Growl = struct {
    core: Pair2 = .{},

    pub fn tick(s: *Growl, x: f32, hz: f32, stiff: f32, reso: f32, rate: f32) f32 {
        const at = s.core.z[1];
        const g = @min(tangent(hz, rate) * (1 + 2 * stiff * @min(at * at, 4)), 4);
        const k = @max(0.02, 2 * (1 - 0.98 * reso) + stiff * 0.5 * s.core.z[0] * at);
        return s.core.tick(x, g, k).low;
    }
};
/// A coil and a capacitor with a resistor, and two diodes across the capacitor.
pub const Coil = struct {
    core: Pair2 = .{},
    pub const Tap = enum(i32) { capacitor, coil, resistor };

    pub fn tick(s: *Coil, x: f32, hz: f32, reso: f32, diodes: f32, tap: Tap, rate: f32) f32 {
        const k = 2 * (1 - 0.985 * reso);
        const out = s.core.tick(x, tangent(hz, rate), k);
        // The diodes take what stands above their knee.
        const knee = 1.2 - diodes;
        for (&s.core.z) |*z| {
            if (@abs(z.*) > knee) z.* = std.math.copysign(knee + (@abs(z.*) - knee) * (1 - 0.6 * diodes), z.*);
        }
        return switch (tap) {
            .capacitor => out.low,
            .coil => out.high,
            .resistor => out.band * @max(k, 0.1),
        };
    }
};
/// Four resonators at the places of the overtones of a bar, each ringing for less long
/// than the one below.
pub const Bells = struct {
    bars: [4]Pair2 = @splat(.{}),
    const at = [4]f32{ 1, 2.756, 5.404, 8.933 };

    pub fn tick(s: *Bells, x: f32, hz: f32, apart: f32, reso: f32, rate: f32) f32 {
        const seconds = 0.02 * @exp2(reso * 8);
        var y: f32 = 0;
        for (&s.bars, at, 0..) |*bar, ratio, i| {
            const f = hz * std.math.pow(f32, ratio, 0.5 + apart);
            if (f > rate * 0.45) continue;
            const ring = seconds / (1 + m.fl(i) * 0.7);
            // The damping that lets it fall to a thousandth in that time.
            const k = m.clamp(6.9 / (m.pi * f * ring), 0.0005, 2);
            y += bar.tick(x, tangent(f, rate), k).band * k * (1 - m.fl(i) * 0.18);
        }
        return y * 1.6;
    }
};
/// Two integrators whose resonance can be turned as far as whistling, and which makes
/// the sound going in louder as the peak gets sharper, so that it does not thin out.
pub const VariableQ = struct {
    core: Pair2 = .{},
    pub const Out = struct { low: f32, band: f32, high: f32, notch: f32 };

    pub fn tick(s: *VariableQ, x: f32, hz: f32, reso: f32, gain: f32, drive: f32, rate: f32) Out {
        const k = 2 * (1 - 1.01 * reso);
        const up = 1 + gain * reso * 3;
        const in = soft(x * (1 + drive * 4) * up) / (1 + drive);
        const o = s.core.tick(in, tangent(hz, rate), k);
        // Whistling is held by the amplifiers running out.
        if (k < 0.1) {
            s.core.z[0] = soft(s.core.z[0]);
            s.core.z[1] = soft(s.core.z[1]);
        }
        return .{ .low = o.low, .band = o.band, .high = o.high, .notch = o.low + o.high };
    }
};
/// A lamp and a light-dependent resistor: it opens in about 12 ms and shuts in about a
/// quarter of a second. It moves a filter and an amplifier together, and the filter has
/// a peak that dies with the light.
pub const LightGate = struct {
    core: Pair2 = .{},
    light: f32 = 0,

    pub fn tick(s: *LightGate, x: f32, lamp: f32, base: f32, reso: f32, rate: f32) f32 {
        const want = m.clamp(lamp, 0, 1);
        const time: f32 = if (want > s.light) 0.012 else 0.25;
        s.light += (want - s.light) * (1 - @exp(-1 / (time * rate)));
        const hz = base * @exp2(8 * s.light);
        const o = s.core.tick(x, tangent(hz, rate), 2 * (1 - 0.95 * reso * s.light));
        s.core.z[0] = soft(s.core.z[0]);
        return o.low * s.light;
    }
};
/// A state variable filter of differential stages whose drive sits in the loop, so what
/// screams is what is clipped.
pub const Studio101 = struct {
    core: Pair2 = .{},
    pub const Mode = enum(i32) { low, band, high, notch };

    pub fn tick(s: *Studio101, x: f32, hz: f32, reso: f32, drive: f32, mode: Mode, rate: f32) f32 {
        const push = 1 + drive * 6;
        const o = s.core.tick(soft(x * push) / @sqrt(push), tangent(hz, rate), 2 * (1 - 0.99 * reso));
        s.core.z[0] = soft(s.core.z[0] * (1 + drive)) / (1 + drive);
        return switch (mode) {
            .low => o.low,
            .band => o.band,
            .high => o.high,
            .notch => o.low + o.high,
        };
    }
};
/// Four stages of an early ladder with amplifiers as resistors. The low end thins as the
/// resonance rises, and the peak is round.
pub const EarlyLadder = struct {
    z: [4]f32 = @splat(0),

    pub fn tick(s: *EarlyLadder, x: f32, hz: f32, reso: f32, rate: f32) f32 {
        const g = tangent(hz, rate);
        const a = g / (1 + g);
        const k = 4.15 * reso;
        // What the stages hold already, so that the loop closes without a delay.
        const held = (((s.z[0] * a + s.z[1]) * a + s.z[2]) * a + s.z[3]) / (1 + g);
        var y = soft((x - k * held) / (1 + k * a * a * a * a));
        for (&s.z) |*z| {
            const v = (y - z.*) * a;
            y = v + z.*;
            z.* = clamped(y + v);
        }
        return y;
    }
};
/// A filter with diodes in its loop, and beside it a band pass with its own pitch.
pub const DiodeBand = struct {
    core: Pair2 = .{},
    band: Pair2 = .{},
    pub const Mode = enum(i32) { low, band, high };
    pub const Side = struct { hz: f32, sharp: f32, mix: f32 };

    pub fn tick(s: *DiodeBand, x: f32, hz: f32, reso: f32, mode: Mode, side: Side, rate: f32) f32 {
        const o = s.core.tick(soft(x), tangent(hz, rate), 2 * (1 - 0.97 * reso));
        s.core.z[0] = soft(s.core.z[0]);
        const damping = 1 / @max(0.5, side.sharp);
        const b = s.band.tick(x, tangent(side.hz, rate), damping);
        return side.mix * b.band * damping + (1 - 0.5 * side.mix) * switch (mode) {
            .low => o.low,
            .band => o.band,
            .high => o.high,
        };
    }
};
/// A ladder of diodes as in an English suitcase synthesizer: the first stage is twice as
/// quick as the others, the diodes are not even, and it whistles readily.
pub const Trapezoid = struct {
    z: [4]f32 = @splat(0),

    pub fn tick(s: *Trapezoid, x: f32, hz: f32, reso: f32, drive: f32, lean: f32, rate: f32) f32 {
        const bias = lean * 0.45;
        const rest = std.math.tanh(1.75 * bias);
        // Twice for every sample, as the loop has a step of delay.
        const g = 1 - @exp(-m.tau * m.clamp(hz, 10, rate * 0.45) / (2 * rate));
        const quick = 1 - (1 - g) * (1 - g);
        const k = 6 * reso;
        const push = 1 + drive * 4;
        for (0..2) |_| {
            const in = x * push - k * (s.z[3] - x * 0.25);
            var y = (std.math.tanh(1.75 * (in * 0.6 + bias)) - rest) / 1.05;
            for (&s.z, 0..) |*z, i| {
                z.* = clamped(z.* + (y - z.*) * (if (i == 0) quick else g));
                y = z.*;
            }
        }
        return s.z[3] / @sqrt(push);
    }
};
