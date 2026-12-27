const std = @import("std");
const Session = @import("session.zig");
const Recall = @import("recall.zig");
const Project = @import("project.zig");
const Track = @import("../rack/track.zig");
const sig = @import("../rack/signal.zig");
const Engine = @import("../rack/engine.zig");
const Test = @import("ui/tests.zig").Test;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
fn play(s: *Session, p: Engine.Played, frames: usize, block: usize) !void {
    try expect(s.engine.typed.push(p));
    var audio: [512]sig.Pair = undefined;
    var n: usize = 0;
    while (n < frames) : (n += block) {
        const part = audio[0..@min(frames - n, block)];
        s.engine.render(part);
        for (part) |frame| try expect(std.math.isFinite(frame[0]) and std.math.isFinite(frame[1]));
    }
}
fn phrase(s: *Session, block: usize) !void {
    s.engine.tempo.store(120, .release);
    try play(s, .{ .time = 0, .pitch = 61, .velocity = 87, .on = true }, 3000, block);
    try play(s, .{ .time = 0, .move = .{ .number = 129, .value = -0.5 } }, 500, block);
    try play(s, .{ .time = 0, .move = .{ .number = 128, .value = 0.5, .pitch = 61 } }, 500, block);
    try play(s, .{ .time = 0, .pitch = 61 }, 3000, block);
    try play(s, .{ .time = 0, .pitch = 65, .velocity = 70, .on = true }, 2400, block);
    try play(s, .{ .time = 0, .pitch = 65 }, 100, block);
}
test "recall MIDI preserves human timing and expression across all five buffer sizes" {
    for ([_]usize{ 32, 64, 128, 256, 512 }) |frames| {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        try phrase(s, frames);
        var r = Recall{};
        try r.read(s);
        try equal(2, r.count);
        try equal(2, r.moves);
        try equal(160, r.notes[0].length);
        try equal(280, r.notes[1].start);
        try equal(96, r.notes[1].length);
        try equal(87, r.notes[0].velocity);
        try equal(120, r.turns[0].at);
        try equal(-4096, r.turns[0].value);
        r.options.grid = 3;
        r.options.strength = 50;
        r.preview();
        try equal(260, r.notes[1].start);
        try equal(96, r.notes[1].length);
        try r.apply(s);
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const again = try Project.read(alloc, 48000, text);
        defer again.destroy();
        const clip = &again.slot().?.clip;
        try equal(2, clip.count);
        try equal(260, clip.played[1].start);
        const pressure = clip.curves.of(.of(0, 128, 61));
        const bend = clip.curves.of(.of(0, 129, null));
        try equal(0, Track.Curves.at(pressure, 0));
        try equal(4096, Track.Curves.at(pressure, 140));
        try equal(0, Track.Curves.at(bend, 119));
        try equal(-4096, Track.Curves.at(bend, 120));
        try expect(!clip.sequencer);
    }
}
test "recall MIDI ignores previews, generated notes and filtered channels" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var r = Recall{};
    const m = try s.load(0, .{ .kind = .memory_seq }, null);
    _ = m;
    s.engine.playing.store(true, .release);
    try play(s, .{ .time = 0, .pitch = 61, .velocity = 60, .on = true, .trial = true }, 8000, 64);
    try play(s, .{ .time = 0, .pitch = 61, .trial = true }, 16, 32);
    try play(s, .{ .time = 0, .pitch = 61, .velocity = 60, .on = true, .port = sig.cable }, 200, 128);
    try play(s, .{ .time = 0, .pitch = 61, .port = sig.cable }, 20, 128);
    s.strip().module.state.track.hears[0].store(0, .release);
    try play(s, .{ .time = 0, .pitch = 61, .velocity = 60, .on = true, .port = 0 }, 100, 64);
    try std.testing.expectError(error.NoPerformance, r.read(s));
    try play(s, .{ .time = 0, .pitch = 63, .velocity = 82, .on = true }, 4000, 64);
    try r.read(s);
    try expect(r.held);
    try equal(1, r.count);
    try expect(r.notes[0].start > 0);
    try expect(r.notes[0].length > 1);
}
test "recall MIDI preview freezes the input, cancellation leaves the project alone and Keep undoes once" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try phrase(s, 128);
    const initial = s.open;
    const id = s.at(initial).?.id();
    try t.click(.{ .recall = .open });
    try expect(t.ui.recall != null);
    try t.click(.{ .recall = .grid });
    try expect(t.ui.key(s, 0x1b, .{}));
    try equal(initial, s.open);
    try expect(t.ui.recall == null);
    try expect(t.ui.key(s, 'R', .{ .shift = true }));
    try t.click(.{ .recall = .grid });
    try play(s, .{ .time = 0, .pitch = 63, .velocity = 100, .on = true }, 800, 64);
    try expect(t.ui.key(s, '\r', .{}));
    try equal(2, s.slot().?.clip.count);
    const saved = s.open;
    try expect(initial.scene != saved.scene);
    try equal(id, s.at(initial).?.id());
    t.ui.command(s, .undo);
    try expect(s.at(saved) == null);
    t.ui.command(s, .redo);
    try equal(2, s.at(saved).?.body.notes.clip.count);
}
test "recall MIDI merge replace and duplicate preserve independent knob automation" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const old = s.open;
    const clip = &s.slot().?.clip;
    const w = clip.curves.place(.{ .id = s.strip().channel.id, .index = 0 }, false).?;
    _ = clip.curves.set(w, 0, 60, 3400);
    try phrase(s, 32);
    var r = Recall{};
    try r.read(s);
    r.options.mode = .merge;
    try r.apply(s);
    try expect(clip.sequencer);
    try equal(2, clip.count);
    r.options.mode = .duplicate;
    try r.apply(s);
    try equal(4, s.slot().?.clip.count);
    try equal(2, clip.count);
    try equal(3400, s.slot().?.clip.curves.of(w)[0].value);
    s.show(old);
    r.options.mode = .replace;
    try r.apply(s);
    try equal(2, clip.count);
    try expect(!clip.sequencer);
    try equal(3400, clip.curves.of(w)[0].value);
    // A full clip refuses a merge and leaves both the notes and curves intact.
    r.options.mode = .merge;
    while (clip.add(clip.played[0])) {}
    try std.testing.expectError(error.PassageFull, r.apply(s));
    try equal(ClipMax, clip.count);
    try equal(3400, clip.curves.of(w)[0].value);
}
const ClipMax = Track.Clip.max_played;
test "recall MIDI wraps and clears the bounded history without changing a saved clip" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const p = &s.strip().module.state.track.performance;
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .increment = 0.04, .position = 0, .jump = false, .playing = false, .frames = 32 };
    for (0..9000) |i| {
        ctx.performance = @floatFromInt(i * 20);
        p.note(&ctx, &.{ .frame = 0, .on = i % 2 == 0, .pitch = 40, .velocity = 100 }, 0);
    }
    var r = Recall{};
    try r.read(s);
    try expect(r.raw.wrapped);
    try expect(r.count > 0);
    try r.apply(s);
    p.forget();
    try std.testing.expectError(error.NoPerformance, r.read(s));
    try expect(s.slot().?.clip.count > 0);
}

