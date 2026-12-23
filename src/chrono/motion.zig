//! How one lane moves through time: a speed of its own, a pitch loop and an
//! accent loop that run against its rhythm, a rhythm from two Euclidean
//! generators, and up to sixteen small variations it takes turns with.
//! Nothing here is ever unrolled. Each question is answered from the step
//! number, so loops that meet again after hours cost no memory.
const std = @import("std");
const Motion = @This();

/// Saved by number. Append only.
pub const rates = [_]struct { num: u8, den: u8, name: []const u8 }{
    .{ .num = 1, .den = 4, .name = "1/4" },
    .{ .num = 1, .den = 3, .name = "1/3" },
    .{ .num = 1, .den = 2, .name = "1/2" },
    .{ .num = 2, .den = 3, .name = "2/3" },
    .{ .num = 3, .den = 4, .name = "3/4" },
    .{ .num = 1, .den = 1, .name = "1X" },
    .{ .num = 4, .den = 3, .name = "4/3" },
    .{ .num = 3, .den = 2, .name = "3/2" },
    .{ .num = 2, .den = 1, .name = "2X" },
    .{ .num = 3, .den = 1, .name = "3X" },
    .{ .num = 4, .den = 1, .name = "4X" },
};
pub const unity = 5;
pub const max_loop = 16;
pub const max_turns = 16;

/// `pulses` hits spread as evenly as whole steps allow, the first one on
/// step zero, then turned to the right.
pub fn spread(pulses: i64, len: i64, rotate: i64, i: i64) bool {
    const k = std.math.clamp(pulses, 0, len);
    return @mod(@mod(i - rotate, len) * k, len) < k;
}

pub const Op = enum(u2) {
    either, // A or B
    both, // only where they meet
    differ, // only where they do not
    without, // A, less the steps of B
    pub fn name(self: Op) []const u8 {
        return ([_][]const u8{ "A OR B", "A AND B", "A XOR B", "A - B" })[@backingInt(self)];
    }
};
/// Two generators and how they meet. Off, the lane keeps its own rhythm.
pub const Euclid = packed struct(u64) {
    on: bool = false,
    op: Op = .either,
    a: u7 = 5,
    a_rotate: u6 = 0,
    b: u7 = 0,
    b_rotate: u6 = 0,
    reserved: u35 = 0,

    fn valid(e: Euclid) bool {
        return e.reserved == 0 and e.a <= 64 and e.b <= 64;
    }
    pub const Row = enum { a, b, out };
    /// Extra pulses on A come from cycles and modulation.
    pub fn hit(e: Euclid, row: Row, len: u8, i: i64, extra: i8) bool {
        const a = spread(@as(i64, e.a) + if (e.a == 0) 0 else extra, len, e.a_rotate, i);
        const b = spread(e.b, len, e.b_rotate, i);
        return switch (row) {
            .a => a,
            .b => b,
            .out => switch (e.op) {
                .either => a or b,
                .both => a and b,
                .differ => a != b,
                .without => a and !b,
            },
        };
    }
    pub fn mask(e: Euclid, len: u8, extra: i8) u64 {
        var bits: u64 = 0;
        for (0..len) |i| if (e.hit(.out, len, @intCast(i), extra)) {
            bits |= @as(u64, 1) << @intCast(i);
        };
        return bits;
    }
};

