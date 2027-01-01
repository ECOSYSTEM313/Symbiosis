//! Rev. The learned model predicts three decay times on geometry changes.
//! Great Basin supplies a private diffusion tank and 24 moving image paths.
const std = @import("std");
const d = @import("dsp.zig");
const Basin = @import("basin.zig");
const model = @import("rev_room.zig");
const Pair = d.Pair;
const Rev = @This();
const labels = blk: {
    var names: [model.materials.len][]const u8 = undefined;
    for (model.materials, 0..) |m, i| names[i] = m.name;
    break :blk names;
};
pub const info = d.Info{ .name = "Rev", .what = "Neural room", .words = "CL1 reverb physical space material resonance reflections", .mix = 30, .params = &.{
    d.fine("ROOM W", 20, 600, 80), d.fine("ROOM D", 20, 1000, 120), d.fine("ROOM H", 20, 300, 40),
    d.choice("WALLS", &labels, 3), d.choice("FLOOR", &labels, 0),   d.choice("CEILING", &labels, 2),
    d.knob("RESONANCE", 45),       d.range("DECAY", 25, 200, 100),  d.knob("EARLY", 45),
    d.range("PRE MS", 0, 250, 8),  d.knob("DIFFUSE", 75),           d.range("WIDTH", 0, 200, 100),
} };
tank: Basin,
room: ?model.Room = null,
seconds: [3]f32 = @splat(1),
bands: [3]d.Svf = @splat(.{}),
setups: [3]d.Svf.Setup = @splat(.{}),
levels: [3]f32 = @splat(0),
amount: f32 = 0,

pub fn init(a: std.mem.Allocator, rate: f32) !Rev {
    return .{ .tank = try Basin.init(a, rate) };
}
pub fn deinit(s: *Rev, a: std.mem.Allocator) void {
    s.tank.deinit(a);
}
fn put(v: []f32, comptime name: []const u8, x: f32) void {
    inline for (Basin.info.params, 0..) |p, i| if (comptime std.mem.eql(u8, name, p.name)) {
        v[i] = x;
        return;
    };
    @compileError("missing tank control " ++ name);
}
fn reflect(m: usize) f32 {
    return @sqrt(1 - model.materials[m].absorption[1]);
}

