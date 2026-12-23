//! Sources that move settings on their own: waves, chance, drawn steps, an
//! envelope and the eight macros. A route leads one of them to one thing on
//! some lanes, or out as a MIDI controller. Values follow from the position
//! alone, so playback, a seek and an exported file always agree.
const std = @import("std");
const music = @import("chrono");
const Mix = @import("motion.zig").Mix;
const Modulation = @This();

/// Saved by number. Append only.
pub const Source = enum(u8) {
    sine,
    triangle,
    saw,
    square,
    random,
    steps,
    envelope,
    macro1,
    macro2,
    macro3,
    macro4,
    macro5,
    macro6,
    macro7,
    macro8,

    /// Which macro this is, or null for something that moves by itself.
    pub fn macro(s: Source) ?u3 {
        const i = @backingInt(s);
        return if (i >= @backingInt(Source.macro1)) @intCast(i - @backingInt(Source.macro1)) else null;
    }
    pub fn name(s: Source) []const u8 {
        return ([_][]const u8{ "SINE", "TRIANGLE", "SAW", "SQUARE", "RANDOM", "STEPS", "ENVELOPE", "MACRO 1", "MACRO 2", "MACRO 3", "MACRO 4", "MACRO 5", "MACRO 6", "MACRO 7", "MACRO 8" })[@backingInt(s)];
    }
};
pub const Target = enum(u8) {
    off,
    density,
    thin,
    velocity,
    gate,
    degrees,
    octaves,
    rotate,
    hits,
    timing,
    cc,

    pub fn name(t: Target) []const u8 {
        return ([_][]const u8{ "OFF", "DENSITY", "THIN OUT", "VELOCITY", "NOTE LEN", "PITCH", "OCTAVE", "ROTATE", "HITS", "TIMING", "MIDI CC" })[@backingInt(t)];
    }
    /// How far a full depth reaches.
    pub fn span(t: Target) i32 {
        return switch (t) {
            .off => 0,
            .density, .thin, .gate => 100,
            .velocity => 64,
            .degrees => 14,
            .octaves => 3,
            .rotate => 15,
            .hits => 3,
            .timing => 100, // ticks of 240
            .cc => 127,
        };
    }
};
/// One period, in sixteenths.
pub const periods = [_]u16{ 1, 2, 4, 8, 16, 32, 64, 128, 256 };
pub const period_names = [_][]const u8{ "1/16", "1/8", "1 BEAT", "1/2 BAR", "1 BAR", "2 BARS", "4 BARS", "8 BARS", "16 BARS" };
pub const max_routes = 16;
pub const macros = 8;
pub const everyone: u16 = 0xffff;

