//! Six vintage & modern hardware knob renderers using Screen's GPU/CPU-shared
//! primitives (disc, line, stroke, glow, knob). All coordinates are in layout
//! points and automatically scale 2x to Retina device pixels.
const std = @import("std");
const Screen = @import("../../screen.zig");
const Palette = @import("palette.zig").Palette;

pub const KnobStyle = enum {
    bakelite_60s,
    marconi_70s,
    moog_skirt,
    ssl_80s,
    chicken_head,
    modern_arc,

    pub const names = [_][]const u8{
        "60s Bakelite",
        "70s Marconi",
        "Moog Skirt",
        "80s SSL Cap",
        "Chicken Head",
        "Modern Arc",
    };
};

fn fl(v: anytype) f32 {
    return @floatFromInt(v);
}

/// Angle in radians for normalized [0..1] value over a classic 270-degree sweep
/// (-135 deg to +135 deg, with 0 rad pointing straight up).
fn sweepAngle(value: f32) f32 {
    const clamped = std.math.clamp(value, 0.0, 1.0);
    return (clamped * 270.0 - 135.0) * (std.math.pi / 180.0);
}

/// Draw a hardware knob centered at (x, y) in points.
pub fn draw(
    g: *Screen,
    style_kind: KnobStyle,
    p: *const Palette,
    x: i32,
    y: i32,
    small: bool,
    from: f32,
    value: f32,
    accent: u32,
) void {
    const cx = fl(x * 2);
    const cy = fl(y * 2);
    const r: f32 = if (small) 19.0 else 28.0;
    const ang = sweepAngle(value);
    const dx = @sin(ang);
    const dy = -@cos(ang);

    switch (style_kind) {
        .bakelite_60s => {
            // Soft cast shadow + fluted dark Bakelite skirt + brass collar + ivory pointer.
            g.disc(cx, cy + 3, r + 3, 0x080706, 0.65);
            g.disc(cx, cy, r + 1, p.knob_body, 1);
            // Subtle fluted notches around the outer skirt.
            for (0..8) |k| {
                const a = @as(f32, @floatFromInt(k)) * (std.math.tau / 8.0);
                g.disc(cx + @sin(a) * (r - 1.5), cy - @cos(a) * (r - 1.5), 2.5, p.well, 0.85);
            }
            g.disc(cx, cy, r * 0.78, Screen.mix(p.knob_cap, p.trim, 1, 6), 1);
            g.disc(cx, cy - 1, r * 0.64, p.knob_cap, 1);
            g.line(cx + dx * (r * 0.16), cy + dy * (r * 0.16), cx + dx * (r * 0.92), cy + dy * (r * 0.92), if (small) 2.5 else 3.2, p.knob_pointer);
            g.disc(cx, cy, if (small) 3.0 else 4.0, p.trim, 1);
        },
        .marconi_70s => {
            // 1970s Neve/Marconi silver-capped aluminum dial with radial scale ticks.
            g.disc(cx, cy + 2, r + 3, 0x090b0d, 0.6);
            for (0..11) |k| {
                const a = sweepAngle(@as(f32, @floatFromInt(k)) / 10.0);
                const sx = @sin(a);
                const sy = -@cos(a);
                const tick_col = if (k == 5) accent else p.muted;
                g.line(cx + sx * (r + 1), cy + sy * (r + 1), cx + sx * (r + 4), cy + sy * (r + 4), 1.5, tick_col);
            }
            g.disc(cx, cy, r, p.knob_body, 1);
            g.disc(cx, cy - 1, r * 0.72, p.knob_cap, 1);
            g.disc(cx, cy - 2, r * 0.56, Screen.mix(p.knob_cap, 0xffffff, 1, 4), 1);
            g.line(cx + dx * (r * 0.12), cy + dy * (r * 0.12), cx + dx * (r * 0.96), cy + dy * (r * 0.96), if (small) 2.5 else 3.2, accent);
        },
        .moog_skirt => {
            // Classic Moog/API wide skirted knob with brushed silver top inlay.
            g.disc(cx, cy + 3, r + 4, 0x060708, 0.7);
            g.disc(cx, cy, r + 2, 0x101215, 1);
            g.disc(cx, cy, r * 0.84, 0x1f2329, 1);
            g.disc(cx, cy - 1, r * 0.62, 0xd8dfe5, 1);
            g.disc(cx, cy - 1, r * 0.54, 0xb6c0c9, 1);
            g.line(cx + dx * (r * 0.58), cy + dy * (r * 0.58), cx + dx * (r * 1.04), cy + dy * (r * 1.04), if (small) 3.0 else 3.8, 0xffffff);
            g.knob(x, y, small, from, value, p.line, accent);
        },
        .ssl_80s => {
            // 1980s SSL/Roland color-coded domed matte cap with crisp LED value arc.
            g.knob(x, y, small, from, value, p.line, accent);
            g.disc(cx, cy + 2, r * 0.78, 0x06080c, 0.6);
            g.disc(cx, cy, r * 0.72, p.knob_body, 1);
            g.disc(cx, cy - 1, r * 0.54, Screen.mix(p.knob_cap, accent, 1, 3), 1);
            g.line(cx + dx * (r * 0.10), cy + dy * (r * 0.10), cx + dx * (r * 0.70), cy + dy * (r * 0.70), if (small) 2.2 else 2.8, 0xffffff);
        },
        .chicken_head => {
            // Vintage Pultec / guitar amp tapered chicken-head pointer knob.
            g.disc(cx, cy + 2, r * 0.78, 0x070605, 0.65);
            g.disc(cx, cy, r * 0.66, p.knob_body, 1);
            g.line(cx - dx * (r * 0.55), cy - dy * (r * 0.55), cx + dx * (r * 1.02), cy + dy * (r * 1.02), if (small) 7.0 else 9.5, p.knob_cap);
            g.line(cx - dx * (r * 0.45), cy - dy * (r * 0.45), cx + dx * (r * 0.98), cy + dy * (r * 0.98), if (small) 2.2 else 3.0, p.knob_pointer);
            g.disc(cx, cy, if (small) 4.0 else 5.5, p.trim, 1);
        },
        .modern_arc => {
            // Sleek Symbiosis modern arc dial with dark inner core.
            g.disc(cx, cy + 1, r * 0.76, 0x0a0c10, 0.5);
            g.disc(cx, cy, r * 0.68, p.well, 1);
            g.knob(x, y, small, from, value, p.line, accent);
            g.line(cx + dx * (r * 0.22), cy + dy * (r * 0.22), cx + dx * (r * 0.64), cy + dy * (r * 0.64), if (small) 2.0 else 2.6, accent);
        },
    }
}
