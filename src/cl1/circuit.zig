//! C1. A saved calibration plus deterministic tolerances by hardware voice slot.
//! Host fields are signed basis points relative to nominal and a 16-bit seed.
const std = @import("std");
pub const Profile = struct {
    cap_bp: i32,
    divider_bp: i32,
    seed: u16,

    pub fn fromFit(normalized: [2]f64, seed: u16) error{InvalidFit}!Profile {
        for (normalized) |v| if (!(v >= -1 and v <= 1)) return error.InvalidFit;
        return .{ .cap_bp = @intFromFloat(@round(normalized[0] * 2000)), .divider_bp = @intFromFloat(@round(normalized[1] * 2500)), .seed = seed };
    }

    pub fn valid(p: Profile) bool {
        return @abs(p.cap_bp) <= 2000 and @abs(p.divider_bp) <= 2500;
    }
};

pub const Ratios = struct { capacitance: f32 = 1, divider: f32 = 1 };

// Separate independent streams for the two component families. No mutable RNG.
fn variation(seed: u16, slot: u32, stream: u32) f32 {
    var x = (@as(u32, seed) << 16) ^ (slot *% 0x9e3779b9) ^ stream;
    x = (x ^ (x >> 16)) *% 0x7feb352d;
    x = (x ^ (x >> 15)) *% 0x846ca68b;
    return @as(f32, @floatFromInt((x ^ (x >> 16)) >> 8)) / 8388608 - 1;
}

pub fn voice(profile: ?Profile, character: f32, spread: f32, slot: u32) Ratios {
    const p = profile orelse return .{};
    if (!p.valid() or !std.math.isFinite(character) or !std.math.isFinite(spread) or character <= 0) return .{};
    const depth = @min(1, character);
    const width = std.math.clamp(spread, 0, 1) * 0.04;
    const c = @as(f32, @floatFromInt(p.cap_bp)) / 10000;
    const d = @as(f32, @floatFromInt(p.divider_bp)) / 10000;
    return .{
        .capacitance = 1 + depth * std.math.clamp(c + width * variation(p.seed, slot, 1), -0.2, 0.2),
        .divider = 1 + depth * std.math.clamp(d + width * variation(p.seed, slot, 2), -0.25, 0.25),
    };
}

test "C1 missing, invalid or disabled calibration is stock" {
    const p = try Profile.fromFit(.{ 0.5, -0.5 }, 7);
    try std.testing.expectEqual(Ratios{}, voice(null, 1, 1, 1));
    try std.testing.expectEqual(Ratios{}, voice(p, 0, 1, 1));
    try std.testing.expectEqual(Ratios{}, voice(p, std.math.nan(f32), 1, 1));
    try std.testing.expectEqual(Ratios{}, voice(.{ .cap_bp = -2001, .divider_bp = 0, .seed = 7 }, 1, 1, 1));
    try std.testing.expectError(error.InvalidFit, Profile.fromFit(.{ 0, std.math.inf(f64) }, 7));
}
test "C1 repeatable, bounded shared stereo slots" {
    var p = try Profile.fromFit(.{ 0.5, -0.5 }, 7);
    try std.testing.expectEqual(Ratios{ .capacitance = 1.1, .divider = 0.875 }, voice(p, 1, 0, 3));
    const a = voice(p, 1, 1, 0);
    try std.testing.expectEqual(a, voice(p, 1, 1, 0));
    try std.testing.expect(a.capacitance != voice(p, 1, 1, 1).capacitance);
    p.seed += 1;
    try std.testing.expect(a.divider != voice(p, 1, 1, 0).divider);
    for (0..256) |slot| {
        const r = voice(try Profile.fromFit(.{ 1, -1 }, 7), 2, 2, @intCast(slot));
        try std.testing.expect(r.capacitance >= 0.8 and r.capacitance <= 1.2 and r.divider >= 0.75 and r.divider <= 1.25);
    }
}
