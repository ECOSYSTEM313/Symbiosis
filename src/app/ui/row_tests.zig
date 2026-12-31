const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Track = @import("../../rack/track.zig");
const Test = @import("tests.zig").Test;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const alloc = std.testing.allocator;

test "row settings can be copied without clips, duplicated with clips, undone and relaunched" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try t.click(.{ .row = .{ .open = 0 } });
    try expect(ui.tab == .chrono and ui.expandedClip());
    try expect(!s.engine.playing.load(.acquire));
    const source = s.opened().?.id();
    const initial = s.engine.tempo.load(.monotonic);
    try t.click(.{ .row = .{ .root = 1 } });
    try t.click(.{ .row = .{ .scale = 1 } });
    try t.click(.{ .row = .follow });
    const p = try t.spot(.{ .row = .drag });
    t.drag(p, .{ p[0], p[1] - 31 });
    const saved = s.scene_settings[0];
    try equal(initial + 7.75, saved.tempo.?);
    try equal(initial, s.engine.tempo.load(.monotonic));
    ui.fine = true;
    try t.click(.{ .row = .{ .bpm = 1 } });
    try equal(Session.Timeline.tempered(initial + 7.76), s.scene_settings[0].tempo.?);
    try t.click(.{ .row = .{ .bpm = -1 } });
    ui.fine = false;
    try expect(saved.follow_chords);
    try t.click(.{ .row = .copy });
    try t.click(.{ .row = .{ .bpm = -1 } });
    try t.click(.{ .clip_step = .next_clip });
    try t.click(.{ .row = .paste });
    try expect(s.opened() == null);
    try equal(saved, s.scene_settings[1]);
    try expect(try s.history.undo(s));
    try equal(Session.Scene{}, s.scene_settings[1]);
    try expect(try s.history.redo(s));
    try equal(saved, s.scene_settings[1]);
    try t.click(.{ .clip_step = .previous_clip });
    try t.click(.{ .row = .duplicate });
    try equal(2, s.open.scene);
    try equal(s.scene_settings[0], s.scene_settings[2]);
    try expect(source != s.opened().?.id());
    try equal(0, s.strip().launched.?);
    try t.click(.{ .scene = 2 });
    try equal(saved.tempo.? - 1, s.engine.tempo.load(.monotonic));
    try equal(2, s.strip().launched.?);
}

test "row key survives style changes and moves, keeps recorded notes and lane overrides" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    const played = Track.Clip.Played{ .start = 0, .length = 480, .pitch = 67, .lane = 0, .velocity = 114 };
    try expect(c.add(played));
    c.pattern.keys[1] = .{ .tonic = 11, .scale = 2 };
    const key = Session.Scene.Key{ .tonic = 2, .scale = 1 };
    s.setScene(0, .{ .key = key, .tempo = 119.25 });
    try s.addStrip(.synth);
    try s.newClip(.{ .strip = 1, .scene = 0 });
    try equal(key.tonic, s.slot().?.clip.settings.root);
    try equal(key.scale, s.slot().?.clip.settings.scale);
    s.show(.{ .strip = 0, .scene = 0 });
    s.newSeed();
    const original = c.native_key.?;
    const dest = try s.duplicateScene(0);
    for (s.strips.items) |*strip| {
        try expect(strip.clips[0].?.id() != strip.clips[dest].?.id());
        try equal(key.tonic, strip.clips[dest].?.body.notes.clip.settings.root);
    }
    try equal(key.scale, c.settings.scale);
    try equal(11, c.pattern.settingsFor(c.settings, 1).root);
    try equal(played, c.notes()[0]);
    try s.moveClip(.{ .strip = 0, .scene = 0 }, .{ .strip = 0, .scene = 8 });
    try equal(original.tonic, c.settings.root);
    try equal(original.scale, c.settings.scale);
    try expect(c.native_key == null);
    try equal(played, c.notes()[0]);
    for (0..Session.scenes) |i| s.setScene(i, .{ .tempo = 91 });
    try std.testing.expectError(error.TooManyClips, s.duplicateScene(dest));
}

