//! Goes with the clock of another device. That clock ticks 24 times in a beat,
//! and no tick arrives exactly when it should. So a line is laid through many of
//! them, and the song glides along it. Only the audio thread is here.
const std = @import("std");
const Follower = @This();
/// Ticks of the song from one tick of the clock to the next.
pub const step = 40;
/// Ticks of the clock in one unit of a song position, which is a sixteenth.
pub const unit = 6;
pub const Pulse = struct { time: u64, what: enum { tick, start, go_on, halt, place } = .tick, place: u14 = 0 };
/// Where our song is at some moment, and how many of its ticks a unit of time takes.
pub const Here = struct { time: f64, position: f64, speed: f64 };

/// The best straight line through the last ticks. Older ones fade away.
const Line = struct {
    /// When the last tick should have come, and the time from one to the next.
    at: f64 = 0,
    long: f64 = 0,
    n: f64 = 0,
    /// Tells how far the tick was off.
    fn add(l: *Line, time: f64, most: f64) f64 {
        l.n = @min(l.n + 1, most);
        const n = l.n;
        if (n == 1) {
            l.at = time;
            return 0;
        }
        const off = time - l.at - l.long;
        l.at += l.long + off * 2 * (2 * n - 1) / (n * (n + 1));
        l.long += off * 6 / (n * (n + 1));
        return off;
    }
};
/// How many ticks the two lines remember: one is exact, the other is quick to
/// see that the tempo has changed.
const many = 48;
const few = 8;

/// The units of time in a second.
second: f64 = 1,
slow: Line = .{},
quick: Line = .{},
/// How unpunctual the ticks are.
spread: f64 = 0,
/// For how many ticks the two lines have disagreed.
strange: u32 = 0,
/// When the last tick came, and the ones before it.
last: f64 = 0,
/// A tick that came as late as if some before it were missing. Whether they are, only the
/// next one tells: if it comes in time after this one, they are. If it comes at once, this
/// one was only held up.
doubtful: ?struct { time: f64, steps: f64 } = null,
recent: [4]f64 = @splat(0),
/// Which tick of the song it was.
beat: i64 = 0,
/// The leader plays.
rolling: bool = false,
/// The tick of the song that the leader begins with, until we have begun as
/// well, and whether that tick has still to come before anything is known.
begin: ?i64 = null,
unknown: bool = false,
/// The first tick after that has yet to come.
first: bool = false,
/// Where the leader will go on: where it has stopped, unless it told another
/// place.
told: ?i64 = null,
/// What the rest of the rack is told, without the trembling.
calm: f64 = 0,

