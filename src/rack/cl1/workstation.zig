//! S5.2 manual partial trims and additional per-voice modulation slots.
const std = @import("std");
const studio = @import("studio.zig");
const s5 = @import("flagship.zig");
const m = @import("morph.zig");
const ch = @import("character.zig");
pub const sources = [_][]const u8{ "Sine", "Triangle", "Pluck", "Swell", "Velocity", "Pressure", "Open", "Drive", "Body", "String" };
pub const targets = [_][]const u8{ "Cutoff", "Reso", "Drive", "Drift", "Unison", "Detune", "Body", "String", "Damping", "Grain" };
pub const routes = 4;
pub const partials = m.H;
pub const matrix = 2 * partials;
pub const color = matrix + routes * 3;
pub const specs = blk: {
    @setEvalBranchQuota(30000);
    var p: [color + 16]studio.Spec = undefined;
    for (0..matrix) |i| p[i] = .{ .name = std.fmt.comptimePrint("{s} H{d:0>2}", .{ if (i < partials) "A" else "B", 1 + i % partials }), .min = -60, .max = 18 };
    for (0..routes) |i| {
        const j = matrix + 3 * i;
        p[j] = .{ .name = std.fmt.comptimePrint("M{d} SOURCE", .{i + 1}), .labels = &sources, .max = sources.len - 1, .initial = i };
        p[j + 1] = .{ .name = std.fmt.comptimePrint("M{d} TARGET", .{i + 1}), .labels = &targets, .max = targets.len - 1, .initial = ([_]i32{ 0, 5, 2, 6 })[i] };
        p[j + 2] = .{ .name = std.fmt.comptimePrint("M{d} DEPTH", .{i + 1}), .min = -100 };
    }
    for ([_][]const u8{ "BLOOM", "FOCUS", "BANDWIDTH", "EVEN", "SWEEP", "SPEED", "STRIKE", "FALL", "FINE", "TOUCH", "VEL TONE", "CIRCUIT", "HEAT", "BIAS", "FEEDBACK", "RESPONSE" }, 0..) |name, i| {
        p[color + i] = .{ .name = name, .min = switch (i) {
            3, 4, 6, 8, 9, 10, 13 => -100,
            else => 0,
        }, .initial = switch (i) {
            1 => 22,
            2 => 46,
            5 => 18,
            7 => 32,
            12 => 28,
            else => 0,
        } };
    }
    break :blk p;
};
pub const Values = [specs.len]f32;
pub fn get(values: *const Values, i: usize) f32 {
    const spec = specs[i];
    if (!std.math.isFinite(values[i])) return @floatFromInt(spec.initial);
    return std.math.clamp(values[i], @as(f32, @floatFromInt(spec.min)), @as(f32, @floatFromInt(spec.max)));
}
pub fn gain(db: f32) f32 {
    return if (db <= -60) 0 else @exp2(db / 6.0206);
}
pub fn shape(p: *m.Patch, layer: usize, values: *const Values) bool {
    var changed = false;
    for (&p.eq, 0..) |*x, i| {
        const db = get(values, layer * partials + i);
        if (db == 0) continue;
        x.* = @min(16, x.* * gain(db));
        changed = true;
    }
    return changed;
}
/// Call after studio.apply has restored the shared spectral mask.
pub fn apply(e: *s5.Engine, values: *const Values) void {
    for (&e.bank.patch.color, 0..) |*x, i| x.* = get(values, color + i) * 0.01;
    var a = e.rack.master;
    if (shape(&a, 0, values)) e.rack.patch(a);
    var b = e.rack.slots[0].voice.layer.patch;
    if (shape(&b.b, 1, values)) e.rack.layer(b);
    for (&e.bank.patch.extra, 0..) |*route, i| {
        const j = matrix + 3 * i;
        route.* = .{ .source = @fromBackingInt(@intCast(@as(u8, @intFromFloat(@round(get(values, j)))))), .target = @fromBackingInt(@intCast(@as(u8, @intFromFloat(@round(get(values, j + 1)))))), .depth = get(values, j + 2) * 0.01 };
    }
}
/// Reconstruct reference source cycles from the immutable model cache. No
/// access to voice state, filter memory, live phase or audio-thread scratch.
pub fn spectra(cache: *const m.Cache, scene: s5.Scene, v: *const studio.Values, fm: f32, values: *const Values) [2]m.Spectrum {
    const t = scene.tone;
    const eq = studio.mask(v);
    var patches = [_]m.Patch{
        .{ .analog = t[0], .table = t[1], .fm = t[2], .color = t[3], .brightness = t[4], .eq = eq, .fm_mix = fm * 0.008, .fm_index = fm * 0.05, .fm_ratio = @intFromFloat(@round(v[studio.index("FM RATIO")])) },
        .{ .analog = 0, .table = 1, .color = t[5], .eq = eq },
    };
    var out: [2]m.Spectrum = undefined;
    for (&patches, 0..) |*p, i| {
        _ = shape(p, i, values);
        const clean = p.clean();
        const bank = cache.eval(clean.color);
        out[i] = m.prepare(&bank, clean, 110, 48000);
    }
    return out;
}
test "S5.2 layer trims are independent and mute exactly" {
    const t = std.testing;
    var v: Values = @splat(0);
    v[2] = -60;
    v[32 + 3] = 6;
    var a = m.Patch{};
    var b = m.Patch{};
    try t.expect(shape(&a, 0, &v) and shape(&b, 1, &v));
    try t.expect(a.eq[2] == 0 and b.eq[2] == 1 and a.eq[3] == 1 and b.eq[3] > 1.99);
    try t.expectEqual(@as(usize, sources.len), std.enums.values(ch.Source).len);
    try t.expectEqual(@as(usize, targets.len), std.enums.values(ch.Target).len);
}
