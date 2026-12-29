//! What the tracks play from the timeline, next to what the grid has for them.
const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Module = @import("module.zig");
const Track = @import("track.zig");
const Tape = @import("tape.zig");
const Diary = @import("diary.zig");
const Score = @import("score.zig").Score;
const Curves = Track.Curves;
const Sound = Tape.Sound;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// Holds a clip for as long as a list needs it.
fn Leaf(comptime Clip: type) type {
    return struct {
        const Self = @This();
        refs: std.atomic.Value(u32) = .init(1),
        clip: Clip,
        pub fn make(clip: Clip) !*Self {
            const x = try alloc.create(Self);
            x.* = .{ .clip = clip };
            return x;
        }
        pub fn drop(x: *anyopaque) void {
            const l: *Self = @ptrCast(@alignCast(x));
            if (l.refs.fetchSub(1, .acq_rel) > 1) return;
            if (Clip == Tape.Clip) l.clip.comp.release();
            alloc.destroy(l);
        }
    };
}
pub const Notes = Leaf(Track.Clip);
pub const Audio = Leaf(Tape.Clip);
/// Where something lies, in ticks: from, to, and how much of the clip is left out
/// at its beginning.
fn Place(comptime L: type) type {
    return struct { L, i64, i64, i64, u32 };
}
/// Another list for a track.
pub fn lay(comptime L: type, m: *Module, places: []const Place(*L)) !void {
    const S = Score(@FieldType(L, "clip"));
    var parts: [32]S.Part = undefined;
    for (places, parts[0..places.len], 0..) |x, *p, i| {
        const leaf, const at, const end, const from, const id = x;
        _ = leaf.refs.fetchAdd(1, .acq_rel);
        p.* = .{ .at = at, .end = end, .origin = at - from, .id = id, .clip = &leaf.clip, .owner = leaf };
        if (i > 0) p.joined = p.clip == parts[i - 1].clip and p.origin == parts[i - 1].origin and p.at == parts[i - 1].end;
    }
    const s = try S.create(alloc, parts[0..places.len], L.drop);
    if (L == Notes) m.state.track.score.relay.give(s) else m.state.tape.score.relay.give(s);
}
const Heard = struct { frame: i64, on: bool, channel: u4, pitch: u7 };

/// A track of each kind, a knob that both can move, and an output. At 120 beats a
/// minute there are 25 frames to a tick.
pub const Rig = struct {
    engine: Engine,
    patch: Patch,
    track: *Module = undefined,
    tape: *Module = undefined,
    filter: *Module = undefined,
    heard: std.ArrayList(Heard) = .empty,
    sound: std.ArrayList(Pair) = .empty,
    /// Frames so far.
    done: u64 = 0,

    pub fn init(r: *Rig, tempo: u32) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        r.engine.tempo.store(@floatFromInt(tempo), .monotonic);
        r.engine.sending.store(true, .release);
        r.track = try r.patch.add(.track);
        r.tape = try r.patch.add(.tape);
        r.filter = try r.patch.add(.filter);
        const out = try r.patch.add(.out);
        out.set(0, 100);
        try r.patch.connect(r.tape, 0, r.filter, 0);
        try r.patch.connect(r.filter, 0, out, 0);
        try r.engine.publish(&r.patch);
    }
    pub fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
        r.heard.deinit(alloc);
        r.sound.deinit(alloc);
    }
    /// Another list for one of the tracks. From then on it follows the timeline.
    pub fn line(r: *Rig, comptime L: type, places: []const Place(*L)) !void {
        try lay(L, if (L == Notes) r.track else r.tape, places);
    }
    pub fn follow(r: *Rig) void {
        r.grid(&Track.along);
        r.reel(&Tape.along);
    }
    fn grid(r: *Rig, c: *const Track.Clip) void {
        r.track.state.track.queued.store(c.id, .release);
        r.track.state.track.exchange.publish(c);
    }
    fn reel(r: *Rig, c: *const Tape.Clip) void {
        r.tape.state.tape.give(c);
    }
    pub fn go(r: *Rig, frames: usize, size: usize) !void {
        r.engine.playing.store(true, .release);
        try r.rest(frames, size);
    }
    fn rest(r: *Rig, frames: usize, size: usize) !void {
        var buf: [1024]Pair = undefined;
        var left = frames;
        while (left > 0) {
            const n = @min(left, size);
            r.engine.time = .{ .now = r.done, .heard = r.done, .frame = 1 };
            r.engine.render(buf[0..n]);
            left -= n;
            r.done += n;
            try r.sound.appendSlice(alloc, buf[0..n]);
            while (r.engine.outbox.pop()) |m| if (m.message[0] < 0xa0) {
                try r.heard.append(alloc, .{ .frame = @intCast(m.time), .on = m.message[0] >= 0x90, .channel = @truncate(m.message[0]), .pitch = @intCast(m.message[1]) });
            };
        }
        try expect(!r.engine.lost.load(.monotonic));
    }
    /// Forgets what was heard so far, and counts frames from here.
    fn anew(r: *Rig) void {
        r.heard.clearRetainingCapacity();
        r.sound.clearRetainingCapacity();
        r.done = 0;
        r.engine.due = 0;
    }
    pub fn stop(r: *Rig) !void {
        r.engine.playing.store(false, .release);
        try r.rest(4800, 64);
        r.anew();
    }
    pub fn loop(r: *Rig, from: u32, to: u32) void {
        r.engine.loop.store(@bitCast(Engine.Loop{ .from = from, .to = to }), .release);
    }
    /// Notes that begin, in frames.
    pub fn starts(r: *const Rig, pitch: ?u7, out: []i64) []const i64 {
        var n: usize = 0;
        for (r.heard.items) |x| if (x.on and x.pitch == pitch orelse x.pitch) {
            out[n] = x.frame;
            n += 1;
        };
        return out[0..n];
    }
};
const bar = Track.bar;
const whole = 96000;

