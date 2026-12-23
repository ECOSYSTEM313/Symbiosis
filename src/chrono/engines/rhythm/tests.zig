const std = @import("std");
const r = @import("rhythm.zig");
const db = @import("catalog.zig");
const k = @import("kit_engine.zig");
test "all catalog patterns render and ids align" {
    var buf: [r.max_window_scratch]r.Trigger = undefined;
    for (db.patterns, 0..) |p, i| {
        const id: db.PatternId = @fromBackingInt(@intCast(i));
        try std.testing.expectEqualStrings(p.id, @tagName(id));
        try r.validate(p);
        const es = try r.render(p, .{}, 0, p.steps.len, &buf);
        for (es, 0..) |e, j| {
            try std.testing.expect(e.off_tick > e.on_tick);
            if (j > 0) try std.testing.expect(es[j - 1].on_tick <= e.on_tick);
        }
    }
}
test "Euclidean exact count and rotation" {
    var a: [256]r.Step = undefined;
    var b: [256]r.Step = undefined;
    for (1..65) |n| {
        for (0..n + 1) |p| {
            try r.euclidean(a[0..n], p, 0);
            try r.euclidean(b[0..n], p, 3);
            var count: usize = 0;
            for (a[0..n], 0..) |s, i| {
                if (s.hit) count += 1;
                try std.testing.expectEqual(s.hit, b[(i + 3) % n].hit);
            }
            try std.testing.expectEqual(p, count);
        }
    }
}
test "absolute swing and rational septuplets" {
    const g: r.Grid = .{ .subdivisions = 4, .swing = 66 };
    try std.testing.expectEqual(@as(u64, 316), r.tickAt(g, 1));
    try std.testing.expectEqual(@as(u64, 480), r.tickAt(g, 2));
    try std.testing.expectEqual(@as(u64, 960), r.tickAt(g, 4));
    const sept: r.Grid = .{ .subdivisions = 7 };
    try std.testing.expectEqual(@as(u64, 960), r.tickAt(sept, 7));
    try std.testing.expectEqual(@as(u64, 3840), r.tickAt(sept, 28));
    try std.testing.expectEqual(@as(u64, 112), try r.lcm(7, 16));
}
test "window partition deterministic with grace, probability and microtiming" {
    const p: r.Pattern = .{ .id = "test", .name = "test", .category = .rudiment, .voice = .snare, .grid = .{ .swing = 60 }, .steps = &.{ .{ .hit = true, .grace = 1, .probability = 72 }, .{ .hit = true, .ratchets = 3, .micro_ticks = -22 }, .{} } };
    const cfg: r.Config = .{ .seed = 2026, .human_ticks = 20, .human_velocity = 12, .groove = r.grooves[5].points };
    var whole: [r.max_window_scratch]r.Trigger = undefined;
    var left: [r.max_window_scratch]r.Trigger = undefined;
    var right: [r.max_window_scratch]r.Trigger = undefined;
    const w = try r.renderWindow(p, cfg, 0, 3840, &whole);
    const a = try r.renderWindow(p, cfg, 0, 1911, &left);
    const b = try r.renderWindow(p, cfg, 1911, 3840, &right);
    try std.testing.expectEqual(w.len, a.len + b.len);
    for (w, 0..) |x, i| try std.testing.expectEqualDeep(x, if (i < a.len) a[i] else b[i - a.len]);
}
test "kit lanes render on shared clock" {
    var scratch: [r.max_window_scratch]r.Trigger = undefined;
    var out: [4096]r.Trigger = undefined;
    for (db.kits) |kit| {
        const es = try k.renderKitWindow(kit, &.{}, 0, 3840, &scratch, &out);
        for (es, 0..) |e, i| {
            try std.testing.expect(e.on_tick < 3840);
            try std.testing.expect(e.lane_id < kit.lanes.len);
            if (i > 0) try std.testing.expect(es[i - 1].on_tick <= e.on_tick);
        }
    }
}
test "transforms preserve expected counts" {
    var s: [8]r.Step = undefined;
    try r.euclidean(&s, 3, 0);
    try r.rotate(&s, &s, -2);
    r.reverse(&s);
    r.complement(&s);
    var count: usize = 0;
    for (s) |v| {
        if (v.hit) count += 1;
    }
    try std.testing.expectEqual(@as(usize, 5), count);
    try r.mask(&s, &.{ true, false });
    try r.accentEvery(&s, 2, 125);
}
test "short buffer and invalid grids" {
    var s: [2]r.Step = undefined;
    try std.testing.expectError(error.InvalidEuclidean, r.euclidean(&s, 3, 0));
    try std.testing.expectError(error.InvalidGrid, r.validateGrid(.{ .subdivisions = 3, .swing = 66 }));
    var empty: [0]r.Trigger = undefined;
    try std.testing.expectError(error.BufferTooSmall, r.render(db.get(.techno_kick).*, .{}, 0, 16, &empty));
}
test "pitch assignment consumes main hits" {
    const Stub = struct {
        i: u7 = 60,
        pub fn next(self: *@This()) ?struct { midi: ?u7 } {
            const n = self.i;
            self.i += 1;
            return .{ .midi = n };
        }
    };
    var stub = Stub{};
    var scratch: [r.max_window_scratch]r.Trigger = undefined;
    var pitched: [32]k.Pitched = undefined;
    const attacks = try r.render(db.get(.techno_kick).*, .{}, 0, 16, &scratch);
    const notes = try k.assignPitch(&stub, attacks, &pitched);
    try std.testing.expectEqual(@as(usize, 4), notes.len);
    for (notes, 0..) |note, i| try std.testing.expectEqual(@as(u7, @intCast(60 + i)), note.midi);
}
test "metric modulation pulse equivalence" {
    try std.testing.expectEqual(@as(u32, 180000), try r.metricTempoMilli(120000, 1, 1, 3, 2));
    try std.testing.expectEqual(@as(u32, 80000), try r.metricTempoMilli(120000, 3, 2, 1, 1));
}
