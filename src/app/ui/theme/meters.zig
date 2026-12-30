//! Seven meters, each as a column beside a fader and as the wide one above the master.
//! All of them show the same peaks on the same scale.
const std = @import("std");
const Screen = @import("../../screen.zig");
const Palette = @import("kit.zig").Palette;

pub const Meter = enum {
    needle,
    plasma,
    ladder,
    bar,
    lcd,
    eye,
    dots,

    pub const names = [_][]const u8{ "Needle", "Plasma", "LED Ladder", "Bar", "LCD", "Magic Eye", "Dots" };
};
const lamp_green = 0x5dffb0;

fn fl(v: anytype) f32 {
    return @floatFromInt(v);
}
/// `lit` is how much of its travel lights up, and `unity` where full scale is.
pub fn draw(g: *Screen, what: Meter, p: *const Palette, x: i32, y: i32, w: i32, travel: i32, lit: i32, unity: i32, clip: bool) void {
    const floor = y + travel;
    const high = std.math.clamp(lit, 0, travel);
    // From here on it is nearly full.
    const near = @divTrunc(unity * 7, 10);
    g.rect(x, y - 2, w, travel + 4, p.glass);
    switch (what) {
        .needle => {
            g.frame(x, y - 2, w, travel + 4, p.trim);
            g.rect(x + 2, floor - @min(high, unity), w - 4, @min(high, unity), 0xe8b566);
            if (high > unity) g.rect(x + 2, floor - high, w - 4, high - unity, p.clip);
            g.rect(x + 1, floor - unity, w - 2, 1, 0xf6ebd6);
        },
        .plasma => {
            var h: i32 = 0;
            while (h + 2 <= travel) : (h += 3) {
                const shade: u32 = if (h >= unity) 0xff5a36 else 0xff9d3b;
                g.rect(x + 2, floor - h - 2, w - 4, 2, if (h < high) shade else Screen.mix(p.glass, shade, 1, 10));
            }
        },
        .ladder => {
            var h: i32 = 0;
            while (h + 3 <= travel) : (h += 5) {
                const shade = level(p, h, near, unity);
                g.rect(x + 2, floor - h - 3, w - 4, 3, if (h < high) shade else Screen.mix(p.glass, shade, 1, 9));
            }
        },
        .bar => {
            for ([_]i32{ 0, near, unity }, [_]i32{ near, unity, travel }) |low, top| {
                const part = @min(high, top) - low;
                if (part > 0) g.rect(x + 2, floor - low - part, w - 4, part, level(p, low, near - 1, unity));
            }
            g.rect(x + 1, floor - unity, w - 2, 1, 0x5a637c);
        },
        .lcd => {
            // Dark segments on paper that is lit from behind.
            g.rect(x + 1, y - 1, w - 2, travel + 2, p.paper);
            var h: i32 = 0;
            while (h + 2 <= travel) : (h += 3) g.rect(x + 3, floor - h - 2, w - 6, 2, if (h < high) p.print else Screen.mix(p.paper, p.print, 1, 12));
            g.rect(x + 1, floor - unity, w - 2, 1, p.print);
        },
        .eye => {
            // The shadow closes from both sides, the louder the narrower.
            g.rect(x + 2, y, w - 4, travel, Screen.mix(p.glass, lamp_green, 1, 6));
            const half = @divTrunc(w - 4, 2);
            for (0..@intCast(high)) |i| {
                const k: i32 = @intCast(i);
                const open = @divTrunc(half * (high - k), @max(1, @min(high, 40)));
                const part = std.math.clamp(open, 1, half);
                const shade: u32 = if (k >= unity) p.clip else lamp_green;
                g.rect(x + 2 + half - part, floor - k - 1, 2 * part, 1, shade);
            }
            g.rect(x + 1, floor - unity, w - 2, 1, 0xd8ffe9);
        },
        .dots => {
            const r = fl(w - 4);
            var h: i32 = 0;
            while (h + w <= travel) : (h += w) {
                const shade = level(p, h, near, unity);
                g.disc(fl(2 * x + w), fl(2 * (floor - h) - w), r - 2, if (h < high) shade else Screen.mix(p.glass, shade, 1, 7), 1);
            }
        },
    }
    // The lamp for too much.
    g.rect(x + 2, y - 8, w - 4, 4, if (clip) p.clip else Screen.mix(p.glass, p.clip, 1, 4));
}
fn level(p: *const Palette, h: i32, near: i32, unity: i32) u32 {
    return if (h >= unity) p.clip else if (h > near) p.warn else p.fine;
}

/// The highest peak in decibels below full scale, and not a mean as on a real VU meter.
pub fn wide(g: *Screen, what: Meter, p: *const Palette, x: i32, y: i32, w: i32, h: i32, db: f32) void {
    const cx = x + @divTrunc(w, 2);
    const t = std.math.clamp(db / 20, -1, 0);
    g.rect(x, y, w, h, 0x0e1010);
    if (what == .eye) {
        // Looked at from above: a fan of light that closes.
        const r = fl(h - 10);
        const mx = fl(2 * cx);
        const my = fl(2 * y + h);
        g.disc(mx, my, r, Screen.mix(p.glass, lamp_green, 1, 5), 1);
        const open = (1 + t) * 0.94 * std.math.pi;
        const rays = 72;
        for (0..rays) |i| {
            const a = (fl(i) + 0.5) / rays * open;
            for ([_]f32{ -1, 1 }) |side| g.line(mx + side * @sin(a) * r * 0.36, my + @cos(a) * r * 0.36, mx + side * @sin(a) * (r - 3), my + @cos(a) * (r - 3), 5, if (db > -1) p.clip else lamp_green);
        }
        g.disc(mx, my, r * 0.34, 0x101010, 1);
        return;
    }
    const lights = what == .ladder or what == .bar or what == .dots;
    const paper = if (lights) p.glass else p.paper;
    const ink = if (lights) p.fine else p.print;
    g.rect(x + 2, y + 2, w - 4, h - 4, Screen.mix(paper, 0x000000, 1, 8));
    g.rect(x + 3, y + 4, w - 6, h - 9, paper);
    const span = fl(@min(w - 22, 130));
    var buf: [16]u8 = undefined;
    for (0..21) |k| {
        const s = fl(k) / 20 - 0.5;
        const at = fl(y) + 20 + s * s * 31;
        const color: u32 = if (k >= 16) p.clip else ink;
        const major = k % 4 == 0;
        g.line((fl(cx) + s * span) * 2, at * 2, (fl(cx) + s * span * 0.92) * 2, at * 2 + @as(f32, if (major) 10 else 5), 2, color);
        if (major) g.center(.small, cx + @as(i32, @intFromFloat(s * span)), @as(i32, @intFromFloat(at)) - 8, color, std.fmt.bufPrint(&buf, "{d}", .{@as(i32, @intCast(k)) - 20}) catch "", 0);
    }
    g.center(.small, cx, y + 39, ink, "PEAK", 1);
    const cy = y + h - 6;
    const s = t + 0.5;
    g.line(fl(cx * 2), fl(cy * 2), (fl(cx) + s * span) * 2, (fl(y) + 19 + s * s * 31) * 2, 3, p.needle);
    g.disc(fl(cx * 2), fl(cy * 2), 8, ink, 1);
}
