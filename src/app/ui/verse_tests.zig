const std = @import("std");
const theory = @import("theory");
const words = @import("words");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Track = @import("../../rack/track.zig");
const Sung = @import("../sung.zig");
const papers = @import("../papers.zig");
const Test = @import("tests.zig").Test;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const up = 0xf700;
const down = 0xf701;
const left = 0xf702;
const right = 0xf703;
const delete = 0x7f;

fn key(t: Test, ch: u16) !void {
    try expect(t.ui.key(t.s, ch, .{}));
}
fn open(t: Test, text: []const u8) !void {
    t.ui.command(t.s, .lyrics);
    try expect(t.ui.typing == .verse and Ui.Verse.inSight(t.ui));
    if (text.len > 0) try t.s.lyrics.set(std.testing.allocator, text);
    try t.s.history.mark(t.s);
    t.ui.draw(t.s);
}
fn clip(t: Test) *Track.Clip {
    return &t.s.slot().?.clip;
}
/// An empty clip with notes that follow each other, each of them a beat long.
fn melody(t: Test, pitches: []const u7) !void {
    try t.s.newClip(.{ .strip = 0, .scene = 3 });
    t.s.setLength(16 * 8);
    t.s.pickLane(0);
    for (pitches, 0..) |p, i| try expect(clip(t).add(.{ .start = @intCast(i * 960), .length = 900, .pitch = p, .lane = 0, .velocity = 90 }));
    t.s.commit();
    try t.s.history.mark(t.s);
}
fn sung(t: Test, want: []const u8) !void {
    var buf: [512]u8 = undefined;
    var n: usize = 0;
    for (clip(t).notes()) |m| {
        const end: []const u8 = switch (m.sung.after) {
            .word => " ",
            .more => "-",
            .line => "/",
        };
        n += (try std.fmt.bufPrint(buf[n..], "{s}{s}", .{ if (m.sung.on()) m.sung.text() else "_", if (m.sung.on()) end else " " })).len;
    }
    try same(want, buf[0..n]);
}

