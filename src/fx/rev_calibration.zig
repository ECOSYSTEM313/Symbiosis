//! Offline inverse design for Rev. The caller supplies measured tank targets.
const std = @import("std");
const model = @import("rev_room.zig");

pub const Choice = struct {
    room: model.Room,
    decay: i32,
    loss: f32,
};

/// Find the closest available decay profile at the supplied dimensions.
/// Floor and ceiling exchange leaves decay unchanged, so break ties by index.
pub fn solve(metres: [3]f32, seconds: [3]f32) !Choice {
    for (metres, [_]f32{ 60, 100, 30 }) |m, max| {
        if (!(m >= 2 and m <= max)) return error.InvalidRoom;
    }
    for (seconds) |s| if (!(s > 0 and std.math.isFinite(s))) return error.InvalidDecay;
    const n = model.materials.len;
    var best: Choice = undefined;
    best.loss = std.math.inf(f32);
    for (0..n) |wall| for (0..n) |floor| for (floor..n) |ceiling| {
        const room = model.Room{ .metres = metres, .wall = wall, .floor = floor, .ceiling = ceiling };
        const times = room.decay(true).?;
        var sum: f32 = 0;
        for (times, seconds) |x, y| sum += @log(y) - @log(x);
        const scale = std.math.clamp(@exp(sum / 3) * 100, 25, 200);
        for ([_]f32{ @floor(scale), @ceil(scale), 25, 200 }) |pct| {
            var loss: f32 = 0;
            for (times, seconds) |x, y| {
                const delta = @log(std.math.clamp(x * pct / 100, 0.1, 60)) - @log(y);
                loss += delta * delta;
            }
            if (loss < best.loss) best = .{ .room = room, .decay = @intFromFloat(pct), .loss = loss };
        }
    };
    return best;
}

test "Rev 2 recovers a reachable profile and rejects invalid measurements" {
    const dims = [3]f32{ 8, 12, 4 };
    const room = model.Room{ .metres = dims, .wall = 4, .floor = 2, .ceiling = 7 };
    var target = room.decay(true).?;
    for (&target) |*s| s.* *= 1.27;
    const fit = try solve(dims, target);
    try std.testing.expect(fit.loss < 1e-9);
    try std.testing.expectError(error.InvalidRoom, solve(.{ 8, 12, 31 }, target));
    try std.testing.expectError(error.InvalidDecay, solve(dims, .{ 1, 0, 1 }));
    try std.testing.expectError(error.InvalidDecay, solve(dims, .{ 1, std.math.nan(f32), 1 }));
}
