//! What is recorded straight onto the timeline: which clips the notes go into, where
//! sounds lie, and that all of it is one step.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Project = @import("project.zig");
const other = @import("recorder_tests.zig");
const lines = @import("timeline_tests.zig");
const Rig = other.Rig;
const Timeline = Session.Timeline;
const Trail = Session.Trail;
const Curves = Track.Curves;
const Tape = Module.Tape;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const failure = std.testing.expectError;
const lies = lines.lies;
const whole = lines.whole;
const blocks = lines.blocks;
const bar = Timeline.bar;
/// Frames of a tick and of a bar, at 120 beats a minute.
const per = 25;
const long = per * bar;
const keys = 0;
const pads = 1;
const player = Rig.player;
const mike = Rig.track;

/// The timeline is in front, with this track open. Nothing lies on it.
fn desk(strip: usize) !Rig {
    var r = try Rig.init();
    errdefer r.deinit();
    const s = r.s;
    s.snap = false;
    s.ports[0] = .from("Keys");
    s.ports[1] = .from("Pads");
    s.strips.items[mike].armed = false;
    Timeline.choose(s, strip);
    try s.history.mark(s);
    return r;
}
/// Somebody plays a key of the open track, or of the other device.
fn key(s: *Session, port: u8, on: bool, pitch: u7) void {
    _ = s.engine.inbox.push(.{ .time = now(s), .port = port, .on = on, .pitch = pitch, .velocity = 100 });
}
fn wheel(s: *Session, value: f32) void {
    _ = s.engine.inbox.push(.{ .time = now(s), .port = 0, .move = .{ .number = 1, .value = value } });
}
/// The next buffer begins here, if anybody has a clock.
fn now(s: *const Session) u64 {
    return if (s.engine.time) |t| t.now else 0;
}
/// Plays one key after the other: the pitch, and the ticks where it goes down and up,
/// counted from where the song began. Then the song goes on up to a tick.
fn play(r: *Rig, from: *i64, notes: []const struct { u7, i64, i64 }, to: i64) !void {
    const each = @divExact(3000, @as(usize, @intFromFloat(r.s.engine.tempo.load(.monotonic))));
    while (true) {
        var next = to;
        for (notes) |x| for ([_]i64{ x[1], x[2] }) |at| if (at >= from.*) {
            next = @min(next, at);
        };
        try r.render(@as(usize, @intCast(next - from.*)) * each);
        from.* = next;
        for (notes) |x| if (x[2] == next) key(r.s, 0, false, x[0]);
        for (notes) |x| if (x[1] == next) key(r.s, 0, true, x[0]);
        if (next == to) return;
        try r.render(each);
        from.* += 1;
    }
}
/// REC once more, and then everything is where it belongs.
fn end(r: *Rig) !void {
    const s = r.s;
    if (s.trail.state == .on) try s.record();
    for (0..200) |_| {
        if (!s.trail.on()) break;
        try r.render(512);
    }
    try expect(!s.trail.on() and !s.capture and !s.recording());
    try equal(0, s.recorder.reels.items.len);
    try whole(s);
}
/// The notes that a block plays: pitch, the tick of the timeline, and for how long.
fn plays(s: *const Session, strip: usize, index: usize, want: []const [3]i64) !void {
    const b = &blocks(s, strip)[index];
    const c = &b.leaf.slot.body.notes.clip;
    errdefer for (c.notes()) |*n| std.debug.print("{d} at {d} for {d}\n", .{ n.pitch, b.origin() + n.start, n.length });
    try equal(want.len, c.count);
    for (want, c.notes()) |w, *n| {
        try equal(w[0], n.pitch);
        try expect(@abs(w[1] - (b.origin() + n.start)) <= 1);
        try expect(@abs(w[2] - n.length) <= 2);
    }
}
/// Undo takes back all of it at once, and Redo brings it back. Before, the tracks had so
/// many clips there.
fn once(s: *Session, before: [4]usize) !void {
    var after: [4]usize = undefined;
    for (s.strips.items[0..4], &after) |*x, *n| n.* = x.line.items.len;
    try expect(!std.meta.eql(after, before));
    try expect(try s.history.undo(s));
    try whole(s);
    for (s.strips.items[0..4], before) |*x, n| try equal(n, x.line.items.len);
    try expect(try s.history.redo(s));
    try whole(s);
    for (s.strips.items[0..4], after) |*x, n| try equal(n, x.line.items.len);
}

