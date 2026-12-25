//! Tidemark: how loud it is for an ear and not for a converter, after ITU-R BS.1770 and
//! EBU R 128: over 0.4 seconds, over 3, and over all of a song without its pauses. The
//! sound itself goes through as it is. An export measures with the same meter.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;
const Tidemark = @This();
const Atomic = std.atomic.Value;

/// Less than anything that is said.
pub const nothing = -100;

/// Measures whatever is given to it, one frame after the other.
pub const Meter = struct {
    const Wide = @Vector(2, f64);
    const Filter = struct {
        b: [3]f64,
        a: [2]f64,
        one: Wide = @splat(0),
        two: Wide = @splat(0),
        fn next(f: *Filter, x: Wide) Wide {
            const y = x * w(f.b[0]) + f.one;
            f.one = x * w(f.b[1]) - y * w(f.a[0]) + f.two;
            f.two = x * w(f.b[2]) - y * w(f.a[1]);
            return y;
        }
    };
    /// A step of the histogram, and how many there are above the quietest that counts.
    const step = 0.1;
    const least = -70;
    const steps = 900;
    const Bin = struct { count: u32 = 0, sum: f64 = 0 };

    /// What a head does to a sound, and what an ear does not hear so well.
    head: Filter,
    low: Filter,
    /// Frames in a tenth of a second.
    tenth: usize,
    at: usize = 0,
    sum: f64 = 0,
    past: [30]f64 = @splat(0),
    /// Tenths that are over.
    count: usize = 0,
    blocks: [steps]Bin = @splat(.{}),
    /// Every three seconds, again for each tenth of one.
    spans: [steps]Bin = @splat(.{}),
    peaks: d.Peaks = .{},
    peak: f32 = 0,

    fn w(v: f64) Wide {
        return @splat(v);
    }
    pub fn init(rate: f32) Meter {
        const head = blk: {
            const k = @tan(std.math.pi * 1681.974450955533 / @as(f64, rate));
            const q = 0.7071752369554196;
            const high = std.math.pow(f64, 10, 3.999843853973347 / 20.0);
            const band = std.math.pow(f64, high, 0.4996667741545416);
            const a = 1 + k / q + k * k;
            break :blk Filter{ .b = .{ (high + band * k / q + k * k) / a, 2 * (k * k - high) / a, (high - band * k / q + k * k) / a }, .a = .{ 2 * (k * k - 1) / a, (1 - k / q + k * k) / a } };
        };
        const k = @tan(std.math.pi * 38.13547087602444 / @as(f64, rate));
        const q = 0.5003270373238773;
        const a = 1 + k / q + k * k;
        return .{ .head = head, .low = .{ .b = .{ 1, -2, 1 }, .a = .{ 2 * (k * k - 1) / a, (1 - k / q + k * k) / a } }, .tenth = @max(1, @as(usize, @intFromFloat(@round(rate / 10)))) };
    }
    /// True once for each tenth of a second.
    pub fn next(m: *Meter, x: Pair) bool {
        const top = d.loudest(m.peaks.next(x));
        if (top > m.peak) m.peak = top;
        const y = m.low.next(m.head.next(@floatCast(x)));
        m.sum += @reduce(.Add, y * y);
        m.at += 1;
        if (m.at < m.tenth) return false;
        m.past[m.count % m.past.len] = m.sum / @as(f64, @floatFromInt(m.tenth));
        m.count += 1;
        m.at = 0;
        m.sum = 0;
        if (m.count >= 4) put(&m.blocks, m.mean(4));
        if (m.count >= m.past.len) put(&m.spans, m.mean(m.past.len));
        return true;
    }
    /// The last frames of a sound, whose peaks are not known before some more have come.
    pub fn end(m: *Meter) void {
        for (0..d.Peaks.delay) |_| m.peak = @max(m.peak, d.loudest(m.peaks.next(both(0))));
    }
    /// The power of the last tenths, up to 30.
    fn mean(m: *const Meter, tenths: usize) f64 {
        var sum: f64 = 0;
        for (0..tenths) |i| sum += m.past[(m.count + 2 * m.past.len - 1 - i) % m.past.len];
        return sum / @as(f64, @floatFromInt(tenths));
    }
    fn put(all: *[steps]Bin, power: f64) void {
        const v = loudnessOf(power);
        if (!(v > least)) return;
        const b = &all[@min(steps - 1, @as(usize, @intFromFloat((v - least) / step)))];
        b.count += 1;
        b.sum += power;
    }
    fn loudnessOf(power: f64) f32 {
        return @floatCast(if (power > 1e-10) @max(nothing, -0.691 + 10 * @log10(power)) else nothing);
    }
    pub fn momentary(m: *const Meter) f32 {
        return if (m.count < 4) nothing else loudnessOf(m.mean(4));
    }
    pub fn short(m: *const Meter) f32 {
        return if (m.count < m.past.len) nothing else loudnessOf(m.mean(m.past.len));
    }
    fn above(all: *const [steps]Bin, from: usize) Bin {
        var b = Bin{};
        for (all[from..]) |x| {
            b.count += x.count;
            b.sum += x.sum;
        }
        return b;
    }
    /// The first step that is no more than `less` below the mean of all.
    fn gate(all: *const [steps]Bin, less: f32) ?usize {
        const b = above(all, 0);
        if (b.count == 0) return null;
        const from = loudnessOf(b.sum / @as(f64, @floatFromInt(b.count))) - less;
        return @intFromFloat(std.math.clamp(@round((from - least) / step), 0, steps - 1));
    }
    /// All of it, without what is quieter by 10 than the rest.
    pub fn integrated(m: *const Meter) f32 {
        const b = above(&m.blocks, gate(&m.blocks, 10) orelse return nothing);
        return if (b.count == 0) nothing else loudnessOf(b.sum / @as(f64, @floatFromInt(b.count)));
    }
    /// How far apart its quiet and its loud parts are.
    pub fn range(m: *const Meter) f32 {
        const from = gate(&m.spans, 20) orelse return 0;
        const many = above(&m.spans, from).count;
        if (many == 0) return 0;
        const n: f32 = @floatFromInt(many - 1);
        return placeOf(m.spans[from..], @round(n * 0.95)) - placeOf(m.spans[from..], @round(n * 0.10));
    }
    fn placeOf(all: []const Bin, which: f32) f32 {
        var seen: f32 = 0;
        for (all, 0..) |b, i| {
            seen += @floatFromInt(b.count);
            if (seen > which) return @as(f32, @floatFromInt(i)) * step;
        }
        return 0;
    }
};