test "row chord follow uses the song clock and keeps an arranged copy through project reload" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const c = &s.slot().?.clip;
    s.chords.key = .{ .tonic = 0, .scale = 0 };
    try expect(s.chords.put(0, .{ .root = 0 }));
    try expect(s.chords.put(1920, .{ .root = 7, .bass = 11 }));
    const row = Session.Scene{ .key = .{ .tonic = 2, .scale = 0 }, .tempo = 123.75, .follow_chords = true };
    s.setScene(0, row);
    try equal(2, c.atTick(0).key.?);
    try equal(1, c.atTick(1920).key.?);
    try equal(2, c.atTick(3840).key.?);
    const previous = c.version;
    s.chords.set(0, .{ .root = 5, .kind = .minor });
    Session.Timeline.tell(s);
    try expect(c.version != previous);
    try equal(7, c.atTick(0).key.?);
    try equal(5, s.chords.steps[0].chord.root);
    var room: [8]@import("theory").write.At = undefined;
    const visible = Ui.Score.visibleChords(s, 3840, &room);
    try equal(2, Ui.Score.keyIn(t.ui, s).tonic);
    try equal(c.atTick(0).chord, visible[0].chord.mask());
    try equal(c.atTick(1920).key.?, visible[1].chord.lowest());
    c.pattern.keys[0] = .{ .tonic = 8, .scale = 1 };
    try expect(c.pattern.settingsFor(c.atTick(0), 0).key == null);
    _ = try Session.Timeline.addScene(s, 0, 3840);
    try equal(123.75, Session.Timeline.bpmAt(s, 3840));
    const saved = try Project.write(alloc, s);
    defer alloc.free(saved);
    const copy = try Project.read(alloc, 48000, saved);
    defer copy.destroy();
    try equal(row, copy.scene_settings[0]);
    const after = &copy.slot().?.clip;
    try equal(c.pattern.keys, after.pattern.keys);
    try equal(c.atTick(0).chord, after.atTick(0).chord);
    const arranged = &copy.strip().line.items[0].leaf.slot.body.notes.clip;
    try equal(c.atTick(0).chord, arranged.atTick(0).chord);
    try equal(c.atTick(1920).key, arranged.atTick(1920).key);
    copy.setScene(0, .{});
    try expect(after.atTick(0).key == null);
    try equal(7, arranged.atTick(0).key.?);
}

test "row settings and generator keys reject invalid musical ranges" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const plain = try Project.write(alloc, s);
    defer alloc.free(plain);
    try expect(std.mem.find(u8, plain, "scene_settings") == null);
    try expect(std.mem.find(u8, plain, "generator_keys") == null);
    for ([_]Session.Scene{ .{ .tempo = 1 }, .{ .tempo = 241 }, .{ .key = .{ .tonic = 12, .scale = 0 } }, .{ .key = .{ .tonic = 5, .scale = 63 } } }) |bad| {
        s.scene_settings[0] = bad;
        const bytes = try Project.write(alloc, s);
        defer alloc.free(bytes);
        try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bytes));
    }
    s.scene_settings[0] = .{};
    s.slot().?.clip.pattern.keys[0] = .{ .tonic = 15, .scale = 0 };
    const bytes = try Project.write(alloc, s);
    defer alloc.free(bytes);
    try std.testing.expectError(error.NotAProject, Project.read(alloc, 48000, bytes));
}

test "row editor and Clip keep a custom divider height across min max split drag and window resizing" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.screen.resize(1360, 900);
    ui.side = true;
    try t.click(.{ .pane = .maximum });
    try expect(ui.expandedClip() and !ui.side);
    try t.click(.{ .pane = .restore });
    try expect(ui.side and !ui.expandedClip());
    try t.click(.{ .workspace = .clip });
    try expect(ui.expandedClip());
    var grip = try t.spot(.split);
    try expect(ui.splitHover(grip[0], grip[1]));
    t.drag(grip, .{ grip[0], grip[1] + 250 });
    try expect(!ui.expandedClip());
    const height = ui.areas().detail.h;
    try expect(height > 240 and ui.areas().main.h >= 180);
    try t.click(.{ .pane = .minimum });
    try equal(240, ui.areas().detail.h);
    try t.click(.{ .pane = .maximum });
    try expect(ui.expandedClip());
    try t.click(.{ .pane = .restore });
    try equal(height, ui.areas().detail.h);
    try t.press(.split, 2);
    try expect(ui.expandedClip());
    try t.press(.split, 2);
    try equal(height, ui.areas().detail.h);
    ui.screen.resize(1000, 640);
    try expect(ui.areas().main.h >= 180);
    try t.click(.{ .tab = .chrono });
    try t.click(.{ .pane = .minimum });
    _ = try t.spot(.{ .row = .duplicate });
    _ = try t.spot(.{ .chrono = .{ .cell = .{ .lane = 3, .step = 15 } } });
    try t.click(.view_lock);
    grip = try t.spot(.split);
    try expect(!ui.splitHover(grip[0], grip[1]));
    const locked = ui.areas();
    t.drag(grip, .{ grip[0], 50 });
    try t.click(.{ .pane = .maximum });
    try equal(locked, ui.areas());
    try t.click(.view_lock);
    ui.screen.resize(1360, 900);
    try t.click(.{ .tab = .clip });
    try t.click(.{ .pane = .restore });
    try equal(height, ui.areas().detail.h);
}