test "notes that are played over nothing get a clip, which grows with the song" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    try s.record();
    try expect(s.trail.state == .on and s.engine.playing.load(.monotonic) and s.follows(keys) and s.recording());
    // Nobody has played anything yet.
    var at: i64 = 0;
    try play(&r, &at, &.{}, bar + 960);
    try lies(s, keys, &.{});
    // It is there as soon as a key goes down, and begins with the bar.
    key(s, 0, true, 60);
    try r.render(1000);
    at += 40;
    try lies(s, keys, &.{.{ bar, 2 * bar, 0 }});
    try expect(s.trail.grows(blocks(s, keys)[0].id) and s.time.open == blocks(s, keys)[0].id);
    try play(&r, &at, &.{ .{ 60, 0, bar + 1200 }, .{ 62, 3 * bar + 100, 3 * bar + 500 } }, 3 * bar + 2000);
    // It is always a bar ahead of the song, and has what was played so far.
    try lies(s, keys, &.{.{ bar, 4 * bar, 0 }});
    try plays(s, keys, 0, &.{ .{ 60, bar + 960, 240 }, .{ 62, 3 * bar + 100, 400 } });
    // Nothing of that is a step by itself.
    try play(&r, &at, &.{}, 6 * bar);
    try end(&r);
    // The song goes on, and the clip ends with the bar of its last note.
    try expect(s.engine.playing.load(.monotonic));
    try lies(s, keys, &.{.{ bar, 3 * bar, 0 }});
    try once(s, @splat(0));
    // A file has it as well.
    const said = try Project.write(alloc, s);
    defer alloc.free(said);
    const again = try Project.read(alloc, 48000, said);
    defer again.destroy();
    try lies(again, keys, &.{.{ bar, 3 * bar, 0 }});
    try plays(again, keys, 0, &.{ .{ 60, bar + 960, 240 }, .{ 62, 3 * bar + 100, 400 } });
}
test "what is played goes into the clip that lies there, however it came to that" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    // Three copies of a clip, the second one without its first beat, and after them one bar of nothing.
    const c = try s.blankSlot(keys);
    defer s.discard(c);
    c.body.notes.clip.steps = 32;
    for ([_]i64{ 0, 2 * bar, 6 * bar }) |tick| _ = try Timeline.add(s, keys, tick, c, 2 * bar);
    try Timeline.trim(s, blocks(s, keys)[1].id, 2 * bar + 960, 5 * bar);
    try s.history.mark(s);
    const leaf = blocks(s, keys)[2].leaf;
    // For two bars the third one plays what the second one does.
    try s.record();
    var at: i64 = 0;
    try play(&r, &at, &.{
        .{ 60, 500, 700 },
        // Over its end, in the gap before the second one, a little before that, and in
        // its second round.
        .{ 61, 2 * bar - 400, 2 * bar + 100 },
        .{ 62, 2 * bar + 300, 2 * bar + 1500 },
        .{ 63, 2 * bar + 930, 2 * bar + 1500 },
        .{ 64, 4 * bar + 200, 4 * bar + 300 },
        // Between the clips, over the whole of it.
        .{ 65, 5 * bar + 100, 6 * bar + 400 },
        // Only a short one, so this is where it belongs.
        .{ 66, 6 * bar - 30, 6 * bar - 10 },
    }, 7 * bar);
    try end(&r);
    try lies(s, keys, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, 960, 0 }, .{ 2 * bar + 960, 3 * bar - 960, 960 }, .{ 5 * bar, bar, 0 }, .{ 6 * bar, 2 * bar, 0 } });
    try plays(s, keys, 0, &.{ .{ 60, 500, 200 }, .{ 61, 2 * bar - 400, 400 } });
    try plays(s, keys, 1, &.{.{ 62, 2 * bar + 300, 660 }});
    try plays(s, keys, 2, &.{ .{ 64, 2 * bar + 200, 100 }, .{ 63, 2 * bar + 960, 570 } });
    try plays(s, keys, 3, &.{ .{ 65, 5 * bar + 100, bar - 100 }, .{ 66, 6 * bar - 30, 30 } });
    // The last one shared everything with the others, and is as it was.
    try expect(blocks(s, keys)[4].leaf == leaf);
    try once(s, .{ 3, 0, 0, 0 });
}

