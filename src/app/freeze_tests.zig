//! Freezes tracks, listens to what comes of it, and lets them come back.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Freeze = @import("freeze.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Track = @import("../rack/track.zig");
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const bar = Track.bar;

fn power(x: []const Pair) f64 {
    var sum: f64 = 0;
    for (x) |y| sum += @reduce(.Add, y * y);
    return sum;
}
/// How far two sounds are apart, in decibels below the first.
fn apart(a: []const Pair, b: []const Pair) f64 {
    var off: f64 = 0;
    for (a, b) |x, y| off += @reduce(.Add, (x - y) * (x - y));
    return 10 * @log10(@max(off, 1e-30) / power(a));
}
/// The notes of a clip, one after the other.
fn notes(c: *Session.Slot, keys: []const u7) void {
    const n = &c.body.notes.clip;
    n.steps = 16;
    n.sequencer = false;
    for (keys, 0..) |key, k| std.debug.assert(n.add(.{ .start = @intCast(k * 16 / keys.len * Track.ticks_per_step), .length = 2 * Track.ticks_per_step, .lane = Track.drum_lane, .pitch = key, .velocity = 100 }));
    n.version += 1;
}
const Rig = struct {
    s: *Session,
    tmp: std.testing.TmpDir,
    folder: []u8,
    /// The track with a drum and a compressor behind it.
    const me = 1;

    fn init() !Rig {
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Recordings", .{tmp.sub_path});
        errdefer alloc.free(folder);
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        s.recorder.io = io;
        s.recorder.folder = folder;
        s.stop(0);
        try equal(me, try s.addTrack(.midi));
        // It sounds the same every time.
        _ = try s.load(me, .{ .kind = .ton618 }, null);
        _ = try s.load(me, .{ .kind = .compressor }, null);
        try s.blankClip(.{ .strip = me, .scene = 0 });
        notes(s.at(.{ .strip = me, .scene = 0 }).?, &.{ 36, 48, 43, 55 });
        s.strips.items[me].name = .from("Low");
        s.show(.{ .strip = me, .scene = 0 });
        try s.history.mark(s);
        return .{ .s = s, .tmp = tmp, .folder = folder };
    }
    fn deinit(r: *Rig) void {
        r.s.destroy();
        alloc.free(r.folder);
        r.tmp.cleanup();
    }
    fn make(r: *Rig, i: usize, way: Freeze.Way) !*Freeze {
        const j = try Freeze.create(io, r.s, i, way);
        errdefer j.destroy();
        while (!j.over()) {
            j.tend();
            try io.sleep(.fromMilliseconds(1), .awake);
        }
        if (j.trouble) |e| return e;
        return j;
    }
    fn go(r: *Rig, i: usize, way: Freeze.Way) !void {
        const j = try r.make(i, way);
        defer j.destroy();
        try j.insert(r.s);
    }
    /// The master of a copy that plays a row, or the timeline. It goes round for a while
    /// before that.
    fn sounds(r: *Rig, scene: ?usize, before: usize, frames: usize) ![]Pair {
        const x = try Project.fork(alloc, r.s, 48000);
        defer x.destroy();
        x.stopAll();
        x.time.start = 0;
        if (scene) |k| x.launchScene(k) else x.backAll();
        // Nobody else is heard.
        x.stop(0);
        x.engine.playing.store(true, .release);
        const out = try alloc.alloc(Pair, frames);
        errdefer alloc.free(out);
        for ([_]usize{ before, frames }) |n| {
            var k: usize = 0;
            while (k < n) {
                const m = @min(480, n - k);
                x.engine.render(out[if (n == frames) k else 0..][0..m]);
                k += m;
            }
        }
        return out;
    }
    fn files(r: *Rig) !usize {
        const path = try std.fmt.allocPrint(alloc, "{s}/Frozen", .{r.folder});
        defer alloc.free(path);
        var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return 0;
        defer dir.close(io);
        var it = dir.iterate();
        var n: usize = 0;
        while (try it.next(io)) |_| n += 1;
        return n;
    }
    /// How many modules playback works on.
    fn awake(r: *Rig) !usize {
        const p = try r.s.patch.compile();
        defer p.destroy();
        var n: usize = 0;
        for (p.groups) |g| n += g.nodes.len;
        return n;
    }
};

