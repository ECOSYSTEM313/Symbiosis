//! S5. Prepare at a stable address outside the audio callback.
const std = @import("std");
const m = @import("morph.zig");
const ch = @import("character.zig");
const Rack = @import("poly.zig").Rack;
const Space = @import("space.zig").Space;
pub fn process(r: *Rack, fx: *Space, left: []f32, right: []f32, bpm: f64) void {
    std.debug.assert(left.len == right.len);
    var side: [128]f32 = undefined;
    var j: usize = 0;
    while (j < left.len) {
        const n = @min(side.len, left.len - j);
        const l = left[j..][0..n];
        const h = right[j..][0..n];
        r.bus(l, side[0..n]);
        fx.process(l, h, r.rate, bpm);
        if (r.character != null) for (l, h, side[0..n]) |*a, *b, x| {
            a.* = std.math.clamp(a.* + x, -0.98, 0.98);
            b.* = std.math.clamp(b.* - x, -0.98, 0.98);
        };
        j += n;
    }
}
// Packed continuous scene coordinates. Both scenes use identical routing topology.
pub const Scene = struct {
    // A weights, color, brightness, B color, balance, tuning, fold, metal
    tone: [10]f32,
    shape: [10]f32,
    // ADSR in seconds/level, chorus, echo, LFO rates, pluck, rise
    time: [10]f32,
    depths: [8]f32,
    pub fn blend(a: Scene, b: Scene, t: f32) Scene {
        if (!(t > 0)) return a;
        if (t >= 1) return b;
        var out: Scene = undefined;
        inline for (.{ "tone", "shape", "time", "depths" }) |field| {
            for (&@field(out, field), @field(a, field), @field(b, field)) |*x, y, z| x.* = y + t * (z - y);
        }
        return out;
    }
};
pub const scenes = [_]Scene{
    .{ .tone = .{ 0.82, 0.16, 0.02, 0.32, 0.88, 0.4, 0.24, 0.09, 0.1, 0 }, .shape = .{ 0.58, 0.4, 0.42, 0.6, 0.78, 0.26, 0.06, 0.03, 0.6, 0.15 }, .time = .{ 0.04, 0.5, 0.79, 0.6, 0.28, 0.09, 0.12, 0.27, 0.15, 0.42 }, .depths = .{ 0.09, 0.07, 0.23, 0.04, 0.26, 0.4, 0.5, 0.5 } },
    .{ .tone = .{ 0.12, 0.72, 0.16, 0.68, 0.8, 0.55, 0.34, 12, 0, 0.11 }, .shape = .{ 0.71, 0.19, 0.13, 0.19, 0.15, 0.48, 0.65, 0.94, 0.21, 0.62 }, .time = .{ 0.001, 0.35, 0.22, 0.86, 0.12, 0.22, 0.24, 0.15, 0.1, 0.18 }, .depths = .{ 0.02, 0.1, 0.24, 0.23, 0.19, 0.42, 0.27, 0.04 } },
    .{ .tone = .{ 0.03, 0.14, 0.83, 0.77, 0.94, 0.26, 0.14, 7, 0.22, 0.38 }, .shape = .{ 0.75, 0.23, 0.25, 0.12, 0.35, 0.62, 0.88, 0.28, 0.14, 0.81 }, .time = .{ 0.008, 1.2, 0.35, 1.4, 0.32, 0.31, 0.18, 0.37, 0.41, 0.61 }, .depths = .{ 0.06, 0.12, 0.17, 0.08, 0.18, 0.4, 0.1, 0.46 } },
};
pub const Engine = struct {
    model: m.Model = undefined,
    cache: m.Cache = undefined,
    rack: Rack = undefined,
    fx: Space = .{},
    bank: ch.Bank = .{},
    pub fn init(e: *Engine, bytes: []const u8, rate: u32) !void {
        if (bytes.len != 20 + 4 * m.count or !std.mem.eql(u8, bytes[0..4], "CL1M") or std.mem.readInt(u32, bytes[4..8], .little) != m.architecture or std.mem.readInt(u32, bytes[8..12], .little) != 0 or std.mem.readInt(u32, bytes[12..16], .little) != m.count) return error.Architecture;
        if (std.hash.Crc32.hash(bytes[0 .. bytes.len - 4]) != std.mem.readInt(u32, bytes[bytes.len - 4 ..][0..4], .little)) return error.Checksum;
        for (&e.model.data, 0..) |*v, i| {
            v.* = @bitCast(std.mem.readInt(u32, bytes[16 + 4 * i ..][0..4], .little));
            if (!std.math.isFinite(v.*) or @abs(v.*) > 64) return error.WeightRange;
        }
        e.cache.build(&e.model);
        e.rack = try Rack.init(&e.model, &e.cache, rate);
        e.fx = .{};
        e.bank = .{};
        e.rack.character = &e.bank;
        e.apply(scenes[0], @splat(0));
    }
    pub fn apply(e: *Engine, s: Scene, macros: [4]f32) void {
        const a = s.tone;
        const t = s.time;
        e.rack.patch(.{ .analog = a[0], .table = a[1], .fm = a[2], .color = a[3], .brightness = a[4] });
        e.rack.layer(.{ .b = .{ .analog = 0, .table = 1, .color = a[5] }, .balance = a[6], .tune = a[7], .fold = a[8], .metal = a[9], .attack = t[0], .decay = t[1], .sustain = t[2], .release = t[3] });
        e.fx.set(t[4], t[5]);
        const p = &e.bank.patch;
        p.values = s.shape;
        p.controls[0..4].* = t[6..10].*;
        p.controls[4..8].* = macros;
        for (&p.routes, s.depths, [_]ch.Source{ .sine, .triangle, .pluck, .swell, .macro1, .macro2, .macro3, .macro4 }, [_]ch.Target{ .cutoff, .detune, .cutoff, .body, .cutoff, .drive, .body, .string }) |*r, d, src, dest| r.* = .{ .source = src, .target = dest, .depth = d };
    }
    pub fn render(e: *Engine, l: []f32, r: []f32, bpm: f64) void {
        process(&e.rack, &e.fx, l, r, bpm);
    }
};

