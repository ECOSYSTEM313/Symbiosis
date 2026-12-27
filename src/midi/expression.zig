//! MIDI member channels and per-note gestures. Clips own bounded point pools.
//! Playback consumes immutable copies without allocating or taking a lock.
const std = @import("std");
const flow = @import("flow.zig");

pub const Zone = packed struct(u16) {
    mode: enum(u2) { off, lower, upper } = .off,
    members: u4 = 15,
    range: u7 = 48,
    reserved: u3 = 0,

    pub fn manager(z: Zone) u4 {
        return if (z.mode == .upper) 15 else 0;
    }
    pub fn channel(z: Zone, index: u4) u4 {
        return if (z.mode == .upper) 14 - index else 1 + index;
    }
    pub fn has(z: Zone, ch: u4) bool {
        const distance = z.manager() ^ ch;
        return z.mode != .off and distance != 0 and distance <= z.members;
    }
    pub fn mask(z: Zone) u16 {
        var bits: u16 = @as(u16, 1) << z.manager();
        for (0..z.members) |i| bits |= @as(u16, 1) << z.channel(@intCast(i));
        return bits;
    }
};

/// Zero ID is the ordinary lane-wide MIDI protocol.
pub const Member = packed struct(u32) {
    id: u21 = 0,
    channel: u4 = 0,
    range: u7 = 48,
    pub fn nativeId(m: Member) i32 {
        return if (m.id == 0) -1 else m.id;
    }
};
pub const Axis = enum(u2) {
    pitch,
    pressure,
    timbre,
    slide,
    pub fn number(axis: Axis) u8 {
        return switch (axis) {
            .pitch => flow.bend,
            .pressure => flow.pressure,
            .timbre => 74,
            .slide => 73,
        };
    }
    pub fn of(n: u8) ?Axis {
        return switch (n) {
            flow.bend => .pitch,
            flow.pressure => .pressure,
            74 => .timbre,
            73 => .slide,
            else => null,
        };
    }
    pub fn unit(axis: Axis, value: f32) u14 {
        return @intFromFloat(@round(if (axis == .pitch) 8192 + std.math.clamp(value, -1, 1) * @as(f32, if (value > 0) 8191 else 8192) else std.math.clamp(value, 0, 1) * 16383));
    }
    pub fn valueAt(axis: Axis, v: u14) f32 {
        const x: f32 = @floatFromInt(v);
        return if (axis == .pitch) (x - 8192) / @as(f32, if (v > 8192) 8191 else 8192) else x / 16383;
    }
};
pub const axes = std.enums.values(Axis);
pub const Point = packed struct(u32) { at: u16, axis: Axis, value: u14 };
pub const last = std.math.maxInt(u16);
pub const limit = 16;
pub const Gesture = struct {
    member: Member = .{},
    release: u7 = 0,
    count: u8 = 0,
    data: [limit]Point = @splat(.{ .at = 0, .axis = .pitch, .value = 8192 }),

    pub fn points(g: *const Gesture) []const Point {
        return g.data[0..g.count];
    }
    pub fn fraction(tick: f64, duration: f64) u16 {
        return @intFromFloat(@round(std.math.clamp(tick / @max(1, duration), 0, 1) * last));
    }
    /// The same movement in a note of another length: a shorter one ends where it is by
    /// then, and in a longer one it stays there.
    pub fn over(g: *const Gesture, was: f64, now: f64) Gesture {
        var x = Gesture{ .member = g.member, .release = g.release };
        for (axes) |axis| {
            var cut = false;
            for (g.points()) |p| if (p.axis == axis) {
                const tick = @as(f64, @floatFromInt(p.at)) / last * was;
                if (tick > now) cut = true else x.put(.{ .axis = axis, .at = fraction(tick, now), .value = p.value });
            };
            if (cut) x.put(.{ .axis = axis, .at = last, .value = axis.unit(g.at(axis, fraction(now, was))) });
        }
        return x;
    }
    pub fn at(g: *const Gesture, axis: Axis, pos: u16) f32 {
        var prev: ?Point = null;
        for (g.points()) |p| if (p.axis == axis) {
            if (p.at > pos) {
                const a = prev orelse return 0;
                const x = axis.valueAt(a.value);
                const u = @as(f32, @floatFromInt(pos - a.at)) / @as(f32, @floatFromInt(p.at - a.at));
                return x + (axis.valueAt(p.value) - x) * u;
            }
            prev = p;
        };
        return if (prev) |p| axis.valueAt(p.value) else 0;
    }
    pub fn remove(g: *Gesture, i: usize) void {
        g.count -= 1;
        std.mem.copyForwards(Point, g.data[i..g.count], g.data[i + 1 .. g.count + 1]);
        g.data[g.count] = (Gesture{}).data[0];
    }
    pub fn clear(g: *Gesture, axis: Axis) void {
        var i: usize = g.count;
        while (i > 0) {
            i -= 1;
            if (g.data[i].axis == axis) g.remove(i);
        }
    }
    pub fn put(g: *Gesture, point: Point) void {
        for (g.data[0..g.count]) |*p| if (p.axis == point.axis and p.at == point.at) {
            p.* = point;
            return;
        };
        if (g.count == limit) g.remove(least(g.points()));
        var i: usize = g.count;
        while (i > 0 and g.data[i - 1].at > point.at) : (i -= 1) g.data[i] = g.data[i - 1];
        g.data[i] = point;
        g.count += 1;
    }
};

