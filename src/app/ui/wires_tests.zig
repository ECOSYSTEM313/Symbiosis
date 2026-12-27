//! The page of the audio interface, and where the tracks go, with an interface that is
//! only here for tests.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Audio = @import("../audio.zig");
const Input = @import("../input.zig");
const Outlets = @import("../outlets.zig");
const Recorder = @import("../recorder.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const Engine = @import("../../rack/engine.zig");
const sig = @import("../../rack/signal.zig");
const Test = @import("tests.zig").Test;
const Groups = Session.Groups;
const Fake = Interface.Fake;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const Rig = struct {
    t: Test,
    x: *Interface,
    fn init() !Rig {
        Fake.reset();
        const t = try Test.init();
        errdefer t.deinit();
        const x = try alloc.create(Interface);
        errdefer alloc.destroy(x);
        x.* = .{ .audio = try Audio.create(alloc, 48000), .system = Fake.system };
        x.audio.feed(&t.s.engine, null);
        _ = x.look();
        t.ui.interface = x;
        t.ui.low = true;
        try t.click(.{ .tab = .audio });
        return .{ .t = t, .x = x };
    }
    fn deinit(r: *const Rig) void {
        r.t.ui.interface = null;
        r.x.close();
        // It takes its outputs away from the rack.
        r.x.audio.destroy(alloc);
        r.t.deinit();
        alloc.destroy(r.x);
    }
    fn click(r: *const Rig, what: Ui.Wires.Press) !void {
        try r.t.click(.{ .wire = what });
    }
    fn send(r: *const Rig, strip: usize, pair: ?u8) !void {
        try r.click(.{ .out = .{ .strip = strip, .pair = pair } });
        r.t.ui.draw(r.t.s);
    }
    fn goes(r: *const Rig, strip: usize, want: Outlets.Goal) !void {
        try equal(want, Outlets.goal(r.t.s, strip));
    }
};
fn outlets(s: *const Session) usize {
    var n: usize = 0;
    for (s.patch.modules.items) |m| n += @intFromBool(m.kind == .outward);
    return n;
}
/// The loudest of the master and of a pair of the device for a second.
fn loud(s: *Session, pair: usize) [2]f32 {
    var buf: [480]Pair = undefined;
    var most: [2]f32 = @splat(0);
    for (0..150) |k| {
        s.engine.render(&buf);
        s.engine.collect();
        if (k < 50) continue;
        for (buf) |x| most[0] = @max(most[0], @reduce(.Max, @abs(x)));
        if (s.engine.sides.?.of(@intCast(pair))) |all| for (all) |x| {
            most[1] = @max(most[1], @reduce(.Max, @abs(x)));
        };
    }
    return most;
}

test "a click sends a track to a pair of outputs, and the next one back to the master" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    r.x.choose(.out, 2);
    try equal(11, r.x.pairs());
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    try r.goes(0, .inside);
    const before = loud(s, 1);
    try expect(before[0] > 0.01 and before[1] == 0);
    try r.send(0, 1);
    try r.goes(0, .{ .pair = 1 });
    const after = loud(s, 1);
    try expect(after[0] == 0 and after[1] > 0.01);
    try s.history.mark(s);
    // Another pair is the same module with another setting.
    const count = s.patch.modules.items.len;
    try r.send(0, 3);
    try equal(count, s.patch.modules.items.len);
    try expect(loud(s, 1)[1] == 0 and loud(s, 3)[1] > 0.01);
    // The project knows it, and undo.
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try equal(Outlets.Goal{ .pair = 3 }, Outlets.goal(again, 0));
    try s.history.mark(s);
    _ = try s.history.undo(s);
    try r.goes(0, .{ .pair = 1 });
    _ = try s.history.undo(s);
    try r.goes(0, .inside);
    _ = try s.history.redo(s);
    try r.goes(0, .{ .pair = 1 });
    // The mixer says it, and leads here.
    t.ui.tab = .devices;
    try r.click(.show);
    try expect(t.ui.tab == .audio);
    // The pair that is on goes off.
    try r.send(0, 1);
    try r.goes(0, .inside);
    try equal(0, outlets(s));
    try expect(loud(s, 1)[0] > 0.01);
    try r.t.gone(.{ .wire = .show });
}
test "tracks of a group that goes to outputs take over its way when it is gone" {
    const r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    r.x.choose(.out, 2);
    const a = try s.addTrack(.midi);
    const b = try s.addTrack(.midi);
    const g = try Groups.gather(s, Session.bit(a) | Session.bit(b));
    try r.send(g, 2);
    try r.goes(g, .{ .pair = 2 });
    try r.goes(g + 1, .inside);
    try equal(1, outlets(s));
    // One of them has a way of its own, and leads back into the group.
    try r.send(g + 1, 5);
    try r.goes(g + 1, .{ .pair = 5 });
    try r.send(g + 1, null);
    try r.goes(g + 1, .inside);
    try expect(s.leads(g + 1) == Session.bit(g));
    try Groups.dissolve(s, g);
    try r.goes(g, .{ .pair = 2 });
    try r.goes(g + 1, .{ .pair = 2 });
    try equal(2, outlets(s));
    // Each has one of its own.
    try s.removeStrip(g);
    try r.goes(g, .{ .pair = 2 });
    try equal(1, outlets(s));
    try r.send(g, null);
    try equal(0, outlets(s));
}
test "an outlet that others use as well stays when a track leaves it" {
    const r = try Rig.init();
    defer r.deinit();
    const s = r.t.s;
    r.x.choose(.out, 2);
    const a = try s.addTrack(.midi);
    try r.send(0, 1);
    const m = for (s.patch.modules.items) |m| {
        if (m.kind == .outward) break m;
    } else unreachable;
    try s.connect(.{ .from = s.strips.items[a].channel.id, .output = 0, .to = m.id, .input = 0 });
    try r.goes(a, .several);
    try r.send(0, 4);
    try equal(1, m.get(0));
    try r.goes(0, .{ .pair = 4 });
    try r.goes(a, .several);
    try r.send(a, 0);
    try r.goes(a, .{ .pair = 0 });
}
test "what records shows its channels, one or two of them" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    s.inputs = 64;
    const i = try s.addTrack(.audio);
    try Recorder.setSource(s, i, .none);
    try r.click(.{ .side = .in });
    try t.gone(.{ .wire = .{ .in = .{ .strip = 0, .channel = 0 } } });
    const press = struct {
        fn f(q: *const Rig, strip: usize, channel: u8, want: []const u8) !void {
            try q.click(.{ .in = .{ .strip = strip, .channel = channel } });
            var buf: [@import("../../rack/label.zig").room + 8]u8 = undefined;
            try same(want, Recorder.sourceName(q.t.s, strip, &buf));
        }
    }.f;
    try press(&r, i, 0, "Input 1");
    try press(&r, i, 1, "Input 1/2");
    try press(&r, i, 0, "Input 2");
    try press(&r, i, 7, "Input 8");
    try press(&r, i, 6, "Input 7/8");
    try press(&r, i, 7, "Input 7");
    try r.click(.{ .in = .{ .strip = i, .channel = 6 } });
    try equal(Recorder.Source.none, Recorder.source(s, i));
    // The last ones are further to the right.
    try t.gone(.{ .wire = .{ .in = .{ .strip = i, .channel = 63 } } });
    const spot = try t.spot(.{ .wire = .{ .in = .{ .strip = i, .channel = 7 } } });
    t.ui.wheel(s, spot[0], spot[1], 5000, 0);
    try press(&r, i, 63, "Input 64");
    // The interface has fewer now. What is missing stays in sight, and can go.
    s.inputs = 2;
    t.ui.draw(s);
    try t.gone(.{ .wire = .{ .in = .{ .strip = i, .channel = 62 } } });
    try r.click(.{ .in = .{ .strip = i, .channel = 63 } });
    try equal(Recorder.Source.none, Recorder.source(s, i));
}
test "the choices of the interface answer, and it says when one is missing" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    try r.click(.{ .device = .{ .side = .out, .by = -1 } });
    try equal(3, Fake.running);
    try r.click(.{ .main = 1 });
    try equal(1, r.x.audio.main.load(.monotonic));
    try r.click(.{ .cue = 1 });
    try equal(0, s.engine.cue.load(.monotonic));
    try r.click(.{ .cue = -1 });
    try equal(Engine.no_cue, s.engine.cue.load(.monotonic));
    try r.click(.{ .frames = 1 });
    try equal(32, r.x.wish.frames);
    Fake.count = 2;
    var changed = false;
    for (0..100) |_| {
        _ = r.x.audio.calls.fetchAdd(1, .monotonic);
        changed = t.ui.tick(s) or changed;
    }
    try expect(changed);
    try same("Desk is not there. Speakers plays until it is back.", t.ui.status);
    r.x.audio.drops.store(3, .monotonic);
    _ = t.ui.tick(s);
    try r.click(.calm);
    try equal(0, r.x.audio.drops.load(.monotonic));
}
test "a song takes on the rate of the interface, with its sounds, and plays on as before" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    const i = try s.addTrack(.audio);
    const frames = try alloc.alloc(Pair, 48000);
    for (frames, 0..) |*y, k| y.* = sig.both(0.2 * @sin(@as(f32, @floatFromInt(k)) * 0.05));
    try s.addSound(.{ .strip = i, .scene = 0 }, try .init(alloc, "/nowhere/wave.wav", 48000, frames));
    try r.send(i, 0);
    const sound = s.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.takes[0].sound.?;
    const held = sound.refs;
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    try expect(loud(s, 0)[1] > 0.1);
    try t.gone(.{ .wire = .pace });
    try r.click(.{ .rate = -1 });
    for (0..100) |_| {
        _ = r.x.audio.calls.fetchAdd(1, .monotonic);
        _ = t.ui.tick(s);
    }
    try equal(96000, r.x.now.?.rate);
    try equal(48000, s.engine.rate);
    try r.click(.pace);
    try expect(t.ui.wants.? == .pace);
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    try r.x.pace(s);
    t.ui.renew(s);
    try expect(s.engine.rate == 96000 and r.x.audio.rate == 96000 and Fake.running == 1);
    for (0..4) |_| {
        var buf: [480]Pair = undefined;
        s.engine.render(&buf);
        s.engine.collect();
    }
    try equal(sound, s.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.takes[0].sound.?);
    try equal(held, sound.refs);
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try same(before, after);
    try t.gone(.{ .wire = .pace });
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    try expect(loud(s, 0)[1] > 0.1);
}

