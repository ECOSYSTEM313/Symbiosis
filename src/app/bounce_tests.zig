//! Exports whole songs, and compares the files with what the rack plays.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Greeting = @import("greeting.zig");
const Files = @import("sound.zig");
const Bounce = @import("bounce.zig");
const Writer = @import("writer.zig");
const Options = @import("options.zig");
const Module = @import("../rack/module.zig");
const Curves = @import("../rack/curves.zig");
const Outlet = @import("../rack/outlet.zig");
const fake = @import("../rack/plugin/fake.zig");
const Sound = Module.Tape.Sound;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const never = std.math.maxInt(u64);
const bar = 96000;

test "Slice X4 on an empty audio track exports its embedded source only when enabled" {
    const s = try Greeting.empty(alloc, 48000);
    defer s.destroy();
    const m = try s.load(2, .{ .kind = .slice_x4 }, null);
    var parts: [Session.scenes]Bounce.Part = undefined;
    try set(s, .{ .what = 0 });
    const frames: [1024]Pair = @splat(.{ 0.2, -0.3 });
    m.state.slice_x4.source.store(try Module.SliceX4.Source.init(alloc, "Snare", 48000, &frames), .release);
    try std.testing.expectError(error.NothingToExport, Bounce.plan(s, &parts, 1));
    m.set(Module.SliceX4.P.ix(.source), 1);
    try equal(s.time.meters.span(0, 1), (try Bounce.plan(s, &parts, 1))[0].ticks);
    try equal(s.time.meters.span(0, 4), (try Bounce.plan(s, &parts, 0))[0].ticks);
    m.off.store(true, .monotonic);
    try std.testing.expectError(error.NothingToExport, Bounce.plan(s, &parts, 1));
}

test "routing cable bounce takes only active audio feeds and no parameter CV" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const x = &s.strips.items[i];
    const lfo = try s.put(.lfo, 0, 0);
    try s.connect(.{ .from = lfo.id, .output = 0, .to = x.channel.id, .input = x.channel.cvInput(0).?, .depth = -57 });
    const place = Bounce.Place{ .folder = "", .name = "Channel", .only = .{ .strip = i, .part = .{ .scene = 0, .ticks = 960 }, .speed = 120 } };
    const j = try Bounce.create(io, alloc, s, place);
    defer j.destroy();
    try equal(1, j.streams.len);
    try equal(1, j.streams[0].taps.len);
    try equal(x.module.id, j.streams[0].taps[0].module.?.id);
    try s.setCable(.{ .from = x.module.id, .output = 0, .to = x.channel.id, .input = 0 }, true, 100);
    try std.testing.expectError(error.Silent, Bounce.create(io, alloc, s, place));
}

test "routing cable muted output is not exported as a separate live stem" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const x = s.strips.items[0].channel;
    const route = for (s.patch.cables.items) |c| {
        if (c.from == x.id and c.output == 0) break c;
    } else return error.NoOutlet;
    try s.setCable(route, true, 100);
    try set(s, .{ .what = 3, .files = 1 });
    for (0..3) |mode| {
        try set(s, .{ .stems = @as(i32, @intCast(mode)) });
        try std.testing.expectError(error.Silent, Bounce.create(io, alloc, s, .{ .folder = "", .name = "Muted" }));
    }
}

/// A project, and a folder for what comes of it.
const Rig = struct {
    s: *Session,
    tmp: std.testing.TmpDir,
    folder: []u8,
    /// Takes the project over. Files of floats are exact.
    fn init(s: *Session) !Rig {
        errdefer s.destroy();
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Exports", .{tmp.sub_path});
        try set(s, .{ .bits = 32, .tail = 0 });
        return .{ .s = s, .tmp = tmp, .folder = folder };
    }
    fn deinit(r: *Rig) void {
        r.s.destroy();
        r.tmp.cleanup();
        alloc.free(r.folder);
    }
    fn begin(r: *Rig, name: []const u8) !*Bounce {
        return Bounce.create(io, alloc, r.s, .{ .folder = r.folder, .name = name });
    }
    fn run(r: *Rig, name: []const u8) !*Bounce {
        const j = try r.begin(name);
        j.run();
        errdefer j.destroy();
        try good(j);
        return j;
    }
    /// The sound of the only file that is made.
    fn one(r: *Rig, name: []const u8) !*Sound {
        const j = try r.run(name);
        defer j.destroy();
        try equal(1, j.made.items.len);
        return look(j, 0);
    }
    /// All files and folders that are there, one name per line, in order.
    fn list(r: *const Rig) ![]u8 {
        var names: std.ArrayList([]const u8) = .empty;
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const a = arena.allocator();
        if (std.Io.Dir.cwd().openDir(io, r.folder, .{ .iterate = true })) |dir| {
            defer dir.close(io);
            var it = try dir.walk(a);
            while (try it.next(io)) |x| try names.append(a, try a.dupe(u8, x.path));
        } else |_| {}
        std.mem.sort([]const u8, names.items, {}, struct {
            fn before(_: void, x: []const u8, y: []const u8) bool {
                return std.mem.lessThan(u8, x, y);
            }
        }.before);
        return std.mem.join(alloc, "\n", names.items);
    }
    fn holds(r: *const Rig, want: []const u8) !void {
        const all = try r.list();
        defer alloc.free(all);
        try std.testing.expectEqualStrings(want, all);
    }
};
fn set(s: *Session, how: anytype) !void {
    inline for (@typeInfo(@TypeOf(how)).@"struct".field_names) |name| try expect(s.bounce.set(@field(Options.Id, name), @field(how, name)));
}
fn good(j: *const Bounce) !void {
    if (j.trouble) |e| return e;
    try equal(.done, j.state.load(.monotonic));
    try equal(1000, j.share.load(.monotonic));
}
/// A file as it is, and what the export has said about it.
fn look(j: *const Bounce, i: usize) !*Sound {
    const m = j.made.items[i];
    const x = try Files.open(alloc, m.path);
    errdefer x.release();
    try equal(m.seconds, @as(f64, @floatFromInt(x.frames.len)) / x.rate);
    return x;
}
fn top(x: []const Pair) f32 {
    var most: f32 = 0;
    for (x) |v| most = @max(most, @reduce(.Max, @abs(v)));
    return most;
}
fn same(want: []const Pair, got: []const Pair, within: f32) !void {
    try equal(want.len, got.len);
    for (want, got, 0..) |a, b, i| if (!(@reduce(.Max, @abs(a - b)) <= within)) {
        std.debug.print("frame {d}: {any} instead of {any}\n", .{ i, b, a });
        return error.Different;
    };
}
/// What the rack plays while the song goes, and after it has stopped.
fn played(s: *Session, song: usize, rest: usize) ![]Pair {
    const late = s.engine.plans.getLast().late;
    const all = try alloc.alloc(Pair, late + song + rest);
    defer alloc.free(all);
    for ([_][]Pair{ all[0..song], all[song..] }, [_]bool{ true, false }) |part, on| {
        s.engine.playing.store(on, .release);
        var i: usize = 0;
        while (i < part.len) : (i += 512) s.engine.render(part[i..@min(part.len, i + 512)]);
    }
    return alloc.dupe(Pair, all[late..]);
}
fn noise(seed: u64, frames: usize) ![]Pair {
    const all = try alloc.alloc(Pair, frames);
    var random = std.Random.DefaultPrng.init(seed);
    for (all) |*x| x.* = .{ random.random().float(f32) - 0.5, random.random().float(f32) - 0.5 };
    return all;
}
/// Two tracks for sounds, which play them as they are.
const first = 2;
const second = 3;
fn quiet() !*Session {
    const s = try Greeting.empty(alloc, 48000);
    errdefer s.destroy();
    s.engine.tempo.store(120, .monotonic);
    s.out.set(0, 100);
    // Nobody hears the returns, but they take their time.
    for ([_]Module.Kind{ .crystal_caves, .echo }) |kind| {
        const m = for (s.patch.modules.items) |m| {
            if (m.kind == kind) break m;
        } else unreachable;
        try s.removeModule(m.id);
    }
    return s;
}
/// A clip of noise, and what is in it.
fn hiss(s: *Session, track: usize, scene: usize, bars: usize) ![]const Pair {
    const spot = Session.Spot{ .strip = track, .scene = scene };
    const all = try noise(100 * track + scene, bars * bar);
    try s.addSound(spot, try .init(alloc, "noise", 48000, all));
    const c = &s.at(spot).?.body.sound;
    c.warp = .off;
    c.steps = @intCast(16 * bars);
    return all;
}

