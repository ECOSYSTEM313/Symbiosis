//! The 3D function oscillator of GLIESE_710. A point travels along a path
//! through space once per cycle, and a field gives the sound at every place.
const std = @import("std");
const m = @import("math.zig");
const Space = @This();
const V = [3]f32;
pub const Field = enum { sines, product, ripple, torus, vortex, turbulence, lorenz, dipole, folded, chebyshev, lattice, chord, shells, gravity, vowel, metallic, tension, body };
pub const Path = enum { circle, spiral, lissajous, walk, orbit };
pub const Params = struct {
    field: Field = .sines,
    path: Path = .circle,
    radius: f32 = 1,
    depth: f32 = 1,
    warp: f32 = 0.25,
    rotation: f32 = 0,
    chaos: f32 = 0,
    morph: f32 = 0,
    density: f32 = 1,
    z_ratio: f32 = 1,
    fold: f32 = 0,
    drive: f32 = 1,
};
pub const Setup = struct {
    p: Params,
    cos: f32,
    sin: f32,
    /// Dense fields and hard shaping run faster than the sound card.
    over: usize,
    pub fn init(raw: Params) Setup {
        var p = raw;
        p.z_ratio = m.clamp(p.z_ratio, 0.25, 4);
        p.fold = m.clamp(p.fold, 0, 1);
        p.density = m.clamp(p.density, 0.25, 16);
        p.drive = m.clamp(p.drive, 0.25, 4);
        var over: usize = if (p.density > 8) 4 else if (p.density > 4) 2 else 1;
        if (p.fold > 0.5 or p.drive > 2) over = @max(over, 2);
        return .{ .p = p, .cos = @cos(p.rotation * m.tau), .sin = @sin(p.rotation * m.tau), .over = over };
    }
};

phase: f32 = 0,
place: V = @splat(0),
speed: V = .{ 0.1, 0.07, 0.13 },
seed: u32 = 12345,