/// A lively pattern with a chord by hand, and knobs and wheels that move.
fn lively(r: *const Rig, id: u32) !*Notes {
    const x = try Notes.make(.{});
    x.clip = .styled(.techno, 8222);
    x.clip.id = id;
    x.clip.steps = 32;
    try expect(x.clip.add(.{ .start = 700, .length = 5000, .lane = 1, .pitch = 100, .velocity = 90 }));
    try expect(x.clip.add(.{ .start = 4000, .length = 500, .lane = 1, .pitch = 101, .velocity = 90 }));
    const wheel = Curves.Wheel.of(1, 1, 0);
    try expect(x.clip.curves.put(wheel, &.{ .{ .at = 0, .value = 0, .wheel = wheel }, .{ .at = 3000, .value = Curves.full, .wheel = wheel }, .{ .at = 6000, .value = 0, .wheel = wheel } }));
    try knob(r, &x.clip.curves, &.{ .{ 0, Curves.full }, .{ 7000, Curves.full / 3 } });
    return x;
}
fn knob(r: *const Rig, c: *Curves, corners: []const [2]u32) !void {
    const w = c.place(.{ .id = r.filter.id, .index = 0 }, false).?;
    var points: [8]Curves.Point = undefined;
    for (points[0..corners.len], corners) |*p, at| p.* = .{ .at = @intCast(at[0]), .value = @intCast(at[1]), .wheel = w };
    try expect(c.put(w, points[0..corners.len]));
}
fn hiss(frames: usize) !*Sound {
    return noise(frames, 4);
}
pub fn noise(frames: usize, seed: u64) !*Sound {
    const x = try alloc.alloc(Pair, frames);
    var random = std.Random.DefaultPrng.init(seed);
    for (x) |*y| y.* = .{ random.random().float(f32) - 0.5, random.random().float(f32) - 0.5 };
    return .init(alloc, "hiss", 48000, x);
}
fn noisy(id: u32, bars: u16) !*Audio {
    const s = try hiss(@as(usize, bars) * whole);
    defer s.release();
    const x = try Audio.make(.{ .id = id, .comp = .one(.{ .sound = s, .tempo = 12000 }), .steps = bars * 16 });
    x.clip.comp.hold();
    return x;
}
fn same(a: *const Rig, b: *const Rig) !void {
    try std.testing.expectEqualSlices(Heard, a.heard.items, b.heard.items);
    try equal(a.sound.items.len, b.sound.items.len);
    for (a.sound.items, b.sound.items, 0..) |x, y, i| if (@reduce(.Or, x != y)) {
        std.debug.print("frame {d}: {d} and {d}\n", .{ i, x, y });
        return error.TestExpectedEqual;
    };
}

test "a clip sounds the same on the timeline as in the grid" {
    for ([_]u32{ 120, 137 }) |tempo| {
        var a: Rig = undefined;
        try a.init(tempo);
        defer a.deinit();
        var b: Rig = undefined;
        try b.init(tempo);
        defer b.deinit();
        const notes = try lively(&a, 5);
        defer Notes.drop(notes);
        const audio = try noisy(6, 2);
        defer Audio.drop(audio);
        a.grid(&notes.clip);
        a.reel(&audio.clip);
        // Four times around, and there the numbers are others.
        try b.line(Notes, &.{.{ notes, 0, 8 * bar, 0, 70 }});
        try b.line(Audio, &.{.{ audio, 0, 8 * bar, 0, 71 }});
        b.follow();
        try a.go(6 * whole, 512);
        try b.go(6 * whole, 512);
        try expect(a.heard.items.len > 200);
        try same(&a, &b);
        try equal(5, a.track.state.track.current.load(.monotonic));
        try equal(70, b.track.state.track.current.load(.monotonic));
        try equal(71, b.tape.state.tape.current.load(.monotonic));
        try equal(a.track.state.track.began.load(.monotonic), b.track.state.track.began.load(.monotonic));
    }
}

