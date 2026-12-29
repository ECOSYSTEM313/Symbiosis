const std = @import("std");
const theory = @import("theory");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const papers = @import("../papers.zig");
const Test = @import("tests.zig").Test;
const Chord = theory.Chord;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const up = 0xf700;
const down = 0xf701;
const left = 0xf702;
const right = 0xf703;
const delete = 0x7f;

/// An empty clip of two bars on the first track, in the score.
fn open(t: Test) !*Track.Clip {
    try t.s.newClip(.{ .strip = 0, .scene = 3 });
    t.s.setLength(32);
    t.s.pickLane(0);
    try t.click(.score_view);
    try t.s.history.mark(t.s);
    return &t.s.slot().?.clip;
}
fn press(t: Test, ch: u16, mods: Ui.Mods) !void {
    var buf: [1]u8 = .{@truncate(ch)};
    var m = mods;
    m.text = if (ch < 0x7f) &buf else "";
    try expect(t.ui.key(t.s, ch, m));
}
fn typed(t: Test, text: []const u8) !void {
    for (text) |c| try press(t, c, .{});
}
fn notesAre(c: *const Track.Clip, want: []const [3]u32) !void {
    try equal(want.len, c.count);
    for (want, c.notes()) |w, n| try equal(w, [3]u32{ n.start, n.length, n.pitch });
}

