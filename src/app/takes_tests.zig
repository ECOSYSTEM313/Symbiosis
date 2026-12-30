//! Several takes of one clip: recorded round after round from another track, put
//! together, saved, taken back, and made into one sound.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Project = @import("project.zig");
const Greeting = @import("greeting.zig");
const Collect = @import("collect.zig");
const Module = @import("../rack/module.zig");
const Pair = @import("../rack/signal.zig").Pair;
const other = @import("recorder_tests.zig");
const Takes = Session.Takes;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Rig = other.Rig;
const same = other.same;
const bar = other.bar;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const silence = Takes.silence;

/// Two audio tracks. The first one plays eight bars of noise, and the second one
/// records it into a clip of a bar.
const Desk = struct {
    r: Rig,
    /// Frames of the song that were played.
    now: usize = 0,
    const spot = Session.Spot{ .strip = Rig.track, .scene = 0 };
    fn init() !Desk {
        var d = Desk{ .r = try .init() };
        errdefer d.r.deinit();
        // The song begins with it, and this is its first take.
        try d.r.s.press(spot);
        try d.go(bar - 4000);
        try d.r.s.press(spot);
        try d.go(bar + 1000);
        try expect(!d.r.at(0).?.recording() and d.comp().count == 1);
        return d;
    }
    fn deinit(d: *Desk) void {
        d.r.deinit();
    }
    fn session(d: *const Desk) *Session {
        return d.r.s;
    }
    fn clip(d: *const Desk) *Tape.Clip {
        return &d.r.at(0).?.body.sound;
    }
    fn comp(d: *const Desk) *Comp {
        return &d.clip().comp;
    }
    /// Up to this frame of the song.
    fn go(d: *Desk, to: usize) !void {
        try d.r.render(to - d.now);
        d.now = to;
    }
    /// What was played from one frame of the song to another.
    fn heard(d: *const Desk, from: usize, frames: usize) []const Pair {
        return d.r.noise[from % d.r.noise.len ..][0..frames];
    }
    /// Whether a take is what was played from this frame on.
    fn has(d: *const Desk, take: usize, from: usize, frames: usize) !void {
        errdefer std.debug.print("take {d}\n", .{take});
        const t = &d.comp().takes[take];
        try same(d.heard(from, frames), t.sound.?.frames[t.from..][0..frames]);
    }
    /// The numbers of the sections, with the ticks where they begin.
    fn expectParts(d: *const Desk, want: []const Comp.Part) !void {
        const x = d.comp();
        try std.testing.expectEqualSlices(Comp.Part, want, x.parts[0..x.cuts]);
    }
    /// So many takes of the same sound, with nothing recorded.
    fn many(d: *Desk, count: usize) !void {
        const x = d.comp();
        while (x.count < count) {
            x.first().?.refs += 1;
            _ = try x.add(.{ .sound = x.first(), .from = 100 * @as(u32, x.count) });
        }
        d.r.s.commit();
        try d.r.s.history.mark(d.r.s);
    }
};

