const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Bench = @import("surfaces_tests.zig").Bench;
const Project = @import("../project.zig");
const Decks = @import("../decks.zig");
const Session = @import("../session.zig");
const wav = @import("../../DJ/wav.zig");
const sig = @import("../../rack/signal.zig");
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
fn button(n: u3, op: Decks.Op) Ui.Action {
    return .{ .dj = .{ .deck = .{ .number = n, .op = op } } };
}
fn run(s: *Session, frames: usize) f32 {
    var out: [256]sig.Pair = undefined;
    var left = frames;
    var loud: f32 = 0;
    while (left > 0) {
        const len = @min(left, out.len);
        s.engine.render(out[0..len]);
        for (out[0..len]) |p| loud = @max(loud, @reduce(.Max, @abs(p)));
        left -= len;
    }
    return loud;
}
fn source() !*Decks.Tape.Sound {
    const samples = try alloc.alloc(sig.Pair, 6 * 48000);
    for (samples, 0..) |*x, i| x.* = sig.both(if (i % 50 < 25) 0.01 else -0.01);
    return Decks.Tape.Sound.init(alloc, "/absent/symbiosis-deck-test.wav", 48000, samples);
}
fn bind(s: *Session, n: u3, src: *Decks.Tape.Sound) !*Decks.Tape {
    const t = try Decks.ensure(s, n);
    try t.deck.load(alloc, src);
    return t;
}
test "DJ six decks feed the rack while stopped, respect crossfader sides and capture aligned source clips in one undo" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    ui.visit(s, .dj);
    try t.click(.{ .dj = .{ .count = 6 } });
    const sound = try source();
    defer sound.release();
    for (0..6) |i| {
        const n: u3 = @intCast(i);
        try t.click(.{ .dj = .{ .focus = n } });
        try t.click(.{ .dj = .{ .add = n } });
        const track = try bind(s, n, sound);
        try expect(Decks.effect(s, n, .eq3) != null);
        try expect(Decks.effect(s, n, .auto_filter).?.off.load(.monotonic));
        try equal(n, track.deck_number.?);
        _ = try t.spot(button(n, .play));
    }
    try std.testing.expectError(error.NoDeck, Decks.ensure(s, 6));
    // Each deck has an EQ of its own kind. Its three knobs and kills stay the same.
    try t.click(.{ .dj = .{ .focus = 1 } });
    const eq = Decks.model(s, 1).?;
    const next = Ui.Action{ .choice = .{ .setting = .{ .id = eq.m.id, .index = eq.index }, .by = 1 } };
    for (1..@import("fx").heirloom.Model.free.len + 1) |i| {
        try t.click(next);
        try equal(@as(i32, @intCast(i)), eq.m.get(eq.index));
        for ([_]Decks.Op{ .low, .mid, .high, .filter }) |op| _ = try t.spot(button(1, op));
    }
    try equal(0, Decks.model(s, 0).?.m.get(eq.index));
    Decks.set(s, .{ .number = 1, .op = .low }, 0);
    try equal(1, eq.m.get(3));
    const a = Decks.get(s, 0).?;
    const f = Decks.get(s, 5).?;
    s.engine.quiet = 100;
    _ = run(s, 512);
    try t.click(button(0, .play));
    try expect(run(s, 2048) > 0.002);
    try expect(a.deck.status().playing and !s.engine.playing.load(.monotonic));
    Decks.set(s, .{ .number = 0, .op = .cross }, 1);
    _ = run(s, 4800);
    try expect(run(s, 512) < 0.0002);
    try t.click(button(5, .play));
    try expect(run(s, 2048) > 0.002);
    try expect(f.deck.status().playing);
    try std.testing.expectError(error.ShortRun, Decks.arrange(s, 0, true));
    Decks.set(s, .{ .number = 5, .op = .cross }, 0.5);
    _ = run(s, 4 * 48000);
    try t.click(button(5, .keep));
    const left = Decks.index(s, 0).?;
    const right = Decks.index(s, 5).?;
    for ([_]usize{ left, right }) |i| {
        const line = s.strips.items[i].line.items;
        try equal(1, line.len);
        try equal(8 * 960, line[0].long);
        try equal(0, line[0].at);
        try expect(line[0].leaf.slot.body.sound.comp.open().sound == sound);
    }
    try expect(try s.history.undo(s));
    try equal(0, s.strips.items[left].line.items.len);
    try equal(0, s.strips.items[right].line.items.len);
    try expect(try s.history.redo(s));
    try equal(1, s.strips.items[right].line.items.len);
    _ = ui.key(s, 27, .{});
    _ = run(s, 1024);
    try expect(!f.deck.status().playing and !a.deck.status().playing);
    try t.click(button(5, .slice));
    try expect(s.strips.items[right].clips[0] != null);
    try t.click(button(5, .print));
    try equal(32, s.opened().?.steps());
    try expect(!s.opened().?.body.sound.loop);
    try expect(s.opened().?.body.sound.comp.open().sound.?.frames.len > 120000);
    try expect(s.strip().launched == null);
    const copy = try Project.fork(alloc, s, 44100);
    defer copy.destroy();
    try expect(Decks.get(copy, 5).?.deck.sound != null);
    try expect(!Decks.get(copy, 5).?.deck.status().playing);
}
test "DJ KEEP takes all decks from the same moment, even when one has not reported its last buffer yet" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    s.engine.quiet = 100;
    const sound = try source();
    defer sound.release();
    const a = try bind(s, 0, sound);
    const b = try bind(s, 1, sound);
    a.deck.send(.{ .play = true });
    b.deck.send(.{ .play = true });
    _ = run(s, 4 * 48000 + 4800);
    const before = b.deck.status();
    _ = run(s, 256);
    const after = a.deck.status();
    try expect(after.heard > before.heard and after.seconds > before.seconds);
    try near(before.seconds, after.earlier(before.heard).seconds, 1e-6);
    // The second deck is still where it was a buffer ago.
    b.deck.report.publish(&.{ .serial = b.deck.serial, .state = before });
    _ = try Decks.arrange(s, 0, true);
    const x = s.strips.items[Decks.index(s, 0).?].line.items[0].leaf.slot.body.sound.comp.open();
    const y = s.strips.items[Decks.index(s, 1).?].line.items[0].leaf.slot.body.sound.comp.open();
    try equal(y.from, x.from);
}
test "DJ keys 1 to 8 set and clear pads by their place on the keyboard, also with Shift" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    try expect(!Ui.DJ.listens(ui));
    ui.visit(s, .dj);
    const sound = try source();
    defer sound.release();
    const a = try bind(s, 0, sound);
    _ = run(s, 512);
    try expect(Ui.DJ.listens(ui));
    for ([_]u16{ 18, 19, 20, 21, 23, 22, 26, 28 }, 0..) |place, i| {
        const ch = Ui.DJ.digit(place).?;
        try equal('1' + i, ch);
        try expect(ui.key(s, ch, .{}));
        try expect(a.pads[i] != null);
        try expect(ui.key(s, ch, .{ .shift = true }));
        try expect(a.pads[i] == null);
    }
    try equal(null, Ui.DJ.digit(25));
    try equal(null, Ui.DJ.digit(0));
}
test "DJ DDJ profiles, release edges, pickup, hot pads, deck banks and disconnect during scratch" {
    const b = try Bench.init(&.{ "DDJ-FLX4", "DDJ-400" });
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    ui.visit(s, .dj);
    const sound = try source();
    defer sound.release();
    const a = try bind(s, 0, sound);
    const c = try bind(s, 2, sound);
    _ = run(s, 1024);
    b.hit(1, 0x90, 11);
    _ = run(s, 512);
    try expect(a.deck.status().playing);
    b.hit(1, 0x97, 0);
    try expect(a.pads[0] != null);
    b.settle();
    try equal(127, b.lamps[1][0x90][11].?);
    b.m.takeover = .pickup;
    b.say(1, &.{ 0xb6, 31, 0 });
    try equal(@as(f32, 0.5), a.deck.settings.cross);
    b.say(1, &.{ 0xb6, 31, 64, 0xb6, 31, 127 });
    try equal(@as(f32, 1), a.deck.settings.cross);
    try b.t.click(button(0, .pair));
    b.hit(2, 0x90, 11);
    _ = run(s, 512);
    try expect(c.deck.status().playing);
    b.say(2, &.{ 0x90, 54, 127, 0xb0, 34, 69 });
    _ = run(s, 512);
    try expect(c.deck.status().touching);
    b.plug(&.{"DDJ-FLX4"});
    b.settle();
    _ = run(s, 512);
    try expect(!c.deck.status().touching);
}
test "DJ library drop through grid correction and MIDI learn survives project read, offline media and reload" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/test.wav", .{temp.sub_path});
    defer alloc.free(path);
    const lib = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/library.json", .{temp.sub_path});
    defer alloc.free(lib);
    const data = try alloc.alloc(i16, 48000);
    defer alloc.free(data);
    @memset(data, 0);
    for (0..12) |i| @memset(data[i * 4000 ..][0..100], 1200);
    try wav.write(io, path, .{ .rate = 8000, .channels = 1, .data = data });
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.dj.path = lib;
    ui.visit(s, .dj);
    const at = try t.spot(.{ .dj = .{ .wave = 1 } });
    ui.drop(s, at[0], at[1], &.{path});
    for (0..8000) |_| {
        _ = ui.tick(s);
        if (!ui.dj.library.busy()) break;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    try expect(!ui.dj.library.busy());
    const z = Decks.get(s, 1).?;
    try expect(z.deck.sound != null);
    _ = run(s, 512);
    z.deck.send(.{ .seek = 1 });
    _ = run(s, 512);
    try t.click(button(1, .anchor));
    try t.click(button(1, .pad8));
    try equal(@as(f64, 1), z.pads[7].?);
    const song = ui.dj.library.get(z.song).?;
    try expect(song.manual);
    try equal(z.pads[7], song.cues[7]);
    const record = Ui.Action{ .dj = .{ .song = song.id } };
    const start = try t.spot(record);
    const dest = try t.spot(.{ .dj = .{ .wave = 0 } });
    ui.down(s, start[0], start[1], 1);
    ui.move(s, dest[0], dest[1]);
    ui.empty(s);
    try expect(Decks.get(s, 0) == null);
    t.drag(start, dest);
    for (0..8000) |_| {
        _ = ui.tick(s);
        if (!ui.dj.library.busy()) break;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    const other = Decks.get(s, 0).?;
    try expect(other.deck.sound != null);
    try equal(z.pads, other.pads);
    try equal(z.deck.settings.anchor, other.deck.settings.anchor);
    try t.click(.{ .dj = .{ .crate = 2 } });
    try t.click(.{ .dj = .pin });
    try t.click(.{ .dj = .rate });
    try equal(1, song.rating);
    try equal(4, song.crates);
    try t.click(.{ .dj = .save });
    try expect(!ui.dj.library.dirty);
    const desk = try @import("map_tests.zig").Desk.init(t);
    defer desk.deinit();
    const map = Session.Remote.Target{ .dj = .{ .number = 1, .op = .play } };
    _ = try desk.link(map, .{ 0x96, 42 }, null);
    desk.say(2, &.{ 0x96, 42, 127, 0x86, 42, 0 });
    _ = run(s, 512);
    try expect(z.deck.status().playing);
    // The drag focused A. A mapped transport button on B leaves focus alone.
    try equal(@as(u3, 0), ui.dj.focus);
    try t.click(.{ .dj = .{ .focus = 1 } });
    try t.click(button(1, .eject));
    try expect(z.deck.sound != null);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    const d = Decks.get(again, 1).?;
    try expect(!d.deck.status().playing and d.deck.sound != null);
    try equal(z.pads, d.pads);
    try equal(z.deck.settings.anchor, d.deck.settings.anchor);
    try expect(again.remote.find(map) != null);
    try temp.dir.deleteFile(io, "test.wav");
    const missing = try Project.read(alloc, 48000, text);
    defer missing.destroy();
    try expect(Decks.get(missing, 1).?.offline != null);
    try equal(z.pads, Decks.get(missing, 1).?.pads);
}
test "DJ live timeline capture waits for BACK and deleting then restoring a deck cannot start it or move the crossfader" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const sound = try source();
    defer sound.release();
    const a = try bind(s, 0, sound);
    _ = try Decks.ensure(s, 1);
    const wave = try t.spot(.{ .dj = .{ .wave = 0 } });
    const goal = Ui.DJ.aim(ui, s, .effect, wave[0], wave[1]).?;
    const i = Decks.index(s, 0).?;
    try equal(i, goal.to.chain.strip);
    try expect(Ui.DJ.aim(ui, s, .instrument, wave[0], wave[1]) == null);
    s.toggle();
    _ = run(s, 512);
    try t.click(button(0, .play));
    try t.click(button(0, .cue));
    _ = run(s, 1024);
    try expect(a.deck.status().playing);
    try t.click(button(0, .arrange));
    try expect(s.astray(i));
    s.back(i);
    try expect(s.follows(i));
    try std.testing.expectError(error.DeckOnTimeline, Decks.arrange(s, 0, false));
    try s.removeStrip(i);
    try s.history.mark(s);
    Decks.set(s, .{ .number = 1, .op = .cross }, 0.8);
    _ = run(s, 512);
    try expect(try s.history.undo(s));
    _ = run(s, 1024);
    try expect(Decks.get(s, 0).? == a);
    try expect(!a.deck.status().playing and !a.deck.settings.cue);
    try equal(@as(f32, 0.8), a.deck.settings.cross);
}

