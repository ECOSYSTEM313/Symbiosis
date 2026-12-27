const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

fn click(t: Test, a: Ui.Show.Action) !void {
    try t.click(.{ .set_list = a });
}

test "set list edits and rehearses without disturbing the timeline, and a locked stage keeps its controls" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try t.click(.{ .view = .timeline });
    _ = try Timeline.mark(s, 0, .from("Intro"));
    _ = try Timeline.mark(s, Timeline.bar, .from("Outro"));
    try click(t, .open);
    try expect(ui.set_list.on);
    try click(t, .marks);
    try click(t, .marks);
    try equal(2, s.time.set.all().len);
    try click(t, .{ .edit = .key });
    t.type_("Ab\r");
    try click(t, .{ .edit = .cue });
    t.type_("Watch the band\r");
    try click(t, .{ .edit = .title });
    t.type_("Cancel");
    _ = ui.key(s, 0x1b, .{});
    try click(t, .count);
    try click(t, .transition);
    const original = s.time.set.all()[0];
    try same("Intro", original.title.text());
    try same("Ab", original.key.text());
    try same("Watch the band", original.cue.text());
    try equal(1, original.count);
    try equal(.loop, original.transition);
    try click(t, .repeat);
    const repeat = ui.set_list.selected;
    try expect(repeat != original.id);
    _ = ui.key(s, 0xf701, .{ .shift = true });
    try equal(2, s.time.set.index(repeat).?);
    ui.command(s, .undo);
    try equal(1, s.time.set.index(repeat).?);
    ui.command(s, .redo);
    try equal(2, s.time.set.index(repeat).?);
    try click(t, .{ .select = original.id });
    try t.click(.view_lock);
    ui.command(s, .dj_view);
    _ = ui.key(s, 0x1b, .{});
    _ = ui.key(s, 0x7f, .{});
    try expect(ui.set_list.on and ui.view_locked);
    try equal(3, s.time.set.all().len);
    try click(t, .{ .control = .next });
    try expect(!s.engine.playing.load(.acquire));
    const selected = ui.set_list.selected;
    _ = ui.key(s, '\r', .{});
    t.render(1);
    try equal(selected, s.engine.on_stage.load(.acquire));
    try expect(Timeline.place(s) >= Timeline.bar);
    try click(t, .lyrics);
    ui.draw(s);
    try click(t, .{ .control = .stop });
    try expect(!s.engine.playing.load(.acquire));
    try t.click(.view_lock);
    try click(t, .close);
    try expect(!ui.set_list.on and ui.view == .timeline);
}

test "set list learns a MIDI pedal, retains the section after reordering and forgets a removed target" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    t.ui.command(t.s, .set_list);
    try click(t, .add);
    const id = t.ui.set_list.selected;
    try click(t, .repeat);
    try click(t, .up);
    try t.click(.map);
    try click(t, .{ .select = id });
    d.tick();
    d.say(Desk.knobs, &.{ 0x95, 51, 112, 0x85, 51, 0 });
    const target = Session.Remote.Target{ .section = id };
    try expect(t.s.remote.find(target) != null);
    try t.click(.map);
    try click(t, .down);
    d.tick();
    d.say(Desk.knobs, &.{ 0x95, 51, 112, 0x85, 51, 0 });
    t.render(2);
    try equal(id, t.s.engine.on_stage.load(.acquire));
    try click(t, .{ .control = .stop });
    try click(t, .remove);
    try expect(t.s.remote.find(target) == null);
    try equal(1, t.s.time.set.all().len);
}

test "set list stays navigable at capacity and rejects an empty loop and launches while recording" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.command(s, .set_list);
    for (0..Timeline.SetList.most) |i| _ = try s.time.set.add(@intCast(i * Timeline.bar), .from("Section"));
    _ = ui.key(s, 'a', .{});
    try equal(128, s.time.set.all().len);
    ui.wheel(s, 25, 125, 0, 4);
    try expect(ui.set_list.top > 0);
    for (0..128) |_| Ui.Show.control(ui, s, .next);
    const last = s.time.set.all()[127].id;
    try equal(last, ui.set_list.selected);
    try click(t, .transition);
    try click(t, .{ .launch = last });
    try expect(!s.engine.playing.load(.acquire));
    s.capture = true;
    Ui.Show.launch(ui, s, s.time.set.all()[0].id);
    try expect(!s.engine.playing.load(.acquire));
    s.capture = false;
    _ = ui.key(s, '1', .{});
    t.render(1);
    try equal(s.time.set.all()[0].id, s.engine.on_stage.load(.acquire));
}

test "set list closing during count-in cancels the launch and the next play uses the original start" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    Timeline.begin(s, Timeline.bar);
    const n = try s.time.set.add(0, .from("Count"));
    s.time.set.items()[n].count = 2;
    t.ui.command(s, .set_list);
    try click(t, .{ .control = .launch });
    t.render(1);
    try expect(s.engine.click.left.load(.acquire) > 0);
    try click(t, .close);
    t.render(1);
    try expect(!s.engine.playing.load(.acquire));
    try equal(0, s.engine.click.left.load(.acquire));
    s.toggle();
    t.render(1);
    try expect(Timeline.place(s) >= Timeline.bar);
    try equal(0, s.engine.on_stage.load(.acquire));
}