test "mix desk stores, blends, previews, undoes and reloads native scenes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.screen.resize(1000, 640);
    try t.click(.{ .tab = .mix });
    const channel = s.strip().channel;
    const effect = try s.load(0, .{ .kind = .echo }, null);
    const before = effect.get(0);
    channel.set(0, 25);
    try t.click(.{ .mix = .{ .store = 0 } });
    channel.set(0, 100);
    channel.set(Module.Strip.polarity, 1);
    s.out.set(1, -60);
    effect.set(0, before + 1);
    try t.click(.{ .mix = .{ .store = 1 } });
    const p = try t.spot(.{ .mix = .{ .slide = .morph } });
    t.drag(p, .{ p[0] + 90, p[1] });
    try equal(50, channel.nearest(0));
    try equal(100, channel.get(0));
    try equal(-30, s.out.nearest(1));
    try equal(1, channel.nearest(Module.Strip.polarity));
    try t.click(.{ .mix = .cancel });
    try equal(100, channel.nearest(0));
    try t.click(.{ .mix = .{ .recall = 0 } });
    try equal(before, effect.nearest(0));
    try t.click(.{ .mix = .keep });
    try equal(25, channel.get(0));
    try expect(try s.history.undo(s));
    try equal(100, channel.get(0));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    try Session.Mix.audition(other, 0, 0, 0);
    try equal(25, other.strip().channel.nearest(0));
    try equal(100, other.strip().channel.get(0));
    try expect(try s.history.undo(s));
    try expect(s.mix.scenes[1].items.len == 0);
    try expect(try s.history.redo(s));
    try expect(s.mix.scenes[1].items.len > 0);
}
test "mix desk distinct headphone mixes survive a closed fader and never replace the master" {
    const r = try Rig.init();
    defer r.deinit();
    const t = r.t;
    const s = t.s;
    r.x.choose(.out, 2);
    try t.click(.{ .tab = .mix });
    try t.click(.{ .mix = .{ .meter = false } });
    for (0..2) |k| {
        try t.click(.{ .mix = .{ .pair = k } });
        try equal(k + 1, s.engine.room.pairs[k].load(.monotonic));
    }
    const hold = try t.spot(.{ .mix = .talk });
    t.ui.down(s, hold[0], hold[1], 1);
    try expect(s.listens());
    t.ui.up(s, hold[0], hold[1]);
    try expect(!s.listens());
    const channel = s.strip().channel;
    channel.set(0, 0);
    channel.set(Module.Strip.cue, 100);
    channel.set(Module.Strip.cue + 1, 50);
    s.launchScene(0);
    s.engine.playing.store(true, .release);
    const peaks = loud(s, 1);
    try expect(peaks[0] == 0 and peaks[1] > 0.01);
    const sides = s.engine.sides.?;
    for (sides.of(1).?, sides.of(2).?) |a, b| try equal(a[1] * 0.5, b[1]);
}

