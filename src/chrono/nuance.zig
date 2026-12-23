//! Small, non-destructive changes to one lane: timing, accents, soft extra
//! notes and a little drift. The written loop never changes. Every choice is
//! a function of the seed and the step, so a seek, an export and a second
//! listen agree. `stage.zig` applies them.
const std = @import("std");
const Nuance = @This();

/// Saved by number. Append only.
pub const Tool = enum(u4) { nudge, human, groove, accent, ghost, connect, chop, strum, slice, drift };
pub const count = @typeInfo(Tool).@"enum".field_names.len;
/// Nudge goes both ways, in percent of a sixteenth.
pub const max_nudge = 45;

pub const Human = enum(u3) { both, time, level };
pub const Groove = enum(u3) { mpc54, mpc58, mpc62, mpc66, late, push, pull };
pub const Accent = enum(u3) { beat, back, off, rise, fall, wave, clave };
pub const Strum = enum(u3) { up, down, alt };
pub const Slice = enum(u3) { swap, repeat, reverse, rotate };
pub const Drift = enum(u3) { run, held };
pub const chops = [4]u8{ 2, 3, 4, 6 };

/// Whether the lane plays plain for comparison. The settings stay.
off: bool = false,
amount: [count]i8 = @splat(0),
mode: [count]u3 = @splat(0),
/// The loop that Drift stays on once it is held.
cycle: u7 = 0,

pub fn max(tool: Tool) i8 {
    return switch (tool) {
        .nudge => max_nudge,
        .slice => 4, // which quarter of the loop
        else => 100,
    };
}
pub fn min(tool: Tool) i8 {
    return if (tool == .nudge) -max_nudge else 0;
}
pub fn modes(tool: Tool) u8 {
    return switch (tool) {
        .nudge, .ghost, .connect => 1,
        .human => 3,
        .groove, .accent => 7,
        .chop, .slice => 4,
        .strum => 3,
        .drift => 2,
    };
}
pub fn get(self: *const Nuance, tool: Tool) i32 {
    return self.amount[@backingInt(tool)];
}
pub fn is(self: *const Nuance, comptime tool: Tool, choice: anytype) bool {
    return self.mode[@backingInt(tool)] == @backingInt(@as(switch (tool) {
        .human => Human,
        .groove => Groove,
        .accent => Accent,
        .strum => Strum,
        .slice => Slice,
        .drift => Drift,
        else => unreachable,
    }, choice));
}
pub fn active(self: *const Nuance) bool {
    return !self.off and !std.mem.allEqual(i8, &self.amount, 0);
}
/// Tools that can move a note over the edge of its step.
pub fn moves(self: *const Nuance) bool {
    if (self.off) return false;
    for ([_]Tool{ .nudge, .human, .groove, .strum }) |tool| if (self.get(tool) != 0) return true;
    return false;
}

pub const Edit = union(enum) {
    set: struct { tool: Tool, value: i8 },
    mode: struct { tool: Tool, delta: i8 },
    /// Hold Drift on the loop that is playing, or let it run.
    hold: u7,
    compare,
    reset,
};
pub fn edit(self: *Nuance, e: Edit) void {
    switch (e) {
        .set => |v| {
            self.amount[@backingInt(v.tool)] = std.math.clamp(v.value, min(v.tool), max(v.tool));
            // Turning a tool up is a reason to hear it.
            self.off = false;
        },
        .mode => |v| {
            const m = &self.mode[@backingInt(v.tool)];
            m.* = @intCast(@mod(@as(i8, m.*) + v.delta, @as(i8, @intCast(modes(v.tool)))));
        },
        .hold => |cycle| {
            const m = &self.mode[@backingInt(Tool.drift)];
            m.* ^= 1;
            self.cycle = if (m.* == 1) cycle else 0;
        },
        .compare => if (!std.mem.allEqual(i8, &self.amount, 0)) {
            self.off = !self.off;
        },
        .reset => self.* = .{},
    }
}
/// What stays live after the notes themselves were written out.
pub fn timing(self: *const Nuance) Nuance {
    var result = self.*;
    for (&result.amount, &result.mode, 0..) |*a, *m, i| switch (@as(Tool, @fromBackingInt(@intCast(i)))) {
        .nudge, .human, .groove, .strum => {},
        else => {
            a.* = 0;
            m.* = 0;
        },
    };
    result.cycle = 0;
    return result;
}