/// Whether a track sounds a note right now.
fn sounds(s: *const Session, strip: usize, pitch: u7) bool {
    const t = s.strips.items[strip].module.state.track;
    return for (&t.sounding) |*lane| {
        if (lane[pitch] > 0) break true;
    } else false;
}
test "in the loop all notes go into one clip, and are heard the next time around" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    Timeline.repeat(s, 2 * bar, 4 * bar);
    Timeline.toggleLoop(s);
    Timeline.begin(s, bar);
    try s.history.mark(s);
    try s.record();
    var at: i64 = bar;
    const notes = [_]struct { u7, i64, i64 }{
        .{ 60, 2 * bar + 500, 2 * bar + 700 },
        // A little before its end, so the beginning is meant.
        .{ 61, 4 * bar - 40, 4 * bar + 300 },
        // The second time around, once in the middle and once over the end.
        .{ 62, 4 * bar + 1000, 4 * bar + 1200 },
        .{ 63, 6 * bar - 500, 6 * bar + 500 },
    };
    try play(&r, &at, &notes, 2 * bar + 1000);
    try lies(s, keys, &.{.{ 2 * bar, 2 * bar, 0 }});
    try expect(!s.trail.grows(blocks(s, keys)[0].id));
    try play(&r, &at, &notes, 4 * bar + 450);
    try expect(!sounds(s, keys, 60));
    try play(&r, &at, &notes, 4 * bar + 600);
    try expect(sounds(s, keys, 60));
    try play(&r, &at, &notes, 6 * bar + 200);
    // The one that was meant for the beginning comes in time.
    try expect(sounds(s, keys, 61) and sounds(s, keys, 63));
    try play(&r, &at, &notes, 6 * bar + 1000);
    try end(&r);
    try lies(s, keys, &.{.{ 2 * bar, 2 * bar, 0 }});
    try plays(s, keys, 0, &.{ .{ 61, 2 * bar, 340 }, .{ 60, 2 * bar + 500, 200 }, .{ 62, 2 * bar + 1000, 200 }, .{ 63, 4 * bar - 500, 500 } });
    try once(s, @splat(0));
}
test "with PUNCH only what is played there counts, and REC ends by itself behind it" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    Timeline.repeat(s, bar, 2 * bar);
    Timeline.togglePunch(s);
    try s.history.mark(s);
    try s.record();
    var at: i64 = 0;
    const notes = [_]struct { u7, i64, i64 }{ .{ 60, 500, 700 }, .{ 61, bar - 30, bar + 200 }, .{ 62, 2 * bar - 300, 2 * bar + 300 }, .{ 63, 2 * bar + 500, 2 * bar + 700 } };
    try play(&r, &at, &notes, 2 * bar - 100);
    try expect(s.trail.state == .on);
    try play(&r, &at, &notes, 3 * bar);
    try expect(!s.trail.on() and !s.recording() and s.engine.playing.load(.monotonic));
    try end(&r);
    try lies(s, keys, &.{.{ bar, bar, 0 }});
    try plays(s, keys, 0, &.{ .{ 61, bar, 200 }, .{ 62, 2 * bar - 300, 300 } });
    try once(s, @splat(0));
    // The song is behind it, so nothing would ever come of that.
    try failure(error.PunchIsOver, s.record());
    try expect(!s.trail.on() and !s.capture);
    // It comes back there if it goes round.
    Timeline.go(s, bar);
    Timeline.toggleLoop(s);
    try s.record();
    try expect(s.trail.state == .on);
    try r.render(2 * long);
    try end(&r);
}
test "with SNAP notes lie on the grid, and nobody hears them twice" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    s.snap = true;
    const c = try s.blankSlot(keys);
    defer s.discard(c);
    c.body.notes.clip.steps = 16;
    _ = try Timeline.add(s, keys, 2 * bar, c, bar);
    try s.history.mark(s);
    try s.record();
    var at: i64 = 0;
    // A short one that comes too early is over before the place where it belongs.
    const notes = [_]struct { u7, i64, i64 }{ .{ 60, 240 * 6 - 100, 240 * 6 - 50 }, .{ 61, 240 * 9 + 100, 240 * 9 + 500 }, .{ 62, 2 * bar - 110, 2 * bar + 400 }, .{ 63, 2 * bar + 110, 2 * bar + 200 } };
    try play(&r, &at, &notes, 240 * 6 - 10);
    try expect(!sounds(s, keys, 60));
    try play(&r, &at, &notes, 240 * 6 + 20);
    // It waits until the song is behind that.
    try expect(!sounds(s, keys, 60));
    try play(&r, &at, &notes, 3 * bar);
    try end(&r);
    try lies(s, keys, &.{ .{ 0, bar, 0 }, .{ 2 * bar, bar, 0 } });
    try plays(s, keys, 0, &.{ .{ 60, 240 * 6, 50 }, .{ 61, 240 * 9, 400 } });
    try plays(s, keys, 1, &.{ .{ 63, 2 * bar, 90 }, .{ 62, 2 * bar, 510 } });
}
test "a clip that is full goes on as another one" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    s.engine.tempo.store(200, .monotonic);
    try s.history.mark(s);
    // One can be sixty-four bars long.
    try s.record();
    var at: i64 = 0;
    try play(&r, &at, &.{ .{ 60, 100, 200 }, .{ 61, 64 * bar - 200, 64 * bar + 100 }, .{ 62, 64 * bar + 300, 64 * bar + 400 }, .{ 63, 70 * bar + 10, 70 * bar + 20 } }, 71 * bar);
    try end(&r);
    try lies(s, keys, &.{ .{ 0, 64 * bar, 0 }, .{ 64 * bar, 7 * bar, 0 } });
    try plays(s, keys, 0, &.{ .{ 60, 100, 100 }, .{ 61, 64 * bar - 200, 200 } });
    try plays(s, keys, 1, &.{ .{ 62, 64 * bar + 300, 100 }, .{ 63, 70 * bar + 10, 30 } });
    try once(s, @splat(0));
    // It has room for a thousand notes and some more.
    try expect(try s.history.undo(s));
    s.engine.playing.store(false, .release);
    try r.render(1000);
    try s.record();
    at = 0;
    const many = Track.Clip.max_played + 50;
    for (0..many) |i| {
        const start: i64 = @intCast(i * 60);
        try play(&r, &at, &.{.{ @intCast(40 + i % 40), start, start + 30 }}, start + 40);
    }
    try end(&r);
    try expect(!s.scribe.brimful);
    const line = blocks(s, keys);
    try equal(2, line.len);
    const cut = @divFloor(Track.Clip.max_played * 60, bar) * bar;
    // The other one leaves out what the first one has.
    try lies(s, keys, &.{ .{ 0, cut, 0 }, .{ cut, @divFloor(many * 60 + bar - 1, bar) * bar - cut, cut } });
    var i: usize = 0;
    for (line) |*b| for (b.leaf.slot.body.notes.clip.notes()) |*n| {
        // The first one goes down with the song, and the others a tick later than asked for.
        try equal(40 + i % 40, n.pitch);
        try expect(@abs(b.origin() + n.start - @as(i64, @intCast(i * 60))) <= 2);
        i += 1;
    };
    try equal(many, i);
}
test "a wheel makes a clip as well, and stays where it was left" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    try s.record();
    try r.render(long + 500 * per);
    wheel(s, 0.5);
    try r.render(4 * per);
    try lies(s, keys, &.{.{ bar, 2 * bar, 0 }});
    try r.render(2 * long);
    wheel(s, 0.25);
    try r.render(1000);
    wheel(s, 0.75);
    try r.render(long);
    try end(&r);
    try lies(s, keys, &.{.{ bar, 3 * bar, 0 }});
    const c = &blocks(s, keys)[0].leaf.slot.body.notes.clip;
    try equal(0, c.count);
    const curve = c.curves.of(Curves.Wheel.of(@intCast(s.lane()), 1, null));
    try expect(curve.len >= 4);
    for ([_]f64{ 480, 520, 2 * bar + 480, 2 * bar + 560, 3 * bar - 1 }, [_]f32{ 0, 0.5, 0.5, 0.75, 0.75 }) |tick, want| {
        try std.testing.expectApproxEqAbs(want, Curves.shareOf(Curves.at(curve, tick)), 0.01);
    }
    try expect(s.scribe.pens.items.len == 0);
    try once(s, @splat(0));
}

