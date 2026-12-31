//! What lies on the timeline: what somebody makes of it, what comes back with a file
//! or with Undo, and what was played onto it.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Compare = @import("compare.zig");
const Tempo = @import("../rack/tempo.zig");
const Timeline = Session.Timeline;
const Chronicle = Session.Chronicle;
const Hands = Session.Hands;
const Range = Timeline.Range;
const Tape = Module.Tape;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const text = std.testing.expectEqualStrings;
const failure = std.testing.expectError;
const bar = Timeline.bar;
/// Frames for each tick, at 120 beats a minute.
const per = 25;

const Heard = struct { frame: i64, on: bool, channel: u4, pitch: u7 };
/// Two MIDI tracks that play patterns, without anything that makes a sound of them,
/// and two audio tracks.
pub const Band = struct {
    s: *Session,
    /// What was sent and what sounded since `anew`.
    heard: std.ArrayList(Heard) = .empty,
    sound: std.ArrayList(Pair) = .empty,
    done: u64 = 0,

    pub fn init() !Band {
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        s.engine.tempo.store(120, .monotonic);
        s.engine.sending.store(true, .release);
        for ([_]Session.Kind{ .midi, .midi, .audio, .audio }) |sort| _ = try s.addTrack(sort);
        try s.removeStrip(0);
        for (0..2) |i| for (0..3) |scene| try pattern(s, .{ .strip = i, .scene = scene }, @intCast(1 + scene), @intCast(100 + 10 * i + scene));
        // Two that go round, and one that does not.
        for (2..4) |i| for (0..3) |scene| {
            const hz: f32 = @floatFromInt(200 + 70 * i + 30 * scene);
            try s.addSound(.{ .strip = i, .scene = scene }, try wave(hz, if (scene < 2) 4 else 1));
        };
        s.stopAll();
        s.engine.playing.store(false, .release);
        s.show(.{ .strip = 0, .scene = 0 });
        try s.history.mark(s);
        return .{ .s = s };
    }
    pub fn deinit(b: *Band) void {
        b.s.destroy();
        b.heard.deinit(alloc);
        b.sound.deinit(alloc);
    }
    fn anew(b: *Band) void {
        b.heard.clearRetainingCapacity();
        b.sound.clearRetainingCapacity();
        b.done = 0;
        b.s.engine.due = 0;
    }
    /// Plays on, while the window looks sixty times in a second.
    pub fn play(b: *Band, frames: usize) !void {
        b.s.engine.playing.store(true, .release);
        try b.rest(frames);
    }
    pub fn rest(b: *Band, frames: usize) !void {
        const e = &b.s.engine;
        var buf: [200]Pair = undefined;
        var left = frames;
        while (left > 0) {
            const n = @min(left, buf.len);
            e.time = .{ .now = b.done, .heard = b.done, .frame = 1 };
            e.render(buf[0..n]);
            left -= n;
            b.done += n;
            try b.sound.appendSlice(alloc, buf[0..n]);
            while (e.outbox.pop()) |m| if (m.message[0] < 0xa0) {
                try b.heard.append(alloc, .{ .frame = @intCast(m.time), .on = m.message[0] >= 0x90, .channel = @truncate(m.message[0]), .pitch = @intCast(m.message[1]) });
            };
            if (b.done / 800 != (b.done - n) / 800) b.look();
        }
        b.look();
        try expect(!e.lost.load(.monotonic));
    }
    fn look(b: *Band) void {
        _ = b.s.collect();
        _ = @import("recorder.zig").follow(b.s);
    }
    /// Until nothing sounds any more.
    pub fn stop(b: *Band) !void {
        b.s.engine.playing.store(false, .release);
        try b.rest(9600);
    }
};
fn wave(hz: f32, seconds: f32) !*Tape.Sound {
    const x = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    for (x, 0..) |*y, i| y.* = sig.both(0.3 * @sin(@as(f32, @floatFromInt(i % 48000)) * hz * 2 * std.math.pi / 48000));
    return .init(alloc, "/nowhere/wave.wav", 48000, x);
}
fn pattern(s: *Session, spot: Session.Spot, bars: i32, seed: u16) !void {
    try s.newClip(spot);
    const c = s.slot().?;
    c.style = .techno;
    c.seed = seed;
    c.clip.sequencer = true;
    s.dress();
    s.setLength(16 * bars);
}
/// Where the blocks of a track are, how long they are, and how much of their clips is
/// left out.
pub fn lies(s: *const Session, strip: usize, want: []const [3]i64) !void {
    const all = s.strips.items[strip].line.items;
    errdefer for (all) |*b| std.debug.print("{d} for {d}, without {d}\n", .{ b.at, b.long, b.from });
    try equal(want.len, all.len);
    for (want, all) |w, *b| try equal(w, [3]i64{ b.at, b.long, b.from });
}
pub fn blocks(s: *const Session, strip: usize) []Timeline.Block {
    return s.strips.items[strip].line.items;
}
fn clip(s: *const Session, strip: usize, scene: usize) *const Session.Slot {
    return s.at(.{ .strip = strip, .scene = scene }).?;
}
/// What is true whatever somebody has done.
pub fn whole(s: *const Session) !void {
    var ids: std.AutoHashMapUnmanaged(u32, void) = .empty;
    defer ids.deinit(alloc);
    for (s.strips.items) |*x| for (x.clips) |entry| if (entry) |c| try expect(!(try ids.getOrPut(alloc, c.id())).found_existing);
    for (s.strips.items, 0..) |*x, i| {
        var last: i64 = 0;
        for (x.line.items) |*b| {
            try expect(b.at >= last and b.long >= Timeline.shortest and b.end() <= Timeline.longest and b.from >= 0 and b.leaf.refs > 0);
            try expect(b.id != 0 and b.id <= s.last_clip and !(try ids.getOrPut(alloc, b.id)).found_existing);
            try expect(b.edges.valid(b.long) and (!b.edges.any() or b.leaf.slot.body == .sound));
            try s.fits(i, &b.leaf.slot);
            last = b.end();
        }
        if (x.sort() == .back) try equal(0, x.line.items.len) else try equal(s.follows(i), s.led(i));
    }
    if (s.time.open) |id| {
        try equal(s.open.strip, Timeline.find(s, id).?.strip);
        try expect(Timeline.same(s.opened().?, &Timeline.at(s, Timeline.find(s, id).?).leaf.slot) and s.opened().?.id() == id);
    }
    for (s.time.benches.items) |*b| try expect(Timeline.find(s, b.id) != null);
    for (s.time.marks.items, 0..) |*m, i| try expect(m.at >= 0 and (i == 0 or m.at > s.time.marks.items[i - 1].at));
    try expect(s.time.loop.from >= 0 and s.time.loop.to - s.time.loop.from >= Timeline.shortest and s.time.loop.to <= Timeline.longest);
    for (0..s.time.tempos.items.len + 1) |n| {
        const bpm = Timeline.tempoOf(s, n);
        try expect(bpm >= Session.slowest and bpm <= Session.fastest);
        if (n == 0) continue;
        const at = s.time.tempos.items[n - 1].at;
        try expect(at > (if (n > 1) s.time.tempos.items[n - 2].at else 0) and at <= Timeline.longest);
    }
    // Playback knows of all of them.
    try std.testing.expectEqualSlices(Tempo.Step, s.time.tempos.items, s.engine.course().steps);
}

