//! Control-thread navigation. The four pages address the same slots, channel
//! IDs and clip steps as the touch panel. No screen coordinates enter the queue.
const std = @import("std");
const Control = @import("control.zig");
const Panel = @import("panel.zig");
const Pad = @This();
pub const Key = enum { left, right, up, down, a, b, x, y, start, select, l, r };
pub const footer = 48;

cursor: [4]u4 = @splat(0),
shift: bool = false,
holding: ?Key = null,
again: u64 = 0,
quit: bool = false,

pub fn index(p: *const Pad, page: Panel.Page) u4 {
    return p.cursor[@backingInt(page)];
}
pub fn cancel(p: *Pad) void {
    p.shift = false;
    p.holding = null;
}
pub fn help(p: *const Pad, page: Panel.Page) []const u8 {
    if (p.shift) return "L/R track   Up/Dn master   B panic   Start exit";
    return switch (page) {
        .perform => "L/R tabs    Up/Dn track    A scene   X mute   Y clip",
        .controls => "L/R tabs  Up/Dn value   A switch   X/Y bank",
        .mixer => "Up/Dn fader   A track   B mute   X/Y bank",
        .steps => "Up/Dn pitch   A step   B seq   X/Y page",
    };
}
pub fn button(p: *Pad, panel: *Panel, q: *Control.Queue, v: *const Control.View, ns: u64, key: Key, down: bool) void {
    if (key == .select) {
        p.holding = null;
        p.shift = down;
        return;
    }
    if (!down) {
        if (p.holding == key) p.holding = null;
        return;
    }
    p.holding = switch (key) {
        .left, .right, .up, .down => key,
        else => null,
    };
    p.again = ns +| 320 * std.time.ns_per_ms;
    p.press(panel, q, v, ns, key);
}
pub fn repeat(p: *Pad, panel: *Panel, q: *Control.Queue, v: *const Control.View, ns: u64) void {
    const key = p.holding orelse return;
    if (ns < p.again) return;
    // Missed UI ticks must never become a burst of commands.
    p.again = ns +| 68 * std.time.ns_per_ms;
    p.press(panel, q, v, ns, key);
}
fn press(p: *Pad, panel: *Panel, q: *Control.Queue, v: *const Control.View, ns: u64, key: Key) void {
    const link = q.link(.panel);
    const by: i8 = if (key == .up or key == .right or key == .y) 1 else -1;
    if (p.shift) {
        switch (key) {
            .start => p.quit = true,
            .b => q.push(link, ns, .panic),
            .l => q.push(link, ns, .previous),
            .r => q.push(link, ns, .next),
            .up, .down => q.push(link, ns, .{ .nudge = .{ .id = v.master, .steps = by } }),
            .left, .right => q.push(link, ns, .{ .nudge = .{ .id = v.channel, .steps = by } }),
            else => {},
        }
        return;
    }
    if (key == .start) return q.push(link, ns, .toggle);
    if (key == .l or key == .r) {
        const current: u2 = @backingInt(panel.page);
        panel.page = @fromBackingInt(if (key == .l) current -% 1 else current +% 1);
        return;
    }
    const focus = &p.cursor[@backingInt(panel.page)];
    if (key == .left or key == .right) {
        focus.* = if (key == .right) focus.* +% 1 else focus.* -% 1;
        if (panel.page == .controls or panel.page == .mixer) focus.* &= 7;
        return;
    }
    const i: u3 = @truncate(focus.*);
    switch (panel.page) {
        .perform => switch (key) {
            .up => q.push(link, ns, .previous),
            .down => q.push(link, ns, .next),
            .a => if (v.scenes >> focus.* & 1 != 0) q.push(link, ns, .{ .scene = focus.* }),
            .b => q.push(link, ns, .stop),
            .x => q.push(link, ns, .{ .mute = v.channel }),
            .y => q.push(link, ns, .launch),
            else => {},
        },
        .controls => switch (key) {
            .x, .y => q.push(link, ns, .{ .surface_bank = if (key == .x) v.surface_bank -% 1 else v.surface_bank +% 1 }),
            .up, .down, .a => {
                const slot = v.slots[i];
                if (!slot.active) return;
                // Buttons change only on a deliberate edge.
                if ((key == .a) != (slot.kind == .button)) return;
                const value: u8 = if (key == .a) (if (slot.value >= 64) @as(u8, 0) else 127) else @intCast(std.math.clamp(@as(i16, slot.value) + by, 0, 127));
                q.push(link, ns, .{ .parameter = .{ .bank = v.surface_bank, .slot = i, .value = value } });
            },
            .b => q.push(link, ns, .stop),
            else => {},
        },
        .mixer => {
            if (key == .x or key == .y) return q.push(link, ns, .{ .mix_bank = by });
            const id = v.strips[i].id;
            if (id == 0) return;
            switch (key) {
                .up, .down => q.push(link, ns, .{ .nudge = .{ .id = id, .steps = by } }),
                .a => q.push(link, ns, .{ .select = id }),
                .b => q.push(link, ns, .{ .mute = id }),
                else => {},
            }
        },
        .steps => {
            if (!v.steps.available) return;
            switch (key) {
                .up, .down => q.push(link, ns, .{ .lane = by }),
                .a => if (v.steps.valid >> focus.* & 1 != 0) q.push(link, ns, .{ .step = focus.* }),
                .b => q.push(link, ns, .sequence),
                .x, .y => q.push(link, ns, .{ .step_page = by }),
                else => {},
            }
        },
    }
}

