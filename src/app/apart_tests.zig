//! Takes sounds apart, and follows what comes of it through the song.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Recorder = @import("recorder.zig");
const Collect = @import("collect.zig");
const Module = @import("../rack/module.zig");
const Apart = @import("apart.zig");
const Groups = Session.Groups;
const Track = @import("../rack/track.zig");
const Tape = Module.Tape;
const Sound = Tape.Sound;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const bar = 96000;
/// Once around a clip of one bar, and a little more.
const around = bar * 5 / 4;
const streams = [_]Sound.Stream{ .voice, .drums, .bass, .rest };

/// Hits at 124 beats per minute, a tone below them and another above.
fn song(frames: usize) ![]Pair {
    const all = try alloc.alloc(Pair, frames);
    for (all, 0..) |*x, i| x.* = hit(i) + tone(i) + high(i);
    return all;
}
fn hit(i: usize) Pair {
    const since = @mod(@as(f32, @floatFromInt(i)), 48000.0 * 60.0 / 124.0);
    return sig.both(0.4 * @sin(since * 0.05) * @exp(-since / 3000));
}
fn tone(i: usize) Pair {
    const n: f32 = @floatFromInt(i % 960_000);
    return .{ 0.15 * @sin(n * 0.011), 0.15 * @cos(n * 0.011) };
}
fn high(i: usize) Pair {
    const n: f32 = @floatFromInt(i % 960_000);
    return .{ 0.08 * @sin(n * 0.093), 0 };
}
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
fn render(s: *Session, frames: usize) ![]Pair {
    const out = try alloc.alloc(Pair, frames);
    var k: usize = 0;
    while (k < frames) : (k += 480) s.engine.render(out[k..@min(frames, k + 480)]);
    return out;
}
fn folderOf(tmp: *const std.testing.TmpDir, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}{s}{s}", .{ tmp.sub_path, if (name.len > 0) "/" else "", name });
}

test "the parts of a sound stay together when the project comes back, is copied, or is another version" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const folder = try folderOf(&tmp, "Far");
    defer alloc.free(folder);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    s.recorder.io = io;
    s.recorder.folder = folder;
    s.stop(0);
    s.engine.tempo.store(130, .monotonic);
    const whole = try s.recorder.store(alloc, "Song", "whole", 48000, try song(500_000));
    const bus = try s.addTrack(.audio);
    try s.addSound(.{ .strip = bus, .scene = 0 }, whole);
    const c = s.sound().?;
    c.steps = 16;
    c.comp.takes[0].tempo = 12400;
    c.comp.takes[0].from = 60_000;
    c.comp.takes[0].muted = true;
    for ([_]Sound.Stream{ .drums, .bass, .rest }, [_]*const fn (usize) Pair{ hit, tone, high }) |stream, f| {
        const frames = try alloc.alloc(Pair, 400_000);
        for (frames, 50_000..) |*x, i| x.* = f(i);
        const part = try s.recorder.store(alloc, "Song", @tagName(stream), 48000, frames);
        try part.belong(.{ .sound = whole, .from = 50_000, .stream = stream });
        const i = try s.addTrack(.audio);
        const x = try s.soundSlot(.one(.{ .sound = part, .from = 10_000, .tempo = 12400 }));
        s.strips.items[i].clips[0] = x;
        x.body.sound.steps = 16;
        x.body.sound.warp = .beats;
        try s.pour(i, bus);
    }
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    // What the clip of the old track would sound like.
    const plain = try Project.read(alloc, 48000, text);
    defer plain.destroy();
    while (plain.strips.items.len > 2) try plain.removeStrip(2);
    plain.at(.{ .strip = 1, .scene = 0 }).?.body.sound.comp.takes[0].muted = false;
    plain.launchScene(0);
    plain.stop(0);
    const want = try render(plain, around);
    defer alloc.free(want);
    try expect(power(want) > 100);

    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    const copy = try Project.fork(alloc, s, 48000);
    defer copy.destroy();
    for ([_]*Session{ s, back, copy }) |x| {
        x.launchScene(0);
        x.stop(0);
        const got = try render(x, around);
        defer alloc.free(got);
        try expect(apart(want, got) < -120);
        const first = x.at(.{ .strip = 1, .scene = 0 }).?.body.sound.comp.first().?;
        for (2..5, [_]Sound.Stream{ .drums, .bass, .rest }) |i, stream| {
            const y = x.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.first().?;
            try equal(stream, y.origin.?.stream);
            try equal(50_000, y.origin.?.from);
            try std.testing.expectEqualStrings(first.path, y.origin.?.sound.path);
            // All of them are about one sound, which is there only once.
            if (x != copy) try equal(first, y.origin.?.sound);
        }
    }
    try equal(try Project.essence(alloc, s), try Project.essence(alloc, back));

    // Another version of the song shares them.
    const path = try std.fs.path.join(alloc, &.{ folder, "Song.symbiosis" });
    defer alloc.free(path);
    try Project.save(io, alloc, path, text);
    const near = try Project.loadNear(io, alloc, 48000, path, s);
    defer near.destroy();
    for (1..5) |i| try equal(s.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.first().?, near.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.first().?);

    // Beside the project come the parts and what they were taken out of, even if no
    // clip has that any more.
    s.remove(.{ .strip = bus, .scene = 0 });
    const home = try folderOf(&tmp, "Home/Song.symbiosis");
    defer alloc.free(home);
    try tmp.dir.createDir(io, "Home", .default_dir);
    const report = try Collect.collect(io, alloc, s, home, &.{});
    try equal(4, report.copied);
    try equal(0, report.missing);
    for (2..5) |i| {
        const y = s.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.first().?;
        try expect(std.mem.find(u8, y.path, "Home/Song Sounds/") != null and std.mem.find(u8, y.origin.?.sound.path, "Home/Song Sounds/Song whole 1.wav") != null);
    }
    // The old place is gone, and nobody misses it.
    const moved = try Project.write(alloc, s);
    defer alloc.free(moved);
    try tmp.dir.deleteTree(io, "Far");
    const there = try Project.read(alloc, 48000, moved);
    defer there.destroy();
    there.launchScene(0);
    there.stop(0);
    const got = try render(there, around);
    defer alloc.free(got);
    try expect(apart(want, got) < -120);
    // Without the original, a project still opens and keeps its place.
    const alone = try Project.read(alloc, 48000, text);
    defer alone.destroy();
    try equal(try Project.essence(alloc, back), try Project.essence(alloc, alone));
}