test "mix desk auditions a peak-limited master adjustment against a measured reference" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .tab = .mix });
    t.ui.mix.reading = .{ .integrated = -12, .peak = -2 };
    try t.click(.{ .mix = .reference });
    try equal(-12, t.ui.mix.reference.?.integrated);
    t.ui.mix.reading = .{ .integrated = -20, .peak = -3 };
    try t.click(.{ .mix = .suggest });
    const i = Module.Strip.output_trim;
    try equal(20, s.out.nearest(i));
    try equal(0, s.out.get(i));
    try t.click(.{ .mix = .cancel });
    try equal(0, s.out.nearest(i));
    try t.click(.{ .mix = .reference });
    try expect(t.ui.mix.reference == null);
    s.out.set(i, 110);
    t.ui.mix.reading = .{ .integrated = -20, .peak = -9 };
    try t.click(.{ .mix = .suggest });
    try t.click(.{ .mix = .keep });
    try equal(120, s.out.get(i));
}

test "mix desk solo-safe opens its group and a group mute preview never changes the saved cut" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const a = try s.addTrack(.midi);
    const b = try s.addTrack(.midi);
    const g = try Groups.gather(s, Session.bit(a) | Session.bit(b));
    const bus = s.strips.items[g].channel;
    const member = s.strips.items[g + 1].channel;
    s.strips.items[0].channel.set(3, 1);
    s.balance();
    try equal(1, member.nearest(4));
    member.set(Module.Strip.safe, 1);
    s.balance();
    try equal(0, member.nearest(4));
    try equal(0, bus.nearest(4));
    Session.Mix.begin(s);
    Session.Hands.pick(s, .{ .id = bus.id, .index = 2 }, 1);
    s.balance();
    try equal(1, member.nearest(4));
    try equal(0, member.get(4));
    Session.Mix.finish(s, false);
    try equal(0, member.nearest(4));
}

