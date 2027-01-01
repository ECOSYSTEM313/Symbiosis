//! Tests of taking sounds apart on the screen: with the mouse, the menus and a
//! MIDI device. A stand-in for the network gives each stream its turn.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Greeting = @import("../greeting.zig");
const Versions = @import("../versions.zig");
const Module = @import("../../rack/module.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Turns = @import("../apart_tests.zig").Turns;
const style = @import("style.zig");
const Streams = Ui.Streams;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
const io = std.testing.io;

/// The window with a sound on an audio track, whose clip is open.
const Rig = struct {
    t: Test,
    spot: Session.Spot,
    fn init(network: []const u8) !Rig {
        const t = try Test.init();
        errdefer t.deinit();
        return .{ .t = t, .spot = try fill(t, network) };
    }
    /// The same in a window that is there already.
    fn fill(t: Test, network: []const u8) !Session.Spot {
        const s = t.s;
        const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 2 };
        const frames = try alloc.alloc(Pair, 100_000);
        for (frames, 0..) |*f, k| f.* = @splat(@sin(@as(f32, @floatFromInt(k)) * 0.05) * 0.7);
        try s.addSound(spot, try .init(alloc, "Song", 48000, frames));
        s.show(spot);
        t.ui.tab = .clip;
        t.ui.streams.network = Turns.network("");
        t.ui.streams.chosen = network;
        // What becomes of the streams has tests of its own.
        t.ui.streams.notes = false;
        try s.history.mark(s);
        Turns.gate.store(false, .monotonic);
        return spot;
    }
    fn deinit(r: *const Rig) void {
        r.t.deinit();
    }
    fn job(r: *const Rig) ?*@import("../apart.zig") {
        return r.t.ui.streams.job;
    }
    /// As the window does it, until nothing is under way any more.
    fn wait(r: *const Rig) !void {
        while (r.job() != null) try r.step();
    }
    fn step(r: *const Rig) !void {
        _ = r.t.ui.tick(r.t.s);
        r.t.ui.draw(r.t.s);
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    /// Until the thread is through with it, or as far as it gets by itself.
    fn work(r: *const Rig) !void {
        while (!(r.job() orelse return error.Ended).over() and r.job().?.share() != 370) try r.step();
        try r.step();
    }
    fn says(r: *const Rig, text: []const u8) !void {
        same(text, r.t.ui.status) catch |e| return e;
    }
    fn tracks(r: *const Rig) usize {
        return r.t.s.strips.items.len;
    }
    /// Whether the clip has fallen silent.
    fn quiet(r: *const Rig) bool {
        return Session.Takes.quiet(&r.t.s.at(r.spot).?.body.sound);
    }
};
const all = Ui.Action{ .apart = .all };
const voice = Ui.Action{ .apart = .voice };
const stop = Ui.Action{ .apart = .stop };

test "a click takes the open clip apart, and one step brings it back" {
    var r = try Rig.init("network");
    defer r.deinit();
    const s = r.t.s;
    try r.t.click(all);
    try r.says("Song is being taken apart. You can play on.");
    try r.wait();
    try equal(6, r.tracks());
    try expect(r.quiet() and std.meta.eql(s.open, r.spot) and s.parting == null);
    try r.says("Voice, drums, bass and rest of Song have tracks of their own now. Launch scene 3 to hear them together.");
    var buf: [32]u8 = undefined;
    for (1..6) |i| try same("Song", Ui.grid.clipName(s.strips.items[i].clips[2].?, &buf));
    r.t.ui.command(s, .undo);
    try expect(r.tracks() == 2 and !r.quiet());
    r.t.ui.command(s, .redo);
    try expect(r.tracks() == 6 and r.quiet());
    r.t.ui.command(s, .undo);
    // While it plays, they join in.
    s.launch(r.spot);
    r.t.render(4);
    try r.t.click(voice);
    try r.wait();
    try equal(4, r.tracks());
    try r.says("Voice and rest of Song have tracks of their own now, and go through the old one.");
    for (1..4) |i| try equal(2, s.strips.items[i].launched);
    // The menus do the same.
    r.t.ui.command(s, .undo);
    r.t.ui.command(s, .apart);
    try r.wait();
    try equal(6, r.tracks());
    r.t.ui.command(s, .undo);
    r.t.ui.command(s, .apart_voice);
    try r.wait();
    try equal(4, r.tracks());
    // Notes cannot be taken apart, and neither can nothing.
    for ([_]Session.Spot{ .{ .strip = 0, .scene = 0 }, .{ .strip = 1, .scene = 5 } }) |spot| {
        s.show(spot);
        try r.t.gone(all);
        r.t.ui.command(s, .apart);
        try r.says("Open a sound clip first. Only sounds can be taken apart.");
        try equal(null, r.job());
    }
}
test "the clip shows how far it is, and has a way to end it" {
    var r = try Rig.init("waits");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    for (0..3) |way| {
        try r.t.click(all);
        try r.work();
        try equal(370, Streams.shareOf(ui, s.at(r.spot).?.id()));
        var buf: [32]u8 = undefined;
        try same("apart: 37 %", Streams.brief(ui, &buf).?);
        try expect(s.parting == .all);
        // It cannot be begun once more, but ended: in the grid, below the knobs, or
        // with the same command.
        try r.t.gone(all);
        try r.t.gone(voice);
        var places: usize = 0;
        ui.draw(s);
        for (ui.hits[0..ui.count]) |*h| places += @intFromBool(std.meta.eql(h.action, stop));
        try equal(2, places);
        switch (way) {
            0 => try r.t.click(stop),
            1 => {
                ui.low = false;
                try r.t.click(stop);
                ui.low = true;
            },
            else => ui.command(s, .apart),
        }
        try r.wait();
        try r.says("Song stays as it is.");
        try expect(r.tracks() == 2 and !r.quiet() and s.parting == null);
        try equal(null, Streams.brief(ui, &buf));
    }
    // Other clips wait until it is done, and the foot of the window leads back to it.
    try r.t.click(all);
    try s.addSound(.{ .strip = 1, .scene = 6 }, try .init(alloc, "Other", 48000, try alloc.alloc(Pair, 1000)));
    try r.work();
    try r.t.click(voice);
    try r.says("One clip at a time. Song is still being taken apart.");
    try equal(6, s.open.scene);
    ui.view = .rack;
    try r.t.click(.{ .apart = .show });
    try expect(std.meta.eql(s.open, r.spot));
    ui.view = .grid;
    Turns.gate.store(true, .monotonic);
    try r.wait();
    try equal(6, r.tracks());
    // A clip whose takes are all muted looks switched off.
    const at = Ui.grid.cellAt(ui, s, r.spot);
    const color = struct {
        fn f(u: *Ui, x: i32, y: i32) u32 {
            return u.screen.pixels[@intCast(y * 2 * @as(i32, @intCast(u.screen.columns)) + x * 2)];
        }
    }.f;
    s.show(.{ .strip = 0, .scene = 0 });
    const take = &s.at(r.spot).?.body.sound.comp.takes[0];
    try expect(take.muted);
    for ([_]Ui.Theme.faces.Face{ .outline, .solid }) |face| {
        var skin = ui.look.skin().*;
        skin.parts.face = face;
        ui.look.wear(&skin);
        take.muted = true;
        ui.draw(s);
        const rim = color(ui, at.x + 100, at.y);
        const inside = color(ui, at.x + 100, at.y + 3);
        take.muted = false;
        ui.draw(s);
        // Both rims light up. Only Matte changes the fill.
        try expect(color(ui, at.x + 100, at.y) != rim);
        try equal(face == .solid, color(ui, at.x + 100, at.y + 3) != inside);
    }
}
test "a clip on the timeline is taken apart where it lies, and shows how far that is" {
    var r = try Rig.init("waits");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const Timeline = Session.Timeline;
    const id = try Timeline.add(s, 1, 4 * Timeline.bar, s.at(r.spot).?, null);
    s.backAll();
    try r.t.click(.{ .view = .timeline });
    try r.t.click(.{ .timeline = .{ .block = id } });
    try r.t.click(all);
    try r.work();
    try equal(370, Streams.shareOf(ui, id));
    // Below the knobs, and on the clip.
    ui.draw(s);
    var places: usize = 0;
    for (ui.hits[0..ui.count]) |*h| places += @intFromBool(std.meta.eql(h.action, stop));
    try equal(2, places);
    // From wherever somebody is, the foot of the window leads back to it.
    for (std.enums.values(Ui.View)) |view| {
        ui.visit(s, view);
        s.show(.{ .strip = 0, .scene = 0 });
        ui.mark(s);
        try r.t.click(.{ .apart = .show });
        try equal(id, s.time.open.?);
        try expect(s.time.front and ui.view == if (view == .rack) view else .timeline);
    }
    ui.visit(s, .timeline);
    ui.draw(s);
    try equal(id, s.time.open.?);
    // The other way round for a clip of the grid.
    Turns.gate.store(true, .monotonic);
    try r.wait();
    try r.says("Voice, drums, bass and rest of Song have tracks of their own now, and go through the old one.");
    try equal(6, r.tracks());
    try equal(id, s.time.open.?);
    for (2..6) |i| {
        const line = s.strips.items[i].line.items;
        try equal(1, line.len);
        try equal(4 * Timeline.bar, line[0].at);
        try expect(s.follows(i));
    }
    try expect(Session.Takes.quiet(&s.opened().?.body.sound) and !r.quiet());
    ui.command(s, .undo);
    try expect(r.tracks() == 2 and !Session.Takes.quiet(&s.opened().?.body.sound));
    // One of the grid takes whoever asks there.
    Turns.gate.store(false, .monotonic);
    ui.visit(s, .grid);
    s.show(r.spot);
    ui.mark(s);
    try r.t.click(all);
    try r.work();
    ui.visit(s, .timeline);
    try r.t.click(.{ .apart = .show });
    try expect(ui.view == .grid and std.meta.eql(s.open, r.spot) and !s.time.front);
    try r.t.click(stop);
    try r.wait();
}
test "what came out waits for a hand that holds something, for a name, and for the song" {
    var r = try Rig.init("network");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    // The first track plays, and writes what is turned.
    s.launch(.{ .strip = 0, .scene = 0 });
    r.t.render(4);
    s.setMode(0, .touch);
    const knob = Session.Hands.Knob{ .id = s.strips.items[0].channel.id };
    try s.history.mark(s);
    for (0..4) |way| {
        errdefer std.debug.print("way {d}\n", .{way});
        s.show(r.spot);
        ui.command(s, .apart);
        var there: [2]i32 = undefined;
        switch (way) {
            0 => {
                // A track in the middle of its way to another place.
                there = try r.t.spot(.{ .header = 0 });
                ui.down(s, there[0], there[1], 1);
                ui.move(s, there[0] + 40, there[1]);
            },
            1 => {
                ui.focus = .track;
                ui.command(s, .rename);
                for ("Vox") |c| _ = ui.key(s, c, .{ .text = &.{c} });
            },
            2 => {
                Session.Hands.hold(s, knob, null);
                Session.Hands.turn(s, knob, 0.3);
                try expect(s.hands.writing());
            },
            else => s.looking = true,
        }
        try r.work();
        for (0..5) |_| try r.step();
        try expect(r.job() != null and r.tracks() == 2);
        var buf: [32]u8 = undefined;
        try same("apart: waits", Streams.brief(ui, &buf).?);
        switch (way) {
            0 => ui.up(s, there[0], there[1]),
            1 => _ = ui.key(s, '\r', .{}),
            2 => Session.Hands.leave(s, knob),
            else => {
                try r.says("What was in Song is ready. It comes as soon as the song is back.");
                s.looking = false;
            },
        }
        try r.step();
        try expect(r.job() == null and r.tracks() == 6 and r.quiet());
        ui.command(s, .undo);
        try equal(2, r.tracks());
    }
}
test "a clip of an earlier version has to wait until that is the song again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = buf[0..try tmp.dir.realPath(io, &buf)];
    var r = try Rig.init("network");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const v: *Versions = &ui.versions;
    v.setup(io, alloc, folder, "");
    try v.begin(s, "");
    try v.keep(s, .from("Before"));
    v.finish();
    s.engine.tempo.store(99, .monotonic);
    try s.history.mark(s);
    const last = s.last_clip;
    Ui.Past.act(ui, s, .look);
    try expect(s.looking);
    s.show(r.spot);
    const id = s.at(r.spot).?.id();
    ui.command(s, .apart);
    try r.says("This is an earlier version of the song. RESTORE makes it the song again, and tracks, devices and clips can be copied out of it.");
    try expect(r.job() == null and id > last);
    // Back in the song, nothing new gets the number of a clip that was there.
    Ui.Past.back(ui, s);
    try s.newClip(.{ .strip = 0, .scene = 9 });
    try expect(!s.looking and s.at(s.open).?.id() > id and s.spotOf(id) == null);
    ui.command(s, .undo);
    Ui.Past.act(ui, s, .restore);
    s.show(r.spot);
    ui.command(s, .apart);
    try r.wait();
    try expect(r.tracks() == 6 and r.quiet() and s.engine.tempo.load(.monotonic) != 99);
    v.finish();
    try expect(v.trouble == null);
}
test "without the network somebody is asked where it is, and then it goes on" {
    var r = try Rig.init("nowhere");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const x = &ui.streams;
    // What cannot be taken apart needs no network.
    s.show(.{ .strip = 0, .scene = 0 });
    ui.command(s, .apart);
    try expect(ui.wants == null);
    s.show(r.spot);
    try r.t.click(voice);
    try expect(ui.wants.? == .network and r.job() == null and x.next.?.want == .voice);
    ui.wants = null;
    // Meanwhile somebody opens another clip.
    s.show(.{ .strip = 0, .scene = 0 });
    x.chosen = "network";
    Streams.proceed(ui, s);
    try r.wait();
    try expect(r.tracks() == 4 and r.quiet() and x.next == null);
    // Nothing waits any more.
    Streams.proceed(ui, s);
    try equal(null, r.job());
    // If it is not in the folder that somebody has chosen any more, the usual one
    // will do.
    ui.command(s, .undo);
    x.chosen = "nowhere";
    x.usual = "network";
    s.show(r.spot);
    try r.t.click(all);
    try expect(ui.wants == null);
    try r.wait();
    try equal(6, r.tracks());
    ui.command(s, .undo);
    // An older system does not even ask.
    x.chosen = "old system";
    try r.t.click(all);
    try r.says("WATERSHED needs macOS 15 or later.");
    try expect(ui.wants == null and r.job() == null);
    // The menu asks at any time.
    ui.command(s, .network);
    try expect(ui.wants.? == .network and x.next == null);
}
test "whatever goes wrong is told, and the song stays as it is" {
    var r = try Rig.init("");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const before = try Project.essence(alloc, s);
    for ([_][]const u8{ "empty", "broken", "silence", "drums" }, [_][]const u8{
        "The network that WATERSHED needs is not in its folder.",
        "The network did not understand this sound, so the clip stays as it is.",
        "Nothing is heard of this clip, so there is nothing to make a sound of.",
        "This clip has nothing but drums, so it stays as it is.",
    }) |network, text| {
        ui.streams.chosen = network;
        try r.t.click(all);
        try r.wait();
        try r.says(text);
        try expect(s.parting == null);
    }
    try r.t.click(voice);
    try r.wait();
    try r.says("This clip has no voice, so it stays as it is.");
    try equal(before, try Project.essence(alloc, s));
    // One stream is missing.
    ui.streams.chosen = "no drums";
    s.launch(r.spot);
    try r.t.click(all);
    try r.wait();
    try r.says("Voice, bass and rest of Song have tracks of their own now. It has no drums.");
    try equal(5, r.tracks());
    ui.command(s, .undo);
    // The clip has gone in the meantime, or plays something else.
    ui.streams.chosen = "waits";
    try r.t.click(all);
    try r.work();
    s.remove(r.spot);
    Turns.gate.store(true, .monotonic);
    try r.wait();
    try r.says("The clip that this was about is not here any more.");
    try equal(2, r.tracks());
}
test "nothing of it comes into another project, and nobody waits for its end" {
    var r = try Rig.init("waits");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const id = s.at(r.spot).?.id();
    try r.t.click(all);
    try r.work();
    // As the window does it. The clip of the new project has the same number.
    Streams.part(ui, s);
    try s.become(try Greeting.empty(alloc, 48000));
    ui.reset(s);
    try s.history.mark(s);
    s.last_clip = id - 1;
    _ = try Rig.fill(r.t, "waits");
    const n = r.tracks();
    try equal(id, s.at(s.open).?.id());
    var buf: [32]u8 = undefined;
    try expect(Streams.shareOf(ui, id) == null and Streams.brief(ui, &buf) == null and s.parting == null);
    if (r.job() != null) {
        try r.t.click(all);
        try r.says("The last project is still ending something. Try again in a moment.");
    }
    try r.wait();
    try expect(r.tracks() == n and !Session.Takes.quiet(s.sound().?));
    Turns.gate.store(true, .monotonic);
    try r.t.click(all);
    try r.wait();
    try equal(n + 4, r.tracks());
    // The window closes in the middle of it.
    Turns.gate.store(false, .monotonic);
    ui.command(s, .undo);
    try r.t.click(all);
    try expect(r.job() != null);
}
test "a MIDI device takes clips apart, its lamp says so, and the project knows it" {
    var r = try Rig.init("waits");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const d = try Desk.init(r.t);
    defer d.deinit();
    // The buttons are blue in the map mode, and a click only chooses them.
    ui.command(s, .map);
    for ([_]Ui.Action{ all, voice }, [_]Streams.Want{ .all, .voice }, [_]u8{ 20, 21 }) |action, want, key| {
        try r.t.click(action);
        try std.testing.expectEqualDeep(Session.Remote.Target{ .apart = want }, ui.map.chosen.?);
        d.tick();
        d.say(Desk.knobs, &.{ 0x95, key, 100, 0x85, key, 0 });
    }
    ui.command(s, .map);
    try equal(null, r.job());
    const lamps = [_]*Session.Remote.Link{ s.remote.find(.{ .apart = .all }).?, s.remote.find(.{ .apart = .voice }).? };
    d.say(Desk.knobs, &.{ 0x95, 21, 100, 0x85, 21, 0 });
    try r.work();
    try equal(0, Session.Remote.lamp(s, lamps[0], 0));
    try equal(127, Session.Remote.lamp(s, lamps[1], 0));
    // The same key ends it.
    d.say(Desk.knobs, &.{ 0x95, 21, 100, 0x85, 21, 0 });
    try r.wait();
    try equal(2, r.tracks());
    Turns.gate.store(true, .monotonic);
    d.say(Desk.knobs, &.{ 0x95, 20, 100, 0x85, 20, 0 });
    try r.wait();
    try equal(6, r.tracks());
    try equal(0, Session.Remote.lamp(s, lamps[0], 0));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    for ([_]Streams.Want{ .all, .voice }, [_]u7{ 20, 21 }) |want, key| try equal(key, back.remote.find(.{ .apart = want }).?.from.number);
}
test "the streams also become notes, on tracks that keep still" {
    var r = try Rig.init("network");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    // The switch is in the heading, which needs a tall lower part.
    ui.tall.set(.clip, 396);
    ui.draw(s);
    try r.t.click(.{ .apart = .notes });
    try expect(ui.streams.notes);
    try r.t.click(all);
    try r.wait();
    try equal(6, r.tracks());
    while (ui.birds.job != null or ui.birds.waiting > 0 or ui.birds.written > 0) try r.step();
    try r.says("The notes are on muted tracks beside their sounds. Unmute one to hear it.");
    var made: usize = 0;
    for (s.strips.items) |*x| if (x.sort() == .midi and x.channel.get(2) == 1) {
        made += 1;
        const c = x.clips[2].?;
        try expect(c.body == .notes and c.body.notes.clip.count > 0);
    };
    try expect(made >= 1 and r.tracks() == 6 + made);
    // Each of them is a step of its own, and then the streams go.
    for (0..made) |_| ui.command(s, .undo);
    try equal(6, r.tracks());
    ui.command(s, .undo);
    try expect(r.tracks() == 2 and !r.quiet());
}