fn hasCable(s: *const Session, wire: Patch.Cable) bool {
    for (s.patch.cables.items) |c| if (std.meta.eql(c, wire)) return true;
    return false;
}
test "routing cable freeze leaves channel CV on the fader and restores a muted feed" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const channel = s.strips.items[Rig.me].channel;
    const lfo = try s.put(.lfo, 0, s.strips.items[Rig.me].module.id);
    const cv = Patch.Cable{ .from = lfo.id, .output = 0, .to = channel.id, .input = channel.cvInput(0).?, .depth = -35 };
    const feed = Patch.Cable{ .from = s.strips.items[0].channel.id, .output = 0, .to = channel.id, .input = 0, .muted = true };
    try s.connect(cv);
    try s.connect(feed);
    try r.go(Rig.me, .freeze);
    try expect(s.strips.items[Rig.me].channel == channel);
    try expect(hasCable(s, cv));
    try equal(Rig.me, try Freeze.thaw(s, Rig.me));
    try expect(hasCable(s, cv) and hasCable(s, feed));
}

test "a frozen track sounds as before, its devices cost nothing, and it comes back as it was" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const old = s.strips.items[Rig.me];
    old.channel.set(0, 61);
    old.channel.set(1, 30);
    try s.history.mark(s);
    const long = 40_000;
    const early = 3 * long;
    const before = try r.sounds(0, early, long);
    defer alloc.free(before);
    try expect(power(before) > 1);
    const all = try r.awake();
    const steps = s.history.count;
    const many = s.strips.items.len;
    try r.go(Rig.me, .freeze);

    try equal(many + 1, s.strips.items.len);
    const x = &s.strips.items[Rig.me];
    try equal(.audio, x.sort());
    try equal(old.channel, x.channel);
    try equal(old.number, x.number);
    const o = Groups.below(s, Rig.me).?;
    try equal(old.module, s.strips.items[o].module);
    try expect(Groups.hidden(s, o) and !Groups.hidden(s, Rig.me) and Groups.awake(s, o) == Rig.me);
    var buf: [@import("../rack/label.zig").room + 8]u8 = undefined;
    try same("Low", s.title(Rig.me, &buf));
    // The track, the drum and the effect rest, and a tape has come.
    try equal(all - 3 + 1, try r.awake());
    const after = try r.sounds(0, early, long);
    defer alloc.free(after);
    // The noise of the drum is another one every time around, but it is as loud, and
    // hits at the same time.
    for (0..8) |k| {
        const n = long / 8;
        const off = 10 * @log10(power(after[k * n ..][0..n]) / power(before[k * n ..][0..n]));
        errdefer std.debug.print("eighth {d}: {d:.2} dB\n", .{ k, off });
        try expect(@abs(off) < 1.5);
    }
    // What is played is the file, behind the fader and the pan.
    const file = s.at(.{ .strip = Rig.me, .scene = 0 }).?.body.sound.comp.takes[0].sound.?.frames;
    try equal(83478, file.len);
    const start = try r.sounds(0, 0, long);
    defer alloc.free(start);
    inline for (0..2) |side| {
        var ab: f64 = 0;
        var aa: f64 = 0;
        for (start, file[0..long]) |x_, y_| {
            ab += x_[side] * y_[side];
            aa += y_[side] * y_[side];
        }
        const gain: f32 = @floatCast(ab / aa);
        var off: f64 = 0;
        for (start, file[0..long]) |x_, y_| off += (x_[side] - gain * y_[side]) * (x_[side] - gain * y_[side]);
        try expect(gain > 0.1 and off < aa * gain * gain * 1e-6);
    }
    try equal(1, try r.files());

    try equal(Rig.me, try Freeze.thaw(s, Rig.me));
    try equal(many, s.strips.items.len);
    const y = &s.strips.items[Rig.me];
    try equal(old.module, y.module);
    try equal(old.channel, y.channel);
    try equal(all, try r.awake());
    const back = try r.sounds(0, early, long);
    defer alloc.free(back);
    // Not one bit is different.
    try expect(apart(before, back) < -120);
    // Undo takes all of it back, step by step, and Redo does it again.
    try expect(try s.history.undo(s));
    try equal(o, Groups.below(s, Rig.me).?);
    try equal(all - 2, try r.awake());
    try expect(try s.history.undo(s));
    try equal(null, Groups.below(s, Rig.me));
    try equal(all, try r.awake());
    try expect(s.history.count > steps);
    try expect(try s.history.redo(s));
    try expect(Groups.below(s, Rig.me) != null);
    const again = try r.sounds(0, early, long);
    defer alloc.free(again);
    try expect(apart(after, again) < -120);
}

