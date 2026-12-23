const std = @import("std");
const e = @import("root.zig");
const tl = e.timeline;
const pl = e.playback;
test "torus axis mirror and mask involution" {
    var n: e.navigation.Navigation = .{ .axis = 2, .fifth_index = 1, .mirrored = true };
    try std.testing.expectEqual(@as(u4, 9), n.tonic());
    try std.testing.expectEqual(@as(u4, 7), n.outputPc(9));
    const mask: u12 = 0b101010110101;
    try std.testing.expectEqual(mask, n.outputMask(n.outputMask(mask)));
    n.mirrored = false;
    try std.testing.expectEqual(mask, n.outputMask(mask));
}
test "normalize equal notes and overlap" {
    var notes = [_]tl.Span{
        .{ .voice = 0, .on = 0, .off = 240, .midi = 60, .velocity = 80 },
        .{ .voice = 0, .on = 120, .off = 300, .midi = 60, .velocity = 90 },
        .{ .voice = 0, .on = 120, .off = 320, .midi = 60, .velocity = 100 },
    };
    const clean = tl.normalize(&notes);
    try std.testing.expectEqual(@as(usize, 2), clean.len);
    try std.testing.expectEqual(@as(u32, 120), clean[0].off);
    try std.testing.expectEqual(@as(u32, 320), clean[1].off);
    try std.testing.expectEqual(@as(u7, 100), clean[1].velocity);
}
test "worker generation deterministic with mirror and SMF" {
    const a = std.testing.allocator;
    const w = try a.create(e.composition.Workspace);
    defer a.destroy(w);
    const bytes = try a.alloc(u8, 1024 * 1024);
    defer a.free(bytes);
    var c = e.presets.get(.dark_techno);
    const initial = try e.composition.generate(c, w);
    const notes = try a.dupe(tl.Span, initial.notes);
    defer a.free(notes);
    const scale = initial.harmony[0].scale_mask;
    const again = try e.composition.generate(c, w);
    try std.testing.expectEqual(notes.len, again.notes.len);
    for (notes, again.notes) |x, y| try std.testing.expectEqual(x, y);
    const file = try e.composition.encode(again, w, bytes);
    try std.testing.expectEqualStrings("MThd", file[0..4]);
    c.navigation.mirrored = true;
    const reflected = try e.composition.generate(c, w);
    try std.testing.expectEqual(notes.len, reflected.notes.len);
    try std.testing.expectEqual(c.navigation.outputMask(scale), reflected.harmony[0].scale_mask);
    // Compare event multiplicities (chord note ordering can reverse).
    for (notes) |x| {
        var found = false;
        for (reflected.notes) |y| {
            const expected: u7 = if (x.voice == 4) x.midi else @intCast(c.navigation.outputPc(@intCast(x.midi % 12)));
            const actual: u7 = if (x.voice == 4) y.midi else y.midi % 12;
            if (x.voice == y.voice and x.on == y.on and x.off == y.off and x.velocity == y.velocity and actual == expected) {
                found = true;
                break;
            }
        }
        try std.testing.expect(found);
    }
}
test "block scheduling and panic and slot ownership" {
    const events = &[_]pl.Event{
        .{ .tick = 0, .channel = 0, .pitch = 60, .velocity = 100, .on = true },
        .{ .tick = 960, .channel = 0, .pitch = 60, .velocity = 0, .on = false },
    };
    var cursor: pl.Cursor = .{};
    try cursor.seek(events, 0);
    var storage: [2048]pl.SampleEvent = undefined;
    const block = try cursor.block(events, 0, 480, 24000, &storage);
    try std.testing.expectEqual(@as(usize, 1), block.len);
    try std.testing.expectEqual(@as(u32, 0), block[0].frame);
    try std.testing.expectError(error.Discontinuity, cursor.seek(events, 960));
    const offs = try cursor.panic(&storage);
    try std.testing.expectEqual(@as(usize, 1), offs.len);
    try std.testing.expect(!offs[0].on);
    var q: e.exchange.Exchange(u32) = .{};
    const i = q.begin().?;
    q.write(i).* = 313;
    q.publish(i);
    const j = q.acquire().?;
    try std.testing.expectEqual(@as(u32, 313), q.read(j).*);
    q.release(j);
}
test "strict species mode separate from free composition" {
    var notes: [256]tl.Span = undefined;
    var parts: [2]@import("polyphony/orchestration.zig").Part = undefined;
    const result = try e.study.generate(&.{ 60, 64, 65, 67, 65, 62, 60 }, .{}, &notes, &parts);
    try std.testing.expectEqual(@as(usize, 14), result.notes.len);
}
test "import inherited module tests" {
    _ = @import("torus/torus.zig");
    _ = @import("melody/tests.zig");
    _ = @import("bass/tests.zig");
    _ = @import("rhythm/tests.zig");
    _ = @import("harmony/tests.zig");
    _ = @import("polyphony/tests.zig");
}
test "project catalog identifiers resolve" {
    const parsed = try e.project.parse(std.testing.allocator, "{\"version\":1,\"preset\":\"dark_techno\",\"melody_id\":\"pendulum\",\"kit_id\":\"techno_core\",\"axis\":2}");
    defer parsed.deinit();
    const s = try parsed.value.settings();
    try std.testing.expectEqualStrings("pendulum", s.melody.id);
    try std.testing.expectEqual(@as(usize, 0), s.drum_kit);
}
test "worker publishes owned snapshot" {
    const a = std.testing.allocator;
    const w = try a.create(e.composition.Workspace);
    defer a.destroy(w);
    const ex = try a.create(e.composition.SnapshotExchange);
    defer a.destroy(ex);
    ex.* = .{};
    _ = try e.composition.publish(e.presets.get(.dark_techno), w, ex, 77);
    const i = ex.acquire().?;
    const s = ex.read(i);
    try std.testing.expectEqual(@as(u64, 77), s.revision);
    try std.testing.expect(s.events().len > 0);
    ex.release(i);
}

test "all shipped presets render prime and reflected, and all species solve" {
    const w = try std.testing.allocator.create(e.composition.Workspace);
    defer std.testing.allocator.destroy(w);

    for (std.enums.values(e.presets.Preset)) |id| {
        var c = e.presets.get(id);
        for ([_]bool{ false, true }) |mirror| {
            c.navigation.mirrored = mirror;
            const score = try e.composition.generate(c, w);
            try std.testing.expect(score.notes.len > 0 and score.duration >= score.phrase_duration);
        }
    }
    for (std.enums.values(e.counterpoint.Species)) |species| {
        var notes: [256]tl.Span = undefined;
        var parts: [2]e.orchestration.Part = undefined;
        const result = try e.study.generate(&.{ 60, 64, 65, 67, 65, 62, 60 }, .{ .species = species }, &notes, &parts);
        try std.testing.expectEqual(8 + 6 * e.counterpoint.ratio(species), result.notes.len);
    }
}