test "each time around the clip gives a take, and the newest whole one is heard" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    try s.recordTakes();
    try expect(std.meta.eql(Recorder.running(s, Rig.track), Desk.spot));
    // It goes on until the clip begins again. Until then everything is as before.
    try d.go(2 * bar - 1000);
    try equal(0, Recorder.runOf(s, d.clip().id).?.sound.live.heard.load(.monotonic));
    try d.go(4 * bar + bar / 2 + 500);
    const run = Recorder.runOf(s, d.clip().id).?;
    try equal(2, run.sound.live.rounds.load(.monotonic));
    // Its length is fixed meanwhile, and the rest can be changed.
    s.setLength(7);
    try expect(d.clip().steps == 16 and d.comp().count == 1 and s.recording());
    d.clip().gain = -3;
    s.commit();
    try s.history.mark(s);
    try s.recordTakes();
    try d.go(5 * bar + 100);
    try equal(4, d.comp().count);
    for (0..4) |i| try equal(i + 1, d.comp().takes[i].number);
    try d.has(0, 0, bar);
    try d.has(1, 2 * bar, bar);
    try d.has(2, 3 * bar, bar);
    // The last one is as long as it is, and shares its file with the others.
    try d.has(3, 4 * bar, bar / 2);
    try expect(d.comp().takes[3].sound == d.comp().takes[1].sound and d.comp().takes[1].tempo == 12000);
    try equal(2, try d.r.files());
    try equal(2, d.comp().chosen);
    try d.expectParts(&.{.{ .take = 2 }});
    try expect(d.clip().gain == -3 and s.recorder.reels.items.len == 0 and Recorder.running(s, Rig.track) == null);
    try equal(0, s.strips.items[Rig.track].launched.?);
    // One step takes them all back, and the clip plays on either way.
    try expect(try s.history.undo(s));
    try expect(d.comp().count == 1 and d.clip().gain == -3);
    try d.go(5 * bar + 9000);
    try expect(s.progress(Desk.spot) != null);
    try expect(try s.history.redo(s));
    try expect(d.comp().count == 4 and d.comp().parts[0].take == 2);
    // The next ones are counted on, though the last one is gone, and what somebody
    // has put together stays as it is.
    try s.history.mark(s);
    try Takes.remove(s, d.clip(), 3);
    _ = try d.comp().split(960, 3840);
    d.comp().parts[0].take = 0;
    s.commit();
    try s.recordTakes();
    try d.go(7 * bar + 100);
    try s.recordTakes();
    try d.go(7 * bar + 5000);
    try equal(4, d.comp().count);
    try equal(5, d.comp().takes[3].number);
    try equal(3, d.comp().chosen);
    try d.expectParts(&.{ .{}, .{ .at = 960, .take = 2 } });
    try d.has(3, 6 * bar, bar);
    try equal(3, try d.r.files());
}
test "what is broken off in the first round is heard as far as it goes, or not at all if it is short" {
    // The song goes on, or stops.
    for ([_]f64{ 0.7, 0.3, 0.7, 0.3 }, 0..) |part, way| {
        errdefer std.debug.print("way {d}\n", .{way});
        var d = try Desk.init();
        defer d.deinit();
        const s = d.session();
        try s.recordTakes();
        const frames: usize = @intFromFloat(part * bar);
        try d.go(2 * bar + frames);
        if (way < 2) try s.recordTakes() else s.toggle();
        try d.r.render(3000);
        try expect(s.recorder.reels.items.len == 0 and s.engine.playing.load(.monotonic) == (way < 2));
        try equal(2, try d.r.files());
        if (part < 0.5) {
            try equal(1, d.comp().count);
            try d.expectParts(&.{.{}});
            continue;
        }
        try expect(d.comp().count == 2 and d.comp().chosen == 1);
        try d.has(1, 2 * bar, frames);
        // From there on the first take goes on.
        const parts = d.comp().parts[0..d.comp().cuts];
        try expect(parts.len == 2 and parts[0].take == 1 and parts[1].take == 0);
        try near(part * 3840, @as(f64, @floatFromInt(parts[1].at)), 12);
    }
}
test "takes can be given up before they begin, and go with their clip and their track" {
    const Way = enum { twice, song, erase, erase_track, along, across, another, project, leave };
    for (std.enums.values(Way)) |way| {
        errdefer std.debug.print("when it ends with {t}\n", .{way});
        var d = try Desk.init();
        defer d.deinit();
        const s = d.session();
        const id = d.clip().id;
        try s.recordTakes();
        try equal(2, try d.r.files());
        const early = way == .twice or way == .song;
        try d.go(if (early) bar + 40000 else 3 * bar + 1000);
        var to = Desk.spot;
        switch (way) {
            .twice => try s.recordTakes(),
            .song => s.toggle(),
            .erase => s.remove(Desk.spot),
            .erase_track => try s.removeStrip(Rig.track),
            .along => {
                to.scene = 4;
                try s.moveClip(Desk.spot, to);
            },
            .across => {
                to = .{ .strip = Rig.player, .scene = 3 };
                try s.moveClip(Desk.spot, to);
            },
            .another => {
                to.scene = 1;
                s.show(to);
                try s.recordTakes();
            },
            .project => try s.become(try Greeting.empty(alloc, 48000)),
            .leave => Recorder.settle(s),
        }
        if (way == .song) try d.r.render(4000) else try d.go(4 * bar + 2000);
        const reels = s.recorder.reels.items.len;
        switch (way) {
            .twice, .song => {
                // Nothing is left of it, not even an empty file.
                try expect(reels == 0 and d.comp().count == 1);
                try equal(1, try d.r.files());
                try expect(way == .song or s.progress(Desk.spot) != null);
            },
            .erase, .erase_track, .project => {
                try expect(reels == 0 and s.spotOf(id) == null);
                try equal(2, try d.r.files());
            },
            // On its own track it goes on.
            .along => {
                try equal(1, reels);
                try expect(std.meta.eql(Recorder.running(s, Rig.track), to));
                try s.recordTakes();
                try d.go(4 * bar + 6000);
                const x = &s.at(to).?.body.sound.comp;
                try expect(x.count == 3 and x.chosen == 2 and s.recorder.reels.items.len == 0);
                try same(d.heard(3 * bar, bar), x.takes[2].sound.?.frames[x.takes[2].from..][0..bar]);
            },
            // The other track has another input. What is there by then stays.
            .across => {
                try equal(0, reels);
                try equal(2, s.at(to).?.body.sound.comp.count);
            },
            // One records at a time: this only ends the first one.
            .another => {
                try equal(0, reels);
                try expect(s.at(to) == null and d.comp().count == 2);
            },
            .leave => {
                try equal(2, d.comp().count);
                try d.has(1, 2 * bar, bar);
            },
        }
    }
}
test "there is room for so many takes and no more, and some tracks have none" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    try d.many(Comp.most - 2);
    try s.recordTakes();
    // It ends by itself when the clip is full.
    try d.go(5 * bar + 100);
    try expect(d.comp().count == Comp.most and s.recorder.reels.items.len == 0);
    try d.has(Comp.most - 1, 3 * bar, bar);
    try std.testing.expectError(error.TooManyTakes, s.recordTakes());
    try Recorder.setSource(s, Rig.track, .none);
    try Takes.remove(s, d.clip(), 5);
    s.commit();
    try std.testing.expectError(error.NoSource, s.recordTakes());
    // An empty place gets a clip, as it does with the red button.
    try Recorder.setSource(s, Rig.track, .{ .track = Rig.player });
    s.show(.{ .strip = Rig.track, .scene = 2 });
    try s.recordTakes();
    try expect(d.r.at(2).?.recording());
    try s.recordTakes();
    try d.go(6 * bar);
    try expect(d.r.at(2) == null);
    s.show(.{ .strip = 0, .scene = 0 });
    try std.testing.expectError(error.NeedsAudio, s.recordTakes());
    for (std.enums.values(Takes.Deed)) |deed| if (deed != .record) try std.testing.expectError(error.NoTakes, Takes.do(s, deed));
    try std.testing.expectError(error.NoTakes, Takes.use(s, 1));
}

