const std = @import("std");
const Ui = @import("../ui.zig");
const Drum = @import("../../rack/drum.zig");
const Track = @import("../../rack/track.zig");
const Project = @import("../project.zig");
const Test = @import("tests.zig").Test;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const up = 0xf700;
const down = 0xf701;
const left = 0xf702;
const right = 0xf703;

/// An empty clip of one bar on the first track, in the tracker.
fn open(t: Test) !*Track.Clip {
    try t.s.newClip(.{ .strip = 0, .scene = 3 });
    t.s.setLength(16);
    try t.click(.tracker_view);
    try t.s.history.mark(t.s);
    return &t.s.slot().?.clip;
}
fn press(t: Test, ch: u16) !void {
    var buf: [1]u8 = .{@truncate(ch)};
    try expect(t.ui.key(t.s, ch, .{ .text = if (ch < 0x80) &buf else "" }));
    t.ui.release(t.s, ch);
}
fn typed(t: Test, text: []const u8) !void {
    for (text) |c| try press(t, c);
}

test "the tracker writes notes with the keys into the clip that the piano roll shows" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    var c = try open(t);
    try expect(ui.tracker.on and ui.focus == .tracker);
    try equal(396, ui.tall.get(.clip));
    // C and D, a row each, and the cursor goes on.
    try typed(t, "as");
    try equal(2, c.count);
    try equal(2, ui.tracker.row);
    for (c.notes(), [_]u32{ 0, 240 }, [_]u7{ 60, 62 }) |n, start, pitch| {
        try equal(start, n.start);
        try equal(240, n.length);
        try equal(pitch, n.pitch);
        try equal(100, n.velocity);
        try equal(s.lane(), n.lane);
    }
    // Digits go into the field under the cursor, one behind the other.
    try press(t, up);
    try press(t, right);
    try typed(t, "64");
    try equal(64, c.played[1].velocity);
    try press(t, right);
    try typed(t, "50");
    try equal(360, c.played[1].start);
    try press(t, right);
    try typed(t, "2");
    try equal(480, c.played[1].length);
    try press(t, right);
    try typed(t, "50=");
    try equal(51, c.played[1].chance);
    try press(t, right);
    try typed(t, "3");
    try equal(3, c.played[1].repeats);
    try press(t, right);
    try typed(t, "25");
    try equal(25, c.played[1].offset);
    try press(t, right);
    try typed(t, "1");
    try expect(c.played[1].backwards);
    // Delete puts a field back to where it rests.
    try press(t, 0x7f);
    try expect(!c.played[1].backwards);
    try typed(t, "1");
    try press(t, right);
    try equal(.condition, ui.tracker.field);
    try typed(t, "2");
    try equal(2, c.played[1].condition);
    try press(t, right);
    try equal(.chance_group, ui.tracker.field);
    try typed(t, "7");
    try equal(7, c.played[1].chance_group);
    // On into the next column, and back.
    try press(t, right);
    try equal(1, ui.tracker.column);
    try equal(.note, ui.tracker.field);
    try press(t, left);
    try equal(0, ui.tracker.column);
    // It is all there after the song was written and read.
    const text = try Project.write(std.testing.allocator, s);
    defer std.testing.allocator.free(text);
    const other = try Project.read(std.testing.allocator, 48000, text);
    defer other.destroy();
    const again = &other.at(.{ .strip = 0, .scene = 3 }).?.body.notes.clip;
    try equal(c.count, again.count);
    for (c.notes(), again.notes()) |a, b| try equal(a, b);
    // The list of changes says so, also when only such a setting differs.
    {
        const Compare = @import("../compare.zig");
        var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const was = try Project.sketch(a, s);
        c.played[1].chance = 80;
        const is = try Project.sketch(a, s);
        c.played[1].chance = 51;
        const report = try Compare.compare(a, &try Compare.read(a, was), &try Compare.read(a, is));
        var said = false;
        for (report.lines) |line| said = said or std.mem.find(u8, line.text, "note settings") != null;
        try expect(said);
    }
    // A cell is copied, pasted a row further on, and taken away again.
    ui.command(s, .copy);
    try press(t, down);
    try press(t, down);
    ui.command(s, .paste);
    try equal(3, c.count);
    try equal(c.played[1].chance, c.played[2].chance);
    try equal(3 * 240 + 120, c.played[2].start);
    ui.command(s, .undo);
    c = &s.slot().?.clip;
    try equal(2, c.count);
    // A chord goes side by side.
    ui.tracker.row = 0;
    ui.tracker.column = 1;
    ui.tracker.field = .note;
    try typed(t, "d");
    try equal(3, c.count);
    try equal(1, c.played[1].voice);
    try equal(64, c.played[1].pitch);
    // On the drum lane of this track, the pads of its rack are the columns.
    try equal(8, Ui.Tracker.columns(s));
    try t.click(.{ .lane_of = Track.drum_lane });
    try equal(Drum.pads, Ui.Tracker.columns(s));
    // A cell of the last pad is pasted on another lane before anything is drawn.
    ui.tracker.column = Drum.pads - 1;
    ui.tracker.row = 0;
    try typed(t, "77");
    ui.command(s, .copy);
    s.pickLane(0);
    ui.command(s, .paste);
    try expect(ui.tracker.column < 8 and ui.tracker.left <= ui.tracker.column);
    ui.draw(s);
}