pub const Route = struct {
    source: Source = .sine,
    target: Target = .off,
    lanes: u16 = everyone,
    depth: i8 = 50,
    period: u8 = 5,
    phase: u8 = 0, // sixteenths of the period
    smooth: u8 = 0, // percent, for sources that jump
    both: bool = true, // swings to both sides of the setting
    cc: u7 = 74,
    steps: [8]i8 = .{ 100, 0, 50, 0, 75, 0, 25, 0 },

    fn valid(r: *const Route) bool {
        for (r.steps) |v| if (v < -100 or v > 100) return false;
        return r.depth >= -100 and r.depth <= 100 and r.period < periods.len and r.phase < 16 and r.smooth <= 100 and r.cc < 120 and r.lanes != 0;
    }
    /// Whether the route can change anything right now.
    pub fn live(r: *const Route, knobs: *const [macros]u7) bool {
        if (r.target == .off or r.depth == 0) return false;
        // A controller always has a value, even at the bottom of its macro.
        return r.target == .cc or if (r.source.macro()) |m| knobs[m] != 0 else true;
    }
    pub fn reaches(r: *const Route, lane: usize) bool {
        return r.lanes >> @intCast(lane) & 1 != 0;
    }
    pub fn swings(r: *const Route) bool {
        return r.both and r.source != .envelope and r.source.macro() == null;
    }

    /// The source itself, from -1 or 0 to 1, at a place in ticks.
    pub fn wave(r: *const Route, knobs: *const [macros]u7, index: usize, tick: i64) f32 {
        if (r.source.macro()) |m| return @as(f32, @floatFromInt(knobs[m])) / 100;
        const period = @as(i64, periods[r.period]) * music.ticks_per_step;
        const at = tick + @divTrunc(period * r.phase, 16);
        const pass = @divFloor(at, period);
        const x = @as(f32, @floatFromInt(@mod(at, period))) / @as(f32, @floatFromInt(period));
        const v: f32 = switch (r.source) {
            .sine => @sin(x * std.math.tau),
            .triangle => 1 - 4 * @abs(@mod(x + 0.25, 1) - 0.5),
            .saw => 2 * x - 1,
            .square => if (x < 0.5) 1 else -1,
            .random => r.slide(x, roll(index, pass - 1), roll(index, pass)),
            .steps => {
                const pos = x * 8;
                const i: usize = @intFromFloat(@min(7, @floor(pos)));
                const now = @as(f32, @floatFromInt(r.steps[i])) / 100;
                const before = @as(f32, @floatFromInt(r.steps[(i + 7) % 8])) / 100;
                // Drawn values already say which side they are on.
                return r.slide(pos - @as(f32, @floatFromInt(i)), before, now);
            },
            .envelope => return (1 - x) * (1 - x),
            else => unreachable,
        };
        return if (r.both) v else (v + 1) / 2;
    }
    /// From the last value to this one, over the smoothed part of it.
    fn slide(r: *const Route, x: f32, before: f32, now: f32) f32 {
        const part = @as(f32, @floatFromInt(r.smooth)) / 100;
        if (x >= part) return now;
        const t = x / part;
        return before + (now - before) * t * t * (3 - 2 * t);
    }
    fn roll(index: usize, pass: i64) f32 {
        const r = music.random(@truncate(0x4d0d + index * 977), @truncate(@as(u64, @bitCast(pass))));
        return @as(f32, @floatFromInt(r % 2001)) / 1000 - 1;
    }
    /// How far the route moves its target there.
    pub fn amount(r: *const Route, knobs: *const [macros]u7, index: usize, tick: i64) i32 {
        const full: f32 = @floatFromInt(@as(i32, r.depth) * r.target.span());
        return @intFromFloat(@round(std.math.clamp(r.wave(knobs, index, tick), -1, 1) * full / 100));
    }
    /// The value of the MIDI controller there.
    pub fn control(r: *const Route, knobs: *const [macros]u7, index: usize, tick: i64) u7 {
        const v = std.math.clamp(r.wave(knobs, index, tick), -1, 1) * @as(f32, @floatFromInt(r.depth)) / 100;
        const x = if (r.swings()) 64 + v * 63 else if (r.depth < 0) 127 + v * 127 else v * 127;
        return @intFromFloat(std.math.clamp(@round(x), 0, 127));
    }
};

routes: [max_routes]Route = defaults,

/// The macros do something from the start, and nothing at all at zero.
const defaults: [max_routes]Route = blk: {
    @setEvalBranchQuota(10_000);
    var all: [max_routes]Route = @splat(.{});
    const drums: u16 = 0x8888;
    const tuned: u16 = ~drums;
    all[0] = .{ .source = .macro1, .target = .density, .depth = 60 };
    all[1] = .{ .source = .macro2, .target = .thin, .depth = 90 };
    all[2] = .{ .source = .macro3, .target = .velocity, .depth = 60 };
    all[3] = .{ .source = .macro4, .target = .gate, .depth = 100, .lanes = tuned };
    all[4] = .{ .source = .macro5, .target = .hits, .depth = 100, .lanes = drums };
    all[5] = .{ .source = .macro6, .target = .degrees, .depth = 50, .lanes = 0x1111 };
    all[6] = .{ .source = .macro7, .target = .rotate, .depth = 50, .lanes = drums };
    all[7] = .{ .source = .macro8, .target = .timing, .depth = 60, .lanes = tuned };
    break :blk all;
};

