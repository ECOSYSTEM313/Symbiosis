//! Tests of the export tab: with the mouse, the keys and a MIDI device.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Greeting = @import("../greeting.zig");
const Bounce = @import("../bounce.zig");
const Files = @import("../sound.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Options = Bounce.Options;
const Id = Options.Id;
const Exports = Ui.Exports;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
const io = std.testing.io;

const up = 0xf700;
const down = 0xf701;
const left = 0xf702;
const right = 0xf703;
const escape = 0x1b;
/// The window with a folder for the files, and a song of two bars.
const Rig = struct {
    t: Test,
    tmp: std.testing.TmpDir,
    folder: []u8,
    fn init() !Rig {
        const t = try Test.init();
        errdefer t.deinit();
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Exports", .{tmp.sub_path});
        t.ui.exports.folder = folder;
        t.ui.exports.song = "Song";
        try expect(t.s.bounce.set(.tail, 0));
        t.s.launch(t.s.open);
        t.s.engine.playing.store(false, .release);
        t.ui.command(t.s, .bounce);
        return .{ .t = t, .tmp = tmp, .folder = folder };
    }
    fn deinit(r: *Rig) void {
        r.t.deinit();
        r.tmp.cleanup();
        alloc.free(r.folder);
    }
    fn hit(r: *const Rig, ch: u16) void {
        _ = r.t.ui.key(r.t.s, ch, .{});
    }
    /// Whole letters, as the keyboard gives them.
    fn write(r: *const Rig, text: []const u8) void {
        var it = std.unicode.Utf8View.initUnchecked(text).iterator();
        while (it.nextCodepointSlice()) |c| _ = r.t.ui.key(r.t.s, @intCast(std.unicode.utf8Decode(c) catch unreachable), .{ .text = c });
    }
    /// As the window does it, until the export is over.
    fn wait(r: *const Rig) !void {
        while (r.t.ui.exports.job != null) {
            _ = r.t.ui.tick(r.t.s);
            r.t.ui.draw(r.t.s);
            try io.sleep(.fromMilliseconds(1), .awake);
        }
    }
    /// Plays so many blocks, and the window looks after it.
    fn play(r: *const Rig, blocks: usize) !void {
        var buf: [512]Pair = undefined;
        for (0..blocks) |i| {
            r.t.s.engine.render(&buf);
            if (i % 40 > 0) continue;
            _ = r.t.ui.tick(r.t.s);
            try io.sleep(.fromMilliseconds(1), .awake);
        }
    }
    fn there(r: *const Rig, name: []const u8) !bool {
        var dir = std.Io.Dir.cwd().openDir(io, r.folder, .{}) catch return false;
        defer dir.close(io);
        const f = dir.openFile(io, name, .{}) catch return false;
        f.close(io);
        return true;
    }
};

test "every choice is turned with the mouse and with the arrows, as long as it matters" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const o = &t.s.bounce;
    for (std.enums.values(Id)) |id| {
        const turned = Ui.Action{ .option = .{ .id = id, .by = 1 } };
        if (!o.matters(id)) {
            try t.gone(turned);
            continue;
        }
        const before = o.get(id);
        try t.click(turned);
        try expect(o.get(id) != before);
        try t.click(.{ .option = .{ .id = id, .by = -1 } });
        try equal(before, o.get(id));
        try equal(id, t.ui.exports.chosen);
    }
    // The arrows go through those that matter, and around.
    t.ui.exports.chosen = .what;
    var seen = std.EnumSet(Id).empty;
    for (0..std.enums.values(Id).len) |_| {
        try expect(o.matters(t.ui.exports.chosen));
        seen.insert(t.ui.exports.chosen);
        r.hit(down);
    }
    for (std.enums.values(Id)) |id| try equal(o.matters(id), seen.contains(id));
    while (t.ui.exports.chosen != .format) r.hit(up);
    r.hit(right);
    try equal(Bounce.Options.What.playing, o.what());
    try same("AIFF", o.word(.format));
    r.hit(left);
    r.hit(left);
    try same("M4A AAC", o.word(.format));
    // Every turn is a step that can be taken back.
    t.ui.command(t.s, .undo);
    try same("WAV", o.word(.format));
    // Elsewhere they go through the grid again, however one gets there.
    const scene = t.s.open.scene;
    for (0..4) |i| {
        t.ui.command(t.s, .bounce);
        try equal(.bounce, t.ui.focus);
        switch (i) {
            0 => try t.click(.{ .tab = .clip }),
            1 => t.ui.command(t.s, .tab),
            2 => t.ui.command(t.s, .detail),
            else => t.ui.command(t.s, .midi),
        }
        try equal(.clip, t.ui.focus);
        r.hit(down);
        try equal(scene + 1, t.s.open.scene);
        r.hit(up);
        try same("WAV", o.word(.format));
    }
    // Delete is about the clip again, and not about nothing.
    try expect(t.s.at(t.s.open) != null);
    r.hit(0x7f);
    try expect(t.s.at(t.s.open) == null);
}
test "Return exports, and what comes of it is listed, heard and dragged back onto a track" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const x = &t.ui.exports;
    r.hit('\r');
    try expect(x.job != null and t.s.bouncing);
    // Another Return does not end it by accident.
    r.hit('\r');
    try expect(t.ui.status.len > 0);
    try r.wait();
    try expect(!t.s.bouncing);
    try same("Song.wav is in the folder Exports.", t.ui.status);
    try expect(try r.there("Song.wav"));
    try equal(1, x.made.items.len);
    try expect(x.wide > 100 and x.known != null);
    // A name of its own.
    try t.click(.name_files);
    r.write("Mein St\u{fc}ck\r");
    try expect(t.ui.typing == .none);
    try same("Mein St\u{fc}ck", t.s.bounce.name.text());
    try t.click(.bounce);
    try r.wait();
    try expect(try r.there("Mein St\u{fc}ck.wav"));
    try equal(2, x.made.items.len);
    // Escape keeps the old one.
    try t.click(.name_files);
    r.write("xyz");
    r.hit(escape);
    try same("Mein St\u{fc}ck", t.s.bounce.name.text());
    // A click plays the newest one, and nothing else happens.
    const newest = Ui.Action{ .pick = .{ .file = &x.made.items[0].file } };
    try same("Mein St\u{fc}ck.wav", x.made.items[0].file.name);
    const tracks = t.s.strips.items.len;
    try t.click(newest);
    // What played until now fades out for one block, then it begins.
    var buf: [4096]Pair = undefined;
    for (0..2) |_| t.s.engine.render(&buf);
    var loud: f32 = 0;
    for (buf) |f| loud = @max(loud, @abs(f[0]));
    try expect(loud > 0.01);
    t.s.engine.preview.give(null);
    try equal(tracks, t.s.strips.items.len);
    // One that slips a little stays where it is.
    const from = try t.spot(newest);
    t.drag(from, .{ from[0] + 9, from[1] + 9 });
    try equal(tracks, t.s.strips.items.len);
    t.drag(from, try t.spot(.fresh));
    try equal(tracks + 1, t.s.strips.items.len);
    const clip = &t.s.at(t.s.open).?.body.sound;
    try expect(std.mem.endsWith(u8, clip.comp.first().?.path, "/Mein St\u{fc}ck.wav"));
    try std.testing.expectApproxEqAbs(x.made.items[0].seconds, clip.comp.first().?.time(), 0.0001);
}
test "an export can be ended, and says what is in its way" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const x = &t.ui.exports;
    try expect(t.s.bounce.set(.bars, 256) and t.s.bounce.set(.files, 2));
    for (0..2) |i| {
        try t.click(.bounce);
        try expect(x.job != null);
        // It is seen everywhere, and leads back here.
        try t.click(.{ .tab = .clip });
        var little: [32]u8 = undefined;
        try expect(Exports.brief(t.ui, &little) != null);
        t.ui.low = false;
        try t.click(.{ .tab = .bounce });
        try expect(t.ui.low and t.ui.tab == .bounce and t.ui.focus == .bounce);
        if (i == 0) r.hit(escape) else try t.click(.bounce);
        try r.wait();
        try equal(0, x.made.items.len);
        try expect(std.mem.find(u8, t.ui.status, "Nothing was written") != null);
    }
    // Nothing plays, and then nothing is in the chosen scenes.
    t.s.stopAll();
    _ = t.s.bounce.set(.bars, 0);
    t.s.show(.{ .strip = 0, .scene = 9 });
    try t.click(.bounce);
    try expect(x.job == null and std.mem.startsWith(u8, t.ui.status, "There is nothing to export"));
    x.folder = "";
    try t.click(.bounce);
    try expect(x.job == null and std.mem.startsWith(u8, t.ui.status, "Choose a folder"));
    // The window opens the dialogs.
    try t.click(.export_folder);
    try expect(t.ui.wants.? == .exports);
    try t.click(.reveal);
    try expect(t.ui.wants.? == .reveal);
    // Whoever quits does not wait.
    x.folder = r.folder;
    t.s.launch(.{ .strip = 0, .scene = 0 });
    _ = t.s.bounce.set(.bars, 256);
    try t.click(.bounce);
    try expect(x.job != null);
}
test "names follow the project and what is exported" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    var buf: [1024]u8 = undefined;
    const Case = struct { what: i32, from: i32, to: i32, name: []const u8 };
    t.s.at(t.s.open).?.name = .from("Riff");
    t.s.strip().name = .from("Bass");
    for ([_]Case{
        .{ .what = 0, .from = 1, .to = 1, .name = "Song" },
        .{ .what = 1, .from = 1, .to = 4, .name = "Song" },
        .{ .what = 1, .from = 3, .to = 3, .name = "Song scene 3" },
        .{ .what = 2, .from = 1, .to = 1, .name = "Song Bass - Riff" },
        .{ .what = 3, .from = 1, .to = 1, .name = "Song live" },
    }) |c| {
        try expect(t.s.bounce.set(.what, c.what) and t.s.bounce.set(.from, c.from) and t.s.bounce.set(.to, c.to));
        try same(c.name, Exports.nameOf(t.ui, t.s, &buf));
        t.ui.draw(t.s);
    }
    t.ui.exports.song = "";
    try same("Untitled live", Exports.nameOf(t.ui, t.s, &buf));
}
test "a pedal begins and ends a performance, and its lamp says so" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const d = try Desk.init(t);
    defer d.deinit();
    const x = &t.ui.exports;
    try expect(t.s.bounce.set(.what, 3));
    const l = try d.link(.bounce, .{ 0xb0, 64 }, .toggle);
    try equal(0, Session.Remote.lamp(t.s, l, 0));
    const press = struct {
        fn f(desk: Desk) void {
            desk.say(Desk.knobs, &.{ 0xb0, 64, 127 });
            desk.say(Desk.knobs, &.{ 0xb0, 64, 0 });
        }
    }.f;
    press(d);
    const j = x.job.?;
    try equal(127, Session.Remote.lamp(t.s, l, 0));
    while (t.s.engine.outlet.load(.monotonic) == null) try io.sleep(.fromMilliseconds(1), .awake);
    // It says what it waits for, until it has begun.
    try expect(std.mem.find(u8, t.ui.status, "Space") != null);
    _ = t.ui.tick(t.s);
    try expect(t.ui.status.len > 0);
    t.s.engine.playing.store(true, .release);
    try r.play(250);
    while (j.state.load(.monotonic) != .plays) try io.sleep(.fromMilliseconds(1), .awake);
    _ = t.ui.tick(t.s);
    try equal(0, t.ui.status.len);
    // Escape does not end what does not come back.
    r.hit(escape);
    try expect(j.wish.load(.monotonic) == .none);
    press(d);
    try expect(j.wish.load(.monotonic) == .bar and x.job == j);
    while (!j.outlet.enough.load(.monotonic)) try io.sleep(.fromMilliseconds(1), .awake);
    try r.play(200);
    try r.wait();
    try equal(0, Session.Remote.lamp(t.s, l, 0));
    try expect(try r.there("Song live.wav"));
    // Whole bars.
    const bars = x.made.items[0].seconds * @as(f64, @floatFromInt(t.s.engine.tempo.load(.monotonic))) / 240;
    try std.testing.expectApproxEqAbs(@round(bars), bars, 0.0001);
    try expect(bars >= 1 and t.s.engine.playing.load(.monotonic));
}
test "another project ends a performance and keeps it, but an export goes on" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const x = &t.ui.exports;
    try expect(t.s.bounce.set(.what, 3) and t.s.bounce.set(.files, 2));
    try t.click(.bounce);
    while (t.s.engine.outlet.load(.monotonic) == null) try io.sleep(.fromMilliseconds(1), .awake);
    r.hit(' ');
    try r.play(200);
    while (x.job.?.state.load(.monotonic) != .plays) try io.sleep(.fromMilliseconds(1), .awake);
    // The device plays on.
    const Device = struct {
        fn run(e: *@TypeOf(t.s.engine), stop: *std.atomic.Value(bool)) void {
            var buf: [512]Pair = undefined;
            while (!stop.load(.acquire)) {
                e.render(&buf);
                io.sleep(.fromMilliseconds(1), .awake) catch return;
            }
        }
    };
    var stop = std.atomic.Value(bool).init(false);
    const thread = try std.Thread.spawn(.{}, Device.run, .{ &t.s.engine, &stop });
    Exports.part(t.ui);
    try equal(null, t.s.engine.outlet.load(.monotonic));
    stop.store(true, .release);
    thread.join();
    const live = x.job.?;
    try t.s.become(try Greeting.demo(alloc, 48000));
    t.ui.reset(t.s);
    try equal(live, x.job.?);
    try r.wait();
    try expect(try r.there("Song live/Song live.wav"));
    // A copy does not mind.
    try expect(t.s.bounce.set(.bars, 2));
    t.ui.command(t.s, .bounce);
    try t.click(.bounce);
    Exports.part(t.ui);
    try t.s.become(try Greeting.empty(alloc, 48000));
    t.ui.reset(t.s);
    try r.wait();
    try expect(try r.there("Song.wav"));
}
test "a device turns the choices, and a project remembers which control does" {
    var r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const d = try Desk.init(t);
    defer d.deinit();
    // In map mode a click only chooses.
    t.ui.command(s, .map);
    try t.click(.{ .option = .{ .id = .format, .by = 1 } });
    try same("WAV", s.bounce.word(.format));
    d.say(Desk.knobs, &.{ 0xb0, 20, 64 });
    d.say(Desk.knobs, &.{ 0xb0, 20, 70 });
    try t.click(.bounce);
    try expect(t.ui.exports.job == null);
    d.say(Desk.keys, &.{ 0x90, 60, 100 });
    t.ui.command(s, .map);
    try expect(s.remote.find(.{ .option = @backingInt(Id.format) }) != null and s.remote.find(.bounce) != null);
    d.say(Desk.knobs, &.{ 0xb0, 20, 127 });
    try same("M4A AAC", s.bounce.word(.format));
    d.say(Desk.knobs, &.{ 0xb0, 20, 62 });
    try same("FLAC", s.bounce.word(.format));
    const tags = try d.link(.{ .option = @backingInt(Id.tags) }, .{ 0xb0, 21 }, null);
    try equal(.toggle, tags.way);
    d.say(Desk.knobs, &.{ 0xb0, 21, 127 });
    try equal(0, s.bounce.get(.tags));
    // The list knows them all.
    t.ui.command(s, .map);
    t.ui.draw(s);
    Ui.Map.visit(t.ui, s, .bounce);
    try expect(t.ui.tab == .bounce);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(s.remote.links.items.len, again.remote.links.items.len);
    for (s.remote.links.items, again.remote.links.items) |*a, *b| try expect(a.same(b));
}
