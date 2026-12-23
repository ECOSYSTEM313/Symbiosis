const std = @import("std");
const h = @import("harmony.zig");
const db = @import("catalog.zig");
const v = @import("voicing.zig");
const b = @import("integration.zig");
test "all scales and chord formulas validate" {
    for (db.scales, 0..) |s, i| {
        try h.validateScale(s);
        const id: db.ScaleId = @fromBackingInt(@intCast(i));
        try std.testing.expectEqualStrings(s.id, @tagName(id));
    }
    for (db.formulas, 0..) |f, i| {
        try h.validateFormula(f);
        const id: db.FormulaId = @fromBackingInt(@intCast(i));
        try std.testing.expectEqualStrings(f.id, @tagName(id));
        for (0..12) |root| {
            const c = try h.fromFormula(@intCast(root), f, null);
            try std.testing.expectEqual(@as(usize, f.intervals.len), c.tones().len);
        }
    }
}
test "all progressions render at all twelve tonics" {
    var buf: [256]h.HarmonicEvent = undefined;
    for (db.progressions, 0..) |p, i| {
        const id: db.ProgressionId = @fromBackingInt(@intCast(i));
        try std.testing.expectEqualStrings(p.id, @tagName(id));
        for (0..12) |root| {
            const events = try h.renderProgression(p, @intCast(root), .allow_chromatic, &buf);
            var t: u64 = 0;
            for (events) |e| {
                try std.testing.expectEqual(t, e.start_tick);
                try std.testing.expect(e.end_tick > t);
                t = e.end_tick;
                try std.testing.expect(h.eventAt(events, e.start_tick) != null);
            }
            try std.testing.expect(h.eventAt(events, t) == null);
        }
    }
}
test "C major stack and secondary dominant" {
    const key: h.Key = .{ .tonic = 0, .scale = db.scale(.major) };
    const ii = try h.stack(key, 1, 4, 2);
    try std.testing.expectEqualSlices(u8, &.{ 0, 3, 7, 10 }, ii.tones());
    const ev = try h.resolve(key, .{ .degree = 4, .root_mode = .dominant_of, .formula = db.formula(.dominant7) }, .allow_chromatic);
    try std.testing.expectEqual(@as(h.Pc, 2), ev.chord.root);
    try std.testing.expectError(error.OutsideScale, h.resolve(key, .{ .degree = 4, .root_mode = .dominant_of, .formula = db.formula(.dominant7) }, .strict_scale));
}
test "reflection is involution and D major becomes G minor" {
    for (0..4096) |m| {
        const x: h.Mask = @intCast(m);
        try std.testing.expectEqual(x, h.reflect(h.reflect(x, 4), 4));
    }
    try std.testing.expectEqual(h.triadMask(.{ .root = 7, .quality = .minor }), h.reflect(h.triadMask(.{ .root = 2, .quality = .major }), 4));
}
test "all PLR paths are connected and moves preserve two common tones" {
    var out: [24]h.Transform = undefined;
    for (0..24) |a| {
        const from: h.Triad = .{ .root = @intCast(a / 2), .quality = @fromBackingInt(@intCast(a % 2)) };
        for ([_]h.Transform{ .P, .L, .R }) |op| {
            const x = h.transform(from, op);
            try std.testing.expectEqual(@as(usize, 2), h.count(h.triadMask(from) & h.triadMask(x)));
            try std.testing.expectEqualDeep(from, h.transform(x, op));
        }
        for (0..24) |bidx| {
            const to: h.Triad = .{ .root = @intCast(bidx / 2), .quality = @fromBackingInt(@intCast(bidx % 2)) };
            const path = try h.shortestPath(from, to, &out);
            var t = from;
            for (path) |op| t = h.transform(t, op);
            try std.testing.expectEqualDeep(to, t);
        }
    }
}
test "voice leading finds minimum and covers all chord pitches" {
    const c = try h.fromFormula(7, db.formula(.dominant7), null);
    const result = try v.lead(c, &.{ 48, 52, 55, 60 }, .{ .low = 43, .high = 72, .voices = 4 });
    var mask: h.Mask = 0;
    for (result.voicing.slice()) |p| mask |= h.bit(h.pc(p));
    try std.testing.expectEqual(c.mask, mask);
    try std.testing.expect(result.optimal);
    try std.testing.expectEqual(@as(u32, 4), result.cost);
    try std.testing.expectEqualSlices(u7, &.{ 47, 53, 55, 62 }, result.voicing.slice());
    try std.testing.expectError(error.InvalidVoicing, v.lead(c, &.{ 48, 52, 55 }, .{ .voices = 3 }));
}
test "slash bass required and nonchord pedal confined to low voice" {
    const c = try h.fromFormula(5, db.formula(.major), -5);
    const result = try v.lead(c, &.{ 48, 53, 57, 60 }, .{ .low = 40, .high = 76 });
    try std.testing.expectEqual(@as(h.Pc, 0), h.pc(result.voicing.notes[0]));
}
test "compound voicing layout and drop 2" {
    const c = try h.fromFormula(0, db.formula(.major7), null);
    const root = try v.fromChord(c, 60, 0);
    const dropped = try v.layout(root.slice(), .drop2);
    try std.testing.expectEqualSlices(u7, &.{ 55, 60, 64, 71 }, dropped.slice());
    const inv = try v.fromChord(c, 60, 1);
    try std.testing.expectEqualSlices(u7, &.{ 64, 67, 71, 72 }, inv.slice());
}
test "functional phrase and in-scale integration" {
    var phrase: [8]h.HarmonyStep = undefined;
    try h.generateFunctional(&phrase, 123, 4);
    try std.testing.expectEqual(@as(i8, 0), phrase[0].degree);
    try std.testing.expectEqual(@as(i8, 4), phrase[6].degree);
    try std.testing.expectEqual(@as(i8, 0), phrase[7].degree);
    var buf: [8]h.HarmonicEvent = undefined;
    const events = try h.renderProgression(db.get(.ii_v_i).*, 0, .strict_scale, &buf);
    const ctx = try b.parentContext(events[0], events[1]);
    try std.testing.expectEqual(@as(i16, 1), ctx.chord_degree);
    try std.testing.expectEqualSlices(i8, &.{ 0, 2, 4, 6 }, ctx.chordSlice());
}
test "reduced extended chord keeps explicit essential tones" {
    const c = try h.fromFormula(0, db.formula(.dominant13), null);
    const required = try v.essentialMask(c, 4, true);
    try std.testing.expectEqual(@as(h.Mask, h.bit(0) | h.bit(4) | h.bit(10) | h.bit(9)), required);
    const solved = try v.lead(c, &.{ 48, 52, 58, 69 }, .{ .required = required, .voices = 4 });
    try std.testing.expectEqual(@as(u32, 0), solved.cost);
}
