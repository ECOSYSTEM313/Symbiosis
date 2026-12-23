const std = @import("std");
const cp = @import("counterpoint.zig");
const im = @import("imitation.zig");
const orch = @import("orchestration.zig");
const cat = @import("catalog.zig");
const midi = @import("midi.zig");
const motifs = @import("motifs.zig");
const bridge = @import("integration.zig");
test "counterpoint and scale mask" {
    const scale = &[_]u7{ 0, 2, 4, 5, 7, 9, 11 };
    const mask = try bridge.scaleMask(60, scale);
    try std.testing.expectEqual(@as(u12, 0b101010110101), mask);
    const cf = &[_]u7{ 60, 64, 65, 67, 65, 62, 60 };
    var buf: [128]u7 = undefined;
    const config = cp.Config{ .scale_mask = mask };
    const result = try cp.solve(cf, config, &buf);
    try std.testing.expect(cp.isValid(cf, result.notes, config));
    try std.testing.expect(!cp.isValid(&.{ 60, 62, 60 }, &.{ 72, 74, 72 }, config));
    try std.testing.expect(cp.suspensionOk(60, 62, 67, 67, 65, true));
    var spans: [256]im.Span = undefined;
    const phrase = try bridge.speciesSpans(cf, result.notes, .first, 960, &spans);
    try std.testing.expectEqual(@as(usize, 14), phrase.len);
}
test "motif, arrangement, MIDI" {
    const scale = &[_]u7{ 0, 2, 4, 5, 7, 9, 11 };
    var entries: [4]im.Entry = undefined;
    const entry = try im.exposition(&entries, 4, 1920, .real_fifth, false);
    var notes: [128]im.Span = undefined;
    const phrase = try im.render(scale, 60, motifs.catalog[0].steps, entry, &notes);
    try std.testing.expectEqual(@as(usize, 20), phrase.len);
    var instruments = [_]orch.Instrument{ cat.get(.violin), cat.get(.viola), cat.get(.cello), cat.get(.flute) };
    var part_buf: [4]orch.Part = undefined;
    const parts = try orch.buildParts(&instruments, &part_buf);
    var arranged: [256]im.Span = undefined;
    const a = try orch.arrange(phrase, 9600, parts, &.{.{ .repeats = 2 }}, &arranged);
    var scratch: [256]midi.Message = undefined;
    var bytes: [8192]u8 = undefined;
    const file = try midi.encode(parts, a.notes, .{ .duration = a.duration }, &scratch, &bytes);
    try std.testing.expectEqualStrings("MThd", file[0..4]);
    try std.testing.expectEqual(@as(usize, 40), a.notes.len);
}