test "row editor returns to the same Timeline block through Studio" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const id = try Session.Timeline.add(s, 0, 0, s.opened().?, null);
    try t.click(.{ .view = .timeline });
    try Session.Timeline.show(s, id);
    try t.click(.{ .tab = .chrono });
    try expect(!s.time.front and t.ui.tab == .chrono);
    try t.click(.{ .workspace = .studio });
    try expect(s.time.front);
    try equal(id, s.time.open.?);
}

test "the tempo that a row brings is no step to take back, and one that waits for its bar outlasts an undo" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const h = &s.history;
    const c = &s.slot().?.clip;
    const initial = s.engine.tempo.load(.monotonic);
    const fast = initial + 12;
    s.setScene(0, .{ .tempo = fast });
    try h.mark(s);
    // Stopped, the row's tempo counts at once. That is nothing to take back.
    var steps = h.now;
    s.launchScene(0);
    try equal(fast, s.engine.tempo.load(.monotonic));
    try h.mark(s);
    try equal(steps, h.now);
    // Taking a note back leaves the tempo, and the note can come again.
    try expect(c.add(.{ .start = 0, .length = 240, .pitch = 60, .lane = 0, .velocity = 100 }));
    try h.mark(s);
    try equal(steps + 1, h.now);
    try expect(try h.undo(s));
    try equal(0, s.slot().?.clip.notes().len);
    try equal(fast, s.engine.tempo.load(.monotonic));
    try expect(try h.redo(s));
    try equal(1, s.slot().?.clip.notes().len);
    try equal(fast, s.engine.tempo.load(.monotonic));
    // A tempo that is set by hand is a step as before, also back to that of the row.
    Session.Timeline.setTempo(s, 0, 100);
    try h.mark(s);
    Session.Timeline.setTempo(s, 0, fast);
    try h.mark(s);
    try equal(steps + 3, h.now);
    try expect(try h.undo(s));
    try equal(100, s.engine.tempo.load(.monotonic));
    try expect(try h.undo(s));
    try equal(fast, s.engine.tempo.load(.monotonic));
    try expect(try h.redo(s));
    try expect(try h.redo(s));
    // While the song plays, the tempo of a row waits for the bar. An undo before
    // that takes the note back and not the wish of the row.
    const slow = initial - 20;
    s.setScene(1, .{ .tempo = slow });
    try h.mark(s);
    s.engine.perform(true);
    t.render(1);
    s.launchScene(1);
    try equal(fast, s.engine.tempo.load(.monotonic));
    try expect(s.slot().?.clip.add(.{ .start = 480, .length = 240, .pitch = 62, .lane = 0, .velocity = 100 }));
    try h.mark(s);
    steps = h.now;
    try expect(try h.undo(s));
    try equal(1, s.slot().?.clip.notes().len);
    try equal(slow, s.engine.tempo.state.load(.acquire).queued);
    // Two bars at the faster tempo are over long before this.
    t.render(48000 * 4 / 512);
    try equal(slow, s.engine.tempo.load(.monotonic));
    // The note is still there to bring back, and the tempo is no step of its own.
    try expect(try h.redo(s));
    try equal(2, s.slot().?.clip.notes().len);
    try equal(slow, s.engine.tempo.load(.monotonic));
    try h.mark(s);
    try equal(steps, h.now);
    // Two rows one after the other, with nothing else in between. The tempo of the
    // first has come when the second is launched, and neither is a step.
    s.launchScene(0);
    t.render(48000 * 4 / 512);
    try equal(fast, s.engine.tempo.load(.monotonic));
    s.launchScene(1);
    try h.mark(s);
    try equal(steps, h.now);
    try equal(slow, s.engine.tempo.state.load(.acquire).queued);
    t.render(48000 * 4 / 512);
    try equal(slow, s.engine.tempo.load(.monotonic));
    try h.mark(s);
    try equal(steps, h.now);
    // A row that is called off before its bar leaves nothing behind: the same tempo
    // set by hand is a step.
    s.launchScene(0);
    s.backAll();
    try equal(0, s.engine.rowed);
    Session.Timeline.setTempo(s, 0, fast);
    try h.mark(s);
    try equal(steps + 1, h.now);
    try expect(try h.undo(s));
    try equal(slow, s.engine.tempo.load(.monotonic));
}

