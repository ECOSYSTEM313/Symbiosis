const std = @import("std");
const e = @import("bass_engine.zig");
const db = @import("bass_patterns.zig");
const major = [_]u7{ 0, 2, 4, 5, 7, 9, 11 };
const harmonic_minor = [_]u7{ 0, 2, 3, 5, 7, 8, 11 };
const pentatonic = [_]u7{ 0, 2, 4, 7, 9 };
const triad = [_]i8{ 0, 2, 4 };
const quartet = [_]i8{ 0, 1, 2, 3 };

test "all patterns validate and render at two scale sizes" {
    var buf: [256]e.NoteSpan = undefined;
    for (db.database, 0..) |p, i| {
        const id: db.PatternId = @fromBackingInt(@intCast(i));
        try std.testing.expectEqualStrings(p.id, @tagName(id));
        try std.testing.expectEqualStrings(p.id, db.get(id).id);
        for ([_][]const u7{ &major, &pentatonic }) |scale| {
            for ([_]e.ChromaticPolicy{ .allow, .strict }) |policy| {
                const h = [_]e.Harmony{.{ .chord_degree = 1, .next_chord_degree = 3, .chord_degrees = if (p.min_chord_tones >= 4) &quartet else &triad }};
                const res = try e.renderCycle(p, .{ .scale = scale, .tonic_midi = 48, .harmony = &h, .chromatic = policy }, &buf);
                var prev: u32 = 0;
                var attacks: usize = 0;
                for (p.steps) |s| {
                    if (s.kind == .note) attacks += 1;
                }
                try std.testing.expectEqual(attacks, res.spans.len + res.skipped);
                for (res.spans) |s| {
                    try std.testing.expect(s.on_tick >= prev);
                    try std.testing.expect(s.on_tick < s.off_tick and s.off_tick <= res.cycle_ticks);
                    if (policy == .strict) try std.testing.expect(std.mem.indexOfScalar(u7, scale, @intCast(@mod(@as(i32, s.midi) - 48, 12))) != null);
                    prev = s.off_tick;
                }
            }
        }
    }
}
test "chromatic lament remains exact in harmonic minor" {
    var buf: [12]e.NoteSpan = undefined;
    const result = try e.renderCycle(db.get(.lament_bass).*, .{ .scale = &harmonic_minor, .tonic_midi = 60, .harmony = &.{.{}} }, &buf);
    for (result.spans, [_]u7{ 60, 59, 58, 57, 56, 55 }) |span, n| {
        try std.testing.expectEqual(n, span.midi);
        try std.testing.expectEqual(@as(u32, 1920), span.off_tick - span.on_tick);
    }
}
test "octave stays octave with five note scale" {
    var buf: [8]e.NoteSpan = undefined;
    const result = try e.renderCycle(db.get(.italo_octave).*, .{ .scale = &pentatonic, .tonic_midi = 48, .harmony = &.{.{}} }, &buf);
    for (result.spans, [_]u7{ 48, 60, 48, 60 }) |span, n| try std.testing.expectEqual(n, span.midi);
}
test "walking approach follows actual next chord" {
    var buf: [8]e.NoteSpan = undefined;
    const result = try e.renderCycle(db.get(.walking_approach).*, .{ .scale = &major, .tonic_midi = 48, .harmony = &.{.{ .chord_degree = 0, .next_chord_degree = 3, .chord_degrees = &triad }} }, &buf);
    try std.testing.expectEqual(@as(u7, 52), result.spans[3].midi); // F target, E approach
}
test "chord scale not reset to tonic quality" {
    var buf: [8]e.NoteSpan = undefined;
    const result = try e.renderCycle(db.get(.alberti_bass).*, .{ .scale = &major, .tonic_midi = 48, .harmony = &.{.{ .chord_degree = 1, .chord_degrees = &triad }} }, &buf);
    for (result.spans, [_]u7{ 50, 57, 53, 57 }) |span, n| try std.testing.expectEqual(n, span.midi); // D minor in C
}
test "swing durations preserve beat length" {
    const p = db.get(.boogie_woogie).*;
    const unit = try e.unitTicks(p);
    try std.testing.expectEqual(@as(u32, 633), e.tickAt(p, unit, 1));
    try std.testing.expectEqual(@as(u32, 960), e.tickAt(p, unit, 2));
    try std.testing.expectEqual(@as(u32, 3840), e.tickAt(p, unit, 8));
}
test "rest followed by tie rejected" {
    const p: e.BassPattern = .{ .id = "bad", .name = "bad", .era = .baroque, .steps = &.{ e.BassStep.r(), e.BassStep.tie() } };
    try std.testing.expectError(error.InvalidTie, e.validatePattern(p));
}
test "too few chord tones and buffers rejected" {
    var buf: [8]e.NoteSpan = undefined;
    try std.testing.expectError(error.InsufficientChordTones, e.renderCycle(db.get(.walking_seventh).*, .{ .scale = &major, .tonic_midi = 60, .harmony = &.{.{ .chord_degrees = &triad }} }, &buf));
    try std.testing.expectError(error.BufferTooSmall, e.renderCycle(db.get(.walking_seventh).*, .{ .scale = &major, .tonic_midi = 60, .harmony = &.{.{ .chord_degrees = &quartet }} }, buf[0..1]));
}
test "per-step harmony, sustained note retains onset pitch" {
    var out: [4]e.NoteSpan = undefined;
    const p: e.BassPattern = .{ .id = "tie", .name = "tie", .era = .classical, .steps_per_beat = 1, .steps = &.{ e.BassStep.n(0, 99, 20), e.BassStep.tie(), e.BassStep.r(), e.BassStep.n(0, 99, 100) } };
    const h = [_]e.Harmony{ .{}, .{ .chord_degree = 4 }, .{ .chord_degree = 4 }, .{ .chord_degree = 4 } };
    const res = try e.renderCycle(p, .{ .scale = &major, .tonic_midi = 48, .harmony = &h }, &out);
    try std.testing.expectEqual(@as(usize, 2), res.spans.len);
    try std.testing.expectEqual(@as(u7, 48), res.spans[0].midi);
    try std.testing.expectEqual(@as(u32, 1920), res.spans[0].off_tick);
    try std.testing.expectEqual(@as(u7, 55), res.spans[1].midi);
}
test "range policy and strict chromatic rejection" {
    var output: [8]e.NoteSpan = undefined;
    const p = db.get(.italo_octave).*;
    const config: e.Config = .{ .scale = &major, .tonic_midi = 125, .harmony = &.{.{}} };
    const rejected = try e.renderCycle(p, config, &output);
    try std.testing.expectEqual(@as(usize, 2), rejected.skipped);
    var folding = config;
    folding.range = .octave_fold;
    const folded = try e.renderCycle(p, folding, &output);
    try std.testing.expectEqual(@as(usize, 0), folded.skipped);
    for (folded.spans) |s| try std.testing.expectEqual(@as(u7, 125), s.midi);
    var strict = config;
    strict.tonic_midi = 48;
    strict.chromatic = .strict;
    const blues = try e.renderCycle(db.get(.boogie_woogie).*, strict, &output);
    try std.testing.expectEqual(@as(usize, 1), blues.skipped);
}