test "no block lies on another one, wherever it is put" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const c = clip(s, 0, 0);
    s.setLength(16);
    const first = try Timeline.add(s, 0, 0, c, 4 * bar);
    try lies(s, 0, &.{.{ 0, 4 * bar, 0 }});
    // In the middle of another one: of that, both ends stay, and go on as before.
    const second = try Timeline.add(s, 0, bar, c, null);
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ bar, bar, 0 }, .{ 2 * bar, 2 * bar, 2 * bar } });
    try expect(blocks(s, 0)[0].id == first and blocks(s, 0)[1].id == second and blocks(s, 0)[2].id != first);
    try expect(blocks(s, 0)[0].leaf == blocks(s, 0)[2].leaf and blocks(s, 0)[0].leaf != blocks(s, 0)[1].leaf);
    try whole(s);
    // Over one end, exactly in the place of one, and over several.
    _ = try Timeline.add(s, 0, bar / 2, c, bar);
    try lies(s, 0, &.{ .{ 0, bar / 2, 0 }, .{ bar / 2, bar, 0 }, .{ bar + bar / 2, bar / 2, bar / 2 }, .{ 2 * bar, 2 * bar, 2 * bar } });
    _ = try Timeline.add(s, 0, bar + bar / 2, c, bar / 2);
    try lies(s, 0, &.{ .{ 0, bar / 2, 0 }, .{ bar / 2, bar, 0 }, .{ bar + bar / 2, bar / 2, 0 }, .{ 2 * bar, 2 * bar, 2 * bar } });
    _ = try Timeline.add(s, 0, 240, c, 3 * bar);
    try lies(s, 0, &.{ .{ 0, 240, 0 }, .{ 240, 3 * bar, 0 }, .{ 3 * bar + 240, bar - 240, 3 * bar + 240 } });
    // No splinters stay.
    _ = try Timeline.add(s, 0, Timeline.shortest - 1, c, 5 * bar);
    try lies(s, 0, &.{.{ Timeline.shortest - 1, 5 * bar, 0 }});
    try whole(s);
    // Nothing goes beyond either end.
    _ = try Timeline.add(s, 0, -500, c, bar);
    _ = try Timeline.add(s, 0, Timeline.longest, c, 9 * bar);
    try equal(0, blocks(s, 0)[0].at);
    try equal(Timeline.longest, Timeline.end(s));
    try whole(s);
    try Timeline.clear(s, .{ .from = 0, .to = Timeline.longest, .first = 0, .last = 99 });
    try expect(Timeline.empty(s) and Timeline.end(s) == 0);
    // What does not belong there is told.
    const i = try s.addTrack(.audio);
    const r = try s.addTrack(.back);
    try failure(error.NeedsAudio, Timeline.add(s, i, 0, c, null));
    try failure(error.NoClips, Timeline.add(s, r, 0, c, null));
    try whole(s);
}
test "the ends of a block can be dragged, as far as its clip goes" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    // This one goes round, so that there is always more of it.
    const id = try Timeline.add(s, 0, 4 * bar, clip(s, 0, 1), null);
    try lies(s, 0, &.{.{ 4 * bar, 2 * bar, 0 }});
    try Timeline.trim(s, id, 4 * bar, 9 * bar);
    try Timeline.trim(s, id, 5 * bar, 9 * bar);
    try lies(s, 0, &.{.{ 5 * bar, 4 * bar, bar }});
    try Timeline.trim(s, id, 3 * bar, 9 * bar);
    try lies(s, 0, &.{.{ 3 * bar, 6 * bar, bar }});
    try Timeline.trim(s, id, -5, 1);
    try lies(s, 0, &.{.{ 0, 3 * bar + Timeline.shortest, 0 }});
    // Its other end stops before it is gone.
    try Timeline.trim(s, id, 99 * bar, 3 * bar + Timeline.shortest);
    try equal(Timeline.shortest, blocks(s, 0)[0].long);
    // Over what is beside it.
    try Timeline.trim(s, id, 0, bar);
    _ = try Timeline.add(s, 0, 2 * bar, clip(s, 0, 0), bar);
    _ = try Timeline.add(s, 0, 3 * bar, clip(s, 0, 0), bar);
    const from = blocks(s, 0)[0].from;
    try Timeline.trim(s, id, blocks(s, 0)[0].at, 3 * bar + 960);
    try equal(2, blocks(s, 0).len);
    try equal([3]i64{ 3 * bar + 960, bar - 960, 960 }, [3]i64{ blocks(s, 0)[1].at, blocks(s, 0)[1].long, blocks(s, 0)[1].from });
    try equal(from, blocks(s, 0)[0].from);
    // And this one plays once, for half a bar.
    const hit = try Timeline.add(s, 2, 4 * bar, clip(s, 2, 2), 8 * bar);
    try lies(s, 2, &.{.{ 4 * bar, bar / 2, 0 }});
    try Timeline.trim(s, hit, bar, 9 * bar);
    try lies(s, 2, &.{.{ 4 * bar, bar / 2, 0 }});
    try Timeline.trim(s, hit, 4 * bar + 480, 4 * bar + 960);
    try lies(s, 2, &.{.{ 4 * bar + 480, 480, 480 }});
    try Timeline.trim(s, hit, 0, 9 * bar);
    try lies(s, 2, &.{.{ 4 * bar, bar / 2, 0 }});
    try whole(s);
}
test "a part of the timeline is cut, moved, copied and put elsewhere" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.addScene(s, 0, 0);
    const there = try Timeline.addScene(s, 1, 2 * bar);
    try equal(Range{ .from = 2 * bar, .to = 4 * bar, .first = 0, .last = 3 }, there);
    // The longest clip decides, and the others go round until then.
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, 2 * bar, 0 } });
    try lies(s, 2, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, 2 * bar, 0 } });
    try failure(error.EmptyScene, Timeline.addScene(s, 9, 0));
    try s.history.mark(s);
    const begin = try Project.essence(alloc, s);
    // Cut at both ends of a range, on the tracks that it has.
    try expect(try Timeline.split(s, .{ .from = 960, .to = 3 * bar, .first = 0, .last = 1 }));
    try lies(s, 1, &.{ .{ 0, 960, 0 }, .{ 960, 2 * bar - 960, 960 }, .{ 2 * bar, bar, 0 }, .{ 3 * bar, bar, bar } });
    try equal(2, blocks(s, 2).len);
    try expect(!try Timeline.split(s, .{ .from = 960, .to = 3 * bar, .first = 0, .last = 1 }));
    try expect(blocks(s, 1)[0].leaf == blocks(s, 1)[1].leaf);
    // What is moved goes over what is there, and leaves a gap.
    const id = blocks(s, 1)[1].id;
    const moved = try Timeline.move(s, .{ .from = 960, .to = 2 * bar, .first = 1, .last = 1 }, bar, 0, false);
    try equal(Range{ .from = bar + 960, .to = 3 * bar, .first = 1, .last = 1 }, moved);
    try lies(s, 1, &.{ .{ 0, 960, 0 }, .{ bar + 960, 2 * bar - 960, 960 }, .{ 3 * bar, bar, bar } });
    try equal(id, blocks(s, 1)[1].id);
    // To another track of its kind, but to no other.
    _ = try Timeline.move(s, moved, 0, -1, true);
    try lies(s, 0, &.{ .{ 0, 960, 0 }, .{ 960, bar, 960 }, .{ bar + 960, 2 * bar - 960, 960 }, .{ 3 * bar, bar, bar } });
    try expect(blocks(s, 0)[2].leaf == blocks(s, 1)[1].leaf and blocks(s, 0)[2].id != id);
    try failure(error.NeedsAudio, Timeline.move(s, moved, 0, 1, true));
    try failure(error.NoTrackThere, Timeline.move(s, .{ .from = 0, .to = bar, .first = 2, .last = 3 }, 0, 1, false));
    // Not further than to the beginning, all of it together.
    const left = try Timeline.move(s, moved, -99 * bar, 0, false);
    try equal(0, left.from);
    try equal(moved.long(), left.to);
    try whole(s);
    while (try s.history.undo(s)) if (try Project.essence(alloc, s) == begin) break;
    try equal(begin, try Project.essence(alloc, s));
    // Once more behind itself, and a scrap goes to another place with its gaps.
    const twice = try Timeline.duplicate(s, .{ .from = bar, .to = 4 * bar, .first = 0, .last = 3 });
    try equal(Range{ .from = 4 * bar, .to = 7 * bar, .first = 0, .last = 3 }, twice);
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, 2 * bar, 0 }, .{ 4 * bar, bar, bar }, .{ 5 * bar, 2 * bar, 0 } });
    try Timeline.clear(s, .{ .from = bar, .to = 2 * bar, .first = 0, .last = 0 });
    const scrap = try Timeline.take(s, .{ .from = 0, .to = 4 * bar, .first = 0, .last = 0 });
    defer Timeline.forget(s, scrap);
    _ = try Timeline.put(s, scrap, 1, bar);
    try lies(s, 1, &.{ .{ 0, bar, 0 }, .{ bar, bar, 0 }, .{ 3 * bar, 2 * bar, 0 }, .{ 5 * bar, 2 * bar, 0 } });
    try failure(error.NeedsAudio, Timeline.put(s, scrap, 2, 0));
    try whole(s);
}
test "blocks show the same until somebody changes one of them" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    const id = try Timeline.add(s, 0, 0, clip(s, 0, 0), 4 * bar);
    _ = try Timeline.split(s, .{ .from = bar, .to = 2 * bar, .first = 0, .last = 0 });
    try s.history.mark(s);
    const steps = s.history.states.items.len;
    const leaf = blocks(s, 0)[0].leaf;
    const second = blocks(s, 0)[1].id;
    try Timeline.show(s, second);
    try expect(s.time.open == second and s.slot().?.clip.id == second);
    try s.history.mark(s);
    // Looking at it changes nothing.
    try equal(steps, s.history.states.items.len);
    try expect(blocks(s, 0)[1].leaf == leaf);
    s.setLength(24);
    s.newSeed();
    const new = blocks(s, 0)[1].leaf;
    try expect(new != leaf and blocks(s, 0)[0].leaf == leaf and blocks(s, 0)[2].leaf == leaf);
    try equal(24, new.slot.steps());
    // The grid still has what it had.
    try equal(16, clip(s, 0, 0).steps());
    try s.history.mark(s);
    try whole(s);
    // What is open shows what is there after Undo as well.
    try expect(try s.history.undo(s));
    try expect(blocks(s, 0)[1].leaf == leaf and s.time.open == second);
    try equal(16, s.slot().?.clip.steps);
    try whole(s);
    try expect(try s.history.redo(s));
    try equal(24, s.slot().?.clip.steps);
    try expect(blocks(s, 0)[1].leaf == new);
    // When it goes, nothing is in the editor until somebody opens something.
    s.removeClip();
    try expect(s.time.open == null and Timeline.find(s, second) == null and s.opened() == null);
    s.show(s.open);
    try expect(s.opened() == clip(s, 0, 0));
    try expect(try s.history.undo(s));
    try lies(s, 0, &.{ .{ 0, bar, 0 }, .{ bar, bar, bar }, .{ 2 * bar, 2 * bar, 2 * bar } });
    // A copy of it is right behind it, and open.
    try Timeline.show(s, id);
    try s.copyClip();
    try expect(s.time.open != id and blocks(s, 0)[1].id == s.time.open and blocks(s, 0)[1].leaf == leaf);
    try equal(bar, blocks(s, 0)[1].at);
    s.show(.{ .strip = 1, .scene = 2 });
    try expect(s.time.open == null and s.time.benches.items.len == 0);
    try whole(s);
}
test "a block with a pattern of its own never sounds like another one that Undo brings back" {
    // Each of them has a number that tells playback what is new. After Undo, two
    // changes of the same clip would have the same one.
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.add(s, 0, 0, clip(s, 0, 0), null);
    try s.history.mark(s);
    try Timeline.show(s, blocks(s, 0)[0].id);
    s.newSeed();
    const one = blocks(s, 0)[0].leaf.slot.body.notes.clip.version;
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    s.nextStyle(1);
    const two = blocks(s, 0)[0].leaf.slot.body.notes.clip.version;
    try expect(one != two and one != clip(s, 0, 0).body.notes.clip.version);
}
test "clips take their knobs along to other tracks of the timeline" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    _ = try s.addTrack(.midi);
    var echo: [2]*Module = undefined;
    for (&echo, 0..) |*m, i| m.* = try s.load(i, .{ .kind = .echo }, null);
    s.show(.{ .strip = 0, .scene = 0 });
    const mix: u8 = for (echo[0].about.params, 0..) |*p, i| {
        if (std.mem.eql(u8, p.name, "MIX")) break @intCast(i);
    } else unreachable;
    const all = s.opened().?.curves();
    _ = all.set(all.place(.{ .id = echo[0].id, .index = mix }, false).?, 0, 0, 4000).?;
    s.commit();
    const c = clip(s, 0, 0);
    // From the grid, from track to track, and by way of a scrap.
    _ = try Timeline.add(s, 1, 0, c, bar);
    _ = try Timeline.add(s, 0, 0, c, bar);
    _ = try Timeline.move(s, .{ .from = 0, .to = bar, .first = 0, .last = 0 }, bar, 1, true);
    const scrap = try Timeline.take(s, .{ .from = 0, .to = bar, .first = 0, .last = 0 });
    defer Timeline.forget(s, scrap);
    _ = try Timeline.put(s, scrap, 1, 2 * bar);
    _ = try Timeline.put(s, scrap, 0, 2 * bar);
    try equal(3, blocks(s, 1).len);
    for (blocks(s, 1)) |*x| try expect(x.leaf.slot.lanes().lookup(.{ .id = echo[1].id, .index = mix }) != null and x.leaf.slot.lanes().lookup(.{ .id = echo[0].id, .index = mix }) == null);
    for (blocks(s, 0)) |*x| try expect(x.leaf.slot.lanes().lookup(.{ .id = echo[0].id, .index = mix }) != null);
    try expect(blocks(s, 0)[0].leaf == blocks(s, 0)[1].leaf);
    // Another copy of the track has knobs of its own, and its blocks share what they
    // shared before.
    try s.history.mark(s);
    try Project.copyTrack(alloc, s, 0);
    try equal(2, blocks(s, 2).len);
    try expect(blocks(s, 2)[0].leaf == blocks(s, 2)[1].leaf and blocks(s, 2)[0].leaf != blocks(s, 0)[0].leaf);
    const lanes = blocks(s, 2)[0].leaf.slot.lanes();
    const k = lanes.knobOf(lanes.from(lanes.firstKnob()).?[0].wheel);
    try expect(k.id != echo[0].id and k.id != echo[1].id and s.homeOf(s.patch.find(k.id).?) == 2);
    try whole(s);
    // Without the device, nothing moves its knobs any more. Undo brings both back.
    try s.history.mark(s);
    s.takeOut(echo[0].id);
    s.prune();
    for (blocks(s, 0)) |*x| try equal(0, x.leaf.slot.lanes().count);
    try expect(blocks(s, 0)[0].leaf == blocks(s, 0)[1].leaf);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    for (blocks(s, 0)) |*x| try expect(x.leaf.slot.lanes().count > 0);
    // And the track goes with all of them.
    try Timeline.show(s, blocks(s, 2)[1].id);
    try s.removeStrip(2);
    try expect(s.time.open == null);
    try whole(s);
}