test "what lies on the timeline is frozen where it lies, through changes of the tempo, with its tails" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const c = s.at(.{ .strip = Rig.me, .scene = 0 }).?;
    _ = try Timeline.add(s, Rig.me, 0, c, 2 * bar);
    _ = try Timeline.add(s, Rig.me, 2 * bar, c, bar);
    _ = try Timeline.add(s, Rig.me, 4 * bar, c, bar / 2);
    _ = try Timeline.addTempo(s, bar, 97);
    _ = try Timeline.addTempo(s, 3 * bar, 141.3);
    s.strips.items[Rig.me].clips[0] = null;
    s.discard(c);
    s.back(Rig.me);
    try s.history.mark(s);
    const long = 48000 * 11;
    const before = try r.sounds(null, 0, long);
    defer alloc.free(before);
    try r.go(Rig.me, .freeze);
    const line = s.strips.items[Rig.me].line.items;
    try equal(3, line.len);
    for (line, [_]i64{ 0, 2 * bar, 4 * bar }) |*b, at| try equal(at, b.at);
    // It goes on until the last note has died away.
    try expect(line[2].long >= bar / 2);
    const after = try r.sounds(null, 0, long);
    defer alloc.free(after);
    errdefer std.debug.print("timeline: {d:.1} dB\n", .{apart(before, after)});
    // The second one begins where the first one ends, and nobody hears that.
    try expect(apart(before, after) < -60);
}

test "a frozen track is saved, opened, copied and removed, and only its sound stays if somebody wants that" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    try r.go(Rig.me, .freeze);
    const long = 24000;
    const wanted = try r.sounds(0, long, long);
    defer alloc.free(wanted);
    {
        const x = try Project.fork(alloc, s, 48000);
        defer x.destroy();
        try equal(s.strips.items.len, x.strips.items.len);
        const o = Groups.below(x, Rig.me).?;
        try expect(x.strips.items[o].channel.cold and x.strips.items[o].clips[0] != null);
        try equal(Rig.me, try Freeze.thaw(x, Rig.me));
        try equal(.midi, x.strips.items[Rig.me].sort());
        try expect(!x.strips.items[Rig.me].channel.cold);
    }
    // A copy is only the sound.
    try Project.copyTrack(alloc, s, Rig.me);
    var many = s.strips.items.len;
    try equal(null, Groups.below(s, s.open.strip));
    try s.removeStrip(s.open.strip);
    many -= 1;
    try equal(many, s.strips.items.len);
    const track = s.strips.items[Groups.below(s, Rig.me).?].module.id;
    try s.history.mark(s);
    try Freeze.commit(s, Rig.me);
    try equal(many - 1, s.strips.items.len);
    try equal(null, s.patch.find(track));
    const after = try r.sounds(0, long, long);
    defer alloc.free(after);
    try expect(apart(wanted, after) < -120);
    var buf: [@import("../rack/label.zig").room + 8]u8 = undefined;
    try same("Low", s.title(Rig.me, &buf));
    try expect(try s.history.undo(s));
    try expect(s.patch.find(track) != null and Groups.below(s, Rig.me) != null);
    // It takes along what is below it.
    try s.removeStrip(Rig.me);
    try equal(many - 2, s.strips.items.len);
    try equal(null, s.patch.find(track));
}

