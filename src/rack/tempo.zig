//! How fast the song goes at each place of the timeline: at one tempo from the
//! beginning on, and from some places on at another one. Whoever needs to know how
//! many seconds lie between two places asks here.
const std = @import("std");
const Tempo = @This();

/// From this tick on the song goes at this tempo, in beats per minute.
pub const Step = struct { at: i64, bpm: f32 };
pub const most = 512;
/// Ticks in a second, for each beat per minute.
pub const unit = 960.0 / 60.0;
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;

/// The tempo until the first step, and the steps in the order of their places.
pub const Course = struct {
    base: f64,
    steps: []const Step = &.{},

    /// How many steps are not later than a place.
    pub fn count(c: Course, place: f64) usize {
        var lo: usize = 0;
        var hi = c.steps.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (fl(c.steps[mid].at) <= place + epsilon) lo = mid + 1 else hi = mid;
        }
        return lo;
    }
    fn of(c: Course, n: usize) f64 {
        return if (n == 0) c.base else clean(c.steps[n - 1].bpm);
    }
    pub fn at(c: Course, place: f64) f64 {
        return c.of(c.count(place));
    }
    /// Where the tempo changes next.
    pub fn after(c: Course, place: f64) ?i64 {
        const n = c.count(place);
        return if (n < c.steps.len) c.steps[n].at else null;
    }
    /// Where the tempo began that the song has at a place.
    pub fn before(c: Course, place: f64) ?i64 {
        const n = c.count(place);
        return if (n > 0) c.steps[n - 1].at else null;
    }
    /// From one place to another. Below zero if that one is earlier.
    pub fn seconds(c: Course, from: f64, to: f64) f64 {
        if (to < from) return -c.seconds(to, from);
        var sum: f64 = 0;
        var here = from;
        var n = c.count(from);
        while (n < c.steps.len and fl(c.steps[n].at) < to) : (n += 1) {
            sum += (fl(c.steps[n].at) - here) / (c.of(n) * unit);
            here = fl(c.steps[n].at);
        }
        return sum + (to - here) / (c.of(n) * unit);
    }
    /// The place so many seconds later.
    pub fn later(c: Course, from: f64, long: f64) f64 {
        var left = long;
        var here = from;
        var n = c.count(from);
        while (n < c.steps.len) : (n += 1) {
            const next = (fl(c.steps[n].at) - here) / (c.of(n) * unit);
            if (next > left) break;
            left -= next;
            here = fl(c.steps[n].at);
        }
        return here + left * c.of(n) * unit;
    }
};
/// All of it is in hundredths of a beat per minute, however it is kept.
pub fn clean(bpm: f32) f64 {
    return @round(@as(f64, bpm) * 100) / 100;
}

/// The steps for playback. Nobody changes them.
pub const Map = struct {
    alloc: std.mem.Allocator,
    steps: []Step,
    /// The one that went back before this.
    next: ?*Map = null,

    pub fn create(alloc: std.mem.Allocator, steps: []const Step) !*Map {
        const m = try alloc.create(Map);
        errdefer alloc.destroy(m);
        m.* = .{ .alloc = alloc, .steps = try alloc.dupe(Step, steps) };
        return m;
    }
    pub fn destroy(m: *Map) void {
        m.alloc.free(m.steps);
        m.alloc.destroy(m);
    }
};