test "handheld cursor toggles only valid notes, repeats navigation and never repeats a toggle" {
    var pad = Pad{};
    var panel = Panel{};
    var view = Control.View{ .steps = .{ .available = true, .valid = 2 } };
    var queue = Control.Queue{};
    pad.button(&panel, &queue, &view, 1, .l, true);
    try std.testing.expectEqual(Panel.Page.steps, panel.page);
    pad.button(&panel, &queue, &view, 2, .a, true);
    try std.testing.expect(queue.pop() == null);
    pad.button(&panel, &queue, &view, 3, .right, true);
    pad.button(&panel, &queue, &view, 4, .a, true);
    try std.testing.expectEqual(1, queue.pop().?.action.step);
    pad.repeat(&panel, &queue, &view, std.time.ns_per_s);
    try std.testing.expect(queue.pop() == null);
    pad.button(&panel, &queue, &view, 5, .right, true);
    pad.repeat(&panel, &queue, &view, std.time.ns_per_s);
    try std.testing.expectEqual(3, pad.index(.steps));
    pad.cancel();
    pad.repeat(&panel, &queue, &view, 2 * std.time.ns_per_s);
    try std.testing.expectEqual(3, pad.index(.steps));
    pad.button(&panel, &queue, &view, 6, .select, true);
    pad.button(&panel, &queue, &view, 7, .start, true);
    try std.testing.expect(pad.quit and queue.pop() == null);
    view.steps.available = false;
}

test "handheld D-pad controls clamp and use bank and channel identities" {
    var pad = Pad{};
    var panel = Panel{ .page = .controls };
    var view = Control.View{ .surface_bank = 3, .master = 22, .channel = 18 };
    view.slots[7] = .{ .active = true, .value = 127 };
    view.strips[0].id = 126;
    var queue = Control.Queue{};
    pad.button(&panel, &queue, &view, 1, .left, true);
    pad.button(&panel, &queue, &view, 2, .up, true);
    const a = queue.pop().?.action.parameter;
    try std.testing.expect(a.bank == 3 and a.slot == 7 and a.value == 127);
    pad.button(&panel, &queue, &view, 3, .y, true);
    try std.testing.expectEqual(0, queue.pop().?.action.surface_bank);
    pad.button(&panel, &queue, &view, 4, .r, true);
    pad.button(&panel, &queue, &view, 5, .b, true);
    try std.testing.expectEqual(126, queue.pop().?.action.mute);
    pad.button(&panel, &queue, &view, 6, .select, true);
    pad.button(&panel, &queue, &view, 7, .down, true);
    try std.testing.expectEqual(22, queue.pop().?.action.nudge.id);
    pad.button(&panel, &queue, &view, 8, .b, true);
    try std.testing.expect(queue.pop().?.action == .panic);
}