test "a file has what the rack plays, bit by bit, and the project itself hears nothing of it" {
    var r = try Rig.init(try Greeting.demo(alloc, 48000));
    defer r.deinit();
    const s = r.s;
    // All of it, but in less time.
    const tempo = 240;
    s.engine.tempo.store(tempo, .monotonic);
    try set(s, .{ .tail = 1 });
    // The metronome is not in a file.
    Session.Timeline.toggleClick(s);
    try s.history.mark(s);
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    const file = try r.one("Song");
    defer file.release();
    const after = try Project.write(alloc, s);
    defer alloc.free(after);
    try std.testing.expectEqualStrings(before, after);
    try expect(!s.engine.playing.load(.monotonic) and s.engine.frames.load(.monotonic) == 0);
    try expect(!try s.history.undo(s));
    // The longest clip decides about the length. One second follows.
    const again = try Project.read(alloc, 48000, before);
    defer again.destroy();
    try expect(again.time.click.on);
    Session.Timeline.toggleClick(again);
    var most: i64 = 0;
    for (s.strips.items) |*x| if (x.clips[0]) |c| {
        most = @max(most, c.length());
    };
    const song: usize = @intFromFloat(@as(f64, @floatFromInt(most)) / 3840 * 240 / tempo * 48000);
    const want = try played(again, song, 48000);
    defer alloc.free(want);
    try expect(top(want) > 0.2 and top(want) < 1);
    try same(want, file.frames, 0);
    try r.holds("Song.wav");
}
test "a song through the devices of a studio is the same in a file, and after it was saved" {
    var r = try Rig.init(try Greeting.demo(alloc, 48000));
    defer r.deinit();
    const s = r.s;
    const last = s.strips.items.len;
    var room: [Session.longest]u32 = undefined;
    _ = try s.load(last, .{ .kind = .console }, s.chain(last, &room)[0]);
    _ = try s.load(last, .{ .kind = .tape_machine }, s.chain(last, &room)[1]);
    _ = try s.load(last, .{ .kind = .loudness }, null);
    _ = try s.load(0, .{ .kind = .preamp }, null);
    s.launchScene(0);
    s.engine.playing.store(false, .release);
    try set(s, .{ .bars = 1 });
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    again.launchScene(0);
    const file = try r.one("Song");
    defer file.release();
    const song = file.frames.len;
    const want = try played(s, song, 0);
    defer alloc.free(want);
    const got = try played(again, song, 0);
    defer alloc.free(got);
    try expect(top(want) > 0.2);
    try same(want, got, 0);
    try same(want, file.frames, 0);
}
test "what somebody has built sounds the same in a file" {
    var r = try Rig.init(try Greeting.demo(alloc, 48000));
    defer r.deinit();
    const s = r.s;
    s.engine.tempo.store(240, .monotonic);
    try set(s, .{ .tail = 1 });
    const track = try s.addTrack(.midi);
    _ = try s.load(track, .{ .voice = .protein_osc }, null);
    const c = s.at(.{ .strip = 1, .scene = 0 }) orelse s.at(.{ .strip = 0, .scene = 0 }).?;
    try s.putClip(.{ .strip = track, .scene = 0 }, c);
    // Noise, chance and time, which all have to begin at the same place.
    const m = try s.load(track, .{ .kind = .protein_effect }, null);
    var fault: @import("protein").Program.Fault = .{};
    try m.state.protein.change(m, "protein effect Rain\nknob wet 0 to 1 at 0.5\nx = random(beat(0.25) < 0.5)\nout = in * (1 + x * 0.5) + noise() * follow(in) * wet + delay(in, 40) * beat(2)", true, &fault, null);
    m.set(0, 800);
    try s.history.mark(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const file = try r.one("Rain");
    defer file.release();
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    const want = try played(again, file.frames.len - 48000, 48000);
    defer alloc.free(want);
    try expect(top(want) > 0.2);
    try same(want, file.frames, 0);
}
test "tracks begin with the same beat as the master, and together they are the master" {
    var r = try Rig.init(try Greeting.demo(alloc, 48000));
    defer r.deinit();
    const s = r.s;
    // One of them comes late, and the limiter of the master once more.
    _ = try s.load(0, .{ .kind = .limiter }, null);
    s.out.set(0, 100);
    for (s.strips.items) |*x| x.channel.set(0, @divTrunc(x.channel.get(0), 4));
    try set(s, .{ .files = 2, .bars = 2, .tail = 1 });
    s.strips.items[1].channel.set(2, 1);
    s.at(.{ .strip = 0, .scene = 0 }).?.name = .from("Beat/1");
    const j = try r.run("Song");
    defer j.destroy();
    // A track that is mute makes no file. The one clip that has a name is in it.
    try r.holds("Song\nSong/Song 01 Drums - Beat-1.wav\nSong/Song 03 Grain 24.wav\nSong/Song 04 Pluck.wav\nSong/Song 05 A Caves.wav\nSong/Song 06 B Echo.wav\nSong/Song.wav");
    try equal(6, j.made.items.len);
    const master = try look(j, 0);
    defer master.release();
    const sum = try alloc.alloc(Pair, master.frames.len);
    defer alloc.free(sum);
    @memset(sum, sig.both(0));
    for (1..6) |i| {
        const x = try look(j, i);
        defer x.release();
        try equal(j.made.items[i].peak, top(x.frames));
        for (sum, x.frames) |*v, y| v.* += y;
    }
    try expect(top(sum) > 0.05);
    try same(master.frames, sum, 0.000002);
}
/// The same at half the level.
fn half(want: []const Pair, got: []const Pair) !void {
    for (want, got) |x, y| if (@reduce(.Max, @abs(x - y * sig.both(2))) > 0.00001) return error.Different;
}
test "a track that goes through another one is in the file of that, and is as mute as that" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const part = try s.addTrack(.audio);
    const a = try hiss(s, first, 0, 1);
    const b = try hiss(s, second, 0, 1);
    const c = try hiss(s, part, 0, 1);
    _ = try hiss(s, part, 1, 3);
    try s.pour(part, first);
    // All of it stays below the limiter.
    for ([_]usize{ first, second }) |i| s.strips.items[i].channel.set(0, 50);
    s.launchScene(0);
    s.engine.playing.store(false, .release);
    try set(s, .{ .files = 2 });
    const j = try r.run("Song");
    defer j.destroy();
    try equal(3, j.made.items.len);
    try r.holds("Song\nSong/Song 03 Audio - noise.wav\nSong/Song 04 Audio - noise.wav\nSong/Song.wav");
    var files: [3]*Sound = undefined;
    for (&files, 0..) |*x, i| x.* = try look(j, i);
    defer for (files) |x| x.release();
    for (files[0].frames, files[1].frames, files[2].frames, a, b, c) |all, one, other, x, y, z| {
        if (@reduce(.Max, @abs(one * sig.both(2) - x - z)) > 0.00001 or @reduce(.Max, @abs(other * sig.both(2) - y)) > 0.00001 or @reduce(.Max, @abs(all - one - other)) > 0.00001) return error.Different;
    }
    // Whoever wants its clip hears that, even if the other track is mute.
    s.strips.items[first].channel.set(2, 1);
    s.show(.{ .strip = part, .scene = 0 });
    try set(s, .{ .what = 2, .files = 0 });
    const clip = try r.one("Clip");
    defer clip.release();
    try half(c, clip.frames);
    // In the song nobody does, so a scene with nothing else is left out.
    try set(s, .{ .what = 1, .from = 1, .to = 2 });
    const song = try r.one("Rest");
    defer song.release();
    try half(b, song.frames);
    try equal(bar, song.frames.len);
    // What it sends to a return is heard.
    s.strips.items[part].channel.set(5, 20);
    const more = try r.one("More");
    defer more.release();
    try equal(4 * bar, more.frames.len);
    try expect(top(more.frames[2 * bar ..]) > 0.01);
}
/// The files of an export by the ends of their names, all of them and in this order.
fn named(j: *const Bounce, comptime names: []const []const u8) ![names.len]*Sound {
    var all: [names.len]*Sound = undefined;
    errdefer for (j.made.items) |m| std.debug.print("{s}\n", .{m.path});
    try equal(names.len, j.made.items.len);
    for (names, j.made.items) |name, m| try expect(std.mem.endsWith(u8, m.path, name));
    for (&all, 0..) |*x, i| x.* = try look(j, i);
    return all;
}
/// A mix of sounds, each with its level.
fn mixed(parts: []const []const Pair, levels: []const f32) ![]Pair {
    const all = try alloc.alloc(Pair, parts[0].len);
    @memset(all, sig.both(0));
    for (parts, levels) |x, level| for (all, x) |*v, w| {
        v.* += w * sig.both(level);
    };
    return all;
}
fn is(file: *const Sound, parts: []const []const Pair, levels: []const f32) !void {
    const want = try mixed(parts, levels);
    defer alloc.free(want);
    try same(want, file.frames, 0.00001);
}
test "a group is one file, or its tracks have files of their own, and nothing is there twice" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try s.addTrack(.audio);
    _ = try s.addTrack(.audio);
    // The third is late, which nobody may hear.
    _ = try s.load(4, .{ .kind = .limiter }, null);
    const a = try hiss(s, 2, 0, 1);
    const b = try hiss(s, 3, 0, 1);
    const c = try hiss(s, 4, 0, 1);
    const d = try hiss(s, 5, 0, 1);
    for (2..6) |i| s.strips.items[i].channel.set(0, 40);
    // The first and the third, at half their level, and a bit of the group goes to a
    // return. That has a level of its own.
    const g = try Session.Groups.gather(s, 1 << 2 | 1 << 4);
    s.strips.items[g].channel.set(0, 50);
    s.strips.items[g].channel.set(5, 20);
    s.strips.items[7].channel.set(0, 100);
    s.strips.items[g].name = .from("Pair");
    s.launchScene(0);
    s.engine.playing.store(false, .release);
    try set(s, .{ .files = 2 });
    const master = [_]f32{ 0.24, 0.4, 0.24, 0.4 };
    {
        const j = try r.run("One");
        defer j.destroy();
        const x = try named(j, &.{ "One.wav", "One 03 Pair.wav", "One 06 Audio - noise.wav", "One 07 Audio - noise.wav", "One 08 A Caves.wav" });
        defer for (x) |y| y.release();
        try is(x[0], &.{ a, b, c, d }, &master);
        try is(x[1], &.{ a, c }, &.{ 0.2, 0.2 });
        try is(x[2], &.{b}, &.{0.4});
        try is(x[3], &.{d}, &.{0.4});
        try is(x[4], &.{ a, c }, &.{ 0.04, 0.04 });
    }
    // Every track by itself. What the group does with them is not in there, but for
    // what it sends.
    try set(s, .{ .stems = 1 });
    {
        const j = try r.run("Two");
        defer j.destroy();
        const x = try named(j, &.{ "Two.wav", "Two 04 Audio - noise.wav", "Two 05 Audio - noise.wav", "Two 06 Audio - noise.wav", "Two 07 Audio - noise.wav", "Two 08 A Caves.wav" });
        defer for (x) |y| y.release();
        try is(x[0], &.{ a, b, c, d }, &master);
        for (x[1..5], [_][]const Pair{ a, c, b, d }) |y, z| try is(y, &.{z}, &.{0.4});
        try is(x[5], &.{ a, c }, &.{ 0.04, 0.04 });
    }
    // Voice, drums, bass and the rest. A group that says what it is goes as a whole.
    try set(s, .{ .stems = 2 });
    s.strips.items[g].stem = .drums;
    s.strips.items[3].stem = .voice;
    s.strips.items[5].stem = .voice;
    s.strips.items[7].stem = .drums;
    {
        const j = try r.run("Three");
        defer j.destroy();
        const x = try named(j, &.{ "Three.wav", "Three Voice.wav", "Three Drums.wav", "Three Rest.wav" });
        defer for (x) |y| y.release();
        try is(x[1], &.{b}, &.{0.4});
        try is(x[2], &.{ a, c }, &.{ 0.24, 0.24 });
        try is(x[3], &.{d}, &.{0.4});
    }
    // If only its tracks say it, they go where they belong.
    s.strips.items[g].stem = null;
    s.strips.items[4].stem = .bass;
    {
        const j = try r.run("Four");
        defer j.destroy();
        const x = try named(j, &.{ "Four.wav", "Four Voice.wav", "Four Drums.wav", "Four Bass.wav", "Four Rest.wav" });
        defer for (x) |y| y.release();
        try is(x[1], &.{ a, b }, &.{ 0.4, 0.4 });
        try is(x[2], &.{ a, c }, &.{ 0.04, 0.04 });
        try is(x[3], &.{c}, &.{0.4});
        try is(x[4], &.{d}, &.{0.4});
    }
    // While the group is mute, its tracks are.
    s.strips.items[g].channel.set(2, 1);
    s.balance();
    try set(s, .{ .stems = 1, .files = 1 });
    const j = try r.run("Five");
    defer j.destroy();
    for (try named(j, &.{ "Five 06 Audio - noise.wav", "Five 07 Audio - noise.wav" })) |x| x.release();
}
test "a track that others go through has only its own clips in its own file" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const part = try s.addTrack(.audio);
    const a = try hiss(s, first, 0, 1);
    const b = try hiss(s, part, 0, 1);
    _ = try s.load(part, .{ .kind = .limiter }, null);
    _ = try Session.Groups.move(s, part, .{ .before = first + 1, .into = s.strips.items[first].module.id });
    // An effect of both of them, and a send that belongs to both.
    const crusher = try s.load(first, .{ .kind = .limiter }, null);
    // Together they stay below what the limiter lets pass.
    s.strips.items[first].channel.set(0, 50);
    s.strips.items[first + 1].channel.set(0, 40);
    s.launchScene(0);
    s.engine.playing.store(false, .release);
    try set(s, .{ .files = 2, .stems = 1 });
    {
        const j = try r.run("One");
        defer j.destroy();
        const x = try named(j, &.{ "One.wav", "One 03 Audio - noise.wav", "One 04 Audio - noise.wav" });
        defer for (x) |y| y.release();
        try is(x[0], &.{ a, b }, &.{ 0.5, 0.2 });
        try is(x[1], &.{a}, &.{1});
        try is(x[2], &.{b}, &.{0.4});
    }
    s.strips.items[first + 1].stem = .bass;
    try set(s, .{ .stems = 2 });
    {
        const j = try r.run("Two");
        defer j.destroy();
        const x = try named(j, &.{ "Two.wav", "Two Bass.wav", "Two Rest.wav" });
        defer for (x) |y| y.release();
        try is(x[1], &.{b}, &.{0.4});
        try is(x[2], &.{a}, &.{1});
    }
    // Two oscillators and a mixer of its own are its own sound as well, but not a
    // mixer that has the other track in it.
    try s.removeModule(crusher.id);
    const channel = s.strips.items[first].channel;
    const tape = s.strips.items[first].module;
    const mix = try s.addModule(.mix, 20);
    const both = try s.addModule(.mix, 20);
    try s.disconnect(.{ .from = tape.id, .output = 0, .to = channel.id, .input = 0 });
    try s.connect(.{ .from = tape.id, .output = 0, .to = mix.id, .input = 0 });
    try s.connect(.{ .from = mix.id, .output = 0, .to = channel.id, .input = 0 });
    try s.connect(.{ .from = s.strips.items[first + 1].channel.id, .output = 0, .to = both.id, .input = 0 });
    try s.connect(.{ .from = both.id, .output = 0, .to = channel.id, .input = 0 });
    try set(s, .{ .stems = 1, .files = 1 });
    const j = try r.run("Three");
    defer j.destroy();
    const x = try named(j, &.{ "Three 03 Audio - noise.wav", "Three 04 Audio - noise.wav" });
    defer for (x) |y| y.release();
    const level = @as(f32, @floatFromInt(mix.get(0))) / 100;
    try is(x[0], &.{a}, &.{level});
    try is(x[1], &.{b}, &.{0.4});
}
test "scenes follow one another without a gap, and what is empty is left out" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 1, 1);
    const b = try hiss(s, second, 1, 2);
    const c = try hiss(s, first, 4, 2);
    const d = try hiss(s, first, 9, 1);
    // Both at once stay below the limiter.
    for (s.strips.items) |*x| x.channel.set(0, 50);
    // The order of the two ends makes no difference.
    try set(s, .{ .what = 1, .from = 16, .to = 1 });
    const all = try r.one("Song");
    defer all.release();
    try equal(5 * bar, all.frames.len);
    for (0..2) |k| for (0..bar) |i| {
        const x = all.frames[k * bar + i];
        if (@reduce(.Max, @abs(x * sig.both(2) - a[i] - b[k * bar + i])) > 0.00001) return error.Different;
    };
    // Where a clip gives way to another one, a few frames are blended.
    try half(c[1000..], all.frames[2 * bar + 1000 ..][0 .. 2 * bar - 1000]);
    try half(d[1000..], all.frames[4 * bar + 1000 ..][0 .. bar - 1000]);
    // Every scene for so many bars.
    try set(s, .{ .from = 2, .to = 5, .bars = 3 });
    const some = try r.one("Song");
    defer some.release();
    try equal(6 * bar, some.frames.len);
    try half(c[1000..], some.frames[3 * bar + 1000 ..][0 .. 2 * bar - 1000]);
    try half(c[1000..bar], some.frames[5 * bar + 1000 ..][0 .. bar - 1000]);
    try r.holds("Song 2.wav\nSong.wav");
    try set(s, .{ .from = 6, .to = 8 });
    try std.testing.expectError(error.NothingToExport, r.begin("Song"));
}
test "what comes after a clip of the grid is in the file as it is on the stage" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 1, 1);
    const b = try hiss(s, first, 2, 1);
    for (s.strips.items) |*x| x.channel.set(0, 50);
    s.at(.{ .strip = first, .scene = 1 }).?.then = .{ .after = 1, .first = .next };
    // The scene of the first one alone, for two bars.
    try set(s, .{ .what = 1, .from = 2, .to = 2, .bars = 2 });
    const all = try r.one("Song");
    defer all.release();
    try equal(2 * bar, all.frames.len);
    try half(a[1000..], all.frames[1000..bar]);
    try half(b[1000..], all.frames[bar + 1000 ..][0 .. bar - 1000]);
}
test "a sound that plays once is followed as well, after it has ended" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try hiss(s, first, 1, 1);
    _ = try hiss(s, first, 2, 1);
    const one = s.at(.{ .strip = first, .scene = 1 }).?;
    one.body.sound.loop = false;
    // Twice its length: the second half of that is silence.
    one.then = .{ .after = 2, .first = .next };
    s.launch(.{ .strip = first, .scene = 1 });
    var buf: [800]Pair = undefined;
    // A bar is two seconds here. Looked at sixty times a second, for five of them.
    for (0..5 * 60) |_| {
        s.engine.render(&buf);
        _ = s.follow();
    }
    try equal(s.at(.{ .strip = first, .scene = 2 }).?.id(), s.strips.items[first].current()[0]);
}
test "scene tempo changes determine exported frames, downbeats and duration" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 1, 1);
    const b = try hiss(s, first, 4, 1);
    const c = try hiss(s, first, 6, 1);
    try s.time.meters.set(0, 5); // 7/8
    Session.Timeline.tell(s);
    s.scene_settings[1].tempo = 240;
    s.scene_settings[3].tempo = 75; // Empty and skipped.
    s.scene_settings[4].tempo = 120;
    // Row 6 inherits 120 from row 4.
    try set(s, .{ .what = 1, .from = 1, .to = 8, .bars = 1 });
    var parts: [Session.scenes]Bounce.Part = undefined;
    try equal(4.375, Bounce.long(s, try Bounce.plan(s, &parts, null)));
    const all = try r.one("Rows");
    defer all.release();
    try equal(42000 + 84000 + 84000, all.frames.len);
    try same(a[1000..40000], all.frames[1000..40000], 0.00001);
    try same(b[1000..82000], all.frames[43000..124000], 0.00001);
    try same(c[1000..82000], all.frames[127000..208000], 0.00001);
    try equal(120, s.engine.speed());
    try equal(0, s.time.tempos.items.len);
    // Launching a single clip doesn't launch the row.
    s.show(.{ .strip = first, .scene = 1 });
    try set(s, .{ .what = 2 });
    try equal(1.75, Bounce.long(s, try Bounce.plan(s, &parts, null)));
    const single = try r.one("Single");
    defer single.release();
    try equal(84000, single.frames.len);
    // With tempo changes on the timeline a launched row leaves the tempo alone. The
    // exported rows then go at the tempo that is heard, as they do when launched.
    try set(s, .{ .what = 1, .from = 1, .to = 8, .bars = 1 });
    _ = try Session.Timeline.addTempo(s, 960 * 400, 90);
    try expect(!s.engine.rowsSetTempo());
    try equal(120, s.engine.speed());
    try equal(5.25, Bounce.long(s, try Bounce.plan(s, &parts, null)));
    const led = try r.one("Led");
    defer led.release();
    try equal(3 * 84000, led.frames.len);
    try same(a[1000..82000], led.frames[1000..82000], 0.00001);
    try same(b[1000..82000], led.frames[85000..166000], 0.00001);
    try same(c[1000..82000], led.frames[169000..250000], 0.00001);
    try equal(1, s.time.tempos.items.len);
}
test "the open clip is heard alone, even if its track is mute" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try hiss(s, first, 0, 1);
    const b = try hiss(s, second, 3, 1);
    s.launch(.{ .strip = first, .scene = 0 });
    s.engine.playing.store(false, .release);
    s.show(.{ .strip = second, .scene = 3 });
    // An odd length is kept, as it goes round in the grid.
    s.sound().?.steps = 11;
    s.strips.items[first].channel.set(3, 1);
    s.balance();
    s.strips.items[second].channel.set(2, 1);
    try set(s, .{ .what = 2 });
    const x = try r.one("Clip");
    defer x.release();
    try equal(66000, x.frames.len);
    try same(b[0..66000], x.frames, 0.00001);
    // What plays is something else.
    try set(s, .{ .what = 0 });
    const y = try r.one("Clip");
    defer y.release();
    try equal(bar, y.frames.len);
    s.show(.{ .strip = 0, .scene = 7 });
    try set(s, .{ .what = 2 });
    try std.testing.expectError(error.NothingToExport, r.begin("Clip"));
}
test "faders move in a file where the clips move them, and stay where they are in the project" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const sound = try hiss(s, first, 0, 2);
    const fader = s.strips.items[first].channel;
    fader.set(0, 20);
    // Silent for a beat, then loud, and down again in the second bar.
    const c = s.at(.{ .strip = first, .scene = 0 }).?.curves();
    const w = c.place(.{ .id = fader.id }, false).?;
    const loud = Curves.valueOf(fader.shareAt(0, 100));
    try expect(c.draw(w, 0, 7680, 0, 0, 959, 0) and c.draw(w, 0, 7680, 960, loud, 3839, loud) and c.draw(w, 0, 7680, 3840, loud, 7679, 0));
    s.commit();
    try set(s, .{ .what = 1, .from = 1, .to = 1 });
    const file = try r.one("Song");
    defer file.release();
    try equal(2 * bar, file.frames.len);
    const beat = bar / 4;
    // Knobs glide for a few frames.
    try expect(top(file.frames[1000 .. beat - 100]) < 0.001);
    try same(sound[beat + 3000 .. bar], file.frames[beat + 3000 .. bar], 0.001);
    var last: f32 = 1;
    for (0..4) |k| {
        const now = top(file.frames[bar + k * beat ..][0..beat]);
        try expect(now < last);
        last = now;
    }
    try expect(last < 0.1);
    try equal(20, fader.get(0));
    // Without the lane it is as loud as its fader says.
    s.setMode(first, .off);
    const plain = try r.one("Plain");
    defer plain.release();
    try std.testing.expectApproxEqAbs(top(sound) * 0.2, top(plain.frames), 0.001);
}
test "a loop has its own echoes at its beginning" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 0, 1);
    // Loud only at its end, so that the echo comes after it.
    @memset(@constCast(a[0 .. bar - 4000]), sig.both(0));
    s.launch(.{ .strip = first, .scene = 0 });
    const echo = try s.load(first, .{ .kind = .echo }, null);
    try expect(echo.setNamed("MIX", 50) and echo.setNamed("FEEDBACK", 50) and echo.setNamed("MOD", 0));
    try set(s, .{ .tail = Options.loop });
    const once = try r.one("Loop");
    defer once.release();
    try set(s, .{ .bars = 2 });
    const twice = try r.one("Loop");
    defer twice.release();
    try equal(bar, once.frames.len);
    try equal(2 * bar, twice.frames.len);
    try expect(top(once.frames[0 .. bar / 2]) > 0.05);
    try same(once.frames, twice.frames[0..bar], 0.0001);
    try same(once.frames, twice.frames[bar..], 0.0001);
    // Without the loop there is silence at first.
    try set(s, .{ .tail = 0 });
    const plain = try r.one("Loop");
    defer plain.release();
    try equal(0, top(plain.frames[0 .. bar - 4000]));
}
test "a file ends once it is quiet, and what never ends is faded out" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try hiss(s, first, 0, 1);
    s.launch(.{ .strip = first, .scene = 0 });
    try set(s, .{ .tail = Options.quiet });
    // Nothing follows.
    const dry = try r.one("Dry");
    defer dry.release();
    try expect(dry.frames.len >= bar and dry.frames.len < bar + 26000);
    try expect(top(dry.frames[bar - 100 .. bar]) > 0.2);
    const echo = try s.load(first, .{ .kind = .echo }, null);
    try expect(echo.setNamed("MIX", 50) and echo.setNamed("FEEDBACK", 60));
    const wet = try r.one("Wet");
    defer wet.release();
    // It has died away by then, and half a second of what is left fades.
    const n = wet.frames.len;
    try expect(n > 2 * bar and n < 10 * bar);
    try expect(top(wet.frames[n - 24000 ..]) < 0.0003 and top(wet.frames[n - 30000 .. n - 23990]) > 0.00005);
    try expect(top(wet.frames[n - 1 ..]) < 0.0000001);
    // This one goes on for good.
    const hum = try s.put(.analog, 0, 0);
    try s.connect(.{ .from = hum.id, .output = 0, .to = s.out.id, .input = 0 });
    const x = try r.one("Hum");
    defer x.release();
    const end = x.frames.len;
    try equal(bar + 20 * 48000, end);
    try expect(top(x.frames[end - 150000 ..][0..5000]) > 0.05);
    try expect(top(x.frames[end - 500 ..]) < 0.001);
}
test "loudness and fades are as asked, and the tracks keep their balance" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 0, 1);
    _ = try hiss(s, second, 0, 1);
    s.strips.items[second].channel.set(0, 25);
    s.launchScene(0);
    try set(s, .{ .files = 2, .level = -6, .fade_in = 500, .fade_out = 1000 });
    const j = try r.run("Song");
    defer j.destroy();
    var files: [3]*Sound = undefined;
    var n: usize = 0;
    defer for (files[0..n]) |x| x.release();
    for (&files, 0..) |*x, i| {
        x.* = try look(j, i);
        n += 1;
    }
    const six = std.math.pow(f32, 10, -6.0 / 20.0);
    try std.testing.expectApproxEqAbs(six, j.made.items[0].peak, 0.000001);
    try std.testing.expectApproxEqAbs(six, j.made.items[1].peak, 0.000001);
    try std.testing.expectApproxEqAbs(six / 4, j.made.items[2].peak, 0.01);
    const gain = six / top(a);
    for (files[1].frames, a, 0..) |x, y, i| {
        const in = @min(1, @as(f32, @floatFromInt(i)) / 24000);
        const out = @min(1, @as(f32, @floatFromInt(bar - i)) / 48000);
        const by = gain * (0.5 - 0.5 * @cos(std.math.pi * in)) * (0.5 - 0.5 * @cos(std.math.pi * out));
        if (@reduce(.Max, @abs(x - y * sig.both(by))) > 0.0001) return error.Different;
    }
    // More than there is room for is only cut where the format says so.
    s.strips.items[first].channel.set(0, 125);
    s.strips.items[second].channel.set(0, 125);
    const rack = for (s.places.items) |p| {
        if (s.patch.find(p.id).?.kind == .limiter) break p.id;
    } else unreachable;
    try s.removeModule(rack);
    try set(s, .{ .files = 0, .level = Options.same_level, .fade_in = 0, .fade_out = 0 });
    const loud = try r.one("Loud");
    defer loud.release();
    try expect(top(loud.frames) > 1.2);
}
/// Letters of two bytes.
const long = blk: {
    var all: []const u8 = "Über";
    for (0..200) |_| all = all ++ "ü";
    break :blk all;
};
test "a file is as loud as asked, unless its peaks are in the way" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    // Noise with a few clicks that are much louder, but not for the limiter of the master.
    for ([_]usize{ first, second }) |track| {
        const all = try noise(track, 2 * bar);
        for (all, 0..) |*x, i| x.* = if (i % 30000 == 15000) sig.both(0.7) else x.* * sig.both(0.4);
        try s.addSound(.{ .strip = track, .scene = 0 }, try .init(alloc, "clicks", 48000, all));
        const c = &s.at(.{ .strip = track, .scene = 0 }).?.body.sound;
        c.warp = .off;
        c.steps = 32;
    }
    s.strips.items[second].channel.set(0, 25);
    s.launchScene(0);
    for ([_]i32{ -23, -16, Options.loudest }) |want| {
        try set(s, .{ .files = 2, .level = want, .fade_in = 500 });
        const j = try r.run("Song");
        defer j.destroy();
        const master = j.made.items[0];
        errdefer std.debug.print("{d}: {any}\n", .{ want, j.made.items });
        // It cannot be that loud without going over the top.
        const over = want == Options.loudest;
        for (j.made.items) |m| try equal(over, m.held);
        if (over) {
            try expect(master.loudness < -9.5);
            try std.testing.expectApproxEqAbs(-1, master.above, 0.05);
        } else try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(want)), master.loudness, 0.05);
        // What is said about it is true of the file that is there.
        const x = try look(j, 0);
        defer x.release();
        var m = @import("fx").Loudness.Meter.init(48000);
        for (x.frames) |v| _ = m.next(v);
        m.end();
        try std.testing.expectApproxEqAbs(m.integrated(), master.loudness, 0.001);
        try std.testing.expectApproxEqAbs(20 * @log10(m.peak), master.above, 0.001);
        // Together, the tracks are as loud as the master, and one is still louder.
        try std.testing.expectApproxEqAbs(12, j.made.items[1].loudness - j.made.items[2].loudness, 0.2);
        const one = try look(j, 1);
        defer one.release();
        const two = try look(j, 2);
        defer two.release();
        for (x.frames, one.frames, two.frames) |v, a, b| try expect(@reduce(.Max, @abs(v - a - b)) < 0.0001);
    }
}
test "names stay apart and fit any disk, and a file is only written over if that is wanted" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try hiss(s, first, 0, 1);
    s.launchScene(0);
    for ([_][]const u8{ ".a/b:c\n", ".a/b:c\n", "  ", long }) |name| (try r.run(name)).destroy();
    try set(s, .{ .files = 1, .format = 1 });
    s.strips.items[first].name = .from("Bass: 1/2");
    for (0..2) |_| (try r.run("Song")).destroy();
    try r.holds("Song\nSong 2\nSong 2/Song 03 Bass- 1-2 - noise.aiff\nSong/Song 03 Bass- 1-2 - noise.aiff\nUntitled.wav\n_a-b-c- 2.wav\n_a-b-c-.wav\n" ++ long[0..159] ++ ".wav");
    // The command line gives the whole name.
    try set(s, .{ .files = 0, .format = 0 });
    for (1..3) |bars| {
        try set(s, .{ .bars = @as(i32, @intCast(bars)) });
        const j = try Bounce.create(io, alloc, s, .{ .folder = r.folder, .name = "Again", .end = "WAV", .over = true });
        defer j.destroy();
        j.run();
        try good(j);
        const x = try look(j, 0);
        defer x.release();
        try equal(bars * bar, x.frames.len);
        try expect(std.mem.endsWith(u8, j.made.items[0].path, "/Again.WAV"));
    }
}
test "files stay apart as well on a disk that cannot rename and look in one step" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    _ = try hiss(r.s, first, 0, 1);
    r.s.launchScene(0);
    var table = io.vtable.*;
    table.dirRenamePreserve = struct {
        fn f(_: ?*anyopaque, _: std.Io.Dir, _: []const u8, _: std.Io.Dir, _: []const u8) std.Io.Dir.RenamePreserveError!void {
            return error.OperationUnsupported;
        }
    }.f;
    const stick = std.Io{ .userdata = io.userdata, .vtable = &table };
    for (0..2) |_| {
        const j = try Bounce.create(stick, alloc, r.s, .{ .folder = r.folder, .name = "Song" });
        defer j.destroy();
        j.run();
        try good(j);
    }
    try r.holds("Song 2.wav\nSong.wav");
    // Folders get their names in the same way.
    const old = try std.fs.path.join(alloc, &.{ r.folder, "New" });
    defer alloc.free(old);
    const new = try std.fs.path.join(alloc, &.{ r.folder, "Streams" });
    defer alloc.free(new);
    try std.Io.Dir.cwd().createDir(io, old, .default_dir);
    try Writer.settle(stick, old, new);
    try std.Io.Dir.cwd().createDir(io, old, .default_dir);
    try std.testing.expectError(error.PathAlreadyExists, Writer.settle(stick, old, new));
    try r.holds("New\nSong 2.wav\nSong.wav\nStreams");
}
test "nothing stays behind of an export that ends early or fails" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 0, 4);
    s.launchScene(0);
    try set(s, .{ .files = 2, .bars = 256 });
    {
        const j = try r.begin("Song");
        defer j.destroy();
        try j.start();
        while (j.state.load(.acquire) == .waits) try io.sleep(.fromMilliseconds(1), .awake);
        j.stop();
        while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
        try equal(.cancelled, j.state.load(.monotonic));
        try equal(null, j.trouble);
    }
    try r.holds("");
    {
        // Whoever closes the window does not wait for it.
        const j = try r.begin("Song");
        try j.start();
        j.destroy();
    }
    try r.holds("");
    // Nothing is heard.
    try set(s, .{ .bars = 1 });
    @memset(@constCast(a), sig.both(0));
    {
        const j = try r.begin("Song");
        defer j.destroy();
        j.run();
        try equal(.failed, j.state.load(.monotonic));
        try equal(error.Silent, j.trouble.?);
        try equal(0, j.made.items.len);
    }
    try r.holds("");
    // A file stands where the folder should be.
    const j = try Bounce.create(io, alloc, s, .{ .folder = "build.zig", .name = "Song" });
    defer j.destroy();
    j.run();
    try equal(.failed, j.state.load(.monotonic));
    try expect(j.trouble != null);
}
test "a copy of a project has the same numbers, borrows the sounds and plays on by itself" {
    const s = try Greeting.demo(alloc, 48000);
    var here = true;
    defer if (here) s.destroy();
    // Numbers have gaps once something was taken out, and pads have some as well.
    const gone = try s.addModule(.lfo, 1);
    const stays = try s.addModule(.crusher, 1);
    try s.removeModule(gone.id);
    const track = try s.addTrack(.audio);
    const sound = try hiss(s, track, 0, 2);
    s.launchScene(0);
    s.engine.playing.store(false, .release);
    const copy = try Project.fork(alloc, s, 48000);
    defer copy.destroy();
    try equal(s.patch.last_id, copy.patch.last_id);
    try equal(s.patch.modules.items.len, copy.patch.modules.items.len);
    for (s.patch.modules.items, copy.patch.modules.items) |a, b| {
        try expect(a.id == b.id and a.kind == b.kind and a.parent == b.parent and a.pad == b.pad and !a.offline and b.offline);
        for (0..a.params.len) |i| try equal(a.get(i), b.get(i));
    }
    try expect(copy.patch.find(stays.id) != null);
    const mine = copy.at(.{ .strip = track, .scene = 0 }).?.body.sound.comp.first().?;
    try expect(mine.frames.ptr == sound.ptr and mine != s.at(.{ .strip = track, .scene = 0 }).?.body.sound.comp.first().?);
    try std.testing.expectEqualSlices(u8, "noise", mine.path);
    const want = try played(s, bar, 0);
    defer alloc.free(want);
    // The original may go before the copy does.
    s.destroy();
    here = false;
    const got = try played(copy, bar, 0);
    defer alloc.free(got);
    try expect(top(want) > 0.2);
    try same(want, got, 0);
}
test "how a project is exported is saved with it, can be taken back and goes when another one opens" {
    const s = try Greeting.demo(alloc, 48000);
    defer s.destroy();
    try s.history.mark(s);
    try set(s, .{ .format = 2, .rate = 96000, .tail = Options.loop, .fade_in = 250 });
    s.bounce.name = .from("Take \"5\"");
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 44100, text);
    try expect(again.bounce.same(&s.bounce));
    // A step of its own.
    try s.history.mark(s);
    try expect(try s.history.undo(s));
    try expect(s.bounce.same(&.{}));
    try expect(try s.history.redo(s));
    try expect(again.bounce.same(&s.bounce));
    try set(s, .{ .format = 0 });
    try s.become(again);
    try equal(2, s.bounce.get(.format));
    // Names and values from another version do no harm.
    const odd = try std.mem.replaceOwned(u8, alloc, text, "{\"name\":\"format\",\"value\":2}", "{\"name\":\"format\",\"value\":77},{\"name\":\"color\",\"value\":1}");
    defer alloc.free(odd);
    try expect(odd.len > text.len);
    const other = try Project.read(alloc, 48000, odd);
    defer other.destroy();
    try expect(other.bounce.get(.format) == 0 and other.bounce.get(.rate) == 96000);
}

