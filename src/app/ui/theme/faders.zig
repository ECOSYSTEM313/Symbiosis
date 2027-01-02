//! Twenty-one caps for the long faders of the desk.
const std = @import("std");
const Screen = @import("../../screen.zig");
const Palette = @import("kit.zig").Palette;
const hardware = @import("hardware.zig");

pub const Fader = enum {
    wedge,
    chrome,
    saddle,
    flat,
    wood,
    pebble,
    broadcast,
    lever,
    british,
    neon,
    tee,
    knife,
    block,
    dome,
    ribbon,
    lens,
    candy,
    stripe,
    hairline,
    ribbed,
    field,

    pub const names = [_][]const u8{ "Wedge", "Chrome", "Saddle", "Flat", "Wood", "Pebble", "Broadcast", "Lever", "British", "Neon", "Tee", "Knife", "Block", "Dome", "Ribbon", "Lens", "Candy", "Stripe", "Hairline", "Ribbed Neon", "Field" };
};
pub const cap_height: i32 = 32;
pub const cap_width: i32 = 42;

/// Around the point in the middle. `ink` is the color of the track.
pub fn draw(g: *Screen, what: Fader, p: *const Palette, x: i32, y: i32, ink: u32, main: bool) void {
    const left = x - cap_width / 2;
    const at = y - cap_height / 2;
    // A cap stands above the desk, so it throws a soft shadow below and to the right.
    if (switch (what) {
        .flat, .pebble, .lever, .neon, .tee, .knife, .ribbon, .hairline => false,
        else => true,
    }) for (0..3) |i| {
        const k: i32 = @intCast(i);
        g.tint(left + 1 + k, at + 4 + k, cap_width - 1, cap_height - 1, 0x000000, 34);
    };
    switch (what) {
        .wedge => {
            // Heavy bakelite with an ivory bar.
            g.tint(left - 1, at + 3, cap_width + 3, cap_height, 0x000000, 100);
            g.rect(left, at, cap_width, cap_height, 0x181410);
            g.frame(left, at, cap_width, cap_height, if (main) p.trim else 0x453b30);
            g.rect(left + 3, at + 3, cap_width - 6, 7, 0x2c251d);
            g.rect(left + 3, at + cap_height - 10, cap_width - 6, 7, 0x0f0c0a);
            g.rect(left + 2, y - 2, cap_width - 4, 4, 0xf6ebd6);
            g.fine(2 * left + 8, 2 * y - 1, 2 * cap_width - 16, 2, ink);
        },
        .chrome => {
            chrome(g, x, y, ink, if (main) p.accent else null);
        },
        .saddle => {
            const body: u32 = if (main) 0x5c242b else 0x262e3d;
            g.tint(left - 1, at + 2, cap_width + 2, cap_height, 0x000000, 95);
            g.rect(left, at, cap_width, cap_height, body);
            g.rect(left + 2, at + 2, cap_width - 4, 8, Screen.mix(body, 0xffffff, 1, 5));
            g.rect(left + 2, at + cap_height - 10, cap_width - 4, 8, Screen.mix(body, 0x000000, 1, 3));
            g.frame(left, at, cap_width, cap_height, Screen.mix(body, ink, 1, 3));
            g.rect(left + 2, y - 2, cap_width - 4, 4, 0x0c1016);
            g.rect(left + 4, y - 1, cap_width - 8, 2, ink);
        },
        .flat => {
            g.rect(left + 2, at + 4, cap_width - 4, cap_height - 8, p.raised);
            g.frame(left + 2, at + 4, cap_width - 4, cap_height - 8, if (main) p.accent else p.line);
            g.rect(left + 5, y - 1, cap_width - 10, 2, ink);
        },
        .wood => {
            const light: u32 = if (main) 0x8a4a2b else 0xb98350;
            const dark = Screen.mix(light, 0x2a160a, 1, 2);
            g.tint(left - 1, at + 3, cap_width + 3, cap_height, 0x000000, 90);
            g.rect(left, at + 2, cap_width, cap_height - 4, dark);
            // Rounded towards both ends, with its grain.
            for (0..cap_height - 6) |i| {
                const k: i32 = @intCast(i);
                const far = @abs(2 * k - (cap_height - 6));
                const grain = (i * 7 + i * i * 3) % 5;
                g.rect(left + 1, at + 3 + k, cap_width - 2, 1, Screen.mix(Screen.mix(light, dark, far, cap_height), dark, @intCast(grain), 14));
            }
            g.rect(left + 1, y - 2, cap_width - 2, 4, Screen.mix(dark, 0x000000, 1, 2));
            g.rect(left + 3, y - 1, cap_width - 6, 2, ink);
        },
        .broadcast => {
            // A round black top with a ring of ribs on a grey skirt, as on the desks of
            // radio houses.
            g.rect(left + 3, at + 1, cap_width - 6, cap_height - 2, 0x6e7276);
            g.rect(left + 3, at + 1, cap_width - 6, 1, 0xc9cdd0);
            g.rect(left + 3, at + cap_height - 2, cap_width - 6, 1, 0x3a3e42);
            const cx: f32 = @floatFromInt(2 * x);
            const cy: f32 = @floatFromInt(2 * y);
            const r: f32 = cap_height - 4;
            g.disc(cx, cy + 3, r, 0x050505, 0.5);
            g.disc(cx, cy, r, 0x17181a, 1);
            for (0..20) |k| {
                const a = @as(f32, @floatFromInt(k)) * (std.math.tau / 20.0);
                g.line(cx + @sin(a) * (r - 7), cy - @cos(a) * (r - 7), cx + @sin(a) * r, cy - @cos(a) * r, 2, if (k < 5 or k > 15) 0x55585c else 0x0a0b0c);
            }
            g.disc(cx, cy - 1, r * 0.62, if (main) p.trim else 0x2a2c30, 1);
            g.disc(cx - 3, cy - 5, r * 0.34, Screen.mix(if (main) p.trim else 0x2a2c30, 0xffffff, 1, 5), 0.7);
            g.disc(cx, cy, 4, ink, 1);
        },
        .lever => {
            // A thin steel blade across the slot with an ivory tip.
            g.tint(left + 8, y - 1, cap_width - 12, 10, 0x000000, 70);
            g.rect(left + 6, y - 5, cap_width - 12, 10, 0x3c4246);
            g.rect(left + 6, y - 5, cap_width - 12, 2, 0xaab2b6);
            g.rect(left + 6, y + 3, cap_width - 12, 2, 0x1c2023);
            const cy: f32 = @floatFromInt(2 * y);
            const a: f32 = @floatFromInt(2 * left + 16);
            const b: f32 = @floatFromInt(2 * (left + cap_width) - 16);
            for ([_]f32{ a, b }) |tip| {
                g.disc(tip, cy + 3, 13, 0x000000, 0.35);
                g.disc(tip, cy, 13, if (main) p.trim else 0xe9dfc6, 1);
                g.disc(tip - 3, cy - 4, 6, 0xfffaea, 0.9);
            }
            g.fine(2 * left + 26, 2 * y - 1, 2 * cap_width - 52, 3, ink);
        },
        .british => {
            // A tall pale cap with a dished middle and the color of the channel below.
            const body: u32 = if (main) 0xb5433b else 0xd8d5cc;
            g.rect(left + 4, at - 1, cap_width - 8, cap_height + 2, body);
            g.rect(left + 4, at - 1, cap_width - 8, 2, 0xffffff);
            g.rect(left + 4, at + cap_height - 8, cap_width - 8, 9, ink);
            g.rect(left + 4, at + cap_height, cap_width - 8, 1, Screen.mix(ink, 0x000000, 1, 2));
            // Dished: dark above the middle and light below it.
            for (0..6) |i| {
                const k: i32 = @intCast(i);
                g.rect(left + 6, y - 7 + k, cap_width - 12, 1, Screen.mix(body, 0x000000, @intCast(6 - i), 18));
                g.rect(left + 6, y + 1 + k, cap_width - 12, 1, Screen.mix(body, 0xffffff, @intCast(i), 9));
            }
            g.rect(left + 4, y - 1, cap_width - 8, 2, 0x1b1d20);
        },
        .pebble => {
            // Two round ends, and between them the color of the track.
            const r = cap_height - 8;
            const cy: f32 = @floatFromInt(2 * y);
            const a: f32 = @floatFromInt(2 * left + r + 2);
            const b: f32 = @floatFromInt(2 * (left + cap_width) - r - 2);
            const wide: f32 = @floatFromInt(2 * r - 4);
            g.line(a, cy + 3, b, cy + 3, wide + 4, Screen.mix(p.body, 0x000000, 1, 3));
            g.line(a, cy, b, cy, wide, if (main) p.trim else p.cap);
            g.line(a, cy, b, cy, 8, Screen.mix(ink, 0x000000, 1, 8));
            g.line(a, cy, b, cy, 5, ink);
        },
        .neon => {
            // A dark bar in a glowing frame of the color of the track.
            const lit = if (main) p.accent else ink;
            for (1..4) |i| {
                const k: i32 = @intCast(i);
                const light: u32 = @intCast(60 / i);
                g.tint(left - k, at + 8 - k, cap_width + 2 * k, 1, lit, light);
                g.tint(left - k, at + cap_height - 9 + k, cap_width + 2 * k, 1, lit, light);
                g.tint(left - k, at + 9 - k, 1, cap_height - 18 + 2 * k, lit, light);
                g.tint(left + cap_width - 1 + k, at + 9 - k, 1, cap_height - 18 + 2 * k, lit, light);
            }
            g.rect(left, at + 8, cap_width, cap_height - 16, p.body);
            g.frame(left, at + 8, cap_width, cap_height - 16, lit);
            g.rect(left + 3, y - 1, cap_width - 6, 2, 0xffffff);
        },
        .tee => {
            // A thin stem with a wide bar across.
            g.tint(left + 3, y - 2, cap_width - 4, 9, 0x000000, 80);
            g.rect(x - 4, at + 2, 8, cap_height - 4, p.body);
            g.rect(left + 1, y - 5, cap_width - 2, 10, p.cap);
            g.rect(left + 1, y - 5, cap_width - 2, 2, Screen.mix(p.cap, 0xffffff, 1, 3));
            g.rect(left + 3, y - 1, cap_width - 6, 2, if (main) p.accent else ink);
        },
        .knife => {
            // A narrow blade of steel.
            g.tint(left + 4, y, cap_width - 6, 6, 0x000000, 80);
            g.rect(left + 3, y - 4, cap_width - 6, 8, if (main) p.trim else 0xc9d0d6);
            g.rect(left + 3, y - 4, cap_width - 6, 2, 0xffffff);
            g.rect(left + 3, y + 2, cap_width - 6, 2, 0x4a5258);
            g.rect(left + 8, y - 1, cap_width - 16, 2, ink);
        },
        .block => {
            // All of it in the color of the track, with black across.
            g.rect(left + 2, at + 3, cap_width - 4, cap_height - 6, Screen.mix(ink, 0xffffff, 2, 8));
            g.rect(left + 2, y - 2, cap_width - 4, 4, 0x08090c);
            if (main) g.frame(left + 2, at + 3, cap_width - 4, cap_height - 6, p.accent);
        },
        .dome => {
            // Rounded from top to bottom, and glossy.
            for (0..cap_height) |i| {
                const k: i32 = @intCast(i);
                const far = @abs(2 * k - (cap_height - 1));
                g.rect(left + 3, at + k, cap_width - 6, 1, Screen.mix(Screen.mix(p.body, 0xffffff, 1, 4), Screen.mix(p.body, 0x000000, 1, 2), far, cap_height));
            }
            g.tint(left + 6, at + 4, cap_width - 12, 4, 0xffffff, 60);
            g.rect(left + 3, y - 1, cap_width - 6, 3, if (main) p.accent else ink);
        },
        .ribbon => {
            // No cap to speak of: a bright bar with round ends.
            const cy: f32 = @floatFromInt(2 * y);
            const a: f32 = @floatFromInt(2 * left + 10);
            const b: f32 = @floatFromInt(2 * (left + cap_width) - 10);
            const lit = if (main) p.accent else ink;
            g.line(a, cy, b, cy, 20, Screen.mix(lit, 0x000000, 2, 5));
            g.line(a, cy, b, cy, 11, lit);
            g.line(a, cy - 2, b, cy - 2, 3, Screen.mix(lit, 0xffffff, 1, 2));
        },
        .lens => {
            // A clear window through which the line is seen, in a dark frame.
            g.rect(left, at + 2, cap_width, cap_height - 4, p.body);
            g.rect(left + 4, at + 7, cap_width - 8, cap_height - 14, Screen.mix(p.glass, ink, 1, 4));
            g.tint(left + 6, at + 8, cap_width - 12, 4, 0xffffff, 55);
            g.frame(left, at + 2, cap_width, cap_height - 4, if (main) p.trim else p.line);
            g.rect(left + 4, y - 1, cap_width - 8, 2, 0xffffff);
        },
        .candy => {
            // A soft sweet in the color of the track.
            const cy: f32 = @floatFromInt(2 * y);
            const a: f32 = @floatFromInt(2 * left + 24);
            const b: f32 = @floatFromInt(2 * (left + cap_width) - 24);
            g.line(a, cy + 4, b, cy + 4, 46, Screen.mix(ink, 0x000000, 2, 5));
            g.line(a, cy, b, cy, 44, Screen.mix(ink, 0xffffff, 2, 8));
            g.line(a, cy - 11, b - 8, cy - 11, 6, Screen.mix(ink, 0xffffff, 5, 8));
            g.line(a, cy, b, cy, 5, if (main) p.trim else 0x14121a);
        },
        .stripe => {
            // A pale cap with three stripes.
            const body: u32 = if (main) p.trim else 0xe4e1d8;
            g.rect(left + 2, at + 2, cap_width - 4, cap_height - 4, body);
            inline for (.{ -9, -1, 7 }) |dy| g.rect(left + 2, y + dy, cap_width - 4, 3, if (dy == -1) 0x101214 else ink);
        },
        .hairline => {
            // A frame and one line, and nothing else.
            g.rect(left + 4, at + 8, cap_width - 8, cap_height - 16, p.glass);
            g.frame(left + 4, at + 8, cap_width - 8, cap_height - 16, if (main) p.accent else p.muted);
            g.rect(left, y - 1, cap_width, 1, if (main) p.accent else ink);
        },
        .ribbed => {
            // A tall matte cap with ribs for the finger, and a lit line in the middle.
            const lit = if (main) p.accent else ink;
            const wide = cap_width - 10;
            g.tint(left + 4, at + 3, wide + 2, cap_height, 0x000000, 60);
            g.rect(left + 5, at, wide, cap_height, Screen.mix(p.cap, 0x000000, 1, 5));
            g.rect(left + 5, at, wide, 1, Screen.mix(p.cap, 0xffffff, 1, 3));
            g.rect(left + 5, at + cap_height - 1, wide, 1, Screen.mix(p.cap, 0x000000, 1, 2));
            for ([_]i32{ -12, -8, 6, 10 }) |dy| {
                g.rect(left + 7, y + dy, wide - 4, 1, Screen.mix(p.cap, 0xffffff, 1, 5));
                g.rect(left + 7, y + dy + 1, wide - 4, 2, Screen.mix(p.cap, 0x000000, 2, 5));
            }
            g.tint(left + 3, y - 4, cap_width - 6, 8, lit, 36);
            g.tint(left + 4, y - 2, cap_width - 8, 4, lit, 80);
            g.rect(left + 5, y - 1, wide, 2, lit);
        },
        .field => {
            // A square block of bakelite held by two screws, with an engraved index.
            const wide = cap_width - 8;
            g.rect(left + 4, at, wide, cap_height, p.body);
            g.rect(left + 4, at, wide, 2, Screen.mix(p.body, 0xffffff, 1, 5));
            g.rect(left + 4, at + cap_height - 2, wide, 2, Screen.mix(p.body, 0x000000, 1, 2));
            g.rect(left + 4, y - 3, wide, 6, if (main) p.trim else p.mark);
            g.rect(left + 4, y - 1, wide, 2, ink);
            for ([_]i32{ at + 7, at + cap_height - 7 }) |dy| hardware.screw(g, x, dy, Screen.mix(p.body, 0x000000, 1, 2));
        },
    }
}
/// The same cap is on the pictures of real consoles, whatever skin somebody wears.
pub fn chrome(g: *Screen, x: i32, y: i32, ink: u32, master: ?u32) void {
    // Reflections across a curved face, with a warmer finish on the master.
    const left = x - cap_width / 2;
    const at = y - cap_height / 2;
    const warm = master orelse 0xf4ead4;
    g.tint(left - 1, at + 2, cap_width + 3, cap_height, 0x000000, 95);
    g.rect(left, at + 1, cap_width, cap_height - 2, 0x101416);
    g.rect(left + 1, at, cap_width - 2, cap_height, 0x101416);
    const stops = [_]struct { u32, u32 }{
        .{ 1, 0x92999c },  .{ 4, 0xfdfbf2 },  .{ 9, 0xb7c0c5 },  .{ 24, 0x657279 },
        .{ 29, 0x48555e }, .{ 35, 0x53636c }, .{ 50, 0xd5d8d4 }, .{ 54, 0xffffff },
        .{ 58, 0x929fa6 }, .{ 63, 0x30393d },
    };
    for (stops[0 .. stops.len - 1], stops[1..]) |a, b| {
        var row = a[0];
        while (row < b[0]) : (row += 1) {
            const silver = Screen.mix(a[1], b[1], row - a[0], b[0] - a[0]);
            const inset: i32 = if (row < 3 or row >= 61) 4 else 2;
            g.fine(2 * left + inset, 2 * at + @as(i32, @intCast(row)), (cap_width * 2) - inset * 2, 1, Screen.mix(silver, warm, if (master != null) 4 else 1, 16));
        }
    }
    // Pairs of fluted grips.
    inline for (.{ -9, -6, 5, 8 }) |dy| {
        g.tint(left + 5, y + dy, cap_width - 10, 1, 0x111516, 141);
        g.fine(2 * left + 10, 2 * (y + dy) + 2, 2 * (cap_width - 10), 1, 0xfefdf2);
    }
    // The middle of the light is where it stands.
    g.rect(left + 1, y - 2, cap_width - 2, 4, 0x101719);
    g.fine(2 * left + 4, 2 * y - 2, 2 * cap_width - 8, 4, ink);
    g.fine(2 * left + 4, 2 * y - 1, 2 * cap_width - 8, 2, Screen.mix(ink, 0xf4ead4, 1, 2));
}