/// Whether any route acts on the notes of a lane.
pub fn touches(self: *const Modulation, knobs: *const [macros]u7, lane: usize) bool {
    for (&self.routes) |*r| if (r.target != .cc and r.live(knobs) and r.reaches(lane)) return true;
    return false;
}
/// Whether one of them can move a note over the edge of its step.
pub fn times(self: *const Modulation, knobs: *const [macros]u7, lane: usize) bool {
    for (&self.routes) |*r| if (r.target == .timing and r.live(knobs) and r.reaches(lane)) return true;
    return false;
}
/// Whether any controller has to be sent.
pub fn sends(self: *const Modulation) bool {
    for (&self.routes) |*r| if (r.target == .cc and r.depth != 0) return true;
    return false;
}
pub fn mix(self: *const Modulation, knobs: *const [macros]u7, lane: usize, tick: i64, m: *Mix) void {
    for (&self.routes, 0..) |*r, i| {
        if (r.target == .cc or !r.live(knobs) or !r.reaches(lane)) continue;
        const v = r.amount(knobs, i, tick);
        switch (r.target) {
            .off, .cc => unreachable,
            .density => m.density += v,
            .thin => m.thin += v,
            .velocity => m.velocity += v,
            .gate => m.gate += v,
            .degrees => m.degrees += v,
            .octaves => m.octaves += v,
            .rotate => m.rotate += v,
            .hits => m.hits += v,
            .timing => m.timing += v,
        }
    }
}

/// Controllers are looked at this often, eight times in a sixteenth.
pub const grain = music.ticks_per_step / 8;

/// Remembers what was sent, so a controller that rests stays silent.
pub const Sender = struct {
    // Include the destination. A steady macro still has to reach a newly
    // selected channel or controller.
    last: [max_routes][16][3]u8 = @splat(@splat(@splat(0))),

    pub fn forget(self: *Sender) void {
        self.* = .{};
    }
    /// The next controller that has changed, or null once all are current.
    pub fn next(self: *Sender, from: *usize, m: *const Modulation, knobs: *const [macros]u7, channels: *const [16]?u4, tick: i64) ?[3]u8 {
        while (from.* < max_routes * 16) : (from.* += 1) {
            const i = from.* / 16;
            const lane = from.* % 16;
            const r = &m.routes[i];
            if (r.target != .cc or r.depth == 0) {
                self.last[i] = @splat(@splat(0));
                from.* += 15 - lane;
                continue;
            }
            const last = &self.last[i][lane];
            if (channels[lane] == null or !r.reaches(lane)) {
                last.* = @splat(0);
                continue;
            }
            const data = [3]u8{ 0xb0 | @as(u8, channels[lane].?), r.cc, r.control(knobs, i, tick) };
            if (std.mem.eql(u8, last, &data)) continue;
            last.* = data;
            from.* += 1;
            return data;
        }
        return null;
    }
    /// The output was full. The value has to go out later.
    pub fn retry(self: *Sender, from: usize) void {
        self.last[(from - 1) / 16][(from - 1) % 16] = @splat(0);
    }
};