test "the words of the song are typed, and what was typed in one go is undone in one go" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try open(t, "");
    t.type_("Night after night");
    try key(t, '\r');
    t.type_("I hold the light");
    try same("Night after night\nI hold the light", s.lyrics.text.items);
    t.ui.command(s, .undo);
    try same("Night after night\n", s.lyrics.text.items);
    t.ui.command(s, .undo);
    t.ui.command(s, .undo);
    try expect(!s.lyrics.on());
    for (0..3) |_| t.ui.command(s, .redo);
    t.ui.draw(s);
    try same("Night after night\nI hold the light", s.lyrics.text.items);
    try same(s.lyrics.text.items, t.ui.verse.script.text.items);
    // Typing goes on, for the text still has the keys. Space is a space there, and plays
    // once writing has ended.
    try expect(t.ui.typing == .verse);
    t.type_("s now");
    try expect(std.mem.endsWith(u8, s.lyrics.text.items, "lights now") or std.mem.find(u8, s.lyrics.text.items, "s now") != null);
    try expect(!s.engine.playing.load(.monotonic));
    try key(t, 0x1b);
    try expect(t.ui.typing == .none);
    try key(t, ' ');
    try expect(s.engine.playing.load(.monotonic));
    try key(t, ' ');
    // Copy and paste are about the text while it has the keys.
    try key(t, '\r');
    t.ui.command(s, .all);
    t.ui.command(s, .copy);
    t.ui.command(s, .cut);
    try expect(!s.lyrics.on());
    t.ui.command(s, .paste);
    t.ui.command(s, .paste);
    try equal(6, std.mem.count(u8, s.lyrics.text.items, "ight"));
}
test "a click on a rhyme writes it, and a related word takes the place of its own" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.screen.resize(1400, 900);
    try open(t, "Under the light\n");
    try key(t, down);
    t.ui.draw(s);
    // On the empty line, the end of the line before is what counts.
    try expect(t.ui.verse.rhymed > 20);
    const first = words.book.get(t.ui.verse.rhymes[0].index);
    try expect(words.rhyme.words(&words.say.say("light"), &words.say.say(first.word())) == .perfect);
    try t.click(.{ .verse = .{ .rhyme = 0 } });
    try expect(std.mem.endsWith(u8, s.lyrics.text.items, first.word()));
    // Held, the list stays with its word.
    try key(t, 0xf729);
    try key(t, up);
    try key(t, 0xf72b);
    try t.click(.{ .verse = .hold });
    try key(t, down);
    t.ui.draw(s);
    try same("light", t.ui.verse.held.?.letters[0..5]);
    try t.click(.{ .verse = .hold });
    try t.click(.{ .verse = .{ .count = 2 } });
    t.ui.draw(s);
    // With two of them wished for, those come first.
    try equal(2, t.ui.verse.rhymes[0].syllables);
    try s.lyrics.set(std.testing.allocator, "Happy days");
    t.ui.draw(s);
    try key(t, 0xf729);
    try t.click(.{ .verse = .{ .panel = .related } });
    t.ui.draw(s);
    try expect(t.ui.verse.related > 0);
    try t.click(.{ .verse = .{ .kin = 0 } });
    try expect(std.mem.endsWith(u8, s.lyrics.text.items, " days") and !std.mem.startsWith(u8, s.lyrics.text.items, "Happy") and std.ascii.isUpper(s.lyrics.text.items[0]));
}
test "a line that could stand there takes the place of the one that does, and all of them come around" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const text = "One\nTwo\n~ Three\n~ Four\nFive";
    try open(t, text);
    try key(t, down);
    try t.click(.{ .verse = .swap });
    try same("One\nThree\n~ Four\n~ Two\nFive", s.lyrics.text.items);
    for (0..2) |_| try t.click(.{ .verse = .swap });
    try same(text, s.lyrics.text.items);
    // Headings count on.
    try t.click(.{ .verse = .{ .heading = .verse } });
    try t.click(.{ .verse = .{ .heading = .verse } });
    try expect(std.mem.find(u8, s.lyrics.text.items, "[Verse 1]\n") != null and std.mem.find(u8, s.lyrics.text.items, "[Verse 2]\n") != null);
}
test "words go to the notes of a melody, and come back from them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try melody(t, &.{ 60, 62, 64, 65, 67, 65, 64 });
    try open(t, "[Verse 1]\nNeon city\nHold me now\n\n[Chorus]\nToo many syllables for these few notes here");
    try key(t, down);
    try t.click(.{ .verse = .onto });
    try sung(t, "Ne-on cit-y/Hold me now/");
    try same("Ne", clip(t).played[0].sung.text());
    t.ui.command(s, .undo);
    try sung(t, "_ _ _ _ _ _ _ ");
    t.ui.command(s, .redo);
    try sung(t, "Ne-on cit-y/Hold me now/");
    // Of a longer text, what has no note is told.
    for (0..5) |_| try key(t, down);
    try t.click(.{ .verse = .onto });
    try expect(std.mem.find(u8, t.ui.status, "found no note") != null);
    try expect(clip(t).played[0].sung.on());
    // A clip with notes of its own stays as it is.
    clip(t).played[0].sung = .{};
    s.commit();
    try t.click(.{ .verse = .{ .melody = .sing } });
    try equal(7, clip(t).count);
    try expect(std.mem.find(u8, t.ui.status, "notes of its own") != null);
    // An empty place gets a new melody, and another one each time.
    s.show(.{ .strip = 0, .scene = 5 });
    for (0..5) |_| try key(t, up);
    try t.click(.{ .verse = .{ .melody = .sing } });
    try sung(t, "Ne-on cit-y/Hold me now/");
    try equal(0, clip(t).steps % 16);
    const was = clip(t).*;
    try t.click(.{ .verse = .{ .melody = .speak } });
    try equal(7, clip(t).count);
    try expect(!std.meta.eql(was.played[0..7].*, clip(t).played[0..7].*));
    // And its words come back as lines.
    t.ui.command(s, .all);
    t.ui.command(s, .delete);
    try expect(!s.lyrics.on());
    try t.click(.{ .verse = .from });
    try same("Neon city\nHold me now", s.lyrics.text.items);
}
test "syllables are typed onto the notes of the score" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try melody(t, &.{ 60, 62, 64, 65, 67 });
    try t.click(.score_view);
    t.ui.roll.at = 0;
    try key(t, 'w');
    try expect(t.ui.typing == .sung);
    t.type_("hel-lo my");
    try key(t, '\r');
    t.ui.draw(s);
    try sung(t, "hel-lo my/_ _ ");
    // An empty one goes on, so the syllable before is sung on two notes. Backspace in an
    // empty one goes back.
    try key(t, ' ');
    t.type_("love");
    try key(t, 0x1b);
    try expect(t.ui.typing == .none);
    try sung(t, "hel-lo my/_ _ ");
    try key(t, 'w');
    t.type_("love\r");
    try sung(t, "hel-lo my/_ love/");
    try expect(t.ui.typing == .none);
    try key(t, 'w');
    for (0..5) |_| try key(t, delete);
    t.ui.command(s, .undo);
    t.ui.draw(s);
    // The same in the piano roll.
    try t.click(.score_view);
    s.pickLane(0);
    t.ui.draw(s);
    t.ui.command(s, .words);
    t.ui.draw(s);
}
test "the words of a song are in its file, with those on the notes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const alloc = std.testing.allocator;
    // One without any is written as before.
    const bare = try Project.write(alloc, s);
    defer alloc.free(bare);
    try expect(!std.mem.startsWith(u8, bare, "{\"symbiosis\":11,"));
    try melody(t, &.{ 60, 62, 64 });
    try open(t, "Caf\xc3\xa9 \"noir\"");
    try t.click(.{ .verse = .onto });
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.startsWith(u8, text, "{\"symbiosis\":11,"));
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    try same(s.lyrics.text.items, back.lyrics.text.items);
    const c = &back.strips.items[0].clips[3].?.body.notes.clip;
    for (c.notes(), clip(t).notes()) |a, b| try expect(std.meta.eql(a.sung, b.sung));
    try expect(c.played[0].sung.on());
}
test "words leave as files with their times, and come back from them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var room: [512]u8 = undefined;
    t.ui.exports.folder = room[0..try tmp.dir.realPath(std.testing.io, &room)];
    defer t.ui.exports.folder = "";
    try open(t, "");
    try t.click(.{ .verse = .{ .save = .txt } });
    try same("There are no words yet.", t.ui.status);
    try melody(t, &.{ 60, 62, 64, 65, 67, 65, 64 });
    s.engine.tempo.store(120, .monotonic);
    try open(t, "Neon city\nHold me now");
    t.ui.typing = .none;
    try t.click(.{ .verse = .{ .save = .lrc } });
    try expect(std.mem.find(u8, t.ui.status, "TO CLIP") != null);
    try t.click(.{ .verse = .onto });
    t.ui.command(s, .all);
    // Only what is marked goes there, so all of it does now.
    try t.click(.{ .verse = .onto });
    for ([_]words.timed.Form{ .lrc, .srt, .vtt, .txt }) |f| try t.click(.{ .verse = .{ .save = f } });
    const lrc = try tmp.dir.readFileAlloc(std.testing.io, "Untitled - Lyrics.lrc", alloc, .limited(10_000));
    defer alloc.free(lrc);
    try expect(std.mem.find(u8, lrc, "[00:00.00]<00:00.00>Neon <00:01.00>city") != null);
    try expect(std.mem.find(u8, lrc, "[00:02.00]<00:02.00>Hold <00:02.50>me") != null);
    const srt = try tmp.dir.readFileAlloc(std.testing.io, "Untitled - Lyrics.srt", alloc, .limited(10_000));
    defer alloc.free(srt);
    try expect(std.mem.startsWith(u8, srt, "1\n00:00:00,000 --> "));
    t.ui.command(s, .all);
    t.ui.command(s, .delete);
    const path = try std.fs.path.join(alloc, &.{ t.ui.exports.folder, "Untitled - Lyrics.lrc" });
    defer alloc.free(path);
    try t.ui.receive(s, &.{path}, .fresh);
    try same("Neon city\nHold me now", s.lyrics.text.items);
    // Notes bring their words along, if the song has none.
    try papers.save(t.ui, s, .midi);
    try papers.save(t.ui, s, .xml);
    var it = tmp.dir.iterate();
    var n: usize = 0;
    while (try it.next(std.testing.io)) |e| if (std.mem.endsWith(u8, e.name, ".mid") or std.mem.endsWith(u8, e.name, ".musicxml")) {
        const file = try std.fs.path.join(alloc, &.{ t.ui.exports.folder, e.name });
        defer alloc.free(file);
        try s.lyrics.set(alloc, "");
        try t.ui.receive(s, &.{file}, .fresh);
        try same("Neon city\nHold me now", s.lyrics.text.items);
        n += 1;
    };
    try equal(2, n);
}
test "the stage follows what is sung, on the timeline and in the grid" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.command(s, .stage);
    try expect(!t.ui.stage.on);
    try melody(t, &.{ 60, 62, 64, 65, 67, 65, 64 });
    try open(t, "Neon city\nHold me now");
    t.ui.command(s, .stage);
    try expect(t.ui.stage.on);
    // Without times it is a text to read.
    t.ui.draw(s);
    for (0..5) |_| try key(t, down);
    t.ui.draw(s);
    try equal(1, t.ui.stage.at);
    try key(t, 0x1b);
    try expect(!t.ui.stage.on);
    t.ui.command(s, .all);
    try t.click(.{ .verse = .onto });
    try t.click(.{ .verse = .stage });
    t.ui.draw(s);
    try equal(7, t.ui.stage.all.?.items.len);
    try t.click(.{ .stage = .close });
    try expect(!t.ui.stage.on);
    t.ui.visit(s, .timeline);
    _ = try Session.Timeline.add(s, 0, 7680, &.{ .body = .{ .notes = s.strips.items[0].clips[3].?.body.notes }, .name = .{} }, null);
    t.ui.command(s, .stage);
    t.ui.draw(s);
    try equal(7680, t.ui.stage.all.?.ticks[0][0]);
    try key(t, down);
    try equal(1, t.ui.stage.at);
    try equal(7680 + 4 * 960, Session.Timeline.place(s));
    try key(t, ' ');
    t.render(4);
    t.ui.draw(s);
    try key(t, ' ');
}
test "all parts of the lyrics can be drawn in every window" {
    const t = try Test.init();
    defer t.deinit();
    try melody(t, &.{ 60, 62, 64, 65, 67, 65, 64 });
    try open(t, "[Intro]\n\n[Verse 1]\nZxqv \xe6\x84\x9b \xc3\xa9t\xc3\xa9 fi|re " ++ "a very long line that goes on and on and on and never seems to come to any end, for whoever sings it has no breath left at all by now" ++ "\n~ other\n# note\n[Chorus]\nla\n[Chorus]");
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1360, 820 }, .{ 2200, 1300 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        for (std.enums.values(@TypeOf(t.ui.verse.panel))) |p| {
            t.ui.verse.panel = p;
            for (0..10) |_| {
                try key(t, down);
                t.ui.draw(t.s);
            }
            for (0..10) |_| try key(t, up);
        }
        try t.click(.{ .verse = .stage });
        t.ui.draw(t.s);
        try key(t, 0x1b);
        t.ui.command(t.s, .lyrics);
    }
}
pub fn whatever(seed: u64) !void {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    var random = std.Random.DefaultPrng.init(seed);
    const r = random.random();
    try melody(t, &.{ 60, 62, 64, 65, 67, 65, 64 });
    try open(t, "[Verse 1]\nNeon rivers in the night\n~ Every window has a light\n\n[Chorus]\nHold on\n[Chorus]\n");
    const letters = "abe tion's -~#[]|\n\r\x7f\x7f \x1bwW\t";
    const others = [_]u16{ up, down, left, right, 0xf729, 0xf72b, 0xf72c, 0xf72d, 0xf728 };
    for (0..240) |_| {
        t.ui.draw(s);
        const x = r.uintLessThan(u32, 100);
        if (x < 4) {
            t.ui.screen.resize(r.intRangeAtMost(i32, 1000, 1700), r.intRangeAtMost(i32, 640, 1000));
        } else if (x < 14) {
            if (s.slot() == null) s.show(.{ .strip = 0, .scene = 3 });
            const p = t.spot(switch (r.uintLessThan(u32, 4)) {
                0 => .score_view,
                1 => .{ .tab = .clip },
                else => .{ .tab = .lyrics },
            }) catch continue;
            t.ui.down(s, p[0], p[1], 1);
            t.ui.up(s, p[0], p[1]);
        } else if (x < 24) {
            const all = [_]Ui.Command{ .undo, .redo, .cut, .copy, .paste, .all, .delete, .words, .stage, .lyrics, .page };
            t.ui.command(s, all[r.uintLessThan(usize, all.len)]);
        } else if (x < 55) {
            var n: usize = 0;
            var chosen: ?Ui.Hit = null;
            for (t.ui.hits[0..t.ui.count]) |h| if (h.action == .verse and h.action.verse != .save or h.action == .stage or h.action == .notes or h.action == .note or h.action == .score and h.action.score != .save) {
                n += 1;
                if (r.uintLessThan(usize, n) == 0) chosen = h;
            };
            const h = chosen orelse continue;
            const p = [2]i32{ h.at.x + r.uintLessThan(u31, @intCast(h.at.w)), h.at.y + r.uintLessThan(u31, @intCast(h.at.h)) };
            t.ui.fine = r.uintLessThan(u32, 5) == 0;
            t.ui.down(s, p[0], p[1], 1);
            if (r.uintLessThan(u32, 3) == 0) {
                t.ui.move(s, p[0] + r.intRangeAtMost(i32, -300, 300), p[1] + r.intRangeAtMost(i32, -80, 80));
                t.ui.draw(s);
            }
            t.ui.up(s, p[0], p[1]);
            if (r.uintLessThan(u32, 4) == 0) {
                t.ui.down(s, p[0], p[1], 2);
                t.ui.up(s, p[0], p[1]);
            }
            t.ui.fine = false;
        } else if (x < 60) {
            const d = t.ui.areas().detail;
            t.ui.wheel(s, d.x + r.intRangeAtMost(i32, 20, d.w - 20), d.y + 150, r.intRangeAtMost(i32, -200, 200), r.intRangeAtMost(i32, -200, 200));
        } else {
            const ch: u16 = if (r.uintLessThan(u32, 3) == 0) others[r.uintLessThan(usize, others.len)] else letters[r.uintLessThan(usize, letters.len)];
            const text = [1]u8{@truncate(ch)};
            _ = t.ui.key(s, ch, .{ .shift = r.uintLessThan(u32, 4) == 0, .option = r.uintLessThan(u32, 6) == 0, .text = if (ch < 0x7f and ch >= ' ') &text else "" });
        }
        _ = t.ui.tick(s);
        // The text is one everywhere, and so is what lies on the notes.
        try expect(std.unicode.utf8ValidateSlice(s.lyrics.text.items));
        t.ui.draw(s);
        if (Ui.Verse.inSight(t.ui) and !t.ui.stage.on) try same(s.lyrics.text.items, t.ui.verse.script.text.items);
        for (s.strips.items) |*y| for (y.clips) |z| if (z) |q| if (q.body == .notes) for (q.body.notes.clip.notes()) |n| {
            try expect(std.unicode.utf8ValidateSlice(n.sung.text()) and n.length >= 1);
        };
    }
    const alloc = std.testing.allocator;
    const file = try Project.write(alloc, s);
    defer alloc.free(file);
    const back = try Project.read(alloc, 48000, file);
    defer back.destroy();
    try same(s.lyrics.text.items, back.lyrics.text.items);
}
test "whatever is clicked and typed in the lyrics, the text and the notes stay whole" {
    for (0..6) |seed| try whatever(seed);
}

