//! A3 coordinates one A2 suggestion across a fixed set of Morph destinations.
const std = @import("std");
const gesture = @import("gesture.zig");
pub const names = [_][]const u8{ "OPEN", "MORPH", "WAVE", "FM DEPTH", "WIDTH", "ROOM SEND" };
pub const Rest = [names.len]f32;
pub const Plan = [names.len]gesture.Curve;

/// Follow the lead contour, easing the transient before the room blooms.
/// At a hard stop use the other direction rather than creating a flat lane.
pub fn arrange(length: u32, grid: u32, rest: Rest, lead: usize, request: gesture.Request) !Plan {
    if (lead > 1) return error.InvalidLead;
    const main = try gesture.propose(length, grid, rest[lead], request);
    const gains = Rest{ 0.72, 0.58, 0.62, 0.37, 0.46, 0.32 };
    var plan: Plan = undefined;
    for (&plan, rest, gains, 0..) |*curve, base, gain, i| {
        if (!(base >= 0 and base <= 1)) return error.BadRequest;
        curve.* = main;
        if (i == lead) continue;
        const down = (request.shape == .dip) != (i == 3);
        const negative = if (down) base > 0 else base == 1;
        const amount = @as(f32, @floatFromInt(request.depth)) * 0.01 * gain;
        const peak = std.math.clamp(base + if (negative) -amount else amount, 0, 1);
        const lag: u32 = switch (i) {
            2, 4 => 1,
            5 => 2,
            else => 0,
        };
        const shift = @min(lag, (length - 1 - main[4].tick) / grid) * grid;
        for (curve, 0..) |*p, j| {
            if (j > 0) p.tick += shift;
            p.share = switch (j) {
                2 => if (i == 5) base + 0.45 * (peak - base) else peak,
                3 => if (i == 3) base + 0.5 * (peak - base) else peak,
                else => base,
            };
        }
    }
    return plan;
}

test "A3 six distinct destinations preserve grid, boundaries and lead" {
    const t = std.testing;
    const rest = Rest{ 0.25, 0.5, 0, 0.5, 0.5, 0 };
    for (std.enums.values(gesture.Shape)) |shape| for ([_]usize{ 0, 1 }) |lead| {
        const request = gesture.Request{ .shape = shape, .depth = 75, .late = true };
        const p = try arrange(64, 1, rest, lead, request);
        try t.expectEqualDeep(try gesture.propose(64, 1, rest[lead], request), p[lead]);
        for (p, rest) |curve, r| {
            try t.expect(curve[0].share == r and curve[4].share == r and curve[2].share != r);
            for (curve[1..], curve[0..4]) |x, prev| try t.expect(x.tick > prev.tick and x.tick < 64 and x.share >= 0 and x.share <= 1);
        }
        try t.expect(p[5][2].tick > p[lead][2].tick);
    };
    try t.expectError(error.CoarseGrid, arrange(64, 32, rest, 0, .{}));
}