test "DJ print starts on a beat of the song that plays" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.visit(s, .dj);
    _ = run(s, 256 * 53);
    s.toggle();
    _ = run(s, 256 * 900);
    const h = s.engine.dj.load(.acquire).?;
    const w = (h.complete.take() orelse h.complete.current()).*;
    try expect(w.end != w.first);
    const inc = s.engine.speed() * 960 / 60 / s.engine.rate;
    const tick = s.engine.position - @as(f64, @floatFromInt(h.written - w.first)) * inc;
    try expect(@mod(tick + 1, 960) < 2);
}
test "DJ tags being typed stay with their song" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const l = &ui.dj.library;
    const one = try l.add("/a/one.wav");
    const two = try l.add("/a/two.wav");
    try l.setTags(two, "keep these");
    ui.dj.selected = one;
    try t.click(.{ .dj = .tags });
    _ = ui.key(s, 'x', .{ .text = "warm" });
    Ui.DJ.browse(ui, 1);
    _ = ui.key(s, 13, .{});
    try std.testing.expectEqualStrings("warm", l.get(one).?.tags);
    try std.testing.expectEqualStrings("keep these", l.get(two).?.tags);
}
test "DJ deck and library stay together when the sounds are collected" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var other = std.testing.tmpDir(.{});
    defer other.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/test.wav", .{tmp.sub_path});
    defer alloc.free(path);
    const home = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/song.symbiosis", .{other.sub_path});
    defer alloc.free(home);
    const data = try alloc.alloc(i16, 48000);
    defer alloc.free(data);
    @memset(data, 0);
    for (0..12) |i| @memset(data[i * 4000 ..][0..100], 1200);
    try wav.write(io, path, .{ .rate = 8000, .channels = 1, .data = data });
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const at = try t.spot(.{ .dj = .{ .wave = 0 } });
    ui.drop(s, at[0], at[1], &.{path});
    for (0..8000) |_| {
        _ = ui.tick(s);
        if (!ui.dj.library.busy()) break;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    const d = Decks.get(s, 0).?;
    const song = ui.dj.library.get(d.song).?;
    _ = run(s, 512);
    _ = try @import("../collect.zig").collect(io, alloc, s, home, &.{});
    try expect(!std.mem.eql(u8, d.deck.sound.?.path, song.path));
    try t.click(.{ .dj = .{ .deck = .{ .number = 0, .op = .pad2 } } });
    try expect(song.cues[1] != null);
    // Another recording that has the same number in the library of somebody else.
    song.signature +%= 1;
    try t.click(.{ .dj = .{ .deck = .{ .number = 0, .op = .pad3 } } });
    try expect(d.pads[2] != null and song.cues[2] == null);
    // The same song in a library that has not looked at it yet.
    const copy = try alloc.dupe(u8, d.deck.sound.?.path);
    alloc.free(song.path);
    song.path = copy;
    song.seconds = 0;
    song.signature = 0;
    d.deck.send(.{ .seek = 2 });
    _ = run(s, 512);
    try t.click(.{ .dj = .{ .deck = .{ .number = 0, .op = .anchor } } });
    try expect(song.manual and song.anchor > 1.5 and song.seconds == d.deck.sound.?.time());
    ui.dj.library.dirty = false;
}
test "DJ library goes on with the songs that nobody has looked at yet" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/library.json", .{tmp.sub_path});
    defer alloc.free(path);
    var l = @import("../../DJ/library.zig"){ .alloc = alloc };
    defer l.deinit();
    _ = try l.add("/nowhere/one.wav");
    try l.save(io, path);
    const t = try Test.init();
    defer t.deinit();
    t.ui.io = io;
    t.ui.dj.path = path;
    t.ui.visit(t.s, .dj);
    try expect(t.ui.dj.library.busy());
}

