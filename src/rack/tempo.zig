//! Musical time in ticks. A point can change tempo at its tick or reach it
//! gradually, with BPM linear in beat position from the preceding point.
const std = @import("std");
const Wide = @import("wide").Value;
const Tempo = @This();

/// From this tick on the song goes at this tempo, in beats per minute.
pub const Step = struct { at: i64, bpm: f32, ramp: bool = false };
pub const most = 512;
/// Ticks in a second, for each beat per minute.
pub const unit = 960.0 / 60.0;
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;

/// The grid can request a BPM for the next downbeat. Keep both values in
/// one atomic word so a manual tempo edit always takes priority, even when
/// the audio thread was about to apply the old request.
pub const Clock = struct {
    pub const State = packed struct(u64) { current: f32 = 138, queued: f32 = 0 };
    const Order = std.builtin.AtomicOrder;
    state: Wide(State) = .init(.{}),

    pub fn load(c: *const Clock, comptime order: Order) f32 {
        return c.state.load(order).current;
    }
    pub fn store(c: *Clock, bpm: f32, comptime order: Order) void {
        c.state.store(.{ .current = bpm }, order);
    }
    pub fn swap(c: *Clock, bpm: f32, comptime order: Order) f32 {
        return c.state.swap(.{ .current = bpm }, order).current;
    }
    /// Main thread. A previous launch may be reaching the bar right now.
    pub fn queue(c: *Clock, bpm: f32) void {
        var old = c.state.load(.acquire);
        while (c.state.cmpxchgStrong(old, .{ .current = old.current, .queued = bpm }, .acq_rel, .acquire)) |changed| old = changed;
    }
    pub fn cancel(c: *Clock) void {
        const old = c.state.load(.acquire);
        if (old.queued != 0) _ = c.state.cmpxchgStrong(old, .{ .current = old.current }, .acq_rel, .acquire);
    }
    /// Audio thread. Never retry a superseded request.
    pub fn apply(c: *Clock, old: State) bool {
        return c.state.cmpxchgStrong(old, .{ .current = old.queued }, .acq_rel, .acquire) == null;
    }
};

/// A point on one segment. The derivative is BPM per tick. Integrating
/// d(ticks)/dt = unit * bpm gives a logarithm, with an exponential inverse.
/// log1p and expm1 keep tiny moves along a long, shallow ramp accurate.
pub const Span = struct {
    bpm: f64,
    slope: f64 = 0,

    pub fn seconds(s: Span, distance: f64) f64 {
        if (s.slope == 0) return distance / (s.bpm * unit);
        return std.math.log1p(distance * s.slope / s.bpm) / (unit * s.slope);
    }
    pub fn ticks(s: Span, duration: f64) f64 {
        if (s.slope == 0) return duration * s.bpm * unit;
        return std.math.expm1(duration * unit * s.slope) * s.bpm / s.slope;
    }
};