test "letters write notes into the score, each as near to the last one as it can be" {
    const t = try Test.init();
    defer t.deinit();
    const c = try open(t);
    try expect(t.ui.score.on and t.ui.focus == .score);
    // Two quarters, a dotted one and an eighth, and then a half as a chord.
    try typed(t, "ce");
    try typed(t, ".g");
    try typed(t, "4b");
    try typed(t, "2c");
    try press(t, 'E', .{ .shift = true });
    try press(t, 'G', .{ .shift = true });
    try notesAre(c, &.{ .{ 0, 960, 72 }, .{ 960, 960, 76 }, .{ 1920, 1440, 79 }, .{ 3360, 480, 83 }, .{ 3840, 1920, 84 }, .{ 3840, 1920, 88 }, .{ 3840, 1920, 91 } });
    try equal(5760, t.ui.roll.at);
    // Undo takes the last one back, and Delete the chord, which is marked.
    t.ui.command(t.s, .undo);
    try equal(6, t.s.slot().?.clip.count);
    t.ui.command(t.s, .redo);
    const again = &t.s.slot().?.clip;
    try equal(7, again.count);
    try press(t, left, .{});
    try press(t, delete, .{});
    try equal(4, again.count);
    try press(t, left, .{});
    try equal(3360, t.ui.roll.at);
    // What is marked moves by a step of the scale, by an octave, and by a semitone.
    try press(t, up, .{});
    try equal(84, again.played[3].pitch);
    try press(t, down, .{ .shift = true });
    try equal(72, again.played[3].pitch);
    try press(t, down, .{ .option = true });
    try equal(71, again.played[3].pitch);
}
test "signs, touches, rests and triplets change what is marked" {
    const t = try Test.init();
    defer t.deinit();
    const c = try open(t);
    try typed(t, "f=");
    try equal(66, c.played[0].pitch);
    try equal(.sharp, c.played[0].sign);
    // Once more takes it away.
    try typed(t, "=");
    try equal(65, c.played[0].pitch);
    try equal(.auto, c.played[0].sign);
    try typed(t, "s");
    try equal(.staccato, c.played[0].touch);
    try typed(t, "ss");
    try equal(.staccato, c.played[0].touch);
    // A rest leaves a quarter out, and three eighths fit into the next one.
    try typed(t, "r4tdef");
    try notesAre(c, &.{ .{ 0, 960, 65 }, .{ 1920, 320, 62 }, .{ 2240, 320, 64 }, .{ 2560, 320, 65 } });
    try t.click(.{ .score = .{ .level = 5 } });
    try equal(116, c.played[3].velocity);
    // A value for one that was found again, and not only written, is meant for it.
    try press(t, left, .{});
    try typed(t, "t3");
    try equal(960, c.played[3].length);
}
test "the mouse writes, moves and takes away in the score" {
    const t = try Test.init();
    defer t.deinit();
    const c = try open(t);
    t.ui.draw(t.s);
    const f = for (t.ui.hits[0..t.ui.count]) |h| {
        if (std.meta.eql(h.action, Ui.Action{ .score = .sheet })) break h.at;
    } else return error.NotOnScreen;
    const p = t.ui.score.page.?.*;
    // On the middle line of the upper staff, a little behind the clefs.
    const x = f.x + @divTrunc(p.left + p.space, 2);
    const y = f.y + @divTrunc(p.tops[0] + 2 * p.space, 2);
    t.ui.down(t.s, x, y, 1);
    t.ui.up(t.s, x, y);
    try equal(0, c.count);
    t.ui.down(t.s, x, y, 2);
    t.ui.up(t.s, x, y);
    try notesAre(c, &.{.{ 0, 960, 71 }});
    // Up by two spaces, and later by a beat.
    const at = try t.spot(.{ .score = .{ .head = 0 } });
    t.drag(at, .{ at[0], at[1] - @divTrunc(2 * p.space, 2) });
    try equal(78 - 1, c.played[0].pitch);
    try equal(0, c.played[0].start);
    const from = try t.spot(.{ .score = .{ .head = 0 } });
    t.drag(from, .{ from[0] + 90, from[1] });
    try expect(c.played[0].start > 0 and c.played[0].start % 480 == 0);
    // A frame around it marks it, and a double click takes it away.
    try press(t, 0xf729, .{});
    t.ui.draw(t.s);
    t.drag(.{ f.x + 60, f.y + 20 }, .{ f.x + f.w - 4, f.y + f.h - 6 });
    try expect(c.played[0].marked);
    try t.press(.{ .score = .{ .head = 0 } }, 2);
    try equal(0, c.count);
    t.ui.command(t.s, .undo);
    try equal(1, t.s.slot().?.clip.count);
}
test "copy and paste work in the score, and swing moves the notes but not their picture" {
    const t = try Test.init();
    defer t.deinit();
    const c = try open(t);
    try typed(t, "4cdef");
    t.ui.command(t.s, .all);
    t.ui.command(t.s, .copy);
    try press(t, 0xf729, .{});
    for (0..4) |_| try press(t, right, .{});
    t.ui.command(t.s, .paste);
    try equal(8, c.count);
    t.ui.draw(t.s);
    const before = t.ui.score.page.?.score.items.len;
    const second = c.played[1].start;
    try t.click(.{ .score = .swing });
    try expect(c.swing and c.played[1].start > second);
    t.ui.draw(t.s);
    try equal(before, t.ui.score.page.?.score.items.len);
    try t.click(.{ .score = .swing });
    try equal(second, c.played[1].start);
}
test "the score reads in every window, in every meter and on every kind of staff" {
    const t = try Test.init();
    defer t.deinit();
    const c = try open(t);
    try typed(t, "5cdefgabc3d2e1f");
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1440, 900 }, .{ 2560, 1300 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        for (0..theory.write.meters.len) |_| {
            for (0..4) |_| {
                t.ui.draw(t.s);
                const p = t.ui.score.page.?;
                try equal(c.meter, for (theory.write.meters, 0..) |m, i| {
                    if (std.meta.eql(m, p.score.meter)) break i;
                } else 99);
                for (p.columns[1..], p.columns[0 .. p.columns.len - 1]) |a, b| try expect(a.x >= b.x and a.tick > b.tick);
                try t.click(.{ .score = .staves });
            }
            try t.click(.{ .score = .meter });
        }
    }
    // Drums have heads of their own.
    t.s.pickLane(Track.drum_lane);
    try t.click(.{ .score = .sheet });
    _ = Ui.Score.put(t.ui, t.s, 33, false);
    t.ui.draw(t.s);
    try equal(.drums, t.ui.score.page.?.score.clefs[0]);
}

