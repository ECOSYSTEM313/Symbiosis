//! Sounds that have moved, with real files in a folder of their own.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Recorder = @import("recorder.zig");
const Lost = @import("lost.zig");
const Tape = @import("../rack/module.zig").Tape;
const Desk = @import("versions_tests.zig").Desk;
const Timeline = Session.Timeline;
const Dir = std.Io.Dir;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

/// A second of a tone, as a file and as what is in it.
fn tone(path: []const u8, hz: f32) !*Tape.Sound {
    const x = try alloc.alloc(Pair, 48000);
    for (x, 0..) |*y, i| y.* = sig.both(0.2 * @sin(@as(f32, @floatFromInt(i)) * hz * 2 * std.math.pi / 48000));
    const sound = try Tape.Sound.init(alloc, path, 48000, x);
    errdefer sound.release();
    try Dir.cwd().createDirPath(io, std.fs.path.dirname(path).?);
    try Recorder.writeAll(io, path, 48000, x);
    return sound;
}
fn soundAt(s: *const Session, strip: usize, scene: usize) *const Tape.Sound {
    return s.strips.items[strip].clips[scene].?.body.sound.comp.first().?;
}
/// A song on the disk whose sounds are in the folder "Old/Drums": two clips in the grid,
/// one of them on the timeline too, and one that was taken out of a third sound.
fn song(d: *Desk) !usize {
    const s = d.s;
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, try tone(try d.path("Old/Drums/Kick.wav"), 60));
    try s.addSound(.{ .strip = i, .scene = 1 }, try tone(try d.path("Old/Drums/Snare.wav"), 200));
    const all = try tone(try d.path("Old/Drums/All.wav"), 330);
    defer all.release();
    const voice = try tone(try d.path("Old/Drums/Voice.wav"), 330);
    {
        errdefer voice.release();
        try voice.belong(.{ .sound = all, .stream = .voice });
    }
    try s.addSound(.{ .strip = i, .scene = 2 }, voice);
    s.commit();
    _ = try Timeline.add(s, i, 0, s.strips.items[i].clips[0].?, null);
    return i;
}
/// Opens it again after its files have gone elsewhere.
fn reopen(d: *Desk) !void {
    const text = try Project.write(alloc, d.s);
    defer alloc.free(text);
    try d.s.become(try Project.read(alloc, 48000, text));
    try d.v.begin(d.s, "");
    try d.s.history.mark(d.s);
    d.v.finish();
}

test "a folder brings back all sounds of a song that have moved, while it plays, and undo knows it" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    const a = d.arena.allocator();
    const i = try song(&d);
    try d.tmp.dir.createDirPath(io, "New/2026");
    try d.tmp.dir.rename("Old/Drums", d.tmp.dir, "New/2026/Drums", io);
    try reopen(&d);
    const gone = try Lost.missing(a, s);
    // The whole that the voice was taken out of counts, although no clip plays it.
    try equal(4, gone.len);
    try expect(Lost.any(alloc, s));
    try equal(0, (try Lost.search(io, a, try d.path("Old"), gone)).moved.len);

    const found = try Lost.search(io, a, d.folder, gone);
    try equal(4, found.moved.len);
    try equal(0, found.doubtful);
    s.launch(.{ .strip = i, .scene = 0 });
    d.play(8);
    try expect(s.engine.running);
    const place = s.engine.position;
    try equal(0, try Lost.point(alloc, &d.v, s, found.moved));
    try expect(!Lost.any(alloc, s));
    try same(try d.path("New/2026/Drums/Kick.wav"), soundAt(s, i, 0).path);
    try same(try d.path("New/2026/Drums/All.wav"), soundAt(s, i, 2).origin.?.sound.path);
    try equal(48000, soundAt(s, i, 1).frames.len);
    // The timeline and the grid share a sound that both play.
    try expect(s.strips.items[i].line.items[0].leaf.slot.body.sound.comp.first().? == soundAt(s, i, 0));
    d.play(8);
    try expect(s.engine.running and s.engine.position > place);

    try expect(try s.history.undo(s));
    try equal(4, (try Lost.missing(a, s)).len);
    try expect(try s.history.redo(s));
    try expect(!Lost.any(alloc, s));
    // The new places are in the file, and are found without any help.
    try reopen(&d);
    try expect(!Lost.any(alloc, s));
}