test "takes are chosen, cut and tidied up, forwards and backwards" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    try d.many(5);
    s.toggle();
    try d.r.render(2000);
    const x = d.comp();
    const do = struct {
        fn f(z: *Session, deeds: []const Takes.Deed) !void {
            for (deeds) |deed| try Takes.do(z, deed);
        }
    }.f;
    // Up and down, and not past the ends.
    try do(s, &.{ .earlier, .later, .later, .later });
    try equal(3, x.chosen);
    try do(s, &.{ .later, .later, .later });
    try equal(4, x.chosen);
    // In the middle, for nothing plays. The one behind it is what comes next.
    try do(s, &.{ .split, .use });
    try d.expectParts(&.{ .{}, .{ .at = 1920, .take = 4 } });
    try do(s, &.{ .sooner, .sooner });
    try d.expectParts(&.{ .{}, .{ .at = 1440, .take = 4 } });
    try do(s, &.{ .back, .back });
    try equal(0, Takes.section(d.clip()));
    try std.testing.expectError(error.FirstSection, Takes.do(s, .sooner));
    try Takes.use(s, 3);
    try Takes.do(s, .on);
    try Takes.use(s, 0);
    try d.expectParts(&.{ .{ .take = 2 }, .{ .at = 1440, .take = silence } });
    // The chosen one stays where it is.
    try equal(2, x.chosen);
    try std.testing.expectError(error.NoSuchTake, Takes.use(s, 17));
    // The section before goes on. The first one takes in the next.
    try Takes.do(s, .join);
    try d.expectParts(&.{.{ .take = 2 }});
    try do(s, &.{ .split, .use });
    x.parts[0].take = 1;
    x.at = 0;
    try do(s, &.{ .join, .join });
    try d.expectParts(&.{.{ .take = 1 }});
    // What is neither heard nor liked goes away, and nothing else.
    x.chosen = 4;
    try do(s, &.{ .like, .tidy });
    try equal(2, x.count);
    try expect(x.takes[0].number == 2 and x.takes[1].number == 5 and x.chosen == 1);
    try std.testing.expectError(error.NothingToTidy, Takes.do(s, .tidy));
    try do(s, &.{ .everywhere, .mute });
    try d.expectParts(&.{.{ .take = 1 }});
    try expect(x.takes[1].muted and x.takes[1].liked);
    try do(s, &.{ .mute, .like, .remove });
    try expect(x.count == 1 and x.takes[0].number == 2);
    try std.testing.expectError(error.LastTake, Takes.do(s, .remove));
    // Backwards, what is heard first is the end of the sounds.
    try d.many(3);
    x.everywhere(0);
    x.at = 0;
    d.clip().reverse = true;
    try Takes.cutAt(d.clip(), 960, false);
    // Behind the cut comes what lies before it.
    try equal(0, Takes.section(d.clip()));
    try Takes.do(s, .back);
    try equal(1, Takes.section(d.clip()));
    x.chosen = 1;
    try Takes.do(s, .use);
    try d.expectParts(&.{ .{}, .{ .at = 960, .take = 1 } });
    // The one that is heard second begins later.
    try do(s, &.{ .on, .farther });
    try d.expectParts(&.{ .{}, .{ .at = 720, .take = 1 } });
    // The first one, as it is heard, has nothing before it.
    try Takes.do(s, .back);
    try std.testing.expectError(error.FirstSection, Takes.do(s, .farther));
    try do(s, &.{ .on, .join });
    try d.expectParts(&.{.{ .take = 1 }});
    // Too close to an end there is nothing to cut.
    for ([_]i64{ 10, 3835 }) |at| try std.testing.expectError(error.TooShort, Takes.cutAt(d.clip(), at, true));
    // The middle of a section may be no sixteenth, and is still cut.
    x.everywhere(0);
    s.setLength(1);
    x.at = 0;
    try Takes.do(s, .split);
    try d.expectParts(&.{ .{}, .{ .at = 120 } });
}
test "a cut falls where the song plays" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    for ([_]bool{ false, true }) |back| {
        d.comp().everywhere(0);
        d.clip().reverse = back;
        s.commit();
        // Close to the fifth sixteenth.
        try d.go(d.now + bar - d.now % bar + bar / 4 + 500);
        try Takes.do(s, .split);
        try d.expectParts(&.{ .{}, .{ .at = if (back) 2880 else 960 } });
        // The keys are about what comes next.
        try equal(@as(usize, if (back) 0 else 1), Takes.section(d.clip()));
    }
}

