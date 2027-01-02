const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Wolf = @import("drums").Wolf16;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

fn cell(pad: u8, step: u16) Ui.Action {
    return .{ .canyon = .{ .cell = .{ .pad = pad, .step = step } } };
}
fn blank() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    t.s.slot().?.clip.sequencer = false;
    t.s.setLength(19);
    try t.click(.{ .tab = .canyon });
    return t;
}

test "Drum Station paints an entire drag as one edit in the selected clip, including a short final page" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try expect(ui.expandedClip() and ui.tab == .canyon);
    try equal(Track.drum_lane, s.lane());
    ui.screen.resize(1000, 640);
    const before = s.history.count;
    try t.pull(cell(15, 1), cell(15, 7));
    try equal(before + 1, s.history.count);
    try equal(7, s.slot().?.clip.count);
    for (s.slot().?.clip.notes(), 1..) |n, i| {
        try equal(51, n.pitch);
        try equal(i * Track.ticks_per_step, n.start);
        try equal(Track.drum_lane, n.lane);
    }
    ui.command(s, .undo);
    try equal(0, s.slot().?.clip.count);
    ui.command(s, .redo);
    try equal(7, s.slot().?.clip.count);
    try t.pull(cell(15, 5), cell(15, 1));
    try equal(2, s.slot().?.clip.count);
    try t.click(.{ .canyon = .{ .page = 1 } });
    try t.gone(cell(15, 19));
    try t.click(cell(0, 18));
    try equal(3, s.slot().?.clip.count);
    try equal(18 * Track.ticks_per_step, s.slot().?.clip.played[2].start);
    try t.click(.{ .tab = .clip });
    try t.click(.tracker_view);
    try expect(Ui.Tracker.drums(s));
}

test "Drum Station hit controls survive a project round trip and leave overlapping performances alone" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    const preserved = Track.Clip.Played{ .pitch = 36, .start = 42, .length = 370, .lane = 0, .velocity = 33, .touch = .marcato };
    try expect(c.add(preserved));
    const key = cell(0, 0);
    try t.click(key);
    const Field = Ui.Tracker.Field;
    for ([_]struct { Field, i32 }{ .{ .vel, -24 }, .{ .repeats, 24 }, .{ .chance, -43 }, .{ .length, 12 }, .{ .offset, 32 }, .{ .condition, 66 }, .{ .chance_group, 18 }, .{ .delay, 50 } }) |pair| {
        try t.click(.{ .canyon = .{ .field = pair[0] } });
        const p = try t.spot(key);
        t.drag(p, .{ p[0], p[1] - pair[1] });
    }
    try t.click(.{ .canyon = .{ .field = .backwards } });
    try t.click(key);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const reloaded = try Project.read(alloc, 48000, saved);
    defer reloaded.destroy();
    const list = reloaded.slot().?.clip.notes();
    try equal(2, list.len);
    try expect(std.meta.eql(preserved, list[0]));
    const hit = list[1];
    try equal(76, hit.velocity);
    try equal(5, hit.repeats);
    try equal(57, hit.chance);
    try equal(3 * Track.ticks_per_step, hit.length);
    try equal(32, hit.offset);
    try equal(11, hit.condition);
    try equal(3, hit.chance_group);
    try equal(Track.ticks_per_step / 2, hit.start);
    try expect(hit.backwards);
}

test "Drum Station turns only the drum pattern into notes and refuses a partial conversion" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .tab = .canyon });
    const c = &s.slot().?.clip;
    const silent = c.silent;
    const hit = Track.Clip.Played{ .start = 9, .length = 50, .lane = 1, .pitch = 45, .velocity = 63 };
    try expect(c.add(hit));
    try s.history.mark(s);
    try t.click(.{ .canyon = .commit_drums });
    try expect(c.sequencer and c.count > 1);
    try equal(silent | 8, c.silent);
    var preserved: usize = 0;
    for (c.notes()) |n| if (n.lane != Track.drum_lane) {
        try expect(std.meta.eql(hit, n));
        preserved += 1;
    };
    try equal(1, preserved);
    for (t.ui.work.sequence(c, 0)) |n| try expect(n.lane != Track.drum_lane);
    t.ui.command(s, .undo);
    const restored = &s.slot().?.clip;
    try equal(1, restored.count);
    try equal(silent, restored.silent);
    while (restored.add(hit)) {}
    try t.click(.{ .canyon = .commit_drums });
    try equal(silent, restored.silent);
    try equal(Track.Clip.max_played, restored.count);
}

