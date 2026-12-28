//! Tests of what is left after a sudden end: the last state of the song, recordings that
//! had not ended, and plug-ins that hold their places until somebody wakes them.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Recorder = @import("recorder.zig");
const Marker = @import("marker.zig");
const Greeting = @import("greeting.zig");
const Module = @import("../rack/module.zig");
const fake = @import("../rack/plugin/fake.zig");
const Ui = @import("ui.zig");
const Desk = @import("versions_tests.zig").Desk;
const Rig = @import("recorder_tests.zig").Rig;
const same = @import("recorder_tests.zig").same;
const Timeline = Session.Timeline;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn there(path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}
/// A desk with a line, whose clock is that of the files.
fn desk(d: *Desk) ![]const u8 {
    try d.init(try Greeting.demo(alloc, 48000));
    d.v.clock = std.Io.Timestamp.now(io, .real).toSeconds();
    const path = try d.path("Settings/Last State.symbiosis");
    d.v.lifeline.setup(io, path);
    d.v.every = 60;
    return path;
}
/// Something changes.
fn turn(d: *Desk) !void {
    const m = d.s.strips.items[0].channel;
    m.set(0, if (m.get(0) == 100) 50 else m.get(0) + 1);
    try d.s.history.mark(d.s);
}
fn pass(d: *Desk, seconds: i64) void {
    d.v.clock.? += seconds;
    _ = d.v.tick(d.s, false);
    d.v.lifeline.finish();
}
fn essenceOf(path: []const u8) !u64 {
    const s = try Project.load(io, alloc, 48000, path);
    defer s.destroy();
    return Project.essence(alloc, s);
}

