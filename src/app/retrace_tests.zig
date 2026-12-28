//! Tests of RECALL for sound: what is kept, what is chosen of it, and where it goes.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Retrace = @import("retrace.zig");
const Project = @import("project.zig");
const Ui = @import("ui.zig");
const Files = @import("sound.zig");
const Test = @import("ui/tests.zig").Test;
const recording = @import("recorder_tests.zig");
const Rig = recording.Rig;
const same = recording.same;
const Pair = @import("../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const bar = recording.bar;

/// Two tracks as for recording, of which the second one listens, and somebody who
/// remembers what it hears.
const Stage = struct {
    r: Rig,
    ui: *Ui,
    fn init(seconds: f64) !Stage {
        var r = try Rig.init();
        errdefer r.deinit();
        r.s.recorder.keeps = seconds;
        Retrace.tend(r.s);
        r.s.show(.{ .strip = Rig.track, .scene = 0 });
        const ui = try alloc.create(Ui);
        ui.* = .{ .io = std.testing.io };
        ui.draw(r.s);
        return .{ .r = r, .ui = ui };
    }
    fn deinit(t: *Stage) void {
        t.ui.deinit(t.r.s);
        alloc.destroy(t.ui);
        t.r.deinit();
    }
    fn test_(t: *Stage) Test {
        return .{ .s = t.r.s, .ui = t.ui };
    }
    fn play(t: *Stage, frames: usize) !void {
        t.r.s.engine.playing.store(true, .release);
        try t.r.render(frames);
    }
    fn key(t: *Stage, ch: u16) void {
        _ = t.ui.key(t.r.s, ch, .{});
    }
    fn recall(t: *Stage) !*Retrace {
        t.ui.draw(t.r.s);
        try t.test_().click(.{ .recall = .open });
        return t.ui.retrace orelse {
            std.debug.print("{s}\n", .{t.ui.status});
            return error.NotOpen;
        };
    }
};

test "the last whole bars become a loop, frame for frame, without a recording" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    try t.play(5 * bar + 30_000);
    try equal(0, try t.r.files());
    const r = try t.recall();
    try expect(r.snap and r.way == .clip);
    try equal(5, r.bars.len);
    // Four of them, and two after one more look.
    try equal(4, r.chosen().len);
    t.key('b');
    t.key('b');
    t.key('b');
    t.key('b');
    try equal(2, r.chosen().len);
    try equal(7680, r.ticks());
    // Nothing goes to the disk before somebody keeps it.
    try equal(0, try t.r.files());
    t.key('\r');
    try expect(t.ui.retrace == null);
    const c = &t.r.at(0).?.body.sound;
    try expect(c.loop and !c.record and c.warp == .beats and c.steps == 32);
    const x = c.comp.first().?;
    try equal(12000, c.comp.open().tempo);
    try same(t.r.noise[3 * bar .. 5 * bar], x.frames);
    try equal(1, try t.r.files());
    const file = try Files.open(alloc, x.path);
    defer file.release();
    try same(x.frames, file.frames);
    // It is one step, and in the project.
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try same(x.frames, again.at(.{ .strip = Rig.track, .scene = 0 }).?.body.sound.comp.first().?.frames);
    t.ui.command(s, .undo);
    try expect(t.r.at(0) == null);
    t.ui.command(s, .redo);
    try expect(t.r.at(0) != null);
}
test "a pedal keeps with its second press what it showed with the first one" {
    var t = try Stage.init(20);
    defer t.deinit();
    try t.play(3 * bar);
    Ui.Recall.press(t.ui, t.r.s, .open);
    try expect(t.ui.retrace != null);
    Ui.Recall.press(t.ui, t.r.s, .open);
    try expect(t.ui.retrace == null);
    // There were only three.
    try equal(48, t.r.at(0).?.steps());
    try same(t.r.noise[0 .. 3 * bar], t.r.at(0).?.body.sound.comp.first().?.frames);
}
test "what comes in late lies where the song was when it was played" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    const m = s.strips.items[Rig.track].module;
    s.recorder.known = .{ s.engine.serial, 0 };
    m.state.tape.behind.store(777, .monotonic);
    try t.play(2 * bar + 500);
    // The second bar has not come in to its end yet.
    var r = try t.recall();
    try equal(1, r.bars.len);
    t.key(0x1b);
    try t.r.render(600);
    r = try t.recall();
    try equal(2, r.bars.len);
    try equal(777, r.part().first);
}
test "the arrows go from bar to bar, and beyond the newest one to what came since" {
    var t = try Stage.init(20);
    defer t.deinit();
    try t.play(4 * bar + 100);
    const r = try t.recall();
    r.window = 0;
    try equal(3, r.bar);
    t.key(0xf702);
    t.key(0xf702);
    try equal(1, t.ui.retrace.?.bar);
    for (0..3) |_| t.key(0xf702);
    try equal(0, t.ui.retrace.?.bar);
    try std.testing.expectEqualStrings("There is nothing before this.", t.ui.status);
    for (0..3) |_| t.key(0xf703);
    try equal(3, t.ui.retrace.?.bar);
    t.key(0xf703);
    try std.testing.expectEqualStrings("This is the newest.", t.ui.status);
    try t.r.render(2 * bar);
    t.key(0xf703);
    try equal(4, t.ui.retrace.?.bar);
    try equal(1, t.ui.retrace.?.chosen().len);
    t.key('\r');
    try same(t.r.noise[4 * bar .. 5 * bar], t.r.at(0).?.body.sound.comp.first().?.frames);
}
test "on the timeline it lies where it was played, and rounds of a loop are takes" {
    var t = try Stage.init(30);
    defer t.deinit();
    const s = t.r.s;
    s.time.start = 3840;
    s.time.loop = .{ .on = true, .from = 7680, .to = 11520 };
    Session.Timeline.tell(s);
    // One bar before the loop, and three rounds of it.
    try t.play(4 * bar + 200);
    const r = try t.recall();
    try equal(4, r.chosen().len);
    t.key('2');
    try expect(r.way == .line);
    t.key('\r');
    const line = s.strips.items[Rig.track].line.items;
    try equal(2, line.len);
    try equal(3840, line[0].at);
    try equal(3840, line[0].long);
    try equal(7680, line[1].at);
    const comp = &line[1].leaf.slot.body.sound.comp;
    try equal(3, comp.count);
    for (comp.takes[0..3], 1..) |*x, i| try equal(i * bar, x.from);
    try same(t.r.noise[0 .. 4 * bar], comp.first().?.frames);
    try equal(1, try t.r.files());
    t.ui.command(s, .undo);
    try equal(0, s.strips.items[Rig.track].line.items.len);
}
test "without the song, a passage begins with its first sound and plays once" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    // Somebody plays by hand: silence, a tone, silence, another one.
    const ring = s.recorder.kept.items[0].ring;
    s.strips.items[Rig.track].module.state.tape.retro.withdraw(ring);
    defer s.strips.items[Rig.track].module.state.tape.retro.lend(ring);
    var ctx = @import("../rack/signal.zig").Context{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
    for (0..15_000) |k| {
        const at = k * 64;
        const on = at >= 96_000 and at < 192_000 or at >= 480_000 and at < 576_000;
        const in: [64]Pair = @splat(if (on) .{ 0.5, -0.4 } else .{ 0, 0 });
        ring.push(&ctx, &in, 0);
        ctx.performance += 64 * 0.04;
    }
    const r = try t.recall();
    try expect(!r.snap and r.bars.len == 0);
    try equal(2, r.passages.len);
    try equal(Retrace.Part{ .first = 480_000 - 240, .last = 576_000 }, r.part());
    // Bars and the timeline need the song.
    t.key('s');
    try expect(!r.snap and t.ui.status.len > 0);
    t.key('2');
    try expect(r.way == .clip);
    t.key(0xf702);
    try equal(96_000 - 240, r.part().first);
    t.key('\r');
    const c = &t.r.at(0).?.body.sound;
    try expect(!c.loop and c.warp == .off and c.steps == 32);
    try equal(96_240, c.comp.first().?.frames.len);
    try equal(Pair{ 0.5, -0.4 }, c.comp.first().?.frames[240]);
    try equal(Pair{ 0, 0 }, c.comp.first().?.frames[239]);
}
test "the mouse chooses a part, and moves the bars along" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    try t.play(6 * bar);
    const r = try t.recall();
    r.window = 0;
    const test_ = t.test_();
    const p = try test_.spot(.{ .retrace = .pick });
    t.ui.down(s, p[0], p[1], 1);
    try equal(3, r.bar);
    t.ui.move(s, p[0] + 160, p[1]);
    try equal(4, r.bar);
    t.ui.up(s, p[0] + 160, p[1]);
    try test_.click(.{ .retrace = .snap });
    try expect(!r.snap);
    test_.drag(p, .{ p[0] + 102, p[1] });
    try equal(bar, r.free.last - r.free.first);
    try equal(3 * bar, r.free.first);
    // Backwards, and beyond the edge.
    test_.drag(p, .{ -50, p[1] });
    try equal(Retrace.Part{ .first = 0, .last = 3 * bar }, r.free);
    // Beside it, the panel closes.
    t.ui.down(s, 2, 2, 1);
    try expect(t.ui.retrace == null);
}
test "the master goes to a new track that waits" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    s.strips.items[Rig.track].armed = false;
    // What looks ahead in it makes it come late.
    try t.play(2 * bar + 200);
    const tracks = s.strips.items.len;
    t.ui.master = true;
    const r = try t.recall();
    try expect(r.track == null and r.snap);
    t.key('2');
    try expect(r.way == .clip);
    var out: [2 * bar]Pair = undefined;
    @memcpy(&out, r.past.frames[r.part().first..r.part().last]);
    try expect(r.loudest > 0.05);
    t.key('\r');
    try equal(tracks + 1, s.strips.items.len);
    try expect(s.strip().launched == null and s.strip().sort() == .audio and !t.ui.master);
    try same(&out, s.opened().?.body.sound.comp.first().?.frames);
    t.ui.command(s, .undo);
    try equal(tracks, s.strips.items.len);
}
test "only tracks that listen keep something, and what they have stays for a while" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    const x = &s.strips.items[Rig.track];
    try equal(1, s.recorder.kept.items.len);
    try t.play(bar);
    // Not armed any more, it still has it.
    x.armed = false;
    try t.r.render(bar);
    _ = try t.recall();
    // Clear Buffer forgets it.
    t.key(8);
    try expect(t.ui.retrace == null);
    Ui.Recall.press(t.ui, s, .open);
    try expect(t.ui.retrace == null and t.ui.status.len > 0);
    // The other one is not armed. Its monitor does as well, once there is a source.
    t.ui.select(s, Rig.player);
    Ui.Recall.press(t.ui, s, .open);
    try expect(t.ui.retrace == null);
    try std.testing.expectEqualStrings("Choose what this track records: FROM, in its device view.", t.ui.status);
    s.strips.items[Rig.player].module.set(0, 1);
    try t.r.render(512);
    try equal(1, s.recorder.kept.items.len);
    // With its track, all of it goes.
    try s.removeStrip(Rig.track);
    try t.r.render(1024);
    try equal(0, s.recorder.kept.items.len);
    // A MIDI track has its notes, and a return has nothing.
    for (s.strips.items, 0..) |*y, i| if (y.sort() == .back) {
        t.ui.select(s, i);
        Ui.Recall.press(t.ui, s, .open);
        try expect(!Ui.Recall.on(t.ui));
        try std.testing.expectEqualStrings("Select the MIDI or audio track you played, or the master.", t.ui.status);
    };
}
test "without room, the track that has not listened for longest gives its memory away" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    // So long that only two fit beside the master.
    s.recorder.keeps = 190;
    while (s.recorder.kept.items.len > 0) {
        s.strips.items[Rig.track].armed = false;
        s.engine.rate = 48000;
        const y = s.recorder.kept.pop().?;
        y.module.state.tape.retro.withdraw(y.ring);
        y.ring.deinit();
        y.module.release();
    }
    var ids: [3]usize = undefined;
    for (&ids) |*i| {
        i.* = try s.addTrack(.audio);
        try Recorder.setSource(s, i.*, .{ .track = Rig.player });
    }
    for (ids[0..2]) |i| {
        s.strips.items[i].armed = true;
        Retrace.tend(s);
        s.strips.items[i].armed = false;
        for (0..3) |_| Retrace.tend(s);
    }
    try equal(2, s.recorder.kept.items.len);
    s.strips.items[ids[2]].armed = true;
    Retrace.tend(s);
    try equal(2, s.recorder.kept.items.len);
    for (s.recorder.kept.items) |x| try expect(x.module != s.strips.items[ids[0]].module);
    // Those that listen now lose nothing.
    s.strips.items[ids[1]].armed = true;
    Retrace.tend(s);
    s.strips.items[ids[0]].armed = true;
    for (0..3) |_| Retrace.tend(s);
    try equal(2, s.recorder.kept.items.len);
    for (s.recorder.kept.items) |x| try expect(x.module != s.strips.items[ids[0]].module);
}
test "hearing it leaves the song alone, and ends by itself" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    try t.play(2 * bar);
    s.engine.playing.store(false, .release);
    try t.r.render(4096);
    const r = try t.recall();
    r.window = 0;
    t.key(' ');
    try expect(r.heard != null and Ui.Retrace.tick(t.ui, s));
    var out: [512]Pair = undefined;
    var loud: f32 = 0;
    for (0..10) |_| {
        s.engine.render(&out);
        for (out) |x| loud = @max(loud, @reduce(.Max, @abs(x)));
    }
    try expect(loud > 0.1 and !s.engine.playing.load(.monotonic));
    try equal(r.part().first + 5120, r.sounding(s).?);
    t.ui.draw(s);
    // It goes along with the window, and stops with the panel.
    t.key(0xf702);
    try equal(r.part().first, r.sounding(s).?);
    for (0..bar / 512 + 1) |_| s.engine.render(&out);
    _ = Ui.Retrace.tick(t.ui, s);
    try expect(r.heard == null);
    t.key(' ');
    t.key(0x1b);
    s.engine.render(&out);
    s.engine.render(&out);
    for (out) |x| try equal(Pair{ 0, 0 }, x);
}
test "nothing is lost when the track or the song goes while the panel is open" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    try t.play(2 * bar);
    _ = try t.recall();
    try s.removeStrip(Rig.track);
    t.ui.draw(s);
    t.key('\r');
    try expect(t.ui.retrace != null and t.ui.status.len > 0);
    try equal(0, try t.r.files());
    t.key(0x1b);
    // Another song: the master starts anew.
    s.engine.playing.store(false, .release);
    try s.become(try Session.create(alloc, 48000));
    t.ui.reset(s);
    try t.r.render(2048);
    try equal(0, s.recorder.kept.items.len);
    t.ui.master = true;
    Ui.Recall.press(t.ui, s, .open);
    try expect(t.ui.retrace == null);
}
test "a full track, a running recording and a locked view are respected" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    try t.play(2 * bar);
    const x = &s.strips.items[Rig.track];
    for (0..Session.scenes) |i| if (x.clips[i] == null) try s.putClip(.{ .strip = Rig.track, .scene = i }, s.at(.{ .strip = Rig.player, .scene = 0 }).?);
    const r = try t.recall();
    t.key('\r');
    try expect(t.ui.retrace != null and t.ui.status.len > 0);
    try equal(0, try t.r.files());
    // The timeline still has room.
    t.key('2');
    t.ui.view_locked = true;
    const view = t.ui.view;
    try expect(r.way == .line);
    t.key('\r');
    try expect(t.ui.retrace == null and t.ui.view == view);
    try equal(1, x.line.items.len);
}
test "a change of tempo is in the clip" {
    var t = try Stage.init(20);
    defer t.deinit();
    const s = t.r.s;
    try t.play(bar);
    s.engine.tempo.store(90, .monotonic);
    try t.r.render(2 * 128_000 + 100);
    const r = try t.recall();
    try equal(3, r.bars.len);
    r.window = 1;
    try equal(9000, r.tempo(s));
    try equal(256_000, r.part().last - r.part().first);
    r.window = 2;
    // Three bars of two, two and two thirds and two and two thirds seconds.
    try equal(9818, r.tempo(s));
}
