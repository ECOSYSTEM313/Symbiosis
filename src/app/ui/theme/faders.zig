//! Six caps for the long faders of the desk.
const Screen = @import("../../screen.zig");
const Palette = @import("kit.zig").Palette;

pub const Fader = enum {
    wedge,
    chrome,
    saddle,
    flat,
    wood,
    pebble,

    pub const names = [_][]const u8{ "Wedge", "Chrome", "Saddle", "Flat", "Wood", "Pebble" };
};
pub const cap_height: i32 = 32;
pub const cap_width: i32 = 42;

/// Around the point in the middle. `ink` is the color of the track.
pub fn draw(g: *Screen, what: Fader, p: *const Palette, x: i32, y: i32, ink: u32, main: bool) void {
    const left = x - cap_width / 2;
    const at = y - cap_height / 2;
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
