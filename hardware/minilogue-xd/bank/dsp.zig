//! Shared scalar DSP for the multi-engine. Phases are measured in cycles.
pub const Spec = struct {
    name: []const u8,
    params: [6][]const u8,
    defaults: [6]u8,
    shape: []const u8,
    shift: []const u8,
    what: []const u8,
    source: []const u8,
};
pub const rate: f32 = 48000;
pub fn mix(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
pub fn wrap(x: f32) f32 {
    if (x >= 0 and x < 1) return x;
    const frac = x - @as(f32, @floatFromInt(@as(i32, @intFromFloat(x))));
    return if (frac < 0) @min(0.99999994, 1 + frac) else frac;
}
const lut = blk: {
    @setEvalBranchQuota(5000);
    var values: [513]f32 = undefined;
    for (&values, 0..) |*v, i| v.* = @floatCast(@sin(@as(f64, @floatFromInt(i)) * 6.283185307179586 / 512.0));
    break :blk values;
};
pub fn sine(phase: f32) f32 {
    const z = wrap(phase) * 512;
    const i: usize = @intFromFloat(z);
    return mix(lut[i], lut[i + 1], z - @as(f32, @floatFromInt(i)));
}
pub fn saw(phase: f32, step: f32) f32 {
    const x = 2 * phase - 1;
    if (phase < step) {
        const t = 1 - phase / step;
        return x + t * t;
    }
    if (phase > 1 - step) {
        const t = 1 + (phase - 1) / step;
        return x - t * t;
    }
    return x;
}
pub fn noise(state: *u32) f32 {
    var s = state.*;
    s ^= s << 13;
    s ^= s >> 17;
    s ^= s << 5;
    state.* = s;
    return @as(f32, @floatFromInt(@as(i32, @bitCast(s)))) * 0x1p-31;
}
pub fn q31(x: f32) i32 {
    return @intFromFloat(@max(-0.99, @min(0.99, x)) * 0x1p31);
}
pub fn decay(ms: f32) f32 {
    const half = 0.071955785 / @max(0.1, ms);
    return (1 - half) / (1 + half);
}