test "S5 factory interpolation preserves endpoints and every continuous coordinate" {
    const a = scenes[0];
    const b = scenes[2];
    try std.testing.expectEqualDeep(a, a.blend(b, 0));
    try std.testing.expectEqualDeep(b, a.blend(b, 1));
    const mid = a.blend(b, 0.5);
    inline for (.{ "tone", "shape", "time", "depths" }) |field| {
        for (@field(mid, field), @field(a, field), @field(b, field)) |x, y, z| try std.testing.expectApproxEqAbs((y + z) / 2, x, 0.00001);
    }
}
test "S5 six-note extreme controls stay bounded and reset clears delay history" {
    const e = try std.testing.allocator.create(Engine);
    defer std.testing.allocator.destroy(e);
    e.model.data = @splat(0);
    e.model.data[m.count - m.O] = 0.45;
    e.cache.build(&e.model);
    for ([_]u32{ 32000, 44100, 48000, 96000, 192000 }) |rate| {
        e.rack = try Rack.init(&e.model, &e.cache, rate);
        e.fx = .{};
        e.bank = .{};
        e.rack.character = &e.bank;
        var scene = scenes[2];
        scene.shape = @splat(1);
        e.apply(scene, @splat(1));
        for ([_]u8{ 0, 24, 57, 69, 100, 127 }) |key| e.rack.key(key, 1);
        var l: [257]f32 = undefined;
        var r: [257]f32 = undefined;
        var energy: f32 = 0;
        for (0..40) |_| {
            e.render(&l, &r, 90);
            for (l, r) |a, b| {
                try std.testing.expect(@abs(a) <= 0.98 and @abs(b) <= 0.98);
                energy += @abs(a - b);
            }
        }
        try std.testing.expect(energy > 0);
        e.rack.panic();
        e.fx.reset();
        e.render(&l, &r, 90);
        for (l, r) |a, b| try std.testing.expect(a == 0 and b == 0);
    }
}