test "a clip that was cut in two plays on as if it was whole" {
    for ([_]u32{ 120, 137 }) |tempo| {
        var a: Rig = undefined;
        try a.init(tempo);
        defer a.deinit();
        var b: Rig = undefined;
        try b.init(tempo);
        defer b.deinit();
        const notes = try lively(&a, 5);
        defer Notes.drop(notes);
        const audio = try noisy(6, 2);
        defer Audio.drop(audio);
        for ([_]*Rig{ &a, &b }) |r| r.follow();
        try a.line(Notes, &.{.{ notes, 960, 960 + 4 * bar, 1300, 1 }});
        try a.line(Audio, &.{.{ audio, 960, 960 + 4 * bar, 1300, 2 }});
        // In the middle of a note, right after a bar and right at its end.
        try b.line(Notes, &.{ .{ notes, 960, 3333, 1300, 1 }, .{ notes, 3333, 3841, 3673, 3 }, .{ notes, 3841, 2 * bar, 4181, 4 }, .{ notes, 2 * bar, 960 + 4 * bar, 2 * bar + 340, 5 } });
        try b.line(Audio, &.{ .{ audio, 960, 3333, 1300, 2 }, .{ audio, 3333, 960 + 4 * bar, 3673, 6 } });
        try a.go(5 * whole, 512);
        try b.go(2 * whole + 512, 512);
        try equal(5, b.track.state.track.current.load(.monotonic));
        try equal(6, b.tape.state.tape.current.load(.monotonic));
        try b.go(3 * whole - 512, 512);
        try expect(a.heard.items.len > 100);
        try same(&a, &b);
    }
}

test "what lies on the timeline begins and ends with its frame, and in between it is silent" {
    for ([_]usize{ 512, 64, 17 }) |size| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        const notes = try Notes.make(.{ .sequencer = false, .steps = 8 });
        defer Notes.drop(notes);
        try expect(notes.clip.add(.{ .start = 0, .length = 100, .lane = 0, .pitch = 60, .velocity = 100 }));
        try expect(notes.clip.add(.{ .start = 1000, .length = 800, .lane = 0, .pitch = 62, .velocity = 100 }));
        const s = try hiss(3 * whole);
        defer s.release();
        for (s.frames) |*x| x.* = sig.both(0.5);
        const audio = try Audio.make(.{ .comp = .one(.{ .sound = s }), .steps = 32, .loop = false });
        audio.clip.comp.hold();
        defer Audio.drop(audio);
        // At 1/32 of a bar, once cut off early and once from its middle.
        try r.line(Notes, &.{ .{ notes, 120, 1500, 0, 1 }, .{ notes, 2 * bar + 10, 3 * bar, 960, 2 } });
        try r.line(Audio, &.{ .{ audio, 1000, 2000, 0, 3 }, .{ audio, 2000, 3000, 500, 4 }, .{ audio, 2 * bar, 5 * bar, bar, 5 } });
        r.follow();
        try r.go(6 * whole, size);
        // It goes round after 1920 ticks, so the second time it begins with the 961st.
        var room: [64]i64 = undefined;
        try std.testing.expectEqualSlices(i64, &.{ 120 * 25, (2 * bar + 10 + 960) * 25, (2 * bar + 10 + 960 + 1920) * 25 }, r.starts(60, &room));
        try std.testing.expectEqualSlices(i64, &.{ 1120 * 25, (2 * bar + 10 + 40) * 25, (2 * bar + 10 + 40 + 1920) * 25 }, r.starts(62, &room));
        for (r.heard.items) |x| if (!x.on and x.pitch == 62) {
            try equal(1500 * 25, x.frame);
            break;
        };
        const x = r.sound.items;
        const level = @reduce(.Max, x[1500 * 25]);
        try expect(level > 0.1);
        for (x, 0..) |y, i| {
            const at = @as(f64, @floatFromInt(i)) / 25;
            // It fades in and out over a few milliseconds.
            const on = at >= 1000 + 20 and at < 2000 or at >= 2020 and at < 3000 or at >= 2 * bar + 20 and at < 3 * bar;
            const off = at < 1000 or at >= 3000 + 200 and at < 2 * bar or at >= 3 * bar + 200;
            if (on) try near(level, y[0], 0.01);
            if (off) try near(0, y[0], 0.0001);
        }
    }
}