/// Plays as the audio device would, only faster, but waits for the files.
fn go(s: *Session, j: *const Bounce, frames: usize) !void {
    var buf: [512]Pair = undefined;
    var left = frames;
    while (left > 0) {
        const n = @min(left, buf.len);
        s.engine.render(buf[0..n]);
        left -= n;
        for (j.outlet.taps) |*t| while (t.given.load(.monotonic) - t.taken.load(.monotonic) > t.ring.len / 2) try io.sleep(.fromMilliseconds(1), .awake);
    }
}
fn meet(j: *Bounce) !void {
    try j.start();
    while (j.engine.outlet.load(.monotonic) == null) try io.sleep(.fromMilliseconds(1), .awake);
}
fn wait(j: *const Bounce) !void {
    while (!j.over()) try io.sleep(.fromMilliseconds(1), .awake);
}
test "a performance is taken along from the next bar on until somebody ends it, with the bar" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 0, 4);
    s.launch(.{ .strip = first, .scene = 0 });
    // Only whoever plays hears that.
    Session.Timeline.toggleClick(s);
    try set(s, .{ .what = 3, .files = 2, .rate = 96000 });
    const j = try r.begin("Live");
    defer j.destroy();
    // It plays already.
    try go(s, j, 30000);
    try meet(j);
    try go(s, j, 50000);
    try expect(j.state.load(.monotonic) == .waits and !j.outlet.runs.load(.monotonic));
    try go(s, j, 100000);
    while (j.state.load(.monotonic) != .plays) try io.sleep(.fromMilliseconds(1), .awake);
    try expect(j.time() > 1.7);
    // A knob is heard.
    s.strips.items[first].channel.set(2, 1);
    try go(s, j, 5000);
    s.strips.items[first].channel.set(2, 0);
    try go(s, j, 5000);
    j.stop();
    while (!j.outlet.enough.load(.monotonic)) try io.sleep(.fromMilliseconds(1), .awake);
    try go(s, j, 100000);
    try wait(j);
    try good(j);
    try r.holds("Live\nLive/Live 03 Audio.wav\nLive/Live.wav");
    // The device decides about the rate.
    for (0..2) |i| {
        const x = try look(j, i);
        defer x.release();
        try equal(48000, x.rate);
        try equal(bar, x.frames.len);
        try same(a[bar..][0 .. 180000 - bar], x.frames[0 .. 180000 - bar], 0.00001);
        try expect(top(x.frames[184000 - bar .. 185000 - bar]) < 0.01);
        try same(a[190000 .. 2 * bar], x.frames[190000 - bar ..], 0.0001);
    }
    // The song goes on as if nothing had been.
    try expect(s.engine.playing.load(.monotonic) and s.engine.outlet.load(.monotonic) == null);
}
test "several sounds in one file keep the same time, however late each of them is" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 0, 4);
    const b = try hiss(s, second, 0, 4);
    const limiter = try s.load(second, .{ .kind = .limiter }, null);
    for ([_]usize{ first, second }) |i| {
        s.strips.items[i].channel.set(0, 50);
        s.strips.items[i].stem = .drums;
        s.launch(.{ .strip = i, .scene = 0 });
    }
    try set(s, .{ .what = 3, .files = 2, .stems = 2, .bars = 2 });
    const j = try r.begin("Live");
    defer j.destroy();
    try meet(j);
    try go(s, j, 50000);
    // It becomes earlier on the way, and what comes out of that is a small gap.
    try s.removeModule(limiter.id);
    try go(s, j, 200000);
    try wait(j);
    try good(j);
    const x = try named(j, &.{ "Live.wav", "Live Drums.wav" });
    defer for (x) |y| y.release();
    for (x) |y| {
        const want = try mixed(&.{ a[0 .. 2 * bar], b[0 .. 2 * bar] }, &.{ 0.5, 0.5 });
        defer alloc.free(want);
        try same(want[0..49000], y.frames[0..49000], 0.00001);
        try same(want[52000..], y.frames[52000..], 0.00001);
    }
}
test "a performance ends after its bars, or with what sounds after the song has stopped" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    const a = try hiss(s, first, 0, 4);
    s.launch(.{ .strip = first, .scene = 0 });
    s.engine.playing.store(false, .release);
    try set(s, .{ .what = 3, .bars = 2 });
    {
        const j = try r.begin("Bars");
        defer j.destroy();
        try meet(j);
        // Nobody plays yet.
        try go(s, j, 10000);
        s.engine.playing.store(true, .release);
        try go(s, j, 3 * bar);
        try wait(j);
        try good(j);
        const x = try look(j, 0);
        defer x.release();
        try same(a[0 .. 2 * bar], x.frames, 0.00001);
    }
    s.engine.playing.store(false, .release);
    var buf: [512]Pair = undefined;
    for (0..100) |_| s.engine.render(&buf);
    try set(s, .{ .bars = 0, .tail = 1 });
    {
        const j = try r.begin("Stop");
        defer j.destroy();
        try meet(j);
        s.engine.playing.store(true, .release);
        try go(s, j, 512 * 200);
        s.engine.playing.store(false, .release);
        // It hears that within a few hundredths.
        for (0..20) |_| {
            try go(s, j, 512);
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        try go(s, j, bar);
        try wait(j);
        try good(j);
        const x = try look(j, 0);
        defer x.release();
        try equal(512 * 200 + 48000, x.frames.len);
        try same(a[0 .. 512 * 200 - 100], x.frames[0 .. 512 * 200 - 100], 0.00001);
        try expect(top(x.frames[512 * 200 + 5000 ..]) < 0.00001);
    }
    // It ends at once if it is asked twice, and before it has begun nothing
    // comes of it.
    for ([_]usize{ 0, 512 * 100 }) |frames| {
        const j = try r.begin("Now");
        defer j.destroy();
        try meet(j);
        s.engine.playing.store(frames > 0, .release);
        try go(s, j, frames);
        j.stop();
        j.stop();
        try wait(j);
        try equal(@as(Bounce.State, if (frames == 0) .cancelled else .done), j.state.load(.monotonic));
        if (frames > 0) {
            const x = try look(j, 0);
            defer x.release();
            try equal(frames, x.frames.len + s.engine.plans.getLast().late);
        }
    }
    try r.holds("Bars.wav\nNow.wav\nStop.wav");
}
test "whatever the device plays after the end of a performance is not missed" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try hiss(s, first, 0, 4);
    s.launch(.{ .strip = first, .scene = 0 });
    // It listens for longer than the file is, and then the end lies behind.
    try set(s, .{ .what = 3, .files = 2, .tail = Options.quiet });
    for ([_]bool{ false, true }, 0..) |now, i| {
        s.engine.rewind();
        s.engine.playing.store(false, .release);
        const j = try r.begin("Live");
        defer j.destroy();
        try meet(j);
        s.engine.playing.store(true, .release);
        try go(s, j, 512 * 200);
        s.engine.playing.store(now, .release);
        if (now) for (0..2) |_| j.stop();
        while (!j.over()) try go(s, j, 512);
        try good(j);
        try expect(!j.outlet.lost.load(.monotonic));
        const seconds = j.made.items[0].seconds;
        try expect(if (i == 0) seconds > 2.6 and seconds < 2.7 else seconds >= 2.13);
    }
}
test "without any sound device a performance does not wait for good" {
    var r = try Rig.init(try quiet());
    defer r.deinit();
    try set(r.s, .{ .what = 3 });
    const j = try r.begin("Live");
    defer j.destroy();
    try j.start();
    try wait(j);
    try equal(.failed, j.state.load(.monotonic));
    try equal(error.NoOutput, j.trouble.?);
    try r.holds("");
}