test "recall MIDI timing clipboard transfers only measured offsets and honors selection, amount and undo" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    t.ui.tab = .clip;
    t.ui.low = true;
    t.ui.unroll(s, true);
    const clip = &s.slot().?.clip;
    clip.steps = 32;
    const source = Track.Clip.Played{ .lane = 0, .start = 260, .length = 96, .velocity = 65, .pitch = 48, .marked = true };
    try expect(clip.add(source));
    var later = source;
    later.start = Track.bar + 280;
    try expect(clip.add(later));
    try t.click(.{ .recall = .timing });
    try t.click(.{ .recall = .copy });
    try equal(30, t.ui.groove.?.offsets[1].?);
    try t.click(.{ .recall = .cancel });
    clip.played[0].marked = false;
    clip.played[1].marked = false;
    const target = Track.Clip.Played{ .lane = 0, .start = 240, .length = 135, .velocity = 98, .pitch = 72, .marked = true, .touch = .accent, .repeats = 2, .chance = 72, .offset = 25, .backwards = true };
    try expect(clip.add(target));
    var other = target;
    other.lane = 1;
    try expect(clip.add(other));
    var unmatched = target;
    unmatched.start = 530;
    try expect(clip.add(unmatched));
    t.ui.mark(s);
    try expect(t.ui.key(s, 'Q', .{ .shift = true }));
    try t.click(.{ .recall = .groove });
    try equal(2, t.ui.recall.?.count);
    try equal(270, t.ui.recall.?.notes[0].start);
    for (0..5) |_| try t.click(.{ .recall = .less });
    try equal(255, t.ui.recall.?.notes[0].start);
    try equal(target, clip.played[0]);
    try t.click(.{ .recall = .apply });
    var moved = target;
    moved.start = 255;
    try equal(other, clip.played[0]);
    try equal(moved, clip.played[1]);
    try equal(260, clip.played[2].start);
    try equal(unmatched, clip.played[3]);
    t.ui.command(s, .undo);
    try equal(240, s.slot().?.clip.played[0].start);
    t.ui.command(s, .redo);
    try equal(255, s.slot().?.clip.played[1].start);
}

