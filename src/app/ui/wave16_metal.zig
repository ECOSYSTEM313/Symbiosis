//! Static highlights belong to the housing. The index, light pipe and its
//! reflection move with the shaft. All dimensions outside of Face are points.
const std = @import("std");
const Screen = @import("../screen.zig");
const scale = Screen.scale;
const pi = std.math.pi;
const ice = 0x58eaff;
const cool = 0xd6f9ff;
const black = 0x030407;

fn n(i: anytype) f32 {
    return @floatFromInt(i);
}
fn smooth(a: f32, b: f32, t: f32) f32 {
    const x = std.math.clamp((t - a) / (b - a), 0, 1);
    return x * x * (3 - 2 * x);
}
fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
fn stripe(x: f32) f32 {
    return 1 / (1 + x * x);
}
fn tint(a: u32, b: u32, t: f32) u32 {
    return Screen.mix(a, b, @intFromFloat(255 * std.math.clamp(t, 0, 1)), 255);
}

// A brushed face with a chamfered lip and fluted skirt. Reflection bands
// are computed once per diameter and uploaded through the glyph mask cache.
const Face = struct {
    const side = 2 * scale * 32;
    radius: i32 = 0,
    pixels: [side * side]u8 = undefined,

    fn bake(face: *Face, r: i32) void {
        face.radius = r;
        const radius = n(r * scale);
        const d: usize = @intCast(r * 2 * scale);
        for (0..d) |j| for (0..d) |i| {
            const x = (n(i) + 0.5 - radius) / radius;
            const y = (n(j) + 0.5 - radius) / radius;
            const radial = @sqrt(x * x + y * y);
            const angle = std.math.atan2(y, x);
            const edge = radial + 0.036 * y;
            // Reflection from the overhead strip light and a narrower side light.
            const l = @cos(angle + 2.13);
            const key = stripe(7 * @sin(angle + 2.21));
            const band = stripe(4 * @sin(angle - 0.71));
            const fill = stripe(13 * @sin(angle + 0.13));
            const sheen = key * 0.8 + band * 0.42 + fill * 0.32;
            const specular = 0.58 + 0.36 * l;
            const groove = 0.5 + 0.5 * @cos(edge * radius * 2.9);
            const teeth = 0.5 + 0.5 * @cos(angle * 46);
            var v: f32 = 12 + sheen * 42 + groove * 4 + 9 * (1 - edge) + 11 * l;
            v = lerp(v, 4 + sheen * 22, smooth(0.53, 0.55, edge));
            v = lerp(v, 18 + sheen * 76 + 20 * specular + groove * 5, smooth(0.562, 0.59, edge));
            v = lerp(v, 70 + specular * 85 + sheen * 88, smooth(0.615, 0.65, edge));
            v = lerp(v, 7 + sheen * 100 + specular * 20, smooth(0.65, 0.69, edge));
            v = lerp(v, 5 + teeth * (15 + 55 * sheen) + 17 * specular, smooth(0.70, 0.72, edge));
            v = lerp(v, 1, smooth(0.77, 0.80, radial));
            v = lerp(v, 12 + 27 * (1 - specular), smooth(0.93, 0.965, radial));
            v = lerp(v, 0, smooth(0.972, 1, radial));
            face.pixels[j * d + i] = @intFromFloat(std.math.clamp(v, 0, 255));
        };
    }
};

pub const Cache = struct {
    faces: [4]Face = @splat(.{}),
    slot: usize = 0,
    fn get(cache: *Cache, r: i32) *const Face {
        for (&cache.faces) |*face| if (face.radius == r) return face;
        const face = &cache.faces[cache.slot];
        cache.slot = (cache.slot + 1) % cache.faces.len;
        face.bake(r);
        return face;
    }
};

fn segment(g: *Screen, x: f32, y: f32, dx: f32, dy: f32, r0: f32, r1: f32, thick: f32, c: u32, a: f32) void {
    g.stroke(x + dx * r0, y + dy * r0, x + dx * r1, y + dy * r1, thick * scale, c, a, true);
}

pub fn dial(cache: *Cache, g: *Screen, cx: i32, cy: i32, radius: i32, origin: f32, value: f32, hue: u32, hot: bool) void {
    const r = n(radius * scale);
    const x = n(cx * scale);
    const y = n(cy * scale);
    const d: usize = @intCast(2 * radius * scale);
    g.disc(x + 2, y + 5, r + 3, black, 0.45);
    g.disc(x, y + 2, r + 2, black, 0.85);
    g.disc(x, y, r + 0.5, 0x030407, 1);
    g.detail(cx - radius, cy - radius, d, cache.get(radius).pixels[0 .. d * d], 0xe2edff, @intCast(radius));
    const light = if (hot) cool else tint(ice, hue, 0.085);
    const zero: f32 = 0.75 * pi;
    const sweep: f32 = 1.5 * pi;
    const small = radius < 17;
    const arc = r * 0.875;
    const t = std.math.clamp(value, 0, 1);
    const lo = @min(t, origin);
    const hi = @max(t, origin);
    const angle = zero + t * sweep;
    const co = @cos(angle);
    const sn = @sin(angle);
    const width: f32 = if (small) 1.05 else 1.55;
    var ax = x + arc * @cos(zero);
    var ay = y + arc * @sin(zero);
    for (1..61) |i| {
        const u = n(i) / 60;
        const theta = zero + sweep * u;
        const dx = @cos(theta);
        const dy = @sin(theta);
        const bx = x + arc * dx;
        const by = y + arc * dy;
        const lit = u > lo and u <= hi + 0.006;
        if (lit) g.stroke(ax, ay, bx, by, width * scale * 3, ice, 0.105, true);
        g.stroke(ax, ay, bx, by, width * scale, if (lit) light else 0x214251, 1, true);
        if (!small and i % 3 == 0) {
            const strong = i % 15 == 0;
            segment(g, x, y, dx, dy, r + 2, r + @as(f32, if (strong) 6 else 3.5), if (strong) 1.15 else 0.8, if (strong) 0xb7c5d3 else 0x76828d, 0.95);
        }
        ax = bx;
        ay = by;
    }
    if (!small) segment(g, x, y, @cos(zero), @sin(zero), r + 2, r + 6, 1.15, 0xb7c5d3, 0.95);
    segment(g, x, y, co, sn, r * 0.28, r * 0.67, width + 1.5, black, 0.95);
    segment(g, x, y, co, sn, r * 0.28, r * 0.67, width + 0.2, light, 1);
    g.glow(x + co * arc, y + sn * arc, r * 0.39, ice, 0.66);
    g.disc(x + co * arc, y + sn * arc, width * scale * 1.25, cool, 1);
    g.glow(x, y + 0.89 * r, r * 0.30, hue, 0.48);
    g.stroke(x - r * 0.105, y + r * 0.87, x + r * 0.105, y + r * 0.87, 2.1 * scale, hue, 1, true);
}