pub const Property = enum { source, target, depth, period, phase, smooth, cc };
pub const Edit = union(enum) {
    step: struct { route: u4, property: Property, delta: i16 },
    set: struct { route: u4, property: Property, value: i16 },
    lane: struct { route: u4, lane: u4 },
    lanes: struct { route: u4, mask: u16 },
    both: u4,
    draw: struct { route: u4, step: u3, value: i8 },
    clear: u4,
    reset,
};
pub fn value(self: *const Modulation, route: u4, p: Property) i16 {
    const r = &self.routes[route];
    return switch (p) {
        .source => @backingInt(r.source),
        .target => @backingInt(r.target),
        .depth => r.depth,
        .period => r.period,
        .phase => r.phase,
        .smooth => r.smooth,
        .cc => r.cc,
    };
}
fn put(r: *Route, p: Property, v: i16) void {
    switch (p) {
        .source => r.source = @fromBackingInt(@intCast(@mod(v, @as(i16, @typeInfo(Source).@"enum".field_names.len)))),
        .target => r.target = @fromBackingInt(@intCast(@mod(v, @as(i16, @typeInfo(Target).@"enum".field_names.len)))),
        .depth => r.depth = @intCast(std.math.clamp(v, -100, 100)),
        .period => r.period = @intCast(std.math.clamp(v, 0, periods.len - 1)),
        .phase => r.phase = @intCast(@mod(v, 16)),
        .smooth => r.smooth = @intCast(std.math.clamp(v, 0, 100)),
        .cc => r.cc = @intCast(std.math.clamp(v, 0, 119)),
    }
}
pub fn edit(self: *Modulation, e: Edit) void {
    switch (e) {
        .step => |s| put(&self.routes[s.route], s.property, self.value(s.route, s.property) + s.delta),
        .set => |s| put(&self.routes[s.route], s.property, s.value),
        .lane => |l| {
            const r = &self.routes[l.route];
            const bit = @as(u16, 1) << l.lane;
            // The first choice after everyone is that lane alone.
            r.lanes = if (r.lanes == everyone) bit else r.lanes ^ bit;
            if (r.lanes == 0) r.lanes = everyone;
        },
        .lanes => |l| self.routes[l.route].lanes = if (l.mask == 0) everyone else l.mask,
        .both => |i| self.routes[i].both = !self.routes[i].both,
        .draw => |d| self.routes[d.route].steps[d.step] = std.math.clamp(d.value, -100, 100),
        .clear => |i| self.routes[i] = .{},
        .reset => self.* = .{},
    }
}

const route_size = 18;
pub const size = route_size * max_routes;
pub fn encode(self: *const Modulation, bytes: *[size]u8) void {
    for (&self.routes, 0..) |*r, i| {
        const b = bytes[i * route_size ..][0..route_size];
        b[0] = @backingInt(r.source);
        b[1] = @backingInt(r.target);
        std.mem.writeInt(u16, b[2..4], r.lanes, .little);
        b[4] = @bitCast(r.depth);
        b[5] = r.period;
        b[6] = r.phase;
        b[7] = r.smooth;
        b[8] = @intFromBool(r.both);
        b[9] = r.cc;
        for (r.steps, b[10..18]) |v, *byte| byte.* = @bitCast(v);
    }
}
pub fn decode(bytes: *const [size]u8) ?Modulation {
    var self = Modulation{};
    for (&self.routes, 0..) |*r, i| {
        const b = bytes[i * route_size ..][0..route_size];
        if (b[0] >= @typeInfo(Source).@"enum".field_names.len or b[1] >= @typeInfo(Target).@"enum".field_names.len or b[8] > 1 or b[9] > 127) return null;
        r.* = .{
            .source = @fromBackingInt(b[0]),
            .target = @fromBackingInt(b[1]),
            .lanes = std.mem.readInt(u16, b[2..4], .little),
            .depth = @bitCast(b[4]),
            .period = b[5],
            .phase = b[6],
            .smooth = b[7],
            .both = b[8] == 1,
            .cc = @intCast(b[9]),
        };
        for (&r.steps, b[10..18]) |*v, byte| v.* = @bitCast(byte);
        if (!r.valid()) return null;
    }
    return self;
}

const still: [macros]u7 = @splat(0);

test "every source stays in its range and repeats with its period" {
    const expect = std.testing.expect;
    for (0..7) |s| for ([_]bool{ true, false }) |both| for ([_]u8{ 0, 40, 100 }) |smooth| {
        const r = Route{ .source = @fromBackingInt(@intCast(s)), .target = .density, .both = both, .smooth = smooth, .period = 4, .phase = 3 };
        for (0..600) |i| {
            const tick = @as(i64, @intCast(i)) * 37 - 9000;
            const v = r.wave(&still, 2, tick);
            try expect(v <= 1.0001 and v >= (if (both) @as(f32, -1.0001) else -0.0001));
            if (r.source != .random) try std.testing.expectApproxEqAbs(v, r.wave(&still, 2, tick + 16 * 240), 0.001);
        }
    };
}