/// The first ticks are compared with this tempo.
pub fn init(second: f64, song: f64) Follower {
    return .{ .second = second, .slow = .{ .long = 60 * second / (24 * song) }, .spread = second * 0.0005, .calm = song };
}
/// The clock has ticked not long ago.
pub fn alive(f: *const Follower, now: f64) bool {
    return f.slow.n > 1 and now - (if (f.doubtful) |d| d.time else f.last) < f.pause();
}
fn pause(f: *const Follower) f64 {
    return @max(4 * f.slow.long, 0.2 * f.second);
}
/// Beats in a minute.
pub fn tempo(f: *const Follower) f64 {
    return 60 * f.second / (24 * f.slow.long);
}
/// The tick of our song that belongs to this moment.
pub fn at(f: *const Follower, time: f64) f64 {
    return step * (fl(f.beat) + (time - f.slow.at) / f.slow.long);
}
/// The next tick is the first of the song, although the leader does not play.
pub fn join(f: *Follower, time: f64) void {
    f.beat = -@as(i64, @intFromFloat(@max(0, @ceil((time - f.slow.at) / f.slow.long - 1e-6))));
    f.begin = 0;
    f.unknown = false;
    f.first = false;
}
/// True if the leader has just stopped or begun, so that the song has to do the
/// same.
pub fn take(f: *Follower, p: Pulse, here: ?Here) bool {
    const time = fl(p.time);
    switch (p.what) {
        .tick => {
            f.tick(time, here);
            return false;
        },
        .place => {
            f.told = @as(i64, p.place) * unit;
            if (f.rolling) f.cue(f.told.?, time);
            return false;
        },
        .start => f.cue(0, time),
        // It plays already, and has not moved.
        .go_on => if (f.told != null or !f.rolling) f.cue(f.told orelse 0, time) else return false,
        .halt => {
            f.leave();
            if (f.rolling) f.told = f.beat + 1;
            f.begin = null;
            f.unknown = false;
            f.first = false;
            f.rolling = false;
            return true;
        },
    }
    f.rolling = true;
    f.told = null;
    return true;
}
/// The next tick will be this one of the song. If the clock runs, its time is
/// known already.
fn cue(f: *Follower, beat: i64, time: f64) void {
    f.leave();
    f.begin = beat;
    f.first = true;
    f.unknown = !f.alive(time);
    f.beat = beat - 1;
}
/// The song is somewhere else now, or stands. Nothing will tell any more about the last
/// tick, so it was one.
fn leave(f: *Follower) void {
    if (f.doubtful == null) return;
    f.doubtful = null;
    f.beat += 1;
    f.slow.at += f.slow.long;
    f.quick.at += f.quick.long;
}
fn tick(f: *Follower, time: f64, here: ?Here) void {
    const long = f.slow.long;
    if (f.doubtful) |d| {
        f.doubtful = null;
        if (@abs(time - d.time - long) < 0.3 * long) {
            // Some were lost. The song has gone on meanwhile, as it should.
            const more = (d.steps - 1) * long;
            f.slow.at += more;
            f.quick.at += more;
            f.last += more;
            for (&f.recent) |*r| r.* += more;
            f.beat += @intFromFloat(d.steps - 1);
        }
        f.count(d.time, here);
    } else if (f.quick.n > 3 and !f.first and f.slow.n > 0) {
        const gap = time - f.last;
        const steps = @round(gap / long);
        if (steps >= 2 and gap <= f.pause() and @abs(gap - steps * long) < 0.3 * long) {
            f.doubtful = .{ .time = time, .steps = steps };
            return;
        }
    }
    f.count(time, here);
}
fn count(f: *Follower, time: f64, here: ?Here) void {
    const gap = time - f.last;
    const new = f.slow.n == 0;
    const lost = new or gap > f.pause();
    if (lost) {
        f.slow.n = 0;
        f.quick = .{};
        f.strange = 0;
    }
    f.last = time;
    f.recent = f.recent[1..].* ++ .{time};
    const off = f.quick.add(time, few);
    if (f.quick.n > 3) f.spread += (@abs(off) - f.spread) / 10;
    _ = f.slow.add(time, many);
    // The tempo is most likely the one from before.
    if (f.slow.n == 1) f.slow.n = few;
    if (!lost or f.first) f.beat += 1 else if (here) |h| {
        // Nobody knows how many ticks were missed. The nearest one it is.
        f.beat = @intFromFloat(@round((h.position + (time - h.time) * h.speed) / step));
    } else f.beat += if (new) 1 else @intFromFloat(@max(1, @round(gap / f.slow.long)));
    const doubt = 2.5 * @max(f.spread, 0.0002 * f.second);
    if (f.first) {
        // Some leaders wind up their clock anew when they begin.
        if (@abs(time - f.slow.at) > doubt) {
            f.slow.at = time;
            f.slow.n = @min(f.slow.n, few);
            f.quick = .{ .at = time, .n = 1 };
        }
        f.first = false;
        f.unknown = false;
    }
    if (f.quick.n > 3 and @abs(f.slow.at - f.quick.at) > doubt) f.strange += 1 else f.strange = 0;
    if (f.strange > 2) {
        // The last four already have the new tempo.
        const t = f.recent;
        const long = (3 * (t[3] - t[0]) + t[2] - t[1]) / 10;
        f.slow = .{ .at = (t[0] + t[1] + t[2] + t[3]) / 4 + 1.5 * long, .long = long, .n = t.len };
        f.quick = f.slow;
        f.strange = 0;
    }
    // Between 20 and 400 beats in a minute, whatever comes in.
    f.slow.long = std.math.clamp(f.slow.long, 60 * f.second / (24 * 400), 60 * f.second / (24 * 20));
    const now = f.tempo();
    f.calm = if (@abs(now - f.calm) > 0.005 * f.calm) now else f.calm + (now - f.calm) / 24;
}
/// How much faster the song has to go, if it is so many of its ticks behind. It
/// swims along with small errors, and hurries only after large ones.
pub fn hurry(f: *const Follower, ticks: f64) f64 {
    const behind = ticks / step * f.slow.long / f.second;
    const large = behind - std.math.clamp(behind, -0.0015, 0.0015);
    return 1 + std.math.clamp(behind / 0.4 + large / 0.08, -0.15, 0.15);
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}