fn put(t: Test, name: []const u8) !void {
    try typed(t, name[0..1]);
    try expect(t.ui.typing == .chord);
    for (name[1..]) |c| try press(t, c, .{});
    try press(t, '\r', .{});
    try expect(t.ui.typing == .none);
}
fn chordsAre(t: Test, want: []const []const u8) !void {
    try equal(want.len, t.s.chords.count);
    for (want, t.s.chords.list()) |w, x| {
        var buf: [Chord.longest]u8 = undefined;
        try same(w, x.chord.text(t.s.chords.home, &buf));
    }
}
test "chords are typed one after the other, and the key is found from them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.chords.clear();
    try t.click(.{ .tab = .chords });
    for ([_][]const u8{ "Dm7", "G7", "Cmaj7", "A7/E" }) |x| try put(t, x);
    try chordsAre(t, &.{ "Dm7", "G7", "Cmaj7", "A7/E" });
    try equal(4 * 3840, s.chords.long);
    try equal(0, s.chords.home.tonic);
    // What is no chord changes nothing.
    try typed(t, "g");
    for ("zz") |c| try press(t, c, .{});
    try press(t, '\r', .{});
    try equal(4, s.chords.count);
    try expect(std.mem.find(u8, t.ui.status, "no chord") != null);
    // The arrows walk back and move the chord, and Delete takes it away.
    try press(t, left, .{});
    try press(t, up, .{});
    try chordsAre(t, &.{ "Dm7", "G7", "Cmaj7", "Bb7/F" });
    try press(t, delete, .{});
    try equal(3, s.chords.count);
    t.ui.command(s, .undo);
    try equal(4, s.chords.count);
    // A step of the scale, and the same one with a seventh.
    try press(t, 0xf729, .{});
    try typed(t, "4");
    try chordsAre(t, &.{ "F", "G7", "Cmaj7", "Bb7/F" });
    try typed(t, "4");
    try chordsAre(t, &.{ "Fmaj7", "G7", "Cmaj7", "Bb7/F" });
    // The engine knows them as well, for devices that follow.
    var pairs: [64]@import("../../rack/signal.zig").Pair = undefined;
    s.engine.playing.store(true, .release);
    s.engine.render(&pairs);
    try equal(4, s.engine.chords.count);
}
test "every button of the chords does its work" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .tab = .chords });
    try t.click(.{ .chords = .{ .write = .all } });
    try equal(4, s.chords.count);
    try equal(4 * 3840, s.chords.long);
    // Only the gap is filled.
    const kept = s.chords;
    s.chords.remove(2);
    try t.click(.{ .chords = .{ .write = .gaps } });
    try equal(4, s.chords.count);
    for ([_]usize{ 0, 1, 3 }) |i| try equal(kept.steps[i], s.chords.steps[i]);
    try t.click(.{ .chords = .{ .long = .twice } });
    try equal(8, s.chords.count);
    try t.click(.{ .chords = .{ .long = .less } });
    try equal(7 * 3840, s.chords.long);
    try t.click(.{ .chords = .{ .long = .half } });
    try equal(3, s.chords.count);
    // The key stays when somebody has chosen it, and goes along with the chords.
    try t.click(.{ .chords = .{ .tonic = 1 } });
    const tonic = s.chords.key.?.tonic;
    try t.click(.{ .chords = .{ .move = 1 } });
    try equal((@as(u32, tonic) + 1) % 12, s.chords.key.?.tonic);
    try t.click(.{ .chords = .found });
    try expect(s.chords.key == null);
    // Rows from the list, from the beginning on.
    try press(t, 0xf729, .{});
    try t.click(.{ .chords = .{ .row = 1 } });
    try t.click(.{ .chords = .use });
    try expect(s.chords.count >= 2 and s.chords.steps[0].at == 0);
    // Ideas for the place, and for the chord that is there.
    for (0..2) |_| {
        t.ui.draw(s);
        const idea = for (0..t.ui.count) |i| {
            const h = t.ui.hits[t.ui.count - 1 - i];
            if (h.action == .chords and h.action.chords == .chip) break h.action.chords.chip;
        } else return error.NotOnScreen;
        try t.click(.{ .chords = .{ .chip = idea } });
        try equal(idea, s.chords.steps[0].chord);
        try t.click(.{ .chords = .ideas });
    }
    for ([_]Ui.Chords.Press{ .count, .lay, .bass, .daring, .{ .shape = 1 }, .listen }) |x| try t.click(.{ .chords = x });
    try expect(t.ui.chords.tour != null);
    _ = t.ui.tick(s);
    try expect(t.ui.trial.count >= 3);
    try t.click(.{ .chords = .clear });
    try expect(!s.chords.on());
    try expect(t.ui.chords.tour == null);
}
test "chords go into a clip as notes and are found in it again" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try s.newClip(.{ .strip = 0, .scene = 3 });
    s.setLength(16);
    s.pickLane(0);
    try t.click(.{ .tab = .chords });
    s.chords.clear();
    for ([_][]const u8{ "Am", "F", "C", "G" }) |x| try put(t, x);
    try t.click(.{ .chords = .notes });
    const c = &s.slot().?.clip;
    // It was empty, so it became as long as they are.
    try equal(64, c.steps);
    try equal(4 * 5, c.count);
    try t.click(.{ .chords = .notes });
    try equal(4 * 5, c.count);
    s.chords.clear();
    try t.click(.{ .chords = .hear });
    try chordsAre(t, &.{ "Am", "F", "C", "G" });
    try equal(4 * 3840, s.chords.long);
}
test "the beginning of a chord goes with the mouse, beat by beat" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.chords.clear();
    try t.click(.{ .tab = .chords });
    for ([_][]const u8{ "C", "F", "G" }) |x| try put(t, x);
    const a = try t.spot(.{ .chords = .{ .edge = 1 } });
    const b = try t.spot(.{ .chords = .{ .edge = 2 } });
    t.drag(a, .{ a[0] + @divTrunc(b[0] - a[0], 4), a[1] });
    try equal(3840 + 960, s.chords.steps[1].at);
    t.ui.command(s, .undo);
    try equal(3840, s.chords.steps[1].at);
}

