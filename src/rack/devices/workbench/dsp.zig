//! Rack adapter. Keep patch layout, circuit state and panel drawing independent.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const lib = @import("primitives.zig");
const Faraday = @import("../faraday1x/dsp.zig");
const Vidar = @import("../vidar_e1/dsp.zig");
pub const Kind = lib.Kind;
const Self = @This();
pub fn east(k: Kind) bool {
    return std.mem.startsWith(u8, @tagName(k), "fx_");
}
pub fn describe(k: Kind) *const Module.Descriptor {
    return switch (k) {
        inline else => |key| &@field(if (comptime east(key)) @import("../faraday1x/modules.zig") else @import("../vidar_e1/modules.zig"), @tagName(key)),
    };
}
const Lane = union(enum) { east: Faraday, west: Vidar };
kind: Kind,
lanes: [sig.voices]Lane = undefined,
fn reset(s: *Self) void {
    for (&s.lanes, 0..) |*l, i| {
        const seed: u32 = @intCast(751 + 7919 * i);
        l.* = if (east(s.kind)) .{ .east = .{ .random = .{ .seed = seed } } } else .{ .west = .{ .random = .{ .seed = seed + 101 } } };
    }
}
pub fn create(a: std.mem.Allocator, k: Kind) !*Self {
    const s = try a.create(Self);
    s.* = .{ .kind = k };
    s.reset();
    return s;
}
pub fn destroy(s: *Self, a: std.mem.Allocator) void {
    a.destroy(s);
}
pub fn process(s: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) {
        _ = m.follow(ctx.frames);
        if (in.rewired) s.reset();
    }
    var p: lib.Params = @splat(0);
    for (m.about.params, 0..) |spec, j| p[j] = if (spec.log) @exp2(m.smooth[j]) else m.smooth[j];
    const fs: f32 = @floatCast(m.rate);
    for (s.lanes[0..in.voices], 0..) |*l, n| for (from..to) |i| {
        var x: lib.Frame = @splat(0);
        for (m.about.in, 0..) |port, j| {
            if (port.type == .cv) {
                x[j] = lib.clamp(in.cvAt(j, n, i), -12, 12);
            } else {
                const stereo = Module.finite(in.get(j, n, i));
                x[j] = lib.clamp(0.5 * (stereo[0] + stereo[1]), -16, 16);
            }
        }
        if ((s.kind == .fx_gain or s.kind == .ve_gain) and in.count[3] == 0) x[3] = 1;
        const y = switch (l.*) {
            inline else => |*c| c.tick(s.kind, p, x, fs, .{ in.count[0] != 0, in.count[1] != 0 }),
        };
        for (m.about.out, 0..) |port, j| {
            if (port.type == .cv) m.out[j].cv.data[n][i] = y[j] else m.out[j].audio.data[n][i] = sig.both(y[j]);
        }
    };
}