test "whoever comes in in the middle hears what is still to be heard" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    // A long chord, a note that ends soon, and one that has ended.
    const notes = try Notes.make(.{ .sequencer = false, .steps = 32 });
    defer Notes.drop(notes);
    for ([_][3]u32{ .{ 0, 7000, 60 }, .{ 10, 7000, 64 }, .{ 3000, 1000, 50 }, .{ 3000, 700, 51 }, .{ 5000, 100, 52 } }) |n| {
        try expect(notes.clip.add(.{ .start = n[0], .length = n[1], .lane = 0, .pitch = @intCast(n[2]), .velocity = 100 }));
    }
    try r.line(Notes, &.{.{ notes, 0, 2 * bar, 0, 1 }});
    r.follow();
    r.engine.start.store(bar, .release);
    try r.go(whole, 256);
    var room: [64]i64 = undefined;
    try std.testing.expectEqualSlices(i64, &.{0}, r.starts(60, &room));
    try std.testing.expectEqualSlices(i64, &.{0}, r.starts(64, &room));
    try equal(0, r.starts(50, &room).len);
    try equal(0, r.starts(51, &room).len);
    try std.testing.expectEqualSlices(i64, &.{(5000 - bar) * 25}, r.starts(52, &room));
    for (r.heard.items) |x| if (!x.on and x.pitch == 60) try equal((7000 - bar) * 25, x.frame);
    // The place on the timeline is known, and that of the song goes with it.
    try near(2 * bar, r.engine.place().?, 0.001);
    try near(2 * bar, r.engine.where().?, 0.001);
    try r.stop();
    try equal(null, r.engine.place());

    // The sequencer too: what sounds there is what would sound if it had begun
    // earlier.
    const c = try Notes.make(.{});
    defer Notes.drop(c);
    c.clip = .styled(.techno, 8222);
    c.clip.steps = 64;
    for (0..64) |i| c.clip.pattern.cells[0][i] = .{};
    c.clip.pattern.cells[0][10].put(0, 40, 100);
    c.clip.pattern.cells[0][10].count = 1;
    c.clip.pattern.cells[0][10].gate = 108;
    try r.line(Notes, &.{.{ c, 0, 4 * bar, 0, 1 }});
    for ([_]i64{ 0, 11 * 240 + 30, bar, bar + 100, bar + 700, bar + 5 * 240 + 1 }) |from| {
        r.engine.start.store(0, .release);
        try r.go(6 * whole, 256);
        var sounds: [16][128]bool = @splat(@splat(false));
        const at = from * 25;
        var later: std.ArrayList(Heard) = .empty;
        defer later.deinit(alloc);
        for (r.heard.items) |x| {
            if (x.frame < at) sounds[x.channel][x.pitch] = x.on else try later.append(alloc, .{ .frame = x.frame - at, .on = x.on, .channel = x.channel, .pitch = x.pitch });
        }
        try r.stop();
        r.engine.start.store(from, .release);
        try r.go(@intCast(6 * whole - at), 256);
        // All that comes later is the same, and notes that go on for a while are
        // there from the start.
        var k: usize = 0;
        for (r.heard.items) |x| {
            if (x.frame == 0 and x.on and sounds[x.channel][x.pitch]) {
                sounds[x.channel][x.pitch] = false;
                continue;
            }
            // Those that would have ended soon are left out.
            while (!later.items[k].on and !std.meta.eql(later.items[k], x)) : (k += 1) {
                try expect(sounds[later.items[k].channel][later.items[k].pitch]);
                try expect(later.items[k].frame < 240 * 25);
                sounds[later.items[k].channel][later.items[k].pitch] = false;
            }
            try equal(later.items[k], x);
            k += 1;
        }
        try r.stop();
    }
}