/// What one pass of the loop does differently. All zero changes nothing.
pub const Turn = packed struct(u64) {
    rest: bool = false,
    fill: bool = false,
    degrees: i5 = 0,
    rotate: i5 = 0,
    hits: u2 = 0,
    density: i8 = 0,
    gate: i8 = 0,
    velocity: i8 = 0,
    reserved: u26 = 0,

    fn valid(t: Turn) bool {
        for ([_]Change{ .degrees, .rotate, .density, .gate, .velocity }) |c| if (@abs(@as(i16, t.get(c))) > c.max()) return false;
        return t.reserved == 0;
    }
    pub fn get(t: Turn, c: Change) i8 {
        return switch (c) {
            .rest => @intFromBool(t.rest),
            .fill => @intFromBool(t.fill),
            .degrees => t.degrees,
            .rotate => t.rotate,
            .density => t.density,
            .gate => t.gate,
            .velocity => t.velocity,
            .hits => t.hits,
        };
    }
    fn set(t: *Turn, c: Change, raw: i8) void {
        const v = std.math.clamp(raw, c.min(), c.max());
        switch (c) {
            .rest => t.rest = v != 0,
            .fill => t.fill = v != 0,
            .degrees => t.degrees = @intCast(v),
            .rotate => t.rotate = @intCast(v),
            .density => t.density = v,
            .gate => t.gate = v,
            .velocity => t.velocity = v,
            .hits => t.hits = @intCast(v),
        }
    }
};
pub const Change = enum {
    density,
    degrees,
    velocity,
    gate,
    rotate,
    hits,
    fill,
    rest,
    pub fn max(c: Change) i8 {
        return switch (c) {
            .rest, .fill => 1,
            .degrees => 14,
            .rotate => 15,
            .density, .gate => 100,
            .velocity => 64,
            .hits => 3,
        };
    }
    pub fn min(c: Change) i8 {
        return switch (c) {
            .rest, .fill, .hits => 0,
            else => -c.max(),
        };
    }
};

/// Everything that bends one step of one lane, from a cycle and from every
/// modulation route at once.
pub const Mix = struct {
    rest: bool = false,
    fill: bool = false,
    degrees: i32 = 0,
    octaves: i32 = 0,
    rotate: i32 = 0,
    density: i32 = 0,
    velocity: i32 = 0,
    gate: i32 = 0,
    hits: i32 = 0,
    thin: i32 = 0,
    timing: i32 = 0,

    pub fn add(m: *Mix, t: Turn) void {
        m.rest = m.rest or t.rest;
        m.fill = m.fill or t.fill;
        m.degrees += t.degrees;
        m.rotate += t.rotate;
        m.density += t.density;
        m.velocity += t.velocity;
        m.gate += t.gate;
        m.hits += t.hits;
    }
};

rate: u8 = unity,
/// Pitches come from the first steps of the loop only, over and over.
pitch: u8 = 0,
/// Accents spread over a length of their own.
accent: u8 = 0,
accents: u8 = 2,
depth: u8 = 60,
euclid: Euclid = .{},
/// Passes before the variations begin again. One means there are none.
count: u8 = 1,
turns: [max_turns]Turn = @splat(.{}),

/// Whether the notes need a second look after the rhythm was chosen.
pub fn active(self: *const Motion) bool {
    return self.rate != unity or self.pitch != 0 or self.accent != 0 or self.count > 1;
}
pub fn speed(self: *const Motion) []const u8 {
    return rates[self.rate].name;
}
pub fn clocked(self: *const Motion) bool {
    return self.rate != unity;
}
/// Which variation a step belongs to, counted in passes of the lane.
pub fn turn(self: *const Motion, local: i64, len: i64) usize {
    return @intCast(@mod(@divFloor(local, len), self.count));
}
/// The lane's own step for a step of the host, both from the loop's start.
pub fn inner(self: *const Motion, local: i64) i64 {
    const r = rates[self.rate];
    return @divFloor(local * r.num, r.den);
}
/// Where a place in the lane falls in time, in ticks from the loop's start.
pub fn outer(self: *const Motion, ticks: i64) i64 {
    const r = rates[self.rate];
    return @divFloor(ticks * r.den, r.num);
}
/// What an accent loop adds to the velocity of a step.
pub fn stress(self: *const Motion, local: i64) i32 {
    if (self.accent == 0) return 0;
    const by = @divTrunc(@as(i32, self.depth) * 30, 100);
    return if (spread(self.accents, self.accent, 0, local)) by else -by;
}

/// Steps of the host to write out for a lane of this length. The whole
/// pattern, since the chords can change under a short lane, unless the lane
/// has a length that would not come out even there.
pub fn whole(self: *const Motion, len: u8, room: u8) u8 {
    // Loops against the rhythm have no end worth waiting for.
    if (self.pitch != 0 or self.accent != 0) return room;
    const r = rates[self.rate];
    const steps = @as(u32, len) * self.count * r.den;
    if (steps % r.num != 0) return room;
    const period = steps / r.num;
    return if (period >= room or room % period == 0) room else @intCast(period);
}