pub fn screw(g: *Screen, x: i32, y: i32) void {
    const cx = n(x * scale);
    const cy = n(y * scale);
    g.disc(cx, cy + 1, 9, 0x737880, 0.72);
    g.disc(cx, cy, 9, black, 1);
    g.disc(cx, cy, 7, 0x3b3d43, 1);
    g.disc(cx - 0.4, cy - 1, 5, 0x636a72, 1);
    g.disc(cx, cy, 3.7, black, 1);
    g.stroke(cx - 3, cy - 3, cx + 3, cy + 3, 2, black, 1, true);
}

pub fn brushed(g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    // Tile brushed grain in both renderers. Keep it stationary while playing.
    const side = 128;
    const tile = comptime blk: {
        @setEvalBranchQuota(40000);
        var b: [side * side]u8 = undefined;
        var seed: u32 = 317;
        for (0..side) |j| {
            seed = seed *% 1664525 +% 1013904223;
            const grain = (seed >> 28) / 3;
            for (0..side) |i| {
                seed = seed *% 1664525 +% 1013904223;
                b[j * side + i] = @intCast(grain + (seed >> 30));
            }
        }
        break :blk b;
    };
    const win = g.window;
    defer g.window = win;
    if (!g.intersect(x, y, w, h)) return;
    var top = y;
    while (top < y + h) : (top += side / scale) {
        var left = x;
        while (left < x + w) : (left += side / scale) g.detail(left, top, side, &tile, 0xc3cfde, 100);
    }
}

pub fn plate(g: *Screen, x: i32, y: i32, w: i32, h: i32, hue: u32) void {
    g.rect(x - 1, y - 1, w + 2, h + 4, 0x020203);
    g.rect(x, y, w, h, 0x3c414a);
    const bands = 32;
    for (0..bands) |j| {
        const t = n(j) / (bands - 1);
        const a = @divTrunc(h * @as(i32, @intCast(j)), bands);
        const b = @divTrunc(h * @as(i32, @intCast(j + 1)), bands);
        g.rect(x + 1, y + a, w - 2, b - a, tint(0x111317, 0x383d45, 0.96 - 0.83 * t - 0.34 * @sin(pi * t)));
    }
    brushed(g, x + 1, y + 1, w - 2, h - 2);
    g.rect(x + 1, y, w - 2, 1, 0x717884);
    g.rect(x + 1, y + 1, w - 2, 1, 0x4d5158);
    g.rect(x + 1, y + h - 2, w - 2, 1, 0x0a0b10);
    g.rect(x + 1, y + h - 1, w - 2, 1, 0x30333a);
    g.rect(x + 2, y + 1, @min(58, @divTrunc(w, 3)), 2, hue);
}

pub fn bezel(g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    g.rect(x - 2, y - 2, w + 4, h + 5, 0x626874);
    g.rect(x - 2, y - 2, w + 4, h + 4, 0x080a0c);
    g.rect(x - 1, y - 1, w + 2, h + 2, 0x020305);
    g.rect(x + w, y, 1, h, 0x3e424b);
}
pub fn button(g: *Screen, x: i32, y: i32, w: i32, h: i32, hue: u32, on: bool) void {
    const cold = if (on) tint(0x090b10, hue, 0.20) else 0x1b1e23;
    const warm = if (on) tint(0x181a20, hue, 0.27) else 0x393e46;
    g.rect(x - 1, y, w + 2, h + 2, black);
    g.rect(x, y, w, h, if (on) hue else 0x0b0c10);
    for (0..8) |i| {
        const y0 = @divTrunc(@as(i32, @intCast(i)) * (h - 3), 8);
        const y1 = @divTrunc(@as(i32, @intCast(i + 1)) * (h - 3), 8);
        g.rect(x + 1, y + 1 + y0, w - 2, y1 - y0, tint(warm, cold, n(i) / 7));
    }
    g.rect(x + 1, y, w - 2, 1, if (on) hue else 0x727881);
    g.rect(x + 1, y + h - 2, w - 2, 1, if (on) tint(black, hue, 0.6) else 0x3e4248);
    if (on) g.rect(x + @divTrunc(w, 3), y + h - 3, @divTrunc(w, 3), 2, hue);
}