/// Where the song was with each frame of the last while, for what is heard later than
/// the rest and still has to keep time with it. Only the audio thread is here.
pub const Past = struct {
    const room = 512;
    pub const Spot = struct { frame: u64 = 0, position: f64 = 0, increment: f64 = 0, tempo: f64 = 0 };
    /// The song goes evenly from each of them to the next one. The newest one is the
    /// last that was written, and there is none from before the song has jumped.
    spots: [room]Spot = @splat(.{}),
    count: usize = 0,
    last: usize = 0,
    /// The first frame of this block.
    now: u64 = 0,

    /// A block begins.
    pub fn note(p: *Past, jump: bool, position: f64, increment: f64, tempo: f64) void {
        if (jump) p.count = 0;
        if (p.count > 0) {
            const s = &p.spots[p.last];
            if (s.increment == increment and s.tempo == tempo and @abs(s.position + fl(p.now - s.frame) * increment - position) < epsilon) return;
        }
        p.last = (p.last + 1) % room;
        p.count = @min(room, p.count + 1);
        p.spots[p.last] = .{ .frame = p.now, .position = position, .increment = increment, .tempo = tempo };
    }
    pub fn pass(p: *Past, frames: usize) void {
        p.now += frames;
    }
    /// So many frames before this block, or earlier than it knows of.
    pub fn ago(p: *const Past, frames: f64) Spot {
        var i = p.last;
        for (1..p.count) |_| {
            if (fl(p.now - p.spots[i].frame) >= frames) break;
            i = (i + room - 1) % room;
        }
        var s = p.spots[i];
        s.position += (fl(p.now - s.frame) - frames) * s.increment;
        return s;
    }
};
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}

const testing = std.testing;
test "seconds and places fit together, whatever the tempo does in between" {
    const steps = [_]Step{ .{ .at = 960, .bpm = 60 }, .{ .at = 1920, .bpm = 240 }, .{ .at = 9600, .bpm = 90.5 } };
    const c = Course{ .base = 120, .steps = &steps };
    for ([_]f64{ 0, 959.9, 960, 1919, 1920, 9600, 99999 }, [_]f64{ 120, 120, 60, 60, 240, 90.5, 90.5 }) |place, bpm| try testing.expectEqual(bpm, c.at(place));
    try testing.expectEqual(960, c.after(0).?);
    try testing.expectEqual(1920, c.after(960).?);
    try testing.expectEqual(null, c.after(9600));
    try testing.expectEqual(null, c.before(959));
    try testing.expectEqual(960, c.before(1919).?);
    // Half a second, one second, and an eighth.
    try testing.expectApproxEqAbs(1.625, c.seconds(0, 2400), 1e-9);
    try testing.expectApproxEqAbs(-1.625, c.seconds(2400, 0), 1e-9);
    try testing.expectApproxEqAbs(-0.5, c.seconds(0, -960), 1e-9);
    var random = std.Random.DefaultPrng.init(4);
    const r = random.random();
    for (0..500) |_| {
        const a = r.float(f64) * 12000;
        const b = r.float(f64) * 12000;
        const m = r.float(f64) * 12000;
        try testing.expectApproxEqAbs(c.seconds(a, b), c.seconds(a, m) + c.seconds(m, b), 1e-9);
        const long = c.seconds(@min(a, b), @max(a, b));
        try testing.expectApproxEqAbs(@max(a, b), c.later(@min(a, b), long), 1e-6);
    }
    // Without any step it is the same everywhere.
    try testing.expectEqual(2, (Course{ .base = 120 }).seconds(960, 960 * 5));
}
test "what is heard later still knows where the song was" {
    var p = Past{};
    var all: [6000]f64 = undefined;
    var random = std.Random.DefaultPrng.init(8);
    const r = random.random();
    var here: f64 = 100;
    var n: usize = 0;
    var step: f64 = 0.04;
    while (n + 64 <= all.len) {
        const frames = 1 + r.uintLessThan(usize, 64);
        if (r.uintLessThan(u32, 5) == 0) step = 0.01 + r.float(f64) * 0.08;
        p.note(n == 0, here, step, step);
        for (all[n..][0..frames], 0..) |*x, i| x.* = here + fl(i) * step;
        for (0..3) |_| {
            const back = r.uintAtMost(usize, n);
            try testing.expectApproxEqAbs(all[n - back], p.ago(fl(back)).position, 1e-6);
        }
        p.pass(frames);
        here += fl(frames) * step;
        n += frames;
    }
    // Before the song has begun it goes on in the same way.
    p.note(true, 0, 0.5, 1);
    try testing.expectEqual(-50, p.ago(100).position);
}