test "a clip that was saved as MusicXML or MIDI comes back with all of its notes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var room: [512]u8 = undefined;
    const folder = room[0..try tmp.dir.realPath(std.testing.io, &room)];
    const c = try open(t);
    try typed(t, "c=s.d4e3fg");
    try press(t, 'B', .{ .shift = true });
    s.chords.clear();
    s.chords.key = .{ .tonic = 2, .scale = 0 };
    s.chords.touched();
    _ = s.chords.put(0, Chord.read("D").?);
    _ = s.chords.put(3840, Chord.read("A7").?);
    try s.history.mark(s);
    const was = c.*;
    // Without a folder there is nothing but an explanation.
    try t.click(.{ .score = .{ .save = .midi } });
    try expect(std.mem.find(u8, t.ui.status, "folder") != null);
    defer t.ui.exports.folder = "";
    // Nothing was exported yet, so the folder is not there.
    var deep: [1024]u8 = undefined;
    t.ui.exports.folder = try std.fmt.bufPrint(&deep, "{s}/Music/Exports", .{folder});
    try papers.save(t.ui, s, .midi);
    var made = try tmp.dir.openDir(std.testing.io, "Music/Exports", .{ .iterate = true });
    defer made.close(std.testing.io);
    var files = made.iterate();
    try expect(std.mem.endsWith(u8, (try files.next(std.testing.io)).?.name, ".mid"));
    t.ui.exports.folder = folder;
    for ([_]papers.Form{ .xml, .midi }) |form| {
        // The second one gets a name of its own.
        for (0..2) |_| try papers.save(t.ui, s, form);
        const end = if (form == .xml) "musicxml" else "mid";
        var it = tmp.dir.iterate();
        var first: ?[]const u8 = null;
        var n: usize = 0;
        var name: [256]u8 = undefined;
        while (try it.next(std.testing.io)) |e| if (std.mem.endsWith(u8, e.name, end)) {
            n += 1;
            if (first == null) {
                @memcpy(name[0..e.name.len], e.name);
                first = name[0..e.name.len];
            }
        };
        try equal(2, n);
        const path = try std.fs.path.join(std.testing.allocator, &.{ folder, first.? });
        defer std.testing.allocator.free(path);
        const tracks = s.strips.items.len;
        try t.ui.receive(s, &.{path}, .fresh);
        try equal(tracks + 1, s.strips.items.len);
        const back = &s.slot().?.clip;
        try equal(was.count, back.count);
        for (was.played[0..was.count], back.notes()) |a, b| {
            try equal(a.start, b.start);
            try equal(a.pitch, b.pitch);
            if (form == .xml) {
                try equal(a.length, b.length);
                try equal(a.touch, b.touch);
            } else try equal(a.sounds().long, b.length);
        }
        try equal(was.steps, back.steps);
        t.ui.command(s, .undo);
    }
}
test "a file with several parts goes to new tracks of the grid and of the timeline" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var song = theory.Song.init(std.testing.allocator);
    defer song.deinit();
    const a = song.arena.allocator();
    // More bars than fit into a clip, and more notes.
    for ([_][]const u8{ "Flute", "Kit" }, 0..) |name, k| {
        var p = theory.Song.Part{ .name = name, .drums = k == 1 };
        for (0..70 * 16) |i| try p.notes.append(a, .{ .start = @intCast(i * 240), .length = 200, .pitch = if (k == 1) 36 else 72, .velocity = 90 });
        try song.parts.append(a, p);
    }
    try song.speeds.append(a, .{ .at = 0, .bpm = 91 });
    const text = try theory.midi.write(std.testing.allocator, &song);
    defer std.testing.allocator.free(text);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "Two parts.mid", .data = text });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "Broken.mid", .data = "RIFF and nothing else" });
    var room: [512]u8 = undefined;
    const folder = room[0..try tmp.dir.realPath(std.testing.io, &room)];
    const path = try std.fs.path.join(std.testing.allocator, &.{ folder, "Two parts.mid" });
    defer std.testing.allocator.free(path);
    const broken = try std.fs.path.join(std.testing.allocator, &.{ folder, "Broken.mid" });
    defer std.testing.allocator.free(broken);
    const before = s.strips.items.len;
    try std.testing.expectError(error.NoMidiFile, t.ui.receive(s, &.{broken}, .fresh));
    try equal(before, s.strips.items.len);
    try t.ui.receive(s, &.{path}, .fresh);
    try equal(before + 2, s.strips.items.len);
    for (s.strips.items[before..], [_][]const u8{ "Flute", "Kit" }, 0..) |*x, name, k| {
        try same(name, x.name.text());
        var total: usize = 0;
        for (x.clips) |y| if (y) |z| {
            total += z.body.notes.clip.count;
            for (z.body.notes.clip.notes()) |n| try equal(@as(u32, if (k == 1) Track.drum_lane else 0), n.lane);
        };
        try equal(70 * 16, total);
    }
    // This song has its own tempo already, and says so.
    try expect(std.mem.find(u8, t.ui.status, "91") != null);
    try t.click(.{ .view = .timeline });
    try t.ui.receive(s, &.{path}, .{ .lane = .{ .strip = null, .tick = 3840 } });
    try equal(before + 4, s.strips.items.len);
    const line = s.strips.items[before + 2].line.items;
    try expect(line.len >= 2);
    try equal(3840, line[0].at);
    try equal(line[0].end(), line[1].at);
    // And the whole timeline goes out again.
    var whole = try papers.collect(std.testing.allocator, s, &t.ui.work, true, .midi);
    defer whole.deinit();
    try equal(2, whole.parts.items.len);
    try equal(70 * 16, whole.parts.items[0].notes.items.len);
    try equal(3840, whole.parts.items[0].notes.items[0].start);
}
pub fn whatever(seed: u64) !void {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    _ = try open(t);
    const letters = "abcdefgABCDEFG1234567.tr=-nslvmL \r" ++ "\x1b\x7f";
    const others = [_]u16{ up, down, left, right, 0xf729, 0xf72b, ',', 0xf72d };
    for (0..260) |_| {
        t.ui.draw(s);
        const x = r.uintLessThan(u32, 100);
        if (x < 4) {
            t.ui.screen.resize(r.intRangeAtMost(i32, 1000, 1700), r.intRangeAtMost(i32, 640, 1000));
        } else if (x < 10) {
            // From one of the two to the other, and back to a clip that is there.
            if (s.slot() == null) try s.newClip(.{ .strip = 0, .scene = r.uintLessThan(usize, 4) });
            const p = try t.spot(if (r.boolean()) .score_view else .{ .tab = .chords });
            t.ui.down(s, p[0], p[1], 1);
            t.ui.up(s, p[0], p[1]);
        } else if (x < 16) {
            const all = [_]Ui.Command{ .undo, .redo, .cut, .copy, .paste, .all, .duplicate };
            t.ui.command(s, all[r.uintLessThan(usize, all.len)]);
        } else if (x < 58) {
            // Something of theirs, a click, a double click or a way with the mouse.
            var n: usize = 0;
            var chosen: ?Ui.Hit = null;
            for (t.ui.hits[0..t.ui.count]) |h| if (h.action == .score or h.action == .chords or h.action == .segment or h.action == .longer or h.action == .times) {
                n += 1;
                if (r.uintLessThan(usize, n) == 0) chosen = h;
            };
            const h = chosen orelse continue;
            const p = [2]i32{ h.at.x + r.uintLessThan(u31, @intCast(h.at.w)), h.at.y + r.uintLessThan(u31, @intCast(h.at.h)) };
            t.ui.fine = r.uintLessThan(u32, 5) == 0;
            t.ui.down(s, p[0], p[1], 1);
            if (r.uintLessThan(u32, 3) == 0) for (0..3) |_| {
                t.ui.move(s, p[0] + r.intRangeAtMost(i32, -300, 300), p[1] + r.intRangeAtMost(i32, -80, 80));
                t.ui.draw(s);
            };
            t.ui.up(s, p[0], p[1]);
            if (r.uintLessThan(u32, 4) == 0) {
                t.ui.down(s, p[0], p[1], 2);
                t.ui.up(s, p[0], p[1]);
            }
            t.ui.fine = false;
        } else if (x < 64) {
            const d = t.ui.areas().detail;
            const a = r.intRangeAtMost(i32, -200, 200);
            const b = r.intRangeAtMost(i32, -200, 200);
            if (r.boolean()) t.ui.wheel(s, d.x + 300, d.y + 200, a, b) else t.ui.zoom(s, d.x + 300, d.y + 200, 0.5 + r.float(f64) * 1.5);
        } else {
            const ch: u16 = if (r.uintLessThan(u32, 3) == 0) others[r.uintLessThan(usize, others.len)] else letters[r.uintLessThan(usize, letters.len)];
            const text = [1]u8{@truncate(ch)};
            _ = t.ui.key(s, ch, .{ .shift = r.uintLessThan(u32, 4) == 0, .option = r.uintLessThan(u32, 6) == 0, .text = if (ch < 0x7f and ch >= ' ') &text else "" });
        }
        _ = t.ui.tick(s);
        // Whatever happened, a clip and the chords are what playback can rely on.
        for (s.strips.items) |*y| for (y.clips) |z| if (z) |q| if (q.body == .notes) {
            const c = &q.body.notes.clip;
            var last: u32 = 0;
            for (c.notes()) |n| {
                try expect(n.start >= last and n.length >= 1);
                last = n.start;
            }
        };
        const h = &s.chords;
        var last: ?u32 = null;
        for (h.list()) |z| {
            try expect((last == null or z.at > last.?) and z.at < h.long);
            last = z.at;
        }
        try expect(h.long <= theory.Harmony.longest and t.ui.chords.at <= h.long);
    }
}
test "whatever is clicked and typed in the score and in the chords, both stay whole" {
    // The last one undoes a chord and goes on before anything is drawn.
    for ([_]u64{ 0, 1, 2, 3, 4, 5, 200 }) |seed| try whatever(seed);
}