test "stage view lock protects the main lyrics view while playback and page turns stay live" {
    const t = try Test.init();
    defer t.deinit();
    try open(t, "Neon city\nHold me now");
    t.ui.command(t.s, .stage);
    try t.click(.view_lock);
    try expect(t.ui.stage.on and t.ui.view_locked);
    try key(t, 0x1b);
    try t.click(.{ .stage = .close });
    t.ui.command(t.s, .dj_view);
    try expect(t.ui.stage.on and t.ui.view_locked);
    try key(t, down);
    t.ui.draw(t.s);
    try equal(1, t.ui.stage.at);
    try key(t, ' ');
    t.render(4);
    try expect(t.s.engine.playing.load(.monotonic));
    try key(t, ' ');
    t.ui.command(t.s, .view_lock);
    try expect(!t.ui.view_locked and t.ui.stage.on);
    try key(t, 0x1b);
    try expect(!t.ui.stage.on);
}

test "stage window pins timed grid lyrics through moves and undo then follows the timeline independently" {
    const alloc = std.testing.allocator;
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const output = try alloc.create(Ui);
    defer alloc.destroy(output);
    output.* = .{ .io = std.testing.io };
    defer output.deinit(s);
    try melody(t, &.{ 60, 62, 64, 65, 67, 65, 64 });
    try open(t, "Neon city\nHold me now");
    t.ui.command(s, .all);
    try t.click(.{ .verse = .onto });
    const source = s.open;
    const id = s.opened().?.id();
    Ui.StageWindow.open(output, s);
    Ui.StageWindow.draw(output, s);
    try equal(id, output.stage.pinned.?);
    try expect(!output.stage.whole);
    try equal(7, output.stage.all.?.items.len);
    const moved = Session.Spot{ .strip = 0, .scene = 8 };
    try s.moveClip(source, moved);
    try s.history.mark(s);
    s.show(.{ .strip = 0, .scene = 0 });
    const selected = s.open;
    s.launch(moved);
    t.render(250);
    const before = s.history.count;
    const at = s.engine.where();
    Ui.StageWindow.draw(output, s);
    try equal(1, output.stage.at);
    try equal(selected, s.open);
    try equal(at, s.engine.where());
    try equal(before, s.history.count);
    try equal(0, output.count);
    try expect(!t.ui.stage.on);
    s.toggle();
    t.render(1);

    s.remove(moved);
    try s.history.mark(s);
    Ui.StageWindow.draw(output, s);
    try expect(output.stage.all == null);
    try same(s.lyrics.text.items, output.verse.script.text.items);
    try expect(try s.history.undo(s));
    Ui.StageWindow.draw(output, s);
    try equal(7, output.stage.all.?.items.len);
    try equal(id, output.stage.pinned.?);

    t.ui.visit(s, .timeline);
    _ = try Session.Timeline.add(s, 0, 7680, s.at(moved).?, null);
    try s.history.mark(s);
    Session.Timeline.go(s, 7680 + 4 * 960);
    Ui.StageWindow.draw(output, s);
    try expect(output.stage.whole);
    try equal(7680, output.stage.all.?.ticks[0][0]);
    try equal(1, output.stage.at);
    t.ui.visit(s, .grid);
    Ui.StageWindow.draw(output, s);
    try expect(output.stage.whole);
    try equal(7680, output.stage.all.?.ticks[0][0]);
    try equal(7680 + 4 * 960, Session.Timeline.place(s));
}

