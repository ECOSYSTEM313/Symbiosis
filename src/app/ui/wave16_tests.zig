//! Use the same rack and editor hit targets as mouse and touch gestures.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Wave = Module.Wave16;
const P = Wave.P;
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

fn action(m: *const Module, what: @FieldType(Ui.Wave16.Action, "what"), value: usize) Ui.Action {
    return .{ .wave16 = .{ .id = m.id, .what = what, .value = value } };
}

fn fromRack(t: Test) !*Module {
    t.ui.screen.resize(1440, 900);
    t.ui.low = false;
    t.ui.view = .rack;
    const m = try t.s.loose(0, .{ .kind = .wave16 }, 2);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try t.click(action(m, .open, 0));
    try equal(m.id, t.ui.wave16.?);
    try equal(m.id, t.ui.focus.device);
    try equal(0, m.state.wave16.page);
    return m;
}

test "Wave 16 rack opens editor, matrix reaches route 32 and programs replace old settings" {
    const t = try Test.init();
    defer t.deinit();
    const m = try fromRack(t);
    const v = m.state.wave16;
    try t.click(action(m, .page, 1));
    try equal(1, v.page);
    try t.click(action(m, .routes, 3));
    try equal(3, v.matrix_page);
    const last = P.route(31);
    const source = Ui.Setting{ .id = m.id, .index = last };
    const amount = Ui.Setting{ .id = m.id, .index = last + 2 };
    const before = m.get(last);
    try t.click(.{ .choice = .{ .setting = source, .by = 1 } });
    try expect(before != m.get(last));
    const point = try t.spot(.{ .knob = amount });
    t.drag(point, .{ point[0], point[1] - 500 });
    try equal(m.about.params[last + 2].max, m.get(last + 2));
    try t.click(action(m, .clear, 31));
    try equal(0, m.get(last));
    try equal(0, m.get(last + 2));
    try t.click(.{ .choice = .{ .setting = source, .by = 1 } });
    try expect(m.get(last) != 0);
    try t.click(action(m, .presets, 0));
    try equal(2, v.page);
    // The header also has next/previous hits. Pick a non-neighbour to
    // exercise the program cards, even when those arrows are on screen.
    try t.click(action(m, .program, 4));
    try equal(4, v.program);
    try equal(0, v.page);
    try equal(0, m.get(last));
    try t.click(action(m, .presets, 0));
    try t.click(action(m, .program, 1));
    try equal(1, v.program);
    try equal(0, v.page);
    try equal(1, m.get(P.ix(.voices)));
    try equal(0, m.get(last));
    try equal(0, m.get(last + 2));
    try t.click(action(m, .close, 0));
    try expect(t.ui.wave16 == null);
    try equal(.rack, t.ui.view);
    Ui.rack.reveal(t.ui, t.s, m.id);
    try t.click(action(m, .rack_page, 1));
    try equal(1, v.rack_page);
    try t.click(action(m, .rack_page, 0));
    try equal(0, v.rack_page);
}