/// Instead of the network: each stream has its turn, a hundredth of a second long.
/// The name of the folder says what else happens.
pub const Turns = struct {
    pub var runs: std.atomic.Value(u32) = .init(0);
    /// Those who wait can go on.
    pub var gate: std.atomic.Value(bool) = .init(false);
    pub fn network(folder: []const u8) Apart.Network {
        return .{ .folder = folder, .here = here, .look = look, .run = run };
    }
    fn here(_: std.Io, folder: []const u8) anyerror!bool {
        return if (std.mem.eql(u8, folder, "old system")) error.OldSystem else folder.len > 0 and !std.mem.eql(u8, folder, "nowhere");
    }
    fn look(_: std.Io, _: std.mem.Allocator, folder: []const u8) anyerror![32]u8 {
        if (std.mem.eql(u8, folder, "empty")) return error.NoNetwork;
        var out: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(folder, &out, .{});
        return out;
    }
    fn run(_: std.Io, _: std.mem.Allocator, folder: []const u8, sound: Apart.Part, to: *const [4][]Pair, wanted: @import("watershed").Set, watch: *@import("watershed").Watch) anyerror!@import("watershed").Set {
        _ = runs.fetchAdd(1, .monotonic);
        if (std.mem.eql(u8, folder, "broken")) return error.BrokenResult;
        if (std.mem.eql(u8, folder, "slow")) while (!watch.enough.load(.monotonic)) try io.sleep(.fromMilliseconds(1), .awake);
        if (watch.enough.load(.monotonic)) return error.Enough;
        if (std.mem.eql(u8, folder, "silence")) return .empty;
        if (std.mem.eql(u8, folder, "drums")) return if (wanted.contains(.drums)) .init(.{ .drums = true }) else .init(.{ .rest = true });
        if (std.mem.eql(u8, folder, "waits")) {
            watch.share.store(370, .monotonic);
            while (!gate.load(.monotonic) and !watch.enough.load(.monotonic)) try io.sleep(.fromMilliseconds(1), .awake);
            if (watch.enough.load(.monotonic)) return error.Enough;
        }
        const mute = std.mem.eql(u8, folder, "no drums");
        for (to[0], 0..) |_, i| {
            const x = sound.whole[sound.from + i];
            const turn = (sound.from + i) / 480 % 4;
            const mine = if (!wanted.contains(@fromBackingInt(@intCast(turn))) or mute and turn == 2) 3 else turn;
            for (to, 0..) |stream, s| stream[i] = if (s == mine) x else sig.both(0);
        }
        watch.share.store(1000, .monotonic);
        var out = wanted;
        if (mute) out.remove(.drums);
        return out;
    }
};
/// A song with an audio track that has an effect and a clip.
const Rig = struct {
    s: *Session,
    tmp: std.testing.TmpDir,
    folder: []u8,
    /// The audio track.
    const me = 1;

    fn init(frames: usize) !Rig {
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const folder = try folderOf(&tmp, "Recordings");
        errdefer alloc.free(folder);
        const s = try Session.create(alloc, 48000);
        errdefer s.destroy();
        s.recorder.io = io;
        s.recorder.folder = folder;
        s.stop(0);
        try equal(me, try s.addTrack(.audio));
        try s.addSound(.{ .strip = me, .scene = 0 }, try s.recorder.store(alloc, "Song", "124 BPM", 48000, try song(frames)));
        // What does not treat every sound by itself.
        const drive = try s.load(me, .{ .kind = .compressor }, null);
        drive.set(0, -30);
        s.show(.{ .strip = me, .scene = 0 });
        try s.history.mark(s);
        return .{ .s = s, .tmp = tmp, .folder = folder };
    }
    fn deinit(r: *Rig) void {
        r.s.destroy();
        alloc.free(r.folder);
        r.tmp.cleanup();
    }
    fn clip(r: *Rig, strip: usize, scene: usize) *Tape.Clip {
        return &r.s.at(.{ .strip = strip, .scene = scene }).?.body.sound;
    }
    fn take(r: *Rig, scene: usize, want: Apart.Want, network: []const u8) !*Apart {
        const j = try Apart.create(io, r.s, r.s.at(.{ .strip = me, .scene = scene }).?.id(), want, Turns.network(network));
        errdefer j.destroy();
        try j.start();
        while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
        if (j.trouble) |e| return e;
        return j;
    }
    /// All of it, and what the network was asked for.
    fn go(r: *Rig, scene: usize, want: Apart.Want, network: []const u8) !u32 {
        const before = Turns.runs.load(.monotonic);
        const j = try r.take(scene, want, network);
        defer j.destroy();
        try j.insert(r.s);
        return Turns.runs.load(.monotonic) - before;
    }
    /// How many folders there are with something that was taken apart.
    fn folders(r: *Rig) !usize {
        var dir = try std.Io.Dir.cwd().openDir(io, r.folder, .{ .iterate = true });
        defer dir.close(io);
        var it = dir.iterate();
        var n: usize = 0;
        while (try it.next(io)) |e| {
            if (e.kind != .directory) continue;
            try expect(std.mem.find(u8, e.name, "unfinished") == null);
            n += 1;
        }
        return n;
    }
    /// A copy that plays only this row.
    fn sounds(r: *Rig, scene: usize) ![]Pair {
        const x = try Project.fork(alloc, r.s, 48000);
        defer x.destroy();
        x.stopAll();
        x.launchScene(scene);
        x.stop(0);
        return render(x, around);
    }
};

