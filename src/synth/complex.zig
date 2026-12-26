//! Lyrebird: a complex oscillator, after the Buchla 259 and those that followed
//! it. Where other synthesizers begin with a bright wave and take from it, this
//! begins with a plain one and adds. A second oscillator, the modulator, moves
//! the pitch, the loudness and the folding of the first, and the first goes
//! through a wave folder.
const std = @import("std");
const m = @import("math.zig");
const fold = @import("fold.zig");
const Pair = m.Pair;
const Complex = @This();

pub const Mode = enum { tracks, free };
pub const Wave = enum { sine, triangle, saw, square };
pub const Sync = enum { off, hard, soft };

pub const Params = struct {
    /// Whether the modulator goes with the keys, at `ratio` half steps from the
    /// note, or runs by itself at `rate` cycles per second.
    mode: Mode = .tracks,
    ratio: f32 = 12,
    rate: f32 = 4,
    wave: Wave = .sine,
    /// Through zero, so that the pitch stays. 0 to 1.
    fm: f32 = 0,
    /// The modulator takes from the loudness, 0 to 1.
    am: f32 = 0,
    /// The modulator folds more and less, 0 to 1.
    stir: f32 = 0,
    /// The wave before the folder, from sine over triangle and saw to square.
    shape: f32 = 0,
    model: fold.Model = .parallel,
    /// How far into the folder, 0 to 1.
    fold: f32 = 0.3,
    /// Off centre, -1 to 1.
    symmetry: f32 = 0,
    sync: Sync = .off,
    /// The modulator itself in what comes out, 0 to 1.
    blend: f32 = 0,
};

phase: f32 = 0,
mod: f32 = 0,
/// Which way the first oscillator runs, which soft sync turns around.
way: f32 = 1,
folder: fold.Folder = .{},
/// What the decimator and the blocker of standing voltage keep.
before: f32 = 0,
in: f32 = 0,
out: f32 = 0,

pub fn restart(v: *Complex) void {
    v.phase = 0;
    v.mod = 0;
    v.way = 1;
}

/// The step that a jump of 2 leaves behind, smoothed over two samples.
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
    return switch (kind) {
        .sine => @sin(m.tau * t),
        .triangle => 1 - 4 * @abs(m.wrap(t + 0.25) - 0.5),
        .saw => saw(t, dt),
        .square => square(t, dt),
    };
}
fn saw(t: f32, dt: f32) f32 {
    const s = m.wrap(t + 0.5);
    return 2 * s - 1 - blep(s, dt);
}
fn square(t: f32, dt: f32) f32 {
    const s: f32 = if (t < 0.5) 1 else -1;
    return s + blep(t, dt) - blep(m.wrap(t + 0.5), dt);
}

/// `timbre` is added to the folding, from a cable.
pub fn tick(v: *Complex, p: *const Params, hz: f32, timbre: f32, rate: f32) Pair {
    // Twice as often as it is heard, and then half of that is taken away.
    const fast = rate * 2;
    var two: [2]f32 = undefined;
    var spare: f32 = 0;
    const slow = if (p.mode == .tracks) hz * m.semitones(p.ratio) else p.rate;
    const dm = m.clamp(slow / fast, 0, 0.45);
    for (&two) |*y| {
        const second = wave(p.wave, v.mod, dm);
        spare = second;
        const dt = m.clamp(hz * (1 + p.fm * 6 * second) / fast, -0.45, 0.45) * v.way;
        const size = @max(@abs(dt), 1e-5);
        // Sine, triangle, saw, square, and every step between two of them.
        const at = m.clamp(p.shape, 0, 1) * 3;
        const k: u2 = @intFromFloat(@min(2, @floor(at)));
        const t = at - @as(f32, @floatFromInt(k));
        var first = wave(@fromBackingInt(@as(u2, k)), v.phase, size);
        if (t > 0) first = m.lerp(first, wave(@fromBackingInt(@as(u2, k) + 1), v.phase, size), t);
        const amount = m.clamp(p.fold + timbre + p.stir * second * 0.5, 0, 1);
        var x = v.folder.tick(p.model, first, amount, p.symmetry);
        x *= 1 - p.am * (0.5 - 0.5 * second);
        y.* = x;
        v.phase = m.wrap(v.phase + dt);
        v.mod += dm;
        if (v.mod >= 1) {
            v.mod -= 1;
            switch (p.sync) {
                .off => {},
                .hard => v.phase = if (dm > 0) v.mod / dm * dt else 0,
                .soft => v.way = -v.way,
            }
        }
    }
    if (p.sync != .soft) v.way = 1;
    const low = 0.25 * v.before + 0.5 * two[0] + 0.25 * two[1];
    v.before = two[1];
    // A folded wave that leans stands off centre.
    v.out = low - v.in + (1 - m.tau * 8 / rate) * v.out;
    v.in = low;
    const all = v.out * (1 - p.blend) + spare * p.blend;
    return m.both(m.clamp(all, -1.5, 1.5) * 0.8);
}