test "in a group a frozen track keeps its place, and the lanes of its fader go on" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const channel = s.strips.items[Rig.me].channel;
    const synth = s.patch.find(blk: {
        var room: [Session.longest]u32 = undefined;
        break :blk s.instrument(Rig.me, &room)[0];
    }).?;
    const c = s.at(.{ .strip = Rig.me, .scene = 0 }).?.curves();
    for ([_]*Module{ channel, synth }, [_]u16{ 0, 1 }) |m, index| {
        const w = c.place(.{ .id = m.id, .index = index }, false).?;
        try expect(c.put(w, &.{ .{ .at = 0, .value = 2000, .wheel = w }, .{ .at = bar - 1, .value = 9000, .wheel = w } }));
    }
    _ = try Timeline.add(s, Rig.me, bar, s.at(.{ .strip = Rig.me, .scene = 0 }).?, 3 * bar);
    const g = try Groups.gather(s, Session.bit(Rig.me));
    const i = g + 1;
    try s.history.mark(s);
    try r.go(i, .freeze);
    try equal(s.strips.items[g].module.id, s.strips.items[i].leader);
    try equal(i + 1, Groups.end(s, g));
    for ([_]*const Session.Slot{ s.at(.{ .strip = i, .scene = 0 }).?, &s.strips.items[i].line.items[0].leaf.slot }) |x| {
        try expect(x.lanes().turnsIn(channel.id));
        try expect(!x.lanes().turnsIn(synth.id));
    }
    // Three times around, one after the other.
    const line = s.strips.items[i].line.items[0].leaf.slot.lanes();
    try equal(6, line.count);
    try equal(3 * bar, line.points[4].at);
    try expect(s.within(i) and !s.within(g));
    try equal(i, try Freeze.thaw(s, i));
    try equal(s.strips.items[g].module.id, s.strips.items[i].leader);
    try expect(s.within(i));
    // Without its group it goes as a whole.
    try r.go(i, .freeze);
    const many = s.strips.items.len;
    try s.removeStrip(g);
    try equal(many - 3, s.strips.items.len);
}

test "what cannot be frozen says why, what has changed meanwhile stays, and no files are left" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const back = try s.addTrack(.back);
    try std.testing.expectError(error.NoFreeze, Freeze.check(s, back));
    const empty = try s.addTrack(.audio);
    try std.testing.expectError(error.NothingToFreeze, Freeze.create(io, s, empty, .freeze));
    {
        const j = try r.make(Rig.me, .freeze);
        defer j.destroy();
        s.at(.{ .strip = Rig.me, .scene = 0 }).?.body.notes.clip.swing = !s.at(.{ .strip = Rig.me, .scene = 0 }).?.body.notes.clip.swing;
        try std.testing.expectError(error.FreezeChanged, j.insert(s));
        try expect(try r.files() == 1);
    }
    try equal(0, try r.files());
    {
        // The level of its fader is nothing that counts.
        const j = try r.make(Rig.me, .freeze);
        defer j.destroy();
        s.strips.items[Rig.me].channel.set(0, 12);
        try j.insert(s);
    }
    try equal(1, try r.files());
    try std.testing.expectError(error.Frozen, Freeze.check(s, Rig.me));
    _ = try Freeze.thaw(s, Rig.me);
    try equal(12, s.strips.items[Rig.me].channel.get(0));
    {
        const j = try Freeze.create(io, s, Rig.me, .freeze);
        defer j.destroy();
        j.tend();
        j.stop();
        while (!j.over()) {
            j.tend();
            try io.sleep(.fromMilliseconds(1), .awake);
        }
        try expect(j.trouble == null and j.stopped);
    }
    try equal(1, try r.files());
    // Its notes also play something on another track.
    const other = s.strips.items[0];
    const goal = for (s.places.items) |p| {
        const m = s.patch.find(p.id).?;
        if (p.owner == other.module.id and m.player()) break m;
    } else blk: {
        const m = try s.put(.grain, 9, other.module.id);
        break :blk m;
    };
    try s.patch.connect(s.strips.items[Rig.me].module, 0, goal, 0);
    try std.testing.expectError(error.FreezeShared, Freeze.check(s, Rig.me));
}