test "CL1 drums works offline without the external network and undoes as a pair" {
    var r = try Rig.init("old system");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const action = Ui.Action{ .apart = .drums };
    try r.t.click(action);
    try expect(ui.wants == null and r.job() != null and s.parting == .drums);
    try r.wait();
    try equal(4, r.tracks());
    try expect(r.quiet() and s.parting == null);
    try expect(s.strips.items[2].stem == .drums and s.strips.items[3].stem == .rest);
    for (2..4) |i| try equal(Session.bit(1), s.leads(i));
    ui.command(s, .undo);
    try equal(2, r.tracks());
    try expect(!r.quiet());
    try r.t.click(action);
    try r.t.click(stop);
    try r.wait();
    try equal(2, r.tracks());
    try expect(!r.quiet());
}

test "CL1 Drums MIDI mapping runs offline and survives a project reload" {
    var r = try Rig.init("old system");
    defer r.deinit();
    const s = r.t.s;
    const ui = r.t.ui;
    const d = try Desk.init(r.t);
    defer d.deinit();
    const target = Session.Remote.Target{ .apart = .drums };
    ui.command(s, .map);
    try r.t.click(.{ .apart = .drums });
    try std.testing.expectEqualDeep(target, ui.map.chosen.?);
    d.tick();
    const pad = &[_]u8{ 0x95, 22, 100, 0x85, 22, 0 };
    d.say(Desk.knobs, pad);
    ui.command(s, .map);
    try equal(null, r.job());
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    try equal(22, back.remote.find(target).?.from.number);
    d.say(Desk.knobs, pad);
    try equal(127, Session.Remote.lamp(s, s.remote.find(target).?, 0));
    try r.wait();
    try equal(0, Session.Remote.lamp(s, s.remote.find(target).?, 0));
    try equal(4, r.tracks());
    try expect(r.quiet() and ui.wants == null);
}