test "the last state of the song is on the disk seconds after a change, and gone once it is saved" {
    var d: Desk = undefined;
    const path = try desk(&d);
    defer d.deinit();
    pass(&d, 1000);
    try expect(!there(path));
    try turn(&d);
    pass(&d, 0);
    pass(&d, 4);
    try expect(!there(path));
    pass(&d, 1);
    try equal(try Project.essence(alloc, d.s), try essenceOf(path));
    // The next one takes its time, however much somebody does.
    const first = try Project.essence(alloc, d.s);
    for (0..5) |_| {
        try turn(&d);
        pass(&d, 5);
    }
    try equal(first, try essenceOf(path));
    pass(&d, 5);
    try equal(try Project.essence(alloc, d.s), try essenceOf(path));
    // What is saved is safe.
    try d.v.save(d.s, try d.path("Night.symbiosis"));
    d.v.finish();
    try expect(!there(path));
    // A change that is taken back leaves nothing either.
    try turn(&d);
    pass(&d, 40);
    pass(&d, 5);
    try expect(there(path));
    try expect(try d.s.history.undo(d.s));
    pass(&d, 40);
    pass(&d, 5);
    try expect(!there(path));
    // No versions came of all this.
    try equal(0, d.count(.timed));
    // And whoever leaves as they should leaves nothing behind.
    try turn(&d);
    pass(&d, 40);
    pass(&d, 5);
    try expect(there(path));
    try d.v.begin(d.s, "");
    try expect(!there(path));
}
test "the last state is written even while a clock is set back or the disk refuses" {
    var d: Desk = undefined;
    const path = try desk(&d);
    defer d.deinit();
    try turn(&d);
    pass(&d, 0);
    pass(&d, -5000);
    pass(&d, 5);
    try expect(there(path));
    try turn(&d);
    pass(&d, -5000);
    pass(&d, 30);
    try equal(try Project.essence(alloc, d.s), try essenceOf(path));
    // There is something in the way.
    try std.Io.Dir.cwd().deleteFile(io, path);
    try std.Io.Dir.cwd().createDirPath(io, try std.fmt.allocPrint(d.arena.allocator(), "{s}.saving", .{path}));
    try turn(&d);
    pass(&d, 0);
    pass(&d, 40);
    try expect(d.v.lifeline.trouble != null and !there(path));
    d.v.lifeline.trouble = null;
    pass(&d, 30);
    try expect(!there(path));
    // Nobody is told twice, and it goes on by itself.
    pass(&d, 40);
    try equal(null, d.v.lifeline.trouble);
    try std.Io.Dir.cwd().deleteDir(io, try std.fmt.allocPrint(d.arena.allocator(), "{s}.saving", .{path}));
    pass(&d, 70);
    try equal(try Project.essence(alloc, d.s), try essenceOf(path));
}
test "after a sudden end the last state is a version, and comes back like one" {
    var d: Desk = undefined;
    const path = try desk(&d);
    defer d.deinit();
    const file = try d.path("Night.symbiosis");
    try d.v.save(d.s, file);
    d.v.finish();
    const start = d.v.seconds() - 1;
    // The file has to be from before.
    const long_ago = std.Io.Timestamp.fromNanoseconds(@as(i96, start - 100) * std.time.ns_per_s);
    try std.Io.Dir.cwd().setTimestamps(io, file, .{ .modify_timestamp = .{ .new = long_ago } });
    try turn(&d);
    pass(&d, 0);
    pass(&d, 40);
    const last = try Project.essence(alloc, d.s);
    try expect(there(path));
    // The program is gone, and nobody could tidy up.
    d.v.lifeline.there = false;
    try d.v.begin(d.s, "");
    try equal(null, try d.v.lost(file, start));
    try equal(.kept, try d.v.adopt(file, start));
    try expect(!there(path) and try d.v.lost(file, start) != null);
    try d.s.become(try Project.load(io, alloc, 48000, file));
    try d.s.history.mark(d.s);
    try d.v.begin(d.s, file);
    d.v.finish();
    try d.v.recover(d.s, start);
    try equal(last, try Project.essence(alloc, d.s));
    // It is still not saved, so the line has it again.
    _ = d.v.tick(d.s, false);
    pass(&d, 40);
    try equal(last, try essenceOf(path));
    d.v.lifeline.there = false;
    // The folder of the song is on a disk that is not there. No other one takes its place.
    const away = try d.path("Volumes/Stick/Night.symbiosis");
    try equal(.astray, try d.v.adopt(away, start));
    try expect(!there(try d.path("Volumes")) and !there(path));
    try expect(try d.v.lost("", start) != null);
    // One from before the last start, or from before the song was saved, is nobody's.
    for ([_]i64{ start + 10_000, start }) |moment| {
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = "old" });
        if (moment == start) try std.Io.Dir.cwd().setTimestamps(io, path, .{ .modify_timestamp = .{ .new = long_ago } });
        try equal(.none, try d.v.adopt(file, if (moment == start) start - 1000 else moment));
        try expect(!there(path));
    }
    try equal(.none, try d.v.adopt(file, start));
}
test "a version comes although somebody types for an hour, and one that failed is tried again soon" {
    var d: Desk = undefined;
    _ = try desk(&d);
    defer d.deinit();
    d.v.every = 5;
    try turn(&d);
    _ = d.v.tick(d.s, true);
    d.v.clock.? += 300;
    _ = d.v.tick(d.s, true);
    d.v.finish();
    try equal(0, d.count(.timed));
    d.v.clock.? += 60;
    _ = d.v.tick(d.s, true);
    d.v.finish();
    try equal(1, d.count(.timed));
    // With an hour between two of them, nobody waits an hour for the next try.
    d.v.every = 60;
    const folder = d.v.place.folder;
    const aside = try std.fmt.allocPrint(d.arena.allocator(), "{s} aside", .{folder});
    try std.Io.Dir.cwd().rename(folder, std.Io.Dir.cwd(), aside, io);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = folder, .data = "in the way" });
    try turn(&d);
    _ = d.v.tick(d.s, false);
    d.v.clock.? += 3600;
    _ = d.v.tick(d.s, false);
    d.v.finish();
    try expect(d.v.trouble != null);
    d.v.trouble = null;
    try std.Io.Dir.cwd().deleteFile(io, folder);
    try std.Io.Dir.cwd().rename(aside, std.Io.Dir.cwd(), folder, io);
    d.v.clock.? += 60;
    _ = d.v.tick(d.s, false);
    d.v.finish();
    try equal(null, d.v.trouble);
    try equal(2, d.count(.timed));
}