test "DJ RELINK guards the loaded deck and both edited rows until an explicit choice" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const sound = try source();
    defer sound.release();
    const deck = try bind(s, 0, sound);
    const l = &ui.dj.library;
    const id = try l.add("/old.wav");
    const other = try l.add(sound.path);
    deck.song = other;
    l.get(id).?.signature = 1;
    l.get(other).?.signature = 1;
    try l.setTags(id, "original");
    try t.click(.{ .dj = .{ .song = id } });
    const at = try t.spot(.{ .dj = .relink });
    try t.click(.{ .dj = .relink });
    ui.drop(s, at[0], at[1], &.{sound.path});
    try expect(std.mem.startsWith(u8, ui.status, "Eject"));
    try equal(other, deck.song);
    try t.click(button(0, .eject));
    try l.setTags(other, "replacement");
    try t.click(.{ .dj = .relink });
    ui.drop(s, at[0], at[1], &.{sound.path});
    try expect(std.mem.startsWith(u8, ui.status, "Both entries kept"));
    try equal(other, l.paths.get(sound.path).?);
    try t.click(.{ .dj = .{ .song = other } });
    try t.click(.{ .dj = .remove });
    try t.click(.{ .dj = .remove });
    try t.click(.{ .dj = .{ .song = id } });
    try t.click(.{ .dj = .relink });
    ui.drop(s, at[0], at[1], &.{sound.path});
    try equal(id, l.paths.get(sound.path).?);
    try std.testing.expectEqualStrings("original", l.get(id).?.tags);
    try expect(!l.excluded.contains(sound.path));
}