test "Drum Station maps and automates mute and solo and respects the performance lock" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const id = Ui.notes.kitOf(s).?.id;
    ui.view = .rack;
    ui.low = false;
    Ui.rack.reveal(ui, s, id);
    const entry = Ui.Action{ .canyon = .{ .open = id } };
    ui.view_locked = true;
    try t.click(entry);
    try expect(ui.view == .rack and ui.tab != .canyon);
    ui.view_locked = false;
    try t.click(entry);
    try expect(ui.tab == .canyon);
    ui.view_locked = true;
    for ([_]usize{ Drum.mute, Drum.solo }) |bank| {
        const i = bank + 15;
        const action = Ui.Action{ .choice = .{ .setting = .{ .id = id, .index = i }, .by = 1 } };
        try equal(i, Ui.Map.targetOf(s, action).?.setting.index);
        try t.click(action);
        try equal(1, s.patch.find(id).?.get(i));
        try equal(i, ui.auto.chosen.?.knob.index);
        try equal(15, ui.auto.open.pad.index);
    }
    try t.click(.{ .tab = .clip });
    try expect(ui.tab == .canyon);
}

test "Drum Station asks before replacing occupied pads and invalidates stale slice requests" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const id = Ui.notes.kitOf(s).?.id;
    const wave: [512]f32 = @splat(0.1);
    try s.setPad(id, 0, .wolf16);
    Session.setSample(s.patch.onPad(id, 0).?, try Wolf.Own.init(alloc, "Test transient", 48000, &wave));
    try t.click(.{ .pad = .{ .id = id, .index = 0 } });
    const previous = s.patch.onPad(id, 1).?;
    try t.click(.{ .canyon = .{ .mode = .attacks } });
    try t.click(.{ .canyon = .{ .pieces = 128 } });
    try equal(128, t.ui.canyon.pieces);
    try t.click(.{ .canyon = .{ .pieces = 4 } });
    try t.click(.{ .canyon = .slice });
    try expect(t.ui.canyon.pending != null);
    try t.click(.{ .canyon = .cancel });
    try equal(previous, s.patch.onPad(id, 1).?);
    try t.click(.{ .canyon = .copy });
    try t.click(.{ .pad = .{ .id = id, .index = 2 } });
    try t.gone(.{ .canyon = .confirm });
    try t.click(.{ .pad = .{ .id = id, .index = 0 } });
    try t.click(.{ .canyon = .slice });
    try t.click(.{ .canyon = .confirm });
    for (0..4) |k| try equal(128, Session.sampler(s.patch.onPad(id, @intCast(k)).?).?.latest.?.sample.clean.len);
    t.ui.command(s, .undo);
    try equal(previous, s.patch.onPad(id, 1).?);
    try equal(512, Session.sampler(s.patch.onPad(id, 0).?).?.latest.?.sample.clean.len);
}

test "Drum Station opens a blank drum track without replacing a different instrument" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.addStrip(.synth);
    const i = s.open.strip;
    try t.click(.{ .tab = .canyon });
    try t.click(.{ .canyon = .new_kit });
    try expect(s.open.strip != i and Ui.notes.kitOf(s) != null);
    try expect(s.slot() != null and !s.slot().?.clip.sequencer);
    try t.click(cell(0, 0));
    try equal(1, s.slot().?.clip.count);
}

test "Drum Station keeps the locked editor when creating a clip and accepts dropped audio on its pad names" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.view_locked = true;
    try t.click(.{ .clip_step = .next_clip });
    try expect(s.slot() == null);
    try t.click(.new_clip);
    try expect(ui.tab == .canyon and ui.view_locked and s.slot() != null);
    try t.click(cell(2, 0));
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |path| alloc.free(path);
    const kit = Ui.notes.kitOf(s).?;
    const p = try t.spot(.{ .pad = .{ .id = kit.id, .index = 2 } });
    ui.drop(s, p[0], p[1], paths[0..1]);
    try expect(s.patch.onPad(kit.id, 2).?.kind == .wolf16);
    try expect(ui.tab == .canyon);
    ui.draw(s);
    try equal(4000, ui.canyon.preview.?.cuts.?[4]);
}