/// The takes of a sound clip on the timeline: the frame of the recording where each one
/// begins.
fn taken(s: *const Session, index: usize, want: []const usize) !*const Tape.Comp {
    const c = &blocks(s, mike)[index].leaf.slot.body.sound;
    try expect(!c.loop and !c.record and c.warp == .beats);
    errdefer for (c.comp.takes[0..c.comp.count]) |*x| std.debug.print("from {d} at {d}\n", .{ x.from, x.tempo });
    try equal(want.len, c.comp.count);
    for (want, c.comp.takes[0..c.comp.count]) |from, *x| {
        try equal(from, x.from);
        // The song goes at 120.
        try equal(12000, x.tempo);
    }
    return &c.comp;
}
test "REC counts bars before the song begins, and nothing of them is recorded" {
    // On the timeline and in the grid.
    for ([_]bool{ true, false }) |front| {
        var r = try desk(keys);
        defer r.deinit();
        const s = r.s;
        s.time.click.bars = 2;
        Timeline.begin(s, 4 * bar);
        if (!front) {
            s.show(.{ .strip = keys, .scene = 0 });
            try s.newClip(s.open);
            s.setLength(16);
            try s.history.mark(s);
        }
        try s.record();
        try r.render(512);
        // It is about to begin, and how long that takes can be seen.
        try expect(s.engine.playing.load(.monotonic) and s.recording() and s.engine.where() == null);
        try expect(@abs(Timeline.counted(s).? - 2 * bar - 20) < 5);
        try equal(4 * bar, Timeline.place(s));
        var at: i64 = 0;
        try r.render(1000 * per - 512);
        at += 1000;
        try play(&r, &at, &.{
            .{ 60, 1001, 1200 },
            // Only a little too early.
            .{ 61, 2 * bar - 50, 2 * bar + 300 },
            .{ 62, 2 * bar + 960, 2 * bar + 1200 },
        }, 3 * bar - 10);
        try expect(Timeline.counted(s) == null and Timeline.place(s) == 5 * bar - 10);
        if (front) {
            try end(&r);
            try lies(s, keys, &.{.{ 4 * bar, bar, 0 }});
            try plays(s, keys, 0, &.{ .{ 61, 4 * bar, 300 }, .{ 62, 4 * bar + 960, 240 } });
            try once(s, @splat(0));
        } else {
            try s.record();
            try r.render(20000);
            const c = &s.slot().?.clip;
            try equal(2, c.count);
            try expect(c.played[0].pitch == 61 and c.played[0].start <= 1 and c.played[1].pitch == 62 and @abs(@as(i64, c.played[1].start) - 960) <= 1);
        }
        // Somebody who only plays does not want to wait.
        for (0..2) |_| s.toggle();
        try r.render(512);
        try expect(s.engine.where() != null);
        s.toggle();
        try r.render(512);
        s.toggle();
        try r.render(512);
        try expect(s.engine.where() != null and Timeline.counted(s) == null);
    }
}
test "STOP ends the count and what it was for, and REC once more only that" {
    for ([_]bool{ true, false }) |stops| for ([_]usize{ keys, mike }) |strip| {
        var r = try desk(strip);
        defer r.deinit();
        const s = r.s;
        s.time.click.bars = 1;
        const step = s.history.count;
        try s.record();
        try r.render(1000 * per);
        try expect(s.trail.state == .on and Timeline.counted(s) != null);
        if (stops) s.toggle() else try s.record();
        for (0..200) |_| try r.render(512);
        try expect(!s.trail.on() and !s.recording() and s.recorder.reels.items.len == 0);
        try equal(0, try r.files());
        for (0..4) |i| try lies(s, i, &.{});
        try expect(!s.follows(strip) and Timeline.counted(s) == null);
        // The song has begun, or it has not.
        try equal(!stops, s.engine.where() != null);
        try equal(step, s.history.count);
        if (stops) continue;
        // One that plays already goes on without a count, and so does the next one.
        try s.record();
        try r.render(512);
        try expect(s.engine.where() != null);
        s.toggle();
        for (0..200) |_| try r.render(512);
        s.toggle();
        try r.render(512);
        try expect(s.engine.where() != null);
    };
}
test "a sound lies where it was played, to the frame" {
    var r = try desk(mike);
    defer r.deinit();
    const s = r.s;
    // Nobody has to arm the track that is open.
    try expect(!s.strips.items[mike].armed);
    Timeline.begin(s, bar + 960);
    try s.record();
    try expect(s.trail.state == .on and s.engine.playing.load(.monotonic) and s.follows(mike));
    // The other track plays noise in the grid, from the bar on in which the song begins.
    try r.render(2 * long + 1000 * per);
    try lies(s, mike, &.{});
    const comes = Trail.coming(s, mike, 0).?;
    try expect(comes.from == bar + 960 and @abs(comes.to - 3 * bar - 1960) < 1 and comes.first == 960 * per and Trail.coming(s, mike, 1) == null);
    try end(&r);
    try expect(s.engine.playing.load(.monotonic));
    try lies(s, mike, &.{.{ bar + 960, 2 * bar + 1000, 960 }});
    const c = try taken(s, 0, &.{0});
    const y = c.first().?;
    try equal((2 * bar + 1960) * per, y.frames.len);
    for (y.frames[0 .. 960 * per]) |x| try expect(@reduce(.Max, @abs(x)) == 0);
    // The noise comes in within a moment, for it begins in the middle.
    try other.same(r.noise[960 * per + 1000 .. y.frames.len], y.frames[960 * per + 1000 ..]);
    try equal(1, try r.files());
    try once(s, @splat(0));
    // A file of the song has it as well.
    const said = try Project.write(alloc, s);
    defer alloc.free(said);
    const again = try Project.read(alloc, 48000, said);
    defer again.destroy();
    try lies(again, mike, &.{.{ bar + 960, 2 * bar + 1000, 960 }});
    try other.same(y.frames, blocks(again, mike)[0].leaf.slot.body.sound.comp.first().?.frames);
}
test "a sound begins with the song and not with the bars before it" {
    var r = try desk(mike);
    defer r.deinit();
    const s = r.s;
    s.time.click = .{ .on = true, .bars = 1 };
    Timeline.begin(s, bar + 960);
    try s.record();
    // It counts from a bar on, although the song begins in the middle of one.
    try r.render((bar + 960) * per - 512);
    try expect(Trail.coming(s, mike, 0) == null and s.engine.where() == null);
    try r.render(2 * long + 1000 * per + 512);
    try end(&r);
    try lies(s, mike, &.{.{ bar + 960, 2 * bar + 1000, 960 }});
    const y = (try taken(s, 0, &.{0})).first().?;
    try equal((2 * bar + 1960) * per, y.frames.len);
    // Nobody has recorded the knocks.
    for (y.frames[0 .. 960 * per]) |x| try expect(@reduce(.Max, @abs(x)) == 0);
    try other.same(r.noise[960 * per + 1000 .. y.frames.len], y.frames[960 * per + 1000 ..]);
}
test "each time around the loop is a take, and the last whole one is heard" {
    var r = try desk(mike);
    defer r.deinit();
    const s = r.s;
    Timeline.repeat(s, bar, 2 * bar);
    Timeline.toggleLoop(s);
    try s.history.mark(s);
    try s.record();
    // A bar before that, three rounds, and more than half of another one.
    try r.render(4 * long + 60_000);
    try end(&r);
    try lies(s, mike, &.{ .{ 0, bar, 0 }, .{ bar, bar, 0 } });
    _ = try taken(s, 0, &.{0});
    const c = try taken(s, 1, &.{ long, 2 * long, 3 * long, 4 * long });
    try expect(c.chosen == 2 and c.cuts == 1 and c.parts[0].take == 2 and s.trail.news);
    try other.same(r.noise[0 .. 4 * long + 60_000], c.takes[2].sound.?.frames);
    try once(s, @splat(0));
    // Whoever comes in the middle of a round adds to these, and what was before stays.
    s.engine.playing.store(false, .release);
    try r.render(1000);
    Timeline.begin(s, bar + 960);
    try s.record();
    // Three quarters, two rounds, and too little of another one.
    try r.render((3 * bar - 960 + 480) * per);
    try end(&r);
    try lies(s, mike, &.{ .{ 0, bar, 0 }, .{ bar, bar, 0 } });
    const more = &blocks(s, mike)[1].leaf.slot.body.sound.comp;
    try expect(more.count == 7 and more.chosen == 6 and more.parts[0].take == 6 and more.cuts == 1);
    for ([_]usize{ 0, long, 2 * long }, more.takes[4..7]) |from, *x| try expect(x.from == from and x.tempo == 12000 and x.sound == more.takes[4].sound);
    const y = more.takes[4].sound.?.frames;
    for (y[0 .. 960 * per]) |x| try expect(@reduce(.Max, @abs(x)) == 0);
    // In the grid, the noise has begun with the bar, and comes in within a moment.
    try other.same(r.noise[960 * per + 1000 .. 3 * long + 480 * per], y[960 * per + 1000 ..]);
    // What somebody has put together is heard, whatever comes after that.
    s.engine.playing.store(false, .release);
    try r.render(1000);
    try Timeline.show(s, blocks(s, mike)[1].id);
    try s.sound().?.comp.put(0, 960, 1);
    s.commit();
    try s.history.mark(s);
    Timeline.begin(s, bar);
    try s.record();
    try r.render(long);
    try end(&r);
    const last = &blocks(s, mike)[1].leaf.slot.body.sound.comp;
    try expect(last.count == 8 and last.chosen == 7 and last.cuts == 2 and last.parts[0].take == 1 and last.parts[1].take == 6);
    try expect(try s.history.undo(s));
    try equal(7, blocks(s, mike)[1].leaf.slot.body.sound.comp.count);
}
test "less than a round goes on top, and what comes before and after the loop does as well" {
    var r = try desk(mike);
    defer r.deinit();
    const s = r.s;
    Timeline.repeat(s, 0, bar);
    Timeline.toggleLoop(s);
    Timeline.begin(s, 960);
    try s.history.mark(s);
    try s.record();
    // From the second beat on, and up to the third one.
    try r.render((bar + 960) * per);
    try end(&r);
    try lies(s, mike, &.{ .{ 0, 1920, 0 }, .{ 1920, 1920, 1920 } });
    const a = blocks(s, mike)[0].leaf.slot.body.sound.comp.takes[0];
    const b = blocks(s, mike)[1].leaf.slot.body.sound.comp.takes[0];
    // The later one begins with the second round.
    try expect(a.sound == b.sound and a.from == long and b.from == 0);
    try once(s, @splat(0));
    // Somebody switches the loop off in the third round, and the song goes on.
    s.engine.playing.store(false, .release);
    try r.render(1000);
    Timeline.begin(s, 0);
    try s.record();
    try r.render(2 * long + 5000);
    Timeline.toggleLoop(s);
    try r.render(long);
    try end(&r);
    try lies(s, mike, &.{ .{ 0, bar, 0 }, .{ bar, 200, 0 } });
    const c = try taken(s, 0, &.{ 0, long, 2 * long });
    try equal(2, c.chosen);
    _ = try taken(s, 1, &.{3 * long});
}
test "where the song goes elsewhere, the sound does as well" {
    var r = try desk(mike);
    defer r.deinit();
    const s = r.s;
    try s.record();
    try r.render(40_000);
    // From the next bar on.
    Timeline.go(s, 8 * bar);
    try r.render(long);
    Timeline.go(s, 0);
    try r.render(long);
    try end(&r);
    const rest = @divExact(40_000, per);
    // What was played last lies on top.
    try lies(s, mike, &.{ .{ 0, rest, 0 }, .{ rest, bar - rest, rest }, .{ 8 * bar, bar, 0 } });
    const line = blocks(s, mike);
    for (line, [_]u32{ 2 * long, 0, long }) |*b, from| try equal(from, b.leaf.slot.body.sound.comp.takes[0].from);
    try once(s, @splat(0));
}

