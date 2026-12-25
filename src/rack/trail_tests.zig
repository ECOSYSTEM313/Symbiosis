//! What the tracks record while they go along the timeline: keys, wheels and sound, and
//! that each part of it knows where it belongs.
const std = @import("std");
const sig = @import("signal.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Module = @import("module.zig");
const Track = @import("track.zig");
const Tape = @import("tape.zig");
const rigs = @import("timeline_tests.zig");
const Rig = rigs.Rig;
const Notes = rigs.Notes;
const Audio = rigs.Audio;
const Sound = Tape.Sound;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const bar = Track.bar;
/// Frames of a bar, and of a tick.
const whole = 96000;
const per = whole / bar;
const sizes = [_]usize{ 64, 471, 1024 };

/// The next thing that somebody does with a device, right now.
fn play(r: *Rig, x: union(enum) { down: u7, up: u7, wheel: f32 }) void {
    _ = r.engine.inbox.push(switch (x) {
        .down, .up => |pitch| .{ .time = r.done, .port = 0, .on = x == .down, .pitch = pitch, .velocity = 100 },
        .wheel => |value| .{ .time = r.done, .port = 0, .move = .{ .number = 1, .value = value } },
    });
}
/// Plays keys: where each goes down and up, in frames. In between, the song goes on.
fn perform(r: *Rig, size: usize, all: []const struct { u7, u64, u64 }, end: u64) !void {
    while (true) {
        var next = end;
        for (all) |x| for ([_]u64{ x[1], x[2] }) |at| if (at >= r.done) {
            next = @min(next, at);
        };
        try r.go(next - r.done, size);
        if (r.done == end) return;
        for (all) |x| if (x[2] == next) play(r, .{ .up = x[0] });
        for (all) |x| if (x[1] == next) play(r, .{ .down = x[0] });
        // Nothing is asked for twice.
        try r.go(1, size);
    }
}
/// Which notes came of it: the pitch, where it lies on the timeline, for how long, and
/// in which clip.
fn wrote(r: *Rig, want: []const struct { u7, f64, f64, u32 }) !void {
    var n: usize = 0;
    while (r.track.state.track.takes.pop()) |x| switch (x) {
        .note => |k| {
            errdefer std.debug.print("{d}: {d} from {d} to {d} in {d}\n", .{ n, k.pitch, k.start, k.end, k.clip });
            try expect(n < want.len);
            const w = want[n];
            try equal(w[0], k.pitch);
            try near(w[1], @as(f64, @floatFromInt(k.home.?)) + k.start, 0.001);
            try near(w[2], k.end - k.start, 0.001);
            try equal(w[3], k.clip);
            n += 1;
        },
        else => {},
    };
    try equal(want.len, n);
}

test "keys count from the first frame of PUNCH to its last one" {
    for (sizes) |size| for ([_]bool{ false, true }) |loops| {
        var r: Rig = undefined;
        try r.init(120);
        defer r.deinit();
        try r.line(Notes, &.{});
        r.follow();
        const t = r.track.state.track;
        t.recording.store(true, .release);
        r.engine.punch.store(@bitCast(Engine.Loop{ .from = bar, .to = 2 * bar }), .release);
        if (loops) r.loop(bar, 2 * bar);
        try perform(&r, size, &.{
            .{ 60, 40_000, 50_000 },
            // Too early, and only a little so.
            .{ 61, whole - 5_000, whole + 4_000 },
            .{ 62, whole - 2_000, whole + 4_000 },
            .{ 63, 120_000, 130_000 },
            // Over the end.
            .{ 64, 190_000, 200_000 },
            .{ 65, 210_000, 220_000 },
        }, 3 * whole - 1000);
        try wrote(&r, if (loops) &.{
            .{ 62, bar, 160, 0 },
            .{ 63, 4800, 400, 0 },
            .{ 64, 7600, 400, 0 },
            .{ 65, 8400 - bar, 400, 0 },
        } else &.{
            .{ 62, bar, 160, 0 },
            .{ 63, 4800, 400, 0 },
            // It is as long as anybody was asked for.
            .{ 64, 7600, 80, 0 },
        });
        // Whoever waits for the last of it knows.
        try equal(loops, t.taking.load(.acquire));
        t.recording.store(false, .release);
        try r.go(1024, size);
        try expect(!t.taking.load(.acquire));
    };
}
test "a key that goes down where nothing lies says so at once" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const c = try Notes.make(.{ .sequencer = false, .steps = 16 });
    defer Notes.drop(c);
    // A bar of its clip is left out, and it goes round.
    try r.line(Notes, &.{.{ c, bar, 2 * bar, bar / 4, 7 }});
    r.follow();
    const t = r.track.state.track;
    t.recording.store(true, .release);
    r.loop(0, 2 * bar);
    try r.go(30_000, 512);
    play(&r, .{ .down = 60 });
    try r.go(512, 512);
    const press = t.takes.pop().?.press;
    try equal(0, press.home);
    try near(1200, press.at, 0.001);
    // Nobody has to wait until it goes up.
    try expect(t.takes.empty());
    try r.go(whole - 30_000 - 512 + 24_000, 512);
    // In a clip there is nothing to say, and a key belongs to where it went down.
    play(&r, .{ .down = 62 });
    try r.go(whole, 512);
    play(&r, .{ .up = 60 });
    play(&r, .{ .up = 62 });
    try r.go(512, 512);
    // The song has gone on, and the timeline has gone back to its beginning.
    try wrote(&r, &.{ .{ 60, 1200, 2 * bar - 240, 0 }, .{ 62, bar + 960, bar, 7 } });
    play(&r, .{ .down = 64 });
    try r.go(4800, 512);
    play(&r, .{ .up = 64 });
    try r.go(512, 512);
    const again = t.takes.pop().?.press;
    try near(960 + 512.0 / 25.0, @as(f64, @floatFromInt(again.home)) + again.at, 0.001);
    try wrote(&r, &.{.{ 64, 960 + 512.0 / 25.0, 192, 0 }});
}
test "a wheel that somebody moves over nothing goes on in the clip that comes of it" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    try r.line(Notes, &.{});
    r.follow();
    const t = r.track.state.track;
    t.recording.store(true, .release);
    try r.go(whole + 10_000, 512);
    play(&r, .{ .wheel = 0.25 });
    try r.go(1000, 512);
    const one = t.takes.pop().?.turn;
    try expect(one.first and one.clip == 0 and one.value == 0.25);
    try near(bar + 400, @as(f64, @floatFromInt(one.home.?)) + one.at, 0.001);
    const c = try Notes.make(.{ .sequencer = false, .steps = 32 });
    defer Notes.drop(c);
    try r.line(Notes, &.{.{ c, bar, 3 * bar, 0, 9 }});
    try r.go(1000, 512);
    play(&r, .{ .wheel = 0.5 });
    try r.go(1000, 512);
    const two = t.takes.pop().?.turn;
    // It is one and the same movement, and nobody has ended it.
    try expect(!two.first and two.clip == 9 and two.home.? == bar and two.value == 0.5);
    try expect(t.takes.empty());
    // With the clip it is over.
    try r.go(2 * whole, 512);
    const over = t.takes.pop().?.over;
    try expect(over.clip == 9 and over.home.? == bar);
    try near(2 * bar, over.at, 0.001);
    try expect(t.takes.empty());
}