test "Drum Station edits a timeline block independently of the grid clip" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const id = try Session.Timeline.blank(s, 0, 0, 3840);
    try Session.Timeline.show(s, id);
    Ui.Canyon.open(t.ui, s, null);
    try t.click(cell(3, 8));
    try equal(1, s.slot().?.clip.count);
    Session.Timeline.close(s);
    try equal(0, s.slot().?.clip.count);
    try Session.Timeline.show(s, id);
    try equal(39, s.slot().?.clip.played[0].pitch);
}

test "Drum Station sample folders open beside pads, audition, drag, double-click and survive rescans" {
    const t = try blank();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const b = &ui.browser;
    const io = std.testing.io;
    const same = std.testing.expectEqualStrings;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const paths = try t.files(&tmp);
    defer for (paths) |path| alloc.free(path);
    const root = std.fs.path.dirname(paths[0]).?;
    try tmp.dir.createDirPath(io, "FX");
    try tmp.dir.writeFile(io, .{ .sub_path = "notes.mid", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "FX/rimshot.FLAC", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "FX/score.musicxml", .data = "" });
    var more = std.testing.tmpDir(.{});
    defer more.cleanup();
    const other = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{more.sub_path});
    defer alloc.free(other);
    try ui.preferences.add(io, alloc, .drums, &.{ root, other });
    try Ui.Browser.syncDrums(ui, s);
    try equal(2, b.samples.places.items.len);
    try equal(0, b.files.places.items.len);
    const first = b.samples.places.items[0];
    try expect(!first.known);
    ui.screen.resize(1000, 640);
    const samples = Ui.Action{ .canyon = .samples };
    const folders = Ui.Action{ .preferences = .{ .page = .drums } };
    _ = try t.spot(folders);
    _ = try t.spot(.{ .canyon = .{ .field = .backwards } });
    const kit = Ui.notes.kitOf(s).?.id;
    s.patch.find(kit).?.chosen = 15;
    ui.view_locked = true;
    try t.click(samples);
    try expect(ui.expandedClip());
    ui.view_locked = false;
    try t.click(samples);
    try expect(ui.side and ui.tab == .canyon and b.open.contains(.drum_samples));
    _ = try t.spot(.{ .pad = .{ .id = kit, .index = 15 } });
    const link = try t.spot(folders);
    try expect(ui.areas().side.has(link[0], link[1]));
    try t.click(.{ .fold = .{ .folder = first } });
    try equal(3, first.files.len);
    try equal(1, first.folders.len);
    try expect(!first.folders[0].known);
    try t.click(.{ .fold = .{ .folder = first.folders[0] } });
    try equal(1, first.folders[0].files.len);
    try expect(first.folders[0].files[0].drum_sample);
    try t.click(.{ .fold = .{ .folder = first.folders[0] } });
    const one = Ui.Action{ .pick = .{ .file = first.files[1] } };
    const two = Ui.Action{ .pick = .{ .file = first.files[2] } };
    try t.click(one);
    var out: [512]@import("../../rack/signal.zig").Pair = undefined;
    var peak: f32 = 0;
    for (0..4) |_| {
        s.engine.render(&out);
        for (out) |x| peak = @max(peak, @abs(x[0]));
    }
    try expect(peak > 0.1);
    try t.pull(one, .{ .pad = .{ .id = kit, .index = 14 } });
    try same("One", Session.sampler(s.patch.onPad(kit, 14).?).?.latest.?.name());
    try t.press(two, 2);
    try same("Two", Session.sampler(s.patch.onPad(kit, 14).?).?.latest.?.name());
    try equal(kit, Ui.notes.kitOf(s).?.id);
    try expect(ui.tab == .canyon);
    // Search closed folders without consulting the plug-in registry.
    b.plugins.known = true;
    try t.click(.search);
    t.type_("rimshot");
    _ = try t.spot(.{ .pick = .{ .file = first.folders[0].files[0] } });
    try tmp.dir.writeFile(io, .{ .sub_path = "FX/rimshot 2.wav", .data = "" });
    try Ui.Browser.syncDrums(ui, s);
    const refreshed = b.samples.places.items[0];
    try expect(refreshed.open);
    try equal(2, refreshed.folders[0].files.len);
    // The directory and each file's path belong to the old browser arena.
    const spot = try t.spot(.{ .pick = .{ .file = refreshed.folders[0].files[1] } });
    ui.down(s, spot[0], spot[1], 1);
    try expect(ui.drag == .carry and b.picked != null);
    try ui.preferences.locations.remove(io, alloc, .drums, 0);
    try Ui.Browser.syncDrums(ui, s);
    try expect(ui.drag == .none and b.picked == null);
    try equal(0, ui.count);
    try equal(1, b.samples.places.items.len);
    try same("Two", Session.sampler(s.patch.onPad(kit, 14).?).?.latest.?.name());
    try t.click(samples);
    try expect(ui.expandedClip());
}