/// The initial tempo and all subsequent points in timeline order.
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
    fn segment(c: Course, n: usize, place: f64) Span {
        const bpm = c.of(n);
        if (n == c.steps.len or !c.steps[n].ramp) return .{ .bpm = bpm };
        const start = if (n == 0) 0 else fl(c.steps[n - 1].at);
        const length = fl(c.steps[n].at) - start;
        if (length <= 0) return .{ .bpm = bpm };
        const slope = (c.of(n + 1) - bpm) / length;
        return .{ .bpm = bpm + @max(0, place - start) * slope, .slope = slope };
    }
    pub fn span(c: Course, place: f64) Span {
        if (place < 0) return .{ .bpm = c.base };
        return c.segment(c.count(place), place);
    }
    pub fn at(c: Course, place: f64) f64 {
        return c.span(place).bpm;
    }
    /// A recording across a sloped segment has no single original BPM.
    pub fn ramps(c: Course, from: f64, to: f64) bool {
        if (to <= @max(0, from)) return false;
        var n = c.count(from);
        while (n < c.steps.len) : (n += 1) {
            if (c.steps[n].ramp and c.of(n) != c.of(n + 1)) return true;
            if (fl(c.steps[n].at) >= to) break;
        }
        return false;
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
        if (to <= 0) return (to - from) / (c.base * unit);
        var here = @max(0, from);
        var sum = (here - from) / (c.base * unit);
        var n = c.count(here);
        while (n < c.steps.len and fl(c.steps[n].at) < to) : (n += 1) {
            sum += c.segment(n, here).seconds(fl(c.steps[n].at) - here);
            here = fl(c.steps[n].at);
        }
        return sum + c.segment(n, here).seconds(to - here);
    }
    /// The place so many seconds later, or earlier for a negative duration.
    pub fn later(c: Course, from: f64, long: f64) f64 {
        if (long == 0) return from;
        var left = long;
        var here = from;
        var n = c.count(from);
        if (long < 0) {
            while (here > 0) {
                const start = if (n == 0) 0 else fl(c.steps[n - 1].at);
                const s = c.segment(n, here);
                const prev = s.seconds(start - here);
                if (left >= prev) return here + s.ticks(left);
                left -= prev;
                here = start;
                if (n == 0) break;
                n -= 1;
            }
            return here + left * c.base * unit;
        }
        if (here < 0) {
            const lead_in = -here / (c.base * unit);
            if (left <= lead_in) return here + left * c.base * unit;
            left -= lead_in;
            here = 0;
        }
        while (n < c.steps.len) : (n += 1) {
            const s = c.segment(n, here);
            const next = s.seconds(fl(c.steps[n].at) - here);
            if (next > left) return here + s.ticks(left);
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
    pub const Timeline = struct {
        shift: i64 = 0,
        leap: bool = false,
        cycle_from: u32 = 0,
        cycle_to: u32 = 0,
        meter: u3 = 0,
    };
    pub const Spot = struct {
        timeline: Timeline = .{},
        frame: u64 = 0,
        position: f64 = 0,
        increment: f64 = 0,
        tempo: f64 = 0,
        slope: f64 = 0,

        fn shifted(s: Spot, frames: f64) Spot {
            var r = s;
            if (frames != 0) r.timeline.leap = false;
            if (s.slope == 0 or frames <= 0) {
                r.position += frames * s.increment;
            } else {
                const growth = std.math.expm1(frames * s.increment / s.tempo * s.slope);
                r.position += s.tempo * growth / s.slope;
                r.tempo *= 1 + growth;
                r.increment *= 1 + growth;
            }
            return r;
        }
    };
    /// One entry per continuous segment, even during a long ramp. The newest one is the
    /// last that was written, and there is none from before the song has jumped.
    spots: [room]Spot = @splat(.{}),
    count: usize = 0,
    last: usize = 0,
    /// The first frame of this block.
    now: u64 = 0,

    /// A block begins.
    pub fn note(p: *Past, jump: bool, position: f64, increment: f64, tempo: f64) void {
        p.record(jump, position, increment, .{ .bpm = tempo });
    }
    pub fn record(p: *Past, jump: bool, position: f64, increment: f64, span: Span) void {
        p.stamp(jump, position, increment, span, .{});
    }
    pub fn stamp(p: *Past, jump: bool, position: f64, increment: f64, span: Span, timeline: Timeline) void {
        if (jump) p.count = 0;
        if (p.count > 0) {
            const s = &p.spots[p.last];
            if (!timeline.leap and s.timeline.shift == timeline.shift and s.timeline.cycle_from == timeline.cycle_from and s.timeline.cycle_to == timeline.cycle_to and s.timeline.meter == timeline.meter and s.slope == span.slope) {
                const next = s.shifted(fl(p.now - s.frame));
                if (@abs(next.position - position) < epsilon and @abs(next.tempo - span.bpm) < 1e-9 and @abs(next.increment - increment) < 1e-12) return;
            }
        }
        p.last = (p.last + 1) % room;
        p.count = @min(room, p.count + 1);
        p.spots[p.last] = .{ .timeline = timeline, .frame = p.now, .position = position, .increment = increment, .tempo = span.bpm, .slope = span.slope };
    }
    /// For every previous boundary, find its next arrival in the sorted
    /// set of input latencies. Split the whole graph before that sample.
    pub fn limit(p: *const Past, waits: []const u32, frames: usize) usize {
        if (waits.len == 0) return frames;
        var end = frames;
        var j = p.last;
        for (0..p.count) |_| {
            const age = p.now - p.spots[j].frame;
            if (age >= waits[waits.len - 1]) break;
            var lo: usize = 0;
            var hi = waits.len;
            while (lo < hi) {
                const mid = (lo + hi) / 2;
                if (waits[mid] <= age) lo = mid + 1 else hi = mid;
            }
            end = @min(end, @as(usize, @intCast(waits[lo] - age)));
            if (end == 1) break;
            j = (j + room - 1) % room;
        }
        return end;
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
        const s = p.spots[i];
        return s.shifted(fl(p.now - s.frame) - frames);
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

test "tempo ramps are linear in beats and their durations invert across steps and zero" {
    const c = Course{ .base = 120, .steps = &.{
        .{ .at = 3840, .bpm = 60, .ramp = true },
        .{ .at = 4800, .bpm = 190.37 },
        .{ .at = 4801, .bpm = 40, .ramp = true },
        .{ .at = 4900, .bpm = 240, .ramp = true },
        .{ .at = 5000, .bpm = 240, .ramp = true },
        .{ .at = 38_400_000, .bpm = 239.99, .ramp = true },
    } };
    try testing.expectEqual(120, c.at(-200));
    try testing.expectEqual(90, c.at(1920));
    try testing.expectEqual(60, c.at(4500));
    try testing.expectEqual(190.37, c.at(4800));
    try testing.expectApproxEqAbs(4 * @log(@as(f64, 2)), c.seconds(0, 3840), 1e-12);
    try testing.expectApproxEqAbs(0.5 + 4 * @log(@as(f64, 2)), c.seconds(-960, 3840), 1e-12);
    const ticks = [_]f64{ -1200, -0.1, 0, 0.3, 960, 3840, 4000, 4800, 4800.6, 4801, 4900, 4950, 9000, 37400000.125, 38400000, 42000000 };
    for (ticks) |a| for (ticks) |b| {
        const d = c.seconds(a, b);
        try testing.expectApproxEqAbs(b, c.later(a, d), 1e-6);
        try testing.expectApproxEqAbs(d, -c.seconds(b, a), 1e-10);
    };
}
