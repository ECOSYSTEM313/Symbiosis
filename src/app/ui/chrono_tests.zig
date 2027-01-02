const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Track = @import("../../rack/track.zig");
const Chrono = @import("chrono.zig");
const Overlay = @import("../chrono_pattern.zig");
const Pattern = @import("clip").Pattern;
const Project = @import("../project.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

fn press(p: Chrono.Press) Ui.Action {
    return .{ .chrono = p };
}

fn cell(lane: u2, step: u8) Ui.Action {
    return press(.{ .cell = .{ .lane = lane, .step = step } });
}

fn open() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    t.ui.screen.resize(1000, 640);
    try t.click(.{ .tab = .chrono });
    return t;
}

fn openKit() !Test {
    const t = try open();
    errdefer t.deinit();
    try t.s.addStrip(.drums);
    try t.s.newClip(.{ .strip = 1, .scene = 0 });
    t.ui.draw(t.s);
    return t;
}

test "Chrono drum steps offer rhythm and groove only, including stale direct actions" {
    const t = try openKit();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const c = &s.slot().?.clip;
    try equal(3, ui.chrono.lane);
    try t.gone(.{ .row = .key });
    try t.gone(.{ .row = .follow });
    try t.gone(.{ .players = .toggle });
    _ = try t.spot(.{ .row = .tempo });
    try t.gone(press(.{ .adjust = .{ .field = .pitch, .by = 1 } }));
    const version = c.version;
    for ([_]Chrono.Source{
        .{ .lane = 0, .kind = .melody },
        .{ .lane = 1, .kind = .bass },
        .{ .lane = 2, .kind = .chords },
        .{ .lane = 2, .kind = .formula },
        .{ .lane = 3, .kind = .compose },
    }) |src| {
        try t.gone(press(.{ .catalog = src }));
        Chrono.press(ui, s, .{ .catalog = src }, false);
        Chrono.press(ui, s, .{ .change = .{ .source = src, .by = 1 } }, false);
        try expect(ui.chrono.catalog == null);
    }
    Ui.Row.press(ui, s, .{ .root = 1 }, 0, 0, false);
    Ui.Players.press(ui, s, .toggle);
    Ui.clip.keyPress(ui, s, .{ .lane = 0, .field = .toggle });
    try expect(!ui.players.open and s.scene_settings[0].key == null and c.pattern.keys[0] == null);
    for (0..3) |lane| {
        try t.gone(cell(@intCast(lane), 0));
        try t.gone(.{ .voice = lane });
        Chrono.press(ui, s, .{ .lane = @intCast(lane) }, false);
        Chrono.press(ui, s, .{ .cell = .{ .lane = @intCast(lane), .step = 2 } }, false);
        try expect(!c.pattern.cells[lane][2].manual);
    }
    try equal(version, c.version);
    try equal(3, ui.chrono.lane);
    for ([_]Chrono.Source{ .{ .lane = 3, .kind = .rhythm }, .{ .lane = 3, .kind = .groove } }) |src| {
        try t.click(press(.{ .catalog = src }));
        try t.click(press(.{ .use = 1 }));
    }
    try expect(c.sequencer);
    try equal(1, c.pattern.generator.lanes[3].rhythm.?);
    try equal(1, c.pattern.generator.lanes[3].groove.?);
    try t.click(.{ .tab = .clip });
    try t.gone(.{ .generator_key = .{ .lane = 0, .field = .root, .by = 1 } });
    try t.gone(.{ .voice = 0 });
    _ = try t.spot(.{ .voice = 3 });
    ui.unroll(s, true);
    try t.gone(.{ .lane_of = 0 });
    _ = try t.spot(.{ .lane_of = 3 });
    try t.gone(.in_key);
    try t.gone(.{ .note_tool = .legato });
    try t.gone(.{ .note_tool = .third });
    _ = try t.spot(.{ .note_tool = .quarters });
    _ = try t.spot(.{ .note_tool = .humanize });
}