test "Drum Station drops onto empty steps and pad squares, auditions pad 48 and opens its shaper" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const rack = Ui.notes.kitOf(s).?;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const files = try t.files(&tmp);
    defer for (files) |path| alloc.free(path);
    ui.screen.resize(1000, 640);
    try t.click(.{ .canyon = .{ .bank = .{ .id = rack.id, .index = 2 } } });
    const at = try t.spot(cell(46, 2));
    ui.drop(s, at[0], at[1], files[2..]);
    try equal(null, s.patch.onPad(rack.id, 46));
    ui.drop(s, at[0], at[1], files[0..1]);
    try expect(s.patch.onPad(rack.id, 46).?.kind == .wolf16);
    try equal(0, s.slot().?.clip.count);
    try t.click(.{ .canyon = .pads });
    const pad = Ui.Action{ .pad = .{ .id = rack.id, .index = 47 } };
    const tile = try t.spot(pad);
    ui.drop(s, tile[0], tile[1], files[1..2]);
    const voice = s.patch.onPad(rack.id, 47).?;
    try expect(voice.kind == .wolf16 and Session.sampler(voice).?.latest != null);
    try t.click(pad);
    try equal(47, rack.chosen);
    try expect(rack.poked.load(.monotonic) & (@as(u64, 1) << 47) != 0);
    try t.click(.{ .canyon = .pads });
    try t.click(cell(47, 3));
    try equal(83, s.slot().?.clip.notes()[0].pitch);
    try t.click(.{ .canyon = .sound });
    try expect(ui.tab == .devices);
    for ([_]usize{ Drum.attack, Drum.sustain }) |base| {
        const index = Drum.control(base, 47);
        const p = try t.spot(.{ .knob = .{ .id = rack.id, .index = index } });
        t.drag(p, .{ p[0], p[1] - 20 });
        try expect(rack.get(index) > 0);
        try equal(0, rack.get(Drum.control(base, 15)));
    }
}

test "Drum Station drops instruments onto the pad grid in a kit with legacy keys" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const id = Ui.notes.kitOf(s).?.id;
    const m = s.patch.find(id).?;
    m.set(Drum.legacy, 1);
    try t.click(.{ .canyon = .{ .bank = .{ .id = id, .index = 1 } } });
    try t.click(cell(16, 4));
    try equal(0, s.slot().?.clip.count);
    try t.click(.{ .canyon = .pads });
    try t.click(.{ .canyon = .synths });
    const target = Ui.Action{ .pad = .{ .id = id, .index = 16 } };
    const search = "Drumskin";
    @memcpy(ui.browser.search[0..search.len], search);
    ui.browser.search_len = search.len;
    try t.pull(.{ .pick = .{ .item = .{ .kind = .drumskin } } }, target);
    try equal(.drumskin, s.patch.onPad(id, 16).?.kind);
    try equal(16, Drum.padFor(m, 52));
    try equal(15, Drum.padFor(m, 53));
    try t.click(.{ .canyon = .synths });
    try t.click(.{ .canyon = .pads });
    try t.click(cell(16, 4));
    try equal(52, s.slot().?.clip.notes()[0].pitch);
}