test "recall MIDI timing duplicate preserves articulation and stale edits are rejected" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const clip = &s.slot().?.clip;
    try expect(clip.add(.{ .start = 250, .length = 112, .lane = 0, .pitch = 65, .velocity = 91, .touch = .tenuto }));
    var r = Recall{};
    try r.readClip(s);
    r.options = .{ .grid = 3, .swing = 50, .mode = .duplicate };
    r.preview();
    try equal(300, r.notes[0].start);
    clip.played[0].velocity = 95;
    try std.testing.expectError(error.ChangedTrack, r.apply(s));
    clip.played[0].velocity = 91;
    try r.apply(s);
    try equal(250, clip.played[0].start);
    const note = s.slot().?.clip.played[0];
    try equal(300, note.start);
    try equal(112, note.length);
    try equal(.tenuto, note.touch);
}

test "recall MIDI carries pedal and held notes across the window and preserves release" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .release);
    try play(s, .{ .time = 0, .move = .{ .number = 64, .value = 1 } }, 120, 64);
    try play(s, .{ .time = 0, .pitch = 64, .velocity = 85, .on = true }, 120000, 256);
    try play(s, .{ .time = 0, .pitch = 64 }, 2400, 256);
    try play(s, .{ .time = 0, .move = .{ .number = 64, .value = 0 } }, 100, 64);
    var r = Recall{};
    r.options.window = 0;
    try r.read(s);
    try equal(1, r.count);
    try equal(0, r.notes[0].start);
    try equal(Track.bar - 96, r.notes[0].length);
    try equal(2, r.moves);
    try equal(0, r.turns[0].at);
    try equal(8192, r.turns[0].value);
    try equal(0, r.turns[1].value);
    try equal(Track.bar - 1, r.turns[1].at);
}

test "recall MIDI audition plays a private copy, updates while heard and restores the previous launch" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const tr = s.strip().module.state.track;
    try phrase(s, 128);
    const last = s.last_clip;
    const spot = s.open;
    const id = tr.queued.load(.acquire);
    try t.click(.{ .recall = .open });
    try t.click(.{ .recall = .hear });
    try expect(s.engine.playing.load(.acquire));
    var audio: [128]sig.Pair = undefined;
    s.engine.render(&audio);
    try equal(2, tr.exchange.current().count);
    try equal(280, tr.exchange.current().played[1].start);
    for (0..3) |_| try t.click(.{ .recall = .grid });
    s.engine.render(&audio);
    try equal(240, tr.exchange.current().played[1].start);
    try equal(0, s.slot().?.clip.count);
    try t.click(.{ .recall = .cancel });
    s.engine.render(&audio);
    try expect(!s.engine.playing.load(.acquire));
    try equal(id, tr.queued.load(.acquire));
    try equal(last, s.last_clip);
    try equal(spot, s.open);
    s.launch(s.open);
    try t.click(.{ .recall = .open });
    try expect(t.ui.key(s, ' ', .{}));
    try expect(t.ui.key(s, ' ', .{}));
    try expect(s.engine.playing.load(.acquire));
    try equal(s.slot().?.clip.id, tr.queued.load(.acquire));
}