test "stage window shows cues without lyrics and resets its cache on reopening" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const set = &s.time.set;
    const first = try set.add(0, .from("First verse"));
    const next = try set.add(7680, .from("Refrain"));
    set.rows[first].cue = .from("Breathe, wait for the bass drum and bring the choir back after two beats");
    set.rows[next].key = .from("Am");
    s.engine.on_stage.store(set.rows[first].id, .release);
    s.engine.queued_section.store(set.rows[next].id, .release);
    const before = s.history.count;
    Ui.StageWindow.open(t.ui, s);
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1360, 820 }, .{ 1920, 1080 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        Ui.StageWindow.draw(t.ui, s);
        try equal(0, t.ui.count);
        try expect(t.ui.stage.all == null);
    }
    try equal(before, s.history.count);
    try equal(set.rows[first].id, s.engine.on_stage.load(.acquire));
    try equal(set.rows[next].id, s.engine.queued_section.load(.acquire));
    try s.lyrics.set(std.testing.allocator, "Words for the first project");
    Ui.StageWindow.draw(t.ui, s);
    try same(s.lyrics.text.items, t.ui.verse.script.text.items);
    try s.lyrics.set(std.testing.allocator, "First verse\nAnother line");
    try s.history.mark(s);
    t.ui.stage.at = 1;
    Ui.StageWindow.draw(t.ui, s);
    try equal(1, t.ui.stage.at);
    try equal(0, t.ui.verse.script.past.items.len);
    try s.lyrics.set(std.testing.allocator, "Different words");
    Ui.StageWindow.open(t.ui, s);
    Ui.StageWindow.draw(t.ui, s);
    try same(s.lyrics.text.items, t.ui.verse.script.text.items);
    try equal(0, t.ui.stage.at);
}