test "macros rest at zero, and a route reaches only its lanes" {
    const expect = std.testing.expect;
    const equal = std.testing.expectEqual;
    const m = Modulation{};
    for (0..16) |lane| try expect(!m.touches(&still, lane));
    try expect(!m.sends());
    var knobs = still;
    knobs[5] = 100;
    try expect(m.touches(&knobs, 0) and !m.touches(&knobs, 1));
    var out = Mix{};
    m.mix(&knobs, 0, 0, &out);
    try equal(7, out.degrees);
    var n = m;
    n.edit(.{ .lane = .{ .route = 0, .lane = 3 } });
    try equal(8, n.routes[0].lanes);
    n.edit(.{ .lane = .{ .route = 0, .lane = 3 } });
    try equal(everyone, n.routes[0].lanes);
}

test "a controller is sent when it changes, once for each channel" {
    const equal = std.testing.expectEqual;
    var m = Modulation{};
    m.routes[8] = .{ .source = .macro1, .target = .cc, .depth = 100, .lanes = 3, .cc = 20 };
    var channels: [16]?u4 = @splat(null);
    channels[0] = 0;
    channels[1] = 5;
    var knobs = still;
    var sender = Sender{};
    var at: usize = 0;
    try equal([3]u8{ 0xb0, 20, 0 }, sender.next(&at, &m, &knobs, &channels, 0).?);
    try equal([3]u8{ 0xb5, 20, 0 }, sender.next(&at, &m, &knobs, &channels, 0).?);
    try equal(null, sender.next(&at, &m, &knobs, &channels, 0));
    at = 0;
    try equal(null, sender.next(&at, &m, &knobs, &channels, 99));
    knobs[0] = 100;
    at = 0;
    try equal([3]u8{ 0xb0, 20, 127 }, sender.next(&at, &m, &knobs, &channels, 99).?);
    channels[0] = 7;
    at = 0;
    try equal([3]u8{ 0xb7, 20, 127 }, sender.next(&at, &m, &knobs, &channels, 99).?);
    m.routes[8].cc = 21;
    at = 0;
    try equal([3]u8{ 0xb7, 21, 127 }, sender.next(&at, &m, &knobs, &channels, 99).?);
    // A full output asks again.
    sender.retry(at);
    at = 0;
    try equal([3]u8{ 0xb7, 21, 127 }, sender.next(&at, &m, &knobs, &channels, 99).?);
    m.routes[8].depth = -100;
    try equal(0, m.routes[8].control(&knobs, 8, 0));
    m.routes[8] = .{ .source = .square, .target = .cc, .depth = 100, .period = 4 };
    try equal(127, m.routes[8].control(&knobs, 8, 0));
    try equal(1, m.routes[8].control(&knobs, 8, 8 * 240));
}

test "modulation edits stay in range and survive the save format" {
    const equal = std.testing.expectEqual;
    var m = Modulation{};
    for (0..4000) |i| {
        const r = music.random(2, @intCast(i));
        const route: u4 = @truncate(r);
        const v: i16 = @as(i8, @bitCast(@as(u8, @truncate(r >> 8))));
        const p: Property = @fromBackingInt(@intCast((r >> 4) % 7));
        m.edit(switch (r >> 16 & 7) {
            0, 1 => .{ .step = .{ .route = route, .property = p, .delta = v } },
            2 => .{ .set = .{ .route = route, .property = p, .value = v * 3 } },
            3 => .{ .lane = .{ .route = route, .lane = @truncate(r >> 20) } },
            4 => .{ .both = route },
            5 => .{ .draw = .{ .route = route, .step = @truncate(r >> 20), .value = @intCast(v) } },
            6 => .{ .clear = route },
            else => .{ .lanes = .{ .route = route, .mask = @truncate(r >> 3) } },
        });
        var bytes: [size]u8 = undefined;
        m.encode(&bytes);
        try equal(m, decode(&bytes).?);
    }
    var bytes: [size]u8 = undefined;
    (Modulation{}).encode(&bytes);
    for ([_]usize{ 0, 1, 4, 5, 6, 7, 8, 9, 12 }) |i| {
        const old = bytes[i];
        bytes[i] = 125;
        try equal(null, decode(&bytes));
        bytes[i] = old;
    }
}
