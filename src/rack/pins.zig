//! Where the beats lie in a sound that does not keep a steady tempo. A sound has a
//! tempo, and by that every frame would have its even place in time. Each pin says
//! which frame really belongs at such a place, and between two of them the sound goes
//! evenly. Before the first one and behind the last one it goes on as beside them.
//! The main thread makes a list and counts who uses it. Nobody changes it after that.
const std = @import("std");
const Pins = @This();

/// It belongs at `at`, which is counted in frames as well: those that the sound would
/// have until then if it were even. A part of a sound can have pins outside of it.
pub const Pin = struct { frame: i64, at: f64 };
pub const most = 4000;
/// Between two pins a sound goes at most so many times faster or slower than its tempo.
pub const reach = 16.0;
/// And they are at least so many frames apart.
pub const least = 64;

alloc: std.mem.Allocator,
refs: usize = 1,
items: []const Pin,

/// Null if there are none, or only one: that says nothing about any tempo. The list has
/// to fit, see `fits`.
pub fn create(alloc: std.mem.Allocator, items: []const Pin) !?*Pins {
    if (items.len < 2) return null;
    const own = try alloc.dupe(Pin, items);
    errdefer alloc.free(own);
    for (own) |*p| p.at = clean(p.at);
    std.debug.assert(fits(own));
    const x = try alloc.create(Pins);
    x.* = .{ .alloc = alloc, .items = own };
    return x;
}
pub fn release(x: *Pins) void {
    x.refs -= 1;
    if (x.refs > 0) return;
    x.alloc.free(x.items);
    x.alloc.destroy(x);
}
/// Few enough digits that adding and taking away whole frames changes nothing.
pub fn clean(at: f64) f64 {
    return @round(at * 256) / 256;
}
pub fn listOf(x: ?*const Pins) []const Pin {
    return if (x) |p| p.items else &.{};
}
pub fn alike(a: ?*const Pins, b: ?*const Pins) bool {
    if (a == b) return true;
    const p = listOf(a);
    const q = listOf(b);
    if (p.len != q.len) return false;
    for (p, q) |x, y| if (x.frame != y.frame or x.at != y.at) return false;
    return true;
}
/// Whether a sound can go from one to the other.
pub fn near(a: Pin, b: Pin) bool {
    const frames: f64 = @floatFromInt(b.frame - a.frame);
    const long = b.at - a.at;
    return frames >= least and long * reach >= frames and long <= frames * reach;
}
/// They are in order, and nothing between them is too fast or too slow.
pub fn fits(items: []const Pin) bool {
    if (items.len == 0) return true;
    const far = 1 << 40;
    if (items.len > most) return false;
    for (items) |p| if (!(@abs(p.at) < far) or @abs(p.frame) >= far) return false;
    for (items[0 .. items.len - 1], items[1..]) |a, b| if (!near(a, b)) return false;
    return true;
}

/// The one of the stretches between two pins that a place is in. `after` if it is the
/// one that begins there, and not the one that ends.
pub fn leg(items: []const Pin, at: f64, after: bool) usize {
    var lo: usize = 1;
    var hi: usize = items.len - 1;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (items[mid].at < at or after and items[mid].at == at) lo = mid + 1 else hi = mid;
    }
    return lo - 1;
}
/// How many frames of the sound go by for each even one there.
pub fn slope(items: []const Pin, k: usize) f64 {
    return @as(f64, @floatFromInt(items[k + 1].frame - items[k].frame)) / (items[k + 1].at - items[k].at);
}
/// The frame at an even place.
pub fn frameOf(items: []const Pin, at: f64) f64 {
    if (items.len < 2) return at;
    const k = leg(items, at, true);
    return @as(f64, @floatFromInt(items[k].frame)) + (at - items[k].at) * slope(items, k);
}
/// The even place of a frame.
pub fn placeOf(items: []const Pin, frame: f64) f64 {
    if (items.len < 2) return frame;
    var lo: usize = 1;
    var hi: usize = items.len - 1;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (@as(f64, @floatFromInt(items[mid].frame)) <= frame) lo = mid + 1 else hi = mid;
    }
    return items[lo - 1].at + (frame - @as(f64, @floatFromInt(items[lo - 1].frame))) / slope(items, lo - 1);
}

const testing = std.testing;
test "frames and their places fit together, between the pins and outside of them" {
    const items = [_]Pin{ .{ .frame = 100, .at = 0 }, .{ .frame = 1100, .at = 500 }, .{ .frame = 2100, .at = 2500 }, .{ .frame = 2600, .at = 3000 } };
    try testing.expect(fits(&items));
    for ([_]f64{ -50, 0, 250, 500, 1500, 2500, 2750, 3000, 4000 }, [_]f64{ 0, 100, 600, 1100, 1600, 2100, 2350, 2600, 3600 }) |at, frame| {
        try testing.expectApproxEqAbs(frame, frameOf(&items, at), 1e-9);
        try testing.expectApproxEqAbs(at, placeOf(&items, frame), 1e-9);
    }
    // Which side of a pin somebody is on.
    try testing.expectEqual(1, leg(&items, 500, true));
    try testing.expectEqual(0, leg(&items, 500, false));
    try testing.expectEqual(2, leg(&items, 1e9, true));
    try testing.expectEqual(0, leg(&items, -1e9, false));
    for ([_]f64{ 0, 7, 1e6 }) |x| try testing.expect(frameOf(&.{}, x) == x and placeOf(items[0..1], x) == x);
    // Too near, too fast, out of order or nowhere.
    for ([_][2]Pin{ .{ .{ .frame = 0, .at = 0 }, .{ .frame = 10, .at = 10 } }, .{ .{ .frame = 0, .at = 0 }, .{ .frame = 64000, .at = 1000 } }, .{ .{ .frame = 0, .at = 0 }, .{ .frame = 1000, .at = 64000 } }, .{ .{ .frame = 0, .at = 500 }, .{ .frame = 1000, .at = 0 } }, .{ .{ .frame = 0, .at = 0 }, .{ .frame = 1000, .at = std.math.nan(f64) } } }) |bad| try testing.expect(!fits(&bad));
    const x = (try create(testing.allocator, &items)).?;
    defer x.release();
    const y = (try create(testing.allocator, items[0..2])).?;
    defer y.release();
    try testing.expect(alike(x, x) and !alike(x, y) and !alike(null, y) and alike(null, null));
    try testing.expectEqual(null, try create(testing.allocator, items[0..1]));
}