/// What the note would say now, and a song as it is opened again.
fn crash(r: *Rig, arena: *std.heap.ArenaAllocator, text: []const u8) !struct { []const Recorder.Note, *Session } {
    const a = arena.allocator();
    const path = try std.fs.path.join(a, &.{ std.fs.path.dirname(r.folder).?, "open.json" });
    var m = Marker.open(io, alloc, path);
    m.note("/Songs/Night.symbiosis", 5, false);
    m.record(r.s);
    const size = (try m.file.?.stat(io)).size;
    // Nothing is written if there is nothing else to say.
    m.record(r.s);
    try equal(size, (try m.file.?.stat(io)).size);
    m.file.?.close(io);
    m.file = null;
    m.close();
    m = Marker.open(io, alloc, path);
    defer m.close();
    return .{ try Project.copied(a, m.left.?.takes), try Project.read(alloc, 48000, text) };
}
const bar = 96000;
test "a recording in the grid that had not ended is there after a sudden end" {
    var r = try Rig.init();
    defer r.deinit();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const s = r.s;
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try equal(0, (try Recorder.notes(s, arena.allocator())).len);
    try s.press(.{ .strip = Rig.track, .scene = 1 });
    try r.render(bar + 20000);
    const notes, const back = try crash(&r, &arena, text);
    defer back.destroy();
    try equal(1, notes.len);
    try expect(try Recorder.bring(back, &notes[0]));
    const c = &back.at(.{ .strip = Rig.track, .scene = 1 }).?.body.sound;
    try expect(!c.record and c.steps == 32 and c.comp.open().tempo == 12000);
    try same(r.noise[0 .. bar + 20000], c.comp.first().?.frames);
    // Not twice, and not over something else.
    try expect(!try Recorder.bring(back, &notes[0]));
    var again = notes[0];
    again.path = try std.fs.path.join(arena.allocator(), &.{ r.folder, "Other.wav" });
    try std.Io.Dir.cwd().copyFile(notes[0].path, std.Io.Dir.cwd(), again.path, io, .{});
    try expect(try Recorder.bring(back, &again));
    try expect(back.at(.{ .strip = Rig.track, .scene = 0 }) != null);
    // The track is gone, and so is the file.
    again.track = 9999;
    try std.testing.expectError(error.Gone, Recorder.bring(back, &again));
    again = notes[0];
    again.path = "/nowhere.wav";
    try expect(std.meta.isError(Recorder.bring(back, &again)));
    back.commit();
    try back.history.mark(back);
    // Once it is over nobody has to note it any more.
    try s.press(.{ .strip = Rig.track, .scene = 1 });
    try r.render(bar);
    try equal(0, (try Recorder.notes(s, arena.allocator())).len);
}
test "more takes of a clip that had not ended are takes of it again" {
    var r = try Rig.init();
    defer r.deinit();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const s = r.s;
    const spot = Session.Spot{ .strip = Rig.track, .scene = 1 };
    try s.press(spot);
    try r.render(50000);
    try s.press(spot);
    try r.render(bar);
    try equal(1, r.at(1).?.body.sound.comp.count);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try Recorder.roll(s, spot);
    try r.render(3 * bar + 30000);
    const notes, const back = try crash(&r, &arena, text);
    defer back.destroy();
    try equal(1, notes.len);
    try expect(notes[0].steps == 16 and notes[0].rounds.len >= 2);
    try expect(try Recorder.bring(back, &notes[0]));
    // The same as if it had been stopped there.
    Recorder.settle(s);
    const x = &back.at(spot).?.body.sound.comp;
    const y = &r.at(1).?.body.sound.comp;
    try equal(y.count, x.count);
    for (x.takes[0..x.count], y.takes[0..y.count]) |*p, *q| {
        try expect(p.from == q.from and p.tempo == q.tempo);
        try same(q.sound.?.frames, p.sound.?.frames);
    }
}
test "a recording along the timeline that had not ended lies where it was played" {
    for ([_]bool{ false, true }) |looped| {
        var r = try Rig.init();
        defer r.deinit();
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const s = r.s;
        s.snap = false;
        Timeline.choose(s, Rig.track);
        if (looped) s.time.loop = .{ .on = true, .from = Timeline.bar, .to = 2 * Timeline.bar };
        Timeline.go(s, Timeline.bar);
        try s.history.mark(s);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try s.record();
        try r.render(2 * bar + 40000);
        try expect(s.trail.on());
        const notes, const back = try crash(&r, &arena, text);
        defer back.destroy();
        try equal(1, notes.len);
        try equal(null, notes[0].scene);
        try expect(try Recorder.bring(back, &notes[0]));
        try s.record();
        for (0..100) |_| {
            if (!s.trail.on()) break;
            try r.render(512);
        }
        const x = back.strips.items[Rig.track].line.items;
        const y = s.strips.items[Rig.track].line.items;
        try expect(x.len == y.len and x.len > 0);
        try equal(y[0].at, x[0].at);
        try expect(@abs(y[0].long - x[0].long) < Timeline.bar / 8);
        const p = &x[0].leaf.slot.body.sound.comp;
        const q = &y[0].leaf.slot.body.sound.comp;
        try expect(p.count == q.count and (p.count > 1) == looped);
    }
}

