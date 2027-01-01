//! Additional S5 performance controls. Neutral trims preserve the saved scene.
const std = @import("std");
const s5 = @import("flagship.zig");
const m = @import("morph.zig");
pub const Spec = struct { name: []const u8, min: i32 = 0, max: i32 = 100, initial: i32 = 0, labels: ?[]const []const u8 = null };
fn trim(name: []const u8) Spec {
    return .{ .name = name, .min = -100 };
}
fn unit(name: []const u8) Spec {
    return .{ .name = name };
}
fn db(name: []const u8) Spec {
    return .{ .name = name, .min = -18, .max = 18 };
}
pub const specs = [_]Spec{
    .{ .name = "BLEND MODE", .max = 1, .labels = &.{ "Full", "Spectrum" } },
    trim("ANALOG"),
    trim("TABLE"),
    trim("FM"),
    trim("A COLOR"),
    trim("BRIGHT"),
    trim("B MIX"),
    trim("B COLOR"),
    .{ .name = "B TUNE", .min = -24, .max = 24 },
    .{ .name = "B CENTS", .min = -100 },
    unit("B ORBIT"),
    .{ .name = "SYNC", .max = 1, .labels = &.{ "Off", "On" } },
    unit("PULSE"),
    .{ .name = "PULSE WIDTH", .min = 5, .max = 95, .initial = 50 },
    unit("PWM"),
    .{ .name = "FM RATIO", .min = 1, .max = 8, .initial = 2 },
    trim("FOLD"),
    trim("METAL"),
    unit("SUB"),
    unit("NOISE"),
    .{ .name = "NOISE TONE", .initial = 50 },
    trim("CUTOFF"),
    trim("RESO"),
    trim("ENV AMT"),
    trim("ENV TIME"),
    trim("KEY TRACK"),
    trim("ATTACK"),
    trim("DECAY"),
    trim("SUSTAIN"),
    trim("RELEASE"),
    trim("UNISON"),
    trim("DETUNE"),
    trim("DRIFT"),
    trim("DAMPING"),
    trim("GRAIN"),
    trim("LFO RATE"),
    trim("LFO FILTER"),
    trim("LFO2 RATE"),
    trim("LFO2 TUNE"),
    trim("CHORUS"),
    trim("ECHO"),
    trim("PRESS CUT"),
    db("H1"),
    db("H2"),
    db("H3"),
    db("H4"),
    db("H5-6"),
    db("H7-10"),
    db("H11-16"),
    db("H17-32"),
    trim("ODD EVEN"),
    trim("TILT"),
};
pub const Values = [specs.len]f32;
pub fn defaults() Values {
    var out: Values = undefined;
    for (&out, specs) |*x, s| x.* = @floatFromInt(s.initial);
    return out;
}
pub fn index(comptime name: []const u8) usize {
    inline for (specs, 0..) |s, i| if (comptime std.mem.eql(u8, s.name, name)) return i;
    @compileError("Unknown S5 control " ++ name);
}
fn get(v: *const Values, comptime name: []const u8) f32 {
    const i = comptime index(name);
    const s = specs[i];
    return if (std.math.isFinite(v[i])) std.math.clamp(v[i], @as(f32, @floatFromInt(s.min)), @as(f32, @floatFromInt(s.max))) else @floatFromInt(s.initial);
}
fn part(v: *const Values, comptime name: []const u8) f32 {
    return get(v, name) * 0.01;
}
fn adjust(x: f32, amount: f32) f32 {
    return x + amount * (if (amount < 0) x else 1 - x);
}
pub fn spectral(v: *const Values) [8]f32 {
    var out: [8]f32 = undefined;
    inline for (.{ "H1", "H2", "H3", "H4", "H5-6", "H7-10", "H11-16", "H17-32" }, 0..) |name, i| out[i] = get(v, name);
    return out;
}
pub fn band(h: usize) usize {
    return switch (h) {
        1...4 => h - 1,
        5, 6 => 4,
        7...10 => 5,
        11...16 => 6,
        else => 7,
    };
}
pub fn mask(v: *const Values) m.Spectrum {
    const bands = spectral(v);
    const tilt = part(v, "TILT");
    const odd = part(v, "ODD EVEN");
    var a: m.Spectrum = undefined;
    for (&a, 1..) |*x, h| {
        const order: f32 = @floatFromInt(h);
        const dbs = bands[band(h)] + tilt * 5 * (@log2(order) - 2) + 12 * (if (h % 2 == 0) @min(0, -odd) else @min(0, odd));
        x.* = @exp2(std.math.clamp(dbs, -36, 24) / 6.0206);
    }
    return a;
}
pub fn blend(a: s5.Scene, b: s5.Scene, t: f32, v: *const Values) s5.Scene {
    var scene = a.blend(b, t);
    if (get(v, "BLEND MODE") >= 0.5) {
        scene.time = a.time;
        scene.shape = a.shape;
        scene.depths = a.depths;
        scene.tone[7] = a.tone[7];
    }
    return scene;
}
pub fn resolve(base: s5.Scene, wave: f32, v: *const Values) s5.Scene {
    var scene = base;
    inline for (.{ "ANALOG", "TABLE", "FM", "A COLOR", "BRIGHT", "B COLOR", "B MIX" }, 0..) |name, i| scene.tone[i] = adjust(scene.tone[i], part(v, name));
    scene.tone[5] = adjust(scene.tone[5], wave);
    scene.tone[6] = adjust(scene.tone[6], wave);
    scene.tone[7] += get(v, "B TUNE") + part(v, "B CENTS");
    scene.tone[8] = adjust(scene.tone[8], part(v, "FOLD"));
    scene.tone[9] = adjust(scene.tone[9], part(v, "METAL"));
    inline for (.{ "CUTOFF", "RESO", "DRIFT", "UNISON", "DETUNE", "DAMPING", "GRAIN" }, .{ 0, 1, 3, 4, 5, 8, 9 }) |name, i| scene.shape[i] = adjust(scene.shape[i], part(v, name));
    inline for (.{ "ATTACK", "DECAY", "RELEASE" }, .{ 0, 1, 3 }) |name, i| scene.time[i] *= @exp2(part(v, name) * 6);
    inline for (.{ "SUSTAIN", "CHORUS", "ECHO", "LFO RATE", "LFO2 RATE", "ENV TIME" }, .{ 2, 4, 5, 6, 7, 8 }) |name, i| scene.time[i] = adjust(scene.time[i], part(v, name));
    inline for (.{ "LFO FILTER", "LFO2 TUNE", "ENV AMT" }, 0..) |name, i| scene.depths[i] = std.math.clamp(scene.depths[i] + part(v, name), -1, 1);
    return scene;
}
pub fn apply(e: *s5.Engine, base: s5.Scene, macros: [4]f32, wave: f32, fm_percent: f32, v: *const Values) void {
    const scene = resolve(base, wave, v);
    e.bank.patch.color = @splat(0);
    e.bank.patch.extra = @splat(.{});
    e.apply(scene, macros);
    const shape = mask(v);
    var a = e.rack.master;
    a.eq = shape;
    a.fm_ratio = @intFromFloat(@round(get(v, "FM RATIO")));
    if (fm_percent > 0) {
        a.fm_index = fm_percent * 0.05;
        a.fm_mix = fm_percent * 0.008;
    }
    if (fm_percent > 0 or !std.mem.eql(f32, &shape, &@as(m.Spectrum, @splat(1)))) e.rack.patch(a);
    var b = e.rack.slots[0].voice.layer.patch;
    b.b.eq = shape;
    b.sync = get(v, "SYNC") >= 0.5;
    b.orbit = part(v, "B ORBIT");
    b.pulse = part(v, "PULSE");
    b.width = part(v, "PULSE WIDTH");
    b.pwm = part(v, "PWM");
    b.speed = 0.05 + 15 * scene.time[6] * scene.time[6];
    e.rack.layer(b);
    e.bank.patch.treble = @max(0, part(v, "BRIGHT")) * (1 - b.balance) * (1 - b.metal) * a.analog;
    e.bank.patch.sub = part(v, "SUB");
    e.bank.patch.noise = part(v, "NOISE");
    e.bank.patch.noise_tone = part(v, "NOISE TONE");
    e.bank.patch.keytrack = part(v, "KEY TRACK");
    e.bank.patch.pressure = part(v, "PRESS CUT");
}

