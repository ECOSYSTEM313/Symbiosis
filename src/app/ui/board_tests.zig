//! Exercise the rendered hit regions through the same input path as the window.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const controls = Ui.Action{ .workspace = .controls };
const first = Ui.Action{ .board = .{ .value = .{ .bank = 0, .slot = 0 } } };

fn name(t: Test, what: Ui.Board.Press, text: []const u8) !void {
    try t.click(.{ .board = what });
    t.type_(text);
    _ = t.ui.key(t.s, '\r', .{});
}

test "make a bank from the device browser, name it, fill around an assignment, reorder and undo" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try t.click(controls);
    try expect(ui.view == .controls and !ui.low and !ui.side);
    const bank = &s.surface.banks[0];
    try name(t, .rename_bank, "Hands");
    try same("Hands", bank.name.text());
    try t.click(.{ .board = .{ .select = 3 } });
    const control = &bank.slots[3];
    const k = for (ui.hits[0..ui.count]) |h| {
        if (h.action == .board and h.action.board == .assign) break h.action.board.assign;
    } else return error.MissingDevice;
    try t.click(.{ .board = .{ .assign = k } });
    try equal(k.id, control.resolve(s).?.id);
    try equal(k.index, control.index);
    try t.click(.{ .board = .{ .kind = .fader } });
    try name(t, .rename, "Push");
    try name(t, .rename, "Rise");
    try t.click(.{ .board = .fill });
    try same("Rise", control.name.text());
    try expect(control.kind == .fader);
    for (&bank.slots, 0..) |*v, i| if (i != 3) try expect(v.id != k.id or v.index != k.index);
    try t.click(.{ .board = .{ .shift = 1 } });
    try same("Rise", bank.slots[4].name.text());
    try t.click(.{ .board = .clear });
    try equal(0, bank.slots[4].id);
    ui.command(s, .undo);
    try same("Rise", s.surface.banks[0].slots[4].name.text());
    try t.click(.{ .board = .{ .bank = 1 } });
    try t.gone(.{ .board = .{ .value = .{ .bank = 1, .slot = 4 } } });
}

test "learn takes a mixer fader without altering it, Esc cancels, MIDI map points at the real device" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const m = s.strip().channel;
    const before = m.get(0);
    ui.command(s, .controls_view);
    try t.click(.{ .board = .learn });
    try expect(ui.controls_page.learning != null and ui.view == .grid);
    try t.click(.{ .fader = m.id });
    try expect(ui.controls_page.learning == null and ui.view == .controls);
    const slot = &s.surface.banks[0].slots[0];
    try expect(slot.kind == .fader and slot.resolve(s) == m);
    try equal(before, m.get(0));
    try t.click(.{ .board = .learn });
    _ = ui.key(s, 27, .{});
    try expect(ui.view == .controls and ui.controls_page.learning == null);
    try t.click(.map);
    try t.click(first);
    try equal(m.id, ui.map.chosen.?.setting.id);
    try equal(0, ui.map.chosen.?.setting.index);
    try equal(before, m.get(0));
    try t.click(.view_lock);
    try expect(!ui.map.on and ui.map.chosen == null);
    try t.click(first);
    try expect(m.get(0) != before);
    try t.click(.view_lock);
    try t.click(.{ .board = .learn });
    ui.command(s, .map);
    try expect(ui.map.on and ui.controls_page.learning == null);
}

test "pinned controls capture gestures in Session and Grid, fit both windows, and keep playing when locked" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const selected = s.open;
    const channel = s.strip().channel;
    const launched = s.strip().launched;
    try t.click(controls);
    try expect(s.surface.banks[0].slots[0].bind(s, channel.id, 0));
    try t.click(.{ .board = .pin });
    try t.click(.{ .workspace = .session });
    const handle = try t.spot(.{ .board = .move });
    t.drag(handle, .{ -500, -500 });
    try expect(s.surface.x == 0 and s.surface.y == 0);
    try t.click(.{ .board = .fold });
    try t.gone(first);
    try t.click(.view_lock);
    try t.gone(.{ .board = .move });
    try t.gone(.{ .board = .hide });
    try t.click(.{ .board = .fold });
    const p = try t.spot(first);
    t.drag(p, .{ p[0], p[1] + 250 });
    try equal(channel.about.params[0].min, channel.get(0));
    try equal(launched, s.strip().launched);
    try equal(selected, s.open);
    try t.click(.{ .board = .{ .bubble_bank = 2 } });
    try t.gone(first);
    try t.click(.view_lock);
    try t.click(.{ .workspace = .studio });
    ui.screen.resize(1000, 640);
    try t.click(.{ .board = .{ .bubble_bank = 0 } });
    _ = try t.spot(first);
    try t.click(.{ .board = .expand });
    try expect(ui.view == .controls);
    try t.click(.view_lock);
    try t.gone(.{ .board = .learn });
    try t.gone(.{ .board = .clear });
    _ = try t.spot(first);
}