test "a clip that follows chords hears those of its bars again each time the loop comes round" {
    const Chord = @import("theory").Chord;
    const frames = 25;
    // The pitches of five times around the second bar, for two chords in either order.
    var heard: [2][5]std.ArrayList(u7) = @splat(@splat(.empty));
    defer for (&heard) |*order| for (order) |*x| x.deinit(alloc);
    for ([_][2]Chord{ .{ .{ .root = 0 }, .{ .root = 6, .kind = .minor } }, .{ .{ .root = 6, .kind = .minor }, .{ .root = 0 } } }, &heard) |chords, *order| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        const notes = try lively(&r, 1);
        defer Notes.drop(notes);
        // One bar of each, for ever. The loop is shorter than that.
        try expect(notes.clip.scene_chords.put(0, chords[0]) and notes.clip.scene_chords.put(bar, chords[1]));
        try equal(2 * bar, notes.clip.scene_chords.long);
        try r.line(Notes, &.{.{ notes, 0, 8 * bar, 0, 1 }});
        r.follow();
        r.loop(bar, 2 * bar);
        try r.go(frames * 6 * bar, 64);
        for (r.heard.items) |x| {
            const k = @divFloor(x.frame - frames * bar, frames * bar);
            if (x.on and k >= 0 and k < 5) try order[@intCast(k)].append(alloc, x.pitch);
        }
    }
    // The first time comes out of the bar before, so the others are compared.
    for (&heard) |*order| {
        try expect(order[1].items.len > 8);
        for (order[2..]) |*again| try std.testing.expectEqualSlices(u7, order[1].items, again.items);
    }
    // The chord is what they play there, or all of this would say nothing.
    try expect(!std.mem.eql(u7, heard[0][1].items, heard[1][1].items));
}

test "the timeline goes round in its loop, and everything else goes on" {
    for ([_]u32{ 120, 137 }) |tempo| for ([_]usize{ 512, 64, 19 }) |size| {
        var r: Rig = undefined;
        try r.init(tempo);
        defer r.deinit();
        const frames = 48000.0 * 60 / @as(f64, @floatFromInt(tempo)) / 960;
        const notes = try lively(&r, 1);
        defer Notes.drop(notes);
        // One right at the start of the loop.
        try expect(notes.clip.add(.{ .start = bar, .length = 100, .lane = 1, .pitch = 110, .velocity = 90 }));
        try r.line(Notes, &.{.{ notes, 0, 8 * bar, 0, 1 }});
        r.follow();
        // Three quarters of a bar.
        const long = 3 * 960;
        r.loop(bar, bar + long);
        try r.go(@intFromFloat(@ceil(frames * (bar + 5 * long))), size);
        var room: [64]i64 = undefined;
        const at = r.starts(110, &room);
        try equal(5, at.len);
        for (at, 0..) |x, i| try equal(@as(i64, @intFromFloat(@ceil(frames * @as(f64, @floatFromInt(bar + i * long)) - 0.000001))), x);
        // Each time sounds like the one before.
        var rounds: [5]std.ArrayList(Heard) = @splat(.empty);
        defer for (&rounds) |*x| x.deinit(alloc);
        for (r.heard.items) |x| {
            const tick = @as(f64, @floatFromInt(x.frame)) / frames - bar;
            if (tick < -0.5) continue;
            const k: usize = @intFromFloat(@floor((tick + 0.000001) / long));
            // What ends there ends with the first frame of the next time around.
            if (k == 5 or x.frame == at[k] and !x.on) continue;
            try rounds[k].append(alloc, .{ .frame = x.frame - at[k], .on = x.on, .channel = x.channel, .pitch = x.pitch });
        }
        for (rounds[2..], rounds[1..4]) |x, y| {
            try equal(y.items.len, x.items.len);
            try expect(x.items.len > 20);
            for (x.items, y.items) |b, a| {
                try expect(a.on == b.on and a.pitch == b.pitch and a.channel == b.channel);
                try expect(@abs(a.frame - b.frame) <= 1);
            }
        }
        try near(@as(f64, @floatFromInt(r.done)) / frames, r.engine.where().?, 0.01);
        try near(@as(f64, @floatFromInt(r.done)) / frames - 4 * long, r.engine.place().?, 0.01);
    };
    // A clip of the grid does not care, and neither does the beat for other devices.
    var a: Rig = undefined;
    try a.init(137);
    defer a.deinit();
    var b: Rig = undefined;
    try b.init(137);
    defer b.deinit();
    const notes = try lively(&a, 1);
    defer Notes.drop(notes);
    const audio = try noisy(2, 2);
    defer Audio.drop(audio);
    for ([_]*Rig{ &a, &b }) |r| {
        r.grid(&notes.clip);
        r.reel(&audio.clip);
    }
    b.loop(500, 3000);
    try a.go(6 * whole, 512);
    try b.go(6 * whole, 512);
    try same(&a, &b);
    try near(500, b.engine.place().?, 2500);
}

