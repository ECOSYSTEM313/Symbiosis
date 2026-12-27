//! How the wheels of a clip move, and with them the knobs of the rack. Each one
//! that does has a curve of its own: corners with lines between them, straight
//! or bent. Before the first corner and after the last one it stands still.
const std = @import("std");
const midi = @import("midi");
const Curves = @This();

/// As far as a wheel goes. Only the pitch wheel goes to both sides.
pub const full = 8192;
/// Corners of all the curves together.
pub const most = 4096;
/// After the numbers that `midi.Turn` has comes the pressure of each key.
pub const codes = midi.numbers + 128;
/// So many knobs can move in one clip.
pub const room = 64;
/// A setting of a module in the rack, by the numbers of both.
pub const Knob = struct { id: u32 = 0, index: u16 = 0 };

/// Goes back to where it rests as soon as nobody holds it.
pub fn springs(number: u8) bool {
    return switch (number) {
        midi.pedal...midi.pedal + 5, midi.pressure, midi.bend => true,
        else => false,
    };
}
/// A wheel, a pedal or a knob of a device, and the lane that it plays. Or a knob
/// of the rack, and then `code` is its place in `knobs`.
pub const Wheel = packed struct(u16) {
    code: u9,
    lane: u2,
    none: u3 = 0,
    /// A knob of the rack with a few positions, and nothing in between.
    holds: bool = false,
    /// The last bit, so that all wheels come before the knobs.
    knob: bool = false,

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
        return if (w.knob) w.holds else switch (w.number()) {
            0, 6, 32...69, 80...83, 96...127 => true,
            else => false,
        };
    }
    /// Where it stands before anybody touches it, as far as that is known.
    pub fn rest(w: Wheel) ?f32 {
        return if (w.knob) null else if (springs(w.number()) or w.number() == midi.modulation) 0 else null;
    }
    pub fn turn(w: Wheel, frame: u16, value: f32) midi.Turn {
        return .{ .frame = frame, .lane = w.lane, .number = w.number(), .value = value, .pitch = w.key() };
    }
    pub fn least(w: Wheel) i16 {
        return if (!w.knob and w.number() == midi.bend) -full else 0;
    }
    /// How far a line may pass by what was played: half of what is heard.
    fn near(w: Wheel) f64 {
        return if (w.knob or w.number() == midi.bend) 16 else 40;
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
    /// How the line to the next corner is bent: above zero it starts slowly and
    /// makes up for it at the end, and below zero the other way round.
    bend: i8 = 0,
};
/// As far as a line can be bent. Then half of its way takes a tenth of the time.
pub const bent = 120;

