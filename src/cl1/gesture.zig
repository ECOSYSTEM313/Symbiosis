//! A1. Deterministic, whole-clip proposals. Times are absolute clip ticks.
//! No randomness, transport access, allocation or writes into a host lane.
const std = @import("std");

pub const Shape = enum { lift, dip, answer };
pub const Request = struct {
    shape: Shape = .lift,
    depth: u8 = 50,
    late: bool = false,
    return_early: bool = false,
};
pub const Point = struct { tick: u32, share: f32 };
pub const Curve = [5]Point;

pub fn propose(length: u32, grid: u32, rest: f32, r: Request) error{ BadRequest, CoarseGrid, NoTravel }!Curve {
    if (grid == 0 or !(rest >= 0 and rest <= 1) or r.depth == 0 or r.depth > 100) return error.BadRequest;
    const amount = @as(f32, @floatFromInt(r.depth)) / 100;
    const peak = if (r.shape == .dip) @max(0, rest - amount) else @min(1, rest + amount);
    if (peak == rest) return error.NoTravel;
    // Answer leaves the first three quarters alone, then makes a short reply.
    const phases: [5]u32 = if (r.shape == .answer)
        .{ 0, 24, if (r.late) 27 else 26, 28, if (r.return_early) 29 else 30 }
    else
        .{ 0, if (r.late) 20 else 2, 24, 26, if (r.return_early) 28 else 30 };
    var points: Curve = undefined;
    for (phases, 0..) |phase, i| {
        const step = (@as(u64, length) * phase + 16 * @as(u64, grid)) / (32 * @as(u64, grid));
        const tick = step * grid;
        if (tick >= length or (i > 0 and tick <= points[i - 1].tick)) return error.CoarseGrid;
        points[i] = .{ .tick = @intCast(tick), .share = if (i == 2 or i == 3) peak else rest };
    }
    return points;
}

test "A1 reproduces both hand-authored four-bar lifts" {
    for ([_]bool{ false, true }) |late| {
        const p = try propose(15360, 240, 0.25, .{ .late = late });
        for (p, [_]u32{ 0, if (late) 9600 else 960, 11520, 12480, 14400 }, [_]f32{ 0.25, 0.25, 0.75, 0.75, 0.25 }) |v, t, s| {
            try std.testing.expectEqual(t, v.tick);
            try std.testing.expectEqual(s, v.share);
        }
    }
}
test "A1 grid, limits and loop seam" {
    for (std.enums.values(Shape)) |shape| for ([_]bool{ false, true }) |late| for ([_]bool{ false, true }) |early| {
        const p = try propose(15360, 240, 0.6, .{ .shape = shape, .depth = 75, .late = late, .return_early = early });
        try std.testing.expectEqual(p[0].share, p[4].share);
        try std.testing.expectEqual(@as(f32, if (shape == .dip) 0 else 1), p[2].share);
        for (p[1..], p[0..4]) |v, prev| try std.testing.expect(v.tick > prev.tick and v.tick % 240 == 0 and v.tick < 15360);
    };
    try std.testing.expectError(error.CoarseGrid, propose(100, 240, 0.5, .{}));
    try std.testing.expectError(error.NoTravel, propose(100, 1, 1, .{}));
    try std.testing.expectError(error.BadRequest, propose(100, 0, 0.5, .{}));
}