test "a missing MP3 keeps its clip edits through relinking, undo, redo and reopening" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    const a = d.arena.allocator();
    const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 0 };
    try d.tmp.dir.writeFile(io, .{ .sub_path = "Hit.mp3", .data = @embedFile("assets/mp3/tagged.mp3") });
    const old = try d.path("Hit.mp3");
    try s.addSound(spot, try @import("sound.zig").open(alloc, old));
    const c = &s.at(spot).?.body.sound;
    c.gain = -6;
    c.reverse = true;
    c.comp.takes[0].from = 123;
    s.commit();
    try d.tmp.dir.createDirPath(io, "Moved");
    try d.tmp.dir.rename("Hit.mp3", d.tmp.dir, "Moved/Hit.mp3", io);
    const new = try d.path("Moved/Hit.mp3");
    try reopen(&d);
    // A save while the sample is missing must not clamp its start to zero.
    try reopen(&d);
    const gone = try Lost.missing(a, s);
    try equal(1, gone.len);
    const found = try Lost.search(io, a, d.folder, gone);
    try equal(1, found.moved.len);
    try equal(0, try Lost.point(alloc, &d.v, s, found.moved));
    try expect(try s.history.undo(s));
    try same(old, soundAt(s, spot.strip, 0).path);
    try equal(0, soundAt(s, spot.strip, 0).frames.len);
    try expect(try s.history.redo(s));
    try same(new, soundAt(s, spot.strip, 0).path);
    try reopen(&d);
    const restored = &s.at(spot).?.body.sound;
    try equal(-6, restored.gain);
    try expect(restored.reverse);
    try equal(123, restored.comp.takes[0].from);
    try same(new, restored.comp.first().?.path);
    try equal(8820, restored.comp.first().?.frames.len);
}

test "of several files with one name, the folder decides, then what is in them, and else nobody guesses" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const a = d.arena.allocator();
    for ([_]struct { []const u8, f32 }{
        .{ "In/Loud/Take 1.wav", 100 },    .{ "In/Quiet/Take 1.wav", 200 },
        .{ "In/One/Copy.wav", 300 },       .{ "In/Two/Copy.wav", 300 },
        .{ "In/One/Different.wav", 400 },  .{ "In/Two/Different.wav", 500 },
        .{ "In/.Hidden/Secret.wav", 600 },
    }) |x| (try tone(try d.path(x[0]), x[1])).release();
    try Dir.cwd().writeFile(io, .{ .sub_path = try d.path("In/Broken.wav"), .data = "no sound" });
    const found = try Lost.search(io, a, try d.path("In"), &.{ "/gone/Quiet/Take 1.wav", "/gone/Copy.wav", "/gone/Different.wav", "/gone/Secret.wav", "/gone/Broken.wav", "/gone/Nowhere.wav" });
    try equal(1, found.doubtful);
    try equal(2, found.moved.len);
    try same(try d.path("In/Quiet/Take 1.wav"), found.moved[0].to);
    try same("/gone/Copy.wav", found.moved[1].from);
}

test "a missing sound with a shared name needs a unique folder or an explicit clip" {
    const gone = [_][]const u8{ "/old/Drums/Hit.wav", "/old/Keys/Hit.wav" };
    try std.testing.expectError(error.WhichSound, Lost.which(&gone, "/new/Hit.wav", 0));
    try same(gone[1], try Lost.which(&gone, "/new/Keys/Hit.wav", 0));
    try same(gone[0], try Lost.which(&gone, "/new/Keys/Hit.wav", Lost.number(gone[0])));
    try std.testing.expectError(error.WhichSound, Lost.which(&gone, "/new/Keys/Hit.wav", Lost.number("/stale")));
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const a = d.arena.allocator();
    (try tone(try d.path("New/Keys/Hit.wav"), 80)).release();
    const single = try Lost.search(io, a, d.folder, &gone);
    try equal(1, single.doubtful);
    try equal(1, single.moved.len);
    try same(gone[1], single.moved[0].from);
    // Reaching the candidate limit cannot turn an incomplete list of
    // identical files into a confirmed match for either original.
    for (0..17) |n| {
        (try tone(try d.path(try std.fmt.allocPrint(a, "Files/{d}/Hit.wav", .{n})), 60)).release();
    }
    const found = try Lost.search(io, a, d.folder, &gone);
    try equal(2, found.doubtful);
    try equal(0, found.moved.len);
}

test "a missing source of a separated sound is listed even when all playable clips are there" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const i = try song(&d);
    try d.tmp.dir.deleteFile(io, "Old/Drums/All.wav");
    try reopen(&d);
    var buf: [400]u8 = undefined;
    const report = (try @import("collect.zig").absent(alloc, d.s, &buf)).?;
    try expect(std.mem.find(u8, report, "All.wav") != null);
    try equal(1, (try Lost.missing(d.arena.allocator(), d.s)).len);
    // Reconnect the original source after its drive has returned.
    const path = try d.path("Old/Drums/All.wav");
    (try tone(path, 330)).release();
    try equal(0, try Lost.point(alloc, &d.v, d.s, &.{.{ .from = path, .to = path }}));
    try equal(48000, soundAt(d.s, i, 2).origin.?.sound.frames.len);
    try expect(try d.s.history.undo(d.s));
    try equal(0, soundAt(d.s, i, 2).origin.?.sound.frames.len);
    try expect(try d.s.history.redo(d.s));
    try equal(48000, soundAt(d.s, i, 2).origin.?.sound.frames.len);
}

