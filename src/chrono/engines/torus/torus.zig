const std = @import("std");

pub const tau: f32 = 2 * std.math.pi;
pub const Vec3 = struct { x: f32, y: f32, z: f32 };
pub const names = [_][:0]const u8{ "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" };

pub fn wrap(n: i32) i32 {
    return @mod(n, 12);
}
pub fn pitch(axis: i32, fifth_index: i32) i32 {
    return wrap(axis + 7 * fifth_index);
}
pub fn mirror(axis: i32, p: i32) i32 {
    return wrap(2 * axis - p);
}
pub fn note(p: i32) [:0]const u8 {
    return names[@intCast(wrap(p))];
}
pub fn gcd(a: i32, b: i32) i32 {
    var x = a;
    var y = b;
    while (y != 0) {
        const r = @mod(x, y);
        x = y;
        y = r;
    }
    return x;
}
pub fn cycleLength(s: i32) i32 {
    return @divExact(12, gcd(12, wrap(s)));
}
pub fn fifthDelta(s: i32) i32 {
    const d = wrap(7 * s);
    return if (d > 6) d - 12 else d;
}
pub fn triad(root: i32, minor: bool) [3]i32 {
    return .{ wrap(root), wrap(root + @as(i32, if (minor) 3 else 4)), wrap(root + 7) };
}
pub fn point(u: f32, v: f32) Vec3 {
    const r: f32 = 2.6 + 0.95 * @cos(v);
    return .{ .x = r * @cos(u), .y = 0.95 * @sin(v), .z = r * @sin(u) };
}
pub fn angle(i: i32) f32 {
    return tau * @as(f32, @floatFromInt(i)) / 12.0;
}

test "fifths and fourths mirror about D; D and Ab fixed" {
    for (0..12) |k| {
        const i: i32 = @intCast(k);
        try std.testing.expectEqual(pitch(2, -i), mirror(2, pitch(2, i)));
        try std.testing.expectEqual(i, mirror(2, mirror(2, i)));
    }
    try std.testing.expectEqual(@as(i32, 2), mirror(2, 2));
    try std.testing.expectEqual(@as(i32, 8), mirror(2, 8));
}
test "major chord reflects to minor with shifted root" {
    for (0..12) |r| {
        const major = triad(@intCast(r), false);
        const minor = triad(mirror(2, major[2]), true);
        try std.testing.expectEqual(minor, [3]i32{ mirror(2, major[2]), mirror(2, major[1]), mirror(2, major[0]) });
    }
}
test "interval cycles" {
    for ([_]i32{ 1, 2, 3, 4, 6, 7, 5, 12 }, [_]i32{ 12, 6, 4, 3, 2, 12, 12, 1 }) |s, n| {
        try std.testing.expectEqual(n, cycleLength(s));
        try std.testing.expectEqual(@as(i32, 0), wrap(n * s));
        try std.testing.expectEqual(wrap(s), wrap(7 * fifthDelta(s)));
    }
}