test "S5 Studio neutral mask, spectrum blend and bounded partials" {
    const t = std.testing;
    var v = defaults();
    try t.expectEqual(@as(usize, 52), specs.len);
    try t.expectEqual(@as(m.Spectrum, @splat(1)), mask(&v));
    v[index("H2")] = 6;
    v[index("H17-32")] = -18;
    const eq = mask(&v);
    try t.expect(eq[1] > 1.99 and eq[1] < 2 and eq[0] == 1 and eq[31] < 0.13);
    v[index("BLEND MODE")] = 1;
    const scene = blend(s5.scenes[0], s5.scenes[2], 1, &v);
    try t.expectEqual(s5.scenes[2].tone[2], scene.tone[2]);
    try t.expectEqualDeep(s5.scenes[0].time, scene.time);
    try t.expectEqualDeep(s5.scenes[0].shape, scene.shape);
    try t.expectEqual(s5.scenes[0].tone[7], scene.tone[7]);
    const bank: m.Bank = @splat(1);
    const prepared = m.prepare(&bank, .{ .eq = eq }, 2000, 48000);
    for (prepared[11..]) |a| try t.expectEqual(@as(f32, 0), a);
}

test "S5 Studio overlapping MPE notes use member identity and lane-local bend" {
    const model = m.Model{ .data = @splat(0) };
    var rack = try @import("poly.zig").Rack.init(&model, null, 48000);
    rack.host_lanes = true;
    rack.hostNote(1, 45, 60, 0.7);
    rack.hostNote(1, 46, 60, 0.8);
    rack.express(1, 45, null, .pressure, 0.7);
    rack.express(1, 46, null, .bend, 7);
    rack.express(0, 0, null, .bend, 2);
    try std.testing.expectEqual(@as(f32, 0.7), rack.slots[0].voice.pressure);
    try std.testing.expectEqual(@as(f32, 0), rack.slots[0].voice.bend);
    try std.testing.expectEqual(@as(f32, 7), rack.slots[1].voice.bend);
    rack.hostNote(1, 45, 60, 0);
    try std.testing.expect(!rack.slots[0].voice.gate and rack.slots[1].voice.gate);
}