test "plug-ins that sleep hold their places, keep what is in them, and wake one by one" {
    for ([_]Module.Plugin.Format{ .clap, .vst3 }) |f| {
        try fake.reset();
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const a = try s.addPlugin(&fake.entry(f, .effect), 0);
        const b = try s.addPlugin(&fake.entry(f, .effect), 0);
        a.set(Module.Plugin.first_knob, 700);
        try s.history.mark(s);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const all = fake.all().len;
        const z = try Project.readAsleep(alloc, 48000, text);
        defer z.destroy();
        // Nothing of the plug-in has run.
        try equal(all, fake.all().len);
        try expect(z.drowsy and Project.sleeper(z).?.id == a.id);
        try z.history.mark(z);
        const m = z.patch.find(a.id).?;
        try expect(m.state.plugin.core == null and std.mem.eql(u8, m.title(), a.title()));
        // The song is the same, and can be saved as it is.
        try equal(try Project.essence(alloc, s), try Project.essence(alloc, z));
        try std.testing.expectError(error.PluginAsleep, m.state.plugin.snap(0));
        // A copy of the song for an export, or another version of it, sleeps as well.
        const copy = try Project.fork(alloc, z, 48000);
        try expect(copy.patch.find(a.id).?.state.plugin.core == null);
        copy.destroy();
        const now = try Project.wake(alloc, z, a.id);
        try equal(all + 1, fake.all().len);
        try expect(z.patch.find(a.id) == null and z.patch.find(now).?.state.plugin.core != null);
        try equal(a.get(Module.Plugin.first_knob), z.patch.find(now).?.get(Module.Plugin.first_knob));
        try equal(b.id, Project.sleeper(z).?.id);
        // Whoever is awake is so in the copy, too.
        const other = try Project.fork(alloc, z, 48000);
        try expect(other.patch.find(now).?.state.plugin.core != null and other.patch.find(b.id).?.state.plugin.asleep);
        other.destroy();
        try z.history.mark(z);
        try expect(try z.history.undo(z));
        try expect(z.patch.find(a.id).?.state.plugin.asleep);
        try expect(try z.history.redo(z));
        for (0..3) |_| {
            var buf: [256]@import("../rack/signal.zig").Pair = undefined;
            z.engine.render(&buf);
        }
        for (fake.all()) |*x| try equal(null, x.fault);
    }
}
test "the plug-ins are not disturbed while the song plays, and asked once it stands still" {
    try fake.reset();
    var d: Desk = undefined;
    const path = try desk(&d);
    defer d.deinit();
    const m = try d.s.addPlugin(&fake.entry(.clap, .effect), 0);
    try d.s.history.mark(d.s);
    pass(&d, 0);
    pass(&d, 40);
    const asked = fake.asked;
    try expect(asked > 0 and there(path));
    d.s.engine.playing.store(true, .release);
    try turn(&d);
    pass(&d, 0);
    pass(&d, 40);
    try equal(asked, fake.asked);
    try equal(try Project.essence(alloc, d.s), try essenceOf(path));
    d.s.engine.playing.store(false, .release);
    const before = fake.asked;
    pass(&d, 0);
    pass(&d, 40);
    try expect(fake.asked > before);
    _ = m;
}
test "a click on WAKE starts a plug-in that was left out, and the command all others" {
    try fake.reset();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    for (0..3) |_| _ = try s.addPlugin(&fake.entry(.clap, .effect), 0);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const z = try Project.readAsleep(alloc, 48000, text);
    const ui = try alloc.create(Ui);
    defer alloc.destroy(ui);
    ui.* = .{ .io = std.testing.io };
    defer {
        ui.deinit(z);
        z.destroy();
    }
    const t = @import("ui/tests.zig").Test{ .s = z, .ui = ui };
    ui.show(z, Project.sleeper(z).?.id);
    ui.visit(z, .rack);
    const all = fake.all().len;
    const id = Project.sleeper(z).?.id;
    try t.click(.{ .wake = id });
    try equal(id, ui.wants.?.wake.?);
    ui.wake(z, id);
    try equal(all + 1, fake.all().len);
    try expect(z.patch.find(id) == null);
    ui.command(z, .wake);
    try equal(null, ui.wants.?.wake);
    ui.wake(z, null);
    try equal(all + 3, fake.all().len);
    try equal(null, Project.sleeper(z));
}