test "a row shows the notes of all its clips stacked, and a click opens one of them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1280, 800);
    try t.click(.{ .row = .{ .open = 0 } });
    try t.click(.{ .row = .{ .lens = .roll } });
    _ = try t.spot(.{ .row = .{ .lens = .roll } });
    const roll = ui.row.view.made.?;
    const parts = roll.song.?.parts.items.len;
    try expect(parts > 2);
    // A short clip goes round until the longest one is done.
    for (roll.song.?.parts.items, roll.origins) |part, o| for (part.notes.items) |n| try expect(n.start < roll.long and o.once <= roll.long);
    try t.click(.{ .row = .{ .lens = .notes } });
    _ = try t.spot(.{ .row = .{ .lens = .notes } });
    const made = ui.row.view.made.?;
    try equal(parts, made.staves.parts.len);
    // What sounds together stands together: all staves share their places.
    for (made.staves.parts) |part| try equal(made.staves.parts[0].page.columns.ptr, part.page.columns.ptr);
    try expect(made.staves.width > 0);
    // Scrolling stays inside the picture.
    ui.row.view.wheel(s, 100000, 100000);
    _ = try t.spot(.{ .row = .{ .lens = .notes } });
    ui.row.view.wheel(s, -100000, -100000);
    const first = made.origins[0].strip;
    try t.click(.{ .row = .{ .show = first } });
    try expect(ui.tab == .clip and ui.score.on);
    try equal(first, s.open.strip);
}

