//! Pitch classes, interval cycles and torus geometry, independent of the editor.
const std = @import("std");
const geometry = @import("chrono").engines.torus;

pub fn wrap(n: i32) u8 {
    return @intCast(geometry.wrap(n));
}

pub fn pitch(axis: u8, index: i32) u8 {
    return @intCast(geometry.pitch(axis, index));
}

pub fn mirror(axis: u8, note: u8) u8 {
    return @intCast(geometry.mirror(axis, note));
}

/// Seven is its own inverse mod 12. Take the shorter direction around the ring.
pub fn fifthDelta(step: u8) i32 {
    return geometry.fifthDelta(step);
}

pub const Interval = enum {
    chromatic,
    whole_tone,
    minor_third,
    major_third,
    fourth,
    tritone,
    fifth,
    octave,

    pub fn step(self: Interval) u8 {
        return switch (self) {
            .chromatic => 1,
            .whole_tone => 2,
            .minor_third => 3,
            .major_third => 4,
            .fourth => 5,
            .tritone => 6,
            .fifth => 7,
            .octave => 12,
        };
    }

    pub fn cycle(self: Interval, start: u8) Cycle {
        var result = Cycle{ .len = 12 / std.math.gcd(12, self.step()) };
        for (result.notes[0..result.len], 0..) |*note, i| {
            note.* = wrap(start + @as(i32, @intCast(i)) * self.step());
        }
        return result;
    }
};

pub const Cycle = struct {
    notes: [12]u8 = undefined,
    len: u8,

    pub fn slice(self: *const Cycle) []const u8 {
        return self.notes[0..self.len];
    }
};

pub const Triad = struct {
    root: u8,
    minor: bool,

    pub fn notes(self: Triad) [3]u8 {
        return .{ self.root, wrap(self.root + @as(u8, if (self.minor) 3 else 4)), wrap(self.root + 7) };
    }

    pub fn reflected(self: Triad, axis: u8) Triad {
        // Reflection reverses the stacked thirds. The old fifth maps to the new root.
        return .{ .root = mirror(axis, self.notes()[2]), .minor = !self.minor };
    }
};

pub const Vec3 = geometry.Vec3;
pub const major_radius = 2.6;
pub const tube_radius = 0.95;

pub fn point(u: f32, v: f32) Vec3 {
    return geometry.point(u, v);
}

test "fifths and fourths reflect about each axis, with exactly two fixed points" {
    for (0..12) |a| {
        const axis: u8 = @intCast(a);
        for (0..12) |i| {
            const k: i32 = @intCast(i);
            const p = pitch(axis, k);
            try std.testing.expectEqual(pitch(axis, -k), mirror(axis, p));
            try std.testing.expectEqual(i == 0 or i == 6, p == mirror(axis, p));
            try std.testing.expectEqual(p, mirror(axis, mirror(axis, p)));
        }
    }
}

test "interval cycles visit each member once and close at every starting pitch" {
    for (std.enums.values(Interval), [_]u8{ 12, 6, 4, 3, 12, 2, 12, 1 }) |interval, len| {
        for (0..12) |start| {
            const c = interval.cycle(@intCast(start));
            try std.testing.expectEqual(len, c.len);
            var seen: [12]bool = @splat(false);
            var next: u8 = @intCast(start);
            for (c.slice()) |note| {
                try std.testing.expectEqual(next, note);
                try std.testing.expect(!seen[note]);
                seen[note] = true;
                next = wrap(note + interval.step());
            }
            try std.testing.expectEqual(start, next);
        }
    }
}

test "D major maps to G minor and back, with the fifth and root exchanging roles" {
    const d = Triad{ .root = 2, .minor = false };
    const g = d.reflected(2);
    try std.testing.expectEqual([3]u8{ 7, 10, 2 }, g.notes());
    try std.testing.expectEqual(d, g.reflected(2));
    for (0..12) |a| {
        const axis: u8 = @intCast(a);
        for (d.notes(), 0..) |note, i| try std.testing.expectEqual(mirror(axis, note), d.reflected(axis).notes()[2 - i]);
    }
}

test "meridians close on the torus surface" {
    const p = point(0, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 3.55), p.x, 0.0001);
    try std.testing.expectApproxEqAbs(p.x, point(std.math.tau, std.math.tau).x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.95), point(0, std.math.pi / 2.0).y, 0.0001);
}