test "recall MIDI keeps the take through timeline edits, duplication, versions and an offline rendering copy" {
    var d: @import("versions_tests.zig").Desk = undefined;
    try d.init(try Session.create(alloc, 48000));
    defer d.deinit();
    const s = d.s;
    try phrase(s, 128);
    var r = Recall{};
    try r.read(s);
    try r.apply(s);
    const slot = s.open;
    const id = try Session.Timeline.add(s, slot.strip, 0, s.at(slot).?, null);
    try Session.Timeline.show(s, id);
    var edit = Recall{};
    try edit.readClip(s);
    edit.options.grid = 3;
    edit.preview();
    try edit.apply(s);
    try Session.Timeline.again(s, id);
    try equal(240, s.slot().?.clip.played[1].start);
    try equal(280, s.at(slot).?.body.notes.clip.played[1].start);
    try equal(4, s.slot().?.clip.curves.count);
    try s.history.mark(s);
    try d.v.keep(s, .from("Performance"));
    d.v.finish();
    const before = try Project.essence(alloc, s);
    s.engine.tempo.store(130, .release);
    try s.history.mark(s);
    try d.v.look(s, &d.v.entries()[0]);
    try d.v.restore(s);
    try equal(before, try Project.essence(alloc, s));
    const copy = try Project.fork(alloc, s, 48000);
    defer copy.destroy();
    const lane = copy.strips.items[slot.strip].line.items;
    try equal(2, lane.len);
    for (lane) |block| {
        const clip = &block.leaf.slot.body.notes.clip;
        try equal(240, clip.played[1].start);
        try equal(87, clip.played[0].velocity);
        try equal(4, clip.curves.count);
    }
    copy.show(slot);
    var empty = Recall{};
    try std.testing.expectError(error.NoPerformance, empty.read(copy));
    copy.launch(slot);
    var heard = false;
    for (0..100) |_| {
        var audio: [256]sig.Pair = undefined;
        copy.engine.render(&audio);
        for (audio) |p| {
            try expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
            if (@abs(p[0]) > 0.001) heard = true;
        }
    }
    try expect(heard);
}

test "mixed meter recall keeps a late attack in 12/8 and stopped playing in 7/8" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    try s.time.meters.set(0, 7);
    try s.time.meters.set(5760, 5);
    Session.Timeline.tell(s);
    const p = &s.strip().module.state.track.performance;
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .increment = 0.04, .position = 5310, .performance = 5310, .jump = false, .playing = true, .frames = 32, .meters = &s.time.meters };
    p.note(&ctx, &.{ .frame = 0, .on = true, .pitch = 60, .velocity = 90 }, 0);
    ctx.position += 120;
    ctx.performance += 120;
    p.note(&ctx, &.{ .frame = 0, .pitch = 60 }, 0);
    var r = Recall{};
    try r.read(s);
    try equal(5310, r.notes[0].start);
    try equal(5760, r.duration);
    try r.apply(s);
    try equal(7, s.slot().?.clip.meter);
    try equal(24, s.slot().?.clip.steps);
    p.forget();
    Session.Timeline.begin(s, 5760);
    ctx.playing = false;
    ctx.performance = 6000;
    p.note(&ctx, &.{ .frame = 0, .on = true, .pitch = 62, .velocity = 74 }, 0);
    ctx.performance += 330;
    p.note(&ctx, &.{ .frame = 0, .pitch = 62 }, 0);
    try r.read(s);
    try equal(0, r.notes[0].start);
    try equal(3360, r.duration);
    try r.apply(s);
    try equal(5, s.slot().?.clip.meter);
    try equal(14, s.slot().?.clip.steps);
}

test "MPE recall keeps independent unisons, expression edits and zone in a version 15 project" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.ports[0] = .from("Controller");
    const zone = Track.Mpe.Zone{ .mode = .upper, .members = 4, .range = 24 };
    s.strip().source.zone = zone;
    s.arm();
    try equal(0xf800, s.strip().module.state.track.hears[0].load(.monotonic));
    for ([_]u4{ 13, 14 }) |ch| try play(s, .{ .port = 0, .time = 0, .channel = ch, .velocity = 88, .pitch = 64, .on = true }, 400, 64);
    try play(s, .{ .port = 0, .time = 0, .channel = 13, .move = .{ .number = 129, .value = 0.5 } }, 400, 64);
    try play(s, .{ .port = 0, .time = 0, .channel = 14, .move = .{ .number = 74, .value = 0.8 } }, 400, 64);
    try play(s, .{ .port = 0, .time = 0, .channel = 13, .velocity = 48, .pitch = 64 }, 400, 64);
    try play(s, .{ .port = 0, .time = 0, .channel = 14, .velocity = 72, .pitch = 64 }, 400, 64);
    var r = Recall{};
    try r.read(s);
    try equal(2, r.count);
    try equal(0, r.moves);
    try equal(48, r.notes[0].expression.release);
    try equal(72, r.notes[1].expression.release);
    try equal(1, r.notes[0].expression.count);
    try equal(1, r.notes[1].expression.count);
    try equal(.pitch, r.notes[0].expression.points(&r.expression)[0].axis);
    try equal(.timbre, r.notes[1].expression.points(&r.expression)[0].axis);
    try r.apply(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, "\"symbiosis\":15") != null);
    const copy = try Project.read(alloc, 48000, text);
    defer copy.destroy();
    try equal(zone, copy.strip().source.zone);
    try std.testing.expectEqualDeep(r.notes[0].expression.read(&r.expression), copy.slot().?.clip.played[0].expression.read(&copy.slot().?.clip.gestures));
    try std.testing.expectEqualDeep(r.notes[1].expression.read(&r.expression), copy.slot().?.clip.played[1].expression.read(&copy.slot().?.clip.gestures));
}