/// Keep the ends and the largest bends of each curve when input is dense.
/// The area of a point's triangle measures the error incurred by removing it.
fn least(points: anytype) usize {
    var prev: [4]?usize = @splat(null);
    var before: [4]?usize = @splat(null);
    var best: usize = 0;
    var area: u64 = std.math.maxInt(u64);
    for (points, 0..) |p, i| {
        const axis = @backingInt(p.axis);
        if (before[axis]) |k| {
            const a = points[k];
            const j = prev[axis].?;
            const b = points[j];
            const error_area = @abs((@as(i64, b.value) - a.value) * (p.at - a.at) - (@as(i64, p.value) - a.value) * (b.at - a.at));
            if (error_area < area) {
                area = error_area;
                best = j;
            }
        }
        before[axis] = prev[axis];
        prev[axis] = i;
    }
    return best;
}

/// Incoming times stay in ticks until the key has been released.
pub const Capture = struct {
    const Sample = struct { at: u32, axis: Axis, value: u14 };
    samples: [limit + 1]Sample = undefined,
    count: usize = 0,
    pub fn add(c: *Capture, tick: f64, axis: Axis, value: f32) void {
        const pos: u32 = @intFromFloat(@round(std.math.clamp(tick, 0, std.math.maxInt(u32))));
        const at = if (c.count == 0) pos else @max(pos, c.samples[c.count - 1].at);
        var k = c.count;
        while (k > 0) {
            k -= 1;
            const p = &c.samples[k];
            if (p.at < at) break;
            if (p.axis == axis) {
                p.value = axis.unit(value);
                return;
            }
        }
        c.samples[c.count] = .{ .axis = axis, .at = at, .value = axis.unit(value) };
        c.count += 1;
        if (c.count <= limit) return;
        const i = least(c.samples[0..c.count]);
        c.count -= 1;
        std.mem.copyForwards(Sample, c.samples[i..c.count], c.samples[i + 1 .. c.count + 1]);
    }
    pub fn finish(c: *const Capture, member: Member, duration: f64, release: u7) Gesture {
        var g = Gesture{ .member = member, .release = release };
        for (c.samples[0..c.count]) |p| g.put(.{ .axis = p.axis, .at = Gesture.fraction(@floatFromInt(p.at), duration), .value = p.value });
        return g;
    }
};

test "MPE captures dense gestures with independent axes and preserves endpoints" {
    var c = Capture{};
    for (0..101) |i| for (axes) |a| {
        const t: f32 = @floatFromInt(i);
        c.add(t, a, if (a == .pitch) t / 50 - 1 else t / 100);
    };
    const g = c.finish(.{ .id = 2, .channel = 1 }, 100, 70);
    try std.testing.expectEqual(limit, g.count);
    for (axes) |a| {
        try std.testing.expectApproxEqAbs(@as(f32, 1), g.at(a, last), 0.0002);
        try std.testing.expectApproxEqAbs(@as(f32, if (a == .pitch) 0 else 0.5), g.at(a, last / 2), 0.001);
    }
}