test "DJ source folders open from LIBRARY, scan on first visit and preserve songs after removal" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    try temp.dir.createDirPath(io, "Set");
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const paths = arena.allocator();
    const folder = try temp.dir.realPathFileAlloc(io, ".", paths);
    const path = try std.fs.path.join(paths, &.{ folder, "Set/One.wav" });
    const other = try std.fs.path.join(paths, &.{ folder, "Set/Two.wav" });
    const data: [8000]i16 = @splat(0);
    try wav.write(io, path, .{ .rate = 8000, .channels = 1, .data = &data });
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    try ui.preferences.add(io, alloc, .dj, &.{folder});
    try expect(!ui.dj.initialized);
    ui.visit(s, .dj);
    const l = &ui.dj.library;
    try expect(l.busy());
    for (0..2) |round| {
        if (round == 1) {
            const song = l.get(l.paths.get(path).?).?;
            song.rating = 5;
            song.crates = 3;
            try t.click(.{ .preferences = .{ .page = .dj } });
            try expect(ui.preferences.current == .dj);
            try wav.write(io, other, .{ .rate = 8000, .channels = 1, .data = &data });
            try t.click(.{ .preferences = .rescan });
        }
        while (l.busy()) {
            _ = ui.tick(s);
            try io.sleep(.fromMilliseconds(1), .awake);
        }
        try equal(round + 1, l.songs.items.len);
    }
    try t.click(.{ .preferences = .{ .remove = 0 } });
    try equal(0, ui.preferences.paths(.dj).len);
    try equal(2, l.songs.items.len);
    try equal(5, l.get(l.paths.get(path).?).?.rating);
    try equal(3, l.get(l.paths.get(path).?).?.crates);
    try t.click(.{ .preferences = .close });
    try expect(ui.view == .dj);
    try t.click(.{ .dj = .{ .song = l.paths.get(path).? } });
    try t.click(.{ .dj = .remove });
    try t.click(.{ .dj = .remove });
    try expect(!l.paths.contains(path) and l.excluded.contains(path));
    ui.visit(s, .rack);
    try ui.preferences.add(io, alloc, .dj, &.{folder});
    Ui.DJ.rescan(ui, s);
    while (l.busy()) {
        _ = ui.tick(s);
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    try equal(1, l.songs.items.len);
}