test "a single file that has another name now shows the way to those beside it" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const a = d.arena.allocator();
    for ([_][]const u8{ "New/Set/Bass 2.wav", "New/Set/Hat.wav", "New/Other/Clap.wav", "New/r/Rim.wav" }) |x| (try tone(try d.path(x), 100)).release();
    const gone = [_][]const u8{ "/Old/Set/Bass.wav", "/Old/Set/Hat.wav", "/Old/Other/Clap.wav", "/Older/Rim.wav", "/Old/Set/Tom.wav" };
    const found = try Lost.beside(a, gone[0], try d.path("New/Set/Bass 2.wav"), &gone);
    try equal(3, found.moved.len);
    try same(try d.path("New/Set/Bass 2.wav"), found.moved[0].to);
    try same(try d.path("New/Set/Hat.wav"), found.moved[1].to);
    try same(try d.path("New/Other/Clap.wav"), found.moved[2].to);
    try std.testing.expectError(error.NotASound, Lost.beside(a, gone[0], try d.path("New/Set/None.wav"), &gone));
    // A renamed take must not also stand in for a different lost take
    // that had that name. Sibling guesses stay under the chosen folder.
    (try tone(try d.path("Outside.wav"), 60)).release();
    const renamed = try Lost.beside(a, gone[0], try d.path("New/Set/Bass 2.wav"), &.{ gone[0], "/Old/Set/Bass 2.wav", "/Old/../Outside.wav" });
    try equal(1, renamed.moved.len);
}

test "finding a missing sound cannot stop another live DJ deck" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    const decks = @import("decks.zig");
    const t = try decks.ensure(s, 0);
    const src = try tone(try d.path("New/Beat.wav"), 100);
    defer src.release();
    try t.deck.load(alloc, src);
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, try .missing(alloc, "/old/Beat.wav"));
    t.deck.send(.{ .play = true });
    d.play(4);
    const moved = [_]Lost.Moved{.{ .from = "/old/Beat.wav", .to = src.path }};
    try std.testing.expectError(error.DeckPlaying, Lost.point(alloc, &d.v, s, &moved));
    const at = t.deck.status().seconds;
    d.play(4);
    try expect(t.deck.status().playing and t.deck.status().seconds > at);
    try expect(Lost.any(alloc, s));
    decks.stop(s);
    d.play(4);
    try equal(0, try Lost.point(alloc, &d.v, s, &moved));
}

test "sounds are not looked for in an earlier version or while something is recorded" {
    var d: Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    const moved = [_]Lost.Moved{.{ .from = "/a.wav", .to = "/b.wav" }};
    s.capture = true;
    try std.testing.expectError(error.Recording, Lost.point(alloc, &d.v, s, &moved));
    s.capture = false;
    try d.work(1);
    try d.v.act(s, .keep);
    d.v.finish();
    try d.v.look(s, &d.v.entries()[0]);
    try std.testing.expectError(error.EarlierVersion, Lost.point(alloc, &d.v, s, &moved));
    try d.v.back(s);
}

test "FIND IT in a clip asks for that one, and says what came back" {
    const t = try @import("ui/tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [Dir.max_path_bytes]u8 = undefined;
    const folder = buf[0..try tmp.dir.realPath(io, &buf)];
    const there = try std.fs.path.join(alloc, &.{ folder, "Sub/Pad.wav" });
    defer alloc.free(there);
    (try tone(there, 100)).release();
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, try .missing(alloc, "/gone/Pad.wav"));
    try s.addSound(.{ .strip = i, .scene = 1 }, try .missing(alloc, "/gone/Lead.wav"));
    s.show(.{ .strip = i, .scene = 1 });
    t.ui.tab = .clip;
    t.ui.tall.set(.clip, 400);
    t.ui.draw(s);
    const which = Lost.number("/gone/Lead.wav");
    try t.click(.{ .find_sound = which });
    try equal(which, t.ui.wants.?.lost);
    t.ui.command(s, .find_sounds);
    try equal(0, t.ui.wants.?.lost);
    t.ui.wants = null;

    // Two are gone, and this file has the name of neither.
    const odd = try std.fs.path.join(alloc, &.{ folder, "Sub/Strange.wav" });
    defer alloc.free(odd);
    (try tone(odd, 300)).release();
    try std.testing.expectError(error.WhichSound, t.ui.findSounds(s, io, odd, false, 0));
    try t.ui.findSounds(s, io, folder, true, 0);
    try same("1 sound is back. 1 is still missing.", t.ui.status);
    try equal(48000, soundAt(s, i, 0).frames.len);
    try t.ui.findSounds(s, io, folder, true, 0);
    try same("The missing sound is not there.", t.ui.status);
    try t.ui.findSounds(s, io, odd, false, which);
    try same("1 sound is back.", t.ui.status);
    try same(odd, soundAt(s, i, 1).path);
    try t.ui.findSounds(s, io, folder, true, 0);
    try same("No sound of this song is missing.", t.ui.status);
}

test "a song that an earlier version wrote with fades on its notes opens without them" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.newClip(.{ .strip = 0, .scene = 0 });
    const id = try Timeline.add(s, 0, 0, s.at(.{ .strip = 0, .scene = 0 }).?, null);
    const b = Timeline.at(s, Timeline.find(s, id).?);
    b.edges = .{ .up = 240, .down = 480 };
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, "\"up\":240") != null);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(1, again.strips.items[0].line.items.len);
    try expect(!again.strips.items[0].line.items[0].edges.any());
}