test "a loop can change while it plays, and whoever is behind its end goes on" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    r.loop(0, bar);
    try r.go(whole + whole / 2, 512);
    try near(bar / 2, r.engine.place().?, 0.001);
    // Its end moves in front of the song.
    r.loop(0, 480);
    try r.go(whole, 512);
    try near(bar + bar / 2, r.engine.place().?, 0.001);
    r.loop(960, 2 * bar);
    try r.go(whole, 512);
    try near(960 + bar / 2, r.engine.place().?, 0.001);
    // Its beginning changes right at the moment when it ends.
    r.loop(0, 960 + bar / 2);
    try r.go(64, 64);
    try near(960 + bar / 2 + 64.0 / 25.0, r.engine.place().?, 0.001);
    r.loop(0, 2 * bar);
    try r.go((2 * bar - 960 - bar / 2) * 25 - 64, 64);
    r.loop(240, 2 * bar);
    try r.go(64, 64);
    try near(240 + 64.0 / 25.0, r.engine.place().?, 0.001);
    r.loop(0, 0);
    try r.go(3 * whole, 512);
    try near(240 + 3 * bar + 64.0 / 25.0, r.engine.place().?, 0.001);
    // One can be as short as this.
    r.loop(0, 0);
    try r.stop();
    r.loop(0, 7);
    try r.go(10000, 512);
    try near(@mod(10000.0 / 25.0, 7.0), @mod(r.engine.place().?, 7), 0.001);
}

test "the timeline goes on elsewhere with the next bar" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const notes = try Notes.make(.{ .sequencer = false, .steps = 16 });
    defer Notes.drop(notes);
    try expect(notes.clip.add(.{ .start = 0, .length = 100, .lane = 0, .pitch = 60, .velocity = 100 }));
    const other = try Notes.make(.{ .sequencer = false, .steps = 16 });
    defer Notes.drop(other);
    try expect(other.clip.add(.{ .start = 0, .length = 100, .lane = 0, .pitch = 70, .velocity = 100 }));
    try r.line(Notes, &.{ .{ notes, 0, 4 * bar, 0, 1 }, .{ other, 10 * bar, 20 * bar, 0, 2 } });
    r.follow();
    try r.go(whole / 2, 512);
    r.engine.hop.store(12 * bar, .release);
    try r.go(whole, 512);
    try near(12 * bar + bar / 2, r.engine.place().?, 0.001);
    try equal(-1, r.engine.hop.load(.monotonic));
    // And back, while a loop ends before the bar does.
    r.loop(0, 12 * bar + bar / 2 + 480);
    r.engine.hop.store(0, .release);
    try r.go(whole / 8 + whole / 2, 512);
    try near(bar / 2, r.engine.place().?, 0.001);
    var room: [64]i64 = undefined;
    try std.testing.expectEqualSlices(i64, &.{ 0, whole + whole / 2 + whole / 8 }, r.starts(60, &room));
    try std.testing.expectEqualSlices(i64, &.{whole}, r.starts(70, &room));
    // Play begins where somebody wants it to, and has forgotten about that.
    r.engine.hop.store(5 * bar, .release);
    try r.stop();
    r.engine.start.store(11 * bar, .release);
    try r.go(whole / 4, 512);
    try near(11 * bar + bar / 4, r.engine.place().?, 0.001);
    try r.go(whole, 512);
    try near(12 * bar + bar / 4, r.engine.place().?, 0.001);
}

test "the timeline changes while it plays, and only what has changed is heard to" {
    var a: Rig = undefined;
    try a.init(137);
    defer a.deinit();
    var b: Rig = undefined;
    try b.init(137);
    defer b.deinit();
    const notes = try lively(&a, 1);
    defer Notes.drop(notes);
    const audio = try noisy(2, 2);
    defer Audio.drop(audio);
    for ([_]*Rig{ &a, &b }) |r| {
        try r.line(Notes, &.{ .{ notes, 0, 4 * bar, 0, 1 }, .{ notes, 5 * bar, 6 * bar, 0, 2 } });
        try r.line(Audio, &.{.{ audio, 0, 4 * bar, 0, 3 }});
        r.follow();
        try r.go(whole + 1111, 300);
    }
    // Something comes later, something else goes away, and this one gets longer. A
    // part of it has another number.
    try b.line(Notes, &.{ .{ notes, 0, 2000, 0, 1 }, .{ notes, 2000, 9 * bar, 2000, 7 }, .{ notes, 10 * bar, 11 * bar, 0, 8 } });
    try b.line(Audio, &.{ .{ audio, 0, 9 * bar, 0, 3 }, .{ audio, 9 * bar, 11 * bar, 0, 9 } });
    for ([_]*Rig{ &a, &b }) |r| try r.go(whole, 300);
    try same(&a, &b);
    try equal(7, b.track.state.track.current.load(.monotonic));

    // A note is added to what plays.
    const more = try Notes.make(notes.clip);
    defer Notes.drop(more);
    try expect(more.clip.add(.{ .start = 2000, .length = 100, .lane = 1, .pitch = 111, .velocity = 90 }));
    try b.line(Notes, &.{.{ more, 0, 9 * bar, 0, 7 }});
    for ([_]*Rig{ &a, &b }) |r| try r.go(whole / 2, 300);
    var k: usize = 0;
    for (a.heard.items) |x| {
        while (b.heard.items[k].pitch == 111) k += 1;
        try equal(x, b.heard.items[k]);
        k += 1;
    }
    var room: [64]i64 = undefined;
    try equal(1, b.starts(111, &room).len);

    // What plays is moved, and then it is gone.
    var c: Rig = undefined;
    try c.init(120);
    defer c.deinit();
    try c.line(Audio, &.{.{ audio, 0, 4 * bar, 0, 3 }});
    c.follow();
    try c.go(whole, 512);
    c.filter.set(0, 20000);
    try c.line(Audio, &.{.{ audio, bar / 2, 4 * bar, 0, 3 }});
    try c.go(whole / 2, 512);
    try equal(bar / 2, c.tape.state.tape.began.load(.monotonic));
    try c.line(Audio, &.{});
    try c.go(whole / 2, 512);
    try equal(0, c.tape.state.tape.current.load(.monotonic));
    for (c.sound.items[whole + whole / 2 + 9600 ..]) |x| try near(0, x[0], 0.001);
    try c.line(Audio, &.{.{ audio, bar / 2, 4 * bar, 0, 3 }});
    try c.go(whole / 2, 512);
    try equal(3, c.tape.state.tape.current.load(.monotonic));
}