test "chord sheet updates voicings and selects attacks without creating a clip" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.workspace.pane = .maximum;
    t.ui.screen.resize(1440, 900);
    s.show(.{ .strip = 0, .scene = 3 });
    try expect(s.slot() == null);
    s.chords = .{ .voicing = .{ .count = 2, .bass = false } };
    const c = Chord.read("C").?;
    try expect(s.chords.put(0, c));
    try expect(s.chords.put(120, c));
    s.chords.resize(32 * theory.Harmony.bar);
    try t.click(.{ .tab = .chords });
    try t.click(.{ .chords = .score });
    t.ui.draw(s);
    const page = t.ui.score.progression.page orelse return error.ExpectedChordSheet;
    try equal(32, page.score.bars);
    try equal(4, page.spots.len);
    const old = page.seed;
    try t.click(.{ .score = .{ .pick_chord = 1 } });
    try equal(120, t.ui.chords.at);
    try equal(.chords, t.ui.focus);
    try t.click(.{ .score = .{ .bar = 1 } });
    try equal(theory.Harmony.bar, t.ui.chords.at);
    try t.click(.{ .score = .{ .bar = -1 } });
    try equal(0, t.ui.chords.at);
    // Changing just the voicing must also refresh a cached score.
    s.chords.voicing.count = 3;
    t.ui.draw(s);
    try expect(t.ui.score.progression.page.?.seed != old);
    try equal(6, t.ui.score.progression.page.?.spots.len);
    t.ui.chords.at = s.chords.long - 120;
    t.ui.draw(s);
    try expect(t.ui.score.progression.from > 0);
    try t.click(.{ .score = .ideas });
    try expect(!t.ui.score.harmony and t.ui.score.progression.page == null);
    try expect(s.slot() == null);
}