/// Clip storage is a bounded pool. Notes can share a slice after a duplicate.
/// Edits append a replacement, never mutating an older slice in place.
pub const Stored = struct {
    member: Member = .{},
    release: u7 = 0,
    first: u16 = 0,
    count: u8 = 0,

    pub fn points(x: Stored, pool: *const Bank) []const Point {
        return pool.data[x.first..][0..x.count];
    }
    pub fn read(x: Stored, pool: *const Bank) Gesture {
        var g = Gesture{ .member = x.member, .release = x.release, .count = x.count };
        @memcpy(g.data[0..x.count], x.points(pool));
        return g;
    }
};
pub const Bank = struct {
    pub const room = 4096;
    data: [room]Point = undefined,
    used: u16 = 0,

    /// Editor thread. The audio thread reads only immutable copies.
    pub fn put(b: *Bank, notes: anytype, ref: *Stored, g: *const Gesture) bool {
        if (g.count != 0) for (notes) |*n| {
            const old = n.expression;
            if (&n.expression == ref or old.count != g.count or !std.mem.eql(Point, old.points(b), g.points())) continue;
            ref.* = .{ .member = g.member, .release = g.release, .first = old.first, .count = g.count };
            return true;
        };
        if (b.used + g.count > room and !b.reclaim(notes, ref, g.count)) return false;
        ref.* = .{ .member = g.member, .release = g.release, .first = if (g.count == 0) 0 else b.used, .count = g.count };
        @memcpy(b.data[b.used..][0..g.count], g.points());
        b.used += g.count;
        return true;
    }
    /// Repack only when full. Compute the entire relocation first so a
    /// rejected edit leaves both references and old data untouched.
    fn reclaim(b: *Bank, notes: anytype, skip: *Stored, need: u8) bool {
        var fresh = Bank{};
        const none = std.math.maxInt(u16);
        var moved: [room]u16 = @splat(none);
        for (notes) |*n| {
            const x = &n.expression;
            if (x == skip or x.count == 0 or moved[x.first] != none) continue;
            if (fresh.used + x.count + need > room) return false;
            moved[x.first] = fresh.used;
            @memcpy(fresh.data[fresh.used..][0..x.count], x.points(b));
            fresh.used += x.count;
        }
        for (notes) |*n| {
            const x = &n.expression;
            if (x != skip and x.count > 0) x.first = moved[x.first];
        }
        b.* = fresh;
        return true;
    }
};

test "MPE gesture storage rejects overflow and reclaims replaced notes without stale references" {
    const Note = struct { expression: Stored = .{} };
    var notes: [Bank.room / limit + 1]Note = @splat(.{});
    var pool = Bank{};
    var g = Gesture{ .member = .{ .id = 1, .channel = 4 }, .count = limit };
    for (&g.data, 0..) |*p, i| p.* = .{ .axis = .pitch, .at = @intCast(i), .value = 0 };
    for (notes[0 .. notes.len - 1], 0..) |*n, i| {
        g.data[0].value = @intCast(i);
        try std.testing.expect(pool.put(notes[0..i], &n.expression, &g));
    }
    try std.testing.expectEqual(Bank.room, pool.used);
    g.data[0].value = 8192;
    try std.testing.expect(!pool.put(&notes, &notes[notes.len - 1].expression, &g));
    try std.testing.expectEqual(0, notes[notes.len - 1].expression.count);
    // A copy can share storage. An independent edit needs a free slice.
    notes[notes.len - 1] = notes[0];
    try std.testing.expect(!pool.put(&notes, &notes[0].expression, &g));
    notes[1] = .{};
    try std.testing.expect(pool.put(&notes, &notes[0].expression, &g));
    try std.testing.expectEqual(8192, notes[0].expression.points(&pool)[0].value);
    try std.testing.expectEqual(0, notes[notes.len - 1].expression.points(&pool)[0].value);
    for (notes[2 .. notes.len - 1], 2..) |n, i| try std.testing.expectEqual(i, n.expression.points(&pool)[0].value);
}
