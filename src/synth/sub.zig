//! Taproot: subharmonic synthesis, after the Mixtur-Trautonium that Oskar Sala
//! played. An organ builds a tone upwards, from the whole multiples of its
//! pitch. This builds downwards: beside the note itself stand up to four
//! others, each a whole part of it, a half, a third, a seventh. Together they
//! make chords that no other synthesizer has, and a formant filter gives them a
//! mouth.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Sub = @This();

pub const Wave = enum { saw, pulse, narrow, triangle };
pub const wave_names = [_][]const u8{ "Saw", "Pulse", "Narrow", "Triangle" };
/// Parts of the note, besides the note itself.
pub const roots = 4;
pub const most = 24;

pub const Params = struct {
    wave: Wave = .saw,
    /// The part of the note that each root sounds: 3 is a third of its pitch.
    divide: [roots]u8 = .{ 2, 3, 4, 5 },
    /// The note itself and then the roots, 0 to 1.
    level: [roots + 1]f32 = .{ 0.8, 0.6, 0, 0, 0 },
    formant: f32 = 1200,
    /// How loud the formant stands out, 0 to 1.
    peak: f32 = 0.3,
    /// The roots left and right in turn, 0 to 1.
    spread: f32 = 0.4,
};

phase: f32 = 0,
/// How many cycles of the note have passed. Each root counts through its own.
cycle: u64 = 0,
/// The formant filter, left and right.
low: Pair = @splat(0),
band: Pair = @splat(0),

pub fn restart(v: *Sub) void {
    v.phase = 0;
    v.cycle = 0;
}

fn blep(t: f32, dt: f32) f32 {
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
fn wave(kind: Wave, t: f32, dt: f32) f32 {
    switch (kind) {
        .saw => return 2 * t - 1 - blep(t, dt),
        .pulse, .narrow => {
            const width: f32 = if (kind == .pulse) 0.5 else 0.12;
            const s: f32 = if (t < width) 1 else -1;
            // Without what stands off centre.
            return s + blep(t, dt) - blep(m.wrap(t + 1 - width), dt) - (2 * width - 1);
        },
        .triangle => return 1 - 4 * @abs(t - 0.5),
    }
}

/// `open` moves the formant, in octaves.
pub fn tick(v: *Sub, p: *const Params, hz: f32, open: f32, rate: f32) Pair {
    const dt = m.clamp(hz / rate, 0, 0.45);
    var x: Pair = @splat(wave(p.wave, v.phase, dt) * p.level[0]);
    for (p.divide, p.level[1..], 0..) |n, level, k| {
        if (level <= 0) continue;
        const parts: f32 = @floatFromInt(n);
        // Locked to the note, so that the ratios are exact for ever.
        const t = (@as(f32, @floatFromInt(v.cycle % n)) + v.phase) / parts;
        const side: f32 = if (k & 1 == 0) -p.spread else p.spread;
        x += m.both(wave(p.wave, t, dt / parts) * level) * Pair{ 1 - @max(0, side), 1 + @min(0, side) };
    }
    v.phase += dt;
    if (v.phase >= 1) {
        v.phase -= 1;
        v.cycle += 1;
    }
    // A band-pass of which the middle is added to what goes in.
    const f = m.clamp(p.formant * m.octaves(open), 30, rate * 0.45);
    const g = @tan(m.pi * f / rate);
    const damp: f32 = 0.2;
    const a = 1 / (1 + g * (g + damp));
    const high = (x - m.both(g + damp) * v.band - v.low) * m.both(a);
    const band = m.both(g) * high + v.band;
    const low = m.both(g) * band + v.low;
    v.band = band + m.both(g) * high;
    v.low = low + m.both(g) * band;
    return (x + band * m.both(p.peak * 0.8)) * m.both(0.32);
}
