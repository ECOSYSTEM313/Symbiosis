//! How the wheels of a clip move. Each one that does has a curve of its own:
//! corners with straight lines between them. Before the first corner and after
//! the last one it stands still.
const std = @import("std");
const midi = @import("midi");
const Curves = @This();

/// As far as a wheel goes. Only the pitch wheel goes to both sides.
pub const full = 8192;
/// Corners of all the curves together.
pub const most = 4096;
/// After the numbers that `midi.Turn` has comes the pressure of each key.
pub const codes = midi.numbers + 128;

/// Goes back to where it rests as soon as nobody holds it.
pub fn springs(number: u8) bool {
    return switch (number) {
        midi.pedal...midi.pedal + 5, midi.pressure, midi.bend => true,
        else => false,
    };
}
/// A wheel, a pedal or a knob, and the lane that it plays.
pub const Wheel = packed struct(u16) {
    code: u9,
    lane: u2,
    none: u5 = 0,

    pub fn of(lane: u2, number_of: u8, key_of: ?u7) Wheel {
        return .{ .lane = lane, .code = if (key_of) |k| midi.numbers + @as(u9, k) else number_of };
    }
    pub fn number(w: Wheel) u8 {
        return if (w.code < midi.numbers) @intCast(w.code) else midi.pressure;
    }
    pub fn key(w: Wheel) ?u7 {
        return if (w.code < midi.numbers) null else @intCast(w.code - midi.numbers);
    }
    /// It is on or off, or a part of a larger number, with nothing in between.
    pub fn steps(w: Wheel) bool {
        return switch (w.number()) {
            0, 6, 32...69, 80...83, 96...127 => true,
            else => false,
        };
    }
    /// Where it stands before anybody touches it, as far as that is known.
    pub fn rest(w: Wheel) ?f32 {
        return if (springs(w.number()) or w.number() == midi.modulation) 0 else null;
    }
    pub fn turn(w: Wheel, frame: u16, value: f32) midi.Turn {
        return .{ .frame = frame, .lane = w.lane, .number = w.number(), .value = value, .pitch = w.key() };
    }
    pub fn least(w: Wheel) i16 {
        return if (w.number() == midi.bend) -full else 0;
    }
    /// How far a line may pass by what was played: half of what is heard.
    fn near(w: Wheel) f64 {
        return if (w.number() == midi.bend) 16 else 40;
    }
    fn order(w: Wheel) u16 {
        return @bitCast(w);
    }
};
pub const Point = struct {
    /// Ticks from the start of the clip.
    at: u32,
    value: i16,
    wheel: Wheel,
};

/// One curve after the other, each in the order of time.
points: [most]Point = undefined,
count: usize = 0,