test "takes come back from a file with all that was chosen, and older files have one" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    try s.recordTakes();
    try d.go(4 * bar + 100);
    try s.recordTakes();
    try d.go(4 * bar + 5000);
    const x = d.comp();
    try equal(3, x.count);
    try x.put(960, 1920, 0);
    try x.put(1920, 2400, silence);
    x.fade = 45;
    x.last = 9;
    x.takes[1].muted = true;
    x.takes[2].liked = true;
    x.takes[2].tempo = 11950;
    d.clip().gain = 2;
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    const y = &t.at(Desk.spot).?.body.sound.comp;
    try alike(x, y);
    try same(d.heard(3 * bar, bar), y.takes[2].sound.?.frames[y.takes[2].from..][0..bar]);
    // They share the file, and it is only read once.
    try expect(y.takes[1].sound == y.takes[2].sound and y.takes[0].sound != y.takes[1].sound);
    // What is written again is the same.
    const twice = try Project.write(alloc, t);
    defer alloc.free(twice);
    try expect(std.mem.eql(u8, soundIn(text), soundIn(twice)));
    // A copy for another thread shares the frames, and nothing is read.
    const f = try Project.fork(alloc, s, 48000);
    defer f.destroy();
    const z = &f.at(Desk.spot).?.body.sound.comp;
    try alike(x, z);
    try expect(z.takes[1].sound == z.takes[2].sound and z.takes[1].sound != x.takes[1].sound);
    try expect(z.takes[1].sound.?.frames.ptr == x.takes[1].sound.?.frames.ptr);

    // A version that knew no takes: the clip is a part of one file.
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var tree = try std.json.parseFromSliceLeaky(std.json.Value, a, text, .{});
    try tree.object.put(a, "symbiosis", .{ .integer = 4 });
    const sound = tree.object.get("tracks").?.array.items[Rig.track].object.get("clips").?.array.items[0].object.getPtr("sound").?;
    const takes = sound.object.get("takes").?.array.items;
    const path = takes[1].object.get("path").?;
    for ([_][]const u8{ "takes", "parts", "fade", "last" }) |name| try expect(sound.object.orderedRemove(name));
    try sound.object.put(a, "path", path);
    try sound.object.put(a, "from", .{ .integer = 4321 });
    try sound.object.put(a, "tempo", .{ .integer = 13000 });
    const old = try std.json.Stringify.valueAlloc(a, tree, .{});
    const u = try Project.read(alloc, 48000, old);
    defer u.destroy();
    const c = &u.at(Desk.spot).?.body.sound;
    try expect(c.gain == 2 and c.comp.count == 1 and c.comp.cuts == 1 and c.comp.last == 1);
    try expect(c.comp.takes[0].from == 4321 and c.comp.takes[0].tempo == 13000 and c.comp.takes[0].here());

    // Without its file a take stays in its place, and comes back with it.
    const from = path.string;
    const to = try std.mem.concat(a, u8, &.{ from, ".away" });
    const cwd = std.Io.Dir.cwd();
    try cwd.rename(from, cwd, to, std.testing.io);
    const without = try Project.read(alloc, 48000, text);
    defer without.destroy();
    const w = &without.at(Desk.spot).?.body.sound.comp;
    try alike(x, w);
    try expect(w.takes[0].here() and !w.takes[1].here() and !w.takes[2].here());
    const missing = try Project.write(alloc, without);
    defer alloc.free(missing);
    try expect(std.mem.eql(u8, soundIn(text), soundIn(missing)));
    // What can be heard still makes a sound.
    without.recorder.io = std.testing.io;
    without.recorder.folder = d.r.folder;
    without.show(Desk.spot);
    try Takes.do(without, .flatten);
    try expect(without.open.scene == 1 and without.sound().?.comp.takes[0].here());
    try cwd.rename(to, cwd, from, std.testing.io);

    // What does not fit together is no project, or is left out.
    try expect(try reads(a, text, "\"number\":3,\"muted\"", "\"number\":2,\"muted\"") == null);
    try expect(try reads(a, text, "\"number\":3,\"muted\"", "\"number\":70000,\"muted\"") == null);
    const odd = (try reads(a, text, "[960,1]", "[960,8]")).?;
    defer odd.destroy();
    const o = &odd.at(Desk.spot).?.body.sound.comp;
    try expect(o.cuts == 4 and o.parts[1].take == silence);
    const close = (try reads(a, text, "[960,1]", "[30,1]")).?;
    defer close.destroy();
    try equal(3, close.at(Desk.spot).?.body.sound.comp.cuts);
}
/// What a project says of the last clip with a sound. The rest has numbers that
/// are given anew.
fn soundIn(text: []const u8) []const u8 {
    const from = std.mem.lastIndexOf(u8, text, "\"warp\"").?;
    return text[from..][0..std.mem.indexOf(u8, text[from..], "}}]").?];
}
/// All but the sounds themselves.
fn alike(x: *const Comp, y: *const Comp) !void {
    try expect(x.count == y.count and x.last == y.last and x.fade == y.fade);
    for (x.takes[0..x.count], y.takes[0..y.count]) |p, q| {
        try expect(p.from == q.from and p.tempo == q.tempo and p.number == q.number and p.muted == q.muted and p.liked == q.liked);
        try std.testing.expectEqualStrings(p.sound.?.path, q.sound.?.path);
    }
    try std.testing.expectEqualSlices(Comp.Part, x.parts[0..x.cuts], y.parts[0..y.cuts]);
}
/// The project with one thing in it changed, if that is one.
fn reads(a: std.mem.Allocator, text: []const u8, from: []const u8, to: []const u8) !?*Session {
    const flat = blk: {
        const tree = try std.json.parseFromSliceLeaky(std.json.Value, a, text, .{});
        break :blk try std.json.Stringify.valueAlloc(a, tree, .{});
    };
    try equal(1, std.mem.count(u8, flat, from));
    const other_text = try std.mem.replaceOwned(u8, a, flat, from, to);
    return Project.read(alloc, 48000, other_text) catch |e| if (e == error.NotAProject) null else return e;
}

