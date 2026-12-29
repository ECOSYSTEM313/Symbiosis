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