test "Chrono drum pads preserve stacked hits, locks and hand-played MIDI through undo and file recall" {
    const t = try openKit();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    c.pattern.cells[3][2] = .{ .manual = true };
    try expect(c.add(.{ .start = 112, .length = 121, .pitch = 42, .velocity = 80, .lane = 3 }));
    try s.history.mark(s);
    const kick = press(.{ .hit = .{ .row = 0, .step = 2 } });
    const snare = press(.{ .hit = .{ .row = 1, .step = 2 } });
    const hat = press(.{ .hit = .{ .row = 2, .step = 2 } });
    try t.click(kick);
    try t.click(snare);
    try t.click(hat);
    try t.click(press(.{ .adjust = .{ .field = .velocity, .by = -4 } }));
    const triple = c.pattern.cells[3][2];
    try equal(3, triple.count);
    try equal(36, triple.pitch(0));
    try equal(38, triple.pitch(1));
    try equal(42, triple.pitch(2));
    try equal(100, triple.velocity(0));
    try equal(96, triple.velocity(2));
    try t.click(press(.{ .pad = .{ .row = 2, .by = 1 } }));
    try t.click(hat);
    try equal(triple, c.pattern.cells[3][2]);
    try t.click(press(.lock));
    try t.click(kick);
    try equal(3, c.pattern.cells[3][2].count);
    try t.click(press(.lock));
    try t.click(snare);
    try equal(2, c.pattern.cells[3][2].count);
    try equal(42, c.pattern.cells[3][2].pitch(1));
    t.ui.command(s, .undo);
    try equal(triple, s.slot().?.clip.pattern.cells[3][2]);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 44100, text);
    defer copy.destroy();
    try equal(triple, copy.slot().?.clip.pattern.cells[3][2]);
    try equal(112, copy.slot().?.clip.notes()[0].start);
}

test "Chrono mixed racks keep all lanes until a drum part is assigned and recover from stale catalogs" {
    const t = try open();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    s.pickLane(3);
    const src = Chrono.Source{ .lane = 0, .kind = .melody };
    try t.click(press(.{ .catalog = src }));
    s.setRole(0, 0, .drums);
    Chrono.press(ui, s, .{ .use = 1 }, false);
    try expect(s.slot().?.clip.pattern.generator.lanes[0].melody == null);
    try t.gone(cell(0, 0));
    try equal(3, ui.chrono.lane);
    try expect(ui.chrono.catalog == null);
    try t.click(press(.{ .overview = true }));
    try t.click(press(.{ .scope = .row }));
    try t.click(press(.{ .assign = null }));
    try t.click(press(.{ .overview = false }));
    for (0..4) |lane| _ = try t.spot(cell(@intCast(lane), 0));
    _ = try t.spot(.{ .row = .key });
    try t.click(press(.{ .overview = true }));
    try s.addStrip(.drums);
    try s.blankClip(.{ .strip = 1, .scene = 0 });
    s.pick(0);
    Chrono.press(ui, s, .{ .cell = .{ .lane = 0, .step = 2, .strip = 1 } }, false);
    try equal(0, s.open.strip);
    try expect(!s.strips.items[1].clips[0].?.body.notes.clip.pattern.cells[0][2].manual);
}

test "Chrono edits four lanes on the small layout, keeps played notes and restores steps through undo" {
    const t = try open();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    const played = Track.Clip.Played{ .pitch = 74, .velocity = 96, .start = 201, .length = 142, .lane = 1 };
    try expect(c.add(played));
    c.sequencer = false;
    try s.history.mark(s);
    const before = s.history.count;
    const keys = s.lane();
    for (0..4) |lane| {
        const key = cell(@intCast(lane), 5);
        const was = c.pattern.cell(c.settings, c.pattern.at(c.settings, lane, 5));
        try t.click(key);
        const edited = c.pattern.cells[lane][5];
        try expect(edited.manual and c.sequencer);
        try expect((edited.count == 0) != (was.count == 0));
    }
    try equal(keys, s.lane());
    try equal(before + 4, s.history.count);
    t.ui.command(s, .undo);
    try expect(!s.slot().?.clip.pattern.cells[3][5].manual);
    t.ui.command(s, .redo);
    try expect(s.slot().?.clip.pattern.cells[3][5].manual);
    try equal(played, s.slot().?.clip.notes()[0]);
}

