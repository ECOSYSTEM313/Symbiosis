//! Katydid: pulsar synthesis, after Curtis Roads and Alberto de Campo. Once a
//! cycle of the note a short burst of a higher tone is sounded, and the rest of
//! the cycle is silent. The note sets how often the bursts come, and the tone
//! inside them stays where it is put, so that it speaks like a mouth or chirps
//! like an insect.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Pulsar = @This();

pub const Wave = enum { sine, rich, hollow };
pub const Window = enum { hann, gauss, strike, tukey };
pub const Params = struct {
    wave: Wave = .sine,
    window: Window = .hann,
    /// The tone inside a burst, in cycles per second.
    formant: f32 = 900,
    /// How far the formant goes with the keys, 0 to 1, from middle C.
    track: f32 = 0,
    /// Cycles of the formant in a burst.
    cycles: f32 = 2,
    /// How far the formant slides during a burst, in half steps.
    glide: f32 = 0,
    /// A second formant and how loud it is.
    second: f32 = 2400,
    level: f32 = 0,
    /// Each burst a little off.
    scatter: f32 = 0,
    /// The share of bursts that stay away.
    skip: f32 = 0,
    /// So many bursts, and then so many rests.
    on: u32 = 1,
    off: u32 = 0,
    /// Bursts left and right in turn.
    spread: f32 = 0,
};
/// Bursts of one formant that sound at once, at most.
const layers = 4;
const Burst = struct {
    age: f32 = 0,
    /// In frames. Nothing for one that is over.
    length: f32 = 0,
    phase: f32 = 0,
    step: f32 = 0,
    bend: f32 = 1,
    /// How many harmonics of the wave fit.
    harmonics: u8 = 1,
    gain: Pair = @splat(0),
};

bursts: [2][layers]Burst = @splat(@splat(.{})),
/// Where the note is in its cycle. At one, a burst is due.
phase: f32 = 1,
count: u32 = 0,
seed: u32 = 0x6d2b79f5,

pub fn restart(v: *Pulsar) void {
    v.phase = 1;
    v.count = 0;
    v.seed = 0x6d2b79f5;
}

fn fire(v: *Pulsar, p: *const Params, stream: usize, formant: f32, gain: Pair, period: f32, late: f32, rate: f32) void {
    var slot = &v.bursts[stream][0];
    var most: f32 = -1;
    for (&v.bursts[stream]) |*b| {
        const done = if (b.length == 0) 2 else b.age / b.length;
        if (done > most) {
            most = done;
            slot = b;
        }
    }
    const f = m.clamp(formant * m.octaves(m.bipolar(&v.seed) * p.scatter), 20, rate * 0.4);
    // A burst that would still sound when the fifth after it comes is cut short.
    const length = @max(4, @min(p.cycles / f * rate, period * (layers - 0.1)));
    const slide = m.clamp(p.glide, -36, 36) / 12;
    const end = m.clamp(f * m.octaves(slide), 20, rate * 0.4);
    const top = @max(f, end);
    const step = f / rate;
    slot.* = .{
        .age = late,
        .length = length,
        .phase = step * late,
        .step = step,
        .bend = std.math.pow(f32, end / f, 1 / length),
        .harmonics = @intFromFloat(m.clamp(@floor(rate * 0.45 / top), 1, 5)),
        .gain = gain,
    };
}

fn shade(w: Window, u: f32, cycles: f32) f32 {
    return switch (w) {
        .hann => 0.5 - 0.5 * @cos(m.tau * u),
        .gauss => blk: {
            const x = (u - 0.5) * 5.5;
            const edge = 0.022794;
            break :blk @max(0, (@exp(-0.5 * x * x) - edge) / (1 - edge));
        },
        // Struck and dying away, as in the FOF synthesis of voices.
        .strike => @min(1, u * @max(1, cycles) * 4) * @exp(-5 * u) * @min(1, (1 - u) * 8),
        .tukey => blk: {
            const edge = @min(u, 1 - u);
            break :blk if (edge < 0.2) 0.5 - 0.5 * @cos(m.pi * edge / 0.2) else 1;
        },
    };
}

fn tone(w: Wave, phase: f32, harmonics: u8) f32 {
    const one = @sin(m.tau * phase);
    return switch (w) {
        .sine => one,
        .rich => (one + (if (harmonics >= 2) 0.5 * @sin(2 * m.tau * phase) else 0) + (if (harmonics >= 3) 0.33 * @sin(3 * m.tau * phase) else 0)) * 0.67,
        .hollow => (one + (if (harmonics >= 3) 0.33 * @sin(3 * m.tau * phase) else 0) + (if (harmonics >= 5) 0.2 * @sin(5 * m.tau * phase) else 0)) * 0.85,
    };
}

/// `mod` moves the formants for this frame, in octaves.
pub fn tick(v: *Pulsar, p: *const Params, hz: f32, mod: f32, rate: f32) Pair {
    const f0 = m.clamp(hz, 0.5, rate * 0.25);
    const step = f0 / rate;
    v.phase += step;
    if (v.phase >= 1) {
        // How far into this frame the burst was due, so that it comes on time.
        const late = m.clamp((v.phase - 1) / step, 0, 1);
        v.phase = m.wrap(v.phase);
        const turn = p.on + p.off;
        const rest = v.count % turn >= p.on;
        const side: f32 = if (v.count & 1 == 0) -1 else 1;
        v.count = (v.count + 1) % (turn * 2);
        const dropped = m.unit(&v.seed) < p.skip;
        if (!rest and !dropped) {
            const follow = if (p.track == 0) 1 else std.math.pow(f32, f0 / 261.625565, p.track);
            const gain = m.pan(m.clamp(side * p.spread, -1, 1)) * m.both(0.9);
            v.fire(p, 0, p.formant * follow * m.octaves(mod), gain, rate / f0, late, rate);
            if (p.level > 0.001) v.fire(p, 1, p.second * follow * m.octaves(mod), gain * m.both(p.level), rate / f0, late, rate);
        }
    }
    var out = m.both(0);
    for (&v.bursts) |*stream| for (stream) |*b| {
        if (b.length == 0) continue;
        if (b.age >= b.length) {
            b.length = 0;
            continue;
        }
        out += b.gain * m.both(shade(p.window, b.age / b.length, p.cycles) * tone(p.wave, b.phase, b.harmonics));
        b.phase = m.wrap(b.phase + b.step);
        b.step *= b.bend;
        b.age += 1;
    };
    return out;
}
