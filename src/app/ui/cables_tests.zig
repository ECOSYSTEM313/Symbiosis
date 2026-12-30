const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Cable = @import("../../rack/patch.zig").Cable;
const fake = @import("../../rack/plugin/fake.zig");
const Test = @import("tests.zig").Test;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const row = Session.rows - 2;

fn rack() !Test {
    const t = try Test.init();
    t.ui.screen.resize(1000, 640);
    t.ui.low = false;
    t.ui.side = false;
    t.ui.view = .rack;
    return t;
}
fn outlet(m: *const Module, index: u8) Ui.Action {
    return .{ .jack = .{ .id = m.id, .output = true, .index = index } };
}
fn knob(m: *const Module, index: usize) Ui.Action {
    return .{ .knob = .{ .id = m.id, .index = index } };
}
fn click(t: Test, what: Ui.Cables.Press) !void {
    try t.click(.{ .cables = what });
}
fn last(s: *const Session) Cable {
    return s.patch.cables.items[s.patch.cables.items.len - 1];
}

test "rack cables connect a CV output to a knob, show depth and edit by endpoint through undo" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const lfo = try s.addModule(.lfo, row);
    const env = try s.addModule(.adsr, row);
    const input = try s.addModule(.cv_in, row + 1);
    Ui.rack.reveal(ui, s, lfo.id);
    const before = s.patch.cables.items.len;
    // A fixed hardware setting is ineligible even if the drag comes from CV.
    try t.pull(outlet(lfo, 0), knob(input, 0));
    try equal(before, s.patch.cables.items.len);
    const base = env.get(2);
    const output = try t.spot(outlet(lfo, 0));
    const destination = try t.spot(knob(env, 2));
    ui.down(s, output[0], output[1], 1);
    ui.move(s, destination[0], destination[1]);
    ui.draw(s);
    try expect(ui.drag == .cable and ui.drag.cable.cv);
    ui.up(s, destination[0], destination[1]);
    try equal(before + 1, s.patch.cables.items.len);
    const c = last(s);
    try equal(env.cvInput(2).?, c.input);
    try equal(lfo.id, c.from);
    try equal(env.id, c.to);
    try equal(base, env.get(2));
    try equal(100, c.depth);
    try expect(!c.muted);
    // Hardware CV can address a choice as well as an ordinary knob.
    try t.pull(outlet(input, 2), .{ .choice = .{ .setting = .{ .id = lfo.id, .index = 0 }, .by = 1 } });
    try equal(before + 2, s.patch.cables.items.len);
    const second = last(s);
    try equal(lfo.cvInput(0).?, second.input);
    try equal(input.id, second.from);
    try click(t, .{ .inspect = c });
    try expect(Ui.Cables.active(ui));
    try equal(.parameters, ui.cables.filter);
    try click(t, .{ .subtract = c });
    const by = s.patch.cables.items[before];
    try equal(95, by.depth);
    const at = try t.spot(.{ .cables = .{ .depth = by } });
    ui.down(s, at[0], at[1], 1);
    ui.move(s, at[0], at[1] + 144);
    try equal(-49, s.patch.cables.items[before].depth);
    ui.fine = true;
    for (1..6) |i| ui.move(s, at[0], at[1] + 144 + @as(i32, @intCast(i)));
    try equal(-50, s.patch.cables.items[before].depth);
    ui.fine = false;
    // Losing focus ends the gesture without applying a synthetic movement.
    ui.up(s, -1, -1);
    const negative = s.patch.cables.items[before];
    try equal(-50, negative.depth);
    ui.command(s, .undo);
    try equal(by, s.patch.cables.items[before]);
    ui.command(s, .redo);
    try equal(negative, s.patch.cables.items[before]);
    try click(t, .{ .toggle = negative });
    const muted = s.patch.cables.items[before];
    try expect(muted.muted);
    try equal(-50, muted.depth);
    try equal(second, last(s));
    try click(t, .{ .remove = muted });
    try equal(second, last(s));
    try equal(before + 1, s.patch.cables.items.len);
    // A stale hit cannot operate on the next cable, now at the old index.
    Ui.Cables.press(ui, s, .{ .toggle = muted }, 0, 0, false);
    try equal(second, last(s));
    ui.command(s, .undo);
    try equal(before + 2, s.patch.cables.items.len);
    try equal(muted, s.patch.cables.items[before]);
    try click(t, .{ .toggle = muted });
    try equal(negative, s.patch.cables.items[before]);
    try t.press(.{ .cables = .{ .depth = negative } }, 2);
    try equal(c, s.patch.cables.items[before]);
    try click(t, .list);
    try expect(!Ui.Cables.active(ui) and !ui.side);
}

test "rack cables keep signed depth between knobs and reset depth when moved to a native input" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const lfo = try s.addModule(.lfo, row);
    const env = try s.addModule(.adsr, row);
    Ui.rack.reveal(t.ui, s, lfo.id);
    const cable = Cable{ .from = lfo.id, .output = 0, .to = env.id, .input = env.cvInput(2).?, .muted = true, .depth = -30 };
    try s.connect(cable);
    const count = s.patch.cables.items.len;
    try t.pull(.{ .cables = .{ .inspect = cable } }, knob(env, 3));
    const moved = last(s);
    try equal(env.cvInput(3).?, moved.input);
    try equal(cable.depth, moved.depth);
    try expect(moved.muted);
    try t.pull(.{ .cables = .{ .inspect = moved } }, .{ .jack = .{ .id = env.id, .output = false, .index = 0 } });
    try equal(count, s.patch.cables.items.len);
    try equal(0, last(s).input);
    try equal(100, last(s).depth);
    try expect(last(s).muted);
    try expect(!Ui.Cables.active(t.ui));
}