test "everything that is recorded at once is one step, on whatever tracks" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    // The second track has a device of its own. The third one plays for the fourth, which
    // waits to be recorded.
    s.strips.items[pads].source = .{ .from = .one, .device = .from("Pads") };
    s.strips.items[mike].armed = true;
    s.arm();
    try s.newClip(.{ .strip = keys, .scene = 0 });
    Timeline.choose(s, keys);
    // The grid has the first one, until somebody records on the timeline.
    s.launch(.{ .strip = keys, .scene = 0 });
    try s.history.mark(s);
    const steps = s.history.states.items.len;
    try s.record();
    for ([_]usize{ keys, pads, mike }) |i| try expect(s.trail.wants(s, i) and s.follows(i));
    try expect(!s.trail.wants(s, player) and !s.follows(player));
    try r.render(1000);
    key(s, 0, true, 60);
    key(s, 1, true, 70);
    try r.render(long);
    key(s, 0, false, 60);
    // Who has it down when it ends has played it until then.
    try r.render(1000);
    // What somebody does meanwhile is part of the same step.
    s.strips.items[keys].channel.set(0, 33);
    try end(&r);
    for ([_]usize{ keys, pads, mike }, [_]i64{ 2 * bar, 2 * bar, (long + 2000) / per }) |i, want| try lies(s, i, &.{.{ 0, want, 0 }});
    try plays(s, keys, 0, &.{.{ 60, 40, bar }});
    try plays(s, pads, 0, &.{.{ 70, 40, bar + 40 }});
    try equal(steps + 1, s.history.states.items.len);
    try once(s, @splat(0));
}
test "STOP ends a recording as well, and what is held then is as long as the song was" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    s.strips.items[mike].armed = true;
    s.arm();
    try s.history.mark(s);
    try s.record();
    try r.render(1000);
    key(s, 0, true, 60);
    try r.render(9000);
    s.toggle();
    try expect(!s.engine.playing.load(.monotonic));
    // Nobody presses REC for that.
    for (0..100) |_| if (s.trail.on()) try r.render(512);
    try end(&r);
    try lies(s, keys, &.{.{ 0, bar, 0 }});
    try plays(s, keys, 0, &.{.{ 60, 40, 360 }});
    try lies(s, mike, &.{.{ 0, 400, 0 }});
    try once(s, @splat(0));
    // Nothing comes of a recording in which nobody plays, but silence is a sound.
    try expect(try s.history.undo(s));
    s.strips.items[mike].armed = false;
    try s.history.mark(s);
    const steps = s.history.states.items.len;
    try s.record();
    try r.render(long);
    try end(&r);
    try lies(s, keys, &.{});
    try equal(steps, s.history.states.items.len);
}
test "there has to be somebody who records, and a place that sound comes from" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    const back = try s.addTrack(.back);
    Timeline.choose(s, back);
    try s.history.mark(s);
    try failure(error.NothingToRecord, s.record());
    try expect(!s.trail.on() and !s.capture and !s.engine.playing.load(.monotonic));
    // One of two has nothing to record, so the other one does not begin either.
    s.strips.items[mike].armed = true;
    s.strips.items[player].armed = true;
    s.arm();
    try failure(error.NoSource, s.record());
    try expect(!s.trail.on() and s.recorder.reels.items.len == 0 and !s.engine.playing.load(.monotonic));
    try equal(0, try r.files());
    s.strips.items[player].armed = false;
    s.arm();
    try s.record();
    try r.render(1000);
    try expect(s.recorder.reels.items.len == 1);
    try end(&r);
    try whole(s);
}
test "what an armed track records in the grid is over once REC begins on the timeline" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    const spot = Session.Spot{ .strip = mike, .scene = 1 };
    s.show(spot);
    try s.record();
    try expect(s.at(spot).?.recording() and !s.trail.on());
    try r.render(2 * long - 10_000);
    // Another track is open now, so nobody asks for the end of that.
    s.strips.items[mike].armed = true;
    s.arm();
    Timeline.choose(s, keys);
    try s.record();
    try expect(s.trail.state == .on);
    try r.render(20_000);
    const c = &s.at(spot).?.body.sound;
    try expect(!c.record and c.steps == 32 and s.strips.items[mike].launched == null);
    try equal(2 * long - 10_000, c.comp.first().?.frames.len);
    try expect(s.recorder.reels.items.len == 1 and s.recorder.reels.items[0].trails);
    // The track goes, and nobody needs any of its sounds.
    const all = s.strips.items.len;
    const t = s.strips.items[mike].module.state.tape;
    try s.history.mark(s);
    try s.removeStrip(mike);
    try r.render(20_000);
    try expect(s.recorder.reels.items.len == 0);
    for (&t.reels) |*k| try expect(k.sound == null);
    try expect(t.trail.load(.acquire) == null and t.lent == null);
    // It comes back, and writes to none of them.
    try end(&r);
    while (s.strips.items.len < all) try expect(try s.history.undo(s));
    try r.render(20_000);
    try expect(s.strips.items[mike].module.state.tape == t and !s.recording());
    for (&t.reels) |*k| try expect(k.sound == null);
    s.show(.{ .strip = mike, .scene = 2 });
    try s.record();
    try r.render(2 * long);
    try s.record();
    try r.render(2 * long);
    try expect(!s.at(.{ .strip = mike, .scene = 2 }).?.recording() and s.recorder.reels.items.len == 0);
    try whole(s);
}
test "a track that goes while it is recorded takes that along, and the others go on" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    s.strips.items[mike].armed = true;
    s.arm();
    try s.history.mark(s);
    try s.record();
    try r.render(1000);
    key(s, 0, true, 60);
    try r.render(20_000);
    const m = s.strips.items[mike].module;
    try s.removeStrip(mike);
    try r.render(20_000);
    try expect(s.trail.state == .on and s.recorder.reels.items.len == 0);
    try s.removeStrip(keys);
    Timeline.choose(s, 0);
    try r.render(20_000);
    try whole(s);
    try end(&r);
    // It comes back with Undo, and does not go on with that.
    try expect(try s.history.undo(s));
    try expect(s.strips.items[mike].module == m);
    try whole(s);
    try r.render(20_000);
    try expect(m.state.tape.trail.load(.acquire) == null and !s.trail.on());
    // It can be recorded again.
    s.strips.items[mike].armed = true;
    s.arm();
    try s.record();
    try r.render(long);
    try end(&r);
    try equal(1, blocks(s, mike).len);
}
test "a song that is left while it is recorded has all that was there until then" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    s.strips.items[mike].armed = true;
    s.arm();
    try s.history.mark(s);
    try s.record();
    try r.render(long);
    key(s, 0, true, 60);
    try r.render(20_000);
    key(s, 0, false, 60);
    try r.render(1000);
    key(s, 0, true, 62);
    try r.render(1000);
    // A file that is written now has the notes that are over.
    const until = try Project.write(alloc, s);
    defer alloc.free(until);
    const early = try Project.read(alloc, 48000, until);
    defer early.destroy();
    try plays(early, keys, 0, &.{.{ 60, bar, 800 }});
    try lies(early, mike, &.{});
    Trail.settle(s);
    try expect(!s.trail.on() and !s.capture);
    try whole(s);
    try lies(s, keys, &.{.{ bar, bar, 0 }});
    try lies(s, mike, &.{.{ 0, bar + 22_000 / per, 0 }});
    try other.same(r.noise[0 .. long + 22_000], blocks(s, mike)[0].leaf.slot.body.sound.comp.first().?.frames);
    try r.render(10_000);
    try expect(s.recorder.reels.items.len == 0);
}
test "REC in the grid writes on the timeline what other tracks play along with it" {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    s.strips.items[pads].source = .{ .from = .one, .device = .from("Pads") };
    const c = try s.blankSlot(pads);
    defer s.discard(c);
    c.body.notes.clip.steps = 16;
    _ = try Timeline.add(s, pads, 0, c, bar);
    s.show(.{ .strip = keys, .scene = 2 });
    s.arm();
    try s.history.mark(s);
    try s.record();
    try expect(s.capture and !s.trail.on() and s.follows(pads) and !s.follows(keys));
    try r.render(1000);
    key(s, 0, true, 60);
    key(s, 1, true, 70);
    try r.render(1000);
    key(s, 0, false, 60);
    key(s, 1, false, 70);
    try r.render(long + 10_000);
    // Behind its clip there is nothing, so it gets one more.
    key(s, 1, true, 71);
    try r.render(1000);
    key(s, 1, false, 71);
    try r.render(3 * long);
    try expect(s.trail.on() and s.trail.state == .off);
    try s.record();
    try end(&r);
    try lies(s, keys, &.{});
    try equal(1, s.at(.{ .strip = keys, .scene = 2 }).?.body.notes.clip.count);
    try lies(s, pads, &.{ .{ 0, bar, 0 }, .{ bar, bar, 0 } });
    try plays(s, pads, 0, &.{.{ 70, 40, 40 }});
    try plays(s, pads, 1, &.{.{ 71, bar + 480, 40 }});
}