test "a project takes its sounds along into a folder beside it" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    const io = std.testing.io;
    const cwd = std.Io.Dir.cwd();
    try s.recordTakes();
    try d.go(3 * bar + 1000);
    const root = std.fs.path.dirname(std.fs.path.dirname(d.r.folder).?).?;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const home = try std.mem.concat(a, u8, &.{ root, "/Songs" });
    try cwd.createDirPath(io, home);
    const path = try std.mem.concat(a, u8, &.{ home, "/My Song.symbiosis" });
    // Not while something is still coming in.
    try std.testing.expectError(error.Recording, Collect.collect(io, alloc, s, path, &.{}));
    try s.recordTakes();
    try d.go(3 * bar + 9000);
    try equal(2, d.comp().count);
    // The noise of the other track was never a file, so it is written from memory.
    // The second clip there has lost its file, and with it all there was.
    try s.addSound(.{ .strip = Rig.player, .scene = 1 }, try .missing(alloc, "/not/there/Voice.wav"));
    // Whoever opens the song reads that at once.
    var says: [400]u8 = undefined;
    try std.testing.expectEqualStrings("Missing here: the sound Voice.wav. Its place stays in the song, and nothing is lost. File, Find Missing Sounds looks for them.", (try Collect.absent(alloc, s, &says)).?);
    // Another file with the name of the first take is there already.
    const folder = try std.mem.concat(a, u8, &.{ home, "/My Song Sounds" });
    try cwd.createDirPath(io, folder);
    try cwd.writeFile(io, .{ .sub_path = try std.mem.concat(a, u8, &.{ folder, "/4 Audio take 1.wav" }), .data = "not that one" });
    // Two clips with the same take.
    s.show(Desk.spot);
    try s.copyClip();
    var before: [2][]Pair = undefined;
    for (&before, 0..) |*x, i| x.* = d.comp().takes[i].sound.?.frames;
    const first = try Collect.collect(io, alloc, s, path, &.{});
    try equal(Collect.Report{ .copied = 3, .missing = 1 }, first);
    var buf: [240]u8 = undefined;
    try std.testing.expectEqualStrings("3 sounds are now in the folder My Song Sounds, beside the project. 1 file is missing.", Collect.says(first, path, &buf));
    try std.testing.expectEqualStrings(try std.mem.concat(a, u8, &.{ folder, "/4 Audio take 1 2.wav" }), d.comp().takes[0].sound.?.path);
    try std.testing.expectEqualStrings(try std.mem.concat(a, u8, &.{ folder, "/4 Audio takes 1.wav" }), d.comp().takes[1].sound.?.path);
    try std.testing.expectEqualStrings("/not/there/Voice.wav", s.at(.{ .strip = Rig.player, .scene = 1 }).?.body.sound.comp.first().?.path);
    // The recordings stay where they were, too.
    try equal(2, try d.r.files());
    // Once more there is nothing to do, and with the old places it finds its copies.
    try equal(Collect.Report{ .missing = 1 }, try Collect.collect(io, alloc, s, path, &.{}));
    try std.testing.expectEqualStrings("The other sounds are beside the project already. 1 file is missing.", Collect.says(.{ .missing = 1 }, path, &buf));
    const y = d.comp().takes[1].sound.?;
    const old = try std.mem.concat(alloc, u8, &.{ d.r.folder, "/4 Audio takes 1.wav" });
    alloc.free(y.path);
    y.path = old;
    try equal(Collect.Report{ .copied = 1, .missing = 1 }, try Collect.collect(io, alloc, s, path, &.{}));
    try std.testing.expectEqualStrings(try std.mem.concat(a, u8, &.{ folder, "/4 Audio takes 1.wav" }), y.path);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try Project.save(io, alloc, path, text);
    // All of it goes to another place, and is whole there.
    const away = try std.mem.concat(a, u8, &.{ root, "/Elsewhere" });
    try cwd.rename(home, cwd, away, io);
    try cwd.rename(d.r.folder, cwd, try std.mem.concat(a, u8, &.{ root, "/Gone" }), io);
    const t = try Project.load(io, alloc, 48000, try std.mem.concat(a, u8, &.{ away, "/My Song.symbiosis" }));
    defer t.destroy();
    const x = &t.at(Desk.spot).?.body.sound.comp;
    for (before, 0..) |frames, i| try same(frames, x.takes[i].sound.?.frames);
    try same(d.r.noise, t.at(.{ .strip = Rig.player, .scene = 0 }).?.body.sound.comp.first().?.frames);
    try expect(std.mem.startsWith(u8, x.takes[0].sound.?.path, away));
}

