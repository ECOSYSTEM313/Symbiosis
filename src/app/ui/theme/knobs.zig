//! Ten kinds of knobs, drawn with what the screen can do on both of its ways. Places are
//! in points, and round shapes in device pixels, two of which are a point.
const std = @import("std");
const Screen = @import("../../screen.zig");
const Palette = @import("kit.zig").Palette;

pub const Knob = enum {
    bakelite,
    fluted,
    skirt,
    soft,
    pointer,
    arc,
    ring,
    ivory,
    notch,
    bubble,

    pub const names = [_][]const u8{ "Bakelite", "Fluted", "Skirt", "Soft Cap", "Pointer", "Arc", "Lamp Ring", "Ivory", "Notch", "Bubble" };
};

/// From lower left over the top to lower right, in radians.
fn turned(value: f32) f32 {
    return (std.math.clamp(value, 0, 1) * 270 - 135) * (std.math.pi / 180.0);
}

pub fn draw(g: *Screen, what: Knob, p: *const Palette, x: i32, y: i32, small: bool, from: f32, value: f32, accent: u32) void {
    const cx: f32 = @floatFromInt(x * 2);
    const cy: f32 = @floatFromInt(y * 2);
    const r: f32 = if (small) 19 else 28;
    const dx = @sin(turned(value));
    const dy = -@cos(turned(value));
    const Ray = struct {
        g: *Screen,
        x: f32,
        y: f32,
        dx: f32,
        dy: f32,
        fn draw(l: @This(), a: f32, b: f32, thick: f32, color: u32) void {
            l.g.line(l.x + l.dx * a, l.y + l.dy * a, l.x + l.dx * b, l.y + l.dy * b, thick, color);
        }
    };
    const ray = Ray{ .g = g, .x = cx, .y = cy, .dx = dx, .dy = dy };
    switch (what) {
        .bakelite => {
            // A fluted skirt, a brass collar and an ivory line.
            g.disc(cx, cy + 3, r + 3, 0x080706, 0.5);
            g.disc(cx, cy, r + 1, p.body, 1);
            for (0..8) |k| {
                const a = @as(f32, @floatFromInt(k)) * (std.math.tau / 8.0);
                g.disc(cx + @sin(a) * (r - 1.5), cy - @cos(a) * (r - 1.5), 2.5, Screen.mix(p.body, 0x000000, 1, 2), 0.85);
            }
            g.disc(cx, cy, r * 0.78, Screen.mix(p.cap, p.trim, 1, 6), 1);
            g.disc(cx, cy - 1, r * 0.64, p.cap, 1);
            ray.draw(r * 0.16, r * 0.92, if (small) 2.5 else 3.2, p.mark);
            g.disc(cx, cy, if (small) 3 else 4, p.trim, 1);
        },
        .fluted => {
            // Turned aluminium with ticks around it.
            g.disc(cx, cy + 2, r + 3, 0x090b0d, 0.45);
            for (0..11) |k| {
                const a = turned(@as(f32, @floatFromInt(k)) / 10);
                g.line(cx + @sin(a) * (r + 1), cy - @cos(a) * (r + 1), cx + @sin(a) * (r + 4), cy - @cos(a) * (r + 4), 1.5, if (k == 5) accent else p.muted);
            }
            g.disc(cx, cy, r, p.body, 1);
            g.disc(cx, cy - 1, r * 0.72, p.cap, 1);
            g.disc(cx, cy - 2, r * 0.56, Screen.mix(p.cap, 0xffffff, 1, 4), 1);
            ray.draw(r * 0.12, r * 0.96, if (small) 2.5 else 3.2, accent);
        },
        .skirt => {
            // A wide black skirt below a silver top.
            g.disc(cx, cy + 3, r + 4, 0x060708, 0.55);
            g.disc(cx, cy, r + 2, 0x101215, 1);
            g.disc(cx, cy, r * 0.84, 0x1f2329, 1);
            g.disc(cx, cy - 1, r * 0.62, 0xd8dfe5, 1);
            g.disc(cx, cy - 1, r * 0.54, 0xb6c0c9, 1);
            g.knob(x, y, small, from, value, Screen.mix(0x101215, 0xffffff, 1, 6), accent);
            ray.draw(r * 0.58, r * 1.04, if (small) 3 else 3.8, 0xffffff);
        },
        .soft => {
            // A matte cap in the color of what it does, in a ring of light.
            g.knob(x, y, small, from, value, p.line, accent);
            g.disc(cx, cy + 2, r * 0.78, 0x06080c, 0.45);
            g.disc(cx, cy, r * 0.72, p.body, 1);
            g.disc(cx, cy - 1, r * 0.54, Screen.mix(p.cap, accent, 1, 3), 1);
            ray.draw(r * 0.10, r * 0.70, if (small) 2.2 else 2.8, p.mark);
        },
        .pointer => {
            // A tapered pointer, as on a guitar amp.
            g.disc(cx, cy + 2, r * 0.78, 0x070605, 0.5);
            g.disc(cx, cy, r * 0.66, p.body, 1);
            ray.draw(r * -0.55, r * 1.02, if (small) 7 else 9.5, p.cap);
            ray.draw(r * -0.45, r * 0.98, if (small) 2.2 else 3, p.mark);
            g.disc(cx, cy, if (small) 4 else 5.5, p.trim, 1);
        },
        .arc => {
            g.disc(cx, cy, r * 0.68, p.core, 1);
            g.knob(x, y, small, from, value, p.line, accent);
            ray.draw(r * 0.22, r * 0.64, if (small) 2 else 2.6, accent);
        },
        .ring => {
            // Lamps around an endless encoder.
            const all = 13;
            const lo = @min(from, value);
            const hi = @max(from, value);
            for (0..all) |k| {
                const at = @as(f32, @floatFromInt(k)) / (all - 1);
                const near = 0.5 / @as(f32, all - 1);
                const lit = at >= lo - near and at <= hi + near;
                g.disc(cx + @sin(turned(at)) * r, cy - @cos(turned(at)) * r, if (small) 2 else 2.6, if (lit) accent else p.line, 1);
            }
            g.disc(cx, cy + 1, r * 0.72, 0x06080c, 0.4);
            g.disc(cx, cy, r * 0.68, p.body, 1);
            g.disc(cx, cy - 1, r * 0.56, p.cap, 1);
            g.disc(cx + dx * r * 0.36, cy + dy * r * 0.36, if (small) 2.4 else 3.2, p.mark, 1);
        },
        .ivory => {
            // Like the key of an old piano, in a thin gold ring.
            g.disc(cx, cy + 2, r * 0.98, 0x0a0806, 0.4);
            g.disc(cx, cy, r * 0.94, 0xb08d4c, 1);
            g.disc(cx, cy, r * 0.84, 0xe6d9ba, 1);
            g.disc(cx, cy - 1, r * 0.72, 0xfbf5e6, 1);
            ray.draw(r * 0.30, r * 0.80, if (small) 2.4 else 3, 0x33281c);
            g.disc(cx + dx * r * 0.80, cy + dy * r * 0.80, if (small) 2 else 2.8, accent, 1);
        },
        .notch => {
            // One flat disc, and the light goes through a slot.
            g.disc(cx, cy, r * 0.92, p.line, 1);
            g.disc(cx, cy, r * 0.84, p.body, 1);
            ray.draw(r * 0.34, r * 0.74, if (small) 4 else 5.5, accent);
        },
        .bubble => {
            // A soft ball in the color of what it does, with one bright spot.
            g.knob(x, y, small, from, value, p.line, accent);
            g.disc(cx, cy + 1, r * 0.60, 0x101018, 0.25);
            g.disc(cx, cy, r * 0.58, Screen.mix(accent, 0xffffff, 2, 5), 1);
            g.disc(cx - r * 0.16, cy - r * 0.20, r * 0.14, 0xffffff, 0.65);
            g.disc(cx + dx * r * 0.36, cy + dy * r * 0.36, if (small) 2.6 else 3.6, p.mark, 1);
        },
    }
}
