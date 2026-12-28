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

test "set list preflight isolates edits and keeps locked transport and the performer cue live" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const set = &s.time.set;
    ui.screen.resize(1000, 640);
    _ = try set.add(0, .from("Start"));
    _ = try set.add(Timeline.bar, .from("Finale"));
    set.items()[1].transition = .stop;
    const last = set.all()[1].id;
    ui.command(s, .set_list);
    try click(t, .preflight);
    try t.gone(.{ .set_list = .add });
    try t.gone(.{ .set_list = .remove });
    try equal(.problem, ui.set_list.report.?.row(.sections).status);
    const selected = ui.set_list.selected;
    try equal(selected, set.all()[0].id);
    _ = ui.key(s, 0x7f, .{});
    _ = ui.key(s, 'D', .{});
    ui.command(s, .delete);
    ui.command(s, .duplicate);
    _ = ui.key(s, 0xf701, .{ .shift = true });
    try equal(2, set.all().len);
    try equal(selected, set.all()[0].id);
    try equal(selected, ui.set_list.selected);
    try click(t, .{ .select = last });
    try expect(ui.set_list.report == null and !s.engine.playing.load(.acquire));
    try equal(last, ui.set_list.selected);
    try click(t, .{ .control = .previous });
    try t.click(.view_lock);
    _ = ui.key(s, 'p', .{});
    _ = ui.key(s, 'j', .{});
    try expect(ui.view_locked and ui.set_list.report == null);
    try equal(last, ui.set_list.selected);
    try click(t, .preflight);
    _ = ui.key(s, 0x1b, .{});
    try expect(ui.set_list.report == null and ui.set_list.on and ui.view_locked);
    try click(t, .preflight);
    try click(t, .{ .control = .previous });
    _ = ui.key(s, 'p', .{});
    _ = ui.key(s, ' ', .{});
    t.render(1);
    try expect(ui.set_list.report == null);
    try equal(selected, s.engine.on_stage.load(.acquire));
    const before = Ui.Show.cues(ui, s);
    try click(t, .preflight);
    try click(t, .recheck);
    try expect(std.meta.eql(before, Ui.Show.cues(ui, s)));
    try click(t, .{ .control = .stop });
    try expect(!s.engine.playing.load(.acquire) and ui.view_locked and ui.set_list.report == null);
}

test "set list preflight rechecks MIDI, preserves a snapshot and yields to a mapped pedal" {
    const t = try Test.init();
    defer t.deinit();
    const desk = try Desk.init(t);
    defer desk.deinit();
    const s = t.s;
    const ui = t.ui;
    _ = try s.time.set.add(Timeline.bar, .from("Verse"));
    const id = s.time.set.all()[0].id;
    const controller = Session.Remote.Source{ .device = .from("Knobs"), .kind = .note, .number = 51, .channel = 5 };
    _ = try s.remote.join(s.engine.alloc, controller, .{ .section = id }, .button);
    ui.command(s, .set_list);
    try t.click(.map);
    try t.gone(.{ .set_list = .preflight });
    try t.click(.map);
    try click(t, .preflight);
    try equal(.ok, ui.set_list.report.?.row(.midi).status);
    desk.m.flip(.in, Desk.knobs, .remote);
    s.engine.follow.store(true, .release);
    ui.draw(s);
    try equal(.ok, ui.set_list.report.?.row(.midi).status);
    _ = ui.key(s, 'r', .{});
    try equal(.review, ui.set_list.report.?.row(.midi).status);
    try expect(std.mem.find(u8, ui.set_list.report.?.row(.midi).text(), "Knobs") != null);
    try equal(.problem, ui.set_list.report.?.row(.transport).status);
    try expect(s.engine.follow.load(.acquire));
    desk.m.flip(.in, Desk.knobs, .remote);
    s.engine.follow.store(false, .release);
    try click(t, .recheck);
    try equal(.ok, ui.set_list.report.?.row(.midi).status);
    try equal(.ok, ui.set_list.report.?.row(.transport).status);
    desk.tick();
    desk.say(Desk.knobs, &.{ 0x95, 51, 112, 0x85, 51, 0 });
    t.render(1);
    try equal(id, s.engine.on_stage.load(.acquire));
    try expect(ui.set_list.report == null);
}