pub const Property = enum { rate, pitch, accent, accents, depth, op, a, a_rotate, b, b_rotate, count };
pub const Edit = union(enum) {
    step: struct { property: Property, delta: i8 },
    set: struct { property: Property, value: u8 },
    euclid,
    turn: struct { index: u4, change: Change, value: i8 },
    clear_turns,
    reset,
};
fn limits(p: Property) struct { lo: u8, hi: u8 } {
    return switch (p) {
        .rate => .{ .lo = 0, .hi = rates.len - 1 },
        .pitch, .accent => .{ .lo = 0, .hi = max_loop },
        .accents => .{ .lo = 1, .hi = max_loop },
        .depth => .{ .lo = 0, .hi = 100 },
        .op => .{ .lo = 0, .hi = 3 },
        .a, .b => .{ .lo = 0, .hi = 64 },
        .a_rotate, .b_rotate => .{ .lo = 0, .hi = 63 },
        .count => .{ .lo = 1, .hi = max_turns },
    };
}
pub fn value(self: *const Motion, p: Property) u8 {
    return switch (p) {
        .rate => self.rate,
        .pitch => self.pitch,
        .accent => self.accent,
        .accents => self.accents,
        .depth => self.depth,
        .op => @backingInt(self.euclid.op),
        .a => self.euclid.a,
        .a_rotate => self.euclid.a_rotate,
        .b => self.euclid.b,
        .b_rotate => self.euclid.b_rotate,
        .count => self.count,
    };
}
fn put(self: *Motion, p: Property, raw: i16) void {
    const l = limits(p);
    // A list goes round. A number stops at its ends.
    const v: u8 = if (p == .op) @intCast(@mod(raw, 4)) else @intCast(std.math.clamp(raw, l.lo, l.hi));
    switch (p) {
        .rate => self.rate = v,
        .pitch => self.pitch = v,
        .accent => self.accent = v,
        .accents => self.accents = v,
        .depth => self.depth = v,
        .op => self.euclid.op = @fromBackingInt(@as(u2, @intCast(v))),
        .a => self.euclid.a = @intCast(v),
        .a_rotate => self.euclid.a_rotate = @intCast(v),
        .b => self.euclid.b = @intCast(v),
        .b_rotate => self.euclid.b_rotate = @intCast(v),
        .count => self.count = v,
    }
}
pub fn edit(self: *Motion, e: Edit) void {
    switch (e) {
        .step => |s| self.put(s.property, @as(i16, self.value(s.property)) + s.delta),
        .set => |s| self.put(s.property, s.value),
        .euclid => self.euclid.on = !self.euclid.on,
        .turn => |t| {
            self.turns[t.index].set(t.change, t.value);
            // Drawing beyond the last pass asks for more of them.
            if (self.turns[t.index].get(t.change) != 0) self.count = @max(2, self.count, @as(u8, t.index) + 1);
        },
        .clear_turns => {
            self.turns = @splat(.{});
            self.count = 1;
        },
        .reset => self.* = .{},
    }
}

const head = 14;
pub const max_size = head + 8 * max_turns;
pub fn encode(self: *const Motion, bytes: []u8) usize {
    var n: usize = self.count;
    for (self.turns, 1..) |t, i| if (!std.meta.eql(t, Turn{})) {
        n = @max(n, i);
    };
    bytes[0..head].* = .{ self.rate, self.pitch, self.accent, self.accents, self.depth, self.count } ++ @as([8]u8, @splat(0));
    std.mem.writeInt(u64, bytes[6..14], @as(u64, @bitCast(self.euclid)) | @as(u64, n - 1) << 60, .little);
    for (self.turns[0..n], 0..) |t, i| std.mem.writeInt(u64, bytes[head + i * 8 ..][0..8], @bitCast(t), .little);
    return head + n * 8;
}
/// Reads one lane and says how long it was.
pub fn decode(self: *Motion, bytes: []const u8) ?usize {
    if (bytes.len < head) return null;
    const word = std.mem.readInt(u64, bytes[6..14], .little);
    const n: usize = @intCast((word >> 60) + 1);
    self.* = .{ .rate = bytes[0], .pitch = bytes[1], .accent = bytes[2], .accents = bytes[3], .depth = bytes[4], .count = bytes[5], .euclid = @bitCast(word & ~(@as(u64, 15) << 60)) };
    for ([_]Property{ .rate, .pitch, .accent, .accents, .depth, .count }) |p| {
        const l = limits(p);
        if (self.value(p) < l.lo or self.value(p) > l.hi) return null;
    }
    if (!self.euclid.valid() or self.count > n or bytes.len < head + n * 8) return null;
    for (self.turns[0..n], 0..) |*t, i| {
        t.* = @bitCast(std.mem.readInt(u64, bytes[head + i * 8 ..][0..8], .little));
        if (!t.valid()) return null;
    }
    return head + n * 8;
}

