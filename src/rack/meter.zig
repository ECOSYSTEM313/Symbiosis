//! Timeline signatures at fixed song ticks. Each change starts a new measure.
//! Earlier edits can shorten the last bar before a change, never move the music.
const std = @import("std");
const write = @import("theory").write;
const Map = @This();
pub const choices = write.meters;
pub const most = 128;
pub const Point = struct { at: i64, meter: u3 };
pub const Bar = struct {
    start: i64,
    end: i64,
    number: i64, // Zero-based. Negative numbers are count-in bars.
    meter: u3,
    pub fn unit(b: Bar) i64 {
        return @divExact(3840, @as(i64, choices[b.meter].unit));
    }
    pub fn beat(b: Bar, tick: i64) i64 {
        return @divFloor(tick - b.start, b.unit());
    }
};
points: [most]Point = @splat(.{ .at = 0, .meter = 0 }),
numbers: [most]i64 = @splat(0),
len: usize = 0,

pub fn items(m: *const Map) []const Point {
    return m.points[0..m.len];
}
pub fn same(m: *const Map, other: *const Map) bool {
    if (m.len != other.len) return false;
    for (m.items(), other.items()) |a, b| if (a.at != b.at or a.meter != b.meter) return false;
    return true;
}
fn count(m: *const Map, tick: i64) usize {
    var lo: usize = 0;
    var hi = m.len;
    while (lo < hi) {
        const k = (lo + hi) / 2;
        if (m.points[k].at <= tick) lo = k + 1 else hi = k;
    }
    return lo;
}
pub fn at(m: *const Map, tick: i64) Bar {
    const n = m.count(@max(0, tick));
    const point = if (n > 0) m.points[n - 1] else Point{ .at = 0, .meter = 0 };
    const long: i64 = choices[point.meter].bar();
    const extra = @divFloor(tick - point.at, long);
    const start = point.at + extra * long;
    return .{ .start = start, .end = if (n < m.len) @min(start + long, m.points[n].at) else start + long, .number = extra + if (n > 0) m.numbers[n - 1] else 0, .meter = point.meter };
}
/// The pair of lines around a tick. At coarse zoom, strides count bars
/// from the latest change. Fine divisions restart at every bar.
pub fn grid(m: *const Map, tick: i64, step: i64) [2]i64 {
    const b = m.at(tick);
    if (step < 3840) {
        const line = tick - @mod(tick - b.start, step);
        return .{ line, @min(line + step, b.end) };
    }
    const n = m.count(tick);
    const base = if (n > 0) m.points[n - 1].at else 0;
    const stride = @divFloor(step, 3840) * choices[b.meter].bar();
    const line = tick - @mod(tick - base, stride);
    return .{ line, if (n < m.len) @min(m.points[n].at, line + stride) else line + stride };
}
/// When a launched clip takes over: at once, at the next note value or bar, or
/// every so many bars. `song` means as the song says.
pub const Timing = enum(u8) {
    song,
    off,
    sixteenth,
    eighth,
    quarter,
    half,
    bar,
    two,
    four,
    eight,

    pub fn words(t: Timing) []const u8 {
        return switch (t) {
            .song => "SONG",
            .off => "OFF",
            .sixteenth => "1/16",
            .eighth => "1/8",
            .quarter => "1/4",
            .half => "1/2",
            .bar => "1 BAR",
            .two => "2 BARS",
            .four => "4 BARS",
            .eight => "8 BARS",
        };
    }
};
/// The first tick from this one on at which such a launch happens. Note values
/// count from the start of their bar, and several bars from the start of the song.
pub fn launchAt(m: *const Map, tick: i64, timing: Timing) i64 {
    const quarter = 960;
    const note: i64 = switch (timing) {
        .off => return tick,
        .sixteenth => quarter / 4,
        .eighth => quarter / 2,
        .quarter => quarter,
        .half => 2 * quarter,
        .song, .bar, .two, .four, .eight => {
            const every: i64 = switch (timing) {
                .two => 2,
                .four => 4,
                .eight => 8,
                else => 1,
            };
            var start = m.ceil(tick);
            for (1..@intCast(every)) |_| {
                if (@mod(m.at(start).number, every) == 0) break;
                start = m.at(start).end;
            }
            return start;
        },
    };
    const b = m.at(tick);
    const past = tick - b.start;
    return @min(b.start + @divFloor(past + note - 1, note) * note, b.end);
}
pub fn ceil(m: *const Map, tick: i64) i64 {
    const b = m.at(tick);
    return if (b.start == tick) tick else b.end;
}
/// Duration of a bar-count export, retaining an off-beat start when possible.
/// Jump directly to the destination section even for a long render.
pub fn span(m: *const Map, from: i64, bars: u32) i64 {
    if (bars == 0) return 0;
    const b = m.at(from);
    const target = b.number + bars;
    var n = m.len;
    while (n > 0 and m.numbers[n - 1] > target) n -= 1;
    const p = if (n == 0) Point{ .at = 0, .meter = 0 } else m.points[n - 1];
    const count_before = if (n == 0) 0 else m.numbers[n - 1];
    const start = p.at + (target - count_before) * choices[p.meter].bar();
    return @min(start + (from - b.start), m.at(start).end) - from;
}
pub fn earlier(m: *const Map, tick: i64, bars: usize) i64 {
    var start = m.at(tick).start;
    for (0..bars) |_| start = m.at(start - 1).start;
    return start;
}
pub fn has(m: *const Map, tick: i64) bool {
    const n = m.count(tick);
    return n > 0 and m.points[n - 1].at == tick;
}
fn recount(m: *Map) void {
    var last: i64 = 0;
    var number: i64 = 0;
    var long: i64 = 3840;
    for (m.items(), 0..) |p, i| {
        number += @divFloor(p.at - last + long - 1, long);
        m.numbers[i] = number;
        last = p.at;
        long = choices[p.meter].bar();
    }
}
pub fn set(m: *Map, tick: i64, id: u3) !void {
    if (tick < 0 or tick > 38_400_000 or @mod(tick, 240) != 0) return error.InvalidMeter;
    const n = m.count(tick);
    if (n > 0 and m.points[n - 1].at == tick) {
        m.points[n - 1].meter = id;
    } else {
        if (m.len == most) return error.TooManyMeters;
        std.mem.copyBackwards(Point, m.points[n + 1 .. m.len + 1], m.points[n..m.len]);
        m.points[n] = .{ .at = tick, .meter = id };
        m.len += 1;
    }
    m.recount();
}
pub fn remove(m: *Map, tick: i64) void {
    const n = m.count(tick);
    if (n == 0 or m.points[n - 1].at != tick) return;
    std.mem.copyForwards(Point, m.points[n - 1 .. m.len - 1], m.points[n..m.len]);
    m.len -= 1;
    m.recount();
}
test "mixed meter keeps time changes anchored, handles pickups and limits the map" {
    const equal = std.testing.expectEqual;
    var m = Map{};
    try equal(3840, m.at(0).end);
    try m.set(3840, 5);
    try m.set(0, 1);
    try equal(2880, m.at(3839).start);
    try equal(3840, m.at(3839).end);
    try equal(2, m.at(3840).number);
    try equal(7200, m.at(3840).end);
    try equal(480, m.at(3840).unit());
    try equal(-2880, m.earlier(3840, 3));
    m.remove(0);
    try equal(1, m.at(3840).number);
    try std.testing.expectError(error.InvalidMeter, m.set(73, 0));
    for (1..most + 1) |i| try m.set(@intCast(i * 240), 1);
    try std.testing.expectError(error.TooManyMeters, m.set(999 * 240, 2));
    try m.set(240, 2);
    try equal(2, m.at(240).meter);
}

test "a launch waits for its note value or its bars" {
    const m = Map{};
    const t = std.testing;
    try t.expectEqual(100, launchAt(&m, 100, .off));
    try t.expectEqual(240, launchAt(&m, 100, .sixteenth));
    try t.expectEqual(960, launchAt(&m, 960, .quarter));
    try t.expectEqual(3840, launchAt(&m, 100, .bar));
    try t.expectEqual(2 * 3840, launchAt(&m, 100, .two));
    try t.expectEqual(4 * 3840, launchAt(&m, 3 * 3840 + 1, .four));
    try t.expectEqual(0, launchAt(&m, 0, .eight));
    // Before the beginning, too.
    try t.expectEqual(-960, launchAt(&m, -1000, .quarter));
}