test "DJ hot cue on a loaded deck reaches the library right after RELINK" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const sound = try source();
    defer sound.release();
    const deck = try bind(s, 0, sound);
    const l = &ui.dj.library;
    const id = try l.add(sound.path);
    deck.song = id;
    try t.click(.{ .dj = .{ .song = id } });
    const at = try t.spot(.{ .dj = .relink });
    try t.click(.{ .dj = .relink });
    ui.drop(s, at[0], at[1], &.{"/absent/moved.wav"});
    try std.testing.expectEqualStrings("/absent/moved.wav", l.get(id).?.path);
    // Nobody has looked into the other file yet.
    try equal(0, l.get(id).?.signature);
    _ = run(s, 512);
    try t.click(button(0, .pad2));
    try expect(deck.pads[1] != null and l.get(id).?.cues[1] != null);
    // The file turned out to be another recording, and gives way to a third.
    l.get(id).?.signature = 77;
    try expect(!ui.dj.owns(deck, l.get(id).?));
    try t.click(.{ .dj = .relink });
    ui.drop(s, at[0], at[1], &.{"/absent/third.wav"});
    try equal(0, l.get(id).?.signature);
    try expect(!ui.dj.owns(deck, l.get(id).?));
    l.dirty = false;
}

test "DJ RELINK and REMOVE do not stay armed behind the settings" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const l = &ui.dj.library;
    const id = try l.add("/absent/one.wav");
    try t.click(.{ .dj = .{ .song = id } });
    try t.click(.{ .dj = .relink });
    try equal(id, ui.dj.relink);
    ui.command(s, .preferences);
    try equal(0, ui.dj.relink);
    try t.click(.{ .preferences = .close });
    try t.click(.{ .dj = .remove });
    ui.command(s, .preferences);
    try t.click(.{ .preferences = .close });
    try t.click(.{ .dj = .remove });
    try expect(l.get(id) != null);
    l.dirty = false;
}