/// One curve after the other, each in the order of time.
points: [most]Point = undefined,
count: usize = 0,
/// What the lanes of the knobs belong to. A place without a curve is free.
knobs: [room]Knob = @splat(.{}),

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
/// Where the first curve of a knob begins, for `from`.
pub fn firstKnob(c: *const Curves) usize {
    return c.find(@as(u16, 1) << 15);
}
/// What a curve of a knob belongs to.
pub fn knobOf(c: *const Curves, w: Wheel) Knob {
    return c.knobs[w.code];
}
/// The curve of a knob, if it has one.
pub fn lookup(c: *const Curves, k: Knob) ?Wheel {
    var i = c.firstKnob();
    while (c.from(i)) |curve| : (i += curve.len) if (std.meta.eql(c.knobOf(curve[0].wheel), k)) return curve[0].wheel;
    return null;
}
/// The same, or a free place for it. Null if there is none.
pub fn place(c: *Curves, k: Knob, holds: bool) ?Wheel {
    if (c.lookup(k)) |w| return w;
    var free = std.StaticBitSet(room).full;
    var i = c.firstKnob();
    while (c.from(i)) |curve| : (i += curve.len) free.unset(curve[0].wheel.code);
    const code = free.findFirstSet() orelse return null;
    c.knobs[code] = k;
    return .{ .code = @intCast(code), .lane = 0, .holds = holds, .knob = true };
}
/// A module got another number.
pub fn rename(c: *Curves, old: u32, new: u32) void {
    for (&c.knobs) |*k| if (k.id == old) {
        k.id = new;
    };
}
/// Whether a module is among those whose knobs move.
pub fn turnsIn(c: *const Curves, id: u32) bool {
    var i = c.firstKnob();
    while (c.from(i)) |curve| : (i += curve.len) if (c.knobOf(curve[0].wheel).id == id) return true;
    return false;
}
/// Whether two clips move the same things in the same way.
pub fn alike(a: *const Curves, b: *const Curves) bool {
    if (!same(a.all(), b.all())) return false;
    var i = a.firstKnob();
    while (a.from(i)) |curve| : (i += curve.len) if (!std.meta.eql(a.knobOf(curve[0].wheel), b.knobOf(curve[0].wheel))) return false;
    return true;
}
/// Puts these corners in the place of a wheel's old ones. Without room for them,
/// nothing changes.
pub fn put(c: *Curves, w: Wheel, new: []const Point) bool {
    const a = c.find(w.order());
    const b = c.find(w.order() + 1);
    const rest = c.count - b;
    if (a + new.len + rest > most) return false;
    @memmove(c.points[a + new.len ..][0..rest], c.points[b..][0..rest]);
    for (c.points[a..][0..new.len], new) |*to, p| to.* = .{ .at = p.at, .value = p.value, .wheel = w, .bend = p.bend };
    // Nothing follows the last one.
    if (new.len > 0) c.points[a + new.len - 1].bend = 0;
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
    return fl(a.value) + (fl(b.value) - fl(a.value)) * along((tick - fl(a.at)) / fl(b.at - a.at), a.bend);
}
/// How far a line has come after a part of its time. Every piece of a bent one
/// is bent as well, by as much as it takes of the time.
fn along(share: f64, curved: i8) f64 {
    if (curved == 0) return share;
    const k = fl(curved) / 16;
    return (@exp(k * share) - 1) / (@exp(k) - 1);
}
/// The bend that takes a line to this part of its way in half of its time.
pub fn bendFor(half: f64) i8 {
    const k = 2 * @log(1 / std.math.clamp(half, 0.001, 0.999) - 1);
    return @intFromFloat(@round(std.math.clamp(16 * k, -bent, bent)));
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
    fn push(d: *Draft, tick: i64, value: i16, w: Wheel, curved: i8) void {
        // What only holds its value needs no corner to do so.
        if (w.steps() and d.count > 0 and d.list[d.count - 1].value == value) return;
        if (d.count == most) {
            d.brimful = true;
            return;
        }
        d.list[d.count] = .{ .at = @intCast(tick), .value = value, .wheel = w, .bend = if (w.steps()) 0 else curved };
        d.count += 1;
    }
    /// The line that begins at the last corner leads somewhere else now, or only
    /// a part of it is left.
    fn turn(d: *Draft, curved: i8) void {
        if (d.count > 0) d.list[d.count - 1].bend = curved;
    }
    fn points(d: *const Draft) []const Point {
        return d.list[0..d.count];
    }
};
/// Draws `new` over a part of a curve. What is before and after it stays as it
/// was. `rest` is where the wheel stands while it has no curve, and `long` the
/// end of the clip.
fn over(old: []const Point, rest: i16, w: Wheel, new: []const Point, long: i64, out: *Draft) void {
    const start = new[0];
    const last = new[new.len - 1];
    const steps = w.steps();
    var i: usize = 0;
    while (i < old.len and old[i].at < start.at) : (i += 1) out.push(old[i].at, old[i].value, w, old[i].bend);
    // The bent line of the old curve in which the new one begins, or ends.
    const into = lineAt(old, i);
    if (start.at > 0) {
        // A corner right before it, unless the line comes through there anyway.
        const was = if (old.len > 0) at(old, fl(start.at - 1)) else fl(rest);
        const line = [2]Point{ if (i > 0) old[i - 1] else start, start };
        const without = if (i > 0) stand(&line, fl(start.at - 1), steps) else fl(start.value);
        out.turn(if (into) |x| piece(x, start.at - 1 - x[0].at) else 0);
        // What only knows steps stands there from the beginning.
        if (if (into) |x| start.at - 1 > x[0].at else @abs(was - without) > 1) out.push(if (steps) 0 else start.at - 1, round(was), w, 0);
    }
    while (i < old.len and old[i].at <= last.at) i += 1;
    const from_here = lineAt(old, i);
    // And one right behind it. At the end of the clip nothing follows.
    const was = if (old.len > 0) at(old, fl(last.at + 1)) else fl(rest);
    const line = [2]Point{ .{ .at = last.at, .value = last.value, .wheel = w }, if (i < old.len) old[i] else last };
    const without = if (i < old.len) stand(&line, fl(last.at + 1), steps) else fl(last.value);
    const cut = if (from_here) |x| last.at + 1 < x[1].at else @abs(was - without) > 1 and (i < old.len or last.at + 1 < long);
    // Where nothing follows, the line does not have to be drawn to the end.
    const still = new.len > 1 and last.value == new[new.len - 2].value and (steps or !cut and i == old.len);
    for (new[0 .. new.len - @intFromBool(still)], 1..) |p, k| out.push(p.at, p.value, w, if (k == new.len - @intFromBool(still)) 0 else p.bend);
    if (cut) out.push(last.at + 1, round(was), w, if (from_here) |x| piece(x, x[1].at - last.at - 1) else 0);
    for (old[i..]) |p| out.push(p.at, p.value, w, p.bend);
}
/// The bent line that leads to a corner.
fn lineAt(curve: []const Point, i: usize) ?[2]Point {
    return if (i == 0 or i >= curve.len or curve[i - 1].bend == 0 or curve[i].wheel.steps()) null else curve[i - 1 ..][0..2].*;
}
/// The bend of a piece that takes so many ticks.
fn piece(x: [2]Point, ticks: u32) i8 {
    return @intFromFloat(@round(fl(x[0].bend) * fl(ticks) / fl(x[1].at - x[0].at)));
}
/// Extract an inclusive interval, keeping both boundary values and the
/// appropriate fraction of every intersecting bend. Times start at zero.
pub fn section(curve: []const Point, first: u32, last: u32, out: *[most]Point) ?[]Point {
    if (curve.len == 0 or first > last) return null;
    var n: usize = 0;
    var tick = first;
    var i = later(curve, fl(tick));
    while (true) {
        if (n == most) return null;
        const next = if (i < curve.len) @min(curve[i].at, last) else last;
        out[n] = .{ .at = tick - first, .wheel = curve[0].wheel, .value = round(at(curve, fl(tick))), .bend = if (lineAt(curve, i)) |line| piece(line, next - tick) else 0 };
        n += 1;
        if (tick == last) return out[0..n];
        tick = next;
        if (i < curve.len and tick == curve[i].at) i += 1;
    }
}
/// Replace only the interval spanned by the supplied absolute points.
pub fn overlay(c: *Curves, w: Wheel, rest: i16, long: i64, points: []const Point) bool {
    if (points.len == 0 or points[points.len - 1].at >= long) return false;
    var d = Draft{};
    over(c.of(w), rest, w, points, long, &d);
    return !d.brimful and c.put(w, d.points());
}
/// Draws a line from one tick to another. `rest` is where the wheel stands while
/// it has no curve. False without room.
pub fn draw(c: *Curves, w: Wheel, rest: i16, long: i64, a: u32, a_value: i16, b: u32, b_value: i16) bool {
    return c.bow(w, rest, long, a, a_value, b, b_value, 0);
}
/// The same for a line that is bent.
pub fn bow(c: *Curves, w: Wheel, rest: i16, long: i64, a: u32, a_value: i16, b: u32, b_value: i16, curved: i8) bool {
    const line = [2]Point{ .{ .at = a, .value = a_value, .wheel = w, .bend = curved }, .{ .at = b, .value = b_value, .wheel = w } };
    var d = Draft{};
    over(c.of(w), rest, w, line[0..if (b > a) 2 else 1], long, &d);
    return !d.brimful and c.put(w, d.points());
}