test "sounds stay in their place if the rack changes while they are taken along" {
    const s = try quiet();
    defer s.destroy();
    const a = try hiss(s, first, 0, 2);
    s.launch(.{ .strip = first, .scene = 0 });
    s.engine.playing.store(false, .release);
    var rings: [2][3 * bar]Pair = undefined;
    var taps = [_]Outlet.Tap{ .{ .module = null, .ring = &rings[0] }, .{ .module = s.strips.items[first].channel, .ring = &rings[1] } };
    var o = Outlet{ .taps = &taps };
    s.engine.attach(&o);
    o.begin();
    s.engine.playing.store(true, .release);
    var buf: [500]Pair = undefined;
    var x: ?*Module = null;
    for (0..380) |i| {
        // Something that looks ahead comes and goes on that track.
        if (i % 60 == 30) if (x) |m| {
            try s.removeModule(m.id);
            x = null;
        } else {
            x = try s.load(first, .{ .kind = .limiter }, null);
        };
        s.engine.render(&buf);
    }
    s.engine.detach(&o);
    try expect(!o.lost.load(.monotonic) and s.engine.outlet.load(.monotonic) == null);
    for (&taps) |*t| {
        const got = t.next();
        try expect(got.len > 189000);
        // Where it changes, a few frames are missing or silent.
        var wrong: usize = 0;
        for (got, a[0..got.len]) |v, w| wrong += @intFromBool(@reduce(.Max, @abs(v - w)) > 0.00001);
        try expect(wrong < 6 * 600);
        try same(a[185000..got.len], got[185000..], 0.00001);
    }
}
test "a ring that was full for a while has silence there, and goes on in time" {
    const s = try quiet();
    defer s.destroy();
    const a = try hiss(s, first, 0, 1);
    s.launch(.{ .strip = first, .scene = 0 });
    s.engine.playing.store(true, .release);
    var ring: [4000]Pair = undefined;
    var taps = [_]Outlet.Tap{.{ .module = null, .ring = &ring }};
    var o = Outlet{ .taps = &taps };
    s.engine.attach(&o);
    o.begin();
    o.end.store(30000, .monotonic);
    const got = try alloc.alloc(Pair, 30000);
    defer alloc.free(got);
    var n: usize = 0;
    var buf: [512]Pair = undefined;
    for (0..70) |i| {
        s.engine.render(&buf);
        // Nobody comes for a while.
        if (i > 20 and i < 35) continue;
        while (t: {
            const some = taps[0].next();
            @memcpy(got[n..][0..some.len], some);
            taps[0].drop(some.len);
            n += some.len;
            break :t some.len;
        } > 0) {}
    }
    s.engine.detach(&o);
    try expect(o.lost.load(.monotonic) and o.over());
    try equal(30000, n);
    // The silence takes some of the room, so there is a second gap.
    var gone: usize = 0;
    for (got, a[0..n], 0..) |x, y, i| if (@reduce(.Max, @abs(x - y)) > 0.00001) {
        try expect(i > 10000 and i < 20000 and @reduce(.And, x == sig.both(0)));
        gone += 1;
    };
    try equal(14 * 512 + 512 - 4000 + 192, gone);
}
test "an export waits for a plug-in that starts again, and nothing is missed" {
    try fake.reset();
    for ([_]Module.Plugin.Format{ .clap, .vst3 }) |format| {
        var r = try Rig.init(try quiet());
        defer r.deinit();
        const s = r.s;
        const a = try hiss(s, first, 0, 1);
        s.launch(.{ .strip = first, .scene = 0 });
        s.engine.playing.store(false, .release);
        _ = try s.load(first, .{ .plugin = &fake.entry(format, .effect) }, null);
        // Long enough for all of that on any computer.
        const bars = if (@import("builtin").mode == .debug) 8 else 32;
        try set(s, .{ .bars = bars });
        const j = try r.begin("Song");
        defer j.destroy();
        const b = fake.body(0);
        try expect(b.patient and !fake.body(1).patient);
        const starts = b.starts;
        try j.start();
        var asked: usize = 0;
        while (!j.over()) {
            if (asked < 3 and j.share.load(.monotonic) > 200 * (asked + 1)) {
                b.ask(.restart);
                asked += 1;
            }
            j.tend();
            try io.sleep(.fromMilliseconds(1), .awake);
        }
        try good(j);
        try equal(starts + 3, b.starts);
        try equal(null, b.fault);
        const x = try look(j, 0);
        defer x.release();
        for (0..bars) |k| try same(a, x.frames[k * bar ..][0..bar], 0.00001);
    }
}

extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;

test "an isolated export writes the same file and cancels safely after worker loss" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_WORKER") orelse return error.SkipZigTest);
    var r = try Rig.init(try quiet());
    defer r.deinit();
    const s = r.s;
    _ = try hiss(s, first, 0, 1);
    s.launch(.{ .strip = first, .scene = 0 });
    s.engine.playing.store(false, .release);
    const code = Module.Plugin.Unit.code;
    const e = Module.Plugin.Entry{ .id = .{ .unit = .{ .type = code("aufx"), .subtype = code("lpas"), .maker = code("appl") } } };
    const live = try s.load(first, .{ .plugin = &e }, null);
    try set(s, .{ .bars = 1 });
    const a = try r.one("Local");
    defer a.release();
    const previous = Module.Plugin.Worker.setup;
    Module.Plugin.Worker.setup = .{ .io = io, .exe = exe };
    defer Module.Plugin.Worker.setup = previous;
    const b = try r.one("Isolated");
    defer b.release();
    try same(a.frames, b.frames, 0.00001);
    try expect(top(b.frames) > 0);
    const j = try r.begin("Interrupted");
    defer j.destroy();
    const w = j.copy.?.patch.find(live.id).?.state.plugin.worker.?;
    w.child.kill(w.io);
    j.run();
    try std.testing.expectError(error.PluginWorker, good(j));
    try equal(0, j.made.items.len);
    try expect(live.state.plugin.core != null and live.state.plugin.worker == null);
    const files = try r.list();
    defer alloc.free(files);
    try expect(std.mem.find(u8, files, "Interrupted") == null);
}