test "Drum Station scrolls banks, loads Wolf on the final pad and saves its reordered chain" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1280, 800);
    const rack = Ui.notes.kitOf(s).?;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const files = try t.files(&tmp);
    defer for (files) |path| alloc.free(path);
    try t.click(.{ .canyon = .pads });
    try t.click(.{ .canyon = .{ .bank = .{ .id = rack.id, .index = 6 } } });
    @import("canyon.zig").wheel(ui, s, 1);
    try equal(112, ui.canyon.first_row);
    const pad = Ui.Action{ .pad = .{ .id = rack.id, .index = 127 } };
    const point = try t.spot(pad);
    ui.drop(s, point[0], point[1], files[0..1]);
    try t.click(pad);
    try equal(127, rack.chosen);
    const voice = s.patch.onPad(rack.id, 127).?;
    try expect(voice.kind == .wolf16 and Session.sampler(voice).?.latest != null);
    for ([_]usize{ 6, 7, 8, 9, 11, 12, 26 }) |idx| _ = try t.spot(.{ .knob = .{ .id = voice.id, .index = idx } });
    try t.click(.{ .choice = .{ .setting = .{ .id = voice.id, .index = 25 }, .by = 1 } });
    try equal(1, voice.get(25));
    const index = Drum.insert(127, 2);
    try t.click(.{ .choice = .{ .setting = .{ .id = rack.id, .index = index }, .by = 1 } });
    const drag = try t.spot(.{ .knob = .{ .id = rack.id, .index = index + 1 } });
    t.drag(drag, .{ drag[0], drag[1] - 30 });
    const bypass = Ui.Action{ .canyon = .{ .fx_toggle = .{ .id = rack.id, .index = 2 } } };
    try t.click(bypass);
    try equal(0, rack.get(index));
    try t.click(bypass);
    try equal(1, rack.get(index));
    const amount = rack.get(index + 1);
    try expect(amount > 50);
    try t.click(.{ .canyon = .{ .fx_move = .{ .id = rack.id, .index = 2 } } });
    try equal(0, rack.get(index));
    try equal(1, rack.get(index - 2));
    try equal(amount, rack.get(index - 1));
    try t.click(.{ .canyon = .pads });
    try t.click(cell(127, 0));
    try equal(35, s.slot().?.clip.notes()[0].pitch);
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const reloaded = try Project.read(alloc, 48000, saved);
    defer reloaded.destroy();
    const next = Ui.notes.kitOf(reloaded).?;
    try equal(1, next.get(index - 2));
    try equal(amount, next.get(index - 1));
    try equal(1, reloaded.patch.onPad(next.id, 127).?.get(25));
}

test "Drum Station map scrolls and drags silently, with independent mute, preview and solo on a compact tile" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const rack = Ui.notes.kitOf(s).?;
    const id = rack.id;
    ui.screen.resize(1000, 640);
    try t.click(.{ .canyon = .sound });
    const low = Ui.Action{ .canyon = .{ .locate = .{ .id = id, .index = 0 } } };
    const high = Ui.Action{ .canyon = .{ .locate = .{ .id = id, .index = 127 } } };
    try t.pull(low, high);
    try equal(127, rack.chosen);
    try equal(0, rack.poked.load(.monotonic));
    try equal(0, rack.state.drums.high_hits.load(.monotonic));
    const at = try t.spot(high);
    ui.wheel(s, at[0], at[1], 0, -1);
    try equal(111, rack.chosen);
    try t.click(low);
    try t.click(.{ .canyon = .{ .preview_pad = .{ .id = id, .index = 2 } } });
    try equal(0, rack.chosen);
    try equal(1 << 2, rack.poked.load(.monotonic));
    for ([_]usize{ Drum.mute, Drum.solo }) |control| {
        const k = Drum.control(control, 2);
        try t.click(.{ .choice = .{ .setting = .{ .id = id, .index = k }, .by = 1 } });
        try equal(1, rack.get(k));
        try equal(0, rack.get(Drum.control(control, 0)));
    }
    try t.click(.{ .canyon = .{ .open = id } });
    try t.click(high);
    _ = try t.spot(cell(127, 0));
    try t.click(.{ .canyon = .pads });
    ui.screen.resize(1280, 800);
    _ = try t.spot(.{ .pad = .{ .id = id, .index = 96 } });
    _ = try t.spot(.{ .pad = .{ .id = id, .index = 127 } });
    try t.click(.{ .pad = .{ .id = id, .index = 96 } });
    try t.click(.{ .canyon = .pads });
    _ = try t.spot(cell(96, 0));
}

