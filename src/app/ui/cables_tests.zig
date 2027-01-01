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

test "3U scales the panel, jacks and hit targets together without changing patching" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1440, 980);
    const lfo = try s.addModule(.lfo, row);
    const env = try s.addModule(.adsr, row);
    try click(t, .faceplates);
    Ui.rack.reveal(ui, s, lfo.id);
    const main = ui.areas().main;
    ui.zoom(s, main.x + 20, main.y + 24, 0.75);
    try equal(75, ui.rack_zoom);
    Ui.rack.reveal(ui, s, lfo.id);
    ui.draw(s);
    try equal(100, ui.screen.zoom.percent);
    for (ui.boxes[0..ui.box_count]) |b| try equal(0, @mod(b.w, Ui.rack.bay_w));
    const b = Ui.rack.box(ui, lfo.id).?;
    const pos = Ui.rack.project(ui, .{ .x = b.x + 2, .y = b.y + 4, .w = 1, .h = 1 });
    const gap = Ui.rack.gap(ui, s, pos.x, pos.y);
    try equal(lfo.id, gap.before.?);
    try equal(row, gap.row);
    const before = s.patch.cables.items.len;
    try t.pull(outlet(lfo, 0), knob(env, 2));
    try equal(before + 1, s.patch.cables.items.len);
    try equal(env.cvInput(2).?, last(s).input);
    try t.click(.{ .rack_zoom = 25 });
    try equal(100, ui.rack_zoom);
    ui.zoom(s, main.x + 40, main.y + 40, 3);
    try equal(200, ui.rack_zoom);
    ui.zoom(s, main.x + 40, main.y + 40, 0.1);
    try equal(50, ui.rack_zoom);
    try t.click(.{ .rack_zoom = 0 });
    try equal(100, ui.rack_zoom);
    try equal(before + 1, s.patch.cables.items.len);
}

test "channel rows keep the strip pinned and place inserts after the patch across zoom and folds" {
    const t = try rack();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const i = try s.addTrack(.midi);
    const helper = try s.load(i, .{ .kind = .fan_q7 }, null);
    const fx = try s.load(i, .{ .kind = .beat_repeat }, null);
    const before = s.patch.cables.items.len;
    try t.click(.{ .rack_mode = .core });
    try t.click(.{ .rack_zoom = -25 });
    ui.draw(s);
    try equal(.core, ui.rack_mode);
    const channel = s.goal(i).id;
    const strip = Ui.rack.box(ui, channel).?.*;
    const a = Ui.rack.box(ui, helper.id).?.*;
    const b = Ui.rack.box(ui, fx.id).?.*;
    try equal(.strip, strip.role);
    try equal(.patch, a.role);
    try equal(.audio, b.role);
    try expect(strip.x < a.x and a.x < b.x and a.y == b.y);
    const target = Ui.rack.project(ui, .{ .x = b.x + 2, .y = b.y + 18, .w = 1, .h = 1 });
    const aim = ui.aim(s, .{ .pick = .{ .item = .{ .kind = .echo } } }, target.x, target.y) orelse return error.NoDrop;
    try equal(i, aim.to.chain.strip);
    try equal(fx.id, aim.to.chain.before.?);
    const loose = ui.aim(s, .{ .pick = .{ .item = .{ .kind = .shift_r8 } } }, target.x, target.y) orelse return error.NoDrop;
    try equal(i, loose.to.rack.strip.?);
    ui.wheel(s, target.x, target.y, 200, 0);
    try expect(ui.scroll_x > 0);
    try equal(strip.x, Ui.rack.box(ui, channel).?.x);
    try expect(Ui.rack.box(ui, fx.id).?.x < b.x);
    try t.click(.{ .rack_fold = i });
    ui.draw(s);
    try expect(Ui.rack.box(ui, fx.id) == null);
    try t.click(.{ .rack_mode = .strips });
    ui.draw(s);
    try equal(s.strips.items.len + 1, ui.box_count);
    try t.click(.{ .rack_fold = i });
    try t.click(.{ .power = fx.id });
    try expect(fx.off.load(.monotonic));
    try t.click(.{ .rack_open = fx.id });
    try equal(i, s.open.strip);
    try equal(.panels, ui.rack_mode);
    try expect(ui.faceplates and ui.focus.device == fx.id);
    try equal(before, s.patch.cables.items.len);
}

test "dragging a core effect title moves its insert across channels and undo brings it back" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const from = try s.addTrack(.audio);
    const to = try s.addTrack(.audio);
    const id = (try s.load(from, .{ .kind = .echo }, null)).id;
    try s.history.mark(s);
    try t.click(.{ .rack_mode = .core });
    try t.pull(.{ .rack_open = id }, .{ .rack_fold = to });
    try equal(.core, ui.rack_mode);
    try equal(to, s.chainOf(id).?);
    ui.command(s, .undo);
    try equal(from, s.chainOf(id).?);
}

test "fine panning in a magnified rack is reversible in single point steps" {
    const t = try rack();
    defer t.deinit();
    const ui = t.ui;
    const a = ui.areas().main;
    ui.zoom(t.s, a.x, a.y, 2);
    Ui.rack.pan(ui, t.s, 100, 0);
    const start = ui.scroll_x;
    try expect(start > 10);
    for (0..20) |_| Ui.rack.pan(ui, t.s, -1, 0);
    try equal(start - 10, ui.scroll_x);
    for (0..20) |_| Ui.rack.pan(ui, t.s, 1, 0);
    try equal(start, ui.scroll_x);
}

test "a cross-track insert follows the wired channel even when its original owner is folded" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const i = try s.addTrack(.audio);
    const fx = try s.load(i, .{ .kind = .echo }, null);
    // Reproduce the placement after manually cabling a loose insert from track 0.
    for (s.places.items) |*p| if (p.id == fx.id) {
        p.owner = s.strips.items[0].module.id;
    };
    try t.click(.{ .rack_mode = .core });
    for (0..2) |_| {
        ui.draw(s);
        const b = Ui.rack.box(ui, fx.id).?;
        try equal(i, b.row);
        try equal(.audio, b.role);
        try t.click(.{ .rack_fold = 0 });
    }
    try t.click(.{ .rack_fold = i });
    ui.draw(s);
    try expect(Ui.rack.box(ui, fx.id) == null);
}

test "dropping on a long patch still appends an effect when the first insert is offscreen" {
    const t = try rack();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const fx = try s.load(0, .{ .kind = .echo }, null);
    try t.click(.{ .rack_mode = .core });
    ui.draw(s);
    const a = ui.areas().main;
    try expect(Ui.rack.box(ui, fx.id).?.x >= a.x + a.w);
    const g = ui.aim(s, .{ .pick = .{ .item = .{ .kind = .beat_repeat } } }, a.x + 350, a.y + 25) orelse return error.NoDrop;
    try equal(0, g.to.chain.strip);
    try expect(g.fits and g.to.chain.before == null);
}