test "a clip is taken apart onto four tracks, which sound together as it did, in one step to take back" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    {
        const c = r.clip(1, 0);
        c.steps = 16;
        c.comp.takes[0].from = 150_000;
        c.gain = -3;
        c.transpose = 2;
    }
    s.at(.{ .strip = 1, .scene = 0 }).?.name = .from("Chorus/A");
    s.engine.tempo.store(131, .monotonic);
    try s.history.mark(s);
    const steps = s.history.count;
    for ([_]Tape.Warp{ .beats, .off, .tones, .mix }) |warp| {
        const c = r.clip(1, 0);
        c.warp = warp;
        const want = try r.sounds(0);
        defer alloc.free(want);
        // The parts of the same frames are there already, however they are played.
        const runs = try r.go(0, .all, "network");
        if (warp != .off) try equal(@as(u32, if (warp == .tones or warp == .mix) 0 else 1), runs);
        try equal(6, s.strips.items.len);
        const got = try r.sounds(0);
        defer alloc.free(got);
        try expect(apart(want, got) < -110);
        for (streams, 2.., [_][]const u8{ "Voice", "Drums", "Bass", "Rest" }) |stream, i, name| {
            const x = &s.strips.items[i];
            try std.testing.expectEqualStrings(name, x.name.text());
            try equal(Session.bit(1), s.leads(i));
            const y = r.clip(i, 0);
            const part = y.comp.first().?;
            try expect(part.origin.?.sound == c.comp.first().? and part.origin.?.stream == stream);
            try expect(y.id != c.id and y.steps == 16 and y.gain == -3 and y.transpose == 2 and y.warp == warp);
            try equal(150_000, y.comp.takes[0].from + part.origin.?.from);
            // Only what the clip plays, and a little more.
            try expect(part.frames.len < 700_000);
            const file = try std.fmt.allocPrint(alloc, "/Chorus-A {s}.wav", .{name});
            defer alloc.free(file);
            try expect(std.mem.endsWith(u8, part.path, file) and std.mem.startsWith(u8, part.path, r.folder));
            try std.Io.Dir.cwd().access(io, part.path, .{});
        }
        // They belong to the track that the clip is on, and are told apart.
        for (streams, 2..) |stream, i| try expect(Groups.over(s, i) == 1 and s.strips.items[i].stem == stream);
        try expect(s.strips.items[1].stem == null and !s.strips.items[1].folded and Groups.end(s, 1) == 6);
        try expect(c.comp.takes[0].muted and @import("takes.zig").quiet(c) and s.open.strip == 1 and s.open.scene == 0);
        // One step back, and one forward.
        try expect(try s.history.undo(s));
        try expect(s.strips.items.len == 2 and !r.clip(1, 0).comp.takes[0].muted);
        try expect(try s.history.redo(s));
        try expect(s.strips.items.len == 6 and r.clip(1, 0).comp.takes[0].muted);
        if (warp == .beats) {
            const again = try r.sounds(0);
            defer alloc.free(again);
            try expect(apart(want, again) < -110);
        }
        try expect(try s.history.undo(s));
    }
    try expect(s.history.count > steps);
    // Without warping they are longer, so that there is enough for a slower song.
    var long: [2]usize = undefined;
    for ([_]Tape.Warp{ .beats, .off }, &long) |warp, *n| {
        r.clip(1, 0).steps = 32;
        r.clip(1, 0).warp = warp;
        _ = try r.go(0, .all, "network");
        n.* = r.clip(2, 0).comp.first().?.frames.len;
        try expect(try s.history.undo(s));
    }
    try expect(long[1] > long[0]);
}
test "the parts of a pinned clip are pinned at the same places" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    const c = r.clip(1, 0);
    c.steps = 32;
    c.comp.takes[0].from = 500_000;
    s.engine.tempo.store(131, .monotonic);
    // One of them lies before the frames that are taken apart, and one behind them.
    for ([_]i64{ 20_000, 520_000, 570_500, 940_000 }) |frame| _ = try Session.Pins.add(s, c, 0, frame);
    try Session.Pins.move(s, c, 0, 3, 960);
    try Session.Pins.move(s, c, 0, 2, 200);
    try s.history.mark(s);
    for ([_]Tape.Warp{ .beats, .tones, .repitch, .texture, .mix }) |warp| {
        r.clip(1, 0).warp = warp;
        const want = try r.sounds(0);
        defer alloc.free(want);
        _ = try r.go(0, .all, "network");
        const got = try r.sounds(0);
        defer alloc.free(got);
        errdefer std.debug.print("{t}: {d}\n", .{ warp, apart(want, got) });
        // Grains that fall as they like fall elsewhere now.
        if (warp != .texture) try expect(apart(want, got) < -100);
        const x = r.clip(2, 0).comp.open();
        try expect(x.pins != null and x.sound.?.origin.?.from > 20_000);
        try expect(try s.history.undo(s));
    }
}
test "other clips share the tracks, and the same clip once more gets new parts" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    for ([_]usize{ 0, 3 }) |scene| {
        if (scene > 0) try s.addSound(.{ .strip = 1, .scene = scene }, try s.recorder.store(alloc, "Other", "124 BPM", 48000, try song(700_000)));
        r.clip(1, scene).steps = 16;
        try equal(1, try r.go(scene, .all, "network"));
        try equal(6, s.strips.items.len);
    }
    for (2..6) |i| for ([_]usize{ 0, 3 }) |scene| try expect(r.clip(i, scene).comp.first().?.origin.?.sound == r.clip(1, scene).comp.first().?);
    // Only the voice, of a third one: the rest goes to the track for the rest.
    try s.addSound(.{ .strip = 1, .scene = 5 }, try s.recorder.store(alloc, "Third", "124 BPM", 48000, try song(500_000)));
    const want = try r.sounds(5);
    defer alloc.free(want);
    _ = try r.go(5, .voice, "network");
    try expect(s.strips.items.len == 6 and s.at(.{ .strip = 3, .scene = 5 }) == null and s.at(.{ .strip = 4, .scene = 5 }) == null);
    try equal(Sound.Stream.rest, r.clip(5, 5).comp.first().?.origin.?.stream);
    const got = try r.sounds(5);
    defer alloc.free(got);
    try expect(apart(want, got) < -110);
    // The clip begins elsewhere now. Its old parts make room for the new ones.
    const id = r.clip(2, 0).id;
    r.clip(1, 0).comp.takes[0].from = 400_000;
    try equal(1, try r.go(0, .all, "network"));
    try equal(6, s.strips.items.len);
    try expect(r.clip(2, 0).id != id and r.clip(2, 0).comp.takes[0].from + r.clip(2, 0).comp.first().?.origin.?.from == 400_000);
    // Something else in its place stays there, and the parts go onto a new track.
    r.clip(1, 0).comp.takes[0].from = 0;
    try s.addSound(.{ .strip = 2, .scene = 0 }, try s.recorder.store(alloc, "Mine", "is", 48000, try song(100_000)));
    _ = try r.go(0, .all, "network");
    try equal(7, s.strips.items.len);
    try std.testing.expectEqualStrings("Mine is 1", r.clip(3, 0).comp.first().?.name.text());
    try equal(Sound.Stream.voice, r.clip(2, 0).comp.first().?.origin.?.stream);
    for (2..7) |i| try equal(1, Groups.over(s, i));
}
test "in a group, the parts of a clip stand behind its track, and folded or not they are heard once" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    r.clip(1, 0).steps = 16;
    const last = try s.addTrack(.midi);
    const others = s.strips.items[last].module;
    try equal(1, try Groups.gather(s, Session.bit(1) | Session.bit(last)));
    Groups.fold(s, 1, true);
    try s.history.mark(s);
    const c = s.at(.{ .strip = 2, .scene = 0 }).?;
    const want = try r.sounds(0);
    defer alloc.free(want);
    const j = try Apart.create(io, s, c.id(), .all, Turns.network("network"));
    defer j.destroy();
    try j.start();
    while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
    try j.insert(s);
    // The group, the track of the clip, its four parts, and the other track.
    try expect(s.strips.items.len == 8 and s.strips.items[7].module == others and Groups.end(s, 1) == 8);
    for (streams, 3..) |stream, i| {
        try expect(Groups.over(s, i) == 1 and s.strips.items[i].stem == stream and s.leads(i) == Session.bit(2));
        try equal(stream, r.clip(i, 0).comp.first().?.origin.?.stream);
    }
    try expect(!s.strips.items[1].folded and s.leads(2) == Session.bit(1) and s.leads(7) == Session.bit(1));
    const got = try r.sounds(0);
    defer alloc.free(got);
    try expect(apart(want, got) < -110);
    // A track that is there for the voice gets it, also if it has none of it yet.
    try s.history.mark(s);
    s.remove(.{ .strip = 3, .scene = 0 });
    s.strips.items[3].name = .from("Singer");
    const singer = s.strips.items[3].module;
    try j.insert(s);
    try expect(s.strips.items.len == 8 and s.strips.items[3].module == singer);
    try equal(Sound.Stream.voice, r.clip(3, 0).comp.first().?.origin.?.stream);
    // Somebody has taken it out of the way of the old track. Then it is another one.
    try expect(try s.history.undo(s));
    try s.pour(3, 0);
    try j.insert(s);
    try expect(s.strips.items.len == 9 and Groups.end(s, 1) == 9);
    // All of it goes away with one step.
    try expect(try s.history.undo(s));
    try expect(s.strips.items.len == 8);
}
test "while the clip plays, its parts go on in the middle of it" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    r.clip(1, 0).steps = 16;
    const plain = try Project.fork(alloc, s, 48000);
    defer plain.destroy();
    const j = try r.take(0, .all, "network");
    defer j.destroy();
    for ([_]*Session{ s, plain }) |x| {
        x.engine.tempo.store(120, .monotonic);
        x.launch(.{ .strip = 1, .scene = 0 });
        alloc.free(try render(x, bar / 2 + 31 * 480));
    }
    // Somebody looks at something else meanwhile, and goes on with that.
    const last = try s.addTrack(.midi);
    s.show(.{ .strip = last, .scene = 4 });
    const looks = s.strip().module;
    try j.insert(s);
    try expect(s.strip().module == looks and s.open.strip == last + 4 and s.open.scene == 4);
    for (1..6) |i| try expect(s.strips.items[i].launched == 0 and !(i > 1 and !s.waits(i)));
    const want = try render(plain, bar);
    defer alloc.free(want);
    const got = try render(s, bar);
    defer alloc.free(got);
    try expect(apart(want, got) < -110);
    for (1..6) |i| try expect(!s.waits(i) and s.strips.items[i].module.state.tape.began.load(.monotonic) == s.strips.items[1].module.state.tape.began.load(.monotonic));
}
test "a block of the timeline is taken apart to where it lies, also while it plays" {
    const Timeline = Session.Timeline;
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    r.clip(1, 0).steps = 16;
    const row = Timeline.bar;
    const c = s.at(.{ .strip = 1, .scene = 0 }).?;
    for ([_]i64{ 0, 1, 4 }) |k| _ = try Timeline.add(s, 1, k * row, c, row);
    // The middle one begins a little later than its clip.
    try Timeline.trim(s, s.strips.items[1].line.items[1].id, row + 480, 2 * row);
    s.stop(1);
    s.back(1);
    s.engine.tempo.store(120, .monotonic);
    try s.history.mark(s);
    const plain = try Project.fork(alloc, s, 48000);
    defer plain.destroy();
    const id = s.strips.items[1].line.items[1].id;
    for ([_]*Session{ s, plain }) |x| {
        x.engine.playing.store(true, .release);
        alloc.free(try render(x, bar + bar / 2 + 17 * 480));
    }
    try Timeline.show(s, id);
    const j = try Apart.create(io, s, id, .all, Turns.network("network"));
    defer j.destroy();
    try j.start();
    while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
    try equal(null, j.trouble);
    try j.insert(s);
    try expect(s.strips.items.len == 6 and s.time.open == id and s.open.strip == 1);
    for (2..6) |i| {
        const x = s.strips.items[i].line.items;
        try expect(x.len == 1 and x[0].at == row + 480 and x[0].long == row - 480 and x[0].from == 480 and s.follows(i));
        for (s.strips.items[i].clips) |entry| try expect(entry == null);
    }
    try expect(s.strips.items[1].line.items[1].leaf.slot.body.sound.comp.takes[0].muted and !s.strips.items[1].line.items[0].leaf.slot.body.sound.comp.takes[0].muted and !c.body.sound.comp.takes[0].muted);
    // Nobody hears a difference.
    const want = try render(plain, bar);
    defer alloc.free(want);
    const got = try render(s, bar);
    defer alloc.free(got);
    try expect(apart(want, got) < -110);
    // The next one goes to the same tracks, and one step takes each of them back.
    s.engine.playing.store(false, .release);
    alloc.free(try render(s, 9600));
    const k = try Apart.create(io, s, s.strips.items[1].line.items[2].id, .all, Turns.network("network"));
    defer k.destroy();
    try k.start();
    while (!k.over()) try io.sleep(.fromMilliseconds(1), .awake);
    try k.insert(s);
    try equal(6, s.strips.items.len);
    for (2..6) |i| try equal(2, s.strips.items[i].line.items.len);
    // What is in the way of a part gets another track beside it.
    try expect(try s.history.undo(s));
    const voice = s.strips.items[2].module;
    try s.addSound(.{ .strip = 2, .scene = 7 }, try s.recorder.store(alloc, "Mine", "is", 48000, try song(100_000)));
    _ = try Timeline.add(s, 2, 4 * row + 960, s.at(.{ .strip = 2, .scene = 7 }).?, row);
    const l = try Apart.create(io, s, s.strips.items[1].line.items[2].id, .all, Turns.network("network"));
    defer l.destroy();
    try l.start();
    while (!l.over()) try io.sleep(.fromMilliseconds(1), .awake);
    try l.insert(s);
    try equal(7, s.strips.items.len);
    try expect(s.strips.items[2].module != voice and s.strips.items[3].module == voice);
    while (try s.history.undo(s)) {}
    try equal(2, s.strips.items.len);
}
test "several takes become one sound first, and silence between them stays" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    const c = r.clip(1, 0);
    c.steps = 16;
    c.reverse = true;
    // One take with a hole: the parts have the same hole.
    try c.comp.put(960, 1920, Tape.Comp.silence);
    var want = try r.sounds(0);
    _ = try r.go(0, .all, "network");
    var got = try r.sounds(0);
    try expect(apart(want, got) < -110);
    try expect(r.clip(2, 0).comp.cuts == 3 and r.clip(2, 0).comp.parts[1].take == Tape.Comp.silence);
    try expect(r.clip(2, 0).comp.first().?.origin.?.sound == c.comp.first().?);
    alloc.free(want);
    alloc.free(got);

    // Two takes, and a third one that nobody hears. They become one sound at the
    // tempo of the song, so nothing is cut in another way.
    c.comp.takes[0].muted = false;
    c.warp = .off;
    // What came out before is still there, and makes room for the new parts.
    for (2..6) |i| r.clip(i, 0).comp.takes[0].muted = true;
    const other = try alloc.alloc(Pair, 800_000);
    for (other, 0..) |*x, i| x.* = tone(3 * i) + hit(i + 7000);
    _ = try c.comp.add(.{ .sound = try s.recorder.store(alloc, "Song", "other", 48000, other), .from = 20_000, .tempo = 12400 });
    _ = try c.comp.add(.{ .sound = try Sound.missing(alloc, "/gone.wav") });
    try c.comp.put(1920, null, 1);
    want = try r.sounds(0);
    defer alloc.free(want);
    const files = try r.folders();
    try equal(1, try r.go(0, .all, "network"));
    got = try r.sounds(0);
    defer alloc.free(got);
    try expect(apart(want, got) < -60);
    try equal(files + 1, try r.folders());
    const whole = r.clip(2, 0).comp.first().?.origin.?.sound;
    try expect(r.clip(2, 0).comp.cuts == 1 and std.mem.endsWith(u8, whole.path, "/Song 124 BPM 1.wav") and std.mem.find(u8, whole.path, "Song 124 BPM 1 ") != null);
    try std.Io.Dir.cwd().access(io, whole.path, .{});
    // They are muted now, and that does not count.
    try expect(c.comp.takes[0].muted and c.comp.takes[1].muted);
    try equal(0, try r.go(0, .all, "network"));
    try equal(files + 1, try r.folders());
    try equal(6, s.strips.items.len);
}
test "what cannot be taken apart, or not any more, is told, and nothing changes" {
    var r = try Rig.init(480_000);
    defer r.deinit();
    const s = r.s;
    const before = try Project.essence(alloc, s);
    const it = Session.Spot{ .strip = 1, .scene = 0 };
    for ([_][]const u8{ "empty", "broken", "silence", "drums" }, [_]anyerror{ error.NoNetwork, error.BrokenResult, error.NothingHeard, error.OneStream }) |folder, e| try std.testing.expectError(e, r.take(0, .all, folder));
    for ([_]Session.Spot{ .{ .strip = 0, .scene = 0 }, .{ .strip = 1, .scene = 1 } }) |spot| {
        const clip = if (s.at(spot)) |x| x.id() else null;
        try std.testing.expectError(error.NoSoundClip, Apart.create(io, s, clip, .all, Turns.network("network")));
    }
    try equal(0, try r.folders());
    // Nobody wants it any more.
    {
        const j = try Apart.create(io, s, s.at(it).?.id(), .all, Turns.network("slow"));
        defer j.destroy();
        try j.start();
        while (Turns.runs.load(.monotonic) == 0) try io.sleep(.fromMilliseconds(1), .awake);
        j.stop();
        while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
        try expect(j.trouble == null and j.parts.get(.voice) == null);
        // Or everything ends in the middle of it.
        const k = try Apart.create(io, s, s.at(it).?.id(), .all, Turns.network("slow"));
        try k.start();
        k.destroy();
    }
    try equal(0, try r.folders());
    // The clip plays something else by now, or is gone.
    {
        const j = try r.take(0, .all, "network");
        defer j.destroy();
        const c = r.clip(1, 0);
        const old = c.*;
        c.steps = 512;
        c.comp.takes[0].from = 3;
        try j.insert(s);
        try expect(try s.history.undo(s));
        r.clip(1, 0).* = old;
    }
    {
        // A longer sound, of which only a little was taken apart.
        try s.addSound(.{ .strip = 1, .scene = 1 }, try s.recorder.store(alloc, "Long", "124 BPM", 48000, try song(3_000_000)));
        r.clip(1, 1).steps = 16;
        const j = try r.take(1, .all, "network");
        defer j.destroy();
        r.clip(1, 1).comp.takes[0].from = 2_000_000;
        try std.testing.expectError(error.ClipChanged, j.insert(s));
        r.clip(1, 1).comp.takes[0].from = 100;
        r.clip(1, 1).steps = 400;
        try std.testing.expectError(error.ClipChanged, j.insert(s));
        s.remove(.{ .strip = 1, .scene = 1 });
        try std.testing.expectError(error.ClipGone, j.insert(s));
        s.show(it);
    }
    try equal(before, try Project.essence(alloc, s));
    // There is no room for so many tracks, neither before nor afterwards.
    const j = try r.take(0, .all, "network");
    defer j.destroy();
    while (s.strips.items.len < Session.max_strips - 3) _ = try s.addTrack(.midi);
    const full = try Project.essence(alloc, s);
    try std.testing.expectError(error.NeedsTracks, j.insert(s));
    try std.testing.expectError(error.NeedsTracks, Apart.create(io, s, s.at(it).?.id(), .all, Turns.network("network")));
    try equal(full, try Project.essence(alloc, s));
    // Two are enough for the voice and the rest, and three if there are no drums.
    try equal(1, try r.go(0, .voice, "network"));
    try expect(s.strips.items.len == Session.max_strips - 1 and try s.history.undo(s));
    const some = try r.take(0, .voice, "network");
    defer some.destroy();
    try some.insert(s);
    try expect(try s.history.undo(s));
}
test "a stream without anything in it gets no track, and files that were changed do not count" {
    var r = try Rig.init(480_000);
    defer r.deinit();
    const s = r.s;
    const want = try r.sounds(0);
    defer alloc.free(want);
    try equal(1, try r.go(0, .all, "no drums"));
    try equal(5, s.strips.items.len);
    try std.testing.expectEqualStrings("Bass", s.strips.items[3].name.text());
    {
        const got = try r.sounds(0);
        defer alloc.free(got);
        try expect(apart(want, got) < -110);
    }
    try expect(try s.history.undo(s));
    try equal(1, try r.folders());
    try equal(0, try r.go(0, .all, "no drums"));
    const path = try alloc.dupe(u8, r.clip(2, 0).comp.first().?.path);
    defer alloc.free(path);
    // One file is another one now, or is gone, or is no sound any more.
    for (0..3) |way| {
        try expect(try s.history.undo(s));
        std.Io.Dir.cwd().deleteFile(io, path) catch {};
        if (way == 0) try Recorder.writeAll(io, path, 48000, r.clip(1, 0).comp.first().?.frames);
        if (way == 2) try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = "nothing" });
        // The first time everything is made again, beside the old folder.
        try equal(@as(u32, if (way == 0) 1 else 0), try r.go(0, .all, "no drums"));
        try equal(2, try r.folders());
        const got = try r.sounds(0);
        defer alloc.free(got);
        try expect(apart(want, got) < -110);
        try expect(std.mem.find(u8, r.clip(2, 0).comp.first().?.path, " 2/") != null);
    }
    // Another network has a folder of its own.
    try expect(try s.history.undo(s));
    try equal(1, try r.go(0, .all, "network"));
    try equal(3, try r.folders());
    // Without a place for files, the sounds are only in memory.
    try expect(try s.history.undo(s));
    s.recorder.io = null;
    try equal(1, try r.go(0, .all, "network"));
    try std.testing.expectEqualStrings("Song 124 BPM 1 Voice.wav", r.clip(2, 0).comp.first().?.path);
    try equal(3, try r.folders());
}
test "a part can be taken apart as well, and all of it is still cut at the same places" {
    var r = try Rig.init(960_000);
    defer r.deinit();
    const s = r.s;
    r.clip(1, 0).steps = 16;
    r.clip(1, 0).comp.takes[0].from = 200_000;
    r.clip(1, 0).warp = .tones;
    const want = try r.sounds(0);
    defer alloc.free(want);
    _ = try r.go(0, .voice, "network");
    // What is left without the voice stands on the fourth track.
    const j = try Apart.create(io, s, s.at(.{ .strip = 3, .scene = 0 }).?.id(), .all, Turns.network("network"));
    defer j.destroy();
    try j.start();
    while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
    try j.insert(s);
    // The voice is not in there any more, but its turns are, as silence.
    try expect(s.strips.items.len == 8 or s.strips.items.len == 7);
    for (4..s.strips.items.len) |i| {
        const o = r.clip(i, 0).comp.first().?.origin.?;
        try expect(o.sound == r.clip(1, 0).comp.first().? and s.leads(i) == Session.bit(3) and Groups.over(s, i) == 1);
        try equal(200_000, o.from + r.clip(i, 0).comp.takes[0].from);
    }
    const got = try r.sounds(0);
    defer alloc.free(got);
    try expect(apart(want, got) < -110);
    // And it all comes back with the project.
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    back.launchScene(0);
    back.stop(0);
    const later = try render(back, around);
    defer alloc.free(later);
    try expect(apart(want, later) < -110);
}