test "the timeline has a track until the grid takes it, and has it back when somebody says so" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    try expect(!s.follows(0) and !s.astray(0));
    _ = try Timeline.addScene(s, 0, 0);
    // Whoever stands still follows as soon as there is anything.
    for (0..4) |i| try expect(s.follows(i) and s.led(i) and !s.astray(i));
    try b.play(48000);
    try equal(blocks(s, 2)[0].id, s.strips.items[2].current()[0]);
    s.launch(.{ .strip = 2, .scene = 1 });
    try expect(s.astray(2) and s.waits(2) and !s.astray(1));
    try b.play(48000 * 2);
    try equal(clip(s, 2, 1).id(), s.strips.items[2].current()[0]);
    // To stop the clip is not enough.
    s.stop(2);
    try b.play(48000 * 2);
    try expect(s.astray(2) and !s.follows(2));
    try equal(0, s.strips.items[2].current()[0]);
    s.backAll();
    try expect(s.follows(2) and !s.astray(2));
    try whole(s);
    // Where nothing is left, nobody has to go back.
    s.stop(3);
    try Timeline.clear(s, .{ .from = 0, .to = 99 * bar, .first = 3, .last = 3 });
    try expect(!s.astray(3) and !s.follows(3));
    try whole(s);
}
test "marks have names or numbers, stay in order, and the song goes from one to the next" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    try equal(0, try Timeline.mark(s, 8 * bar, .{}));
    try equal(0, try Timeline.mark(s, 4 * bar, .from("Verse")));
    try equal(1, try Timeline.mark(s, 6 * bar, .{}));
    var buf: [8]u8 = undefined;
    for ([_][]const u8{ "Verse", "2", "3" }, 0..) |want, i| try text(want, Timeline.markName(s, i, &buf));
    try equal(0, try Timeline.mark(s, 4 * bar, .from("Chorus")));
    try equal(3, s.time.marks.items.len);
    try equal(2, Timeline.moveMark(s, 0, 9 * bar));
    try text("Chorus", Timeline.markName(s, 2, &buf));
    try equal(1, Timeline.moveMark(s, 2, 8 * bar));
    try equal(2, s.time.marks.items.len);
    try equal(0, Timeline.nextMark(s, 0, 1).?);
    try equal(1, Timeline.nextMark(s, 6 * bar, 1).?);
    try equal(null, Timeline.nextMark(s, 8 * bar, 1));
    try equal(1, Timeline.nextMark(s, 8 * bar + 1, -1).?);
    try equal(null, Timeline.nextMark(s, 6 * bar, -1));
    // As long as nothing plays, the song begins there next time. Then it goes there
    // with the next bar.
    Timeline.go(s, 6 * bar);
    try equal(6 * bar, s.time.start);
    try b.play(4800);
    try equal(6 * bar + 192, Timeline.place(s));
    Timeline.go(s, 8 * bar);
    try equal(6 * bar, s.time.start);
    try b.play(per * bar);
    try equal(8 * bar + 192, Timeline.place(s));
    while (s.time.marks.items.len < Timeline.most_marks) _ = try Timeline.mark(s, @intCast(100 * bar + s.time.marks.items.len), .{});
    try failure(error.TooManyMarks, Timeline.mark(s, 50 * bar, .{}));
    Timeline.unmark(s, 0);
    try whole(s);
}

