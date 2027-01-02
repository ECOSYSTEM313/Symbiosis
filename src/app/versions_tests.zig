//! Tests of the versions of a project, with real files in a folder of their own.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Versions = @import("versions.zig");
const Archive = @import("archive.zig");
const Greeting = @import("greeting.zig");
const Compare = @import("compare.zig");
const voice = @import("voice.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Pair = @import("../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const sames = std.testing.expectEqualStrings;

/// Somebody at work, in a folder that is gone afterwards.
pub const Desk = struct {
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    folder: []const u8 = "",
    s: *Session = undefined,
    /// Its clock is far ahead of the files that are written now.
    v: Versions = .{ .clock = 4_000_000_000 },
    pub fn init(d: *Desk, s: *Session) !void {
        d.* = .{ .tmp = std.testing.tmpDir(.{ .iterate = true }), .arena = .init(alloc), .s = s };
        const a = d.arena.allocator();
        var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        d.folder = try a.dupe(u8, buf[0..try d.tmp.dir.realPath(io, &buf)]);
        d.v.setup(io, alloc, try d.path("Music"), try d.path("Settings/versions.json"));
        try d.v.begin(s, "");
        try s.history.mark(s);
        d.v.finish();
    }
    pub fn deinit(d: *Desk) void {
        d.v.deinit();
        d.s.destroy();
        d.arena.deinit();
        d.tmp.cleanup();
    }
    pub fn path(d: *Desk, name: []const u8) ![]const u8 {
        return std.fs.path.join(d.arena.allocator(), &.{ d.folder, name });
    }
    /// Something changes, and so much time goes by.
    pub fn work(d: *Desk, minutes: i64) !void {
        const m = d.s.strips.items[0].channel;
        m.set(0, if (m.get(0) == 100) 50 else m.get(0) + 1);
        try d.s.history.mark(d.s);
        d.v.touch();
        try d.wait(minutes);
    }
    pub fn wait(d: *Desk, minutes: i64) !void {
        for (0..@intCast(minutes)) |_| {
            d.v.clock.? += 60;
            _ = d.v.tick(d.s, false);
            d.v.finish();
        }
        if (d.v.trouble) |e| return e;
    }
    pub fn count(d: *const Desk, kind: Archive.Kind) usize {
        var n: usize = 0;
        for (d.v.entries()) |*e| n += @intFromBool(e.kind == kind);
        return n;
    }
    pub fn play(d: *Desk, buffers: usize) void {
        var buf: [512]Pair = undefined;
        for (0..buffers) |_| d.s.engine.render(&buf);
    }
};
fn there(path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

test "what is gathered of a song can be written when the song is gone" {
    const s = try Greeting.demo(alloc, 48000);
    var there_still = true;
    defer if (there_still) s.destroy();
    // Everything that a file can hold: names, sounds in samplers and on pads, clips
    // of sounds, automation, a map and an export.
    s.strips.items[0].name = .from("Bäss");
    s.at(.{ .strip = 0, .scene = 0 }).?.name = .from("First");
    s.bounce.name = .from("Mix down");
    var wave: [4000]f32 = undefined;
    for (&wave, 0..) |*y, i| y.* = @sin(@as(f32, @floatFromInt(i)) * 0.05);
    const Own = @import("drums").Wolf16.Own;
    const wolf = try s.load(try s.addTrack(.midi), .{ .kind = .wolf16 }, null);
    var other: [4000]f32 = undefined;
    for (&other, &wave) |*y, x| y.* = -0.3 * x;
    Session.setSample(wolf, try Own.pair(alloc, "Alone", 44100, &wave, &other));
    const rack = for (s.patch.modules.items) |m| {
        if (m.kind == .drums) break m;
    } else unreachable;
    try s.setPad(rack.id, 3, .wolf16);
    Session.setSample(s.patch.onPad(rack.id, 3).?, try Own.init(alloc, "On a pad", 22050, wave[0..900]));
    const track = try s.addTrack(.audio);
    try s.addSound(.{ .strip = track, .scene = 1 }, try @import("../rack/tape.zig").Sound.missing(alloc, "/not/here.wav"));
    _ = try s.remote.join(alloc, .{ .device = .from("Box"), .number = 7 }, .{ .setting = .{ .id = wolf.id, .index = 1 } }, .knob);
    const want = try Project.write(alloc, s);
    defer alloc.free(want);
    const number = try Project.essence(alloc, s);
    for ([_][]const u8{ "Bäss", "First", "Mix down", "Alone", "On a pad", "/not/here.wav", "Box" }) |name| try expect(std.mem.find(u8, want, name) != null);
    var draft = try Project.Draft.init(alloc, s);
    defer draft.deinit();
    s.destroy();
    there_still = false;
    const text = try draft.text(alloc);
    defer alloc.free(text);
    try sames(want, text);
    try equal(number, try draft.essence(alloc));
}
test "a version is kept some minutes after the first change, and only if there was one" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    try d.wait(30);
    try equal(0, d.v.entries().len);
    try d.work(4);
    try equal(0, d.v.entries().len);
    // More changes do not put it off.
    try d.work(1);
    try equal(1, d.count(.timed));
    try sames("Untitled Versions", std.fs.path.basename(d.v.place.folder));
    try d.wait(30);
    try equal(1, d.v.entries().len);
    // Somebody changes something and takes it back.
    const m = d.s.strips.items[0].channel;
    const was = m.get(0);
    m.set(0, was - 1);
    d.v.touch();
    m.set(0, was);
    try d.wait(6);
    try equal(1, d.v.entries().len);
    // What is selected and what plays is no change.
    d.v.touch();
    d.s.show(.{ .strip = 1, .scene = 2 });
    d.s.launchScene(1);
    try d.wait(6);
    try equal(1, d.v.entries().len);
    // Not while somebody holds a knob, unless that takes more than a minute.
    m.set(0, was - 5);
    d.v.touch();
    d.v.clock.? += 330;
    _ = d.v.tick(d.s, true);
    d.v.finish();
    try equal(1, d.v.entries().len);
    _ = d.v.tick(d.s, false);
    d.v.finish();
    try equal(2, d.v.entries().len);
    // It is a whole project.
    const file = try d.v.place.pathOf(alloc, &d.v.entries()[0]);
    defer alloc.free(file);
    const t = try Project.load(io, alloc, 48000, file);
    defer t.destroy();
    try equal(try Project.essence(alloc, d.s), try Project.essence(alloc, t));
    // Off is off.
    d.v.turn(.every, -10);
    try equal(0, d.v.every);
    try d.work(100);
    try equal(2, d.v.entries().len);
}
test "the versions of a song without a file go along with it" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    try d.work(5);
    try d.v.keep(d.s, .from("First/idea"));
    d.v.finish();
    try equal(2, d.v.entries().len);
    // One of another song that was never saved stays there.
    const other = try d.path("Music/Untitled Versions/Untitled 2020-01-01 10.00.00.symbiosis");
    try Project.save(io, alloc, other, "{}");
    const file = try d.path("Songs of mine/Night.symbiosis");
    try std.Io.Dir.cwd().createDirPath(io, try d.path("Songs of mine"));
    try expect(try d.v.dirty(d.s));
    try d.v.save(d.s, file);
    d.v.finish();
    try expect(d.v.trouble == null and !try d.v.dirty(d.s));
    try equal(3, d.v.entries().len);
    try equal(1, d.count(.file));
    try equal(1, d.count(.timed));
    try sames("First-idea", for (d.v.entries()) |*e| {
        if (e.kind == .kept) break e.label;
    } else "");
    for (d.v.entries()) |*e| {
        const p = try d.v.place.pathOf(alloc, e);
        defer alloc.free(p);
        try expect(there(p) and std.mem.startsWith(u8, e.file, "Night"));
    }
    try expect(there(other));
    // Without it, the empty folder would be gone.
    try d.v.begin(d.s, "");
    d.v.finish();
    try equal(1, d.v.entries().len);
}
test "what Save writes over becomes a version, unless it is the same" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const file = try d.path("Night.symbiosis");
    try d.v.save(d.s, file);
    try d.v.save(d.s, file);
    d.s.show(.{ .strip = 1, .scene = 1 });
    try d.v.save(d.s, file);
    d.v.finish();
    try equal(0, d.count(.saved));
    const first = try Project.essence(alloc, d.s);
    try d.work(1);
    try d.v.save(d.s, file);
    d.v.finish();
    try equal(1, d.count(.saved));
    try equal(1, d.count(.file));
    const old = try d.v.place.pathOf(alloc, for (d.v.entries()) |*e| {
        if (e.kind == .saved) break e;
    } else unreachable);
    defer alloc.free(old);
    const t = try Project.load(io, alloc, 48000, old);
    try equal(first, try Project.essence(alloc, t));
    t.destroy();
    // Somebody else has written into the file in the meantime.
    try Project.save(io, alloc, file, "Not ours");
    try d.v.save(d.s, file);
    d.v.finish();
    try equal(2, d.count(.saved));
    // Another song is written over with Save As.
    try d.v.save(d.s, try d.path("Day.symbiosis"));
    d.v.finish();
    try equal(0, d.count(.saved));
    try d.work(1);
    try d.v.save(d.s, file);
    d.v.finish();
    try equal(3, d.count(.saved));
    // None at all.
    d.v.turn(.most, -10);
    try d.work(1);
    try d.v.save(d.s, file);
    try d.work(100);
    d.v.finish();
    try equal(3, d.count(.saved));
    try equal(0, d.count(.timed));
}
test "an earlier version stands in for the song, which then comes back as it was" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    try d.v.keep(s, .{});
    d.v.finish();
    try sames("Version 1", d.v.entries()[0].label);
    // The song goes on: another tempo, a track more, a clip less, and a knob.
    const drums = s.strips.items[0].module.id;
    s.engine.tempo.store(141, .monotonic);
    try s.addStrip(.synth);
    const new = s.strip().module.id;
    s.remove(.{ .strip = 0, .scene = 1 });
    s.strips.items[1].channel.set(0, 33);
    try s.history.mark(s);
    const now = try Project.essence(alloc, s);
    const states = s.history.states.items.len;
    s.launchScene(0);
    d.play(40);
    s.show(.{ .strip = 1, .scene = 3 });
    try d.v.look(s, &d.v.entries()[0]);
    try expect(d.v.waiting != null);
    try sames(d.v.entries()[0].file, d.v.shown);
    try expect(s.engine.tempo.load(.monotonic) != 141);
    try expect(s.patch.find(new) == null and s.at(.{ .strip = 0, .scene = 1 }) != null);
    // The same track is open, the same scene plays, and there is nothing to undo.
    try equal(1, s.open.strip);
    try equal(3, s.open.scene);
    try equal(0, s.strips.items[0].launched.?);
    try equal(drums, s.strips.items[0].module.id);
    try expect(!try s.history.undo(s));
    d.play(40);
    try expect(s.engine.where() != null and s.engine.playing.load(.monotonic));
    // One can go straight on to another one, and to the same.
    try d.v.look(s, &d.v.entries()[0]);
    d.play(1);
    try d.v.back(s);
    try expect(d.v.waiting == null and d.v.shown.len == 0);
    d.play(4);
    try equal(now, try Project.essence(alloc, s));
    try equal(states, s.history.states.items.len);
    try expect(s.patch.find(new) != null and s.engine.where() != null);
    // Nobody has changed anything in it, so there is no version more.
    d.v.finish();
    try equal(1, d.v.entries().len);
    try d.v.look(s, &d.v.entries()[0]);
    s.strips.items[0].channel.set(0, 12);
    try s.history.mark(s);
    try d.v.back(s);
    d.v.finish();
    try equal(2, d.v.entries().len);
    try equal(now, try Project.essence(alloc, s));
    // The numbers of the clips that were there for a while are not given to others.
    try d.v.look(s, &d.v.entries()[0]);
    const number = s.at(.{ .strip = 0, .scene = 0 }).?.id();
    try s.newClip(.{ .strip = 0, .scene = 11 });
    const last = s.last_clip;
    try d.v.look(s, &d.v.entries()[1]);
    try expect(s.last_clip >= last and s.spotOf(last) == null);
    try d.v.back(s);
    try s.newClip(.{ .strip = 0, .scene = 11 });
    try expect(s.at(.{ .strip = 0, .scene = 11 }).?.id() > last and s.spotOf(number) == null);
    s.engine.collect();
    try expect(d.v.trouble == null);
}
test "a version takes the place of the song in one step, which can be undone and done again" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    try d.v.keep(s, .from("Before"));
    d.v.finish();
    const before = try Project.essence(alloc, s);
    s.engine.tempo.store(99, .monotonic);
    s.snap = !s.snap;
    try s.addStrip(.drums);
    try s.history.mark(s);
    const after = try Project.essence(alloc, s);
    s.launchScene(1);
    d.play(200);
    try d.v.look(s, &d.v.entries()[0]);
    d.play(3);
    try d.v.restore(s);
    try expect(d.v.waiting == null);
    try equal(before, try Project.essence(alloc, s));
    // The song as it was is on the shelf.
    d.v.finish();
    try equal(2, d.v.entries().len);
    d.play(3);
    // Whatever is new now has a number of its own.
    const m = try s.addModule(.delay, 0);
    try s.history.mark(s);
    for (0..3) |_| {
        try expect(try s.history.undo(s));
        d.play(3);
        try equal(before, try Project.essence(alloc, s));
        try expect(try s.history.undo(s));
        d.play(3);
        try equal(after, try Project.essence(alloc, s));
        try expect(s.patch.find(m.id) == null);
        try equal(1, s.strips.items[0].launched.?);
        try expect(s.engine.playing.load(.monotonic));
        try expect(try s.history.redo(s));
        d.play(3);
        try equal(before, try Project.essence(alloc, s));
        try expect(try s.history.redo(s));
        d.play(3);
        try expect(s.patch.find(m.id) == m);
    }
    s.engine.collect();
    try equal(1, s.engine.plans.items.len);
}
test "nothing is looked at while something is recorded" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    try d.v.keep(d.s, .{});
    d.v.finish();
    d.s.capture = true;
    try std.testing.expectError(error.Recording, d.v.look(d.s, &d.v.entries()[0]));
    d.s.capture = false;
    try d.v.look(d.s, &d.v.entries()[0]);
    // The song goes on being kept while it waits.
    try d.v.back(d.s);
    try d.work(1);
    try d.v.look(d.s, &d.v.entries()[0]);
    try d.wait(10);
    try equal(1, d.count(.timed));
    // It goes down together with the program.
}
test "a version has another name afterwards, and stays" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    try d.work(5);
    try d.v.look(d.s, &d.v.entries()[0]);
    try d.v.rename(&d.v.entries()[0], .from("  Best: so far "));
    d.v.finish();
    try equal(1, d.v.entries().len);
    try equal(.kept, d.v.entries()[0].kind);
    try sames("Best- so far", d.v.entries()[0].label);
    try sames(d.v.entries()[0].file, d.v.shown);
    try d.v.back(d.s);
    try d.v.save(d.s, try d.path("Night.symbiosis"));
    d.v.finish();
    for (d.v.entries()) |*e| if (e.kind == .file) try std.testing.expectError(error.OwnFile, d.v.rename(e, .from("Day")));
    d.v.turn(.most, -2);
    for (0..12) |_| try d.work(5);
    try equal(5, d.v.most);
    try equal(5, d.count(.timed));
    try equal(1, d.count(.kept));
}
test "one version fades out before the other one comes in, and its clips go on at the same beat" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    // The same song once more, where nobody looks at anything.
    const twin = try Greeting.demo(alloc, 48000);
    defer twin.destroy();
    for ([_]*Session{ s, twin }) |x| {
        x.setLength(64);
        x.show(.{ .strip = 0, .scene = 0 });
        x.setLength(64);
    }
    try d.v.keep(s, .{});
    d.v.finish();
    s.strips.items[0].channel.set(0, 71);
    twin.strips.items[0].channel.set(0, 71);
    s.launchScene(0);
    twin.launchScene(0);
    var a: [1024]Pair = undefined;
    var b: [1024]Pair = undefined;
    // Into the third of four bars.
    while (s.engine.where() orelse 0 < 2.3 * Track.bar) {
        s.engine.render(&a);
        twin.engine.render(&b);
    }
    try std.testing.expectEqualSlices(Pair, &a, &b);
    const progress = s.where().?;
    const old = s.strips.items[0].module;
    try d.v.look(s, &d.v.entries()[0]);
    try expect(s.strips.items[0].module != old);
    s.engine.render(&a);
    twin.engine.render(&b);
    const veil = 256;
    for (a[0..veil], b[0..veil], 1..) |x, y, i| {
        const share = 1 - @as(f32, @floatFromInt(i)) / veil;
        inline for (0..2) |k| try std.testing.expectApproxEqAbs(y[k] * share, x[k], 1e-6);
    }
    // A clip of four bars is still in the third one.
    try std.testing.expectApproxEqAbs(progress + 1024 * s.engine.speed() * 960 / (60 * 48000), s.where().?, 0.01);
    try equal(0, s.strips.items[0].module.state.track.origin);
    // Back again it is the song from before, a little later.
    try d.v.back(s);
    try expect(s.strips.items[0].module == old);
    s.engine.render(&a);
    s.engine.render(&a);
    try std.testing.expectApproxEqAbs(progress + 3 * 1024 * s.engine.speed() * 960 / (60 * 48000), s.where().?, 0.01);
    try expect(!s.waits(0));
    var loud: f32 = 0;
    for (&a) |x| loud = @max(loud, @reduce(.Max, @abs(x)));
    try expect(loud > 0.01);
}
test "tracks play the scene of the song in every version of it" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    // Scene 2 has a clip that the song will not have, and scene 1 the other way round.
    s.remove(.{ .strip = 0, .scene = 1 });
    s.launchScene(2);
    try d.v.keep(s, .{});
    d.v.finish();
    try s.newClip(.{ .strip = 0, .scene = 1 });
    s.remove(.{ .strip = 1, .scene = 2 });
    // The last track was never there.
    try s.addStrip(.synth);
    const last = s.strips.items.len - 3;
    try expect(s.strips.items[last].sort() == .midi);
    try s.newClip(.{ .strip = last, .scene = 1 });
    s.launchScene(1);
    s.stop(2);
    d.play(4);
    const played = [_]?usize{ 1, 1, null };
    try d.v.look(s, &d.v.entries()[0]);
    for (s.strips.items[0..3], [_]?usize{ null, 1, null }) |x, scene| try equal(scene, x.launched);
    // Nobody has launched anything, so the song plays what it did.
    try d.v.back(s);
    for (s.strips.items[0..3], played) |x, scene| try equal(scene, x.launched);
    try equal(1, s.strips.items[last].launched.?);
    try d.v.look(s, &d.v.entries()[0]);
    s.launchScene(2);
    try equal(2, s.strips.items[1].launched.?);
    try d.v.back(s);
    for (s.strips.items[0..3], [_]?usize{ 2, null, 2 }) |x, scene| try equal(scene, x.launched);
}
/// What has changed since a sketch was made, line by line.
fn since(a: std.mem.Allocator, sketch: []const u8, s: *const Session) !Compare.Report {
    const old = try Compare.read(a, sketch);
    const new = try Compare.read(a, try Project.sketch(a, s));
    return Compare.compare(a, &old, &new);
}
fn says(r: Compare.Report, name: []const u8, text: []const u8) !void {
    for (r.lines) |l| if (std.mem.eql(u8, l.name, name) and std.mem.eql(u8, l.text, text)) return;
    std.debug.print("no line \"{s} | {s}\" in:\n", .{ name, text });
    for (r.lines) |l| std.debug.print("  {s} | {s}\n", .{ l.name, l.text });
    return error.NotSaid;
}
test "what has changed between two versions is said in words" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Greeting.demo(alloc, 48000);
    defer s.destroy();
    const text = try Project.write(a, s);
    // Whole or sketched makes no difference, and what plays does not count.
    s.launchScene(2);
    s.show(.{ .strip = 0, .scene = 2 });
    var r = try since(a, text, s);
    try equal(0, r.lines.len);
    try sames("No difference", r.brief);
    for (r.columns) |c| try equal(.same, c.fate);

    const first = try a.dupe(u8, r.columns[0].name);
    s.engine.tempo.store(123, .monotonic);
    r = try since(a, text, s);
    try equal(1, r.lines.len);
    try expect(std.mem.endsWith(u8, r.lines[0].text, "→ 123"));
    try sames("Tempo 123", r.brief);

    // A clip more, one less, one longer and one with other notes.
    s.remove(.{ .strip = 0, .scene = 0 });
    try s.newClip(.{ .strip = 0, .scene = 9 });
    s.show(.{ .strip = 0, .scene = 1 });
    const steps = s.at(s.open).?.steps();
    s.setLength(steps * 2);
    s.show(.{ .strip = 1, .scene = 1 });
    _ = s.slot().?.clip.add(.{ .start = 0, .length = 240, .lane = 0, .pitch = 60, .velocity = 90 });
    _ = s.slot().?.clip.add(.{ .start = 480, .length = 240, .lane = 0, .pitch = 62, .velocity = 90 });
    r = try since(a, text, s);
    const second = r.columns[1].name;
    try says(r, first, "Clip 10: new");
    try says(r, first, "Clip 1: gone");
    var buf: [64]u8 = undefined;
    try says(r, first, try std.fmt.bufPrint(&buf, "Clip 2: length {d} → {d}", .{ @as(f64, @floatFromInt(steps)) / 16, @as(f64, @floatFromInt(steps)) / 8 }));
    try says(r, second, "Clip 2: 2 notes more");
    try sames("Tempo 123, 4 clips", r.brief);
    try equal(.gone, r.columns[0].clips[0]);
    try equal(.changed, r.columns[0].clips[1]);
    try equal(.new, r.columns[0].clips[9]);
    try equal(.same, r.columns[1].clips[0]);

    // Devices, and what is turned on them.
    const e = try s.load(1, .{ .kind = .reverb }, null);
    const c = s.strips.items[1].channel;
    c.set(0, 31);
    c.set(1, -20);
    r = try since(a, text, s);
    const label = Module.describe(.reverb).name;
    try says(r, second, try std.fmt.bufPrint(&buf, "{s}: new", .{label}));
    try expect(for (r.lines) |l| {
        if (std.mem.startsWith(u8, l.text, "Channel: LEVEL ") and std.mem.endsWith(u8, l.text, "→ 31, PAN 0 → -20")) break true;
    } else false);
    // What a new device has cut and joined is not said again.
    for (r.lines) |l| try expect(!std.mem.startsWith(u8, l.text, "Cables"));
    const later = try Project.sketch(a, s);
    e.off.store(true, .monotonic);
    r = try since(a, later, s);
    try equal(1, r.lines.len);
    try says(r, second, try std.fmt.bufPrint(&buf, "{s}: switched off", .{label}));
    try s.removeModule(e.id);
    r = try since(a, later, s);
    try equal(1, r.lines.len);
    try says(r, second, try std.fmt.bufPrint(&buf, "{s}: gone", .{label}));

    // A track that goes, one that comes, and one with another name.
    try s.removeStrip(0);
    try s.addStrip(.drums);
    s.strips.items[0].name = .from("Solo");
    r = try since(a, text, s);
    try equal(.gone, r.columns[0].fate);
    try equal(.new, r.columns[r.columns.len - 1].fate);
    try says(r, "Solo", try std.fmt.bufPrint(&buf, "It was called {s}", .{second}));
    try expect(std.mem.startsWith(u8, r.brief, "Tempo 123, "));
    try expect(std.mem.find(u8, r.brief, "gone") != null and std.mem.find(u8, r.brief, "new track Drum Station") != null);

    // Pads: another drum, and another sound inside.
    const rack = for (s.places.items) |p| {
        if (s.patch.find(p.id).?.kind == .drums and s.stripOf(p.id) == s.open.strip) break p.id;
    } else unreachable;
    const kit = try Project.sketch(a, s);
    try s.setPad(rack, 2, .wolf16);
    s.patch.find(rack).?.set(@import("../rack/drum.zig").level + 4, 3);
    r = try since(a, kit, s);
    try equal(2, r.lines.len);
    try expect(std.mem.find(u8, r.lines[0].text, "pad 5 LEVEL") != null);
    try sames("Pad 3: another drum", r.lines[1].text);
    const own = try @import("drums").Wolf16.Own.init(alloc, "Bang", 48000, &@as([4000]f32, @splat(0.5)));
    Session.setSample(s.patch.onPad(rack, 2).?, own);
    const with = try Project.sketch(a, s);
    try expect(std.mem.find(u8, with, "\"data\":\"#") != null);
    r = try since(a, try Project.write(a, s), s);
    try equal(0, r.lines.len);
    r = try since(a, kit, s);
    try expect(r.lines.len >= 2);

    // What is made of many modules is one thing, as long as all of it is there.
    const i = try s.addTrack(.midi);
    _ = try s.load(i, .{ .kind = .chorus }, null);
    var before = with;
    var was: []const u8 = "";
    for (std.enums.values(voice.Ready)) |x| {
        const name = voice.about(x).name;
        _ = try s.load(i, .{ .ready = x }, null);
        r = try since(a, before, s);
        if (was.len == 0) {
            try sames(try std.fmt.bufPrint(&buf, "New track {s}", .{name}), r.brief);
            try says(r, name, try std.fmt.bufPrint(&buf, "The track is new: {s}, {s}", .{ name, Module.describe(.chorus).name }));
        } else {
            try sames(try std.fmt.bufPrint(&buf, "New {s}, {s} gone", .{ name, was }), r.brief);
            try equal(2, r.lines.len);
        }
        before = try Project.sketch(a, s);
        was = name;
    }
    s.strips.items[i].name = .from("Lead");
    before = try Project.sketch(a, s);
    _ = try s.load(i, .{ .voice = .model_d }, null);
    r = try since(a, before, s);
    try sames(try std.fmt.bufPrint(&buf, "New {s} voice on Lead, {s} gone", .{ voice.name(.model_d), was }), r.brief);
    before = try Project.sketch(a, s);
    var room: [Session.longest]u32 = undefined;
    const all = s.instrument(i, &room);
    try s.removeModule(all[all.len - 1]);
    r = try since(a, before, s);
    try equal(1, r.lines.len);
    try sames(try std.fmt.bufPrint(&buf, "{s} gone", .{Module.describe(.cem3360).name}), r.brief);
}
/// The program ends at once, and another one starts with its own song.
fn restart(d: *Desk) !void {
    const clock = d.v.clock.?;
    d.v.deinit();
    d.v = .{ .clock = clock + 100 };
    d.v.setup(io, alloc, try d.path("Music"), try d.path("Settings/versions.json"));
    d.s.destroy();
    d.s = try Greeting.demo(alloc, 48000);
    try d.s.history.mark(d.s);
    try d.v.begin(d.s, "");
    d.v.finish();
}
test "after a sudden end, the last version of a project comes back" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const file = try d.path("Night.symbiosis");
    try d.work(1);
    try d.v.save(d.s, file);
    d.v.finish();
    const saved = try Project.essence(alloc, d.s);
    const start = d.v.clock.?;
    // Whoever has done nothing misses nothing.
    try equal(null, d.v.unsaved());
    try equal(null, try d.v.lost(file, start));
    try d.work(5);
    try d.work(5);
    const last = try Project.essence(alloc, d.s);
    const time = d.v.clock.?;
    try d.work(3);
    try restart(&d);
    try equal(Archive.Stamp.at(time), (try d.v.lost(file, start)).?);
    // What is older than the last start was nobody's to lose, like the song of a
    // day when somebody did not want to save.
    try equal(null, try d.v.lost(file, time + 1));
    try equal(null, try d.v.lost(try d.path("Day.symbiosis"), start));
    try equal(null, try d.v.lost("", start));
    try d.s.become(try Project.load(io, alloc, 48000, file));
    try d.s.history.mark(d.s);
    try d.v.begin(d.s, file);
    d.v.finish();
    try equal(.timed, d.v.unsaved().?.kind);
    try d.v.recover(d.s, start);
    try equal(last, try Project.essence(alloc, d.s));
    try expect(d.v.waiting == null and try d.v.dirty(d.s));
    try expect(try d.s.history.undo(d.s));
    try equal(saved, try Project.essence(alloc, d.s));
    try expect(!try d.v.dirty(d.s));
    // One that somebody kept by hand counts after a sudden end, but whoever opens
    // the project knows about it.
    try std.Io.Dir.cwd().deleteTree(io, d.v.place.folder);
    try d.v.keep(d.s, .from("Mine"));
    d.v.finish();
    try equal(null, d.v.unsaved());
    try expect(try d.v.lost(file, start) != null);
}
test "a song that never had a file comes back with all that belongs to it" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    // This one is from another song.
    try d.work(5);
    d.v.clock.? += 1000;
    const start = d.v.clock.?;
    try d.work(5);
    try d.v.keep(d.s, .from("Mine"));
    try d.work(5);
    const last = try Project.essence(alloc, d.s);
    try restart(&d);
    try expect(try d.v.lost("", start) != null);
    try d.v.recover(d.s, start);
    try equal(last, try Project.essence(alloc, d.s));
    const before = d.v.entries().len;
    try equal(4, before);
    try std.Io.Dir.cwd().createDirPath(io, try d.path("Songs"));
    try d.v.save(d.s, try d.path("Songs/Night.symbiosis"));
    d.v.finish();
    try expect(d.v.trouble == null);
    try equal(2, d.count(.timed));
    try equal(1, d.count(.kept));
    // The other one has stayed.
    try d.v.begin(d.s, "");
    d.v.finish();
    try equal(1, d.v.entries().len);
    try std.testing.expectError(error.NoVersion, d.v.recover(d.s, start));
}
test "nothing was lost if somebody has saved after the last version" {
    var d: Desk = undefined;
    try d.init(try Greeting.demo(alloc, 48000));
    defer d.deinit();
    const file = try d.path("Night.symbiosis");
    try d.v.save(d.s, file);
    // The file is from now, so the versions have to be older.
    d.v.clock = std.Io.Timestamp.now(io, .real).toSeconds() - 5000;
    const start = d.v.clock.?;
    try d.work(5);
    try equal(1, d.count(.timed));
    try equal(null, d.v.unsaved());
    try equal(null, try d.v.lost(file, start));
}
test "whoever leaves the project gets the song back, with what was recorded until then" {
    const Studio = @import("recorder_tests.zig").Rig;
    const Recorder = @import("recorder.zig");
    var r = try Studio.init();
    defer r.deinit();
    const s = r.s;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = buf[0..try r.tmp.dir.realPath(io, &buf)];
    var v = Versions{ .clock = 4_000_000_000 };
    v.setup(io, alloc, try std.fs.path.join(arena.allocator(), &.{ folder, "Music" }), "");
    defer v.deinit();
    try v.begin(s, "");
    try v.keep(s, .from("Before"));
    v.finish();
    s.engine.tempo.store(99, .monotonic);
    try s.history.mark(s);
    const song = try Project.essence(alloc, s);
    // Notes and a sound are recorded into the version.
    try v.look(s, &v.entries()[0]);
    s.strips.items[Studio.track].armed = true;
    s.arm();
    try s.press(.{ .strip = Studio.track, .scene = 1 });
    try r.render(50000);
    s.capture = true;
    try expect(r.at(1).?.recording());
    try std.testing.expectError(error.Recording, v.back(s));
    v.clock.? += 60;
    Recorder.settle(s);
    try v.leave(s);
    try expect(v.waiting == null and !s.capture);
    try equal(song, try Project.essence(alloc, s));
    // Playback lets go of it with the next buffer.
    try r.render(3000);
    try equal(0, s.recorder.reels.items.len);
    v.finish();
    try expect(v.trouble == null and v.entries().len == 2);
    const path = try v.place.pathOf(alloc, &v.entries()[0]);
    defer alloc.free(path);
    const kept = try Project.load(io, alloc, 48000, path);
    defer kept.destroy();
    const sound = kept.at(.{ .strip = Studio.track, .scene = 1 }).?.body.sound.comp.first().?;
    try expect(sound.frames.len >= 40000);
    try equal(1, try r.files());
}
test "every change counts, and so does what is taken back" {
    const s = try Greeting.demo(alloc, 48000);
    defer s.destroy();
    const h = &s.history;
    try h.mark(s);
    const first = h.count;
    try h.mark(s);
    s.show(.{ .strip = 1, .scene = 1 });
    s.launchScene(1);
    try h.mark(s);
    try expect(!try h.undo(s) and !try h.redo(s));
    try equal(first, h.count);
    for (0..3) |i| {
        s.engine.tempo.store(@floatFromInt(100 + i), .monotonic);
        try h.mark(s);
    }
    try equal(first + 3, h.count);
    try expect(try h.undo(s) and try h.undo(s) and try h.redo(s));
    try equal(first + 6, h.count);
}