test "mix desk audio clip polarity and envelopes survive undo and file reload" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const spot = Session.Spot{ .strip = try s.addTrack(.audio), .scene = 0 };
    const frames = try alloc.alloc(Pair, 4800);
    @memset(frames, sig.both(0.2));
    try s.addSound(spot, try .init(alloc, "/nowhere/wave.wav", 48000, frames));
    try s.history.mark(s);
    const c = &s.at(spot).?.body.sound;
    c.inverted = true;
    c.fade_in = 150;
    c.fade_out = 350;
    c.shape = .power;
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try equal(0, s.at(spot).?.body.sound.fade_in);
    try expect(try s.history.redo(s));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    const saved = &other.at(spot).?.body.sound;
    try expect(saved.inverted and saved.shape == .power);
    try equal(150, saved.fade_in);
    try equal(350, saved.fade_out);
}

test "mix desk adds a missing return and keeps scene addresses when renewing an effect" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .tab = .mix });
    const channel = s.strip().channel;
    const send = Ui.Action{ .knob = .{ .id = channel.id, .index = Module.first_send } };
    try t.gone(send);
    try t.click(.{ .add_track = .back });
    s.pick(0);
    try t.click(.{ .tab = .mix });
    _ = try t.spot(send);
    const effect = try s.load(0, .{ .kind = .echo }, null);
    const value = effect.get(0);
    try Session.Mix.capture(s, 0);
    effect.set(0, value + 1);
    try Session.Mix.audition(s, 0, 0, 0);
    const fresh = try s.renew(effect.id);
    try equal(value, fresh.nearest(0));
    Session.Mix.finish(s, false);
    try equal(value + 1, fresh.nearest(0));
    try Session.Mix.audition(s, 0, 0, 0);
    try equal(value, fresh.nearest(0));
    Session.Mix.finish(s, false);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    try equal(s.mix.scenes[0].items.len, other.mix.scenes[0].items.len);
}