test "Drum Station touch steps address the selected kit pad, bank H and the shared clip" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const id = Ui.notes.kitOf(s).?.id;
    ui.screen.resize(1000, 640);
    try t.click(.{ .pad = .{ .id = id, .index = 5 } });
    try t.click(.{ .canyon = .{ .touch = id } });
    try equal(.controls, ui.view);
    try equal(5, ui.controls_page.steps.lane);
    try t.click(.{ .canyon = .{ .bank = .{ .id = id, .index = 7 } } });
    try t.click(.{ .pad = .{ .id = id, .index = 127 } });
    try equal(127, ui.controls_page.steps.lane);
    try t.click(.{ .board = .{ .sequence = .{ .step = 14 } } });
    const c = &s.slot().?.clip;
    try equal(1, c.count);
    try equal(Drum.keyOf(127), c.notes()[0].pitch);
    try equal(14 * Track.ticks_per_step, c.notes()[0].start);
    try t.click(.{ .canyon = .{ .open = id } });
    try equal(.canyon, ui.tab);
    try t.click(cell(127, 14));
    try equal(0, c.count);
}

test "Drum Station inline pads accept processors on the keys and keep the same clip through every view" {
    const t = try blank();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1570, 1090);
    const kit = Ui.Canyon.kitOf(ui, s).?;
    const child = s.patch.onPad(kit.id, 1).?;
    const clip_id = s.slot().?.clip.id;
    try t.click(.{ .canyon = .modules });
    const step = Ui.Action{ .canyon = .{ .keys = .{ .id = child.id, .clip = clip_id, .step = 3, .lane = Track.drum_lane, .pitch = Drum.keyOf(1) } } };
    const pt = try t.spot(step);
    const what = Ui.Carried{ .pick = .{ .item = .{ .kind = .utility } } };
    const goal = ui.aim(s, what, pt[0], pt[1]) orelse return error.MissingTarget;
    try expect(goal.fits);
    try equal(kit.id, goal.to.pad.id);
    try equal(1, goal.to.pad.index);
    ui.drag = .{ .carry = .{ .what = what, .x = 3, .y = 3, .moved = true } };
    ui.up(s, pt[0], pt[1]);
    var items: [Session.PadChain.max]u32 = undefined;
    const chain = Session.PadChain.list(s, kit.id, 1, &items);
    try equal(1, chain.len);
    try equal(.utility, s.patch.find(chain[0]).?.kind);
    try equal(0, Session.PadChain.list(s, kit.id, 0, &items).len);
    try equal(1, kit.chosen);
    try t.click(step);
    try t.click(.{ .canyon = .{ .key_style = .chrono } });
    try t.click(.{ .canyon = .steps });
    try equal(1, s.slot().?.clip.count);
    try t.click(cell(1, 3));
    try equal(0, s.slot().?.clip.count);
    try t.click(.{ .tab = .clip });
    try equal(.clip, ui.tab);
    try equal(clip_id, s.slot().?.clip.id);
    try expect(s.patch.onPad(kit.id, 1).? == child);
    const fx = chain[0];
    try @import("../canyon.zig").swap(s, kit.id, 1, 2);
    try equal(0, Session.PadChain.list(s, kit.id, 1, &items).len);
    try std.testing.expectEqualSlices(u32, &.{fx}, Session.PadChain.list(s, kit.id, 2, &items));
}

test "Review probe melodic drop on a pad does not replace Drum Station" {
    const t = try blank();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1570, 1090);
    const kit_id = Ui.Canyon.kitOf(ui, s).?.id;
    const child_id = s.patch.onPad(kit_id, 1).?.id;
    const clip_id = s.slot().?.clip.id;
    try t.click(.{ .canyon = .modules });
    const step = Ui.Action{ .canyon = .{ .keys = .{ .id = child_id, .clip = clip_id, .step = 3, .lane = Track.drum_lane, .pitch = Drum.keyOf(1) } } };
    const pt = try t.spot(step);
    const what = Ui.Carried{ .pick = .{ .item = .{ .kind = .keys } } };
    ui.drag = .{ .carry = .{ .what = what, .x = 3, .y = 3, .moved = true } };
    ui.up(s, pt[0], pt[1]);
    try expect(s.patch.find(kit_id) != null);
    try equal(child_id, s.patch.onPad(kit_id, 1).?.id);
}

