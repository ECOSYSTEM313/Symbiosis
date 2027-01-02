//! The OLED shows actual knob values and the rack's peak meter. It never
//! reads delay buffers or aliases the circuit state on the audio thread.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");

pub const Device = enum {
    drive,
    metal,
    delay,

    const black = 0x06080d;
    const dim = 0x8394a5;
    const white = 0xe5ebf2;
    const base = 0x12161e;
    const line = 0x2c3442;

    fn primary(f: Device) u32 {
        return if (f == .metal) 0xdafa60 else if (f == .drive) 0xff7851 else 0x39dfef;
    }
    fn second(f: Device) u32 {
        return if (f == .metal) 0xff547a else if (f == .drive) 0xffcb74 else 0xb496ff;
    }
    fn px(x: i32) f32 {
        return @floatFromInt(x * Screen.scale);
    }
    fn color(f: Device, label: []const u8) u32 {
        if (std.mem.startsWith(u8, label, "B ") or std.mem.eql(u8, label, "MIX") or std.mem.eql(u8, label, "LEVEL DB")) return f.second();
        return f.primary();
    }
    pub fn width(f: Device) i32 {
        return if (f != .delay) 600 else 750;
    }

    pub fn shell(f: Device, g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
        g.rect(x + 1, y + 1, w - 2, h - 2, base);
        g.frame(x + 2, y + 2, w - 4, h - 4, 0x303946);
        g.rect(x + 2, y + 2, w - 4, 20, 0x0a0e15);
        g.rect(x + 2, y + 21, w - 4, 1, line);
        g.rect(x + 2, y + 21, 70, 1, f.primary());
        g.rect(x + 2, y + 22, 2, h - 25, 0x242a33);
        g.rect(x + w - 4, y + 22, 2, h - 25, black);
    }
    pub fn heading(f: Device, g: *Screen, x: i32, y: i32, w: i32, off: bool, title: []const u8, caption: []const u8) void {
        const ink = if (off) @as(u32, dim) else f.primary();
        for (0..3) |i| {
            const dx = x + 7 + @as(i32, @intCast(i)) * 5;
            const up: i32 = if (i == 1) 4 else 7;
            g.rect(dx, y + up, 3, 22 - up * 2, if (i == 1) ink else f.second());
        }
        g.spaced(.value, x + 28, y + 3, if (off) dim else white, title, 2);
        if (w > 245) {
            g.rect(x + 115, y + 6, 1, 10, line);
            g.spaced(.small, x + 124, y + 5, ink, caption, 1);
        }
        if (w > 360) for (0..8) |j| {
            const start = x + w - 50 + @as(i32, @intCast(j)) * 5;
            g.line(px(start), px(y + 15), px(start + 4), px(y + 7), 3, if (j < 2) ink else line);
        };
    }

    pub fn select(f: Device, g: *Screen, x: i32, y: i32, label: []const u8, value: []const u8) void {
        const ink = f.color(label);
        g.center(.small, x + 50, y + 7, ink, label, 1);
        g.rect(x + 4, y + 17, 92, 27, black);
        g.frame(x + 4, y + 17, 92, 27, line);
        g.rect(x + 6, y + 19, 88, 23, Screen.mix(black, ink, 6, 100));
        for (0..4) |i| {
            const k: i32 = @intCast(i);
            g.rect(x + 9 + k, y + 30 - k, 1, 1 + k * 2, ink);
            g.rect(x + 90 - k, y + 30 - k, 1, 1 + k * 2, ink);
        }
        const face: Screen.Face = if (Screen.measure(.body, value, 0) > 69) .small else .body;
        g.center(face, x + 50, y + 30, white, value, 0);
    }
    pub fn control(f: Device, g: *Screen, x: i32, y: i32, label: []const u8, val: f32, turning: bool) void {
        const ink = f.color(label);
        const text = if (std.mem.eql(u8, label, "THRESH DB")) "THRESH" else if (std.mem.eql(u8, label, "RELEASE MS")) "REL MS" else style.fit(label, 8);
        g.center(.small, x + 25, y + 7, if (turning) ink else white, text, 0);
        const a = px(x + 25);
        const b = px(y + 31);
        const share = std.math.clamp(val, 0, 1);
        if (turning) g.glow(a, b, 42, ink, 0.38);
        g.disc(a, b + 3, 28, black, 0.9);
        g.disc(a, b, 26, 0x424d5e, 1);
        g.disc(a, b + 1, 24, 0x161b24, 1);
        g.disc(a, b - 2, 20, 0x222935, 1);
        for (0..25) |i| {
            const u = @as(f32, @floatFromInt(i)) / 24;
            const t = (u - 0.5) * 4.8;
            const dx = @sin(t);
            const dy = -@cos(t);
            g.stroke(a + 29 * dx, b + 29 * dy, a + 34 * dx, b + 34 * dy, 3.6, if (u <= share) ink else 0x354152, 1, false);
        }
        const angle = (share - 0.5) * 4.8;
        const dx = @sin(angle);
        const dy = -@cos(angle);
        g.stroke(a + 9 * dx, b + 9 * dy, a + 22 * dx, b + 22 * dy, 3, white, 1, true);
        g.disc(a + 31 * dx, b + 31 * dy, 3.1, white, 1);
    }

    fn meter(f: Device, g: *Screen, m: *const Module, x: i32, y: i32, w: i32) void {
        const peak: f32 = @bitCast(m.level.load(.monotonic));
        const signal = if (std.math.isFinite(peak)) std.math.clamp(peak, 0, 1) else 0;
        const n = @divTrunc(w - 1, 4);
        for (0..@intCast(n)) |i| {
            const j: i32 = @intCast(i);
            const active = @as(f32, @floatFromInt(j)) < @sqrt(signal) * @as(f32, @floatFromInt(n));
            g.rect(x + j * 4, y, 3, 4, if (!active) 0x28303b else if (j > n - 5) 0xff5568 else f.primary());
        }
    }
    fn screen(f: Device, g: *Screen, m: *const Module, x: i32, y: i32, w: i32) void {
        g.rect(x, y, w, 54, black);
        g.frame(x, y, w, 54, line);
        const rows = if (f == .metal) [2]usize{ 3, 4 } else if (f == .drive) [2]usize{ 5, 7 } else [2]usize{ 2, 8 };
        for (rows, 0..) |index, i| {
            const yy = y + 6 + @as(i32, @intCast(i)) * 20;
            const ink = if (i == 0) f.primary() else f.second();
            var buf: [24]u8 = undefined;
            const value = m.nearest(index);
            const label: []const u8 = if (f == .metal) (if (i == 0) "GAIN" else "TIGHT") else if (f == .drive) (if (i == 0) "DRIVE" else "RAIL") else if (i == 0) "A" else "B";
            g.text(.small, x + 6, yy + 1, ink, label);
            const text = if (f != .delay) style.print(&buf, "{d}%", .{value}) else if (value == 0) style.print(&buf, "{d} ms", .{m.nearest(index + 1)}) else m.about.params[index].labels.?[@intCast(value)];
            g.text(.body, x + w - 7 - Screen.measure(.body, text, 0), yy, white, text);
            const share: f32 = if (f != .delay) @as(f32, @floatFromInt(value)) * 0.01 else @as(f32, @floatFromInt(m.nearest(index + 2))) * 0.01;
            const n: i32 = @intFromFloat(@as(f32, @floatFromInt(w - 14)) * @min(share, 1));
            g.rect(x + 7, yy + 14, w - 14, 1, line);
            g.rect(x + 7, yy + 14, n, 1, ink);
        }
        f.meter(g, m, x + 7, y + 46, w - 14);
    }
    fn switchAt(f: Device, ui: *Ui, m: *const Module, x: i32, y: i32) void {
        const g = &ui.screen;
        const a = px(x);
        const b = px(y);
        const on = !m.off.load(.monotonic);
        const ink = if (on) f.primary() else @as(u32, 0x485360);
        if (on) g.glow(a, b, 48, ink, 0.4);
        g.disc(a, b + 2, 38, black, 1);
        g.disc(a, b, 35, ink, 1);
        g.disc(a, b, 31, black, 1);
        g.disc(a, b, 27, 0x596171, 1);
        g.disc(a, b - 2, 25, 0x969eac, 1);
        g.disc(a, b - 1, 24, 0x303746, 1);
        g.disc(a, b - 3, 21, 0x1b212c, 1);
        g.line(a - 9, b - 2, a + 9, b - 2, 4, ink);
        ui.hit(x - 20, y - 20, 40, 40, .{ .power = m.id });
    }

    fn row(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, indices: []const u8) void {
        var next = x;
        for (indices) |n| {
            panel.setting(ui, s, m, n, next, y);
            next += if (m.about.params[n].labels == null) @as(i32, 50) else 100;
        }
    }
    pub fn wide(f: Device, ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
        const g = &ui.screen;
        const right = x + f.width() - 148;
        if (f != .delay) {
            row(ui, s, m, x, y, &.{ 1, 0, 2, 3, 4, 5 });
            row(ui, s, m, x, y + 52, &.{ 6, 7, 8, 9, 10, 11, 12, 13, 14 });
        } else {
            row(ui, s, m, x, y, &.{ 1, 2, 3, 4, 5, 6, 0, 14, 13 });
            row(ui, s, m, x, y + 52, &.{ 7, 8, 9, 10, 11, 12, 15, 16, 17, 18 });
        }
        g.rect(right, y, 1, 102, line);
        f.screen(g, m, right + 8, y, 132);
        f.switchAt(ui, m, right + 34, y + 78);
        const on = !m.off.load(.monotonic);
        g.spaced(.small, right + 65, y + 72, if (on) f.primary() else dim, if (on) "ACTIVE" else "BYPASS", 1);
    }

    pub fn plate(f: Device, ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
        const g = &ui.screen;
        const left = x + @divTrunc(w - 300, 2);
        if (f != .delay) {
            row(ui, s, m, left, y + 30, &.{ 1, 0, 2 });
            row(ui, s, m, left, y + 89, &.{ 3, 4, 5, 6, 7, 8 });
            row(ui, s, m, left, y + 148, &.{ 9, 10, 11, 12, 13, 14 });
            // Stage names follow the physical signal order above.
            for (if (f == .metal) [_][]const u8{ "GATE", "CORE", "VOICE" } else [_][]const u8{ "INPUT", "CORE", "TONE" }, 0..) |name, i| {
                const at = left + @as(i32, @intCast(i)) * 100;
                g.center(.small, at + 50, y + 219, f.primary(), name, 2);
                if (i < 2) g.text(.body, at + 96, y + 212, dim, ">");
            }
        } else {
            row(ui, s, m, left, y + 26, &.{ 1, 2, 3, 4 });
            row(ui, s, m, left, y + 80, &.{ 7, 8, 9, 10 });
            row(ui, s, m, left, y + 134, &.{ 5, 6, 0, 11, 12 });
            row(ui, s, m, left, y + 188, &.{ 13, 14, 15, 16, 17, 18 });
        }
        g.rect(x + 4, y + 246, w - 8, 131, 0x0a0e15);
        g.rect(x + 4, y + 246, w - 8, 1, line);
        f.screen(g, m, x + 156, y + 257, 125);
        f.switchAt(ui, m, x + 319, y + 280);
        g.center(.small, x + 219, y + 330, if (m.off.load(.monotonic)) dim else f.primary(), if (m.off.load(.monotonic)) "BYPASS" else "ACTIVE", 2);
        g.center(.small, x + @divTrunc(w, 2), y + 365, dim, "S Y M B I O S I S", 1);
    }
    pub fn foot(f: Device, g: *Screen, x: i32, y: i32, w: i32) void {
        g.rect(x + 4, y + 130, w - 8, 43, 0x0a0e15);
        g.rect(x + 4, y + 130, w - 8, 1, line);
        const mid = x + @divTrunc(w, 2);
        g.center(.small, mid, y + 151, f.primary(), if (f == .metal) "GATE   /   CORE   /   VOICE" else if (f == .drive) "INPUT   /   CORE   /   EQ   /   OUT" else "ENGINE A   /   ENGINE B   /   MIX", 1);
    }
    pub fn jack(f: Device, g: *Screen, at: [2]i32, name: []const u8, output: bool, fits: bool) void {
        const x = px(at[0]);
        const y = px(at[1]);
        const ink = if (output) f.primary() else f.second();
        g.disc(x, y, 19, black, 1);
        g.disc(x, y, 16, ink, 1);
        g.disc(x, y, 13, 0x66717d, 1);
        g.disc(x, y, 10, black, 1);
        if (fits) g.glow(x, y, 24, ink, 0.8);
        g.center(.small, at[0], at[1] + 17, white, name, 0);
    }
};
