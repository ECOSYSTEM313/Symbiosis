//! Loop Loom transport. The meter reads only the published audio-thread snapshot.
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Loom = @import("fx").LoopLoom;
const style = @import("style.zig");
const panel = @import("panel.zig");

pub const width = 640;
pub const Press = struct { id: u32, command: Loom.Command };

pub fn press(s: *const Session, action: Press) void {
    const m = s.patch.find(action.id) orelse return;
    if (m.state != .fx or m.state.fx.fx != .loop_loom) return;
    _ = m.state.fx.fx.loop_loom.state.post(action.command);
}

const mint = 0x64f3cc;
const coral = 0xff6479;
const ice = 0xa3bbe1;
const gold = 0xffc76c;
const night = 0x0a101b;

fn label(command: Loom.Command) []const u8 {
    return switch (command) {
        .record => "REC",
        .play => "PLAY",
        .dub => "DUB",
        .stop => "STOP",
        .undo => "UNDO",
        .clear => "CLEAR",
    };
}

fn transport(ui: *Ui, m: *const Module, v: *const Loom.Snapshot, x: i32, y: i32) void {
    const g = &ui.screen;
    const commands = [_]Loom.Command{ .record, .play, .dub, .stop, .undo, .clear };
    for (commands, 0..) |a, i| {
        const left = x + @as(i32, @intCast(i)) * 53;
        const active = switch (a) {
            .record => v.mode == .recording,
            .play => v.mode == .playing,
            .dub => v.mode == .overdub,
            .stop => v.mode == .stopped,
            else => false,
        };
        const enabled = switch (a) {
            .record => true,
            .stop, .clear => v.mode != .empty or v.pending != null,
            .undo => v.can_undo,
            .play, .dub => v.mode != .empty,
        };
        const armed = v.pending == a;
        const ink: u32 = if (!enabled) style.off else if (armed) gold else switch (a) {
            .record, .clear => coral,
            .play => mint,
            .dub => gold,
            else => ice,
        };
        const hot = active or armed;
        g.rect(left, y, 50, 35, if (hot) ink else 0x1e2839);
        g.frame(left, y, 50, 35, if (hot) ink else 0x344257);
        const color: u32 = if (hot) night else ink;
        if (a == .record) {
            g.disc(@floatFromInt((left + 25) * 2), @floatFromInt((y + 9) * 2), 7, color, 1);
        } else if (a == .stop) {
            g.rect(left + 22, y + 6, 7, 7, color);
        } else if (a == .play) {
            for (0..7) |j| {
                const n: i32 = @intCast(j);
                g.rect(left + 22 + n, y + 5 + @divTrunc(n, 2), 1, 9 - 2 * @divTrunc(n, 2), color);
            }
        } else {
            g.center(.body, left + 25, y + 9, color, switch (a) {
                .dub => "+",
                .undo => "<",
                else => "x",
            }, 0);
        }
        g.center(.small, left + 25, y + 24, color, label(a), 0);
        ui.hit(left, y, 50, 35, .{ .loop_loom = .{ .id = m.id, .command = a } });
    }
}

fn seconds(samples: u32, rate: f32) f32 {
    return @as(f32, @floatFromInt(samples)) / rate;
}

fn scope(g: *Screen, v: *const Loom.Snapshot, x: i32, y: i32, h: i32) void {
    const ink: u32 = if (v.pending != null) gold else switch (v.mode) {
        .recording => coral,
        .overdub => gold,
        .playing => mint,
        else => ice,
    };
    var buf: [40]u8 = undefined;
    const state = if (v.pending) |cmd| style.print(&buf, "{s} QUEUED", .{label(cmd)}) else switch (v.mode) {
        .empty => "READY",
        .recording => "RECORDING",
        .playing => "PLAYING",
        .overdub => "OVERDUB",
        .stopped => "STOPPED",
    };
    g.rect(x, y, 315, h, night);
    g.frame(x, y, 315, h, 0x31445a);
    g.rect(x + 9, y + 7, 5, 7, ink);
    g.spaced(.small, x + 20, y + 4, ink, state, 1);
    const duration = style.print(&buf, "{d:.2} / {d:.2} s", .{ seconds(if (v.mode == .recording) v.frames else v.cursor, v.rate), seconds(if (v.mode == .recording or v.frames == 0) v.capacity else v.frames, v.rate) });
    g.text(.body, x + 305 - Screen.measure(.body, duration, 0), y + 3, style.bright, duration);
    const mid = y + @divTrunc(h + 10, 2);
    const span = @divTrunc(h - 32, 2);
    for (0..13) |i| g.rect(x + 13 + @as(i32, @intCast(i)) * 24, mid - span, 1, 2 * span, 0x1b2d3b);
    for (v.trace, 0..) |a, i| {
        const size = @divTrunc(@as(i32, @intCast(a)) * span, 255);
        g.rect(x + 13 + @as(i32, @intCast(i)) * 3, mid - size, 2, 1 + 2 * size, if (a == 0) 0x38516a else ink);
    }
    const pos = if (v.mode == .recording) v.frames else v.cursor;
    const full = if (v.mode == .recording) v.capacity else v.frames;
    const step: i32 = @intCast((@as(u64, @min(pos, full)) * 296) / @max(1, full));
    g.rect(x + 9, y + h - 7, 297, 2, 0x293647);
    g.rect(x + 9, y + h - 7, step, 2, ink);
    g.rect(x + 8 + step, y + h - 9, 3, 6, ink);
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, lines: i32) void {
    const view = m.state.fx.fx.loop_loom.state.snapshot();
    const h = if (lines >= 3) @as(i32, 156) else 103;
    const g = &ui.screen;
    g.rect(x, y, width, h, 0x131c29);
    scope(g, &view, x + 4, y + 1, h - 40);
    transport(ui, m, &view, x + 4, y + h - 36);
    g.rect(x + 324, y + 1, 1, h - 2, 0x344257);
    const right = x + 331;
    const row = y + @divTrunc(h - 102, 2);
    for (0..3) |i| panel.setting(ui, s, m, i, right + @as(i32, @intCast(i)) * 100, row);
    for (0..4) |i| panel.setting(ui, s, m, 3 + i, right + @as(i32, @intCast(i)) * 50, row + 52);
    g.rect(right + 205, row + 55, 92, 43, night);
    g.center(.small, right + 251, row + 66, ice, "TAKE", 2);
    g.center(.small, right + 251, row + 85, if (view.can_undo) gold else mint, if (view.can_undo) "UNDO READY" else if (view.frames > 0) "BASE" else "EMPTY", 0);
}

test "Loop Loom panel sends transport gestures to the rack and shows the captured take" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const m = try t.s.load(0, .{ .kind = .loop_loom }, null);
    t.ui.tab = .devices;
    t.ui.low = true;
    t.ui.master = false;
    Ui.devices.reveal(t.ui, t.s, m.id);
    const commands = [_]Loom.Command{ .record, .play, .dub, .undo, .stop, .clear };
    const expected = [_]Loom.Mode{ .recording, .playing, .overdub, .playing, .stopped, .empty };
    for (commands, expected) |command, mode| {
        try t.click(.{ .loop_loom = .{ .id = m.id, .command = command } });
        t.render(3);
        const v = m.state.fx.fx.loop_loom.state.snapshot();
        try @import("std").testing.expectEqual(mode, v.mode);
        try @import("std").testing.expect((v.frames != 0) == (mode != .empty));
        try @import("std").testing.expect(v.can_undo == (command == .dub));
    }
}