test "chord sheet exports its own attacks and an exact partial last beat to MusicXML and MIDI" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var room: [512]u8 = undefined;
    t.ui.exports.folder = room[0..try tmp.dir.realPath(std.testing.io, &room)];
    defer t.ui.exports.folder = "";
    t.ui.workspace.pane = .maximum;
    t.ui.screen.resize(1440, 900);
    const clip = try open(t);
    try typed(t, "c");
    const before = clip.played[0];
    s.chords = .{ .voicing = .{ .count = 2, .bass = false } };
    const chord = Chord.read("C/E").?;
    try expect(s.chords.put(0, chord));
    try expect(s.chords.put(120, chord));
    try expect(s.chords.put(960, chord));
    s.chords.resize(1280);
    try t.click(.{ .tab = .chords });
    try t.click(.{ .chords = .score });
    try t.click(.{ .score = .{ .save = .xml } });
    try t.click(.{ .score = .{ .save = .midi } });
    try equal(1, clip.count);
    try equal(before.pitch, clip.played[0].pitch);
    try equal(before.length, clip.played[0].length);
    for ([_][]const u8{ "Untitled - Chords.musicxml", "Untitled - Chords.mid" }, 0..) |path, i| {
        const data = try tmp.dir.readFileAlloc(std.testing.io, path, alloc, .limited(128_000));
        defer alloc.free(data);
        var song = if (i == 0) try theory.xml.read(alloc, data) else try theory.midi.read(alloc, data);
        defer song.deinit();
        try equal(1, song.parts.items.len);
        const notes = song.parts.items[0].notes.items;
        try equal(6, notes.len);
        for ([_]u32{ 0, 120, 960 }, [_]u32{ 120, 840, 320 }, 0..) |at, len, j| {
            try equal(4, notes[2 * j].pitch % 12);
            for (notes[j * 2 ..][0..2]) |n| {
                try equal(at, n.start);
                try equal(len, n.length);
            }
        }
        if (i == 0) {
            try equal(3, song.chords.items.len);
            for (song.chords.items) |step| try equal(chord, step.chord);
        }
    }
}
