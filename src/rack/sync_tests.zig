//! The song goes with the clock of another device, and others go with ours. Time
//! is made up here: a buffer is asked for, and it is heard a while later.
const std = @import("std");
const sig = @import("signal.zig");
const Engine = @import("engine.zig");
const Follower = @import("sync.zig");
const Tempo = @import("tempo.zig");
const Session = @import("../app/session.zig");
const Track = @import("track.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

/// As many units in a second as Apple's processors count.
const second = 24e6;
const rate = 48000;

/// An engine and the computer around it.
const Player = struct {
    e: *Engine,
    /// Seconds from the moment when a buffer is asked for until it is heard.
    late: f64 = 0.012,
    now: f64 = 50,
    size: usize = 256,
    /// Where the song was at the end of the last buffer, and when.
    begun: usize = 0,
    fn run(p: *Player) void {
        var buf: [1024]sig.Pair = undefined;
        p.e.time = .{ .now = units(p.now), .heard = units(p.now + p.late), .frame = second / rate };
        const before = p.e.position;
        const ran = p.e.running;
        p.e.render(buf[0..p.size]);
        if (p.e.running and (!ran or p.e.position < before)) p.begun += 1;
        p.now += @as(f64, @floatFromInt(p.size)) / rate;
    }
    /// What is heard at the end of the last buffer, in beats, and when that is.
    fn heard(p: *const Player) struct { f64, f64 } {
        return .{ p.e.position / 960, p.now + p.late };
    }
};
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
fn units(t: f64) u64 {
    return @intFromFloat(@round(t * second));
}
/// Another device with a clock of its own.
const Leader = struct {
    bpm: f64 = 120,
    /// When the next tick is due, and which one of its song that is.
    next: f64 = 50.004,
    number: i64 = 0,
    playing: bool = false,
    /// Ticks also while it stands still.
    always: bool = true,
    /// By how much its messages can be late.
    loose: f64 = 0,
    random: std.Random.DefaultPrng = .init(77),
    /// The start is told so long before the first tick.
    early: f64 = 0.001,
    fn long(l: *const Leader) f64 {
        return 60 / (24 * l.bpm);
    }
    fn say(l: *Leader, p: *Player, at: f64, pulse: Follower.Pulse) void {
        var x = pulse;
        x.time = units(at + l.loose * l.random.random().float(f64));
        _ = p.e.pulses.push(x);
    }
    /// Sends what the device says until now, and lets the engine work.
    fn run(l: *Leader, p: *Player, seconds: f64) void {
        const until = p.now + seconds;
        while (p.now < until) {
            while (l.next <= p.now) {
                if (l.playing or l.always) l.say(p, l.next, .{ .time = 0 });
                if (l.playing) l.number += 1;
                l.next += l.long();
            }
            p.run();
        }
    }
    /// Runs until the time has come to tell the start of the next tick.
    fn start(l: *Leader, p: *Player, what: Follower.Pulse) void {
        const size = p.size;
        p.size = 16;
        while (p.now > l.next - l.early) l.run(p, 0.0001);
        while (p.now < l.next - l.early) l.run(p, 0.0001);
        p.size = size;
        l.say(p, l.next - l.early, what);
        l.playing = true;
        l.number = if (what.what == .start) 0 else l.number;
    }
    /// Where its song is, in beats.
    fn beats(l: *const Leader, time: f64) f64 {
        return (@as(f64, @floatFromInt(l.number)) + (time - l.next) / l.long()) / 24;
    }
    /// How many seconds we are behind it.
    fn behind(l: *const Leader, p: *const Player) f64 {
        const ours, const when = p.heard();
        return (l.beats(when) - ours) * 60 / l.bpm;
    }
};
fn engine() Engine {
    var e = Engine{ .alloc = std.testing.allocator, .rate = rate };
    e.follow.store(true, .release);
    return e;
}

test "the song starts with the leader, and is heard with it from then on" {
    for ([_]f64{ 0, 0.0015 }) |loose| for ([_]f64{ 0.004, 0.012, 0.045 }) |late| for ([_]f64{ 74, 128, 171 }) |bpm| {
        var e = engine();
        defer e.deinit();
        var p = Player{ .e = &e, .late = late };
        var l = Leader{ .bpm = bpm, .loose = loose };
        l.run(&p, 2);
        try near(bpm, e.speed(), 0.5);
        try expect(!e.running);
        l.start(&p, .{ .time = 0, .what = .start });
        l.run(&p, 0.05);
        // The start came too late to be on time, but nothing is left out.
        try expect(e.running and e.playing.load(.monotonic));
        try equal(1, p.begun);
        l.run(&p, 1);
        try equal(1, p.begun);
        try expect(@abs(l.behind(&p) - loose / 2) < 0.0015 + loose);
        l.run(&p, 1);
        for (0..200) |_| {
            l.run(&p, 0.02);
            try expect(@abs(l.behind(&p) - loose / 2) < 0.0004 + loose / 2);
        }
        l.say(&p, p.now, .{ .time = 0, .what = .halt });
        l.playing = false;
        l.run(&p, 0.01);
        try expect(!e.running and !e.playing.load(.monotonic) and e.where() == null);
    };
}
test "a leader that says early when it starts is met on the frame" {
    var e = engine();
    defer e.deinit();
    var p = Player{ .e = &e, .late = 0.005 };
    var l = Leader{ .early = 0.015, .bpm = 120 };
    l.run(&p, 3);
    l.start(&p, .{ .time = 0, .what = .start });
    const due = l.next;
    p.size = 1;
    while (!e.running) l.run(&p, 0.00001);
    // The frame that has just been played was the first.
    try near(due, p.now - 1.0 / 48000.0 + p.late, 1.1 / 48000.0);
    try near(1920.0 / 48000.0, e.position, 0.01);
}
test "the song goes on where the leader does, and moves when it moves" {
    var e = engine();
    defer e.deinit();
    // A local ramp and the jump to a new tempo must not change the external clock.
    try e.chart(&.{ .{ .at = 7680, .bpm = 180, .ramp = true }, .{ .at = 30_720, .bpm = 65 } });
    e.ticking.store(true, .release);
    var p = Player{ .e = &e };
    var l = Leader{ .bpm = 100 };
    l.run(&p, 1);
    l.start(&p, .{ .time = 0, .what = .start });
    l.run(&p, 4);
    l.say(&p, p.now, .{ .time = 0, .what = .halt });
    l.playing = false;
    const stopped = l.beats(l.next);
    l.run(&p, 1);
    try expect(!e.running);
    l.start(&p, .{ .time = 0, .what = .go_on });
    l.run(&p, 0.04);
    try expect(e.running);
    try expect(e.position / 960 > stopped - 0.001 and e.position / 960 < stopped + 0.1);
    l.run(&p, 1);
    try near(0, l.behind(&p), 0.001);
    // To the ninth bar, while it plays.
    while (e.outbox.pop()) |_| {}
    l.say(&p, p.now, .{ .time = 0, .what = .place, .place = 8 * 16 });
    l.number = 8 * 96;
    l.run(&p, 0.8);
    try expect(e.position / 960 > 32 and e.position / 960 < 34);
    try near(0, l.behind(&p), 0.0012);
    // Time code at the seek uses the measured tempo. Subsequent ticks track
    // actual elapsed time, even as the follower corrects its phase.
    var first: ?Engine.Sent = null;
    var ticks: usize = 0;
    while (e.outbox.pop()) |m| {
        if (m.seconds) |at| {
            if (first == null) first = m;
            try near(32 * 60 / l.bpm + fl(m.time - first.?.time) / second, at, 0.001);
            ticks += 1;
        }
    }
    try expect(ticks > 25);
}
test "a new tempo pulls the song along without a jump" {
    var e = engine();
    defer e.deinit();
    var p = Player{ .e = &e };
    var l = Leader{ .bpm = 120 };
    l.start(&p, .{ .time = 0, .what = .start });
    l.run(&p, 3);
    for ([_]f64{ 126, 90, 140, 139 }) |bpm| {
        l.bpm = bpm;
        l.run(&p, 2.5);
        try near(bpm, e.speed(), 0.05);
        try near(0, l.behind(&p), 0.0008);
    }
    try equal(1, p.begun);
}
test "Play here waits for the next tick, or joins a leader that plays already" {
    var e = engine();
    defer e.deinit();
    var p = Player{ .e = &e };
    var l = Leader{ .bpm = 120 };
    l.run(&p, 1);
    e.playing.store(true, .release);
    l.run(&p, 0.05);
    try equal(1, p.begun);
    l.run(&p, 2);
    // The leader stands still, so only the ticks count.
    const off = l.behind(&p) / l.long();
    try near(0, off - @round(off), 0.03);
    try expect(e.position / 960 > 3.5 and e.position / 960 < 4.2);
    // Now it begins, and so does the song, once more.
    l.start(&p, .{ .time = 0, .what = .start });
    l.run(&p, 1);
    try near(0, l.behind(&p), 0.001);
    e.playing.store(false, .release);
    l.run(&p, 1);
    try expect(!e.running);
    e.playing.store(true, .release);
    l.run(&p, 0.05);
    try near(0, l.behind(&p), 0.001);
    try expect(e.position / 960 > 3.9);
}
test "a silent clock stops nothing, and finds the song again" {
    var e = engine();
    defer e.deinit();
    var p = Player{ .e = &e };
    // The song plays before there is any clock at all.
    e.tempo.store(117, .monotonic);
    e.playing.store(true, .release);
    for (0..200) |_| p.run();
    try near(200.0 * 256 / 48000.0 * 117 / 60.0, e.position / 960, 1e-6);
    const w: f32 = @bitCast(e.measured.load(.monotonic));
    try equal(-117, w);
    var l = Leader{ .bpm = 117, .next = p.now + 0.013 };
    l.run(&p, 1);
    try equal(1, p.begun);
    try expect(@as(f32, @bitCast(e.measured.load(.monotonic))) > 0);
    // Somebody pulls the plug for a while.
    const before = p.now;
    while (p.now < before + 2) p.run();
    try expect(e.running and @as(f32, @bitCast(e.measured.load(.monotonic))) < 0);
    while (l.next < p.now) l.next += l.long();
    l.run(&p, 1);
    try equal(1, p.begun);
    const off = l.behind(&p) / l.long();
    try near(0, off - @round(off), 0.03);
    // Its own way again.
    e.follow.store(false, .release);
    e.tempo.store(60, .monotonic);
    const at = e.position;
    p.run();
    try near(256.0 / 48000.0 * 960, e.position - at, 1e-6);
    try equal(0, e.measured.load(.monotonic));
}

/// What went out, in order of time.
const Post = struct {
    all: [4096]Engine.Sent = undefined,
    n: usize = 0,
    fn fetch(x: *Post, e: *Engine) void {
        while (e.outbox.pop()) |m| {
            var i = x.n;
            while (i > 0 and x.all[i - 1].time > m.time) : (i -= 1) x.all[i] = x.all[i - 1];
            x.all[i] = m;
            x.n += 1;
        }
    }
    fn slice(x: *const Post) []const Engine.Sent {
        return x.all[0..x.n];
    }
};
test "our own clock ticks evenly, whether the song plays or not" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = rate };
    defer e.deinit();
    e.tempo.store(97, .monotonic);
    e.ticking.store(true, .release);
    var p = Player{ .e = &e, .size = 480 };
    var post = Post{};
    for (0..400) |i| {
        if (i == 103) e.playing.store(true, .release);
        if (i == 311) e.playing.store(false, .release);
        p.run();
        post.fetch(&e);
    }
    const gap = 60 * second / (24 * 97.0);
    var last: ?f64 = null;
    var ticks: usize = 0;
    var first: ?usize = null;
    var others: [8]u8 = undefined;
    var n: usize = 0;
    for (post.slice(), 0..) |m, i| {
        const t: f64 = @floatFromInt(m.time);
        if (m.message[0] == 0xf8) {
            // The song begins on a whole frame.
            if (last) |x| try near(gap, t - x, second / 48000.0);
            last = t;
            ticks += 1;
            continue;
        }
        others[n] = m.message[0];
        n += 1;
        if (m.message[0] == 0xfa) {
            first = ticks;
            // The next tick is where the song begins, a millisecond later.
            try equal(0xf8, post.slice()[i + 1].message[0]);
            try near(0.001 * second, @as(f64, @floatFromInt(post.slice()[i + 1].time)) - t, 2);
        }
    }
    try std.testing.expectEqualSlices(u8, &.{ 0xfa, 0xfc }, others[0..n]);
    try near(4.0 * 97 / 60.0 * 24, fl(ticks), 1.01);
    try near(1.03 * 97 / 60.0 * 24, fl(first.?), 1.5);
}
test "time code spans exact clock intervals through ramps and loops and restarts at a seek" {
    const course = Tempo.Course{ .base = 120, .steps = &.{
        .{ .at = 620, .bpm = 60 },
        .{ .at = 990, .bpm = 180, .ramp = true },
    } };
    // Neither end lies on a MIDI tick. Each pass is exactly fifteen ticks.
    const loop = Engine.Loop{ .from = 613, .to = 1213 };
    const round = course.seconds(loop.from, loop.to);
    for ([_]usize{ 73, 512 }) |size| {
        var e = Engine{ .alloc = std.testing.allocator, .rate = rate };
        defer e.deinit();
        e.tempo.store(@floatCast(course.base), .monotonic);
        try e.chart(course.steps);
        e.loop.store(@bitCast(loop), .release);
        e.ticking.store(true, .release);
        var p = Player{ .e = &e, .size = size };
        for ([_]i64{ 600, 797 }) |start| {
            e.start.store(start, .release);
            e.playing.store(true, .release);
            var post = Post{};
            for (0..2 * rate / size) |_| {
                p.run();
                post.fetch(&e);
            }
            var tick = @divFloor(start + Follower.step - 1, Follower.step) * Follower.step;
            var previous: ?Engine.Sent = null;
            var passes: usize = 0;
            for (post.slice()) |m| {
                if (m.message[0] != 0xf8 or m.seconds == null) continue;
                if (tick >= loop.to) {
                    passes += 1;
                    tick -= loop.to - loop.from;
                }
                const expected = fl(passes) * round + course.seconds(0, fl(tick));
                try near(expected, m.seconds.?, 1.0 / @as(f64, rate));
                if (previous) |last| {
                    const gap = fl(m.time - last.time) / second;
                    try near(gap, @as(f64, last.long), 1.0 / @as(f64, rate));
                }
                previous = m;
                tick += Follower.step;
            }
            try expect(passes >= 3);
            e.playing.store(false, .release);
            for (0..rate / size / 10) |_| p.run();
            while (e.outbox.pop()) |m| try equal(null, m.seconds);
        }
    }
}
test "whoever joins late is told where the song is" {
    var e = Engine{ .alloc = std.testing.allocator, .rate = rate };
    defer e.deinit();
    e.tempo.store(120, .monotonic);
    var p = Player{ .e = &e, .size = 480 };
    var post = Post{};
    e.playing.store(true, .release);
    for (0..450) |_| p.run();
    try equal(null, e.outbox.pop());
    // Nobody has listened until now.
    e.ticking.store(true, .release);
    for (0..100) |_| p.run();
    // A second device.
    e.recall.store(true, .release);
    for (0..100) |_| p.run();
    e.playing.store(false, .release);
    p.run();
    post.fetch(&e);
    var place: ?i64 = null;
    var going = [2]?i64{ null, null };
    var stops: usize = 0;
    for (post.slice()) |m| {
        const which = @intFromBool(m.late);
        switch (m.message[0]) {
            0xf2 => place = (@as(i64, m.message[2]) << 7 | m.message[1]) * 6,
            0xfb => going[which] = place.?,
            0xf8 => {
                // What the device plays has to be where our song is.
                const at = (@as(f64, @floatFromInt(m.time)) / second - 50 - p.late) * 2 * 24;
                for (&going) |*g| if (g.*) |k| {
                    try near(fl(k), at, 0.01);
                    g.* = k + 1;
                };
            },
            0xfc => stops += 1,
            else => return error.Unexpected,
        }
    }
    try expect(going[0] != null and going[1] != null);
    try equal(1, stops);
}
test "one Symbiosis follows the other" {
    var a = Engine{ .alloc = std.testing.allocator, .rate = rate };
    defer a.deinit();
    a.ticking.store(true, .release);
    a.tempo.store(133, .monotonic);
    var b = engine();
    defer b.deinit();
    var leader = Player{ .e = &a, .late = 0.02, .size = 512 };
    var other = Player{ .e = &b, .late = 0.009, .size = 128 };
    var post = Post{};
    var given: usize = 0;
    for (0..700) |i| {
        if (i == 150) a.playing.store(true, .release);
        if (i == 400) a.tempo.store(140, .monotonic);
        leader.run();
        post.fetch(&a);
        while (other.now + 128.0 / 48000.0 <= leader.now) {
            while (given < post.n and post.all[given].time <= units(other.now)) : (given += 1) {
                const m = post.all[given];
                _ = b.pulses.push(.{ .time = m.time, .what = switch (m.message[0]) {
                    0xf8 => .tick,
                    0xfa => .start,
                    0xfb => .go_on,
                    0xfc => .halt,
                    else => .place,
                } });
            }
            other.run();
        }
        // After a second and a bit.
        if (i < 270 or i >= 400 and i < 520) continue;
        const ours, const when = leader.heard();
        const theirs, const then = other.heard();
        const bpm: f64 = a.tempo.load(.monotonic);
        try near(ours - (when - then) * bpm / 60, theirs, 0.0004 * bpm / 60);
    }
    try equal(1, other.begun);
}
test "the clock goes on while the rack rests, and does not wake it" {
    const s = try Session.create(std.testing.allocator, rate);
    defer s.destroy();
    const e = &s.engine;
    e.ticking.store(true, .release);
    e.follow.store(true, .release);
    var p = Player{ .e = e, .size = 1024 };
    var l = Leader{ .bpm = 150 };
    var post = Post{};
    p.run();
    e.quiet = 100;
    const from = p.now;
    for (0..20) |_| {
        l.run(&p, 0.02);
        post.fetch(e);
        try expect(e.quiet >= 100);
    }
    try near((p.now - from) * 150 / 60.0 * 24, fl(post.n), 1.5);
    for (post.slice()) |m| try equal(0xf8, m.message[0]);
    // The leader starts, and so do the notes.
    l.start(&p, .{ .time = 0, .what = .start });
    l.run(&p, 0.1);
    try expect(e.quiet < 100 and e.running);
    try expect(s.strips.items[0].module.state.track.total > 0 or s.strips.items[0].module.state.track.next > 0);
    try equal(0, s.strips.items[0].module.state.track.began.load(.monotonic));
    // From the top once more, in the middle of a bar.
    l.run(&p, 0.9);
    const t = s.strips.items[0].module.state.track;
    try expect(t.next > 8);
    l.start(&p, .{ .time = 0, .what = .start });
    l.run(&p, 0.1);
    try expect(t.next <= 3 and e.position < 960);
}