test "Review probe utility dropped on the main rack pad FX button targets that pad" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const kit_id = Ui.notes.kitOf(s).?.id;
    ui.screen.resize(1750, 1080);
    ui.rack_window.detached = true;
    @import("drum_rack.zig").open(ui, s, kit_id);
    for ([_]i32{ 100, 75 }) |zoom| {
        ui.rack_zoom = zoom;
        const pt = try t.spot(.{ .drum_rack = .{ .inspect = .{ .id = kit_id, .index = 1 } } });
        const what = Ui.Carried{ .pick = .{ .item = .{ .kind = .utility } } };
        const goal = ui.aim(s, what, pt[0], pt[1]) orelse return error.MissingTarget;
        try expect(goal.to == .pad);
        try equal(kit_id, goal.to.pad.id);
        try equal(1, goal.to.pad.index);
    }
}

test "Review probe dragging a melodic synth from the open browser leaves the kit intact" {
    const t = try blank();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1570, 1360);
    const id = Ui.Canyon.kitOf(ui, s).?.id;
    const child_id = s.patch.onPad(id, 1).?.id;
    try t.click(.{ .canyon = .modules });
    ui.side = true;
    ui.workspace.pane = .restore;
    ui.tall.set(.canyon, 820);
    const pick = Ui.Browser.Pick{ .item = .{ .kind = .helix_f8 } };
    var buf: [64]u8 = undefined;
    const title = Ui.Browser.title(pick, &buf);
    ui.browser.search_len = title.len;
    @memcpy(ui.browser.search[0..title.len], title);
    ui.browser.top = 0;
    try t.pull(.{ .pick = pick }, .{ .drum_rack = .{ .inspect = .{ .id = id, .index = 1 } } });
    try expect(s.patch.find(id) != null);
    try equal(child_id, s.patch.onPad(id, 1).?.id);
}

test "Drum Station pad grid follows the rack selection and steps reveal the same note" {
    const t = try blank();
    defer t.deinit();
    const kit = t.s.patch.find(Ui.Canyon.kitOf(t.ui, t.s).?.id).?;
    t.ui.screen.resize(1280, 800);
    const clip = &t.s.slot().?.clip;
    const count = clip.count;
    try t.click(.{ .canyon = .pads });
    // Another window selects a pad without scrolling this viewport.
    kit.chosen = 127;
    _ = try t.spot(.{ .pad = .{ .id = kit.id, .index = 127 } });
    try t.click(.{ .canyon = .steps });
    _ = try t.spot(cell(127, 0));
    t.ui.canyon.first_row = 0;
    try t.click(.{ .canyon = .{ .bank = .{ .id = kit.id, .index = 7 } } });
    _ = try t.spot(cell(127, 0));
    try equal(count, clip.count);
    try equal(127, kit.chosen);
    try t.click(.{ .tab = .clip });
    try expect(&t.s.slot().?.clip == clip);
}

test "Drum Station SEQ and RACK share a fixed 128 pad map and one clip" {
    const t = try blank();
    defer t.deinit();
    const ui = t.ui;
    ui.screen.resize(1570, 1090);
    const kit = Ui.Canyon.kitOf(ui, t.s).?;
    const id = t.s.slot().?.clip.id;
    try t.click(.{ .canyon = .modules });
    const last = Ui.Action{ .canyon = .{ .locate = .{ .id = kit.id, .index = 127 } } };
    const before = try t.spot(last);
    try t.click(.{ .drum_rack = .{ .faces = true } });
    try expect(ui.canyon.rack_faces);
    try equal(before, try t.spot(last));
    for (ui.hits[0..ui.count]) |hit| try expect(hit.action != .canyon or hit.action.canyon != .keys);
    try t.click(last);
    try equal(127, kit.chosen);
    try t.click(.{ .drum_rack = .{ .faces = false } });
    try expect(!ui.canyon.rack_faces);
    try equal(127, kit.chosen);
    try equal(id, t.s.slot().?.clip.id);
}