/// What the window shows.
pub const Said = enum { integrated, short, momentary, range, peak, width };
/// So many tenths of a second are drawn.
pub const drawn = 128;

meter: Meter,
rate: f32,
runs: bool = true,
played: bool = false,
/// How alike the two sides are.
alike: @Vector(3, f32) = @splat(0),
/// Set by a click: it begins again.
again: Atomic(bool) = .init(false),
said: [std.enums.values(Said).len]Atomic(u32) = @splat(.init(@bitCast(@as(f32, nothing)))),
curve: [drawn]Atomic(u32) = @splat(.init(@bitCast(@as(f32, nothing)))),
/// Tenths of a second that are in the curve.
turns: Atomic(u32) = .init(0),

pub const info = d.Info{ .name = "Tidemark", .what = "Loudness meter", .words = "lufs lkfs r128 true peak meter level mastering correlation", .params = &.{
    d.range("TARGET", -36, -6, -14),
    d.choice("MEASURE", &.{ "Since Play", "On and on" }, 0),
} };
pub fn init(_: std.mem.Allocator, rate: f32) !Tidemark {
    return .{ .meter = .init(rate), .rate = rate };
}
pub fn begin(s: *Tidemark, p: Reader(info.params), c: *const Clock) void {
    const with = p.pick("MEASURE") == 0;
    if (s.again.swap(false, .acquire) or with and c.playing and !s.played) {
        s.meter = .init(s.rate);
        for (&s.said) |*x| x.store(@bitCast(@as(f32, nothing)), .monotonic);
    }
    s.played = c.playing;
    s.runs = !with or c.playing;
}
pub fn tick(s: *Tidemark, x: Pair, _: Pair, _: f32) Pair {
    if (!s.runs) return x;
    const near = 1 / (0.3 * s.rate);
    s.alike += (@Vector(3, f32){ x[0] * x[1], x[0] * x[0], x[1] * x[1] } - s.alike) * @as(@Vector(3, f32), @splat(near));
    if (s.meter.next(x)) s.say();
    return x;
}
fn say(s: *Tidemark) void {
    const m = &s.meter;
    const under = @sqrt(s.alike[1] * s.alike[2]);
    const now = m.momentary();
    for (&s.said, [_]f32{ m.integrated(), m.short(), now, m.range(), d.decibels(m.peak), if (under > 1e-9) s.alike[0] / under else 0 }) |*to, v| to.store(@bitCast(v), .monotonic);
    const n = s.turns.load(.monotonic);
    s.curve[n % drawn].store(@bitCast(now), .monotonic);
    s.turns.store(n +% 1, .release);
}
pub fn get(s: *const Tidemark, what: Said) f32 {
    return @bitCast(s.said[@backingInt(what)].load(.monotonic));
}