test "pulses spread evenly, and two generators meet in four ways" {
    const equal = std.testing.expectEqual;
    var e = Euclid{ .a = 3 };
    try equal(0b01001001, e.mask(8, 0)); // the tresillo
    e.a_rotate = 1;
    try equal(0b10010010, e.mask(8, 0));
    for (1..65) |len| for (0..len + 1) |k| {
        e = .{ .a = @intCast(k) };
        try equal(k, @popCount(e.mask(@intCast(len), 0)));
        try equal(k > 0, e.hit(.a, @intCast(len), 0, 0));
    };
    e = .{ .a = 4, .b = 3 };
    const a: u64 = 0x1111;
    const b = (Euclid{ .a = 3 }).mask(16, 0);
    const wanted = [4]u64{ a | b, a & b, a ^ b, a & ~b };
    for (wanted, 0..) |want, i| {
        e.op = @fromBackingInt(@as(u2, @intCast(i)));
        try equal(want, e.mask(16, 0));
    }
    // More pulses are asked of A, and none can push it past its length.
    e = .{ .a = 4 };
    try equal(7, @popCount(e.mask(16, 3)));
    try equal(16, @popCount(e.mask(16, 100)));
    try equal(0, e.mask(16, -100));
}

test "a lane's own steps and the host's line up in both directions" {
    for (0..rates.len) |r| {
        const m = Motion{ .rate = @intCast(r) };
        for (0..200) |i| {
            const step = m.inner(@as(i64, @intCast(i)) - 100);
            // The step that is due has begun, and the next one has not.
            try std.testing.expect(m.outer(step * 240) <= (@as(i64, @intCast(i)) - 100) * 240);
            try std.testing.expect(m.outer((step + 1) * 240) > (@as(i64, @intCast(i)) - 100) * 240);
        }
    }
}

test "motion edits stay in range and survive the save format" {
    const equal = std.testing.expectEqual;
    const music = @import("chrono");
    var m = Motion{};
    for (0..4000) |i| {
        const r = music.random(1, @intCast(i));
        const p: Property = @fromBackingInt(@intCast(r % 11));
        const v: i8 = @bitCast(@as(u8, @truncate(r >> 8)));
        m.edit(switch (r >> 16 & 7) {
            0, 1 => .{ .step = .{ .property = p, .delta = v } },
            2 => .{ .set = .{ .property = p, .value = @bitCast(v) } },
            3 => .euclid,
            7 => if (i % 40 == 0) .reset else .clear_turns,
            else => .{ .turn = .{ .index = @truncate(r >> 20), .change = @fromBackingInt(@intCast((r >> 24) % 8)), .value = v } },
        });
        var bytes: [max_size]u8 = undefined;
        const n = m.encode(&bytes);
        var back = Motion{};
        try equal(n, back.decode(bytes[0..n]).?);
        try equal(m, back);
        try equal(null, back.decode(bytes[0 .. n - 1]));
    }
    var bytes: [max_size]u8 = undefined;
    const n = (Motion{}).encode(&bytes);
    for ([_]usize{ 0, 1, 2, 4, 5 }) |i| {
        const old = bytes[i];
        bytes[i] = 200;
        try equal(null, m.decode(bytes[0..n]));
        bytes[i] = old;
    }
}
