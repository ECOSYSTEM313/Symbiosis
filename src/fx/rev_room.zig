//! Rev. Three-band decay from shoebox geometry and independent boundaries.
//! These are designed sounds, not measured construction material coefficients.
const std = @import("std");
const w = @import("rev_weights.zig").values;
pub const Material = struct { name: []const u8, absorption: [3]f32, hz: f32, q: f32, ring: f32 };
pub const materials = [_]Material{
    .{ .name = "Concrete", .absorption = .{ 0.015, 0.02, 0.05 }, .hz = 116, .q = 4, .ring = 0.25 },
    .{ .name = "Brick", .absorption = .{ 0.035, 0.05, 0.10 }, .hz = 245, .q = 5, .ring = 0.32 },
    .{ .name = "Glass", .absorption = .{ 0.18, 0.07, 0.04 }, .hz = 2320, .q = 28, .ring = 1.0 },
    .{ .name = "Wood", .absorption = .{ 0.21, 0.13, 0.18 }, .hz = 315, .q = 10, .ring = 0.85 },
    .{ .name = "Carpet", .absorption = .{ 0.07, 0.35, 0.72 }, .hz = 155, .q = 2, .ring = 0.06 },
    .{ .name = "Curtain", .absorption = .{ 0.12, 0.55, 0.76 }, .hz = 210, .q = 2, .ring = 0.04 },
    .{ .name = "Foam", .absorption = .{ 0.15, 0.82, 0.94 }, .hz = 180, .q = 1, .ring = 0 },
    .{ .name = "Steel", .absorption = .{ 0.06, 0.04, 0.035 }, .hz = 1260, .q = 42, .ring = 1.25 },
    .{ .name = "Ceramic", .absorption = .{ 0.025, 0.035, 0.06 }, .hz = 3540, .q = 22, .ring = 0.9 },
};
pub const Room = struct {
    metres: [3]f32,
    wall: usize,
    floor: usize,
    ceiling: usize,

    pub fn valid(r: Room) bool {
        for (r.metres) |v| if (!(v >= 2 and v <= 100)) return false;
        return r.wall < materials.len and r.floor < materials.len and r.ceiling < materials.len;
    }

    pub fn rates(r: Room, band: usize) [3]f32 {
        const wall = -@log(1 - materials[r.wall].absorption[band]);
        const vertical = -0.5 * @log((1 - materials[r.ceiling].absorption[band]) * (1 - materials[r.floor].absorption[band]));
        return .{ wall / r.metres[0], wall / r.metres[1], vertical / r.metres[2] };
    }

    pub fn decay(r: Room, neural: bool) ?[3]f32 {
        if (!r.valid()) return null;
        var out: [3]f32 = undefined;
        for (&out, 0..) |*t, b| {
            const a = r.rates(b);
            const sum = a[0] + a[1] + a[2];
            const factor = if (neural) correction(a) else 1;
            t.* = std.math.clamp(12 * std.math.ln10 * factor / (343 * sum), 0.1, 30);
        }
        return out;
    }
};

/// The network adjusts a positive time constant, never a feedback sample.
pub fn correction(a: [3]f32) f32 {
    const sum = a[0] + a[1] + a[2];
    const x = 6 * @min(a[0], a[1], a[2]) / sum - 1;
    const y = 3 * @max(a[0], a[1], a[2]) / sum - 2;
    var v = w[48];
    for (0..12) |i| v += w[36 + i] * std.math.tanh(x * w[i] + y * w[12 + i] + w[24 + i]);
    return std.math.clamp(1 + 0.5 * v, 1, 3);
}

test "Space bounds, size scaling, material contrast and floor symmetry" {
    var r = Room{ .metres = .{ 6, 8, 3 }, .wall = 3, .floor = 4, .ceiling = 2 };
    const t = r.decay(true).?;
    std.mem.swap(usize, &r.floor, &r.ceiling);
    try std.testing.expectEqual(t, r.decay(true).?);
    for (&r.metres) |*v| v.* *= 2;
    try std.testing.expectApproxEqRel(t[1] * 2, r.decay(true).?[1], 0.0001);
    r.wall = 6;
    try std.testing.expect(r.decay(true).?[2] < t[2] * 2);
    r.metres[2] = std.math.nan(f32);
    try std.testing.expect(r.decay(false) == null);
}