test "an MPE recording keeps its notes when there is no more room for gestures" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const clip = &s.slot().?.clip;
    clip.steps = 1024;
    s.capture = true;
    const t = s.strip().module.state.track;
    for (0..300) |i| {
        var g = Track.Mpe.Gesture{ .member = .{ .id = @intCast(i + 1), .channel = 1 } };
        for (0..16) |k| g.put(.{ .axis = .pitch, .at = @intCast(k * 4000), .value = @intCast(i * 16 + k) });
        try expect(t.takes.push(.{ .note = .{ .clip = clip.id, .lane = 0, .pitch = 60, .velocity = 90, .start = @floatFromInt(i * 240), .end = @floatFromInt(i * 240 + 200), .expression = g } }));
    }
    @import("scribe.zig").settle(s);
    try equal(300, clip.count);
}

test "recall MIDI keeps the beat although something was played before the song began" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const p = &s.strip().module.state.track.performance;
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .increment = 0.04, .position = 0, .performance = 1000, .jump = false, .playing = false, .frames = 32, .meters = &s.time.meters };
    p.note(&ctx, &.{ .frame = 0, .on = true, .pitch = 40, .velocity = 90 }, 0);
    ctx.performance = 1100;
    p.note(&ctx, &.{ .frame = 0, .pitch = 40 }, 0);
    ctx.playing = true;
    // The song begins at 2310 of the performance. A key on each beat of the first two bars.
    for (0..8) |i| {
        ctx.position = @floatFromInt(i * 960);
        ctx.performance = ctx.position + 2310;
        p.note(&ctx, &.{ .frame = 0, .on = true, .pitch = 60, .velocity = 90 }, 0);
        ctx.position += 400;
        ctx.performance += 400;
        p.note(&ctx, &.{ .frame = 0, .pitch = 60 }, 0);
    }
    var r = Recall{};
    try r.read(s);
    for (r.notes[0..r.count]) |n| std.debug.print(" {d}", .{n.start});
    try equal(0, r.notes[1].start % 960);
}

test "an MPE note that is cut by the end of a clip keeps the time of its gesture" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const slot = s.at(s.open).?;
    const id = try Session.Timeline.add(s, 0, 0, slot, null);
    const b = Session.Timeline.at(s, Session.Timeline.find(s, id).?).*;
    _ = try Session.Timeline.add(s, 0, b.long, slot, null);
    const t = s.strip().module.state.track;
    var g = Track.Mpe.Gesture{ .member = .{ .id = 1, .channel = 1 } };
    // Half a bar into a note four times as long as the clip.
    g.put(.{ .axis = .pitch, .at = Track.Mpe.Gesture.fraction(1920, @floatFromInt(4 * b.long)), .value = 12000 });
    try expect(t.takes.push(.{ .note = .{ .clip = id, .home = 0, .lane = 0, .pitch = 60, .velocity = 90, .start = 0, .end = @floatFromInt(4 * b.long), .expression = g } }));
    @import("scribe.zig").settle(s);
    try Session.Timeline.show(s, id);
    const c = &s.slot().?.clip;
    try equal(1, c.count);
    const n = c.played[0];
    const p = n.expression.points(&c.gestures)[0];
    const tick = @as(f64, @floatFromInt(p.at)) / 65535 * @as(f64, @floatFromInt(n.length));
    try std.testing.expectApproxEqAbs(@as(f64, 1920), tick, 2);
}