test "where a clip was cut in two, a wheel goes on in the second part" {
    var r: Rig = undefined;
    try r.init(120);
    defer r.deinit();
    const c = try Notes.make(.{ .sequencer = false, .steps = 32 });
    defer Notes.drop(c);
    try r.line(Notes, &.{ .{ c, 0, bar, 0, 5 }, .{ c, bar, 2 * bar, bar, 6 } });
    r.follow();
    const t = r.track.state.track;
    t.recording.store(true, .release);
    try r.go(whole - 5000, 512);
    play(&r, .{ .wheel = 0.25 });
    play(&r, .{ .down = 60 });
    try r.go(10_000, 512);
    play(&r, .{ .wheel = 0.5 });
    play(&r, .{ .up = 60 });
    try r.go(1000, 512);
    const one = t.takes.pop().?.turn;
    try expect(one.first and one.clip == 5 and one.value == 0.25);
    const over = t.takes.pop().?.over;
    try expect(over.clip == 5 and over.home.? == 0 and @abs(over.at - bar) < 21);
    const two = t.takes.pop().?.turn;
    try expect(two.first and two.clip == 6 and two.home.? == 0 and two.value == 0.5);
    try near(bar + 200, two.at, 0.001);
    // A key goes on, for it belongs to where it went down.
    try wrote(&r, &.{.{ 60, bar - 200, 400, 5 }});
}