test "collecting the sounds takes along what only an earlier version plays, also when the names are the same" {
    const io = std.testing.io;
    const cwd = std.Io.Dir.cwd();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", a);
    const join = std.fs.path.join;
    for ([_][]const u8{ "One", "Two", "Songs/My Song Versions" }) |x| try cwd.createDirPath(io, try join(a, &.{ root, x }));
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const strip = try s.addTrack(.audio);
    const path = try join(a, &.{ root, "Songs/My Song.symbiosis" });
    // Two recordings with one name. The song has gone over to the second.
    var names: [2][]const u8 = undefined;
    for ([_][]const u8{ "One", "Two" }, 0..) |x, i| {
        names[i] = try join(a, &.{ root, x, "Voice.wav" });
        var frames: [4800]Pair = undefined;
        for (&frames, 0..) |*y, k| y.* = @splat(if (k % 100 < 50) 0.25 * @as(f32, @floatFromInt(i + 1)) else 0);
        try Recorder.writeAll(io, names[i], 48000, &frames);
        try s.addSound(.{ .strip = strip, .scene = i }, try @import("sound.zig").open(alloc, names[i]));
        if (i == 0) {
            // What nobody has any more does not stop the rest.
            try s.addSound(.{ .strip = strip, .scene = 1 }, try .missing(alloc, "/not/there/Lost.wav"));
            const old = try Project.write(a, s);
            try Project.save(io, alloc, try join(a, &.{ root, "Songs/My Song Versions/2026-12-27 10.00.00.symbiosis" }), old);
            s.remove(.{ .strip = strip, .scene = 0 });
            s.remove(.{ .strip = strip, .scene = 1 });
        }
    }
    const earlier = [_][]const u8{ try join(a, &.{ root, "Songs/My Song Versions/2026-12-27 10.00.00.symbiosis" }), try join(a, &.{ root, "Songs/My Song Versions/damaged.symbiosis" }) };
    try cwd.writeFile(io, .{ .sub_path = earlier[1], .data = "{" });
    const report = try Collect.collect(io, alloc, s, path, &earlier);
    try equal(Collect.Report{ .copied = 2, .old = 1, .gone = 1 }, report);
    var buf: [400]u8 = undefined;
    try std.testing.expectEqualStrings("2 sounds are now in the folder My Song Sounds, beside the project. 1 only for earlier versions. Earlier versions miss 1 file.", Collect.says(report, path, &buf));
    try Project.save(io, alloc, path, try Project.write(a, s));
    // Once more copies nothing, and forgets nothing.
    const again = try Collect.collect(io, alloc, s, path, &earlier);
    try equal(0, again.copied);
    try equal(0, again.old);
    try equal(0, again.missing);
    try equal(1, again.gone);
    // Another computer has neither the folders nor the names of this one.
    try cwd.rename(try join(a, &.{ root, "Songs" }), cwd, try join(a, &.{ root, "Elsewhere" }), io);
    for ([_][]const u8{ "One", "Two" }) |x| try cwd.deleteTree(io, try join(a, &.{ root, x }));
    for ([_][]const u8{ "My Song Versions/2026-12-27 10.00.00.symbiosis", "My Song.symbiosis" }, 0..) |x, i| {
        const t = try Project.load(io, alloc, 48000, try join(a, &.{ root, "Elsewhere", x }));
        defer t.destroy();
        const y = t.at(.{ .strip = strip, .scene = i }).?.body.sound.comp.first().?;
        try equal(4800, y.frames.len);
        try std.testing.expectApproxEqAbs(0.25 * @as(f32, @floatFromInt(i + 1)), y.frames[10][0], 0.001);
    }
}

