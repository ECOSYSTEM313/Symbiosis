//! Volatile voice offsets. Neither opening the panel, editing a value nor
//! loading a preset sends MIDI. A disk snapshot cannot authorize a send.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Panel = @import("pro800.zig");
const style = @import("style.zig");
const violet = 0xbf9cff;
const amber = 0xffab55;

// Same per-voice cents as tolerance[] on the Symbiosis firmware branch.
const cents = [8][3]i8{
    .{ 2, 4, -45 },  .{ -6, -2, 75 }, .{ 5, 3, 18 },    .{ -1, -5, -48 },
    .{ -4, -1, 42 }, .{ 1, 5, -75 },  .{ -3, -6, -12 }, .{ 6, 2, 45 },
};
verified: bool = false,
amount: [2]u8 = .{ 0, 0 },
sent: ?[2]u8 = null,

pub const Press = union(enum) {
    change: struct { index: u1, step: i8 },
    preset: u2,
    send,
};
const choices = [4][2]u8{ .{ 0, 0 }, .{ 15, 10 }, .{ 35, 30 }, .{ 65, 60 } };

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    const st = &ui.preferences.pro;
    const v = &st.voices;
    switch (action) {
        .change => |change| {
            const value = &v.amount[change.index];
            value.* = @intCast(std.math.clamp(@as(i16, value.*) + change.step, 0, 100));
        },
        .preset => |i| v.amount = choices[i],
        .send => {
            if (!v.verified or st.waiting != null) return;
            const ports = st.ports orelse return;
            const midi = ui.midi orelse return;
            if (!@import("console.zig").canChange(ui, s)) {
                ui.status = "Stop transport and recording before sending both trims.";
                return;
            }
            var values: [2]u14 = undefined;
            for (&values, v.amount) |*out, amount| out.* = @intCast((@as(u32, amount) * 16383 + 50) / 100);
            if (!midi.pro800Voices(ports, st.channel, values)) {
                ui.status = "Voice trims could not be queued. Check the PRO 800 USB connection.";
                return;
            }
            v.sent = v.amount;
            ui.status = "Both voice trims queued. They last until power off or the next send.";
        },
    }
}

pub fn draw(ui: *Ui) void {
    const v = &ui.preferences.pro.voices;
    const g = &ui.screen;
    const w = @divTrunc(g.w - 56, 2);
    const r = 52 + w;
    const inner = w - 32;
    var buf: [120]u8 = undefined;
    for ([_]i32{ 36, r }) |x| {
        g.rect(x - 16, 156, w, 432, style.deep);
        g.rect(x - 16, 156, w, 2, if (x == 36) violet else style.teal);
    }
    g.text(.body, 36, 177, violet, "VOICE VARIATION    /    SYMBIOSIS FIRMWARE");
    g.text(.small, 36, 205, style.dim, "Fixed offsets per voice. Each bank of four stays centered.");
    const step = @divTrunc(inner + 8, 4);
    for ([_][]const u8{ "ZERO", "SUBTLE", "WARM", "LOOSE" }, choices, 0..) |label, values, i| {
        Panel.button(ui, 36 + step * @as(i32, @intCast(i)), 237, step - 8, label, violet, std.meta.eql(v.amount, values), .{ .voice = .{ .preset = @intCast(i) } });
    }
    for ([_][]const u8{ "OSC A + B    /    up to 6 cents", "FILTER    /    up to 75 cents" }, v.amount, 0..) |label, amount, i| {
        const y: i32 = if (i == 0) 299 else 391;
        const color: u32 = if (i == 0) style.teal else amber;
        g.text(.body, 36, y, color, label);
        g.text(.body, 36 + inner - 52, y, color, style.print(&buf, "{d}%", .{amount}));
        g.rect(91, y + 45, inner - 110, 6, style.edge);
        g.rect(91, y + 45, @divTrunc((inner - 110) * amount, 100), 6, color);
        g.rect(88 + @divTrunc((inner - 110) * amount, 100), y + 40, 6, 16, style.bright);
        for (0..21) |index| {
            const j: i32 = @intCast(index);
            const x = 91 + @divTrunc((inner - 110) * j, 21);
            const end_x = 91 + @divTrunc((inner - 110) * (j + 1), 21);
            const change: i8 = @intCast(5 * j - amount);
            ui.hit(x, y + 28, end_x - x, 40, .{ .preferences = .{ .pro800 = .{ .voice = .{ .change = .{ .index = @intCast(i), .step = change } } } } });
        }
        for ([_]i8{ -5, 5 }) |delta| {
            Panel.button(ui, if (delta < 0) 36 else 36 + inner - 42, y + 30, 42, if (delta < 0) "-" else "+", color, false, .{ .voice = .{ .change = .{ .index = @intCast(i), .step = delta } } });
        }
    }
    const can_send = v.verified and ui.preferences.pro.waiting == null;
    g.text(.small, 36, 489, style.dim, if (!can_send) "First use READ A or B in SETUP on our firmware." else if (v.sent) |last| style.print(&buf, "Last queued     Osc {d}%     Filter {d}%", .{ last[0], last[1] }) else "These settings are a preview. Both start at zero on boot.");
    if (can_send) Panel.button(ui, 36, 527, inner, "SEND BOTH TRIMS", amber, false, .{ .voice = .send }) else Panel.button(ui, 36, 527, inner, "OPEN SETUP", style.teal, false, .{ .tab = .setup });

    g.text(.body, r, 177, style.teal, "PREVIEW    /    CENTS");
    const cw = @divTrunc(inner - 34, 3);
    for ([_][]const u8{ "OSC A", "OSC B", "FILTER" }, 0..) |label, j| g.center(.small, r + 34 + cw * @as(i32, @intCast(j)) + @divTrunc(cw, 2), 221, style.dim, label, 0);
    for (cents, 0..) |row, i| {
        const y = 248 + @as(i32, @intCast(i)) * 35;
        g.text(.small, r, y, style.dim, style.print(&buf, "{d}", .{i + 1}));
        for (row, 0..) |maximum, j| {
            const x = r + 34 + cw * @as(i32, @intCast(j)) + @divTrunc(cw, 2);
            const amount: i32 = v.amount[@intFromBool(j == 2)];
            const value = @as(i32, maximum) * amount;
            const range: i32 = if (j == 2) 75 else 6;
            const px = @divTrunc(value * (@divTrunc(cw, 2) - 9), 100 * range);
            const color: u32 = if (j == 2) amber else style.teal;
            g.center(.small, x, y + 6, if (value == 0) style.dim else style.bright, style.print(&buf, "{d:.2}", .{@as(f32, @floatFromInt(value)) / 100.0}), 0);
            g.rect(x - @divTrunc(cw, 2) + 8, y + 19, cw - 16, 2, style.edge);
            g.rect(x + @min(0, px), y + 18, @intCast(@abs(px)), 4, color);
            g.rect(x, y + 16, 1, 8, style.bright);
        }
    }
    g.text(.small, r, 550, style.dim, "Global until power off. Choose ZERO and send to reset.");
}
