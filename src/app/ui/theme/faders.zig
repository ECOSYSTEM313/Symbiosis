//! Four vintage & modern console fader cap renderers:
//! 60s Bakelite Wedge, 70s Curved Chrome Penny & Giles, 80s Matte SSL, and Modern Flat.
const Screen = @import("../../screen.zig");
const Palette = @import("palette.zig").Palette;

pub const FaderStyle = enum {
    bakelite_60s,
    chrome_70s,
    ssl_80s,
    modern_flat,

    pub const names = [_][]const u8{
        "60s Bakelite",
        "70s Chrome",
        "80s SSL",
        "Modern Flat",
    };
};

pub const cap_height: i32 = 32;
pub const cap_width: i32 = 42;

/// Draw a fader cap centered at (x, y) in points.
pub fn drawCap(g: *Screen, style_kind: FaderStyle, p: *const Palette, x: i32, y: i32, ink: u32, main: bool) void {
    const left = x - cap_width / 2;
    const at = y - cap_height / 2;

    switch (style_kind) {
        .bakelite_60s => {
            // Heavy 1960s sculpted Bakelite console wedge with brass trim & ivory reference bar.
            g.tint(left - 1, at + 3, cap_width + 3, cap_height, 0x000000, 120);
            g.rect(left, at, cap_width, cap_height, 0x181410);
            g.frame(left, at, cap_width, cap_height, if (main) p.accent else 0x453b30);
            g.rect(left + 3, at + 3, cap_width - 6, 7, 0x2c251d);
            g.rect(left + 3, at + cap_height - 10, cap_width - 6, 7, 0x0f0c0a);
            g.rect(left + 2, y - 2, cap_width - 4, 4, p.text);
            g.fine(2 * left + 8, 2 * y - 1, 2 * cap_width - 16, 2, if (main) p.accent else ink);
        },
        .chrome_70s => {
            // 1970s curved chrome Penny & Giles studio fader with fluted grips & glowing inlay.
            const tint = if (main) p.accent else p.text;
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
                    const metal = Screen.mix(silver, tint, if (main) 4 else 1, 16);
                    const inset: i32 = if (row < 3 or row >= 61) 4 else 2;
                    g.fine(2 * left + inset, 2 * at + @as(i32, @intCast(row)), (cap_width * 2) - inset * 2, 1, metal);
                }
            }
            inline for (.{ -9, -6, 5, 8 }) |dy| {
                g.tint(left + 5, y + dy, cap_width - 10, 1, p.frame, 141);
                g.fine(2 * left + 10, 2 * (y + dy) + 2, 2 * (cap_width - 10), 1, 0xfefdf2);
            }
            g.rect(left + 1, y - 2, cap_width - 2, 4, 0x101719);
            g.fine(2 * left + 4, 2 * y - 2, 2 * cap_width - 8, 4, ink);
            g.fine(2 * left + 4, 2 * y - 1, 2 * cap_width - 8, 2, Screen.mix(ink, p.text, 1, 2));
        },
        .ssl_80s => {
            // 1980s SSL/Neve matte slate saddle cap with crisp neon center stripe.
            const body: u32 = if (main) 0x5c242b else 0x262e3d;
            g.tint(left - 1, at + 2, cap_width + 2, cap_height, 0x000000, 110);
            g.rect(left, at, cap_width, cap_height, body);
            g.rect(left + 2, at + 2, cap_width - 4, 8, Screen.mix(body, 0xffffff, 1, 5));
            g.rect(left + 2, at + cap_height - 10, cap_width - 4, 8, Screen.mix(body, 0x000000, 1, 3));
            g.frame(left, at, cap_width, cap_height, Screen.mix(body, ink, 1, 3));
            g.rect(left + 2, y - 2, cap_width - 4, 4, 0x0c1016);
            g.rect(left + 4, y - 1, cap_width - 8, 2, ink);
        },
        .modern_flat => {
            // Minimal flat modern fader bar with glowing accent center line.
            g.rect(left + 2, at + 4, cap_width - 4, cap_height - 8, p.raised);
            g.frame(left + 2, at + 4, cap_width - 4, cap_height - 8, p.line);
            g.rect(left + 5, y - 1, cap_width - 10, 2, ink);
        },
    }
}