// Everything that somebody plays is on the timeline once, and close to where that was.
test "no note is lost, and none is there twice" {
    for (0..if (@import("builtin").mode == .debug) 3 else 12) |seed| try jam(seed);
}
// And the same with everything else that somebody could do meanwhile.
test "whatever somebody does while they record, all of it stays whole" {
    for (0..if (@import("builtin").mode == .debug) 3 else 10) |seed| try mess(seed);
}
fn mess(seed: u64) !void {
    var b = try lines.Band.init();
    defer b.deinit();
    const s = b.s;
    var prng = std.Random.DefaultPrng.init(seed);
    const x = prng.random();
    errdefer std.debug.print("seed {d}\n", .{seed});
    try expect(s.snap);
    const first = try Project.essence(alloc, s);
    s.ports[0] = .from("Keys");
    s.ports[1] = .from("Pads");
    s.strips.items[1].source = .{ .from = .one, .device = .from("Pads") };
    try Recorder.setSource(s, 3, .{ .track = 2 });
    try s.history.mark(s);
    var scrap: ?*Timeline.Scrap = null;
    defer if (scrap) |y| Timeline.forget(s, y);
    for (0..if (@import("builtin").mode == .debug) 150 else 500) |k| {
        errdefer std.debug.print("deed {d}\n", .{k});
        const n = s.strips.items.len;
        const some = x.uintLessThan(usize, n);
        (switch (x.uintLessThan(u32, 24)) {
            0, 1, 2 => blk: {
                if (x.boolean()) Timeline.choose(s, if (x.uintLessThan(u32, 3) > 0) x.uintLessThan(usize, @min(n, 4)) else some);
                if (!s.recording() and x.boolean()) s.strips.items[some].armed = s.strips.items[some].sort() == .audio and !s.strips.items[some].armed;
                s.arm();
                break :blk s.record();
            },
            3...10 => key(s, x.uintLessThan(u8, 2), x.uintLessThan(u32, 3) > 0, @intCast(40 + x.uintLessThan(u32, 8))),
            11, 12 => wheel(s, x.float(f32)),
            13...18 => b.play(x.uintLessThan(usize, if (x.boolean()) 5000 else long)),
            19 => {
                s.snap = !s.snap;
                s.time.click.bars = x.uintLessThan(u8, 3);
            },
            20 => if (x.uintLessThan(u32, 8) == 0) Trail.settle(s),
            else => lines.deed(&b, x, &scrap),
        } catch |e| switch (e) {
            error.NoTrackThere, error.TimelineFull, error.EmptyScene, error.NeedsMidi, error.NeedsAudio, error.NoClips, error.LastTrack, error.TooManyTracks, error.TooManyReturns, error.TooManyClips, error.NoCopy => {},
            error.NothingToRecord, error.PunchIsOver, error.Recording, error.NoSource => {},
            else => return e,
        });
        // Playback hears of another open track with that.
        _ = s.collect();
        try whole(s);
        if (!s.trail.on() and x.uintLessThan(u32, 3) > 0) try s.history.mark(s);
        switch (x.uintLessThan(u32, 30)) {
            0 => for (0..x.uintLessThan(usize, 4)) |_| {
                _ = try s.history.undo(s);
                _ = s.collect();
                try whole(s);
            },
            1 => for (0..x.uintLessThan(usize, 4)) |_| {
                _ = try s.history.redo(s);
                _ = s.collect();
                try whole(s);
            },
            2 => {
                const said = try Project.write(alloc, s);
                defer alloc.free(said);
                const again = try Project.read(alloc, 48000, said);
                defer again.destroy();
                try whole(again);
            },
            else => {},
        }
        // What is over leaves nothing behind.
        if (!s.trail.on()) for (s.recorder.reels.items) |*r| try expect(!r.trails or r.left);
    }
    if (s.trail.state == .on) try s.record();
    try b.stop();
    for (0..100) |_| try b.rest(512);
    try expect(!s.trail.on() and !s.recording() and s.scribe.pens.items.len == 0);
    for (s.recorder.reels.items) |*r| try expect(!r.trails);
    for (s.strips.items) |*y| if (y.sort() == .midi) {
        try expect(y.module.state.track.takes.empty());
    };
    // Undo leaves that as it is.
    s.snap = true;
    try s.history.mark(s);
    const last = try Project.essence(alloc, s);
    const all = s.history.states.items.len < 200;
    // There may be more behind that.
    const steps = s.history.now;
    while (try s.history.undo(s)) try whole(s);
    if (all) try equal(first, try Project.essence(alloc, s));
    for (0..steps) |_| try expect(try s.history.redo(s));
    try whole(s);
    try equal(last, try Project.essence(alloc, s));
}
/// A key that went down while bars were counted has no place. `down` and `up` are frames.
const Struck = struct { pitch: u7, velocity: u7, place: ?f64 = null, down: usize = 0, up: ?usize = null, snaps: bool, from: i64, to: i64 };
fn jam(seed: u64) !void {
    var r = try desk(keys);
    defer r.deinit();
    const s = r.s;
    var prng = std.Random.DefaultPrng.init(seed);
    const x = prng.random();
    errdefer std.debug.print("seed {d}\n", .{seed});
    // Some clips with nothing in them, and gaps of any size.
    const c = try s.blankSlot(keys);
    defer s.discard(c);
    var tick: i64 = 0;
    while (tick < 12 * bar) {
        c.body.notes.clip.steps = x.intRangeAtMost(u16, 1, 40);
        const wide = x.intRangeAtMost(i64, 120, 3 * bar);
        const id = try Timeline.add(s, keys, tick, c, wide);
        if (x.boolean()) try Timeline.trim(s, id, tick + x.intRangeAtMost(i64, 0, @divFloor(wide, 2)), tick + wide);
        tick += wide + switch (x.uintLessThan(u32, 4)) {
            0 => 0,
            1 => x.intRangeAtMost(i64, 1, 300),
            else => x.intRangeAtMost(i64, 1, 3 * bar),
        };
    }
    try s.history.mark(s);
    const before = try Project.essence(alloc, s);
    var struck: std.ArrayList(Struck) = .empty;
    defer struck.deinit(alloc);
    s.time.click.bars = x.uintLessThan(u8, 3);
    try s.record();
    try r.render(100);
    const lift = struct {
        fn f(y: *Session, k: *Struck) void {
            if (k.up == null) key(y, 0, false, k.pitch);
            k.up = k.up orelse y.engine.frames.load(.monotonic);
        }
    }.f;
    for (0..400) |_| switch (x.uintLessThan(u32, 40)) {
        0 => {
            Timeline.repeat(s, x.intRangeAtMost(i64, 0, 12) * bar + (if (x.boolean()) 0 else x.intRangeAtMost(i64, 0, 500)), x.intRangeAtMost(i64, 0, 12) * bar);
            if (s.time.loop.to - s.time.loop.from < 960) Timeline.repeat(s, s.time.loop.from, s.time.loop.from + bar);
        },
        1, 2 => Timeline.toggleLoop(s),
        3 => Timeline.go(s, x.intRangeAtMost(i64, 0, 10) * bar),
        4 => s.snap = !s.snap,
        5...17 => {
            // Nobody presses a key that is down.
            const chord = x.intRangeAtMost(usize, 1, 3);
            for (struck.items.len..struck.items.len + chord) |n| if (n >= 128) lift(s, &struck.items[n - 128]);
            try r.render(100);
            for (0..chord) |_| {
                const k = Struck{ .pitch = @intCast(struck.items.len % 128), .velocity = @intCast(1 + struck.items.len / 128), .down = s.engine.frames.load(.monotonic), .snaps = s.snap, .from = s.time.loop.from, .to = s.time.loop.to };
                try struck.append(alloc, k);
                _ = s.engine.inbox.push(.{ .time = 0, .port = 0, .on = true, .pitch = k.pitch, .velocity = k.velocity });
            }
            // The song may go on elsewhere with this very frame.
            try r.render(1);
            if (s.engine.place()) |here| for (struck.items[struck.items.len - chord ..]) |*k| {
                k.place = here - 1.0 / @as(f64, per);
            };
        },
        18...33 => if (struck.items.len > 0) lift(s, &struck.items[struck.items.len - 1 - x.uintLessThan(usize, @min(3, struck.items.len))]),
        else => try r.render(switch (x.uintLessThan(u32, 3)) {
            0 => x.uintLessThan(usize, 200),
            1 => x.uintLessThan(usize, 5000),
            else => x.uintLessThan(usize, long),
        }),
    };
    try r.render(1000);
    while (s.engine.where() == null) try r.render(512);
    // The frame with which the song has begun. Whoever was only a little too early, and
    // still holds the key then, means that.
    const first = s.engine.frames.load(.monotonic) - @as(usize, @intFromFloat(@round((s.engine.where().? - @as(f64, @floatFromInt(s.time.start))) * per)));
    try end(&r);
    for (struck.items) |*k| if (k.place == null) {
        const by = first - k.down;
        const up = k.up orelse first + 2;
        // Nobody can say what is right to the very frame.
        if (@max(by, 120 * per) - @min(by, 120 * per) < 2 or @max(up, first) - @min(up, first) < 2) continue;
        if (by < 120 * per and up > first) k.place = @floatFromInt(s.time.start) else {
            for (blocks(s, keys)) |*b| for (b.leaf.slot.body.notes.clip.notes()) |*n| try expect(n.pitch != k.pitch or n.velocity != k.velocity);
        }
    };
    for (struck.items) |*k| if (k.place) |place| {
        errdefer std.debug.print("{d} at {d}, loop {d} to {d}, {s}\n", .{ k.pitch, place, k.from, k.to, if (k.snaps) "snap" else "free" });
        var found: usize = 0;
        for (blocks(s, keys)) |*b| {
            const own = &b.leaf.slot.body.notes.clip;
            for (own.notes()) |*n| if (n.pitch == k.pitch and n.velocity == k.velocity) {
                // Its clip may go round, so it counts from the round that is meant.
                const rounds = @divFloor(@as(i64, @intFromFloat(place)) + 200 - b.origin() - n.start, own.length());
                const at: f64 = @floatFromInt(b.origin() + n.start + @max(0, rounds) * own.length());
                errdefer std.debug.print("found at {d} in {d} to {d}, {d} long\n", .{ at, b.at, b.end(), n.length });
                found += 1;
                // The next clip or the beginning of the loop may be meant. The latter could
                // have been elsewhere by then.
                const off = at - place;
                if (off < if (k.snaps) @as(f64, -121) else -1) continue;
                try expect(off < 300);
                try expect(n.length >= 1 and n.length <= own.length() and n.start < own.length());
            };
        }
        try equal(1, found);
    };
    // All of it goes at once. SNAP is a way to work, and no part of that.
    try expect(try s.history.undo(s));
    s.snap = false;
    try equal(before, try Project.essence(alloc, s));
}

test "audio recorded partway through a tempo ramp keeps its real lead-in and duration" {
    var r = try desk(mike);
    defer r.deinit();
    const s = r.s;
    Timeline.setRamp(s, try Timeline.addTempo(s, bar, 60), true);
    Timeline.begin(s, 960);
    const before: usize = @intFromFloat(@round(48000 * s.engine.course().seconds(0, 960)));
    try s.record();
    const recorded = 24000;
    try r.render(recorded);
    try end(&r);
    const line = blocks(s, mike);
    try equal(1, line.len);
    try equal(960, line[0].at);
    try equal(960, line[0].from);
    const c = &line[0].leaf.slot.body.sound;
    try expect(c.warp == .off and !c.loop);
    const take = c.comp.open();
    try equal(0, take.from);
    const audio = take.sound.?.frames;
    try equal(before + recorded, audio.len);
    for (audio[0..before]) |x| try expect(@reduce(.Max, @abs(x)) == 0);
    try other.same(r.noise[before + 1000 .. audio.len], audio[before + 1000 ..]);
}