pub fn all(c: *const Curves) []const Point {
    return c.points[0..c.count];
}
fn find(c: *const Curves, order: u16) usize {
    var lo: usize = 0;
    var hi = c.count;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (c.points[mid].wheel.order() < order) lo = mid + 1 else hi = mid;
    }
    return lo;
}
pub fn of(c: *const Curves, w: Wheel) []const Point {
    return c.points[c.find(w.order())..c.find(w.order() + 1)];
}
/// The curve that begins here. To go through all of them, start at zero.
pub fn from(c: *const Curves, i: usize) ?[]const Point {
    return if (i < c.count) c.points[i..c.find(c.points[i].wheel.order() + 1)] else null;
}
/// Puts these corners in the place of a wheel's old ones. Without room for them,
/// nothing changes.
pub fn put(c: *Curves, w: Wheel, new: []const Point) bool {
    const a = c.find(w.order());
    const b = c.find(w.order() + 1);
    const rest = c.count - b;
    if (a + new.len + rest > most) return false;
    @memmove(c.points[a + new.len ..][0..rest], c.points[b..][0..rest]);
    for (c.points[a..][0..new.len], new) |*to, p| to.* = .{ .at = p.at, .value = p.value, .wheel = w };
    c.count = a + new.len + rest;
    return true;
}
/// Where a curve stands at a tick.
pub fn at(curve: []const Point, tick: f64) f64 {
    return stand(curve, tick, curve[0].wheel.steps());
}
/// The first corner after a tick.
pub fn later(corners: anytype, tick: f64) usize {
    var lo: usize = 0;
    var hi = corners.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (fl(corners[mid].at) <= tick) lo = mid + 1 else hi = mid;
    }
    return lo;
}
fn stand(corners: anytype, tick: f64, steps: bool) f64 {
    const i = later(corners, tick);
    const a = corners[i -| 1];
    if (i == 0 or i == corners.len or steps) return fl(a.value);
    const b = corners[i];
    return fl(a.value) + fl(b.value - a.value) * (tick - fl(a.at)) / fl(b.at - a.at);
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
fn round(v: f64) i16 {
    return @intFromFloat(@round(v));
}
pub fn valueOf(share: f32) i16 {
    return @intFromFloat(@round(std.math.clamp(share, -1, 1) * full));
}
pub fn shareOf(value: f64) f32 {
    return @floatCast(value / full);
}

/// Room for one curve while it changes.
const Draft = struct {
    list: [most]Point = undefined,
    count: usize = 0,
    /// There were more.
    brimful: bool = false,
    fn push(d: *Draft, tick: i64, value: i16, w: Wheel) void {
        // What only holds its value needs no corner to do so.
        if (w.steps() and d.count > 0 and d.list[d.count - 1].value == value) return;
        if (d.count == most) {
            d.brimful = true;
            return;
        }
        d.list[d.count] = .{ .at = @intCast(tick), .value = value, .wheel = w };
        d.count += 1;
    }
    fn points(d: *const Draft) []const Point {
        return d.list[0..d.count];
    }
};
/// Draws `new` over a part of a curve. What is before and after it stays as it
/// was. `rest` is where the wheel stands while it has no curve, and `long` the
/// end of the clip.
fn over(old: []const Point, rest: i16, w: Wheel, new: []const Point, long: i64, out: *Draft) void {
    const first = new[0];
    const last = new[new.len - 1];
    const steps = w.steps();
    var i: usize = 0;
    while (i < old.len and old[i].at < first.at) : (i += 1) out.push(old[i].at, old[i].value, w);
    if (first.at > 0) {
        // A corner right before it, unless the line comes through there anyway.
        const was = if (old.len > 0) at(old, fl(first.at - 1)) else fl(rest);
        const line = [2]Point{ if (i > 0) old[i - 1] else first, first };
        const without = if (i > 0) stand(&line, fl(first.at - 1), steps) else fl(first.value);
        if (@abs(was - without) > 1) out.push(first.at - 1, round(was), w);
    }
    while (i < old.len and old[i].at <= last.at) i += 1;
    // And one right behind it. At the end of the clip nothing follows.
    const was = if (old.len > 0) at(old, fl(last.at + 1)) else fl(rest);
    const line = [2]Point{ last, if (i < old.len) old[i] else last };
    const without = if (i < old.len) stand(&line, fl(last.at + 1), steps) else fl(last.value);
    const cut = @abs(was - without) > 1 and (i < old.len or last.at + 1 < long);
    // Where nothing follows, the line does not have to be drawn to the end.
    const still = new.len > 1 and last.value == new[new.len - 2].value and (steps or !cut and i == old.len);
    for (new[0 .. new.len - @intFromBool(still)]) |p| out.push(p.at, p.value, w);
    if (cut) out.push(last.at + 1, round(was), w);
    for (old[i..]) |p| out.push(p.at, p.value, w);
}
/// Draws a line from one tick to another. `rest` is where the wheel stands while
/// it has no curve. False without room.
pub fn draw(c: *Curves, w: Wheel, rest: i16, long: i64, a: u32, a_value: i16, b: u32, b_value: i16) bool {
    const line = [2]Point{ .{ .at = a, .value = a_value, .wheel = w }, .{ .at = b, .value = b_value, .wheel = w } };
    var d = Draft{};
    over(c.of(w), rest, w, line[0..if (b > a) 2 else 1], long, &d);
    return !d.brimful and c.put(w, d.points());
}

/// Leaves out the corners between two ticks that a straight line passes by this
/// closely anyway.
pub fn thin(c: *Curves, w: Wheel, first: u32, last: u32, near: f64) void {
    // Steps have no corners to spare.
    if (w.steps()) return;
    const a = c.find(w.order());
    const all_of = c.points[a..c.find(w.order() + 1)];
    var door = Door{ .near = near };
    var n: usize = 0;
    // The first corner of the part that is thinned.
    var begin: ?usize = null;
    for (all_of) |p| {
        const inside = p.at >= first and p.at <= last;
        if (inside and begin == null) begin = n;
        if (inside and n > begin.? + 1 and door.passes(all_of[n - 2], p)) {
            all_of[n - 1] = p;
            continue;
        }
        all_of[n] = p;
        n += 1;
        if (inside and n > begin.? + 1) door.open(all_of[n - 2], p);
    }
    const spare = all_of.len - n;
    std.mem.copyForwards(Point, c.points[a + n .. c.count - spare], c.points[a + all_of.len .. c.count]);
    c.count -= spare;
}
/// The slopes from a corner that still pass by everything after it.
const Door = struct {
    /// How far a line may pass by.
    near: f64,
    low: f64 = 0,
    high: f64 = 0,
    /// The line goes from one corner to the next.
    fn open(d: *Door, a: anytype, b: anytype) void {
        d.low = -std.math.inf(f64);
        d.high = std.math.inf(f64);
        d.narrow(a, b);
    }
    /// Whether the line from the first corner may end here instead.
    fn passes(d: *Door, a: anytype, b: anytype) bool {
        const slope = slopeOf(a, b, 0);
        if (slope < d.low or slope > d.high) return false;
        d.narrow(a, b);
        return true;
    }
    fn narrow(d: *Door, a: anytype, b: anytype) void {
        d.low = @max(d.low, slopeOf(a, b, -d.near));
        d.high = @min(d.high, slopeOf(a, b, d.near));
    }
    fn slopeOf(a: anytype, b: anytype, more: f64) f64 {
        return (fl(b.value) + more - fl(a.value)) / (fl(b.at) - fl(a.at));
    }
};

/// A movement that is being recorded. Of everything that a device sends only the
/// corners are kept.
pub const Pen = struct {
    /// Ticks since the clip began. They go on when it starts over.
    const Corner = struct { at: i64, value: i16 };
    clip: u32,
    wheel: Wheel,
    /// Where it stood before, if it had no curve.
    rest: i16,
    /// The curve before the movement, and as the pen has left it.
    old: std.ArrayList(Point) = .empty,
    new: std.ArrayList(Point) = .empty,
    path: std.ArrayList(Corner) = .empty,
    door: Door,
    /// Until when the wheel stays where it is without another message.
    until: i64 = 0,

    pub fn init(alloc: std.mem.Allocator, clip: u32, w: Wheel, rest: i16, c: *const Curves) !Pen {
        var p = Pen{ .clip = clip, .wheel = w, .rest = rest, .door = .{ .near = w.near() } };
        errdefer p.deinit(alloc);
        try p.old.appendSlice(alloc, c.of(w));
        try p.new.appendSlice(alloc, c.of(w));
        return p;
    }
    pub fn deinit(p: *Pen, alloc: std.mem.Allocator) void {
        p.old.deinit(alloc);
        p.new.deinit(alloc);
        p.path.deinit(alloc);
    }
    /// The next message. After `pause` ticks without one, the wheel has stood
    /// still until now.
    pub fn to(p: *Pen, alloc: std.mem.Allocator, tick: i64, value: i16, pause: i64) !void {
        const n = p.path.items.len;
        if (n == 0) return p.path.append(alloc, .{ .at = tick, .value = value });
        const last = &p.path.items[n - 1];
        if (tick <= last.at) {
            last.value = value;
            // Too much hangs on it to be moved once more.
            p.door.low = std.math.inf(f64);
            return;
        }
        if (p.wheel.steps()) return if (value != last.value) p.path.append(alloc, .{ .at = tick, .value = value });
        if (tick - last.at > pause) try p.corner(alloc, .{ .at = tick - 1, .value = last.value });
        try p.corner(alloc, .{ .at = tick, .value = value });
    }
    fn corner(p: *Pen, alloc: std.mem.Allocator, x: Corner) !void {
        const n = p.path.items.len;
        if (n > 1 and p.door.passes(p.path.items[n - 2], x)) {
            p.path.items[n - 1] = x;
            return;
        }
        try p.path.append(alloc, x);
        p.door.open(p.path.items[n - 1], x);
    }
    /// Writes the movement into a clip of so many ticks, up to `end` or to the
    /// last message. False if there is no room for it.
    pub fn write(p: *Pen, alloc: std.mem.Allocator, c: *Curves, long: i64, end: i64) !bool {
        if (!same(p.new.items, c.of(p.wheel))) {
            // Somebody else has changed the curve. From here on it goes on from that.
            p.old.clearRetainingCapacity();
            try p.old.appendSlice(alloc, c.of(p.wheel));
            p.path.replaceRangeAssumeCapacity(0, p.path.items.len -| 2, &.{});
        }
        const stop = @max(end, p.path.getLast().at);
        // What is older lies below what came after it.
        const start = @max(p.path.items[0].at, stop - long + 1);
        // The end may still move back to the last message.
        while (p.path.items.len > 2 and p.path.items[1].at <= p.path.getLast().at - long) _ = p.path.orderedRemove(0);
        var drafts: [2]Draft = @splat(.{});
        for (p.old.items) |x| drafts[0].push(x.at, x.value, p.wheel);
        var now: usize = 0;
        var pass = @divFloor(start, long);
        while (pass * long <= stop) : (pass += 1) {
            const a = @max(start, pass * long);
            const b = @min(stop, (pass + 1) * long - 1);
            var part = Draft{};
            part.push(a - pass * long, round(p.on(a)), p.wheel);
            for (p.path.items) |x| if (x.at > a and x.at < b) part.push(x.at - pass * long, x.value, p.wheel);
            if (b > a) part.push(b - pass * long, round(p.on(b)), p.wheel);
            const d = &drafts[1 - now];
            d.* = .{ .brimful = part.brimful or drafts[now].brimful };
            over(drafts[now].points(), p.rest, p.wheel, part.points(), long, d);
            now = 1 - now;
        }
        const d = &drafts[now];
        if (d.brimful) return false;
        try p.new.ensureTotalCapacity(alloc, d.count);
        if (!c.put(p.wheel, d.points())) return false;
        p.new.clearRetainingCapacity();
        p.new.appendSliceAssumeCapacity(d.points());
        return true;
    }
    fn on(p: *const Pen, tick: i64) f64 {
        return stand(p.path.items, fl(tick), p.wheel.steps());
    }
};
pub fn same(a: []const Point, b: []const Point) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (!std.meta.eql(x, y)) return false;
    return true;
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const bend = Wheel.of(1, midi.bend, null);
const lever = Wheel.of(0, midi.modulation, null);
const foot = Wheel.of(0, midi.pedal, null);
/// The corners of a curve, as pairs of ticks and values.
fn looks(c: *const Curves, w: Wheel, want: []const [2]i32) !void {
    const got = c.of(w);
    for (got, 0..) |p, i| {
        if (i < want.len and p.at == want[i][0] and p.value == want[i][1] and p.wheel == w) continue;
        std.debug.print("corner {d} is at {d}, {d}\n", .{ i, p.at, p.value });
        return error.TestExpectedEqual;
    }
    try equal(want.len, got.len);
}
test "every wheel has a code of its own, and its curve a place in the list" {
    for (0..midi.numbers) |n| {
        const w = Wheel.of(3, @intCast(n), null);
        try expect(w.number() == n and w.key() == null and w.lane == 3);
    }
    for (0..128) |k| {
        const w = Wheel.of(2, midi.pressure, @intCast(k));
        try expect(w.number() == midi.pressure and w.key().? == k and w.code < codes and springs(w.number()));
    }
    var c = Curves{};
    try expect(c.put(bend, &.{ .{ .at = 0, .value = 1, .wheel = bend }, .{ .at = 9, .value = 2, .wheel = bend } }));
    try expect(c.put(lever, &.{.{ .at = 5, .value = 3, .wheel = lever }}));
    try expect(c.put(foot, &.{ .{ .at = 1, .value = 4, .wheel = foot }, .{ .at = 2, .value = 5, .wheel = foot }, .{ .at = 3, .value = 6, .wheel = foot } }));
    try looks(&c, lever, &.{.{ 5, 3 }});
    try looks(&c, foot, &.{ .{ 1, 4 }, .{ 2, 5 }, .{ 3, 6 } });
    try looks(&c, bend, &.{ .{ 0, 1 }, .{ 9, 2 } });
    try looks(&c, .of(3, 1, null), &.{});
    var i: usize = 0;
    var seen: usize = 0;
    while (c.from(i)) |curve| : (i += curve.len) seen += 1;
    try expect(seen == 3 and i == c.count);
    try expect(c.put(foot, &.{}));
    try expect(c.count == 3 and c.of(foot).len == 0);
    try looks(&c, bend, &.{ .{ 0, 1 }, .{ 9, 2 } });
    // Without room it stays as it is.
    var many: [most]Point = undefined;
    for (&many, 0..) |*p, k| p.* = .{ .at = @intCast(k), .value = 0, .wheel = lever };
    try expect(!c.put(lever, &many) and c.count == 3 and c.put(lever, many[0 .. most - 2]) and !c.draw(lever, 0, 9000, 5000, 1000, 5001, 2000));
    try equal(most, c.count);
    try looks(&c, bend, &.{ .{ 0, 1 }, .{ 9, 2 } });
}
test "a line over a part of a curve leaves the rest as it was" {
    var c = Curves{};
    // Without a curve it stands at 100 before and after.
    try expect(c.draw(bend, 100, 4000, 1000, 500, 2000, 1500));
    try looks(&c, bend, &.{ .{ 999, 100 }, .{ 1000, 500 }, .{ 2000, 1500 }, .{ 2001, 100 } });
    // In the middle of a slope.
    try expect(c.draw(bend, 100, 4000, 1400, 0, 1600, 0));
    try looks(&c, bend, &.{ .{ 999, 100 }, .{ 1000, 500 }, .{ 1399, 899 }, .{ 1400, 0 }, .{ 1600, 0 }, .{ 1601, 1101 }, .{ 2000, 1500 }, .{ 2001, 100 } });
    try std.testing.expectApproxEqAbs(1300, at(c.of(bend), 1800), 1);
    // Up to the end there is nothing left to come back to.
    try expect(c.draw(bend, 100, 4000, 1500, 7, 3999, 7));
    try looks(&c, bend, &.{ .{ 999, 100 }, .{ 1000, 500 }, .{ 1399, 899 }, .{ 1400, 0 }, .{ 1499, 0 }, .{ 1500, 7 } });
    // One corner bends the lines beside it.
    var d = Curves{};
    try expect(d.draw(bend, 0, 4000, 0, 0, 3999, 4000) and d.of(bend).len == 2);
    try expect(d.draw(bend, 0, 4000, 2000, 2001, 2000, 2001));
    try looks(&d, bend, &.{ .{ 0, 0 }, .{ 2000, 2001 }, .{ 3999, 4000 } });
    // A pedal holds each value until the next.
    try expect(d.draw(foot, 0, 4000, 100, full, 200, full));
    try looks(&d, foot, &.{ .{ 99, 0 }, .{ 100, full }, .{ 201, 0 } });
    try expect(at(d.of(foot), 150) == full and at(d.of(foot), 200.9) == full and at(d.of(foot), 201) == 0 and at(d.of(foot), 0) == 0);
}
/// Records a movement of (tick, value) into a clip.
fn record(c: *Curves, w: Wheel, long: i64, rest: i16, moves: []const [2]i64, end: i64) !void {
    const alloc = std.testing.allocator;
    var p = try Pen.init(alloc, 1, w, rest, c);
    defer p.deinit(alloc);
    for (moves) |m| {
        try p.to(alloc, m[0], @intCast(m[1]), 50);
        try expect(try p.write(alloc, c, long, m[0]));
    }
    try expect(try p.write(alloc, c, long, end));
}
test "a wheel that is held stands still, and goes around with the clip" {
    var c = Curves{};
    // Bent up, held for longer than the pause, and let go in the next pass.
    try record(&c, bend, 1000, 0, &.{ .{ 800, 100 }, .{ 820, 4000 }, .{ 1100, 0 } }, 1100);
    try looks(&c, bend, &.{ .{ 0, 4000 }, .{ 99, 4000 }, .{ 100, 0 }, .{ 799, 0 }, .{ 800, 100 }, .{ 820, 4000 } });
    // Held for more than a whole pass it takes everything.
    try record(&c, bend, 1000, 0, &.{ .{ 300, 500 }, .{ 5400, 600 }, .{ 5450, 0 } }, 5450);
    try looks(&c, bend, &.{ .{ 0, 500 }, .{ 399, 500 }, .{ 400, 600 }, .{ 450, 0 }, .{ 451, 500 } });
    // A lever stays where it was left until the clip starts over.
    var d = Curves{};
    try record(&d, lever, 1000, 200, &.{ .{ 300, 250 }, .{ 330, 900 } }, 999);
    try looks(&d, lever, &.{ .{ 299, 200 }, .{ 300, 250 }, .{ 330, 900 } });
    // Later the old curve goes on behind it. What came a moment too early belongs to the end.
    try record(&d, lever, 1000, 0, &.{ .{ -10, 500 }, .{ 100, 600 } }, 150);
    try looks(&d, lever, &.{ .{ 0, 500 }, .{ 99, 500 }, .{ 100, 600 }, .{ 150, 600 }, .{ 151, 200 }, .{ 299, 200 }, .{ 300, 250 }, .{ 330, 900 }, .{ 989, 900 }, .{ 990, 500 } });
    // A pedal has no lines, however quickly it is pressed.
    var e = Curves{};
    try record(&e, foot, 1000, 0, &.{ .{ 10, full }, .{ 12, full }, .{ 20, 0 } }, 20);
    try looks(&e, foot, &.{ .{ 9, 0 }, .{ 10, full }, .{ 20, 0 } });
}
test "a pen goes on from what somebody else has made of its curve" {
    const alloc = std.testing.allocator;
    var c = Curves{};
    var p = try Pen.init(alloc, 1, lever, 0, &c);
    defer p.deinit(alloc);
    for ([_][2]i64{ .{ 100, 1000 }, .{ 140, 3000 }, .{ 180, 0 } }) |m| {
        try p.to(alloc, m[0], @intCast(m[1]), 50);
        try expect(try p.write(alloc, &c, 1000, m[0]));
    }
    try equal(4, c.of(lever).len);
    // It is taken away, and the lever moves on.
    try expect(c.put(lever, &.{}));
    try p.to(alloc, 200, 2000, 50);
    try expect(try p.write(alloc, &c, 1000, 200));
    try looks(&c, lever, &.{ .{ 180, 0 }, .{ 200, 2000 }, .{ 201, 0 } });
}
test "of a long movement only the corners are kept, and they pass by all of it" {
    const alloc = std.testing.allocator;
    var prng = std.Random.DefaultPrng.init(7);
    const r = prng.random();
    for ([_]Wheel{ bend, lever }, [_]f64{ 16, 40 }) |w, near| for (0..20) |_| {
        // As devices send it: every few ticks, with a rest here and there. All
        // but the best pitch wheels only know 128 places.
        var c = Curves{};
        var p = try Pen.init(alloc, 1, w, 0, &c);
        defer p.deinit(alloc);
        var sent: [600][2]i64 = undefined;
        var tick: i64 = 0;
        var phase: f64 = r.float(f64);
        for (&sent) |*x| {
            const step = r.intRangeAtMost(i64, 8, 24);
            const rests = r.uintLessThan(u8, 20) == 0;
            tick += if (rests) 150 else step;
            // Around once in four beats, so this is a slow hand.
            phase += fl(step) / 3840;
            const fine: f64 = if (w == bend) full else 127;
            x.* = .{ tick, @intFromFloat(@round(@round((0.5 + 0.5 * @sin(phase * std.math.tau)) * fine) / fine * full)) };
            try p.to(alloc, x[0], @intCast(x[1]), 50);
        }
        const long = tick + 100;
        try expect(try p.write(alloc, &c, long, tick));
        const curve = c.of(w);
        try expect(curve.len < sent.len / 2);
        for (sent, 0..) |x, i| {
            // Held until right before the next one, if there was a rest.
            try std.testing.expectApproxEqAbs(fl(x[1]), at(curve, fl(x[0])), near + 1);
            if (i + 1 < sent.len and sent[i + 1][0] - x[0] > 50) try std.testing.expectApproxEqAbs(fl(x[1]), at(curve, fl(sent[i + 1][0] - 1)), near + 1);
        }
        for (curve[1..], curve[0 .. curve.len - 1]) |b, a| try expect(b.at > a.at);
    };
}
test "a line that is drawn by hand loses the corners it does not need" {
    var prng = std.Random.DefaultPrng.init(11);
    const r = prng.random();
    for (0..40) |_| {
        var c = Curves{};
        // Neighbours that stay as they are.
        try expect(c.draw(lever, 0, 9000, 40, 1000, 50, 2000) and c.draw(.of(1, 1, null), 0, 9000, 5, 6, 7, 8));
        const before = c;
        var tick: u32 = 100;
        var value: i16 = 0;
        var list: [300]Point = undefined;
        for (&list) |*p| {
            p.* = .{ .at = tick, .value = value, .wheel = bend };
            tick += r.intRangeAtMost(u32, 1, 40);
            // Up and down, with jumps here and there.
            value = std.math.clamp(value + r.intRangeAtMost(i16, -60, 90) * @as(i16, if (r.uintLessThan(u8, 30) == 0) 20 else 1), -full, full);
        }
        try expect(c.put(bend, &list));
        const from_tick = list[r.uintLessThan(usize, 150)].at;
        const to_tick = list[r.intRangeLessThan(usize, 150, 300)].at;
        c.thin(bend, from_tick, to_tick, 100);
        const curve = c.of(bend);
        try expect(curve.len < list.len);
        for (list) |p| try std.testing.expectApproxEqAbs(fl(p.value), at(curve, fl(p.at)), @as(f64, if (p.at <= from_tick or p.at >= to_tick) 0 else 100.5));
        var k: usize = 0;
        for (curve) |p| {
            // Only corners that were there before, in their order.
            while (!std.meta.eql(list[k], p)) k += 1;
        }
        for ([_]Wheel{ lever, .of(1, 1, null) }) |w| try expect(same(c.of(w), before.of(w)));
        const less = c.count;
        c.thin(bend, from_tick, to_tick, 0);
        try expect(c.count <= less);
        c.thin(foot, 0, 9000, 100);
        c.thin(.of(2, 7, null), 0, 9000, 100);
        try expect(c.count <= less);
    }
}