test "Drum Station XOX two columns, layers and short final page survive save" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    t.ui.screen.resize(1570, 1090);
    const kit = Ui.Canyon.kitOf(t.ui, s).?;
    const clip = &s.slot().?.clip;
    try t.click(.{ .canyon = .modules });
    try t.click(.{ .drum_rack = .xox });
    const one = Ui.Action{ .pad = .{ .id = kit.id, .index = 0 } };
    const two = Ui.Action{ .pad = .{ .id = kit.id, .index = 1 } };
    const a = try t.spot(one);
    const b = try t.spot(two);
    try expect(a[0] < b[0] and a[1] == b[1]);
    try t.click(.{ .canyon = .{ .keys_page = .{ .clip = clip.id, .number = 1 } } });
    const hit = Ui.Action{ .canyon = .{ .keys = .{ .id = s.patch.onPad(kit.id, 0).?.id, .clip = clip.id, .pitch = Drum.keyOf(0), .lane = Track.drum_lane, .step = 18 } } };
    try t.click(hit);
    for ([_]@import("drum_keys.zig").Layer{ .pitch, .vel, .filter, .position, .a, .b, .c, .d }) |layer| {
        try t.click(.{ .canyon = .{ .layer = layer } });
        const point = try t.spot(hit);
        t.drag(point, .{ point[0], point[1] + @as(i32, if (layer == .filter or layer == .vel) 12 else -12) });
    }
    try equal(1, clip.count);
    const n = clip.notes()[0];
    const locks: Drum.Locks = @bitCast(n.locks);
    try equal(3, locks.pitch);
    try equal(12, locks.filter);
    try equal(12, n.offset);
    try equal(4, locks.a);
    try equal(4, locks.d);
    try equal(88, n.velocity);
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const restored = try Project.read(alloc, 48000, data);
    defer restored.destroy();
    try equal(n.locks, restored.slot().?.clip.notes()[0].locks);
}

test "Drum Station Shift drag moves an overlapping selection together and undoes once" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const m = Ui.notes.kitOf(s).?;
    const id = m.id;
    const a = s.patch.onPad(id, 0).?.id;
    const b = s.patch.onPad(id, 1).?.id;
    const pad0 = Ui.Action{ .pad = .{ .id = id, .index = 0 } };
    const pad1 = Ui.Action{ .pad = .{ .id = id, .index = 1 } };
    try t.click(.{ .canyon = .pads });
    t.ui.fine = true;
    try t.click(pad0);
    try t.click(pad1);
    t.ui.fine = false;
    try equal(3, t.ui.canyon.selection);
    try t.pull(pad0, pad1);
    try equal(a, s.patch.onPad(id, 1).?.id);
    try equal(b, s.patch.onPad(id, 2).?.id);
    try equal(6, t.ui.canyon.selection);
    t.ui.command(s, .undo);
    try equal(a, s.patch.onPad(id, 0).?.id);
    try equal(b, s.patch.onPad(id, 1).?.id);
}

test "Drum Station group moves keep gaps, mixer values and reject overhang" {
    const t = try blank();
    defer t.deinit();
    const s = t.s;
    const m = Ui.notes.kitOf(s).?;
    const moveGroup = @import("../canyon.zig").moveGroup;
    const a = s.patch.onPad(m.id, 0).?.id;
    const b = s.patch.onPad(m.id, 2).?.id;
    const keep = s.patch.onPad(m.id, 1).?.id;
    s.patch.find(m.id).?.set(Drum.insert(2, 0), 3);
    try std.testing.expectError(error.NotEnoughPads, moveGroup(s, m.id, 5, 0, 127));
    try equal(a, s.patch.onPad(m.id, 0).?.id);
    const mask = try moveGroup(s, m.id, 5, 0, 125);
    try equal(a, s.patch.onPad(m.id, 125).?.id);
    try equal(b, s.patch.onPad(m.id, 127).?.id);
    try equal(keep, s.patch.onPad(m.id, 1).?.id);
    try equal(3, m.get(Drum.insert(127, 0)));
    try equal(5, try moveGroup(s, m.id, mask, 127, 2));
    try equal(b, s.patch.onPad(m.id, 2).?.id);
}