test "Chrono select mode, step inspector, locks, and lane reset are independent of the style" {
    const t = try open();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    const key = cell(1, 0);
    try t.click(press(.select));
    try t.click(key);
    try expect(!c.pattern.cells[1][0].manual);
    const was = c.pattern.cell(c.settings, c.pattern.at(c.settings, 1, 0));
    try t.click(press(.select));
    if (was.count == 0) try t.click(key);
    try t.click(press(.{ .adjust = .{ .field = .chance, .by = -5 } }));
    const edited = &c.pattern.cells[1][0];
    try expect(edited.manual and edited.count != 0);
    try equal(95, edited.chance);
    try t.click(press(.lock));
    try expect(edited.locked);
    try t.click(cell(1, 2));
    try t.click(press(.reset_lane));
    try expect(!c.pattern.cells[1][2].manual and edited.locked);
    try t.click(.seed);
    try t.click(.{ .style = 1 });
    try expect(edited.locked and edited.chance == 95);
    try t.click(press(.{ .step = 0 }));
    try t.click(press(.lock));
    try t.click(press(.reset));
    try expect(!edited.manual);
}

test "Chrono catalog, lane keys and explicit rests survive style changes and project reload" {
    const t = try open();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    const choices = [_]Chrono.Source{
        .{ .lane = 0, .kind = .melody },
        .{ .lane = 1, .kind = .bass },
        .{ .lane = 2, .kind = .chords },
        .{ .lane = 2, .kind = .formula },
        .{ .lane = 3, .kind = .rhythm },
        .{ .lane = 3, .kind = .groove },
    };
    for (choices) |src| try t.click(press(.{ .change = .{ .source = src, .by = 1 } }));
    const g = &c.pattern.generator;
    try equal(0, g.lanes[0].melody.?);
    try equal(0, g.lanes[1].bass.?);
    try equal(0, g.progression.?);
    try equal(0, g.formula.?);
    try equal(0, g.lanes[3].rhythm.?);
    try equal(0, g.lanes[3].groove.?);
    try t.click(press(.{ .lane = 1 }));
    const rhythm = Chrono.Source{ .lane = 1, .kind = .rhythm };
    try t.click(press(.{ .catalog = rhythm }));
    try t.gone(cell(0, 0));
    try t.click(press(.{ .use = 1 }));
    try equal(1, g.lanes[1].rhythm.?);
    try t.click(.{ .generator_key = .{ .lane = 1, .field = .root, .by = 1 } });
    const key = c.pattern.keys[1].?;
    try t.click(cell(1, 0));
    if (c.pattern.cells[1][0].count > 0) try t.click(cell(1, 0));
    try t.click(.seed);
    try equal(key, c.pattern.keys[1].?);
    try equal(1, g.lanes[1].rhythm.?);
    try expect(c.pattern.cells[1][0].manual and c.pattern.cells[1][0].count == 0);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    const p = &copy.slot().?.clip.pattern;
    try equal(key, p.keys[1].?);
    try equal(c.pattern.cells[1][0], p.cells[1][0]);
    try expect(std.meta.eql(g.*, p.generator));
    try t.click(press(.{ .catalog = rhythm }));
    try t.click(press(.{ .use = null }));
    try expect(g.lanes[1].rhythm == null);
}

test "Chrono can start an empty slot, wraps pages and excludes steps beyond a partial bar" {
    const t = try open();
    defer t.deinit();
    const s = t.s;
    s.show(.{ .strip = 0, .scene = 2 });
    try t.click(press(.create));
    const c = &s.slot().?.clip;
    try expect(c.sequencer);
    c.settings.length = 4;
    s.setLength(19);
    try t.click(press(.{ .page = -1 }));
    try equal(1, t.ui.chrono.page);
    try t.gone(cell(0, 19));
    try t.click(cell(0, 18));
    try expect(c.pattern.cells[0][18].manual);
    try t.click(press(.{ .page = 1 }));
    try equal(0, t.ui.chrono.page);
    try t.click(.{ .launch = s.open });
    t.render(2);
    try expect(s.engine.playing.load(.monotonic));
}