/// What the master plays of a clip from the beginning of the song on.
fn listenTo(s: *Session, spot: Session.Spot, out: []Pair) !void {
    s.engine.playing.store(false, .release);
    var buf: [512]Pair = undefined;
    // Until nothing is left of what sounded before.
    for (0..60) |_| s.engine.render(&buf);
    s.launch(spot);
    var at: usize = 0;
    while (at < out.len) : (at += buf.len) s.engine.render(out[at..][0..@min(buf.len, out.len - at)]);
    s.engine.playing.store(false, .release);
}
test "flattened takes sound like the clip that they come from, which stays" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    try s.recordTakes();
    try d.go(4 * bar + 100);
    try s.recordTakes();
    try d.go(4 * bar + 5000);
    // Only this track is heard, and quietly enough for the limiter.
    s.strips.items[Rig.player].channel.set(3, 1);
    s.strips.items[Rig.track].channel.set(0, 50);
    const a = try alloc.alloc(Pair, bar + bar / 2);
    defer alloc.free(a);
    const b = try alloc.alloc(Pair, a.len);
    defer alloc.free(b);
    const Way = enum { plain, back, higher, free };
    for (std.enums.values(Way)) |way| {
        errdefer std.debug.print("{t}\n", .{way});
        s.show(Desk.spot);
        const c = d.clip();
        c.comp.everywhere(1);
        try c.comp.put(960, 1920, 2);
        try c.comp.put(1920, 2400, silence);
        try c.comp.put(2880, null, 0);
        c.comp.fade = 30;
        c.reverse = way == .back;
        c.warp = if (way == .free or way == .higher) .off else .beats;
        c.transpose = if (way == .higher) 5 else 0;
        c.gain = -4;
        c.version +%= 1;
        s.commit();
        try s.history.mark(s);
        const files = try d.r.files();
        try Takes.do(s, .flatten);
        const scene = @as(usize, @backingInt(way)) + 1;
        try expect(s.open.strip == Rig.track and s.open.scene == scene);
        const f = s.sound().?;
        try expect(f.comp.count == 1 and f.comp.cuts == 1 and f.gain == -4 and f.reverse == c.reverse and f.transpose == c.transpose and f.steps == 16);
        try expect(std.mem.indexOf(u8, f.comp.first().?.path, " comp ") != null);
        try equal(files + 1, try d.r.files());
        try expect(d.comp().count == 3);
        // Without a change of pitch, most of it is just what was recorded.
        const made = f.comp.first().?.frames;
        try same(d.heard(2 * bar + 1000, bar / 4 - 2000), made[1000..][0 .. bar / 4 - 2000]);
        if (way != .higher) for (made[bar / 2 + 1000 ..][0 .. bar / 8 - 2000]) |y| try equal(Pair{ 0, 0 }, y);
        try listenTo(s, Desk.spot, a);
        try listenTo(s, s.open, b);
        var loud: f64 = 0;
        var off: f64 = 0;
        for (a, b) |x, y| {
            loud += @reduce(.Add, x * x);
            off += @reduce(.Add, (x - y) * (x - y));
        }
        errdefer std.debug.print("{d} of {d}\n", .{ off, loud });
        try expect(loud > 100 and off < 0.0001 * loud);
        try s.history.mark(s);
        // One step takes the clip back, and another one brings it again.
        try expect(try s.history.undo(s));
        try expect(d.r.at(scene) == null and d.comp().count == 3);
        try expect(try s.history.redo(s));
        try expect(d.r.at(scene) != null);
    }
    // Without anything to hear there is nothing to make.
    s.show(Desk.spot);
    d.comp().everywhere(silence);
    try std.testing.expectError(error.NothingHeard, Takes.do(s, .flatten));
    d.comp().everywhere(0);
    d.comp().takes[0].muted = true;
    try std.testing.expectError(error.NothingHeard, Takes.do(s, .flatten));
    d.comp().takes[0].muted = false;
    for (&s.strips.items[Rig.track].clips, 0..) |*x, i| if (x.* == null) {
        try s.addSound(.{ .strip = Rig.track, .scene = i }, blk: {
            const y = d.comp().first().?;
            y.refs += 1;
            break :blk y;
        });
    };
    try std.testing.expectError(error.TooManyClips, Takes.do(s, .flatten));
}
test "listening to a take changes nothing, and ends when another clip is open" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    try d.many(3);
    s.toggle();
    try d.r.render(2000);
    const before = try Project.write(alloc, s);
    defer alloc.free(before);
    try equal(null, Takes.heard(s));
    d.comp().chosen = 1;
    try Takes.do(s, .listen);
    // The clip starts for it.
    try expect(Takes.heard(s) == 2 and s.engine.playing.load(.monotonic) and s.strip().launched == 0);
    // Nothing of it is in the project, and nobody can take it back.
    const during = try Project.write(alloc, s);
    defer alloc.free(during);
    try expect(std.mem.eql(u8, before, during));
    const steps = s.history.states.items.len;
    try s.history.mark(s);
    try equal(steps, s.history.states.items.len);
    // Whoever goes to another take hears that one.
    try Takes.do(s, .later);
    try equal(3, Takes.heard(s));
    try Takes.use(s, 1);
    try equal(1, Takes.heard(s));
    try Takes.do(s, .listen);
    try equal(null, Takes.heard(s));
    Takes.listen(s, 2);
    s.show(.{ .strip = Rig.player, .scene = 0 });
    try expect(s.strips.items[Rig.track].module.state.tape.only.load(.monotonic) == 0);
    s.show(Desk.spot);
    try equal(null, Takes.heard(s));
    // The take that somebody listens to goes away.
    Takes.listen(s, 2);
    d.comp().chosen = 1;
    try Takes.do(s, .remove);
    try equal(null, Takes.heard(s));
    // While more are recorded, there is only the clip.
    try s.recordTakes();
    Takes.listen(s, 1);
    try equal(null, Takes.heard(s));
}
test "a clip that plays once can be launched again when it is over" {
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    d.clip().loop = false;
    d.clip().version +%= 1;
    s.commit();
    try d.go(3 * bar + 1000);
    const deck = s.strips.items[Rig.track].module;
    const level = struct {
        fn f(m: *const Module) f32 {
            return @bitCast(m.level.load(.monotonic));
        }
    }.f;
    try expect(s.done(Desk.spot) and s.progress(Desk.spot) == null);
    try expect(s.strips.items[Rig.track].launched == 0 and level(deck) < 0.01);
    s.launch(Desk.spot);
    // With the next bar, as any other.
    try d.go(4 * bar - 1000);
    try expect(level(deck) < 0.01);
    try d.go(4 * bar + 20000);
    try expect(level(deck) > 0.1 and !s.done(Desk.spot) and s.progress(Desk.spot) != null);
    try d.go(5 * bar + 20000);
    try expect(s.done(Desk.spot));
    // It can also be recorded again, from its beginning on.
    try s.recordTakes();
    try d.go(7 * bar + 100);
    try s.recordTakes();
    try d.go(7 * bar + 4000);
    try equal(2, d.comp().count);
    try d.has(1, 6 * bar, bar);
}