test "a song comes back from its file with all that lies on its timeline" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    const bare = try Project.write(alloc, s);
    defer alloc.free(bare);
    // Whoever has an older program can still open a song without one.
    try expect(std.mem.startsWith(u8, bare, "{\"symbiosis\":5,"));
    _ = try Timeline.addScene(s, 0, 0);
    _ = try Timeline.addScene(s, 2, 4 * bar);
    _ = try Timeline.duplicate(s, .{ .from = bar, .to = 6 * bar, .first = 0, .last = 2 });
    try Timeline.show(s, blocks(s, 1)[1].id);
    s.newSeed();
    s.opened().?.name = .from("Special");
    s.commit();
    _ = try Timeline.mark(s, 4 * bar, .from("Verse \"A\""));
    _ = try Timeline.mark(s, 6 * bar, .{});
    Timeline.repeat(s, 6 * bar, 2 * bar);
    Timeline.toggleLoop(s);
    s.time.punch = true;
    Timeline.begin(s, bar);
    s.stop(3);
    const written = try Project.write(alloc, s);
    defer alloc.free(written);
    try expect(std.mem.startsWith(u8, written, "{\"symbiosis\":6,"));
    const t = try Project.read(alloc, 48000, written);
    defer t.destroy();
    try whole(t);
    const again = try Project.write(alloc, t);
    defer alloc.free(again);
    // All but the plug-ins' own numbers, of which there are none here.
    try text(written, again);
    for (s.strips.items, t.strips.items, 0..) |*x, *y, i| {
        try equal(x.line.items.len, y.line.items.len);
        try equal(s.follows(i), t.follows(i));
        for (x.line.items, y.line.items) |*p, *q| try expect(p.at == q.at and p.long == q.long and p.from == q.from);
        var one = try Timeline.leavesOf(alloc, x.line.items);
        defer one.deinit(alloc);
        var two = try Timeline.leavesOf(alloc, y.line.items);
        defer two.deinit(alloc);
        try equal(one.count(), two.count());
    }
    try expect(!t.follows(3) and t.strips.items[3].away);
    try equal(s.time.loop, t.time.loop);
    try equal(bar, t.time.start);
    try expect(t.time.punch and t.time.marks.items.len == 2);
    // The engine knows the loop already.
    try expect(@as(@TypeOf(t.engine).Loop, @bitCast(t.engine.loop.load(.monotonic))).on());
    // What is selected and where Play begins is not the song.
    const now = try Project.essence(alloc, s);
    Timeline.begin(s, 3 * bar);
    s.back(3);
    s.show(.{ .strip = 0, .scene = 2 });
    try equal(now, try Project.essence(alloc, s));
    try Timeline.trim(s, blocks(s, 0)[0].id, 0, bar);
    try expect(now != try Project.essence(alloc, s));
}
test "a file that says something impossible about the timeline is refused" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.addScene(s, 0, 0);
    _ = try Timeline.addScene(s, 1, 2 * bar);
    const good = try Project.write(alloc, s);
    defer alloc.free(good);
    const line = "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"from\":0},{\"clip\":1,\"at\":7680,\"long\":7680,\"from\":0}]";
    try expect(std.mem.count(u8, good, line) == 4);
    const cases = [_]struct { []const u8, bool }{
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"edges\":{\"up\":-1}},{\"clip\":1,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"edges\":{\"down\":7681}},{\"clip\":1,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"edges\":{\"up\":5000,\"down\":3000}},{\"clip\":1,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"edges\":{\"up\":240,\"blend\":240}},{\"clip\":1,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[]", true },
        .{ "\"blocks\":[{\"clip\":1,\"at\":0,\"long\":7680}]", true },
        .{ "\"blocks\":[{\"clip\":2,\"at\":0,\"long\":7680},{\"clip\":0,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":-1,\"long\":7680},{\"clip\":0,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7681},{\"clip\":0,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":7680,\"long\":7680},{\"clip\":0,\"at\":0,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":0},{\"clip\":0,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"from\":-1},{\"clip\":0,\"at\":7680,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680},{\"clip\":0,\"at\":7680,\"long\":9223372036854775807}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680},{\"clip\":0,\"at\":38392321,\"long\":7680}]", false },
        .{ "\"blocks\":[{\"clip\":0,\"at\":0,\"long\":7680,\"from\":9223372036854775807},{\"clip\":0,\"at\":7680,\"long\":7680}]", false },
    };
    for (cases) |x| {
        const at = std.mem.find(u8, good, line).?;
        const bad = try std.mem.concat(alloc, u8, &.{ good[0..at], x[0], good[at + line.len ..] });
        defer alloc.free(bad);
        errdefer std.debug.print("{s}\n", .{x[0]});
        const clips = std.mem.count(u8, x[0], "\"at\"");
        // Two clips for fewer blocks make no sense either.
        if (Project.read(alloc, 48000, bad)) |t| {
            defer t.destroy();
            try expect(x[1] and clips >= 2);
        } else |e| try expect(e == error.NotAProject and (!x[1] or clips < 2));
    }
    // A loop, a mark or a start from nowhere is brought back into the song.
    const road = "\"start\":0,\"loop\":[0,15360],\"looping\":false,\"punch\":false,\"marks\":[]";
    const at = std.mem.find(u8, good, road).?;
    const odd = try std.mem.concat(alloc, u8, &.{ good[0..at], "\"start\":-7,\"loop\":[99999999999,-4],\"looping\":true,\"punch\":false,\"marks\":[{\"at\":-1},{\"at\":960,\"name\":\"B\"},{\"at\":960},{\"at\":0}]", good[at + road.len ..] });
    defer alloc.free(odd);
    const t = try Project.read(alloc, 48000, odd);
    defer t.destroy();
    try whole(t);
    try expect(t.time.start == 0 and t.time.marks.items.len == 2);
}
test "the song gets another tempo from a place on, which can be moved, turned and taken away" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    try equal(1, try Timeline.addTempo(s, 4 * bar, 90));
    try equal(1, try Timeline.addTempo(s, 2 * bar, 174.256));
    try equal(3, try Timeline.addTempo(s, 5 * bar, 1000));
    // Where one is already, that one gets it, and at the beginning there is always one.
    try equal(2, try Timeline.addTempo(s, 4 * bar, 91));
    try equal(0, try Timeline.addTempo(s, 0, 100));
    try equal(0, try Timeline.addTempo(s, -5, 101));
    const all = struct {
        fn f(x: *const Session, want: []const [2]f64) !void {
            try whole(x);
            try equal(want.len, x.time.tempos.items.len);
            for (want, x.time.tempos.items, 1..) |w, t, n| try equal(w, [2]f64{ @floatFromInt(t.at), Timeline.tempoOf(x, n) });
        }
    }.f;
    try all(s, &.{ .{ 2 * bar, 174.26 }, .{ 4 * bar, 91 }, .{ 5 * bar, Session.fastest } });
    try equal(101, Timeline.tempoOf(s, 0));
    for ([_]i64{ 0, 2 * bar - 1, 2 * bar, 5 * bar, 99 * bar }, [_]usize{ 0, 0, 1, 3, 3 }) |tick, n| try equal(n, Timeline.tempoAt(s, tick));
    // It stays between its neighbors.
    Timeline.moveTempo(s, 2, 9 * bar);
    Timeline.moveTempo(s, 1, -bar);
    try all(s, &.{ .{ Timeline.shortest, 174.26 }, .{ 5 * bar - Timeline.shortest, 91 }, .{ 5 * bar, Session.fastest } });
    // Each step can be taken back, and playback hears of that.
    try s.history.mark(s);
    Timeline.dropTempo(s, 2);
    Timeline.setTempo(s, 1, 60.5);
    try s.history.mark(s);
    try all(s, &.{ .{ Timeline.shortest, 60.5 }, .{ 5 * bar, Session.fastest } });
    try expect(try s.history.undo(s));
    try all(s, &.{ .{ Timeline.shortest, 174.26 }, .{ 5 * bar - Timeline.shortest, 91 }, .{ 5 * bar, Session.fastest } });
    try expect(try s.history.redo(s));
    try all(s, &.{ .{ Timeline.shortest, 60.5 }, .{ 5 * bar, Session.fastest } });
    // Nothing happens with those that are not there.
    for ([_]usize{ 0, 3, 99 }) |n| {
        Timeline.dropTempo(s, n);
        Timeline.moveTempo(s, n, bar);
    }
    for ([_]usize{ 3, 99 }) |n| Timeline.setTempo(s, n, 60);
    try all(s, &.{ .{ Timeline.shortest, 60.5 }, .{ 5 * bar, Session.fastest } });
    // The one that somebody turns or taps is that where the song would begin.
    Timeline.begin(s, 6 * bar);
    try equal(2, Timeline.tempoHere(s));
    // There is room for many of them, but not for any number.
    while (s.time.tempos.items.len < Tempo.most) _ = try Timeline.addTempo(s, Timeline.longest - @as(i64, @intCast(s.time.tempos.items.len)) * bar, 70);
    try failure(error.TooManyTempos, Timeline.addTempo(s, 7 * bar, 70));
    _ = try Timeline.addTempo(s, 5 * bar, 70);
    try whole(s);
}
test "tempos are in the file of the song, which stays one for older programs without them" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    const plain = try Project.write(alloc, s);
    defer alloc.free(plain);
    // An older program wants a number without a point.
    try expect(std.mem.startsWith(u8, plain, "{\"symbiosis\":5,\"tempo\":120,"));
    Timeline.setTempo(s, 0, 98.55);
    const odd = try Project.write(alloc, s);
    defer alloc.free(odd);
    try expect(std.mem.startsWith(u8, odd, "{\"symbiosis\":9,\"tempo\":98.55,"));
    Timeline.setTempo(s, 0, 99);
    _ = try Timeline.addTempo(s, 4 * bar, 140.1);
    _ = try Timeline.addTempo(s, 6 * bar + 7, 60);
    const written = try Project.write(alloc, s);
    defer alloc.free(written);
    const turns = "\"tempos\":[{\"at\":15360,\"bpm\":140.1},{\"at\":23047,\"bpm\":60}]";
    const at = std.mem.find(u8, written, turns) orelse return error.TestExpectedEqual;
    for ([_][]const u8{ odd, written }) |x| {
        const t = try Project.read(alloc, 48000, x);
        defer t.destroy();
        try whole(t);
        const again = try Project.write(alloc, t);
        defer alloc.free(again);
        try text(x, again);
    }
    const now = try Project.essence(alloc, s);
    Timeline.setTempo(s, 2, 60.01);
    try expect(now != try Project.essence(alloc, s));
    // What makes no sense there becomes something that does.
    const wild = try std.mem.concat(alloc, u8, &.{ written[0..at], "\"tempos\":[{\"at\":-5,\"bpm\":70},{\"at\":7680,\"bpm\":1e30},{\"at\":960,\"bpm\":-3},{\"at\":7680,\"bpm\":80},{\"at\":999999999999,\"bpm\":80}]", written[at + turns.len ..] });
    defer alloc.free(wild);
    const t = try Project.read(alloc, 48000, wild);
    defer t.destroy();
    try whole(t);
}
test "a copy for an export follows the tempos of the timeline, and a clip of the grid has the one of now" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.addScene(s, 0, 0);
    _ = try Timeline.addScene(s, 2, bar);
    _ = try Timeline.addTempo(s, bar + 500, 61);
    _ = try Timeline.addTempo(s, 2 * bar, 188.5);
    const Bounce = @import("bounce.zig");
    const seconds = (@as(f64, bar + 500) / 120 + @as(f64, bar - 500) / 61 + @as(f64, bar) / 188.5) / 16;
    try std.testing.expectApproxEqAbs(seconds, Bounce.long(s, &.{.{ .from = 0, .ticks = 3 * bar }}), 0.000001);
    try std.testing.expectApproxEqAbs(@as(f64, bar) / 120 / 16, Bounce.long(s, &.{.{ .scene = 0, .ticks = bar }}), 0.000001);
    Timeline.begin(s, 2 * bar);
    try std.testing.expectApproxEqAbs(@as(f64, bar) / 188.5 / 16, Bounce.long(s, &.{.{ .scene = 0, .ticks = bar }}), 0.000001);
    Timeline.begin(s, 0);
    const copy = try Project.fork(alloc, s, 48000);
    var other = Band{ .s = copy };
    defer other.deinit();
    copy.engine.sending.store(true, .release);
    try whole(copy);
    const frames: usize = @intFromFloat(seconds * 48000);
    try b.play(frames);
    try other.play(frames);
    try std.testing.expectApproxEqAbs(3 * bar, s.engine.place().?, 0.07);
    try expect(b.heard.items.len > 50);
    try std.testing.expectEqualSlices(Heard, b.heard.items, other.heard.items);
    for (b.sound.items, other.sound.items) |x, y| try equal(x, y);
}
test "the metronome comes along with the song, but is no change of it" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    const before = try Project.essence(alloc, s);
    Timeline.toggleClick(s);
    for (0..5) |_| Timeline.nextCount(s);
    Timeline.setClick(s, -9);
    const now = Timeline.Click{ .on = true, .bars = 2, .level = -9 };
    try equal(now, s.time.click);
    try equal(before, try Project.essence(alloc, s));
    // Playback knows, and one step back has nothing to do with that.
    try expect(s.engine.click.on.load(.monotonic));
    try std.testing.expectApproxEqAbs(0.3548, @as(f32, @bitCast(s.engine.click.gain.load(.monotonic))), 0.001);
    Timeline.toggleLoop(s);
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try expect(!s.time.loop.on);
    try equal(now, s.time.click);
    const said = try Project.write(alloc, s);
    defer alloc.free(said);
    {
        const again = try Project.read(alloc, 48000, said);
        defer again.destroy();
        try equal(now, again.time.click);
        // Another version of the song has none of its own.
        s.time.click.level = 3;
        try s.stand(again, false);
        try equal(3, s.time.click.level);
        try expect(s.engine.click.on.load(.monotonic));
    }
    // What nobody can choose is brought back to what there is.
    const good = "\"click\":true,\"count\":2,\"click_level\":-9";
    const at = std.mem.find(u8, said, good).?;
    const odd = try std.mem.concat(alloc, u8, &.{ said[0..at], "\"click\":true,\"count\":200,\"click_level\":-100", said[at + good.len ..] });
    defer alloc.free(odd);
    const t = try Project.read(alloc, 48000, odd);
    defer t.destroy();
    try equal(Timeline.Click{ .on = true, .bars = 2, .level = -24 }, t.time.click);
}
test "a copy for an export plays the timeline to the last bit as the song does" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.addScene(s, 0, 0);
    _ = try Timeline.addScene(s, 2, bar);
    _ = try Timeline.addScene(s, 1, 3 * bar);
    try Timeline.trim(s, blocks(s, 2)[0].id, 960, bar);
    Timeline.repeat(s, 2 * bar, 4 * bar);
    Timeline.toggleLoop(s);
    Timeline.begin(s, bar / 2);
    const copy = try Project.fork(alloc, s, 48000);
    var other = Band{ .s = copy };
    defer other.deinit();
    copy.engine.sending.store(true, .release);
    try whole(copy);
    try b.play(per * bar * 6);
    try other.play(per * bar * 6);
    try equal(b.heard.items.len, other.heard.items.len);
    try expect(b.heard.items.len > 100);
    for (b.heard.items, other.heard.items) |x, y| try equal(x, y);
    var loud: f32 = 0;
    for (b.sound.items, other.sound.items) |x, y| {
        try equal(x, y);
        loud = @max(loud, @reduce(.Max, @abs(x)));
    }
    try expect(loud > 0.1);
}
test "what was played in the grid sounds the same from the timeline" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    var prng = std.Random.DefaultPrng.init(5);
    const r = prng.random();
    try s.history.mark(s);
    const steps = s.history.states.items.len;
    // WRITE waits for the song.
    Chronicle.toggle(s);
    try expect(s.chronicle.state == .waits);
    try b.rest(4800);
    try expect(s.chronicle.state == .waits and Timeline.empty(s));
    b.anew();
    s.launchScene(0);
    var frames: usize = 0;
    for (0..14) |_| {
        const n = r.intRangeAtMost(usize, 10_000, per * bar);
        try b.play(n);
        frames += n;
        const i = r.uintLessThan(usize, 4);
        switch (r.uintLessThan(usize, 5)) {
            0 => s.stop(i),
            1 => s.launchScene(r.uintLessThan(usize, 3)),
            else => s.launch(.{ .strip = i, .scene = r.uintLessThan(usize, 3) }),
        }
    }
    try expect(s.chronicle.state == .writes and Timeline.empty(s));
    try b.play(12_345);
    frames += 12_345;
    b.s.engine.playing.store(false, .release);
    try b.rest(4800);
    // It is there as soon as the song stands still, and nobody has to go back to it.
    try expect(s.chronicle.state == .off and s.chronicle.news and !Timeline.empty(s));
    try whole(s);
    try equal(steps + 1, s.history.states.items.len);
    for (0..4) |i| try expect(blocks(s, i).len == 0 or s.follows(i));
    const heard = try alloc.dupe(Heard, b.heard.items);
    defer alloc.free(heard);
    const sound = try alloc.dupe(Pair, b.sound.items);
    defer alloc.free(sound);
    try b.stop();
    b.anew();
    try b.play(frames);
    b.s.engine.playing.store(false, .release);
    try b.rest(4800);
    try equal(heard.len, b.heard.items.len);
    try expect(heard.len > 200);
    // The last tick is not a whole one.
    const end: usize = @intCast(Timeline.end(s) * per);
    try expect(end <= frames and frames - end < per);
    for (heard, b.heard.items) |x, y| if (x.frame < end) try equal(x, y) else try expect(!x.on and !y.on);
    var worst: f32 = 0;
    for (sound[0..end], b.sound.items[0..end]) |x, y| worst = @max(worst, @reduce(.Max, @abs(x - y)));
    try expect(worst < 1e-5);
    // All of it goes with one step.
    try expect(try s.history.undo(s));
    try expect(Timeline.empty(s));
    try whole(s);
}
test "a performance goes over what is there, and with PUNCH only inside of the loop" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    for (0..2) |i| _ = try Timeline.add(s, i, 0, clip(s, i, 2), 9 * bar);
    try s.history.mark(s);
    Timeline.repeat(s, 2 * bar, 4 * bar);
    s.time.punch = true;
    Chronicle.toggle(s);
    s.launch(.{ .strip = 0, .scene = 0 });
    s.launch(.{ .strip = 2, .scene = 2 });
    try b.play(per * bar * 3 + 100);
    // It can be seen while it is still written.
    try equal(0, s.chronicle.played(s, 0).len);
    const now = s.chronicle.playing(s, 0).?;
    try expect(now.at == 2 * bar and now.end() == 3 * bar + 4);
    // The first track stops with the next bar, which is where the loop ends.
    s.stop(0);
    try b.play(per * bar);
    try equal(1, s.chronicle.played(s, 0).len);
    // Nobody hears it before the performance is over, but it is a part of the song
    // for whoever saves that now.
    try lies(s, 0, &.{.{ 0, 9 * bar, 0 }});
    const early = try Project.write(alloc, s);
    defer alloc.free(early);
    const t = try Project.read(alloc, 48000, early);
    defer t.destroy();
    try lies(t, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, 2 * bar, 2 * bar }, .{ 4 * bar, 5 * bar, 4 * bar } });
    try b.stop();
    try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 2 * bar, 2 * bar, 2 * bar }, .{ 4 * bar, 5 * bar, 4 * bar } });
    try expect(blocks(s, 0)[0].leaf == blocks(s, 0)[2].leaf and blocks(s, 0)[1].leaf != blocks(s, 0)[2].leaf);
    // The other one has not been touched. The hit was over long before the loop.
    try lies(s, 1, &.{.{ 0, 9 * bar, 0 }});
    try equal(0, blocks(s, 2).len);
    try whole(s);
}
test "while the timeline goes round, what was played last counts" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    Timeline.repeat(s, 0, 2 * bar);
    Timeline.toggleLoop(s);
    Chronicle.toggle(s);
    s.launchScene(0);
    try b.play(per * bar + 5000);
    s.launchScene(1);
    try b.play(per * bar);
    // The second round has just begun.
    try equal(5000 / per, Timeline.place(s));
    try b.play(per * bar);
    s.stop(1);
    try b.play(per * bar);
    try b.stop();
    try whole(s);
    // One went on into the third round, and the other one stopped with the second.
    for (blocks(s, 0)) |*x| try expect(Timeline.same(&x.leaf.slot, clip(s, 0, 1)));
    try equal(2 * bar, Timeline.end(s));
    try lies(s, 1, &.{.{ 200, 2 * bar - 200, 200 }});
}
test "WRITE can end while the song goes on, and the grid keeps the tracks until somebody goes back" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    s.launchScene(0);
    try b.play(4800);
    Chronicle.toggle(s);
    try b.play(per * bar);
    // What played already when it began counts from there.
    s.launch(.{ .strip = 0, .scene = 1 });
    try b.play(per * bar);
    Chronicle.toggle(s);
    try b.play(per * bar);
    try expect(s.chronicle.state == .off and s.chronicle.news);
    for (0..4) |i| try expect(s.astray(i));
    try equal(2, blocks(s, 0).len);
    try expect(blocks(s, 0)[0].at > 0 and blocks(s, 0)[0].at <= 200 and blocks(s, 0)[0].origin() == 0);
    // The new one began with the next bar.
    try expect(blocks(s, 0)[1].at == 2 * bar and blocks(s, 0)[1].from == 0);
    const last = 4800 + 2 * per * bar;
    for (0..4) |i| {
        const x = blocks(s, i)[blocks(s, i).len - 1];
        try expect(@abs(x.end() * per - last) < 2000);
    }
    s.backAll();
    for (0..4) |i| try expect(!s.astray(i));
    try b.play(per * bar);
    try whole(s);
    // Pressed twice before the song begins, nothing happens at all.
    try b.stop();
    const before = try Project.essence(alloc, s);
    Chronicle.toggle(s);
    Chronicle.toggle(s);
    try b.play(48000);
    try expect(s.chronicle.state == .off);
    try equal(before, try Project.essence(alloc, s));
}
test "clips change, tracks go, and Undo works while a performance is written" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    Chronicle.toggle(s);
    s.launchScene(0);
    try b.play(per * bar / 2);
    // What plays is written as it is when it ends.
    s.show(.{ .strip = 0, .scene = 0 });
    s.newSeed();
    try s.history.mark(s);
    const seed = s.slot().?.seed;
    try b.play(per * bar);
    s.launch(.{ .strip = 0, .scene = 1 });
    try b.play(per * bar);
    // The clip is gone, but not from the timeline.
    s.show(.{ .strip = 0, .scene = 0 });
    s.removeClip();
    try s.history.mark(s);
    try s.removeStrip(1);
    try s.history.mark(s);
    try b.play(per * bar);
    try equal(1, try Session.Groups.move(s, 0, .{ .before = 2 }));
    try b.play(per * bar);
    try expect(try s.history.undo(s) and try s.history.undo(s) and try s.history.undo(s) and try s.history.undo(s));
    try b.play(4800);
    try expect(try s.history.redo(s) and try s.history.redo(s) and try s.history.redo(s));
    try b.stop();
    try expect(s.chronicle.state == .off);
    try whole(s);
    var found = false;
    for (s.strips.items) |*x| for (x.line.items) |*y| if (y.leaf.slot.body == .notes and y.leaf.slot.body.notes.seed == seed) {
        found = true;
    };
    try expect(found);
}
test "a song that is left while somebody writes has all that was played until then" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    Chronicle.toggle(s);
    s.launchScene(1);
    try b.play(3 * per * bar + 7);
    // A file has it already, with whatever somebody has changed in the clip by now.
    s.show(.{ .strip = 0, .scene = 1 });
    s.setLength(16);
    s.opened().?.name = .from("Changed on the way");
    const until = try Project.write(alloc, s);
    defer alloc.free(until);
    const copy = try Project.fork(alloc, s, 48000);
    defer copy.destroy();
    Chronicle.settle(s);
    try expect(s.chronicle.state == .off);
    try lies(s, 0, &.{.{ 0, 3 * bar, 0 }});
    try whole(s);
    const again = try Project.read(alloc, 48000, until);
    defer again.destroy();
    for ([_]*Session{ again, copy }) |o| for (0..4) |i| {
        try equal(blocks(s, i).len, blocks(o, i).len);
        for (blocks(s, i), blocks(o, i)) |*x, *y| {
            try equal([3]i64{ x.at, x.long, x.from }, [3]i64{ y.at, y.long, y.from });
            try equal(x.leaf.slot.length(), y.leaf.slot.length());
            try std.testing.expectEqualStrings(x.leaf.slot.name.text(), y.leaf.slot.name.text());
        }
    };
    try std.testing.expectEqualStrings("Changed on the way", blocks(again, 0)[0].leaf.slot.name.text());
    // What plays once is over by then.
    s.stopAll();
    try b.stop();
    s.time.start = 0;
    Timeline.tell(s);
    Chronicle.toggle(s);
    s.launchScene(2);
    try b.play(3 * per * bar + 7);
    const other = try Project.write(alloc, s);
    defer alloc.free(other);
    Chronicle.settle(s);
    const third = try Project.read(alloc, 48000, other);
    defer third.destroy();
    try lies(s, 2, &.{.{ 0, bar / 2, 0 }});
    for (0..4) |i| {
        try equal(blocks(s, i).len, blocks(third, i).len);
        for (blocks(s, i), blocks(third, i)) |*x, *y| try equal([3]i64{ x.at, x.long, x.from }, [3]i64{ y.at, y.long, y.from });
    }
}
test "what is recorded in a performance comes onto the timeline once it is there" {
    const other = @import("recorder_tests.zig");
    const Recorder = @import("recorder.zig");
    var r = try other.Rig.init();
    defer r.deinit();
    const s = r.s;
    const player = other.Rig.player;
    const track = other.Rig.track;
    Chronicle.toggle(s);
    s.launch(.{ .strip = player, .scene = 0 });
    try s.press(.{ .strip = track, .scene = 1 });
    try r.render(other.bar + 30_000);
    try expect(s.chronicle.on());
    // It ends with the second bar, and plays from then on.
    try s.press(.{ .strip = track, .scene = 1 });
    try r.render(2 * other.bar);
    // This one comes to nothing, since the song stops right away.
    try s.press(.{ .strip = track, .scene = 2 });
    try r.render(other.bar - 30_000 + 100);
    s.engine.playing.store(false, .release);
    try r.render(48_000);
    try expect(!s.chronicle.on() and Recorder.running(s, track) == null);
    try whole(s);
    const line = blocks(s, track);
    try expect(line.len >= 1 and line[0].at == 0 and line[0].from == 0);
    // Where it was recorded, it plays the same.
    try expect(line[0].leaf.slot.body.sound.comp.first() == r.at(1).?.body.sound.comp.first());
    try other.same(r.noise[0 .. 2 * other.bar], line[0].leaf.slot.body.sound.comp.first().?.frames);
    try expect(try s.history.undo(s));
    try whole(s);
}