pub fn begin(s: *Rev, p: d.Reader(info.params), c: *const d.Clock) void {
    const r = model.Room{ .metres = .{ p.get("ROOM W"), p.get("ROOM D"), p.get("ROOM H") }, .wall = p.pick("WALLS"), .floor = p.pick("FLOOR"), .ceiling = p.pick("CEILING") };
    const changed = s.room == null or !std.meta.eql(s.room.?, r);
    const previous = s.room;
    const first = previous == null;
    if (changed) {
        s.seconds = r.decay(true) orelse return;
        s.room = r;
    }
    var v: [Basin.info.params.len]f32 = undefined;
    for (&v, Basin.info.params) |*x, param| x.* = @floatFromInt(param.initial);
    inline for (.{ "LOW S", "MID S", "HIGH S" }, 0..) |name, i| put(&v, name, std.math.clamp(s.seconds[i] * p.get("DECAY"), 10, 6000));
    inline for (.{ "ROOM W", "ROOM D", "ROOM H", "EARLY", "PRE MS", "DIFFUSE", "WIDTH" }) |name| put(&v, name, p.v[comptime index(name)]);
    put(&v, "SIZE", std.math.clamp(10 + @sqrt(r.metres[0] * r.metres[1]) * 4, 0, 100));
    put(&v, "WALLS", 0);
    s.tank.begin(.{ .v = &v }, c);
    s.amount = p.part("RESONANCE") * p.part("EARLY");
    if (!changed) return;
    for ([_]usize{ r.wall, r.floor, r.ceiling }, 0..) |id, i| {
        // A moving wall changes path lengths, not the material already ringing.
        if (previous) |old| {
            const ids = [_]usize{ old.wall, old.floor, old.ceiling };
            if (ids[i] == id) continue;
        }
        const m = model.materials[id];
        s.setups[i] = .init(.band, m.hz, m.q, 0, c.rate);
        s.levels[i] = m.ring;
        s.bands[i] = .{};
    }
    // Rebuild from unmodified image paths even if only a material changed.
    // A second-order vertical image strikes the floor and ceiling once each.
    const b = &s.tank;
    b.early = .of(b.room);
    for (Basin.images, 0..) |image, i| {
        var gain: f32 = 1;
        for (0..@as(usize, @abs(image[0])) + @abs(image[1])) |_| gain *= reflect(r.wall) / reflect(0);
        if (image[2] < 0 or image[2] == 2) gain *= reflect(r.floor) / reflect(0);
        if (image[2] > 0 or image[2] == -2) gain *= reflect(r.ceiling) / reflect(0);
        for (&b.early.gain) |*side| side[i] *= gain;
    }
    if (first) b.early_gain = b.early.gain;
    const hf = model.materials[r.wall].absorption[2] * 0.5 + 0.25 * (model.materials[r.floor].absorption[2] + model.materials[r.ceiling].absorption[2]);
    b.early_setup = .init(.low, 14000 - 13000 * hf, std.math.sqrt1_2, 0, c.rate);
}
fn index(comptime name: []const u8) usize {
    inline for (info.params, 0..) |p, i| if (comptime std.mem.eql(u8, p.name, name)) return i;
    @compileError("missing Rev control");
}
pub fn tick(s: *Rev, in: Pair, side: Pair, cv: f32) Pair {
    const b = &s.tank;
    const base = b.tick(in, side, cv);
    // Drive bounded bandpass modes from first arrivals only, outside feedback.
    var drive: [3][2]f32 = @splat(@splat(0));
    inline for (Basin.images, 0..) |img, i| {
        if (comptime @abs(img[0]) + @abs(img[1]) + @abs(img[2]) == 1) {
            const j = if (img[2] == 0) 0 else if (img[2] < 0) 1 else 2;
            inline for (0..2) |ch| drive[j][ch] += b.echoes.read(b.frames[ch][i])[ch] * b.early_gain[ch][i];
        }
    }
    var ring = d.both(0);
    for (&s.bands, &s.setups, drive, s.levels) |*band, *setup, x, level| ring += band.tick(setup, x) * d.both(level);
    return base + d.widen(ring, b.width) * d.both(0.35 * s.amount);
}

test "Rev dimensions preserve ringing and a surface change resets only its own mode" {
    const t = std.testing;
    var rev = try Rev.init(t.allocator, 48000);
    defer rev.deinit(t.allocator);
    var values: [info.params.len]f32 = undefined;
    for (&values, info.params) |*v, param| v.* = @floatFromInt(param.initial);
    const clock = d.Clock{ .rate = 48000, .frames = 64 };
    rev.begin(.{ .v = &values }, &clock);
    for (&rev.bands, &rev.setups) |*band, *setup| {
        _ = band.tick(setup, d.both(0.75));
        try t.expect(band.one[0] != 0);
    }
    const ringing = rev.bands;
    const times = rev.seconds;
    inline for (.{ "ROOM W", "ROOM D", "ROOM H" }) |name| {
        values[index(name)] += 10;
        rev.begin(.{ .v = &values }, &clock);
        try t.expectEqualDeep(ringing, rev.bands);
    }
    try t.expect(!std.meta.eql(times, rev.seconds));
    values[index("FLOOR")] = 7;
    rev.begin(.{ .v = &values }, &clock);
    try t.expectEqualDeep(ringing[0], rev.bands[0]);
    try t.expectEqualDeep(d.Svf{}, rev.bands[1]);
    try t.expectEqualDeep(ringing[2], rev.bands[2]);
}