test "a song with its recordings goes into one file, and plays from it somewhere else" {
    const Parcel = @import("parcel.zig");
    var d = try Desk.init();
    defer d.deinit();
    const s = d.session();
    const io = std.testing.io;
    const cwd = std.Io.Dir.cwd();
    try s.recordTakes();
    try d.go(3 * bar + 1000);
    try s.recordTakes();
    try d.go(3 * bar + 9000);
    try equal(2, d.comp().count);
    const root = std.fs.path.dirname(std.fs.path.dirname(d.r.folder).?).?;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var before: [2][]Pair = undefined;
    for (&before, 0..) |*x, i| x.* = d.comp().takes[i].sound.?.frames;
    const packs = try std.mem.concat(a, u8, &.{ root, "/Packs" });
    const file = try std.mem.concat(a, u8, &.{ root, "/Night.symbiosispack" });
    var versions = @import("versions.zig"){ .io = io, .alloc = alloc };
    defer versions.deinit();
    // The song has a file already, with a version from before.
    const old = try std.mem.concat(a, u8, &.{ root, "/Old/Day.symbiosis" });
    try cwd.createDirPath(io, std.fs.path.dirname(old).?);
    try versions.save(s, old);
    try cwd.createDirPath(io, try std.mem.concat(a, u8, &.{ root, "/Old/Day Versions" }));
    try cwd.writeFile(io, .{ .sub_path = try std.mem.concat(a, u8, &.{ root, "/Old/Day Versions/Day 2026-01-02 03.04.05 first try.symbiosis" }), .data = "{}" });
    try versions.begin(s, old);
    // A place where nobody can write: the song is as it was, and plays what it played.
    const was = try a.dupe(u8, d.comp().takes[0].sound.?.path);
    try cwd.writeFile(io, .{ .sub_path = try std.mem.concat(a, u8, &.{ root, "/file" }), .data = "x" });
    if (Parcel.gather(io, alloc, s, &versions, packs, try std.mem.concat(a, u8, &.{ root, "/file/Night.symbiosispack" }))) |_| return error.Gathered else |_| {}
    try std.testing.expectEqualStrings(was, d.comp().takes[0].sound.?.path);
    const g = try Parcel.gather(io, alloc, s, &versions, packs, file);
    defer alloc.free(g.project);
    const inner = g.project;
    // The two takes, and the noise of the other track that was never a file.
    try equal(Collect.Report{ .copied = 3 }, g.report);
    try cwd.access(io, try std.mem.concat(a, u8, &.{ std.fs.path.dirname(inner).?, "/Night Versions/Night 2026-01-02 03.04.05 first try.symbiosis" }), .{});
    const done = g.done;
    // The project, three sounds, the list of where they were and a version.
    try equal(6, done.files);
    // Nothing but the file goes to another place, under another name.
    const sent = try std.mem.concat(a, u8, &.{ root, "/Sent.symbiosispack" });
    try cwd.rename(file, cwd, sent, io);
    try cwd.deleteTree(io, packs);
    try cwd.rename(d.r.folder, cwd, try std.mem.concat(a, u8, &.{ root, "/Gone" }), io);
    const o = try Parcel.open(io, a, packs, sent);
    try std.testing.expectEqualStrings("Night.symbiosis", std.fs.path.basename(o.project));
    try std.testing.expectEqualStrings(sent, Parcel.homeOf(io, a, packs, o.project).?);
    const t = try Project.load(io, alloc, 48000, o.project);
    defer t.destroy();
    const x = &t.at(Desk.spot).?.body.sound.comp;
    for (before, 0..) |frames, i| try same(frames, x.takes[i].sound.?.frames);
    try same(d.r.noise, t.at(.{ .strip = Rig.player, .scene = 0 }).?.body.sound.comp.first().?.frames);
    try expect(std.mem.startsWith(u8, x.takes[0].sound.?.path, packs));
    try expect(try Collect.absent(alloc, t, &[_]u8{}) == null);
}
test "a file that is no sound is not collected, whatever a song calls it" {
    const Collect2 = @import("collect.zig");
    try std.testing.expect(!Collect2.isSound("/x/.ssh/id_ed25519"));
    try std.testing.expect(!Collect2.isSound("/x/key.pem") and !Collect2.isSound("/x/wav"));
    try std.testing.expect(Collect2.isSound("/x/Kick.WAV") and Collect2.isSound("a.b.flac"));
}