test "a clip of the grid takes over at the bar, and the timeline comes back at once" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const notes = try Notes.make(.{ .sequencer = false, .steps = 16 });
    defer Notes.drop(notes);
    for (0..4) |i| try expect(notes.clip.add(.{ .start = @intCast(i * 960), .length = 100, .lane = 0, .pitch = @intCast(60 + i), .velocity = 100 }));
    const audio = try noisy(1, 1);
    defer Audio.drop(audio);
    try r.line(Notes, &.{.{ notes, 0, 20 * bar, 0, 1 }});
    try r.line(Audio, &.{.{ audio, 0, 20 * bar, 0, 2 }});
    r.follow();
    try r.go(whole / 2 - 100, 512);
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .id = 9, .sequencer = false, .steps = 12 };
    try expect(c.add(.{ .start = 0, .length = 100, .lane = 0, .pitch = 80, .velocity = 100 }));
    r.grid(c);
    r.reel(&.{ .id = 10 });
    try r.go(whole, 512);
    try equal(9, r.track.state.track.current.load(.monotonic));
    try equal(bar, r.track.state.track.began.load(.monotonic));
    try equal(10, r.tape.state.tape.current.load(.monotonic));
    // The timeline changes meanwhile. It does not matter until later.
    try r.line(Notes, &.{ .{ notes, 0, bar, 0, 1 }, .{ notes, bar, 20 * bar, 480, 5 } });
    try r.go(whole, 512);
    r.follow();
    try r.go(whole, 512);
    var room: [64]i64 = undefined;
    // The clip goes round after three beats.
    try std.testing.expectEqualSlices(i64, &.{ whole, whole + 72000 }, r.starts(80, &room));
    try std.testing.expectEqualSlices(i64, &.{0}, r.starts(60, &room)[0..1]);
    try equal(5, r.track.state.track.current.load(.monotonic));
    try equal(bar - 480, r.track.state.track.began.load(.monotonic));
    const back = 2 * whole + whole / 2 - 100;
    for ([_]u7{ 60, 61, 62, 63 }, 0..) |pitch, i| for (r.starts(pitch, &room)) |x| {
        if (x < back) try expect(x < whole) else try equal(0, @mod(x - whole + 480 * 25 - @as(i64, @intCast(i)) * 24000, whole));
    };
    // Silence comes from the grid as well, and at the end of a loop as at a bar.
    r.loop(0, 3 * bar + 1920 + 960);
    r.grid(&Track.nothing);
    try r.go(whole, 512);
    try equal(0, r.track.state.track.current.load(.monotonic));
    const last = r.heard.items[r.heard.items.len - 1];
    try expect(!last.on and last.frame <= (3 * bar + 1920 + 960) * 25);
    try expect(r.starts(null, &room)[r.starts(null, &room).len - 1] < (3 * bar + 1920 + 960) * 25);
}

