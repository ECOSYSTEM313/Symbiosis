//! Twenty-four kinds of knobs, drawn with what the screen can do on both of its ways. Places are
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
    chicken,
    knurl,
    dome,
    cup,
    disc,
    halo,
    hex,
    dial,
    screw,
    jewel,
    tophat,
    segment,
    neon,
    signal,

    pub const names = [_][]const u8{ "Bakelite", "Fluted", "Skirt", "Soft Cap", "Pointer", "Arc", "Lamp Ring", "Ivory", "Notch", "Bubble", "Chicken Head", "Knurled", "Dome", "Cup", "Disc", "Halo", "Hex Nut", "Dial", "Screw", "Jewel", "Top Hat", "Segments", "Neon Ring", "Signal" };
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
        .chicken => {
            // A long beak and a round back, as on test gear.
            g.disc(cx, cy + 3, r * 0.60, 0x050505, 0.5);
            g.disc(cx - dx * r * 0.18, cy - dy * r * 0.18, r * 0.52, p.body, 1);
            ray.draw(0, r * 0.62, if (small) 12 else 17, p.body);
            ray.draw(r * 0.40, r * 1.04, if (small) 6 else 8, p.body);
            ray.draw(r * 0.10, r * 0.98, if (small) 2 else 2.6, p.mark);
        },
        .knurl => {
            // Machined metal with a rim of fine teeth that turn with it.
            g.disc(cx, cy + 2, r + 1, 0x060708, 0.45);
            g.disc(cx, cy, r * 0.96, 0x70787f, 1);
            for (0..24) |k| {
                const a = turned(value) + @as(f32, @floatFromInt(k)) * (std.math.tau / 24.0);
                g.line(cx + @sin(a) * r * 0.76, cy - @cos(a) * r * 0.76, cx + @sin(a) * r * 0.96, cy - @cos(a) * r * 0.96, 1.5, 0x2c3136);
            }
            g.disc(cx, cy, r * 0.74, 0xaab3ba, 1);
            g.disc(cx - r * 0.12, cy - r * 0.16, r * 0.42, 0xd6dde2, 0.7);
            ray.draw(r * 0.20, r * 0.72, if (small) 3 else 4, accent);
        },
        .dome => {
            // A glossy half ball with its light above.
            g.disc(cx, cy + 4, r * 0.94, 0x000000, 0.45);
            g.disc(cx, cy, r * 0.90, Screen.mix(p.body, 0x000000, 1, 3), 1);
            g.disc(cx, cy - 1, r * 0.76, p.body, 1);
            g.disc(cx - r * 0.20, cy - r * 0.28, r * 0.30, 0xffffff, 0.16);
            g.disc(cx - r * 0.26, cy - r * 0.34, r * 0.10, 0xffffff, 0.55);
            g.disc(cx + dx * r * 0.60, cy + dy * r * 0.60, if (small) 2.8 else 4, accent, 1);
        },
        .cup => {
            // Sunk in, with a ring of the color of what it does.
            g.disc(cx, cy, r, accent, 1);
            g.disc(cx, cy, r - 2.5, p.body, 1);
            g.disc(cx, cy + 2, r * 0.66, Screen.mix(p.body, 0x000000, 1, 2), 1);
            g.disc(cx, cy + 3, r * 0.54, p.cap, 1);
            ray.draw(r * 0.18, r * 0.82, if (small) 2.6 else 3.4, p.mark);
        },
        .disc => {
            // Flat and light in its own color, with a black line.
            g.disc(cx, cy, r * 0.90, Screen.mix(accent, 0xffffff, 2, 8), 1);
            ray.draw(0, r * 0.90, if (small) 3.4 else 4.6, 0x08090c);
        },
        .halo => {
            // A dark middle in a ring that shines as far as it is turned.
            g.disc(cx, cy, r * 1.08, accent, 0.10);
            g.knob(x, y, small, from, value, p.line, accent);
            g.disc(cx, cy, r * 0.62, accent, 0.18);
            g.disc(cx, cy, r * 0.54, p.core, 1);
            g.disc(cx + dx * r * 0.34, cy + dy * r * 0.34, if (small) 2.4 else 3.2, accent, 1);
        },
        .hex => {
            // A nut with six corners.
            g.disc(cx, cy + 2, r * 0.90, 0x07080a, 0.45);
            for (0..6) |k| {
                const a = turned(value) + @as(f32, @floatFromInt(k)) * (std.math.tau / 6.0);
                const b = a + std.math.tau / 6.0;
                g.line(cx + @sin(a) * r * 0.80, cy - @cos(a) * r * 0.80, cx + @sin(b) * r * 0.80, cy - @cos(b) * r * 0.80, if (small) 5 else 7, p.cap);
            }
            g.disc(cx, cy, r * 0.70, p.cap, 1);
            g.disc(cx, cy, r * 0.44, p.body, 1);
            ray.draw(r * 0.20, r * 0.88, if (small) 2.6 else 3.4, accent);
        },
        .dial => {
            // A scale that turns below a mark that stands.
            g.disc(cx, cy, r, p.body, 1);
            g.disc(cx, cy, r * 0.90, 0xeee7d3, 1);
            for (0..16) |k| {
                const a = @as(f32, @floatFromInt(k)) * (std.math.tau / 16.0) - turned(value);
                const long: f32 = if (k % 4 == 0) 0.60 else 0.72;
                g.line(cx + @sin(a) * r * long, cy - @cos(a) * r * long, cx + @sin(a) * r * 0.86, cy - @cos(a) * r * 0.86, if (k == 0) 2.5 else 1.2, if (k == 0) 0xb02a1c else 0x2a241c);
            }
            g.disc(cx, cy, r * 0.44, p.cap, 1);
            g.line(cx, cy - r * 1.06, cx, cy - r * 0.62, if (small) 2 else 2.6, accent);
        },
        .screw => {
            // The head of a screw, for what is set once.
            g.disc(cx, cy + 2, r * 0.74, 0x08090a, 0.4);
            g.disc(cx, cy, r * 0.70, 0x8d949b, 1);
            g.disc(cx - r * 0.10, cy - r * 0.12, r * 0.44, 0xc0c7cd, 0.8);
            ray.draw(r * -0.62, r * 0.62, if (small) 4 else 5.5, 0x24282d);
            g.disc(cx + dx * r * 0.90, cy + dy * r * 0.90, if (small) 2.4 else 3.2, accent, 1);
        },
        .jewel => {
            // A cut stone in a metal setting.
            g.disc(cx, cy + 2, r * 0.96, 0x050506, 0.45);
            g.disc(cx, cy, r * 0.92, 0xb9c0c7, 1);
            g.disc(cx, cy, r * 0.74, Screen.mix(accent, 0x000000, 2, 5), 1);
            g.disc(cx, cy, r * 0.54, accent, 1);
            g.disc(cx - r * 0.16, cy - r * 0.18, r * 0.20, 0xffffff, 0.55);
            ray.draw(r * 0.50, r * 0.94, if (small) 3 else 4, 0x101214);
        },
        .tophat => {
            // A low wide brim with marks, and a tall crown.
            g.disc(cx, cy + 3, r + 2, 0x040405, 0.5);
            g.disc(cx, cy, r, p.cap, 1);
            ray.draw(r * 0.66, r * 0.96, if (small) 2.6 else 3.4, p.mark);
            g.disc(cx, cy - 1, r * 0.62, p.body, 1);
            g.disc(cx, cy - 4, r * 0.50, Screen.mix(p.body, 0xffffff, 1, 6), 1);
            g.disc(cx, cy - 4, if (small) 2.5 else 3.5, accent, 1);
        },
        .segment => {
            // Short blocks around, lit up to where it stands.
            const all = 11;
            for (0..all) |k| {
                const at = @as(f32, @floatFromInt(k)) / (all - 1);
                const near = 0.5 / @as(f32, all - 1);
                const lit = at >= @min(from, value) - near and at <= @max(from, value) + near;
                const sx = @sin(turned(at));
                const sy = -@cos(turned(at));
                g.line(cx + sx * r * 0.70, cy + sy * r * 0.70, cx + sx * r, cy + sy * r, if (small) 3.4 else 4.6, if (lit) accent else p.line);
            }
            g.disc(cx, cy, r * 0.48, p.body, 1);
            ray.draw(r * 0.08, r * 0.42, if (small) 2 else 2.6, p.mark);
        },
        .neon => {
            // A matte cap standing in a dark well, and a tube of light around it as far as
            // it is turned.
            const ring = r * 1.18;
            const thick: f32 = if (small) 3.6 else 4.6;
            g.disc(cx, cy + 1, ring + 4, 0x000000, 0.22);
            g.disc(cx, cy, ring + 3, Screen.mix(p.core, 0x000000, 1, 3), 1);
            arc(g, cx, cy, ring, 0, 1, thick, p.line, 1);
            const lo = @min(from, value);
            const hi = @max(from, value);
            if (hi - lo > 0.005) {
                // Wide and faint first, so the light bleeds into the well.
                arc(g, cx, cy, ring, lo, hi, thick * 3.4, accent, 0.10);
                arc(g, cx, cy, ring, lo, hi, thick * 2.1, accent, 0.26);
                arc(g, cx, cy, ring, lo, hi, thick, accent, 1);
                arc(g, cx, cy, ring, lo, hi, thick * 0.34, Screen.mix(accent, 0xffffff, 3, 5), 1);
                for ([_]f32{ lo, hi }) |end| {
                    g.disc(cx + @sin(turned(end)) * ring, cy - @cos(turned(end)) * ring, thick * 0.5, accent, 1);
                }
            }
            // The cap throws its shadow down, and the light from above lies on its top.
            g.disc(cx, cy + 5, r * 0.90, 0x000000, 0.30);
            g.disc(cx, cy + 3, r * 0.86, 0x000000, 0.40);
            g.disc(cx, cy, r * 0.86, Screen.mix(p.cap, 0xffffff, 1, 5), 1);
            g.disc(cx, cy + 1, r * 0.84, Screen.mix(p.cap, 0x000000, 1, 3), 1);
            g.disc(cx, cy, r * 0.74, p.cap, 1);
            g.disc(cx, cy - r * 0.18, r * 0.48, 0xffffff, 0.05);
            ray.draw(r * 0.36, r * 0.68, if (small) 2.6 else 3.4, p.mark);
        },
        .signal => {
            // The pointer knob of a field set: a fluted bakelite skirt over an engraved
            // scale, with a beak that reaches the marks.
            for (0..11) |i| {
                const a = turned(@as(f32, @floatFromInt(i)) / 10);
                const long: f32 = if (i % 5 == 0) r * 0.30 else r * 0.18;
                g.line(cx + @sin(a) * (r + 2), cy - @cos(a) * (r + 2), cx + @sin(a) * (r + 2 + long), cy - @cos(a) * (r + 2 + long), 1.8, p.muted);
            }
            g.disc(cx + 1, cy + 3, r * 0.94, 0x000000, 0.5);
            g.disc(cx, cy, r * 0.90, p.body, 1);
            for (0..16) |i| {
                const a = @as(f32, @floatFromInt(i)) * (std.math.tau / 16.0);
                g.disc(cx + @sin(a) * r * 0.88, cy - @cos(a) * r * 0.88, r * 0.09, p.body, 1);
            }
            g.disc(cx, cy, r * 0.68, Screen.mix(p.body, 0xffffff, 1, 7), 1);
            g.disc(cx, cy - 1, r * 0.60, p.body, 1);
            const beak = Screen.mix(p.body, 0xffffff, 1, 12);
            ray.draw(r * -0.40, r * 0.50, r * 0.42, beak);
            ray.draw(r * 0.35, r * 0.94, r * 0.22, beak);
            ray.draw(r * 0.18, r * 0.90, if (small) 2.4 else 3.2, p.mark);
            g.disc(cx, cy, r * 0.17, 0xc3c5bc, 1);
            g.disc(cx - 1, cy - 1, r * 0.08, 0xeef0e8, 1);
        },
    }
}
/// A part of the ring, from one value to another. Butt ends, so that what shines through
/// does not add up where two pieces meet.
fn arc(g: *Screen, cx: f32, cy: f32, r: f32, from: f32, to: f32, thick: f32, color: u32, alpha: f32) void {
    const pieces: usize = @max(1, @as(usize, @intFromFloat(@ceil((to - from) * 22))));
    const step = (to - from) / @as(f32, @floatFromInt(pieces));
    for (0..pieces) |i| {
        const a = turned(from + step * @as(f32, @floatFromInt(i)));
        const b = turned(from + step * @as(f32, @floatFromInt(i + 1)));
        g.stroke(cx + @sin(a) * r, cy - @cos(a) * r, cx + @sin(b) * r, cy - @cos(b) * r, thick, color, alpha, false);
    }
}