/// One audio track plays noise in the grid, and another one records it along the
/// timeline.
const Booth = struct {
    engine: Engine,
    patch: Patch,
    player: *Tape = undefined,
    module: *Module = undefined,
    tape: *Tape = undefined,
    noise: *Sound = undefined,
    out: std.ArrayList(Pair) = .empty,

    fn init(b: *Booth, bars: u16) !void {
        b.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        const a = try b.patch.add(.tape);
        b.module = try b.patch.add(.tape);
        const out = try b.patch.add(.out);
        out.set(0, 100);
        b.module.set(0, @backingInt(Tape.Monitor.auto));
        try b.patch.connect(a, 0, b.module, 0);
        try b.patch.connect(b.module, 0, out, 0);
        b.player = a.state.tape;
        b.tape = b.module.state.tape;
        b.engine.tempo.store(120, .monotonic);
        try b.engine.publish(&b.patch);
        b.noise = try rigs.noise(@as(usize, bars) * whole, 4);
        b.player.give(&.{ .id = 1, .comp = .one(.{ .sound = b.noise }), .steps = bars * 16 });
        b.tape.give(&Tape.along);
    }
    fn deinit(b: *Booth) void {
        b.engine.deinit();
        b.patch.deinit();
        b.noise.release();
        b.out.deinit(alloc);
    }
    fn go(b: *Booth, frames: usize, size: usize) !void {
        b.engine.playing.store(true, .release);
        try b.rest(frames, size);
    }
    fn rest(b: *Booth, frames: usize, size: usize) !void {
        const out = try b.out.addManyAsSlice(alloc, frames);
        var i: usize = 0;
        while (i < out.len) : (i += size) b.engine.render(out[i..@min(out.len, i + size)]);
    }
    /// It records into this from now on. Whoever asks has to let go of it.
    fn lend(b: *Booth, frames: usize) !*Sound {
        try expect(b.tape.reclaim());
        const s = try Sound.blank(alloc, "take", 48000, frames);
        s.ready(0, frames);
        b.tape.lend(s);
        return s;
    }
};
/// The parts of a recording: its first frame, and where it lies on the timeline.
fn parts(s: *const Sound, want: []const struct { u32, f64, ?f64 }) !void {
    const live = &s.live;
    errdefer for (0..live.rounds.load(.acquire)) |i| std.debug.print("{d}: {d} at {d} to {d}\n", .{ i, live.marks[i].load(.monotonic), @as(f64, @bitCast(live.places[i].load(.monotonic))), @as(f64, @bitCast(live.ends[i].load(.monotonic))) });
    try equal(want.len, live.rounds.load(.acquire));
    for (want, 0..) |w, i| {
        try equal(w[0], live.marks[i].load(.monotonic));
        try near(w[1], @as(f64, @bitCast(live.places[i].load(.monotonic))), 0.001);
        if (w[2]) |end| try near(end, @as(f64, @bitCast(live.ends[i].load(.monotonic))), 0.001);
    }
}
fn same(a: []const Pair, b: []const Pair) !void {
    return @import("tape_tests.zig").same(a, b);
}

