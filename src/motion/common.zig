const std = @import("std");
pub const Kind = @import("catalog.zig").Kind;
pub const Params = struct {
    values: [44]f32 = undefined,
    pub fn f(p: *const Params, i: usize) f32 {
        return p.values[i];
    }
    pub fn n(p: *const Params, i: usize) usize {
        return @intFromFloat(@round(p.f(i)));
    }
    pub fn unit(p: *const Params, i: usize) f32 {
        return p.f(i) * 0.01;
    }
};
pub fn num(i: anytype) f32 {
    return @floatFromInt(i);
}
pub fn finite(x: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, -16, 16) else 0;
}
pub fn clip(x: f32) f32 {
    return std.math.clamp(x, -1, 1);
}
pub fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
pub fn wrap(x: f32) f32 {
    return x - @floor(x);
}
pub fn mix(x: f32, y: f32, t: f32) f32 {
    return x + (y - x) * t;
}
pub fn sin(x: f32) f32 {
    return @sin(2 * std.math.pi * x);
}
pub fn bend(x: f32, b: f32) f32 {
    if (b == 0) return x;
    return if (b > 0) mix(x, x * x, b) else mix(x, 1 - (1 - x) * (1 - x), -b);
}
pub fn steps(x: f32, n: usize) f32 {
    if (n < 2) return x;
    const d = num(n - 1);
    return 2 * @round((x + 1) * 0.5 * d) / d - 1;
}
pub fn glide(ms: f32, rate: f32) f32 {
    return if (ms <= 0) 1 else 1 - @exp(-3 / (ms * 0.001 * rate));
}
pub const Random = struct {
    state: u32 = 1,
    pub fn next(r: *Random) f32 {
        r.state = r.state *% 1664525 +% 1013904223;
        return num(r.state >> 8) / 16777216;
    }
    pub fn signed(r: *Random) f32 {
        return 2 * r.next() - 1;
    }
};
pub fn cells(bits: u32, rule: usize) u32 {
    const left = std.math.rotl(u32, bits, 1);
    const right = std.math.rotr(u32, bits, 1);
    var next: u32 = 0;
    inline for (0..8) |i| if (rule & (1 << i) != 0) {
        next |= (if (i & 4 != 0) left else ~left) & (if (i & 2 != 0) bits else ~bits) & (if (i & 1 != 0) right else ~right);
    };
    return if (next == 0) 1 else next;
}
pub fn quantize(key: i32, root: i32, mask: u12) i32 {
    for (0..12) |d| for ([_]i32{ 1, -1 }) |sign| {
        const k = key + sign * @as(i32, @intCast(d));
        if (k >= 0 and k <= 127 and (mask >> @as(u4, @intCast(@mod(k - root, 12)))) & 1 != 0) return k;
    };
    return std.math.clamp(key, 0, 127);
}