test "performance counters distinguish late callbacks from driver dropouts and rejected MIDI" {
    const r = try Rig.init();
    defer r.deinit();
    const a = r.x.audio;
    const e = &r.t.s.engine;
    a.account(0, 500);
    a.account(48, 1000000);
    try equal(0, a.overruns.load(.monotonic));
    a.account(48, 1001000);
    a.account(96, 250000);
    try equal(1001, a.worst_us.load(.monotonic));
    try equal(1, a.overruns.load(.monotonic));
    try equal(0, a.drops.load(.monotonic));
    var data = [_]f32{ 0, 1, -0.25, std.math.inf(f32), std.math.nan(f32), @bitCast(@as(u32, 1)) };
    a.guard(&data);
    try std.testing.expectEqualSlices(f32, &.{ 0, 1, -0.25, 0, 0, 0 }, &data);
    try equal(2, a.invalid.load(.monotonic));
    try equal(1, a.subnormal.load(.monotonic));
    while (e.typed.push(.{ .time = 0 })) {}
    while (e.inbox.push(.{ .time = 0 })) {}
    try equal(2, e.midiDrops());
    _ = r.t.ui.tick(r.t.s);
    try r.click(.calm);
    try equal(0, e.midiDrops());
    try equal(0, a.worst_us.load(.monotonic));
    try equal(0, a.invalid.load(.monotonic));
    try equal(0, a.overruns.load(.monotonic));
}

test "a click gives plug-ins a process of their own, and that is remembered" {
    const Plugin = Module.Plugin;
    const r = try Rig.init();
    defer r.deinit();
    const before = .{ Plugin.Live.setup, Plugin.Worker.setup };
    defer Plugin.Live.setup, Plugin.Worker.setup = before;
    Plugin.Live.setup, Plugin.Worker.setup = .{ null, null };
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const io = std.testing.io;
    const file = try std.fs.path.join(arena.allocator(), &.{ try tmp.dir.realPathFileAlloc(io, ".", arena.allocator()), "audio.json" });
    // Where the program does not know itself, there is no button.
    try r.t.gone(.{ .wire = .part });
    r.x.remember(io, alloc, file);
    r.x.exe = "/nowhere/Symbiosis";
    r.t.ui.draw(r.t.s);
    try r.click(.part);
    try same("/nowhere/Symbiosis", Plugin.Live.setup.?.exe);
    try expect(Plugin.Worker.setup != null and r.t.ui.status.len > 0);
    var next = Interface{ .audio = r.x.audio, .system = Fake.system };
    next.remember(io, alloc, file);
    try expect(next.wish.apart);
    try r.click(.part);
    try expect(Plugin.Live.setup == null and Plugin.Worker.setup == null);
    next.remember(io, alloc, file);
    try expect(!next.wish.apart);
}