const testing = std.testing;
/// A tone in both sides, for so many tenths of a second.
fn play(m: *Meter, rate: f32, hz: f64, db: f32, tenths: usize) void {
    for (0..tenths * m.tenth) |i| _ = m.next(both(d.linear(db) * @as(f32, @floatCast(@sin(std.math.tau * hz * @as(f64, @floatFromInt(i)) / rate)))));
}
test "a tone is as loud as the standard says, at any rate" {
    // The first cases of EBU Tech 3341: 1 kHz in both sides.
    for ([_]f32{ 44100, 48000, 88200, 96000 }) |rate| {
        for ([_]f32{ -23, -33 }) |db| {
            var m = Meter.init(rate);
            play(&m, rate, 1000, db, 200);
            for ([_]f32{ m.integrated(), m.short(), m.momentary() }) |v| try testing.expectApproxEqAbs(db, v, 0.05);
            try testing.expect(m.range() < 0.11);
        }
        // Quiet parts do not count.
        var m = Meter.init(rate);
        for ([_]f32{ -36, -23, -36 }, [_]usize{ 100, 600, 100 }) |db, n| play(&m, rate, 1000, db, n);
        try testing.expectApproxEqAbs(-23, m.integrated(), 0.1);
        var three = Meter.init(rate);
        for ([_]f32{ -72, -36, -23, -36, -72 }, [_]usize{ 100, 100, 600, 100, 100 }) |db, n| play(&three, rate, 1000, db, n);
        try testing.expectApproxEqAbs(-23, three.integrated(), 0.1);
    }
}
test "the range goes from the quiet parts to the loud ones" {
    // The first two cases of EBU Tech 3342.
    for ([_]f32{ -20, -20 }, [_]f32{ -30, -15 }, [_]f32{ 10, 5 }) |a, b, apart| {
        var m = Meter.init(48000);
        play(&m, 48000, 1000, a, 200);
        play(&m, 48000, 1000, b, 200);
        try testing.expectApproxEqAbs(apart, m.range(), 0.3);
    }
}
test "a peak between two frames is found" {
    // A quarter of the rate, and an eighth of a turn beside the peaks: every frame has
    // 0.707 of what the wave reaches.
    var m = Meter.init(48000);
    var most: f32 = 0;
    for (0..4800) |i| {
        const x: f32 = @floatCast(0.5 * @sin(std.math.tau * (@as(f64, @floatFromInt(i % 4)) / 4 + 0.125)));
        // It comes and goes slowly.
        const y = x * @min(1, @as(f32, @floatFromInt(@min(i, 4799 - i))) / 1000);
        most = @max(most, @abs(y));
        _ = m.next(both(y));
    }
    m.end();
    try testing.expectApproxEqAbs(0.3536, most, 0.001);
    try testing.expectApproxEqAbs(0.5, m.peak, 0.01);
    // Silence has none, and no loudness either.
    var quiet = Meter.init(48000);
    for (0..48000) |_| _ = quiet.next(both(0));
    try testing.expect(quiet.peak == 0 and quiet.integrated() == nothing and quiet.momentary() == nothing and quiet.range() == 0);
}
