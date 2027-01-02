//! Parts of a metal front panel that hold still: paint, screws, plates, lamps and counters.
//! A faceplate puts them together and keeps its own colors under every skin, so it takes
//! the ink off the screen first, with `g.bare()`. Places are in points, and round shapes in
//! device pixels, two of which are a point.
const Screen = @import("../../screen.zig");

/// A coat of paint: its color, the edge in the light and the one in the shade, and the two
/// flecks of a hammer finish.
pub const Paint = struct { base: u32, light: u32, dark: u32, fleck: [2]u32 };
/// The grey-green of workshop racks.
pub const hammer_grey = Paint{ .base = 0x566055, .light = 0x7d877a, .dark = 0x343b34, .fleck = .{ 0x616b5f, 0x4b544a } };
/// The olive drab of field sets.
pub const olive_drab = Paint{ .base = 0x4b5234, .light = 0x747b55, .dark = 0x2c311e, .fleck = .{ 0x565e3d, 0x41472d } };

pub const cream = 0xeee5c6;
pub const chrome = 0xc3c5bc;
pub const amber = 0xffbe55;
pub const black = 0x121411;

fn f(n: i32) f32 {
    return @floatFromInt(n);
}

/// A slotted screw. `x` and `y` are its middle.
pub fn screw(g: *Screen, x: i32, y: i32, under: u32) void {
    const a = f(2 * x);
    const b = f(2 * y);
    g.disc(a, b, 10, under, 1);
    g.disc(a, b, 8, chrome, 1);
    g.disc(a, b, 6, 0x989b92, 1);
    g.line(a - 5, b + 3, a + 5, b - 3, 2.6, under);
}

/// A raised plate: lit from above, shaded below.
pub fn plate(g: *Screen, x: i32, y: i32, w: i32, h: i32, face: u32) void {
    g.rect(x, y, w, h, face);
    g.rect(x, y, w, 1, Screen.mix(0xffffff, face, 1, 4));
    g.rect(x, y + h - 1, w, 1, Screen.mix(0x000000, face, 1, 2));
}

/// A line engraved into the paint.
pub fn groove(g: *Screen, x: i32, y: i32, w: i32, paint: Paint) void {
    g.rect(x, y, w, 1, paint.dark);
    g.rect(x, y + 1, w, 1, paint.light);
}

/// A painted sheet with the speckle of hammer paint. The same places every time, so
/// nothing shimmers.
pub fn sheet(g: *Screen, x: i32, y: i32, w: i32, h: i32, paint: Paint) void {
    g.rect(x, y, w, h, paint.base);
    if (w > 1 and h > 1) {
        var seed: u32 = 1937;
        for (0..420) |i| {
            seed = 1664525 *% seed +% 1013904223;
            const dx: i32 = @intCast((seed >> 8) % @as(u32, @intCast(2 * w - 3)));
            seed = 1664525 *% seed +% 1013904223;
            const dy: i32 = @intCast((seed >> 8) % @as(u32, @intCast(2 * h - 3)));
            g.fine(2 * x + dx, 2 * y + dy, 3, 2, paint.fleck[i % 2]);
        }
    }
    g.rect(x, y, w, 1, paint.light);
    g.rect(x, y + h - 1, w, 1, paint.dark);
}

/// A lamp behind a cut glass in a metal collar.
pub fn pilot(g: *Screen, x: i32, y: i32, color: u32) void {
    const a = f(2 * x);
    const b = f(2 * y);
    g.disc(a, b, 12, chrome, 1);
    g.disc(a, b, 8, color, 1);
    g.glow(a, b, 18, color, 0.5);
    g.disc(a - 3, b - 3, 2.5, Screen.mix(color, 0xffffff, 3, 4), 1);
}

/// A window with lit figures, as on a drum counter. `mid` is its middle across.
pub fn counter(g: *Screen, mid: i32, y: i32, text: []const u8, under: u32) void {
    g.rect(mid - 20, y - 7, 40, 14, black);
    g.rect(mid - 20, y + 7, 40, 1, under);
    g.center(.small, mid, y, amber, text, 0);
}