pub fn restart(v: *Space) void {
    const seed = v.seed;
    v.* = .{ .seed = seed };
}
/// `morph` replaces the setting for this frame.
pub fn tick(v: *Space, s: *const Setup, hz: f32, morph: f32, rate: f32) f32 {
    var sum: f32 = 0;
    const over = m.fl(s.over);
    const step = m.clamp(hz, 1, rate * 0.49) / rate / over;
    for (0..s.over) |_| {
        v.phase += step;
        if (v.phase >= 1) v.phase -= 1;
        const at = folded(s, warped(s, v.walk(s, v.phase * m.tau, rate * over)));
        const now = @backingInt(s.p.field);
        const next: Field = @fromBackingInt(@intCast((@as(u8, now) + 1) % std.enums.values(Field).len));
        const x = if (morph <= 0) value(s, at, s.p.field, morph) else if (morph >= 1) value(s, at, next, morph) else m.lerp(value(s, at, s.p.field, morph), value(s, at, next, morph), morph);
        sum += m.tanh(x * s.p.drive);
    }
    return sum / over;
}
fn walk(v: *Space, s: *const Setup, t: f32, rate: f32) V {
    const p = &s.p;
    const r = p.radius;
    const d = p.depth;
    const at: V = switch (p.path) {
        .circle => .{ r * @cos(t), r * @sin(t), d * @sin(t * 0.5 * p.z_ratio) },
        .spiral => blk: {
            const ramp = 0.5 + 0.5 * @sin(t * 0.25);
            break :blk .{ r * ramp * @cos(t), r * ramp * @sin(t), d * (m.wrap(t * p.z_ratio / m.tau) - 0.5) };
        },
        .lissajous => .{ r * @cos(3 * t + m.pi * 0.5), r * @sin(2 * t), d * @sin(5 * p.z_ratio * t) },
        .walk => blk: {
            const limit = [3]f32{ @max(0.001, r), @max(0.001, r), @max(0.001, d) };
            for (&v.speed) |*x| x.* = (x.* + (0.05 + p.chaos * 0.5) * (m.fl(m.random(&v.seed) >> 16) / 32767.5 - 1)) * 0.995;
            for (&v.place, v.speed, limit) |*x, by, l| x.* = m.tanh((x.* + by / rate * 500) / l) * l;
            break :blk v.place;
        },
        .orbit => blk: {
            const orbit = r * (1 - 0.3 * p.chaos * @cos(t));
            break :blk .{ orbit * @cos(t), orbit * @sin(t), d * @sin(t * 2 * p.z_ratio) };
        },
    };
    var q = V{ s.cos * at[0] - s.sin * at[1], s.sin * at[0] + s.cos * at[1], at[2] };
    if (p.chaos > 0) {
        const c = p.chaos * 0.3;
        q[0] += c * @sin(q[1] * 3.7 + t);
        q[1] += c * @cos(q[2] * 2.9 + t);
        q[2] += c * @sin(q[0] * 4.1);
    }
    return q;
}
fn warped(s: *const Setup, at: V) V {
    const w = s.p.warp;
    var p = at;
    if (w <= 0) return p;
    p[0] += w * @sin(p[1] * 3 + p[2] * 1.5);
    p[1] += w * @cos(p[2] * 2 + p[0] * 1.2);
    p[2] += w * @sin(p[0] * 4 + p[1] * 0.8);
    return p;
}
fn folded(s: *const Setup, at: V) V {
    var p = at;
    if (s.p.fold > 0) for (&p) |*x| {
        x.* = m.lerp(x.*, m.fold(x.*), s.p.fold);
    };
    return p;
}
fn dist(a: V, b: V) f32 {
    return @sqrt((a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]) + (a[2] - b[2]) * (a[2] - b[2]));
}
fn bell(x: f32, centre: f32, width: f32) f32 {
    return @exp(-(x - centre) * (x - centre) / (2 * width * width + 1e-6));
}
fn value(s: *const Setup, at: V, field: Field, tension: f32) f32 {
    const x, const y, const z = at;
    const f = s.p.density;
    const a = s.p.radius;
    const b = s.p.depth;
    const origin: V = @splat(0);
    switch (field) {
        .sines => return @sin(x * 4 * f) + @cos(y * 3 * f) + @sin(z * 5 * f),
        .product => return @sin(x * y * 2 * f) + @cos(z * 3 * f),
        .ripple => {
            const r = dist(at, origin) + 1e-6;
            return @sin(r * 6 * f) / r;
        },
        .torus => {
            const dx = @sqrt(x * x + y * y) - 0.7;
            return @sin((@sqrt(dx * dx + z * z) - 0.3) * m.tau * 2 * f);
        },
        .vortex => return @sin((y - z) * 2 * f) + @cos((z - x) * 3 * f),
        .turbulence => return (m.wrap(@sin((x * 12.9 + y * 4.1) * f) * 43758.5453) + m.wrap(@sin((y * 7.8 + z * 9.3) * f) * 43758.5453) - 1) * 0.7,
        .lorenz => return @sin(dist(at, .{ 0, 0, 27 }) * 0.5 * f),
        .dipole => {
            const r2 = x * x + y * y + z * z + 0.1;
            const r = @sqrt(r2);
            const c = z / r;
            return (3 * c * c - 1) / (r2 * r) * @sqrt(f);
        },
        .folded => {
            var p = at;
            for (0..4) |_| for (&p) |*q| {
                q.* = @abs(q.*) - 0.7;
            };
            return @sin(p[0] * 5 * f) + @cos(p[1] * 5 * f) + @sin(p[2] * 5 * f);
        },
        .chebyshev => {
            const u = m.clamp(x * f, -1, 1);
            const v = m.clamp(y * f, -1, 1);
            const w = m.clamp(z * f, -1, 1);
            const t4 = 8 * u * u * u * u - 8 * u * u + 1;
            const t5 = 16 * v * v * v * v * v - 20 * v * v * v + 5 * v;
            const t6 = 32 * w * w * w * w * w * w - 48 * w * w * w * w + 18 * w * w - 1;
            return (t4 + t5 + t6) * 0.333;
        },
        .lattice => return @sin(x * f) + m.clamp(a, 0, 2) * 0.5 * @sin(2 * y * f + z) + m.clamp(b, 0, 2) * 0.25 * @sin(3 * z * f + x),
        // The third moves from major to minor.
        .chord => return (@sin(x * f) + m.clamp(a * 0.25, 0, 1) * @sin(y * (1.25 - tension * 0.05) * f) + m.clamp(b * 0.25, 0, 1) * @sin(z * 1.5 * f)) * 0.6,
        .shells => return @sin((dist(at, origin) + 1e-6) * @max(0.5, a + b * 2) * f),
        .gravity => return @sin(dist(at, origin) * f) + 0.6 * @sin(dist(at, .{ 0.7 * a, 0.2, -0.1 }) * 1.5 * f) + 0.4 * @sin(dist(at, .{ -0.4, 0.6 * b, 0.3 }) * 2 * f),
        .vowel => return bell(x, 0.2 + tension * 0.2, 0.3 + s.p.warp * 0.1) * @sin(x * 3 * f) + bell(y, -0.1 + tension * 0.2, 0.25) * @sin(y * 6 * f) + bell(z, 0.5 - tension * 0.2, 0.2) * @sin(z * 10 * f),
        .metallic => {
            const metal = m.clamp(s.p.chaos, 0, 1);
            return @sin(x * f) + 0.5 * @sin(y * m.lerp(2, 1.41421356, metal) * f) + 0.25 * @sin(z * m.lerp(3, 1.61803398, metal) * f);
        },
        .tension => return (@sin(x * f) + 0.5 * @sin(2 * y * f)) * (1 - tension) + @sin(x * y * z * 8 * f) * tension,
        .body => return @sin(x * f) + s.p.warp * 0.5 * @sin(x * f + 3 * @sin(y * f)) + s.p.chaos * 0.3 * @sin(8 * z * f + x * y * f),
    }
}