/// The next note of the open track, from the keys.
fn key(b: *const Band, on: bool, pitch: u7) void {
    _ = b.s.engine.inbox.push(.{ .time = b.done, .port = 0, .channel = 0, .on = on, .pitch = pitch, .velocity = 100 });
}
test "keys and knobs go into the block that plays, and into no other one" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.engine.tempo.store(120, .monotonic);
    s.ports[0] = .from("Keys");
    const m = try s.load(0, .{ .kind = .echo }, null);
    const mix = for (m.about.params, 0..) |*p, i| {
        if (std.mem.eql(u8, p.name, "MIX")) break i;
    } else unreachable;
    s.setLength(16);
    if (s.slot().?.clip.sequencer) s.toggleSequencer();
    s.stop(0);
    s.engine.playing.store(false, .release);
    _ = try Timeline.add(s, 0, 0, clip(s, 0, 0), 4 * bar);
    _ = try Timeline.split(s, .{ .from = bar, .to = 2 * bar + 960, .first = 0, .last = 0 });
    const leaf = blocks(s, 0)[0].leaf;
    s.setMode(0, .touch);
    try s.history.mark(s);
    var b = Band{ .s = s };
    defer b.heard.deinit(alloc);
    defer b.sound.deinit(alloc);
    // Whoever records with a block open plays along with the timeline.
    s.launch(.{ .strip = 0, .scene = 0 });
    try Timeline.show(s, blocks(s, 0)[0].id);
    try s.record();
    try expect(s.capture and s.follows(0) and s.engine.playing.load(.monotonic));
    try b.play(per * (bar + 1920));
    key(&b, true, 65);
    try b.play(per * 240);
    key(&b, false, 65);
    const k = Hands.Knob{ .id = m.id, .index = @intCast(mix) };
    Hands.hold(s, k, null);
    for (1..11) |i| {
        Hands.turn(s, k, @as(f32, @floatFromInt(i)) / 10);
        try b.play(per * 48);
        _ = Hands.follow(s);
    }
    try expect(s.hands.writing());
    Hands.leave(s, k);
    try b.play(per * 240);
    try b.stop();
    try s.history.mark(s);
    try whole(s);
    const line = blocks(s, 0);
    try expect(line[0].leaf == leaf and line[2].leaf == leaf and line[1].leaf != leaf);
    const c = &line[1].leaf.slot.body.notes.clip;
    errdefer for (c.notes()) |n| std.debug.print("{d}: {d} for {d}\n", .{ n.start, n.pitch, n.length });
    try equal(1, c.count);
    try expect(c.notes()[0].pitch == 65 and c.notes()[0].start == 1920);
    const curve = c.curves.of(c.curves.lookup(k).?);
    try expect(curve.len >= 2 and curve[0].at >= 1920);
    // The knob itself stays where it was, and one step takes back what came at once.
    try expect(!s.hands.writing());
    while (blocks(s, 0)[1].leaf != leaf) try expect(try s.history.undo(s));
    try whole(s);
}
test "the takes of a block are listened to and put together there" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    const Takes = Session.Takes;
    const id = try Timeline.add(s, 2, bar, clip(s, 2, 0), null);
    _ = try Timeline.duplicate(s, .{ .from = bar, .to = 3 * bar, .first = 2, .last = 2 });
    try Timeline.show(s, id);
    const c = s.sound().?;
    try Takes.do(s, .listen);
    try expect(Takes.heard(s) != null);
    try b.rest(4800);
    // The song goes to where it is.
    try expect(s.engine.playing.load(.monotonic) and s.strips.items[2].current()[0] == id);
    try Takes.do(s, .listen);
    try expect(Takes.heard(s) == null);
    try b.stop();
    try failure(error.OnlyInGrid, s.recordTakes());
    // A sound of what is heard takes the place of the takes.
    c.comp.first().?.refs += 1;
    _ = try c.comp.add(.{ .sound = c.comp.first(), .from = 480 });
    s.commit();
    try s.history.mark(s);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Recordings", .{tmp.sub_path});
    defer alloc.free(folder);
    s.recorder.io = std.testing.io;
    s.recorder.folder = folder;
    try Takes.do(s, .flatten);
    try expect(s.time.open == id and s.sound().?.comp.count == 1);
    try equal(1, blocks(s, 2)[1].leaf.slot.body.sound.comp.count);
    try expect(blocks(s, 2)[0].leaf != blocks(s, 2)[1].leaf);
    try whole(s);
    try expect(try s.history.undo(s));
    try equal(2, s.sound().?.comp.count);
    try whole(s);
}
test "another version of the song has a timeline of its own, and what is open stays open" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.addScene(s, 0, 0);
    _ = try Timeline.addScene(s, 0, 2 * bar);
    const written = try Project.write(alloc, s);
    defer alloc.free(written);
    try Timeline.clear(s, .{ .from = 0, .to = 2 * bar, .first = 0, .last = 1 });
    _ = try Timeline.mark(s, bar, .{});
    try b.play(per * bar + 77);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/old.symbiosis", .{tmp.sub_path});
    defer alloc.free(path);
    try Project.save(io, alloc, path, written);
    const other = try Project.loadNear(io, alloc, 48000, path, s);
    try whole(other);
    // Its blocks have numbers that this one does not know.
    for (other.strips.items) |*x| for (x.line.items) |*y| try expect(Timeline.find(s, y.id) == null);
    try s.stand(other, false);
    // Now `other` is the song that waits.
    try whole(s);
    try equal(2, blocks(s, 0).len);
    try equal(1, blocks(other, 0).len);
    try b.play(4800);
    for (0..4) |i| try expect(s.follows(i) and s.strips.items[i].current()[0] == blocks(s, i)[0].id);
    try equal(bar + (77 + 4800) / per, Timeline.place(s));
    try s.stand(other, true);
    other.destroy();
    try whole(s);
    try equal(1, blocks(s, 0).len);
    try b.play(4800);
    try equal(0, s.strips.items[0].current()[0]);
}
test "a comparison says what is different on the timeline" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const says = struct {
        fn f(x: std.mem.Allocator, old: []const u8, new: []const u8, brief: []const u8, lines: []const []const u8) !void {
            const report = try Compare.compare(x, &try Compare.read(x, old), &try Compare.read(x, new));
            errdefer {
                std.debug.print("{s}\n", .{report.brief});
                for (report.lines) |*l| std.debug.print("  {s}: {s}\n", .{ l.name, l.text });
            }
            try text(brief, report.brief);
            try equal(lines.len, report.lines.len);
            for (lines, report.lines) |p, *q| try text(p, q.text);
        }
    }.f;
    const none = try Project.sketch(a, s);
    _ = try Timeline.addScene(s, 0, 0);
    const one = try Project.sketch(a, s);
    try says(a, none, one, "Timeline of 4 tracks", &@as([4][]const u8, @splat("Timeline: 1 clip new")));
    _ = try Timeline.move(s, .{ .from = 0, .to = 2 * bar, .first = 1, .last = 1 }, bar, 0, false);
    _ = try Timeline.add(s, 1, 0, clip(s, 1, 0), bar);
    const two = try Project.sketch(a, s);
    try says(a, one, two, "Timeline of MIDI", &.{"Timeline: 1 clip changed, 1 clip new"});
    try says(a, two, one, "Timeline of MIDI", &.{"Timeline: 1 clip changed, 1 clip gone"});
    // What plays and where Play begins says nothing about the song.
    Timeline.begin(s, bar);
    s.stopAll();
    const same = try Project.sketch(a, s);
    try says(a, two, same, Compare.nothing, &.{});
    _ = try Timeline.mark(s, bar, .{});
    Timeline.toggleLoop(s);
    const marked = try Project.sketch(a, s);
    try says(a, two, marked, "Marks", &.{ "The loop of the timeline", "Marks: 0 → 1" });
    _ = try Timeline.addTempo(s, 4 * bar, 90.5);
    _ = try Timeline.addTempo(s, 5 * bar, 91);
    const fast = try Project.sketch(a, s);
    try says(a, marked, fast, "Tempo changes", &.{ "From bar 5 on, the tempo is 90.5", "From bar 6 on, the tempo is 91" });
    Timeline.setTempo(s, 1, 92);
    Timeline.dropTempo(s, 2);
    try says(a, fast, try Project.sketch(a, s), "Tempo changes", &.{ "From bar 5 on, the tempo is 92, and not 90.5", "At bar 6, the tempo does not change any more" });
}

