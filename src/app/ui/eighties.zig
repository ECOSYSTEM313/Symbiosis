//! 1980s processors. All coordinates here are in rack points except the
//! antialiased primitives. The normal panel grid owns interaction and cables.
const std = @import("std");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const Self = @This();

metal: u32,
paint: u32,
glass: u32,
legend: []const u8,
badge: []const u8,

pub fn forKind(k: Module.Kind) ?Self {
    return switch (k) {
        .ecofx4 => face(0x2b3041, 0xe590bc, 0x7bf8da, "FOUR PROCESSOR MATRIX", "ECOFX 4"),
        .harmonize80 => face(0x1c344d, 0x6ecafa, 0x9ef8c6, "STEREO PITCH PROCESSOR", "HARMONIZE 80"),
        .copper_air80 => face(0x393d49, 0xebb569, 0xffca80, "BBD STEREO CHORUS", "COPPER AIR 80"),
        .dusk_choir80 => face(0x302d4a, 0xc2a6ff, 0x85eefb, "DIGITAL ENSEMBLE", "DUSK CHOIR 80"),
        .cut_bloom80 => face(0x383137, 0xff7759, 0xffaf61, "GATED AMBIENCE", "CUT BLOOM 80"),
        .reel_mist80 => face(0x362935, 0xfc6095, 0xff935c, "MEMORY SAMPLER", "REEL MIST 80"),
        .vesper80 => face(0x292c33, 0xf1c56f, 0xffad65, "DIGITAL REVERBERATOR", "VESPER R12"),
        .board_split => face(0x29372e, 0xffcf73, 0x9cf8af, "DUAL AMP SEND", "BOARD SPLIT"),
        .board_return => face(0x332a2e, 0xffb880, 0x9cf8af, "STEREO MIXER", "BOARD RETURN"),
        .velvet_sky80 => face(0x282437, 0xe1b788, 0x93eae6, "STEREO ENSEMBLE", "VELVET SKY 80"),
        .arc_flange80 => face(0x26314b, 0xf299ca, 0x71f4f8, "CLOCKED STEREO DELAY", "ARC FLANGE 80"),
        .tide_relay80 => face(0x242933, 0xf69156, 0xa7e94b, "DYNAMIC ECHO SYSTEM", "TIDE RELAY 80"),
        .horizon80 => face(0x203c40, 0x62e0d7, 0x99ffb6, "DYNAMIC DELAY", "HORIZON T14"),
        .canal_loop80 => face(0x253843, 0xf2d368, 0x92fff0, "SAMPLING DELAY", "CANAL LOOP 80"),
        .glass_nave80 => face(0x263145, 0xff946b, 0x76e8fe, "SPATIAL REVERBERATOR", "GLASS NAVE 80"),
        else => null,
    };
}
fn face(metal: u32, paint: u32, glass: u32, legend: []const u8, badge: []const u8) Self {
    return .{ .metal = metal, .paint = paint, .glass = glass, .legend = legend, .badge = badge };
}
const black = 0x090b11;
const white = 0xf1f2ed;
fn px(n: i32) f32 {
    return @floatFromInt(n * Screen.scale);
}
fn bolt(g: *Screen, x: i32, y: i32) void {
    g.disc(px(x), px(y) + 1, 6.5, 0x787d83, 1);
    g.disc(px(x), px(y), 6, black, 1);
    g.disc(px(x), px(y), 4.5, 0x525664, 1);
    g.line(px(x) - 2.5, px(y) + 2, px(x) + 2.5, px(y) - 2, 1.8, black);
}
pub fn panel(f: Self, g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    g.rect(x + 1, y + 1, w - 2, h - 2, f.metal);
    g.rect(x + 1, y + 1, w - 2, 21, Screen.mix(f.metal, black, 6, 10));
    g.rect(x + 1, y + 1, w - 2, 1, Screen.mix(f.metal, white, 3, 10));
    g.rect(x + 1, y + 21, w - 2, 1, black);
    g.rect(x + 1, y + 22, w - 2, 1, Screen.mix(f.metal, white, 2, 10));
    // Anodized rails and a rolled lower lip.
    for ([_]i32{ x + 1, x + w - 4 }) |a| {
        g.rect(a, y + 23, 3, h - 25, black);
        g.rect(a + 1, y + 23, 1, h - 25, Screen.mix(f.metal, white, 2, 10));
    }
    g.rect(x + 1, y + h - 3, w - 2, 2, black);
    g.rect(x + 1, y + h - 4, w - 2, 1, Screen.mix(f.metal, white, 1, 10));
}
pub fn title(f: Self, g: *Screen, m: *const Module, x: i32, y: i32, w: i32, focused: bool) void {
    const ink: u32 = if (m.off.load(.monotonic)) 0x828590 else f.paint;
    var left = x + 7;
    if (w >= 126) {
        // Slanted bars printed on the metal just before the model name.
        for (0..3) |i| {
            const a = px(left + @as(i32, @intCast(i)) * 4);
            g.stroke(a, px(y + 16), a + 7, px(y + 6), 5, ink, 1, false);
        }
        left += 20;
    }
    const text = style.fit(f.badge, style.body(x + w - left - 2));
    const space: i32 = if (Screen.measure(.body, text, 1) < x + w - left - 4) 1 else 0;
    g.spaced(.body, left + 1, y + 5, black, text, space);
    g.spaced(.body, left, y + 4, if (focused) white else ink, text, space);
    left += Screen.measure(.body, text, space) + 10;
    if (left + Screen.measure(.small, f.legend, 0) < x + w - 6) {
        g.rect(left - 5, y + 6, 1, 10, 0x686975);
        g.text(.small, left, y + 5, 0xc3c5c8, f.legend);
        left += Screen.measure(.small, f.legend, 0) + 7;
    }
    if (left + 34 < x + w) {
        const slots = @min(21, @divTrunc(x + w - left - 6, 4));
        const peak: f32 = @bitCast(m.level.load(.monotonic));
        const light = @as(i32, @intFromFloat(@sqrt(std.math.clamp(if (std.math.isFinite(peak)) peak else 0, 0, 1)) * @as(f32, @floatFromInt(slots))));
        for (0..@intCast(slots)) |i| {
            const k: i32 = @intCast(i);
            const col: u32 = if (k >= slots - 2) 0xff5444 else if (k >= slots - 5) 0xffc050 else f.glass;
            g.rect(x + w - 6 - 4 * (slots - k), y + 8, 3, 7, if (k < light) col else Screen.mix(black, col, 16, 100));
        }
    }
}
fn number(g: *Screen, x: i32, y: i32, num: u8, col: u32) void {
    const digits = [_]u8{ 0x3f, 0x06, 0x5b, 0x4f, 0x66, 0x6d, 0x7d, 0x07, 0x7f, 0x6f };
    const segments = [_][4]i32{ .{ 1, 0, 5, 1 }, .{ 6, 1, 1, 5 }, .{ 6, 7, 1, 5 }, .{ 1, 12, 5, 1 }, .{ 0, 7, 1, 5 }, .{ 0, 1, 1, 5 }, .{ 1, 6, 5, 1 } };
    for (segments, 0..) |s, i| g.rect(x + s[0], y + s[1], s[2], s[3], if (digits[num] & (@as(u8, 1) << @intCast(i)) != 0) col else Screen.mix(black, col, 12, 100));
}
fn readout(f: Self, g: *Screen, m: *const Module, x: i32, y: i32, w: i32) void {
    if (w < 83) return;
    const display_w = @min(w, 210);
    const start = x + @divTrunc(w - display_w, 2);
    const active = !m.off.load(.monotonic);
    const led: u32 = if (active) f.glass else 0x66706d;
    const mode: u8 = @intCast(m.nearest(0) + 1);
    const amount: u8 = @intCast(m.nearest(m.settingIndex("MIX").?));
    g.rect(start, y, display_w, 25, black);
    g.frame(start, y, display_w, 25, 0x595b62);
    g.rect(start + 2, y + 2, display_w - 4, 21, Screen.mix(black, led, 5, 100));
    g.text(.small, start + 7, y + 7, led, "PG");
    number(g, start + 24, y + 6, mode / 10, led);
    number(g, start + 33, y + 6, mode % 10, led);
    var buf: [16]u8 = undefined;
    const value = style.print(&buf, "{d}%", .{amount});
    g.center(.small, start + display_w - 20, y + 12, led, value, 0);
    if (display_w >= 112) g.text(.small, start + display_w - 59, y + 7, led, "MIX");
    if (m.kind == .tide_relay80 and display_w >= 205) {
        // Show the stored base time even when CV or the LFO is moving a tap.
        // With clock sync engaged the division takes precedence over TIME MS.
        const sync = m.settingIndex("SYNC").?;
        const beat: usize = @intCast(m.nearest(sync));
        g.rect(start + 46, y + 4, 1, 17, 0x3f4b3c);
        if (beat == 0) {
            var ms: u32 = @intCast(m.nearest(m.settingIndex("TIME MS").?));
            for (0..4) |i| {
                number(g, start + 85 - 9 * @as(i32, @intCast(i)), y + 6, @intCast(ms % 10), led);
                ms /= 10;
            }
            g.text(.small, start + 97, y + 7, led, "MS");
        } else {
            g.text(.small, start + 56, y + 7, led, "SYNC");
            g.text(.body, start + 88, y + 6, led, m.about.params[sync].labels.?[beat]);
        }
        const hold = m.nearest(m.settingIndex("HOLD").?) != 0;
        g.rect(start + 122, y + 6, 22, 13, if (hold and active) f.paint else 0x293126);
        g.center(.small, start + 133, y + 12, if (hold and active) black else 0x919781, "HLD", 0);
    } else if (display_w >= 135) {
        const n = @divTrunc(display_w - 112, 3);
        const lit = @divTrunc(n * @as(i32, amount) + 50, 100);
        for (0..@intCast(n)) |i| {
            const j: i32 = @intCast(i);
            const h: i32 = 4 + @divTrunc(j * 10, n);
            g.rect(start + 46 + j * 3, y + 19 - h, 2, h, if (j < lit) led else Screen.mix(black, led, 14, 100));
        }
    }
}
pub fn sockets(f: Self, g: *Screen, m: *const Module, x: i32, y: i32, w: i32, h: i32, plate: bool) void {
    const foot = y + h - if (plate) @as(i32, 140) else 44;
    g.rect(x + 4, foot, w - 8, y + h - foot - 4, Screen.mix(f.metal, black, 42, 100));
    g.rect(x + 4, foot, w - 8, 1, black);
    g.rect(x + 4, foot + 1, w - 8, 1, f.paint);
    if (plate) {
        f.readout(g, m, x + 12, foot + 6, w - 24);
        g.center(.small, x + @divTrunc(w, 2), y + h - 13, f.paint, "SYMBIOSIS", 2);
        bolt(g, x + 12, y + h - 13);
        bolt(g, x + w - 12, y + h - 13);
    } else {
        const inputs: i32 = @intCast(m.about.in.len);
        const outputs: i32 = @intCast(m.about.out.len);
        f.readout(g, m, x + inputs * 50 + 9, foot + 8, w - (inputs + outputs) * 50 - 18);
        bolt(g, x + 9, foot + 31);
        bolt(g, x + w - 9, foot + 31);
    }
}
pub fn jack(f: Self, g: *Screen, at: [2]i32, name: []const u8, output: bool, fits: bool) void {
    const x = px(at[0]);
    const y = px(at[1]);
    const col: u32 = if (fits) white else if (output) f.paint else 0xb6bfc5;
    g.disc(x, y + 2, 19, black, 1);
    g.disc(x, y, 17, col, 1);
    g.disc(x, y + 1, 15, 0x595c64, 1);
    g.disc(x, y, 12, 0xe3c498, 1);
    g.disc(x, y, 10, black, 1);
    g.disc(x, y - 1, 6, if (fits) f.glass else 0x24252c, 1);
    if (fits) g.glow(x, y, 23, f.glass, 0.53);
    g.center(.small, at[0], at[1] + 17, col, name, 0);
}
pub fn select(f: Self, g: *Screen, x: i32, y: i32, label: []const u8, value: []const u8) void {
    g.center(.small, x + 50, y + 8, f.paint, label, 0);
    g.rect(x + 2, y + 17, 96, 28, black);
    g.frame(x + 2, y + 17, 96, 28, 0x616673);
    g.rect(x + 4, y + 19, 92, 24, Screen.mix(black, f.glass, 6, 100));
    for (0..2) |i| {
        const k: i32 = @intCast(i);
        const l = x + 5 + 79 * k;
        g.rect(l, y + 20, 11, 22, 0x343940);
        g.rect(l, y + 20, 11, 1, 0x7a7f82);
        for (0..4) |a| {
            const j: i32 = @intCast(a);
            const pos = if (k == 0) l + 3 + j else l + 6 - j;
            g.rect(pos, y + 30 - j, 1, 2 * j + 1, f.paint);
        }
    }
    const fit = lcd(value);
    g.center(.small, x + 50, y + 31, f.glass, fit, 0);
}
pub fn control(f: Self, g: *Screen, x: i32, y: i32, label: []const u8, val: f32, hot: bool, main: bool) void {
    const col: u32 = if (hot) f.glass else if (main) f.paint else white;
    g.center(.small, x + 25, y + 8, col, style.fit(label, 8), 0);
    const cx = px(x + 25);
    const cy = px(y + 31);
    const start = -std.math.pi * 0.77;
    const span = std.math.tau * 0.77;
    const turn = std.math.clamp(val, 0, 1);
    // Fixed index marks and an actual pointer. The ring is not a progress arc.
    for (0..11) |i| {
        const a: f32 = start + span * (@as(f32, @floatFromInt(i)) * 0.1);
        const ox = @sin(a);
        const oy = -@cos(a);
        const r: f32 = if (i % 5 == 0) 35 else 32;
        g.stroke(cx + 29 * ox, cy + 29 * oy, cx + r * ox, cy + r * oy, if (i % 5 == 0) 2.2 else 1.6, if (i % 5 == 0) col else 0x9497a0, 1, false);
    }
    g.disc(cx + 1, cy + 3, 26, black, 0.87);
    g.disc(cx, cy, 25, if (main) f.paint else 0x171920, 1);
    g.disc(cx, cy - 1, 22, 0x787a80, 1);
    g.disc(cx, cy + 1, 22, 0x15181f, 1);
    g.disc(cx, cy - 1, 19, 0x333640, 1);
    g.disc(cx, cy + 1, 17, 0x24262d, 1);
    const a: f32 = start + turn * span;
    const ox = @sin(a);
    const oy = -@cos(a);
    g.line(cx + 5 * ox, cy + 5 * oy, cx + 23 * ox, cy + 23 * oy, 3.9, if (main) f.paint else white);
}

// Leave the two arrow keycaps clear on a twelve-character display.
fn lcd(value: []const u8) []const u8 {
    if (value.len <= 11) return value;
    const short = [_][2][]const u8{
        .{ "Moving Walls", "Move Walls" },
        .{ "Sixteen Bands", "16 Bands" },
        .{ "Reverse Field", "Rev Field" },
        .{ "Paired Sends", "Pair Sends" },
        .{ "Infinite Glass", "Inf Glass" },
        .{ "Computer Voice", "Comp Voice" },
        .{ "Stereo Control", "Stereo Ctrl" },
    };
    for (short) |pair| if (std.mem.eql(u8, value, pair[0])) return pair[1];
    return style.fit(value, 11);
}