test "a sound is recorded along the timeline, and each part of it knows its place" {
    for ([_]usize{ 0, 1000 }) |behind| for (sizes) |size| {
        var b: Booth = undefined;
        try b.init(8);
        defer b.deinit();
        b.tape.behind.store(@intCast(behind), .monotonic);
        try b.go(30_000, size);
        const take = try b.lend(6 * whole);
        defer take.release();
        try b.go(whole, size);
        const live = &take.live;
        // It begins with its bar. What was not recorded of that is silent.
        try parts(take, &.{.{ 30_000, 1200, null }});
        try equal(30_000 + whole - behind, live.heard.load(.acquire));
        try expect(!live.over.load(.acquire) and !b.tape.reclaim());
        // Somebody goes to another place.
        b.engine.hop.store(4 * bar, .release);
        try b.go(whole, size);
        try parts(take, &.{ .{ 30_000, 1200, 2 * bar }, .{ 2 * whole, 4 * bar, null } });
        live.enough.store(true, .release);
        try b.go(5000, size);
        try expect(live.over.load(.acquire) and b.tape.reclaim());
        try parts(take, &.{ .{ 30_000, 1200, 2 * bar }, .{ 2 * whole, 4 * bar, 4 * bar + 1200 } });
        const n = 30_000 + 2 * whole;
        try equal(n, live.heard.load(.acquire));
        for (take.frames[0 .. 30_000 - behind]) |x| try expect(@reduce(.And, x == sig.both(0)));
        // What came in late counts from where it belongs.
        try same(b.noise.frames[30_000..][0 .. n - 30_000 + behind], take.frames[30_000 - behind .. n]);
        // The next one has nothing to do with it.
        const other = try b.lend(6 * whole);
        defer other.release();
        try b.go(1000, size);
        try equal(1, other.live.rounds.load(.acquire));
        other.live.enough.store(true, .release);
        try b.go(5000, size);
        try expect(other.live.over.load(.acquire));
        try equal(n, live.heard.load(.acquire));
    };
}
test "each time around the loop is a part of its own, and none has a gap" {
    for (sizes) |size| {
        var b: Booth = undefined;
        try b.init(8);
        defer b.deinit();
        b.engine.loop.store(@bitCast(Engine.Loop{ .from = bar, .to = 2 * bar + 240 }), .release);
        const take = try b.lend(8 * whole);
        defer take.release();
        try b.go(5 * whole, size);
        const long = whole + 240 * per;
        try parts(take, &.{ .{ 0, 0, 2 * bar + 240 }, .{ whole + long, bar, 2 * bar + 240 }, .{ whole + 2 * long, bar, 2 * bar + 240 }, .{ whole + 3 * long, bar, null } });
        // The song stops, and the recording with it.
        b.engine.playing.store(false, .release);
        try b.rest(1000, size);
        try expect(take.live.over.load(.acquire));
        try equal(5 * whole, take.live.heard.load(.acquire));
        try near(@as(f64, (5 * whole - whole - 3 * long)) / per + bar, @as(f64, @bitCast(take.live.ends[3].load(.monotonic))), 0.001);
        try same(b.noise.frames[0 .. 5 * whole], take.frames[0 .. 5 * whole]);
    }
}
test "whoever comes in the middle of the loop gets a sound that begins with it" {
    for (sizes) |size| {
        var b: Booth = undefined;
        try b.init(8);
        defer b.deinit();
        b.engine.loop.store(@bitCast(Engine.Loop{ .from = 960, .to = 2 * bar + 960 }), .release);
        try b.go(whole + 48_000, size);
        const take = try b.lend(8 * whole);
        defer take.release();
        // In the next round there is nothing left out.
        try b.go(2 * whole, size);
        const first = whole + 48_000 - 960 * per;
        try parts(take, &.{ .{ first, bar + 1920, 2 * bar + 960 }, .{ 2 * whole, 960, null } });
        const n = take.live.heard.load(.acquire);
        try equal(first + 2 * whole, n);
        try same(b.noise.frames[whole + 48_000 ..][0 .. n - first], take.frames[first..n]);
        for (take.frames[0..first]) |x| try expect(@reduce(.And, x == sig.both(0)));
    }
}
test "sound comes in from the first frame of PUNCH to its last one" {
    for (sizes) |size| for ([_]bool{ false, true }) |loops| {
        var b: Booth = undefined;
        try b.init(8);
        defer b.deinit();
        const part = Engine.Loop{ .from = bar + 100, .to = 2 * bar - 70 };
        b.engine.punch.store(@bitCast(part), .release);
        if (loops) b.engine.loop.store(@bitCast(part), .release);
        const take = try b.lend(8 * whole);
        defer take.release();
        try b.go(3 * whole, size);
        const long = (bar - 170) * per;
        // Otherwise the sound begins with the bar.
        const first: u32 = if (loops) 0 else 100 * per;
        if (loops) {
            try parts(take, &.{ .{ first, bar + 100, 2 * bar - 70 }, .{ first + long, bar + 100, 2 * bar - 70 }, .{ first + 2 * long, bar + 100, null } });
            try expect(!take.live.over.load(.acquire));
        } else {
            try parts(take, &.{.{ first, bar + 100, 2 * bar - 70 }});
            try expect(take.live.over.load(.acquire));
            try equal(first + long, take.live.heard.load(.acquire));
            // Behind it nothing begins again.
            try expect(b.tape.trail.load(.acquire) == null);
        }
        const n = take.live.heard.load(.acquire);
        try same(b.noise.frames[whole + 100 * per ..][0 .. n - first], take.frames[first..n]);
        for (take.frames[0..first]) |x| try expect(@reduce(.And, x == sig.both(0)));
    };
}
test "what lies there is silent while something is recorded over it, and goes on after that" {
    var outs: [2]Booth = undefined;
    for (&outs, 0..) |*b, i| {
        try b.init(8);
        errdefer b.deinit();
        const s = try rigs.noise(3 * whole, 9);
        defer s.release();
        // Two clips, and the second one begins while it records.
        const x = try Audio.make(.{ .id = 5, .comp = .one(.{ .sound = s, .tempo = 12000 }), .steps = 48, .warp = .beats });
        x.clip.comp.hold();
        defer Audio.drop(x);
        try rigs.lay(Audio, b.module, &.{ .{ x, 0, 6000, 0, 5 }, .{ x, 6000, 4 * bar, 500, 6 } });
        try b.go(whole + 1000, 512);
        if (i == 0) {
            const take = try b.lend(6 * whole);
            defer take.release();
            try b.go(whole, 512);
            try equal(0, b.tape.current.load(.acquire));
            take.live.enough.store(true, .release);
            try b.go(whole, 512);
            try expect(b.tape.reclaim());
        } else try b.go(2 * whole, 512);
        try equal(6, b.tape.current.load(.acquire));
    }
    defer for (&outs) |*b| b.deinit();
    const a = outs[0].out.items;
    const c = outs[1].out.items;
    const from = whole + 1000;
    const to = 2 * whole + 1000;
    try same(c[0..from], a[0..from]);
    // Meanwhile whoever plays hears themselves. It takes a moment to come in.
    for ([_][]const Pair{ outs[0].noise.frames[from..to], c[to..] }, [_][]const Pair{ a[from..to], a[to..] }) |want, x| {
        for (want[9600..], x[9600..]) |y, z| try expect(@reduce(.Max, @abs(y - z)) < 0.00002);
    }
}
test "a recording is over where the grid takes the track, whatever that does with it" {
    for ([_]usize{ 0, 700 }) |behind| for (sizes) |size| for ([_]bool{ false, true }) |records| {
        var b: Booth = undefined;
        try b.init(8);
        defer b.deinit();
        b.tape.behind.store(@intCast(behind), .monotonic);
        const take = try b.lend(6 * whole);
        defer take.release();
        try b.go(30_000, size);
        // A clip of the grid begins with the next bar, and one that is recorded there does too.
        const own = try Sound.blank(alloc, "own", 48000, 4 * whole);
        defer own.release();
        own.ready(0, 4 * whole);
        b.tape.give(&.{ .id = 2, .comp = .one(.{ .sound = own }), .record = records, .warp = .beats });
        try b.go(2 * whole, size);
        try expect(take.live.over.load(.acquire) and b.tape.reclaim());
        try parts(take, &.{.{ 0, 0, bar }});
        try equal(whole, take.live.heard.load(.acquire));
        try same(b.noise.frames[behind..whole], take.frames[0 .. whole - behind]);
        const n = 30_000 + whole - behind;
        try equal(if (records) n else 0, own.live.heard.load(.acquire));
        if (records) try same(b.noise.frames[whole + behind ..][0 .. n - behind], own.frames[0 .. n - behind]);
        // The timeline gets it back, and nobody asks for more of that.
        b.tape.give(&Tape.along);
        try b.go(whole, size);
        try equal(whole, take.live.heard.load(.acquire));
        try equal(1, take.live.rounds.load(.acquire));
        for (&b.tape.reels) |*k| try expect(k.sound == null);
        if (records) try equal(n + behind, own.live.heard.load(.acquire));
    };
}
test "what is recorded in the grid is over where the timeline begins to record" {
    for ([_]usize{ 0, 700 }) |behind| for (sizes) |size| {
        var b: Booth = undefined;
        try b.init(8);
        defer b.deinit();
        b.tape.behind.store(@intCast(behind), .monotonic);
        const own = try Sound.blank(alloc, "own", 48000, 4 * whole);
        defer own.release();
        own.ready(0, 4 * whole);
        b.tape.give(&.{ .id = 2, .comp = .one(.{ .sound = own }), .record = true, .warp = .beats });
        try b.go(whole + 30_000, size);
        try expect(!own.live.over.load(.acquire));
        b.tape.give(&Tape.along);
        const take = try b.lend(6 * whole);
        defer take.release();
        try b.go(whole, size);
        try expect(own.live.over.load(.acquire));
        try equal(whole + 30_000, own.live.heard.load(.acquire));
        try equal(32, own.live.steps.load(.acquire));
        try near((whole + 30_000) / per, @as(f64, @bitCast(own.live.ticks.load(.monotonic))), 0.001);
        // Both have the same bar, but not the same part of it.
        try parts(take, &.{.{ 30_000, bar + 1200, null }});
        const n = 30_000 + whole - behind;
        try equal(n, take.live.heard.load(.acquire));
        try same(b.noise.frames[behind..][0 .. whole + 30_000], own.frames[0 .. whole + 30_000]);
        for (take.frames[0 .. 30_000 - behind]) |x| try expect(@reduce(.And, x == sig.both(0)));
        try same(b.noise.frames[whole + 30_000 ..][0..whole], take.frames[30_000 - behind ..][0..whole]);
        take.live.enough.store(true, .release);
        try b.go(5000, size);
        try expect(b.tape.reclaim());
        for (&b.tape.reels) |*k| try expect(k.sound == null);
    };
}
test "a recording ends before its room does, and before its parts are too many" {
    var b: Booth = undefined;
    try b.init(8);
    defer b.deinit();
    b.tape.behind.store(700, .monotonic);
    const take = try b.lend(50_000);
    defer take.release();
    try b.go(whole, 512);
    try expect(take.live.over.load(.acquire) and b.tape.reclaim());
    const n = take.live.heard.load(.acquire);
    try expect(n > 49_000 and n < 50_000);
    try near(@as(f64, @floatFromInt(n)) / per, @as(f64, @bitCast(take.live.ends[0].load(.monotonic))), 0.001);
    try same(b.noise.frames[700..][0..n], take.frames[0..n]);
    // The shortest loop there can be goes round sixty-four times.
    b.engine.loop.store(@bitCast(Engine.Loop{ .from = bar, .to = bar + 120 }), .release);
    b.engine.playing.store(false, .release);
    try b.rest(1000, 512);
    b.engine.start.store(bar, .release);
    const many = try b.lend(4 * whole);
    defer many.release();
    try b.go(3 * whole, 512);
    try expect(many.live.over.load(.acquire));
    try equal(64, many.live.rounds.load(.acquire));
    try equal(64 * 120 * per, many.live.heard.load(.acquire));
    try near(bar + 120, @as(f64, @bitCast(many.live.ends[63].load(.monotonic))), 0.001);
}
test "whoever changes their mind before it begins has recorded nothing" {
    var b: Booth = undefined;
    try b.init(8);
    defer b.deinit();
    const take = try b.lend(whole);
    defer take.release();
    // The song stands still.
    b.engine.playing.store(false, .release);
    try b.rest(1000, 512);
    try expect(!take.live.over.load(.acquire));
    take.live.enough.store(true, .release);
    try b.rest(1000, 512);
    try expect(take.live.over.load(.acquire) and b.tape.reclaim());
    try equal(0, take.live.heard.load(.acquire));
    try equal(0, take.live.rounds.load(.acquire));
}