test "whatever somebody does on the timeline, and takes back, all of it stays whole" {
    for (0..6) |seed| try deeds(seed, if (@import("builtin").mode == .debug) 120 else 500);
}
fn deeds(seed: u64, count: usize) !void {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    var prng = std.Random.DefaultPrng.init(seed);
    const r = prng.random();
    var scrap: ?*Timeline.Scrap = null;
    defer if (scrap) |x| Timeline.forget(s, x);
    try s.history.mark(s);
    const begin = try Project.essence(alloc, s);
    errdefer std.debug.print("seed {d}\n", .{seed});
    for (0..count) |k| {
        errdefer std.debug.print("deed {d}\n", .{k});
        deed(&b, r, &scrap) catch |e| switch (e) {
            error.NoTrackThere, error.TimelineFull, error.EmptyScene, error.NeedsMidi, error.NeedsAudio, error.NoClips, error.LastTrack, error.TooManyTracks, error.TooManyReturns, error.TooManyClips, error.NoCopy => {},
            else => return e,
        };
        try whole(s);
        if (r.uintLessThan(u32, 3) > 0) try s.history.mark(s);
        switch (r.uintLessThan(u32, 12)) {
            0 => for (0..r.uintLessThan(usize, 6)) |_| {
                _ = try s.history.undo(s);
                try whole(s);
            },
            1 => for (0..r.uintLessThan(usize, 6)) |_| {
                _ = try s.history.redo(s);
                try whole(s);
            },
            2 => {
                const written = try Project.write(alloc, s);
                defer alloc.free(written);
                const t = try Project.read(alloc, 48000, written);
                defer t.destroy();
                try whole(t);
                try equal(try Project.essence(alloc, s), try Project.essence(alloc, t));
            },
            else => {},
        }
    }
    if (s.engine.playing.load(.monotonic)) try b.stop();
    for (0..100) |_| _ = s.collect();
    try s.history.mark(s);
    const end = try Project.essence(alloc, s);
    // The history has room for 200 steps, and there may have been more.
    const all = s.history.states.items.len < 200;
    // There may be more behind that.
    const steps = s.history.now;
    while (try s.history.undo(s)) try whole(s);
    if (all) try equal(begin, try Project.essence(alloc, s));
    for (0..steps) |_| try expect(try s.history.redo(s));
    try whole(s);
    try equal(end, try Project.essence(alloc, s));
}
/// One thing that somebody could do.
pub fn deed(b: *Band, r: std.Random, scrap: *?*Timeline.Scrap) !void {
    const s = b.s;
    const n = s.strips.items.len;
    const tick = switch (r.uintLessThan(u32, 3)) {
        0 => r.intRangeLessThan(i64, 0, 12) * bar,
        1 => r.intRangeLessThan(i64, 0, 12 * 16) * 240,
        else => r.intRangeLessThan(i64, -500, 12 * bar),
    };
    const range = blk: {
        const other = @max(0, tick + r.intRangeLessThan(i64, -4 * bar, 4 * bar));
        const p = r.uintLessThan(usize, n);
        const q = r.uintLessThan(usize, n);
        break :blk Range{ .from = @max(0, @min(tick, other)), .to = @max(@max(0, tick), other) + 1, .first = @min(p, q), .last = @max(p, q) };
    };
    const any: ?u32 = blk: {
        const line = blocks(s, r.uintLessThan(usize, n));
        break :blk if (line.len > 0) line[r.uintLessThan(usize, line.len)].id else null;
    };
    const spot = Session.Spot{ .strip = r.uintLessThan(usize, n), .scene = r.uintLessThan(usize, 4) };
    switch (r.uintLessThan(u32, 37)) {
        0, 1, 2 => if (s.at(spot)) |c| {
            _ = try Timeline.add(s, if (r.boolean()) spot.strip else r.uintLessThan(usize, n), tick, c, if (r.boolean()) null else r.intRangeLessThan(i64, 1, 6 * bar));
        },
        3 => _ = try Timeline.addScene(s, spot.scene, @max(0, tick)),
        4 => try Timeline.clear(s, range),
        5, 6 => _ = try Timeline.split(s, range),
        7, 8 => if (any) |id| try Timeline.trim(s, id, tick, tick + r.intRangeLessThan(i64, 0, 4 * bar)),
        9, 10 => _ = try Timeline.move(s, range, r.intRangeLessThan(i64, -4 * bar, 4 * bar), if (r.boolean()) 0 else r.intRangeAtMost(i64, -2, 2), r.boolean()),
        11 => _ = try Timeline.duplicate(s, range),
        12 => {
            const new = try Timeline.take(s, range);
            if (scrap.*) |x| Timeline.forget(s, x);
            scrap.* = new;
        },
        13, 14 => if (scrap.*) |x| {
            _ = try Timeline.put(s, x, spot.strip, @max(0, tick));
        },
        15, 16, 17 => if (any) |id| try Timeline.show(s, id),
        18, 19 => switch (r.uintLessThan(u32, 5)) {
            0 => s.newSeed(),
            1 => s.nextStyle(1),
            2 => s.toggleLane(r.uintLessThan(usize, 4)),
            3 => s.toggleSequencer(),
            else => s.setLength(r.intRangeAtMost(i32, 1, 64)),
        },
        20 => try s.copyClip(),
        21 => s.removeClip(),
        22 => s.show(spot),
        23 => s.launch(spot),
        24 => s.stop(spot.strip),
        25 => s.backAll(),
        26 => try b.play(r.uintLessThan(usize, 30_000)),
        27 => try b.stop(),
        28 => Chronicle.toggle(s),
        29 => switch (r.uintLessThan(u32, 4)) {
            0 => _ = try s.addTrack(if (r.boolean()) .midi else .audio),
            1 => try s.removeStrip(spot.strip),
            2 => if (Session.Groups.move(s, spot.strip, .{ .before = r.uintAtMost(usize, n) })) |_| {} else |e| try expect(e == error.Nested),
            else => try Project.copyTrack(alloc, s, spot.strip),
        },
        30 => _ = Timeline.mark(s, @max(0, tick), .{}) catch |e| if (e != error.TooManyMarks) return e,
        31 => if (s.time.marks.items.len > 0) {
            const i = r.uintLessThan(usize, s.time.marks.items.len);
            if (r.boolean()) Timeline.unmark(s, i) else _ = Timeline.moveMark(s, i, tick);
        },
        32 => {
            Timeline.repeat(s, tick, tick + r.intRangeLessThan(i64, -4 * bar, 4 * bar));
            if (r.boolean()) Timeline.toggleLoop(s);
            if (r.uintLessThan(u32, 4) == 0) Timeline.togglePunch(s);
        },
        33 => _ = Timeline.addTempo(s, tick, 20 + 300 * r.float(f64)) catch |e| if (e != error.TooManyTempos) return e,
        34 => Timeline.moveTempo(s, r.uintAtMost(usize, s.time.tempos.items.len), tick),
        35 => if (r.boolean()) Timeline.dropTempo(s, r.uintLessThan(usize, 5)) else Timeline.setTempo(s, r.uintLessThan(usize, 5), 20 + 300 * r.float(f64)),
        else => Timeline.go(s, tick),
    }
}