test "Chrono overlay retains seven-note chords and rejects invalid or duplicate edits" {
    var c = Track.Clip.styled(.techno, 4);
    try expect(try Overlay.capture(alloc, &c) == null);
    var chord = Pattern.Cell{ .manual = true, .locked = true };
    for (0..7) |i| chord.add(@intCast(40 + i), @intCast(99 + i));
    c.pattern.cells[2][4] = chord;
    c.pattern.cells[2][5] = chord;
    c.pattern.cells[2][5].count = 0;
    const saved = (try Overlay.capture(alloc, &c)).?;
    defer alloc.free(saved.steps);
    var fresh = Track.Clip.styled(.techno, 4);
    try saved.restore(&fresh);
    try equal(chord, fresh.pattern.cells[2][4]);
    try equal(c.pattern.cells[2][5], fresh.pattern.cells[2][5]);
    var bad = saved.steps[0];
    bad.lane = 8;
    try std.testing.expectError(error.NotAProject, (Overlay{ .steps = &.{bad} }).restore(&fresh));
    bad.lane = 0;
    try std.testing.expectError(error.NotAProject, (Overlay{ .steps = &.{bad} }).restore(&fresh));
    bad.lane = 2;
    bad.step = 3;
    try std.testing.expectError(error.NotAProject, (Overlay{ .steps = &.{ bad, bad } }).restore(&fresh));
    try std.testing.expectError(error.NewerVersion, (Overlay{ .bass = "absent-entry" }).restore(&fresh));
}

fn rowCell(strip: usize, lane: u2, step: u8) Ui.Action {
    return press(.{ .cell = .{ .strip = strip, .lane = lane, .step = step } });
}

test "Chrono scene overview edits the chosen track and switches between song and row parts" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try s.addStrip(.drums);
    try s.addStrip(.synth);
    const audio = try s.addTrack(.audio);
    s.show(.{ .strip = 0, .scene = 0 });
    ui.screen.resize(1000, 640);
    try t.click(.{ .row = .{ .open = 0 } });
    try expect(ui.chrono.overview);
    try t.gone(press(.{ .track = audio }));
    try t.click(press(.{ .make = 1 }));
    try equal(1, s.open.strip);
    try equal(.drums, s.roleFor(1, 0));
    try t.click(rowCell(1, 3, 8));
    try expect(s.slot().?.clip.pattern.cells[3][8].manual);
    try expect(!s.strips.items[0].clips[0].?.body.notes.clip.pattern.cells[3][8].manual);

    // A default can be assigned before this track has its first clip.
    try t.click(press(.{ .track = 2 }));
    try t.click(press(.{ .assign = .bass }));
    try equal(.bass, s.assignedRole(2, 0));
    try equal(.bass, s.assignedRole(2, 1));
    try t.click(press(.{ .make = 2 }));
    const c = &s.slot().?.clip;
    try equal(0b1101, c.silent);
    try t.click(press(.{ .scope = .row }));
    try t.click(press(.{ .assign = .chords }));
    try equal(.chords, s.assignedRole(2, 0));
    try equal(.bass, s.assignedRole(2, 1));
    try equal(0b1011, c.silent);
    try t.click(press(.{ .track = 0 }));
    const src = Chrono.Source{ .strip = 2, .lane = 2, .kind = .chords };
    try t.click(press(.{ .change = .{ .source = src, .by = 1 } }));
    try equal(2, s.open.strip);
    try equal(0, c.pattern.generator.progression.?);
    try expect(s.strips.items[0].clips[0].?.body.notes.clip.pattern.generator.progression == null);
    try t.click(press(.{ .catalog = src }));
    try t.click(press(.{ .use = 1 }));
    try equal(1, c.pattern.generator.progression.?);
    try t.click(rowCell(2, 2, 3));
    try t.click(press(.{ .overview = false }));
    try expect(!ui.chrono.overview);
    try equal(2, ui.chrono.lane);
    try equal(3, ui.chrono.step);
    try expect(c.pattern.cells[2][3].manual);
    try t.click(press(.{ .overview = true }));
    try t.click(press(.{ .assign = null }));
    try equal(.bass, s.assignedRole(2, 0));
    try expect(s.strip().roles[0] == null);
    try t.click(press(.{ .enable = 2 }));
    try expect(!c.sequencer);
    try t.click(.{ .tab = .chrono });
    try expect(!ui.chrono.overview);
    _ = try t.spot(cell(1, 0));
}