const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;
/// A clock that is late by chance, between nothing and `late` seconds.
const Leader = struct {
    f: Follower = .init(1e9, 120),
    random: std.Random.DefaultPrng = .init(5),
    late: f64 = 0,
    now: f64 = 100,
    fn ticks(l: *Leader, n: usize, bpm: f64) void {
        for (0..n) |_| {
            l.now += 60 / (24 * bpm);
            _ = l.f.take(.{ .time = @intFromFloat((l.now + l.late * l.random.random().float(f64)) * 1e9) }, null);
        }
    }
    fn say(l: *Leader, p: Pulse) bool {
        var x = p;
        x.time = @intFromFloat(l.now * 1e9);
        return l.f.take(x, null);
    }
    /// Beats of the song, a while after the last tick.
    fn beats(l: *const Leader, after: f64) f64 {
        return l.f.at((l.now + after) * 1e9) / 960;
    }
};
test "a clock that trembles by two milliseconds still gives an even tempo" {
    var l = Leader{ .late = 0.002 };
    l.ticks(200, 133);
    for (0..200) |_| {
        l.ticks(1, 133);
        try near(133, l.f.tempo(), 0.6);
        try near(133, l.f.calm, 0.2);
        // On average a tick is a millisecond late.
        try near(0.001, (l.now * 1e9 - l.f.slow.at) / -1e9, 0.0012);
    }
}
test "a new tempo is known after a few ticks" {
    for ([_][2]f64{ .{ 120, 174 }, .{ 174, 60 }, .{ 120, 121 }, .{ 90, 87 } }) |t| for ([_]f64{ 0, 0.001 }) |late| {
        var l = Leader{ .late = late };
        const loose: f64 = if (late > 0) 1 else 0;
        l.ticks(150, t[0]);
        try near(t[0], l.f.tempo(), 0.001 + 0.4 * loose);
        l.ticks(12, t[1]);
        try near(t[1], l.f.tempo(), 0.8 + 0.06 * t[1] * loose);
        l.ticks(60, t[1]);
        try near(t[1], l.f.tempo(), 0.02 + 0.4 * loose);
        try near(late / 2, (l.f.slow.at - l.now * 1e9) / 1e9, 0.0008);
    };
}
test "a slow change of the tempo is followed without a lag that anybody hears" {
    var l = Leader{ .late = 0.0005 };
    l.ticks(100, 120);
    for (0..480) |i| {
        l.ticks(1, 120 + fl(i) / 48);
        try expect(@abs(l.f.slow.at - l.now * 1e9) < 0.002 * 1e9);
    }
}
test "the song begins with the tick after the start, goes on where it was told, and stops" {
    var l = Leader{};
    l.ticks(50, 120);
    const tick_time = 60.0 / 24.0 / 120.0;
    try expect(l.say(.{ .time = 0, .what = .start }));
    try std.testing.expectEqual(0, l.f.begin.?);
    // The next tick is foreseen.
    try expect(!l.f.unknown);
    try near(0, l.beats(tick_time), 1e-3);
    l.ticks(24, 120);
    try near(23.0 / 24.0, l.beats(0), 1e-3);
    // Again while it plays, which nobody has to do anything for.
    try expect(!l.say(.{ .time = 0, .what = .go_on }));
    try expect(l.say(.{ .time = 0, .what = .halt }));
    try expect(!l.f.rolling);
    l.ticks(5, 120);
    // It goes on where it was.
    try expect(l.say(.{ .time = 0, .what = .go_on }));
    l.ticks(1, 120);
    try near(1, l.beats(0), 1e-3);
    _ = l.say(.{ .time = 0, .what = .halt });
    l.ticks(5, 120);
    try expect(!l.say(.{ .time = 0, .what = .place, .place = 32 }));
    try expect(l.say(.{ .time = 0, .what = .go_on }));
    try std.testing.expectEqual(32 * unit, l.f.begin.?);
    l.ticks(1, 120);
    try near(8, l.beats(0), 1e-3);
    // Moved while it plays.
    try expect(!l.say(.{ .time = 0, .what = .place, .place = 4 }));
    l.ticks(1, 120);
    try near(1, l.beats(0), 1e-3);
}
test "a clock that only ticks while the leader plays begins with the start as well" {
    var l = Leader{};
    try expect(l.say(.{ .time = 0, .what = .start }));
    try expect(l.f.unknown);
    l.ticks(1, 150);
    // With the tempo of the project for now.
    try expect(!l.f.unknown and l.f.alive(l.now * 1e9));
    try near(120, l.f.tempo(), 0.001);
    try near(0, l.beats(0), 1e-6);
    l.ticks(8, 150);
    try near(150, l.f.tempo(), 1);
    try near(8.0 / 24.0, l.beats(0), 0.01);
    _ = l.say(.{ .time = 0, .what = .halt });
    l.now += 3;
    try expect(!l.f.alive(l.now * 1e9));
    _ = l.say(.{ .time = 0, .what = .start });
    try expect(l.f.unknown);
    l.ticks(1, 150);
    try near(150, l.f.tempo(), 1);
    try near(0, l.beats(0), 1e-6);
}
test "after ticks were lost, the song goes on with the nearest one" {
    var l = Leader{};
    _ = l.say(.{ .time = 0, .what = .start });
    l.ticks(100, 120);
    const before = l.now;
    l.now += 1.003;
    // Our song went on by itself.
    const h = Here{ .time = before * 1e9, .position = 99 * step, .speed = 1920.0 / 1e9 };
    _ = l.f.take(.{ .time = @intFromFloat(l.now * 1e9) }, h);
    try std.testing.expectEqual(99 + 48, l.f.beat);
    // Without one, by the time that has passed.
    l.now += 1;
    _ = l.say(.{ .time = 0 });
    try std.testing.expectEqual(99 + 96, l.f.beat);
}
test "a leader that winds up its clock at the start is followed at once" {
    var l = Leader{};
    l.ticks(100, 120);
    // The next one would have been due in 21 milliseconds.
    l.now += 0.006;
    _ = l.say(.{ .time = 0, .what = .start });
    l.now += 0.001;
    _ = l.say(.{ .time = 0 });
    try near(0, l.beats(0), 1e-6);
    l.ticks(3, 120);
    try near(3.0 / 24.0, l.beats(0), 0.01);
}
test "ticks that never arrive leave neither the place nor the tempo wrong" {
    for ([_]usize{ 1, 2 }) |lost| for ([_]f64{ 0, 0.001 }) |late| for ([_]f64{ 74, 120, 171 }) |bpm| {
        // Later they would be a whole clock that was gone.
        if (lost == 2 and bpm < 100) continue;
        var l = Leader{ .late = late };
        _ = l.say(.{ .time = 0, .what = .start });
        l.ticks(200, bpm);
        const gone = fl(lost) * 60 / (24 * bpm);
        l.now += gone;
        for (0..60) |i| {
            l.ticks(1, bpm);
            errdefer std.debug.print("{d} lost at {d}, tick {d}: {d:.2} bpm, {d:.4} beats\n", .{ lost, bpm, i, l.f.tempo(), l.beats(0) });
            try near(bpm, l.f.tempo(), 0.02 + 900 * late);
            try near(fl(200 + lost + i) / 24.0, l.beats(0), 0.002 + late * bpm / 60);
        }
        try std.testing.expectEqual(@as(i64, @intCast(259 + lost)), l.f.beat);
    };
}
test "a tick that comes late, with those behind it at its heels, is counted once" {
    for ([_]f64{ 0.012, 0.0208, 0.04, 0.07 }) |by| {
        var l = Leader{};
        _ = l.say(.{ .time = 0, .what = .start });
        l.ticks(100, 120);
        const long = 60.0 / 24.0 / 120.0;
        const from = l.now;
        for (1..11) |i| {
            const due = from + fl(i) * long;
            // Nothing gets past the late one.
            const comes = @max(due, from + long + by);
            _ = l.f.take(.{ .time = @intFromFloat(comes * 1e9) }, null);
        }
        l.now = from + 10 * long;
        l.ticks(20, 120);
        try std.testing.expectEqual(129, l.f.beat);
        try near(120, l.f.tempo(), 1);
        try near(129.0 / 24.0, l.beats(0), 0.004);
    }
}
test "a leader that stops or begins right after a gap is where it says" {
    const long = 60.0 / 24.0 / 120.0;
    var l = Leader{};
    _ = l.say(.{ .time = 0, .what = .start });
    l.ticks(100, 120);
    l.now += long;
    l.ticks(1, 120);
    _ = l.say(.{ .time = 0, .what = .halt });
    // One tick came, however late it was.
    try std.testing.expectEqual(101, l.f.told.?);
    l.ticks(5, 120);
    _ = l.say(.{ .time = 0, .what = .start });
    l.ticks(1, 120);
    try near(0, l.beats(0), 1e-3);
    l.ticks(24, 120);
    try near(1, l.beats(0), 1e-3);
}