test "tempo ramp editing keeps the same elapsed time for the timeline and its offline export" {
    var b = try Band.init();
    defer b.deinit();
    const s = b.s;
    _ = try Timeline.addScene(s, 0, 0);
    _ = try Timeline.addScene(s, 2, bar);
    Timeline.setRamp(s, try Timeline.addTempo(s, 2 * bar, 60), true);
    const duration = 8 * @log(@as(f64, 2));
    try equal(90, Timeline.bpmAt(s, bar));
    Timeline.begin(s, bar);
    try equal(90, s.engine.speed());
    const middle = try Timeline.addTempo(s, bar, Timeline.bpmAt(s, bar));
    try expect(s.time.tempos.items[0].ramp and s.time.tempos.items[1].ramp);
    try equal(105, Timeline.bpmAt(s, bar / 2));
    try equal(75, Timeline.bpmAt(s, 3 * bar / 2));
    Timeline.dropTempo(s, middle);
    Timeline.begin(s, 0);
    const Bounce = @import("bounce.zig");
    try std.testing.expectApproxEqAbs(duration, Bounce.long(s, &.{.{ .from = 0, .ticks = 2 * bar }}), 1e-9);
    const copy = try Project.fork(alloc, s, 48000);
    var other = Band{ .s = copy };
    defer other.deinit();
    copy.engine.sending.store(true, .release);
    try whole(copy);
    const frames: usize = @intFromFloat(duration * 48000);
    try b.play(frames);
    try other.play(frames);
    try std.testing.expectApproxEqAbs(2 * bar, s.engine.place().?, 0.021);
    try expect(b.heard.items.len > 10);
    try std.testing.expectEqualSlices(Heard, b.heard.items, other.heard.items);
    for (b.sound.items, other.sound.items) |x, y| try equal(x, y);
}