test "Wave 16 visualizers scrub independently, reset on double click and escape to the rack" {
    const t = try Test.init();
    defer t.deinit();
    const m = try fromRack(t);
    const v = m.state.wave16;
    t.ui.screen.resize(1000, 640);
    try t.click(action(m, .keyboard, 0));
    try expect(t.ui.keys.on);
    try expect(t.ui.key(t.s, 'a', .{}));
    try equal(60, t.ui.keys.held[0].?);
    t.ui.release(t.s, 'a');
    try expect(t.ui.keys.held[0] == null);
    try t.click(action(m, .keyboard, 0));
    try expect(!t.ui.keys.on);
    try t.click(action(m, .env, 1));
    try expect(v.mod_env);
    _ = try t.spot(.{ .knob = .{ .id = m.id, .index = P.ix(.mod_attack) } });
    try t.click(action(m, .env, 0));
    try expect(!v.mod_env);
    _ = try t.spot(.{ .knob = .{ .id = m.id, .index = P.ix(.attack) } });
    for ([_]usize{ 1, 2, 0 }) |view| {
        try t.click(action(m, .mode, 0));
        try equal(view, v.view[0]);
        try equal(0, v.view[1]);
    }
    const pos = P.ix(.pos_a);
    const other = m.get(P.ix(.pos_b));
    const swipe = action(m, .scrub, 0);
    const at = try t.spot(swipe);
    t.drag(at, .{ at[0], at[1] - 800 });
    try equal(m.about.params[pos].max, m.get(pos));
    t.drag(at, .{ at[0], at[1] + 800 });
    try equal(m.about.params[pos].min, m.get(pos));
    try t.press(swipe, 2);
    try equal(m.begins(pos), m.get(pos));
    try equal(other, m.get(P.ix(.pos_b)));
    const key = try t.spot(action(m, .note, 36));
    t.ui.down(t.s, key[0], key[1], 1);
    try equal(36, t.ui.roll.held.?);
    t.ui.up(t.s, key[0], key[1]);
    try expect(t.ui.roll.held == null);
    try expect(t.ui.key(t.s, 27, .{}));
    try expect(t.ui.wave16 == null);
    try equal(.rack, t.ui.view);
}

test "Wave 16 requests a file for B and directs a Finder drop to the left oscillator" {
    const t = try Test.init();
    defer t.deinit();
    const m = try fromRack(t);
    const v = m.state.wave16;
    const path = "Docs/Wave16/Prism.wav";
    const initial_a = m.get(P.ix(.table_a));
    try t.click(action(m, .norm, 0));
    try equal(.rms, v.norm);
    try t.click(action(m, .file, 1));
    const request = t.ui.wants.?.wavetable;
    t.ui.wants = null;
    try equal(m.id, request.id);
    try equal(1, request.lane);
    try Ui.Wave16.load(t.ui, t.s, request, path);
    try equal(initial_a, m.get(P.ix(.table_a)));
    try expect(v.user.table(0) == null);
    const user: i32 = Wave.Bank.names.len - 1;
    try equal(user, m.get(P.ix(.table_b)));
    try equal(24, v.user.table(1).?.count());
    try same("Prism", v.user.name(1));
    const right = v.user.table(1);
    t.ui.drop(t.s, 180, 200, &.{path});
    try equal(user, m.get(P.ix(.table_a)));
    try same("Prism", v.user.name(0));
    try expect(v.user.table(0) != right and v.user.table(1) == right);
    // A rejected file must preserve the active table and the parameter.
    t.ui.drop(t.s, 1200, 200, &.{"README.md"});
    try expect(v.user.table(1) == right);
    try equal(user, m.get(P.ix(.table_b)));
    t.ui.view_locked = true;
    try std.testing.expectError(error.Locked, Ui.Wave16.load(t.ui, t.s, request, path));
    try expect(v.user.table(1) == right);
}

test "Wave 16 factory banks browse independently and recall the last program on a small display" {
    const t = try Test.init();
    defer t.deinit();
    const m = try fromRack(t);
    const v = m.state.wave16;
    t.ui.screen.resize(1000, 640);
    try t.click(action(m, .presets, 0));
    try equal(0, v.program_bank);
    try t.click(action(m, .bank, 1));
    try t.gone(action(m, .program, 9));
    try equal(0, Wave.Patches.match(m, 0).?);
    try t.click(action(m, .program, 20));
    try equal(20, Wave.Patches.match(m, 0).?);
    try t.click(action(m, .presets, 0));
    try equal(1, v.program_bank);
    try t.click(action(m, .bank, 2));
    try t.click(action(m, .program, 35));
    try equal(35, Wave.Patches.match(m, 0).?);
    try t.click(action(m, .program, 0));
    try equal(0, v.program);
    try t.click(action(m, .program, 35));
    try equal(35, v.program);
    try t.click(action(m, .presets, 0));
    try equal(2, v.program_bank);
    try t.click(action(m, .bank, 0));
    try t.click(action(m, .program, 11));
    try equal(11, v.program);
}