test "a new bank can link the selected macro in the rack and play it on the controls page" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const amp = try s.load(0, .{ .kind = .utility }, null);
    try t.click(controls);
    try t.click(.{ .board = .macros });
    const slots = &s.surface.banks[0].slots;
    const m = slots[0].resolve(s).?;
    for (slots, 0..) |*v, i| try expect(v.resolve(s) == m and v.index == i);
    try t.click(.{ .board = .link });
    try expect(ui.view == .grid and ui.reins.waits != null);
    Ui.devices.reveal(ui, s, amp.id);
    try t.click(.{ .knob = .{ .id = amp.id, .index = 0 } });
    try equal(m.id, s.patch.leader(amp.id, 0).?.from);
    try t.click(controls);
    try expect(ui.reins.waits == null);
    const at = try t.spot(first);
    t.drag(at, .{ at[0] + 200, at[1] });
    t.render(1);
    try equal(1000, m.get(0));
    try equal(@as(f32, @floatFromInt(amp.about.params[0].max)), amp.heard(0));
    try t.click(.{ .board = .{ .kind = .button } });
    try t.click(first);
    try equal(0, m.get(0));
    // Quick taps, which the system counts as two and three clicks, switch every time.
    for ([_]i32{ 1000, 0, 1000 }, 2..) |want, clicks| {
        ui.down(s, at[0], at[1], clicks);
        ui.up(s, at[0], at[1]);
        try equal(want, m.get(0));
    }
}

test "mixer banks keep master in reach and the step pads edit and launch a real clip" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    while (s.strips.items.len < 9) _ = try s.addTrack(.midi);
    s.pick(0);
    try t.click(controls);
    try t.click(.{ .board = .{ .page = .mixer } });
    try t.click(.{ .board = .{ .mix = 1 } });
    const m = s.strips.items[8].channel;
    try t.click(.{ .strip = 8 });
    try equal(8, s.open.strip);
    try t.click(.{ .choice = .{ .setting = .{ .id = m.id, .index = 2 }, .by = 1 } });
    try equal(1, m.get(2));
    for ([_]u32{ m.id, s.out.id }) |id| {
        const at = try t.spot(.{ .fader = id });
        t.drag(at, .{ at[0], at[1] + 600 });
        const module = s.patch.find(id).?;
        try equal(module.about.params[0].min, module.get(0));
    }
    try t.click(.{ .board = .{ .page = .steps } });
    try t.click(.new_clip);
    try t.click(.{ .board = .{ .sequence = .{ .step = 6 } } });
    try equal(1, s.slot().?.clip.count);
    try t.click(.{ .board = .launch });
    try equal(s.open.scene, s.strip().launched.?);
    try t.click(.{ .board = .{ .sequence = .{ .step = 6 } } });
    try equal(0, s.slot().?.clip.count);
    try t.click(.{ .board = .{ .clip = 1 } });
    try expect(s.slot() == null);
}

test "Controls protects hidden clips and tracks from keyboard edits and lock cancels macro learning" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const clip = s.opened().?.id();
    const n = s.strips.items.len;
    try t.click(controls);
    try t.click(.{ .board = .{ .select = 1 } });
    _ = ui.key(s, 0x7f, .{});
    try equal(clip, s.opened().?.id());
    try t.click(.{ .board = .{ .page = .mixer } });
    try t.click(.{ .strip = 0 });
    try t.click(.{ .board = .{ .page = .custom } });
    for ([_]Ui.Command{ .cut, .duplicate, .delete }) |command| {
        ui.command(s, command);
        try equal(n, s.strips.items.len);
        try equal(clip, s.opened().?.id());
    }
    try t.click(.{ .board = .macros });
    try t.click(.{ .board = .link });
    try expect(ui.reins.waits != null);
    ui.command(s, .view_lock);
    try expect(ui.view_locked and ui.reins.waits == null);
}