test "Chrono overview scrolls long track lists and edits different clip lengths at minimum height" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    for (0..8) |_| _ = try s.addTrack(.midi);
    try s.newClip(.{ .strip = 1, .scene = 0 });
    s.setLength(7);
    s.show(.{ .strip = 0, .scene = 0 });
    s.slot().?.clip.settings.length = 4;
    s.setLength(24);
    ui.screen.resize(1000, 640);
    try t.click(.{ .row = .{ .open = 0 } });
    try t.click(.{ .pane = .minimum });
    const first = s.roleFor(0, 0).lane().?;
    const second = s.roleFor(1, 0).lane().?;
    _ = try t.spot(rowCell(1, second, 6));
    try t.gone(rowCell(1, second, 7));
    try t.click(press(.{ .group_page = 1 }));
    try t.gone(rowCell(1, second, 16));
    try t.gone(rowCell(0, first, 24));
    try t.click(rowCell(0, first, 23));
    try expect(s.slot().?.clip.pattern.cells[first][23].manual);
    try t.click(press(.{ .scroll = 1 }));
    try t.gone(press(.{ .track = 0 }));
    _ = try t.spot(press(.{ .track = 8 }));
    const detail = ui.areas().detail;
    ui.wheel(s, detail.x + 48, detail.y + 128, 0, -100);
    _ = try t.spot(press(.{ .track = 0 }));
    try t.gone(press(.{ .track = 8 }));
    s.pick(8);
    _ = try t.spot(press(.{ .track = 8 }));
}

test "Chrono Clip follows replacements on one slot and switches native roles" {
    const t = try open();
    defer t.deinit();
    const s = t.s;
    const id = s.slot().?.clip.id;
    _ = try s.load(0, .{ .kind = .drums }, null);
    _ = try t.spot(cell(3, 0));
    try t.gone(cell(0, 0));
    _ = try s.load(0, .{ .kind = .sh101 }, null);
    _ = try t.spot(cell(1, 0));
    try t.gone(cell(2, 0));
    try t.click(press(.{ .clip_role = 0 }));
    _ = try t.spot(cell(0, 0));
    try equal(0, t.ui.chrono.lane);
    _ = try s.load(0, .{ .kind = .keys }, null);
    try t.click(press(.{ .clip_role = 1 }));
    try t.click(press(.{ .clip_role = 2 }));
    _ = try t.spot(cell(2, 0));
    try equal(.chords, s.assignedRole(0, 0));
    try equal(.auto, s.assignedRole(0, 1));
    try equal(id, s.slot().?.clip.id);
    try t.click(.{ .tab = .clip });
    try t.click(press(.{ .clip_role = 0 }));
    try equal(.melody, s.assignedRole(0, 0));
    const profile = @import("../session.zig").Instrument.plugin;
    for (0..4) |i| try expect(profile.accepts(@intCast(i)));
}

test "Chrono instrument plug-in cycles all four clip roles including leaving drums" {
    const fake = @import("../../rack/plugin/fake.zig");
    try fake.reset();
    const t = try open();
    defer t.deinit();
    const s = t.s;
    _ = try s.load(0, .{ .plugin = &fake.entry(.clap, .instrument) }, null);
    try equal(.plugin, s.instrumentType(0));
    if (!s.slot().?.clip.sequencer) s.toggleSequencer();
    for ([_]u2{ 1, 2, 3, 0 }) |l| {
        try t.click(press(.{ .clip_role = l }));
        _ = try t.spot(cell(l, 0));
        const c = &s.slot().?.clip;
        try equal(l, c.generator_route.?.lane);
        try equal(~(@as(u4, 1) << l), c.silent);
    }
}