test "CL1 selected region, recombination, cache and saved project preserve both stems" {
    var r = try Rig.init(120_000);
    defer r.deinit();
    const s = r.s;
    const c = r.clip(1, 0);
    c.comp.takes[0].from = 15000;
    c.comp.takes[0].tempo = 12000;
    c.steps = 4;
    c.warp = .beats;
    try s.history.mark(s);
    const source = c.comp.first().?;
    const j = try r.take(0, .drums, "nowhere");
    defer j.destroy();
    try expect(!j.known and j.from == 15000 and j.to == 39000);
    try equal(1000, j.share());
    const drums = j.parts.get(.drums).?;
    const rest = j.parts.get(.rest).?;
    try expect(power(drums.frames) > 0 and power(rest.frames) > 0);
    try equal(j.to - j.from, drums.frames.len);
    for (drums.frames, rest.frames, source.frames[j.from..j.to]) |d, v, x| {
        try expect(@reduce(.Max, @abs((d + v) - x)) < 1e-6);
    }
    try j.insert(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const back = try Project.read(alloc, 48000, text);
    defer back.destroy();
    for ([_]Sound.Stream{ .drums, .rest }, 2..) |role, i| {
        const t = back.at(.{ .strip = i, .scene = 0 }).?.body.sound.comp.first().?;
        try equal(role, t.origin.?.stream);
        try equal(15000, t.origin.?.from);
        try equal(Session.bit(1), back.leads(i));
    }
    try expect(try s.history.undo(s));
    const cached = try r.take(0, .drums, "different");
    defer cached.destroy();
    try expect(cached.known);
    try expect(try r.folders() == 1);
    cached.stop();
    try std.testing.expectError(error.Enough, cached.insert(s));
}
