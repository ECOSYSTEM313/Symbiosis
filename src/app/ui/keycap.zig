//! Small rounded controls shared by the desktop and live views. These use
//! the same clipped, antialiased primitives on Metal and the CPU canvas.
const Screen = @import("../screen.zig");
const Area = @import("style.zig").Area;

pub fn round(g: *Screen, a: Area, radius: i32, color: u32) void {
    if (a.w < 1 or a.h < 1) return;
    const r = @min(radius, @divTrunc(@min(a.w, a.h), 2));
    if (r <= 0) return g.rect(a.x, a.y, a.w, a.h, color);
    const right = a.x + a.w - r;
    const bottom = a.y + a.h - r;
    g.rect(a.x + r, a.y, a.w - 2 * r, a.h, color);
    g.rect(a.x, a.y + r, r, a.h - 2 * r, color);
    g.rect(right, a.y + r, r, a.h - 2 * r, color);
    for ([_]i32{ a.x + r, right }) |x| for ([_]i32{ a.y + r, bottom }) |y| {
        g.disc(@floatFromInt(x * Screen.scale), @floatFromInt(y * Screen.scale), @floatFromInt(r * Screen.scale), color, 1);
    };
}

pub fn box(g: *Screen, a: Area, radius: i32, fill: u32, border: u32) void {
    round(g, a, radius, border);
    round(g, .{ .x = a.x + 1, .y = a.y + 1, .w = a.w - 2, .h = a.h - 2 }, radius - 1, fill);
}