test "whoever stops a song that follows the timeline has nothing hanging, and lists are freed" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const notes = try lively(&r, 1);
    defer Notes.drop(notes);
    const audio = try noisy(2, 1);
    defer Audio.drop(audio);
    var on: [16][128]bool = @splat(@splat(false));
    var random = std.Random.DefaultPrng.init(12);
    const x = random.random();
    for (0..400) |i| {
        switch (x.uintLessThan(u8, 9)) {
            0 => r.follow(),
            1 => r.grid(&notes.clip),
            2 => r.grid(&Track.nothing),
            3 => r.reel(&audio.clip),
            4 => r.engine.playing.store(!r.engine.playing.load(.monotonic), .release),
            5 => r.loop(x.uintLessThan(u32, 2000), x.uintLessThan(u32, 9000)),
            6 => r.engine.hop.store(x.uintLessThan(u32, 90000), .release),
            7 => {
                const at = x.uintLessThan(u32, 9000);
                const end = at + 60 + x.uintLessThan(u32, 9000);
                try r.line(Notes, &.{ .{ notes, at, end, x.uintLessThan(u32, 9000), 3 }, .{ notes, end + 100, end + 40000, 0, 4 } });
            },
            else => {
                const at = x.uintLessThan(u32, 9000);
                try r.line(Audio, &.{.{ audio, at, at + 60 + x.uintLessThan(u32, 90000), 0, 5 }});
            },
        }
        r.engine.start.store(x.uintLessThan(u32, 9000), .monotonic);
        try r.rest(1 + x.uintLessThan(usize, 9000), 1 + x.uintLessThan(usize, 700));
        if (i % 50 == 49) {
            r.engine.playing.store(false, .release);
            try r.rest(512, 512);
        }
        for (r.heard.items) |n| {
            try expect(on[n.channel][n.pitch] != n.on);
            on[n.channel][n.pitch] = n.on;
        }
        for (r.sound.items) |y| try expect(@reduce(.And, @abs(y) < sig.both(4)));
        r.heard.clearRetainingCapacity();
        r.sound.clearRetainingCapacity();
        if (i % 50 == 49) try expect(std.mem.allEqual(bool, @as(*const [16 * 128]bool, @ptrCast(&on)), false));
    }
    // Only this test and the last list of each track know them now.
    try r.line(Notes, &.{});
    try r.line(Audio, &.{});
    try r.rest(512, 512);
    r.track.state.track.score.relay.collect();
    r.tape.state.tape.score.relay.collect();
    try equal(1, notes.refs.load(.monotonic));
    try equal(1, audio.refs.load(.monotonic));
}

test "the beat for other devices has no seam where the timeline goes round" {
    var r: Rig = undefined;
    try r.init(137);
    defer r.deinit();
    r.engine.ticking.store(true, .release);
    r.loop(100, 2077);
    r.engine.playing.store(true, .release);
    var buf: [256]Pair = undefined;
    var last: ?u64 = null;
    var n: usize = 0;
    for (0..2000) |_| {
        r.engine.time = .{ .now = r.done, .heard = r.done, .frame = 1 };
        r.engine.render(&buf);
        r.done += buf.len;
        while (r.engine.outbox.pop()) |m| if (m.message[0] == 0xf8) {
            const long = 48000.0 * 60.0 / 137.0 / 24.0;
            if (last) |x| if (n > 30) try near(long, @as(f64, @floatFromInt(m.time - x)), 1.001);
            last = m.time;
            n += 1;
        };
    }
    try expect(n > 500);
}

test "what the grid plays is written down with its place on the timeline" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const notes = try lively(&r, 7);
    defer Notes.drop(notes);
    try r.line(Notes, &.{.{ notes, 0, 9 * bar, 0, 1 }});
    r.follow();
    const d = &r.track.state.track.diary;
    r.engine.writing.store(true, .release);
    try r.go(whole / 2, 512);
    // The timeline has the track, so there is nothing to write.
    try expect(d.ring.empty());
    r.grid(&notes.clip);
    r.loop(0, 2 * bar + 1920);
    try r.go(whole * 3, 512);
    r.grid(&Track.nothing);
    try r.go(whole, 512);
    r.follow();
    try r.go(whole / 4, 512);
    const E = Diary.Entry;
    try equal(E{ .until = bar, .at = bar, .clip = 7 }, d.ring.pop().?);
    // It goes on after the loop, in the second half of its second bar.
    try equal(E{ .until = 2 * bar + 1920, .at = 0, .from = bar + 1920, .clip = 7 }, d.ring.pop().?);
    // Three and a half bars are over, so one of the second time around.
    try equal(E{ .until = bar, .at = bar, .clip = 0 }, d.ring.pop().?);
    try equal(E{ .until = 2 * bar }, d.ring.pop().?);
    try expect(d.ring.empty());
    // The audio track has never left the timeline.
    try expect(r.tape.state.tape.diary.ring.empty());
}