test "a library that could not be saved by itself is tried again in a minute" {
    const t = try Test.init();
    defer t.deinit();
    const j = &t.ui.dj;
    t.ui.visit(t.s, .dj);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(root);
    // A file stands where the folder should be.
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "wall", .data = "" });
    const bad = try std.fs.path.join(std.testing.allocator, &.{ root, "wall", "dj.json" });
    defer std.testing.allocator.free(bad);
    const good = try std.fs.path.join(std.testing.allocator, &.{ root, "dj.json" });
    defer std.testing.allocator.free(good);
    const was = j.path;
    defer j.path = was;
    j.path = bad;
    j.library.dirty = true;
    j.due = 0;
    const Midi = @import("../midi.zig");
    const begun = Midi.now();
    while (std.mem.find(u8, t.ui.status, "again in a minute") == null) {
        _ = Ui.DJ.tick(t.ui, t.s);
        if (Midi.now() - begun > @as(u64, @intFromFloat(10 * Midi.second()))) return error.SaysNothing;
        try std.Thread.yield();
    }
    try expect(j.library.dirty);
    const wait = @as(f64, @floatFromInt(j.due.? - Midi.now())) / Midi.second();
    try expect(wait > 45 and wait <= 60);
    // Its folder is back.
    j.path = good;
    j.due = 0;
    while (j.library.dirty or j.library.busy()) {
        _ = Ui.DJ.tick(t.ui, t.s);
        if (Midi.now() - begun > @as(u64, @intFromFloat(20 * Midi.second()))) return error.StillDirty;
        try std.Thread.yield();
    }
    try tmp.dir.access(std.testing.io, "dj.json", .{});
}
test "DJ beats are dragged on the waveform, found by their drums and kept in the library" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.visit(s, .dj);
    const made = try @import("../../rack/pulse_tests.zig").make(.{ .style = .house, .bpm = 124, .seconds = 40, .before = 0.4 });
    defer alloc.free(made.beats);
    const src = try Decks.Tape.Sound.init(alloc, "/absent/beats.wav", 44100, made.frames);
    const z = try bind(s, 0, src);
    src.release();
    const id = try ui.dj.library.add("/absent/beats.wav");
    z.song = id;
    z.deck.set(.{ .bpm = 110, .anchor = 0.4 });
    _ = run(s, 512);
    try t.click(.{ .dj = .{ .beats = .show } });
    try expect(ui.dj.beats and ui.dj.zoom[0]);
    // The tools stand where the cues were.
    try expect(if (t.spot(button(0, .pad1))) |_| false else |_| true);
    try t.click(.{ .dj = .{ .beats = .find } });
    try near(124, z.deck.settings.bpm, 0.01);
    try near(0.4, z.deck.settings.anchor, 0.006);
    const song = ui.dj.library.get(id).?;
    try expect(song.manual and song.bpm == z.deck.settings.bpm and song.pins == null);
    try t.click(.{ .dj = .{ .beats = .half } });
    try near(62, song.bpm, 0.01);
    try t.click(.{ .dj = .{ .beats = .twice } });

    // Beat 8 goes a little to the right, off the attacks.
    const at = try t.spot(.{ .dj = .{ .wave = 0 } });
    const area = blk: {
        for (ui.hits[0..ui.count]) |h| if (std.meta.eql(h.action, Ui.Action{ .dj = .{ .wave = 0 } })) break :blk h.at;
        unreachable;
    };
    const w = @import("dj_draw.zig").window(&ui.dj, 0, src, z.deck.status().seconds);
    const per = @as(f64, @floatFromInt(area.w)) / w.length;
    const old = z.deck.ruler().?.frameAt(8);
    const x = area.x + @as(i32, @intFromFloat(@round((old / 44100 - w.start) * per)));
    ui.fine = true;
    t.drag(.{ x, at[1] }, .{ x + 12, at[1] });
    ui.fine = false;
    const r = z.deck.ruler().?;
    try near(old + 12 / per * 44100, r.frameAt(8), 2 / per * 44100);
    try near(0.4 * 44100, r.frameAt(0), 300);
    try equal(2, song.pins.?.len);
    try equal(null, ui.dj.held);
    // Between two beats the mouse still holds the record.
    const mid = x + @as(i32, @intFromFloat(per * 30 / 124));
    ui.down(s, mid, at[1], 1);
    try expect(ui.drag == .dj and ui.drag.dj.scratch);
    ui.up(s, mid, at[1]);
    // STRAIGHT lets go of them, and the library knows it.
    try t.click(.{ .dj = .{ .beats = .straight } });
    try expect(z.deck.pins == null and song.pins == null);
    try t.click(.{ .dj = .{ .beats = .show } });
    _ = try t.spot(button(0, .pad1));
}