test "on a drum rack each pad is a column of the tracker" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try s.addStrip(.drums);
    const i = for (0..s.strips.items.len) |i| {
        if (s.strips.items.len - 1 - i != 0 and s.strips.items[s.strips.items.len - 1 - i].keys == Track.drum_lane) break s.strips.items.len - 1 - i;
    } else return error.NoDrumTrack;
    s.show(.{ .strip = @intCast(i), .scene = 0 });
    try s.newClip(s.open);
    s.setLength(16);
    try t.click(.tracker_view);
    const c = &s.slot().?.clip;
    try expect(Ui.Tracker.drums(s));
    try equal(Drum.pads, Ui.Tracker.columns(s));
    // A velocity is enough for a hit.
    try typed(t, "90");
    try equal(1, c.count);
    try equal(36, c.played[0].pitch);
    try equal(90, c.played[0].velocity);
    try equal(Track.drum_lane, c.played[0].lane);
    // Any key of the piano hits the pad of the column, and the cursor goes on.
    ui.tracker.column = 2;
    try typed(t, "j");
    try equal(2, c.count);
    try equal(38, c.played[1].pitch);
    try equal(1, ui.tracker.row);
    // The grid can be clicked, and twice puts a hit or takes it away.
    ui.draw(s);
    const a = Ui.Tracker.area(ui, t.s);
    ui.down(s, a.x + 200, a.y + 5 * 13 + 4, 1);
    ui.up(s, a.x + 200, a.y + 5 * 13 + 4);
    try equal(5, ui.tracker.row);
    for (1..3) |n| {
        ui.down(s, a.x + 200, a.y + 5 * 13 + 4, n);
        ui.up(s, a.x + 200, a.y + 5 * 13 + 4);
    }
    try equal(3, c.count);
    for (1..3) |n| {
        ui.down(s, a.x + 200, a.y + 5 * 13 + 4, n);
        ui.up(s, a.x + 200, a.y + 5 * 13 + 4);
    }
    try equal(2, c.count);
    // Finer rows leave the notes where they are in time.
    ui.tracker.row = 4;
    try t.click(.tracker_size);
    try equal(8, ui.tracker.row);
    try equal(32, Ui.Tracker.rows(ui, c));
    try equal(0, c.played[0].start);
    // It plays, and the tab leads back to the clip view.
    ui.command(s, .new_clip);
    try t.click(.{ .tab = .clip });
    try expect(!ui.tracker.on and ui.focus == .clip);
}

test "tracker keeps old GM aliases on their original drum until an upper pad gets a sound" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const c = try open(t);
    try t.click(.{ .lane_of = Track.drum_lane });
    const id = Ui.Tracker.drumKit(s).?.id;
    s.patch.find(id).?.set(Drum.legacy, 1);
    try expect(c.add(.{ .start = 0, .length = 80, .velocity = 91, .lane = Track.drum_lane, .pitch = 52 }));
    ui.tracker.column = 49 - Drum.first_key;
    try equal(52, Ui.Tracker.noteHere(ui, s).?.pitch);
    try expect(Ui.Tracker.copy(ui, s));
    ui.tracker.column = Drum.bank;
    try equal(null, Ui.Tracker.chosen(ui, s));
    try typed(t, "a87");
    Ui.Tracker.paste(ui, s);
    try equal(1, c.count);
    try equal(0, ui.tracker.row);
    try std.testing.expectEqualStrings(Ui.Tracker.alias_warning, ui.status);
    try s.setPad(id, Drum.bank, .dust_hat);
    try equal(52, Ui.Tracker.noteHere(ui, s).?.pitch);
    ui.tracker.row = 1;
    try typed(t, "88");
    try equal(2, c.count);
    try equal(52, c.played[1].pitch);
    try equal(88, c.played[1].velocity);
}
