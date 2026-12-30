//! Four vintage & modern meter renderers:
//! 60s Warm Backlit Analog VU, 70s Orange Gas-Plasma Bar, 80s Segmented LED Ladder,
//! and Modern Smooth Studio Meter.
const std = @import("std");
const Screen = @import("../../screen.zig");
const Palette = @import("palette.zig").Palette;

pub const MeterStyle = enum {
    vu_60s,
    plasma_70s,
    led_80s,
    modern_bar,

    pub const names = [_][]const u8{
        "60s Analog VU",
        "70s Plasma",
        "80s LED Ladder",
        "Modern Bar",
    };
};

fn fl(v: anytype) f32 {
    return @floatFromInt(v);
}

/// Draw a vertical channel level meter at (x, y) with width w, height travel,
/// lit height in pixels, unity line offset from bottom, and peak clip state.
pub fn drawVertical(
    g: *Screen,
    style_kind: MeterStyle,
    p: *const Palette,
    x: i32,
    y: i32,
    w: i32,
    travel: i32,
    lit: i32,
    unity: i32,
    clip: bool,
) void {
    const floor = y + travel;
    g.rect(x, y - 2, w, travel + 4, p.well);

    switch (style_kind) {
        .vu_60s => {
            // Warm amber backlit vertical VU column with brass bezel.
            g.frame(x, y - 2, w, travel + 4, p.trim);
            const h = std.math.clamp(lit, 0, travel);
            if (h > 0) {
                const warm_h = @min(h, unity);
                g.rect(x + 2, floor - warm_h, w - 4, warm_h, 0xe8b566);
                if (h > unity) g.rect(x + 2, floor - h, w - 4, h - unity, p.lamp_clip);
            }
            g.rect(x + 1, floor - unity, w - 2, 1, p.text);
        },
        .plasma_70s => {
            // 1970s high-density neon-orange gas-plasma bar graph (2px pitch).
            var h: i32 = 0;
            while (h + 2 <= travel) : (h += 3) {
                const shade: u32 = if (h >= unity) 0xff5a36 else 0xff9d3b;
                g.rect(x + 2, floor - h - 2, w - 4, 2, if (h < lit) shade else Screen.mix(p.well, shade, 1, 10));
            }
        },
        .led_80s => {
            // Classic 1980s green / yellow / red segmented LED ladder (5px pitch).
            var h: i32 = 0;
            while (h + 3 <= travel) : (h += 5) {
                const shade: u32 = if (h >= unity) p.lamp_clip else if (h > @divTrunc(unity * 7, 10)) p.lamp_warn else p.lamp_ok;
                g.rect(x + 2, floor - h - 3, w - 4, 3, if (h < lit) shade else Screen.mix(p.well, shade, 1, 9));
            }
        },
        .modern_bar => {
            // Smooth continuous modern digital bar with crisp unity tick.
            const h = std.math.clamp(lit, 0, travel);
            if (h > 0) {
                const safe = @min(h, @divTrunc(unity * 7, 10));
                if (safe > 0) g.rect(x + 2, floor - safe, w - 4, safe, p.lamp_ok);
                if (h > safe) {
                    const mid = @min(h, unity) - safe;
                    if (mid > 0) g.rect(x + 2, floor - safe - mid, w - 4, mid, p.lamp_warn);
                }
                if (h > unity) g.rect(x + 2, floor - h, w - 4, h - unity, p.lamp_clip);
            }
            g.rect(x + 1, floor - unity, w - 2, 1, p.line);
        },
    }
    // Peak overload clip lamp at top of meter.
    g.rect(x + 2, y - 8, w - 4, 4, if (clip) p.lamp_clip else Screen.mix(p.well, p.lamp_clip, 1, 4));
}

/// Draw a wide analog/vintage master bridge VU meter at (x, y, w, h) with peak in linear [0..2].
pub fn drawBridge(g: *Screen, style_kind: MeterStyle, p: *const Palette, x: i32, y: i32, w: i32, h: i32, db_val: f32) void {
    const cx = x + @divTrunc(w, 2);
    const cy = y + h - 6;
    g.rect(x, y, w, h, 0x0e1010);
    const paper = if (style_kind == .led_80s or style_kind == .modern_bar) p.well else p.vu_paper;
    const ink = if (style_kind == .led_80s or style_kind == .modern_bar) p.accent else p.vu_ink;
    g.rect(x + 2, y + 2, w - 4, h - 4, Screen.mix(paper, 0x000000, 1, 8));
    g.rect(x + 3, y + 4, w - 6, h - 9, paper);

    var buf: [16]u8 = undefined;
    for (0..21) |k| {
        const t = fl(k) / 20.0 - 0.5;
        const dx = t * fl(w - 22);
        const at = fl(y) + 20.0 + t * t * 31.0;
        const color: u32 = if (k >= 16) p.lamp_clip else ink;
        const major = k % 4 == 0;
        g.line((fl(cx) + dx) * 2, at * 2, (fl(cx) + dx * 0.92) * 2, at * 2 + @as(f32, if (major) 10 else 5), 2, color);
        if (major) {
            const txt = std.fmt.bufPrint(&buf, "{d}", .{@as(i32, @intCast(k)) - 20}) catch "";
            g.center(.small, cx + @as(i32, @intFromFloat(dx)), @as(i32, @intFromFloat(at)) - 8, color, txt, 0);
        }
    }
    const label = switch (style_kind) {
        .vu_60s => "VU",
        .plasma_70s => "PPM",
        .led_80s => "PEAK",
        .modern_bar => "dBFS",
    };
    g.center(.small, cx, y + 39, ink, label, 1);
    const t = std.math.clamp(db_val / 20.0, -1.0, 0.0) + 0.5;
    g.line(fl(cx * 2), fl(cy * 2), (fl(cx) + t * fl(w - 22)) * 2, (fl(y) + 19.0 + t * t * 31.0) * 2, 3, p.vu_needle);
    g.disc(fl(cx * 2), fl(cy * 2), 8, ink, 1);
}