test "set list preflight checks output fallback, direct sends and control room against the open device" {
    const Interface = @import("../interface.zig");
    const Audio = @import("../audio.zig");
    const Outlets = @import("../outlets.zig");
    const Room = @import("../../rack/room.zig");
    const Engine = @import("../../rack/engine.zig");
    const check = Ui.Show.Preflight.inspect;
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    _ = try s.time.set.add(0, .from("Opening"));
    const missing = check(ui, s, .ac);
    try equal(.problem, missing.row(.audio).status);
    try equal(.info, missing.row(.routing).status);
    const a = std.testing.allocator;
    const device = try a.create(Interface);
    defer a.destroy(device);
    const audio = try Audio.create(a, 48000);
    defer audio.destroy(a);
    device.* = .{ .audio = audio, .state = .turning };
    ui.interface = device;
    defer ui.interface = null;
    try equal(.review, check(ui, s, .ac).row(.audio).status);
    device.state = .broken;
    try equal(.problem, check(ui, s, .ac).row(.audio).status);
    device.state = .open;
    device.now = Interface.Fake.device(12, "Monitor", 0, 4);
    device.devices[0] = device.now.?;
    device.count = 1;
    const ready = check(ui, s, .ac);
    try equal(0, ready.issues());
    device.wish.uid[1] = .from("Other");
    try equal(.review, check(ui, s, .ac).row(.audio).status);
    device.wish.uid[1] = .from("Monitor");
    device.wish.uid[0] = .from("Unavailable input");
    try equal(.review, check(ui, s, .ac).row(.audio).status);
    device.wish.uid[0] = .{};
    device.wish.main = 4;
    try equal(.review, check(ui, s, .ac).row(.routing).status);
    device.wish.main = 0;
    device.wish.cue = 2;
    try equal(.review, check(ui, s, .ac).row(.routing).status);
    device.wish.cue = Engine.no_cue;
    const room = &s.engine.room;
    room.mute.store(true, .monotonic);
    try equal(.problem, check(ui, s, .ac).row(.routing).status);
    try expect(room.mute.load(.monotonic));
    room.mute.store(false, .monotonic);
    room.dim.store(true, .monotonic);
    try equal(.review, check(ui, s, .ac).row(.routing).status);
    room.dim.store(false, .monotonic);
    room.pairs[0].store(1, .monotonic);
    room.pairs[1].store(1, .monotonic);
    try equal(.review, check(ui, s, .ac).row(.routing).status);
    room.pairs[1].store(Room.off, .monotonic);
    try equal(.ok, check(ui, s, .ac).row(.routing).status);
    room.pairs[0].store(0, .monotonic);
    try equal(.review, check(ui, s, .ac).row(.routing).status);
    room.pairs[0].store(Room.off, .monotonic);
    try Outlets.send(s, 0, 3);
    const direct = check(ui, s, .ac);
    try equal(.review, direct.row(.routing).status);
    try expect(std.mem.find(u8, direct.row(.routing).text(), "7/8") != null);
    try Outlets.send(s, 0, null);
    try equal(0, check(ui, s, .ac).issues());
}

test "set list preflight distinguishes power conditions, copies missing names and resets with a new project" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const check = Ui.Show.Preflight.inspect;
    for (std.enums.values(Ui.Show.Preflight.Power)) |power| {
        const r = check(ui, s, power);
        try equal(if (power == .ac) Ui.Show.Preflight.Status.ok else .review, r.row(.power).status);
        try equal(.review, r.row(.sections).status);
    }
    _ = try s.time.set.add(0, .from("Opening"));
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, try .missing(std.testing.allocator, "/Samples/entrée.wav"));
    ui.command(s, .set_list);
    try click(t, .preflight);
    try equal(.problem, ui.set_list.report.?.row(.sounds).status);
    try expect(std.mem.find(u8, ui.set_list.report.?.row(.sounds).text(), "entrée.wav") != null);
    ui.reset(s);
    try expect(ui.set_list.report == null and !ui.set_list.on);
}

test "set list can always be stopped with Space, while a map is made and when a pedal launches during typing" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    _ = try s.time.set.add(0, .from("Opening"));
    const id = s.time.set.all()[0].id;
    ui.command(s, .set_list);
    Ui.Show.launch(ui, s, id);
    t.render(1);
    try t.click(.map);
    try expect(ui.map.on and s.engine.playing.load(.acquire));
    _ = ui.key(s, ' ', .{});
    try expect(ui.map.on and !s.engine.playing.load(.acquire));
    // Nothing begins by accident while somebody maps.
    _ = ui.key(s, ' ', .{});
    try expect(!s.engine.playing.load(.acquire));
    try t.click(.map);

    try click(t, .{ .edit = .cue });
    t.type_("Watch");
    Ui.Show.launch(ui, s, id);
    t.render(1);
    try expect(s.engine.playing.load(.acquire));
    try same("Watch", s.time.set.all()[0].cue.text());
    _ = ui.key(s, ' ', .{});
    try expect(!s.engine.playing.load(.acquire));
    try same("Watch", s.time.set.all()[0].cue.text());
}

test "files that are dropped on the set list or the stage do not land in the song below" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try s.lyrics.set(s.engine.alloc, "Cue one");
    for ([_]Ui.Command{ .set_list, .stage }) |what| {
        ui.command(s, what);
        try expect(ui.set_list.on or ui.stage.on);
        const tracks = s.strips.items.len;
        ui.drop(s, 400, 300, &.{"/nowhere/one.wav"});
        try same("Leave the stage to edit the song.", ui.status);
        try equal(tracks, s.strips.items.len);
        ui.command(s, what);
        ui.set_list.on = false;
    }
}

test "set list preflight finds a master that is turned down" {
    const Interface = @import("../interface.zig");
    const Audio = @import("../audio.zig");
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const a = std.testing.allocator;
    const device = try a.create(Interface);
    defer a.destroy(device);
    const audio = try Audio.create(a, 48000);
    defer audio.destroy(a);
    device.* = .{ .audio = audio, .state = .open };
    device.now = Interface.Fake.device(12, "Monitor", 0, 4);
    device.devices[0] = device.now.?;
    device.count = 1;
    t.ui.interface = device;
    defer t.ui.interface = null;
    const check = Ui.Show.Preflight.inspect;
    try equal(.ok, check(t.ui, s, .ac).row(.routing).status);
    const before = s.out.get(0);
    s.out.set(0, 0);
    try equal(.problem, check(t.ui, s, .ac).row(.routing).status);
    try expect(std.mem.find(u8, check(t.ui, s, .ac).row(.routing).text(), "master") != null);
    s.out.set(0, before);
    try equal(.ok, check(t.ui, s, .ac).row(.routing).status);
}

test "a count-in of the set list is counted from where the section begins" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    Timeline.begin(s, 0);
    const n = try s.time.set.add(4 * Timeline.bar, .from("Later"));
    s.time.set.items()[n].count = 1;
    t.ui.command(s, .set_list);
    Ui.Show.launch(t.ui, s, s.time.set.all()[n].id);
    t.render(1);
    const at = Timeline.counted(s) orelse return error.NotCounting;
    try expect(at >= 3 * Timeline.bar - 960 and at < 4 * Timeline.bar);
}