/// One more corner, to which the lines beside it go. What only knows steps gets
/// a new one from here to the next corner. `rest` is where it stood without a
/// curve. Tells which one it is, or null if there is no room.
pub fn set(c: *Curves, w: Wheel, rest: i16, tick: u32, value: i16) ?usize {
    const curve = c.of(w);
    if (curve.len + 2 > most) return null;
    var list: [most]Point = undefined;
    var k: usize = 0;
    while (k < curve.len and curve[k].at < tick) : (k += 1) list[k] = curve[k];
    const there = k < curve.len and curve[k].at == tick;
    const after = curve[if (there) k + 1 else k..];
    var to = Point{ .at = tick, .value = value, .wheel = w, .bend = if (there) curve[k].bend else 0 };
    if (!there) if (lineAt(curve, k)) |x| {
        list[k - 1].bend = piece(x, tick - x[0].at);
        to.bend = piece(x, x[1].at - tick);
    };
    if (w.steps() and k == 0 and tick > 0) {
        const was = if (curve.len > 0) curve[0].value else rest;
        if (was != value) {
            list[0] = .{ .at = 0, .value = was, .wheel = w };
            k = 1;
        }
    }
    list[k] = to;
    @memcpy(list[k + 1 ..][0..after.len], after);
    return if (c.put(w, list[0 .. k + 1 + after.len])) k else null;
}
/// Takes a corner away. What was one bent line before it came is one again.
pub fn unset(c: *Curves, w: Wheel, k: usize) void {
    const curve = c.of(w);
    var list: [most]Point = undefined;
    @memcpy(list[0..k], curve[0..k]);
    @memcpy(list[k .. curve.len - 1], curve[k + 1 ..]);
    if (k > 0) list[k - 1].bend = @intCast(std.math.clamp(@as(i32, curve[k - 1].bend) + curve[k].bend, -bent, bent));
    _ = c.put(w, list[0 .. curve.len - 1]);
}
/// Takes away how the wheels move. The knobs go on.
pub fn dropWheels(c: *Curves) void {
    const n = c.firstKnob();
    std.mem.copyForwards(Point, c.points[0 .. c.count - n], c.points[n..c.count]);
    c.count -= n;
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
        // Whoever has bent a line wants to keep it.
        if (inside and n > begin.? + 1 and all_of[n - 2].bend == 0 and all_of[n - 1].bend == 0 and door.passes(all_of[n - 2], p)) {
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
    /// No single step of a device with 128 places is larger, and neither is one
    /// of the mouse on a low fader.
    const step = 90;
    /// Ticks since the clip began. They go on when it starts over.
    const Corner = struct { at: i64, value: i16, bend: i8 = 0 };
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
    /// still until now. But if it has only gone on by a single step, it may as
    /// well have been on its way all the time, very slowly.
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
        if (tick - last.at > pause and @abs(@as(i32, value) - last.value) > step) try p.corner(alloc, .{ .at = tick - 1, .value = last.value });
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
        for (p.old.items) |x| drafts[0].push(x.at, x.value, p.wheel, x.bend);
        var now: usize = 0;
        var pass = @divFloor(start, long);
        while (pass * long <= stop) : (pass += 1) {
            const a = @max(start, pass * long);
            const b = @min(stop, (pass + 1) * long - 1);
            var part = Draft{};
            part.push(a - pass * long, round(p.on(a)), p.wheel, 0);
            for (p.path.items) |x| if (x.at > a and x.at < b) part.push(x.at - pass * long, x.value, p.wheel, 0);
            if (b > a) part.push(b - pass * long, round(p.on(b)), p.wheel, 0);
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
    try looks(&d, foot, &.{ .{ 0, 0 }, .{ 100, full }, .{ 201, 0 } });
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
    try looks(&e, foot, &.{ .{ 0, 0 }, .{ 10, full }, .{ 20, 0 } });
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
            if (i + 1 < sent.len and sent[i + 1][0] - x[0] > 50 and @abs(sent[i + 1][1] - x[1]) > Pen.step) try std.testing.expectApproxEqAbs(fl(x[1]), at(curve, fl(sent[i + 1][0] - 1)), near + 1);
        }
        for (curve[1..], curve[0 .. curve.len - 1]) |b, a| try expect(b.at > a.at);
    };
}
test "whoever moves slowly draws a line and no stairs" {
    const alloc = std.testing.allocator;
    var prng = std.Random.DefaultPrng.init(3);
    const r = prng.random();
    for ([_]Wheel{ bend, lever }) |w| {
        var c = Curves{};
        var p = try Pen.init(alloc, 1, w, 0, &c);
        defer p.deinit(alloc);
        // One step after the other, and twice the pause between them.
        var tick: i64 = 0;
        for (0..101) |i| {
            if (i > 0) tick += r.intRangeAtMost(i64, 95, 105);
            try p.to(alloc, tick, @intCast(i * 64), 50);
        }
        try expect(try p.write(alloc, &c, 20000, tick));
        try expect(c.of(w).len < 10);
        for (0..100) |i| try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(i)) * 64 + 32, at(c.of(w), fl(@divTrunc(tick * @as(i64, @intCast(2 * i + 1)), 200))), 64);
        // It rests, and a larger step is a jump.
        try p.to(alloc, tick + 2000, 0, 50);
        try expect(try p.write(alloc, &c, 20000, tick + 2000));
        try equal(6400, at(c.of(w), fl(tick + 1999)));
        try equal(0, at(c.of(w), fl(tick + 2000)));
    }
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
test "knobs of the rack have lanes behind those of the wheels, found by module and setting" {
    var c = Curves{};
    const cutoff = Knob{ .id = 70000, .index = 2 };
    const kind = Knob{ .id = 70000, .index = 0 };
    const point = [1]Point{.{ .at = 3, .value = 4, .wheel = lever }};
    try expect(c.lookup(cutoff) == null and c.put(.of(3, midi.pressure, 127), &point));
    const a = c.place(cutoff, false).?;
    try expect(a.knob and !a.steps() and a.least() == 0 and a.rest() == null);
    try expect(c.put(a, &.{ .{ .at = 0, .value = 0, .wheel = a }, .{ .at = 100, .value = 1000, .wheel = a } }));
    const b = c.place(kind, true).?;
    try expect(b.steps() and b != a and c.put(b, &point));
    try equal(a, c.lookup(cutoff));
    try equal(b, c.place(kind, true));
    try equal(500, at(c.of(a), 50));
    // Those who only want wheels stop here.
    try equal(1, c.firstKnob());
    try equal(cutoff, c.knobOf(c.from(1).?[0].wheel));
    // The same movements of another knob are not the same.
    var d = c;
    try expect(c.alike(&d));
    d.rename(70000, 9);
    try expect(!c.alike(&d) and d.lookup(cutoff) == null and d.lookup(.{ .id = 9, .index = 2 }) == a);
    // A place is free again as soon as its curve is gone.
    try expect(d.put(a, &.{}) and d.lookup(.{ .id = 9, .index = 2 }) == null);
    try equal(a.code, d.place(.{ .id = 1, .index = 1 }, false).?.code);
    for (0..room - 2) |i| try expect(c.put(c.place(.{ .id = 1, .index = @intCast(i) }, false).?, &point));
    try expect(c.place(.{ .id = 2, .index = 0 }, false) == null and c.place(.{ .id = 1, .index = 7 }, false) != null);
}
test "a bent line keeps its shape on both sides of what is drawn over it" {
    var c = Curves{};
    const w = c.place(.{ .id = 1 }, false).?;
    for ([_]f64{ 0.5, 0.1, 0.3, 0.8 }) |half| try std.testing.expectApproxEqAbs(half, along(0.5, bendFor(half)), 0.01);
    try equal(-bent, bendFor(1));
    for ([_]i8{ 80, -45 }) |bend_by| {
        try expect(c.bow(w, 0, 4000, 0, 0, 3000, full, bend_by));
        // Slowly at first, or quickly, and always to the end.
        try expect((at(c.of(w), 1500) < full / 2) == (bend_by > 0) and at(c.of(w), 2999.999) > 8180);
        const before = c;
        try expect(c.draw(w, 0, 4000, 1000, 5, 1700, 7));
        const curve = c.of(w);
        // The last one brings it back to where it stood without a curve.
        try equal(7, curve.len);
        for (0..3000) |i| {
            const tick = fl(i);
            if (i < 1000 or i > 1700) try std.testing.expectApproxEqAbs(at(before.of(w), tick), at(curve, tick), 45);
        }
        try expect(curve[0].bend != 0 and curve[1].bend == 0 and curve[2].bend == 0 and curve[3].bend == 0 and curve[4].bend != 0 and curve[5].bend == 0);
        // Right beside a corner no other one is needed, and at the end nothing is left to bend.
        try expect(c.put(w, before.of(w)) and c.draw(w, 0, 4000, 1, 5, 2999, 7));
        try looks(&c, w, &.{ .{ 0, 0 }, .{ 1, 5 }, .{ 2999, 7 }, .{ 3000, full }, .{ 3001, 0 } });
        for (c.of(w)) |p| try equal(0, p.bend);
        // Whatever comes behind the last corner is straight.
        try expect(c.put(w, before.of(w)) and c.draw(w, 0, 4000, 3000, 0, 3500, 9));
        try equal(0, c.of(w)[c.of(w).len - 1].bend);
        // Corners are left out between straight lines only.
        try expect(c.put(w, before.of(w)));
        c.thin(w, 0, 4000, full);
        try expect(same(c.of(w), before.of(w)));
        try expect(c.put(w, &.{}));
    }
    // What only holds its values cannot be bent.
    const h = c.place(.{ .id = 2 }, true).?;
    try expect(c.bow(h, 0, 4000, 0, full, 100, full, 50) and c.of(h)[0].bend == 0);
}
test "a corner in a line parts it, and without the corner it is one line again" {
    var c = Curves{};
    const w = c.place(.{ .id = 1 }, false).?;
    // The first one alone holds its value everywhere.
    try equal(0, c.set(w, 0, 700, 5));
    try looks(&c, w, &.{.{ 700, 5 }});
    c.unset(w, 0);
    try expect(c.of(w).len == 0 and c.lookup(.{ .id = 1 }) == null);
    try expect(c.bow(w, 0, 3000, 0, 0, 2999, full, 96));
    const before = c;
    const middle = round(at(c.of(w), 1000));
    try equal(1, c.set(w, 0, 1000, middle));
    for (0..3000) |i| try std.testing.expectApproxEqAbs(at(before.of(w), fl(i)), at(c.of(w), fl(i)), 45);
    try expect(c.of(w)[0].bend > 0 and c.of(w)[1].bend > c.of(w)[0].bend);
    // Another value for it leaves both lines bent as they are.
    const bends = [2]i8{ c.of(w)[0].bend, c.of(w)[1].bend };
    try equal(1, c.set(w, 0, 1000, 9));
    try expect(c.of(w)[0].bend == bends[0] and c.of(w)[1].bend == bends[1] and c.of(w)[1].value == 9);
    c.unset(w, 1);
    try expect(same(c.of(w), before.of(w)));
    // The wheels go, and the knobs stay where they are.
    try expect(c.set(lever, 0, 10, 20) == 0 and c.set(foot, 0, 30, full) == 1);
    try looks(&c, foot, &.{ .{ 0, 0 }, .{ 30, full } });
    c.dropWheels();
    try expect(c.alike(&before) and c.count == 2);
    // What holds its values has a step from there on, up to the next one.
    const h = c.place(.{ .id = 2 }, true).?;
    try equal(1, c.set(h, 70, 500, 90));
    try equal(1, c.set(h, 0, 100, 40));
    try looks(&c, h, &.{ .{ 0, 70 }, .{ 100, 40 }, .{ 500, 90 } });
}
