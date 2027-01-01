//! Offline CL1 S5 instrument. Only the preset controls belong to the host.
const std = @import("std");
const s5 = @import("cl1/flagship.zig");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Self = @This();
const names = [_][]const u8{ "Amber", "Cedar", "Alloy" };
pub const params = [_]Module.Param{
    .{ .name = "SCENE A", .max = 2, .initial = 0, .labels = &names },
    .{ .name = "SCENE B", .max = 2, .initial = 1, .labels = &names },
    .{ .name = "MORPH", .initial = 0 },
    .{ .name = "OPEN", .initial = 0 },
    .{ .name = "DRIVE", .initial = 0 },
    .{ .name = "BODY", .initial = 0 },
    .{ .name = "STRING", .initial = 0 },
    .{ .name = "LEVEL", .initial = 75 },
};
engine: s5.Engine,
last: [7]f32 = @splat(-1),
pub fn create(alloc: std.mem.Allocator, rate: f32) !*Self {
    const x = try alloc.create(Self);
    errdefer alloc.destroy(x);
    x.last = @splat(-1);
    try x.engine.init(@embedFile("cl1/synth4.cl1m"), @intFromFloat(rate));
    return x;
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const e = &x.engine;
    if (from == 0) {
        if (in.rewired or ctx.jump) {
            e.rack.panic();
            e.fx.reset();
        }
        _ = m.follow(ctx.frames);
    }
    const current = m.smooth[0..7].*;
    if (!std.mem.eql(f32, &current, &x.last)) {
        x.last = current;
        const a = s5.scenes[@intCast(std.math.clamp(m.nearest(0), 0, 2))];
        const b = s5.scenes[@intCast(std.math.clamp(m.nearest(1), 0, 2))];
        e.apply(a.blend(b, current[2] * 0.01), .{ current[3] * 0.01, current[4] * 0.01, current[5] * 0.01, current[6] * 0.01 });
    }
    var l: [sig.block]f32 = undefined;
    var r: [sig.block]f32 = undefined;
    const lists = in.notes[0..in.note_count];
    var at = from;
    while (at < to) {
        var end = to;
        for ([_]bool{ false, true }) |on| for (lists) |ns| for (ns.slice()) |n| {
            if (n.drum or n.on != on) continue;
            if (n.frame > at) end = @min(end, n.frame);
            if (n.frame == at) e.rack.midi((if (on) @as(u8, 0x90) else 0x80) | n.lane, n.pitch, n.velocity);
        };
        e.render(l[at..end], r[at..end], ctx.tempo);
        for (at..end) |i| m.out[0].audio.data[0][i] = sig.Pair{ l[i], r[i] } * sig.both(m.smooth[7] * 0.01);
        at = end;
    }
}
test "CL1 S5 preserves note offset and produces stereo through the rack" {
    const m = try Module.create(std.testing.allocator, .cl1_morph, 42, 48000);
    defer m.release();
    var in: Module.Inputs = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    _ = notes.push(.{ .frame = 21, .lane = 0, .drum = false, .on = true, .pitch = 57, .velocity = 112 });
    var width: f32 = 0;
    for (0..60) |b| {
        m.process(&in, &ctx, 0, sig.block);
        notes.clear();
        for (m.out[0].audio.data[0], 0..) |p, i| {
            if (b == 0 and i < 21) try std.testing.expectEqual(sig.both(0), p);
            width += @abs(p[0] - p[1]);
        }
    }
    try std.testing.expect(width > 0.01);
}