test "rack cables do not write momentary CV into a knob or choice during an edit" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const lfo = try s.addModule(.lfo, row);
    const env = try s.addModule(.adsr, row);
    Ui.rack.reveal(t.ui, s, lfo.id);
    env.modulate(2, 0.3);
    try equal(80, env.nearest(2));
    const p = try t.spot(knob(env, 2));
    t.drag(p, .{ p[0], p[1] - 18 });
    try equal(60, env.get(2));
    lfo.modulate(0, 1);
    try expect(lfo.nearest(0) != lfo.get(0));
    try t.click(.{ .choice = .{ .setting = .{ .id = lfo.id, .index = 0 }, .by = 1 } });
    try equal(1, lfo.get(0));
}

test "rack cables hide plug-in wires without muting, and keep native jacks and the patch bay usable" {
    try fake.reset();
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const plug = try s.addPlugin(&fake.entry(.clap, .wide), row);
    const env = try s.addModule(.adsr, row + 1);
    const lfo = try s.addModule(.lfo, row + 1);
    const wire = Cable{ .from = plug.id, .output = 0, .to = env.id, .input = 0 };
    try s.connect(wire);
    Ui.rack.reveal(ui, s, plug.id);
    const before = s.patch.cables.items.len;
    try click(t, .visibility);
    try expect(!ui.cables.visible(plug, env) and !ui.cables.visible(env, plug));
    try expect(ui.cables.visible(env, lfo));
    try equal(wire, last(s));
    try click(t, .list);
    try click(t, .{ .filter = .plugins });
    try click(t, .{ .toggle = wire });
    const muted = last(s);
    try expect(muted.muted);
    try t.gone(.{ .cables = .{ .depth = muted } });
    try click(t, .visibility);
    try expect(ui.cables.visible(plug, env));
    try equal(muted, last(s));
    try click(t, .{ .source = muted });
    try t.click(.{ .bay = .{ .open = plug.id } });
    ui.draw(s);
    try expect(!ui.cables.open and ui.bay.of == plug.id);
    try click(t, .list);
    try expect(Ui.Cables.active(ui) and ui.bay.of == null);
    _ = ui.key(s, 27, .{});
    try expect(!ui.cables.open);
    try equal(before, s.patch.cables.items.len);
    Ui.rack.reveal(ui, s, lfo.id);
    try t.pull(.{ .jack = .{ .id = env.id, .output = false, .index = 0 } }, .{ .jack = .{ .id = lfo.id, .output = false, .index = 1 } });
    try equal(before, s.patch.cables.items.len);
    try equal(lfo.id, last(s).to);
    try expect(last(s).muted);
}

test "rack cables paginate, scroll and keep the locked rack layout steady" {
    const t = try rack();
    defer t.deinit();
    const ui = t.ui;
    ui.low = true;
    const before = ui.areas().main;
    ui.view_locked = true;
    try click(t, .list);
    try expect(!Ui.Cables.active(ui));
    try equal(before, ui.areas().main);
    ui.view_locked = false;
    try click(t, .list);
    try expect(Ui.Cables.active(ui));
    try click(t, .next);
    try expect(ui.cables.first > 0);
    try click(t, .previous);
    try equal(0, ui.cables.first);
    const old = ui.scroll_y;
    ui.wheel(t.s, 100, ui.areas().side.y + 88, 0, 100);
    ui.draw(t.s);
    try expect(ui.cables.first > 0);
    try equal(old, ui.scroll_y);
    try t.click(.show_browser);
    try expect(ui.side and !Ui.Cables.active(ui));
}

test "faceplates are all of one height, keep outputs under inputs and take cables" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1400, 1000);
    const lfo = try s.addModule(.lfo, row);
    const env = try s.addModule(.adsr, row);
    const mill = try s.addModule(.millipede, row + 1);
    Ui.rack.reveal(ui, s, lfo.id);
    try expect(!Ui.rack.box(ui, lfo.id).?.plate);
    try click(t, .faceplates);
    try expect(ui.faceplates);
    Ui.rack.reveal(ui, s, lfo.id);
    ui.draw(s);
    for (ui.boxes[0..ui.box_count]) |*b| {
        const m = s.patch.find(b.id).?;
        try expect(b.plate);
        for (0..m.about.in.len) |i| if (m.shows(false, i)) {
            const at = Ui.rack.jackAt(m, b, false, i);
            try expect(at[0] > b.x and at[0] < b.x + b.w);
        };
        for (0..m.about.out.len) |i| if (m.shows(true, i)) {
            const at = Ui.rack.jackAt(m, b, true, i);
            try expect(at[0] > b.x and at[0] < b.x + b.w);
            try expect(at[1] > Ui.rack.jackY(b, false) and at[1] < b.y + Ui.rack.plate_h);
        };
    }
    const before = s.patch.cables.items.len;
    try t.pull(outlet(lfo, 0), knob(env, 2));
    try equal(before + 1, s.patch.cables.items.len);
    Ui.rack.reveal(ui, s, mill.id);
    ui.draw(s);
    try expect(Ui.rack.box(ui, mill.id).?.y + Ui.rack.plate_h <= ui.areas().main.y + ui.areas().main.h);
    try click(t, .faceplates);
    try expect(!ui.faceplates);
}