/// Two empty clips in a row of their own, and the row stacked.
const Pair = struct {
    t: Test,
    strips: [2]usize,
    fn init(lens: Ui.Row.View.Lens) !Pair {
        const t = try Test.init();
        errdefer t.deinit();
        t.ui.screen.resize(1280, 800);
        const s = t.s;
        var strips: [2]usize = undefined;
        var n: usize = 0;
        _ = try s.addTrack(.midi);
        for (s.strips.items, 0..) |*x, i| if (n < 2 and x.sort() == .midi) {
            strips[n] = i;
            n += 1;
            try s.newClip(.{ .strip = i, .scene = 3 });
            const c = &s.at(.{ .strip = i, .scene = 3 }).?.body.notes.clip;
            c.sequencer = false;
            c.count = 0;
            s.pickLane(0);
            s.commit();
        };
        try equal(2, n);
        try t.click(.{ .row = .{ .open = 3 } });
        try t.click(.{ .row = .{ .lens = lens } });
        t.ui.draw(s);
        try s.history.mark(s);
        return .{ .t = t, .strips = strips };
    }
    fn clip(p: Pair, k: usize) *@import("../../rack/track.zig").Clip {
        return &p.t.s.at(.{ .strip = p.strips[k], .scene = 3 }).?.body.notes.clip;
    }
    /// Where note `i` of a clip is drawn in the roll.
    fn box(p: Pair, k: usize, i: usize) [4]i32 {
        const View = Ui.Row.View;
        const v = &p.t.ui.row.view;
        const part = &v.made.?.song.?.parts.items[k];
        const b = v.boxOf(v.topOf(k), View.keysOf(p.t.ui, k, part), &part.notes.items[i]);
        return .{ b.x, b.y, b.w, b.h };
    }
    fn twice(p: Pair, x: i32, y: i32) void {
        for (1..3) |n| {
            p.t.ui.down(p.t.s, x, y, n);
            p.t.ui.up(p.t.s, x, y);
            p.t.ui.draw(p.t.s);
        }
    }
};
test "notes are written, moved and taken away where the clips are stacked" {
    const p = try Pair.init(.roll);
    const t = p.t;
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    // Both are there although nobody has written in them.
    try equal(2, ui.row.view.made.?.origins.len);
    const f = ui.row.view.look.field;
    for (0..2) |k| p.twice(f.x + 60, ui.row.view.topOf(k) + @divTrunc(ui.row.view.look.tall, 2));
    try equal(1, p.clip(0).count);
    try equal(1, p.clip(1).count);
    // The row stays in sight, and the track that was touched is the open one.
    try expect(ui.tab == .chrono and s.open.strip == p.strips[1]);
    // One is dragged to the right and up.
    try t.click(.{ .row = .{ .size = .taller } });
    try t.click(.{ .row = .{ .size = .longer } });
    // The buttons zoom around the middle, so go back to the beginning.
    ui.row.view.wheel(s, -100000, -100000);
    ui.draw(s);
    const before = p.clip(0).played[0];
    const b = p.box(0, 0);
    t.drag(.{ b[0] + 1, b[1] }, .{ b[0] + 81, b[1] - 12 });
    const after = p.clip(0).played[0];
    try expect(after.start > before.start and after.pitch > before.pitch);
    try equal(before.length, after.length);
    try expect(try s.history.undo(s));
    try equal(before.start, p.clip(0).played[0].start);
    // What the mouse goes around is marked in both clips, and Delete takes both.
    try t.click(.{ .row = .{ .size = .fit } });
    ui.draw(s);
    const g = ui.row.view.look.field;
    t.drag(.{ g.x + 2, g.y + 1 }, .{ g.x + g.w - 4, ui.row.view.topOf(1) + ui.row.view.look.tall - 2 });
    try expect(p.clip(0).played[0].marked and p.clip(1).played[0].marked);
    // They also go along together.
    const was = [_]u32{ p.clip(0).played[0].start, p.clip(1).played[0].start };
    ui.draw(s);
    const c = p.box(0, 0);
    t.drag(.{ c[0] + 1, c[1] }, .{ c[0] + 100, c[1] });
    try expect(p.clip(0).played[0].start > was[0]);
    try equal(p.clip(0).played[0].start - was[0], p.clip(1).played[0].start - was[1]);
    _ = ui.key(s, 0x7f, .{});
    try equal(0, p.clip(0).count);
    try equal(0, p.clip(1).count);
}
test "zooming keeps what is under the mouse, and FIT shows the whole row again" {
    const p = try Pair.init(.roll);
    const t = p.t;
    defer t.deinit();
    const ui = t.ui;
    const f = ui.row.view.look.field;
    const x = f.x + @divTrunc(f.w, 3);
    const v = &ui.row.view;
    const tick = @as(f64, @floatFromInt(x - f.x + v.from)) / v.look.per;
    ui.zoom(t.s, x, f.y + 10, 4);
    ui.draw(t.s);
    try std.testing.expectApproxEqAbs(4, v.wide, 0.001);
    try std.testing.expectApproxEqAbs(tick, @as(f64, @floatFromInt(x - f.x + v.from)) / v.look.per, 20);
    // Over the names the tracks grow instead.
    const tall = v.look.tall;
    ui.zoom(t.s, f.x - 20, f.y + 10, 2);
    ui.draw(t.s);
    try equal(2 * tall, v.look.tall);
    try std.testing.expectApproxEqAbs(4, v.wide, 0.001);
    // The ruler turns time and carries it along.
    const r = try t.spot(.{ .row = .ruler });
    t.drag(r, .{ r[0], r[1] + 60 });
    try expect(v.wide > 8);
    try t.click(.{ .row = .{ .size = .fit } });
    ui.draw(t.s);
    try equal(0, v.from);
    try equal(tall, v.look.tall);
    // It never leaves its limits, whatever anybody turns.
    for ([_]f64{ 1e9, 1e-9 }) |by| {
        ui.zoom(t.s, x, f.y + 10, by);
        ui.zoom(t.s, f.x - 20, f.y + 10, by);
        ui.draw(t.s);
    }
    try equal(1, v.wide);
}
test "stacked staves are written with the mouse and the letters" {
    const p = try Pair.init(.notes);
    const t = p.t;
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const st = &ui.row.view.made.?.staves;
    const f = ui.row.view.look.field;
    const part = st.parts[1];
    // The middle of the staff of the second track.
    p.twice(f.x + 6, f.y + @divTrunc(part.top + part.page.tops[0] + 2 * part.page.space, 2));
    try equal(0, p.clip(0).count);
    try equal(1, p.clip(1).count);
    try expect(ui.focus == .score and s.open.strip == p.strips[1]);
    t.type_("ceg");
    try equal(4, p.clip(1).count);
    try expect(ui.tab == .chrono);
    // A head goes up by one step of the scale.
    ui.draw(s);
    const now = &ui.row.view.made.?.staves;
    const q = now.parts[1].page.spots[0];
    const was = p.clip(1).played[0].pitch;
    const at = [2]i32{ f.x + @divTrunc(q.x - ui.row.view.from, 2) + 4, f.y + @divTrunc(now.parts[1].top + q.y - ui.row.view.under, 2) };
    t.drag(at, .{ at[0], at[1] - @divTrunc(now.parts[1].page.space, 4) - 1 });
    const pitch = p.clip(1).played[0].pitch;
    try expect(pitch > was and pitch <= was + 2);
    // Delete takes the marked one.
    _ = ui.key(s, 0x7f, .{});
    try equal(3, p.clip(1).count);
}