test "automatic fades are heard and change no block" {
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    s.recorder.io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var folder: [128]u8 = undefined;
    s.recorder.folder = try std.fmt.bufPrint(&folder, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    s.stop(0);
    s.engine.tempo.store(120, .monotonic);
    const frames = try std.testing.allocator.alloc(@import("../rack/signal.zig").Pair, 96000);
    @memset(frames, @splat(0.5));
    const sound = try s.recorder.store(std.testing.allocator, "Song", "level", 48000, frames);
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, sound);
    // A quarter after the start, so that playback runs into it.
    _ = try Timeline.add(s, i, 960, s.at(.{ .strip = i, .scene = 0 }).?, null);
    const block = s.strips.items[i].line.items[0];
    // At 120 beats a minute a quarter is 24000 frames.
    var out: [512]@import("../rack/signal.zig").Pair = undefined;
    for ([_]bool{ false, true }) |faded| {
        s.time.auto_fade = faded;
        Timeline.settleAll(s);
        s.engine.perform(true);
        for (0..46) |_| s.engine.render(&out);
        // Frames 23552 to 24064, with the block from 24000 on.
        s.engine.render(&out);
        try std.testing.expectEqual(0, out[440][0]);
        const first = out[452][0];
        s.engine.render(&out);
        try std.testing.expect(if (faded) first < 0.05 else first > 0.3);
        try std.testing.expect(out[511][0] > 0.3);
        s.engine.perform(false);
        for (0..8) |_| s.engine.render(&out);
    }
    try std.testing.expectEqualDeep(block.edges, s.strips.items[i].line.items[0].edges);
}