pub const size = 2 + 2 * count;
pub fn encode(self: *const Nuance, bytes: *[size]u8) void {
    bytes[0] = @intFromBool(self.off);
    bytes[1] = self.cycle;
    for (self.amount, self.mode, 0..) |a, m, i| {
        bytes[2 + i] = @bitCast(a);
        bytes[2 + count + i] = m;
    }
}
pub fn decode(bytes: *const [size]u8) ?Nuance {
    if (bytes[0] > 1 or bytes[1] > 127) return null;
    var self = Nuance{ .off = bytes[0] == 1, .cycle = @intCast(bytes[1]) };
    for (&self.amount, &self.mode, 0..) |*a, *m, i| {
        const tool: Tool = @fromBackingInt(@intCast(i));
        a.* = @bitCast(bytes[2 + i]);
        if (a.* < min(tool) or a.* > max(tool) or bytes[2 + count + i] >= modes(tool)) return null;
        m.* = @intCast(bytes[2 + count + i]);
    }
    return self;
}

/// How far a sixteenth lies from the grid, in ticks, at full amount. The
/// position counts from the bar.
pub fn pocket(g: Groove, pos: u4) i32 {
    const off = pos & 1 == 1;
    return switch (g) {
        // Roger Linn's scale: the share of each eighth its first half takes.
        .mpc54 => if (off) 19 else 0,
        .mpc58 => if (off) 38 else 0,
        .mpc62 => if (off) 58 else 0,
        .mpc66 => if (off) 77 else 0,
        // Quintuplet offbeats and a backbeat that arrives a little early.
        .late => if (off) 48 else if (pos % 8 == 4) -14 else if (pos % 4 == 2) 24 else 0,
        .push => if (off) -26 else if (pos % 4 == 2) -18 else 0,
        .pull => if (pos % 8 == 4) 30 else if (pos % 4 == 0) 0 else 18,
    };
}
/// Velocity at full amount, for the same sixteenth.
pub fn contour(a: Accent, pos: u4) i32 {
    const p: i32 = pos;
    return switch (a) {
        .beat => ([4]i32{ 36, -30, -6, -30 })[pos % 4],
        .back => if (pos % 8 == 4) 38 else if (pos % 4 == 0) 0 else -26,
        .off => ([4]i32{ -14, -28, 36, -28 })[pos % 4],
        .rise => p * 5 - 40,
        .fall => 35 - p * 5,
        .wave => ([8]i32{ 0, 18, 32, 36, 28, 10, -14, -32 })[((pos +% 8) / 2)],
        .clave => if (pos == 0 or pos == 3 or pos == 6 or pos == 10 or pos == 12) 36 else -28,
    };
}

test "settings survive a round trip and reject values out of range" {
    const equal = std.testing.expectEqual;
    var n = Nuance{};
    try std.testing.expect(!n.active() and !n.moves());
    n.edit(.{ .set = .{ .tool = .nudge, .value = -100 } });
    try equal(-max_nudge, n.get(.nudge));
    n.edit(.{ .set = .{ .tool = .slice, .value = 9 } });
    try equal(4, n.get(.slice));
    n.edit(.{ .mode = .{ .tool = .groove, .delta = -1 } });
    try std.testing.expect(n.is(.groove, .pull));
    n.edit(.{ .set = .{ .tool = .drift, .value = 40 } });
    n.edit(.{ .hold = 9 });
    try std.testing.expect(n.is(.drift, .held) and n.cycle == 9);
    n.edit(.compare);
    try std.testing.expect(n.off and !n.active() and !n.moves());
    var bytes: [size]u8 = undefined;
    n.encode(&bytes);
    try equal(n, decode(&bytes).?);
    for ([_]usize{ 0, 1, 2, 2 + count }) |i| {
        const old = bytes[i];
        bytes[i] = 200;
        try equal(null, decode(&bytes));
        bytes[i] = old;
    }
    const kept = n.timing();
    try std.testing.expect(kept.get(.nudge) != 0 and kept.get(.slice) == 0 and kept.get(.drift) == 0 and kept.off);
    n.edit(.reset);
    try equal(Nuance{}, n);
    n.edit(.compare);
    try equal(Nuance{}, n);
}
